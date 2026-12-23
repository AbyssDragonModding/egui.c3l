<*
 styling_vulkan: the widget styling framework (a C3 extension of egui) in an eframe app, in eframe's egui-drawn
 window frame, rendered with Vulkan (egui_vulkan) on the native window.

 Shows the built-in themes (Light, Dark, Aurora, Sunset), switchable from the title bar; classed buttons
 (`button.primary`, `.danger button`, `button.pill`, `button.ghost`); a gradient card with a drop shadow; hover and
 press transitions; and the stylesheet of the current theme as text. A file `theme.css` in the working folder, if
 there is one, is loaded as one more theme and reloaded whenever it changes. The environment variable
 STYLING_THEME picks the first theme (e.g. `STYLING_THEME=Sunset`).

   c3c run    (from this folder; needs VULKAN_SDK set)
*>
module styling_vulkan;
import egui, ecolor, eframe, std::io;

<* Rules added to every theme: the demo's own classes. *>
const String DEMO_RULES = `
button.pill { border-radius: 14; padding: 4 18; }
button.ghost { background: transparent; border: 1 rgba(128, 128, 128, 0.7); box-shadow: none; }
button.ghost:hover { background: rgba(128, 128, 128, 0.25); }
button.slow { transition: 700ms ease-in-out; }
button.slow:hover { background: linear-gradient(90deg, #22c55e, #14b8a6); border-radius: 16; color: #ffffff; box-shadow: 0 6 16 0 rgba(20, 184, 166, 0.5); }
button.slow:active { box-shadow: inset 0 3 6 0 rgba(0, 0, 0, 0.45); }
frame.card {
	background: linear-gradient(135deg, #7c3aed, #db2777);
	border-radius: 12;
	padding: 12;
	border: 1 rgba(255, 255, 255, 0.25);
	box-shadow: 0 8 20 0 rgba(0, 0, 0, 0.35), inset 0 1 0 0 rgba(255, 255, 255, 0.3);
}
.card label { color: #ffffff; }
.card button { background: rgba(255, 255, 255, 0.18); border: 1 rgba(255, 255, 255, 0.45); color: #ffffff; border-radius: 8; }
.card button:hover { background: rgba(255, 255, 255, 0.32); }
`;

<* The app: the themes and the state the widgets edit. *>
struct StylingApp (eframe::App)
{
	Allocator allocator;   // the app and its memory come from here; `on_exit` frees them
	ThemeLibrary themes;
	sz theme;
	bool checked;
	bool toggled;
	float value;
	int clicks;
	DString name;
}

<* Show the demo inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void StylingApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	if (self.themes.poll_reload(ui.ctx)) io::printfn("theme reloaded");
	eframe::custom_frame::new("Styling")
		.title_bar_buttons(fn (Ui* ui, void* user) {
			StylingApp* app = user;
			// Right to left: the theme picker sits left of the window buttons.
			ui.style.override_text_style = BODY;
			combo_box::from_id_salt("theme").selected_text(app.themes.name(app.theme)).width(90).show_ui(ui, fn (Ui* ui, void* user) {
				StylingApp* app = user;
				for (sz i = 0; i < app.themes.len(); i++)
				{
					if (ui.add(&&button::selectable(app.theme == i, app.themes.name(i))).clicked()) app.select(ui.ctx, i);
				}
			}, app);
		}, self)
		.show(ui.ctx, fn (Ui* ui, void* user) {
			StylingApp* app = user;
			app.contents(ui);
		}, self);
}

<* Switch to theme `i`. *>
fn void StylingApp.select(&self, Context* ctx, sz i)
{
	self.theme = i;
	self.themes.select(ctx, i);
}

<* The demo's widgets. *>
fn void StylingApp.contents(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		StylingApp* app = user;
		for (sz i = 0; i < app.themes.len(); i++)
		{
			if (ui.add(&&button::selectable(app.theme == i, app.themes.name(i))).clicked()) app.select(ui.ctx, i);
		}
	}, self);
	ui.separator();
	ui.label("Classed buttons (hover and press them):");
	ui.horizontal(fn (Ui* ui, void* user) {
		StylingApp* app = user;
		if (ui.add(&&button::new("Primary").class("primary")).clicked()) app.clicks++;
		if (ui.add(&&button::new("Pill").class("pill")).clicked()) app.clicks++;
		if (ui.add(&&button::new("Ghost").class("ghost")).clicked()) app.clicks++;
		if (ui.add(&&button::new("Slow").class("slow")).clicked()) app.clicks++;
		ui.@with_class("danger"; Ui* d) {
			if (d.button("Danger").clicked()) app.clicks = 0;
		};
	}, self);
	ui.label(ui.ctx.format("Clicks: %d", self.clicks));
	ui.add_space(6);
	ui.@with_class("card"; Ui* c) {
		frame::new().show(c, fn (Ui* ui, void* user) {
			StylingApp* app = user;
			ui.heading("A gradient card");
			ui.label("A frame with the class `card`: gradient, border, drop and inset shadows.");
			ui.horizontal(fn (Ui* ui, void* user) {
				ui.button("Accept");
				ui.button("Later");
			}, app);
		}, self);
	};
	ui.add_space(6);
	ui.add(&&text_edit::singleline(&self.name).hint_text("Focus me for the focus ring"));
	ui.horizontal(fn (Ui* ui, void* user) {
		StylingApp* app = user;
		ui.checkbox(&app.checked, "Checkbox");
		ui.toggle(&app.toggled);
		ui.label("Toggle");
	}, self);
	ui.add(&&slider::new(&self.value, 0.0f, 100.0f).text("Slider"));
	ui.add(&&progress_bar::new(self.value / 100.0f).show_percentage());
	ui.collapsing("The theme as a stylesheet", fn (Ui* ui, void* user) {
		StylingApp* app = user;
		StyleEngine* engine = ui.ctx.style_engine();
		if (engine) ui.label(ui.ctx.format("%d rules, cache %d hits / %d misses", app.themes.get(app.theme).rule_count(), engine.cache_hits, engine.cache_misses));
		if (app.themes.has_error) ui.colored_label(color32::RED, ui.ctx.format("%s", app.themes.last_error));
		String text = app.themes.get(app.theme).to_text(ui.frame_mem());
		scroll_area::vertical().max_height(160).show(ui, fn (Ui* ui, void* user) {
			ui.code(*(String*)user);
		}, &text);
	}, self);
}

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] StylingApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call: uninstall the theme, free the themes and the app. *>
fn void StylingApp.on_exit(&self, Context* ctx) @dynamic
{
	ctx.set_style_sheet(null);
	self.themes.free();
	self.name.free();
	alloc::free(self.allocator, self);
}

module styling_vulkan::styling_app;
import styling_vulkan, egui, ecolor, eframe, std::io, std::io::file, std::os::env;

<* Create the app with the built-in themes (plus `theme.css`, if there is one), allocated with `allocator`. *>
fn StylingApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	StylingApp* app = alloc::new(allocator, StylingApp, { .allocator = allocator, .value = 64.0f, .toggled = true });
	app.name.init(allocator);
	app.themes.init(allocator);
	app.themes.add_builtin();
	if (file::exists("theme.css"))
	{
		StyleParseError err;
		if (catch app.themes.add_file("theme.css", &err)) io::eprintfn("theme.css: %s", err);
	}
	for (sz i = 0; i < app.themes.len(); i++)
	{
		StyleParseError err;
		if (catch app.themes.get(i).add_rules(styling_vulkan::DEMO_RULES, &err)) io::eprintfn("demo rules: %s", err);
	}
	// Aurora, or the theme named by the environment variable STYLING_THEME.
	sz first = 2;
	if (try name = env::tget_var("STYLING_THEME")) first = app.themes.find(name) ?? first;
	app.select(cc.egui_ctx, first);
	return app;
}

module styling_vulkan;
import std::io, eframe, eframe::native_options;

fn int main() @winmain
{
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 500, 600 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.renderer_fallback = false;   // Vulkan only
	if (catch err = eframe::run_native("Styling (Vulkan)", native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => styling_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
