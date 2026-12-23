module egui_focus_tooltip_api_test;
import egui, emath, epaint, std::math @norecurse;

// Tooltips next to the pointer (Rust: `Response::on_hover_ui_at_pointer`, `Tooltip::at_pointer`,
// `PopupAnchor::Pointer`) and keyboard focus moved by the arrow keys (Rust: `Focus::begin_pass` /
// `Focus::end_pass` / `find_widget_in_direction`, `EventFilter`).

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

<* Press and release `k` in the next frame. *>
fn void Harness.key(&self, Key k, Modifiers m = {})
{
	self.raw.events.push(event::key(k, true, false, m));
	self.raw.events.push(event::key(k, false, false, m));
}

<* The rect of the first tooltip of `widget` (from its area state). *>
fn Rect? tooltip_rect(Context* ctx, Id widget)
{
	AreaState st = area_state::load(ctx, tooltip::tooltip_id(widget, 0))!;
	return st.rect();
}

// ---------------------------------------------------------------------------
// Tooltips at the pointer

struct TipTest
{
	bool at_pointer;
	Response r;
}

fn void tip_ui(Ui* ui, void* user)
{
	TipTest* t = user;
	ui.add_space(100);
	Response r = ui.button("A rather wide button with a tooltip");
	t.r = t.at_pointer ? r.on_hover_text_at_pointer("follows the pointer") : r.on_hover_text("below the widget");
}

<* Hover `pos` and rest there until the tooltip delay has passed. *>
fn void hover_and_rest(Harness* h, TipTest* t, Pos2 pos)
{
	h.move_to(pos);
	h.ui_frame(&tip_ui, t);
	for (int i = 0; i < 6; i++) h.ui_frame(&tip_ui, t, 0.25);
}

fn void tooltip_at_pointer_follows_the_pointer() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TipTest t = { .at_pointer = true };
		h.ui_frame(&tip_ui, &t);
		h.ui_frame(&tip_ui, &t);
		Rect button = t.r.rect;
		assert(button.width() > 60.0f, "the button should be wide");

		Pos2 p1 = { button.min.x + 20, button.center().y };
		hover_and_rest(&h, &t, p1);
		assert(t.r.hovered());
		assert(t.r.is_tooltip_open(), "tooltip not shown after resting on the widget");
		Rect tip1 = tooltip_rect(&h.ctx, t.r.id)!!;
		// Below-start of the pointer, 12 points away (Rust: `.at_pointer().gap(12.0)`).
		assert(math::abs(tip1.min.x - p1.x) < 1.0f, "tooltip x %s is not at the pointer x %s", tip1.min.x, p1.x);
		assert(math::abs(tip1.min.y - (p1.y + 12.0f)) < 1.0f, "tooltip y %s is not 12 below the pointer y %s", tip1.min.y, p1.y);

		// Moving the pointer over the widget moves the tooltip with it, without closing it.
		Pos2 p2 = p1 + (Vec2){ 30, 3 };
		h.move_to(p2);
		h.ui_frame(&tip_ui, &t);
		h.ui_frame(&tip_ui, &t);
		assert(t.r.is_tooltip_open(), "tooltip closed while the pointer moved over the widget");
		Rect tip2 = tooltip_rect(&h.ctx, t.r.id)!!;
		assert(math::abs(tip2.min.x - p2.x) < 1.0f, "tooltip did not follow the pointer in x");
		assert(math::abs(tip2.min.y - (p2.y + 12.0f)) < 1.0f, "tooltip did not follow the pointer in y");

		// Leaving the widget closes it.
		h.move_to({ 700, 550 });
		h.ui_frame(&tip_ui, &t);
		h.ui_frame(&tip_ui, &t);
		assert(!t.r.is_tooltip_open(), "tooltip still open after leaving the widget");
	};
}

fn void tooltip_on_hover_is_below_the_widget() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TipTest t = { .at_pointer = false };
		h.ui_frame(&tip_ui, &t);
		h.ui_frame(&tip_ui, &t);
		Rect button = t.r.rect;
		Pos2 p1 = { button.min.x + 20, button.center().y };
		hover_and_rest(&h, &t, p1);
		assert(t.r.is_tooltip_open(), "tooltip not shown after resting on the widget");
		Rect tip1 = tooltip_rect(&h.ctx, t.r.id)!!;
		// Below the widget (Rust: `Tooltip::for_widget`, gap 4), not at the pointer.
		assert(math::abs(tip1.min.x - t.r.interact_rect.min.x) < 1.0f, "tooltip x %s is not at the widget's left %s", tip1.min.x, t.r.interact_rect.min.x);
		assert(math::abs(tip1.min.y - (t.r.interact_rect.max.y + 4.0f)) < 1.0f, "tooltip is not below the widget");

		// It stays put when the pointer moves over the widget.
		h.move_to(p1 + (Vec2){ 30, 3 });
		h.ui_frame(&tip_ui, &t);
		h.ui_frame(&tip_ui, &t);
		Rect tip2 = tooltip_rect(&h.ctx, t.r.id)!!;
		assert(tip2.min == tip1.min, "a widget tooltip should not follow the pointer");
	};
}

fn void disabled_tooltip_at_pointer() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TipTest t;
		UiFn f = fn (Ui* ui, void* user) {
			TipTest* t = user;
			ui.add_space(100);
			ui.disable();
			t.r = ui.button("A disabled button with a tooltip").on_disabled_hover_text_at_pointer("why");
		};
		h.ui_frame(f, &t);
		h.ui_frame(f, &t);
		Pos2 p = { t.r.rect.min.x + 15, t.r.rect.center().y };
		h.move_to(p);
		h.ui_frame(f, &t);
		for (int i = 0; i < 6; i++) h.ui_frame(f, &t, 0.25);
		assert(!t.r.enabled);
		assert(t.r.is_tooltip_open(), "disabled tooltip not shown");
		Rect tip = tooltip_rect(&h.ctx, t.r.id)!!;
		assert(math::abs(tip.min.x - p.x) < 1.0f && math::abs(tip.min.y - (p.y + 12.0f)) < 1.0f, "disabled tooltip is not at the pointer");
	};
}

// ---------------------------------------------------------------------------
// Arrow keys move the focus

struct FocusGrid
{
	Id a, b, c; // a b
	            // c
}

fn void focus_grid_ui(Ui* ui, void* user)
{
	FocusGrid* g = user;
	ui.horizontal(fn (Ui* ui, void* user) {
		FocusGrid* g = user;
		g.a = ui.button("Button A").id;
		g.b = ui.button("Button B").id;
	}, g);
	g.c = ui.button("Button C").id;
}

fn Id focused(Harness* h) => h.ctx.memory().focused() ?? egui::ID_NULL;

fn void arrow_keys_move_focus_between_buttons() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		FocusGrid g;
		h.ui_frame(&focus_grid_ui, &g);
		h.ui_frame(&focus_grid_ui, &g);
		h.ctx.memory().request_focus(g.a);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.a);

		h.key(ARROW_RIGHT);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.b, "ArrowRight from A should focus B");
		assert(h.ctx.memory().focused_via()!! == RIGHT);

		h.key(ARROW_LEFT);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.a, "ArrowLeft from B should focus A");

		h.key(ARROW_DOWN);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.c, "ArrowDown from A should focus C");

		h.key(ARROW_UP);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.a, "ArrowUp from C should focus A");

		// Nothing in that direction: the focus stays.
		h.key(ARROW_LEFT);
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.a, "ArrowLeft with nothing to the left should keep the focus");

		// Arrows with modifiers do not move the focus.
		h.key(ARROW_RIGHT, { .shift = true });
		h.ui_frame(&focus_grid_ui, &g);
		assert(focused(&h) == g.a, "Shift+ArrowRight should not move the focus");
	};
}

struct EditFocus
{
	DString text;
	Id edit;
	Id button;
	EventFilter filter;
}

fn void edit_focus_ui(Ui* ui, void* user)
{
	EditFocus* e = user;
	e.edit = text_edit::multiline(&e.text).id_salt("notes").event_filter(e.filter).ui(ui).id;
	e.button = ui.button("Below").id;
}

fn CharIndex cursor_index(Harness* h, Id edit) => (text_edit_state::load(&h.ctx, edit)!!).cursor.char_range()!!.primary.index;

fn void arrow_keys_in_multiline_text_edit_do_not_move_focus() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		EditFocus e = { .filter = { .horizontal_arrows = true, .vertical_arrows = true } }; // the TextEdit default
		e.text.init(mem);
		defer e.text.free();
		e.text.append("first\nsecond");
		h.ui_frame(&edit_focus_ui, &e);
		h.ui_frame(&edit_focus_ui, &e);
		h.ctx.memory().request_focus(e.edit);
		h.ui_frame(&edit_focus_ui, &e);
		h.ui_frame(&edit_focus_ui, &e);
		assert(focused(&h) == e.edit);
		CharIndex start = cursor_index(&h, e.edit);

		h.key(ARROW_DOWN);
		h.ui_frame(&edit_focus_ui, &e);
		assert(focused(&h) == e.edit, "ArrowDown in a TextEdit moved the focus");
		h.key(ARROW_LEFT);
		h.ui_frame(&edit_focus_ui, &e);
		h.key(ARROW_UP);
		h.ui_frame(&edit_focus_ui, &e);
		assert(focused(&h) == e.edit, "arrows in a TextEdit moved the focus");
		assert(cursor_index(&h, e.edit) != start, "the arrows did not move the text cursor");
	};
}

fn void arrow_keys_leave_text_edit_without_arrow_filter() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		EditFocus e = { .filter = {} }; // the edit keeps no arrows for itself
		e.text.init(mem);
		defer e.text.free();
		e.text.append("text");
		h.ui_frame(&edit_focus_ui, &e);
		h.ui_frame(&edit_focus_ui, &e);
		h.ctx.memory().request_focus(e.edit);
		h.ui_frame(&edit_focus_ui, &e);
		h.ui_frame(&edit_focus_ui, &e);
		assert(focused(&h) == e.edit);
		h.key(ARROW_DOWN);
		h.ui_frame(&edit_focus_ui, &e);
		assert(focused(&h) == e.button, "ArrowDown should move the focus out of an edit without an arrow filter");
	};
}

struct SliderFocus
{
	float v;
	Id slider;
	Id button;
}

fn void arrow_keys_along_slider_do_not_move_focus() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SliderFocus s = { .v = 5 };
		UiFn f = fn (Ui* ui, void* user) {
			SliderFocus* s = user;
			s.slider = slider::new(&s.v, 0.0f, 10.0f).step_by(1.0).show_value(false).ui(ui).id;
			s.button = ui.button("Below").id;
		};
		h.ui_frame(f, &s);
		h.ui_frame(f, &s);
		h.ctx.memory().request_focus(s.slider);
		h.ui_frame(f, &s);
		h.ui_frame(f, &s);
		h.key(ARROW_RIGHT);
		h.ui_frame(f, &s);
		assert(focused(&h) == s.slider, "ArrowRight on a horizontal slider moved the focus");
		assert(s.v == 6.0f, "ArrowRight did not step the slider (%s)", s.v);
		// Vertical arrows are not along the axis of a horizontal slider: they move the focus (as in Rust).
		h.key(ARROW_DOWN);
		h.ui_frame(f, &s);
		assert(focused(&h) == s.button, "ArrowDown on a horizontal slider should move the focus");
	};
}
