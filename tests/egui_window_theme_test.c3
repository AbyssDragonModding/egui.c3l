<*
 Headless tests of `Window.title_bar_buttons` and `egui::global_theme_preference_switch`:
 the ☀ / 🌙 button in a window's title bar switches the theme.
*>
module egui_window_theme_test_support;
import egui, emath, ecolor, epaint, std::math @norecurse;

<* Runs frames of a Context with synthetic pointer input. *>
struct ThemeHarness
{
	Context ctx;
	RawInput raw;
	double time;
}

fn void ThemeHarness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void ThemeHarness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn void ThemeHarness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

<* Click at `p` over three frames (move, press, release). *>
fn void ThemeHarness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.raw.events.push(event::pointer_moved(p));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame(run_ui, user);
}

struct ThemeWindow
{
	bool open;
	Rect theme_rect;   // the theme button, as laid out last frame
	Rect window_rect;
}

fn void theme_window_ui(Context* ctx, void* user)
{
	ThemeWindow* t = user;
	t.window_rect = window::new("Gallery").open(&t.open).default_pos({ 100, 100 })
		.title_bar_buttons(fn (Ui* ui, void* user) {
			((ThemeWindow*)user).theme_rect = egui::global_theme_preference_switch(ui).rect;
		}, t)
		.show(ctx, fn (Ui* ui, void* user) { ui.label("Contents of the window"); }).response.rect ?? rect::NOTHING;
}

module egui_window_theme_test @test;
import egui, emath, egui_window_theme_test_support;

fn void title_bar_theme_button_switches_theme()
{
	ThemeHarness h;
	h.init();
	defer h.free();
	ThemeWindow t = { .open = true };
	h.frame(&egui_window_theme_test_support::theme_window_ui, &t);
	h.frame(&egui_window_theme_test_support::theme_window_ui, &t);   // the title bar is widened by last frame's buttons

	assert(h.ctx.style.visuals.dark_mode, "starts dark");
	assert(t.theme_rect.is_positive(), "the theme button is laid out");
	// In the title bar row, right of the title and left of the close button.
	assert(t.theme_rect.max.x < t.window_rect.max.x, "inside the window");
	assert(t.theme_rect.min.y < t.window_rect.min.y + 40.0f, "in the title bar");

	h.click(t.theme_rect.center(), &egui_window_theme_test_support::theme_window_ui, &t);
	assert(!h.ctx.style.visuals.dark_mode, "clicking ☀ switches to light");
	assert(t.open, "the theme button does not close the window");

	h.frame(&egui_window_theme_test_support::theme_window_ui, &t);
	h.click(t.theme_rect.center(), &egui_window_theme_test_support::theme_window_ui, &t);
	assert(h.ctx.style.visuals.dark_mode, "clicking 🌙 switches back to dark");
}

fn void title_bar_buttons_keep_close_button()
{
	ThemeHarness h;
	h.init();
	defer h.free();
	ThemeWindow t = { .open = true };
	h.frame(&egui_window_theme_test_support::theme_window_ui, &t);
	h.frame(&egui_window_theme_test_support::theme_window_ui, &t);
	// The close button ✕ is the rightmost icon of the title bar, right of the theme button.
	float icon = h.ctx.style.spacing.icon_width;
	Pos2 close = { t.window_rect.max.x - h.ctx.style.spacing.window_margin.right - icon * 0.5f, t.theme_rect.center().y };
	assert(close.x > t.theme_rect.max.x, "close button right of the theme button");
	h.click(close, &egui_window_theme_test_support::theme_window_ui, &t);
	assert(!t.open, "✕ still closes the window");
	assert(h.ctx.style.visuals.dark_mode, "✕ does not switch the theme");
}
