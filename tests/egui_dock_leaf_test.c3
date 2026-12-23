<*
 Tests of the leaf UI of egui_dock (`src/egui_dock/leaf.c3`, Rust: widgets/dock_area/show/leaf.rs): the Rust unit test
 `tab_body_ids_differ_between_surfaces` under its name, plus headless egui_kittest runs of a `DockArea`: tab titles,
 selecting a tab by clicking it, the close button and middle click (closeable and non-closeable tabs), the tab context
 menu's Close and Eject, scrolling an overflowing tab bar, and the add button. Headless:

   c3c compile-test -D EGUI_KITTEST 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_extras/**' 'src/egui_kittest/**' 'src/egui_dock/**' tests/egui_dock_leaf_test.c3
*>
module egui_dock_leaf_test;
import egui_dock, egui, emath, egui_kittest, std::io;

<* A tab viewer of `int` tabs titled "Tab N", whose body is a "Content N" label. *>
struct LeafViewer (TabViewer{int})
{
	<* The tab that `is_closeable` refuses (0: none). *>
	int non_closeable;
	<* How often `on_add` was called, and with which path. *>
	int added;
	NodePath added_path;
}

fn Id LeafViewer.id(&self, int* tab) @dynamic => egui::id::new("leaf_test_tab").with_int((ulong)*tab);
fn WidgetText LeafViewer.title(&self, int* tab) @dynamic => widget_text::from_str(string::tformat("Tab %d", *tab));
fn void LeafViewer.ui(&self, Ui* ui, int* tab) @dynamic => (void)ui.label(string::tformat("Content %d", *tab));
fn bool LeafViewer.is_closeable(&self, int* tab) @dynamic => *tab != self.non_closeable;
fn void LeafViewer.on_add(&self, NodePath path) @dynamic
{
	self.added++;
	self.added_path = path;
}

struct LeafApp
{
	DockState{int} dock;
	LeafViewer viewer;
	bool add_buttons;
}

fn void show_app(Ui* ui, void* state)
{
	LeafApp* app = state;
	dock_area::new{int}(&app.dock).show_add_buttons(app.add_buttons).show_inside(ui, &app.viewer);
}

fn Harness* new_harness(LeafApp* app, Vec2 size = { 600, 400 })
{
	Harness* harness = harness::builder().with_size(size).build_ui_state(&show_app, app);
	harness.run();
	return harness;
}

fn LeafNode{int}* main_leaf(LeafApp* app) => app.dock.main_surface().leaf(node_index::root())!!;

fn bool has_label(Harness* harness, String label) => @ok(harness.query_by_label(label));

// ----------------------------------------------------------------------------
// Rust unit test (show/leaf.rs)

<* show/leaf.rs `tab_body_ids_differ_between_surfaces`. *>
fn void tab_body_ids_differ_between_surfaces() @test
{
	Id dock_area_id = egui::id::new("dock-area");
	Id tab_id = egui::id::new("same-tab");
	NodeIndex node = node_index::root();

	NodePath main = { surface_index::main_(), node };
	NodePath detached = { (SurfaceIndex)1, node };

	assert(egui_dock::tab_body_id(dock_area_id, main, tab_id) != egui_dock::tab_body_id(dock_area_id, detached, tab_id));
}

// ----------------------------------------------------------------------------
// DockArea runs

fn void leaf_draws_tab_titles_and_active_body() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1, 2, 3 }) };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	assert(has_label(harness, "Tab 1"));
	assert(has_label(harness, "Tab 2"));
	assert(has_label(harness, "Tab 3"));
	assert(harness.get_by_label("Tab 1").is_selected(), "the first tab is the active one");
	assert(has_label(harness, "Content 1"));
	assert(!has_label(harness, "Content 2"));
	// Every tab is closeable, so each has a close button.
	assert(harness.get_all_by_label("Close tab").len == 3);
}

fn void leaf_click_selects_tab() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1, 2, 3 }) };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	harness.get_by_label("Tab 2").click();
	harness.run();

	assert(main_leaf(&app).active == 1);
	assert(has_label(harness, "Content 2"));
	assert(!has_label(harness, "Content 1"));
	assert(harness.get_by_label("Tab 2").is_selected());
	NodePath focused = app.dock.focused_leaf()!!;
	assert(focused == node_path::MAIN_ROOT);
}

fn void leaf_close_button_and_middle_click() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1, 2, 3 }), .viewer = { .non_closeable = 2 } };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	// The non-closeable tab 2 has no close button.
	Node[] close_buttons = harness.get_all_by_label("Close tab");
	assert(close_buttons.len == 2);
	// The first close button belongs to tab 1.
	assert(close_buttons[0].rect().center().x < harness.get_by_label("Tab 2").rect().min.x);
	close_buttons[0].click();
	harness.run();
	assert(main_leaf(&app).tabs().len == 2);
	assert(!has_label(harness, "Tab 1"));

	// A middle click closes a closeable tab, but not a non-closeable one.
	harness.get_by_label("Tab 2").click_button(MIDDLE);
	harness.run();
	assert(main_leaf(&app).tabs().len == 2);
	assert(has_label(harness, "Tab 2"));

	$if EGUI_MIDDLE_CLICKED:
		harness.get_by_label("Tab 3").click_button(MIDDLE);
		harness.run();
		assert(main_leaf(&app).tabs().len == 1);
		assert(!has_label(harness, "Tab 3"));
		assert(*main_leaf(&app).tab_at(0) == 2);
	$endif
}

<*
 Whether egui reports `Response.middle_clicked()`. The egui port's `Context.interact` only sets the primary and
 secondary click flags so far, so a middle click never closes a tab yet; turn this on once it sets the middle one.
*>
const bool EGUI_MIDDLE_CLICKED = true;

fn void leaf_context_menu_close() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1, 2, 3 }), .viewer = { .non_closeable = 3 } };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	harness.get_by_label("Tab 2").click_secondary();
	harness.run();
	assert(has_label(harness, "Eject"));
	harness.get_by_label("Close").click();
	harness.run();
	assert(main_leaf(&app).tabs().len == 2);
	assert(!has_label(harness, "Tab 2"));
	assert(!has_label(harness, "Close"), "the menu closes");

	// A non-closeable tab's menu has no Close entry.
	harness.get_by_label("Tab 3").click_secondary();
	harness.run();
	assert(has_label(harness, "Eject"));
	assert(!has_label(harness, "Close"));
}

fn void leaf_context_menu_eject() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1, 2, 3 }) };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	harness.get_by_label("Tab 3").click_secondary();
	harness.run();
	harness.get_by_label("Eject").click();
	harness.run();

	assert(main_leaf(&app).tabs().len == 2);
	TabPath ejected = app.dock.find_tab(3)!!;
	assert(!ejected.surface.is_main(), "the tab moved to a window surface");
	assert(has_label(harness, "Tab 3"), "the window shows the tab");
}

fn void leaf_many_tabs_scroll_the_tab_bar() @test => @pool()
{
	int[30] tabs;
	foreach (i, &t : tabs) *t = (int)i + 1;
	LeafApp app = { .dock = dock_state::new{int}(mem, &tabs) };
	defer app.dock.free();
	Harness* harness = new_harness(&app, { 300, 200 });
	defer harness.free();

	assert(main_leaf(&app).scroll == 0.0f);
	Rect tab_rect = harness.get_by_label("Tab 1").rect();
	harness.hover_at(tab_rect.center());
	harness.run();
	harness.event(event::mouse_wheel(POINT, { 0.0f, -200.0f }, egui::MODIFIERS_NONE));
	harness.run_steps(20);

	float scroll = main_leaf(&app).scroll;
	assert(scroll < 0.0f, "the tab bar scrolled (%f)", scroll);
	Rect moved = harness.get_by_label("Tab 1").rect();
	assert(moved.min.x < tab_rect.min.x, "the tabs moved left");
}

fn void leaf_add_button_calls_on_add() @test => @pool()
{
	LeafApp app = { .dock = dock_state::new{int}(mem, { 1 }), .add_buttons = true };
	defer app.dock.free();
	Harness* harness = new_harness(&app);
	defer harness.free();

	assert(app.viewer.added == 0);
	harness.get_by_label("Add tab").click();
	harness.run();
	assert(app.viewer.added == 1);
	assert(app.viewer.added_path == node_path::MAIN_ROOT);
}
