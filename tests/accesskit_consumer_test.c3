<*
 Unit tests of accesskit_consumer (tree.rs, node.rs, iterators.rs, filters.rs, lib.rs `test_tree`) under their Rust
 names, including the subtree / graft, `TreeIndexMap`, `FullNodeId` and `locate` tests. text.rs is tested in
 accesskit_consumer_text_test.c3.
 Not ported: the `#[should_panic]` tests (duplicate_graft_parent_panics, duplicate_graft_parent_on_update_panics,
 graft_root_tree_panics, graft_root_tree_on_update_panics, subtree_push_without_graft_panics,
 subtree_update_without_tree_data_panics, graft_node_with_children_panics, init_tree_with_non_root_tree_id_panics,
 removing_nested_subtree_while_intermediate_focus_on_graft_panics): the port aborts with the same messages, and the
 C3 test runner cannot expect an abort.
*>
module accesskit_consumer_test;
import accesskit, accesskit_consumer, std::io, std::collections::list;

fn Node n(Role role) => node::new(role, tmem);

fn TreeUpdate new_update(NodeId focus, bool has_tree = true, NodeId root = (NodeId)0)
{
	TreeUpdate u;
	u.init(tmem);
	u.has_tree = has_tree;
	u.tree = tree_info::new(root);
	u.focus = focus;
	return u;
}

<* The id of node `id` of the root tree (Rust: `crate::tests::nid`). *>
macro FullNodeId nid(id) => full_node_id::new((NodeId)id, (TreeIndex)0);

macro NodeRef node_ref(Tree* tree, id) => tree.get_state().node_by_id(nid(id))!!;

<* Whether `ids` are the root-tree nodes `expected`. *>
fn bool ids_are(FullNodeId[] ids, NodeId[] expected)
{
	if (ids.len != expected.len) return false;
	foreach (i, id : ids) if (id != nid(expected[i])) return false;
	return true;
}

// --- change handler used by the tree tests (Rust: a `Handler` struct per test) ---

enum ChangeKind : char
{
	ADDED,
	UPDATED,
	FOCUS_MOVED,
	REMOVED,
}

<* Returns the index of the flag it sets, or -1 for an unexpected change. *>
alias ChangeCheck = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node);

struct Handler (ChangeHandler)
{
	ChangeCheck check;
	bool[4] got;
}

fn void Handler.record(&self, ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
{
	int flag = self.check(kind, old_node, new_node);
	assert(flag >= 0, "unexpected change %s", kind);
	self.got[flag] = true;
}

fn void Handler.node_added(&self, NodeRef* node) @dynamic => self.record(ADDED, null, node);
fn void Handler.node_updated(&self, NodeRef* old_node, NodeRef* new_node) @dynamic => self.record(UPDATED, old_node, new_node);
fn void Handler.focus_moved(&self, NodeRef* old_node, NodeRef* new_node) @dynamic => self.record(FOCUS_MOVED, old_node, new_node);
fn void Handler.node_removed(&self, NodeRef* node) @dynamic => self.record(REMOVED, node, null);

// ---------------------------------------------------------------------------------------------------------------------
// tree.rs

fn void init_tree_with_root_node() @test
{
	TreeUpdate update = new_update((NodeId)0);
	update.push((NodeId)0, n(WINDOW));
	Tree tree = tree::new(&update, false, tmem);
	assert(tree.get_state().root_node().id_ == (NodeId)0);
	assert(tree.get_state().root_node().role() == WINDOW);
	assert(!@ok(tree.get_state().root_node().parent()));
}

fn void root_node_has_children() @test
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2 });
	update.push((NodeId)0, root);
	update.push((NodeId)1, n(BUTTON));
	update.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&update, false, tmem);
	assert(node_ref(&tree, 1).parent()!!.id_ == (NodeId)0);
	assert(node_ref(&tree, 2).parent()!!.id_ == (NodeId)0);
	assert(tree.get_state().root_node().child_count() == 2);
}

fn void add_child_to_root_node() @test
{
	TreeUpdate first_update = new_update((NodeId)0);
	first_update.push((NodeId)0, n(WINDOW));
	Tree tree = tree::new(&first_update, false, tmem);
	assert(tree.get_state().root_node().child_count() == 0);

	TreeUpdate second_update = new_update((NodeId)0, false);
	Node root = n(WINDOW);
	root.push_child((NodeId)1);
	second_update.push((NodeId)0, root);
	second_update.push((NodeId)1, n(ROOT_WEB_AREA));

	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
	{
		if (kind == ADDED && new_node.id_ == (NodeId)1) return 0;
		if (kind == UPDATED && new_node.id_ == (NodeId)0 && old_node.child_ids().len == 0
		    && ids_are(new_node.child_ids(), { (NodeId)1 })) return 1;
		return -1;
	} };
	tree.update_and_process_changes(&second_update, &handler);
	assert(handler.got[0] && handler.got[1]);
	assert(tree.get_state().root_node().child_count() == 1);
	assert(tree.get_state().root_node().child(0).id_ == (NodeId)1);
	assert(node_ref(&tree, 1).parent()!!.id_ == (NodeId)0);
}

fn void remove_child_from_root_node() @test
{
	TreeUpdate first_update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.push_child((NodeId)1);
	first_update.push((NodeId)0, root);
	first_update.push((NodeId)1, n(ROOT_WEB_AREA));
	Tree tree = tree::new(&first_update, false, tmem);
	assert(tree.get_state().root_node().child_count() == 1);

	TreeUpdate second_update = new_update((NodeId)0, false);
	second_update.push((NodeId)0, n(WINDOW));
	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
	{
		if (kind == UPDATED && new_node.id_ == (NodeId)0 && ids_are(old_node.child_ids(), { (NodeId)1 })
		    && new_node.child_ids().len == 0) return 0;
		if (kind == REMOVED && old_node.id_ == (NodeId)1) return 1;
		return -1;
	} };
	tree.update_and_process_changes(&second_update, &handler);
	assert(handler.got[0] && handler.got[1]);
	assert(tree.get_state().root_node().child_count() == 0);
	assert(!@ok(tree.get_state().node_by_id(nid(1))));
}

fn void move_focus_between_siblings() @test
{
	TreeUpdate first_update = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2 });
	first_update.push((NodeId)0, root);
	first_update.push((NodeId)1, n(BUTTON));
	first_update.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&first_update, true, tmem);
	assert(node_ref(&tree, 1).is_focused());

	TreeUpdate second_update = new_update((NodeId)2, false);
	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
	{
		if (kind == UPDATED && old_node.id_ == (NodeId)1 && new_node.id_ == (NodeId)1 && old_node.is_focused()
		    && !new_node.is_focused()) return 0;
		if (kind == UPDATED && old_node.id_ == (NodeId)2 && new_node.id_ == (NodeId)2 && !old_node.is_focused()
		    && new_node.is_focused()) return 1;
		if (kind == FOCUS_MOVED && old_node && new_node && old_node.id_ == (NodeId)1 && new_node.id_ == (NodeId)2) return 2;
		return -1;
	} };
	tree.update_and_process_changes(&second_update, &handler);
	assert(handler.got[0] && handler.got[1] && handler.got[2]);
	assert(node_ref(&tree, 2).is_focused());
	assert(!node_ref(&tree, 1).is_focused());
}

fn void update_node() @test
{
	TreeUpdate first_update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	first_update.push((NodeId)0, root);
	Node child = n(BUTTON);
	child.set_label("foo");
	first_update.push((NodeId)1, child);
	Tree tree = tree::new(&first_update, false, tmem);
	assert(node_ref(&tree, 1).label()!! == "foo");

	TreeUpdate second_update = new_update((NodeId)0, false);
	Node changed = n(BUTTON);
	changed.set_label("bar");
	second_update.push((NodeId)1, changed);
	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
	{
		if (kind == UPDATED && new_node.id_ == (NodeId)1 && old_node.label()!! == "foo" && new_node.label()!! == "bar") return 0;
		return -1;
	} };
	tree.update_and_process_changes(&second_update, &handler);
	assert(handler.got[0]);
	assert(node_ref(&tree, 1).label()!! == "bar");
}

fn void no_change_update() @test
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node child = n(BUTTON);
	child.set_label("foo");
	update.push((NodeId)1, child);
	Tree tree = tree::new(&update, false, tmem);
	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node) => -1 };
	tree.update_and_process_changes(&update, &handler);
}

fn void move_node() @test
{
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	Node container = n(GENERIC_CONTAINER);
	container.set_children({ (NodeId)2 });
	TreeUpdate update = new_update((NodeId)0);
	update.push((NodeId)0, root.clone(tmem));
	update.push((NodeId)1, container);
	update.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&update, false, tmem);

	root.set_children({ (NodeId)2 });
	TreeUpdate second_update = new_update((NodeId)0, false);
	second_update.push((NodeId)0, root);
	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node)
	{
		if (kind == UPDATED && new_node.id_ == (NodeId)0 && ids_are(old_node.child_ids(), { (NodeId)1 })
		    && ids_are(new_node.child_ids(), { (NodeId)2 })) return 0;
		if (kind == UPDATED && new_node.id_ == (NodeId)2 && old_node.parent_id()!! == nid(1)
		    && new_node.parent_id()!! == nid(0)) return 1;
		if (kind == REMOVED && old_node.id_ == (NodeId)1) return 2;
		return -1;
	} };
	tree.update_and_process_changes(&second_update, &handler);
	assert(handler.got[0] && handler.got[1] && handler.got[2]);
	assert(ids_are(node_ref(&tree, 0).child_ids(), { (NodeId)2 }));
	assert(!@ok(tree.get_state().node_by_id(nid(1))));
	assert(node_ref(&tree, 2).parent_id()!! == nid(0));
}

// ---------------------------------------------------------------------------------------------------------------------
// lib.rs test tree

const NodeId ROOT_ID = (NodeId)0;
const NodeId PARAGRAPH_0_ID = (NodeId)1;
const NodeId LABEL_0_0_IGNORED_ID = (NodeId)2;
const NodeId PARAGRAPH_1_IGNORED_ID = (NodeId)3;
const NodeId BUTTON_1_0_HIDDEN_ID = (NodeId)4;
const NodeId CONTAINER_1_0_0_HIDDEN_ID = (NodeId)5;
const NodeId LABEL_1_1_ID = (NodeId)6;
const NodeId BUTTON_1_2_HIDDEN_ID = (NodeId)7;
const NodeId CONTAINER_1_2_0_HIDDEN_ID = (NodeId)8;
const NodeId PARAGRAPH_2_ID = (NodeId)9;
const NodeId LABEL_2_0_ID = (NodeId)10;
const NodeId PARAGRAPH_3_IGNORED_ID = (NodeId)11;
const NodeId EMPTY_CONTAINER_3_0_IGNORED_ID = (NodeId)12;
const NodeId LINK_3_1_IGNORED_ID = (NodeId)13;
const NodeId LABEL_3_1_0_ID = (NodeId)14;
const NodeId BUTTON_3_2_ID = (NodeId)15;
const NodeId EMPTY_CONTAINER_3_3_IGNORED_ID = (NodeId)16;

fn Tree test_tree()
{
	TreeUpdate u = new_update(ROOT_ID, true, ROOT_ID);
	Node root = n(ROOT_WEB_AREA);
	root.set_children({ PARAGRAPH_0_ID, PARAGRAPH_1_IGNORED_ID, PARAGRAPH_2_ID, PARAGRAPH_3_IGNORED_ID });
	u.push(ROOT_ID, root);
	Node paragraph_0 = n(PARAGRAPH);
	paragraph_0.set_children({ LABEL_0_0_IGNORED_ID });
	u.push(PARAGRAPH_0_ID, paragraph_0);
	Node label_0_0_ignored = n(LABEL);
	label_0_0_ignored.set_value("label_0_0_ignored");
	u.push(LABEL_0_0_IGNORED_ID, label_0_0_ignored);
	Node paragraph_1_ignored = n(PARAGRAPH);
	paragraph_1_ignored.set_transform(affine::translate(vec2::new(10.0, 40.0)));
	paragraph_1_ignored.set_bounds({ 0.0, 0.0, 800.0, 40.0 });
	paragraph_1_ignored.set_children({ BUTTON_1_0_HIDDEN_ID, LABEL_1_1_ID, BUTTON_1_2_HIDDEN_ID });
	u.push(PARAGRAPH_1_IGNORED_ID, paragraph_1_ignored);
	Node button_1_0_hidden = n(BUTTON);
	button_1_0_hidden.set_label("button_1_0_hidden");
	button_1_0_hidden.set_hidden();
	button_1_0_hidden.set_children({ CONTAINER_1_0_0_HIDDEN_ID });
	u.push(BUTTON_1_0_HIDDEN_ID, button_1_0_hidden);
	Node container_1_0_0_hidden = n(GENERIC_CONTAINER);
	container_1_0_0_hidden.set_hidden();
	u.push(CONTAINER_1_0_0_HIDDEN_ID, container_1_0_0_hidden);
	Node label_1_1 = n(LABEL);
	label_1_1.set_bounds({ 10.0, 10.0, 90.0, 30.0 });
	label_1_1.set_value("label_1_1");
	u.push(LABEL_1_1_ID, label_1_1);
	Node button_1_2_hidden = n(BUTTON);
	button_1_2_hidden.set_label("button_1_2_hidden");
	button_1_2_hidden.set_hidden();
	button_1_2_hidden.set_children({ CONTAINER_1_2_0_HIDDEN_ID });
	u.push(BUTTON_1_2_HIDDEN_ID, button_1_2_hidden);
	Node container_1_2_0_hidden = n(GENERIC_CONTAINER);
	container_1_2_0_hidden.set_hidden();
	u.push(CONTAINER_1_2_0_HIDDEN_ID, container_1_2_0_hidden);
	Node paragraph_2 = n(PARAGRAPH);
	paragraph_2.set_children({ LABEL_2_0_ID });
	u.push(PARAGRAPH_2_ID, paragraph_2);
	Node label_2_0 = n(LABEL);
	label_2_0.set_label("label_2_0");
	u.push(LABEL_2_0_ID, label_2_0);
	Node paragraph_3_ignored = n(PARAGRAPH);
	paragraph_3_ignored.set_children({ EMPTY_CONTAINER_3_0_IGNORED_ID, LINK_3_1_IGNORED_ID, BUTTON_3_2_ID, EMPTY_CONTAINER_3_3_IGNORED_ID });
	u.push(PARAGRAPH_3_IGNORED_ID, paragraph_3_ignored);
	u.push(EMPTY_CONTAINER_3_0_IGNORED_ID, n(GENERIC_CONTAINER));
	Node link_3_1_ignored = n(LINK);
	link_3_1_ignored.set_children({ LABEL_3_1_0_ID });
	u.push(LINK_3_1_IGNORED_ID, link_3_1_ignored);
	Node label_3_1_0 = n(LABEL);
	label_3_1_0.set_value("label_3_1_0");
	u.push(LABEL_3_1_0_ID, label_3_1_0);
	Node button_3_2 = n(BUTTON);
	button_3_2.set_label("button_3_2");
	u.push(BUTTON_3_2_ID, button_3_2);
	u.push(EMPTY_CONTAINER_3_3_IGNORED_ID, n(GENERIC_CONTAINER));
	return tree::new(&u, false, tmem);
}

fn FilterResult test_tree_filter(NodeRef* node, void* user)
{
	NodeId id = node.id_;
	if (node.is_hidden()) return EXCLUDE_SUBTREE;
	if (id == LABEL_0_0_IGNORED_ID || id == PARAGRAPH_1_IGNORED_ID || id == PARAGRAPH_3_IGNORED_ID
	    || id == EMPTY_CONTAINER_3_0_IGNORED_ID || id == LINK_3_1_IGNORED_ID || id == EMPTY_CONTAINER_3_3_IGNORED_ID)
	{
		return EXCLUDE_NODE;
	}
	return INCLUDE;
}

fn void focus_returns_focused_node() @test
{
	TreeUpdate update = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	update.push((NodeId)1, n(BUTTON));
	Tree tree = tree::new(&update, true, tmem);
	assert(tree.get_state().focus_node()!!.id_ == (NodeId)1);
}

fn void focus_returns_active_descendant() @test
{
	TreeUpdate update = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node list = n(LIST_BOX);
	list.set_children({ (NodeId)2 });
	list.set_active_descendant((NodeId)2);
	update.push((NodeId)1, list);
	update.push((NodeId)2, n(LIST_BOX_OPTION));
	Tree tree = tree::new(&update, true, tmem);
	assert(tree.get_state().focus_node()!!.id_ == (NodeId)2);
}

fn void focus_moved_when_active_descendant_changes() @test
{
	TreeUpdate update = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node list = n(LIST_BOX);
	list.set_children({ (NodeId)2, (NodeId)3 });
	list.set_active_descendant((NodeId)2);
	update.push((NodeId)1, list);
	update.push((NodeId)2, n(LIST_BOX_OPTION));
	update.push((NodeId)3, n(LIST_BOX_OPTION));
	Tree tree = tree::new(&update, true, tmem);

	Handler handler = { .check = fn int(ChangeKind kind, NodeRef* old_node, NodeRef* new_node) {
		if (kind == FOCUS_MOVED)
		{
			assert(old_node && old_node.id_ == (NodeId)2);
			assert(new_node && new_node.id_ == (NodeId)3);
			return 0;
		}
		return 1; // node_added / node_updated / node_removed are not checked
	} };
	TreeUpdate second = new_update((NodeId)1, false);
	Node list2 = n(LIST_BOX);
	list2.set_children({ (NodeId)2, (NodeId)3 });
	list2.set_active_descendant((NodeId)3);
	second.push((NodeId)1, list2);
	tree.update_and_process_changes(&second, &handler);
	assert(handler.got[0], "focus_moved was not called");
}

fn Tree tree_with_toolkit_info(String name, String version)
{
	TreeUpdate update = new_update((NodeId)0);
	if (name.ptr)
	{
		update.tree.has_toolkit_name = true;
		update.tree.toolkit_name = name;
	}
	if (version.ptr)
	{
		update.tree.has_toolkit_version = true;
		update.tree.toolkit_version = version;
	}
	update.push((NodeId)0, n(WINDOW));
	return tree::new(&update, true, tmem);
}

fn void toolkit_info_is_reported_when_both_name_and_version_are_set() @test
{
	Tree tree = tree_with_toolkit_info("egui", "0.30.0");
	assert(tree.get_state().toolkit_name() == "egui");
	assert(tree.get_state().toolkit_version()!! == "0.30.0");
}

fn void toolkit_version_is_none_when_only_name_is_set() @test
{
	Tree tree = tree_with_toolkit_info("egui", {});
	assert(tree.get_state().toolkit_name() == "egui");
	assert(!@ok(tree.get_state().toolkit_version()));
}

fn void toolkit_name_falls_back_to_accesskit_when_unset() @test
{
	Tree tree = tree_with_toolkit_info({}, {});
	assert(tree.get_state().toolkit_name() == "AccessKit");
	assert(!@ok(tree.get_state().toolkit_version()));
}

<* A version without a name would be misreported as the version of AccessKit. *>
fn void toolkit_version_is_suppressed_when_name_is_unset() @test
{
	Tree tree = tree_with_toolkit_info({}, "0.30.0");
	assert(tree.get_state().toolkit_name() == "AccessKit");
	assert(!@ok(tree.get_state().toolkit_version()));
}

// ---------------------------------------------------------------------------------------------------------------------
// iterators.rs

<* Assert the ids of `nodes` (Rust: `.map(|node| node.id().to_components().0).collect()`). *>
fn void assert_ids(NodeRef[] nodes, NodeId[] expected)
{
	assert(nodes.len == expected.len, "expected %d nodes, got %d", expected.len, nodes.len);
	foreach (i, &node : nodes) assert(node.id_ == expected[i], "node %d: expected %s, got %s", i, expected[i], node.id_);
}

<* Collect an id iterator (Rust: `.map(|id| id.to_components().0).collect::<Vec<NodeId>>()`; `.rev()` with `$rev`). *>
macro NodeId[] @local_ids(it, bool $rev = false)
{
	List{NodeId} out;
	out.init(tmem);
	while (true)
	{
		$if $rev:
			FullNodeId? id = it.next_back();
		$else
			FullNodeId? id = it.next();
		$endif
		if (catch id) break;
		out.push(id.local_id());
	}
	return out.array_view();
}

<* Collect a node iterator (Rust: `.map(|node| node.id().to_components().0).collect::<Vec<NodeId>>()`). *>
macro NodeId[] @node_local_ids(it, bool $rev = false)
{
	List{NodeId} out;
	out.init(tmem);
	while (true)
	{
		$if $rev:
			NodeRef? node = it.next_back();
		$else
			NodeRef? node = it.next();
		$endif
		if (catch node) break;
		out.push(node.id().local_id());
	}
	return out.array_view();
}

fn void assert_local_ids(NodeId[] got, NodeId[] expected)
{
	assert(got.len == expected.len, "expected %d ids, got %d", expected.len, got.len);
	foreach (i, id : got) assert(id == expected[i], "id %d: expected %s, got %s", i, expected[i], id);
}

fn void following_siblings() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().following_sibling_ids_iter().next_node()));
	assert(tree.state().root().following_sibling_ids_iter().len() == 0);
	assert_local_ids(@local_ids(node_ref(&tree, PARAGRAPH_0_ID).following_sibling_ids_iter()),
		{ PARAGRAPH_1_IGNORED_ID, PARAGRAPH_2_ID, PARAGRAPH_3_IGNORED_ID });
	assert(node_ref(&tree, PARAGRAPH_0_ID).following_sibling_ids_iter().len() == 3);
	assert(!@ok(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).following_sibling_ids_iter().next_node()));
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).following_sibling_ids_iter().len() == 0);
	// The collecting method agrees with the iterator.
	assert(ids_are(node_ref(&tree, PARAGRAPH_0_ID).following_sibling_ids(),
		{ PARAGRAPH_1_IGNORED_ID, PARAGRAPH_2_ID, PARAGRAPH_3_IGNORED_ID }));
	assert(node_ref(&tree, PARAGRAPH_0_ID).following_siblings().len == 3);
}

fn void following_siblings_reversed() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().following_sibling_ids_iter().next_back_node()));
	assert_local_ids(@local_ids(node_ref(&tree, PARAGRAPH_0_ID).following_sibling_ids_iter(), true),
		{ PARAGRAPH_3_IGNORED_ID, PARAGRAPH_2_ID, PARAGRAPH_1_IGNORED_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).following_sibling_ids_iter().next_back_node()));
}

fn void preceding_siblings() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().preceding_sibling_ids_iter().next_node()));
	assert(tree.state().root().preceding_sibling_ids_iter().len() == 0);
	assert_local_ids(@local_ids(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_sibling_ids_iter()),
		{ PARAGRAPH_2_ID, PARAGRAPH_1_IGNORED_ID, PARAGRAPH_0_ID });
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_sibling_ids_iter().len() == 3);
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).preceding_sibling_ids_iter().next_node()));
	assert(node_ref(&tree, PARAGRAPH_0_ID).preceding_sibling_ids_iter().len() == 0);
	assert(ids_are(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_sibling_ids(),
		{ PARAGRAPH_2_ID, PARAGRAPH_1_IGNORED_ID, PARAGRAPH_0_ID }));
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_siblings().len == 3);
}

fn void preceding_siblings_reversed() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().preceding_sibling_ids_iter().next_back_node()));
	assert_local_ids(@local_ids(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_sibling_ids_iter(), true),
		{ PARAGRAPH_0_ID, PARAGRAPH_1_IGNORED_ID, PARAGRAPH_2_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).preceding_sibling_ids_iter().next_back_node()));
}

fn void following_filtered_siblings() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().following_filtered_siblings_iter(&test_tree_filter).next()));
	assert_local_ids(@node_local_ids(node_ref(&tree, PARAGRAPH_0_ID).following_filtered_siblings_iter(&test_tree_filter)),
		{ LABEL_1_1_ID, PARAGRAPH_2_ID, LABEL_3_1_0_ID, BUTTON_3_2_ID });
	assert_local_ids(@node_local_ids(node_ref(&tree, LABEL_3_1_0_ID).following_filtered_siblings_iter(&test_tree_filter)),
		{ BUTTON_3_2_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).following_filtered_siblings_iter(&test_tree_filter).next()));
	assert_ids(node_ref(&tree, PARAGRAPH_0_ID).following_filtered_siblings(&test_tree_filter),
		{ LABEL_1_1_ID, PARAGRAPH_2_ID, LABEL_3_1_0_ID, BUTTON_3_2_ID });
}

fn void following_filtered_siblings_reversed() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().following_filtered_siblings_iter(&test_tree_filter).next_back()));
	assert_local_ids(@node_local_ids(node_ref(&tree, PARAGRAPH_0_ID).following_filtered_siblings_iter(&test_tree_filter), true),
		{ BUTTON_3_2_ID, LABEL_3_1_0_ID, PARAGRAPH_2_ID, LABEL_1_1_ID });
	assert_local_ids(@node_local_ids(node_ref(&tree, LABEL_3_1_0_ID).following_filtered_siblings_iter(&test_tree_filter), true),
		{ BUTTON_3_2_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).following_filtered_siblings_iter(&test_tree_filter).next_back()));
}

fn void preceding_filtered_siblings() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().preceding_filtered_siblings_iter(&test_tree_filter).next()));
	assert_local_ids(@node_local_ids(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_filtered_siblings_iter(&test_tree_filter)),
		{ PARAGRAPH_2_ID, LABEL_1_1_ID, PARAGRAPH_0_ID });
	assert_local_ids(@node_local_ids(node_ref(&tree, LABEL_3_1_0_ID).preceding_filtered_siblings_iter(&test_tree_filter)),
		{ PARAGRAPH_2_ID, LABEL_1_1_ID, PARAGRAPH_0_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).preceding_filtered_siblings_iter(&test_tree_filter).next()));
	assert_ids(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_filtered_siblings(&test_tree_filter),
		{ PARAGRAPH_2_ID, LABEL_1_1_ID, PARAGRAPH_0_ID });
}

fn void preceding_filtered_siblings_reversed() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.state().root().preceding_filtered_siblings_iter(&test_tree_filter).next_back()));
	assert_local_ids(@node_local_ids(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).preceding_filtered_siblings_iter(&test_tree_filter), true),
		{ PARAGRAPH_0_ID, LABEL_1_1_ID, PARAGRAPH_2_ID });
	assert_local_ids(@node_local_ids(node_ref(&tree, LABEL_3_1_0_ID).preceding_filtered_siblings_iter(&test_tree_filter), true),
		{ PARAGRAPH_0_ID, LABEL_1_1_ID, PARAGRAPH_2_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).preceding_filtered_siblings_iter(&test_tree_filter).next_back()));
}

fn void filtered_children() @test
{
	Tree tree = test_tree();
	assert_local_ids(@node_local_ids(tree.state().root().filtered_children_iter(&test_tree_filter)),
		{ PARAGRAPH_0_ID, LABEL_1_1_ID, PARAGRAPH_2_ID, LABEL_3_1_0_ID, BUTTON_3_2_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).filtered_children_iter(&test_tree_filter).next()));
	assert(!@ok(node_ref(&tree, LABEL_0_0_IGNORED_ID).filtered_children_iter(&test_tree_filter).next()));
	assert_ids(tree.state().root().filtered_children(&test_tree_filter),
		{ PARAGRAPH_0_ID, LABEL_1_1_ID, PARAGRAPH_2_ID, LABEL_3_1_0_ID, BUTTON_3_2_ID });
}

fn void filtered_children_reversed() @test
{
	Tree tree = test_tree();
	assert_local_ids(@node_local_ids(tree.state().root().filtered_children_iter(&test_tree_filter), true),
		{ BUTTON_3_2_ID, LABEL_3_1_0_ID, PARAGRAPH_2_ID, LABEL_1_1_ID, PARAGRAPH_0_ID });
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).filtered_children_iter(&test_tree_filter).next_back()));
	assert(!@ok(node_ref(&tree, LABEL_0_0_IGNORED_ID).filtered_children_iter(&test_tree_filter).next_back()));
}

<* C3: the child id iterator (Rust: `NodeRef::child_ids`), front, back and `len`. *>
fn void child_ids_iterator() @test
{
	Tree tree = test_tree();
	ChildIds it = tree.state().root().child_ids_iter();
	assert(it.len() == 4);
	assert(it.next()!! == nid(PARAGRAPH_0_ID));
	assert(it.next_back()!! == nid(PARAGRAPH_3_IGNORED_ID));
	assert(it.len() == 2);
	assert_local_ids(@local_ids(it), { PARAGRAPH_1_IGNORED_ID, PARAGRAPH_2_ID });
	assert(@local_ids(node_ref(&tree, LABEL_0_0_IGNORED_ID).child_ids_iter()).len == 0);
}

// ---------------------------------------------------------------------------------------------------------------------
// node.rs

fn void parent_and_index() @test
{
	Tree tree = test_tree();
	assert(!@ok(tree.get_state().root_node().index_in_parent()));
	NodeRef p0 = node_ref(&tree, PARAGRAPH_0_ID);
	assert(p0.parent_id()!! == nid(ROOT_ID) && p0.index_in_parent()!! == 0);
	NodeRef l00 = node_ref(&tree, LABEL_0_0_IGNORED_ID);
	assert(l00.parent_id()!! == nid(PARAGRAPH_0_ID) && l00.index_in_parent()!! == 0);
	NodeRef p1 = node_ref(&tree, PARAGRAPH_1_IGNORED_ID);
	assert(p1.parent_id()!! == nid(ROOT_ID) && p1.index_in_parent()!! == 1);
}

fn void deepest_first_child() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().deepest_first_child()!!.id_ == LABEL_0_0_IGNORED_ID);
	assert(node_ref(&tree, PARAGRAPH_0_ID).deepest_first_child()!!.id_ == LABEL_0_0_IGNORED_ID);
	assert(!@ok(node_ref(&tree, LABEL_0_0_IGNORED_ID).deepest_first_child()));
}

fn void filtered_parent() @test
{
	Tree tree = test_tree();
	assert(node_ref(&tree, LABEL_1_1_ID).filtered_parent(&test_tree_filter)!!.id_ == ROOT_ID);
	assert(!@ok(tree.get_state().root_node().filtered_parent(&test_tree_filter)));
}

fn void deepest_first_filtered_child() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().deepest_first_filtered_child(&test_tree_filter)!!.id_ == PARAGRAPH_0_ID);
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).deepest_first_filtered_child(&test_tree_filter)));
	assert(!@ok(node_ref(&tree, LABEL_0_0_IGNORED_ID).deepest_first_filtered_child(&test_tree_filter)));
}

fn void deepest_last_child() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().deepest_last_child()!!.id_ == EMPTY_CONTAINER_3_3_IGNORED_ID);
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).deepest_last_child()!!.id_ == EMPTY_CONTAINER_3_3_IGNORED_ID);
	assert(!@ok(node_ref(&tree, BUTTON_3_2_ID).deepest_last_child()));
}

fn void deepest_last_filtered_child() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().deepest_last_filtered_child(&test_tree_filter)!!.id_ == BUTTON_3_2_ID);
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).deepest_last_filtered_child(&test_tree_filter)!!.id_ == BUTTON_3_2_ID);
	assert(!@ok(node_ref(&tree, BUTTON_3_2_ID).deepest_last_filtered_child(&test_tree_filter)));
	assert(!@ok(node_ref(&tree, PARAGRAPH_0_ID).deepest_last_filtered_child(&test_tree_filter)));
}

fn void is_descendant_of() @test
{
	Tree tree = test_tree();
	NodeRef root = tree.get_state().root_node();
	NodeRef p0 = node_ref(&tree, PARAGRAPH_0_ID);
	NodeRef p2 = node_ref(&tree, PARAGRAPH_2_ID);
	assert(p0.is_descendant_of(&root));
	assert(node_ref(&tree, LABEL_0_0_IGNORED_ID).is_descendant_of(&root));
	assert(node_ref(&tree, LABEL_0_0_IGNORED_ID).is_descendant_of(&p0));
	assert(!node_ref(&tree, LABEL_0_0_IGNORED_ID).is_descendant_of(&p2));
	assert(!p0.is_descendant_of(&p2));
}

fn void is_root() @test
{
	Tree tree = test_tree();
	assert(node_ref(&tree, ROOT_ID).is_root());
	assert(!node_ref(&tree, PARAGRAPH_0_ID).is_root());
}

fn void bounding_box() @test
{
	Tree tree = test_tree();
	assert(!@ok(node_ref(&tree, ROOT_ID).bounding_box()));
	assert(node_ref(&tree, PARAGRAPH_1_IGNORED_ID).bounding_box()!! == rect::new(10.0, 40.0, 810.0, 80.0));
	assert(node_ref(&tree, LABEL_1_1_ID).bounding_box()!! == rect::new(20.0, 50.0, 100.0, 70.0));
}

fn void node_at_point() @test
{
	Tree tree = test_tree();
	NodeRef root = tree.get_state().root_node();
	assert(!@ok(root.node_at_point(point::new(10.0, 40.0), &test_tree_filter)));
	assert(root.node_at_point(point::new(20.0, 50.0), &test_tree_filter)!!.id_ == LABEL_1_1_ID);
	assert(root.node_at_point(point::new(50.0, 60.0), &test_tree_filter)!!.id_ == LABEL_1_1_ID);
	assert(!@ok(root.node_at_point(point::new(100.0, 70.0), &test_tree_filter)));
}

fn void first_filtered_child() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().first_filtered_child(&test_tree_filter)!!.id_ == PARAGRAPH_0_ID);
	// Descends through ExcludeNode children (EMPTY_CONTAINER_3_0 then into LINK_3_1) to find the first included descendant.
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).first_filtered_child(&test_tree_filter)!!.id_ == LABEL_3_1_0_ID);
	assert(!@ok(node_ref(&tree, LABEL_2_0_ID).first_filtered_child(&test_tree_filter)));
}

fn void last_filtered_child() @test
{
	Tree tree = test_tree();
	// Reverse order: skips the trailing ExcludeNode container, returns the included button.
	assert(node_ref(&tree, PARAGRAPH_3_IGNORED_ID).last_filtered_child(&test_tree_filter)!!.id_ == BUTTON_3_2_ID);
	assert(!@ok(node_ref(&tree, LABEL_2_0_ID).last_filtered_child(&test_tree_filter)));
}

fn void transform() @test
{
	Tree tree = test_tree();
	assert(tree.get_state().root_node().transform() == affine::IDENTITY);
	Affine expected = affine::translate(vec2::new(10.0, 40.0));
	assert(node_ref(&tree, PARAGRAPH_1_IGNORED_ID).transform() == expected);
	// LABEL_1_1 inherits its parent's translation (it has none of its own).
	assert(node_ref(&tree, LABEL_1_1_ID).transform() == expected);
}

fn void relative_transform() @test
{
	Tree tree = test_tree();
	NodeRef label = node_ref(&tree, LABEL_1_1_ID);
	NodeRef paragraph = node_ref(&tree, PARAGRAPH_1_IGNORED_ID);
	NodeRef root = tree.get_state().root_node();
	assert(label.relative_transform(&paragraph) == affine::IDENTITY);
	assert(label.relative_transform(&root) == affine::translate(vec2::new(10.0, 40.0)));
}

fn void no_label_or_labelled_by() @test
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	update.push((NodeId)1, n(BUTTON));
	Tree tree = tree::new(&update, false, tmem);
	assert(!@ok(node_ref(&tree, 1).label()));
}

fn void label_from_labelled_by() @test
{
	// The following mock UI probably isn't very localization-friendly, but it's good for this test.
	String label_1 = "Check email every";
	String label_2 = "minutes";
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2, (NodeId)3, (NodeId)4 });
	update.push((NodeId)0, root);
	Node check_box = n(CHECK_BOX);
	check_box.set_labelled_by({ (NodeId)2, (NodeId)4 });
	update.push((NodeId)1, check_box);
	Node l1 = n(LABEL);
	l1.set_value(label_1);
	update.push((NodeId)2, l1);
	Node text_input = n(TEXT_INPUT);
	text_input.push_labelled_by((NodeId)4);
	update.push((NodeId)3, text_input);
	Node l2 = n(LABEL);
	l2.set_value(label_2);
	update.push((NodeId)4, l2);
	Tree tree = tree::new(&update, false, tmem);
	assert(node_ref(&tree, 1).label()!! == "Check email every minutes");
	assert(node_ref(&tree, 3).label()!! == label_2);
}

fn void label_from_descendant_label() @test
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)3, (NodeId)6, (NodeId)8, (NodeId)10, (NodeId)12 });
	update.push((NodeId)0, root);

	Node default_button = n(DEFAULT_BUTTON);
	default_button.push_child((NodeId)2);
	update.push((NodeId)1, default_button);
	Node default_button_label = n(IMAGE);
	default_button_label.set_label("Play");
	update.push((NodeId)2, default_button_label);

	Node link = n(LINK);
	link.push_child((NodeId)4);
	update.push((NodeId)3, link);
	Node link_label_container = n(GENERIC_CONTAINER);
	link_label_container.push_child((NodeId)5);
	update.push((NodeId)4, link_label_container);
	Node link_label = n(LABEL);
	link_label.set_value("Watch in browser");
	update.push((NodeId)5, link_label);

	Role[*] roles = { CHECK_BOX, RADIO_BUTTON, BUTTON };
	String[*] labels = { "Resume from previous position", "Normal speed", "More" };
	foreach (i, role : roles)
	{
		Node control = n(role);
		control.push_child((NodeId)(7 + i * 2));
		update.push((NodeId)(6 + i * 2), control);
		Node label = n(LABEL);
		label.set_value(labels[i]);
		update.push((NodeId)(7 + i * 2), label);
	}

	Node menu = n(MENU);
	menu.set_children({ (NodeId)13, (NodeId)15, (NodeId)17 });
	update.push((NodeId)12, menu);
	Role[*] item_roles = { MENU_ITEM, MENU_ITEM_CHECK_BOX, MENU_ITEM_RADIO };
	String[*] item_labels = { "Share", "Apply volume processing", "Maximize loudness for noisy environment" };
	foreach (i, role : item_roles)
	{
		Node item = n(role);
		item.push_child((NodeId)(14 + i * 2));
		update.push((NodeId)(13 + i * 2), item);
		Node label = n(LABEL);
		label.set_value(item_labels[i]);
		update.push((NodeId)(14 + i * 2), label);
	}
	Tree tree = tree::new(&update, false, tmem);
	assert(node_ref(&tree, 1).label()!! == "Play");
	assert(node_ref(&tree, 3).label()!! == "Watch in browser");
	assert(node_ref(&tree, 6).label()!! == "Resume from previous position");
	assert(node_ref(&tree, 8).label()!! == "Normal speed");
	assert(node_ref(&tree, 10).label()!! == "More");
	assert(node_ref(&tree, 13).label()!! == "Share");
	assert(node_ref(&tree, 15).label()!! == "Apply volume processing");
	assert(node_ref(&tree, 17).label()!! == "Maximize loudness for noisy environment");
}

fn Tree placeholder_tree(String run_value)
{
	TreeUpdate update = new_update((NodeId)1, true, (NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node text_input = n(MULTILINE_TEXT_INPUT);
	text_input.set_bounds({ 8.0, 8.0, 296.0, 69.5 });
	text_input.push_child((NodeId)2);
	text_input.set_placeholder("John Doe");
	usz index = run_value.len;
	text_input.set_text_selection({ { (NodeId)2, index }, { (NodeId)2, index } });
	text_input.add_action(FOCUS);
	update.push((NodeId)1, text_input);
	Node run = n(TEXT_RUN);
	run.set_bounds({ 12.0, 10.0, run_value.len ? 20.0 : 12.0, 24.0 });
	run.set_value(run_value);
	if (run_value.len)
	{
		run.set_character_lengths({ 1 });
		run.set_character_positions({ 0.0 });
		run.set_character_widths({ 8.0 });
		run.set_word_starts({ 0 });
	}
	else
	{
		run.set_character_lengths({});
		run.set_character_positions({});
		run.set_character_widths({});
	}
	run.set_text_direction(LEFT_TO_RIGHT);
	update.push((NodeId)2, run);
	return tree::new(&update, false, tmem);
}

fn void placeholder_should_be_exposed_on_empty_text_input() @test
{
	Tree tree = placeholder_tree("");
	assert(node_ref(&tree, 1).placeholder()!! == "John Doe");
}

fn void placeholder_should_be_ignored_on_non_empty_text_input() @test
{
	Tree tree = placeholder_tree("A");
	assert(!@ok(node_ref(&tree, 1).placeholder()));
}

fn void hidden_flag_should_be_inherited() @test
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node container = n(GENERIC_CONTAINER);
	container.set_hidden();
	container.push_child((NodeId)2);
	update.push((NodeId)1, container);
	Node leaf = n(BUTTON);
	leaf.set_label("OK");
	update.push((NodeId)2, leaf);
	Tree tree = tree::new(&update, false, tmem);
	assert(node_ref(&tree, 2).is_hidden());
}

fn Tree focus_tree(NodeId focus, bool list_box)
{
	TreeUpdate update = new_update(focus);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	if (list_box)
	{
		Node lb = n(LIST_BOX);
		lb.set_children({ (NodeId)2 });
		lb.set_active_descendant((NodeId)2);
		update.push((NodeId)1, lb);
		update.push((NodeId)2, n(LIST_BOX_OPTION));
	}
	else
	{
		update.push((NodeId)1, n(BUTTON));
	}
	return tree::new(&update, true, tmem);
}

fn void is_focused_when_node_has_focus() @test
{
	Tree tree = focus_tree((NodeId)1, false);
	assert(node_ref(&tree, 1).is_focused());
}

fn void is_focused_when_node_does_not_have_focus() @test
{
	Tree tree = focus_tree((NodeId)0, false);
	assert(!node_ref(&tree, 1).is_focused());
}

fn void is_focused_active_descendant_is_focused() @test
{
	Tree tree = focus_tree((NodeId)1, true);
	assert(node_ref(&tree, 2).is_focused());
}

fn void is_focused_node_with_active_descendant_is_not_focused() @test
{
	Tree tree = focus_tree((NodeId)1, true);
	assert(!node_ref(&tree, 1).is_focused());
}

fn String? text_input_value(Role role, String value)
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node input = n(role);
	input.set_value(value);
	update.push((NodeId)1, input);
	Tree tree = tree::new(&update, false, tmem);
	return node_ref(&tree, 1).value();
}

fn void masked_password_value_is_exposed_as_is() @test
{
	assert(text_input_value(PASSWORD_INPUT, "***")!! == "***");
}

fn void unmasked_password_value_is_masked() @test
{
	assert(text_input_value(PASSWORD_INPUT, "a\U0001f44db")!! == "\u2022\u2022\u2022");
}

fn void text_input_value_is_not_masked() @test
{
	assert(text_input_value(TEXT_INPUT, "a\U0001f44db")!! == "a\U0001f44db");
}

// ---------------------------------------------------------------------------------------------------------------------
// filters.rs

fn void assert_filter_result(FilterResult expected, Tree* tree, ulong id)
{
	NodeRef node = node_ref(tree, id);
	FilterResult got = accesskit_consumer::common_filter(&node);
	assert(got == expected, "node #%d: expected %s, got %s", id, expected, got);
}

fn Tree two_node_tree(Role root_role, bool root_hidden, Role child_role, bool child_hidden, NodeId focus, bool host_focused)
{
	TreeUpdate update = new_update(focus);
	Node root = n(root_role);
	if (root_hidden) root.set_hidden();
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node child = n(child_role);
	if (child_hidden) child.set_hidden();
	update.push((NodeId)1, child);
	return tree::new(&update, host_focused, tmem);
}

fn void normal() @test
{
	Tree tree = two_node_tree(WINDOW, false, BUTTON, false, (NodeId)0, false);
	assert_filter_result(INCLUDE, &tree, 1);
}

fn void hidden() @test
{
	Tree tree = two_node_tree(WINDOW, false, BUTTON, true, (NodeId)0, false);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 1);
}

fn void hidden_but_focused() @test
{
	Tree tree = two_node_tree(WINDOW, false, BUTTON, true, (NodeId)1, true);
	assert_filter_result(INCLUDE, &tree, 1);
}

fn void generic_container() @test
{
	Tree tree = two_node_tree(GENERIC_CONTAINER, false, BUTTON, false, (NodeId)0, false);
	assert_filter_result(EXCLUDE_NODE, &tree, 0);
	NodeRef root = node_ref(&tree, 0);
	assert(accesskit_consumer::common_filter_with_root_exception(&root) == INCLUDE);
	assert_filter_result(INCLUDE, &tree, 1);
}

fn void hidden_parent() @test
{
	Tree tree = two_node_tree(GENERIC_CONTAINER, true, BUTTON, false, (NodeId)0, false);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 0);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 1);
}

fn void hidden_parent_but_focused() @test
{
	Tree tree = two_node_tree(GENERIC_CONTAINER, true, BUTTON, false, (NodeId)1, true);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 0);
	assert_filter_result(INCLUDE, &tree, 1);
}

fn void text_run() @test
{
	Tree tree = two_node_tree(TEXT_INPUT, false, TEXT_RUN, false, (NodeId)0, false);
	assert_filter_result(EXCLUDE_NODE, &tree, 1);
}

fn Tree clipped_children_test_tree()
{
	TreeUpdate update = new_update((NodeId)0);
	Node root = n(SCROLL_VIEW);
	root.set_clips_children();
	root.set_bounds(rect::new(0.0, 0.0, 30.0, 30.0));
	NodeId[11] children;
	foreach (i, &c : children) *c = (NodeId)(i + 1);
	root.set_children(&children);
	update.push((NodeId)0, root);
	double[11] y0s = { -30, -20, -10, 0, 0, 10, 20, 0, 30, 40, 50 };
	foreach (i, y0 : y0s)
	{
		Node child = n(UNKNOWN);
		if (i == 3 || i == 7)
		{
			child.set_hidden();
		}
		else
		{
			child.set_bounds(rect::new(0.0, y0, 30.0, y0 + 10.0));
		}
		update.push((NodeId)(i + 1), child);
	}
	return tree::new(&update, false, tmem);
}

fn void clipped_children_excluded_above() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 1);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 2);
}

fn void clipped_children_included_above() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(INCLUDE, &tree, 3);
}

fn void clipped_children_hidden() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 4);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 8);
}

fn void clipped_children_visible() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(INCLUDE, &tree, 5);
	assert_filter_result(INCLUDE, &tree, 6);
	assert_filter_result(INCLUDE, &tree, 7);
}

fn void clipped_children_included_below() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(INCLUDE, &tree, 9);
}

fn void clipped_children_excluded_below() @test
{
	Tree tree = clipped_children_test_tree();
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 10);
	assert_filter_result(EXCLUDE_SUBTREE, &tree, 11);
}

// C3 addition: freeing a tree built with the heap allocator releases everything.
fn void tree_free_releases_nodes() @test
{
	TreeUpdate update;
	update.init(mem);
	defer update.free();
	Node root = node::new(WINDOW);
	root.set_children({ (NodeId)1 });
	update.push((NodeId)0, root);
	Node child = node::new(BUTTON);
	child.set_label("OK");
	update.push((NodeId)1, child);
	update.has_tree = true;
	update.tree = tree_info::new((NodeId)0);
	Tree tree = tree::new(&update, true);
	defer tree.free();
	tree.update_and_process_changes(&update, null);
	assert(node_ref(&tree, 1).label()!! == "OK");
}

// ---------------------------------------------------------------------------------------------------------------------
// node.rs: FullNodeId (Rust: `mod node_id`) and locate

fn void new_and_to_components_round_trip() @test
{
	FullNodeId id = full_node_id::new((NodeId)42, (TreeIndex)7);
	assert(id.local_id() == (NodeId)42);
	assert(id.tree_index() == (TreeIndex)7);
}

fn void with_same_tree_preserves_tree_index() @test
{
	FullNodeId id = full_node_id::new((NodeId)100, (TreeIndex)5);
	FullNodeId new_id = id.with_same_tree((NodeId)200);
	assert(new_id.local_id() == (NodeId)200);
	assert(new_id.tree_index() == (TreeIndex)5);
}

fn void into_u128() @test
{
	FullNodeId id = full_node_id::new((NodeId)12345, (TreeIndex)67);
	assert(id.local_id() == (NodeId)12345);
	assert(id.tree_index() == (TreeIndex)67);
	// Rust: `From<FullNodeId> for u128` is `(local_id << 64) | tree_index`.
	assert(id.to_u128() == ((uint128)12345 << 64) | 67);
}

fn void equality() @test
{
	FullNodeId id1 = full_node_id::new((NodeId)1, (TreeIndex)2);
	FullNodeId id2 = full_node_id::new((NodeId)1, (TreeIndex)2);
	FullNodeId id3 = full_node_id::new((NodeId)1, (TreeIndex)3);
	FullNodeId id4 = full_node_id::new((NodeId)2, (TreeIndex)2);
	assert(id1 == id2);
	assert(id1 != id3);
	assert(id1 != id4);
}

fn void locate() @test
{
	Tree tree = test_tree();
	NodeRef root = tree.get_state().root_node();
	assert(root.locate() == (NodeLocation){ ROOT_ID, tree_id::ROOT });
	NodeRef child = node_ref(&tree, PARAGRAPH_0_ID);
	assert(child.locate() == (NodeLocation){ PARAGRAPH_0_ID, tree_id::ROOT });
}

// ---------------------------------------------------------------------------------------------------------------------
// tree.rs: TreeIndexMap

const TreeId SUBTREE_ID = (TreeId)1; // Rust: `TreeId(Uuid::from_u128(1))`
const TreeId NESTED_SUBTREE_ID = (TreeId)2;

macro FullNodeId subtree_node_id(n) => full_node_id::new((NodeId)n, (TreeIndex)1);
macro FullNodeId nested_subtree_node_id(n) => full_node_id::new((NodeId)n, (TreeIndex)2);

fn void tree_index_map_assigns_sequential_indices() @test
{
	TreeIndexMap map;
	map.init(tmem);
	assert(map.get_or_create_index(tree_id::ROOT) == (TreeIndex)0);
	assert(map.get_or_create_index((TreeId)1) == (TreeIndex)1);
	assert(map.get_or_create_index((TreeId)2) == (TreeIndex)2);
}

fn void tree_index_map_returns_same_index_for_same_id() @test
{
	TreeIndexMap map;
	map.init(tmem);
	TreeIndex index1 = map.get_or_create_index(tree_id::ROOT);
	TreeIndex index2 = map.get_or_create_index(tree_id::ROOT);
	assert(index1 == index2);
}

fn void tree_index_map_get_id_returns_correct_id() @test
{
	TreeIndexMap map;
	map.init(tmem);
	TreeIndex index1 = map.get_or_create_index(tree_id::ROOT);
	TreeIndex index2 = map.get_or_create_index((TreeId)1);
	assert(map.get_id(index1)!! == tree_id::ROOT);
	assert(map.get_id(index2)!! == (TreeId)1);
}

fn void tree_index_map_get_id_returns_none_for_unknown_index() @test
{
	TreeIndexMap map;
	map.init(tmem);
	assert(!@ok(map.get_id((TreeIndex)0)));
	assert(!@ok(map.get_id((TreeIndex)999)));
}

fn void tree_index_map_get_index_returns_existing_index() @test
{
	TreeIndexMap map;
	map.init(tmem);
	TreeIndex created1 = map.get_or_create_index(tree_id::ROOT);
	TreeIndex created2 = map.get_or_create_index((TreeId)1);
	assert(map.get_index(tree_id::ROOT)!! == created1);
	assert(map.get_index((TreeId)1)!! == created2);
}

fn void tree_index_map_get_index_returns_none_for_unknown_id() @test
{
	TreeIndexMap map;
	map.init(tmem);
	assert(!@ok(map.get_index(tree_id::ROOT)));
	assert(!@ok(map.get_index((TreeId)42)));
}

fn void tree_index_map_get_index_does_not_create_mapping() @test
{
	TreeIndexMap map;
	map.init(tmem);
	TreeId unknown = (TreeId)7;
	assert(!@ok(map.get_index(unknown)));
	assert(map.get_or_create_index(tree_id::ROOT) == (TreeIndex)0);
	assert(!@ok(map.get_index(unknown)));
}

// ---------------------------------------------------------------------------------------------------------------------
// tree.rs: subtrees

<* Records every change (Rust: the per-test `Handler` structs that push `node.id()`). *>
struct Recorder (ChangeHandler)
{
	List{FullNodeId} added;
	List{FullNodeId} updated;
	List{FullNodeId} removed;
	List{FocusMove} focus_moves;
}

struct FocusMove
{
	bool has_old;
	FullNodeId old;
	bool has_new;
	FullNodeId new;
}

fn Recorder recorder()
{
	Recorder r;
	r.added.init(tmem);
	r.updated.init(tmem);
	r.removed.init(tmem);
	r.focus_moves.init(tmem);
	return r;
}

fn void Recorder.node_added(&self, NodeRef* node) @dynamic => self.added.push(node.full_id());
fn void Recorder.node_updated(&self, NodeRef* old_node, NodeRef* new_node) @dynamic => self.updated.push(new_node.full_id());
fn void Recorder.focus_moved(&self, NodeRef* old_node, NodeRef* new_node) @dynamic
{
	self.focus_moves.push({ old_node != null, old_node ? old_node.full_id() : (FullNodeId)0,
		new_node != null, new_node ? new_node.full_id() : (FullNodeId)0 });
}
fn void Recorder.node_removed(&self, NodeRef* node) @dynamic => self.removed.push(node.full_id());

fn bool has_id(List{FullNodeId}* ids, FullNodeId id)
{
	foreach (i : *ids) if (i == id) return true;
	return false;
}

fn TreeUpdate tree_update(TreeId tree_id, NodeId focus, bool has_tree = true, NodeId root = (NodeId)0)
{
	TreeUpdate u = new_update(focus, has_tree, root);
	u.tree_id = tree_id;
	return u;
}

fn Node with_children(Role role, NodeId[] children)
{
	Node node = n(role);
	node.set_children(children);
	return node;
}

fn Node graft(TreeId subtree_id)
{
	Node node = n(GENERIC_CONTAINER);
	node.set_tree_id(subtree_id);
	return node;
}

<* A window (0) whose only child (1) is the graft node of `SUBTREE_ID`. *>
fn Tree graft_tree(bool is_host_focused = false, NodeId focus = (NodeId)0)
{
	TreeUpdate update = tree_update(tree_id::ROOT, focus);
	update.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	update.push((NodeId)1, graft(SUBTREE_ID));
	return tree::new(&update, is_host_focused, tmem);
}

<* A window (0) with the graft node of `SUBTREE_ID` (1) and a plain container (2). *>
fn Tree two_container_graft_tree()
{
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0);
	update.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	update.push((NodeId)1, graft(SUBTREE_ID));
	update.push((NodeId)2, n(GENERIC_CONTAINER));
	return tree::new(&update, false, tmem);
}

<* Push `SUBTREE_ID`: a document (0) with a paragraph (1). *>
fn void push_document_subtree(Tree* tree, Role child_role = PARAGRAPH)
{
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	subtree_update.push((NodeId)1, n(child_role));
	tree.update_and_process_changes(&subtree_update, null);
}

fn void graft_node_tracks_subtree() @test
{
	Tree tree = graft_tree();
	assert(tree.get_state().graft_parents.get((uint128)SUBTREE_ID)!! == nid(1));
}

fn void reparent_subtree_by_removing_old_graft() @test
{
	Tree tree = two_container_graft_tree();
	assert(tree.get_state().graft_parents.get((uint128)SUBTREE_ID)!! == nid(1));
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)0, with_children(WINDOW, { (NodeId)2 }));
	update.push((NodeId)2, graft(SUBTREE_ID));
	tree.update_and_process_changes(&update, null);
	assert(tree.get_state().graft_parents.get((uint128)SUBTREE_ID)!! == nid(2));
}

fn void reparent_subtree_by_clearing_old_graft_tree_id() @test
{
	Tree tree = two_container_graft_tree();
	assert(tree.get_state().graft_parents.get((uint128)SUBTREE_ID)!! == nid(1));
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)1, n(GENERIC_CONTAINER));
	update.push((NodeId)2, graft(SUBTREE_ID));
	tree.update_and_process_changes(&update, null);
	assert(tree.get_state().graft_parents.get((uint128)SUBTREE_ID)!! == nid(2));
}

fn void node_by_tree_local_id_finds_root_tree_node() @test
{
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0);
	update.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	update.push((NodeId)1, n(BUTTON));
	Tree tree = tree::new(&update, false, tmem);
	NodeRef root = tree.get_state().node_by_tree_local_id((NodeId)0, tree_id::ROOT)!!;
	assert(root.full_id() == nid(0));
	assert(root.role() == WINDOW);
	NodeRef child = tree.get_state().node_by_tree_local_id((NodeId)1, tree_id::ROOT)!!;
	assert(child.full_id() == nid(1));
	assert(child.role() == BUTTON);
}

fn void node_by_tree_local_id_finds_subtree_node() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree);
	NodeRef sub_root = tree.get_state().node_by_tree_local_id((NodeId)0, SUBTREE_ID)!!;
	assert(sub_root.full_id() == subtree_node_id(0));
	assert(sub_root.role() == DOCUMENT);
	NodeRef sub_child = tree.get_state().node_by_tree_local_id((NodeId)1, SUBTREE_ID)!!;
	assert(sub_child.full_id() == subtree_node_id(1));
	assert(sub_child.role() == PARAGRAPH);
	NodeRef graft_node = tree.get_state().node_by_tree_local_id((NodeId)1, tree_id::ROOT)!!;
	assert(graft_node.full_id() == nid(1));
	assert(graft_node.role() == GENERIC_CONTAINER);
}

fn void node_by_tree_local_id_returns_none_for_unknown_tree_id() @test
{
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0);
	update.push((NodeId)0, n(WINDOW));
	Tree tree = tree::new(&update, false, tmem);
	assert(!@ok(tree.get_state().node_by_tree_local_id((NodeId)0, SUBTREE_ID)));
}

fn void node_by_tree_local_id_returns_none_for_unknown_local_id() @test
{
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0);
	update.push((NodeId)0, n(WINDOW));
	Tree tree = tree::new(&update, false, tmem);
	assert(!@ok(tree.get_state().node_by_tree_local_id((NodeId)999, tree_id::ROOT)));
}

fn void subtree_root_parent_is_graft_when_graft_exists_first() @test
{
	Tree tree = graft_tree();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, n(DOCUMENT));
	tree.update_and_process_changes(&subtree_update, null);
	NodeRef subtree_root = tree.get_state().node_by_id(subtree_node_id(0))!!;
	assert(subtree_root.parent_id()!! == nid(1));
	NodeRef graft_node = tree.get_state().node_by_id(nid(1))!!;
	FullNodeId[] children = graft_node.child_ids();
	assert(children.len == 1);
	assert(children[0] == subtree_node_id(0));
}

fn void subtree_nodes_removed_when_graft_removed() @test
{
	Tree tree = graft_tree();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	subtree_update.push((NodeId)1, graft(NESTED_SUBTREE_ID));
	tree.update_and_process_changes(&subtree_update, null);
	TreeUpdate nested_update = tree_update(NESTED_SUBTREE_ID, (NodeId)0);
	nested_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	nested_update.push((NodeId)1, n(PARAGRAPH));
	tree.update_and_process_changes(&nested_update, null);

	TreeState* state = tree.get_state();
	assert(@ok(state.node_by_id(subtree_node_id(0))));
	assert(@ok(state.node_by_id(subtree_node_id(1))));
	assert(@ok(state.node_by_id(nested_subtree_node_id(0))));
	assert(@ok(state.node_by_id(nested_subtree_node_id(1))));

	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)0, with_children(WINDOW, {}));
	tree.update_and_process_changes(&update, null);

	assert(!@ok(state.node_by_id(subtree_node_id(0))));
	assert(!@ok(state.node_by_id(subtree_node_id(1))));
	assert(!@ok(state.node_by_id(nested_subtree_node_id(0))));
	assert(!@ok(state.node_by_id(nested_subtree_node_id(1))));
	assert(!state.subtrees.has_key((uint128)SUBTREE_ID));
	assert(!state.subtrees.has_key((uint128)NESTED_SUBTREE_ID));
}

fn void subtree_nodes_removed_when_graft_tree_id_cleared() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree);
	TreeState* state = tree.get_state();
	assert(@ok(state.node_by_id(subtree_node_id(0))));
	assert(@ok(state.node_by_id(subtree_node_id(1))));

	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)1, n(GENERIC_CONTAINER));
	tree.update_and_process_changes(&update, null);

	assert(!@ok(state.node_by_id(subtree_node_id(0))));
	assert(!@ok(state.node_by_id(subtree_node_id(1))));
	assert(!state.subtrees.has_key((uint128)SUBTREE_ID));
}

fn void graft_node_has_no_children_when_subtree_not_pushed() @test
{
	Tree tree = graft_tree();
	NodeRef graft_node = tree.get_state().node_by_id(nid(1))!!;
	assert(graft_node.child_ids().len == 0);
	assert(graft_node.children().len == 0);
}

fn void node_added_called_when_subtree_pushed() @test
{
	Tree tree = graft_tree();
	Recorder handler = recorder();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1, (NodeId)2 }));
	subtree_update.push((NodeId)1, n(PARAGRAPH));
	subtree_update.push((NodeId)2, n(BUTTON));
	tree.update_and_process_changes(&subtree_update, &handler);
	assert(handler.added.len() == 3);
	assert(has_id(&handler.added, subtree_node_id(0)));
	assert(has_id(&handler.added, subtree_node_id(1)));
	assert(has_id(&handler.added, subtree_node_id(2)));
}

fn void node_removed_called_when_graft_removed() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree);
	assert(@ok(tree.get_state().node_by_id(subtree_node_id(0))));
	assert(@ok(tree.get_state().node_by_id(subtree_node_id(1))));
	Recorder handler = recorder();
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)0, with_children(WINDOW, {}));
	tree.update_and_process_changes(&update, &handler);
	assert(has_id(&handler.removed, nid(1)));
	assert(has_id(&handler.removed, subtree_node_id(0)));
	assert(has_id(&handler.removed, subtree_node_id(1)));
	assert(handler.removed.len() == 3);
}

fn void node_updated_called_when_subtree_reparented() @test
{
	Tree tree = two_container_graft_tree();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, n(DOCUMENT));
	tree.update_and_process_changes(&subtree_update, null);
	assert(tree.get_state().node_by_id(subtree_node_id(0))!!.parent()!!.full_id() == nid(1));

	Recorder handler = recorder();
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)0, false);
	update.push((NodeId)1, n(GENERIC_CONTAINER));
	update.push((NodeId)2, graft(SUBTREE_ID));
	tree.update_and_process_changes(&update, &handler);
	assert(has_id(&handler.updated, subtree_node_id(0)));
	assert(tree.get_state().node_by_id(subtree_node_id(0))!!.parent()!!.full_id() == nid(2));
}

fn void focus_moved_called_when_focus_moves_to_subtree() @test
{
	Tree tree = graft_tree(true);
	push_document_subtree(&tree, BUTTON);
	Recorder handler = recorder();
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)1, false);
	tree.update_and_process_changes(&update, &handler);
	assert(handler.focus_moves.len() == 1);
	FocusMove m = handler.focus_moves[0];
	assert(m.has_old && m.old == nid(0));
	assert(m.has_new && m.new == subtree_node_id(0));
}

fn void focus_moved_called_when_subtree_focus_changes() @test
{
	Tree tree = graft_tree(true);
	push_document_subtree(&tree, BUTTON);
	TreeUpdate root_update = tree_update(tree_id::ROOT, (NodeId)1, false);
	tree.update_and_process_changes(&root_update, null);
	Recorder handler = recorder();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)1, false);
	tree.update_and_process_changes(&subtree_update, &handler);
	assert(handler.focus_moves.len() == 1);
	FocusMove m = handler.focus_moves[0];
	assert(m.has_old && m.old == subtree_node_id(0));
	assert(m.has_new && m.new == subtree_node_id(1));
}

<* Push `SUBTREE_ID` as a document (0) holding the graft node (1) of `NESTED_SUBTREE_ID` (and a button (2)). *>
fn void push_nested_graft_subtree(Tree* tree, NodeId focus, bool with_button = false)
{
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, focus);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, with_button ? (NodeId[]){ (NodeId)1, (NodeId)2 } : (NodeId[]){ (NodeId)1 }));
	subtree_update.push((NodeId)1, graft(NESTED_SUBTREE_ID));
	if (with_button) subtree_update.push((NodeId)2, n(BUTTON));
	tree.update_and_process_changes(&subtree_update, null);
}

fn void nested_subtree_focus_follows_graft_chain() @test
{
	Tree tree = graft_tree(true);
	push_nested_graft_subtree(&tree, (NodeId)0);
	TreeUpdate nested_update = tree_update(NESTED_SUBTREE_ID, (NodeId)1);
	nested_update.push((NodeId)0, with_children(GROUP, { (NodeId)1 }));
	nested_update.push((NodeId)1, n(BUTTON));
	tree.update_and_process_changes(&nested_update, null);
	TreeUpdate update = tree_update(tree_id::ROOT, (NodeId)1, false);
	tree.update_and_process_changes(&update, null);
	TreeUpdate update2 = tree_update(SUBTREE_ID, (NodeId)1, false);
	tree.update_and_process_changes(&update2, null);
	assert(tree.get_state().focus_id()!! == nested_subtree_node_id(1));
}

fn void nested_subtree_focus_update_changes_effective_focus() @test
{
	Tree tree = graft_tree(true);
	push_nested_graft_subtree(&tree, (NodeId)1);
	TreeUpdate nested_update = tree_update(NESTED_SUBTREE_ID, (NodeId)1);
	nested_update.push((NodeId)0, with_children(GROUP, { (NodeId)1, (NodeId)2 }));
	nested_update.push((NodeId)1, n(BUTTON));
	nested_update.push((NodeId)2, n(BUTTON));
	tree.update_and_process_changes(&nested_update, null);
	TreeUpdate root_update = tree_update(tree_id::ROOT, (NodeId)1, false);
	tree.update_and_process_changes(&root_update, null);
	assert(tree.get_state().focus_id()!! == nested_subtree_node_id(1));
	TreeUpdate update = tree_update(NESTED_SUBTREE_ID, (NodeId)2, false);
	tree.update_and_process_changes(&update, null);
	assert(tree.get_state().focus_id()!! == nested_subtree_node_id(2));
}

fn void nested_subtree_root_lookup_for_focus_only_update() @test
{
	Tree tree = graft_tree(true);
	push_nested_graft_subtree(&tree, (NodeId)0, true);
	TreeUpdate nested_update = tree_update(NESTED_SUBTREE_ID, (NodeId)0);
	nested_update.push((NodeId)0, with_children(GROUP, { (NodeId)1 }));
	nested_update.push((NodeId)1, n(BUTTON));
	tree.update_and_process_changes(&nested_update, null);
	TreeUpdate update = tree_update(SUBTREE_ID, (NodeId)2, false);
	tree.update_and_process_changes(&update, null);
	assert(tree.get_state().subtrees.get((uint128)SUBTREE_ID)!!.focus == subtree_node_id(2));
}

fn void subtree_root_change_updates_graft_and_parent() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree);
	Recorder handler = recorder();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)2, true, (NodeId)2);
	subtree_update.push((NodeId)2, with_children(ARTICLE, { (NodeId)3 }));
	subtree_update.push((NodeId)3, n(BUTTON));
	tree.update_and_process_changes(&subtree_update, &handler);

	TreeState* state = tree.get_state();
	FullNodeId[] children = state.node_by_id(nid(1))!!.child_ids();
	assert(children.len == 1);
	assert(children[0] == subtree_node_id(2));
	NodeRef new_subtree_root = state.node_by_id(subtree_node_id(2))!!;
	assert(new_subtree_root.parent_id()!! == nid(1));
	assert(new_subtree_root.role() == ARTICLE);
	assert(!@ok(state.node_by_id(subtree_node_id(0))));
	assert(!@ok(state.node_by_id(subtree_node_id(1))));
	assert(@ok(state.node_by_id(subtree_node_id(2))));
	assert(@ok(state.node_by_id(subtree_node_id(3))));
	assert(has_id(&handler.removed, subtree_node_id(0)));
	assert(has_id(&handler.removed, subtree_node_id(1)));
	assert(has_id(&handler.added, subtree_node_id(2)));
	assert(has_id(&handler.added, subtree_node_id(3)));
}

fn void subtree_root_change_to_existing_child() @test
{
	Tree tree = graft_tree();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	subtree_update.push((NodeId)1, with_children(ARTICLE, { (NodeId)2 }));
	subtree_update.push((NodeId)2, n(PARAGRAPH));
	tree.update_and_process_changes(&subtree_update, null);

	TreeState* state = tree.get_state();
	assert(state.node_by_id(nid(1))!!.child_ids()[0] == subtree_node_id(0));
	NodeRef old_root = state.node_by_id(subtree_node_id(0))!!;
	assert(old_root.role() == DOCUMENT);
	assert(old_root.parent_id()!! == nid(1));
	NodeRef child = state.node_by_id(subtree_node_id(1))!!;
	assert(child.role() == ARTICLE);
	assert(child.parent_id()!! == subtree_node_id(0));
	assert(state.node_by_id(subtree_node_id(2))!!.parent_id()!! == subtree_node_id(1));

	Recorder handler = recorder();
	TreeUpdate second = tree_update(SUBTREE_ID, (NodeId)1, true, (NodeId)1);
	second.push((NodeId)1, with_children(ARTICLE, { (NodeId)2 }));
	second.push((NodeId)2, n(PARAGRAPH));
	tree.update_and_process_changes(&second, &handler);

	FullNodeId[] children = state.node_by_id(nid(1))!!.child_ids();
	assert(children.len == 1);
	assert(children[0] == subtree_node_id(1));
	NodeRef new_root = state.node_by_id(subtree_node_id(1))!!;
	assert(new_root.parent_id()!! == nid(1));
	assert(new_root.role() == ARTICLE);
	assert(!@ok(state.node_by_id(subtree_node_id(0))));
	assert(state.node_by_id(subtree_node_id(2))!!.parent_id()!! == subtree_node_id(1));
	assert(has_id(&handler.removed, subtree_node_id(0)));
	assert(has_id(&handler.updated, subtree_node_id(1)));
	assert(!has_id(&handler.added, subtree_node_id(1)));
	assert(!has_id(&handler.added, subtree_node_id(2)));
}

fn void subtree_root_change_to_new_parent_of_old_root() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree);
	Recorder handler = recorder();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)2, true, (NodeId)2);
	subtree_update.push((NodeId)2, with_children(ARTICLE, { (NodeId)0 }));
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	subtree_update.push((NodeId)1, n(PARAGRAPH));
	tree.update_and_process_changes(&subtree_update, &handler);

	TreeState* state = tree.get_state();
	FullNodeId[] children = state.node_by_id(nid(1))!!.child_ids();
	assert(children.len == 1);
	assert(children[0] == subtree_node_id(2));
	NodeRef new_root = state.node_by_id(subtree_node_id(2))!!;
	assert(new_root.parent_id()!! == nid(1));
	assert(new_root.role() == ARTICLE);
	NodeRef old_root = state.node_by_id(subtree_node_id(0))!!;
	assert(old_root.parent_id()!! == subtree_node_id(2));
	assert(old_root.role() == DOCUMENT);
	assert(state.node_by_id(subtree_node_id(1))!!.parent_id()!! == subtree_node_id(0));
	assert(has_id(&handler.added, subtree_node_id(2)));
	assert(has_id(&handler.updated, subtree_node_id(0)));
	assert(!has_id(&handler.removed, subtree_node_id(0)));
	assert(!has_id(&handler.removed, subtree_node_id(1)));
}

fn void subtree_update_without_tree_preserves_root() @test
{
	Tree tree = graft_tree();
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)0);
	subtree_update.push((NodeId)0, with_children(DOCUMENT, { (NodeId)1 }));
	Node original = n(PARAGRAPH);
	original.set_label("original");
	subtree_update.push((NodeId)1, original);
	tree.update_and_process_changes(&subtree_update, null);

	Recorder handler = recorder();
	TreeUpdate second = tree_update(SUBTREE_ID, (NodeId)0, false);
	Node modified = n(PARAGRAPH);
	modified.set_label("modified");
	second.push((NodeId)1, modified);
	tree.update_and_process_changes(&second, &handler);

	TreeState* state = tree.get_state();
	NodeRef subtree_root = state.node_by_id(subtree_node_id(0))!!;
	assert(subtree_root.role() == DOCUMENT);
	assert(subtree_root.parent_id()!! == nid(1));
	assert(state.node_by_id(nid(1))!!.child_ids()[0] == subtree_node_id(0));
	assert(state.node_by_id(subtree_node_id(1))!!.label()!! == "modified");
	assert(handler.removed.is_empty());
	assert(handler.added.is_empty());
	assert(has_id(&handler.updated, subtree_node_id(1)));
	assert(!has_id(&handler.updated, subtree_node_id(0)));
}

fn void host_focus_change_keeps_focus_in_subtree() @test
{
	Tree tree = graft_tree(true);
	TreeUpdate subtree_update = tree_update(SUBTREE_ID, (NodeId)101, true, (NodeId)100);
	subtree_update.push((NodeId)100, with_children(DOCUMENT, { (NodeId)101 }));
	subtree_update.push((NodeId)101, n(BUTTON));
	tree.update_and_process_changes(&subtree_update, null);
	TreeUpdate root_update = tree_update(tree_id::ROOT, (NodeId)1);
	root_update.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	root_update.push((NodeId)1, graft(SUBTREE_ID));
	tree.update_and_process_changes(&root_update, null);
	assert(tree.get_state().focus_id_in_tree() == subtree_node_id(101));
	tree.update_host_focus_state_and_process_changes(false, null);
	assert(tree.get_state().focus_id_in_tree() == subtree_node_id(101));
	assert(!tree.get_state().host_focused());
}

// ---------------------------------------------------------------------------------------------------------------------
// iterators.rs / filters.rs: grafts

fn void graft_node_without_subtree_has_no_filtered_children() @test
{
	Tree tree = graft_tree();
	NodeRef graft_node = tree.get_state().node_by_id(full_node_id::new((NodeId)1, (TreeIndex)0))!!;
	assert(!@ok(graft_node.filtered_children_iter(&accesskit_consumer::common_filter).next()));
	assert(graft_node.filtered_children(&accesskit_consumer::common_filter).len == 0);
	ChildIds child_ids = graft_node.child_ids_iter();
	assert(child_ids.len() == 0 && !@ok(child_ids.next()));
}

fn void filtered_children_crosses_subtree_boundary() @test
{
	Tree tree = graft_tree();
	push_document_subtree(&tree, BUTTON);
	NodeRef root = tree.state().root();
	FilteredChildren it = root.filtered_children_iter(&accesskit_consumer::common_filter);
	NodeRef document = it.next()!!;
	assert(!@ok(it.next()));
	assert(document.id() == full_node_id::new((NodeId)0, (TreeIndex)1));
	FilteredChildren doc_it = document.filtered_children_iter(&accesskit_consumer::common_filter);
	assert(doc_it.next()!!.id() == full_node_id::new((NodeId)1, (TreeIndex)1));
	assert(!@ok(doc_it.next()));
	// The collecting method agrees with the iterator.
	assert(root.filtered_children(&accesskit_consumer::common_filter).len == 1);
	ChildIds graft_children = root.child(0).child_ids_iter();
	assert(graft_children.len() == 1 && graft_children.next_back()!! == document.id());
}

fn void graft_node() @test
{
	Tree tree = graft_tree();
	assert_filter_result(EXCLUDE_NODE, &tree, 1);
}
