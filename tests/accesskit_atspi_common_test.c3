<*
 Unit tests of accesskit_atspi_common (adapter.rs `tests`, under their Rust names) plus checks of the role and
 state mapping and of the wire values of the AT-SPI enums (taken from libatspi). They need no D-Bus and run on
 every OS.
*>
module accesskit_atspi_common_test @feat(LINUX);
import accesskit, accesskit_consumer, accesskit_atspi_common, std::io, std::collections::list;

alias Adapter = accesskit_atspi_common::Adapter;

enum CacheOpKind : char
{
	ADDED,
	REMOVED,
}

struct CacheOp
{
	CacheOpKind kind;
	FullNodeId id;
}

<* Rust: `CapturingCallback`. *>
struct CapturingCallback (AdapterCallback)
{
	List{CacheOp} ops;
	List{Event} events;
}

fn void CapturingCallback.register_interfaces(&self, Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void CapturingCallback.unregister_interfaces(&self, Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void CapturingCallback.emit_event(&self, Adapter* adapter, Event* event) @dynamic
{
	Event copy = *event;
	copy.object.text = "";   // borrowed for the call only
	copy.object.property.text = "";
	copy.window_name = "";
	self.events.push(copy);
	if (event.kind != CACHE) return;
	self.ops.push({ event.cache.kind == ADDED ? CacheOpKind.ADDED : CacheOpKind.REMOVED, event.cache.node });
}

<* Rust: `NoOpActionHandler`. *>
struct NoOpActionHandler (ActionHandler)
{
	int calls;
	ActionRequest last;
}

fn void NoOpActionHandler.do_action(&self, ActionRequest* request) @dynamic
{
	self.calls++;
	self.last = *request;
}

fn Node with_children(Role role, NodeId[] children)
{
	Node node = node::new(role, tmem);
	node.set_children(children);
	return node;
}

fn Node n(Role role) => node::new(role, tmem);

fn TreeUpdate new_update(bool has_tree)
{
	TreeUpdate u;
	u.init(tmem);
	u.has_tree = has_tree;
	u.tree = tree_info::new((NodeId)0);
	u.focus = (NodeId)0;
	return u;
}

fn TreeUpdate initial_tree()
{
	TreeUpdate u = new_update(true);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	u.push((NodeId)1, n(BUTTON));
	return u;
}

struct Fixture
{
	AppContext app;
	CapturingCallback callback;
	NoOpActionHandler handler;
	Adapter adapter;
}

<* Rust: `build` (the fixture must not move after this). *>
fn void Fixture.build(&self, TreeUpdate initial)
{
	self.app = app_context::new("", tmem);
	self.callback.ops.init(tmem);
	self.callback.events.init(tmem);
	self.adapter = adapter::new(&self.app, &self.callback, &initial, false, {}, &self.handler, tmem);
}

fn void Fixture.free(&self)
{
	self.adapter.free();
	self.app.free();
}

fn void Fixture.update(&self, TreeUpdate update) => self.adapter.update(&update);

fn void no_cache_events_on_construction() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	assert(f.callback.ops.len() == 0);
}

fn void add_node_emits_one_added() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.ops.clear();
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	u.push((NodeId)2, n(BUTTON));
	f.update(u);
	assert(f.callback.ops.len() == 1);
	assert(f.callback.ops[0].kind == ADDED);
}

fn void remove_node_emits_removed_for_same_id() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	u.push((NodeId)2, n(BUTTON));
	f.update(u);
	assert(f.callback.ops.len() == 1 && f.callback.ops[0].kind == ADDED, "expected exactly one Added");
	FullNodeId added_id = f.callback.ops[0].id;
	f.callback.ops.clear();
	TreeUpdate u2 = new_update(false);
	u2.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	f.update(u2);
	assert(f.callback.ops.len() == 1);
	assert(f.callback.ops[0].kind == REMOVED && f.callback.ops[0].id == added_id);
}

fn TreeUpdate subtree_update()
{
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	u.push((NodeId)2, with_children(GROUP, { (NodeId)3, (NodeId)4 }));
	u.push((NodeId)3, n(BUTTON));
	u.push((NodeId)4, n(BUTTON));
	return u;
}

fn void subtree_add_emits_added_per_node() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.ops.clear();
	f.update(subtree_update());
	assert(f.callback.ops.len() == 3);
	foreach (op : f.callback.ops) assert(op.kind == ADDED);
}

fn void subtree_remove_emits_removed_per_node() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.update(subtree_update());
	f.callback.ops.clear();
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	f.update(u);
	assert(f.callback.ops.len() == 3);
	foreach (op : f.callback.ops) assert(op.kind == REMOVED);
}

fn void filter_transition_into_tree_emits_added() @test
{
	Node hidden = n(BUTTON);
	hidden.set_hidden();
	TreeUpdate initial = new_update(true);
	initial.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	initial.push((NodeId)1, n(BUTTON));
	initial.push((NodeId)2, hidden);
	Fixture f;
	f.build(initial);
	defer f.free();
	f.callback.ops.clear();
	TreeUpdate u = new_update(false);
	u.push((NodeId)2, n(BUTTON));
	f.update(u);
	assert(f.callback.ops.len() == 1);
	assert(f.callback.ops[0].kind == ADDED);
}

fn void filter_transition_out_of_tree_emits_removed() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.ops.clear();
	Node hidden = n(BUTTON);
	hidden.set_hidden();
	TreeUpdate u = new_update(false);
	u.push((NodeId)1, hidden);
	f.update(u);
	assert(f.callback.ops.len() == 1);
	assert(f.callback.ops[0].kind == REMOVED);
}

// ---------------------------------------------------------------------------------------------------------------------
// Additional checks (not in Rust)

fn void wire_values_match_libatspi() @test
{
	assert(AtspiRole.INVALID.to_u32() == 0);
	assert(AtspiRole.BUTTON.to_u32() == 43);
	assert(AtspiRole.FRAME.to_u32() == 23);
	assert(AtspiRole.APPLICATION.to_u32() == 75);
	assert(AtspiRole.SWITCH.to_u32() == 130);
	assert(State.ACTIVE.ordinal == 1);
	assert(State.FOCUSED.ordinal == 12);
	assert(State.READ_ONLY.ordinal == 43);
	assert(AtspiRole.PUSH_BUTTON_MENU.nick == "push button menu" || AtspiRole.PUSH_BUTTON_MENU.nick == "push-button-menu");
}

fn void role_and_state_mapping() @test
{
	TreeUpdate initial = new_update(true);
	Node check = n(CHECK_BOX);
	check.set_toggled(TRUE);
	check.set_label("Check");
	initial.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2, (NodeId)3 }));
	initial.push((NodeId)1, n(BUTTON));
	initial.push((NodeId)2, check);
	Node slider = n(SLIDER);
	slider.set_numeric_value(5);
	slider.set_min_numeric_value(0);
	slider.set_max_numeric_value(10);
	initial.push((NodeId)3, slider);
	Fixture f;
	f.build(initial);
	defer f.free();

	PlatformNode root = f.adapter.platform_node(f.adapter.root_id());
	assert(root.role()!! == FRAME);
	assert(root.child_count()!! == 3);
	PlatformNode button = root.relative(root.child_at_index(0)!!);
	assert(button.role()!! == AtspiRole.BUTTON);
	assert(button.index_in_parent()!! == 0);
	PlatformNode check_node = root.relative(root.child_at_index(1)!!);
	assert(check_node.role()!! == AtspiRole.CHECK_BOX);
	assert(check_node.name(tmem)!! == "Check");
	StateSet states = check_node.state();
	assert(states.contains(CHECKED) && states.contains(CHECKABLE) && states.contains(ENABLED));
	PlatformNode slider_node = root.relative(root.child_at_index(2)!!);
	assert(slider_node.supports_value()!!);
	assert(slider_node.current_value()!! == 5);
	assert(slider_node.maximum_value()!! == 10);
	assert(slider_node.interfaces()!!.contains(VALUE));

	PlatformRoot app = f.adapter.platform_root();
	assert(app.child_count()!! == 1);
	assert(app.role() == AtspiRole.APPLICATION);
	CacheNode[] nodes = app.descendant_cache_nodes(tmem)!!;
	assert(nodes.len == 4);
	assert(nodes[0].role == FRAME && nodes[0].parent.is_root);
	assert(nodes[2].name == "Check");
}

fn void action_requests_are_routed() @test
{
	TreeUpdate initial = new_update(true);
	Node button = n(BUTTON);
	button.add_action(CLICK);
	initial.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	initial.push((NodeId)1, button);
	Fixture f;
	f.build(initial);
	defer f.free();
	PlatformNode root = f.adapter.platform_node(f.adapter.root_id());
	PlatformNode b = root.relative(root.child_at_index(0)!!);
	assert(b.n_actions()!! == 1);
	assert(b.action_name(0)!! == "click");
	assert(b.do_action(0)!!);
	assert(f.handler.calls == 1);
	assert(f.handler.last.action == CLICK && f.handler.last.target_node == (NodeId)1);
}

fn void defunct_after_free() @test
{
	Fixture f;
	f.build(initial_tree());
	PlatformNode root = f.adapter.platform_node(f.adapter.root_id());
	assert(@ok(root.role()));
	f.adapter.free();
	assert(@catch(root.role()) == accesskit_atspi_common::DEFUNCT);
	assert(root.state().contains(State.DEFUNCT));
	f.app.free();
}

fn void focus_and_name_events() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.events.clear();
	f.adapter.update_window_focus_state(true);
	bool activated = false;
	bool focused = false;
	foreach (e : f.callback.events)
	{
		if (e.kind == WINDOW && e.window == ACTIVATED) activated = true;
		if (e.kind == OBJECT && e.object.kind == STATE_CHANGED && e.object.state == FOCUSED && e.object.enabled) focused = true;
	}
	assert(activated && focused);

	f.callback.events.clear();
	TreeUpdate u = new_update(false);
	Node b = n(BUTTON);
	b.set_label("Renamed");
	u.push((NodeId)1, b);
	f.update(u);
	bool renamed = false;
	foreach (e : f.callback.events)
	{
		if (e.kind == OBJECT && e.object.kind == PROPERTY_CHANGED && e.object.property.kind == NAME) renamed = true;
	}
	assert(renamed);
}

// ---------------------------------------------------------------------------------------------------------------------
// The rest of the non-simplified API (Rust has no tests for these): the types, the action handler wrapper, the ids
// and the `map_*` walks of PlatformNode / PlatformRoot.

fn void rect_invalid_and_from() @test
{
	assert(accesskit_atspi_common::rect::INVALID == (accesskit_atspi_common::Rect){ -1, -1, -1, -1 });
	accesskit_atspi_common::Rect r = accesskit_atspi_common::from_accesskit_rect({ 10, 20, 110, 70 });
	assert(r == (accesskit_atspi_common::Rect){ 10, 20, 100, 50 });
}

fn void error_action_and_window_bounds() @test
{
	accesskit_atspi_common::Error error = accesskit_atspi_common::TOO_MANY_CHILDREN;
	assert(accesskit_atspi_common::error_message(error) == "too many children");
	accesskit_atspi_common::Action action = { "click", "", "" };
	assert(action.localized_name == "click");
	WindowBounds bounds = window_bounds::new({ 0, 0, 100, 100 }, { 5, 25, 95, 95 });
	assert(bounds.outer.x1 == 100 && bounds.inner.x0 == 5);
	accesskit::Point p = bounds.accesskit_point_to_atspi_point({ 1, 2 }, null, SCREEN);
	assert(p.x == 6 && p.y == 27);
}

fn void events_have_the_rust_shapes() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.events.clear();
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	u.push((NodeId)2, n(BUTTON));
	f.update(u);
	bool cache_added = false;
	foreach (e : f.callback.events)
	{
		if (e.kind == CACHE && e.cache.kind == ADDED && e.cache.node == e.target.node) cache_added = true;
	}
	assert(cache_added);
	f.callback.events.clear();
	f.adapter.update_window_focus_state(true);
	WindowEvent window = DEACTIVATED;
	foreach (e : f.callback.events) if (e.kind == WINDOW) window = e.window;
	assert(window == ACTIVATED);
}

fn void wrapped_action_handler_routes_requests() @test
{
	NoOpActionHandler inner;
	ActionHandlerWrapper* wrapper = action_handler_wrapper::new(&inner, tmem);
	defer wrapper.free();
	AppContext app = app_context::new("", tmem);
	defer app.free();
	CapturingCallback callback;
	callback.ops.init(tmem);
	callback.events.init(tmem);
	TreeUpdate initial = initial_tree();
	Adapter adapter = adapter::with_wrapped_action_handler(7, &app, &callback, &initial, false, {}, wrapper, tmem);
	defer adapter.free();
	assert(adapter.id() == 7);
	ActionRequest request = { .action = FOCUS, .target_node = (NodeId)1 };
	adapter.wrapped_action_handler().do_action(&request);
	assert(inner.calls == 1 && inner.last.action == FOCUS);
	PlatformNode button = adapter.platform_node(adapter.platform_node(adapter.root_id()).child_at_index(0)!!);
	assert(button.grab_focus()!!);
	assert(inner.calls == 2 && inner.last.target_node == (NodeId)1);
}

fn void platform_node_ids_and_map_children() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	PlatformNode root = f.adapter.platform_node(f.adapter.root_id());
	assert(root.adapter_id() == f.adapter.id());
	assert(root.id() == f.adapter.root_id());
	List{FullNodeId} ids;
	ids.init(tmem);
	root.map_children(fn (child, user) { ((List{FullNodeId}*)user).push(child); }, &ids)!!;
	assert(ids.len() == 1 && ids[0] == root.child_at_index(0)!!);
	assert(root.children(tmem)!! == ids.array_view());
}

<* One call of the `map_descendants` callback. *>
struct Descendant
{
	PlatformNode node;
	usz index_in_parent;
	usz child_count;
}

fn void platform_root_maps() @test
{
	Fixture f;
	f.build(initial_tree());
	defer f.free();
	CapturingCallback callback;
	callback.ops.init(tmem);
	callback.events.init(tmem);
	NoOpActionHandler handler;
	TreeUpdate second_tree = new_update(true);
	second_tree.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	second_tree.push((NodeId)1, n(BUTTON));
	second_tree.push((NodeId)2, n(BUTTON));
	Adapter second = adapter::new(&f.app, &callback, &second_tree, false, {}, &handler, tmem);
	defer second.free();

	PlatformRoot app = platform_root::new(&f.app);
	assert(app == f.adapter.platform_root());

	List{PlatformNode} children;
	children.init(tmem);
	app.map_children(fn (child, user) { ((List{PlatformNode}*)user).push(child); }, &children)!!;
	assert(children.len() == 2);
	assert(children[0].adapter_id() == f.adapter.id() && children[1].adapter_id() == second.id());
	assert(children[1].role()!! == FRAME);

	List{AdapterNodeId} ids;
	ids.init(tmem);
	app.map_child_ids(fn (child, user) { ((List{AdapterNodeId}*)user).push(child); }, &ids)!!;
	assert(ids.len() == 2 && ids[1].adapter_id == second.id() && ids[1].node == second.root_id());

	List{Descendant} descendants;
	descendants.init(tmem);
	app.map_descendants(fn (node, index_in_parent, child_count, user) {
		((List{Descendant}*)user).push({ node, index_in_parent, child_count });
	}, &descendants)!!;
	assert(descendants.len() == 5);
	assert(descendants[0].index_in_parent == 0 && descendants[0].child_count == 1);
	assert(descendants[2].node.adapter_id() == second.id());
	assert(descendants[2].index_in_parent == 1 && descendants[2].child_count == 2);
	assert(descendants[4].index_in_parent == 1 && descendants[4].child_count == 0);

	usz count = 0;
	app.map_descendant_cache_nodes(fn (node, user) { if (node.role == AtspiRole.BUTTON) (*(usz*)user)++; }, &count)!!;
	assert(count == 3);
	CacheNode[] nodes = app.descendant_cache_nodes(mem)!!;
	defer accesskit_atspi_common::free_cache_nodes(mem, nodes);
	assert(nodes.len == 5 && nodes[2].index_in_parent == 1 && nodes[2].child_count == 2);

	PlatformRoot gone = platform_root::new(null);
	assert(@catch(gone.map_children(fn (child, user) {})) == accesskit_atspi_common::DEFUNCT);
}
