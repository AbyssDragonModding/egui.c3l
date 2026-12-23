<*
 counter_web: a minimal eframe app, a counter, in eframe's egui-drawn window frame (drawn inside the canvas) in a web browser (eframe::WebRunner + egui_web; WebGPU, or WebGL2
 when WebGPU is not available).
 Laid out like the web usage of the eframe docs (https://docs.rs/eframe/latest/eframe/): a `WebHandle` owns the
 `eframe::WebRunner`; `main` (called by egui.js) makes one and starts it on the canvas with an AppCreator that builds
 `MyEguiApp`. JavaScript can also call the exported `destroy` and `has_panicked`.

   ./build.ps1 or ./build.sh   (from this folder: c3c build + assemble dist/)
   then serve dist/ with any static file server and open it.
*>
module counter_web;
import egui, eframe, emath;

<* The title drawn in the window's title bar. *>
const String TITLE = "Counter";

<*
 The counter's look, written with the styling framework (a C3 extension): a dark theme with pill-shaped buttons
 (only inside the `.counter` scope, so the title bar's buttons keep their look),
 a large count and a purple accent on Reset.
*>
const String STYLE = `
@theme "Counter";
@base dark;
@visuals { panel-fill: #141622; window-fill: #141622; extreme-bg: #0d0f18; }
.counter .title label { font-size: 22; font-weight: bold; color: #9aa3c7; }
.counter .count label { font-size: 36; font-weight: bold; color: #f4f5fb; }
.counter button {
	border-radius: 999;
	padding: 8 20;
	min-height: 40;
	font-size: 18;
	background: #252a3d;
	border: 1 rgba(255, 255, 255, 0.06);
	color: #e6e8f2;
	transition: 140ms ease-out;
}
.counter button:hover { background: #2f3550; box-shadow: 0 4 14 0 rgba(0, 0, 0, 0.35); }
.counter button:active { background: #1f2333; box-shadow: none; }
.counter button.round { min-width: 48; padding: 8 0; font-size: 22; }
.counter button.accent { background: linear-gradient(90deg, #7c3aed, #6366f1); border: 0; color: #ffffff; min-width: 120; }
.counter button.accent:hover { background: linear-gradient(90deg, #8b5cf6, #818cf8); box-shadow: 0 6 18 0 rgba(124, 58, 237, 0.45); }
`;

<* The app: one number and two buttons. *>
struct MyEguiApp (eframe::App)
{
	Allocator allocator;   // the app was allocated with this; `on_exit` frees it
	int counter;
	Vec2 size;            // the counter's size, measured while drawing it, to center it
	float row_width;      // the width of the - 0 + row, measured the same way
	StyleSheet sheet;     // the parsed STYLE; installed in the context while the app runs
}

<*
 Show the frame's UI inside eframe's egui-drawn window frame: rounded corners, a centered title and minimize /
 maximize / close (Rust: `App::ui` with the `custom_window_frame` example's frame).
*>
fn void MyEguiApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	eframe::custom_frame::new(TITLE).show(ui.ctx, fn (Ui* ui, void* user) {
		// A central panel fills the window below the title bar; the counter sits in its middle.
		central_panel::no_frame().show_inside(ui, fn (Ui* ui, void* user) {
			MyEguiApp* app = user;
			// Lay the counter out in a rect of its own size, centered in the panel. The size is measured as it is
			// drawn; when it changes (the first frame, a wider number) egui discards the pass and lays it out again.
			Rect centered = rect::from_center_size(ui.max_rect().center(), app.size);
			InnerResponse inner = ui.scope_builder(ui_builder::new().max_rect(centered).layout(layout::top_down(CENTER)).with_class("counter"), fn (Ui* ui, void* user) {
				MyEguiApp* app = user;
				// Measure the natural size: the rect is only as wide as last frame's content, so don't wrap to it.
				ui.style_mut().wrap_mode = EXTEND;
				ui.style_mut().has_wrap_mode = true;
				ui.@with_class("title"; Ui* title) { title.heading("Counter"); };
				// The buttons' row is centered the same way: allocated at its measured width, which the
				// top-down centered layout places in the middle.
				InnerResponse row = ui.allocate_ui_with_layout({ app.row_width, ui.style.spacing.interact_size.y }, layout::left_to_right(CENTER), fn (Ui* ui, void* user) {
					MyEguiApp* app = user;
					if (ui.add(&&button::new("-").class("round")).clicked()) app.counter--;
					ui.@with_class("count"; Ui* count) { count.labelf("%d", app.counter); };
					if (ui.add(&&button::new("+").class("round")).clicked()) app.counter++;
				}, app);
				if (row.response.rect.width() != app.row_width)
				{
					app.row_width = row.response.rect.width();
					ui.ctx.request_discard("center the counter's buttons");
				}
				ui.add_space(4);
				if (ui.add(&&button::new("Reset").class("accent")).clicked()) app.counter = 0;
			}, app);
			Vec2 size = inner.response.rect.size();
			if (size != app.size)
			{
				app.size = size;
				ui.ctx.request_discard("center the counter");
			}
		}, user);
	}, self);
}

<* On the web the frame is drawn inside the canvas: fill the canvas around it. *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => visuals.extreme_bg_color.to_normalized_gamma_f32();

<* The app's last call (Rust: dropping the boxed app): free it. eframe does not touch the app after `on_exit`. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	ctx.set_style_sheet(null);   // the context borrows the sheet: uninstall it before freeing it
	self.sheet.free();
	alloc::free(self.allocator, self);
}

module counter_web::my_egui_app;
import counter_web, eframe, egui, std::io;

<*
 Create the app (Rust: `MyEguiApp::new(cc)`), allocated with `allocator`; eframe owns it from here.
 Customize egui here with `cc.egui_ctx`; restore app state using `cc.storage`.
*>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, { .allocator = allocator });
	StyleParseError err;
	if (try sheet = style_sheet::parse(allocator, counter_web::STYLE, &err))
	{
		app.sheet = sheet;
		cc.egui_ctx.use_theme(&app.sheet);   // its dark visuals plus the rules above
	}
	else
	{
		io::eprintfn("STYLE: %s", err);   // keep egui's default look
	}
	return app;
}

module counter_web;
import std::io, eframe, eframe::web_options, eframe::web::web_logger, eframe::web_runner;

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
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc));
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
