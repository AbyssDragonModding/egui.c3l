<*
 widget_gallery_web: every widget and container of the egui port in one eframe app, in a web browser
 (eframe::WebRunner + egui_web; WebGPU, or WebGL2 when WebGPU is not available), in eframe's egui-drawn window frame
 (drawn inside the canvas).
 The pages are the same as widget_gallery_vulkan's: project.json compiles ../widget_gallery_vulkan/src/gallery/**
 (one module per file: `widget_gallery::gallery_state`, a module per page and the themes); this file (module
 `widget_gallery`) only hosts them, laid out like the web usage of the eframe docs (https://docs.rs/eframe/latest/eframe/):
 a `WebHandle` owns the `eframe::WebRunner`; `main` (called by egui.js) makes one and starts it on the canvas.
 The themes (Midnight, the default, and Paper) are the copies embedded at compile time: a web page has no theme
 files to read or watch.

   ./serve.ps1 or ./serve.sh   (from this folder: build, serve dist/ on http://127.0.0.1:8765 and open the browser)
   ./build.ps1 or ./build.sh   (only build: c3c build + assemble dist/; serve dist/ with any static file server)

 The URL's "#fragment" picks the page: `#menus`, `#flex-grid`, `#menus-popups`, ... (a page name from the side panel,
 case and punctuation ignored) or its number (`#18`). It is followed while the app runs, so links and the browser's
 back button switch pages too.
*>
module widget_gallery;
import egui, eframe, std::io, eframe::web_options, eframe::web::web_logger, eframe::web_runner;
import widget_gallery::gallery_state;

<* The title drawn in the window's title bar. *>
const String TITLE = "egui widget gallery (WebGPU)";

<* The app: the gallery's state. *>
struct GalleryApp (eframe::App)
{
	Allocator allocator;   // the app was allocated with this; `on_exit` frees it
	GalleryState gallery;  // everything the widgets edit
	String last_hash;      // the URL "#fragment" last seen (heap copy, owned)
}

<* `s` lower-cased, with only its letters and digits (tmem): "Flex & Grid" and "#flex-grid" both give "flexgrid". *>
fn String page_key(String s)
{
	DString out;
	out.tinit();
	foreach (c : s)
	{
		if (c.is_alnum()) out.append_char(c.to_lower());
	}
	return out.str_view();
}

<*
 The page named by the URL fragment `hash` ("#menus", "#Flex & Grid", "#18"), an index into `CATEGORY_NAMES`.
 @return? NOT_FOUND
*>
fn int? category_from_hash(String hash)
{
	String key = page_key(hash);
	if (!key.len) return NOT_FOUND~;
	foreach (i, name : gallery_state::CATEGORY_NAMES)
	{
		if (page_key(name) == key) return (int)i;
	}
	if (try n = key.to_int())
	{
		if (n >= 0 && n < gallery_state::CATEGORY_COUNT) return n;
	}
	return NOT_FOUND~;
}

<* Switch to the page the URL's "#fragment" names, when the fragment changed since the last frame. *>
fn void GalleryApp.follow_location_hash(&self)
{
	@pool()
	{
		String hash = eframe::web::location_hash(tmem);
		if (hash == self.last_hash) return;
		self.last_hash.free(mem);
		self.last_hash = hash.copy(mem);
		if (try c = category_from_hash(hash)) self.gallery.category = c;
	};
}

<* Show the gallery inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void GalleryApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	self.follow_location_hash();
	eframe::custom_frame::new(TITLE).show(ui.ctx, fn (Ui* ui, void* user) {
		GalleryApp* app = user;
		app.gallery.ui(ui);
	}, self);
}

<* On the web the frame is drawn inside the canvas: fill the canvas around it. *>
fn float[<4>] GalleryApp.clear_color(&self, Visuals* visuals) @dynamic => visuals.extreme_bg_color.to_normalized_gamma_f32();

<*
 The app's last call (Rust: dropping the boxed app): free the gallery while the context is alive (it uninstalls its
 stylesheet and frees its texture there), then the app. eframe does not touch the app after `on_exit`.
*>
fn void GalleryApp.on_exit(&self, Context* ctx) @dynamic
{
	self.gallery.free();
	self.last_hash.free(mem);
	alloc::free(self.allocator, self);
}

<* Create the app (Rust: `GalleryApp::new(cc)`), allocated with `allocator`; eframe owns it from here. *>
fn GalleryApp* new_app(Allocator allocator, eframe::CreationContext* cc)
{
	GalleryApp* app = alloc::new(allocator, GalleryApp, { .allocator = allocator });
	app.gallery.init(allocator);
	app.gallery.themes.selected = 1;   // Midnight (no theme folders: the embedded copies)
	return app;
}

<* Your handle to the web app from JavaScript (Rust: the docs' `#[wasm_bindgen] WebHandle`). *>
struct WebHandle
{
	eframe::WebRunner runner;
}

<* Install a panic hook and redirect log messages to `console.log` and friends (Rust: `WebHandle::new`). *>
fn WebHandle new_web_handle()
{
	web_logger::init(DEBUG);
	return { .runner = web_runner::new() };
}

<* Start the app on `<canvas id=canvas_id>` (Rust: `WebHandle::start`). *>
fn void? WebHandle.start(&self, String canvas_id)
{
	return self.runner.start(canvas_id, web_options::default_(),
		fn eframe::App?(eframe::CreationContext* cc, void* user) => new_app(mem, cc));
}

<* Shut down eframe and clean up resources (Rust: `WebHandle::destroy`). *>
fn void WebHandle.destroy(&self) => self.runner.destroy();

<* Has the app crashed (Rust: `WebHandle::has_panicked`)? *>
fn bool WebHandle.has_panicked(&self) => self.runner.has_panicked();

<* The panic message, if the app has panicked (Rust: `WebHandle::panic_message`). *>
fn String? WebHandle.panic_message(&self) => self.runner.panic_summary().message();

<* The panic callstack, if the app has panicked (Rust: `WebHandle::panic_callstack`). *>
fn String? WebHandle.panic_callstack(&self) => self.runner.panic_summary().callstack();

WebHandle handle;   // must outlive main: the browser drives the frames

<* Called once by egui.js: make the WebHandle and start the app on the page's canvas. *>
fn void main() @wasm("main")
{
	handle = new_web_handle();
	if (catch err = handle.start("the_canvas_id")) io::eprintfn("Could not start the app: %s", err);
}

<* JavaScript: shut the app down (`instance.exports.destroy()`). *>
fn void destroy() @wasm("destroy") => handle.destroy();

<* JavaScript: has the app crashed (`instance.exports.has_panicked()`)? *>
fn bool has_panicked() @wasm("has_panicked") => handle.has_panicked();
