<*
 Unit tests of accesskit_atspi_common::simplified (simplified.rs `tests`, under their Rust names) plus checks of the
 `Accessible` forwarding (the node and root variants, the root defaults), `map_children`, `relation_set` and the
 libatspi form of the adapter's events. No D-Bus: they build trees with the helpers of
 accesskit_atspi_common_test.c3, which must be compiled with this file.
*>
module accesskit_atspi_simplified_test @feat(LINUX);
import accesskit, accesskit_consumer, accesskit_atspi_common, accesskit_atspi_common::simplified, std::collections::list;
import accesskit_atspi_common_test;

alias Adapter @local = accesskit_atspi_common::Adapter;
alias Accessible @local = accesskit_atspi_common::simplified::Accessible;
alias initial_tree @local = accesskit_atspi_common_test::initial_tree;
alias new_update @local = accesskit_atspi_common_test::new_update;
alias with_children @local = accesskit_atspi_common_test::with_children;
alias n @local = accesskit_atspi_common_test::n;

<* Rust: `CacheKindCallback` (generalized: keeps the simplified form of every event, or of the CACHE ones only). *>
struct KindCallback (AdapterCallback)
{
	bool cache_only;
	List{SimplifiedEvent} events;
}

fn void KindCallback.register_interfaces(&self, Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void KindCallback.unregister_interfaces(&self, Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void KindCallback.emit_event(&self, Adapter* adapter, Event* event) @dynamic
{
	if (self.cache_only && event.kind != CACHE) return;
	// The adapter emits inside its own @pool scopes: the event must outlive them (freed by `clear`).
	self.events.push(simplified::event::new(adapter, event, mem));
}

fn void KindCallback.clear(&self)
{
	foreach (&e : self.events) e.free();
	self.events.clear();
}

fn bool KindCallback.has(&self, String kind)
{
	foreach (e : self.events) if (e.kind == kind) return true;
	return false;
}

struct SimplifiedFixture
{
	AppContext app;
	KindCallback callback;
	NoOpActionHandler handler;
	Adapter adapter;
}

<* The fixture must not move after this. *>
fn void SimplifiedFixture.build(&self, TreeUpdate initial, bool cache_only = false)
{
	self.app = app_context::new("app", tmem);
	self.callback.cache_only = cache_only;
	self.callback.events.init(mem);
	self.adapter = adapter::new(&self.app, &self.callback, &initial, false, {}, &self.handler, tmem);
}

fn void SimplifiedFixture.free(&self)
{
	self.adapter.free();
	self.callback.clear();
	self.callback.events.free();
	self.app.free();
}

fn void cache_events_map_to_kind_strings() @test
{
	SimplifiedFixture f;
	f.build(initial_tree(), cache_only: true);
	defer f.free();
	TreeUpdate u = new_update(false);
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
	u.push((NodeId)2, n(BUTTON));
	f.adapter.update(&u);
	TreeUpdate u2 = new_update(false);
	u2.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	f.adapter.update(&u2);
	assert(f.callback.events.len() == 2);
	assert(f.callback.events[0].kind == "cache:add");
	assert(f.callback.events[1].kind == "cache:remove");
	assert(f.callback.events[0].source == f.callback.events[1].source);
	assert(!f.callback.events[0].has_data);
}

fn void items_prepends_application_root() @test
{
	SimplifiedFixture f;
	f.build(initial_tree());
	defer f.free();
	Cache cache = simplified::cache::new(f.adapter.platform_root());
	Accessible[] items = cache.items(tmem)!!;
	assert(items.len == 3);
	assert(items[0].kind == ROOT);
	assert(items[1] == accessible::node(f.adapter.platform_node(f.adapter.root_id())));
	assert(items[2].kind == NODE && items[2].role()!! == AtspiRole.BUTTON);
}

// ---------------------------------------------------------------------------------------------------------------------
// Additional checks (not in Rust)

fn void collect_child(Accessible* child, void* user)
{
	((List{Accessible}*)user).push(*child);
}

fn void navigation_between_root_and_nodes() @test
{
	TreeUpdate initial = new_update(true);
	Node window = with_children(WINDOW, { (NodeId)1, (NodeId)2 });
	window.set_label("Main");
	initial.push((NodeId)0, window);
	Node button = n(BUTTON);
	button.set_label("OK");
	button.set_author_id("ok-button");
	initial.push((NodeId)1, button);
	initial.push((NodeId)2, n(CHECK_BOX));
	SimplifiedFixture f;
	f.build(initial);
	defer f.free();

	Accessible app = accessible::root(f.adapter.platform_root());
	assert(app.role()!! == AtspiRole.APPLICATION);
	assert(app.name(tmem)!! == "app");
	assert(app.child_count()!! == 1);
	assert(app.index_in_parent()!! == -1);
	assert(app.application()!! == app);

	Accessible win = app.child_at_index(0)!!;
	assert(win.kind == NODE);
	assert(win.role()!! == FRAME);
	assert(win.name(tmem)!! == "Main");
	assert(win.parent()!! == app);
	assert(win.application()!! == app);
	assert(win.index_in_parent()!! == 0);
	assert(win.child_count()!! == 2);
	assert(@catch(win.child_at_index(5)) == NOT_FOUND);

	Accessible ok = win.child_at_index(0)!!;
	assert(ok.name(tmem)!! == "OK");
	assert(ok.accessible_id(tmem)!! == "ok-button");
	assert(ok.parent()!! == win);
	assert(ok.index_in_parent()!! == 0);
	assert(win.child_at_index(1)!!.index_in_parent()!! == 1);
	assert(ok.hash() == accessible::node(ok.node).hash());
	assert(ok != win);

	List{Accessible} children;
	children.init(tmem);
	win.map_children(&collect_child, &children)!!;
	assert(children.len() == 2 && children[0] == ok && children[1].role()!! == AtspiRole.CHECK_BOX);
	children.clear();
	app.map_children(&collect_child, &children)!!;
	assert(children.len() == 1 && children[0] == win);
}

fn void root_defaults() @test
{
	SimplifiedFixture f;
	f.build(initial_tree());
	defer f.free();
	Accessible app = accessible::root(f.adapter.platform_root());
	assert(app.localized_role_name(tmem)!! == "");
	assert(app.accessible_id(tmem)!! == "");
	assert(app.description(tmem)!! == "");
	assert(app.attributes(tmem)!!.len == 0);
	assert(app.relation_set(tmem)!!.len == 0);
	assert(app.state().is_empty());
	assert(@catch(app.parent()) == NOT_FOUND);
	assert(!app.supports_action()!! && !app.supports_component()!! && !app.supports_document()!!);
	assert(!app.supports_editable_text()!! && !app.supports_hyperlink()!! && !app.supports_image()!!);
	assert(!app.supports_selection()!! && !app.supports_text()!! && !app.supports_value()!!);
	assert(@catch(app.n_actions()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.do_action(0)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.extents(WINDOW)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.accessible_at_point(0, 0, WINDOW)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.document_attributes(tmem)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.uri(tmem, 0)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.image_size()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.selected_child(0)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.text(tmem, 0, 1)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.character_count()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.current_value()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(app.set_current_value(1)) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
}

fn void node_interfaces_forward() @test
{
	TreeUpdate initial = new_update(true);
	initial.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2, (NodeId)3 }));
	Node button = n(BUTTON);
	button.add_action(CLICK);
	button.set_controls({ (NodeId)2 });
	initial.push((NodeId)1, button);
	Node slider = n(SLIDER);
	slider.set_numeric_value(5);
	slider.set_min_numeric_value(0);
	slider.set_max_numeric_value(10);
	initial.push((NodeId)2, slider);
	Node link = n(LINK);
	link.set_url("https://example.com/");
	initial.push((NodeId)3, link);
	SimplifiedFixture f;
	f.build(initial);
	defer f.free();
	Accessible win = accessible::node(f.adapter.platform_node(f.adapter.root_id()));
	Accessible b = win.child_at_index(0)!!;
	Accessible s = win.child_at_index(1)!!;
	Accessible l = win.child_at_index(2)!!;

	assert(b.supports_action()!! && b.n_actions()!! == 1 && b.action_name(0)!! == "click");
	assert(b.do_action(0)!!);
	assert(f.handler.calls == 1 && f.handler.last.action == CLICK && f.handler.last.target_node == (NodeId)1);
	assert(b.layer()!! == WIDGET);

	AccessibleRelation[] relations = b.relation_set(mem)!!;
	defer simplified::free_relations(mem, relations);
	assert(relations.len == 1 && relations[0].relation_type == CONTROLLER_FOR);
	assert(relations[0].targets.len == 1 && relations[0].targets[0] == s);

	assert(s.supports_value()!! && !s.supports_action()!!);
	assert(s.current_value()!! == 5 && s.minimum_value()!! == 0 && s.maximum_value()!! == 10);
	s.set_current_value(7)!!;
	assert(f.handler.calls == 2 && f.handler.last.action == SET_VALUE);
	assert(@catch(s.n_selected_children()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);
	assert(@catch(s.character_count()) == accesskit_atspi_common::UNSUPPORTED_INTERFACE);

	assert(l.supports_hyperlink()!! && l.n_anchors()!! == 1 && l.hyperlink_is_valid()!!);
	assert(l.uri(tmem, 0)!! == "https://example.com/");
	assert(l.hyperlink_object(0)!! == l);
	assert(@catch(l.hyperlink_object(1)) == NOT_FOUND);
	assert(l.hyperlink_start_index()!! == -1 && l.hyperlink_end_index()!! == -1);
}

fn void defunct_after_adapter_free() @test
{
	SimplifiedFixture f;
	f.build(initial_tree());
	Accessible win = accessible::node(f.adapter.platform_node(f.adapter.root_id()));
	Accessible app = accessible::root(f.adapter.platform_root());
	f.adapter.free();
	assert(@catch(win.role()) == accesskit_atspi_common::DEFUNCT);
	assert(@catch(win.parent()) == accesskit_atspi_common::DEFUNCT);
	assert(win.state().contains(State.DEFUNCT));
	assert(app.child_count()!! == 0);
	assert(simplified::cache::new(app.root).items(tmem)!!.len == 1);
	f.app.free();
	f.callback.clear();
	f.callback.events.free();
}

fn void events_in_libatspi_form() @test
{
	SimplifiedFixture f;
	f.build(initial_tree());
	defer f.free();
	f.callback.clear();
	f.adapter.update_window_focus_state(true);
	assert(f.callback.has("window:activate"));
	assert(f.callback.has("object:state-changed:focused"));
	assert(f.callback.has("object:state-changed:active"));
	assert(f.callback.has("object:active-descendant-changed"));
	Accessible app = accessible::root(f.adapter.platform_root());
	Accessible win = accessible::node(f.adapter.platform_node(f.adapter.root_id()));
	foreach (e : f.callback.events)
	{
		if (e.kind == "window:activate")
		{
			assert(e.source == win && e.has_data && e.data.kind == STRING);
		}
		if (e.kind == "object:state-changed:active")
		{
			assert(e.source == win && e.detail1 == 1 && !e.has_data);
		}
		if (e.kind == "object:active-descendant-changed")
		{
			assert(e.source == app && e.data.kind == ACCESSIBLE && e.data.accessible == win);
		}
	}

	f.callback.clear();
	TreeUpdate u = new_update(false);
	Node b = n(BUTTON);
	b.set_label("Renamed");
	u.push((NodeId)1, b);
	f.adapter.update(&u);
	bool renamed = false;
	foreach (e : f.callback.events)
	{
		if (e.kind != "object:property-change:accessible-name") continue;
		assert(e.has_data && e.data.kind == STRING && e.data.string == "Renamed");
		assert(e.source == win.child_at_index(0)!!);
		renamed = true;
	}
	assert(renamed);

	// Equality and ownership of an event made with the heap allocator.
	Event raw = { .kind = OBJECT, .target = accesskit_atspi_common::node_or_root(f.adapter.root_id()),
	              .object = { .kind = PROPERTY_CHANGED, .property = { .kind = NAME, .text = "Renamed" } } };
	SimplifiedEvent a = simplified::event::new(&f.adapter, &raw, mem);
	defer a.free();
	SimplifiedEvent c = simplified::event::new(&f.adapter, &raw, tmem);
	assert(a == c);
	c.detail1 = 1;
	assert(a != c);
}
