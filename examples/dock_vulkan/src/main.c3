<*
 dock_vulkan: egui_dock in a minimal eframe app, rendered with Vulkan (egui_vulkan) on the native window
 (egui_win32 / egui_x11 / egui_cocoa), in eframe's egui-drawn window frame.

 Drag a tab by its title to an edge of a pane to split it, onto another tab bar to tab them together, or outside the
 dock to make it a floating window. Drag the lines between panes to resize them; right-click a tab for its menu.
 The layout is saved on exit and restored on the next start (eframe storage).

 "Windows can leave the main window" (on the Info tab, or `--windows-leave-bounds`) turns on
 `DockArea.windows_leave_bounds` (a C3 extension): a floating window dragged past the edge of the main window becomes
 an OS window of its own (eframe shows immediate viewports as real windows with the Vulkan renderer), which you move
 and resize like the egui window, drag back in to embed it again, or dock by dragging it over the dock.

   c3c run                                   (from this folder; needs VULKAN_SDK set)
   c3c run -- --windows-leave-bounds         (start with the option on)
*>
module dock_vulkan;
import egui, ecolor, epaint, eframe, egui_dock, egui_dock::dock_state;

<* The title drawn in the window's title bar. *>
const String TITLE = "Dock (Vulkan)";

<*
 The demo's "Latte" theme, written with the styling framework (a C3 extension): a light, warm look with cream panels
 and terracotta / amber accents. The `.tab` rules cover the widgets inside the tabs (a style scope, so the title bar's
 buttons keep their look); the `dock_*` rules theme egui_dock itself: the tab bars, the tabs (top-rounded, per
 corner), the tab bodies and the separators. `latte_dock_style` only sets what a rule can't (the dock's outer border).
*>
const String STYLE = `
@theme "Latte";
@base light;
@visuals { panel-fill: #f4eee6; window-fill: #fbf8f3; extreme-bg: #ffffff; selection-bg: #f6d2b4; selection-stroke: 1 #c2410c; hyperlink-color: #c2410c; }
.tab label { color: #4a3b2f; }
.tab .title label { font-size: 22; font-weight: bold; color: #9a3412; }
.tab .muted label { color: #8a7866; }
.tab button {
	border-radius: 8;
	padding: 5 16;
	min-height: 30;
	background: #c2410c;
	color: #ffffff;
	border: 0;
	box-shadow: 0 2 6 0 rgba(194, 65, 12, 0.25);
	transition: 150ms ease-out;
}
.tab button:hover { background: #ea580c; box-shadow: 0 4 12 0 rgba(234, 88, 12, 0.35); }
.tab button:active { background: #9a3412; box-shadow: none; }
.tab slider { accent-color: #c2410c; }
.tab text_edit { border-radius: 8; background: #ffffff; border: 1 #e3d5c3; padding: 6 8; }
.tab text_edit:focus { outline: 2 #f59e0b; outline-offset: 1; border: 1 #c2410c; }
.tab .log label { font-family: monospace; font-size: 12; color: #7c6a58; }

/* egui_dock: sand tab bars, paper tabs and bodies, terracotta for the active tab. */
dock_tab_bar { background: linear-gradient(to bottom, #efe7dc, #e8ded1); border-bottom: 1 #d9c9b6; border-radius: 0; }
dock_tab {
	background: #ebe2d6;
	color: #7c6a58;
	border-color: #ebe2d6;
	border-radius: 8 8 0 0;
	padding: 5 14;
	transition: 120ms ease-out;
}
dock_tab:hover, dock_tab:focus { background: #f3e8da; color: #4a3b2f; border-color: #d9c9b6; }
dock_tab:selected { background: #fbf8f3; color: #9a3412; border-color: #d9c9b6; font-weight: bold; }
dock_tab:selected:focus { color: #c2410c; border-color: #c2410c; }
dock_tab_body { background: #fbf8f3; border: 1 #d9c9b6; }
dock_separator { background: #e3d5c3; }
dock_separator:hover { background: #f59e0b; }
dock_separator:active { background: #c2410c; }
dock_button.close:hover { color: #9a3412; background: #f3e8da; }
`;

<* A color from its `#rrggbb` hex value, opaque. *>
macro Color32 @rgb(uint hex) => { (char)(hex >> 16), (char)(hex >> 8), (char)hex, 255 };

<*
 egui_dock's look for the Latte theme, beyond the `dock_*` rules of STYLE: the border around the dock, which no
 rule covers. The tabs, bars, bodies and separators come from the stylesheet (`Style.apply_style_sheet`).
*>
fn egui_dock::Style latte_dock_style(egui::Style* base)
{
	egui_dock::Style s = egui_dock::style::from_egui(base);
	s.main_surface_border_stroke = { 1.0f, @rgb(0xd9c9b6) };
	return s;
}

<* The eframe storage key of the dock layout. *>
const String DOCK_KEY = "dock";

<* The tabs. *>
enum DemoTab : char
{
	INFO,
	WIDGETS,
	NOTES,
	LOG,
}

<* Tab titles, by `DemoTab`. *>
const String[*] TAB_TITLES = { "Info", "Widgets", "Notes", "Log" };

<* Draws each tab (Rust: `impl TabViewer for ...`); it also holds the tabs' state. *>
struct DemoViewer (TabViewer{DemoTab})
{
	int counter;
	float value;
	DString notes;
	<* `DockArea.windows_leave_bounds`: floating windows can leave the main window (the Info tab's checkbox). *>
	bool windows_leave_bounds;
}

fn Id DemoViewer.id(&self, DemoTab* tab) @dynamic => egui::id::from_int((ulong)tab.ordinal + 1);
fn WidgetText DemoViewer.title(&self, DemoTab* tab) @dynamic => widget_text::from_str(TAB_TITLES[tab.ordinal]);
fn void DemoViewer.ui(&self, Ui* ui, DemoTab* tab) @dynamic
{
	// Everything in a tab is in the `.tab` style scope (see STYLE).
	ui.@with_class("tab"; Ui* tui) {
		switch (*tab)
		{
			case INFO:
				tui.@with_class("title"; Ui* t) { t.heading("egui_dock"); };
				tui.label("Drag a tab by its title:");
				tui.label("  to an edge of a pane to split it,");
				tui.label("  onto a tab bar to group it,");
				tui.label("  outside the dock to float it.");
				tui.add_space(6);
				tui.@with_class("muted"; Ui* m) { m.label("Drag a floating window by its header to dock it again."); };
					tui.add_space(6);
					tui.checkbox(&self.windows_leave_bounds, "Windows can leave the main window");
			case WIDGETS:
				if (tui.button("Click me").clicked()) self.counter++;
				tui.labelf("Clicked %d times", self.counter);
				tui.add(&&slider::new(&self.value, 0.0f, 100.0f).text("Value"));
			case NOTES:
				tui.add(&&text_edit::multiline(&self.notes).hint_text("Notes"));
			case LOG:
				tui.@with_class("log"; Ui* l) {
					for (int i = 0; i < 20; i++) l.labelf("[%02d:%02d] Log line %d", 9 + i * 7 / 60, i * 7 % 60, i + 1);
				};
		}
	};
}

<* The app: the dock layout and the tabs' state. *>
struct MyEguiApp (eframe::App)
{
	Allocator allocator;   // the app and its memory come from here; `on_exit` frees them
	DockState{DemoTab} dock;
	DemoViewer viewer;
	StyleSheet sheet;              // the parsed STYLE, installed in the context while the app runs
	egui_dock::Style dock_style;   // egui_dock's tab look for the theme
}

<* Show the dock inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void MyEguiApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	eframe::custom_frame::new(TITLE).show(ui.ctx, fn (Ui* ui, void* user) {
		MyEguiApp* app = user;
		dock_area::new{DemoTab}(&app.dock)
			.style(app.dock_style)
			.windows_leave_bounds(app.viewer.windows_leave_bounds)
			.show_inside(ui, &app.viewer);
	}, self);
}

<* Save the layout (Rust: `App::save`). *>
fn void MyEguiApp.save(&self, eframe::Storage storage) @dynamic => storage.set_string(DOCK_KEY, self.dock.to_text(tmem));

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call (Rust: dropping the boxed app): free its memory, then the app. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	ctx.set_style_sheet(null);   // the context borrows the sheet: uninstall it before freeing it
	self.sheet.free();
	self.dock.free();
	self.viewer.notes.free();
	alloc::free(self.allocator, self);
}

module dock_vulkan::my_egui_app;
import dock_vulkan, eframe, egui, egui_dock, egui_dock::dock_state, std::io;

<* The first-start layout: Info | Widgets over Notes + Log. *>
fn DockState{DemoTab} default_layout(Allocator allocator)
{
	DockState{DemoTab} dock = dock_state::new{DemoTab}(allocator, { INFO });
	NodeIndex[2] n = dock.main_surface().split_right(node_index::root(), 0.4f, { WIDGETS });
	dock.main_surface().split_below(n[1], 0.5f, { NOTES, LOG });
	return dock;
}

<*
 Create the app (Rust: `MyEguiApp::new(cc)`), restoring the saved layout if there is one; `windows_leave_bounds`
 starts with the "Windows can leave the main window" option on.
*>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc, bool windows_leave_bounds = false)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, { .allocator = allocator, .viewer.value = 50.0f });
	app.viewer.windows_leave_bounds = windows_leave_bounds;
	app.viewer.notes.init(allocator);
	StyleParseError err;
	if (try sheet = style_sheet::parse(allocator, dock_vulkan::STYLE, &err))
	{
		app.sheet = sheet;
		cc.egui_ctx.use_theme(&app.sheet);   // its light visuals plus the rules above
	}
	else
	{
		io::eprintfn("STYLE: %s", err);   // keep egui's default look
	}
	app.dock_style = dock_vulkan::latte_dock_style(&cc.egui_ctx.style);
	if (cc.storage)
	{
		if (try text = cc.storage.get_string(dock_vulkan::DOCK_KEY))
		{
			if (try dock = dock_state::from_text{DemoTab}(allocator, text))
			{
				app.dock = dock;
				return app;
			}
		}
	}
	app.dock = default_layout(allocator);
	return app;
}

module dock_vulkan;
import std::io, eframe, eframe::native_options;

<* `--windows-leave-bounds` on the command line (read by the AppCreator). *>
bool start_windows_leave_bounds;

fn int main(String[] args) @winmain
{
	foreach (arg : args) if (arg == "--windows-leave-bounds") start_windows_leave_bounds = true;
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 720, 480 })
		.with_min_inner_size({ 320, eframe::TITLE_BAR_HEIGHT + 2 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.renderer_fallback = false;   // Vulkan only
	if (catch err = eframe::run_native(TITLE, native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc, dock_vulkan::start_windows_leave_bounds)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
