<*
 Tests of the egui_dock data model (phase 1 of the egui_dock port): the Rust unit tests of egui_dock 0.23.0 under
 their Rust names, its doc examples (`doc_*`), the tree / dock operations, `Style` and `TabViewer` defaults, and the
 text persistence (`DockState.to_text` / `dock_state::from_text`). Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_dock/**' tests/egui_dock_test.c3
*>
module egui_dock_test;
import egui_dock, egui, emath, epaint, ecolor, std::io, std::collections::list, std::math @norecurse;

enum OverlayTab
{
	CHECKS,
	ITEMS,
	NOTES,
	MAP,
	ARCHIPELAGO,
}

<* Rust test helper `struct Tab(u64)` with `PartialEq`. *>
struct TestTab
{
	ulong v;
}

fn bool TestTab.equals(self, TestTab other) => self.v == other.v;

fn bool keep_all(TestTab* tab, void* user) => true;

// ----------------------------------------------------------------------------
// Rust unit tests

<* dock_state/mod.rs `retain_none_then_push`. *>
fn void retain_none_then_push() @test
{
	DockState{int} t = dock_state::new{int}(mem, {});
	defer t.free();
	t.push_to_focused_leaf(0);
	TabPath i = t.find_tab(0)!!;
	(void)t.remove_tab(i);
	t.retain_tabs(fn (tab, user) => false);
	t.push_to_focused_leaf(0);
	assert(@ok(t.find_tab(0)));
}

<* tree/mod.rs `remove_and_retain`: checks that `retain` works after removing a node. *>
fn void remove_and_retain() @test
{
	Tree{TestTab} tree = tree::new{TestTab}(mem, {});
	defer tree.free();
	tree.push_to_focused_leaf({ 0 });
	NodeTabIndex n0 = tree.find_tab({ 0 })!!;
	tree.split_below(n0.node, 0.5, { { 1 } });

	NodeTabIndex i1 = tree.find_tab({ 1 })!!;
	(void)tree.remove_tab(i1.node, i1.tab);
	assert(tree.nodes.len() == 1);

	tree.retain_tabs(&keep_all);
	assert(@ok(tree.find_tab({ 0 })));
}

<* tree/mod.rs `retain_trailing_empty`: whether `retain_tabs` works correctly with trailing `Empty` nodes. *>
fn void retain_trailing_empty() @test
{
	Tree{TestTab} tree = tree::new{TestTab}(mem, {});
	defer tree.free();
	tree.push_to_focused_leaf({ 0 });
	tree.nodes.push(node::empty{TestTab}());
	tree.nodes.push(node::empty{TestTab}());

	tree.retain_tabs(&keep_all);
	assert(@ok(tree.find_tab({ 0 })));
}

fn int[] tabs_of(Tree{int}* tree)
{
	List{int} out;
	out.init(tmem);
	TabIter{int} it = tree.tabs();
	while (try tab = it.next()) out.push(*tab);
	return out.array_view();
}

<* tree/tab_iter.rs `test_tabs_iter`. *>
fn void test_tabs_iter() @test
{
	Tree{int} tree = tree::new{int}(mem, { 1, 2, 3 });
	defer tree.free();
	assert(tabs_of(&tree) == (int[]){ 1, 2, 3 });

	tree.push_to_first_leaf(4);
	assert(tabs_of(&tree) == (int[]){ 1, 2, 3, 4 });

	tree.push_to_first_leaf(5);
	assert(tabs_of(&tree) == (int[]){ 1, 2, 3, 4, 5 });

	tree.push_to_focused_leaf(6);
	assert(tabs_of(&tree) == (int[]){ 1, 2, 3, 4, 5, 6 });

	assert(tree.num_tabs() == tabs_of(&tree).len);
}

// ----------------------------------------------------------------------------
// Rust doc examples

fn int[] all_int_tabs(DockState{int}* dock)
{
	List{int} out;
	out.init(tmem);
	dock.@iter_all_tabs(; TabPath path, int* tab) {
		out.push(*tab);
	};
	return out.array_view();
}

fn String[] all_string_tabs(DockState{String}* dock)
{
	List{String} out;
	out.init(tmem);
	dock.@iter_all_tabs(; TabPath path, String* tab) {
		out.push(*tab);
	};
	return out.array_view();
}

<* `DockState::filter_map_tabs` (the tab type stays `int` in C3: odd tabs times ten). *>
fn void doc_dock_state_filter_map_tabs() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1, 2, 3 });
	defer dock.free();
	DockState{int} mapped = dock.filter_map_tabs(mem, fn int?(int* tab, void* user) {
		if (*tab % 2 == 1) return *tab * 10;
		return egui_dock::NOT_FOUND~;
	});
	defer mapped.free();
	assert(all_int_tabs(&mapped) == (int[]){ 10, 30 });
}

<* `DockState::map_tabs`. *>
fn void doc_dock_state_map_tabs() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1, 2, 3 });
	defer dock.free();
	DockState{int} mapped = dock.map_tabs(mem, fn (tab, user) => *tab + 100);
	defer mapped.free();
	assert(all_int_tabs(&mapped) == (int[]){ 101, 102, 103 });
}

<* `DockState::filter_tabs`. *>
fn void doc_dock_state_filter_tabs() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "tab1", "tab2", "outlier" });
	defer dock.free();
	DockState{String} filtered = dock.filter_tabs(mem, fn (tab, user) => tab.starts_with("tab"));
	defer filtered.free();
	String[] tabs = all_string_tabs(&filtered);
	assert(tabs.len == 2 && tabs[0] == "tab1" && tabs[1] == "tab2");
}

<* `DockState::retain_tabs`. *>
fn void doc_dock_state_retain_tabs() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "tab1", "tab2", "outlier" });
	defer dock.free();
	dock.retain_tabs(fn (tab, user) => tab.starts_with("tab"));
	String[] tabs = all_string_tabs(&dock);
	assert(tabs.len == 2 && tabs[0] == "tab1" && tabs[1] == "tab2");
}

<* `Tree::num_tabs`. *>
fn void doc_tree_num_tabs() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "node 1", "node 2", "node 3" });
	defer dock.free();
	assert(dock.main_surface().num_tabs() == 3);

	NodeIndex[2] ab = dock.main_surface_mut().split_left(node_index::root(), 0.5, { "tab 4", "tab 5" });
	assert(dock.main_surface().num_tabs() == 5);

	dock.main_surface_mut().remove_leaf(ab[0]);
	assert(dock.main_surface().num_tabs() == 2);
}

<* `Tree::root_node` / `root_node_mut` and `LeafNode` access. *>
fn void doc_tree_root_node() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "single tab" });
	defer dock.free();
	Node{String}* root_node = dock.main_surface().root_node()!!;
	assert(root_node.tabs()!!.len == 1 && root_node.tabs()!![0] == "single tab");

	LeafNode{String}* root_as_leaf = dock.main_surface_mut().root_node_mut()!!.get_leaf_mut()!!;
	root_as_leaf.tabs_.push("partner tab");
	String[] tabs = root_node.tabs()!!;
	assert(tabs.len == 2 && tabs[0] == "single tab" && tabs[1] == "partner tab");
}

<* `Tree::split_tabs` and `Tree::split`. *>
fn void doc_tree_split() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "tab 1", "tab 2" });
	defer dock.free();

	// At this point, the main surface only contains the leaf with tab 1 and 2.
	assert(dock.main_surface().root_node()!!.is_leaf());

	// Split the node, giving 50% of the space to the new nodes and 50% to the old ones.
	NodeIndex[2] on = dock.main_surface_mut().split_tabs(node_index::root(), BELOW, 0.5, { "tab 3" });
	assert(dock.main_surface().root_node()!!.is_parent());
	assert(dock[surface_index::MAIN][on[0]].is_leaf());
	assert(dock[surface_index::main_()][on[1]].is_leaf());

	DockState{String} dock2 = dock_state::new{String}(mem, { "tab 1", "tab 2" });
	defer dock2.free();
	NodeIndex[2] on2 = dock2.main_surface_mut().split(node_index::root(), BELOW, 0.5, node::leaf_with{String}(mem, { "tab 3" }));
	assert(dock2.main_surface().root_node()!!.is_parent());
	assert(dock2[0][on2[0]].is_leaf() && dock2[0][on2[1]].is_leaf());
}

<* `Node::tabs`, `Node::tabs_mut`, `Node::append_tab`. *>
fn void doc_node_tabs() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1, 2, 3, 4, 5, 6 });
	defer dock.free();
	bool has4;
	foreach (t : dock.main_surface().root_node()!!.tabs()!!) if (t == 4) has4 = true;
	assert(has4);

	int[] tabs = dock.main_surface_mut().root_node_mut()!!.tabs_mut()!!;
	tabs[0] = 7;
	tabs[5] = 8;
	assert(dock.main_surface().root_node()!!.tabs()!! == (int[]){ 7, 2, 3, 4, 5, 8 });

	DockState{String} d2 = dock_state::new{String}(mem, { "a tab" });
	defer d2.free();
	assert(d2.main_surface().root_node()!!.tabs_count() == 1);
	d2.main_surface_mut().root_node_mut()!!.append_tab("another tab");
	assert(d2.main_surface().root_node()!!.tabs_count() == 2);
}

<* The "Trees" example of lib.rs: tab2 left of tab1 (20%), tab3 below tab2. *>
fn void doc_lib_trees() @test
{
	DockState{String} dock = dock_state::new{String}(mem, { "tab1" });
	defer dock.free();
	Tree{String}* surface = dock.main_surface_mut();
	NodeIndex[2] on = surface.split_left(node_index::root(), 0.20, { "tab2" });
	surface.split_below(on[1], 0.5, { "tab3" });
	// root: horizontal; left (1) = vertical {tab2 (3), tab3 (4)}; right (2) = tab1
	assert(surface.node_at(0).is_horizontal() && surface.node_at(0).split_.fraction == 0.20f);
	assert(surface.node_at(1).is_vertical());
	assert(surface.node_at(2).tabs()!![0] == "tab1");
	assert(surface.node_at(3).tabs()!![0] == "tab2");
	assert(surface.node_at(4).tabs()!![0] == "tab3");
	assert(surface.num_tabs() == 3);
}

<* The "Surfaces" example of lib.rs and `DockState::get_window_state_mut`. *>
fn void doc_lib_surfaces() @test
{
	DockState{String} dock = dock_state::new{String}(mem, {});
	defer dock.free();
	SurfaceIndex surface_index = dock.add_window({ "Window Tab" });
	egui_dock::WindowState* window_state = dock.get_window_state_mut(surface_index)!!;
	window_state.set_position(pos2::ZERO);
	window_state.set_size(vec2::splat(100.0));
	assert(surface_index == 1 && dock.surfaces_count() == 2);
	assert(window_state.next_position()!! == pos2::ZERO);
	assert(window_state.next_size()!! == vec2::splat(100.0));
	assert(!@ok(window_state.next_position()));
	assert(window_state.rect().eq(rect::NOTHING));
	assert(!@ok(dock.get_window_state(0)));
}

<* The "Translations" example of lib.rs. *>
fn void doc_lib_translations() @test
{
	Translations pl = translations::english();
	pl.tab_context_menu.close_button = "Zamknij zakładkę";
	DockState{int} dock = dock_state::new{int}(mem, {}).with_translations(pl);
	defer dock.free();
	assert(dock.translations.tab_context_menu.close_button == "Zamknij zakładkę");
	assert(dock.translations.tab_context_menu.eject_button == "Eject");
	dock.translations.leaf.close_all_button = "ウィンドウを閉じる";
	assert(dock.translations.leaf.close_all_button == "ウィンドウを閉じる");
	assert(dock.translations.accessibility.expand_window_button == "Expand window");
}

<* `NodeIndex` arithmetic (node_index.rs). *>
fn void doc_node_index() @test
{
	NodeIndex root = node_index::root();
	assert(root.left() == 1 && root.right() == 2);
	assert(!@ok(root.parent()));
	assert(((NodeIndex)5).parent()!! == 2 && ((NodeIndex)6).parent()!! == 2);
	assert(root.level() == 1 && ((NodeIndex)1).level() == 2 && ((NodeIndex)6).level() == 3 && ((NodeIndex)7).level() == 4);
	assert(((NodeIndex)1).is_left() && ((NodeIndex)2).is_right());
	assert(root.children_at(1).start == 1 && root.children_at(1).end == 3);
	assert(root.children_left(2).start == 3 && root.children_left(2).end == 5);
	assert(root.children_right(2).start == 5 && root.children_right(2).end == 7);
	assert(node_path::MAIN_ROOT.left_node() == node_path::new(0, 1));
	assert(tab_path::from_node_path(node_path::new(1, 2), 3) == tab_path::new(1, 2, 3));
	assert(tab_path::new(1, 2, 3).node_path() == node_path::new(1, 2));
	assert(Split.LEFT.is_left_right() && Split.BELOW.is_top_bottom() && !Split.ABOVE.is_left_right());
}

// ----------------------------------------------------------------------------
// Dock operations

fn void leaf_tab_operations() @test
{
	LeafNode{int} leaf = leaf_node::new{int}(mem, { 1, 2, 3 });
	defer leaf.free();
	leaf.set_active_tab(2)!!;
	assert(leaf.active == 2);
	assert(!@ok(leaf.set_active_tab(3)));
	assert(leaf.remove_tab(0)!! == 1);
	assert(leaf.active == 1 && leaf.len() == 2);
	leaf.insert_tab(0, 9);
	assert(leaf.active == 0 && *leaf.tab_at(0) == 9 && leaf.tabs() == (int[]){ 9, 2, 3 });
	leaf.append_tab(4);
	assert(leaf.active == 3);
	assert(!@ok(leaf.remove_tab(10)));
	ActiveTab{int} a = leaf.active_focused()!!;
	assert(*a.tab == 4);
}

fn void move_tab_insert_append_split() @test
{
	DockState{OverlayTab} dock = dock_state::new{OverlayTab}(mem, { CHECKS, ITEMS, NOTES });
	defer dock.free();
	NodeIndex[2] on = dock.main_surface().split_right(0, 0.7, { MAP });
	// Reorder inside the same node: NOTES to the front.
	dock.move_tab(tab_path::new(0, on[0], 2), tab_destination::node(node_path::new(0, on[0]), tab_insert::insert(0)));
	assert(dock[0][on[0]].tabs()!! == (OverlayTab[]){ NOTES, CHECKS, ITEMS });
	// Append ITEMS to the MAP leaf.
	dock.move_tab(tab_path::new(0, on[0], 2), tab_destination::node(node_path::new(0, on[1]), tab_insert::append()));
	assert(dock[0][on[1]].tabs()!! == (OverlayTab[]){ MAP, ITEMS });
	assert(dock[0][on[1]].get_leaf()!!.active == 1);
	// Split CHECKS below the MAP leaf.
	dock.move_tab(tab_path::new(0, on[0], 1), tab_destination::node(node_path::new(0, on[1]), tab_insert::split(BELOW)));
	TabPath p = dock.find_tab(CHECKS)!!;
	assert(dock[0][p.node].tabs()!!.len == 1 && dock[0][p.node.parent()!!].is_vertical());
	// Moving a single tab inside its own node is a no-op.
	dock.move_tab(p, tab_destination::node(p.node_path(), tab_insert::append()));
	assert(dock.find_tab(CHECKS)!! == p);
	assert(dock.main_surface().num_tabs() == 4);
}

fn void move_tab_out_and_back_removes_window() @test
{
	DockState{OverlayTab} dock = dock_state::new{OverlayTab}(mem, { CHECKS, ITEMS });
	defer dock.free();
	SurfaceIndex w = dock.detach_tab(tab_path::new(0, 0, 1), rect::from_min_size({ 10, 20 }, { 100, 50 }));
	assert(w == 1 && dock.surfaces_count() == 2);
	egui_dock::WindowState* ws = dock.get_window_state_mut(w)!!;
	assert(ws.next_position()!! == (Pos2){ 10, 20 });
	assert(ws.next_size()!! == (Vec2){ 80, 40 });   // 0.8 of the rect when detaching from the main surface
	assert(dock.find_tab(ITEMS)!!.surface == w);
	// Move it back: the emptied window surface is removed.
	dock.move_tab(dock.find_tab(ITEMS)!!, tab_destination::node(node_path::MAIN_ROOT, tab_insert::append()));
	assert(dock.surfaces_count() == 1);
	assert(dock.main_surface().root_node()!!.tabs()!! == (OverlayTab[]){ CHECKS, ITEMS });
	// A window in the middle is replaced by an EMPTY surface and reused by the next window.
	SurfaceIndex a = dock.add_window({ NOTES });
	SurfaceIndex b = dock.add_window({ MAP });
	assert(a == 1 && b == 2);
	dock.move_tab(tab_path::new(a, 0, 0), tab_destination::window(rect::from_min_size({ 0, 0 }, { 10, 10 })));
	assert(dock.surfaces_count() == 4 && dock.surfaces[1].is_empty());
	TabPath notes = dock.find_tab(NOTES)!!;
	assert(notes.surface == 3);
	dock.remove_leaf(notes.node_path());
	assert(dock.surfaces_count() == 3);
	assert(dock.add_window({ ARCHIPELAGO }) == 1);
}

fn void move_tab_to_empty_surface() @test
{
	DockState{OverlayTab} dock = dock_state::new{OverlayTab}(mem, { CHECKS, ITEMS });
	defer dock.free();
	SurfaceIndex w = dock.add_window({ NOTES });
	(void)dock.remove_tab(tab_path::new(0, 0, 0));
	TabPath items = dock.find_tab(ITEMS)!!;
	(void)dock.remove_tab(items);   // the main tree is now without nodes
	assert(dock.main_surface().is_empty());
	dock.move_tab(dock.find_tab(NOTES)!!, tab_destination::empty_surface(0));
	assert(dock.main_surface().root_node()!!.tabs()!! == (OverlayTab[]){ NOTES });
	assert(!dock.is_surface_valid(w) && dock.surfaces_count() == 1);
}

fn void push_and_focus() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1 });
	defer dock.free();
	NodeIndex[2] on = dock.split(node_path::MAIN_ROOT, RIGHT, 0.5, node::leaf{int}(mem, 2));
	assert(dock.focused_leaf()!! == node_path::new(0, on[1]));
	dock.push_to_focused_leaf(3);
	assert(dock[0][on[1]].tabs()!! == (int[]){ 2, 3 });
	dock.set_focused_node_and_surface(node_path::new(0, on[0]));
	dock.push_to_focused_leaf(4);
	assert(dock[0][on[0]].tabs()!! == (int[]){ 1, 4 });
	assert(*dock.find_active_focused()!!.tab == 4);
	dock.set_active_tab(tab_path::new(0, on[0], 0))!!;
	assert(*dock.find_active_focused()!!.tab == 1);
	assert(!@ok(dock.set_active_tab(tab_path::new(0, on[0], 5))));
	assert(@catch(dock.set_active_tab(tab_path::new(0, 0, 0))) == egui_dock::NON_LEAF_NODE);
	assert(@catch(dock.set_active_tab(tab_path::new(7, 0, 0))) == egui_dock::INVALID_SURFACE);
	assert(@catch(dock.node(node_path::new(0, 99))) == egui_dock::INVALID_NODE);
	dock.set_focused_node_and_surface(node_path::new(0, 0));   // not a leaf: no focus
	assert(!@ok(dock.focused_leaf()));
	dock.push_to_first_leaf(5);
	assert(dock[0][on[0]].tabs()!! == (int[]){ 1, 4, 5 });
	// Removing the focused leaf moves focus to its sibling.
	dock.set_focused_node_and_surface(node_path::new(0, on[0]));
	dock.remove_leaf(node_path::new(0, on[0]));
	assert(dock.main_surface().len() == 1 && dock.main_surface().focused_leaf()!! == 0);
	assert(dock.main_surface().root_node()!!.tabs()!! == (int[]){ 2, 3 });
}

fn void split_a_parent_moves_its_children() @test
{
	Tree{int} tree = tree::new{int}(mem, { 1 });
	defer tree.free();
	NodeIndex[2] a = tree.split_right(0, 0.5, { 2 });     // 0: H {1: [1], 2: [2]}
	tree.split_below(a[1], 0.5, { 3 });                     // 2: V {5: [2], 6: [3]}
	tree.split_left(0, 0.25, { 4 });                         // root split again: the old root moves to 2
	assert(tree[0].is_horizontal() && tree[0].split_.fraction == 0.25f);
	assert(tree[1].tabs()!! == (int[]){ 4 });
	assert(tree[2].is_horizontal());
	assert(tree[5].tabs()!! == (int[]){ 1 });
	assert(tree[6].is_vertical());
	assert(tree[13].tabs()!! == (int[]){ 2 });
	assert(tree[14].tabs()!! == (int[]){ 3 });
	assert(tree.num_tabs() == 4);
}

fn void collapsed_counts() @test
{
	Tree{int} tree = tree::new{int}(mem, { 1 });
	defer tree.free();
	NodeIndex[2] a = tree.split_below(0, 0.5, { 2 });
	tree[a[0]].set_collapsed(true);
	tree.node_update_collapsed(a[0]);
	assert(tree[0].collapsed_leaf_count() == 1 && !tree[0].is_collapsed());
	tree[a[1]].set_collapsed(true);
	tree.node_update_collapsed(a[1]);
	assert(tree[0].collapsed_leaf_count() == 2 && tree[0].is_collapsed() && tree.is_collapsed());
	tree[a[1]].set_collapsed(false);
	tree.node_update_collapsed(a[1]);
	assert(!tree.is_collapsed() && tree.get_collapsed_leaf_count() == 1);
}

<* A tab that owns memory: the dock frees what it drops. *>
struct OwnedTab
{
	int* frees;
	int id;
}

fn void OwnedTab.free(&self) => (*self.frees)++;

fn void tabs_with_free_are_freed() @test
{
	int frees;
	DockState{OwnedTab} dock = dock_state::new{OwnedTab}(mem, { { &frees, 1 }, { &frees, 2 } });
	dock.main_surface().split_right(0, 0.5, { { &frees, 3 } });
	dock.retain_tabs(fn (tab, user) => tab.id != 2);
	assert(frees == 1);
	OwnedTab t = dock.remove_tab(dock.find_tab_from(fn (tab, user) => tab.id == 3)!!)!!;   // handed back, not freed
	assert(frees == 1 && t.id == 3);
	dock.free();
	assert(frees == 2);
}

fn void style_from_egui() @test
{
	egui::Style es = egui::style::default_();
	egui_dock::Style s = egui_dock::style::from_egui(&es);
	assert(s.separator.color_idle == es.visuals.widgets.noninteractive.bg_stroke.color);
	assert(s.tab_bar.bg_fill == es.visuals.extreme_bg_color);
	assert(s.tab.active.bg_fill == es.visuals.window_fill);
	assert(s.tab.focused.text_color == es.visuals.strong_text_color());
	assert(s.tab.tab_body.inner_margin.left == es.spacing.window_margin.left && s.tab.tab_body.inner_margin.bottom == es.spacing.window_margin.bottom);
	assert(s.overlay.button_spacing == es.spacing.icon_spacing);
	assert(s.main_surface_border_stroke == stroke::NONE);
	egui_dock::Style d = egui_dock::style::default_();
	assert(d.tab_bar.height == 24 && d.separator.extra == 175 && d.overlay.overlay_type == WIDGETS);
	assert(d.buttons.add_tab_align == RIGHT && d.tab.inactive.text_color == color32::DARK_GRAY);
	assert(!d.has_dock_area_padding && !d.tab.has_minimum_width);
	assert(egui_dock::style::TAB_CLOSE_BUTTON_SIZE == 24);
}

struct MinimalViewer (TabViewer{OverlayTab})
{
	int closes;
}

fn Id MinimalViewer.id(&self, OverlayTab* tab) @dynamic => (Id)((ulong)(*tab).ordinal + 1);
fn WidgetText MinimalViewer.title(&self, OverlayTab* tab) @dynamic => widget_text::from_str("tab");
fn void MinimalViewer.ui(&self, Ui* ui, OverlayTab* tab) @dynamic {}
fn bool MinimalViewer.is_closeable(&self, OverlayTab* tab) @dynamic => *tab != MAP;

fn void tab_viewer_defaults() @test
{
	MinimalViewer v;
	TabViewer{OverlayTab} viewer = &v;
	OverlayTab map = MAP;
	OverlayTab notes = NOTES;
	assert(viewer.id(&map) == (Id)4);
	assert(viewer.call_on_close(&map) == CLOSE);
	assert(!viewer.call_is_closeable(&map) && viewer.call_is_closeable(&notes));
	assert(viewer.call_closeable(&map));
	assert(!viewer.call_force_close(&map));
	assert(viewer.call_allowed_in_windows(&map) && viewer.call_clear_background(&map));
	bool[2] bars = viewer.call_scroll_bars(&map);
	assert(bars[0] && bars[1]);
	egui_dock::TabStyle ts = tab_style::default_();
	assert(!@ok(viewer.call_tab_style_override(&map, &ts)));
	viewer.call_on_add(node_path::MAIN_ROOT);
}

// ----------------------------------------------------------------------------
// Text persistence

fn void assert_same_dock(DockState{OverlayTab}* a, DockState{OverlayTab}* b)
{
	assert(a.surfaces_count() == b.surfaces_count());
	assert(a.has_focused_surface == b.has_focused_surface && a.focused_surface == b.focused_surface);
	foreach (i, &sa : a.surfaces)
	{
		Surface{OverlayTab}* sb = &b.surfaces[i];
		assert(sa.kind == sb.kind);
		if (sa.kind == EMPTY) continue;
		assert(sa.tree.len() == sb.tree.len());
		assert(sa.tree.has_focused_node == sb.tree.has_focused_node && sa.tree.focused_node == sb.tree.focused_node);
		assert(sa.tree.collapsed == sb.tree.collapsed && sa.tree.collapsed_leaf_count == sb.tree.collapsed_leaf_count);
		foreach (j, &na : sa.tree.nodes)
		{
			Node{OverlayTab}* nb = &sb.tree.nodes[j];
			assert(na.kind == nb.kind);
			switch (na.kind)
			{
				case LEAF:
					assert(na.leaf_.tabs() == nb.leaf_.tabs());
					assert(na.leaf_.active == nb.leaf_.active && na.leaf_.scroll == nb.leaf_.scroll);
					assert(na.leaf_.collapsed == nb.leaf_.collapsed && na.leaf_.tab_bar_hidden == nb.leaf_.tab_bar_hidden);
				case HORIZONTAL:
				case VERTICAL:
					assert(na.split_.fraction == nb.split_.fraction);
					assert(na.split_.fully_collapsed == nb.split_.fully_collapsed && na.split_.collapsed_leaf_count == nb.split_.collapsed_leaf_count);
				default:
					break;
			}
		}
		if (sa.kind == WINDOW)
		{
			egui_dock::WindowState* wa = &sa.window_state;
			egui_dock::WindowState* wb = &sb.window_state;
			assert(wa.has_screen_rect == wb.has_screen_rect && wa.minimized == wb.minimized);
			if (wa.has_screen_rect) assert(wa.screen_rect.eq(wb.screen_rect));
			assert(wa.has_expanded_height == wb.has_expanded_height && wa.expanded_height_ == wb.expanded_height_);
		}
	}
}

<* Several splits (odd fractions), tabs moved, active tabs, focus, a collapsed leaf and two floating windows. *>
fn void text_round_trip() @test
{
	DockState{OverlayTab} dock = dock_state::new{OverlayTab}(mem, { CHECKS, ITEMS, NOTES });
	defer dock.free();
	NodeIndex[2] a = dock.split(node_path::MAIN_ROOT, RIGHT, 1.0f / 3.0f, node::leaf{OverlayTab}(mem, MAP));
	NodeIndex[2] b = dock.split(node_path::new(0, a[0]), BELOW, 0.123456789f, node::leaf{OverlayTab}(mem, ARCHIPELAGO));
	// Move NOTES next to MAP, then make ITEMS active.
	dock.move_tab(dock.find_tab(NOTES)!!, tab_destination::node(node_path::new(0, a[1]), tab_insert::insert(0)));
	dock.set_active_tab(dock.find_tab(ITEMS)!!)!!;
	// Float ARCHIPELAGO, give the window a rect and minimize it; float MAP from it.
	SurfaceIndex w = dock.detach_tab(dock.find_tab(ARCHIPELAGO)!!, rect::from_min_size({ 100, 80 }, { 320, 300 }));
	egui_dock::WindowState* ws = dock.get_window_state_mut(w)!!;
	ws.has_screen_rect = true;
	ws.screen_rect = rect::from_min_size({ 100.25, 80.5 }, { 320, 300 });
	ws.minimized = true;
	ws.set_expanded_height(250.75);
	(void)ws.next_position();   // the window was shown: its pending position / size were taken
	(void)ws.next_size();
	SurfaceIndex w2 = dock.add_window({ MAP });
	dock.set_focused_node_and_surface(node_path::new(w2, 0));
	dock.main_surface().node_at(dock.find_tab(CHECKS)!!.node).get_leaf()!!.scroll = 12.5;
	dock.main_surface().node_at(dock.find_tab(NOTES)!!.node).set_tab_bar_hidden(true);

	String text = dock.to_text(mem);
	defer text.free(mem);
	DockState{OverlayTab} loaded = dock_state::from_text{OverlayTab}(mem, text)!!;
	defer loaded.free();
	assert_same_dock(&dock, &loaded);

	// The loaded window reopens at its rect.
	egui_dock::WindowState* lws = loaded.get_window_state_mut(w)!!;
	assert(lws.next_position()!! == ws.screen_rect.min && lws.next_size()!! == ws.screen_rect.size());
	lws.set_position(ws.screen_rect.min);
	lws.set_size(ws.screen_rect.size());
	// Saving the loaded dock gives the same text.
	String again = loaded.to_text(mem);
	defer again.free(mem);
	assert(again == text, "%s\n---\n%s", text, again);
	assert(text.starts_with("egui_dock 1\nfocused_surface 2\nsurface main "));
}

<* A surface emptied in the middle, a main tree without nodes, and int tabs. *>
fn void text_round_trip_empty_surfaces() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1 });
	defer dock.free();
	SurfaceIndex a = dock.add_window({ 2 });
	dock.add_window({ 3 });
	(void)dock.remove_tab(tab_path::new(a, 0, 0));   // surface 1 becomes EMPTY
	(void)dock.remove_tab(tab_path::new(0, 0, 0));   // the main tree loses its only node
	String text = dock.to_text(mem);
	defer text.free(mem);
	assert(text.contains("surface empty\n") && text.contains("surface main nodes=0 "));
	DockState{int} loaded = dock_state::from_text{int}(mem, text)!!;
	defer loaded.free();
	assert(loaded.surfaces_count() == 3 && loaded.surfaces[1].is_empty() && loaded.main_surface().is_empty());
	assert(loaded[2].root_node()!!.tabs()!! == (int[]){ 3 });
	loaded.push_to_first_leaf(4);
	assert(loaded.main_surface().root_node()!!.tabs()!! == (int[]){ 4 });
}

<* Tabs with their own text callbacks; tab text with spaces, newlines, backslashes and an empty one. *>
struct NamedTab
{
	String name;
	int count;
}

fn void write_named(DString* out, NamedTab* tab, void* user)
{
	out.appendf("%d %s", tab.count, tab.name);
}

fn NamedTab? read_named(Allocator allocator, String text, void* user)
{
	sz space = text.index_of_char(' ')!;
	int count = text[:space].to_int()!;
	(*(int*)user)++;
	return { text[space + 1..].copy(allocator), count };
}

fn void text_round_trip_custom_tabs() @test
{
	@pool()
	{
		DockState{NamedTab} dock = dock_state::new{NamedTab}(tmem, { { "plain", 1 }, { "two words", 2 } });
		dock.main_surface().split_above(0, 0.5, { { "line\nbreak \\ back\\slash\r", 3 }, { "", 4 } });
		String text = dock.to_text(tmem, &write_named);
		assert(text.contains("tab 3 line\\nbreak \\\\ back\\\\slash\\r\n"));
		int reads;
		DockState{NamedTab} loaded = dock_state::from_text{NamedTab}(tmem, text, &read_named, &reads)!!;
		assert(reads == 4);
		List{NamedTab} all;
		all.init(tmem);
		loaded.@iter_all_tabs(; TabPath p, NamedTab* t) { all.push(*t); };
		assert(all.len() == 4);
		assert(all[0].name == "line\nbreak \\ back\\slash\r" && all[0].count == 3);
		assert(all[1].name == "" && all[1].count == 4);
		assert(all[2].name == "plain" && all[3].name == "two words" && all[3].count == 2);
		// String tabs round-trip without callbacks.
		DockState{String} sd = dock_state::new{String}(tmem, { "a b", "c\nd" });
		DockState{String} sl = dock_state::from_text{String}(tmem, sd.to_text(tmem))!!;
		assert(sl.main_surface().root_node()!!.tabs()!![1] == "c\nd");
	};
}

excuse BAD_TAB;

fn void malformed_text_fails() @test
{
	String good = "egui_dock 1\nfocused_surface none\nsurface main nodes=3 focused_node=1 collapsed=0 collapsed_leaf_count=0\n"
		"node 0 vertical fraction=0.5 fully_collapsed=0 collapsed_leaf_count=0\n"
		"node 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab CHECKS\n"
		"node 2 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab MAP\n";
	DockState{OverlayTab} ok = dock_state::from_text{OverlayTab}(mem, good)!!;
	assert(ok.main_surface().num_tabs() == 2 && ok.main_surface().focused_leaf()!! == 1);
	ok.free();

	String[] bad = {
		"",
		"\n\n",
		"egui_dock\n",
		"not_a_dock 1\nfocused_surface none\n",
		"egui_dock x\nfocused_surface none\n",
		"egui_dock 1\n",                                                       // no focus, no surface
		"egui_dock 1\nfocused_surface none\n",                                 // no surface
		"egui_dock 1\nfocused_surface -1\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface window nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0 rect=none minimized=0 expanded_height=none next_position=none next_size=none\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 collapsed=0 collapsed_leaf_count=0\n",        // missing field
		"egui_dock 1\nfocused_surface none\nsurface main nodes=99999999 focused_node=none collapsed=0 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=2 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface castle nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=2\ntab CHECKS\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab CHECKS\ntab MAP\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=nan collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab DRAGONS\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab CHE\\qCKS\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		// a split without children / with one child, a leaf under a leaf
		"egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 horizontal fraction=0.5 fully_collapsed=0 collapsed_leaf_count=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=3 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 horizontal fraction=0.5 fully_collapsed=0 collapsed_leaf_count=0\nnode 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=3 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\nnode 2 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=3 focused_node=none collapsed=0 collapsed_leaf_count=0\nnode 0 horizontal fraction=1.5 fully_collapsed=0 collapsed_leaf_count=0\nnode 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\nnode 2 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\nsurface window nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0 rect=1,2,3 minimized=0 expanded_height=none\n",
		"egui_dock 1\nfocused_surface none\nnode 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n",
		"egui_dock 1\nfocused_surface none\ntab CHECKS\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\nbananas\n",
		"egui_dock 1\nfocused_surface none\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\n" "w w w w w w w w w w w w w w w w w w w w w w w w w w w w\n",
		// cut in the middle of the good text
		good[:good.len - 9],
	};
	foreach (i, text : bad)
	{
		DockState{OverlayTab}? d = dock_state::from_text{OverlayTab}(mem, text);
		if (try dd = d)
		{
			io::printfn("bad text %d was accepted", i);
			dd.free();
			assert(false);
		}
		assert(@catch(d) == egui_dock::INVALID_DOCK_TEXT, "bad text %d: %s", i, @catch(d));
	}

	assert(@catch(dock_state::from_text{OverlayTab}(mem, "egui_dock 2\nfocused_surface none\n")) == egui_dock::UNSUPPORTED_DOCK_TEXT_VERSION);
	// A reader's own fault is passed on, and what was read so far is freed.
	int frees;
	assert(@catch(dock_state::from_text{OwnedTab}(mem, good, fn OwnedTab?(Allocator a, String text, void* user) {
		if (text == "MAP") return BAD_TAB~;
		return { (int*)user, 1 };
	}, &frees)) == BAD_TAB);
	assert(frees == 1);
	// Stale focus and an active index past the end are tolerated.
	DockState{OverlayTab} t = dock_state::from_text{OverlayTab}(mem, "egui_dock 1\nfocused_surface 5\nsurface main nodes=1 focused_node=3 collapsed=0 collapsed_leaf_count=0 future_key=1\nnode 0 leaf active=7 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=2\ntab CHECKS\ntab MAP\n")!!;
	defer t.free();
	assert(!t.has_focused_surface && !t.main_surface().has_focused_node && t.main_surface().node_at(0).get_leaf()!!.active == 1);
}

// ----------------------------------------------------------------------------
// C3 extension: the central node (`Tree.enable_central_node`, `DockState.enable_central_node`)

<* Does the main surface have exactly one central node, without tabs? *>
fn bool central_intact(DockState{int}* dock)
{
	int count;
	foreach (&node : dock.main_surface().iter())
	{
		if (!node.is_central()) continue;
		count++;
		if (node.tabs_count() != 0) return false;
	}
	return count == 1;
}

fn void central_node_enable_and_query() @test
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	defer dock.free();
	assert(dock.central_node()!! == node_path::MAIN_ROOT, "an empty dock gets the central node as its root");
	assert(dock.is_central(node_path::MAIN_ROOT) && dock.main_surface().is_central(0));
	assert(dock.main_surface().num_tabs() == 0 && dock.main_surface().len() == 1);
	assert(dock.enable_central_node() == 0, "enabling twice keeps the one central node");
	assert(!dock.is_central(node_path::new(1, 0)), "only the main surface has a central node");

	// A dock with tabs: the root is split, the old layout keeps `fraction`.
	DockState{int} tabs = dock_state::new{int}(mem, { 1, 2 });
	defer tabs.free();
	assert(!tabs.main_surface().has_central_node() && @catch(tabs.central_node()) == egui_dock::NOT_FOUND);
	NodeIndex central = tabs.enable_central_node();
	Tree{int}* tree = tabs.main_surface();
	assert(central == 2 && tree.node_at(0).kind == HORIZONTAL && tree.node_at(0).split_.fraction == 0.25f);
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2 });
	assert(!tree.is_central(tree.focused_leaf() ?? 0), "the central node does not take the focus");
	tree.set_focused_node(1);
	assert(tabs.enable_central_node() == 2 && tree.focused_leaf()!! == 1);

	DockState{int} left = dock_state::new{int}(mem, { 1 });
	defer left.free();
	left.main_surface().set_focused_node(0);
	central = left.enable_central_node(LEFT, 0.3f);
	tree = left.main_surface();
	assert(central == 1 && tree.node_at(2).iter_tabs() == (int[]){ 1 });
	assert(tree.focused_leaf()!! == 2, "a focused leaf with tabs keeps the focus as it moves");
	assert(math::abs(tree.node_at(0).split_.fraction - 0.7f) < 1e-6f, "the tabs on the right keep 30%%");
}

fn void central_node_survives_removals() @test
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	defer dock.free();
	Tree{int}* tree = dock.main_surface();

	// The only leaf is the central node: a pushed tab gets its own leaf, split off the central node's left.
	dock.push_to_first_leaf(1);
	assert(tree.node_at(0).kind == HORIZONTAL && tree.node_at(0).split_.fraction == egui_dock::CENTRAL_SPLIT_FRACTION);
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1 } && tree.is_central(2));
	dock.push_to_focused_leaf(2);
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2 });
	// Even with the focus on the central node, tabs never go into it.
	tree.set_focused_node(2);
	dock.push_to_focused_leaf(3);
	dock.push_to_first_leaf(4);
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2, 3, 4 } && central_intact(&dock));

	// Split the central node itself: it moves down the tree and keeps its flag.
	tree.split_below(2, 0.5f, { 5 });
	assert(tree.is_central(5) && tree.node_at(6).iter_tabs() == (int[]){ 5 } && central_intact(&dock));

	// Removing the leaf below it simplifies the tree: the central node moves back up.
	(void)dock.remove_tab(dock.find_tab(5)!!)!!;
	assert(tree.is_central(2) && central_intact(&dock));

	// `remove_leaf` never removes it.
	dock.remove_leaf(dock.central_node()!!);
	tree.remove_leaf(2);
	assert(tree.is_central(2) && central_intact(&dock));

	// `retain_tabs` and `filter_tabs` drop the emptied leaves but keep it.
	DockState{int} filtered = dock.filter_tabs(mem, fn bool(int* tab, void* user) => false);
	defer filtered.free();
	assert(filtered.main_surface().num_tabs() == 0 && filtered.main_surface().is_central(0), "filter_tabs keeps the central node");
	dock.retain_tabs(fn bool(int* tab, void* user) => *tab == 2);
	assert(tree.node_at(1).iter_tabs() == (int[]){ 2 } && tree.is_central(2));

	// The last tab elsewhere goes: the central node becomes the root, and stays.
	(void)dock.remove_tab(dock.find_tab(2)!!)!!;
	assert(tree.num_tabs() == 0 && tree.node_at(0).is_central() && central_intact(&dock));
	(void)@catch(dock.remove_tab(tab_path::new(0, 0, 0)));
	assert(tree.node_at(0).is_central(), "removing a tab from the central node fails and keeps it");
	dock.retain_tabs(fn bool(int* tab, void* user) => false);
	assert(tree.len() >= 1 && tree.node_at(0).is_central());
}

fn void central_node_takes_no_tabs() @test
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	defer dock.free();
	dock.push_to_first_leaf(1);
	dock.push_to_first_leaf(2);
	NodePath central = dock.central_node()!!;

	// Appending or inserting into the central node does nothing.
	dock.move_tab(dock.find_tab(1)!!, tab_destination::node(central, tab_insert::append()));
	dock.move_tab(dock.find_tab(1)!!, tab_destination::node(central, tab_insert::insert(0)));
	assert(dock.find_tab(1)!!.node == 1 && dock.main_surface().num_tabs() == 2 && central_intact(&dock));

	// A split of it gives the new leaf `CENTRAL_SPLIT_FRACTION` of the central node.
	dock.move_tab(dock.find_tab(2)!!, tab_destination::node(central, tab_insert::split(RIGHT)));
	Tree{int}* tree = dock.main_surface();
	central = dock.central_node()!!;
	TabPath two = dock.find_tab(2)!!;
	assert(tree.node_at(central.node.parent()!!).split_.fraction == 1.0f - egui_dock::CENTRAL_SPLIT_FRACTION);
	assert(two.node == central.node.parent()!!.right() && central.node == central.node.parent()!!.left());

	// Moving the last tab out of the left leaf removes that leaf, not the central node.
	dock.move_tab(dock.find_tab(1)!!, tab_destination::node(two.node_path(), tab_insert::append()));
	assert(tree.node_at(1).is_central() && tree.node_at(2).iter_tabs() == (int[]){ 2, 1 } && central_intact(&dock));
}

fn void central_node_disable() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 1 });
	defer dock.free();
	dock.enable_central_node();
	dock.disable_central_node();
	assert(!dock.main_surface().has_central_node() && dock.main_surface().node_at(0).iter_tabs() == (int[]){ 1 });

	DockState{int} empty = dock_state::new_with_central{int}(mem);
	defer empty.free();
	empty.disable_central_node();
	assert(empty.main_surface().node_at(0).is_leaf() && !empty.main_surface().node_at(0).is_central());
	empty.push_to_first_leaf(7);
	assert(empty.main_surface().node_at(0).iter_tabs() == (int[]){ 7 }, "an ordinary empty root leaf takes tabs again");
}

fn void central_node_text_round_trip() @test
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	defer dock.free();
	dock.push_to_first_leaf(1);
	dock.main_surface().split_above(2, 0.25f, { 2 });
	String text = dock.to_text(mem);
	defer text.free(mem);
	assert(text.contains(" tabs=0 central=1\n"), "%s", text);

	DockState{int} loaded = dock_state::from_text{int}(mem, text)!!;
	defer loaded.free();
	assert(loaded.central_node()!! == dock.central_node()!! && central_intact(&loaded));
	String again = loaded.to_text(mem);
	defer again.free(mem);
	assert(again == text, "the text round-trips unchanged");

	// A layout without a central node is written exactly as before (no new key).
	DockState{int} plain = dock_state::new{int}(mem, { 1, 2 });
	defer plain.free();
	String plain_text = plain.to_text(mem);
	defer plain_text.free(mem);
	assert(!plain_text.contains("central"));

	// Text from before the extension still loads.
	String old = "egui_dock 1\nfocused_surface 0\nsurface main nodes=3 focused_node=1 collapsed=0 collapsed_leaf_count=0\n"
		"node 0 horizontal fraction=0.5 fully_collapsed=0 collapsed_leaf_count=0\n"
		"node 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1\ntab 1\n"
		"node 2 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0\n";
	DockState{int} old_dock = dock_state::from_text{int}(mem, old)!!;
	defer old_dock.free();
	assert(!old_dock.main_surface().has_central_node() && old_dock.main_surface().node_at(1).iter_tabs() == (int[]){ 1 });
	assert(old_dock.main_surface().node_at(2).is_leaf() && old_dock.main_surface().node_at(2).tabs_count() == 0);

	// Rejected: a central node with tabs, on a window, or two of them.
	String with_tabs = "egui_dock 1\nfocused_surface none\nsurface main nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0\n"
		"node 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=1 central=1\ntab 1\n";
	assert(@catch(dock_state::from_text{int}(mem, with_tabs)) == egui_dock::INVALID_DOCK_TEXT);
	String in_window = "egui_dock 1\nfocused_surface none\nsurface main nodes=0 focused_node=none collapsed=0 collapsed_leaf_count=0\n"
		"surface window nodes=1 focused_node=none collapsed=0 collapsed_leaf_count=0 rect=none minimized=0 expanded_height=none next_position=none next_size=none\n"
		"node 0 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0 central=1\n";
	assert(@catch(dock_state::from_text{int}(mem, in_window)) == egui_dock::INVALID_DOCK_TEXT);
	String two = "egui_dock 1\nfocused_surface none\nsurface main nodes=3 focused_node=none collapsed=0 collapsed_leaf_count=0\n"
		"node 0 horizontal fraction=0.5 fully_collapsed=0 collapsed_leaf_count=0\n"
		"node 1 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0 central=1\n"
		"node 2 leaf active=0 scroll=0 collapsed=0 tab_bar_hidden=0 tabs=0 central=1\n";
	assert(@catch(dock_state::from_text{int}(mem, two)) == egui_dock::INVALID_DOCK_TEXT);
}

// ----------------------------------------------------------------------------
// C3 extension: moving a whole leaf (`DockState.move_leaf`, used by `DockArea.window_drag_docks`)

fn void move_leaf_into_a_split_keeps_tabs_and_active() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 0 });
	defer dock.free();
	SurfaceIndex w = dock.add_window({ 1, 2, 3 });
	dock.tree_at(w).node_at(0).leaf_.active = 1;
	dock.move_leaf({ w, 0 }, tab_destination::node({ 0, 0 }, tab_insert::split(LEFT)));
	Tree{int}* tree = dock.main_surface();
	assert(tree.node_at(0).kind == HORIZONTAL, "the root was split");
	// LEFT: the new leaf is the left child.
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2, 3 } && tree.node_at(1).leaf_.active == 1, "the whole leaf, in order, tab 2 active");
	assert(tree.node_at(2).iter_tabs() == (int[]){ 0 });
	assert(!dock.is_surface_valid(w) && dock.valid_surface_indices().len == 1, "the emptied window is gone");
}

fn void move_leaf_merges_into_a_tab_bar() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
	defer dock.free();
	SurfaceIndex w = dock.add_window({ 2, 3 });
	dock.tree_at(w).node_at(0).leaf_.active = 1;
	// Insert before tab 1 of the main leaf: [0 2 3 1], the moved active tab 3 active.
	dock.move_leaf({ w, 0 }, tab_destination::node({ 0, 0 }, tab_insert::insert(1)));
	LeafNode{int}* leaf = &dock.main_surface().node_at(0).leaf_;
	assert(leaf.tabs() == (int[]){ 0, 2, 3, 1 } && leaf.active == 2, "merged: active %d", leaf.active);
	assert(!dock.is_surface_valid(w));

	// Appending a leaf of another window: at the end.
	SurfaceIndex w2 = dock.add_window({ 4, 5 });
	dock.move_leaf({ w2, 0 }, tab_destination::node({ 0, 0 }, tab_insert::append()));
	leaf = &dock.main_surface().node_at(0).leaf_;
	assert(leaf.tabs() == (int[]){ 0, 2, 3, 1, 4, 5 } && leaf.active == 4, "appended, its first tab active");
	assert(dock.valid_surface_indices().len == 1);
}

fn void move_leaf_out_of_a_split_window() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 0 });
	defer dock.free();
	SurfaceIndex w = dock.add_window({ 1 });
	dock.tree_at(w).split_below(0, 0.5f, { 2, 3 });
	// Only the grabbed leaf moves; the window keeps the other one.
	dock.move_leaf({ w, 2 }, tab_destination::node({ 0, 0 }, tab_insert::split(RIGHT)));
	assert(dock.main_surface().node_at(2).iter_tabs() == (int[]){ 2, 3 });
	assert(dock.is_surface_valid(w) && dock.tree_at(w).len() == 1 && dock.tree_at(w).node_at(0).iter_tabs() == (int[]){ 1 });
}

fn void move_leaf_to_an_empty_surface_and_a_window() @test
{
	DockState{int} dock = dock_state::new{int}(mem, {});
	defer dock.free();
	dock.main_surface().clear_nodes();
	SurfaceIndex w = dock.add_window({ 1, 2 });
	dock.tree_at(w).node_at(0).leaf_.active = 1;
	dock.move_leaf({ w, 0 }, tab_destination::empty_surface(0));
	assert(dock.main_surface().node_at(0).iter_tabs() == (int[]){ 1, 2 } && dock.main_surface().node_at(0).leaf_.active == 1);
	assert(!dock.is_surface_valid(w));

	dock.move_leaf({ 0, 0 }, tab_destination::window(rect::from_min_size({ 10, 20 }, { 300, 200 })));
	TabPath p = dock.find_tab(2)!!;
	assert(!p.surface.is_main() && dock.tree_at(p.surface).node_at(0).iter_tabs() == (int[]){ 1, 2 });
	assert(dock.tree_at(p.surface).node_at(0).leaf_.active == 1 && dock.main_surface().num_tabs() == 0);
}

fn void move_leaf_beside_the_central_node_only() @test
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	defer dock.free();
	SurfaceIndex w = dock.add_window({ 1, 2 });
	NodePath central = dock.central_node()!!;
	// Into the central node: refused, nothing moves.
	dock.move_leaf({ w, 0 }, tab_destination::node(central, tab_insert::append()));
	assert(dock.is_surface_valid(w) && dock.tree_at(w).num_tabs() == 2 && dock.main_surface().num_tabs() == 0);
	// Onto itself: nothing.
	dock.move_leaf({ w, 0 }, tab_destination::node({ w, 0 }, tab_insert::split(LEFT)));
	assert(dock.tree_at(w).len() == 1);
	// Beside it: a split that leaves the central node most of the space.
	dock.move_leaf({ w, 0 }, tab_destination::node(central, tab_insert::split(LEFT)));
	Tree{int}* tree = dock.main_surface();
	assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2 } && tree.is_central(2) && tree.node_at(2).tabs_count() == 0);
	assert(tree.node_at(0).split_.fraction == egui_dock::CENTRAL_SPLIT_FRACTION && !dock.is_surface_valid(w));
}

fn void leaf_split_and_window_state_getters_keep_the_rust_names() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 7, 8 });
	defer dock.free();
	LeafNode{int}* leaf = &dock.main_surface().node_at(0).leaf_;
	Rect r = rect::from_min_size({ 1, 2 }, { 30, 40 });
	leaf.set_rect(r);
	assert(leaf.rect().eq(r) && dock.main_surface().node_at(0).rect()!!.eq(r));
	assert(leaf.tabs() == (int[]){ 7, 8 } && leaf.tabs_mut().len == 2);
	SplitNode split;
	split.set_rect(r);
	assert(split.rect().eq(r));
	egui_dock::WindowState ws;
	assert(!ws.dragged() && ws.rect().eq(rect::NOTHING));
	ws.dragged_ = true;
	assert(ws.dragged());
}

fn void error_is_the_rust_dock_error_faults() @test
{
	DockState{int} dock = dock_state::new{int}(mem, { 7 });
	defer dock.free();
	LeafNode{int}* leaf = &dock.main_surface().node_at(0).leaf_;
	egui_dock::Error err = @catch(leaf.set_active_tab(5));
	assert(err == egui_dock::INVALID_TAB);
	assert(egui_dock::error_to_string(err)!! == "Invalid tab that does not exist in the node");
	assert(egui_dock::error_to_string(egui_dock::NON_LEAF_NODE)!! == "The node exists but is not a leaf");
	assert(@catch(egui_dock::error_to_string(egui_dock::NOT_FOUND)) == egui_dock::NOT_FOUND);
}
