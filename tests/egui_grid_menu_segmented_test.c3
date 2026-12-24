module egui_grid_menu_segmented_test;
import egui, emath, std::io, std::math @norecurse;

// Tests of the grid menu (src/egui/containers/grid_menu.c3) and the segmented control
// (src/egui/widgets/segmented.c3), both C3 extensions, driven headlessly.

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
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 1000, 700 });
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn void Harness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

fn void Harness.frames(&self, int n, ContextFn run_ui, void* user)
{
	for (int i = 0; i < n; i++) self.frame(run_ui, user);
}

<* Click at `p` over three frames (move, press, release), then settle for two more. *>
fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.raw.events.push(event::pointer_moved(p));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame(run_ui, user);
}

fn void Harness.key(&self, Key k)
{
	self.raw.events.push(event::key(k, true, false, {}));
	self.raw.events.push(event::key(k, false, false, {}));
}

fn bool near(float a, float b, float eps = 0.5f) => math::abs(a - b) <= eps;

// ---------------------------------------------------------------------------
// Grid menu

struct GridTest
{
	usz columns;          // GridMenu.columns (0: auto)
	usz sections;         // how many sections to add
	bool in_bar;          // show the menu in a MenuBar
	bool nested;          // show the menu inside a normal menu (as a sub-menu)
	bool keep_checkbox;   // mark the checkbox keep_open
	Rect button;
	Rect outer_button;    // the normal menu's button (nested)
	bool shown;
	Rect[6] section_rects;
	Rect[6] first_items;
	Rect[6] second_items;
	Id[6] first_ids;
	Id[6] second_ids;
	Rect checkbox;
	Rect heading;
	bool clicked_item;
	bool flag;
	bool in_menu;
	usz section_index;
}

fn void grid_sections(GridMenuUi* m, void* user)
{
	GridTest* t = user;
	t.shown = true;
	for (usz i = 0; i < t.sections; i++)
	{
		GridMenuSection s = grid_menu_section::new("Section");
		if (i == 1) s = s.icon("*").description("The second one");
		InnerResponse r = m.add_section(s, fn (Ui* ui, void* user) {
			GridTest* t = user;
			t.in_menu = egui::is_in_menu(ui);
			usz i = t.section_index;
			Response a = ui.button("First item");
			Response b = ui.button("Second");
			t.first_items[i] = a.rect;
			t.first_ids[i] = a.id;
			t.second_items[i] = b.rect;
			t.second_ids[i] = b.id;
			if (a.clicked() || b.clicked()) t.clicked_item = true;
			if (i == 0)
			{
				Response c = ui.checkbox(&t.flag, "Keep");
				t.checkbox = c.rect;
				if (t.keep_checkbox) grid_menu::keep_open(&c);
			}
		}, t);
		t.section_rects[i] = r.response.rect;
		t.section_index++;
	}
	t.section_index = 0;
}

fn void grid_ui(Context* ctx, void* user)
{
	GridTest* t = user;
	t.shown = false;
	t.section_index = 0;
	if (t.in_bar)
	{
		panel::top("bar").show(ctx, fn (Ui* ui, void* user) {
			menu_bar::new().ui(ui, fn (Ui* ui, void* user) {
				GridTest* t = user;
				ui.menu_button("File", fn (Ui* ui, void* user) { ui.button("Open"); }, t);
				t.button = grid_menu::new("Insert").columns(t.columns).show(ui, &grid_sections, t).response.rect;
			}, user);
		}, user);
		return;
	}
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		GridTest* t = user;
		if (t.nested)
		{
			t.outer_button = ui.menu_button("Edit", fn (Ui* ui, void* user) {
				GridTest* t = user;
				ui.button("Undo");
				t.button = ui.grid_menu_button("Insert", &grid_sections, t).response.rect;
			}, t).response.rect;
			return;
		}
		t.button = grid_menu::new("Insert").columns(t.columns).show(ui, &grid_sections, t).response.rect;
	}, user);
}

<* The distinct x positions (left edges) of the shown sections. *>
fn usz distinct_columns(GridTest* t)
{
	float[6] xs;
	usz n;
	for (usz i = 0; i < t.sections; i++)
	{
		float x = t.section_rects[i].min.x;
		bool seen;
		foreach (v : xs[:n]) if (near(v, x)) seen = true;
		if (!seen) xs[n++] = x;
	}
	return n;
}

fn void open_grid(Harness* h, GridTest* t)
{
	h.frame(&grid_ui, t);
	h.click(t.button.center(), &grid_ui, t);
	h.frames(3, &grid_ui, t);
}

fn void grid_menu_opens_with_fixed_columns() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 2, .sections = 4 };
	h.frame(&grid_ui, &t);
	assert(!t.shown, "closed at first");
	open_grid(&h, &t);
	assert(t.shown, "clicking the button opens the menu");
	assert(t.in_menu, "the sections are in a menu");
	assert(distinct_columns(&t) == 2, "two columns, got %d", distinct_columns(&t));
	// Row-major flow: 0 1 / 2 3.
	assert(near(t.section_rects[0].min.y, t.section_rects[1].min.y), "sections 0 and 1 share a row");
	assert(t.section_rects[2].min.y > t.section_rects[0].max.y - 0.5f, "section 2 starts a new row");
	assert(near(t.section_rects[0].min.x, t.section_rects[2].min.x), "section 2 is under section 0");
	assert(t.section_rects[1].min.x > t.section_rects[0].max.x, "section 1 is right of section 0");
	// Columns are equally wide (at least the minimum) and the items fill them, like menu entries.
	assert(near(t.section_rects[0].width(), t.section_rects[1].width()), "equal columns");
	assert(t.section_rects[0].width() >= 140 - 0.5f, "min column width: %s", t.section_rects[0].width());
	assert(near(t.first_items[0].width(), t.second_items[0].width()), "items fill the column width");
	assert(t.first_items[0].width() >= 140 - 0.5f, "items are as wide as the column: %s", t.first_items[0].width());
	assert(t.first_items[1].min.y > t.section_rects[1].min.y + 10, "the heading and description come first");
}

fn void grid_menu_auto_columns() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 0, .sections = 3 };
	open_grid(&h, &t);
	assert(t.shown);
	assert(distinct_columns(&t) == 3, "auto: one column per section, got %d", distinct_columns(&t));
	GridTest u = { .columns = 0, .sections = 6 };
	Harness h2;
	h2.init();
	defer h2.free();
	open_grid(&h2, &u);
	assert(distinct_columns(&u) == 4, "auto: at most max_columns (4), got %d", distinct_columns(&u));
	assert(near(u.section_rects[4].min.x, u.section_rects[0].min.x), "the fifth section wraps to the second row");
}

fn void grid_menu_auto_columns_fit_width() @test
{
	GridMenu m = grid_menu::new("x").min_column_width(200).max_width(500);
	Harness h;
	h.init();
	defer h.free();
	h.frame(fn (Context* ctx, void* user) {}, null);
	assert(m.column_count(&h.ctx, 6, 200, 16) == 2, "two 200 pt columns fit in 500");
	assert(m.column_count(&h.ctx, 1, 200, 16) == 1, "never more columns than sections");
	assert(m.columns(5).column_count(&h.ctx, 1, 200, 16) == 5, "a fixed count wins");
}

fn void grid_menu_item_click_closes() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 2, .sections = 4 };
	open_grid(&h, &t);
	assert(t.shown);
	h.click(t.first_items[3].center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(t.clicked_item, "the item saw the click");
	assert(!t.shown, "clicking an item closes the menu");
	assert(!popup::is_any_open(&h.ctx));
}

fn void grid_menu_keep_open_and_heading_clicks() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 2, .sections = 2, .keep_checkbox = true };
	open_grid(&h, &t);
	assert(t.shown);
	h.click(t.checkbox.center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(t.flag, "the checkbox toggled");
	assert(t.shown, "a keep_open item keeps the menu open");
	// The heading of section 1 (above its first item).
	Pos2 heading = { t.first_items[1].center().x, t.section_rects[1].min.y + 4 };
	h.click(heading, &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(t.shown, "clicking a heading keeps the menu open");
	h.click(t.second_items[0].center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(!t.shown, "a normal item still closes it");
	// Without keep_open the checkbox closes the menu, like in a normal menu.
	t.keep_checkbox = false;
	open_grid(&h, &t);
	assert(t.shown);
	h.click(t.checkbox.center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(!t.shown, "an item without keep_open closes the menu");
}

fn void grid_menu_click_outside_closes() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 2, .sections = 2 };
	open_grid(&h, &t);
	assert(t.shown);
	h.click({ 900, 650 }, &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(!t.shown, "a click outside closes the menu");
}

fn void grid_menu_in_menu_bar() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 3, .sections = 3, .in_bar = true };
	open_grid(&h, &t);
	assert(t.shown, "the bar's grid menu opens");
	assert(t.in_menu);
	assert(distinct_columns(&t) == 3);
	assert(t.section_rects[0].min.y >= t.button.max.y - 0.5f, "the menu drops down below the bar button");
	h.click(t.first_items[2].center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(t.clicked_item && !t.shown, "an item click closes the bar's grid menu");
}

fn void grid_menu_nested_in_menu_is_sub_menu() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 0, .sections = 2, .nested = true };
	h.frame(&grid_ui, &t);
	h.click(t.outer_button.center(), &grid_ui, &t);
	h.frames(2, &grid_ui, &t);
	assert(!t.shown, "the grid is a sub-menu: closed until its button is hovered");
	// Hover the sub-menu button: the grid opens to its right.
	h.raw.events.push(event::pointer_moved(t.button.center()));
	h.frames(4, &grid_ui, &t);
	assert(t.shown, "hovering the sub-menu button opens the grid");
	assert(t.section_rects[0].min.x >= t.button.max.x - 0.5f, "the sub-menu opens to the right");
	assert(distinct_columns(&t) == 2);
	h.click(t.first_items[1].center(), &grid_ui, &t);
	h.frame(&grid_ui, &t);
	assert(t.clicked_item && !t.shown && !popup::is_any_open(&h.ctx), "an item click closes the whole menu");
}

fn void grid_menu_arrow_keys_cross_columns() @test
{
	Harness h;
	h.init();
	defer h.free();
	GridTest t = { .columns = 2, .sections = 2 };
	open_grid(&h, &t);
	assert(t.shown);
	h.ctx.memory().request_focus(t.first_ids[0]);
	h.frames(2, &grid_ui, &t);
	assert(h.ctx.memory().focus_id == t.first_ids[0]);
	h.key(ARROW_RIGHT);
	h.frames(2, &grid_ui, &t);
	assert(h.ctx.memory().focus_id == t.first_ids[1], "ArrowRight moves to the next column");
	h.key(ARROW_LEFT);
	h.frames(2, &grid_ui, &t);
	// Section 1 has a description, so its first item is level with section 0's second item.
	assert(h.ctx.memory().focus_id == t.second_ids[0], "ArrowLeft moves to the nearest item of the previous column");
	h.key(ARROW_LEFT);
	h.frames(2, &grid_ui, &t);
	assert(t.shown && h.ctx.memory().focus_id != t.second_ids[0], "ArrowLeft in the first column leaves the grid (to the menu button)");
	h.key(ARROW_DOWN);
	h.frames(2, &grid_ui, &t);
	assert(h.ctx.memory().focus_id == t.first_ids[0], "ArrowDown from the menu button enters the first item");
	assert(t.shown, "still open");
	h.key(ESCAPE);
	h.frames(2, &grid_ui, &t);
	assert(!t.shown, "Escape closes it");
}

struct ContextTest
{
	Rect target;
	bool shown;
	Rect item;
	bool clicked;
}

fn void context_ui(Context* ctx, void* user)
{
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		ContextTest* t = user;
		t.shown = false;
		Response r = ui.button("Right-click me");
		t.target = r.rect;
		grid_menu::new("").columns(2).context_menu(&r, fn (GridMenuUi* m, void* user) {
			ContextTest* t = user;
			t.shown = true;
			m.section("A", fn (Ui* ui, void* user) {
				ContextTest* t = user;
				Response b = ui.button("Item");
				t.item = b.rect;
				if (b.clicked()) t.clicked = true;
			}, t);
			m.section("B", fn (Ui* ui, void* user) { ui.button("Other"); }, t);
		}, t);
	}, user);
}

fn void grid_menu_as_context_menu() @test
{
	Harness h;
	h.init();
	defer h.free();
	ContextTest t;
	h.frame(&context_ui, &t);
	Pos2 at = t.target.center();
	h.raw.events.push(event::pointer_moved(at));
	h.frame(&context_ui, &t);
	h.raw.events.push(event::pointer_button(at, SECONDARY, true, {}));
	h.frame(&context_ui, &t);
	h.raw.events.push(event::pointer_button(at, SECONDARY, false, {}));
	h.frames(4, &context_ui, &t);
	assert(t.shown, "a secondary click opens the grid context menu");
	h.click(t.item.center(), &context_ui, &t);
	h.frame(&context_ui, &t);
	assert(t.clicked && !t.shown, "clicking an item closes it");
}

// ---------------------------------------------------------------------------
// Segmented control

struct SegTest
{
	usz selected;
	bool fill;
	bool disable_middle;
	bool changed;
	int changes;
	Response resp;
	float pos;            // the indicator's animated position
	float avail;
	Rect[4] segs;
	Id[4] seg_ids;
}

fn void seg_ui(Context* ctx, void* user)
{
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		SegTest* t = user;
		t.avail = ui.available_width();
		SegmentItem[4] items = {
			segment_item::new("Day").icon("D"),
			segment_item::new("Week").enabled(!t.disable_middle),
			segment_item::new("Month"),
			segment_item::new("Year"),
		};
		Response r = ui.add(&&segmented_control::new(&t.selected, &items).fill_width(t.fill).accessible_name("Range"));
		t.resp = r;
		t.changed = r.changed();
		if (r.changed()) t.changes++;
		float w = r.rect.width() / 4.0f;
		for (usz i = 0; i < 4; i++)
		{
			t.segs[i] = rect::from_min_size({ r.rect.min.x + w * (float)i, r.rect.min.y }, { w, r.rect.height() });
			t.seg_ids[i] = r.id.with_int(i);
		}
		t.pos = ui.ctx.animate_value_with_time(r.id.with("segmented_pos"), (float)t.selected, ui.style.animation_time);
	}, user);
}

fn void segmented_click_changes_selection() @test
{
	Harness h;
	h.init();
	defer h.free();
	SegTest t;
	h.frame(&seg_ui, &t);
	assert(t.selected == 0 && !t.changed);
	assert(near(t.segs[0].width(), t.segs[3].width()), "equal segments");
	h.click(t.segs[2].center(), &seg_ui, &t);
	assert(t.selected == 2, "clicking a segment selects it");
	assert(t.changes == 1, "changed() once, got %d", t.changes);
	h.frame(&seg_ui, &t);
	assert(!t.changed, "not changed when nothing happens");
	h.click(t.segs[2].center(), &seg_ui, &t);
	assert(t.selected == 2 && t.changes == 1, "clicking the selected segment changes nothing");
}

fn void segmented_animation_settles() @test
{
	Harness h;
	h.init();
	defer h.free();
	SegTest t;
	h.frame(&seg_ui, &t);
	assert(t.pos == 0.0f);
	h.click(t.segs[3].center(), &seg_ui, &t);
	assert(t.selected == 3);
	assert(t.pos > 0.0f && t.pos < 3.0f, "the indicator slides (at %s)", t.pos);
	h.frames(30, &seg_ui, &t);
	assert(t.pos == 3.0f, "the indicator settles on the selection (at %s)", t.pos);
}

fn void segmented_fill_width() @test
{
	Harness h;
	h.init();
	defer h.free();
	SegTest t = { .fill = true };
	h.frames(2, &seg_ui, &t);
	assert(near(t.resp.rect.width(), t.avail), "fills the width: %s of %s", t.resp.rect.width(), t.avail);
	SegTest u;
	h.frames(2, &seg_ui, &u);
	assert(u.resp.rect.width() < u.avail - 100, "without fill_width it is as wide as its content");
}

fn void segmented_min_segment_width() @test
{
	Harness h;
	h.init();
	defer h.free();
	SelRect sr;
	h.frame(fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			SelRect* s = user;
			s.rect = ui.add(&&segmented_control::from_labels(&s.sel, { "A", "B" }).min_segment_width(90)).rect;
			s.ui_rect = ui.segmented_control(&s.sel, { "A", "B", "C" }).rect;
		}, user);
	}, &sr);
	assert(near(sr.rect.width(), 180), "two segments of 90: %s", sr.rect.width());
	assert(sr.ui_rect.width() > 0, "Ui.segmented_control shows one");
}

struct SelRect
{
	usz sel;
	Rect rect;
	Rect ui_rect;
}

fn void segmented_arrow_keys_and_disabled() @test
{
	Harness h;
	h.init();
	defer h.free();
	SegTest t = { .disable_middle = true };
	h.frame(&seg_ui, &t);
	// A disabled segment can't be clicked.
	h.click(t.segs[1].center(), &seg_ui, &t);
	assert(t.selected == 0 && t.changes == 0, "a disabled segment is not selected by a click");
	// Focus the selected segment, then move with the arrow keys.
	h.ctx.memory().request_focus(t.seg_ids[0]);
	h.frames(2, &seg_ui, &t);
	assert(h.ctx.memory().focus_id == t.seg_ids[0]);
	h.key(ARROW_RIGHT);
	h.frame(&seg_ui, &t);
	assert(t.selected == 2, "ArrowRight skips the disabled segment, got %d", t.selected);
	assert(t.changes == 1 && t.changed, "an arrow key reports changed");
	h.frame(&seg_ui, &t);
	assert(h.ctx.memory().focus_id == t.seg_ids[2], "the focus follows the selection");
	h.key(ARROW_RIGHT);
	h.frame(&seg_ui, &t);
	assert(t.selected == 3);
	h.frame(&seg_ui, &t);
	h.key(ARROW_RIGHT);
	h.frame(&seg_ui, &t);
	assert(t.selected == 3, "ArrowRight on the last segment stays");
	assert(h.ctx.memory().focus_id == t.seg_ids[3], "and keeps the focus");
	h.key(ARROW_LEFT);
	h.frame(&seg_ui, &t);
	h.frame(&seg_ui, &t);
	h.key(ARROW_LEFT);
	h.frame(&seg_ui, &t);
	assert(t.selected == 0, "ArrowLeft twice from Year skips Week to Day, got %d", t.selected);
}

fn void segmented_accessibility_roles() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.enable_accesskit();
	SegTest t = { .selected = 1 };
	h.frames(2, &seg_ui, &t);
	h.frame(&seg_ui, &t);
	WidgetInfo* info = h.ctx.widgets_cur.info(t.seg_ids[1])!!;
	assert(info.role == RADIO_BUTTON, "a segment is a radio button");
	assert(info.has_selected && info.selected, "the selected segment reports it");
	assert(info.label == "Week");
	WidgetInfo* other = h.ctx.widgets_cur.info(t.seg_ids[0])!!;
	assert(other.has_selected && !other.selected);
}
