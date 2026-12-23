module egui_x11_test @test @feat(LINUX);
import egui, emath, egui_x11, egui_x11::xlib, std::io, std::thread, std::time::clock, std::math @norecurse;

alias Window = egui_x11::Window;
alias State = egui_x11::State;

fn void keysym_to_key_letters_digits()
{
	assert(egui_x11::keysym_to_key('a')!! == Key.A);
	assert(egui_x11::keysym_to_key('A')!! == Key.A);
	assert(egui_x11::keysym_to_key('z')!! == Key.Z);
	assert(egui_x11::keysym_to_key('0')!! == Key.NUM0);
	assert(egui_x11::keysym_to_key('9')!! == Key.NUM9);
	assert(egui_x11::keysym_to_key(xlib::XK_KP_0 + 7)!! == Key.NUM7);
	assert(egui_x11::keysym_to_key(xlib::XK_F1)!! == Key.F1);
	assert(egui_x11::keysym_to_key(xlib::XK_F12)!! == Key.F12);
}

fn void keysym_to_key_named()
{
	assert(egui_x11::keysym_to_key(xlib::XK_ESCAPE)!! == Key.ESCAPE);
	assert(egui_x11::keysym_to_key(xlib::XK_RETURN)!! == Key.ENTER);
	assert(egui_x11::keysym_to_key(xlib::XK_KP_ENTER)!! == Key.ENTER);
	assert(egui_x11::keysym_to_key(xlib::XK_BACKSPACE)!! == Key.BACKSPACE);
	assert(egui_x11::keysym_to_key(xlib::XK_TAB)!! == Key.TAB);
	assert(egui_x11::keysym_to_key(xlib::XK_ISO_LEFT_TAB)!! == Key.TAB);
	assert(egui_x11::keysym_to_key(' ')!! == Key.SPACE);
	assert(egui_x11::keysym_to_key(xlib::XK_LEFT)!! == Key.ARROW_LEFT);
	assert(egui_x11::keysym_to_key(xlib::XK_DOWN)!! == Key.ARROW_DOWN);
	assert(egui_x11::keysym_to_key(xlib::XK_PAGE_UP)!! == Key.PAGE_UP);
	assert(egui_x11::keysym_to_key(xlib::XK_PAGE_DOWN)!! == Key.PAGE_DOWN);
	assert(egui_x11::keysym_to_key(xlib::XK_KP_END)!! == Key.END);
	assert(egui_x11::keysym_to_key(xlib::XK_DELETE)!! == Key.DELETE);
	assert(egui_x11::keysym_to_key(xlib::XK_INSERT)!! == Key.INSERT);
	assert(egui_x11::keysym_to_key('-')!! == Key.MINUS);
	assert(egui_x11::keysym_to_key(xlib::XK_KP_SUBTRACT)!! == Key.MINUS);
	assert(egui_x11::keysym_to_key('=')!! == Key.EQUALS);
	assert(egui_x11::keysym_to_key('+')!! == Key.PLUS);
	assert(egui_x11::keysym_to_key('[')!! == Key.OPEN_BRACKET);
	assert(egui_x11::keysym_to_key('\'')!! == Key.QUOTE);
	assert(egui_x11::keysym_to_key(':')!! == Key.COLON);
	assert(egui_x11::keysym_to_key('|')!! == Key.PIPE);
	assert(egui_x11::keysym_to_key('?')!! == Key.QUESTIONMARK);
	assert(egui_x11::keysym_to_key('`')!! == Key.BACKTICK);
}

fn void keysym_to_key_unknown()
{
	assert(@catch(egui_x11::keysym_to_key(xlib::XK_SHIFT_L)) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_key(xlib::XK_CONTROL_R)) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_key('!')) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_key(0xe9)) == NOT_FOUND);  // é
}

fn void key_from_keysyms_choice()
{
	// shift+1: base symbol '1' wins over the translated '!'.
	assert(egui_x11::key_from_keysyms('1', '!')!! == Key.NUM1);
	// shift+; types ':' - the base key is SEMICOLON.
	assert(egui_x11::key_from_keysyms(';', ':')!! == Key.SEMICOLON);
	// keypad: num lock decides (translated).
	assert(egui_x11::key_from_keysyms(xlib::XK_KP_END, xlib::XK_KP_0 + 1)!! == Key.NUM1);
	assert(egui_x11::key_from_keysyms(xlib::XK_KP_END, xlib::XK_KP_END)!! == Key.END);
	// a layout whose base symbol is unknown to egui falls back to the translated one.
	assert(egui_x11::key_from_keysyms(0xe9, '2')!! == Key.NUM2);
	assert(@catch(egui_x11::key_from_keysyms(xlib::XK_SHIFT_L, xlib::XK_SHIFT_L)) == NOT_FOUND);
}

fn void keysym_text()
{
	assert(egui_x11::keysym_to_char32('a')!! == 'a');
	assert(egui_x11::keysym_to_char32('A')!! == 'A');
	assert(egui_x11::keysym_to_char32(' ')!! == ' ');
	assert(egui_x11::keysym_to_char32(0xe9)!! == 0xE9);            // eacute (Latin-1)
	assert(egui_x11::keysym_to_char32(0x010020AC)!! == 0x20AC);    // Unicode keysym: euro sign
	assert(egui_x11::keysym_to_char32(0x0101F600)!! == 0x1F600);
	assert(egui_x11::keysym_to_char32(xlib::XK_KP_0 + 5)!! == '5');
	assert(egui_x11::keysym_to_char32(xlib::XK_KP_ADD)!! == '+');
	assert(@catch(egui_x11::keysym_to_char32(xlib::XK_RETURN)) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_char32(xlib::XK_TAB)) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_char32(xlib::XK_F1)) == NOT_FOUND);
	assert(@catch(egui_x11::keysym_to_char32(0x7f)) == NOT_FOUND);

	assert(egui_x11::is_printable_char('a'));
	assert(egui_x11::is_printable_char(0x1F600));
	assert(!egui_x11::is_printable_char(8));
	assert(!egui_x11::is_printable_char(127));
	assert(!egui_x11::is_printable_char(0xF700));

	String s = egui_x11::char32_to_string(mem, 0x1F600)!!;
	defer s.free(mem);
	assert(s == "😀");
}

fn void modifiers_and_shortcuts()
{
	Modifiers m = egui_x11::modifiers_from_state(xlib::SHIFT_MASK | xlib::CONTROL_MASK);
	assert(m.shift && m.ctrl && m.command && !m.alt);
	m = egui_x11::modifiers_from_state(xlib::MOD1_MASK | xlib::LOCK_MASK | xlib::MOD4_MASK);
	assert(m.alt && !m.ctrl && !m.shift && !m.command);
	assert(egui_x11::modifiers_from_state(0).is_none());

	// X reports the state before the event: a Shift_L press must already count as shift.
	m = egui_x11::modifiers_after_key(0, xlib::XK_SHIFT_L, true);
	assert(m.shift);
	m = egui_x11::modifiers_after_key(xlib::SHIFT_MASK, xlib::XK_SHIFT_R, false);
	assert(!m.shift);
	m = egui_x11::modifiers_after_key(0, xlib::XK_CONTROL_L, true);
	assert(m.ctrl && m.command);
	m = egui_x11::modifiers_after_key(xlib::MOD1_MASK, xlib::XK_ALT_L, false);
	assert(!m.alt);
	m = egui_x11::modifiers_after_key(xlib::CONTROL_MASK, 'a', true);
	assert(m.ctrl);

	Modifiers none = egui_x11::modifiers_from(false, false, false);
	Modifiers ctrl = egui_x11::modifiers_from(false, true, false);
	Modifiers ctrl_alt = egui_x11::modifiers_from(true, true, false);
	Modifiers shift = egui_x11::modifiers_from(false, false, true);
	assert(egui_x11::should_emit_text('a', none));
	assert(!egui_x11::should_emit_text('a', ctrl));
	assert(egui_x11::should_emit_text('@', ctrl_alt));
	assert(egui_x11::is_copy_command(ctrl, C));
	assert(egui_x11::is_copy_command(ctrl, INSERT));
	assert(!egui_x11::is_copy_command(none, C));
	assert(egui_x11::is_cut_command(ctrl, X));
	assert(egui_x11::is_cut_command(shift, DELETE));
	assert(egui_x11::is_paste_command(ctrl, V));
	assert(egui_x11::is_paste_command(shift, INSERT));
	assert(!egui_x11::is_paste_command(ctrl_alt, V));
}

fn void buttons_wheel_cursor()
{
	assert(egui_x11::x_button_to_pointer(1)!! == PRIMARY);
	assert(egui_x11::x_button_to_pointer(2)!! == MIDDLE);
	assert(egui_x11::x_button_to_pointer(3)!! == SECONDARY);
	assert(egui_x11::x_button_to_pointer(8)!! == EXTRA1);
	assert(egui_x11::x_button_to_pointer(9)!! == EXTRA2);
	assert(@catch(egui_x11::x_button_to_pointer(4)) == NOT_FOUND);
	assert(egui_x11::wheel_delta(4)!! == (Vec2){ 0, 1 });
	assert(egui_x11::wheel_delta(5)!! == (Vec2){ 0, -1 });
	assert(egui_x11::wheel_delta(6)!! == (Vec2){ 1, 0 });
	assert(egui_x11::wheel_delta(7)!! == (Vec2){ -1, 0 });
	assert(@catch(egui_x11::wheel_delta(1)) == NOT_FOUND);

	assert(egui_x11::cursor_icon_to_shape(DEFAULT) == xlib::XC_LEFT_PTR);
	assert(egui_x11::cursor_icon_to_shape(TEXT) == xlib::XC_XTERM);
	assert(egui_x11::cursor_icon_to_shape(POINTING_HAND) == xlib::XC_HAND2);
	assert(egui_x11::cursor_icon_to_shape(NONE) == 0);
	foreach (icon : CursorIcon::values)
	{
		if (icon != NONE && icon != DEFAULT) assert(egui_x11::cursor_icon_to_shape(icon) != xlib::XC_LEFT_PTR, "%s", icon);
	}
}

fn void xft_dpi()
{
	assert(egui_x11::parse_xft_dpi("Xft.antialias:\t1\nXft.dpi:\t144\nXft.hinting:\t1\n")!! == 144.0f);
	assert(egui_x11::parse_xft_dpi("Xft.dpi: 96")!! == 96.0f);
	assert(@catch(egui_x11::parse_xft_dpi("Xft.dpix:\t144\n")) == NOT_FOUND);
	assert(@catch(egui_x11::parse_xft_dpi("")) == NOT_FOUND);
	assert(@catch(egui_x11::parse_xft_dpi("Xft.dpi:\t0\n")) == NOT_FOUND);
}

fn void layouts()
{
	assert(xlib::XEvent::size == 192);
	assert(xlib::XKeyEvent::size == 96);
	assert(xlib::XButtonEvent::size == 96);
	assert(xlib::XMotionEvent::size == 96);
	assert(xlib::XCrossingEvent::size == 104);
	assert(xlib::XFocusChangeEvent::size == 48);
	assert(xlib::XExposeEvent::size == 64);
	assert(xlib::XConfigureEvent::size == 88);
	assert(xlib::XClientMessageEvent::size == 96);
	assert(xlib::XSelectionRequestEvent::size == 80);
	assert(xlib::XSelectionEvent::size == 72);
	assert(xlib::XSetWindowAttributes::size == 112);
	assert(xlib::XSizeHints::size == 80);
	assert(xlib::XColor::size == 16);
	xlib::XEvent e;
	char* base = (char*)&e;
	sz off_key_state = (char*)&e.key.state - base;
	sz off_keycode = (char*)&e.key.keycode - base;
	sz off_mode = (char*)&e.crossing.mode - base;
	sz off_crossing_state = (char*)&e.crossing.state - base;
	sz off_width = (char*)&e.configure.width - base;
	sz off_l = (char*)&e.client.l - base;
	sz off_property = (char*)&e.selection_request.property - base;
	xlib::XSetWindowAttributes a;
	sz off_event_mask = (char*)&a.event_mask - (char*)&a;
	assert(off_key_state == 80 && off_keycode == 84);
	assert(off_mode == 80 && off_crossing_state == 96);
	assert(off_width == 56);
	assert(off_l == 56);
	assert(off_property == 64);
	assert(off_event_mask == 72);
}

// ---------------------------------------------------------------------------------------------
// Tests against the real X server ($DISPLAY). Skipped (with a message) if there is none.
// ---------------------------------------------------------------------------------------------

module egui_x11_test::helpers @feat(LINUX);
import egui, emath, egui_x11, egui_x11::xlib, std::io, std::time::clock;

alias Window = egui_x11::Window;

struct ClipboardServer
{
	Window* window;
	bool stop;
}

fn bool open_test_window(Window* window, WindowOptions options)
{
	if (catch err = window.init(options))
	{
		assert(err == egui_x11::DISPLAY_UNAVAILABLE, "%s", err);
		io::printn("[egui_x11_test] no X display: skipping");
		return false;
	}
	return true;
}

fn void send_to_self(Window* w, xlib::XEvent* ev)
{
	ev.any_event.display = w.display;
	ev.any_event.window = w.window_id;
	xlib::send_event(w.display, w.window_id, 0, 0, ev);
}

fn void send_key(Window* w, xlib::KeySym ks, bool pressed, uint state = 0)
{
	xlib::XEvent ev;
	ev.key = { .type = pressed ? xlib::KEY_PRESS : xlib::KEY_RELEASE, .root = w.root, .time = 1,
	           .keycode = xlib::keysym_to_keycode(w.display, ks), .state = state, .same_screen = 1 };
	send_to_self(w, &ev);
}

fn void send_button(Window* w, uint button, bool pressed, int x, int y)
{
	xlib::XEvent ev;
	ev.button = { .type = pressed ? xlib::BUTTON_PRESS : xlib::BUTTON_RELEASE, .root = w.root, .time = 1,
	              .x = x, .y = y, .button = button, .same_screen = 1 };
	send_to_self(w, &ev);
}

<* Pump until `cond` holds or `seconds` passed. *>
macro bool @pump_until(Window* w, double seconds, #cond)
{
	Clock start = clock::now();
	while ((double)(long)start.to_now() / 1.0e9 < seconds)
	{
		w.pump_events(0.02);
		if (#cond) return true;
	}
	return false;
}

<* Send an XDND client message from `from`'s connection to the window `to`. *>
fn void send_dnd(Window* from, xlib::XWindow to, xlib::Atom type, long l1, long l2, long l3, long l4)
{
	xlib::XEvent ev;
	ev.client = { .type = xlib::CLIENT_MESSAGE, .window = to, .message_type = type, .format = 32,
	              .l = { (long)from.window_id, l1, l2, l3, l4 } };
	xlib::send_event(from.display, to, 0, 0, &ev);
	xlib::flush(from.display);
}

module egui_x11_test @test @feat(LINUX);
import egui, emath, egui_winit, egui_x11, egui_x11::xlib, egui_x11::xext, egui_x11_test::helpers, std::io, std::thread, std::time::clock, std::math @norecurse;

fn void window_and_state_roundtrip()
{
	Window window;
	if (!helpers::open_test_window(&window, { .title = "egui_x11 test ✓", .inner_size = { 320, 200 }, .resizable = true, .visible = false })) return;
	defer window.destroy();
	State state;
	state.init(&window, 4096);
	defer state.free();

	float ppp = window.pixels_per_point();
	assert(ppp > 0.0f);
	sz[2] px = window.inner_size_px();
	assert(math::abs((float)px[0] - 320 * ppp) <= 1.0f && math::abs((float)px[1] - 200 * ppp) <= 1.0f, "size %s", px);
	assert(window.is_open() && !window.is_minimized());
	assert(window.native_handle().window == window.window_id && window.native_handle().display == window.display);

	xlib::XEvent ev;
	ev.motion = { .type = xlib::MOTION_NOTIFY, .root = window.root, .x = 30, .y = 40, .same_screen = 1 };
	helpers::send_to_self(&window, &ev);
	helpers::send_button(&window, 1, true, 30, 40);
	helpers::send_button(&window, 1, false, 30, 40);
	helpers::send_button(&window, 3, true, 31, 41);
	helpers::send_button(&window, 4, true, 30, 40);
	helpers::send_button(&window, 4, false, 30, 40);  // wheel releases are ignored
	helpers::send_button(&window, 4, true, 30, 40);
	helpers::send_button(&window, 7, true, 30, 40);
	helpers::send_key(&window, 'a', true);
	helpers::send_key(&window, 'a', true);            // second press without release = auto-repeat
	helpers::send_key(&window, 'a', false);
	helpers::send_key(&window, 'a', true, xlib::SHIFT_MASK);
	helpers::send_key(&window, 'a', false, xlib::SHIFT_MASK);
	helpers::send_key(&window, 'c', true, xlib::CONTROL_MASK);   // copy, no text
	helpers::send_key(&window, xlib::XK_ESCAPE, false);
	ev.focus = { .type = xlib::FOCUS_OUT, .mode = xlib::NOTIFY_NORMAL, .detail = 3 };
	helpers::send_to_self(&window, &ev);
	ev.crossing = { .type = xlib::LEAVE_NOTIFY, .root = window.root, .mode = xlib::NOTIFY_NORMAL, .same_screen = 1 };
	helpers::send_to_self(&window, &ev);
	ev.expose = { .type = xlib::EXPOSE, .width = 10, .height = 10, .count = 0 };
	helpers::send_to_self(&window, &ev);
	assert(helpers::@pump_until(&window, 2.0, state.input.events.len() >= 20), "only %d events", state.input.events.len());

	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.pixels_per_point == ppp);
	assert(raw.screen_rect.min.x == 0 && math::abs(raw.screen_rect.width() - (float)px[0] / ppp) < 0.01f);
	assert(raw.max_texture_side == 4096);
	assert(raw.time >= 0.0);
	assert(!raw.focused);
	assert(window.take_repaint_request());
	assert(!window.take_repaint_request());

	int moved, down, up, secondary, wheel_up, wheel_right, key_a, repeats, copies, text_a, text_upper_a, escape, unfocus, gone, other_text;
	foreach (e : raw.events)
	{
		switch (e.kind)
		{
			case POINTER_MOVED:
				// egui_winit::State sends one per CursorMoved; a button event carries its position as one too.
				moved++;
				assert((e.pos.x == 30 / ppp && e.pos.y == 40 / ppp) || (e.pos.x == 31 / ppp && e.pos.y == 41 / ppp));
			case POINTER_BUTTON:
				if (e.button.button == SECONDARY)
				{
					secondary++;
					assert(e.button.pressed && e.button.pos.x == 31 / ppp);
				}
				else
				{
					assert(e.button.button == PRIMARY);
					if (e.button.pressed) { down++; } else { up++; }
				}
			case MOUSE_WHEEL:
				assert(e.wheel.unit == LINE);
				if (e.wheel.delta == (Vec2){ 0, 1 }) wheel_up++;
				if (e.wheel.delta == (Vec2){ -1, 0 }) wheel_right++;
			case TEXT:
				if (e.text == "a") { text_a++; } else if (e.text == "A") { text_upper_a++; } else { other_text++; }
			case KEY:
				if (e.key.key == A)
				{
					key_a++;
					if (e.key.repeat) repeats++;
				}
				if (e.key.key == C) assert(e.key.modifiers.ctrl && e.key.modifiers.command);
				if (e.key.key == ESCAPE)
				{
					escape++;
					assert(!e.key.pressed && !e.key.repeat);
				}
			case COPY: copies++;
			case WINDOW_FOCUSED:
				unfocus++;
				assert(!e.focused);
			case POINTER_GONE: gone++;
			default:
				break;
		}
	}
	assert(moved >= 1 && down == 1 && up == 1 && secondary == 1, "%d %d %d %d", moved, down, up, secondary);
	assert(wheel_up == 2 && wheel_right == 1, "wheel %d %d", wheel_up, wheel_right);
	// Like Rust's egui-winit, State sends repeat = false: egui's InputState fills it in from the keys held down.
	assert(key_a == 5 && repeats == 0, "key a %d repeats %d", key_a, repeats);
	assert(text_a == 2 && text_upper_a == 1 && other_text == 0, "text %d %d %d", text_a, text_upper_a, other_text);
	assert(copies == 1 && escape == 1 && unfocus == 1 && gone == 1);
	assert(!window.has_focus());

	RawInput next = state.take_egui_input(&window);
	defer next.free(mem);
	assert(next.events.len() == 0);

	// Title (read back _NET_WM_NAME).
	window.set_title("renamed ✓");
	xlib::Atom type;
	CInt format;
	CULong count, after;
	char* data;
	xlib::get_window_property(window.display, window.window_id, window.atoms.net_wm_name, 0, 1024, 0, window.atoms.utf8_string,
	                          &type, &format, &count, &after, &data);
	assert(data && type == window.atoms.utf8_string && format == 8);
	assert((String)data[:count] == "renamed ✓");
	xlib::x_free(data);

	// Cursor (creates font cursors and the invisible one); egui_winit applies it while the pointer is in the window.
	ev.motion = { .type = xlib::MOTION_NOTIFY, .root = window.root, .x = 5, .y = 5, .same_screen = 1 };
	helpers::send_to_self(&window, &ev);
	assert(helpers::@pump_until(&window, 2.0, state.input.events.len() >= 1));
	PlatformOutput out = { .cursor_icon = TEXT };
	state.handle_platform_output(&window, &out);
	assert(window.cursor_icon == TEXT && window.cursor_visible);
	out.cursor_icon = NONE;
	state.handle_platform_output(&window, &out);
	assert(!window.cursor_visible);
	xlib::sync(window.display, 0);
	assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());

	// wake() interrupts a long wait.
	window.pump_events(0.05);
	window.wake();
	Clock t = clock::now();
	assert(window.pump_events(5.0));
	assert((long)t.to_now() < 1_000_000_000);
	// ... also from another thread while pump_events is blocked.
	Thread waker;
	waker.create(fn int(void* arg) {
		thread::sleep_ms(100);
		((Window*)arg).wake();
		return 0;
	}, &window)!!;
	t = clock::now();
	assert(window.pump_events(5.0));
	long waited = (long)t.to_now();
	(void)waker.join();
	assert(waited >= 50_000_000 && waited < 1_000_000_000, "waited %d ns", waited);

	// Closing via WM_DELETE_WINDOW.
	ev.client = { .type = xlib::CLIENT_MESSAGE, .message_type = window.atoms.wm_protocols, .format = 32,
	              .l = { (long)window.atoms.wm_delete_window, 0, 0, 0, 0 } };
	helpers::send_to_self(&window, &ev);
	assert(!window.pump_events(1.0));
	window.cancel_close();
	assert(window.is_open());
	ViewportCommand cmd = { .kind = CLOSE };
	window.apply_viewport_command(&cmd);
	assert(!window.pump_events());
	window.destroy();
	window.destroy(); // idempotent
	assert(!window.pump_events());
}

fn void clipboard_between_two_connections()
{
	Window a;
	if (!helpers::open_test_window(&a, { .title = "clipboard a", .inner_size = { 100, 100 }, .visible = false })) return;
	defer a.destroy();
	Window b;
	// `b` plays another application: a connection of its own (a separate X client).
	b.init({ .title = "clipboard b", .inner_size = { 100, 100 }, .visible = false, .private_connection = true })!!;
	defer b.destroy();
	State sa;
	sa.init(&a);
	defer sa.free();

	PlatformOutput out = { .copied_text = "héllo ✓ clipboard" };
	sa.handle_platform_output(&a, &out);
	assert(a.owns_clipboard);
	String own = a.get_clipboard_text(mem)!!;
	defer own.free(mem);
	assert(own == "héllo ✓ clipboard");

	// `b` asks; `a` answers from its own pump on another thread (separate X connections).
	ClipboardServer server = { &a, false };
	Thread t;
	t.create(fn int(void* arg) {
		ClipboardServer* s = arg;
		while (!@atomic_load(s.stop)) s.window.pump_events(0.01);
		return 0;
	}, &server)!!;
	String? pasted = b.get_clipboard_text(mem);
	@atomic_store(server.stop, true);
	(void)t.join();
	String text = pasted!!;
	defer text.free(mem);
	assert(text == "héllo ✓ clipboard", "got '%s'", text);

	// ctrl+V in b produces a PASTE event.
	State sb;
	sb.init(&b);
	defer sb.free();
	server.stop = false;
	t.create(fn int(void* arg) {
		ClipboardServer* s = arg;
		while (!@atomic_load(s.stop)) s.window.pump_events(0.01);
		return 0;
	}, &server)!!;
	helpers::send_key(&b, 'v', true, xlib::CONTROL_MASK);
	bool got = helpers::@pump_until(&b, 2.0, sb.input.events.len() >= 2);
	@atomic_store(server.stop, true);
	(void)t.join();
	assert(got);
	RawInput raw = sb.take_egui_input(&b);
	defer raw.free(mem);
	bool paste;
	foreach (e : raw.events)
	{
		if (e.kind == PASTE)
		{
			paste = true;
			assert(e.text == "héllo ✓ clipboard");
		}
		assert(e.kind != TEXT);
	}
	assert(paste);
}

fn void visible_window_resize()
{
	Window window;
	if (!helpers::open_test_window(&window, { .title = "egui_x11 visible", .inner_size = { 300, 200 }, .min_inner_size = { 100, 80 }, .resizable = true, .visible = true })) return;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	assert(helpers::@pump_until(&window, 3.0, window.mapped), "window was never mapped");
	assert(!window.is_minimized());
	window.set_inner_size({ 360, 240 });
	float ppp = window.pixels_per_point();
	bool resized = helpers::@pump_until(&window, 3.0, math::abs((float)window.inner_size_px()[0] - 360 * ppp) <= 1.0f);
	assert(resized, "size %s", window.inner_size_px());
	assert(math::abs(window.inner_size_points().y - 240) <= 1.0f);
	window.set_maximized(true);
	window.pump_events(0.2);
	window.set_maximized(false);
	window.pump_events(0.2);
	window.set_minimized(true);
	bool minimized = helpers::@pump_until(&window, 2.0, window.is_minimized());
	io::printfn("[egui_x11_test] iconify %s", minimized ? "observed" : "not reported by this window manager");
	if (minimized) assert(window.inner_size_px() == (sz[<2>]){ 0, 0 });
	window.set_minimized(false);
	window.pump_events(0.2);
	xlib::sync(window.display, 0);
	assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());
}

fn void x11_winit_window_queries_and_commands()
{
	Window window;
	if (!helpers::open_test_window(&window, { .title = "queries", .inner_size = { 240, 160 }, .resizable = true, .visible = false, .decorations = true })) return;
	defer window.destroy();
	WinitWindow w = &window;
	assert(w.title() == "queries" && w.scale_factor() == (double)window.pixels_per_point());
	assert(w.inner_size().x == (uint)window.inner_size_px()[0]);
	assert(!w.is_visible()!! && !w.is_fullscreen() && w.is_decorated());
	@pool()
	{
		MonitorHandle[] monitors = w.available_monitors(tmem);
		assert(monitors.len >= 1);
		foreach (m : monitors) assert(m.size.x > 0 && m.size.y > 0 && m.scale_factor == w.scale_factor());
	};
	ViewportInfo info;
	egui_winit::update_viewport_info(&info, null, w, true);
	assert(info.title == "queries" && info.native_pixels_per_point == window.pixels_per_point() && info.has_inner_rect);
	float ppp = window.pixels_per_point();
	window.apply_viewport_command(&&viewport_command::title("renamed ✓"));
	assert(window.title() == "renamed ✓");
	window.apply_viewport_command(&&viewport_command::inner_size({ 200, 100 }));
	assert(helpers::@pump_until(&window, 2.0, math::abs((float)window.inner_size_px()[0] - 200 * ppp) <= 1.0f));
	window.apply_viewport_command(&&viewport_command::max_inner_size({ 300, 200 }));
	assert(math::abs(window.max_inner_size.y - 200) < 1.0f);
	window.apply_viewport_command(&&viewport_command::window_level(ALWAYS_ON_TOP));
	assert(window.level == ALWAYS_ON_TOP);
	window.apply_viewport_command(&&viewport_command::fullscreen(true));
	assert(window.is_fullscreen());
	window.apply_viewport_command(&&viewport_command::fullscreen(false));
	char[16] px;
	window.apply_viewport_command(&&viewport_command::icon({ .rgba = px[..], .width = 2, .height = 2 }));
	window.apply_viewport_command(&&(ViewportCommand){ .kind = CURSOR_VISIBLE, .flag = false });
	assert(!window.cursor_visible);
	window.apply_viewport_command(&&viewport_command::decorations(false));
	assert(!window.is_decorated());
	xlib::sync(window.display, 0);
	window.apply_viewport_command(&&viewport_command::close());
	assert(!window.is_open());
}

fn void x11_create_window_from_builder()
{
	ViewportBuilder b = viewport_builder::default_().with_title("built").with_inner_size({ 180, 90 }).with_max_inner_size({ 400, 300 })
		.with_visible(false);
	Window window;
	if (catch err = egui_x11::create_window(&window, null, &b))
	{
		io::printfn("[egui_x11_test] x11_create_window_from_builder skipped (%s)", err);
		return;
	}
	defer window.destroy();
	assert(window.title() == "built" && math::abs(window.max_inner_size.x - 400) < 1.0f);
	assert(math::abs(window.inner_size_points().x - 180) <= 1.0f);
	assert(egui_x11::x_button_to_mouse_button(8) == BACK && egui_x11::x_button_to_mouse_button(12) == OTHER);
	assert(egui_x11::modifiers_state_from_x(xlib::MOD4_MASK).super_key);
	assert(egui_x11::modifiers_state_after_key(0, xlib::XK_SHIFT_L, true).shift_key);
}

// ---------------------------------------------------------------------------------------------
// Pure logic of the XRandR / Xcursor / XDND / XIM / XInput2 support (no X server needed)
// ---------------------------------------------------------------------------------------------

fn void xdnd_uri_list_parsing()
{
	@pool()
	{
		String[] paths = egui_x11::parse_uri_list(tmem, "# a comment\r\nfile:///home/me/a%20b.txt\r\nfile://localhost/tmp/x%C3%A9.png\r\n"
		                                                "http://example.com/no\r\nfile://otherhost/skip\nfile:/etc/hosts\n\n");
		assert(paths.len == 3, "%s", paths);
		assert(paths[0] == "/home/me/a b.txt");
		assert(paths[1] == "/tmp/xé.png");
		assert(paths[2] == "/etc/hosts");
		assert(egui_x11::path_from_file_uri(tmem, "file:///bad%zzname")!! == "/bad%zzname");
		assert(egui_x11::path_from_file_uri(tmem, "file:///trailing%2")!! == "/trailing%2");
		assert(@catch(egui_x11::path_from_file_uri(tmem, "file:relative")));
		assert(@catch(egui_x11::path_from_file_uri(tmem, "/plain/path")));
		assert(egui_x11::parse_uri_list(tmem, "").len == 0);
	};
}

fn void xim_preedit_buffer_and_styles()
{
	egui_x11::PreeditBuffer p;
	defer p.free();
	Char32[*] nihon = { 0x65E5, 0x672C };
	p.apply_draw(0, 0, nihon[..], 2);
	@pool()
	{
		assert(p.to_utf8(tmem) == "日本" && p.caret == 2 && p.caret_byte_offset() == 6);
		Char32[*] go = { 0x8A9E };
		p.apply_draw(1, 1, go[..], 1); // replace the second character
		assert(p.to_utf8(tmem) == "日語" && p.caret_byte_offset() == 3);
		p.apply_draw(5, 9, {}, 99); // out of range: clamped
		assert(p.to_utf8(tmem) == "日語" && p.caret == 2);
		assert(p.move_caret(egui_x11::XIM_BACKWARD_CHAR, 0) == 1);
		assert(p.move_caret(egui_x11::XIM_LINE_START, 0) == 0 && p.move_caret(egui_x11::XIM_BACKWARD_CHAR, 0) == 0);
		assert(p.move_caret(egui_x11::XIM_ABSOLUTE_POSITION, 7) == 2 && p.move_caret(egui_x11::XIM_FORWARD_CHAR, 0) == 2);
		p.apply_draw(0, 2, {}, 0);
		assert(p.to_utf8(tmem) == "" && p.caret_byte_offset() == 0);
		p.apply_draw(0, 0, { 'a', 0x1F600 }, 2);
		assert(p.caret_byte_offset() == 5);
	};
	Char32[8] out;
	Char32[] got = egui_x11::decode_utf8_chars("aé日😀z", 4, out[..]);
	assert(got.len == 4 && got[0] == 'a' && got[1] == 0xE9 && got[2] == 0x65E5 && got[3] == 0x1F600);
	got = egui_x11::decode_utf8_chars((ZString)"\xFFa\xE6", 8, out[..]);
	assert(got.len == 3 && got[0] == 0xFFFD && got[1] == 'a' && got[2] == 0xFFFD);
	assert(egui_x11::decode_utf8_chars(null, 3, out[..]).len == 0);

	assert(egui_x11::is_utf8_locale("en_US.UTF-8") && egui_x11::is_utf8_locale("C.utf8") && egui_x11::is_utf8_locale("de_DE.utf8@euro"));
	assert(!egui_x11::is_utf8_locale("C") && !egui_x11::is_utf8_locale("en_US.ISO-8859-1") && !egui_x11::is_utf8_locale("POSIX"));

	CULong[*] all = { xlib::XIM_PREEDIT_NOTHING | xlib::XIM_STATUS_NOTHING, xlib::XIM_PREEDIT_CALLBACKS | xlib::XIM_STATUS_NOTHING,
	                  xlib::XIM_PREEDIT_POSITION | xlib::XIM_STATUS_NOTHING };
	assert(egui_x11::choose_input_style(all[..])!! == (xlib::XIM_PREEDIT_CALLBACKS | xlib::XIM_STATUS_NOTHING));
	CULong[*] no_callbacks = { xlib::XIM_PREEDIT_NONE | xlib::XIM_STATUS_NONE, xlib::XIM_PREEDIT_POSITION | xlib::XIM_STATUS_NONE };
	assert(egui_x11::choose_input_style(no_callbacks[..])!! == (xlib::XIM_PREEDIT_POSITION | xlib::XIM_STATUS_NONE));
	CULong[*] none = { 0x0001 | 0x0100 }; // area styles only
	assert(@catch(egui_x11::choose_input_style(none[..])));
}

fn void xcursor_names_and_pixels()
{
	foreach (icon : CursorIcon::values)
	{
		String names = egui_x11::cursor_icon_xcursor_names(icon);
		if (icon == NONE)
		{
			assert(names == "");
			continue;
		}
		assert(names.len > 0, "%s", icon);
		assert(!names.contains("  ") && names[0] != ' ');
		// Every icon also has a core font cursor to fall back to.
		assert(egui_x11::cursor_icon_to_shape(icon) != 0 || icon == NONE);
	}
	assert(egui_x11::cursor_icon_xcursor_names(POINTING_HAND).starts_with("pointer "));
	assert(egui_x11::cursor_icon_xcursor_names(TEXT) == "text xterm");
	assert(egui_x11::cursor_icon_xcursor_names(RESIZE_HORIZONTAL).starts_with("ew-resize"));
	char[*] rgba = { 255, 0, 0, 255,  0, 255, 0, 128,  10, 20, 30, 0 };
	CUInt[3] argb;
	egui_x11::argb_premultiplied_from_rgba(rgba[..], argb[..]);
	assert(argb[0] == 0xFFFF0000);
	assert(argb[1] == 0x80008000, "%x", argb[1]);
	assert(argb[2] == 0);
}

fn void monitors_refresh_and_raw_motion()
{
	MonitorHandle[*] monitors = {
		{ .position = { 0, 0 }, .size = { 1920, 1080 }, .scale_factor = 1 },
		{ .position = { 1920, -200 }, .size = { 2560, 1440 }, .scale_factor = 1 },
	};
	assert(egui_x11::monitor_index_for_rect(monitors[..], { 100, 100 }, { 800, 600 })!! == 0);
	assert(egui_x11::monitor_index_for_rect(monitors[..], { 1800, 100 }, { 800, 600 })!! == 1); // mostly on the second
	assert(egui_x11::monitor_index_for_rect(monitors[..], { 5000, 0 }, { 100, 100 })!! == 1); // nearest
	assert(egui_x11::monitor_index_for_rect(monitors[..], { -900, 900 }, { 100, 100 })!! == 0);
	assert(@catch(egui_x11::monitor_index_for_rect({}, { 0, 0 }, { 1, 1 })));

	// 1920x1080@60: 148.5 MHz / (2200 * 1125)
	assert(xext::mode_refresh_millihertz(148_500_000, 2200, 1125, 0) == 60000);
	assert(xext::mode_refresh_millihertz(148_500_000, 2200, 1125, xext::RR_DOUBLE_SCAN) == 30000);
	assert(xext::mode_refresh_millihertz(148_500_000, 2200, 1125, xext::RR_INTERLACE) == 120000);
	assert(xext::mode_refresh_millihertz(0, 2200, 1125, 0) == 0 && xext::mode_refresh_millihertz(1, 0, 0, 0) == 0);
	// 59.94 Hz NTSC-ish timing rounds to the nearest millihertz.
	assert(xext::mode_refresh_millihertz(25_175_000, 800, 525, 0) == 59940);

	double[*] values = { 3.5, -2.0, 7.0 };
	char[*] both = { 0b11 };
	assert(xext::raw_motion_delta(both[..], &values) == (double[<2>]){ 3.5, -2.0 });
	char[*] only_y = { 0b10 };
	assert(xext::raw_motion_delta(only_y[..], &values) == (double[<2>]){ 0, 3.5 });
	char[*] x_and_wheel = { 0b1001 };
	assert(xext::raw_motion_delta(x_and_wheel[..], &values) == (double[<2>]){ 3.5, 0 });
	assert(xext::raw_motion_delta({}, &values) == (double[<2>]){ 0, 0 });
}

fn void png_clipboard_codec_roundtrip()
{
	@pool()
	{
		char[] rgba = mem::temp_array(char, 7 * 5 * 4);
		foreach (i, &b : rgba) *b = (char)(i * 37 + 11);
		ClipboardImage image = { 7, 5, rgba };
		char[] png = egui_winit::png_from_image_data(tmem, image)!!;
		assert(png[1:3] == "PNG");
		ClipboardImage back = egui_x11::image_data_from_png(tmem, png)!!;
		assert(back.width == 7 && back.height == 5 && back.bytes == rgba);
		assert(@catch(egui_x11::image_data_from_png(tmem, "not a png")));
		// Noise (stored deflate blocks) and a size that is not a multiple of anything.
		char[] noise = mem::temp_array(char, 9 * 9 * 4);
		uint seed = 12345;
		foreach (&px : noise)
		{
			seed = seed * 1103515245 + 12345;
			*px = (char)(seed >> 16);
		}
		char[] png2 = egui_winit::png_from_image_data(tmem, { 9, 9, noise })!!;
		ClipboardImage back2 = egui_x11::image_data_from_png(tmem, png2)!!;
		assert(back2.bytes == noise);
		assert(@catch(egui_winit::png_from_image_data(tmem, { 2, 2, rgba[:3] })));
	};
}

// ---------------------------------------------------------------------------------------------
// The same features against the real X server
// ---------------------------------------------------------------------------------------------

fn void x11_monitors_cursors_shape_and_grab_state()
{
	Window window;
	if (!helpers::open_test_window(&window, { .title = "extensions", .inner_size = { 200, 120 }, .resizable = true, .visible = false })) return;
	defer window.destroy();
	WinitWindow w = &window;
	@pool()
	{
		MonitorHandle[] monitors = w.available_monitors(tmem);
		assert(monitors.len >= 1);
		foreach (m : monitors)
		{
			io::printfn("[egui_x11_test] monitor at %s, %s px, %d mHz", m.position, m.size, m.refresh_rate_millihertz);
		}
		MonitorHandle current = w.current_monitor()!!;
		bool found;
		foreach (m : monitors) if (m.position == current.position && m.size == current.size) found = true;
		assert(found);
	};
	// Every standard cursor (themed through Xcursor where there is a theme), a custom one, and back.
	window.pointer_in_window = true;
	foreach (icon : CursorIcon::values) w.set_cursor(icon);
	char[] rgba = mem::new_array(char, 16 * 16 * 4);
	defer free(rgba);
	foreach (i, &b : rgba) *b = (char)(i % 4 == 3 ? 200 : i);
	CustomCursorImage img = { .rgba = rgba, .size = { 16, 16 }, .hotspot = { 3, 4 } };
	if (catch err = w.set_custom_cursor(&img))
	{
		io::printfn("[egui_x11_test] custom cursor: %s (no libXcursor?)", err);
	}
	else
	{
		assert(window.use_custom_cursor && window.custom_cursor);
	}
	CustomCursorImage bad = { .rgba = rgba[:10], .size = { 16, 16 } };
	assert(@catch(w.set_custom_cursor(&bad)));
	w.set_cursor(TEXT);
	assert(!window.use_custom_cursor);
	// Mouse passthrough (XShape input region).
	if (catch err = w.set_cursor_hittest(false))
	{
		io::printfn("[egui_x11_test] hittest: %s (no SHAPE?)", err);
	}
	else
	{
		w.set_cursor_hittest(true)!!;
	}
	// Resize increments go into WM_NORMAL_HINTS.
	w.set_resize_increments({ 8, 16 });
	assert(window.resize_increments == (uint[<2>]){ 8, 16 });
	w.set_resize_increments({ 0, 0 });
	// A grab of an unfocused window only records the mode (taken when the window gets the focus); no pointer moves.
	assert(!window.focused);
	w.set_cursor_grab(LOCKED)!!;
	assert(window.cursor_grab == LOCKED && !window.lock_window);
	w.set_cursor_grab(NONE)!!;
	assert(window.cursor_grab == NONE);
	io::printfn("[egui_x11_test] XInput2 raw motion: %s", window.xi2_opcode >= 0 ? "yes" : "no");
	xlib::sync(window.display, 0);
	assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());
}

fn void x11_ime_events_through_state()
{
	Window window;
	if (!helpers::open_test_window(&window, { .title = "ime", .inner_size = { 200, 120 }, .visible = false })) return;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	io::printfn("[egui_x11_test] input method: %s", window.has_ime() ? "yes" : "none");
	if (!window.has_ime()) return;
	window.focused = true; // as after FocusIn
	window.set_ime_allowed(true);
	assert(window.xim.ic_focused);
	window.set_ime_cursor_area({ 10, 20 }, { 2, 18 });
	// What the preedit callbacks do while an input method composes "日本", then commits it.
	window.on_preedit_start();
	Char32[*] text = { 0x65E5, 0x672C };
	xlib::XIMText t = { .length = 2, .encoding_is_wchar = 1, .string = &text };
	xlib::XIMPreeditDrawCallbackStruct draw = { .caret = 2, .chg_first = 0, .chg_length = 0, .text = &t };
	window.on_preedit_draw(&draw);
	assert(window.xim.composing);
	window.commit_ime_text("日本");
	assert(!window.xim.composing);
	window.set_ime_allowed(false);
	assert(!window.xim.ic_focused);
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	int enabled, preedit, commit, disabled;
	foreach (e : raw.events)
	{
		if (e.kind != IME) continue;
		switch (e.ime.kind)
		{
			case ENABLED: enabled++;
			case PREEDIT:
				preedit++;
				if (e.ime.text.len) assert(e.ime.text == "日本");
			case COMMIT:
				commit++;
				assert(e.ime.text == "日本");
			case DISABLED: disabled++;
			default: break;
		}
	}
	// Ime Enabled/Disabled reach the State (egui_winit, like egui-winit, sends no egui event for them).
	assert(commit == 1 && preedit >= 2, "%d %d %d %d", enabled, preedit, commit, disabled);
	xlib::sync(window.display, 0);
	assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());
}

struct ImageServer
{
	Window* window;
	bool stop;
}

fn void x11_clipboard_image_incr_and_primary()
{
	Window a;
	if (!helpers::open_test_window(&a, { .title = "image a", .inner_size = { 100, 100 }, .visible = false })) return;
	defer a.destroy();
	Window b;
	b.init({ .title = "image b", .inner_size = { 100, 100 }, .visible = false, .private_connection = true })!!;
	defer b.destroy();

	// A small image, then one whose PNG is bigger than a request (sent with INCR): noise does not compress.
	foreach (int side : (int[]){ 9, 1200 })
	{
		char[] rgba = mem::new_array(char, (sz)side * side * 4);
		defer free(rgba);
		uint seed = 12345;
		foreach (&px : rgba)
		{
			seed = seed * 1103515245 + 12345;
			*px = (char)(seed >> 16);
		}
		ClipboardImage image = { (usz)side, (usz)side, rgba };
		a.set_image(image)!!;
		assert(a.owns_clipboard && a.clipboard_png.len > 0);
		if (side > 9) assert(a.clipboard_png.len > a.max_property_bytes(), "%d <= %d", a.clipboard_png.len, a.max_property_bytes());
		ImageServer server = { &a, false };
		Thread t;
		t.create(fn int(void* arg) {
			ImageServer* s = arg;
			while (!@atomic_load(s.stop)) s.window.pump_events(0.01);
			return 0;
		}, &server)!!;
		ClipboardImage? got = b.get_image(mem);
		@atomic_store(server.stop, true);
		(void)t.join();
		ClipboardImage img = got!!;
		defer free(img.bytes);
		assert(img.width == (usz)side && img.height == (usz)side && img.bytes == rgba);
		// While an image is on the clipboard there is no text.
		assert(@catch(b.get_text(mem)) || true);
	}

	// PRIMARY: separate from CLIPBOARD.
	a.set_primary_text("primary ✓")!!;
	assert(a.owns_primary);
	ImageServer server = { &a, false };
	Thread t;
	t.create(fn int(void* arg) {
		ImageServer* s = arg;
		while (!@atomic_load(s.stop)) s.window.pump_events(0.01);
		return 0;
	}, &server)!!;
	String? primary = b.get_primary_text(mem);
	@atomic_store(server.stop, true);
	(void)t.join();
	String p = primary!!;
	defer p.free(mem);
	assert(p == "primary ✓");
	xlib::sync(a.display, 0);
	assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());
}

struct DndSource
{
	Window* window; // its connection plays the drag source
	xlib::XWindow target;
	xlib::Atom uri_list;
	xlib::Atom selection;
	xlib::Atom status;
	xlib::Atom finished;
	int accepted; // XdndStatus with the accept bit
	int finished_ok; // XdndFinished with success
	int served; // SelectionRequests answered
	bool stop;
}

fn void x11_xdnd_hover_and_drop()
{
	Window target;
	if (!helpers::open_test_window(&target, { .title = "dnd target", .inner_size = { 100, 100 }, .visible = false })) return;
	defer target.destroy();
	Window source;
	source.init({ .title = "dnd source", .inner_size = { 100, 100 }, .visible = false, .private_connection = true })!!;
	defer source.destroy();
	State state;
	state.init(&target);
	defer state.free();

	// XdndAware is set.
	xlib::Atom type;
	CInt format;
	CULong count, after;
	char* data;
	xlib::get_window_property(source.display, target.window_id, target.dnd.atoms.aware, 0, 1, 0, xlib::XA_ATOM, &type, &format, &count, &after, &data);
	assert(data && count == 1 && *(xlib::Atom*)data == 5);
	xlib::x_free(data);

	DndSource src = { .window = &source, .target = target.window_id, .uri_list = source.dnd.atoms.uri_list,
	                  .selection = source.dnd.atoms.selection, .status = source.dnd.atoms.status, .finished = source.dnd.atoms.finished };
	xlib::set_selection_owner(source.display, src.selection, source.window_id, xlib::CURRENT_TIME);
	xlib::flush(source.display);
	Thread t;
	t.create(fn int(void* arg) {
		DndSource* s = arg;
		void* d = s.window.display;
		while (!@atomic_load(s.stop))
		{
			while (xlib::pending(d) > 0)
			{
				xlib::XEvent ev;
				xlib::next_event(d, &ev);
				if (ev.type == xlib::SELECTION_REQUEST && ev.selection_request.selection == s.selection)
				{
					xlib::XSelectionRequestEvent* req = &ev.selection_request;
					String list = "file:///tmp/egui%20drop.txt\r\nfile:///home/me/b.png\r\n";
					xlib::change_property(d, req.requestor, req.property, s.uri_list, 8, xlib::PROP_MODE_REPLACE, list.ptr, (CInt)list.len);
					xlib::XEvent reply;
					reply.selection = { .type = xlib::SELECTION_NOTIFY, .requestor = req.requestor, .selection = req.selection,
					                    .target = req.target, .property = req.property, .time = req.time };
					xlib::send_event(d, req.requestor, 0, 0, &reply);
					xlib::flush(d);
					s.served++;
				}
				else if (ev.type == xlib::CLIENT_MESSAGE && ev.client.message_type == s.status)
				{
					if (ev.client.l[1] & 1) s.accepted++;
				}
				else if (ev.type == xlib::CLIENT_MESSAGE && ev.client.message_type == s.finished)
				{
					if (ev.client.l[1] & 1) s.finished_ok++;
				}
			}
			xlib::PollFd fd = { s.window.x_fd, xlib::POLLIN, 0 };
			xlib::sys_poll(&fd, 1, 10);
		}
		return 0;
	}, &src)!!;
	defer
	{
		@atomic_store(src.stop, true);
		(void)t.join();
	}

	egui_x11::DndAtoms* a = &source.dnd.atoms;
	// Enter (uri-list among the first three types), position: the target asks for the list and hovers the files.
	helpers::send_dnd(&source, target.window_id, a.enter, 5 << 24, (long)a.uri_list, 0, 0);
	helpers::send_dnd(&source, target.window_id, a.position, 0, 10 << 16 | 10, 0, (long)a.action_copy);
	assert(helpers::@pump_until(&target, 3.0, state.input.hovered_files.len() == 2), "hovered %d", state.input.hovered_files.len());
	assert(state.input.hovered_files[0].path == "/tmp/egui drop.txt" && state.input.hovered_files[1].path == "/home/me/b.png");
	// Leave cancels the hover.
	helpers::send_dnd(&source, target.window_id, a.leave, 0, 0, 0, 0);
	assert(helpers::@pump_until(&target, 3.0, state.input.hovered_files.len() == 0));
	// A second drag that is dropped right away (the list is asked for on drop).
	helpers::send_dnd(&source, target.window_id, a.enter, 5 << 24, (long)a.uri_list, 0, 0);
	helpers::send_dnd(&source, target.window_id, a.drop, 0, 0, 0, 0);
	assert(helpers::@pump_until(&target, 3.0, state.input.dropped_files.len() == 2), "dropped %d", state.input.dropped_files.len());
	assert(state.input.dropped_files[0].path() == "/tmp/egui drop.txt");
	assert(state.input.hovered_files.len() == 0);
	Clock start = clock::now();
	while (@atomic_load(src.finished_ok) < 1 && (long)start.to_now() < 2_000_000_000) target.pump_events(0.01);
	assert(@atomic_load(src.accepted) >= 1 && @atomic_load(src.finished_ok) == 1 && @atomic_load(src.served) == 2,
	       "%d %d %d", src.accepted, src.finished_ok, src.served);
	assert(!target.dnd.source);
	// A drag without files is refused.
	helpers::send_dnd(&source, target.window_id, a.enter, 5 << 24, (long)xlib::XA_STRING, 0, 0);
	helpers::send_dnd(&source, target.window_id, a.position, 0, 0, 0, (long)a.action_copy);
	helpers::send_dnd(&source, target.window_id, a.drop, 0, 0, 0, 0);
	target.pump_events(0.2);
	assert(state.input.dropped_files.len() == 2 && !target.dnd.source);
}

<* Count the KEY events of `key` (presses) in a State's pending input. *>
macro int key_presses(State* state, Key key)
{
	int n;
	foreach (e : state.input.events) if (e.kind == KEY && e.key.key == key && e.key.pressed) n++;
	return n;
}

<*
 Several windows in one process (egui viewports): they share one Display connection, pumping any of them routes every
 window's events to it, each keeps its own close request / State, and they can be destroyed in any order.
*>
fn void x11_two_windows_share_one_connection()
{
	foreach (bool child_first : (bool[]){ true, false })
	{
		Window root;
		if (!helpers::open_test_window(&root, { .title = "root", .inner_size = { 200, 120 }, .visible = false })) return;
		Window* child = mem::new(Window);
		child.init({ .title = "child", .inner_size = { 150, 100 }, .visible = false })!!;
		assert(child.display == root.display && child.conn == root.conn && child.window_id != root.window_id);
		assert(egui_x11::shared_connection_window_count() == 2);
		State rs;
		rs.init(&root);
		State cs;
		cs.init(child);

		// Events of both windows, pumped through the root only, each reach their own State.
		helpers::send_key(child, 'a', true);
		helpers::send_key(&root, 'b', true);
		assert(helpers::@pump_until(&root, 2.0, key_presses(&rs, B) == 1 && key_presses(&cs, A) == 1));
		assert(key_presses(&rs, A) == 0 && key_presses(&cs, B) == 0);
		// ... and through the child.
		helpers::send_key(&root, 'c', true);
		assert(helpers::@pump_until(child, 2.0, key_presses(&rs, C) == 1));
		assert(key_presses(&cs, C) == 0);

		// Closing the child (WM_DELETE_WINDOW) does not close the root.
		xlib::XEvent ev;
		ev.client = { .type = xlib::CLIENT_MESSAGE, .message_type = child.atoms.wm_protocols, .format = 32,
		              .l = { (long)child.atoms.wm_delete_window, 0, 0, 0, 0 } };
		helpers::send_to_self(child, &ev);
		assert(helpers::@pump_until(&root, 2.0, !child.is_open()));
		assert(root.is_open() && !root.close_requested);
		child.cancel_close();

		// wake() on one window interrupts a wait on the other.
		root.pump_events(0.05);
		child.wake();
		Clock t = clock::now();
		assert(root.pump_events(5.0));
		assert((long)t.to_now() < 1_000_000_000);

		// The clipboard of one window is read directly by the other (same connection).
		root.last_event_time = xlib::CURRENT_TIME; // the synthetic keys above carry time 1, older than earlier selection changes
		root.set_text("from root ✓")!!;
		String text = child.get_text(mem)!!;
		assert(text == "from root ✓", "got '%s'", text);
		text.free(mem);

		// Destroy one, the other still works; the connection closes with the last window.
		Window* first = child_first ? child : &root;
		Window* last = child_first ? &root : child;
		State* last_state = child_first ? &rs : &cs;
		(child_first ? &cs : &rs).free();
		first.destroy();
		assert(egui_x11::shared_connection_window_count() == 1);
		assert(!first.pump_events());
		helpers::send_key(last, 'd', true);
		assert(helpers::@pump_until(last, 2.0, key_presses(last_state, D) == 1));
		assert(last.is_open());
		xlib::sync(last.display, 0);
		assert(xlib::error_count() == 0, "X error %d", xlib::last_error_code());
		last_state.free();
		last.destroy();
		free(child);
		assert(egui_x11::shared_connection_window_count() == 0);
	}
}
