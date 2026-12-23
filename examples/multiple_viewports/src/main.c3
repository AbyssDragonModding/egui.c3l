<*
 multiple_viewports: a port of egui's examples/multiple_viewports. The root window (320x240) has three checkboxes:
 "Show immediate child viewport" and "Show deferred child viewport" open a child viewport each (200x100), which
 eframe shows as a real OS window; closing a child window tells its ui (`ViewportInfo.close_requested`), which then
 stops showing it. "Embed all viewports" shows the children as egui Windows inside the root window instead.

   c3c run                                         (Vulkan on the native window, from this folder)
   c3c run -- --renderer vulkan|wgpu|glow          (the renderer; glow needs --backend glfw or sdl3)
   c3c run -- --backend native|glfw|sdl3           (the window backend)
   c3c run -- --immediate --deferred               (start with both child viewports shown)
   c3c run -- --frames 300                         (exit after 300 frames of the root viewport)
   c3c run -- --seconds 5                          (exit after 5 seconds; frames only run when needed)
   c3c run -- --debug                              (log the creation/destruction of child windows to stderr)

 Laid out like the eframe docs (https://docs.rs/eframe/latest/eframe/): `main` calls `eframe::run_native` with an
 AppCreator that allocates `MyApp` (Rust: `Box::<MyApp>::default()`), and `MyApp` implements `eframe::App`.
*>
module multiple_viewports;
import std::io, std::math @norecurse;
import eframe, eframe::native_options, egui, emath;

<* The app: which child viewports are shown (Rust: `MyApp`). *>
struct MyApp (eframe::App)
{
	<*
	 Immediate viewports are shown immediately, so passing state to/from them is easy.
	 The downside is that their painting is linked with the parent viewport:
	 if either needs repainting, they are both repainted.
	*>
	bool show_immediate_viewport;
	<*
	 Deferred viewports run independent of the parent viewport, which can save
	 CPU if only some of the viewports require repainting.
	 However, their ui runs later, so state is shared through a pointer (Rust: an `Arc<AtomicBool>`).
	*>
	bool show_deferred_viewport;
	long frame;          // root frames so far
	long max_frames;     // --frames N: close after N root frames (0 = run until closed)
	double max_seconds;  // --seconds S: close after S seconds, painting only when needed (0 = run until closed)
	bool debug;          // --debug: log child windows and, at exit, the number of root frames
	Allocator allocator; // the app was allocated with this; freed in `on_exit`
}

<* Nothing to persist (Rust: eframe without the "persistence" feature). *>
fn bool MyApp.persist_egui_memory(&self) @dynamic => false;

<* --debug: how many root frames ran (an idle app only repaints on input). Then free the app: eframe does not touch it after `on_exit`. *>
fn void MyApp.on_exit(&self, Context* ctx) @dynamic
{
	if (self.debug) io::eprintfn("multiple_viewports: %d root frames", self.frame);
	alloc::free(self.allocator, self);   // the app's last call (Rust: dropping the boxed app)
}

fn void MyApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	self.frame++;
	if (self.max_frames > 0)
	{
		ui.ctx.request_repaint();
		if (self.frame >= self.max_frames) frame.close();
	}
	if (self.max_seconds > 0)
	{
		double now = ui.input().time;
		if (now >= self.max_seconds) frame.close();
		ui.ctx.request_repaint_after(math::max(self.max_seconds - now, 0.0));
	}

	panel::central().show_inside(ui, fn (Ui* ui, void* data) {
		MyApp* app = data;
		ui.label("Hello from the root viewport");
		ui.checkbox(&app.show_immediate_viewport, "Show immediate child viewport");
		ui.checkbox(&app.show_deferred_viewport, "Show deferred child viewport");
		ui.add_space(16.0f);
		bool embedded = ui.ctx.embed_viewports();
		ui.checkbox(&embedded, "Embed all viewports");
		ui.ctx.set_embed_viewports(embedded);
	}, self);

	if (self.show_immediate_viewport)
	{
		ui.ctx.show_viewport_immediate(
			viewport_id::from_hash_of("immediate_viewport"),
			viewport_builder::default_().with_title("Immediate Viewport").with_inner_size({ 200, 100 }),
			fn (Ui* ui, ViewportClass class, void* data) {
				if (class == EMBEDDED_WINDOW)
				{
					ui.label("This viewport is embedded in the parent window, and cannot be moved outside of it.");
					return;
				}
				panel::central().show_inside(ui, fn (Ui* ui, void* data) {
					MyApp* app = data;
					ui.label("Hello from immediate viewport");
					if (ui.input().viewport().close_requested())
					{
						// Tell parent viewport that we should not show next frame:
						app.show_immediate_viewport = false;
					}
				}, data);
			}, self);
	}

	if (self.show_deferred_viewport)
	{
		ui.ctx.show_viewport_deferred(
			viewport_id::from_hash_of("deferred_viewport"),
			viewport_builder::default_().with_title("Deferred Viewport").with_inner_size({ 200, 100 }),
			fn (Ui* ui, ViewportClass class, void* data) {
				if (class == EMBEDDED_WINDOW)
				{
					ui.label("This viewport is embedded in the parent window, and cannot be moved outside of it.");
					return;
				}
				panel::central().show_inside(ui, fn (Ui* ui, void* data) {
					ui.label("Hello from deferred viewport");
					if (ui.input().viewport().close_requested())
					{
						// Tell parent to close us.
						*(bool*)data = false;
					}
				}, data);
			}, &self.show_deferred_viewport);
	}
}

module multiple_viewports::my_app;
import multiple_viewports, eframe;

<* Create the app from its starting state `start`, allocated with `allocator`; eframe owns it from here and its `on_exit` frees it. *>
fn MyApp* new(Allocator allocator, eframe::CreationContext* cc, MyApp* start)
{
	MyApp* app = alloc::new(allocator, MyApp, *start);
	app.allocator = allocator;
	return app;
}

module multiple_viewports;
import std::io, eframe, eframe::native_options, egui;

<* Parse the command line, then open the root window and run the app until it is closed (Rust: `main`). *>
fn int main(String[] args) @winmain
{
	MyApp start;   // the app's starting state, from the command line
	eframe::NativeOptions options = native_options::default_();
	options.viewport = viewport_builder::default_().with_inner_size({ 320, 240 });
	options.persist_window = false;
	options.renderer = VULKAN;
	options.window_backend = NATIVE;
	for (usz i = 1; i < args.len; i++)
	{
		switch (args[i])
		{
			case "--immediate": start.show_immediate_viewport = true;
			case "--deferred": start.show_deferred_viewport = true;
			case "--debug":
				eframe::log_viewport_windows = true;
				start.debug = true;
			case "--seconds":
				if (i + 1 < args.len) start.max_seconds = args[++i].to_double() ?? 0;
			case "--frames":
				if (i + 1 < args.len) start.max_frames = args[++i].to_long() ?? 0;
			case "--renderer":
				if (i + 1 >= args.len) break;
				switch (args[++i])
				{
					case "vulkan": options.renderer = VULKAN;
					case "wgpu": options.renderer = WGPU;
					case "glow": options.renderer = GLOW;
					default: io::eprintfn("unknown renderer '%s' (vulkan, wgpu or glow)", args[i]);
				}
			case "--backend":
				if (i + 1 >= args.len) break;
				switch (args[++i])
				{
					case "native": options.window_backend = NATIVE;
					case "glfw": options.window_backend = GLFW;
					case "sdl3": options.window_backend = SDL3;
					default: io::eprintfn("unknown window backend '%s' (native, glfw or sdl3)", args[i]);
				}
			default: io::eprintfn("unknown argument '%s'", args[i]);
		}
	}
	if (catch err = eframe::run_native("Multiple viewports", options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_app::new(mem, cc, user), &start))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
