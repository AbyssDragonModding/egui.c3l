<*
 Tests of accesskit_windows (the UI Automation adapter), ported from the Rust crate's tests/simple.rs and
 tests/subclassed.rs, plus C3 additions (marked as such) that go through more of the providers.

 Like the Rust tests, every test makes a real (hidden) window on its own thread, which pumps its messages, and talks
 to it as a UIA client (IUIAutomation from UIAutomationCore) from the test thread: ElementFromHandle, the control view
 walker, element properties and control patterns. Nothing is shown, and no mouse or keyboard input is synthesized.

 Not ported:
 - simple.rs `focus` shows and focuses the window and waits for the focus event; here (`focus_without_showing`) the
   window stays hidden and its focus is set through `Adapter.update_window_focus_state`, then the focus properties
   are read back.
 - subclassed.rs `has_native_uia` with winit: the subclassing adapter is installed on a plain Win32 window instead.
 - The StringBuffer / WideString unit tests of util.rs: the C3 port uses `tmem` instead of that buffer.
*>
module accesskit_windows_test @feat(WIN32);
import accesskit, accesskit_consumer, accesskit_windows, accesskit_windows::ffi, std::thread, std::atomic, std::io;

// ---------------------------------------------------------------------------------------------------------------------
// Win32 bits the tests need for their own window

struct WndClassExW
{
	uint cb_size;
	uint style;
	ffi::WndProc wnd_proc;
	int cls_extra;
	int wnd_extra;
	void* instance;
	void* icon;
	void* cursor;
	void* background;
	Char16* menu_name;
	Char16* class_name;
	void* icon_small;
}

struct Msg
{
	ffi::Hwnd hwnd;
	uint message;
	uptr wparam;
	iptr lparam;
	uint time;
	int x;
	int y;
	uint private;
}

extern fn ushort register_class_ex_w(WndClassExW* wc) @cname("RegisterClassExW");
extern fn ffi::Hwnd create_window_ex_w(uint ex_style, Char16* class_name, Char16* title, uint style, int x, int y,
	int w, int h, ffi::Hwnd parent, void* menu, void* instance, void* param) @cname("CreateWindowExW");
extern fn int destroy_window(ffi::Hwnd hwnd) @cname("DestroyWindow");
extern fn int get_message_w(Msg* msg, ffi::Hwnd hwnd, uint min, uint max) @cname("GetMessageW");
extern fn int translate_message(Msg* msg) @cname("TranslateMessage");
extern fn iptr dispatch_message_w(Msg* msg) @cname("DispatchMessageW");
extern fn iptr send_message_w(ffi::Hwnd hwnd, uint msg, uptr wparam, iptr lparam) @cname("SendMessageW");
extern fn void post_quit_message(int code) @cname("PostQuitMessage");
extern fn void* get_module_handle_w(Char16* name) @cname("GetModuleHandleW");
extern fn void sleep_ms(uint ms) @cname("Sleep");

const uint WS_OVERLAPPEDWINDOW = 0x00CF0000;
const int CW_USEDEFAULT = (int)0x80000000;
const uint WM_DESTROY = 0x0002;
const uint WM_CLOSE = 0x0010;
const uint WM_APP_UPDATE = 0x8000 + 1;
const uint WM_APP_FOCUS = 0x8000 + 2;

// ---------------------------------------------------------------------------------------------------------------------
// Trees (Rust: `get_initial_state` of simple.rs)

const String WINDOW_TITLE = "Simple test";

const NodeId WINDOW_ID = (NodeId)0;
const NodeId BUTTON_1_ID = (NodeId)1;
const NodeId BUTTON_2_ID = (NodeId)2;
const NodeId CHECK_BOX_ID = (NodeId)3; // C3 addition
const NodeId SLIDER_ID = (NodeId)4; // C3 addition
const NodeId TEXT_INPUT_ID = (NodeId)5; // C3 addition
const NodeId TEXT_RUN_ID = (NodeId)6; // C3 addition

fn Node make_button(String label)
{
	Node node = node::new(BUTTON, mem);
	node.set_label(label);
	node.add_action(FOCUS);
	return node;
}

<* Rust: `get_initial_state` (allocated with `mem`: the adapter frees the initial tree it is given). *>
fn TreeUpdate get_initial_state(String button_1_label = "Button 1")
{
	TreeUpdate u;
	u.init(mem);
	Node root = node::new(WINDOW, mem);
	root.set_children({ BUTTON_1_ID, BUTTON_2_ID });
	u.push(WINDOW_ID, root);
	u.push(BUTTON_1_ID, make_button(button_1_label));
	u.push(BUTTON_2_ID, make_button("Button 2"));
	u.has_tree = true;
	u.tree = tree_info::new(WINDOW_ID);
	u.tree_id = tree_id::ROOT;
	u.focus = BUTTON_1_ID;
	return u;
}

<* C3 addition: a tree with widgets that have control patterns. *>
fn TreeUpdate get_widgets_state()
{
	TreeUpdate u = get_initial_state();
	u.nodes[0].node.set_children({ BUTTON_1_ID, BUTTON_2_ID, CHECK_BOX_ID, SLIDER_ID, TEXT_INPUT_ID });
	u.nodes[1].node.add_action(CLICK);

	Node check_box = node::new(CHECK_BOX, mem);
	check_box.set_label("Check me");
	check_box.add_action(CLICK);
	check_box.set_toggled(TRUE);
	u.push(CHECK_BOX_ID, check_box);

	Node slider = node::new(SLIDER, mem);
	slider.set_label("Volume");
	slider.set_numeric_value(42.0);
	slider.set_min_numeric_value(0.0);
	slider.set_max_numeric_value(100.0);
	slider.add_action(SET_VALUE);
	u.push(SLIDER_ID, slider);

	Node input = node::new(TEXT_INPUT, mem);
	input.set_label("Name");
	input.add_action(FOCUS);
	input.set_children({ TEXT_RUN_ID });
	u.push(TEXT_INPUT_ID, input);

	Node run = node::new(TEXT_RUN, mem);
	run.set_value("hello");
	run.set_character_lengths({ 1, 1, 1, 1, 1 });
	u.push(TEXT_RUN_ID, run);
	return u;
}

// ---------------------------------------------------------------------------------------------------------------------
// Handlers

<* Rust: `SimpleActivationHandler` (and, with `give_tree` false, an app that sends its tree later). *>
struct TestActivationHandler (accesskit::ActivationHandler)
{
	bool give_tree;
	bool widgets;
	int requests;
}

fn TreeUpdate? TestActivationHandler.request_initial_tree(&self) @dynamic
{
	self.requests++;
	if (!self.give_tree) return accesskit::NOT_SET~;
	return self.widgets ? get_widgets_state() : get_initial_state();
}

<* Records the requests (Rust: `NullActionHandler`, which ignores them). Called on UIA's threads. *>
struct TestActionHandler (accesskit::ActionHandler)
{
	Mutex lock;
	int count;
	int clicks;
	Action last_action;
	NodeId last_target;
	bool has_data;
	double numeric;
}

fn void TestActionHandler.do_action(&self, ActionRequest* request) @dynamic
{
	self.lock.lock();
	self.count++;
	if (request.action == CLICK) self.clicks++;
	self.last_action = request.action;
	self.last_target = request.target_node;
	self.has_data = request.has_data;
	if (request.has_data && request.data.kind == NUMERIC_VALUE) self.numeric = request.data.numeric_value;
	self.lock.unlock();
}

<* Has a CLICK arrived? *>
fn bool TestActionHandler.received(&self)
{
	self.lock.lock();
	defer self.lock.unlock();
	return self.clicks > 0;
}

// ---------------------------------------------------------------------------------------------------------------------
// The window thread (Rust: tests/mod.rs `scope`)

enum AdapterKind : char
{
	DIRECT,
	SUBCLASSED,
}

<* A hidden window with an adapter, running on its own thread. *>
struct Scope
{
	AdapterKind kind;
	TestActivationHandler activation;
	TestActionHandler actions;
	Thread thread;
	Atomic{int} ready;
	ffi::Hwnd hwnd;
	Adapter adapter;
	SubclassingAdapter* subclassed;
	TreeUpdate* pending_update;
	int raised_events;
	ffi::IUnknown* uia;
	bool com_initialized;
}

Scope* g_scope @local;
bool g_class_registered @local;
const Char16[*] CLASS_NAME = { 'A', 'K', 'T', 'e', 's', 't', 0 };

fn iptr test_wnd_proc(ffi::Hwnd hwnd, uint msg, uptr wparam, iptr lparam) @local
{
	Scope* s = g_scope;
	switch (msg)
	{
		case ffi::WM_GETOBJECT:
			if (s && s.kind == DIRECT)
			{
				if (try result = s.adapter.handle_wm_getobject(wparam, lparam, &s.activation)) return result.into_lresult();
			}
		case WM_APP_UPDATE:
			QueuedEvents? events = s.kind == DIRECT ? s.adapter.update_if_active(s.pending_update) : s.subclassed.update_if_active(s.pending_update);
			if (try events)
			{
				s.raised_events = (int)events.len();
				events.raise();
			}
			return 0;
		case WM_APP_FOCUS:
			if (s.kind == DIRECT)
			{
				if (try events = s.adapter.update_window_focus_state(wparam != 0)) events.raise();
			}
			return 0;
		case WM_CLOSE:
			destroy_window(hwnd);
			return 0;
		case WM_DESTROY:
			post_quit_message(0);
			return 0;
	}
	return ffi::def_window_proc_w(hwnd, msg, wparam, lparam);
}

fn ffi::Hwnd create_test_window()
{
	void* instance = get_module_handle_w(null);
	if (!g_class_registered)
	{
		WndClassExW wc = { .cb_size = WndClassExW::size, .wnd_proc = &test_wnd_proc, .instance = instance, .class_name = &CLASS_NAME };
		register_class_ex_w(&wc);
		g_class_registered = true;
	}
	@pool()
	{
		return create_window_ex_w(0, &CLASS_NAME, WINDOW_TITLE.to_temp_wstring()!!, WS_OVERLAPPEDWINDOW,
			CW_USEDEFAULT, CW_USEDEFAULT, 400, 300, null, null, instance, null);
	};
}

fn int window_thread(void* arg) @local
{
	Scope* s = arg;
	@pool_init(mem, 64 * 1024)
	{
		run_window(s);
	};
	return 0;
}

fn void run_window(Scope* s) @local
{
	s.hwnd = create_test_window();
	switch (s.kind)
	{
		case DIRECT:
			s.adapter = adapter::new(s.hwnd, false, &s.actions);
		case SUBCLASSED:
			s.subclassed = subclassing_adapter::new(s.hwnd, &s.activation, &s.actions)!!;
	}
	s.ready.store(1);
	Msg msg;
	while (get_message_w(&msg, null, 0, 0) > 0)
	{
		translate_message(&msg);
		dispatch_message_w(&msg);
	}
	switch (s.kind)
	{
		case DIRECT: s.adapter.free();
		case SUBCLASSED: if (s.subclassed) s.subclassed.free();
	}
}

<* Start the window thread and the UIA client (Rust: `scope`). *>
fn void Scope.start(&self, AdapterKind kind, bool give_tree = true, bool widgets = false)
{
	*self = { .kind = kind, .activation = { .give_tree = give_tree, .widgets = widgets } };
	self.actions.lock.init()!!;
	g_scope = self;
	self.thread.create(&window_thread, self)!!;
	while (!self.ready.load()) sleep_ms(1);
	int hr = ffi::co_initialize_ex(null, ffi::COINIT_MULTITHREADED);
	self.com_initialized = hr >= 0;
	void* uia;
	hr = ffi::co_create_instance(&ffi::CLSID_CUIAUTOMATION8, null, ffi::CLSCTX_INPROC_SERVER, &ffi::IID_IUIAUTOMATION, &uia);
	assert(hr == ffi::S_OK && uia, "CoCreateInstance(CUIAutomation8) failed: %x", hr);
	self.uia = uia;
}

<* Close the window, join its thread, release the client. *>
fn void Scope.finish(&self)
{
	if (self.uia) self.uia.release();
	send_message_w(self.hwnd, WM_CLOSE, 0, 0);
	(void)self.thread.join();
	self.actions.lock.destroy();
	if (self.com_initialized) ffi::co_uninitialize();
	g_scope = null;
}

<* Apply `update` on the window thread (it stays the caller's). *>
fn void Scope.update(&self, TreeUpdate* update)
{
	self.pending_update = update;
	send_message_w(self.hwnd, WM_APP_UPDATE, 0, 0);
	self.pending_update = null;
}

// ---------------------------------------------------------------------------------------------------------------------
// UIA client helpers

macro @vt(p, $Vtbl) => (*($Vtbl**)p);

fn void release(void* p)
{
	if (p) ((ffi::IUnknown*)p).release();
}

fn void* Scope.root_element(&self)
{
	void* el;
	int hr = @vt(self.uia, ffi::IUIAutomationVtbl).element_from_handle(self.uia, self.hwnd, &el);
	assert(hr == ffi::S_OK && el, "ElementFromHandle failed: %x", hr);
	return el;
}

fn void* Scope.walker(&self)
{
	void* walker;
	int hr = @vt(self.uia, ffi::IUIAutomationVtbl).get_control_view_walker(self.uia, &walker);
	assert(hr == ffi::S_OK && walker);
	return walker;
}

fn bool Scope.same(&self, void* a, void* b)
{
	int same;
	int hr = @vt(self.uia, ffi::IUIAutomationVtbl).compare_elements(self.uia, a, b, &same);
	assert(hr == ffi::S_OK);
	return same != 0;
}

<* The element's name (in `tmem`). *>
fn String name(void* el)
{
	ffi::Bstr b;
	int hr = @vt(el, ffi::IUIAutomationElementVtbl).get_current_name(el, &b);
	assert(hr == ffi::S_OK);
	String s = accesskit_windows::string_from_bstr(b, tmem);
	ffi::sys_free_string(b);
	return s;
}

fn int control_type(void* el)
{
	int t;
	int hr = @vt(el, ffi::IUIAutomationElementVtbl).get_current_control_type(el, &t);
	assert(hr == ffi::S_OK);
	return t;
}

fn bool bool_property(void* el, int index)
{
	int value;
	ffi::IUIAutomationElementVtbl* vt = @vt(el, ffi::IUIAutomationElementVtbl);
	int hr;
	switch (index)
	{
		case 26: hr = vt.get_current_has_keyboard_focus(el, &value);
		case 27: hr = vt.get_current_is_keyboard_focusable(el, &value);
		case 28: hr = vt.get_current_is_enabled(el, &value);
		default: unreachable();
	}
	assert(hr == ffi::S_OK);
	return value != 0;
}

fn bool is_named(void* el, int expected_type, String expected_name)
{
	@pool()
	{
		return control_type(el) == expected_type && name(el) == expected_name;
	};
}

fn bool is_button_1(void* el) => is_named(el, ffi::UIA_BUTTON_CONTROL_TYPE_ID, "Button 1");
fn bool is_button_2(void* el) => is_named(el, ffi::UIA_BUTTON_CONTROL_TYPE_ID, "Button 2");

<* Walk from the first (or last) child of `parent` until `pred` matches (a new reference, or null). *>
fn void* find_child(void* walker, void* parent, IsElementFn pred, bool backward = false)
{
	ffi::IUIAutomationTreeWalkerVtbl* vt = @vt(walker, ffi::IUIAutomationTreeWalkerVtbl);
	void* child;
	if (backward)
	{
		vt.get_last_child_element(walker, parent, &child);
	}
	else
	{
		vt.get_first_child_element(walker, parent, &child);
	}
	while (child)
	{
		if (pred(child)) return child;
		void* next;
		if (backward)
		{
			vt.get_previous_sibling_element(walker, child, &next);
		}
		else
		{
			vt.get_next_sibling_element(walker, child, &next);
		}
		release(child);
		child = next;
	}
	return null;
}

alias IsElementFn = fn bool(void* el);

<* The child of the root named `label` (a new reference). *>
fn void* Scope.child_named(&self, String label)
{
	void* root = self.root_element();
	defer release(root);
	void* walker = self.walker();
	defer release(walker);
	ffi::IUIAutomationTreeWalkerVtbl* vt = @vt(walker, ffi::IUIAutomationTreeWalkerVtbl);
	void* child;
	vt.get_first_child_element(walker, root, &child);
	while (child)
	{
		@pool()
		{
			if (name(child) == label) return child;
		};
		void* next;
		vt.get_next_sibling_element(walker, child, &next);
		release(child);
		child = next;
	}
	return null;
}

<* The control pattern `pattern_id` of `el` (a new reference, or null). *>
fn void* pattern(void* el, int pattern_id)
{
	void* p;
	int hr = @vt(el, ffi::IUIAutomationElementVtbl).get_current_pattern(el, pattern_id, &p);
	assert(hr == ffi::S_OK);
	return p;
}

// ---------------------------------------------------------------------------------------------------------------------
// simple.rs

fn void has_native_uia() @test
{
	Scope s;
	s.start(DIRECT);
	defer s.finish();
	assert(ffi::uia_has_server_side_provider(s.hwnd) != 0);
}

fn void navigation() @test
{
	Scope s;
	s.start(DIRECT);
	defer s.finish();
	void* root = s.root_element();
	defer release(root);
	void* walker = s.walker();
	defer release(walker);
	ffi::IUIAutomationTreeWalkerVtbl* vt = @vt(walker, ffi::IUIAutomationTreeWalkerVtbl);

	// The children of the window include the children that we provide,
	// but also the title bar provided by the OS. We know that our own
	// children are in the order we specified, but we don't know
	// their position relative to the title bar.
	void* button_1_forward = find_child(walker, root, &is_button_1);
	assert(button_1_forward, "Button 1 not found walking forward");
	defer release(button_1_forward);

	void* button_2_forward;
	vt.get_next_sibling_element(walker, button_1_forward, &button_2_forward);
	assert(button_2_forward && is_button_2(button_2_forward));
	release(button_2_forward);

	void* button_2_backward = find_child(walker, root, &is_button_2, backward: true);
	assert(button_2_backward, "Button 2 not found walking backward");
	defer release(button_2_backward);

	void* button_1_backward;
	vt.get_previous_sibling_element(walker, button_2_backward, &button_1_backward);
	assert(button_1_backward && is_button_1(button_1_backward));
	defer release(button_1_backward);

	assert(s.same(button_1_forward, button_1_backward));

	void* parent;
	vt.get_parent_element(walker, button_1_forward, &parent);
	assert(parent && s.same(parent, root));
	release(parent);

	void* desktop_root;
	@vt(s.uia, ffi::IUIAutomationVtbl).get_root_element(s.uia, &desktop_root);
	vt.get_parent_element(walker, root, &parent);
	assert(parent && s.same(parent, desktop_root));
	release(parent);
	release(desktop_root);

	void* child;
	int hr = vt.get_first_child_element(walker, button_1_forward, &child);
	assert(hr == ffi::S_OK && !child, "a button has no children");
	hr = vt.get_last_child_element(walker, button_1_forward, &child);
	assert(hr == ffi::S_OK && !child, "a button has no children");
}

<* Rust: `focus`, without showing the window (see the module docs). *>
fn void focus_without_showing() @test
{
	Scope s;
	s.start(DIRECT);
	defer s.finish();
	void* button_1 = s.child_named("Button 1");
	assert(button_1);
	defer release(button_1);
	assert(!bool_property(button_1, 26), "no keyboard focus while the window is not focused");
	send_message_w(s.hwnd, WM_APP_FOCUS, 1, 0);
	assert(bool_property(button_1, 26), "HasKeyboardFocus");
	assert(bool_property(button_1, 27), "IsKeyboardFocusable");
	void* button_2 = s.child_named("Button 2");
	defer release(button_2);
	assert(!bool_property(button_2, 26));
	send_message_w(s.hwnd, WM_APP_FOCUS, 0, 0);
	assert(!bool_property(button_1, 26));
}

// ---------------------------------------------------------------------------------------------------------------------
// subclassed.rs

fn void subclassed_has_native_uia() @test
{
	Scope s;
	s.start(SUBCLASSED);
	defer s.finish();
	assert(ffi::uia_has_server_side_provider(s.hwnd) != 0);
	void* button_1 = s.child_named("Button 1");
	assert(button_1, "the subclassed window exposes the tree");
	release(button_1);
}

<* Rust: `double_instantiate` (C3: a fault instead of a panic). *>
fn void subclassed_double_instantiate() @test
{
	Scope s;
	s.start(SUBCLASSED);
	defer s.finish();
	TestActivationHandler activation = { .give_tree = true };
	TestActionHandler actions;
	SubclassingAdapter*? second = subclassing_adapter::new(s.hwnd, &activation, &actions);
	assert(@catch(second) == accesskit_windows::ALREADY_INSTANTIATED);
}

// ---------------------------------------------------------------------------------------------------------------------
// C3 additions

fn void runtime_id_layout() @test
{
	int[accesskit_windows::RUNTIME_ID_SIZE] id = accesskit_windows::runtime_id_from_node_id(full_node_id::new((NodeId)7, (TreeIndex)0));
	assert(id[0] == ffi::UIA_APPEND_RUNTIME_ID);
	assert(id[1] == 0 && id[2] == 7 && id[3] == 0 && id[4] == 0);
}

fn void objid_normalization() @test
{
	assert(accesskit_windows::normalize_objid((iptr)0xFFFFFFFC) == ffi::OBJID_CLIENT);
	assert(accesskit_windows::normalize_objid((iptr)-25) == ffi::UIA_ROOT_OBJECT_ID);
	assert(accesskit_windows::normalize_objid(0) == 0);
}

fn void control_types_and_names() @test
{
	Scope s;
	s.start(DIRECT, widgets: true);
	defer s.finish();
	void* root = s.root_element();
	defer release(root);
	@pool()
	{
		assert(name(root) == WINDOW_TITLE, "the root is named after the window, got '%s'", name(root));
	};
	void* check_box = s.child_named("Check me");
	defer release(check_box);
	assert(check_box && control_type(check_box) == ffi::UIA_CHECK_BOX_CONTROL_TYPE_ID);
	void* slider = s.child_named("Volume");
	defer release(slider);
	assert(slider && control_type(slider) == ffi::UIA_SLIDER_CONTROL_TYPE_ID);
	void* input = s.child_named("Name");
	defer release(input);
	assert(input && control_type(input) == ffi::UIA_EDIT_CONTROL_TYPE_ID);
	assert(bool_property(input, 28), "IsEnabled");
}

fn void invoke_pattern_sends_click() @test
{
	Scope s;
	s.start(DIRECT, widgets: true);
	defer s.finish();
	void* button_1 = s.child_named("Button 1");
	defer release(button_1);
	void* invoke = pattern(button_1, ffi::UIA_INVOKE_PATTERN_ID);
	assert(invoke, "Button 1 (CLICK) supports Invoke");
	defer release(invoke);
	void* button_2 = s.child_named("Button 2");
	defer release(button_2);
	void* none = pattern(button_2, ffi::UIA_INVOKE_PATTERN_ID);
	assert(!none, "Button 2 (no CLICK) has no Invoke pattern");
	int hr = @vt(invoke, ffi::IUIAutomationInvokePatternVtbl).invoke(invoke);
	assert(hr == ffi::S_OK, "Invoke: %x", hr);
	// UIA may deliver Invoke asynchronously: wait for it (at most a second). UIA focuses the element first, so a
	// FOCUS request comes before the CLICK.
	for (int i = 0; i < 100 && !s.actions.received(); i++) sleep_ms(10);
	s.actions.lock.lock();
	defer s.actions.lock.unlock();
	assert(s.actions.clicks == 1 && s.actions.last_action == CLICK && s.actions.last_target == BUTTON_1_ID,
		"clicks %d, action %s, target %s", s.actions.clicks, s.actions.last_action, s.actions.last_target);
}

fn void toggle_and_range_value_patterns() @test
{
	Scope s;
	s.start(DIRECT, widgets: true);
	defer s.finish();
	void* check_box = s.child_named("Check me");
	defer release(check_box);
	void* toggle = pattern(check_box, ffi::UIA_TOGGLE_PATTERN_ID);
	assert(toggle);
	defer release(toggle);
	int state;
	assert(@vt(toggle, ffi::IUIAutomationTogglePatternVtbl).get_current_toggle_state(toggle, &state) == ffi::S_OK);
	assert(state == ffi::TOGGLE_STATE_ON);

	void* slider = s.child_named("Volume");
	defer release(slider);
	void* range = pattern(slider, ffi::UIA_RANGE_VALUE_PATTERN_ID);
	assert(range);
	defer release(range);
	ffi::IUIAutomationRangeValuePatternVtbl* vt = @vt(range, ffi::IUIAutomationRangeValuePatternVtbl);
	double value;
	double max;
	assert(vt.get_current_value(range, &value) == ffi::S_OK && value == 42.0);
	assert(vt.get_current_maximum(range, &max) == ffi::S_OK && max == 100.0);
	assert(vt.set_value(range, 50.0) == ffi::S_OK);
	s.actions.lock.lock();
	defer s.actions.lock.unlock();
	assert(s.actions.last_action == SET_VALUE && s.actions.last_target == SLIDER_ID && s.actions.numeric == 50.0);
}

<* IUIAutomationTextPattern / IUIAutomationTextRange (only what the test calls). *>
struct ClientTextPatternVtbl
{
	inline ffi::IUnknownVtbl unknown;
	void*[4] pad_3; // 3..6
	ffi::ComGetPtrFn get_document_range; // 7
}

struct ClientTextRangeVtbl
{
	inline ffi::IUnknownVtbl unknown;
	void*[9] pad_3; // 3..11
	ffi::ComIntGetPtrFn get_text; // 12
}

fn void text_pattern_document_range() @test
{
	Scope s;
	s.start(DIRECT, widgets: true);
	defer s.finish();
	void* input = s.child_named("Name");
	defer release(input);
	void* text = pattern(input, ffi::UIA_TEXT_PATTERN_ID);
	assert(text, "the text input supports the text pattern");
	defer release(text);
	void* range;
	assert(@vt(text, ClientTextPatternVtbl).get_document_range(text, &range) == ffi::S_OK && range);
	defer release(range);
	ffi::Bstr b;
	assert(@vt(range, ClientTextRangeVtbl).get_text(range, -1, (void**)&b) == ffi::S_OK);
	@pool()
	{
		String got = accesskit_windows::string_from_bstr(b, tmem);
		ffi::sys_free_string(b);
		assert(got == "hello", "document text: '%s'", got);
	};
}

fn void update_changes_name() @test
{
	Scope s;
	s.start(DIRECT);
	defer s.finish();
	void* button_1 = s.child_named("Button 1");
	assert(button_1);
	defer release(button_1);
	TreeUpdate update = get_initial_state("Renamed");
	defer update.free();
	s.update(&update);
	assert(s.raised_events > 0, "a name change raises a property-changed event");
	@pool()
	{
		assert(name(button_1) == "Renamed", "the provider reads the new tree, got '%s'", name(button_1));
	};
}

<* The app has no tree yet when UIA asks: a placeholder root, then the real tree. *>
fn void placeholder_until_first_update() @test
{
	Scope s;
	s.start(DIRECT, give_tree: false);
	defer s.finish();
	void* root = s.root_element();
	defer release(root);
	assert(s.activation.requests == 1, "WM_GETOBJECT asked for the initial tree");
	void* none = s.child_named("Button 1");
	assert(!none, "the placeholder has no children");
	TreeUpdate update = get_initial_state();
	defer update.free();
	s.update(&update);
	void* button_1 = s.child_named("Button 1");
	assert(button_1, "the first update replaces the placeholder");
	release(button_1);
}
