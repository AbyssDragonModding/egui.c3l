module egui_containers_window_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// ---------------------------------------------------------------------------
// Harness

struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
}

fn void Harness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.frame(&self, ContextFn run_ui = null, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui ? run_ui : fn (Context* ctx, void* user) {}, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}

fn void Harness.press(&self, Pos2 p)
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
}

fn void Harness.release(&self)
{
	self.raw.events.push(event::pointer_button(self.pointer, PRIMARY, false, {}));
}

<* Press at `from`, move to `to`, release, with frames in between. *>
fn void Harness.drag(&self, Pos2 from, Pos2 to, ContextFn f, void* user)
{
	self.press(from);
	self.frame(f, user);
	self.move_to(to);
	self.frame(f, user);
	self.release();
	self.frame(f, user);
	self.frame(f, user);
}

// ---------------------------------------------------------------------------
// Resize

fn void resize_builders() @test
{
	Resize r = resize::new().default_size({ 100, 50 }).min_width(20).max_height(80).id_salt("r");
	assert(r.default_size_ == (Vec2){ 100, 50 });
	assert(r.min_size_.x == 20 && r.max_size_.y == 80);
	assert(r.is_resizable() == vec2b::TRUE);
	assert(r.resizable(false).is_resizable() == vec2b::FALSE);
	assert(r.resizable((Vec2b){ true, false }).is_resizable() == (Vec2b){ true, false });
	Resize f = r.fixed_size({ 30, 40 });
	assert(f.min_size_ == (Vec2){ 30, 40 } && f.max_size_ == (Vec2){ 30, 40 } && !f.is_resizable().any_());
	Resize a = r.auto_sized();
	assert(a.min_size_ == vec2::ZERO && !a.is_resizable().any_());
}

struct ResizeTest
{
	Rect after;  // a widget added after the Resize
	Vec2 inner_size;  // the size the contents saw
}

fn void resize_takes_its_default_size() @test
{
	Harness h;
	h.init();
	defer h.free();
	ResizeTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			ResizeTest* t = user;
			resize::new().default_size({ 200, 100 }).show(ui, fn (Ui* ui, void* user) {
				ResizeTest* t = user;
				t.inner_size = ui.max_rect().size();
				ui.label("x");
			}, t);
			t.after = ui.label("after").rect;
		}, user);
	};
	h.frame(f, &t);
	h.frame(f, &t);
	assert(t.inner_size == (Vec2){ 200, 100 }, "contents rect %s", t.inner_size);
	// central panel inner margin 8, then 100 high + item spacing
	assert(t.after.min.y >= 8 + 100, "next widget below the resize area: %s", t.after);
}

fn void resize_drag_corner() @test
{
	Harness h;
	h.init();
	defer h.free();
	ResizeTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			ResizeTest* t = user;
			resize::new().id_salt("drag").default_size({ 200, 100 }).show(ui, fn (Ui* ui, void* user) {
				ResizeTest* t = user;
				t.inner_size = ui.max_rect().size();
			}, t);
		}, user);
	};
	h.frame(f, &t);
	h.frame(f, &t);
	assert(t.inner_size == (Vec2){ 200, 100 });
	Pos2 corner = { 8 + 200 - 3, 8 + 100 - 3 };
	h.move_to(corner);
	h.frame(f, &t);
	h.drag(corner, corner + (Vec2){ 50, 20 }, f, &t);
	assert(t.inner_size.x > 230 && t.inner_size.y > 110, "resized to %s", t.inner_size);
}

// ---------------------------------------------------------------------------
// Window

fn void window_builders() @test
{
	Window w = window::new("w").min_width(50).max_height(300).resizable((Vec2b){ true, false }).hscroll(true)
		.enabled(false).drag_area(OFF).fade_out(true).fade_in(true).title_frame(frame::new());
	assert(w.resize_.min_size_.x == 50 && w.resize_.max_size_.y == 300);
	assert(w.resize_.is_resizable() == (Vec2b){ true, false });
	assert(w.scroll_.scroll_ == (Vec2b){ true, false });
	assert(!w.enabled_ && w.drag_area_ == OFF && w.fade_out_ && w.fade_in_ && w.has_title_frame);
	w = w.scroll(true).scroll_bar_visibility(ALWAYS_VISIBLE).drag_to_scroll(ALWAYS);
	assert(w.scroll_.scroll_ == vec2b::TRUE && w.scroll_.scroll_bar_visibility_ == ALWAYS_VISIBLE);
	assert(w.scroll_.scroll_source_.drag == ALWAYS);
	w = w.auto_sized();
	assert(w.auto_sized_ && !w.scroll_.is_any_scroll_enabled() && !w.resize_.is_resizable().any_());
	w = w.resize(fn Resize(Resize r, void* u) => r.min_height(77));
	assert(w.resize_.min_size_.y == 77);
	w = w.mutate(fn (Window* w, void* u) { w.collapsible_ = false; });
	assert(!w.collapsible_);
	Window r = window::new("r").default_rect(rect::from_min_size({ 10, 20 }, { 300, 200 }));
	assert(r.area.default_pos_ == (Pos2){ 10, 20 } && r.resize_.default_size_ == (Vec2){ 300, 200 });
	Window fr = window::new("f").fixed_rect(rect::from_min_size({ 10, 20 }, { 300, 200 }));
	assert(fr.area.has_fixed_pos && fr.resize_.max_size_ == (Vec2){ 300, 200 } && !fr.resize_.is_resizable().any_());
}

fn void window_from_viewport() @test
{
	ViewportBuilder vb = viewport_builder::default_().with_title("Hello").with_inner_size({ 300, 200 })
		.with_decorations(false).with_resizable(false);
	Window w = window::from_viewport((ViewportId)42, vb);
	assert(w.title_ == "Hello");
	assert(!w.title_bar_, "no decorations: no title bar");
	assert(!w.resize_.is_resizable().any_());
	assert(w.resize_.default_size_ == (Vec2){ 300, 200 });
}

struct WinTest
{
	Rect rect;
	Rect body;  // the first label inside
	bool open;
	int body_frames;
	int clicks;
	WindowDrag drag;
	bool enabled;
	bool fade_out;
	Vec2 fixed;
}

fn void win_ui(Context* ctx, void* user)
{
	WinTest* s = user;
	Window w = window::new("Win").open(&s.open).default_pos({ 100, 100 }).resizable(false)
		.drag_area(s.drag).enabled(s.enabled).fade_out(s.fade_out);
	if (s.fixed.x > 0) w = w.fixed_size(s.fixed);
	s.rect = w.show(ctx, fn (Ui* ui, void* user) {
		WinTest* s = user;
		// Not selectable: a drag on a selectable label selects its text instead of moving the window (as in Rust).
		s.body = ui.add(&&label::new("Window body with some text").selectable(false)).rect;
		if (ui.button("Button").clicked()) s.clicks++;
		s.body_frames++;
	}, s).response.rect ?? rect::NOTHING;
}

fn void window_drag_title_bar_only() @test
{
	Harness h;
	h.init();
	defer h.free();
	WinTest s = { .open = true, .drag = TITLE_BAR, .enabled = true };
	h.frame(&win_ui, &s);
	h.frame(&win_ui, &s);
	Rect before = s.rect;
	// Dragging the body does not move it.
	Pos2 body = s.body.center();
	h.drag(body, body + (Vec2){ 40, 40 }, &win_ui, &s);
	assert(s.rect.min == before.min, "body drag moved the window to %s", s.rect.min);
	// Dragging the title bar does.
	Pos2 grab = { before.min.x + 40, before.min.y + 14 };
	h.drag(grab, grab + (Vec2){ 50, 30 }, &win_ui, &s);
	assert(s.rect.min == before.min + (Vec2){ 50, 30 }, "title drag moved the window to %s", s.rect.min);
}

fn void window_drag_anywhere_and_off() @test
{
	Harness h;
	h.init();
	defer h.free();
	WinTest s = { .open = true, .drag = ANYWHERE, .enabled = true };
	h.frame(&win_ui, &s);
	h.frame(&win_ui, &s);
	Rect before = s.rect;
	Pos2 body = s.body.center();
	h.drag(body, body + (Vec2){ 40, 20 }, &win_ui, &s);
	assert(s.rect.min == before.min + (Vec2){ 40, 20 }, "ANYWHERE: moved to %s", s.rect.min);

	s.drag = OFF;
	before = s.rect;
	Pos2 grab = { before.min.x + 40, before.min.y + 14 };
	h.drag(grab, grab + (Vec2){ 50, 30 }, &win_ui, &s);
	assert(s.rect.min == before.min, "OFF: not moved, at %s", s.rect.min);
}

fn void window_disabled_widgets_do_not_click() @test
{
	Harness h;
	h.init();
	defer h.free();
	WinTest s = { .open = true, .drag = TITLE_BAR, .enabled = false };
	h.frame(&win_ui, &s);
	h.frame(&win_ui, &s);
	Pos2 button = { s.body.min.x + 10, s.body.max.y + 12 };
	h.move_to(button);
	h.frame(&win_ui, &s);
	h.press(button);
	h.frame(&win_ui, &s);
	h.release();
	h.frame(&win_ui, &s);
	assert(s.clicks == 0, "a disabled window's button was clicked");
}

fn void window_fade_out_keeps_body_shortly() @test
{
	Harness h;
	h.init();
	defer h.free();
	WinTest s = { .open = true, .drag = TITLE_BAR, .enabled = true, .fade_out = true };
	h.frame(&win_ui, &s);
	h.frame(&win_ui, &s);
	s.open = false;
	int frames = s.body_frames;
	h.frame(&win_ui, &s);
	assert(s.body_frames == frames + 1, "fading out: the body still runs");
	for (int i = 0; i < 30; i++) h.frame(&win_ui, &s);
	frames = s.body_frames;
	h.frame(&win_ui, &s);
	assert(s.body_frames == frames, "faded out: hidden");
}

fn void window_fixed_size() @test
{
	Harness h;
	h.init();
	defer h.free();
	WinTest s = { .open = true, .drag = TITLE_BAR, .enabled = true, .fixed = { 300, 150 } };
	h.frame(&win_ui, &s);
	h.frame(&win_ui, &s);
	// The fixed size is the outer size, frame margins and stroke included (as in Rust).
	assert(math::abs(s.rect.width() - 300) < 1.0f, "fixed width: %s", s.rect);
}
