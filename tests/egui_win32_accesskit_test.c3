<*
 Integration test of AccessKit on egui_win32 (C3 addition; Rust covers this only through manual screen reader
 testing): a hidden egui_win32 window with `init_accesskit` runs egui frames on the test thread, while a UI
 Automation client on another thread reads the tree the way a screen reader does (IUIAutomation::ElementFromHandle,
 then the names and control types of the descendants) and presses a button through its Invoke pattern. No window is
 shown and no mouse or keyboard input is synthesized.

 The flow is eframe's: the client's WM_GETOBJECT makes the adapter ask for the initial tree (INITIAL_TREE_REQUESTED),
 which enables AccessKit in the egui context; the next frame's tree update is handed to the adapter by
 `State.handle_platform_output`; the Invoke becomes an ACTION_REQUESTED, which reaches egui as an
 `Event.ACCESSKIT_ACTION_REQUEST` and clicks the button.
*>
module egui_win32_accesskit_test @feat(WIN32);
import egui, emath, egui_winit, egui_win32 @norecurse, accesskit_windows @norecurse, accesskit_windows::ffi, std::thread, std::atomic;

alias Window = egui_win32::Window;
alias State = egui_win32::State;

extern fn void sleep_ms(uint ms) @cname("Sleep");

const String BUTTON_LABEL = "Hello UIA";
const String CHECKBOX_LABEL = "Accessible";

<* What the UI thread and the client thread share. *>
struct Shared
{
	void* hwnd;
	Atomic{int} done; // the client finished (1) or gave up (2)
	Atomic{int} clicks; // the button's clicks seen by egui
	// Results of the client (read after `done`).
	bool found_button;
	bool found_checkbox;
	int button_type;
	int checkbox_type;
	int invoke_hr;
	String failure;
}

fn void ui(Ui* ui, void* user)
{
	Shared* shared = user;
	static bool checked = true;
	if (ui.button(BUTTON_LABEL).clicked()) shared.clicks.add(1);
	ui.checkbox(&checked, CHECKBOX_LABEL);
}

// ---- The UIA client (another thread)

macro @vt(p, $Vtbl) => (*($Vtbl**)p);

fn void release(void* p)
{
	if (p) ((ffi::IUnknown*)p).release();
}

<* The element's name (in `tmem`). *>
fn String element_name(void* el)
{
	ffi::Bstr b;
	if (@vt(el, ffi::IUIAutomationElementVtbl).get_current_name(el, &b) != ffi::S_OK) return "";
	String s = accesskit_windows::string_from_bstr(b, tmem);
	ffi::sys_free_string(b);
	return s;
}

<* Depth-first search of the control view under `el` for an element named `label` (a new reference, or null). *>
fn void* find_descendant(void* walker, void* el, String label, int depth = 0)
{
	if (depth > 12) return null;
	ffi::IUIAutomationTreeWalkerVtbl* vt = @vt(walker, ffi::IUIAutomationTreeWalkerVtbl);
	void* child;
	vt.get_first_child_element(walker, el, &child);
	while (child)
	{
		@pool()
		{
			if (element_name(child) == label) return child;
		};
		void* found = find_descendant(walker, child, label, depth + 1);
		if (found)
		{
			release(child);
			return found;
		}
		void* next;
		vt.get_next_sibling_element(walker, child, &next);
		release(child);
		child = next;
	}
	return null;
}

fn int client_thread(void* arg)
{
	Shared* shared = arg;
	@pool_init(mem, 64 * 1024)
	{
		run_client(shared);
	};
	return 0;
}

fn void run_client(Shared* shared)
{
	defer if (!shared.done.load()) shared.done.store(1);
	int hr = ffi::co_initialize_ex(null, ffi::COINIT_MULTITHREADED);
	defer if (hr >= 0) ffi::co_uninitialize();
	void* uia;
	if (ffi::co_create_instance(&ffi::CLSID_CUIAUTOMATION8, null, ffi::CLSCTX_INPROC_SERVER, &ffi::IID_IUIAUTOMATION, &uia) != ffi::S_OK)
	{
		shared.failure = "CoCreateInstance(CUIAutomation8)";
		return;
	}
	defer release(uia);
	ffi::IUIAutomationVtbl* uvt = @vt(uia, ffi::IUIAutomationVtbl);
	void* walker;
	uvt.get_control_view_walker(uia, &walker);
	defer release(walker);

	// The first WM_GETOBJECT only gets a placeholder; egui sends the tree with its next frame. Poll for it.
	void* button;
	void* checkbox;
	for (int attempt = 0; attempt < 200 && !(button && checkbox); attempt++)
	{
		void* root;
		if (uvt.element_from_handle(uia, shared.hwnd, &root) == ffi::S_OK && root)
		{
			if (!button) button = find_descendant(walker, root, BUTTON_LABEL);
			if (!checkbox) checkbox = find_descendant(walker, root, CHECKBOX_LABEL);
			release(root);
		}
		if (!(button && checkbox)) sleep_ms(25);
	}
	defer release(button);
	defer release(checkbox);
	shared.found_button = button != null;
	shared.found_checkbox = checkbox != null;
	if (!button || !checkbox)
	{
		shared.failure = "the egui widgets never appeared in the UIA tree";
		return;
	}
	@vt(button, ffi::IUIAutomationElementVtbl).get_current_control_type(button, &shared.button_type);
	@vt(checkbox, ffi::IUIAutomationElementVtbl).get_current_control_type(checkbox, &shared.checkbox_type);

	void* invoke;
	@vt(button, ffi::IUIAutomationElementVtbl).get_current_pattern(button, ffi::UIA_INVOKE_PATTERN_ID, &invoke);
	if (!invoke)
	{
		shared.failure = "the egui button has no Invoke pattern";
		return;
	}
	defer release(invoke);
	shared.invoke_hr = @vt(invoke, ffi::IUIAutomationInvokePatternVtbl).invoke(invoke);
	// Wait for egui to see the click (the UI thread keeps running frames).
	for (int i = 0; i < 200 && !shared.clicks.load(); i++) sleep_ms(10);
}

// ---- The test (the UI thread)

fn void uia_reads_and_invokes_egui_widgets() @test
{
	Window window;
	window.init({ .title = "egui_win32 accesskit test", .inner_size = { 320, 200 }, .visible = false })!!;
	defer window.destroy();
	window.init_accesskit();
	egui::Context ctx;
	ctx.init();
	defer ctx.free();
	State state;
	state.init(&window, 4096, &ctx);
	defer state.free();
	assert(window.accesskit_adapter() != null);

	Shared shared = { .hwnd = window.handle };
	Thread client;
	client.create(&client_thread, &shared)!!;

	// Run frames until the client is done (at most ~10 s).
	for (int frame = 0; frame < 1000 && !shared.done.load(); frame++)
	{
		window.pump_events(0.01);
		@pool()
		{
			RawInput raw = state.take_egui_input(&window);
			defer raw.free(mem);
			FullOutput out = ctx.run_ui(&raw, &ui, &shared);
			state.handle_platform_output(&window, &out.platform_output);
		};
	}
	(void)client.join();

	assert(!shared.failure, "%s", shared.failure);
	assert(shared.found_button && shared.found_checkbox);
	assert(shared.button_type == ffi::UIA_BUTTON_CONTROL_TYPE_ID, "button control type %d", shared.button_type);
	assert(shared.checkbox_type == ffi::UIA_CHECK_BOX_CONTROL_TYPE_ID, "checkbox control type %d", shared.checkbox_type);
	assert(shared.invoke_hr == ffi::S_OK, "Invoke: %x", shared.invoke_hr);
	assert(shared.clicks.load() == 1, "egui saw %d clicks of the button", shared.clicks.load());
	assert(ctx.accesskit_enabled_, "INITIAL_TREE_REQUESTED enabled AccessKit in the egui context");
}
