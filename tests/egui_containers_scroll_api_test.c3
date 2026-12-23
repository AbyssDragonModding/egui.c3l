module egui_containers_scroll_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// ---------------------------------------------------------------------------
// Harness

struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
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

// ---------------------------------------------------------------------------
// scroll_physics.rs tests

const float DT = 1.0f / 60.0f;

fn AxisPhysics physics(bool rubber_band)
{
	KineticScrollStyle style = kinetic_scroll_style::default_();
	style.rubber_band = rubber_band;
	return { rangef::new(0, 100), 200, style };
}

fn WheelScroll wheel(float delta, MouseWheelSource source, bool can_chain_to_parent)
	=> { .delta = delta, .has_source = true, .source = source, .can_chain_to_parent = can_chain_to_parent, .dt = DT };

fn float settle(AxisPhysics* p, float* offset, float* vel)
{
	float min_offset = *offset;
	for (int i = 0; i < 1000; i++)
	{
		if (!p.step(offset, vel, DT, false)) return min_offset;
		min_offset = math::min(min_offset, *offset);
	}
	unreachable("Should settle eventually");
}

fn void drag_resists_past_the_edge() @test
{
	AxisPhysics p = physics(true);
	float offset = p.drag(0, -10);
	assert(math::abs(offset - -10.0f * 0.55f) < 1e-4, "%f", offset);
	assert(p.is_rubber_banding(offset));
	offset = 0;
	float prev_step = float::inf;
	for (int i = 0; i < 1000; i++)
	{
		float new_offset = p.drag(offset, -10);
		float step = offset - new_offset;
		assert(0 <= step && step <= prev_step, "%f > %f", step, prev_step);
		prev_step = step;
		offset = new_offset;
	}
	assert(-p.viewport_extent < offset && offset < -p.viewport_extent * 0.9f, "%f", offset);
	offset = p.drag(5, -15);
	assert(math::abs(offset - -10.0f * 0.55f) < 1e-4, "%f", offset);
}

fn void drag_back_into_bounds() @test
{
	AxisPhysics p = physics(true);
	float offset = p.drag(-5.5f, 20);
	assert(math::abs(offset - 9.43f) < 0.05f, "%f", offset);
}

fn void drag_without_rubber_band_is_linear() @test
{
	AxisPhysics p = physics(false);
	assert(p.drag(0, -10) == -10.0f);
	assert(!p.is_rubber_banding(-10));
	assert(p.is_overscrolled(-10));
	assert(p.overscroll(130) == 30.0f);
}

fn void step_coasts_and_stops() @test
{
	AxisPhysics p = physics(true);
	float offset = 10;
	float vel = 100;
	settle(&p, &offset, &vel);
	float expected = 10.0f + 100.0f * p.style.decay_time;
	assert(math::abs(offset - expected) < 1.0f, "%f", offset);
	assert(vel == 0.0f);
}

fn void step_springs_back_without_overshoot() @test
{
	AxisPhysics p = physics(true);
	float offset = -50;
	float vel = 0;
	float prev = offset;
	while (p.step(&offset, &vel, DT, false))
	{
		assert(prev <= offset && offset <= 0.0f, "%f -> %f", prev, offset);
		prev = offset;
	}
	assert(offset == 0.0f && vel == 0.0f);
}

fn void trackpad_chains_to_parent_when_at_the_edge_at_gesture_start() @test
{
	AxisPhysics p = physics(true);
	float offset = 0;
	float vel = 0;
	bool bounced = false;
	assert(!p.wheel(&offset, &vel, wheel(-10, TRACKPAD, true), &bounced));
	assert(offset == 0.0f);
	offset = 5;
	assert(p.wheel(&offset, &vel, wheel(-10, TRACKPAD, true), &bounced));
	assert(offset < 0.0f, "%f", offset);
	assert(p.wheel(&offset, &vel, wheel(-10, TRACKPAD, true), &bounced));
}

fn void momentum_bounces_once_then_is_ignored() @test
{
	AxisPhysics p = physics(true);
	float offset = 30;
	float vel = 0;
	bool bounced = false;
	for (int i = 0; i < 3; i++) assert(p.wheel(&offset, &vel, wheel(-10, MOMENTUM, false), &bounced));
	assert(offset == 0.0f && vel == 0.0f && !bounced);
	assert(p.wheel(&offset, &vel, wheel(-10, MOMENTUM, false), &bounced));
	assert(bounced);
	assert(vel < 0.0f, "%f", vel);
	float before_offset = offset;
	float before_vel = vel;
	assert(p.wheel(&offset, &vel, wheel(-10, MOMENTUM, false), &bounced));
	assert(offset == before_offset && vel == before_vel);
	float min_offset = settle(&p, &offset, &vel);
	assert(min_offset < -5.0f, "%f", min_offset);
	assert(offset == 0.0f && vel == 0.0f);
	assert(p.wheel(&offset, &vel, wheel(-1, TRACKPAD, false), &bounced));
	assert(!bounced);
}

fn void momentum_after_rubber_banding_bounces_once() @test
{
	AxisPhysics p = physics(true);
	bool bounced = false;
	float offset = -40;
	float vel = 0;
	WheelScroll momentum = wheel(-30, MOMENTUM, false);
	assert(p.wheel(&offset, &vel, momentum, &bounced));
	assert(bounced);
	assert(offset == -40.0f);
	assert(vel < 0.0f, "%f", vel);
	float before_offset = offset;
	float before_vel = vel;
	for (int i = 0; i < 5; i++)
	{
		assert(p.wheel(&offset, &vel, momentum, &bounced));
		assert(offset == before_offset && vel == before_vel);
	}
}

fn void plain_wheel_clamps_and_reports_consumption() @test
{
	AxisPhysics p = physics(true);
	float offset = 0;
	float vel = 0;
	bool bounced = false;
	WheelScroll w = { .delta = -10, .dt = DT };   // no source: a plain wheel never rubber-bands
	assert(!p.wheel(&offset, &vel, w, &bounced), "nothing to scroll at the start");
	w.delta = 250;
	assert(p.wheel(&offset, &vel, w, &bounced));
	assert(offset == 100.0f, "clamped to the end: %f", offset);
	assert(egui::scroll_bounds(-5).max == 0.0f);
}

// ---------------------------------------------------------------------------
// scroll_area.rs tests

fn void clamped_offset() @test
{
	ScrollState state = scroll_state::default_();
	state.offset = { -10, 150 };
	state.max_offset = { -20, 100 };
	assert(state.clamped_offset() == (Vec2){ 0, 100 });
	assert(state.overscroll() == (Vec2){ -10, 50 });
	assert(state.unclamped_offset() == (Vec2){ -10, 150 });
	assert(state.get_offset() == state.clamped_offset());
	assert(state.velocity() == (Vec2){ 0, 0 });
}

fn void scroll_source_consts() @test
{
	assert(scroll_source::NONE.is_none());
	assert(!scroll_source::NONE.any_());
	assert(scroll_source::ALL.is_all());
	assert((scroll_source::SCROLL_BAR | scroll_source::DRAG | scroll_source::MOUSE_WHEEL).is_all());
	assert((scroll_source::SCROLL_BAR + scroll_source::MOUSE_WHEEL) == (ScrollSource){ true, NEVER, true });
	assert(scroll_source::default_().any_() && !scroll_source::default_().is_all());
	assert((DragScroll.ON_TOUCH | DragScroll.NEVER) == ON_TOUCH);
	assert(scroll_bar_visibility::ALL.len == 3);
}

fn void builder_sets_axes_and_offsets() @test
{
	ScrollArea a = scroll_area::neither();
	assert(!a.is_any_scroll_enabled());
	a = a.hscroll(true);
	assert(a.scroll_.x && !a.scroll_.y);
	a = a.vscroll(true).scroll({ false, true });
	assert(!a.scroll_.x && a.scroll_.y);
	a = a.horizontal_scroll_offset(12).stick_to_right(true).wheel_scroll_multiplier({ 2, 3 });
	assert(a.has_offset.x && !a.has_offset.y && a.offset_.x == 12.0f);
	assert(a.stick_to_end_.x && !a.stick_to_end_.y);
}

struct RowsTest
{
	usz start;
	usz end;
	usz calls;
	Rect viewport;
	ScrollAreaOutput out;
}

<*
 C3 regression: `show_rows` in a Ui whose layout is centred on the main axis (`top_down_justified`, as in an
 egui_dock tab body) used to centre `set_height` on the content's unbounded rect, so `content_size.y` was infinite.
*>
fn void show_rows_in_a_centred_layout_has_a_finite_content_size() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RowsTest t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ui.with_layout(layout::top_down_justified(MIN), fn (Ui* ui, void* user) {
					frame::group(&ui.style).show(ui, fn (Ui* framed, void* user) {
						RowsTest* t = user;
						t.out = scroll_area::vertical().auto_shrink(false, false).id_salt("centred_rows")
							.show_rows(framed, 20, 400, fn (Ui* ui, usz start, usz end, void* user) {
								for (usz i = start; i < end; i++) ui.label(string::tformat("Check %d", i));
							});
					}, user);
				}, user);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		float spacing = h.ctx.style.spacing.item_spacing.y;
		float expected = (20 + spacing) * 400 - spacing;
		assert(math::is_finite(t.out.content_size.y), "finite content height: %s", t.out.content_size);
		assert(math::abs(t.out.content_size.y - expected) < 1, "the rows' height: %s, expected %f", t.out.content_size, expected);
		assert(math::is_finite(t.out.inner_rect.max.y) && t.out.inner_rect.height() < 600, "the list fits the screen: %s", t.out.inner_rect);
	};
}

fn void show_rows_only_adds_visible_rows() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RowsTest t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				RowsTest* t = user;
				t.out = scroll_area::vertical().max_height(100).id_salt("rows").show_rows(ui, 20, 1000, fn (Ui* ui, usz start, usz end, void* user) {
					RowsTest* t = user;
					t.start = start;
					t.end = end;
					for (usz i = start; i < end; i++)
					{
						ui.label(string::tformat("Row %d", i));
						t.calls++;
					}
				}, t);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.start == 0, "start %d", t.start);
		assert(t.end < 20 && t.end > 2, "only the visible rows: %d", t.end);
		assert(t.out.content_size.y > 1000.0f * 20.0f, "full height: %f", t.out.content_size.y);
		assert(t.out.inner == &t);

		// Jump to an offset: the rows there are added.
		t.out.state.offset.y = 5000;
		t.out.state.store(&h.ctx, t.out.id);
		h.frame(f, &t);
		assert(t.start > 150 && t.start < 250, "rows around the offset: %d", t.start);
		ScrollState? st = scroll_state::load(&h.ctx, t.out.id);
		assert(@ok(st));
	};
}

fn void show_viewport_reports_visible_part() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RowsTest t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				RowsTest* t = user;
				t.out = scroll_area::vertical().max_height(100).vertical_scroll_offset(40).show_viewport(ui, fn (Ui* ui, Rect viewport, void* user) {
					RowsTest* t = user;
					t.viewport = viewport;
					ui.set_height(500);
				}, t);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.viewport.min.y == 40.0f, "viewport top %f", t.viewport.min.y);
		assert(t.viewport.height() == 100.0f, "viewport height %f", t.viewport.height());
		assert(t.out.offset.y == 40.0f);
	};
}

struct WheelTest
{
	Rect first;
	ScrollAreaOutput out;
	float multiplier;
}

fn void wheel_scroll_multiplier_scales_wheel() @test
{
	@pool()
	{
		float[2] scrolled;
		for (int k = 0; k < 2; k++)
		{
			Harness h;
			h.init();
			defer h.free();
			WheelTest t = { .multiplier = k == 0 ? 1.0f : 2.0f };
			ContextFn f = fn (Context* ctx, void* user) {
				panel::central().show(ctx, fn (Ui* ui, void* user) {
					WheelTest* t = user;
					t.out = scroll_area::vertical().max_height(100).wheel_scroll_multiplier({ 1, t.multiplier }).show(ui, fn (Ui* ui, void* user) {
						for (int i = 0; i < 100; i++) ui.label(string::tformat("Line %d", i));
					}, t);
				}, user);
			};
			h.frame(f, &t);
			h.raw.events.push(event::pointer_moved({ 20, 50 }));  // over the labels (the area is as wide as they are)
			h.frame(f, &t);
			h.raw.events.push(event::mouse_wheel(POINT, { 0, -30 }, {}));
			for (int i = 0; i < 30; i++) h.frame(f, &t);
			scrolled[k] = t.out.offset.y;
		}
		assert(scrolled[0] > 10.0f, "wheel scrolled: %f", scrolled[0]);
		assert(math::abs(scrolled[1] - 2.0f * scrolled[0]) < 1.0f, "doubled: %f vs %f", scrolled[1], scrolled[0]);
	};
}

fn void content_margin_adds_to_content_size() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RowsTest t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				RowsTest* t = user;
				t.out = scroll_area::vertical().max_height(100).content_margin(margin::same(10)).show_viewport(ui, fn (Ui* ui, Rect viewport, void* user) {
					ui.set_height(300);
				}, t);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.out.content_size.y == 320.0f, "content + margins: %f", t.out.content_size.y);
	};
}

fn void stick_to_bottom_follows_growing_contents() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RowsTest t = { .calls = 10 };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				RowsTest* t = user;
				t.out = scroll_area::vertical().max_height(100).stick_to_bottom(true).show(ui, fn (Ui* ui, void* user) {
					RowsTest* t = user;
					ui.set_height((float)t.calls * 20.0f);
				}, t);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.out.offset.y == 100.0f, "at the bottom: %f", t.out.offset.y);
		t.calls = 20;
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.out.offset.y == 300.0f, "followed: %f", t.out.offset.y);
	};
}

struct FillTest
{
	Vec2 window_size;
	Vec2 room;
	<* The window's outer rect. *>
	Rect win;
}

<*
 A `ScrollArea` that does not scroll on an axis gives its contents the whole available size on it, every frame:
 contents that fill `available_size()` (such as the tab body of an egui_dock window) follow their window when it grows.
*>
fn void non_scrolling_axes_follow_a_resized_window() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		FillTest t = { .window_size = { 300, 200 } };
		ContextFn f = fn (Context* ctx, void* user) {
			FillTest* t = user;
			InnerResponse? r = egui::window::new("fill").title_bar(false).current_pos({ 10, 10 }).fixed_size(t.window_size).show(ctx, fn (Ui* ui, void* user) {
				(void)scroll_area::new(false, false).show(ui, fn (Ui* ui, void* user) {
					FillTest* t = user;
					t.room = ui.available_size();
					ui.expand_to_include_rect(ui.available_rect_before_wrap());
				}, user);
			}, t);
			if (try r) t.win = r.response.rect;
		};
		for (int i = 0; i < 3; i++) h.frame(f, &t);
		Vec2 small = t.room;
		assert(small.x > 250 && small.x < 300 && small.y > 150 && small.y < 200, "the contents fill the window: %s", small);
		t.window_size = { 500, 400 };
		for (int i = 0; i < 3; i++) h.frame(f, &t);
		assert(t.room == small + (Vec2){ 200, 200 }, "the contents follow the resize: %s, was %s", t.room, small);
		assert(t.win.size() == (Vec2){ 500, 400 }, "the window keeps its size: %s", t.win);
	};
}

struct CenteredInScroll
{
	Rect[3] rects;     // a button in horizontal_top, in a centered right-to-left wrapping layout, and after both
	float avail_height; // ui.available_height() in the scroll area
}

<*
 The contents of a vertical scroll area get the visible area as their max rect (they may grow past it), as in Rust,
 not an infinite one (so a centered layout centers in the visible height): an infinite max rect put a vertically centered layout (`with_layout(right_to_left(CENTER))`,
 or `horizontal_top` in the vertically centered top-down layout) at y = inf or NaN, and every widget after it too.
*>
fn void vertically_centered_layouts_in_a_vertical_scroll_area_stay_finite() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CenteredInScroll t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				scroll_area::vertical().auto_shrink(false, false).id_salt("centered").show(ui, fn (Ui* ui, void* user) {
					CenteredInScroll* t = user;
					t.avail_height = ui.available_height();
					ui.horizontal_top(fn (Ui* ui, void* user) {
						((CenteredInScroll*)user).rects[0] = ui.button("top").rect;
					}, t);
					ui.with_layout(layout::right_to_left(CENTER).with_main_wrap(true), fn (Ui* ui, void* user) {
						((CenteredInScroll*)user).rects[1] = ui.button("wrapped").rect;
					}, t);
					t.rects[2] = ui.button("after").rect;
				}, user);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(math::is_finite(t.avail_height) && t.avail_height > 500 && t.avail_height < 600, "the visible height: %f", t.avail_height);
		foreach (i, r : t.rects)
		{
			assert(r.is_finite() && r.is_positive(), "button %d: %s", i, r);
		}
		// The centered layout uses the whole visible height (Rust's "pretend we used whole frame"), so the last
		// button comes right below it.
		assert(t.rects[1].max.y < 600, "the centered button is in the visible area: %s", t.rects[1]);
		assert(t.rects[2].min.y < 620, "the button after it: %s", t.rects[2]);
		assert(t.rects[0].max.y <= t.rects[1].min.y && t.rects[1].max.y <= t.rects[2].min.y, "in order: %s", t.rects);
	};
}

<*
 `scroll_area::new` keeps both directions for run-time arguments. Its `{ horizontal, vertical }` literal inside the
 struct literal lost the vertical flag when built with -O1 or higher (a c3c 0.8.7 miscompile of bool-vector literals
 nested in aggregate literals), so `both()` and `vertical()` areas did not scroll vertically in the optimised
 examples. Build this suite with -O1 to cover the miscompile itself.
*>
fn void scroll_area_new_keeps_both_directions() @test
{
	bool[4] hs = { false, true, false, true };
	bool[4] vs = { false, false, true, true };
	for (int i = 0; i < 4; i++)
	{
		ScrollArea a = scroll_area::new(hs[i], vs[i]).id_salt("x").max_height(120).max_width(300).stick_to_bottom(true);
		assert(a.scroll_.x == hs[i] && a.scroll_.y == vs[i], "new(%s, %s): %s", hs[i], vs[i], a.scroll_);
	}
	assert(scroll_area::both().scroll_.x && scroll_area::both().scroll_.y);
	assert(!scroll_area::vertical().scroll_.x && scroll_area::vertical().scroll_.y);
}
