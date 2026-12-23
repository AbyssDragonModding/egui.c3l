<*
 widgets_vulkan: the common egui widgets in one eframe app, in eframe's egui-drawn window frame, rendered with Vulkan
 (egui_vulkan) on the native window (egui_win32 / egui_x11 / egui_cocoa).
 Laid out like the eframe docs (https://docs.rs/eframe/latest/eframe/): `main` calls `eframe::run_native` with an
 AppCreator that builds `MyEguiApp`, and `MyEguiApp` implements `eframe::App`.

   c3c run    (from this folder; needs VULKAN_SDK set)
*>
module widgets_vulkan;
import egui, ecolor, eframe;

<* The choices of the radio buttons and the combo box. *>
enum Choice : int
{
	FIRST,
	SECOND,
	THIRD,
}

<* Display names of `Choice`. *>
const String[*] CHOICE_NAMES = { "First", "Second", "Third" };

<* The app: the state the widgets edit. *>
struct MyEguiApp (eframe::App)
{
	Allocator allocator;   // the app and its memory come from here; `on_exit` frees them
	DString name;
	bool checked;
	Choice choice;
	float value;
	Color32 color;
}

<* Show the widgets inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void MyEguiApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	eframe::custom_frame::new("Widgets (Vulkan)").show(ui.ctx, fn (Ui* ui, void* user) {
		MyEguiApp* app = user;
		ui.heading("egui widgets");
		ui.label("A label");
		ui.add(&&text_edit::singleline(&app.name).hint_text("Your name"));
		if (ui.button("Button").clicked()) app.checked = !app.checked;
		ui.checkbox(&app.checked, "Checkbox");
		ui.horizontal(fn (Ui* ui, void* user) {
			MyEguiApp* app = user;
			ui.radio_value(&app.choice, Choice.FIRST, "First");
			ui.radio_value(&app.choice, Choice.SECOND, "Second");
			ui.radio_value(&app.choice, Choice.THIRD, "Third");
		}, app);
		combo_box::from_label("Combo box").selected_text(CHOICE_NAMES[app.choice.ordinal]).show_ui(ui, fn (Ui* ui, void* user) {
			MyEguiApp* app = user;
			ui.selectable_value(&app.choice, Choice.FIRST, "First");
			ui.selectable_value(&app.choice, Choice.SECOND, "Second");
			ui.selectable_value(&app.choice, Choice.THIRD, "Third");
		}, app);
		ui.add(&&slider::new(&app.value, 0.0f, 100.0f).text("Slider"));
		ui.add(&&drag_value::new(&app.value).speed(0.5));
		ui.add(&&progress_bar::new(app.value / 100.0f).show_percentage());
		ui.color_edit_button_srgba(&app.color);
		ui.separator();
		ui.collapsing("Collapsing header", fn (Ui* ui, void* user) {
			ui.label("Hidden until opened");
		});
		ui.hyperlink("https://github.com/emilk/egui");
	}, self);
}

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call (Rust: dropping the boxed app): free its memory, then the app. eframe does not touch it after `on_exit`. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	self.name.free();
	alloc::free(self.allocator, self);
}

module widgets_vulkan::my_egui_app;
import widgets_vulkan, ecolor, eframe;

<* Create the app (Rust: `MyEguiApp::new(cc)`), allocated with `allocator`; eframe owns it from here. *>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, {
		.allocator = allocator,
		.value = 42.0f,
		.color = color32::LIGHT_BLUE,
	});
	app.name.init(allocator);
	return app;
}

module widgets_vulkan;
import std::io, eframe, eframe::native_options;

fn int main() @winmain
{
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 360, 420 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.renderer_fallback = false;   // Vulkan only
	if (catch err = eframe::run_native("Widgets (Vulkan)", native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
