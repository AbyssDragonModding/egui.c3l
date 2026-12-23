module egui_containers_misc_api_test @test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// Tests of panel.c3, frame.c3, collapsing_header.c3, combo_box.c3 (not Grid), scene.c3, aligned.c3, close_tag.c3.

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

fn FullOutput Harness.ui_frame(&self, UiFn run_ui, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run_ui(&self.raw, run_ui, user);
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

// ---------------------------------------------------------------------------
// Frame

fn void frame_rect_helpers()
{
	Frame f = frame::new().inner_margin(margin::same(4)).stroke({ 2.0f, color32::WHITE }).outer_margin(margin::same(3));
	Rect content = rect::from_min_max({ 10, 10 }, { 20, 20 });
	assert(f.fill_rect(content).eq(rect::from_min_max({ 6, 6 }, { 24, 24 })));
	assert(f.widget_rect(content).eq(rect::from_min_max({ 4, 4 }, { 26, 26 })));
	assert(f.outer_rect(content).eq(rect::from_min_max({ 1, 1 }, { 29, 29 })));
	MarginF32 m = f.total_margin();
	assert(m.left == 9 && m.right == 9 && m.top == 9 && m.bottom == 9);
	Frame inv = frame::dark_canvas(&&style::default_()).invisible();
	assert(inv.fill_.a == 0 && inv.stroke_.color.a == 0);
	// The widget rect stays where it was when the stroke and expansion change.
	Frame g = f.apply_stroke_and_expansion_without_layout_shift({ 1.0f, color32::WHITE }, 1.0f);
	assert(g.outer_rect(content).eq(f.outer_rect(content)));
	Shape s = f.paint(content);
	assert(s.kind == RECT);
}

// ---------------------------------------------------------------------------
// CollapsingState

struct HeaderTest
{
	Rect toggle;
	bool body_shown;
	bool header_shown;
}

fn void collapsing_state_custom_header()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		HeaderTest s;
		UiFn f = fn (Ui* ui, void* user) {
			HeaderTest* s = user;
			s.body_shown = false;
			Id id = ui.make_persistent_id("my_header");
			HeaderResponse hr = collapsing_state::load_with_default_open(ui.ctx, id, false).show_header(ui, fn (Ui* ui, void* user) {
				HeaderTest* s = user;
				s.header_shown = true;
				ui.label("Header");
			}, s);
			HeaderBodyResponse r = hr.body(fn (Ui* ui, void* user) {
				HeaderTest* s = user;
				s.body_shown = true;
				ui.label("Body");
			}, s);
			s.toggle = r.toggle_button_response.rect;
		};
		h.ui_frame(f, &s);
		assert(s.header_shown && !s.body_shown);
		h.move_to(s.toggle.center());
		h.ui_frame(f, &s);
		h.press(s.toggle.center());
		h.ui_frame(f, &s);
		h.release();
		h.ui_frame(f, &s);
		h.ui_frame(f, &s);
		assert(s.body_shown, "open after clicking the toggle button");
		CollapsingState st = collapsing_state::load(&h.ctx, id::new("__root_ui").with("my_header"))!!;
		assert(st.is_open());
	};
}

fn void collapsing_state_store_load()
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Id id = id::new("state");
	assert(@catch(collapsing_state::load(&h.ctx, id)));
	CollapsingState st = collapsing_state::load_with_default_open(&h.ctx, id, true);
	assert(st.is_open() && st.id() == id);
	st.set_open(false);
	st.store(&h.ctx);
	CollapsingState back = collapsing_state::load(&h.ctx, id)!!;
	assert(!back.is_open());
	back.remove(&h.ctx);
	assert(@catch(collapsing_state::load(&h.ctx, id)));
}

struct UnindentTest
{
	CollapsingResponse r;
	Rect body;
}

fn void collapsing_header_show_unindented_and_disabled()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		UnindentTest s;
		UiFn f = fn (Ui* ui, void* user) {
			UnindentTest* s = user;
			s.r = collapsing_header::new("Head").default_open(true).enabled(false).show_unindented(ui, fn (Ui* ui, void* user) {
				UnindentTest* s = user;
				s.body = ui.label("body").rect;
			}, s);
		};
		for (int i = 0; i < 30; i++) h.ui_frame(f, &s);
		assert(s.r.body_shown && s.r.fully_open() && !s.r.fully_closed());
		assert(s.body.min.x == s.r.header_response.rect.min.x, "not indented: %s vs %s", s.body, s.r.header_response.rect);
		assert(!s.r.header_response.enabled, "disabled");
	};
}

// ---------------------------------------------------------------------------
// ComboBox

struct IndexTest
{
	usz selected;
	Response r;
}

fn void combo_box_show_index()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		IndexTest s = { .selected = 1 };
		UiFn f = fn (Ui* ui, void* user) {
			IndexTest* s = user;
			s.r = combo_box::from_id_salt("idx").truncate().close_behavior(CLOSE_ON_CLICK_OUTSIDE)
				.show_index(ui, &s.selected, 3, fn String(usz i, void* u) {
					String[3] names = { "zero", "one", "two" };
					return names[i];
				});
		};
		h.ui_frame(f, &s);
		assert(!combo_box::is_open(&h.ctx, id::new("idx")));
		Pos2 c = s.r.rect.center();
		h.move_to(c);
		h.ui_frame(f, &s);
		h.press(c);
		h.ui_frame(f, &s);
		h.release();
		h.ui_frame(f, &s);
		assert(combo_box::is_open(&h.ctx, id::new("idx")));
		h.ui_frame(f, &s);
		// Click the first item (just below the combo box).
		Pos2 first = { s.r.rect.min.x + 20, s.r.rect.max.y + 2 + 6 + 8 };
		h.move_to(first);
		h.ui_frame(f, &s);
		h.press(first);
		h.ui_frame(f, &s);
		h.release();
		h.ui_frame(f, &s);
		assert(s.selected == 0, "selected %d", s.selected);
		// CLOSE_ON_CLICK_OUTSIDE: a click inside keeps it open.
		assert(combo_box::is_open(&h.ctx, id::new("idx")));
	};
}

// ---------------------------------------------------------------------------
// Panels

struct PanelTest
{
	Rect left;
	Rect central;
	bool expanded;
	bool shown;
}

fn void panel_exact_size_inside()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PanelTest s;
		UiFn f = fn (Ui* ui, void* user) {
			PanelTest* s = user;
			s.left = panel::left("l").exact_size(150).show_inside(ui, fn (Ui* ui, void* u) { ui.label("left"); }).response.rect;
			s.central = central_panel::no_frame().show_inside(ui, fn (Ui* ui, void* u) { ui.label("center"); }).response.rect;
		};
		h.ui_frame(f, &s);
		h.ui_frame(f, &s);
		assert(math::abs(s.left.width() - 150) < 0.5f, "left width %f", s.left.width());
		assert(s.central.min.x >= s.left.max.x - 0.5f, "central %s after left %s", s.central, s.left);
		PanelState st = panel_state::load(&h.ctx, id::new("l"))!!;
		assert(math::abs(st.outer_rect.width() - 150) < 0.5f);
	};
}

fn void panel_size_range_clamps()
{
	Panel p = panel::left("x").default_size(500).size_range({ 100, 300 });
	assert(p.default_outer_size == 300);
	p = panel::top("t").min_size(10).max_size(40);
	assert(p.outer_size_range.min == 10 && p.outer_size_range.max == 40);
}

fn void panel_show_collapsible()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PanelTest s = { .expanded = false };
		UiFn f = fn (Ui* ui, void* user) {
			PanelTest* s = user;
			s.shown = false;
			if (try r = panel::left("c").show_collapsible(ui, &s.expanded, fn (Ui* ui, void* u) { ui.label("x"); }))
			{
				s.shown = true;
				s.left = r.response.rect;
			}
		};
		h.ui_frame(f, &s);
		assert(!s.shown, "collapsed");
		s.expanded = true;
		for (int i = 0; i < 60; i++) h.ui_frame(f, &s);
		assert(s.shown && s.left.width() > 90, "expanded: %s", s.left);
	};
}

fn void panel_show_switched()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PanelTest s = { .expanded = false };
		UiFn f = fn (Ui* ui, void* user) {
			PanelTest* s = user;
			s.left = panel::show_switched(ui, &s.expanded, panel::left("collapsed").exact_size(40), panel::left("expanded").default_size(200),
				fn (Ui* ui, bool expanded, void* user) {
					PanelTest* s = user;
					s.shown = expanded;
				}, s).response.rect;
		};
		h.ui_frame(f, &s);
		assert(!s.shown && math::abs(s.left.width() - 40) < 0.5f, "collapsed width %f", s.left.width());
		s.expanded = true;
		for (int i = 0; i < 60; i++) h.ui_frame(f, &s);
		assert(s.shown && math::abs(s.left.width() - 200) < 0.5f, "expanded width %f", s.left.width());
	};
}

// ---------------------------------------------------------------------------
// Aligned (port of aligned.rs `contents_end_up_aligned`)

struct AlignedTest
{
	Rect content;
	Rect available;
}

fn void aligned_contents_end_up_aligned()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		AlignedTest s;
		UiFn f = fn (Ui* ui, void* user) {
			AlignedTest* s = user;
			s.available = ui.available_rect_before_wrap();
			s.content = aligned::new(emath::RIGHT_BOTTOM).show(ui, fn (Ui* ui, void* u) {
				ui.allocate_space({ 30, 20 });
			}).response.rect;
		};
		h.ui_frame(f, &s);
		h.ui_frame(f, &s);
		assert(s.content.size() == (Vec2){ 30, 20 }, "size %s", s.content);
		assert(math::abs(s.content.max.x - s.available.max.x) < 0.01f);
		assert(math::abs(s.content.max.y - s.available.max.y) < 0.01f);
	};
}

// ---------------------------------------------------------------------------
// Scene

struct SceneTest
{
	Rect scene_rect;
	Response r;
}

fn void scene_fits_contents_then_pans()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SceneTest s = { .scene_rect = rect::NOTHING };
		UiFn f = fn (Ui* ui, void* user) {
			SceneTest* s = user;
			s.r = scene::new().zoom_range({ 0.1f, 4.0f }).show(ui, &s.scene_rect, fn (Ui* ui, void* u) {
				ui.allocate_space({ 100, 100 });
			}).response;
		};
		h.ui_frame(f, &s);
		assert(s.scene_rect.is_finite() && s.scene_rect.width() > 0, "scene rect %s", s.scene_rect);
		h.ui_frame(f, &s); // the first frame fits the scene; now the scene layer has a valid transform
		Rect before = s.scene_rect;
		// The response is on the scene layer, in scene coordinates (like Rust): press at its screen position.
		Pos2 p = h.ctx.layer_transform_to_global(s.r.layer_id)!! * s.r.rect.center();
		h.move_to(p);
		h.ui_frame(f, &s);
		h.press(p);
		h.ui_frame(f, &s);
		h.move_to(p + (Vec2){ 40, 0 });
		h.ui_frame(f, &s);
		h.move_to(p + (Vec2){ 80, 0 });
		h.ui_frame(f, &s);
		h.release();
		h.ui_frame(f, &s);
		assert(s.scene_rect.min.x < before.min.x, "panned: %s -> %s", before, s.scene_rect);
		assert(drag_pan_buttons::ALL.contains(drag_pan_buttons::MIDDLE));
	};
}

// ---------------------------------------------------------------------------
// ClosableTag

fn void closable_tag_flag()
{
	ClosableTag t;
	assert(!t.should_close());
	t.set_close();
	assert(t.should_close());
	assert(closable_tag::NAME == "egui_close_tag");
}
