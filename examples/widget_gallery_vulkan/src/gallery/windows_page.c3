<* The widget gallery's windows: the Window variants of "Show all windows". *>
module widget_gallery::windows_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

<* The contents of every Window variant: its name and a few widgets. *>
fn void window_body(Ui* ui, void* user) @private
{
	WindowCtx* w = user;
	ui.label(gallery_state::WINDOW_NAMES[w.index]);
	ui.checkbox(&w.state.checked, "Checkbox");
	ui.add(&&slider::new(&w.state.slider_f, 0.0f, 100.0f).text("Slider"));
	if (ui.button("Close this window").clicked()) w.state.window_open[w.index] = false;
}

<* The captures of a window's body. *>
struct WindowCtx @private
{
	GalleryState* state;
	usz index;
}

fn void GalleryState.windows_ui(&self, Context* ctx)
{
	WindowCtx[gallery_state::WINDOW_COUNT] w;
	foreach (i, &c : w) *c = { self, (usz)i };
	Rect screen = ctx.screen_rect();

	if (self.window_open[0])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[0]).open(&self.window_open[0]).resizable(true).default_size({ 260, 160 })
			.default_pos({ 220, 80 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				ui.add(&&label::new(gallery_state::LOREM).wrap());
			}, &w[0]);
	}
	if (self.window_open[1])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[1]).open(&self.window_open[1]).collapsible(true).default_open(false)
			.default_pos({ 240, 120 }).show(ctx, &window_body, &w[1]);
	}
	if (self.window_open[2])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[2]).open(&self.window_open[2]).anchor(emath::RIGHT_TOP, { -10, 10 })
			.show(ctx, &window_body, &w[2]);
	}
	if (self.window_open[3])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[3]).open(&self.window_open[3]).title_bar(false).default_pos({ 260, 300 })
			.show(ctx, &window_body, &w[3]);
	}
	if (self.window_open[4])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[4]).open(&self.window_open[4]).scroll(true).default_height(150).default_width(220)
			.default_pos({ 300, 160 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				for (int i = 0; i < 50; i++) ui.label(string::tformat("Scrolling line %d", i));
			}, &w[4]);
	}
	if (self.window_open[5])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[5]).open(&self.window_open[5]).constrain(true)
			.constrain_to(rect::from_min_size(screen.min + (Vec2){ 100, 100 }, screen.size() * 0.5f))
			.default_pos({ 120, 120 }).show(ctx, &window_body, &w[5]);
	}
	if (self.window_open[6])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[6]).open(&self.window_open[6]).fixed_size({ 220, 120 }).resizable(false)
			.default_pos({ 400, 260 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				ui.add(&&label::new(gallery_state::LOREM).wrap());
			}, &w[6]);
	}
	if (self.window_open[7])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[7]).open(&self.window_open[7]).movable(false).fixed_pos({ 500, 60 })
			.show(ctx, &window_body, &w[7]);
	}
	if (self.window_open[8])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[8]).open(&self.window_open[8]).auto_sized().default_pos({ 520, 320 })
			.show(ctx, &window_body, &w[8]);
	}
	if (self.window_open[9])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[9]).open(&self.window_open[9]).enabled(false).default_pos({ 560, 400 })
			.show(ctx, &window_body, &w[9]);
	}
	if (self.window_open[10])
	{
		Frame f = frame::window(&ctx.style).fill(color32::from_rgb(40, 20, 60)).stroke({ 2, color32::GOLD }).corner_radius(corner_radius::same(0));
		(void)window::new(gallery_state::WINDOW_NAMES[10]).open(&self.window_open[10]).frame(f).min_width(200).max_width(400)
			.default_pos({ 600, 120 }).show(ctx, &window_body, &w[10]);
	}
	if (self.window_open[11])
	{
		(void)window::new(gallery_state::WINDOW_NAMES[11]).open(&self.window_open[11]).default_pos({ 640, 200 })
			.title_bar_buttons(fn (Ui* ui, void* user) { ui.small_button("?").on_hover_text("A title-bar button"); })
			.drag_to_scroll(NEVER).show(ctx, &window_body, &w[11]);
	}
	if (self.show_area)
	{
		area::new(id::new("gallery_free_area")).default_pos({ 700, 500 }).movable(true).show(ctx, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			frame::popup(&ui.style).show(ui, fn (Ui* ui, void* user) {
				GalleryState* s = user;
				ui.label("A free-floating Area (drag me)");
				if (ui.button("Hide the area").clicked()) s.show_area = false;
			}, s);
		}, self);
	}
}
