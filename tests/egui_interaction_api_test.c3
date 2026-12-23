module egui_interaction_api_test;
import egui, emath, std::collections::map, std::math @norecurse;

// Interaction on transformed layers (`Context.set_transform_layer`, `Scene`) and long touches
// (Rust: `hit_test.rs`, `interaction.rs`, `Context::get_response`, `Response::long_touched`).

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

<* Run a frame `dt` seconds after the last one. *>
fn void Harness.ui_frame(&self, UiFn run_ui, void* user, double dt = 1.0 / 60.0)
{
	self.time += dt;
	self.raw.time = self.time;
	self.ctx.run_ui(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

fn void Harness.move_to(&self, Pos2 p) => self.raw.events.push(event::pointer_moved(p));
fn void Harness.press(&self, Pos2 p)
{
	self.raw.events.push(event::pointer_moved(p));
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
}
fn void Harness.release(&self, Pos2 p) => self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));

<* A finger: the touch event and the pointer events an integration sends with it. *>
fn void Harness.touch_start(&self, Pos2 p)
{
	self.raw.events.push(event::touch(1, 7, START, p));
	self.press(p);
}
fn void Harness.touch_move(&self, Pos2 p)
{
	self.raw.events.push(event::touch(1, 7, MOVE, p));
	self.move_to(p);
}
fn void Harness.touch_end(&self, Pos2 p)
{
	self.raw.events.push(event::touch(1, 7, END, p));
	self.release(p);
	self.raw.events.push(event::pointer_gone());
}

// ---------------------------------------------------------------------------
// A widget on a transformed sublayer of the background

const TSTransform LAYER_TRANSFORM = { 2.0f, { 100, 50 } }; // scaling 2, then translate
const Rect WIDGET_RECT = { { 0, 0 }, { 50, 20 } }; // in layer coordinates; on screen [100,50]-[200,90]

struct LayerTest
{
	Sense sense;
	Response r;
	int clicks;
	Vec2 total_drag; // sum of drag_delta (layer coordinates)
}

fn LayerId test_layer() => { BACKGROUND, id::new("transformed_layer") };

fn void transformed_layer_ui(Ui* ui, void* user)
{
	LayerTest* t = user;
	LayerId layer = test_layer();
	ui.ctx.set_sublayer(ui.layer_id(), layer);
	ui.ctx.set_transform_layer(layer, LAYER_TRANSFORM);
	t.r = ui.ctx.interact({ { -1000, -1000 }, { 1000, 1000 } }, layer, id::new("transformed_widget"), WIDGET_RECT, t.sense, true);
	if (t.r.clicked()) t.clicks++;
	t.total_drag += t.r.drag_delta();
}

fn void transformed_layer_click_and_hover() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		LayerTest t = { .sense = egui::SENSE_CLICK };
		h.ui_frame(&transformed_layer_ui, &t);
		h.ui_frame(&transformed_layer_ui, &t);

		// The untransformed position of the widget is not it.
		h.move_to({ 25, 10 });
		h.ui_frame(&transformed_layer_ui, &t);
		assert(!t.r.hovered() && !t.r.contains_pointer(), "hovered at the untransformed position");
		h.press({ 25, 10 });
		h.ui_frame(&transformed_layer_ui, &t);
		h.release({ 25, 10 });
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.clicks == 0, "clicked at the untransformed position");

		// Its transformed (screen) position is.
		Pos2 screen = LAYER_TRANSFORM * WIDGET_RECT.center(); // (150, 70)
		assert(screen == (Pos2){ 150, 70 });
		h.move_to(screen);
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.r.contains_pointer() && t.r.hovered(), "not hovered at the transformed position");
		assert(t.r.hover_pos()!! == WIDGET_RECT.center(), "hover_pos in layer coordinates: %s", t.r.hover_pos()!!);
		h.press(screen);
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.r.is_pointer_button_down_on());
		assert(t.r.interact_pointer_pos()!! == WIDGET_RECT.center(), "interact_pointer_pos in layer coordinates: %s", t.r.interact_pointer_pos()!!);
		h.release(screen);
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.clicks == 1, "clicks: %d", t.clicks);

		// The snapshot and the read-back response agree.
		InteractionSnapshot s = h.ctx.snapshot_interaction();
		bool found = false;
		foreach (id : s.contains_pointer) found |= id == id::new("transformed_widget");
		assert(found, "contains_pointer of the snapshot");
		Response rr = h.ctx.read_response(id::new("transformed_widget"))!!;
		assert(rr.contains_pointer());
	};
}

fn void transformed_layer_drag_delta_is_in_layer_coordinates() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		LayerTest t = { .sense = egui::SENSE_DRAG };
		h.ui_frame(&transformed_layer_ui, &t);
		h.ui_frame(&transformed_layer_ui, &t);
		Pos2 screen = { 150, 70 };
		h.move_to(screen);
		h.ui_frame(&transformed_layer_ui, &t);
		h.press(screen);
		h.ui_frame(&transformed_layer_ui, &t);
		h.move_to(screen + (Vec2){ 20, 0 });
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.r.dragged());
		h.move_to(screen + (Vec2){ 40, 10 });
		h.ui_frame(&transformed_layer_ui, &t);
		assert(t.r.dragged());
		// 40x10 screen points at scaling 2 are 20x5 layer points.
		assert(t.total_drag == (Vec2){ 20, 5 }, "total drag %s", t.total_drag);
		assert(t.r.total_drag_delta()!! == (Vec2){ 20, 5 }, "total_drag_delta %s", t.r.total_drag_delta()!!);
		assert(t.r.interact_pointer_pos()!! == LAYER_TRANSFORM.inverse() * (screen + (Vec2){ 40, 10 }));
		h.release(screen + (Vec2){ 40, 10 });
		h.ui_frame(&transformed_layer_ui, &t);
		assert(!t.r.dragged());
	};
}

fn void transformed_area_is_found_at_its_screen_position() @test
{
	Areas areas;
	areas.init();
	defer areas.free();
	HashMap{LayerId, TSTransform} to_global;
	to_global.init(mem);
	defer to_global.free();
	LayerId layer = { MIDDLE, id::new("transformed_area") };
	areas.set_state(layer, { .pivot_pos = { 0, 0 }, .size = { 100, 100 }, .has_size = true, .interactable = true });
	to_global.set(layer, ts_transform::from_translation({ 300, 300 }));
	assert(areas.layer_id_at({ 50, 50 }, 0.0f).eq(layer), "untransformed");
	assert(!areas.layer_id_at({ 50, 50 }, 0.0f, &to_global).eq(layer), "found at its untransformed position");
	assert(areas.layer_id_at({ 350, 350 }, 0.0f, &to_global).eq(layer), "not found at its transformed position");
}

// ---------------------------------------------------------------------------
// Scene: widgets on the zoomed and panned scene layer

struct SceneTest
{
	Rect scene_rect;
	Response background;
	Response button;
	int clicks;
}

fn void scene_ui(Ui* ui, void* user)
{
	SceneTest* s = user;
	s.background = scene::new().zoom_range({ 0.1f, 4.0f }).show(ui, &s.scene_rect, fn (Ui* ui, void* user) {
		SceneTest* s = user;
		ui.allocate_space({ 20, 30 });
		s.button = ui.allocate_response({ 40, 20 }, egui::SENSE_CLICK);
		if (s.button.clicked()) s.clicks++;
	}, s).response;
}

fn void scene_widgets_are_clickable_at_their_transformed_position() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SceneTest s = { .scene_rect = { { 0, 0 }, { 100, 75 } } };
		h.ui_frame(&scene_ui, &s);
		h.ui_frame(&scene_ui, &s);
		TSTransform to_global = h.ctx.layer_transform_to_global(s.button.layer_id)!!;
		assert(to_global.scaling > 2.0f, "the scene is zoomed in: %s", to_global.scaling);
		assert(s.background.layer_id.eq(s.button.layer_id), "the background is on the scene layer (like Rust)");
		Pos2 screen = to_global * s.button.rect.center();
		assert(screen.distance(s.button.rect.center()) > 50.0f);

		// Clicking where the button would be without the transform pans nothing and clicks nothing.
		Pos2 untransformed = s.button.rect.center();
		h.press(untransformed);
		h.ui_frame(&scene_ui, &s);
		h.release(untransformed);
		h.ui_frame(&scene_ui, &s);
		assert(s.clicks == 0);

		h.move_to(screen);
		h.ui_frame(&scene_ui, &s);
		assert(s.button.hovered(), "button not hovered at its screen position");
		// Like Rust (`interaction::interact`), the drag widget under the click widget is hovered too.
		assert(h.ctx.hits.click == s.button.id && h.ctx.hits.drag == s.background.id, "the button gets the click, the background the drag");
		h.press(screen);
		h.ui_frame(&scene_ui, &s);
		assert(math::abs(s.button.interact_pointer_pos()!!.x - s.button.rect.center().x) < 0.01f);
		h.release(screen);
		h.ui_frame(&scene_ui, &s);
		assert(s.clicks == 1, "clicks: %d", s.clicks);

		// Pan by dragging the background, then the button is clickable at its new screen position.
		Rect before = s.scene_rect;
		Pos2 bg = to_global * (s.button.rect.center() + (Vec2){ 0, 25 }); // below the button
		h.move_to(bg);
		h.ui_frame(&scene_ui, &s);
		assert(s.background.hovered(), "background hovered");
		h.press(bg);
		h.ui_frame(&scene_ui, &s);
		h.move_to(bg + (Vec2){ 30, 0 });
		h.ui_frame(&scene_ui, &s);
		h.move_to(bg + (Vec2){ 60, 0 });
		h.ui_frame(&scene_ui, &s);
		h.release(bg + (Vec2){ 60, 0 });
		h.ui_frame(&scene_ui, &s);
		assert(s.scene_rect.min != before.min || s.scene_rect.max != before.max, "panned: %s -> %s", before, s.scene_rect);
		h.ui_frame(&scene_ui, &s);
		// The scene moved by 60 screen points, at the same zoom.
		TSTransform panned = h.ctx.layer_transform_to_global(s.button.layer_id)!!;
		assert(math::abs(panned.scaling - to_global.scaling) < 0.001f);
		Pos2 new_screen = panned * s.button.rect.center();
		assert(math::abs(new_screen.x - screen.x - 60.0f) < 0.5f && math::abs(new_screen.y - screen.y) < 0.5f, "%s -> %s", screen, new_screen);
		h.move_to(new_screen);
		h.ui_frame(&scene_ui, &s);
		h.press(new_screen);
		h.ui_frame(&scene_ui, &s);
		h.release(new_screen);
		h.ui_frame(&scene_ui, &s);
		assert(s.clicks == 2, "clicks after panning: %d", s.clicks);
	};
}

// ---------------------------------------------------------------------------
// Long touch

struct TouchTest
{
	Response r;
	int long_touches;
	int secondary_clicks;
	int clicks;
	bool menu_open;
}

fn void touch_ui(Ui* ui, void* user)
{
	TouchTest* t = user;
	t.r = ui.allocate_response({ 100, 40 }, egui::SENSE_CLICK);
	if (t.r.long_touched()) t.long_touches++;
	if (t.r.secondary_clicked()) t.secondary_clicks++;
	if (t.r.clicked()) t.clicks++;
	t.r.context_menu(fn (Ui* ui, void* user) {}, null);
	t.menu_open = t.r.context_menu_opened();
}

fn void long_touch_fires_once_as_a_secondary_click() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TouchTest t;
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t);
		Pos2 p = t.r.rect.center();
		h.touch_start(p);
		h.ui_frame(&touch_ui, &t);
		assert(t.r.is_pointer_button_down_on());
		h.ui_frame(&touch_ui, &t, 0.5);
		assert(t.long_touches == 0, "too early");
		h.ui_frame(&touch_ui, &t, 0.5); // held for 1 s > MAX_CLICK_DURATION
		assert(t.long_touches == 1 && t.r.long_touched(), "long touch");
		assert(t.r.secondary_clicked(), "a long touch is a secondary click");
		assert(t.r.hovered());
		assert(t.r.interact_pointer_pos()!! == p);
		InteractionSnapshot s = h.ctx.snapshot_interaction();
		assert(s.long_touched == t.r.id && s.clicked == t.r.id);
		h.ui_frame(&touch_ui, &t);
		assert(t.long_touches == 1, "only on one frame");
		assert(t.menu_open, "the context menu opened");
		h.ui_frame(&touch_ui, &t, 0.5);
		h.touch_end(p);
		h.ui_frame(&touch_ui, &t);
		assert(t.long_touches == 1 && t.secondary_clicks == 1 && t.clicks == 0, "%d %d %d", t.long_touches, t.secondary_clicks, t.clicks);
	};
}

fn void short_tap_is_not_a_long_touch() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TouchTest t;
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t);
		Pos2 p = t.r.rect.center();
		h.touch_start(p);
		h.ui_frame(&touch_ui, &t);
		h.touch_end(p);
		h.ui_frame(&touch_ui, &t, 0.1);
		assert(t.clicks == 1 && t.long_touches == 0 && t.secondary_clicks == 0, "%d %d %d", t.clicks, t.long_touches, t.secondary_clicks);
		h.ui_frame(&touch_ui, &t, 1.0);
		assert(t.long_touches == 0);
	};
}

fn void moved_press_is_not_a_long_touch() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TouchTest t;
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t);
		Pos2 p = t.r.rect.center();
		h.touch_start(p);
		h.ui_frame(&touch_ui, &t);
		h.touch_move(p + (Vec2){ 20, 0 }); // farther than MAX_CLICK_DIST
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t, 1.0);
		h.ui_frame(&touch_ui, &t);
		h.touch_end(p + (Vec2){ 20, 0 });
		h.ui_frame(&touch_ui, &t);
		assert(t.long_touches == 0 && t.secondary_clicks == 0 && t.clicks == 0, "%d %d %d", t.long_touches, t.secondary_clicks, t.clicks);
	};
}

fn void long_mouse_press_is_not_a_long_touch() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TouchTest t;
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t);
		Pos2 p = t.r.rect.center();
		h.press(p);
		h.ui_frame(&touch_ui, &t);
		h.ui_frame(&touch_ui, &t, 1.0);
		h.ui_frame(&touch_ui, &t);
		h.release(p);
		h.ui_frame(&touch_ui, &t);
		assert(t.long_touches == 0 && t.secondary_clicks == 0, "%d %d", t.long_touches, t.secondary_clicks);
	};
}

// ---------------------------------------------------------------------------
// Keyboard activation (Rust: `Flags::FAKE_PRIMARY_CLICKED` in `Context::get_response`)

struct KeyClickTest
{
	bool focus_a;        // request focus on button A this frame
	bool disable_b;      // add button B disabled
	Response a;
	Response b;
	int a_clicks;
	int b_clicks;
}

fn void key_click_ui(Ui* ui, void* user)
{
	KeyClickTest* t = user;
	t.a = ui.button("A");
	if (t.focus_a) t.a.request_focus();
	t.b = ui.add_enabled(!t.disable_b, &&button::new("B"));
	if (t.a.clicked()) t.a_clicks++;
	if (t.b.clicked()) t.b_clicks++;
}

fn void space_and_enter_click_the_focused_widget() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		KeyClickTest t = { .focus_a = true };
		h.ui_frame(&key_click_ui, &t);
		t.focus_a = false;
		h.ui_frame(&key_click_ui, &t);
		assert(t.a.has_focus() && t.a_clicks == 0);

		h.raw.events.push(event::key(SPACE, true, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.a_clicks == 1 && t.b_clicks == 0, "Space clicks the focused button only: %d %d", t.a_clicks, t.b_clicks);
		assert(!t.a.clicked_by(PRIMARY), "a keyboard click is not a pointer click");

		h.raw.events.push(event::key(SPACE, false, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.a_clicks == 1, "releasing Space does not click again");

		h.raw.events.push(event::key(ENTER, true, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.a_clicks == 2 && t.b_clicks == 0, "Enter clicks the focused button: %d", t.a_clicks);
		h.raw.events.push(event::key(ENTER, false, false, {}));
		h.ui_frame(&key_click_ui, &t);

		// Other keys don't click.
		h.raw.events.push(event::key(A, true, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.a_clicks == 2);
	};
}

fn void space_does_not_click_a_disabled_or_unfocused_widget() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		KeyClickTest t;
		h.ui_frame(&key_click_ui, &t);
		h.raw.events.push(event::key(SPACE, true, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.a_clicks == 0 && t.b_clicks == 0, "nothing is focused");

		// Focus B, then disable it: a disabled widget is not clicked (Rust checks `enabled`).
		t.b.request_focus();
		h.ui_frame(&key_click_ui, &t);
		t.disable_b = true;
		h.raw.events.push(event::key(SPACE, true, false, {}));
		h.ui_frame(&key_click_ui, &t);
		assert(t.b_clicks == 0, "a disabled widget is not clicked by the keyboard");
	};
}

// ---------------------------------------------------------------------------
// Control-click on Mac (Rust: `InputOptions::ctrl_click_is_secondary_on_mac`, `PointerState::ctrl_click_to_secondary`)

struct CtrlClickTest
{
	Response r;
	int clicks;
	int secondary_clicks;
}

fn void ctrl_click_ui(Ui* ui, void* user)
{
	CtrlClickTest* t = user;
	t.r = ui.button("Control-click me");
	if (t.r.clicked()) t.clicks++;
	if (t.r.secondary_clicked()) t.secondary_clicks++;
}

<* Press with Control held, then let go of Control before releasing, like a real user. *>
fn void ctrl_click(Harness* h, CtrlClickTest* t, Modifiers modifiers)
{
	Pos2 p = t.r.rect.center();
	h.raw.events.push(event::pointer_moved(p));
	h.raw.modifiers = modifiers;
	h.raw.events.push(event::pointer_button(p, PRIMARY, true, modifiers));
	h.ui_frame(&ctrl_click_ui, t);
	h.raw.modifiers = {};
	h.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	h.ui_frame(&ctrl_click_ui, t);
}

fn void ctrl_click_is_a_secondary_click_on_mac() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.set_os(MAC);
		CtrlClickTest t;
		h.ui_frame(&ctrl_click_ui, &t);
		ctrl_click(&h, &t, modifiers::CTRL);
		assert(t.secondary_clicks == 1 && t.clicks == 0, "Mac: %d %d", t.secondary_clicks, t.clicks);
		ctrl_click(&h, &t, modifiers::NONE);
		assert(t.secondary_clicks == 1 && t.clicks == 1, "Mac, no Control: %d %d", t.secondary_clicks, t.clicks);

		h.ctx.options().input_options.ctrl_click_is_secondary_on_mac = false;
		ctrl_click(&h, &t, modifiers::CTRL);
		assert(t.secondary_clicks == 1 && t.clicks == 2, "Mac, switched off: %d %d", t.secondary_clicks, t.clicks);
		assert(!h.ctx.input().options.ctrl_click_is_secondary_on_mac, "the options are copied into the input state");
	};
}

fn void ctrl_click_is_a_primary_click_off_mac() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.set_os(WINDOWS);
		CtrlClickTest t;
		h.ui_frame(&ctrl_click_ui, &t);
		ctrl_click(&h, &t, modifiers::CTRL);
		assert(t.secondary_clicks == 0 && t.clicks == 1, "Windows: %d %d", t.secondary_clicks, t.clicks);
	};
}

// ---------------------------------------------------------------------------
// Panel resize handle via AccessKit (Rust: `Panel::accesskit_resize_request`, https://github.com/emilk/egui/issues/8557)

struct PanelResizeTest
{
	Rect panel_rect;
	bool expanded;
	bool collapsible;
}

fn void panel_resize_ui(Ui* ui, void* user)
{
	PanelResizeTest* t = user;
	Panel p = panel::left("test_panel").resizable(true);
	if (t.collapsible)
	{
		p = p.min_size(100.0f).default_size(100.0f);
		p.show_collapsible(ui, &t.expanded, fn (Ui* ui, void* u) {
			ui.take_available_space();
			ui.label("Panel content");
		});
		return;
	}
	t.panel_rect = p.show_inside(ui, fn (Ui* ui, void* u) {
		// Panels only grow if the contents use the available space:
		ui.take_available_space();
		ui.label("Panel content");
	}).response.rect;
}

<* The id of the widget with the info role `role` (the splitter of the panel). *>
fn Id find_widget_with_role(Context* ctx, Role role)
{
	foreach (&w : ctx.widgets_cur.list)
	{
		if (try info = ctx.widgets_cur.info(w.id))
		{
			if (info.role == role) return w.id;
		}
	}
	return egui::ID_NULL;
}

<* Queue an AccessKit action request for the widget `id` (a screen reader acting on it), with a numeric value for SET_VALUE. *>
fn void Harness.accesskit_action(&self, Id id, AccessKitAction action, double value = double::nan)
{
	AccessKitActionRequest request = { .action = action, .target_node = id.accesskit_id() };
	if (!math::is_nan(value))
	{
		request.has_data = true;
		request.data = { .kind = NUMERIC_VALUE, .numeric_value = value };
	}
	self.raw.events.push(event::accesskit_action_request(request, mem));
}

fn void panel_resize_handle_obeys_accesskit_value_actions() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		PanelResizeTest t;
		h.ui_frame(&panel_resize_ui, &t);
		h.ui_frame(&panel_resize_ui, &t);
		Id handle = find_widget_with_role(&h.ctx, SPLITTER);
		assert(!handle.is_null(), "the resize handle is a splitter");
		WidgetInfo* info = h.ctx.widgets_cur.info(handle)!!;
		assert(info.has_value && math::abs(info.value - t.panel_rect.width() / 800.0) < 0.01, "value: %s", info.value);
		float initial = t.panel_rect.width();

		h.accesskit_action(handle, INCREMENT);
		h.ui_frame(&panel_resize_ui, &t);
		float grown = t.panel_rect.width();
		assert(initial < grown, "Increment should grow the panel: %s -> %s", initial, grown);

		h.accesskit_action(handle, SET_VALUE, 0.5);
		h.ui_frame(&panel_resize_ui, &t);
		float half = t.panel_rect.width();
		assert(math::abs(half - 400.0f) < 1.0f, "SetValue should make the panel half the available space: %s", half);

		h.accesskit_action(handle, DECREMENT);
		h.ui_frame(&panel_resize_ui, &t);
		float shrunk = t.panel_rect.width();
		assert(shrunk < half, "Decrement should shrink the panel: %s -> %s", half, shrunk);

		// The request was consumed: the next frame does not resize again.
		h.ui_frame(&panel_resize_ui, &t);
		assert(t.panel_rect.width() == shrunk);
	};
}

fn void collapsible_panel_is_collapsed_and_expanded_via_accesskit() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		PanelResizeTest t = { .expanded = true, .collapsible = true };
		h.ui_frame(&panel_resize_ui, &t);
		h.ui_frame(&panel_resize_ui, &t);
		Id handle = find_widget_with_role(&h.ctx, SPLITTER);
		assert(!handle.is_null());

		// Decrement past the min size collapses the panel (like drag-to-collapse).
		h.accesskit_action(handle, DECREMENT);
		h.ui_frame(&panel_resize_ui, &t);
		assert(!t.expanded, "Decrement past the min size should collapse the panel");

		// Let the collapse animation finish: only the grab handle remains.
		for (int i = 0; i < 60; i++) h.ui_frame(&panel_resize_ui, &t);
		handle = find_widget_with_role(&h.ctx, SPLITTER);
		assert(!handle.is_null(), "the collapsed panel's grab handle is a splitter too");
		h.accesskit_action(handle, INCREMENT);
		h.ui_frame(&panel_resize_ui, &t);
		assert(t.expanded, "Increment on the collapsed panel's handle should expand the panel");
	};
}
