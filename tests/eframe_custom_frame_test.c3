<*
 Headless tests of eframe::custom_frame (the egui-drawn window frame of an undecorated window):
 the window commands its title bar, edges, collapse ▼ and close button send, and its extra
 title-bar buttons (the ☀ / 🌙 theme switch).
*>
module custom_frame_test_support;
import egui, emath, ecolor, epaint, eframe, std::collections::list;

<* Runs frames of a Context with synthetic pointer input and collects the window commands. *>
struct FrameHarness
{
	Context ctx;
	RawInput raw;
	double time;
	List{ViewportCommand} commands;   // every command sent so far
	Rect theme_rect;                  // the theme button, as laid out last frame
	int contents_frames;              // frames in which the contents ran
}

fn void FrameHarness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 440, 600 });
	self.raw.pixels_per_point = 1.0f;
	self.raw.viewport.decorated = false;   // an undecorated OS window, like the window_* examples
	self.commands.init(mem);
}

fn void FrameHarness.free(&self)
{
	self.commands.free();
	self.raw.free(mem);
	self.ctx.free();
}

fn void frame_ui(Context* ctx, void* user)
{
	FrameHarness* h = user;
	eframe::custom_frame::new("🗄 Widget Gallery")
		.collapsible(true)
		.title_bar_buttons(fn (Ui* ui, void* user) {
			((FrameHarness*)user).theme_rect = egui::global_theme_preference_switch(ui).rect;
		}, h)
		.show(ctx, fn (Ui* ui, void* user) {
			((FrameHarness*)user).contents_frames++;
			ui.label("Contents");
		}, h);
}

fn void FrameHarness.frame(&self)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, &frame_ui, self);
	foreach (cmd : out.viewport_output.commands) self.commands.push(cmd);
	self.raw.clear_events(mem);
}

fn void FrameHarness.move_to(&self, Pos2 p) => self.raw.events.push(event::pointer_moved(p));
fn void FrameHarness.press(&self, Pos2 p) => self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
fn void FrameHarness.release(&self, Pos2 p) => self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));

<* Click at `p` over three frames (move, press, release). *>
fn void FrameHarness.click(&self, Pos2 p)
{
	self.move_to(p);
	self.frame();
	self.press(p);
	self.frame();
	self.release(p);
	self.frame();
}

<* The first command of `kind` sent since `from` (index into `commands`), or null. *>
fn ViewportCommand* FrameHarness.find(&self, ViewportCommandKind kind, sz from = 0)
{
	foreach (i, &cmd : self.commands)
	{
		if (i >= from && cmd.kind == kind) return cmd;
	}
	return null;
}

module eframe_custom_frame_test @test;
import egui, emath, eframe, custom_frame_test_support;

fn void drag_title_bar_starts_window_move()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	Pos2 p = { 120, 16 };   // on the title bar, away from its buttons
	h.move_to(p);
	h.frame();
	h.press(p);
	h.frame();
	for (int i = 1; i <= 4; i++)
	{
		h.move_to(p + (Vec2){ 4.0f * i, 0 });
		h.frame();
	}
	assert(h.find(START_DRAG) != null, "dragging the title bar sends START_DRAG");
	assert(h.find(BEGIN_RESIZE) == null);
	h.release(p);
	h.frame();
}

fn void press_on_edge_begins_resize()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	Pos2 corner = { 438, 598 };   // within RESIZE_MARGIN of the lower right corner
	h.move_to(corner);
	h.frame();
	h.press(corner);
	h.frame();
	ViewportCommand* cmd = h.find(BEGIN_RESIZE);
	assert(cmd != null, "pressing the window edge sends BEGIN_RESIZE");
	assert(cmd.resize_direction == SOUTH_EAST);
	h.release(corner);
	h.frame();

	sz n = h.commands.len();
	Pos2 left = { 2, 300 };
	h.move_to(left);
	h.frame();
	h.press(left);
	h.frame();
	cmd = h.find(BEGIN_RESIZE, n);
	assert(cmd != null && cmd.resize_direction == WEST);
	h.release(left);
	h.frame();
}

fn void double_click_title_bar_maximizes()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	Pos2 p = { 120, 16 };
	h.click(p);
	h.press(p);
	h.frame();
	h.release(p);
	h.frame();
	ViewportCommand* cmd = h.find(MAXIMIZED);
	assert(cmd != null && cmd.flag, "double-clicking the title bar maximizes");
}

fn void collapse_shrinks_to_title_bar_and_back()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	h.frame();
	assert(h.contents_frames == 2);
	float icon = h.ctx.style.spacing.icon_width;
	Pos2 arrow = { 1.0f + 8.0f + icon * 0.5f, 1.0f + eframe::TITLE_BAR_HEIGHT * 0.5f };
	h.click(arrow);
	ViewportCommand* cmd = h.find(INNER_SIZE);
	assert(cmd != null, "▼ resizes the window");
	assert(cmd.size.y == eframe::TITLE_BAR_HEIGHT + 2.0f, "to the title bar");
	assert(cmd.size.x == 440.0f, "keeping its width");
	assert(h.find(START_DRAG) == null, "clicking ▼ does not move the window");

	int before = h.contents_frames;
	h.frame();
	assert(h.contents_frames == before, "collapsed: no contents");

	sz n = h.commands.len();
	h.click(arrow);
	cmd = h.find(INNER_SIZE, n);
	assert(cmd != null && cmd.size.y == 600.0f, "expanding restores the height");
	h.frame();
	assert(h.contents_frames > before, "expanded: contents again");
}

fn void theme_button_in_title_bar()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	h.frame();
	assert(h.ctx.style.visuals.dark_mode);
	assert(h.theme_rect.is_positive(), "the theme button is laid out");
	assert(h.theme_rect.max.y <= eframe::TITLE_BAR_HEIGHT + 1.0f, "in the title bar");
	assert(h.theme_rect.min.x > 300.0f, "on the right, next to the window buttons");
	h.click(h.theme_rect.center());
	assert(!h.ctx.style.visuals.dark_mode, "☀ switches to light");
	assert(h.find(START_DRAG) == null && h.find(CLOSE) == null, "and sends no window command");
	h.frame();
	h.click(h.theme_rect.center());
	assert(h.ctx.style.visuals.dark_mode, "🌙 switches back to dark");
}

fn void close_button_closes()
{
	FrameHarness h;
	h.init();
	defer h.free();
	h.frame();
	h.frame();
	// The close button ❌ is the rightmost one, 8 points from the frame's right edge.
	Pos2 close = { 440.0f - 1.0f - 8.0f - 5.0f, 1.0f + eframe::TITLE_BAR_HEIGHT * 0.5f };
	h.click(close);
	assert(h.find(CLOSE) != null, "❌ sends CLOSE");
}
