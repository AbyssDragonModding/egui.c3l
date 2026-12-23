<*
 The hand-written unit tests of accesskit/src/lib.rs (`mod tests`, `mod custom_actions`) under their Rust names.
 The macro-generated per-property tests are in tests/accesskit_node_properties_test.c3.
*>
module accesskit_test @test;
import accesskit, std::io, std::collections::list;

// ---------------------------------------------------------------------------------------------------------------------
// mod custom_actions

fn void custom_actions__getter_should_return_default_value()
{
	Node node = node::new(UNKNOWN);
	assert(node.custom_actions().len == 0);
}

fn void custom_actions__setter_should_update_the_property()
{
	Node node = node::new(UNKNOWN);
	defer node.free();
	CustomAction[] value = { { 0, "first test action" }, { 1, "second test action" } };
	node.set_custom_actions(value);
	assert(node.custom_actions().len == 2);
	assert(node.custom_actions()[0] == value[0] && node.custom_actions()[1] == value[1]);
}

fn void custom_actions__pusher_should_update_the_property()
{
	Node node = node::new(UNKNOWN);
	defer node.free();
	CustomAction first_action = { 0, "first test action" };
	CustomAction second_action = { 1, "second test action" };
	node.push_custom_action(first_action);
	assert(node.custom_actions().len == 1 && node.custom_actions()[0] == first_action);
	node.push_custom_action(second_action);
	assert(node.custom_actions().len == 2 && node.custom_actions()[0] == first_action && node.custom_actions()[1] == second_action);
}

fn void custom_actions__pusher_should_start_a_new_list_after_the_clearer()
{
	Node node = node::new(UNKNOWN);
	defer node.free();
	node.set_custom_actions({ { 0, "first test action" } });
	node.clear_custom_actions();
	CustomAction second_action = { 1, "second test action" };
	node.push_custom_action(second_action);
	assert(node.custom_actions().len == 1 && node.custom_actions()[0] == second_action);
}

fn void custom_actions__clearer_should_reset_the_property()
{
	Node node = node::new(UNKNOWN);
	defer node.free();
	node.set_custom_actions({ { 0, "test action" } });
	node.clear_custom_actions();
	assert(node.custom_actions().len == 0);
}

// ---------------------------------------------------------------------------------------------------------------------
// mod tests

fn void nodes_should_be_equal_regardless_of_the_order_properties_were_set()
{
	Node node = node::new(BUTTON);
	defer node.free();
	node.set_label("a label");
	node.set_children({ (NodeId)1 });
	node.set_description("a description");

	Node reordered = node::new(BUTTON);
	defer reordered.free();
	reordered.set_description("a description");
	reordered.set_children({ (NodeId)1 });
	reordered.set_label("a label");

	assert(node.eq(&reordered));
}

fn void cleared_property_should_be_equal_to_one_that_was_never_set()
{
	Node node = node::new(BUTTON);
	defer node.free();
	node.set_label("a label");
	node.clear_label();
	Node fresh = node::new(BUTTON);
	assert(node.eq(&fresh));
}

fn void clone_from_should_be_equivalent_to_clone()
{
	Node source = node::new(BUTTON);
	defer source.free();
	source.add_action(CLICK);
	source.add_child_action(FOCUS);
	source.set_hidden();
	source.set_label("source");
	source.set_children({ (NodeId)1 });

	Node dest = node::new(CHECK_BOX);
	defer dest.free();
	dest.add_action(FOCUS);
	dest.set_multiselectable();
	dest.set_description("dest");
	dest.set_children({ (NodeId)7, (NodeId)8 });
	dest.clone_from(&source);

	Node cloned = source.clone();
	defer cloned.free();
	assert(dest.eq(&cloned));
}

fn void clone_from_should_reuse_the_destination_string_buffer()
{
	Node source = node::new(BUTTON);
	defer source.free();
	source.set_label("new label");
	Node dest = node::new(BUTTON);
	defer dest.free();
	dest.set_label("old label with room to spare");
	char* buffer = dest.label()!!.ptr;

	dest.clone_from(&source);

	assert(dest.label()!! == "new label");
	assert(dest.label()!!.ptr == buffer);
}

fn void clone_from_should_reuse_the_destination_slice_buffer()
{
	Node source = node::new(TEXT_RUN);
	defer source.free();
	source.set_character_lengths({ 1, 2, 3 });
	Node dest = node::new(TEXT_RUN);
	defer dest.free();
	char[16] nines;
	nines[..] = 9;
	dest.set_character_lengths(&nines);
	char* buffer = dest.character_lengths().ptr;

	dest.clone_from(&source);

	assert(dest.character_lengths() == (char[]){ 1, 2, 3 });
	assert(dest.character_lengths().ptr == buffer);
}

fn void u64_should_be_convertible_to_node_id()
{
	assert((NodeId)0ul == (NodeId)0);
	assert((NodeId)1ul == (NodeId)1);
}

fn void node_id_should_be_convertible_to_u64()
{
	assert((ulong)(NodeId)0 == 0ul);
	assert((ulong)(NodeId)1 == 1ul);
}

fn void node_id_should_have_debug_repr()
{
	assert(string::tformat("%s", (NodeId)0) == "#0");
	assert(string::tformat("%s", (NodeId)1) == "#1");
}

fn void action_n_should_return_the_corresponding_variant()
{
	assert(accesskit::action_n(0)!! == CLICK);
	assert(accesskit::action_n(1)!! == FOCUS);
	assert(accesskit::action_n(2)!! == BLUR);
	assert(accesskit::action_n(3)!! == COLLAPSE);
	assert(accesskit::action_n(4)!! == EXPAND);
	assert(accesskit::action_n(5)!! == CUSTOM_ACTION);
	assert(accesskit::action_n(6)!! == DECREMENT);
	assert(accesskit::action_n(7)!! == INCREMENT);
	assert(accesskit::action_n(8)!! == HIDE_TOOLTIP);
	assert(accesskit::action_n(9)!! == SHOW_TOOLTIP);
	assert(accesskit::action_n(10)!! == REPLACE_SELECTED_TEXT);
	assert(accesskit::action_n(11)!! == SCROLL_DOWN);
	assert(accesskit::action_n(12)!! == SCROLL_LEFT);
	assert(accesskit::action_n(13)!! == SCROLL_RIGHT);
	assert(accesskit::action_n(14)!! == SCROLL_UP);
	assert(accesskit::action_n(15)!! == SCROLL_INTO_VIEW);
	assert(accesskit::action_n(16)!! == SCROLL_TO_POINT);
	assert(accesskit::action_n(17)!! == SET_SCROLL_OFFSET);
	assert(accesskit::action_n(18)!! == SET_TEXT_SELECTION);
	assert(accesskit::action_n(19)!! == SET_SEQUENTIAL_FOCUS_NAVIGATION_STARTING_POINT);
	assert(accesskit::action_n(20)!! == SET_VALUE);
	assert(accesskit::action_n(21)!! == SHOW_CONTEXT_MENU);
	assert(@catch(accesskit::action_n(22)));
}

fn void empty_action_mask_should_be_converted_to_empty_vec()
{
	Node node = node::new(UNKNOWN);
	assert(accesskit::action_mask_to_action_vec(node.action_mask()).len == 0);
}

fn void action_mask_should_be_convertible_to_vec()
{
	Node node = node::new(UNKNOWN);
	node.add_action(CLICK);
	assert(accesskit::action_mask_to_action_vec(node.action_mask()) == (Action[]){ CLICK });

	node = node::new(UNKNOWN);
	node.add_action(SHOW_CONTEXT_MENU);
	assert(accesskit::action_mask_to_action_vec(node.action_mask()) == (Action[]){ SHOW_CONTEXT_MENU });

	node = node::new(UNKNOWN);
	node.add_action(CLICK);
	node.add_action(SHOW_CONTEXT_MENU);
	assert(accesskit::action_mask_to_action_vec(node.action_mask()) == (Action[]){ CLICK, SHOW_CONTEXT_MENU });

	node = node::new(UNKNOWN);
	node.add_action(FOCUS);
	node.add_action(BLUR);
	node.add_action(COLLAPSE);
	assert(accesskit::action_mask_to_action_vec(node.action_mask()) == (Action[]){ FOCUS, BLUR, COLLAPSE });
}

fn void new_node_should_have_user_provided_role()
{
	Node node = node::new(BUTTON);
	assert(node.role() == BUTTON);
}

fn void node_role_setter_should_update_the_role()
{
	Node node = node::new(BUTTON);
	node.set_role(CHECK_BOX);
	assert(node.role() == CHECK_BOX);
}

fn void new_node_should_not_support_anyaction()
{
	Node node = node::new(UNKNOWN);
	foreach (action : Action::values)
	{
		assert(!node.supports_action(action));
		assert(!node.child_supports_action(action));
	}
}

fn void node_add_action_should_add_the_action()
{
	Node node = node::new(UNKNOWN);
	node.add_action(FOCUS);
	assert(node.supports_action(FOCUS));
	node.add_action(BLUR);
	assert(node.supports_action(BLUR));
}

fn void node_add_child_action_should_add_the_action()
{
	Node node = node::new(UNKNOWN);
	node.add_child_action(FOCUS);
	assert(node.child_supports_action(FOCUS));
	node.add_child_action(BLUR);
	assert(node.child_supports_action(BLUR));
}

fn void node_add_action_should_do_nothing_if_the_action_is_already_supported()
{
	Node node = node::new(UNKNOWN);
	node.add_action(FOCUS);
	node.add_action(FOCUS);
	assert(node.supports_action(FOCUS));
}

fn void node_add_child_action_should_do_nothing_if_the_action_is_already_supported()
{
	Node node = node::new(UNKNOWN);
	node.add_child_action(FOCUS);
	node.add_child_action(FOCUS);
	assert(node.child_supports_action(FOCUS));
}

fn void node_remove_action_should_remove_the_action()
{
	Node node = node::new(UNKNOWN);
	node.add_action(BLUR);
	node.remove_action(BLUR);
	assert(!node.supports_action(BLUR));
}

fn void node_remove_child_action_should_remove_the_action()
{
	Node node = node::new(UNKNOWN);
	node.add_child_action(BLUR);
	node.remove_child_action(BLUR);
	assert(!node.child_supports_action(BLUR));
}

fn void node_clear_actions_should_remove_all_actions()
{
	Node node = node::new(UNKNOWN);
	node.add_action(FOCUS);
	node.add_action(BLUR);
	node.clear_actions();
	assert(!node.supports_action(FOCUS));
	assert(!node.supports_action(BLUR));
}

fn void node_clear_child_actions_should_remove_all_actions()
{
	Node node = node::new(UNKNOWN);
	node.add_child_action(FOCUS);
	node.add_child_action(BLUR);
	node.clear_child_actions();
	assert(!node.child_supports_action(FOCUS));
	assert(!node.child_supports_action(BLUR));
}

fn void node_should_have_debug_repr()
{
	Node node = node::new(UNKNOWN);
	defer node.free();
	node.add_action(CLICK);
	node.add_action(FOCUS);
	node.add_child_action(SCROLL_INTO_VIEW);
	node.set_hidden();
	node.set_multiselectable();
	node.set_children({ (NodeId)0, (NodeId)1 });
	node.set_active_descendant((NodeId)2);
	node.push_custom_action({ 0, "test action" });

	String repr = string::tformat("%s", node);
	assert(repr == `Node { role: Unknown, actions: [Click, Focus], child_actions: [ScrollIntoView], is_hidden: true, is_multiselectable: true, children: [#0, #1], active_descendant: #2, custom_actions: [CustomAction { id: 0, description: "test action" }] }`,
		"got %s", repr);
}

fn void new_tree_should_have_root_id()
{
	TreeInfo tree = tree_info::new((NodeId)1);
	assert(tree.root == (NodeId)1);
	assert(!tree.has_toolkit_name);
	assert(!tree.has_toolkit_version);
}

// ---------------------------------------------------------------------------------------------------------------------
// C3 additions: geometry and tree updates

fn void affine_transforms_rects_and_inverts()
{
	Affine scale = affine::scale(2.0);
	Rect r = scale.transform_rect_bbox(rect::new(1, 2, 3, 4));
	assert(r == rect::new(2, 4, 6, 8));
	Affine t = affine::translate(vec2::new(10, 20)) * scale;
	Point p = t.mul_point(point::new(1, 1));
	assert(p.x == 12 && p.y == 22);
	Point back = t.inverse().mul_point(p);
	assert(back.x == 1 && back.y == 1);
	assert(string::tformat("%s", affine::IDENTITY) == "Affine([1.0, 0.0, 0.0, 1.0, 0.0, 0.0])");
	assert(string::tformat("%s", rect::new(0, 0.5, 1, 2)) == "Rect { x0: 0.0, y0: 0.5, x1: 1.0, y1: 2.0 }");
}

fn void tree_update_clones_and_frees_its_nodes()
{
	TreeUpdate update;
	update.init();
	defer update.free();
	Node root = node::new(WINDOW);
	root.push_child((NodeId)2);
	update.push((NodeId)1, root);
	Node button = node::new(BUTTON);
	button.set_label("OK");
	update.push((NodeId)2, button);
	update.has_tree = true;
	update.tree = tree_info::new((NodeId)1);
	update.focus = (NodeId)2;

	TreeUpdate copy = update.clone();
	defer copy.free();
	assert(copy.eq(&update));
	assert(copy.node((NodeId)2).label()!! == "OK");
	assert(copy.node((NodeId)2).label()!!.ptr != update.node((NodeId)2).label()!!.ptr);
	assert(string::tformat("%s", tree_id::ROOT) == "TreeId(00000000-0000-0000-0000-000000000000)");
}

// ---------------------------------------------------------------------------------------------------------------------
// MessagePack (Rust: `rmp_serde::to_vec` / `from_slice` of a `TreeUpdate`, the wire form of egui_inspection)

fn void tree_update_msgpack_matches_rmp_serde()
{
	TreeUpdate update;
	update.init();
	defer update.free();
	Node root = node::new(WINDOW);
	root.push_child((NodeId)2);
	update.push((NodeId)1, root);
	update.has_tree = true;
	update.tree = tree_info::new((NodeId)1);
	update.focus = (NodeId)1;

	List{char} bytes;
	bytes.init(tmem);
	update.to_msgpack(&bytes);
	char[] expected = {
		0x94, // TreeUpdate: [nodes, tree, tree_id, focus]
		0x91, 0x92, 0x01, // nodes: [(1, Node)]
		0x95, 0xa6, 'w', 'i', 'n', 'd', 'o', 'w', 0x00, 0x00, 0x00, // Node: [role, actions, child_actions, flags, ..]
		0x81, 0xa8, 'c', 'h', 'i', 'l', 'd', 'r', 'e', 'n', 0x91, 0x02, // properties: { children: [2] }
		0x93, 0x01, 0xc0, 0xc0, // tree: Some(TreeInfo { root: 1, toolkit_name: None, toolkit_version: None })
		0xc4, 0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // tree_id: ROOT (nil UUID bytes)
		0x01, // focus
	};
	assert(bytes.array_view() == expected, "%s", bytes.array_view());
}

fn void tree_update_msgpack_round_trips_every_property_kind()
{
	TreeUpdate update;
	update.init();
	defer update.free();
	Node root = node::new(WINDOW);
	root.push_child((NodeId)2);
	root.set_transform(affine::scale(2.0));
	root.add_action(FOCUS);
	update.push((NodeId)1, root);
	Node text = node::new(TEXT_INPUT);
	text.set_label("Name");
	text.set_value("Grüße");
	text.set_bounds(rect::new(1, 2, 3.5, 4));
	text.set_numeric_value(0.25);
	text.set_font_size(12.5f);
	text.set_level(3);
	text.set_expanded(true);
	text.set_orientation(VERTICAL);
	text.set_text_direction(LEFT_TO_RIGHT);
	text.set_character_lengths({ 1, 2, 1 });
	text.set_character_positions({ 0.0f, 5.5f, 9.0f });
	text.set_word_starts({ 0 });
	text.set_text_selection({ { (NodeId)2, 1 }, { (NodeId)2, 3 } });
	text.set_foreground_color({ 1, 2, 3, 255 });
	text.set_underline({ DOTTED, { 9, 8, 7, 6 } });
	text.set_custom_actions({ { -3, "Reorder" } });
	text.set_read_only();
	text.add_action(SET_VALUE);
	update.push((NodeId)2, text);
	update.has_tree = true;
	update.tree = tree_info::new((NodeId)1);
	update.tree.has_toolkit_name = true;
	update.tree.toolkit_name = "egui".copy(mem);
	update.tree_id = tree_id::from_bytes({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 });
	update.focus = (NodeId)2;

	List{char} bytes;
	bytes.init(tmem);
	update.to_msgpack(&bytes);
	TreeUpdate back = accesskit::tree_update_from_msgpack(bytes.array_view())!!;
	defer back.free();
	assert(back.eq(&update), "%s", back);
	assert(back.node((NodeId)2).value()!! == "Grüße");

	assert(!@ok(accesskit::tree_update_from_msgpack(bytes.array_view()[:bytes.len() - 1])), "truncated data is rejected");
}

fn void action_request_msgpack_round_trips()
{
	ActionRequest[] requests = {
		{ .action = CLICK, .target_node = (NodeId)7 },
		{ .action = SET_VALUE, .target_node = (NodeId)300, .has_data = true, .data = { .kind = VALUE, .value = "hello" } },
		{ .action = SET_VALUE, .target_node = (NodeId)1, .has_data = true, .data = { .kind = NUMERIC_VALUE, .numeric_value = 0.5 } },
		{ .action = SCROLL_INTO_VIEW, .target_node = (NodeId)1, .has_data = true, .data = { .kind = SCROLL_HINT, .scroll_hint = BOTTOM_EDGE } },
		{ .action = SCROLL_TO_POINT, .target_node = (NodeId)1, .has_data = true, .data = { .kind = SCROLL_TO_POINT, .scroll_to_point = point::new(1, -2) } },
		{ .action = SET_TEXT_SELECTION, .target_node = (NodeId)1, .has_data = true,
		  .data = { .kind = SET_TEXT_SELECTION, .set_text_selection = { { (NodeId)3, 0 }, { (NodeId)4, 2 } } } },
		{ .action = CUSTOM_ACTION, .target_node = (NodeId)1, .has_data = true, .data = { .kind = CUSTOM_ACTION, .custom_action = -1 } },
	};
	foreach (&request : requests)
	{
		List{char} bytes;
		bytes.init(tmem);
		request.to_msgpack(&bytes);
		usz used;
		ActionRequest back = accesskit::action_request_from_msgpack(bytes.array_view(), &used, mem)!!;
		defer back.free();
		assert(used == (usz)bytes.len());
		assert(back.eq(request), "%s", back);
	}
	// Rust: `rmp_serde::to_vec(&ActionRequest { action: Click, target_tree: ROOT, target_node: NodeId(7), data: None })`.
	List{char} bytes;
	bytes.init(tmem);
	requests[0].to_msgpack(&bytes);
	char[] expected = { 0x94, 0xa5, 'c', 'l', 'i', 'c', 'k', 0xc4, 0x10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x07, 0xc0 };
	assert(bytes.array_view() == expected);
}
