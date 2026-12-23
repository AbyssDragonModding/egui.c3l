<*
 Integration test of AccessKit on egui_x11 (C3 addition; Rust covers this only through manual screen reader testing):
 a hidden egui_x11 window with `init_accesskit` runs egui frames, while the fake AT-SPI infrastructure of
 `accesskit_unix_test` (compile both files together, under `dbus-run-session`) embeds the app and reads the tree the
 way a screen reader does: the window's children, their names and roles, then `DoAction` on the button.
 The flow is eframe's: activation asks for the initial tree (INITIAL_TREE_REQUESTED, delivered by `pump_events`),
 which enables AccessKit in the egui context; the next frame's tree update reaches the adapter through
 `State.handle_platform_output`; `DoAction` becomes an ACTION_REQUESTED, which reaches egui as an
 `Event.ACCESSKIT_ACTION_REQUEST` and clicks the button. No input is synthesized and the window is never mapped.
 Skipped without a session bus or an X display.
*>
module egui_x11_accesskit_test @feat(LINUX);
import egui, emath, egui_winit, egui_x11 @norecurse, accesskit_unix @norecurse, accesskit_unix::dbus, accesskit_atspi_common;
import accesskit_unix_test, std::io, std::os::env, std::collections::list;

alias Window = egui_x11::Window;
alias State = egui_x11::State;

const String BUTTON_LABEL = "Hello AT-SPI";
const String CHECKBOX_LABEL = "Accessible";

int g_clicks;

fn void ui(Ui* ui, void* user)
{
	static bool checked = true;
	if (ui.button(BUTTON_LABEL).clicked()) g_clicks++;
	ui.checkbox(&checked, CHECKBOX_LABEL);
}

<* One egui frame of the window. *>
fn void frame(Window* window, State* state, egui::Context* ctx)
{
	window.pump_events(0.0);
	@pool()
	{
		RawInput raw = state.take_egui_input(window);
		defer raw.free(mem);
		FullOutput out = ctx.run_ui(&raw, &ui, null);
		state.handle_platform_output(window, &out.platform_output);
	};
}

<* Depth-first search under `path` for the object named `label` (its path in `a`, or ""). *>
fn String find_named(Allocator a, String path, String label, int depth = 0)
{
	if (depth > 12) return "";
	@pool()
	{
		foreach (child : accesskit_unix_test::children_of(tmem, path))
		{
			if (accesskit_unix_test::property_string(tmem, child, "org.a11y.atspi.Accessible", "Name") == label) return child.copy(a);
			String found = find_named(a, child, label, depth + 1);
			if (found.len) return found;
		}
	};
	return "";
}

fn void atspi_reads_and_invokes_egui_widgets() @test
{
	String? address = env::tget_var("DBUS_SESSION_BUS_ADDRESS");
	if (catch address)
	{
		io::printn("(skipped: no DBUS_SESSION_BUS_ADDRESS; run under dbus-run-session)");
		return;
	}
	Window window;
	if (catch err = window.init({ .title = "egui_x11 accesskit test", .inner_size = { 320, 200 }, .visible = false }))
	{
		io::printfn("(skipped: no X display: %s)", err);
		return;
	}
	defer window.destroy();

	// The fake org.a11y.Bus + registry of accesskit_unix_test, on this session bus.
	dbus::load()!!;
	Infra* infra = &accesskit_unix_test::g_infra;
	*infra = { .address = address.copy(mem) };
	infra.signals.init(mem);
	infra.conn = dbus::open_bus(address)!!;
	defer
	{
		dbus::close_connection(infra.conn);
		foreach (s : infra.signals) s.free(mem);
		infra.signals.free();
		infra.address.free(mem);
		if (infra.app_name.len) infra.app_name.free(mem);
		if (accesskit_unix_test::g_last_error.len) accesskit_unix_test::g_last_error.free(mem);
		accesskit_unix_test::g_last_error = "";
		*infra = {};
	}
	dbus::connection_add_filter(infra.conn, &accesskit_unix_test::infra_filter, null, null);
	assert(dbus::bus_request_name(infra.conn, "org.a11y.Bus", dbus::NAME_FLAG_DO_NOT_QUEUE, null) == dbus::REQUEST_NAME_REPLY_PRIMARY_OWNER);
	assert(dbus::bus_request_name(infra.conn, "org.a11y.atspi.Registry", dbus::NAME_FLAG_DO_NOT_QUEUE, null) == dbus::REQUEST_NAME_REPLY_PRIMARY_OWNER);

	egui::Context ctx;
	ctx.init();
	defer ctx.free();
	State state;
	state.init(&window, 4096, &ctx);
	defer state.free();
	window.init_accesskit();
	assert(window.accesskit_adapter() != null);
	assert(state.accesskit != null, "init_accesskit attached the adapter to the window's state");

	// Embedding, then INITIAL_TREE_REQUESTED (from the worker, delivered by pump_events) enables AccessKit.
	for (int i = 0; i < 250 && !(infra.embeds == 1 && ctx.accesskit_enabled_); i++)
	{
		accesskit_unix_test::pump_once();
		frame(&window, &state, &ctx);
	}
	assert(infra.embeds == 1, "the adapter did not embed itself");
	assert(ctx.accesskit_enabled_, "INITIAL_TREE_REQUESTED enabled AccessKit in the egui context");
	// A frame with AccessKit on sends the tree.
	frame(&window, &state, &ctx);
	frame(&window, &state, &ctx);

	@pool()
	{
		String root = "/org/a11y/atspi/accessible/root";
		String[] windows = accesskit_unix_test::children_of(tmem, root);
		assert(windows.len == 1, "%d windows", windows.len);
		String button = find_named(tmem, windows[0], BUTTON_LABEL);
		String checkbox = find_named(tmem, windows[0], CHECKBOX_LABEL);
		io::printfn("button: %s, check box: %s", button, checkbox);
		assert(button.len && checkbox.len, "the egui widgets are on the AT-SPI tree");
		assert(accesskit_unix_test::call_uint(button, "org.a11y.atspi.Accessible", "GetRole") == AtspiRole.BUTTON.to_u32());
		assert(accesskit_unix_test::call_uint(checkbox, "org.a11y.atspi.Accessible", "GetRole") == AtspiRole.CHECK_BOX.to_u32());

		// DoAction(0) = click: worker -> ACTION_REQUESTED -> pump_events -> State -> the next frame clicks.
		void* reply = accesskit_unix_test::call(button, "org.a11y.atspi.Action", "DoAction", "i", 0);
		assert(reply, "DoAction failed: %s", accesskit_unix_test::g_last_error);
		dbus::message_unref(reply);
		for (int i = 0; i < 100 && g_clicks == 0; i++)
		{
			accesskit_unix_test::pump_once();
			frame(&window, &state, &ctx);
		}
		assert(g_clicks == 1, "egui saw %d clicks of the button", g_clicks);
	};
	window.free_accesskit();
}
