<*
 egui_gfx: the std::gfx key map and the other pure translation helpers, the event path std::gfx -> egui_winit::State ->
 RawInput with fake GfxEvents on a window-less `Window`, and a real hidden std::gfx window (WinitWindow queries,
 viewport commands, the Vulkan glue; skipped without a display).
*>
module egui_gfx_test @test @feat(EGUI_GFX);
import egui, emath, egui_winit, egui_gfx, std::gfx, std::io, std::math @norecurse;

alias Window = egui_gfx::Window;
alias State = egui_gfx::State;

fn void gfx_key_map()
{
	assert(egui_gfx::gfx_key_to_key((GfxKey)'a')!! == A);
	assert(egui_gfx::gfx_key_to_key((GfxKey)'z')!! == Z);
	assert(egui_gfx::gfx_key_to_key((GfxKey)'0')!! == NUM0);
	assert(egui_gfx::gfx_key_to_key((GfxKey)'9')!! == NUM9);
	assert(egui_gfx::gfx_key_to_key(GfxKey.F1)!! == F1);
	assert(egui_gfx::gfx_key_to_key(GfxKey.F12)!! == F12);
	assert(egui_gfx::gfx_key_to_key(GfxKey.F25)!! == F25);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD0)!! == NUM0);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD1)!! == NUM1);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD9)!! == NUM9);
	assert(egui_gfx::gfx_key_to_key(GfxKey.ESCAPE)!! == ESCAPE);
	assert(egui_gfx::gfx_key_to_key(GfxKey.RETURN)!! == ENTER);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD_RETURN)!! == ENTER);
	assert(egui_gfx::gfx_key_to_key(GfxKey.TAB)!! == TAB);
	assert(egui_gfx::gfx_key_to_key(GfxKey.BACK_SPACE)!! == BACKSPACE);
	assert(egui_gfx::gfx_key_to_key(GfxKey.DELETE)!! == DELETE);
	assert(egui_gfx::gfx_key_to_key(GfxKey.SPACE)!! == SPACE);
	assert(egui_gfx::gfx_key_to_key(GfxKey.UP)!! == ARROW_UP);
	assert(egui_gfx::gfx_key_to_key(GfxKey.DOWN)!! == ARROW_DOWN);
	assert(egui_gfx::gfx_key_to_key(GfxKey.LEFT)!! == ARROW_LEFT);
	assert(egui_gfx::gfx_key_to_key(GfxKey.RIGHT)!! == ARROW_RIGHT);
	assert(egui_gfx::gfx_key_to_key(GfxKey.HOME)!! == HOME);
	assert(egui_gfx::gfx_key_to_key(GfxKey.END)!! == END);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAGE_UP)!! == PAGE_UP);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAGE_DOWN)!! == PAGE_DOWN);
	assert(egui_gfx::gfx_key_to_key(GfxKey.INSERT)!! == INSERT);
	assert(egui_gfx::gfx_key_to_key(GfxKey.MINUS)!! == MINUS);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD_MINUS)!! == MINUS);
	assert(egui_gfx::gfx_key_to_key(GfxKey.EQUAL)!! == EQUALS);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD_PLUS)!! == PLUS);
	assert(egui_gfx::gfx_key_to_key(GfxKey.BRACKET)!! == OPEN_BRACKET);
	assert(egui_gfx::gfx_key_to_key(GfxKey.CLOSE_BRACKET)!! == CLOSE_BRACKET);
	assert(egui_gfx::gfx_key_to_key(GfxKey.SEMICOLON)!! == SEMICOLON);
	assert(egui_gfx::gfx_key_to_key(GfxKey.APOSTROPHE)!! == QUOTE);
	assert(egui_gfx::gfx_key_to_key(GfxKey.BACK_SLASH)!! == BACKSLASH);
	assert(egui_gfx::gfx_key_to_key(GfxKey.BACKTICK)!! == BACKTICK);
	assert(egui_gfx::gfx_key_to_key(GfxKey.COMMA)!! == COMMA);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PERIOD)!! == PERIOD);
	assert(egui_gfx::gfx_key_to_key(GfxKey.SLASH)!! == SLASH);
	assert(egui_gfx::gfx_key_to_key(GfxKey.PAD_SLASH)!! == SLASH);
	// No egui key: modifiers, locks and the rest.
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.SHIFT_L)) == NOT_FOUND);
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.CONTROL_R)) == NOT_FOUND);
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.CAPS_LOCK)) == NOT_FOUND);
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.MENU)) == NOT_FOUND);
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.PAUSE)) == NOT_FOUND);
	assert(@catch(egui_gfx::gfx_key_to_key(GfxKey.NULL)) == NOT_FOUND);
	assert(egui_gfx::is_modifier_key(GfxKey.SHIFT_L) && egui_gfx::is_modifier_key(GfxKey.SUPER_R));
	assert(!egui_gfx::is_modifier_key(GfxKey.CAPS_LOCK) && !egui_gfx::is_modifier_key((GfxKey)'a'));
	// Every letter and digit maps, in order.
	for (char c = 'a'; c <= 'z'; c++) assert(egui_gfx::gfx_key_to_key((GfxKey)c)!!.ordinal == Key.A.ordinal + (c - 'a'));
}

fn void gfx_modifiers_buttons_cursors()
{
	GfxKeyModifier mods = { .shift, .control, .caps_lock };
	ModifiersState m = egui_gfx::modifiers_state_from_gfx(mods);
	assert(m.shift_key && m.control_key && !m.alt_key && !m.super_key);
	m = egui_gfx::modifiers_state_after_key(m, GfxKey.ALT_R, true);
	assert(m.alt_key);
	m = egui_gfx::modifiers_state_after_key(m, GfxKey.SHIFT_L, false);
	assert(!m.shift_key && m.control_key);
	m = egui_gfx::modifiers_state_after_key(m, GfxKey.SUPER_L, true);
	assert(m.super_key);
	assert(egui_gfx::modifiers_state_after_key(m, (GfxKey)'a', false) == m);

	assert(egui_gfx::gfx_button_to_mouse_button(LEFT) == LEFT);
	assert(egui_gfx::gfx_button_to_mouse_button(RIGHT) == RIGHT);
	assert(egui_gfx::gfx_button_to_mouse_button(MIDDLE) == MIDDLE);
	assert(egui_gfx::gfx_button_to_mouse_button(MISC1) == BACK);
	assert(egui_gfx::gfx_button_to_mouse_button(MISC2) == FORWARD);
	assert(egui_gfx::gfx_button_to_mouse_button(MISC3) == OTHER);
	assert(egui_gfx::gfx_button_number(RIGHT) == 1 && egui_gfx::gfx_button_number(MIDDLE) == 2 && egui_gfx::gfx_button_number(MISC3) == 5);

	assert(egui_gfx::cursor_icon_to_gfx(DEFAULT) == ARROW);
	assert(egui_gfx::cursor_icon_to_gfx(TEXT) == IBEAM);
	assert(egui_gfx::cursor_icon_to_gfx(POINTING_HAND) == POINTING_HAND);
	assert(egui_gfx::cursor_icon_to_gfx(RESIZE_HORIZONTAL) == RESIZE_EW);
	assert(egui_gfx::cursor_icon_to_gfx(RESIZE_NW_SE) == RESIZE_NWSE);
	assert(egui_gfx::cursor_icon_to_gfx(RESIZE_NORTH_EAST) == RESIZE_NE);
	assert(egui_gfx::cursor_icon_to_gfx(NOT_ALLOWED) == NOT_ALLOWED);
	assert(egui_gfx::cursor_icon_to_gfx(WAIT) == WAIT);
	foreach (icon : CursorIcon::values) (void)egui_gfx::cursor_icon_to_gfx(icon); // total

	char[5] path = { 'a', '.', 't', 'x', 0 };
	assert(egui_gfx::drop_path(path[..]) == "a.tx");
	@pool()
	{
		assert(egui_gfx::char32_to_string(tmem, 0x00e9)!! == "é");
	};
}

fn void gfx_drag_result()
{
	int[<4>] start = { 100, 100, 300, 200 };
	assert(egui_gfx::drag_result(MOVE, NORTH, start, 10, -5) == (int[<4>]){ 110, 95, 300, 200 });
	assert(egui_gfx::drag_result(RESIZE, SOUTH_EAST, start, 20, 30) == (int[<4>]){ 100, 100, 320, 230 });
	assert(egui_gfx::drag_result(RESIZE, NORTH_WEST, start, 20, 30) == (int[<4>]){ 120, 130, 280, 170 });
	assert(egui_gfx::drag_result(RESIZE, WEST, start, 1000, 0, 50, 50) == (int[<4>]){ 350, 100, 50, 200 });
	assert(egui_gfx::drag_result(NONE, WEST, start, 10, 10) == start);
}

<* A fake std::gfx event (std::gfx's events are unions over a common header). *>
macro GfxEvent @ev(GfxEventType type)
{
	GfxEvent e;
	e.type = type;
	return e;
}

<*
 The event path without a window: GfxEvents through `Window.handle_event` into egui_winit::State and out as RawInput
 (pixels per point 1: a window-less Window has no monitor).
*>
fn void gfx_events_to_raw_input()
{
	Window window;
	State state;
	state.init(&window, 2048);
	defer state.free();

	GfxEvent e = @ev(MOUSE_MOTION);
	e.mouse.pos = { 10, 20 };
	window.handle_event(&e);
	// Shift goes down: only a modifier change.
	e = @ev(KEY_PRESSED);
	e.key.value = GfxKey.SHIFT_L;
	window.handle_event(&e);
	e = @ev(MOUSE_BUTTON_PRESSED);
	e.button.value = LEFT;
	window.handle_event(&e);
	e = @ev(KEY_PRESSED);
	e.key.value = (GfxKey)'a';
	e.key.mod = { .shift };
	window.handle_event(&e);
	e = @ev(KEY_CHAR);
	e.key_char.value = 'A';
	window.handle_event(&e);
	e = @ev(MOUSE_SCROLL);
	e.delta.vector = { 0, 2 };
	window.handle_event(&e);

	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.max_texture_side == 2048);
	assert(raw.events.len() == 6, "%d events", raw.events.len());
	assert(raw.events[0].kind == POINTER_MOVED && raw.events[0].pos == (Pos2){ 10, 20 });
	assert(raw.events[1].kind == MODIFIERS_CHANGED && raw.events[1].modifiers.shift);
	assert(raw.events[2].kind == POINTER_BUTTON && raw.events[2].button.pressed && raw.events[2].button.button == PRIMARY);
	assert(raw.events[2].button.modifiers.shift);
	assert(raw.events[3].kind == KEY && raw.events[3].key.key == A && raw.events[3].key.pressed);
	assert(raw.events[4].kind == TEXT && raw.events[4].text == "A");
	assert(raw.events[5].kind == MOUSE_WHEEL && raw.events[5].wheel.unit == LINE && raw.events[5].wheel.delta.y == 2);
	assert(raw.modifiers.shift);
}

fn void gfx_focus_close_and_files()
{
	Window window;
	State state;
	state.init(&window);
	defer state.free();

	GfxEvent e = @ev(DATA_DRAG);
	e.drag.action = ENTER;
	window.handle_event(&e);
	window.handle_event(&e); // a second ENTER (or MOVE) adds nothing
	e.drag.action = MOVE;
	window.handle_event(&e);
	RawInput raw = state.take_egui_input(&window);
	assert(raw.hovered_files.len() == 1);
	raw.free(mem);

	// One drop of two files: std::gfx sends one DATA_DROP per file, each with the whole list.
	char[] a = "C:/one.txt";
	char[] b = "C:/two.png";
	GfxDataDropNode second = { .data = b, .type = FILE };
	GfxDataDropNode first = { .data = a, .type = FILE, .next = &second };
	e = @ev(DATA_DROP);
	e.drop.value = &first;
	window.handle_event(&e);
	window.handle_event(&e);
	e = @ev(WINDOW_FOCUS_OUT);
	window.handle_event(&e);
	e = @ev(MOUSE_LEAVE);
	window.handle_event(&e);
	e = @ev(WINDOW_CLOSE);
	window.handle_event(&e);

	raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.hovered_files.len() == 0);
	assert(raw.dropped_files.len() == 2, "%d dropped", raw.dropped_files.len());
	assert(raw.dropped_files[0].path() == "C:/one.txt" && raw.dropped_files[1].path() == "C:/two.png");
	assert(!raw.focused);
	bool focus_event, gone;
	foreach (ev : raw.events)
	{
		if (ev.kind == WINDOW_FOCUSED && !ev.focused) focus_event = true;
		if (ev.kind == POINTER_GONE) gone = true;
	}
	assert(focus_event && gone);
	assert(window.close_requested && !window.is_open());
}

macro bool @open(Window* window, String name, egui_gfx::Graphics graphics = NONE)
{
	if (catch err = window.init({ .title = name, .inner_size = { 240, 160 }, .resizable = true, .visible = false, .decorations = true,
	                             .graphics = graphics }))
	{
		io::printfn("%s skipped: no display (%s)", name, err);
		return false;
	}
	return true;
}

<* A hidden std::gfx window: WinitWindow queries, viewport commands and events through pump_events. *>
fn void gfx_hidden_window()
{
	Window window;
	if (!@open(&window, "queries")) return;
	defer window.destroy();
	WinitWindow w = &window;
	assert(w.title() == "queries");
	assert(w.scale_factor() == (double)window.pixels_per_point() && window.pixels_per_point() >= 1.0f);
	float ppp = window.pixels_per_point();
	assert(math::abs((float)w.inner_size().x - 240 * ppp) <= 2.0f, "%s", w.inner_size());
	assert(!w.is_visible()!! && !w.is_fullscreen() && w.is_decorated());
	assert(w.native_handle().is_valid());
	@pool()
	{
		MonitorHandle[] monitors = w.available_monitors(tmem);
		assert(monitors.len >= 1 && monitors[0].size.x > 0);
	};
	assert(w.current_monitor()!!.size.x > 0);
	assert(egui_gfx::required_instance_extensions().len >= 2);
	assert(egui_gfx::required_instance_extensions()[0].str_view() == "VK_KHR_surface");

	State state;
	state.init(&window, 1024);
	defer state.free();
	window.apply_viewport_command(&&viewport_command::title("renamed ✓"));
	assert(window.title() == "renamed ✓");
	window.apply_viewport_command(&&viewport_command::inner_size({ 200, 100 }));
	assert(math::abs((float)window.inner_size_px()[0] - 200 * ppp) <= 2.0f, "%s", window.inner_size_px());
	window.apply_viewport_command(&&viewport_command::min_inner_size({ 50, 40 }));
	assert(math::abs(window.min_inner_size.x - 50) < 1.0f);
	window.apply_viewport_command(&&viewport_command::decorations(false));
	assert(!window.is_decorated());
	window.apply_viewport_command(&&viewport_command::decorations(true));
	assert(window.is_decorated());
	window.apply_viewport_command(&&(ViewportCommand){ .kind = CURSOR_VISIBLE, .flag = false });
	assert(!window.cursor_visible);
	window.apply_viewport_command(&&viewport_command::window_level(ALWAYS_ON_TOP));
	// X11: _NET_WM_STATE_ABOVE is a request to the window manager, which may apply it later (or never for a hidden
	// window), so only Windows checks the result.
	$if env::WIN32:
		assert(window.handle.is_floating());
	$endif
	window.apply_viewport_command(&&viewport_command::window_level(NORMAL));
	window.set_cursor(TEXT);
	assert(window.cursor_icon == TEXT);
	window.set_cursor_visible(true);

	// pump_events delivers std::gfx's own events (if any) without blocking, and the window stays open.
	assert(window.pump_events(0.01));
	RawInput raw = state.take_egui_input(&window);
	assert(raw.viewport.title == "renamed ✓" && raw.max_texture_side == 1024);
	raw.free(mem);

	window.apply_viewport_command(&&viewport_command::close());
	assert(!window.is_open());
	window.cancel_close();
	assert(window.is_open());
	// One window at a time: a second one is refused, not corrupting the first.
	Window second;
	assert(@catch(second.init({ .title = "second" })) == egui_gfx::TOO_MANY_WINDOWS);
}

<* The OpenGL glue: a hidden window with a GL context, its functions resolved through get_proc_address. *>
fn void gfx_opengl_context()
{
	Window window;
	if (!@open(&window, "gl", OPENGL)) return;
	defer window.destroy();
	assert(window.gl_context_version().major >= 2);
	window.make_current();
	assert(egui_gfx::get_proc_address("glClear") != null);
	assert(egui_gfx::get_proc_address("glGenBuffers") != null);
	window.set_swap_interval(0);
	window.swap_buffers();
}

<* A window prepared for Vulkan: std::gfx loads the loader (no instance is created here). *>
fn void gfx_vulkan_window()
{
	Window window;
	if (!@open(&window, "vk", VULKAN)) return;
	defer window.destroy();
	assert(window.graphics == VULKAN);
}
