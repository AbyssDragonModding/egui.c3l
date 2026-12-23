<*
 counter_gfx_vulkan: a minimal eframe app, a counter, in eframe's egui-drawn window frame (rounded corners, a title bar
 with minimize / maximize / close; drag it to move the window, its edges to resize it), rendered with Vulkan (egui_vulkan) on a std::gfx window (egui_gfx, the C3 standard library's window module).
 Laid out like the eframe docs (https://docs.rs/eframe/latest/eframe/): `main` calls `eframe::run_native` with an
 AppCreator that builds `MyEguiApp`, and `MyEguiApp` implements `eframe::App`.

   c3c run    (from this folder)
*>
module counter_gfx_vulkan;
import egui, eframe, emath;

<* The title drawn in the window's title bar. *>
const String TITLE = "Counter (Vulkan, std::gfx)";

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

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call (Rust: dropping the boxed app): free it. eframe does not touch the app after `on_exit`. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	ctx.set_style_sheet(null);   // the context borrows the sheet: uninstall it before freeing it
	self.sheet.free();
	alloc::free(self.allocator, self);
}

module counter_gfx_vulkan::my_egui_app;
import counter_gfx_vulkan, eframe, egui, std::io;

<*
 Create the app (Rust: `MyEguiApp::new(cc)`), allocated with `allocator`; eframe owns it from here.
 Customize egui here with `cc.egui_ctx`; restore app state using `cc.storage`.
*>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, { .allocator = allocator });
	StyleParseError err;
	if (try sheet = style_sheet::parse(allocator, counter_gfx_vulkan::STYLE, &err))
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

module counter_gfx_vulkan;
import std::io, eframe, eframe::native_options;

fn int main() @winmain
{
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 420, 300 })
		.with_min_inner_size({ 240, eframe::TITLE_BAR_HEIGHT + 2 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.window_backend = GFX;
	native_options.renderer_fallback = false;   // show this renderer, or fail
	if (catch err = eframe::run_native("Counter (Vulkan, std::gfx)", native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
