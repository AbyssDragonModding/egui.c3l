<*
 Tests of accesskit_macos.

 `accesskit_macos_test` checks the platform-independent logic (node_logic.c3, event_logic.c3, text_logic.c3): the
 role / subrole mapping, what NodeWrapper exposes, the allowed selectors and the action requests of PlatformNode's
 methods, the events of tree updates (`EventGenerator`), and the NSRange <-> text range conversion with the text
 methods built on it. accesskit_macos has no Rust unit tests for these (its node.rs / event.rs logic is only covered
 through VoiceOver), so the names describe the behavior checked. They run on every OS with
 `-D ACCESSKIT_MACOS_LOGIC`.

 `accesskit_macos_subclass_test` (macOS only) is the port of accesskit_macos's integration tests
 (tests/integration/subclassing_adapter.rs, under their Rust names); it needs AppKit and has never been run.
*>
module accesskit_macos_test @feat(MACOS | ACCESSKIT_MACOS_LOGIC);
import accesskit, accesskit_consumer, accesskit_macos, std::collections::list;

alias NSRange = accesskit_macos::NSRange;

fn Node n(Role role) => node::new(role, tmem);

fn TreeUpdate new_update(NodeId focus, bool has_tree = true)
{
	TreeUpdate u;
	u.init(tmem);
	u.has_tree = has_tree;
	u.tree = tree_info::new((NodeId)0);
	u.focus = focus;
	return u;
}

macro FullNodeId nid(id) => full_node_id::new((NodeId)id, (TreeIndex)0);

macro NodeRef node_ref(Tree* tree, id) => tree.get_state().node_by_id(nid(id))!!;

<* A tree of a window (0) holding `child` as node 1. *>
fn Tree single_node_tree(Node child, bool focused = false)
{
	TreeUpdate u = new_update(focused ? (NodeId)1 : (NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	u.push((NodeId)0, root);
	u.push((NodeId)1, child);
	return tree::new(&u, true, tmem);
}

<* Records the action requests (Rust: the test action handlers). *>
struct CapturingHandler (ActionHandler)
{
	List{ActionRequest} requests;
}

fn void CapturingHandler.do_action(&self, ActionRequest* request) @dynamic
{
	if (!self.requests.allocator) self.requests.init(tmem);
	self.requests.push(request.copy(tmem));
}

fn bool is_request(ActionRequest* r, Action action, NodeId target) => r.action == action && r.target_node == target && r.target_tree == tree_id::ROOT;

// ---------------------------------------------------------------------------------------------------------------------
// Roles

fn void ns_role_maps_common_roles() @test
{
	Role[*] roles = { BUTTON, CHECK_BOX, LABEL, TEXT_INPUT, PASSWORD_INPUT, MULTILINE_TEXT_INPUT, SLIDER, LINK, WINDOW,
		TAB, TAB_LIST, TREE, TREE_ITEM, COMBO_BOX, EDITABLE_COMBO_BOX, PROGRESS_INDICATOR, METER, DIALOG,
		HEADING, DATE_INPUT, TIME_INPUT, GENERIC_CONTAINER, TEXT_RUN, LIST_MARKER, ROOT_WEB_AREA, DOC_SUBTITLE, TERMINAL };
	String[*] expected = { "AXButton", "AXCheckBox", "AXStaticText", "AXTextField", "AXTextField", "AXTextArea", "AXSlider",
		"AXLink", "AXGroup", "AXRadioButton", "AXTabGroup", "AXOutline", "AXRow", "AXPopUpButton", "AXComboBox",
		"AXProgressIndicator", "AXLevelIndicator", "AXWindow", "Heading", "AXDateField", "AXTimeField", "AXUnknown",
		"AXUnknown", "AXListMarker", "AXWebArea", "AXHeading", "AXTextArea" };
	foreach (i, role : roles)
	{
		Tree tree = single_node_tree(n(role));
		NodeRef node = node_ref(&tree, 1);
		assert(accesskit_macos::ns_role(&node) == expected[i], "%s: %s", role, accesskit_macos::ns_role(&node));
	}
}

fn void every_role_has_an_ns_role() @test
{
	foreach (role : Role::values)
	{
		Tree tree = single_node_tree(n(role));
		NodeRef node = node_ref(&tree, 1);
		String ns = accesskit_macos::ns_role(&node);
		assert(ns.len > 0, "%s has no NSAccessibilityRole", role);
	}
}

fn void toggle_button_is_a_check_box_with_toggle_subrole() @test
{
	Node button = n(BUTTON);
	button.set_toggled(TRUE);
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	assert(accesskit_macos::ns_role(&node) == "AXCheckBox");
	assert(accesskit_macos::ns_sub_role(&node)!! == "AXToggle");

	Tree plain = single_node_tree(n(BUTTON));
	NodeRef plain_node = node_ref(&plain, 1);
	assert(accesskit_macos::ns_role(&plain_node) == "AXButton");
	assert(!@ok(accesskit_macos::ns_sub_role(&plain_node)));
}

fn void ns_sub_role_mapping() @test
{
	Role[*] roles = { DIALOG, ALERT_DIALOG, PASSWORD_INPUT, SEARCH_INPUT, SWITCH, TAB, TREE_ITEM, GROUP, MAIN, TOOLTIP };
	String[*] expected = { "AXDialog", "AXDialog", "AXSecureTextField", "AXSearchField", "AXSwitch", "AXTabButton",
		"AXOutlineRow", "AXApplicationGroup", "AXLandmarkMain", "AXUserInterfaceTooltip" };
	foreach (i, role : roles)
	{
		Tree tree = single_node_tree(n(role));
		NodeRef node = node_ref(&tree, 1);
		assert(accesskit_macos::ns_sub_role(&node)!! == expected[i], "%s", role);
	}
	Tree tree = single_node_tree(n(TEXT_INPUT));
	NodeRef node = node_ref(&tree, 1);
	assert(!@ok(accesskit_macos::ns_sub_role(&node)));
}

fn void label_is_exposed_in_value_roles() @test
{
	assert(accesskit_macos::label_is_exposed_in_value(LABEL));
	assert(accesskit_macos::label_is_exposed_in_value(LIST_BOX_OPTION));
	assert(accesskit_macos::label_is_exposed_in_value(LIST_MARKER));
	assert(accesskit_macos::label_is_exposed_in_value(MENU_LIST_OPTION));
	assert(accesskit_macos::label_is_exposed_in_value(TITLE_BAR));
	assert(!accesskit_macos::label_is_exposed_in_value(BUTTON));
}

fn void window_cannot_be_focused() @test
{
	Tree tree = single_node_tree(n(BUTTON));
	NodeRef root = tree.get_state().root_node();
	NodeRef button = node_ref(&tree, 1);
	assert(!accesskit_macos::can_be_focused(&root));
	assert(accesskit_macos::can_be_focused(&button));
	Node hidden = n(BUTTON);
	hidden.set_hidden();
	Tree hidden_tree = single_node_tree(hidden);
	NodeRef hidden_node = node_ref(&hidden_tree, 1);
	assert(!accesskit_macos::can_be_focused(&hidden_node));
}

fn void orientation_and_url() @test
{
	Node bar = n(SCROLL_BAR);
	bar.set_orientation(VERTICAL);
	Tree tree = single_node_tree(bar);
	NodeRef node = node_ref(&tree, 1);
	assert(accesskit_macos::ns_orientation(&node) == accesskit_macos::NS_ORIENTATION_VERTICAL);
	Tree plain = single_node_tree(n(SCROLL_BAR));
	NodeRef plain_node = node_ref(&plain, 1);
	assert(accesskit_macos::ns_orientation(&plain_node) == accesskit_macos::NS_ORIENTATION_UNKNOWN);

	Node link = n(LINK);
	link.set_url("https://example.com");
	Tree link_tree = single_node_tree(link);
	NodeRef link_node = node_ref(&link_tree, 1);
	assert(accesskit_macos::url(&link_node)!! == "https://example.com");
	Node button = n(BUTTON);
	button.set_url("https://example.com");
	Tree button_tree = single_node_tree(button);
	NodeRef button_node = node_ref(&button_tree, 1);
	assert(!@ok(accesskit_macos::url(&button_node)));
}

fn void attribute_value_answers_braille_and_dom_id() @test
{
	Node button = n(BUTTON);
	button.set_html_id("submit");
	button.set_braille_label("sbmt");
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	assert(accesskit_macos::attribute_value(&node, "AXDOMIdentifier")!! == "submit");
	assert(accesskit_macos::attribute_value(&node, "AXBrailleLabel")!! == "sbmt");
	assert(!@ok(accesskit_macos::attribute_value(&node, "AXBrailleRoleDescription")));
	assert(accesskit_macos::is_selector_allowed(&node, "accessibilityAttributeValue:"));
}

// ---------------------------------------------------------------------------------------------------------------------
// NodeWrapper

fn void root_window_has_no_title() @test
{
	TreeUpdate u = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_label("My app");
	u.push((NodeId)0, root);
	Tree tree = tree::new(&u, true, tmem);
	NodeRef node = tree.get_state().root_node();
	NodeWrapper wrapper = { &node };
	assert(!@ok(wrapper.title()));
}

fn void label_role_exposes_its_text_as_value() @test
{
	Node label = n(LABEL);
	label.set_value("Hello");
	Tree tree = single_node_tree(label);
	NodeRef node = node_ref(&tree, 1);
	NodeWrapper wrapper = { &node };
	assert(!@ok(wrapper.title()));
	assert(wrapper.label()!! == "Hello");
	Value value = wrapper.value()!!;
	assert(value.kind == STRING && value.string == "Hello");
}

fn void button_label_is_the_title() @test
{
	Node button = n(BUTTON);
	button.set_label("OK");
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	NodeWrapper wrapper = { &node };
	assert(wrapper.title()!! == "OK");
	assert(!@ok(wrapper.value()));
}

fn void values_of_toggles_tabs_numbers_and_strings() @test
{
	Node check = n(CHECK_BOX);
	check.set_toggled(MIXED);
	Tree check_tree = single_node_tree(check);
	NodeRef check_node = node_ref(&check_tree, 1);
	NodeWrapper w1 = { &check_node };
	Value v1 = w1.value()!!;
	assert(v1.kind == BOOL && v1.bool_value, "mixed is checked");

	Node tab = n(TAB);
	tab.set_selected(true);
	Tree tab_tree = single_node_tree(tab);
	NodeRef tab_node = node_ref(&tab_tree, 1);
	NodeWrapper w2 = { &tab_node };
	Value v2 = w2.value()!!;
	assert(v2.kind == BOOL && v2.bool_value);
	Tree tab_tree2 = single_node_tree(n(TAB));
	NodeRef tab_node2 = node_ref(&tab_tree2, 1);
	NodeWrapper w2b = { &tab_node2 };
	Value v2b = w2b.value()!!;
	assert(v2b.kind == BOOL && !v2b.bool_value);

	Node slider = n(SLIDER);
	slider.set_numeric_value(0.5);
	Tree slider_tree = single_node_tree(slider);
	NodeRef slider_node = node_ref(&slider_tree, 1);
	NodeWrapper w3 = { &slider_node };
	Value v3 = w3.value()!!;
	assert(v3.kind == NUMBER && v3.number == 0.5);

	Node combo = n(COMBO_BOX);
	combo.set_value("Red");
	Tree combo_tree = single_node_tree(combo);
	NodeRef combo_node = node_ref(&combo_tree, 1);
	NodeWrapper w4 = { &combo_node };
	Value v4 = w4.value()!!;
	assert(v4.kind == STRING && v4.string == "Red");
	assert(v4 == (Value){ .kind = STRING, .string = "Red" });
	assert(v4 != v3);
}

fn void tabs_are_not_items_and_tab_lists_not_selectable_containers() @test
{
	Tree tab_tree = single_node_tree(n(TAB));
	NodeRef tab = node_ref(&tab_tree, 1);
	NodeWrapper tab_wrapper = { &tab };
	assert(tab.is_item_like() && !tab_wrapper.is_item_like());

	Tree list_tree = single_node_tree(n(TAB_LIST));
	NodeRef list = node_ref(&list_tree, 1);
	NodeWrapper list_wrapper = { &list };
	assert(list.is_container_with_selectable_children() && !list_wrapper.is_container_with_selectable_children());
}

// ---------------------------------------------------------------------------------------------------------------------
// isAccessibilitySelectorAllowed:

fn void selectors_follow_the_node_capabilities() @test
{
	Node button = n(BUTTON);
	button.add_action(CLICK);
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	assert(accesskit_macos::is_selector_allowed(&node, "accessibilityPerformPress"));
	assert(!accesskit_macos::is_selector_allowed(&node, "accessibilityPerformIncrement"));
	assert(!accesskit_macos::is_selector_allowed(&node, "accessibilityStringForRange:"));
	assert(!accesskit_macos::is_selector_allowed(&node, "accessibilityTabs"));
	assert(!accesskit_macos::is_selector_allowed(&node, "isAccessibilitySelected"));
	assert(!accesskit_macos::is_selector_allowed(&node, "setAccessibilityValue:"));
	assert(accesskit_macos::is_selector_allowed(&node, "accessibilityRole"));
	assert(accesskit_macos::is_selector_allowed(&node, "accessibilityFrame"));
	assert(!accesskit_macos::is_selector_allowed(&node, "accessibilityNoSuchThing"));

	Tree plain = single_node_tree(n(BUTTON));
	NodeRef plain_node = node_ref(&plain, 1);
	assert(!accesskit_macos::is_selector_allowed(&plain_node, "accessibilityPerformPress"));

	Node slider = n(SLIDER);
	slider.add_action(SET_VALUE);
	slider.add_action(INCREMENT);
	Tree slider_tree = single_node_tree(slider);
	NodeRef slider_node = node_ref(&slider_tree, 1);
	assert(accesskit_macos::is_selector_allowed(&slider_node, "setAccessibilityValue:"));
	assert(accesskit_macos::is_selector_allowed(&slider_node, "accessibilityPerformIncrement"));
	assert(!accesskit_macos::is_selector_allowed(&slider_node, "accessibilityPerformDecrement"));

	Tree tabs_tree = single_node_tree(n(TAB_LIST));
	NodeRef tabs_node = node_ref(&tabs_tree, 1);
	assert(accesskit_macos::is_selector_allowed(&tabs_node, "accessibilityTabs"));

	Tree dialog_tree = single_node_tree(n(DIALOG));
	NodeRef dialog = node_ref(&dialog_tree, 1);
	assert(accesskit_macos::is_selector_allowed(&dialog, "isAccessibilityModal"));
}

fn void text_selectors_need_text_runs() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(accesskit_macos::is_selector_allowed(&input, "accessibilityStringForRange:"));
	assert(accesskit_macos::is_selector_allowed(&input, "setAccessibilitySelectedTextRange:"));
	assert(accesskit_macos::is_selector_allowed(&input, "setAccessibilityValue:"), "editable text accepts a value");

	Tree empty = single_node_tree(n(TEXT_INPUT));
	NodeRef empty_input = node_ref(&empty, 1);
	assert(!accesskit_macos::is_selector_allowed(&empty_input, "accessibilityStringForRange:"));
}

// ---------------------------------------------------------------------------------------------------------------------
// Actions

fn void press_increment_and_decrement_send_their_actions() @test
{
	Node slider = n(SLIDER);
	slider.add_action(CLICK);
	slider.add_action(INCREMENT);
	Tree tree = single_node_tree(slider);
	NodeRef node = node_ref(&tree, 1);
	CapturingHandler handler;
	assert(accesskit_macos::perform_press(&node, &handler));
	assert(accesskit_macos::perform_increment(&node, &handler));
	assert(!accesskit_macos::perform_decrement(&node, &handler));
	assert(handler.requests.len() == 2);
	assert(is_request(&handler.requests[0], CLICK, (NodeId)1));
	assert(is_request(&handler.requests[1], INCREMENT, (NodeId)1));
	assert(!handler.requests[0].has_data);
}

fn void press_on_a_node_without_click_does_nothing() @test
{
	Tree tree = single_node_tree(n(BUTTON));
	NodeRef node = node_ref(&tree, 1);
	CapturingHandler handler;
	assert(!accesskit_macos::perform_press(&node, &handler));
	assert(handler.requests.len() == 0);
}

fn void set_focused_focuses_the_node_or_the_root() @test
{
	Node button = n(BUTTON);
	button.add_action(FOCUS);
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	CapturingHandler handler;
	accesskit_macos::set_focused(&node, true, &handler);
	// The root has the focus in the tree, so it is focusable.
	accesskit_macos::set_focused(&node, false, &handler);
	assert(handler.requests.len() == 2);
	assert(is_request(&handler.requests[0], FOCUS, (NodeId)1));
	assert(is_request(&handler.requests[1], FOCUS, (NodeId)0));

	Tree plain = single_node_tree(n(BUTTON), true);
	NodeRef plain_node = node_ref(&plain, 1);
	CapturingHandler handler2;
	// Unfocusing: the root has neither FOCUS nor the focus.
	accesskit_macos::set_focused(&plain_node, false, &handler2);
	assert(handler2.requests.len() == 0);
}

<* A list box (1) with options 2 (unselected) and 3 (selected), both clickable. *>
fn Tree list_tree(bool second_selected = false)
{
	TreeUpdate u = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	u.push((NodeId)0, root);
	Node list = n(LIST_BOX);
	list.set_children({ (NodeId)2, (NodeId)3 });
	u.push((NodeId)1, list);
	Node first = n(LIST_BOX_OPTION);
	first.set_selected(second_selected);
	first.add_action(CLICK);
	u.push((NodeId)2, first);
	Node second = n(LIST_BOX_OPTION);
	second.set_selected(!second_selected);
	second.add_action(CLICK);
	u.push((NodeId)3, second);
	return tree::new(&u, true, tmem);
}

fn void set_selected_clicks_only_to_change_the_selection() @test
{
	Tree tree = list_tree();
	NodeRef first = node_ref(&tree, 2);
	NodeRef second = node_ref(&tree, 3);
	CapturingHandler handler;
	accesskit_macos::set_selected(&first, false, &handler);
	accesskit_macos::set_selected(&second, true, &handler);
	assert(handler.requests.len() == 0);
	accesskit_macos::set_selected(&first, true, &handler);
	assert(handler.requests.len() == 1 && is_request(&handler.requests[0], CLICK, (NodeId)2));
	assert(accesskit_macos::perform_pick(&second, &handler));
	assert(handler.requests.len() == 2 && is_request(&handler.requests[1], CLICK, (NodeId)3));
	assert(accesskit_macos::is_accessibility_selected(&second) && !accesskit_macos::is_accessibility_selected(&first));
}

fn void set_value_sends_string_or_number() @test
{
	Node slider = n(SLIDER);
	slider.add_action(SET_VALUE);
	Tree tree = single_node_tree(slider);
	NodeRef node = node_ref(&tree, 1);
	CapturingHandler handler;
	accesskit_macos::set_string_value(&node, "hello", &handler);
	accesskit_macos::set_numeric_value(&node, 2.5, &handler);
	assert(handler.requests.len() == 2);
	ActionRequest* s = &handler.requests[0];
	assert(is_request(s, SET_VALUE, (NodeId)1) && s.has_data && s.data.kind == VALUE && s.data.value == "hello");
	ActionRequest* d = &handler.requests[1];
	assert(is_request(d, SET_VALUE, (NodeId)1) && d.has_data && d.data.kind == NUMERIC_VALUE && d.data.numeric_value == 2.5);
}

fn void scroll_to_visible_is_the_only_legacy_action() @test
{
	Node button = n(BUTTON);
	button.add_action(SCROLL_INTO_VIEW);
	Tree tree = single_node_tree(button);
	NodeRef node = node_ref(&tree, 1);
	assert(accesskit_macos::has_scroll_to_visible_action(&node));
	CapturingHandler handler;
	accesskit_macos::perform_action(&node, "AXShowMenu", &handler);
	assert(handler.requests.len() == 0);
	accesskit_macos::perform_action(&node, accesskit_macos::SCROLL_TO_VISIBLE_ACTION, &handler);
	assert(handler.requests.len() == 1 && is_request(&handler.requests[0], SCROLL_INTO_VIEW, (NodeId)1));

	Tree plain = single_node_tree(n(BUTTON));
	NodeRef plain_node = node_ref(&plain, 1);
	assert(!accesskit_macos::has_scroll_to_visible_action(&plain_node));
}

fn void rows_selected_rows_tabs_and_linked_elements() @test
{
	Tree tree = list_tree();
	NodeRef list = node_ref(&tree, 1);
	NodeRef[] all_rows = accesskit_macos::rows(&list)!!;
	assert(all_rows.len == 2 && all_rows[0].id_ == (NodeId)2 && all_rows[1].id_ == (NodeId)3);
	NodeRef[] selected = accesskit_macos::selected_items(&list)!!;
	assert(selected.len == 1 && selected[0].id_ == (NodeId)3);
	NodeRef option = node_ref(&tree, 2);
	assert(!@ok(accesskit_macos::rows(&option)));

	TreeUpdate u = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)5 });
	u.push((NodeId)0, root);
	Node tab_list = n(TAB_LIST);
	tab_list.set_children({ (NodeId)2, (NodeId)3, (NodeId)4 });
	u.push((NodeId)1, tab_list);
	u.push((NodeId)2, n(TAB));
	u.push((NodeId)3, n(TAB));
	u.push((NodeId)4, n(BUTTON));
	Node button = n(BUTTON);
	button.set_controls({ (NodeId)1 });
	u.push((NodeId)5, button);
	Tree tabs_tree = tree::new(&u, true, tmem);
	NodeRef tabs_node = node_ref(&tabs_tree, 1);
	NodeRef[] found = accesskit_macos::tabs(&tabs_node)!!;
	assert(found.len == 2 && found[0].id_ == (NodeId)2 && found[1].id_ == (NodeId)3);
	assert(!@ok(accesskit_macos::selected_items(&tabs_node)), "a tab list is not a selectable container on macOS");
	NodeRef controller = node_ref(&tabs_tree, 5);
	NodeRef[] linked = accesskit_macos::linked_ui_elements(&controller)!!;
	assert(linked.len == 1 && linked[0].id_ == (NodeId)1);
	assert(!@ok(accesskit_macos::linked_ui_elements(&tabs_node)));
}

// ---------------------------------------------------------------------------------------------------------------------
// Events (event.rs EventGenerator)

<* Apply `update` to `tree` and return the events. *>
fn QueuedEvent[] events_of(Tree* tree, TreeUpdate* update)
{
	EventGenerator generator;
	generator.init(tmem);
	tree.update_and_process_changes(update, &generator);
	return generator.take_events().array_view();
}

fn bool is_generic(QueuedEvent e, Notification notification, int id)
	=> e.kind == GENERIC && e.notification == notification && e.node_id == nid(id);

fn void focus_moved_raises_focused_ui_element_changed() @test
{
	TreeUpdate u = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2 });
	u.push((NodeId)0, root);
	u.push((NodeId)1, n(BUTTON));
	u.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&u, true, tmem);

	TreeUpdate u2 = new_update((NodeId)2, false);
	QueuedEvent[] events = events_of(&tree, &u2);
	assert(events.len == 1 && is_generic(events[0], FOCUSED_UI_ELEMENT_CHANGED, 2));
	assert(accesskit_macos::focus_event(nid(2)).notification == FOCUSED_UI_ELEMENT_CHANGED);
}

fn void losing_host_focus_raises_nothing() @test
{
	Tree tree = single_node_tree(n(BUTTON), true);
	EventGenerator generator;
	generator.init(tmem);
	tree.update_host_focus_state_and_process_changes(false, &generator);
	assert(generator.events.len() == 0);
	tree.update_host_focus_state_and_process_changes(true, &generator);
	assert(generator.events.len() == 1 && is_generic(generator.events[0], FOCUSED_UI_ELEMENT_CHANGED, 1));
}

fn void value_change_raises_value_changed() @test
{
	Node slider = n(SLIDER);
	slider.set_numeric_value(1.0);
	Tree tree = single_node_tree(slider);
	TreeUpdate u = new_update((NodeId)0, false);
	Node changed = n(SLIDER);
	changed.set_numeric_value(2.0);
	u.push((NodeId)1, changed);
	QueuedEvent[] events = events_of(&tree, &u);
	assert(events.len == 1 && is_generic(events[0], VALUE_CHANGED, 1));
}

fn void title_change_raises_title_changed() @test
{
	Node button = n(BUTTON);
	button.set_label("a");
	Tree tree = single_node_tree(button);
	TreeUpdate u = new_update((NodeId)0, false);
	Node changed = n(BUTTON);
	changed.set_label("b");
	u.push((NodeId)1, changed);
	QueuedEvent[] events = events_of(&tree, &u);
	assert(events.len == 1 && is_generic(events[0], TITLE_CHANGED, 1));
}

fn void unchanged_node_raises_nothing() @test
{
	Node button = n(BUTTON);
	button.set_label("a");
	Tree tree = single_node_tree(button);
	TreeUpdate u = new_update((NodeId)0, false);
	Node same = n(BUTTON);
	same.set_label("a");
	u.push((NodeId)1, same);
	assert(events_of(&tree, &u).len == 0);
}

fn void bool_value_change_of_unfocused_node_comes_first() @test
{
	TreeUpdate u = new_update((NodeId)2);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2 });
	u.push((NodeId)0, root);
	Node a = n(CHECK_BOX);
	a.set_toggled(FALSE);
	u.push((NodeId)1, a);
	Node b = n(CHECK_BOX);
	b.set_toggled(FALSE);
	u.push((NodeId)2, b);
	Tree tree = tree::new(&u, true, tmem);

	TreeUpdate u2 = new_update((NodeId)2, false);
	Node b2 = n(CHECK_BOX);
	b2.set_toggled(TRUE);
	u2.push((NodeId)2, b2);
	Node a2 = n(CHECK_BOX);
	a2.set_toggled(TRUE);
	u2.push((NodeId)1, a2);
	QueuedEvent[] events = events_of(&tree, &u2);
	// Bool value changed event for the focused node must come last.
	assert(events.len == 2 && is_generic(events[0], VALUE_CHANGED, 1) && is_generic(events[1], VALUE_CHANGED, 2));
}

fn void removed_node_is_destroyed() @test
{
	TreeUpdate u = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1, (NodeId)2 });
	u.push((NodeId)0, root);
	u.push((NodeId)1, n(BUTTON));
	u.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&u, true, tmem);

	TreeUpdate u2 = new_update((NodeId)0, false);
	Node root2 = n(WINDOW);
	root2.set_children({ (NodeId)1 });
	u2.push((NodeId)0, root2);
	QueuedEvent[] events = events_of(&tree, &u2);
	assert(events.len == 1 && events[0].kind == NODE_DESTROYED && events[0].node_id == nid(2));
}

fn void hiding_a_subtree_destroys_every_node_in_it() @test
{
	TreeUpdate u = new_update((NodeId)0);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	u.push((NodeId)0, root);
	Node group = n(GROUP);
	group.set_children({ (NodeId)2 });
	u.push((NodeId)1, group);
	u.push((NodeId)2, n(BUTTON));
	Tree tree = tree::new(&u, true, tmem);

	TreeUpdate u2 = new_update((NodeId)0, false);
	Node hidden = n(GROUP);
	hidden.set_children({ (NodeId)2 });
	hidden.set_hidden();
	u2.push((NodeId)1, hidden);
	QueuedEvent[] events = events_of(&tree, &u2);
	assert(events.len == 2);
	assert(events[0].kind == NODE_DESTROYED && events[0].node_id == nid(1));
	assert(events[1].kind == NODE_DESTROYED && events[1].node_id == nid(2));
}

fn void added_live_region_is_announced() @test
{
	Live[2] lives = { POLITE, ASSERTIVE };
	long[2] priorities = { accesskit_macos::NS_ACCESSIBILITY_PRIORITY_MEDIUM, accesskit_macos::NS_ACCESSIBILITY_PRIORITY_HIGH };
	foreach (i, live : lives)
	{
		TreeUpdate u = new_update((NodeId)0);
		u.push((NodeId)0, n(WINDOW));
		Tree tree = tree::new(&u, true, tmem);

		TreeUpdate u2 = new_update((NodeId)0, false);
		Node root = n(WINDOW);
		root.set_children({ (NodeId)1 });
		u2.push((NodeId)0, root);
		Node status = n(LABEL);
		status.set_value("Saved");
		status.set_live(live);
		u2.push((NodeId)1, status);
		QueuedEvent[] events = events_of(&tree, &u2);
		assert(events.len == 1 && events[0].kind == ANNOUNCEMENT);
		assert(events[0].text == "Saved" && events[0].priority == priorities[i]);
	}
}

fn void changed_live_label_is_announced() @test
{
	Node status = n(LABEL);
	status.set_value("a");
	status.set_live(ASSERTIVE);
	Tree tree = single_node_tree(status);
	TreeUpdate u = new_update((NodeId)0, false);
	Node changed = n(LABEL);
	changed.set_value("b");
	changed.set_live(ASSERTIVE);
	u.push((NodeId)1, changed);
	QueuedEvent[] events = events_of(&tree, &u);
	assert(events.len == 2);
	assert(is_generic(events[0], VALUE_CHANGED, 1));
	assert(events[1].kind == ANNOUNCEMENT && events[1].text == "b" && events[1].priority == accesskit_macos::NS_ACCESSIBILITY_PRIORITY_HIGH);
}

fn void selection_change_raises_selected_rows_changed_once() @test
{
	Tree tree = list_tree();
	TreeUpdate u = new_update((NodeId)0, false);
	Node first = n(LIST_BOX_OPTION);
	first.set_selected(true);
	first.add_action(CLICK);
	u.push((NodeId)2, first);
	Node second = n(LIST_BOX_OPTION);
	second.set_selected(false);
	second.add_action(CLICK);
	u.push((NodeId)3, second);
	QueuedEvent[] events = events_of(&tree, &u);
	assert(events.len == 1 && is_generic(events[0], SELECTED_ROWS_CHANGED, 1));
}

fn void text_change_comes_before_the_selection_change() @test
{
	TreeUpdate u = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	u.push((NodeId)0, root);
	Node input = n(TEXT_INPUT);
	input.set_children({ (NodeId)2 });
	input.add_action(FOCUS);
	input.set_text_selection({ { (NodeId)2, 2 }, { (NodeId)2, 2 } });
	u.push((NodeId)1, input);
	Node run = n(TEXT_RUN);
	run.set_value("ab");
	run.set_character_lengths({ 1, 1 });
	u.push((NodeId)2, run);
	Tree tree = tree::new(&u, true, tmem);

	TreeUpdate u2 = new_update((NodeId)1, false);
	Node input2 = n(TEXT_INPUT);
	input2.set_children({ (NodeId)2 });
	input2.add_action(FOCUS);
	input2.set_text_selection({ { (NodeId)2, 3 }, { (NodeId)2, 3 } });
	u2.push((NodeId)1, input2);
	Node run2 = n(TEXT_RUN);
	run2.set_value("abc");
	run2.set_character_lengths({ 1, 1, 1 });
	u2.push((NodeId)2, run2);
	QueuedEvent[] events = events_of(&tree, &u2);

	// Text change events must come before selection change events.
	assert(is_generic(events[0], VALUE_CHANGED, 1));
	usz value_changes;
	long selection_change = -1;
	foreach (i, e : events)
	{
		if (is_generic(e, VALUE_CHANGED, 1)) value_changes++;
		if (is_generic(e, SELECTED_TEXT_CHANGED, 1)) selection_change = (long)i;
	}
	assert(value_changes == 2, "one from the text run, one from the input's value");
	assert(selection_change > 0);
}

fn void event_generator_frees_its_announcements() @test
{
	EventGenerator generator;
	generator.init(mem);
	generator.events.push(accesskit_macos::live_region_announcement("hi".copy(mem), POLITE));
	List{QueuedEvent} events = generator.take_events();
	assert(events.len() == 1 && generator.events.len() == 0);
	accesskit_macos::free_events(mem, &events);
	generator.free();
}

// ---------------------------------------------------------------------------------------------------------------------
// Text (util.rs and the text methods of node.rs)

<*
 A two-line text area (1) with run 2 "abé " (line 0, bold, 4 UTF-16 units) and run 3 "😀x" (line 1, italic, centered,
 underlined, 3 UTF-16 units); the selection goes from "b" to "x".
*>
fn Tree text_tree()
{
	TreeUpdate u = new_update((NodeId)1);
	Node root = n(WINDOW);
	root.set_children({ (NodeId)1 });
	u.push((NodeId)0, root);
	Node input = n(MULTILINE_TEXT_INPUT);
	input.set_children({ (NodeId)2, (NodeId)3 });
	input.add_action(FOCUS);
	input.set_bounds({ 0, 0, 40, 20 });
	input.set_font_family("Helvetica");
	input.set_text_direction(LEFT_TO_RIGHT);
	input.set_text_selection({ { (NodeId)2, 1 }, { (NodeId)3, 1 } });
	u.push((NodeId)1, input);
	Node run2 = n(TEXT_RUN);
	run2.set_value("ab\u00e9 ");
	run2.set_character_lengths({ 1, 1, 2, 1 });
	run2.set_character_positions({ 0.0f, 10.0f, 20.0f, 30.0f });
	run2.set_character_widths({ 10.0f, 10.0f, 10.0f, 10.0f });
	run2.set_word_starts({ 0 });
	run2.set_bounds({ 0, 0, 40, 10 });
	run2.set_font_weight(700.0f);
	u.push((NodeId)2, run2);
	Node run3 = n(TEXT_RUN);
	run3.set_value("\U0001F600x");
	run3.set_character_lengths({ 4, 1 });
	run3.set_character_positions({ 0.0f, 10.0f });
	run3.set_character_widths({ 10.0f, 10.0f });
	run3.set_word_starts({ 0 });
	run3.set_bounds({ 0, 10, 20, 20 });
	run3.set_italic();
	run3.set_text_align(CENTER);
	run3.set_underline({ SOLID, { 255, 0, 0, 255 } });
	u.push((NodeId)3, run3);
	return tree::new(&u, true, tmem);
}

fn bool range_is(NSRange r, ulong location, ulong length) => r.location == location && r.length == length;

fn void number_of_characters_counts_utf16_units() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(accesskit_macos::number_of_characters(&input) == 7);
	NodeRef root = tree.get_state().root_node();
	assert(accesskit_macos::number_of_characters(&root) == 0);
}

fn void ns_range_round_trip() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	NSRange[*] ranges = { { 0, 0 }, { 0, 7 }, { 1, 3 }, { 4, 2 }, { 6, 1 }, { 7, 0 } };
	foreach (r : ranges)
	{
		TextRange range = accesskit_macos::from_ns_range(&input, r)!!;
		NSRange back = accesskit_macos::to_ns_range(&range);
		assert(range_is(back, r.location, r.length), "%d+%d", r.location, r.length);
	}
	assert(!@ok(accesskit_macos::from_ns_range(&input, { 8, 0 })));
	assert(!@ok(accesskit_macos::from_ns_range(&input, { 6, 5 })));
}

fn void range_for_index_covers_whole_characters() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(range_is(accesskit_macos::range_for_index(&input, 0), 0, 1));
	assert(range_is(accesskit_macos::range_for_index(&input, 2), 2, 1));
	// The emoji is a surrogate pair: both halves map to the whole character.
	assert(range_is(accesskit_macos::range_for_index(&input, 4), 4, 2));
	assert(range_is(accesskit_macos::range_for_index(&input, 5), 4, 2));
	assert(range_is(accesskit_macos::range_for_index(&input, 6), 6, 1));
	// At the end of the document the range is empty.
	assert(range_is(accesskit_macos::range_for_index(&input, 7), 7, 0));
	assert(range_is(accesskit_macos::range_for_index(&input, 8), 0, 0));
	assert(range_is(accesskit_macos::range_for_index(&input, -1), 0, 0));
}

fn void lines_of_the_text() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(range_is(accesskit_macos::range_for_line(&input, 0), 0, 4));
	assert(range_is(accesskit_macos::range_for_line(&input, 1), 4, 3));
	// The end of the document is a degenerate line of its own.
	assert(range_is(accesskit_macos::range_for_line(&input, 2), 7, 0));
	assert(range_is(accesskit_macos::range_for_line(&input, 3), 0, 0));
	assert(range_is(accesskit_macos::range_for_line(&input, -1), 0, 0));
	assert(accesskit_macos::line_for_index(&input, 0) == 0);
	assert(accesskit_macos::line_for_index(&input, 3) == 0);
	assert(accesskit_macos::line_for_index(&input, 4) == 1);
	assert(accesskit_macos::line_for_index(&input, 6) == 1);
	assert(accesskit_macos::line_for_index(&input, -3) == 0);
}

fn void selection_range_text_and_insertion_line() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(range_is(accesskit_macos::selected_text_range(&input), 1, 5));
	assert(accesskit_macos::selected_text(&input)!! == "b\u00e9 \U0001F600");
	assert(accesskit_macos::insertion_point_line_number(&input) == 1);
	NodeRef root = tree.get_state().root_node();
	assert(range_is(accesskit_macos::selected_text_range(&root), 0, 0));
	assert(!@ok(accesskit_macos::selected_text(&root)));
}

fn void string_for_range_slices_the_text() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(accesskit_macos::string_for_range(&input, { 0, 7 })!! == "ab\u00e9 \U0001F600x");
	assert(accesskit_macos::string_for_range(&input, { 1, 3 })!! == "b\u00e9 ");
	assert(accesskit_macos::string_for_range(&input, { 4, 2 })!! == "\U0001F600");
	assert(accesskit_macos::string_for_range(&input, { 3, 0 })!! == "");
	assert(!@ok(accesskit_macos::string_for_range(&input, { 5, 10 })));
}

fn void style_range_is_the_run_with_the_same_format() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(range_is(accesskit_macos::style_range_for_index(&input, 0), 0, 4));
	assert(range_is(accesskit_macos::style_range_for_index(&input, 2), 0, 4));
	assert(range_is(accesskit_macos::style_range_for_index(&input, 5), 4, 3));
	assert(range_is(accesskit_macos::style_range_for_index(&input, 9), 0, 0));
}

fn void frame_for_range_is_the_union_of_the_boxes() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	Rect rect = accesskit_macos::frame_for_range(&input, { 0, 7 })!!;
	assert(rect.x0 == 0 && rect.y0 == 0 && rect.x1 == 40 && rect.y1 == 20, "%s", rect);
	Rect first = accesskit_macos::frame_for_range(&input, { 1, 1 })!!;
	assert(first.x0 == 10 && first.y0 == 0 && first.x1 == 20 && first.y1 == 10, "%s", first);
}

fn void range_for_point_finds_the_character() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	assert(range_is(accesskit_macos::range_for_point(&input, { 15, 5 }), 1, 1));
	assert(range_is(accesskit_macos::range_for_point(&input, { 5, 15 }), 4, 2));
}

fn void set_selected_text_range_sends_the_selection() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	CapturingHandler handler;
	accesskit_macos::set_selected_text_range(&input, { 1, 2 }, &handler);
	accesskit_macos::set_selected_text_range(&input, { 9, 2 }, &handler);
	assert(handler.requests.len() == 1);
	ActionRequest* r = &handler.requests[0];
	assert(is_request(r, SET_TEXT_SELECTION, (NodeId)1) && r.has_data && r.data.kind == SET_TEXT_SELECTION);
	TextSelection s = r.data.set_text_selection;
	assert(s.anchor.node == (NodeId)2 && s.anchor.character_index == 1);
	assert(s.focus.node == (NodeId)2 && s.focus.character_index == 3);
}

fn void attributed_string_runs_carry_the_text_attributes() @test
{
	Tree tree = text_tree();
	NodeRef input = node_ref(&tree, 1);
	AttributedRun[] runs = accesskit_macos::attributed_string_runs(&input, { 0, 7 })!!;
	assert(runs.len == 2);
	assert(runs[0].text == "ab\u00e9 " && runs[0].bold && !runs[0].italic && runs[0].has_font_family && runs[0].font_family == "Helvetica");
	assert(!runs[0].has_underline && !runs[0].has_text_align && runs[0].has_font_attributes());
	assert(runs[1].text == "\U0001F600x" && !runs[1].bold && runs[1].italic && runs[1].has_font_family);
	assert(runs[1].has_underline && runs[1].underline_color == (Color){ 255, 0, 0, 255 });
	assert(runs[1].has_text_align && runs[1].ns_text_align == accesskit_macos::NS_TEXT_ALIGNMENT_CENTER);
	AttributedRun[] part = accesskit_macos::attributed_string_runs(&input, { 2, 4 })!!;
	assert(part.len == 2 && part[0].text == "\u00e9 " && part[1].text == "\U0001F600");
	NodeRef root = tree.get_state().root_node();
	assert(!@ok(accesskit_macos::attributed_string_runs(&root, { 0, 1 })));
}

fn void text_alignment_values() @test
{
	assert(accesskit_macos::ns_text_alignment(LEFT) == 0);
	assert(accesskit_macos::ns_text_alignment(JUSTIFY) == 3);
	$if env::AARCH64:
		assert(accesskit_macos::ns_text_alignment(CENTER) == 1 && accesskit_macos::ns_text_alignment(RIGHT) == 2);
	$else
		assert(accesskit_macos::ns_text_alignment(CENTER) == 2 && accesskit_macos::ns_text_alignment(RIGHT) == 1);
	$endif
	assert(accesskit_macos::color_channel_to_f64(255) == 1.0 && accesskit_macos::color_channel_to_f64(0) == 0.0);
}

// ---------------------------------------------------------------------------------------------------------------------
// tests/integration/subclassing_adapter.rs (macOS only)

module accesskit_macos_subclass_test @feat(MACOS);
import accesskit, accesskit_macos, egui_cocoa::objc;

<* Rust: `util::HandlerEvents` + `NoTree`. *>
struct NoTree (ActivationHandler)
{
	bool tree_requested;
}

fn TreeUpdate? NoTree.request_initial_tree(&self) @dynamic
{
	self.tree_requested = true;
	return accesskit::NOT_SET~;
}

<* Rust: `util::NoActions`. *>
struct NoActions (ActionHandler)
{
	int unused;
}

fn void NoActions.do_action(&self, ActionRequest* request) @dynamic {}

NoActions g_no_actions;

<* Rust: `util::new_view` (retained once). *>
fn ObjcId new_view()
{
	accesskit_macos::load_runtime()!!;
	return objc::msg(MsgId, objc::class_named("NSView"), "new");
}

<* Rust: `util::class_name`: KVO overrides the `class` method to hide its own subclass. *>
fn String class_name(ObjcId view) => accesskit_macos::class_name(accesskit_macos::runtime_class(view)).str_view();

fn SubclassingAdapter adapter_for(ObjcId view, NoTree* events) => subclassing_adapter::new(view, events, &g_no_actions)!!;

fn void query_accessibility(ObjcId view)
{
	void* pool = objc::pool_push();
	objc::msg(MsgId, view, "accessibilityChildren");
	objc::msg(MsgId, view, "accessibilityFocusedUIElement");
	ObjcClass superclass = objc::msg(MsgId, view, "superclass");
	assert(accesskit_macos::class_name(superclass).str_view() == "NSResponder");
	objc::pool_pop(pool);
}

// The adapter can only hit test a view that is in a window, but the
// fallback doesn't need one.
fn void query_accessibility_without_adapter(ObjcId view)
{
	query_accessibility(view);
	void* pool = objc::pool_push();
	objc::msg(MsgIdPoint, view, "accessibilityHitTest:", (NSPoint){ 0, 0 });
	objc::pool_pop(pool);
}

alias MsgIdPoint = fn ObjcId(ObjcId, ObjcSel, NSPoint);
alias MsgVoidIdIdULongPtr = fn void(ObjcId, ObjcSel, ObjcId, ObjcId, ulong, void*);
alias MsgVoidIdId2 = fn void(ObjcId, ObjcSel, ObjcId, ObjcId);

struct Observation
{
	ObjcId observer;
	ObjcId key_path;
}

// AppKit observes the first responder this way.
fn Observation observe(ObjcId view)
{
	ObjcId observer = objc::msg(MsgId, objc::class_named("NSObject"), "new");
	ObjcId key_path = objc::ns_string("nextResponder");
	objc::retain(key_path);
	objc::msg(MsgVoidIdIdULongPtr, view, "addObserver:forKeyPath:options:context:", observer, key_path, 0ul, (void*)null);
	return { observer, key_path };
}

fn void stop_observing(ObjcId view, Observation observation)
{
	objc::msg(MsgVoidIdId2, view, "removeObserver:forKeyPath:", observation.observer, observation.key_path);
	objc::release(observation.observer);
	objc::release(observation.key_path);
}

fn void the_view_is_subclassed() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	defer adapter.free();
	assert(class_name(view) == "AccessKitSubclassOfNSView");
}

fn void querying_the_view_requests_the_tree() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	defer adapter.free();
	assert(!events.tree_requested);
	query_accessibility(view);
	assert(events.tree_requested);
}

fn void dropping_restores_the_view_class() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	adapter.free();
	assert(class_name(view) == "NSView");
	query_accessibility_without_adapter(view);
}

<* C3: the handlers are borrowed, so instead of checking that they were dropped, check they are no longer used. *>
fn void dropping_releases_the_handlers() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	adapter.free();
	query_accessibility_without_adapter(view);
	assert(!events.tree_requested);
}

fn void a_view_can_get_a_new_adapter() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree first;
	SubclassingAdapter dropped = adapter_for(view, &first);
	dropped.free();
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	assert(class_name(view) == "AccessKitSubclassOfNSView");
	query_accessibility(view);
	assert(events.tree_requested);
	adapter.free();
	assert(class_name(view) == "NSView");
}

fn void observers_can_be_removed_after_dropping() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree events;
	SubclassingAdapter adapter = adapter_for(view, &events);
	Observation observation = observe(view);
	assert(class_name(view) == "NSKVONotifying_AccessKitSubclassOfNSView");

	adapter.free();
	assert(class_name(view) == "NSKVONotifying_AccessKitSubclassOfNSView");
	query_accessibility_without_adapter(view);

	stop_observing(view, observation);
	assert(class_name(view) == "AccessKitSubclassOfNSView");
	query_accessibility_without_adapter(view);
}

fn void an_observed_view_can_get_a_new_adapter() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	NoTree first;
	SubclassingAdapter adapter = adapter_for(view, &first);
	Observation observation = observe(view);
	adapter.free();

	NoTree events;
	adapter = adapter_for(view, &events);
	assert(class_name(view) == "NSKVONotifying_AccessKitSubclassOfNSView");
	query_accessibility(view);
	assert(events.tree_requested);
	adapter.free();

	stop_observing(view, observation);
	NoTree events2;
	adapter = adapter_for(view, &events2);
	assert(class_name(view) == "AccessKitSubclassOfNSView");
	query_accessibility(view);
	assert(events2.tree_requested);
	adapter.free();
	assert(class_name(view) == "NSView");
}

fn void a_view_observed_before_the_adapter_is_rejected() @test
{
	ObjcId view = new_view();
	defer objc::release(view);
	Observation observation = observe(view);
	NoTree events;
	SubclassingAdapter? result = subclassing_adapter::new(view, &events, &g_no_actions);
	assert(@catch(result) == accesskit_macos::KEY_VALUE_OBSERVED);
	assert(class_name(view) == "NSKVONotifying_NSView");

	stop_observing(view, observation);
	assert(class_name(view) == "NSView");
	query_accessibility_without_adapter(view);
}
