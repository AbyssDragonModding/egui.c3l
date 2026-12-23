<*
 Tests of the egui_dock `DockArea` UI (show/mod.rs, main_surface.rs, window_surface.rs, leaf.rs): rendering split
 layouts, clicking tabs, undocking tabs into floating windows and docking them back, closing a floating window,
 save / load / show, and the overlay modes (`DockArea.pointer_pass_through`, `DockArea.central_pass_through`). Headless:

   c3c compile-test -D EGUI_KITTEST 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_extras/**' 'src/egui_kittest/**' 'src/egui_dock/**' tests/egui_dock_ui_test.c3
*>
module egui_dock_ui_test;
import egui_dock, egui_dock::dock_state, egui, egui_kittest, emath, epaint, ecolor, std::io, std::math @norecurse;

// ----------------------------------------------------------------------------
// Test app: `int` tabs named "Tab N"

struct TestViewer (TabViewer{int})
{
	int[8] ui_calls;
	int closed;
	<* Add a button "Button N" to the body of tab N, counting its clicks in `clicks`. *>
	bool buttons;
	int[8] clicks;
	<* Show the tab bodies without scroll bars, as the overlay does. *>
	bool no_scroll_bars;
	<* `ui.available_size()` at the top of the body of tab N, last frame. *>
	Vec2[8] room;
}

fn Id TestViewer.id(&self, int* tab) @dynamic => egui::id::from_int((ulong)*tab + 1000);
fn WidgetText TestViewer.title(&self, int* tab) @dynamic => widget_text::from_str(string::tformat("Tab %d", *tab));
fn void TestViewer.ui(&self, Ui* ui, int* tab) @dynamic
{
	self.ui_calls[*tab]++;
	self.room[*tab] = ui.available_size();
	ui.label(string::tformat("Body of tab %d", *tab));
	if (self.buttons && ui.button(string::tformat("Button %d", *tab)).clicked()) self.clicks[*tab]++;
}
fn bool[2] TestViewer.scroll_bars(&self, int* tab) @dynamic => { !self.no_scroll_bars, !self.no_scroll_bars };
fn OnCloseResponse TestViewer.on_close(&self, int* tab) @dynamic
{
	self.closed++;
	return CLOSE;
}

struct TestApp
{
	DockState{int} dock;
	TestViewer viewer;
	bool pass_through;
}

<* Five tabs: [0 1] | ([2] over [3 4]). *>
fn DockState{int} five_tabs()
{
	DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
	Tree{int}* tree = dock.main_surface();
	NodeIndex[2] n = tree.split_right(node_index::root(), 0.5f, { 2 });
	tree.split_below(n[1], 0.5f, { 3, 4 });
	return dock;
}

fn void app_ui(Ui* ui, void* user)
{
	TestApp* app = user;
	dock_area::new{int}(&app.dock).show_inside(ui, &app.viewer);
}

fn Harness* new_harness(TestApp* app)
{
	return egui_kittest::harness::builder().with_size({ 800, 600 }).with_accessibility_check(false).build_ui(&app_ui, app);
}

<* The leaf holding `tab` on `surface`. *>
fn LeafNode{int}* leaf_of(DockState{int}* dock, int tab)
{
	TabPath path = dock.find_tab(tab)!!;
	return dock.leaf(path.node_path())!!;
}

// ----------------------------------------------------------------------------
// Rendering and clicking

fn void show_with_splits_renders_every_tab_title() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();
	for (int i = 0; i < 5; i++)
	{
		Node title = h.get_by_label(string::tformat("Tab %d", i));
		assert(title.rect().width() > 0.0f, "tab %d has no area", i);
	}
	// The active tab of each of the three leaves shows its body.
	assert(app.viewer.ui_calls[0] > 0 && app.viewer.ui_calls[2] > 0 && app.viewer.ui_calls[3] > 0);
	assert(app.viewer.ui_calls[1] == 0 && app.viewer.ui_calls[4] == 0);
	// Every leaf got a rect inside the screen.
	Rect screen = { { 0, 0 }, { 800, 600 } };
	foreach (&node : app.dock.main_surface().iter())
	{
		if (!node.is_leaf()) continue;
		Rect r = node.rect()!!;
		assert(r.width() > 50 && r.height() > 50 && screen.contains_rect(r));
	}
}

fn void clicking_a_tab_activates_it() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();
	assert(leaf_of(&app.dock, 1).active == 0);
	h.get_by_label("Tab 1").click();
	h.run();
	assert(leaf_of(&app.dock, 1).active == 1);
	assert(app.viewer.ui_calls[1] > 0, "the body of the clicked tab is shown");
	// The clicked leaf is focused.
	NodePath focused = app.dock.focused_leaf()!!;
	assert(focused == app.dock.find_tab(1)!!.node_path());

	h.get_by_label("Tab 4").click();
	h.run();
	assert(leaf_of(&app.dock, 4).active == 1);
	assert(leaf_of(&app.dock, 1).active == 1, "other leaves keep their active tab");
}

fn void closing_a_tab_with_its_button() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();
	// Leaf [2] has one tab: its close button is the only one in that leaf.
	Rect tab2 = h.get_by_label("Tab 2").rect();
	foreach (button : h.get_all_by_label("Close tab"))
	{
		Rect r = button.rect();
		if (r.center().y > tab2.min.y && r.center().y < tab2.max.y && r.min.x >= tab2.min.x - 1 && r.max.x <= tab2.max.x + 30)
		{
			button.click();
			break;
		}
	}
	h.run();
	assert(app.viewer.closed == 1);
	assert(@catch(app.dock.find_tab(2)), "tab 2 was closed");
	assert(app.dock.main_surface().num_tabs() == 4);
	assert(@catch(h.query_by_label("Tab 2")));
}

// ----------------------------------------------------------------------------
// Floating windows

fn void floating_window_shows_and_closes() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	SurfaceIndex window = app.dock.add_window({ 5 });
	app.dock.get_window_state_mut(window)!!.set_position({ 300, 200 }).set_size({ 200, 150 });
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();
	Node title = h.get_by_label("Tab 5");
	Rect window_rect = app.dock.get_window_state(window)!!.rect();
	assert(window_rect.contains(title.rect().center()), "the tab is shown inside the floating window");
	assert(app.viewer.ui_calls[5] > 0);

	// Close the window's only tab: the window surface goes away.
	Rect tab5 = title.rect();
	bool clicked;
	foreach (button : h.get_all_by_label("Close tab"))
	{
		Rect r = button.rect();
		if (window_rect.contains(r.center()) && r.center().y > tab5.min.y && r.center().y < tab5.max.y)
		{
			button.click();
			clicked = true;
			break;
		}
	}
	assert(clicked);
	h.run();
	assert(!app.dock.is_surface_valid(window), "the window surface was removed");
	assert(@catch(h.query_by_label("Tab 5")));
	assert(app.dock.main_surface().num_tabs() == 5, "the main surface keeps its tabs");
}

fn void minimize_and_restore_a_window() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	SurfaceIndex window = app.dock.add_window({ 5, 6 });
	app.dock.get_window_state_mut(window)!!.set_position({ 300, 200 }).set_size({ 250, 150 });
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();
	Rect window_rect = app.dock.get_window_state(window)!!.rect();
	float full_height = window_rect.height();
	// Shift-clicking the leaf's collapse button (its secondary action) minimizes the window.
	bool clicked;
	foreach (button : h.get_all_by_label("Collapse leaf"))
	{
		if (!window_rect.contains(button.rect().center())) continue;
		button.click_modifiers(egui::modifiers::SHIFT);
		clicked = true;
	}
	assert(clicked);
	h.run();
	assert(app.dock.get_window_state(window)!!.is_minimized());
	assert(app.dock.get_window_state(window)!!.rect().height() < full_height);
	assert(app.viewer.ui_calls[5] > 0);
	h.get_by_label("Expand window").click();
	h.run();
	assert(!app.dock.get_window_state(window)!!.is_minimized());
}

<* Drag from `from` to `to` in small steps, like a user. *>
fn void drag(Harness* h, Pos2 from, Pos2 to)
{
	h.hover_at(from);
	h.step();
	h.drag_at(from);
	h.step();
	for (int i = 1; i <= 10; i++)
	{
		h.hover_at(from + (to - from) * ((float)i / 10.0f));
		h.step();
	}
	h.step();
	h.drop_at(to);
	h.step();
	h.run();
}

fn void undock_into_window_and_dock_back() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	Harness* h = new_harness(&app);
	defer h.free();
	h.run();

	// Drag "Tab 1" into the top-left corner of the [3 4] leaf body: away from the drop buttons, so it becomes a
	// window.
	Rect leaf34 = app.dock.node_at(app.dock.find_tab(3)!!.node_path()).rect()!!;
	Pos2 from = h.get_by_label("Tab 1").rect().center();
	Pos2 to = leaf34.min + (Vec2){ 30, 60 };
	drag(h, from, to);
	TabPath moved = app.dock.find_tab(1)!!;
	assert(!moved.surface.is_main(), "tab 1 is in a window");
	assert(app.dock.surfaces_count() == 2);
	Rect window_rect = app.dock.get_window_state(moved.surface)!!.rect();
	assert(window_rect.width() > 0, "the window is shown");
	assert(window_rect.contains(h.get_by_label("Tab 1").rect().center()));

	// Drag it back onto the middle of the [2] leaf: the center drop button appends it there.
	Rect leaf2 = app.dock.node_at(app.dock.find_tab(2)!!.node_path()).rect()!!;
	Rect leaf0 = app.dock.node_at(app.dock.find_tab(0)!!.node_path()).rect()!!;
	from = h.get_by_label("Tab 1").rect().center();
	drag(h, from, leaf0.center());
	TabPath back = app.dock.find_tab(1)!!;

	assert(back.surface.is_main(), "tab 1 is docked again");
	assert(back.node_path() == app.dock.find_tab(0)!!.node_path(), "next to tab 0");
	assert(!app.dock.is_surface_valid(moved.surface), "the window is gone");
	assert(app.dock.main_surface().num_tabs() == 5);
}

// ----------------------------------------------------------------------------
// Persistence

fn void save_load_show_gives_the_same_layout() @test
{
	TestApp app = { .dock = five_tabs() };
	defer app.dock.free();
	SurfaceIndex window = app.dock.add_window({ 5 });
	app.dock.get_window_state_mut(window)!!.set_position({ 60, 300 }).set_size({ 200, 150 });
	Harness* h = new_harness(&app);
	defer h.free();
	h.get_by_label("Tab 4").click();
	h.run();
	h.run();

	String text = app.dock.to_text(mem);
	defer text.free(mem);
	TestApp loaded = { .dock = dock_state::from_text{int}(mem, text)!! };
	defer loaded.dock.free();
	Harness* h2 = new_harness(&loaded);
	defer h2.free();
	h2.run();

	for (int i = 0; i <= 5; i++)
	{
		String label = string::tformat("Tab %d", i);
		Rect a = h.get_by_label(label).rect();
		Rect b = h2.get_by_label(label).rect();
		assert(math::abs(a.min.x - b.min.x) < 1.0f && math::abs(a.min.y - b.min.y) < 1.0f, "%s moved", label);
		assert(app.dock.find_tab(i)!! == loaded.dock.find_tab(i)!!);
	}
	assert(leaf_of(&loaded.dock, 4).active == 1, "the active tab is restored");
	foreach (i, &node : app.dock.main_surface().iter())
	{
		if (!node.is_leaf()) continue;
		Rect a = node.rect()!!;
		Rect b = loaded.dock.main_surface().node_at((NodeIndex)i).rect()!!;
		assert(math::abs(a.width() - b.width()) < 1.0f && math::abs(a.height() - b.height()) < 1.0f);
	}
}

// ----------------------------------------------------------------------------
// Overlay mode: a plain Context loop, the dock shown with `show(ctx)` over the whole screen

struct Overlay
{
	Context ctx;
	RawInput raw;
	double time;
	TestApp app;
	FullOutput* last;
	<* Show with `DockArea.central_pass_through(true)`. *>
	bool central;
	<* Show with `DockArea.window_drag_docks(true)`. *>
	bool window_drag;
	<* Show with `DockArea.windows_movable(false)` (C3 extension). *>
	bool windows_locked;
}

fn void Overlay.init(&self, DockState{int} dock)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
	self.app.dock = dock;
}

fn void Overlay.free(&self)
{
	self.app.dock.free();
	self.raw.free(mem);
	self.ctx.free();
}

fn void overlay_frame(Context* ctx, void* user)
{
	Overlay* o = user;
	egui_dock::Style style = egui_dock::style::from_egui(&ctx.style);
	style.tab.tab_body.bg_fill = color32::TRANSPARENT;
	dock_area::new{int}(&o.app.dock)
		.style(style)
		.pointer_pass_through(true)
		.central_pass_through(o.central)
		.window_drag_docks(o.window_drag)
		.windows_movable(!o.windows_locked)
		.show(ctx, &o.app.viewer);
}

<* Run a frame; the returned output lives until the end of the caller's `@pool`. *>
fn FullOutput Overlay.frame(&self)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, &overlay_frame, self);
	self.raw.clear_events(mem);
	return out;
}

fn void Overlay.hover(&self, Pos2 p) => self.raw.events.push(event::pointer_moved(p));

<* Drag from `from` to `to` in small steps, a frame per step. *>
fn void Overlay.drag(&self, Pos2 from, Pos2 to)
{
	self.hover(from);
	self.frame();
	self.raw.events.push(event::pointer_button(from, PRIMARY, true, {}));
	self.frame();
	for (int i = 1; i <= 10; i++)
	{
		self.hover(from + (to - from) * ((float)i / 10.0f));
		self.frame();
	}
	// Rest over the target longer than `OverlayFeel.max_preference_time`, which keeps the source window preferred.
	for (int i = 0; i < 30; i++) self.frame();
	self.raw.events.push(event::pointer_button(to, PRIMARY, false, {}));
	self.frame();
	for (int i = 0; i < 3; i++) self.frame();
}

<* Does any shape of `out` cover `p`? *>
fn bool any_shape_at(FullOutput* out, Pos2 p)
{
	foreach (&s : out.shapes)
	{
		if (s.shape.kind == NOOP) continue;
		if (s.shape.visual_bounding_rect().intersect(s.clip_rect).contains(p)) return true;
	}
	return false;
}

<* The rect of the first text shape showing `text` (frame data of `out`). *>
fn Rect? text_rect(FullOutput* out, String text)
{
	foreach (&s : out.shapes)
	{
		if (s.shape.kind == TEXT && s.shape.text.galley.text() == text) return s.shape.visual_bounding_rect();
	}
	return NOT_FOUND~;
}

<* Is egui interested in the pointer, by every API a game integration may ask? *>
fn bool egui_wants(Context* ctx, bool expected)
{
	return ctx.wants_pointer_input() == expected && ctx.is_pointer_over_area() == expected
		&& ctx.egui_wants_pointer_input() == expected && ctx.is_pointer_over_egui() == expected;
}

fn void overlay_empty_dock_paints_nothing_and_passes_the_pointer() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new{int}(mem, {});
		o.init(dock);
		defer o.free();
		o.frame();
		o.hover({ 400, 300 });
		FullOutput out = o.frame();
		out = o.frame();
		assert(out.shapes.len() == 0, "an empty transparent dock paints nothing");
		assert(egui_wants(&o.ctx, false), "the pointer goes to the game");
	};
}

fn void overlay_floating_windows_over_a_transparent_dock() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new{int}(mem, {});
		SurfaceIndex w = dock.add_window({ 0, 1 });
		dock.get_window_state_mut(w)!!.set_position({ 100, 100 }).set_size({ 250, 180 });
		o.init(dock);
		defer o.free();
		for (int i = 0; i < 3; i++) o.frame();
		Rect window_rect = o.app.dock.get_window_state(w)!!.rect();
		assert(window_rect.contains((Pos2){ 200, 200 }));

		// Empty space: nothing painted there, egui does not want the pointer.
		o.hover({ 600, 450 });
		FullOutput out = o.frame();
		out = o.frame();
		assert(!any_shape_at(&out, { 600, 450 }), "empty dock space is transparent");
		assert(egui_wants(&o.ctx, false), "clicks on empty space reach the game");

		// Over the window: tab bar and tab body.
		o.hover({ 120, 112 });
		out = o.frame();
		out = o.frame();
		assert(any_shape_at(&out, { 120, 112 }));
		assert(egui_wants(&o.ctx, true), "the tab bar takes the pointer");
		o.hover({ 220, 220 });
		o.frame();
		o.frame();
		assert(egui_wants(&o.ctx, true), "the tab body takes the pointer");
	};
}

fn void overlay_docked_tabs_take_the_pointer() @test
{
	@pool()
	{
		Overlay o;
		o.init(five_tabs());
		defer o.free();
		for (int i = 0; i < 3; i++) o.frame();
		Rect leaf34 = o.app.dock.node_at(o.app.dock.find_tab(3)!!.node_path()).rect()!!;
		Rect leaf01 = o.app.dock.node_at(o.app.dock.find_tab(0)!!.node_path()).rect()!!;

		o.hover(leaf01.min + (Vec2){ 20, 10 }); // the tab bar
		o.frame();
		o.frame();
		assert(egui_wants(&o.ctx, true), "docked tab bar");
		o.hover(leaf34.center()); // a (transparent) tab body
		FullOutput out = o.frame();
		out = o.frame();
		assert(egui_wants(&o.ctx, true), "docked tab body");
		assert(o.app.viewer.ui_calls[3] > 0);
	};
}

fn void overlay_undock_and_redock_with_the_pointer() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new{int}(mem, {});
		SurfaceIndex w = dock.add_window({ 0, 1 });
		dock.get_window_state_mut(w)!!.set_position({ 100, 100 }).set_size({ 250, 180 });
		o.init(dock);
		defer o.free();
		for (int i = 0; i < 2; i++) o.frame();
		FullOutput out = o.frame();

		// Drag "Tab 1" out of the window onto the middle of the empty, transparent main surface: it docks there.
		Rect window_rect = o.app.dock.get_window_state(w)!!.rect();
		Pos2 tab1 = text_rect(&out, "Tab 1")!!.center();
		assert(window_rect.contains(tab1));
		o.drag(tab1, { 400, 300 }); // the centre drop button of the empty main surface
		TabPath p1 = o.app.dock.find_tab(1)!!;
		assert(p1.surface.is_main(), "tab 1 docked on the main surface");
		assert(o.app.dock.find_tab(0)!!.surface == w, "tab 0 stays in the window");

		// The docked tab now takes the pointer; the window too.
		o.hover({ 400, 300 });
		o.frame();
		o.frame();
		assert(egui_wants(&o.ctx, true), "the docked tab takes the pointer");

		// Drag it out again into a new floating window: drop it on its own body, away from the drop buttons.
		Rect leaf = o.app.dock.node_at(p1.node_path()).rect()!!;
		o.drag(leaf.min + (Vec2){ 30, 12 }, leaf.min + (Vec2){ 60, 200 });
		TabPath again = o.app.dock.find_tab(1)!!;
		assert(!again.surface.is_main(), "tab 1 is floating again");
		assert(o.app.dock.main_surface().num_tabs() == 0);
		Rect new_window = o.app.dock.get_window_state(again.surface)!!.rect();
		assert(new_window.width() > 0);

		// The main surface is empty again: transparent and click-through away from the windows.
		Pos2 empty = { 790, 590 };
		assert(!new_window.contains(empty) && !o.app.dock.get_window_state(w)!!.rect().contains(empty));
		o.hover(empty);
		out = o.frame();
		out = o.frame();
		assert(!any_shape_at(&out, empty));
		assert(egui_wants(&o.ctx, false));
	};
}


// ----------------------------------------------------------------------------
// Overlay mode with a pass-through central node (`DockArea.central_pass_through`)

<* Press and release the primary button at `p`, a frame each (and one more for the effects). *>
fn void Overlay.click(&self, Pos2 p)
{
	self.hover(p);
	self.frame();
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame();
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame();
	self.frame();
}

<* The rect of the central node. *>
fn Rect Overlay.central_rect(&self) => self.app.dock.node_at(self.app.dock.central_node()!!).rect()!!;

fn void overlay_central_node_passes_the_pointer() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new_with_central{int}(mem);
		dock.push_to_first_leaf(0);
		dock.push_to_first_leaf(1);
		dock.main_surface().split_below(dock.central_node()!!.node, 0.6f, { 2 });
		o.init(dock);
		o.central = true;
		o.app.viewer.buttons = true;
		defer o.free();
		for (int i = 0; i < 3; i++) o.frame();
		Rect central = o.central_rect();
		Rect leaf01 = o.app.dock.node_at(o.app.dock.find_tab(0)!!.node_path()).rect()!!;
		Rect leaf2 = o.app.dock.node_at(o.app.dock.find_tab(2)!!.node_path()).rect()!!;
		assert(central.width() > 400 && central.height() > 200, "the central node keeps most of the screen: %s", central);
		assert(o.app.dock.leaf(o.app.dock.central_node()!!)!!.viewport.eq(central), "its viewport is its rect");

		// Over the central node: nothing painted, egui does not want the pointer.
		foreach (p : (Pos2[]){ central.center(), central.min + (Vec2){ 10, 10 }, central.max - (Vec2){ 10, 10 } })
		{
			o.hover(p);
			FullOutput out = o.frame();
			out = o.frame();
			assert(!any_shape_at(&out, p), "the central node is transparent at %s", p);
			assert(egui_wants(&o.ctx, false), "the pointer over the central node goes to the game at %s", p);
		}

		// A click on the central node is the game's: egui does not use the pointer, no tab changes.
		o.raw.events.push(event::pointer_button(central.center(), PRIMARY, true, {}));
		o.frame();
		assert(!o.ctx.is_using_pointer() && egui_wants(&o.ctx, false), "a press on the central node is not egui's");
		o.raw.events.push(event::pointer_button(central.center(), PRIMARY, false, {}));
		o.frame();
		o.frame();
		assert(leaf_of(&o.app.dock, 0).active == 1 && o.app.dock.main_surface().num_tabs() == 3);

		// Over the docked leaves, their tab bars and the separators: egui takes the pointer.
		foreach (p : (Pos2[]){ leaf01.min + (Vec2){ 40, 10 }, leaf01.center(), leaf2.center(), leaf2.min + (Vec2){ 40, 10 },
			{ (leaf01.max.x + central.min.x) / 2, central.center().y }, { central.center().x, (central.max.y + leaf2.min.y) / 2 } })
		{
			o.hover(p);
			o.frame();
			o.frame();
			assert(egui_wants(&o.ctx, true), "egui takes the pointer at %s", p);
		}

		// The tab bar takes clicks: activate "Tab 0".
		FullOutput out = o.frame();
		Rect title0 = text_rect(&out, "Tab 0")!!;
		o.click(title0.center());
		assert(leaf_of(&o.app.dock, 0).active == 0, "clicking a tab title activates it");

		// The leaf contents take clicks: the button in the body of tab 2.
		out = o.frame();
		Rect button2 = text_rect(&out, "Button 2")!!;
		assert(leaf2.contains(button2.center()));
		o.click(button2.center());
		assert(o.app.viewer.clicks[2] == 1, "the button in the tab body was clicked: %d", o.app.viewer.clicks[2]);

		// The separator between the leaf and the central node still drags.
		SplitNode* root = &o.app.dock.main_surface().node_at(0).split_;
		float before = root.fraction;
		Pos2 sep = { (leaf01.max.x + central.min.x) / 2, central.center().y };
		o.drag(sep, sep + (Vec2){ 60, 0 });
		assert(root.fraction > before + 0.05f, "the separator moved: %f -> %f", before, root.fraction);
	};
}

fn void overlay_dock_beside_the_central_node() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new_with_central{int}(mem);
		SurfaceIndex w = dock.add_window({ 0, 1 });
		dock.get_window_state_mut(w)!!.set_position({ 520, 380 }).set_size({ 250, 180 });
		o.init(dock);
		o.central = true;
		defer o.free();
		for (int i = 0; i < 2; i++) o.frame();
		FullOutput out = o.frame();

		// Only the central node on the main surface: transparent everywhere but the window.
		o.hover({ 300, 150 });
		out = o.frame();
		out = o.frame();
		assert(!any_shape_at(&out, { 300, 150 }) && egui_wants(&o.ctx, false));

		// Drag "Tab 1" out of the window onto the left split button of the central node (the whole screen).
		Rect window_rect = o.app.dock.get_window_state(w)!!.rect();
		Pos2 tab1 = text_rect(&out, "Tab 1")!!.center();
		assert(window_rect.contains(tab1));
		egui_dock::Style style = egui_dock::style::from_egui(&o.ctx.style);
		Rect hover = o.central_rect().shrink(style.overlay.button_spacing);
		float button = math::min(math::min((hover.width() - 2 * style.overlay.button_spacing) / 3.0f,
			(hover.height() - 2 * style.overlay.button_spacing) / 3.0f), style.overlay.max_button_size);
		o.drag(tab1, hover.center() - (Vec2){ button + style.overlay.button_spacing, 0 });

		TabPath p1 = o.app.dock.find_tab(1)!!;
		Tree{int}* tree = o.app.dock.main_surface();
		assert(p1.surface.is_main() && p1.node == 1 && tree.is_central(2), "tab 1 docked left of the central node");
		assert(tree.node_at(0).kind == HORIZONTAL && tree.node_at(2).tabs_count() == 0);

		// The pointer over the central node still goes to the game; over the docked tab it is egui's.
		for (int i = 0; i < 2; i++) o.frame();
		Rect central = o.central_rect();
		Rect leaf = o.app.dock.node_at(p1.node_path()).rect()!!;
		assert(leaf.max.x <= central.min.x && central.width() > leaf.width());
		Pos2 game = { central.min.x + 100, 150 };
		assert(!window_rect.contains(game));
		o.hover(game);
		out = o.frame();
		out = o.frame();
		assert(!any_shape_at(&out, game), "the central node is still transparent");
		assert(egui_wants(&o.ctx, false), "the pointer over the central node goes to the game");
		o.hover(leaf.center());
		o.frame();
		o.frame();
		assert(egui_wants(&o.ctx, true), "the docked tab takes the pointer");

		// Dragging the docked tab onto the middle of the central node does not put it there.
		o.app.viewer = {};
		o.drag(leaf.min + (Vec2){ 30, 12 }, central.center());
		assert(tree.is_central(o.app.dock.central_node()!!.node) && tree.node_at(o.app.dock.central_node()!!.node).tabs_count() == 0);

		// Closing the last docked tab leaves the central node alone on the main surface.
		TabPath p = o.app.dock.find_tab(1)!!;
		if (p.surface.is_main())
		{
			(void)o.app.dock.remove_tab(p)!!;
			assert(tree.len() == 1 && tree.is_central(0));
		}
	};
}

// ----------------------------------------------------------------------------
// Docking a floating window by dragging it (`DockArea.window_drag_docks`), with the overlay's setup:
// `central_pass_through(true)` and one tab per floating window from `add_window`

<* An overlay with a central node and a floating window per tab of `tabs`, at `positions` (250x180 each). *>
fn void Overlay.init_windows(&self, int[] tabs, Pos2[] positions, bool window_drag = true)
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	foreach (i, tab : tabs)
	{
		SurfaceIndex w = dock.add_window({ tab });
		dock.get_window_state_mut(w)!!.set_position(positions[i]).set_size({ 250, 180 });
	}
	self.init(dock);
	self.central = true;
	self.window_drag = window_drag;
	for (int i = 0; i < 3; i++) self.frame();
}

<* A point on the empty part of the tab bar of the window holding `tab` (between its title and close-all button). *>
fn Pos2 Overlay.window_tab_bar(&self, int tab)
{
	Rect leaf = self.app.dock.node_at(self.app.dock.find_tab(tab)!!.node_path()).rect()!!;
	return { leaf.max.x - 60, leaf.min.y + 12 };
}

<* The centre of the central node's left split button. *>
fn Pos2 Overlay.central_left_button(&self)
{
	egui_dock::Style style = egui_dock::style::from_egui(&self.ctx.style);
	Rect hover = self.central_rect().shrink(style.overlay.button_spacing);
	float button = math::min(math::min((hover.width() - 2 * style.overlay.button_spacing) / 3.0f,
		(hover.height() - 2 * style.overlay.button_spacing) / 3.0f), style.overlay.max_button_size);
	return hover.center() - (Vec2){ button + style.overlay.button_spacing, 0 };
}

fn void overlay_window_drag_docks_beside_the_central_node() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0 }, { { 520, 380 } });
		defer o.free();
		SurfaceIndex w = o.app.dock.find_tab(0)!!.surface;
		o.drag(o.window_tab_bar(0), o.central_left_button());

		TabPath p0 = o.app.dock.find_tab(0)!!;
		Tree{int}* tree = o.app.dock.main_surface();
		assert(p0.surface.is_main() && p0.node == 1 && tree.is_central(2), "tab 0 docked left of the central node");
		assert(tree.node_at(0).kind == HORIZONTAL && tree.node_at(2).tabs_count() == 0);
		assert(!o.app.dock.is_surface_valid(w) && o.app.dock.valid_surface_indices().len == 1, "the window is gone");
		for (int i = 0; i < 2; i++) o.frame();
		assert(o.central_rect().width() > o.app.dock.node_at(p0.node_path()).rect()!!.width(), "the central node keeps most of the space");
	};
}

fn void overlay_window_drag_merges_into_another_window() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0, 1 }, { { 60, 80 }, { 480, 360 } });
		defer o.free();
		SurfaceIndex w0 = o.app.dock.find_tab(0)!!.surface;
		SurfaceIndex w1 = o.app.dock.find_tab(1)!!.surface;
		o.drag(o.window_tab_bar(0), o.window_tab_bar(1));
		assert(!o.app.dock.is_surface_valid(w0), "the dragged window is gone");
		LeafNode{int}* leaf = o.app.dock.leaf({ w1, 0 })!!;
		assert(leaf.tabs() == (int[]){ 1, 0 } && leaf.active == 1, "the tabs merged, the dropped one active");
		assert(o.app.dock.main_surface().num_tabs() == 0);
	};
}

fn void overlay_window_drag_to_empty_space_moves_it() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0 }, { { 520, 380 } });
		defer o.free();
		SurfaceIndex w = o.app.dock.find_tab(0)!!.surface;
		Rect before = o.app.dock.get_window_state(w)!!.rect();
		Pos2 from = o.window_tab_bar(0);
		// Over the central node, away from its drop buttons.
		o.drag(from, { 120, 40 });
		assert(o.app.dock.is_surface_valid(w) && o.app.dock.find_tab(0)!!.surface == w, "still floating");
		assert(o.app.dock.main_surface().num_tabs() == 0);
		Rect after = o.app.dock.get_window_state(w)!!.rect();
		assert(after.min.x < before.min.x - 300 && after.min.y < before.min.y - 300, "the window moved: %s -> %s", before, after);
	};
}

<* C3 extension: with `DockArea.windows_movable(false)` a floating window stays put when its tab bar is dragged. *>
fn void overlay_windows_movable_false_keeps_windows_in_place() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0 }, { { 520, 380 } });
		defer o.free();
		o.windows_locked = true;
		SurfaceIndex w = o.app.dock.find_tab(0)!!.surface;
		Rect before = o.app.dock.get_window_state(w)!!.rect();
		o.drag(o.window_tab_bar(0), { 120, 40 });
		Rect after = o.app.dock.get_window_state(w)!!.rect();
		assert(o.app.dock.find_tab(0)!!.surface == w, "still floating");
		assert(after.min == before.min, "the window did not move: %s -> %s", before, after);
	};
}

fn void overlay_window_drag_never_targets_itself() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0 }, { { 100, 60 } });
		defer o.free();
		SurfaceIndex w = o.app.dock.find_tab(0)!!.surface;
		// Drag a little: the pointer stays over the window's own tab bar (the window moves with it), and over the
		// central node away from its buttons.
		Pos2 from = o.window_tab_bar(0);
		Pos2 to = from + (Vec2){ 60, 30 };
		o.hover(from);
		o.frame();
		o.raw.events.push(event::pointer_button(from, PRIMARY, true, {}));
		o.frame();
		for (int i = 1; i <= 10; i++)
		{
			o.hover(from + (to - from) * ((float)i / 10.0f));
			o.frame();
		}
		for (int i = 0; i < 30; i++) o.frame();
		State state = egui_dock::state::load(&o.ctx, egui::id::unique("egui_dock::DockArea"));
		assert(state.has_window_drag && state.window_drag_leaf.surface == w, "the window drag started");
		assert(state.has_dnd && state.dnd.hover.dst.surface_address().is_main(), "the drop target is the central node, not the window");
		o.raw.events.push(event::pointer_button(to, PRIMARY, false, {}));
		o.frame();
		o.frame();
		assert(o.app.dock.find_tab(0)!!.surface == w && o.app.dock.tree_at(w).len() == 1, "the window is unchanged");
		assert(o.app.dock.main_surface().num_tabs() == 0);
		assert(!egui_dock::state::load(&o.ctx, egui::id::unique("egui_dock::DockArea")).has_window_drag, "the drag ended");
	};
}

fn void overlay_window_drag_is_off_by_default() @test
{
	@pool()
	{
		Overlay o;
		o.init_windows({ 0 }, { { 520, 380 } }, window_drag: false);
		defer o.free();
		SurfaceIndex w = o.app.dock.find_tab(0)!!.surface;
		Rect before = o.app.dock.get_window_state(w)!!.rect();
		o.drag(o.window_tab_bar(0), o.central_left_button());
		assert(o.app.dock.find_tab(0)!!.surface == w && o.app.dock.main_surface().num_tabs() == 0, "nothing docked");
		assert(o.app.dock.get_window_state(w)!!.rect().min.x < before.min.x - 100, "the window only moved");
	};
}

<*
 The overlay's report: the body of a tab in a floating window (no scroll bars) fills the window and follows its
 resizes (it stayed 534x333 in a 560x756 window, a `ScrollArea` shrinking to its last contents).
*>
fn void overlay_window_body_follows_the_window_size() @test
{
	@pool()
	{
		Overlay o;
		DockState{int} dock = dock_state::new_with_central{int}(mem);
		SurfaceIndex w = dock.add_window({ 0 });
		dock.get_window_state_mut(w)!!.set_position({ 10, 120 }).set_size({ 560, 756 });
		o.init(dock);
		o.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 1920, 1080 });
		o.central = true;
		o.app.viewer.no_scroll_bars = true;
		defer o.free();
		for (int i = 0; i < 4; i++) o.frame();
		Rect window = o.app.dock.get_window_state(w)!!.rect();
		Rect viewport = o.app.dock.leaf({ w, 0 })!!.viewport;
		Vec2 room = o.app.viewer.room[0];
		assert(window.eq(rect::from_min_size({ 10, 120 }, { 560, 756 })), "the window: %s", window);
		assert(room.x == 534 && viewport.width() - room.x == viewport.height() - room.y, "the body fills the window: %s in %s", room, viewport);

		// Resize by the bottom-right corner.
		o.drag(window.max - (Vec2){ 3, 3 }, window.max + (Vec2){ 400, 150 });
		for (int i = 0; i < 3; i++) o.frame();
		Rect resized = o.app.dock.get_window_state(w)!!.rect();
		assert(resized.width() > window.width() + 300 && resized.height() > window.height() + 100, "resized: %s", resized);
		Vec2 grown = o.app.viewer.room[0] - room;
		assert(grown == resized.size() - window.size(), "the body follows the resize: %s for %s", grown, resized);
	};
}
