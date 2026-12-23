<*
 Tests of `Flex` and `CssGrid` inside egui_dock tabs: tab bodies are scroll areas in a `DockArea`, they can be
 hidden (another tab active), resized (a split moved), shown twice at once (two leaves), and float in a window.
 Each case checks exact rects against the tab body and that the layout settles without further discard passes.
 Headless:

   c3c compile-test -D EGUI_KITTEST 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_extras/**' 'src/egui_kittest/**' 'src/egui_dock/**' tests/egui_flex_dock_test.c3
*>
module egui_flex_dock_test;
import egui_dock, egui_dock::dock_state, egui, egui_kittest, emath, epaint, std::io, std::math @norecurse;

const float GAP = 4;
const float ICON = 32;
const int ICON_COUNT = 23;
const int LEGEND_COUNT = 9;
const String[3] FORM_LABELS = { "Name", "Refresh rate", "Opacity of the overlay" };

<* What one tab drew last frame (tabs 0..3 show the toolbar, 4 the icon grid, 5 the legend, 6 the settings form). *>
struct TabRects
{
	<* `ui.available_rect_before_wrap()` at the top of the tab body. *>
	Rect body;
	<* Toolbar: the two buttons and the text edit growing between them. *>
	Rect button_a, edit, button_b;
	<* Grids: every cell's widget rect. *>
	Rect[32] cells;
	int cell_count;
	<* Grids: the container's response rect. *>
	Rect container;
	int shown;
}

struct FlexViewer (TabViewer{int})
{
	TabRects[8] tabs;
	DString[8] texts;
	DString[3] form;
}

fn Id FlexViewer.id(&self, int* tab) @dynamic => egui::id::from_int((ulong)*tab + 2000);
fn WidgetText FlexViewer.title(&self, int* tab) @dynamic => widget_text::from_str(string::tformat("Tab %d", *tab));

fn void FlexViewer.ui(&self, Ui* ui, int* tab) @dynamic
{
	TabRects* t = &self.tabs[*tab];
	t.shown++;
	t.body = ui.available_rect_before_wrap();
	t.cell_count = 0;
	switch (*tab)
	{
		case 4: self.icon_grid(ui, t);
		case 5: self.legend(ui, t);
		case 6: self.settings_form(ui, t);
		default: self.toolbar(ui, *tab);
	}
}

struct ToolbarCall { FlexViewer* viewer; int tab; }

<* A row: [A] [text edit growing into the rest] [B]. Each tab gets its own id_salt. *>
fn void FlexViewer.toolbar(&self, Ui* ui, int tab)
{
	ToolbarCall call = { self, tab };
	flex::row().gap(GAP).align_items(CENTER).id_salt(string::tformat("toolbar%d", tab)).show(ui, fn (FlexUi* f, void* user) {
		ToolbarCall* c = user;
		TabRects* t = &c.viewer.tabs[c.tab];
		t.button_a = f.add(flex_item::none(), &&button::new("A")).rect;
		t.edit = f.add(flex_item::grow(1), &&text_edit::singleline(&c.viewer.texts[c.tab]).desired_width(emath::VEC2_INFINITY.x)).rect;
		t.button_b = f.add(flex_item::none(), &&button::new("B")).rect;
	}, &call);
}

<* auto_fill(px(32)) of fixed-size icon buttons. *>
fn void FlexViewer.icon_grid(&self, Ui* ui, TabRects* t)
{
	Track[1] columns = { track::auto_fill(track::px(ICON)) };

	InnerResponse r = css_grid::new().columns(&columns).auto_rows(track::px(ICON)).gap(GAP).id_salt("icons").show(ui, fn (GridUi* g, void* user) {
		TabRects* t = user;
		for (int i = 0; i < ICON_COUNT; i++)
		{
			t.cells[t.cell_count++] = g.add(grid_item::new(), &&button::new("i")).rect;
		}
	}, t);
	t.container = r.response.rect;
}

<* auto_fill(minmax(px(90), fr(1))) of icon + label cells. *>
fn void FlexViewer.legend(&self, Ui* ui, TabRects* t)
{
	Track[1] columns = { track::auto_fill(track::minmax(track::px(90), track::fr(1))) };
	InnerResponse r = css_grid::new().columns(&columns).gap(GAP).id_salt("legend").show(ui, fn (GridUi* g, void* user) {
		TabRects* t = user;
		for (int i = 0; i < LEGEND_COUNT; i++)
		{
			InnerResponse cell = g.add_ui(grid_item::new(), fn (Ui* ui, void* user) {
				ui.horizontal(fn (Ui* ui, void* user) {
					ui.add(&&button::new("o"));
					ui.label(string::tformat("Series %d", (int)(iptr)user));
				}, user);
			}, (void*)(iptr)i);
			t.cells[t.cell_count++] = cell.response.rect;
		}
	}, t);
	t.container = r.response.rect;
}

<* columns(auto, fr(1)): labels on the left, text edits filling the right column. *>
fn void FlexViewer.settings_form(&self, Ui* ui, TabRects* t)
{
	Track[2] columns = { track::auto(), track::fr(1) };
	InnerResponse r = css_grid::new().columns(&columns).gap2({ 8, GAP }).align_items(CENTER).id_salt("form").show(ui, fn (GridUi* g, void* user) {
		FlexViewer* v = user;
		TabRects* t = &v.tabs[6];
		foreach (i, name : FORM_LABELS)
		{
			t.cells[t.cell_count++] = g.add(grid_item::new(), &&label::new(name)).rect;
			InnerResponse cell = g.add_ui(grid_item::new(), fn (Ui* ui, void* user) {
				ui.add(&&text_edit::singleline((DString*)user).desired_width(emath::VEC2_INFINITY.x));
			}, &v.form[i]);
			t.cells[t.cell_count++] = cell.response.rect;
		}
	}, self);
	t.container = r.response.rect;
}

struct DockApp
{
	DockState{int} dock;
	FlexViewer viewer;
}

fn void DockApp.free(&self)
{
	self.dock.free();
	foreach (&s : self.viewer.texts) s.free();
	foreach (&s : self.viewer.form) s.free();
}

fn void dock_app_ui(Ui* ui, void* user)
{
	DockApp* app = user;
	dock_area::new{int}(&app.dock).show_inside(ui, &app.viewer);
}

fn Harness* new_harness(DockApp* app, Vec2 size = { 800, 600 })
{
	return egui_kittest::harness::builder().with_size(size).with_accessibility_check(false).build_ui(&dock_app_ui, app);
}

<* `[left] | [right]`, the split at `fraction`. *>
fn DockState{int} two_leaves(int[] left, int[] right, float fraction = 0.5f)
{
	DockState{int} dock = dock_state::new{int}(mem, left);
	dock.main_surface().split_right(node_index::root(), fraction, right);
	return dock;
}

fn void set_root_fraction(DockApp* app, float fraction)
{
	app.dock.main_surface().node_at(node_index::root()).split_.fraction = fraction;
}

fn bool near(float a, float b, float eps = 0.75f) => math::abs(a - b) <= eps;
fn bool same_rect(Rect a, Rect b) => a.min == b.min && a.max == b.max;

<* Steps until nothing asks for another pass, then checks the last frame asked for no discard. *>
fn void settle(Harness* h)
{
	h.run();
	h.run_steps(2);
	assert(h.output().platform_output.request_discard_reasons.len() == 0, "the layout settled without a discard");
}

fn void assert_toolbar(TabRects* t)
{
	assert(t.button_a.width() > 0 && t.edit.width() > 0 && t.button_b.width() > 0);
	assert(near(t.button_a.min.x, t.body.min.x), "A starts at the body's left edge: %s vs %s", t.button_a.min.x, t.body.min.x);
	assert(near(t.edit.min.x, t.button_a.max.x + GAP), "edit after A: %s vs %s", t.edit.min.x, t.button_a.max.x + GAP);
	assert(near(t.button_b.min.x, t.edit.max.x + GAP), "B after the edit: %s vs %s", t.button_b.min.x, t.edit.max.x + GAP);
	assert(near(t.button_b.max.x, t.body.max.x), "B ends at the body's right edge: %s vs %s", t.button_b.max.x, t.body.max.x);
	// Centred on one line.
	assert(near(t.button_a.center().y, t.edit.center().y) && near(t.button_b.center().y, t.edit.center().y));
}

<* The number of columns auto_fill(px(ICON)) fits into `width`. *>
fn int icon_columns(float width) => math::max(1, (int)math::floor((width + GAP) / (ICON + GAP)));

fn void assert_icon_grid(TabRects* t)
{
	assert(t.cell_count == ICON_COUNT);
	int cols = icon_columns(t.body.width());
	for (int i = 0; i < ICON_COUNT; i++)
	{
		Rect r = t.cells[i];
		float x = t.body.min.x + (float)(i % cols) * (ICON + GAP);
		float y = t.body.min.y + (float)(i / cols) * (ICON + GAP);
		assert(near(r.min.x, x) && near(r.min.y, y), "icon %d at %s,%s, expected %s,%s (%d columns)", i, r.min.x, r.min.y, x, y, cols);
		assert(near(r.width(), ICON) && near(r.height(), ICON), "icon %d is %sx%s", i, r.width(), r.height());
		assert(r.max.x <= t.body.max.x + 0.5f, "icon %d inside the body", i);
	}
	int rows = (ICON_COUNT + cols - 1) / cols;
	assert(near(t.container.height(), (float)rows * ICON + (float)(rows - 1) * GAP), "grid height %s for %d rows", t.container.height(), rows);
}

// ----------------------------------------------------------------------------

fn void flex_toolbar_fills_a_dock_tab() @test
{
	DockApp app = { .dock = two_leaves({ 0 }, { 4 }) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	assert_toolbar(&app.viewer.tabs[0]);
	// The text edit took the room the buttons left.
	TabRects* t = &app.viewer.tabs[0];
	assert(t.edit.width() > t.body.width() - 100, "edit width %s of %s", t.edit.width(), t.body.width());
}

fn void icon_grid_fills_a_dock_tab() @test
{
	DockApp app = { .dock = two_leaves({ 0 }, { 4 }) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	assert_icon_grid(&app.viewer.tabs[4]);
}

fn void moving_the_split_reflows_flex_and_grid() @test
{
	DockApp app = { .dock = two_leaves({ 0 }, { 4 }) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	float wide = app.viewer.tabs[4].body.width();
	int cols_before = icon_columns(wide);

	// Give the right leaf (the icon grid) most of the width.
	set_root_fraction(&app, 0.2f);
	settle(h);
	TabRects* icons = &app.viewer.tabs[4];
	assert(icons.body.width() > wide + 100, "the right leaf grew: %s -> %s", wide, icons.body.width());
	assert(icon_columns(icons.body.width()) > cols_before);
	assert_icon_grid(icons);
	assert_toolbar(&app.viewer.tabs[0]);

	// And back the other way: the toolbar's leaf is now the wide one.
	set_root_fraction(&app, 0.8f);
	settle(h);
	assert(icon_columns(icons.body.width()) < cols_before);
	assert_icon_grid(icons);
	assert_toolbar(&app.viewer.tabs[0]);
}

fn void resizing_the_window_reflows_every_frame() @test
{
	DockApp app = { .dock = two_leaves({ 0 }, { 4 }) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	// A window dragged smaller one step at a time: each frame is right without waiting for a discard.
	for (float w = 800; w >= 360; w -= 40)
	{
		h.set_size({ w, 600 });
		h.step();
		assert_icon_grid(&app.viewer.tabs[4]);
		assert_toolbar(&app.viewer.tabs[0]);
	}
}

fn void hidden_tab_keeps_its_layout() @test
{
	// Toolbar and icon grid share one leaf.
	DockState{int} dock = dock_state::new{int}(mem, { 0, 4 });
	DockApp app = { .dock = dock };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	TabRects first = app.viewer.tabs[0];
	assert_toolbar(&first);

	h.get_by_label("Tab 4").click();
	settle(h);
	assert_icon_grid(&app.viewer.tabs[4]);

	// Back to the toolbar: the remembered sizes lay it out on the first frame, with no discard.
	h.get_by_label("Tab 0").click();
	h.step();
	h.step();
	assert(h.output().platform_output.request_discard_reasons.len() == 0);
	assert_toolbar(&app.viewer.tabs[0]);
	assert(same_rect(app.viewer.tabs[0].edit, first.edit) && same_rect(app.viewer.tabs[0].button_b, first.button_b));
}

fn void same_toolbar_in_two_leaves_keeps_separate_state() @test
{
	// Two toolbars side by side, in leaves of different widths.
	DockApp app = { .dock = two_leaves({ 0 }, { 1 }, 0.3f) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	TabRects* left = &app.viewer.tabs[0];
	TabRects* right = &app.viewer.tabs[1];
	assert_toolbar(left);
	assert_toolbar(right);
	assert(right.edit.width() > left.edit.width() + 200, "each edit fills its own leaf: %s vs %s", left.edit.width(), right.edit.width());
}

fn void legend_grid_in_a_floating_window() @test
{
	DockApp app = { .dock = dock_state::new{int}(mem, { 0 }) };
	defer app.free();
	app.dock.add_window({ 5 });
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	TabRects* t = &app.viewer.tabs[5];
	assert(t.shown > 0 && t.cell_count == LEGEND_COUNT, "the window's tab was shown");
	float w = t.body.width();
	int cols = math::max(1, (int)math::floor((w + GAP) / (90 + GAP)));
	cols = math::min(cols, LEGEND_COUNT);
	// auto_fill keeps the empty repeats, so every column is the same 1fr share of the full width.
	int fill = math::max(1, (int)math::floor((w + GAP) / (90 + GAP)));
	float col_w = (w - (float)(fill - 1) * GAP) / (float)fill;
	for (int i = 0; i < LEGEND_COUNT; i++)
	{
		Rect r = t.cells[i];
		float x = t.body.min.x + (float)(i % fill) * (col_w + GAP);
		assert(near(r.min.x, x, 1), "cell %d at %s, expected %s", i, r.min.x, x);
		assert(r.width() >= 89 && near(r.width(), col_w, 1), "cell %d is %s wide, expected %s", i, r.width(), col_w);
		assert(r.max.x <= t.body.max.x + 0.5f);
	}
	assert(cols >= 1);
	assert_toolbar(&app.viewer.tabs[0]);
}

fn void settings_form_lines_up_its_columns() @test
{
	DockApp app = { .dock = two_leaves({ 0 }, { 6 }) };
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	settle(h);
	TabRects* t = &app.viewer.tabs[6];
	assert(t.cell_count == 6);
	float label_w = 0;
	for (int i = 0; i < 3; i++) label_w = math::max(label_w, t.cells[i * 2].width());
	for (int i = 0; i < 3; i++)
	{
		Rect label = t.cells[i * 2];
		Rect edit = t.cells[i * 2 + 1];
		assert(near(label.min.x, t.body.min.x), "label %d at the left edge", i);
		assert(near(edit.min.x, t.body.min.x + label_w + 8), "edit %d at %s, expected %s", i, edit.min.x, t.body.min.x + label_w + 8);
		assert(near(edit.max.x, t.body.max.x), "edit %d fills to %s, body ends at %s", i, edit.max.x, t.body.max.x);
		assert(near(label.center().y, edit.center().y), "row %d centred", i);
	}
	assert(t.cells[2].min.y > t.cells[0].max.y && t.cells[4].min.y > t.cells[2].max.y, "one row per setting");
}

fn void every_tab_in_one_dock_is_stable() @test
{
	// Everything at once, in a small window, several frames in a row.
	DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
	Tree{int}* tree = dock.main_surface();
	NodeIndex[2] n = tree.split_right(node_index::root(), 0.5f, { 4 });
	tree.split_below(n[1], 0.5f, { 6 });
	dock.add_window({ 5 });
	DockApp app = { .dock = dock };
	defer app.free();
	Harness* h = new_harness(&app, { 640, 420 });
	defer h.free();
	settle(h);
	TabRects before = app.viewer.tabs[4];
	for (int i = 0; i < 5; i++)
	{
		h.step();
		assert(h.output().platform_output.request_discard_reasons.len() == 0);
	}
	assert_toolbar(&app.viewer.tabs[0]);
	assert_icon_grid(&app.viewer.tabs[4]);
	assert(same_rect(app.viewer.tabs[4].cells[ICON_COUNT - 1], before.cells[ICON_COUNT - 1]));
	assert(app.viewer.tabs[5].shown > 0 && app.viewer.tabs[6].shown > 0);
}
