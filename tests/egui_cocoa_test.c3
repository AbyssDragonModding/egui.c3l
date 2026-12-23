module egui_cocoa_test @test @feat(MACOS);
import egui, emath, egui_winit, egui_cocoa, egui_cocoa::objc, egui_cocoa::cg;

fn void keycode_letters_digits()
{
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_A)!! == Key.A);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_Z)!! == Key.Z);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_Q)!! == Key.Q);
	assert(egui_cocoa::keycode_to_key(0x00)!! == Key.A);
	assert(egui_cocoa::keycode_to_key(0x08)!! == Key.C);
	assert(egui_cocoa::keycode_to_key(0x09)!! == Key.V);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_0)!! == Key.NUM0);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_5)!! == Key.NUM5);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_6)!! == Key.NUM6);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_KEYPAD_7)!! == Key.NUM7);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_F1)!! == Key.F1);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_F12)!! == Key.F12);
}

fn void keycode_named()
{
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ESCAPE)!! == Key.ESCAPE);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_RETURN)!! == Key.ENTER);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_KEYPAD_ENTER)!! == Key.ENTER);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_DELETE)!! == Key.BACKSPACE);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_FORWARD_DELETE)!! == Key.DELETE);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_LEFT_ARROW)!! == Key.ARROW_LEFT);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_DOWN_ARROW)!! == Key.ARROW_DOWN);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_PAGE_UP)!! == Key.PAGE_UP);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_MINUS)!! == Key.MINUS);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_KEYPAD_MINUS)!! == Key.MINUS);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_EQUAL)!! == Key.EQUALS);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_KEYPAD_PLUS)!! == Key.PLUS);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_LEFT_BRACKET)!! == Key.OPEN_BRACKET);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_QUOTE)!! == Key.QUOTE);
	assert(egui_cocoa::keycode_to_key(egui_cocoa::KVK_ANSI_GRAVE)!! == Key.BACKTICK);
}

fn void keycode_unknown()
{
	assert(@catch(egui_cocoa::keycode_to_key(egui_cocoa::KVK_SHIFT)) == NOT_FOUND);
	assert(@catch(egui_cocoa::keycode_to_key(egui_cocoa::KVK_COMMAND)) == NOT_FOUND);
	assert(@catch(egui_cocoa::keycode_to_key(egui_cocoa::KVK_FUNCTION)) == NOT_FOUND);
	assert(@catch(egui_cocoa::keycode_to_key(0x0A)) == NOT_FOUND);   // ISO section key
	assert(@catch(egui_cocoa::keycode_to_key(0xFF)) == NOT_FOUND);
}

fn void keycodes_are_distinct()
{
	// Every mapped code maps to exactly one key, and every letter/digit/F-key is reachable.
	bool[egui::NUM_KEYS] seen;
	for (int code = 0; code < 0x80; code++)
	{
		if (try key = egui_cocoa::keycode_to_key((ushort)code)) seen[key.ordinal] = true;
	}
	foreach (key : Key::values)
	{
		if (key.ordinal >= Key.NUM0.ordinal && key.ordinal <= Key.F12.ordinal) assert(seen[key.ordinal], "%s", key);
	}
}

fn void modifier_flags()
{
	Modifiers none = egui_cocoa::modifiers_from_flags(0);
	assert(none.is_none());
	Modifiers cmd = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_COMMAND);
	assert(cmd.command && cmd.mac_cmd && !cmd.ctrl && !cmd.alt && !cmd.shift);
	Modifiers ctrl = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_CONTROL);
	assert(ctrl.ctrl && !ctrl.command && !ctrl.mac_cmd);
	Modifiers all = egui_cocoa::modifiers_from_flags(1ul << 17 | 1ul << 18 | 1ul << 19 | 1ul << 20 | 1ul << 16);
	assert(all.shift && all.ctrl && all.alt && all.command && all.mac_cmd);
	Modifiers caps = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_CAPS_LOCK);
	assert(caps.is_none());
}

fn void text_filtering()
{
	assert(egui_cocoa::is_printable_char('a'));
	assert(egui_cocoa::is_printable_char(0x1F600));
	assert(!egui_cocoa::is_printable_char('\r'));
	assert(!egui_cocoa::is_printable_char(127));
	assert(!egui_cocoa::is_printable_char(0xF700));     // NSUpArrowFunctionKey
	assert(!egui_cocoa::is_printable_char(0xF8FF));

	Modifiers none = egui_cocoa::modifiers_from_flags(0);
	Modifiers cmd = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_COMMAND);
	Modifiers ctrl = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_CONTROL);
	Modifiers option = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_OPTION);
	assert(egui_cocoa::should_emit_text('a', none));
	assert(!egui_cocoa::should_emit_text('a', cmd));
	assert(!egui_cocoa::should_emit_text('a', ctrl));
	assert(egui_cocoa::should_emit_text(0xE5, option)); // option+a = å

	String s = egui_cocoa::filter_text(mem, "a\uF700é\r😀", none)!!;
	defer s.free(mem);
	assert(s == "aé😀", "%s", s);
	assert(@catch(egui_cocoa::filter_text(mem, "\uF701", none)) == NOT_FOUND);
	assert(@catch(egui_cocoa::filter_text(mem, "c", cmd)) == NOT_FOUND);
	assert(@catch(egui_cocoa::filter_text(mem, "", none)) == NOT_FOUND);
}

fn void shortcuts()
{
	Modifiers cmd = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_COMMAND);
	Modifiers cmd_opt = egui_cocoa::modifiers_from_flags(egui_cocoa::NS_MODIFIER_COMMAND | egui_cocoa::NS_MODIFIER_OPTION);
	Modifiers none = egui_cocoa::modifiers_from_flags(0);
	assert(egui_cocoa::is_copy_command(cmd, C));
	assert(!egui_cocoa::is_copy_command(none, C));
	assert(egui_cocoa::is_cut_command(cmd, X));
	assert(egui_cocoa::is_paste_command(cmd, V));
	assert(!egui_cocoa::is_paste_command(cmd_opt, V));
}

fn void cursor_and_buttons()
{
	assert(egui_cocoa::cursor_selector(DEFAULT) == "arrowCursor");
	assert(egui_cocoa::cursor_selector(NONE) == "");
	assert(egui_cocoa::cursor_selector(TEXT) == "IBeamCursor");
	assert(egui_cocoa::cursor_selector(POINTING_HAND) == "pointingHandCursor");
	foreach (icon : CursorIcon::values)
	{
		if (icon != NONE) assert(egui_cocoa::cursor_selector(icon).len() > 0, "%s", icon);
	}
	assert(egui_cocoa::button_from_number(0)!! == PointerButton.PRIMARY);
	assert(egui_cocoa::button_from_number(1)!! == PointerButton.SECONDARY);
	assert(egui_cocoa::button_from_number(2)!! == PointerButton.MIDDLE);
	assert(egui_cocoa::button_from_number(3)!! == PointerButton.EXTRA1);
	assert(egui_cocoa::button_from_number(4)!! == PointerButton.EXTRA2);
	assert(@catch(egui_cocoa::button_from_number(7)) == NOT_FOUND);
}

fn void geometry_and_wheel()
{
	Pos2 p = egui_cocoa::flip_point(10, 30, 200);
	assert(p.x == 10 && p.y == 170);
	assert(egui_cocoa::points_to_px(800, 2.0) == 1600);
	assert(egui_cocoa::points_to_px(100.25, 2.0) == 201);
	assert(egui_cocoa::points_to_px(-3, 2.0) == 0);

	Event line = egui_cocoa::wheel_event(0, 2, false, {});
	assert(line.kind == MOUSE_WHEEL && line.wheel.unit == LINE && line.wheel.delta.y == 2.0f);
	Event point = egui_cocoa::wheel_event(-4.5, 12, true, {});
	assert(point.wheel.unit == POINT && point.wheel.delta.x == -4.5f && point.wheel.delta.y == 12.0f);
}

fn void winit_translations()
{
	ModifiersState m = egui_cocoa::modifiers_state_from_flags(egui_cocoa::NS_MODIFIER_COMMAND | egui_cocoa::NS_MODIFIER_SHIFT);
	assert(m.super_key && m.shift_key && !m.control_key && !m.alt_key);
	assert(egui_cocoa::cocoa_button_to_mouse_button(0) == LEFT);
	assert(egui_cocoa::cocoa_button_to_mouse_button(1) == RIGHT);
	assert(egui_cocoa::cocoa_button_to_mouse_button(3) == BACK);
	assert(egui_cocoa::cocoa_button_to_mouse_button(7) == OTHER);
	// Without a window (and without AppKit loaded) the WinitWindow queries fail softly.
	egui_cocoa::Window window;
	WinitWindow w = &window;
	assert(@catch(w.outer_position()) && @catch(w.current_monitor()));
	assert(w.inner_size() == (uint[<2>]){ 0, 0 });
}

fn void logical_key_follows_the_layout()
{
	// Named keys keep their key code.
	assert(egui_cocoa::logical_key_from_characters("\uF702", true, Key.ARROW_LEFT)!! == Key.ARROW_LEFT);
	assert(egui_cocoa::logical_key_from_characters("\r", true, Key.ENTER)!! == Key.ENTER);
	// Character keys follow what the layout types: the US Y position types "z" on a German layout.
	assert(egui_cocoa::logical_key_from_characters("z", true, Key.Y)!! == Key.Z);
	assert(egui_cocoa::logical_key_from_characters("Q", true, Key.A)!! == Key.Q); // AZERTY
	assert(egui_cocoa::logical_key_from_characters("!", true, Key.NUM1)!! == Key.EXCLAMATIONMARK);
	// No egui key for the character, a dead key ("") or several characters: the physical key.
	assert(egui_cocoa::logical_key_from_characters("ß", true, Key.MINUS)!! == Key.MINUS);
	assert(egui_cocoa::logical_key_from_characters("", true, Key.BACKTICK)!! == Key.BACKTICK);
	assert(egui_cocoa::logical_key_from_characters("ab", true, Key.A)!! == Key.A);
	assert(@catch(egui_cocoa::logical_key_from_characters("ß", false, Key.A)));
	assert(egui_cocoa::logical_key_from_characters("a", false, Key.B)!! == Key.A);
}

fn void ime_key_forwarding()
{
	egui_cocoa::ImeState s = GROUND;
	// Plain typing without a composition: the key reaches egui.
	assert(egui_cocoa::ime_key_reaches_app(GROUND, &s, false) && s == GROUND);
	// The key started (or continued) a composition: egui does not get it.
	s = PREEDIT;
	assert(!egui_cocoa::ime_key_reaches_app(GROUND, &s, false));
	// It committed: consumed, back to GROUND.
	s = COMMITTED;
	assert(!egui_cocoa::ime_key_reaches_app(PREEDIT, &s, false) && s == GROUND);
	// It cleared the preedit (PREEDIT -> GROUND): consumed, unless doCommandBySelector: forwarded it.
	s = GROUND;
	assert(!egui_cocoa::ime_key_reaches_app(PREEDIT, &s, false));
	assert(egui_cocoa::ime_key_reaches_app(PREEDIT, &s, true));
	// First preedit after DISABLED.
	s = PREEDIT;
	assert(!egui_cocoa::ime_key_reaches_app(DISABLED, &s, false));
}

fn void ime_rect_and_cursor_geometry()
{
	// 20x40 px at (100, 50) px on a 2x display, in a 300 pt high view: bottom-left origin points.
	NSRect r = egui_cocoa::ime_rect_in_view({ 100, 50 }, { 20, 40 }, 2.0, 300);
	assert(r.origin.x == 50 && r.size.width == 10 && r.size.height == 20 && r.origin.y == 300 - 25 - 20);
	NSPoint p = cg::global_point({ 200, 100 }, { 10, 20 }, 2.0);
	assert(p.x == 105 && p.y == 60);
	char[*] rgba = { 255, 0, 0, 255,  0, 255, 0, 128,  10, 20, 30, 0 };
	char[12] out;
	egui_cocoa::premultiply_rgba(rgba[..], out[..]);
	assert(out[0] == 255 && out[3] == 255);
	assert(out[5] == 128 && out[7] == 128 && out[4] == 0);
	assert(out[8] == 0 && out[11] == 0);
}

fn void cursor_selectors_like_winit()
{
	assert(egui_cocoa::cursor_selector(HELP) == "_helpCursor");
	assert(egui_cocoa::cursor_selector(ZOOM_IN) == "_zoomInCursor" && egui_cocoa::cursor_selector(ZOOM_OUT) == "_zoomOutCursor");
	assert(egui_cocoa::cursor_selector(MOVE) == "_moveCursor" && egui_cocoa::cursor_selector(WAIT) == "busyButClickableCursor");
	assert(egui_cocoa::cursor_selector(NONE) == "");
}

<*
 Several windows in one process (egui viewports): each keeps its own close request and State, the pump of either
 serves both, and either can be destroyed first. Skipped without Cocoa (this suite is type-checked on other hosts).
*>
fn void two_windows()
{
	foreach (bool child_first : (bool[]){ true, false })
	{
		egui_cocoa::Window root;
		if (catch err = root.init({ .title = "root", .inner_size = { 200, 120 }, .visible = false, .decorations = true }))
		{
			assert(err == egui_cocoa::COCOA_UNAVAILABLE);
			return;
		}
		egui_cocoa::Window* child = mem::new(egui_cocoa::Window);
		child.init({ .title = "child", .inner_size = { 150, 100 }, .visible = false, .decorations = true })!!;
		egui_cocoa::State rs;
		rs.init(&root);
		egui_cocoa::State cs;
		cs.init(child);
		assert(root.ns_window != child.ns_window);
		child.apply_viewport_command(&&viewport_command::close());
		assert(!child.is_open() && root.is_open() && root.pump_events(0.01));
		child.cancel_close();
		egui_cocoa::Window* first = child_first ? child : &root;
		egui_cocoa::Window* last = child_first ? &root : child;
		(child_first ? &cs : &rs).free();
		first.destroy();
		assert(!first.pump_events() && last.pump_events(0.01));
		(child_first ? &rs : &cs).free();
		last.destroy();
		free(child);
	}
}
