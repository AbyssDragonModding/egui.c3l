<*
 Ports of the inline Rust `#[test]`s of egui's containers (scroll physics, scroll area, window, frame, aligned),
 input_state/wheel_state and widgets (range slider, slider core, drag value, widgets/mod, image).
 Each test is named exactly after its Rust test function.
*>
module egui_rust_widgets_test;
import egui, emath, ecolor, epaint, std::math @norecurse;

// ---------------------------------------------------------------------------------------------------------------------
// Rust: containers/scroll_physics.rs

const float DT = 1.0f / 60.0f;

fn AxisPhysics physics(bool rubber_band)
{
	KineticScrollStyle style = kinetic_scroll_style::default_();
	style.rubber_band = rubber_band;
	return { .bounds = rangef::new(0.0f, 100.0f), .viewport_extent = 200.0f, .style = style };
}

<* `source` is Rust's `Option<MouseWheelSource>`: `has_source = false` is `None`. *>
fn WheelScroll wheel_scroll(float delta, bool has_source, MouseWheelSource source, bool can_chain_to_parent)
	=> { .delta = delta, .has_source = has_source, .source = source, .can_chain_to_parent = can_chain_to_parent, .dt = DT };

<* Run `step` until it stops, returning the lowest offset seen. *>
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

	// At the edge, the content follows the finger with the given slope:
	float offset = p.drag(0.0f, -10.0f);
	assert(math::abs(offset - -10.0f * egui::TOUCH_RUBBER_BAND_SLOPE) < 1e-4f, "%s", offset);
	assert(p.is_rubber_banding(offset));

	// Resistance grows the further out we go, and we never exceed the viewport:
	offset = 0.0f;
	float prev_step = float::inf;
	for (int i = 0; i < 1000; i++)
	{
		float new_offset = p.drag(offset, -10.0f);
		float step = offset - new_offset;
		assert(0.0f <= step && step <= prev_step, "%s > %s", step, prev_step);
		prev_step = step;
		offset = new_offset;
	}
	assert(-p.viewport_extent < offset && offset < -p.viewport_extent * 0.9f, "%s", offset);

	// A delta that is partially inside is split: free up to the edge, resisted after.
	offset = p.drag(5.0f, -15.0f);
	assert(math::abs(offset - -10.0f * egui::TOUCH_RUBBER_BAND_SLOPE) < 1e-4f, "%s", offset);
}

fn void drag_back_into_bounds() @test
{
	AxisPhysics p = physics(true);
	// From -5.5 overscroll, dragging +20 raw gets us back to the edge after ≈10.5
	// (the resistance factor is ≈0.52 there), then moves freely for the remaining ≈9.5:
	float offset = p.drag(-5.5f, 20.0f);
	assert(math::abs(offset - 9.43f) < 0.05f, "%s", offset);
}

fn void step_coasts_and_stops() @test
{
	AxisPhysics p = physics(true);
	float offset = 10.0f;
	float vel = 100.0f;
	settle(&p, &offset, &vel);
	// Coast distance is `v₀ · decay_time`:
	float expected = 10.0f + 100.0f * p.style.decay_time;
	assert(math::abs(offset - expected) < 1.0f, "%s", offset);
	assert(vel == 0.0f);
}

fn void step_springs_back_without_overshoot() @test
{
	AxisPhysics p = physics(true);
	float offset = -50.0f;
	float vel = 0.0f;
	float prev = offset;
	while (p.step(&offset, &vel, DT, false))
	{
		assert(prev <= offset && offset <= 0.0f, "%s -> %s", prev, offset);
		prev = offset;
	}
	assert(offset == 0.0f && vel == 0.0f, "%s %s", offset, vel);
}

fn void spring_is_frame_rate_independent() @test
{
	float tau = 0.1f;
	float x0 = 50.0f;
	float v0 = -200.0f;

	float x = x0;
	float v = v0;
	for (int i = 0; i < 60; i++) egui::critically_damped_spring_step(x, v, DT, tau, &x, &v);
	float x_coarse;
	float v_coarse;
	egui::critically_damped_spring_step(x0, v0, 1.0f, tau, &x_coarse, &v_coarse);

	assert(math::abs(x - x_coarse) < 1e-3f, "%s vs %s", x, x_coarse);
	assert(math::abs(v - v_coarse) < 1e-2f, "%s vs %s", v, v_coarse);
}

fn void trackpad_chains_to_parent_when_at_the_edge_at_gesture_start() @test
{
	AxisPhysics p = physics(true);
	float offset = 0.0f;
	float vel = 0.0f;
	bool bounced = false;

	// At the edge with a parent: let the parent have it.
	assert(!p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, TRACKPAD, true), &bounced));
	assert(offset == 0.0f);

	// But once we have scrolled, we own the gesture, and rubber-band past the edge:
	offset = 5.0f;
	assert(p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, TRACKPAD, true), &bounced));
	assert(offset < 0.0f, "%s", offset);
	assert(p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, TRACKPAD, true), &bounced));
}

fn void momentum_bounces_once_then_is_ignored() @test
{
	AxisPhysics p = physics(true);
	float offset = 30.0f;
	float vel = 0.0f;
	bool bounced = false;

	// Scrolls normally until the edge, where the excess becomes velocity:
	for (int i = 0; i < 3; i++)
	{
		assert(p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, MOMENTUM, false), &bounced));
	}
	assert(offset == 0.0f && vel == 0.0f && !bounced, "%s %s %s", offset, vel, bounced);
	assert(p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, MOMENTUM, false), &bounced));
	assert(bounced);
	assert(vel < 0.0f, "%s", vel);

	// Further momentum is swallowed without effect:
	float before_offset = offset;
	float before_vel = vel;
	assert(p.wheel(&offset, &vel, wheel_scroll(-10.0f, true, MOMENTUM, false), &bounced));
	assert(offset == before_offset && vel == before_vel);

	// The spring bounces us out and back:
	float min_offset = settle(&p, &offset, &vel);
	assert(min_offset < -5.0f, "%s", min_offset);
	assert(offset == 0.0f && vel == 0.0f, "%s %s", offset, vel);

	// A new finger gesture resets the bounce:
	assert(p.wheel(&offset, &vel, wheel_scroll(-1.0f, true, TRACKPAD, false), &bounced));
	assert(!bounced);
}

fn void momentum_after_rubber_banding_bounces_once() @test
{
	AxisPhysics p = physics(true);
	bool bounced = false;

	// The fingers pulled us past the edge:
	float offset = -40.0f;
	float vel = 0.0f;

	// Momentum arrives; it keeps us going out at its speed, but only once:
	WheelScroll momentum = wheel_scroll(-30.0f, true, MOMENTUM, false);
	assert(p.wheel(&offset, &vel, momentum, &bounced));
	assert(bounced);
	assert(offset == -40.0f);
	assert(vel < 0.0f, "%s", vel);
	float before_offset = offset;
	float before_vel = vel;
	for (int i = 0; i < 5; i++)
	{
		assert(p.wheel(&offset, &vel, momentum, &bounced));
		assert(offset == before_offset && vel == before_vel);
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: input_state/wheel_state.rs

fn Event wheel_from(TouchPhase phase, MouseWheelSource source, Modifiers modifiers)
	=> event::mouse_wheel(POINT, { 0.0f, -5.0f }, modifiers, phase, source);

fn Event wheel(TouchPhase phase, Modifiers modifiers) => wheel_from(phase, UNKNOWN, modifiers);

<* What `run_wheel_frame` reports: `(smooth_scroll_delta, zoom_delta, is_scrolling)` in Rust. *>
struct WheelFrame
{
	bool has_result;
	Vec2 scroll;
	float zoom;
	bool is_scrolling;
}

<* Runs one frame, and returns `(smooth_scroll_delta, zoom_delta, is_scrolling)`. Rust: `run_frame`. *>
fn WheelFrame run_wheel_frame(Context* ctx, double time, Event[] events)
{
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	input.time = time;
	foreach (e : events) input.events.push(e);
	WheelFrame result;
	FullOutput output = ctx.run_ui(&input, fn (Ui* ui, void* user) {
		WheelFrame* result = user;
		// Only the first pass sees the events:
		if (!result.has_result)
		{
			InputState* i = ui.input();
			*result = { true, i.smooth_scroll_delta, i.zoom_delta(), i.is_scrolling() };
		}
	}, &result);
	output.drop_without_applying_deltas();
	if (!result.has_result) return { .zoom = 0.0f };
	return result;
}

<*
 winit on Wayland sends `TouchPhase::Start` for some mouse wheels, but never `TouchPhase::End`.
 See <https://github.com/emilk/egui/issues/8325>.
*>
fn void modifiers_should_not_stick_when_touch_phase_end_never_arrives() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();

		WheelFrame r = run_wheel_frame(&ctx, 0.0, { wheel(START, modifiers::COMMAND), wheel(MOVE, modifiers::COMMAND) });
		assert(r.scroll == vec2::ZERO, "ctrl+scroll should not scroll");
		assert(r.zoom != 1.0f, "ctrl+scroll should zoom");

		// Let go of ctrl, and scroll again a while later.
		// No frame runs in-between, like in a reactive app that has been idle:
		r = run_wheel_frame(&ctx, 1.0, { wheel(MOVE, modifiers::NONE) });
		assert(r.zoom == 1.0f, "scrolling without ctrl should not zoom");
		assert(r.scroll == (Vec2){ 0.0f, -5.0f }, "scrolling without ctrl should scroll");
	};
}

fn void scroll_action_should_end_when_touch_phase_end_never_arrives() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();

		WheelFrame r = run_wheel_frame(&ctx, 0.0, { wheel(START, modifiers::NONE), wheel(MOVE, modifiers::NONE) });
		assert(r.is_scrolling, "we just scrolled");

		// `is_scrolling` hides tooltips, so it must not stay `true` forever:
		r = run_wheel_frame(&ctx, 1.0, {});
		assert(!r.is_scrolling, "no scroll events for a second: the scroll action is over");
	};
}

<*
 Letting go of a modifier during a (momentum) scroll should not change what the scroll does.
 See <https://github.com/emilk/egui/pull/7678>.
*>
fn void modifiers_should_stick_until_touch_phase_end() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();

		WheelFrame r = run_wheel_frame(&ctx, 0.0, { wheel(START, modifiers::SHIFT), wheel(MOVE, modifiers::SHIFT) });
		assert(r.scroll == (Vec2){ -5.0f, 0.0f }, "shift+scroll should scroll horizontally");

		// Let go of shift while the scroll events keep coming:
		r = run_wheel_frame(&ctx, 0.05, { wheel(MOVE, modifiers::NONE) });
		assert(r.scroll == (Vec2){ -5.0f, 0.0f }, "should still scroll horizontally");
		assert(r.is_scrolling, "the scroll action is still going");

		r = run_wheel_frame(&ctx, 0.1, { wheel(END, modifiers::NONE) });
		assert(!r.is_scrolling, "the scroll action ended");

		r = run_wheel_frame(&ctx, 0.2, { wheel(START, modifiers::NONE), wheel(MOVE, modifiers::NONE) });
		assert(r.scroll == (Vec2){ 0.0f, -5.0f }, "a new scroll action without shift is vertical");
	};
}

<* Fingers resting on a trackpad produce no events, but the scroll action is still going. *>
fn void resting_fingers_keep_the_scroll_action_alive() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();

		run_wheel_frame(&ctx, 0.0, { wheel_from(START, TRACKPAD, modifiers::NONE), wheel_from(MOVE, TRACKPAD, modifiers::NONE) });

		WheelFrame r = run_wheel_frame(&ctx, 0.5, {});
		assert(r.is_scrolling, "fingers are resting on the trackpad");

		r = run_wheel_frame(&ctx, 1.5, {});
		assert(!r.is_scrolling, "but we give up eventually, in case the end got lost");

		// Without a known finger source, the short timeout applies:
		run_wheel_frame(&ctx, 2.0, { wheel(START, modifiers::NONE) });
		r = run_wheel_frame(&ctx, 2.5, {});
		assert(!r.is_scrolling);
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: containers/scroll_area.rs (Rust `State` is `ScrollState` here)

fn void clamped_offset() @test
{
	ScrollState state = { .offset = { -10.0f, 150.0f }, .max_offset = { -20.0f, 100.0f } };
	assert(state.clamped_offset() == (Vec2){ 0.0f, 100.0f }, "%s", state.clamped_offset());
	assert(state.overscroll() == (Vec2){ -10.0f, 50.0f }, "%s", state.overscroll());
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: containers/window.rs (`#[cfg(all(test, feature = "persistence"))]`; ron is replaced by Memory.save/load)

fn Id window_id() => id::unique("window");

<* Rust: `impl Fn(Window<'static>) -> Window<'static>`; captured state goes in `user`. *>
alias WindowConfig = fn Window(Window window, void* user);

struct WindowFrame @local
{
	WindowConfig config;
	void* user;
	sz num_lines;
	bool has_rect;
	Rect rect;
}

<* Run one frame showing a window, and return the window rect. *>
fn Rect run_frame_with(Context* ctx, Event[] events, WindowConfig config, void* user, sz num_lines)
{
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	input.screen_rect = rect::from_min_size(vec2::ZERO, { 800.0f, 600.0f });
	foreach (e : events) input.events.push(e);
	WindowFrame f = { .config = config, .user = user, .num_lines = num_lines };
	FullOutput output = ctx.run_ui(&input, fn (Ui* ui, void* user) {
		WindowFrame* f = user;
		Window window = f.config(window::new("Window").id(window_id()), f.user);
		InnerResponse? response = window.show(ui.ctx, fn (Ui* ui, void* user) {
			sz* num_lines = user;
			for (sz i = 0; i < *num_lines; i++) ui.label("Hello");
		}, &f.num_lines);
		if (try response)
		{
			f.rect = response.response.rect;
			f.has_rect = true;
		}
	}, &f);
	output.drop_without_applying_deltas();
	assert(f.has_rect, "The window was not shown");
	return f.rect;
}

<* Run one frame showing a resizable window, and return the window rect. *>
fn Rect run_window_frame(Context* ctx, Event[] events)
	=> run_frame_with(ctx, events, fn Window(Window window, void* user) => window.default_size({ 340.0f, 420.0f }), null, 1);

<* Restore the memory into a new context, like `eframe` does when restarting. *>
fn void restart(Context* ctx)
{
	String memory = ctx.memory().save_to_string(tmem);
	ctx.free();
	ctx.init();
	ctx.memory().load(memory);
}

fn void drag(Context* ctx, Pos2 from, Pos2 to)
{
	run_window_frame(ctx, { event::pointer_moved(from) });
	run_window_frame(ctx, { event::pointer_button(from, PRIMARY, true, modifiers::NONE) });
	run_window_frame(ctx, { event::pointer_moved(emath::lerp(from, to, 0.5f)) });
	run_window_frame(ctx, { event::pointer_moved(to) });
	run_window_frame(ctx, { event::pointer_button(to, PRIMARY, false, modifiers::NONE) });
	run_window_frame(ctx, {});
}

struct CurrentPosConfig @local
{
	WindowDrag mode;
}

fn Window current_pos_config(Window window, void* user)
{
	CurrentPosConfig* c = user;
	return window.default_pos({ 100.0f, 100.0f }).resizable(false).drag_area(c.mode);
}

<* `Window::current_pos` moves the window regardless of the drag mode. *>
fn void current_pos_moves_window_in_every_drag_mode() @test
{
	foreach (mode : (WindowDrag[]){ ANYWHERE, TITLE_BAR, ON_TOUCH })
	{
		@pool()
		{
			Context ctx;
			ctx.init();
			defer ctx.free();
			CurrentPosConfig c = { mode };
			for (int i = 0; i < 3; i++) run_frame_with(&ctx, {}, &current_pos_config, &c, 1);
			Rect moved = run_frame_with(&ctx, {}, fn Window(Window window, void* user)
				=> current_pos_config(window, user).current_pos({ 300.0f, 200.0f }), &c, 1);
			Rect next = run_frame_with(&ctx, {}, &current_pos_config, &c, 1);
			assert(moved.min == (Pos2){ 300.0f, 200.0f }, "%s: %s", mode, moved);
			assert(next.min == (Pos2){ 300.0f, 200.0f }, "%s: %s", mode, next);
		};
	}
}

<* The position of a window that was resized below its default size survives a restart (#8522). *>
fn void shrunk_window_keeps_its_position_after_restart() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		run_window_frame(&ctx, {});
		Rect rect = run_window_frame(&ctx, {});

		// Shrink the window by dragging its right edge, then move it against the right edge of the screen:
		Pos2 right_edge = { rect.right() - 1.0f, rect.center().y };
		drag(&ctx, right_edge, right_edge - (Vec2){ 190.0f, 0.0f });
		rect = run_window_frame(&ctx, {});
		assert(rect.width() < 200.0f, "The window didn't shrink: %s", rect);
		Pos2 title_bar = { rect.center().x, rect.top() + 10.0f };
		drag(&ctx, title_bar, title_bar + (Vec2){ 800.0f - rect.right(), 0.0f });
		Rect before_restart = run_window_frame(&ctx, {});
		assert(before_restart.right() == 800.0f, "%s", before_restart);

		restart(&ctx);
		run_window_frame(&ctx, {});
		Rect after_restart = run_window_frame(&ctx, {});
		assert(after_restart.eq(before_restart), "%s != %s", after_restart, before_restart);
	};
}

struct NamedWindowConfig @local
{
	String name;
	WindowConfig config;
}

fn Window at_bottom_right(Window window, void* user)
{
	NamedWindowConfig* c = user;
	return c.config(window.default_pos({ 600.0f, 450.0f }), null);
}

<* Windows of all kinds placed near the bottom right corner of the screen keep their position after a restart. *>
fn void windows_keep_their_position_after_restart() @test
{
	NamedWindowConfig[5] configs = {
		{ "default", fn Window(Window window, void* user) => window },
		{ "auto_sized", fn Window(Window window, void* user) => window.auto_sized() },
		{ "not resizable", fn Window(Window window, void* user) => window.resizable(false) },
		{ "collapsed", fn Window(Window window, void* user) => window.default_open(false) },
		{ "large default size", fn Window(Window window, void* user) => window.default_size({ 700.0f, 500.0f }) },
	};

	foreach (&c : configs)
	{
		@pool()
		{
			// Show lots of content at first, then less, so the window shrinks
			// below the size stored in its `Resize` state (for non-resizable windows):
			Context ctx;
			ctx.init();
			defer ctx.free();
			for (int i = 0; i < 3; i++) run_frame_with(&ctx, {}, &at_bottom_right, c, 20);
			for (int i = 0; i < 3; i++) run_frame_with(&ctx, {}, &at_bottom_right, c, 1);
			Rect before_restart = run_frame_with(&ctx, {}, &at_bottom_right, c, 1);

			restart(&ctx);
			for (int i = 0; i < 3; i++) run_frame_with(&ctx, {}, &at_bottom_right, c, 1);
			Rect after_restart = run_frame_with(&ctx, {}, &at_bottom_right, c, 1);

			assert(after_restart.eq(before_restart), "The %s window moved after a restart: %s != %s", c.name, after_restart, before_restart);
		};
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: containers/frame.rs

fn void frame_size() @test
{
	assert(Frame::size == 32, "Frame changed size (%d)! If it shrank - good! Update this test. If it grew - bad! Try to find a way to avoid it.", Frame::size);
	assert(Frame::size <= 64, "Frame is getting way too big!");
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: containers/aligned.rs

struct AlignedRects @local
{
	bool called;
	Rect content_rect;
	Rect available_rect;
}

<* Run one frame of a single `Aligned` and fill in the rect of its contents, and the rect of the parent. *>
fn AlignedRects run_aligned_frame(Context* ctx)
{
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	AlignedRects rects;
	FullOutput output = ctx.run_ui(&input, fn (Ui* ui, void* user) {
		AlignedRects* rects = user;
		Rect available_rect = ui.available_rect_before_wrap();
		InnerResponse response = aligned::new(emath::RIGHT_BOTTOM).show(ui, fn (Ui* ui, void* user) {
			ui.allocate_space({ 30.0f, 20.0f });
		});
		*rects = { true, response.response.rect, available_rect };
	}, &rects);
	output.drop_without_applying_deltas();
	assert(rects.called, "The closure was not called");
	return rects;
}

fn void contents_end_up_aligned() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		ctx.set_fonts(font_definitions::empty());

		// First frame measures, second frame places:
		run_aligned_frame(&ctx);
		AlignedRects r = run_aligned_frame(&ctx);

		assert(r.content_rect.size() == (Vec2){ 30.0f, 20.0f }, "%s", r.content_rect);
		assert(math::abs(r.content_rect.right() - r.available_rect.right()) < 0.01f, "%s %s", r.content_rect, r.available_rect);
		assert(math::abs(r.content_rect.bottom() - r.available_rect.bottom()) < 0.01f, "%s %s", r.content_rect, r.available_rect);
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: widgets/range_slider.rs (Rust's private `Handle` is `RangeSliderHandle` here)

fn RangeSlider range_slider(double min, double max)
	=> range_slider::from_get_set(min, max, fn double(double* v, void* u) => 0.0, null, fn double(double* v, void* u) => 0.0, null);

fn void handles_meet_but_never_cross() @test
{
	RangeSlider slider = range_slider(0.0, 100.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 10.0, 80.0, rail) == (double[<2>]){ 0.0, 80.0 });
	assert(slider.bounds(HIGH, 10.0, 80.0, rail) == (double[<2>]){ 10.0, 100.0 });
}

fn void handles_keep_their_separation() @test
{
	RangeSlider slider = range_slider(0.0, 100.0).min_separation(5.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 10.0, 80.0, rail) == (double[<2>]){ 0.0, 75.0 });
	assert(slider.bounds(HIGH, 10.0, 80.0, rail) == (double[<2>]){ 15.0, 100.0 });
}

fn void separation_never_pushes_past_the_rail() @test
{
	RangeSlider slider = range_slider(0.0, 100.0).min_separation(10.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 0.0, 0.0, rail) == (double[<2>]){ 0.0, 0.0 },
		"a collapsed range at the rail start must not send the low handle negative");

	slider = range_slider(0.0, 100.0).min_separation(200.0);
	rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 0.0, 100.0, rail) == (double[<2>]){ 0.0, 0.0 });
	assert(slider.bounds(HIGH, 0.0, 100.0, rail) == (double[<2>]){ 100.0, 100.0 });
}

fn void a_rail_may_run_high_to_low() @test
{
	RangeSlider slider = range_slider(100.0, 0.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 20.0, 80.0, rail) == (double[<2>]){ 0.0, 80.0 });
	assert(slider.bounds(HIGH, 20.0, 80.0, rail) == (double[<2>]){ 20.0, 100.0 });
}

fn void without_clamping_only_the_neighbor_bounds_a_handle() @test
{
	RangeSlider slider = range_slider(0.0, 100.0).clamping(NEVER);
	double[<2>] editable = slider.core.editable_range();
	assert(slider.bounds(LOW, 20.0, 80.0, editable) == (double[<2>]){ -double::inf, 80.0 });
	assert(slider.bounds(HIGH, 20.0, 80.0, editable) == (double[<2>]){ 20.0, double::inf });
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: widgets/slider_core.rs

fn SliderGeometry geometry(SliderOrientation orientation)
{
	return {
		.orientation = orientation,
		.handle_shape = handle_shape::circle(),
		.range = { 0.0, 100.0 },
		.spec = { .logarithmic = false, .smallest_positive = 1e-6, .largest_finite = double::inf },
		.rect = rect::from_min_max({ 0.0f, 0.0f }, { 200.0f, 20.0f }),
	};
}

fn void value_position_round_trip() @test
{
	// Vertical sliders run the other way, which is easy to get wrong in only one direction.
	foreach (orientation : (SliderOrientation[]){ HORIZONTAL, VERTICAL })
	{
		SliderGeometry geom = geometry(orientation);
		foreach (value : (double[]){ 0.0, 1.0, 50.0, 99.0, 100.0 })
		{
			double round_tripped = geom.value_from_position(geom.position_from_value(value));
			assert(math::abs(round_tripped - value) < 0.1, "%s: %s came back as %s", orientation, value, round_tripped);
		}
	}
}

fn void rail_ends_map_to_range_ends() @test
{
	SliderGeometry geom = geometry(HORIZONTAL);
	Rangef positions = geom.position_range();
	assert(geom.value_from_position(positions.min) == 0.0);
	assert(geom.value_from_position(positions.max) == 100.0);
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: widgets/drag_value.rs

<* Rust: the `total_assert_eq!` macro (equal under `f64::total_cmp`, so 0.0 and -0.0 differ). *>
macro void @total_assert_eq(double a, double b)
{
	assert(egui::total_cmp(a, b) == 0, "%s != %s", a, b);
}

fn void test_total_cmp_clamp_value_to_range() @test
{
	@total_assert_eq(0.0, egui::clamp_value_to_range(-0.0, { 0.0, double::max }));
	@total_assert_eq(-0.0, egui::clamp_value_to_range(0.0, { -1.0, -0.0 }));
	@total_assert_eq(-1.0, egui::clamp_value_to_range(-25.0, { -1.0, 1.0 }));
	@total_assert_eq(5.0, egui::clamp_value_to_range(5.0, { -1.0, 10.0 }));
	@total_assert_eq(15.0, egui::clamp_value_to_range(25.0, { -1.0, 15.0 }));
	@total_assert_eq(1.0, egui::clamp_value_to_range(1.0, { 1.0, 10.0 }));
	@total_assert_eq(10.0, egui::clamp_value_to_range(10.0, { 1.0, 10.0 }));
	@total_assert_eq(5.0, egui::clamp_value_to_range(5.0, { 10.0, 1.0 }));
	@total_assert_eq(5.0, egui::clamp_value_to_range(15.0, { 5.0, 1.0 }));
	@total_assert_eq(1.0, egui::clamp_value_to_range(-5.0, { 5.0, 1.0 }));
}

fn void test_default_parser() @test
{
	assert(egui::default_parser("123")!! == 123.0);

	assert(egui::default_parser("1.23")!! == 1.230);

	assert(egui::default_parser(" 1.23 ")!! == 1.230, "We should handle leading and trailing spaces");

	assert(egui::default_parser("1 234 567")!! == 1_234_567.0, "We should handle thousands separators using half-space");

	assert(egui::default_parser("-1.23")!! == -1.23, "Should handle normal hyphen as minus character");
	assert(egui::default_parser("−1.23")!! == -1.23,
		"Should handle special minus character (https://www.compart.com/en/unicode/U+2212)");
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: widgets/mod.rs (Rust's `Widget::boxed` on a Button is a BoxedWidget wrapping a closure that adds it)

fn void widgets_can_be_boxed() @test
{
	BoxedWidget boxed = boxed_widget::new(fn Response(Ui* ui, void* user) => ui.add(&&button::new("boxed")));
	assert(boxed.f != null);
	Widget w = &boxed;
	assert(w != null);
}

// ---------------------------------------------------------------------------------------------------------------------
// Rust: widgets/image.rs (Rust's `__run_test_ui` is a headless frame with a central panel here)

fn void an_image_that_fails_to_load_takes_only_the_space_of_its_error_message() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		RawInput input;
		input.init(mem);
		defer input.free(mem);
		input.screen_rect = rect::from_min_size(vec2::ZERO, { 800.0f, 600.0f });
		FullOutput output = ctx.run(&input, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				float available_width = ui.available_width();
				Response response = ui.add(&&image::from_uri("does-not-exist.png").alt_text("alt text").max_width(available_width));
				Vec2 size = response.rect.size();
				assert(size.x < available_width / 2.0f, "%s", size);
				assert(size.y < 2.0f * ui.text_style_height(BODY), "%s", size);

				Vec2 exact_size = vec2::splat(100.0f);
				response = ui.add(&&image::from_uri("does-not-exist.png").fit_to_exact_size(exact_size));
				assert(response.rect.size() == exact_size, "%s", response.rect.size());
			});
		});
		output.drop_without_applying_deltas();
	};
}
