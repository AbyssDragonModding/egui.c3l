<*
 Integration test of accesskit_unix over a real D-Bus session bus. Run it under `dbus-run-session` (see README):
 without DBUS_SESSION_BUS_ADDRESS it is skipped.

 The test plays the AT-SPI infrastructure itself on the private session bus: it owns `org.a11y.Bus` (answers
 `org.a11y.Status.IsEnabled` = true and `GetAddress` = the session bus, so the session bus doubles as the
 accessibility bus) and `org.a11y.atspi.Registry` (answers `Socket.Embed`). Then, as an AT-SPI client would, it reads
 the exported tree back over D-Bus (names, roles, children, states, the cache, text, actions) and checks the events.
*>
module accesskit_unix_test @feat(LINUX);
import accesskit, accesskit_consumer, accesskit_atspi_common, accesskit_unix, accesskit_unix::dbus;
import std::io, std::os::env, std::thread, std::time, std::collections::list;

alias DBusMessageIter = dbus::DBusMessageIter;

// ---------------------------------------------------------------------------------------------------------------------
// The application side

struct TestApp (ActivationHandler, ActionHandler, DeactivationHandler)
{
	int activations;
	int actions;
	accesskit::Action last_action;
	NodeId last_target;
	int deactivations;
}

fn TreeUpdate initial_tree(Allocator a)
{
	TreeUpdate u;
	u.init(a);
	u.has_tree = true;
	u.tree = tree_info::new((NodeId)0);
	u.tree.has_toolkit_name = true;
	u.tree.toolkit_name = "egui-test".copy(a);
	u.focus = (NodeId)1;
	Node window = node::new(WINDOW, a);
	window.set_label("Test Window");
	window.set_children({ (NodeId)1, (NodeId)2, (NodeId)3, (NodeId)5, (NodeId)6, (NodeId)9, (NodeId)10, (NodeId)11 });
	u.push((NodeId)0, window);
	Node button = node::new(BUTTON, a);
	button.set_label("OK");
	button.add_action(CLICK);
	button.add_action(FOCUS);
	u.push((NodeId)1, button);
	Node check = node::new(CHECK_BOX, a);
	check.set_label("Check");
	check.set_toggled(TRUE);
	u.push((NodeId)2, check);
	Node input = node::new(TEXT_INPUT, a);
	input.set_label("Input");
	input.set_children({ (NodeId)4 });
	u.push((NodeId)3, input);
	Node run = node::new(TEXT_RUN, a);
	run.set_value("hello");
	run.set_character_lengths({ 1, 1, 1, 1, 1 });
	run.set_word_starts({ 0 });
	u.push((NodeId)4, run);
	// One node per remaining AT-SPI interface: Value, Selection, Hyperlink, Image, Document.
	Node slider = node::new(SLIDER, a);
	slider.set_label("Volume");
	slider.set_numeric_value(5);
	slider.set_min_numeric_value(0);
	slider.set_max_numeric_value(10);
	slider.set_numeric_value_step(1);
	u.push((NodeId)5, slider);
	Node list = node::new(LIST_BOX, a);
	list.set_label("Fruits");
	list.set_children({ (NodeId)7, (NodeId)8 });
	u.push((NodeId)6, list);
	Node apple = node::new(LIST_BOX_OPTION, a);
	apple.set_label("Apple");
	apple.set_selected(true);
	u.push((NodeId)7, apple);
	Node pear = node::new(LIST_BOX_OPTION, a);
	pear.set_label("Pear");
	pear.set_selected(false);
	u.push((NodeId)8, pear);
	Node link = node::new(LINK, a);
	link.set_label("Home");
	link.set_url("https://example.com/");
	u.push((NodeId)9, link);
	Node image = node::new(IMAGE, a);
	image.set_label("Logo");
	image.set_description("A picture");
	image.set_bounds({ 0, 0, 32, 16 });
	u.push((NodeId)10, image);
	Node doc = node::new(ROOT_WEB_AREA, a);
	doc.set_label("Doc");
	u.push((NodeId)11, doc);
	return u;
}

fn TreeUpdate? TestApp.request_initial_tree(&self) @dynamic
{
	self.activations++;
	return initial_tree(mem);
}

fn void TestApp.do_action(&self, ActionRequest* request) @dynamic
{
	self.actions++;
	self.last_action = request.action;
	self.last_target = request.target_node;
}

fn void TestApp.deactivate_accessibility(&self) @dynamic => self.deactivations++;

// ---------------------------------------------------------------------------------------------------------------------
// The AT-SPI infrastructure side (fake org.a11y.Bus + registry)

struct Infra
{
	void* conn;
	String address;
	String app_name;   // the app's unique name, from Embed (owned)
	int embeds;
	List{String} signals;   // "member|kind|text" of the Event.Object signals received (owned)
}

Infra g_infra;

fn void reply_variant_bool(void* conn, void* msg, bool value)
{
	void* reply = dbus::message_new_method_return(msg);
	DBusMessageIter it;
	DBusMessageIter v;
	dbus::message_iter_init_append(reply, &it);
	dbus::open(&it, dbus::TYPE_VARIANT, "b", &v);
	dbus::append_bool(&v, value);
	dbus::close(&it, &v);
	dbus::send_and_unref(conn, reply);
}

fn CInt infra_filter(void* conn, void* msg, void* user)
{
	String member = dbus::view(dbus::message_get_member(msg));
	String iface = dbus::view(dbus::message_get_interface(msg));
	CInt type = dbus::message_get_type(msg);
	if (type == dbus::MESSAGE_TYPE_SIGNAL && iface == "org.a11y.atspi.Event.Object")
	{
		DBusMessageIter it;
		dbus::message_iter_init(msg, &it);
		String kind = dbus::read_string(&it) ?? "";
		(void)dbus::read_int(&it);
		(void)dbus::read_int(&it);
		DBusMessageIter v;
		String text = "";
		if (@ok(dbus::recurse(&it, dbus::TYPE_VARIANT, &v)) && dbus::arg_type(&v) == dbus::TYPE_STRING) text = dbus::read_string(&v) ?? "";
		g_infra.signals.push(string::format(mem, "%s|%s|%s", member, kind, text));
		return dbus::HANDLER_RESULT_HANDLED;
	}
	if (type != dbus::MESSAGE_TYPE_METHOD_CALL) return dbus::HANDLER_RESULT_NOT_YET_HANDLED;
	if (iface == "org.freedesktop.DBus.Properties" && member == "Get"
		&& dbus::view(dbus::message_get_path(msg)) == "/org/a11y/bus")
	{
		reply_variant_bool(conn, msg, true);
		return dbus::HANDLER_RESULT_HANDLED;
	}
	if (iface == "org.a11y.Bus" && member == "GetAddress")
	{
		void* reply = dbus::message_new_method_return(msg);
		DBusMessageIter it;
		dbus::message_iter_init_append(reply, &it);
		dbus::append_string(&it, g_infra.address);
		dbus::send_and_unref(conn, reply);
		return dbus::HANDLER_RESULT_HANDLED;
	}
	if (iface == "org.a11y.atspi.Socket" && member == "Embed")
	{
		g_infra.embeds++;
		DBusMessageIter it;
		dbus::message_iter_init(msg, &it);
		DBusMessageIter s;
		if (@ok(dbus::recurse(&it, dbus::TYPE_STRUCT, &s)))
		{
			String name = dbus::read_string(&s) ?? "";
			g_infra.app_name = name.copy(mem);
		}
		void* reply = dbus::message_new_method_return(msg);
		dbus::message_iter_init_append(reply, &it);
		dbus::append_object_ref(&it, dbus::view(dbus::bus_get_unique_name(conn)), "/org/a11y/atspi/accessible/root");
		dbus::send_and_unref(conn, reply);
		return dbus::HANDLER_RESULT_HANDLED;
	}
	return dbus::HANDLER_RESULT_NOT_YET_HANDLED;
}

<* Read, write and dispatch on the infrastructure connection for up to 20 ms. *>
fn void pump_once()
{
	dbus::connection_read_write(g_infra.conn, 20);
	while (dbus::connection_dispatch(g_infra.conn) == dbus::DISPATCH_DATA_REMAINS) {}
}

<* Pump until `cond()` holds or 5 s passed. *>
macro bool @pump_until(#cond)
{
	Clock start = clock::now();
	while (!#cond)
	{
		if (start.to_now().to_ms() > 5000) return false;
		pump_once();
	}
	return true;
}

<* Call a method of the app (blocking) and return the reply (free with dbus::message_unref). *>
fn void* call(String path, String iface, String method, String args_sig = "", int i0 = 0, int i1 = 0, String s0 = "")
{
	@pool()
	{
		void* msg = dbus::message_new_method_call(g_infra.app_name.zstr_tcopy(), path.zstr_tcopy(), iface.zstr_tcopy(), method.zstr_tcopy());
		DBusMessageIter it;
		dbus::message_iter_init_append(msg, &it);
		int[2] ints = { i0, i1 };
		usz next_int = 0;
		foreach (c : args_sig)
		{
			switch (c)
			{
				case 'i': dbus::append_int(&it, ints[next_int++]);
				case 'u': dbus::append_uint(&it, (uint)ints[next_int++]);
				case 's': dbus::append_string(&it, s0);
				case 'S': dbus::append_string(&it, s0 == "" ? "" : s0); // second string: same
				default: break;
			}
		}
		DBusError err;
		dbus::error_init(&err);
		void* reply = dbus::connection_send_with_reply_and_block(g_infra.conn, msg, 5000, &err);
		dbus::message_unref(msg);
		if (!reply)
		{
			// Return the error as a message-less marker: the caller checks error names via call_error.
			set_last_error(err.name);
			dbus::error_free(&err);
			return null;
		}
		dbus::error_free(&err);
		return reply;
	};
}

String g_last_error;

fn void set_last_error(ZString name)
{
	if (g_last_error.len) g_last_error.free(mem);
	g_last_error = dbus::to_string(mem, name);
}

fn void* get_property(String path, String iface, String name)
{
	@pool()
	{
		void* msg = dbus::message_new_method_call(g_infra.app_name.zstr_tcopy(), path.zstr_tcopy(), "org.freedesktop.DBus.Properties", "Get");
		DBusMessageIter it;
		dbus::message_iter_init_append(msg, &it);
		dbus::append_string(&it, iface);
		dbus::append_string(&it, name);
		DBusError err;
		dbus::error_init(&err);
		void* reply = dbus::connection_send_with_reply_and_block(g_infra.conn, msg, 5000, &err);
		dbus::message_unref(msg);
		if (!reply) set_last_error(err.name);
		dbus::error_free(&err);
		return reply;
	};
}

fn String property_string(Allocator a, String path, String iface, String name)
{
	void* reply = get_property(path, iface, name);
	assert(reply, "Get %s.%s failed: %s", iface, name, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter v;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_VARIANT, &v)!!;
	return dbus::read_string(&v)!!.copy(a);
}

fn int property_int(String path, String iface, String name)
{
	void* reply = get_property(path, iface, name);
	assert(reply, "Get %s.%s failed: %s", iface, name, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter v;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_VARIANT, &v)!!;
	return dbus::read_int(&v)!!;
}

fn uint call_uint(String path, String iface, String method)
{
	void* reply = call(path, iface, method);
	assert(reply, "%s failed: %s", method, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	dbus::message_iter_init(reply, &it);
	return dbus::read_uint(&it)!!;
}

<* The paths of an `a(so)` reply. *>
fn String[] children_of(Allocator a, String path)
{
	void* reply = call(path, "org.a11y.atspi.Accessible", "GetChildren");
	assert(reply, "GetChildren failed: %s", g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter arr;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_ARRAY, &arr)!!;
	List{String} out;
	out.init(a);
	while (dbus::arg_type(&arr) == dbus::TYPE_STRUCT)
	{
		DBusMessageIter s;
		dbus::recurse(&arr, dbus::TYPE_STRUCT, &s)!!;
		(void)dbus::read_string(&s);
		out.push(dbus::read_path(&s)!!.copy(a));
	}
	return out.array_view();
}

fn bool has_signal(String prefix)
{
	foreach (s : g_infra.signals) if (s.starts_with(prefix)) return true;
	return false;
}

// ---------------------------------------------------------------------------------------------------------------------
// One call per AT-SPI interface object (atspi/interfaces/*.rs) through the client

const String A_ACCESSIBLE = "org.a11y.atspi.Accessible";
const String NULL_OBJECT = "/org/a11y/atspi/null";

<* The path of the `(so)` a method returns. *>
fn String call_path(String path, String iface, String method, String args_sig = "", int i0 = 0, Allocator a = tmem)
{
	void* reply = call(path, iface, method, args_sig, i0);
	assert(reply, "%s failed: %s", method, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter s;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_STRUCT, &s)!!;
	(void)dbus::read_string(&s);
	return dbus::read_path(&s)!!.copy(a);
}

<* The path of a `(so)` property. *>
fn String property_path(String path, String iface, String name, Allocator a = tmem)
{
	void* reply = get_property(path, iface, name);
	assert(reply, "Get %s.%s failed: %s", iface, name, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter v;
	DBusMessageIter s;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_VARIANT, &v)!!;
	dbus::recurse(&v, dbus::TYPE_STRUCT, &s)!!;
	(void)dbus::read_string(&s);
	return dbus::read_path(&s)!!.copy(a);
}

fn double property_double(String path, String iface, String name)
{
	void* reply = get_property(path, iface, name);
	assert(reply, "Get %s.%s failed: %s", iface, name, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter v;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_VARIANT, &v)!!;
	return dbus::read_double(&v)!!;
}

<* `Properties.Set` with a double; false (and g_last_error) on failure. *>
fn bool set_property_double(String path, String iface, String name, double value)
{
	@pool()
	{
		void* msg = dbus::message_new_method_call(g_infra.app_name.zstr_tcopy(), path.zstr_tcopy(), "org.freedesktop.DBus.Properties", "Set");
		DBusMessageIter it;
		DBusMessageIter v;
		dbus::message_iter_init_append(msg, &it);
		dbus::append_string(&it, iface);
		dbus::append_string(&it, name);
		dbus::open(&it, dbus::TYPE_VARIANT, "d", &v);
		dbus::append_double(&v, value);
		dbus::close(&it, &v);
		DBusError err;
		dbus::error_init(&err);
		void* reply = dbus::connection_send_with_reply_and_block(g_infra.conn, msg, 5000, &err);
		dbus::message_unref(msg);
		if (!reply) set_last_error(err.name);
		dbus::error_free(&err);
		if (!reply) return false;
		dbus::message_unref(reply);
		return true;
	};
}

fn bool call_bool(String path, String iface, String method, String args_sig = "", int i0 = 0, String s0 = "")
{
	void* reply = call(path, iface, method, args_sig, i0, 0, s0);
	assert(reply, "%s failed: %s", method, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	dbus::message_iter_init(reply, &it);
	return dbus::read_bool(&it)!!;
}

fn String call_string(String path, String iface, String method, String args_sig = "", int i0 = 0, String s0 = "", Allocator a = tmem)
{
	void* reply = call(path, iface, method, args_sig, i0, 0, s0);
	assert(reply, "%s failed: %s", method, g_last_error);
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	dbus::message_iter_init(reply, &it);
	return dbus::read_string(&it)!!.copy(a);
}

<* The call fails with the D-Bus error `name`. *>
macro void @fails_with(#call, String name)
{
	void* reply = #call;
	if (reply) dbus::message_unref(reply);
	assert(!reply, "expected %s", name);
	assert(g_last_error == name, "expected %s, got %s", name, g_last_error);
}

<* The number of elements of the array a method returns first. *>
fn usz reply_array_len(void* reply)
{
	defer dbus::message_unref(reply);
	DBusMessageIter it;
	DBusMessageIter arr;
	dbus::message_iter_init(reply, &it);
	dbus::recurse(&it, dbus::TYPE_ARRAY, &arr)!!;
	usz n = 0;
	while (dbus::arg_type(&arr) != dbus::TYPE_INVALID)
	{
		n++;
		dbus::message_iter_next(&arr);
	}
	return n;
}

fn void check_each_interface(TestApp* app, String root, String window, String[] children)
{
	String button = children[0];
	String input = children[2];
	String slider = children[3];
	String list = children[4];
	String link = children[5];
	String image = children[6];
	String doc = children[7];

	// Accessible (NodeAccessibleInterface, RootAccessibleInterface).
	assert(call_path(window, A_ACCESSIBLE, "GetChildAtIndex", "i", 3) == slider);
	assert(call_path(window, A_ACCESSIBLE, "GetChildAtIndex", "i", 99) == NULL_OBJECT);
	@fails_with(call(window, A_ACCESSIBLE, "GetChildAtIndex", "i", -1), "org.freedesktop.DBus.Error.InvalidArgs");
	assert(call_path(root, A_ACCESSIBLE, "GetChildAtIndex", "i", 0) == window);
	assert(call_path(slider, A_ACCESSIBLE, "GetApplication") == root);
	assert(property_path(slider, A_ACCESSIBLE, "Parent") == window);
	assert(property_path(window, A_ACCESSIBLE, "Parent") == root);
	assert(property_path(root, A_ACCESSIBLE, "Parent") == "/org/a11y/atspi/accessible/root");   // the fake desktop
	String ifaces = call_string(slider, "org.freedesktop.DBus.Introspectable", "Introspect");
	assert(ifaces.contains("org.a11y.atspi.Value") && ifaces.contains(A_ACCESSIBLE) && !ifaces.contains("org.a11y.atspi.Text"));
	usz n_ifaces = reply_array_len(call(slider, A_ACCESSIBLE, "GetInterfaces"));
	assert(n_ifaces == 2);   // Accessible, Value (no bounds: no Component)
	assert(reply_array_len(call(button, A_ACCESSIBLE, "GetRelationSet")) == 0);
	assert(reply_array_len(call(button, "org.freedesktop.DBus.Properties", "GetAll", "s", 0, 0, A_ACCESSIBLE)) == 6);
	@fails_with(call(button, A_ACCESSIBLE, "GetRoleName"), "org.freedesktop.DBus.Error.UnknownMethod");   // not in Rust
	assert(call_string(button, A_ACCESSIBLE, "GetLocalizedRoleName") == "");   // no role description

	// Action.
	int n_actions = property_int(button, "org.a11y.atspi.Action", "NActions");
	assert(n_actions >= 1);
	assert(call_string(button, "org.a11y.atspi.Action", "GetName", "i", 0) == "click");
	assert(reply_array_len(call(button, "org.a11y.atspi.Action", "GetActions")) == (usz)n_actions);

	// Component.
	assert(call_uint(image, "org.a11y.atspi.Component", "GetLayer") == Layer.WIDGET.ordinal);

	// Value: the properties; setting CurrentValue is a SetValue action.
	assert(property_double(slider, "org.a11y.atspi.Value", "CurrentValue") == 5);
	assert(property_double(slider, "org.a11y.atspi.Value", "MaximumValue") == 10);
	assert(property_double(slider, "org.a11y.atspi.Value", "MinimumIncrement") == 1);
	int actions = app.actions;
	assert(set_property_double(slider, "org.a11y.atspi.Value", "CurrentValue", 7), "Set failed: %s", g_last_error);
	assert(app.actions == actions + 1 && app.last_action == SET_VALUE && app.last_target == (NodeId)5);
	assert(!set_property_double(slider, "org.a11y.atspi.Value", "MaximumValue", 3));
	assert(g_last_error == "org.freedesktop.DBus.Error.PropertyReadOnly", "got %s", g_last_error);

	// Selection.
	String[] options = children_of(tmem, list);
	assert(options.len == 2);
	assert(property_int(list, "org.a11y.atspi.Selection", "NSelectedChildren") == 1);
	assert(call_path(list, "org.a11y.atspi.Selection", "GetSelectedChild", "i", 0) == options[0]);
	assert(call_bool(list, "org.a11y.atspi.Selection", "IsChildSelected", "i", 0));
	assert(!call_bool(list, "org.a11y.atspi.Selection", "IsChildSelected", "i", 1));
	assert(!call_bool(list, "org.a11y.atspi.Selection", "SelectAll"));
	@fails_with(call(list, "org.a11y.atspi.Selection", "GetSelectedChild", "i", -1), "org.freedesktop.DBus.Error.InvalidArgs");

	// Text.
	void* reply = call(input, "org.a11y.atspi.Text", "GetStringAtOffset", "iu", 0, 0);   // granularity CHAR
	assert(reply, "GetStringAtOffset failed: %s", g_last_error);
	DBusMessageIter it;
	dbus::message_iter_init(reply, &it);
	assert(dbus::read_string(&it)!! == "h");
	dbus::message_unref(reply);

	// EditableText: SetTextContents is a SetValue action; the rest is NotSupported.
	actions = app.actions;
	assert(call_bool(input, "org.a11y.atspi.EditableText", "SetTextContents", "s", 0, "world"));
	assert(app.actions == actions + 1 && app.last_action == SET_VALUE && app.last_target == (NodeId)3);
	@fails_with(call(input, "org.a11y.atspi.EditableText", "PasteText", "i", 0), "org.freedesktop.DBus.Error.NotSupported");

	// Document.
	reply = call(doc, "org.a11y.atspi.Document", "GetAttributes");
	assert(reply, "GetAttributes failed: %s", g_last_error);
	dbus::message_unref(reply);
	@fails_with(get_property(doc, "org.a11y.atspi.Document", "CurrentPageNumber"), "org.freedesktop.DBus.Error.NotSupported");
	@fails_with(call(doc, "org.a11y.atspi.Document", "GetLocale"), "org.freedesktop.DBus.Error.NotSupported");

	// Hyperlink.
	assert(call_string(link, "org.a11y.atspi.Hyperlink", "GetURI", "i", 0) == "https://example.com/");
	assert(property_int(link, "org.a11y.atspi.Hyperlink", "NAnchors") == 1);
	assert(call_path(link, "org.a11y.atspi.Hyperlink", "GetObject", "i", 0) == link);
	assert(call_bool(link, "org.a11y.atspi.Hyperlink", "IsValid"));

	// Image.
	assert(property_string(tmem, image, "org.a11y.atspi.Image", "ImageDescription") == "A picture");
	@fails_with(get_property(image, "org.a11y.atspi.Image", "ImageLocale"), "org.freedesktop.DBus.Error.NotSupported");
	reply = call(image, "org.a11y.atspi.Image", "GetImageSize");
	assert(reply, "GetImageSize failed: %s", g_last_error);
	dbus::message_iter_init(reply, &it);
	int w = dbus::read_int(&it)!!;
	int h = dbus::read_int(&it)!!;
	dbus::message_unref(reply);
	io::printfn("image size: %dx%d", w, h);
	assert(w == 32 && h == 16);

	// Cache (GetItems is checked by the caller) has no properties; an interface the object lacks is UnknownInterface.
	assert(reply_array_len(call("/org/a11y/atspi/cache", "org.freedesktop.DBus.Properties", "GetAll", "s", 0, 0, "org.a11y.atspi.Cache")) == 0);
	@fails_with(call(image, "org.a11y.atspi.Value", "GetFoo"), "org.freedesktop.DBus.Error.UnknownInterface");
}

// ---------------------------------------------------------------------------------------------------------------------
// cache.rs `tests` (CacheInterface without D-Bus)

struct NoOpCallback (AdapterCallback)
{
	int unused;
}

fn void NoOpCallback.register_interfaces(&self, accesskit_atspi_common::Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void NoOpCallback.unregister_interfaces(&self, accesskit_atspi_common::Adapter* adapter, FullNodeId id, InterfaceSet interfaces) @dynamic {}
fn void NoOpCallback.emit_event(&self, accesskit_atspi_common::Adapter* adapter, accesskit_atspi_common::Event* event) @dynamic {}

struct NoOpActionHandler (ActionHandler)
{
	int unused;
}

fn void NoOpActionHandler.do_action(&self, ActionRequest* request) @dynamic {}

const String BUS_NAME = ":1.0";

fn Node with_children(Role role, NodeId[] children)
{
	Node node = node::new(role, tmem);
	node.set_children(children);
	return node;
}

fn TreeUpdate window_with_button()
{
	TreeUpdate u;
	u.init(tmem);
	u.has_tree = true;
	u.tree = tree_info::new((NodeId)0);
	u.focus = (NodeId)0;
	u.push((NodeId)0, with_children(WINDOW, { (NodeId)1 }));
	u.push((NodeId)1, node::new(BUTTON, tmem));
	return u;
}

fn OwnedObjectAddress root_ref() => accesskit_unix::object_ref(BUS_NAME, accesskit_unix::OBJECT_ROOT);
fn OwnedObjectAddress desktop_ref() => owned_object_address::new(":1.1", "/org/a11y/atspi/accessible/root");

<* Rust: `root_for` + `cache` (one adapter on its own app context). *>
struct CacheFixture
{
	AppContext app;
	NoOpCallback callback;
	NoOpActionHandler handler;
	accesskit_atspi_common::Adapter adapter;
	OwnedObjectAddress desktop;
}

fn void CacheFixture.build(&self, TreeUpdate update)
{
	self.app = app_context::new("", tmem);
	self.adapter = accesskit_atspi_common::adapter::new(&self.app, &self.callback, &update, false, {}, &self.handler, tmem);
	self.desktop = desktop_ref();
}

fn CacheInterface CacheFixture.cache(&self) => cache_interface::new(BUS_NAME, self.adapter.platform_root(), &self.desktop);

fn void CacheFixture.free(&self)
{
	self.adapter.free();
	self.app.free();
}

fn void get_items_prepends_application_root() @test
{
	@pool()
	{
		CacheFixture f;
		f.build(window_with_button());
		defer f.free();
		CacheItem[] items = f.cache().items()!!;
		assert(items.len == 3, "expected application root, window, and button");
		CacheItem app = items[0];
		assert(app.object == root_ref());
		assert(app.app == root_ref());
		assert(app.parent == desktop_ref());
		assert(app.index == -1);
		assert(app.children == 1);
		assert(app.role == AtspiRole.APPLICATION);
		assert(app.ifaces.contains(APPLICATION));
	};
}

fn void top_window_parent_is_application_root() @test
{
	@pool()
	{
		CacheFixture f;
		f.build(window_with_button());
		defer f.free();
		CacheItem[] items = f.cache().items()!!;
		assert(items.len == 3, "expected application root, window, and button");
		CacheItem window = items[1];
		assert(window.parent == root_ref());
		assert(window.index == 0);
		assert(window.object.path.starts_with("/org/a11y/atspi/accessible/"));
		assert(window.object.bus_name == BUS_NAME);
	};
}

fn void filtered_child_excluded_from_items_and_counts() @test
{
	@pool()
	{
		Node hidden = node::new(BUTTON, tmem);
		hidden.set_hidden();
		TreeUpdate u;
		u.init(tmem);
		u.has_tree = true;
		u.tree = tree_info::new((NodeId)0);
		u.focus = (NodeId)0;
		u.push((NodeId)0, with_children(WINDOW, { (NodeId)1, (NodeId)2 }));
		u.push((NodeId)1, node::new(BUTTON, tmem));
		u.push((NodeId)2, hidden);
		CacheFixture f;
		f.build(u);
		defer f.free();
		CacheItem[] items = f.cache().items()!!;
		assert(items.len == 3, "expected application root, window, and visible button only");
		assert(items[0].children == 1);
		assert(items[1].children == 1);
	};
}

fn void object_ref_encodes_bus_name_and_node_path() @test
{
	@pool()
	{
		CacheFixture f;
		f.build(window_with_button());
		defer f.free();
		AdapterNodeId child = f.adapter.platform_root().child_id_at_index(0)!!;
		ObjectId id = accesskit_unix::object_node(child.adapter_id, child.node);
		OwnedObjectAddress reference = accesskit_unix::object_ref(BUS_NAME, id);
		assert(reference.bus_name == BUS_NAME);
		assert(reference.path == id.path(tmem));
	};
}

fn void multi_adapter_windows_have_distinct_indices() @test
{
	@pool()
	{
		AppContext app = app_context::new("", tmem);
		NoOpCallback callback;
		NoOpActionHandler handler;
		TreeUpdate u0 = window_with_button();
		TreeUpdate u1 = window_with_button();
		accesskit_atspi_common::Adapter a0 = accesskit_atspi_common::adapter::new(&app, &callback, &u0, false, {}, &handler, tmem);
		accesskit_atspi_common::Adapter a1 = accesskit_atspi_common::adapter::new(&app, &callback, &u1, false, {}, &handler, tmem);
		defer
		{
			a0.free();
			a1.free();
			app.free();
		}
		CacheInterface iface = cache_interface::new(BUS_NAME, platform_root::new(&app), null);
		CacheItem[] items = iface.items()!!;
		assert(items[0].children == 2);
		List{int} window_indices;
		window_indices.init(tmem);
		foreach (item : items)
		{
			if (item.parent == root_ref()) window_indices.push(item.index);
		}
		assert(window_indices.len() == 2);
		int lo = window_indices[0] < window_indices[1] ? window_indices[0] : window_indices[1];
		int hi = window_indices[0] < window_indices[1] ? window_indices[1] : window_indices[0];
		assert(lo == 0 && hi == 1);
		// Without a desktop (Embed not answered yet) the root's parent is the null address.
		assert(items[0].parent.path == "/org/a11y/atspi/null");
	};
}

fn void exported_tree_is_readable_over_dbus() @test
{
	String? address = env::tget_var("DBUS_SESSION_BUS_ADDRESS");
	if (catch address)
	{
		io::printn("(skipped: no DBUS_SESSION_BUS_ADDRESS; run under dbus-run-session)");
		return;
	}
	if (!address.len) return;
	dbus::load()!!;
	g_infra = { .address = address.copy(mem) };
	g_infra.signals.init(mem);
	g_infra.conn = dbus::open_bus(address)!!;
	dbus::connection_add_filter(g_infra.conn, &infra_filter, null, null);
	assert(dbus::bus_request_name(g_infra.conn, "org.a11y.Bus", dbus::NAME_FLAG_DO_NOT_QUEUE, null) == dbus::REQUEST_NAME_REPLY_PRIMARY_OWNER);
	assert(dbus::bus_request_name(g_infra.conn, "org.a11y.atspi.Registry", dbus::NAME_FLAG_DO_NOT_QUEUE, null) == dbus::REQUEST_NAME_REPLY_PRIMARY_OWNER);
	dbus::bus_add_match(g_infra.conn, "type='signal',interface='org.a11y.atspi.Event.Object'", null);

	TestApp app;
	accesskit_unix::Adapter adapter = accesskit_unix::adapter::new(&app, &app, &app);
	adapter.set_root_window_bounds({ 10, 20, 410, 320 }, { 12, 50, 408, 318 });
	adapter.update_window_focus_state(true);

	// The adapter finds the bus, connects, embeds itself and asks for its tree.
	assert(@pump_until(g_infra.embeds == 1 && adapter.is_active()), "the adapter did not embed itself");
	assert(app.activations == 1);
	io::printfn("embedded as %s", g_infra.app_name);

	// The application root.
	String root = "/org/a11y/atspi/accessible/root";
	@pool()
	{
		assert(call_uint(root, "org.a11y.atspi.Accessible", "GetRole") == AtspiRole.APPLICATION.to_u32());
		String app_name = property_string(tmem, root, "org.a11y.atspi.Accessible", "Name");
		io::printfn("application name: %s", app_name);
		assert(app_name.len > 0);
		assert(property_string(tmem, root, "org.a11y.atspi.Application", "ToolkitName") == "egui-test");
		assert(property_int(root, "org.a11y.atspi.Accessible", "ChildCount") == 1);
		String[] windows = children_of(tmem, root);
		assert(windows.len == 1);
		String window = windows[0];
		io::printfn("window: %s", window);

		// The window and its children: names and roles read back over D-Bus.
		assert(call_uint(window, "org.a11y.atspi.Accessible", "GetRole") == AtspiRole.FRAME.to_u32());
		assert(property_string(tmem, window, "org.a11y.atspi.Accessible", "Name") == "Test Window");
		String[] children = children_of(tmem, window);
		assert(children.len == 8);
		String[8] names = { "OK", "Check", "Input", "Volume", "Fruits", "Home", "Logo", "Doc" };
		AtspiRole[8] roles = { AtspiRole.BUTTON, AtspiRole.CHECK_BOX, AtspiRole.ENTRY, AtspiRole.SLIDER, AtspiRole.LIST_BOX,
		                       AtspiRole.LINK, AtspiRole.IMAGE, AtspiRole.DOCUMENT_WEB };
		foreach (i, child : children)
		{
			String name = property_string(tmem, child, "org.a11y.atspi.Accessible", "Name");
			uint role = call_uint(child, "org.a11y.atspi.Accessible", "GetRole");
			io::printfn("  %s: name=%s role=%d", child, name, role);
			assert(name == names[i]);
			assert(role == roles[i].to_u32());
		}

		// States: the check box is checked.
		void* reply = call(children[1], "org.a11y.atspi.Accessible", "GetState");
		assert(reply);
		DBusMessageIter it;
		DBusMessageIter arr;
		dbus::message_iter_init(reply, &it);
		dbus::recurse(&it, dbus::TYPE_ARRAY, &arr)!!;
		uint low = dbus::read_uint(&arr)!!;
		dbus::message_unref(reply);
		assert(low & (1u << State.CHECKED.ordinal));

		// Text of the input.
		assert(property_int(children[2], "org.a11y.atspi.Text", "CharacterCount") == 5);
		reply = call(children[2], "org.a11y.atspi.Text", "GetText", "ii", 0, -1);
		assert(reply, "GetText failed: %s", g_last_error);
		dbus::message_iter_init(reply, &it);
		assert(dbus::read_string(&it)!! == "hello");
		dbus::message_unref(reply);

		// A node without the interface answers UnknownInterface; a bad path UnknownObject.
		assert(!call(children[1], "org.a11y.atspi.Text", "GetText", "ii", 0, -1));
		assert(g_last_error == "org.freedesktop.DBus.Error.UnknownInterface", "got %s", g_last_error);
		assert(!call("/org/a11y/atspi/accessible/9999/1", "org.a11y.atspi.Accessible", "GetRole"));
		assert(g_last_error == "org.freedesktop.DBus.Error.UnknownObject", "got %s", g_last_error);

		// The cache holds the application, the window, its 8 children and the 2 options (the text run is filtered out).
		reply = call("/org/a11y/atspi/cache", "org.a11y.atspi.Cache", "GetItems");
		assert(reply, "GetItems failed: %s", g_last_error);
		dbus::message_iter_init(reply, &it);
		dbus::recurse(&it, dbus::TYPE_ARRAY, &arr)!!;
		int items = 0;
		while (dbus::arg_type(&arr) == dbus::TYPE_STRUCT)
		{
			DBusMessageIter s;
			dbus::recurse(&arr, dbus::TYPE_STRUCT, &s)!!;
			items++;
		}
		dbus::message_unref(reply);
		io::printfn("cache items: %d", items);
		assert(items == 12);

		// Actions are routed to the action handler.
		reply = call(children[0], "org.a11y.atspi.Action", "DoAction", "i", 0);
		assert(reply, "DoAction failed: %s", g_last_error);
		dbus::message_iter_init(reply, &it);
		assert(dbus::read_bool(&it)!!);
		dbus::message_unref(reply);
		assert(app.actions == 1 && app.last_action == CLICK && app.last_target == (NodeId)1);

		// Extents in screen coordinates include the window's inner origin.
		reply = call(window, "org.a11y.atspi.Component", "GetExtents", "u", 0);
		assert(reply, "GetExtents failed: %s", g_last_error);
		dbus::message_unref(reply);

		check_each_interface(&app, root, window, children);
	};

	// Tree updates become signals.
	TreeUpdate u;
	u.init(mem);
	Node button = node::new(BUTTON, mem);
	button.set_label("Renamed");
	button.add_action(CLICK);
	u.push((NodeId)1, button);
	u.focus = (NodeId)1;
	adapter.update_if_active(&u);
	u.free();
	assert(@pump_until(has_signal("PropertyChange|accessible-name|Renamed")), "no PropertyChange signal");
	foreach (s : g_infra.signals) io::printfn("signal: %s", s);

	adapter.free();
	assert(app.deactivations == 0);
	foreach (s : g_infra.signals) s.free(mem);
	g_infra.signals.free();
	g_infra.app_name.free(mem);
	g_infra.address.free(mem);
	if (g_last_error.len) g_last_error.free(mem);
	g_last_error = "";
	dbus::close_connection(g_infra.conn);
}
