module egui_win32_test @test @feat(WIN32);
import egui, emath, egui_winit, egui_win32, egui_win32::ffi, std::math @norecurse, std::collections::list;

alias Window = egui_win32::Window;
alias State = egui_win32::State;

fn void vk_to_key_letters_digits()
{
	assert(egui_win32::vk_to_key('A')!! == Key.A);
	assert(egui_win32::vk_to_key('Z')!! == Key.Z);
	assert(egui_win32::vk_to_key('0')!! == Key.NUM0);
	assert(egui_win32::vk_to_key('9')!! == Key.NUM9);
	assert(egui_win32::vk_to_key(ffi::VK_NUMPAD0 + 7)!! == Key.NUM7);
	assert(egui_win32::vk_to_key(ffi::VK_F1)!! == Key.F1);
	assert(egui_win32::vk_to_key(ffi::VK_F12)!! == Key.F12);
}

fn void vk_to_key_named()
{
	assert(egui_win32::vk_to_key(ffi::VK_ESCAPE)!! == Key.ESCAPE);
	assert(egui_win32::vk_to_key(ffi::VK_RETURN)!! == Key.ENTER);
	assert(egui_win32::vk_to_key(ffi::VK_BACK)!! == Key.BACKSPACE);
	assert(egui_win32::vk_to_key(ffi::VK_LEFT)!! == Key.ARROW_LEFT);
	assert(egui_win32::vk_to_key(ffi::VK_DOWN)!! == Key.ARROW_DOWN);
	assert(egui_win32::vk_to_key(ffi::VK_PRIOR)!! == Key.PAGE_UP);
	assert(egui_win32::vk_to_key(ffi::VK_NEXT)!! == Key.PAGE_DOWN);
	assert(egui_win32::vk_to_key(ffi::VK_OEM_MINUS)!! == Key.MINUS);
	assert(egui_win32::vk_to_key(ffi::VK_SUBTRACT)!! == Key.MINUS);
	assert(egui_win32::vk_to_key(ffi::VK_OEM_PLUS)!! == Key.EQUALS);
	assert(egui_win32::vk_to_key(ffi::VK_ADD)!! == Key.PLUS);
	assert(egui_win32::vk_to_key(ffi::VK_OEM_4)!! == Key.OPEN_BRACKET);
	assert(egui_win32::vk_to_key(ffi::VK_OEM_7)!! == Key.QUOTE);
}

fn void vk_to_key_unknown()
{
	assert(@catch(egui_win32::vk_to_key(ffi::VK_SHIFT)) == NOT_FOUND);
	assert(@catch(egui_win32::vk_to_key(ffi::VK_LWIN)) == NOT_FOUND);
	assert(@catch(egui_win32::vk_to_key(0xFF)) == NOT_FOUND);
}

fn void cursor_mapping()
{
	assert(egui_win32::cursor_icon_to_idc(DEFAULT) == ffi::IDC_ARROW);
	assert(egui_win32::cursor_icon_to_idc(NONE) == 0);
	assert(egui_win32::cursor_icon_to_idc(POINTING_HAND) == ffi::IDC_HAND);
	assert(egui_win32::cursor_icon_to_idc(TEXT) == ffi::IDC_IBEAM);
	assert(egui_win32::cursor_icon_to_idc(RESIZE_HORIZONTAL) == ffi::IDC_SIZEWE);
	assert(egui_win32::cursor_icon_to_idc(RESIZE_NW_SE) == ffi::IDC_SIZENWSE);
	foreach (icon : CursorIcon::values)
	{
		if (icon != NONE) assert(egui_win32::cursor_icon_to_idc(icon) != 0, "%s", icon);
	}
}

fn void utf16_decoder()
{
	Utf16Decoder d;
	assert(d.push('a')!! == 'a');
	assert(d.push(0xE9)!! == 0xE9);                     // é
	assert(@catch(d.push(0xD83D)) == egui_win32::INCOMPLETE_UTF16);
	assert(d.push(0xDE00)!! == 0x1F600);                // 😀
	assert(@catch(d.push(0xDE00)) == egui_win32::INCOMPLETE_UTF16); // unpaired low surrogate
	assert(@catch(d.push(0xD83D)) == egui_win32::INCOMPLETE_UTF16);
	assert(d.push('b')!! == 'b');                       // a lone high surrogate is dropped
}

fn void printable_and_shortcuts()
{
	assert(egui_win32::is_printable_char('a'));
	assert(egui_win32::is_printable_char(0x1F600));
	assert(!egui_win32::is_printable_char(8));
	assert(!egui_win32::is_printable_char(127));
	assert(!egui_win32::is_printable_char('\r'));
	assert(!egui_win32::is_printable_char(0xF700));     // private use area

	Modifiers none = egui_win32::modifiers_from(false, false, false);
	Modifiers ctrl = egui_win32::modifiers_from(false, true, false);
	Modifiers altgr = egui_win32::modifiers_from(true, true, false);
	assert(ctrl.command && ctrl.ctrl && !ctrl.alt);
	assert(egui_win32::should_emit_text('a', none));
	assert(!egui_win32::should_emit_text('a', ctrl));   // ctrl+A is a shortcut, not text
	assert(egui_win32::should_emit_text('@', altgr));   // AltGr = ctrl+alt types characters

	Modifiers shift = egui_win32::modifiers_from(false, false, true);
	assert(egui_win32::is_copy_command(ctrl, C));
	assert(egui_win32::is_copy_command(ctrl, INSERT));
	assert(!egui_win32::is_copy_command(none, C));
	assert(egui_win32::is_cut_command(ctrl, X));
	assert(egui_win32::is_cut_command(shift, DELETE));
	assert(egui_win32::is_paste_command(ctrl, V));
	assert(egui_win32::is_paste_command(shift, INSERT));
	assert(!egui_win32::is_paste_command(altgr, V));
}

fn void char32_to_utf8()
{
	String s = egui_win32::char32_to_string(mem, 0x1F600)!!;
	defer s.free(mem);
	assert(s == "😀");
	String e = egui_win32::char32_to_string(mem, 0xE9)!!;
	defer e.free(mem);
	assert(e == "é" && e.len == 2);
}

<* Creates a real (hidden) window and feeds it messages through the normal message pump. *>
fn void window_and_state_roundtrip()
{
	Window window;
	window.init({ .title = "egui_win32 test ✓", .inner_size = { 320, 200 }, .resizable = true, .visible = false, .decorations = true })!!;
	defer window.destroy();
	State state;
	state.init(&window, 4096);
	defer state.free();

	float ppp = window.pixels_per_point();
	assert(ppp >= 1.0f);
	sz[2] px = window.inner_size_px();
	assert(math::abs((float)px[0] - 320 * ppp) <= 1.0f && math::abs((float)px[1] - 200 * ppp) <= 1.0f, "size %s", px);
	assert(window.is_open());

	iptr lp = (iptr)((40 << 16) | 30);  // x = 30 px, y = 40 px
	ffi::post_message_w(window.hwnd(), ffi::WM_MOUSEMOVE, 0, lp);
	ffi::post_message_w(window.hwnd(), ffi::WM_LBUTTONDOWN, 1, lp);
	ffi::post_message_w(window.hwnd(), ffi::WM_LBUTTONUP, 0, lp);
	ffi::post_message_w(window.hwnd(), ffi::WM_MOUSEWHEEL, (uptr)(240 << 16), 0);
	ffi::post_message_w(window.hwnd(), ffi::WM_CHAR, 0xD83D, 1);
	ffi::post_message_w(window.hwnd(), ffi::WM_CHAR, 0xDE00, 1);
	ffi::post_message_w(window.hwnd(), ffi::WM_KEYUP, ffi::VK_ESCAPE, (iptr)0xC0000001);
	assert(window.pump_events(0.1));

	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.pixels_per_point == ppp);
	assert(raw.screen_rect.min.x == 0 && math::abs(raw.screen_rect.width() - (float)px[0] / ppp) < 0.01f);
	assert(raw.max_texture_side == 4096);
	assert(raw.time >= 0.0);

	bool moved, down, up, wheel, text, key;
	foreach (e : raw.events)
	{
		switch (e.kind)
		{
			case POINTER_MOVED:
				moved = true;
				assert(e.pos.x == 30 / ppp && e.pos.y == 40 / ppp);
			case POINTER_BUTTON:
				assert(e.button.button == PRIMARY);
				if (e.button.pressed) { down = true; } else { up = true; }
			case MOUSE_WHEEL:
				wheel = true;
				assert(e.wheel.unit == LINE && e.wheel.delta.y == 2.0f && e.wheel.delta.x == 0.0f);
			case TEXT:
				text = true;
				assert(e.text == "😀");
			case KEY:
				key = true;
				assert(e.key.key == ESCAPE && !e.key.pressed && !e.key.repeat);
			default:
				break;
		}
	}
	assert(moved && down && up && wheel && text && key);

	// Events were moved out: the next frame starts empty.
	RawInput next = state.take_egui_input(&window);
	defer next.free(mem);
	assert(next.events.len() == 0);

	// Closing.
	ffi::post_message_w(window.hwnd(), ffi::WM_CLOSE, 0, 0);
	assert(!window.pump_events(0.1));
	window.cancel_close();
	assert(window.is_open());
	window.request_close();
	assert(!window.pump_events());
}

fn void platform_output_cursor()
{
	Window window;
	window.init({ .title = "cursor", .inner_size = { 100, 100 }, .visible = false })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	// The cursor is only applied while the pointer is over the window (a real WM_MOUSEMOVE over a hidden window is
	// followed by WM_MOUSELEAVE at once, so tell the State directly).
	window.pointer_in_window = true;
	state.on_window_event(&window, &&window_event::cursor_moved({ 10, 10 }));
	PlatformOutput out = { .cursor_icon = TEXT };
	state.handle_platform_output(&window, &out);
	assert(state.is_pointer_in_window());
	assert(state.current_cursor_icon == TEXT && window.cursor == TEXT);
	out.cursor_icon = NONE;
	state.handle_platform_output(&window, &out);
	assert(!window.cursor_visible, "CursorIcon NONE hides the cursor");
	assert(window.title() == "cursor");
	window.set_title("renamed ✓");
	assert(window.title() == "renamed ✓");
	ViewportCommand cmd = { .kind = CLOSE };
	window.apply_viewport_command(&cmd);
	assert(!window.is_open());
}

<* An undecorated window has no non-client area; DECORATIONS(true) brings the frame back. *>
fn void undecorated_window()
{
	Window window;
	window.init({ .title = "undecorated", .inner_size = { 300, 200 }, .resizable = true, .visible = false, .decorations = false })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();

	ffi::WinRect client, outer;
	ffi::get_client_rect(window.hwnd(), &client);
	ffi::get_window_rect(window.hwnd(), &outer);
	assert(client.right - client.left == outer.right - outer.left, "no side borders");
	assert(client.bottom - client.top == outer.bottom - outer.top, "no title bar");
	float ppp = window.pixels_per_point();
	assert(math::abs((float)window.inner_size_px()[0] - 300 * ppp) <= 1.0f);

	RawInput raw = state.take_egui_input(&window);
	assert(!raw.viewport.decorated && !raw.viewport.maximized && !raw.viewport.minimized);
	raw.free(mem);

	window.apply_viewport_command(&&viewport_command::decorations(true));
	ffi::get_client_rect(window.hwnd(), &client);
	ffi::get_window_rect(window.hwnd(), &outer);
	assert(outer.bottom - outer.top > client.bottom - client.top, "title bar is back");
	raw = state.take_egui_input(&window);
	assert(raw.viewport.decorated);
	raw.free(mem);
}

<* The WinitWindow side of the window: sizes, positions, monitors and egui_winit's lib.rs helpers. *>
fn void winit_window_queries()
{
	Window window;
	window.init({ .title = "queries", .inner_size = { 320, 200 }, .resizable = true, .visible = false, .decorations = true })!!;
	defer window.destroy();
	WinitWindow w = &window;
	assert(w.scale_factor() == (double)window.pixels_per_point());
	uint[<2>] inner = w.inner_size();
	assert(inner.x == (uint)window.inner_size_px()[0] && inner.y == (uint)window.inner_size_px()[1]);
	uint[<2>] outer = w.outer_size();
	assert(outer.x >= inner.x && outer.y > inner.y, "a decorated window has a frame");
	int[<2>] ip = w.inner_position()!!;
	int[<2>] op = w.outer_position()!!;
	assert(ip.y > op.y, "the client area is below the title bar");
	assert(w.title() == "queries");
	assert(!w.is_visible()!! && !w.is_fullscreen() && w.is_decorated());

	Vec2 px = egui_winit::screen_size_in_pixels(w);
	assert(px.x == (float)inner.x && px.y == (float)inner.y);
	float ppp = egui_winit::pixels_per_point(null, w);
	assert(ppp == window.pixels_per_point());
	Rect r = egui_winit::inner_rect_in_points(w, ppp)!!;
	assert(math::abs(r.width() - (float)inner.x / ppp) < 0.01f);
	Rect o = egui_winit::outer_rect_in_points(w, ppp)!!;
	assert(o.contains_rect(r));

	MonitorHandle m = w.current_monitor()!!;
	assert(m.size.x > 0 && m.size.y > 0 && m.scale_factor >= 1.0);
	@pool()
	{
		MonitorHandle[] all = w.available_monitors(tmem);
		assert(all.len >= 1);
		assert(all[0].position == { 0, 0 }, "the primary monitor comes first");
	};

	ViewportInfo info;
	egui_winit::update_viewport_info(&info, null, w, true);
	assert(info.has_inner_rect && info.has_outer_rect && info.title == "queries");
	assert(info.native_pixels_per_point == ppp && !info.fullscreen && !info.minimized && info.decorated);
	assert(info.monitor_size.x > 0);
}

<* egui's viewport commands, applied through egui_winit's process_viewport_command. *>
fn void viewport_commands()
{
	Window window;
	window.init({ .title = "commands", .inner_size = { 300, 200 }, .resizable = true, .visible = false, .decorations = true })!!;
	defer window.destroy();
	float ppp = window.pixels_per_point();

	window.apply_viewport_command(&&viewport_command::title("new title ✓"));
	assert(window.title() == "new title ✓");

	window.apply_viewport_command(&&viewport_command::inner_size({ 250, 150 }));
	assert(math::abs((float)window.inner_size_px()[0] - 250 * ppp) <= 1.0f);
	assert(math::abs((float)window.inner_size_px()[1] - 150 * ppp) <= 1.0f);

	window.apply_viewport_command(&&viewport_command::min_inner_size({ 100, 80 }));
	assert(math::abs(window.min_inner_size.x - 100) < 0.5f && math::abs(window.min_inner_size.y - 80) < 0.5f);
	window.apply_viewport_command(&&viewport_command::max_inner_size({ 400, 300 }));
	assert(math::abs(window.max_inner_size.x - 400) < 0.5f);
	window.apply_viewport_command(&&viewport_command::inner_size({ 600, 600 }));
	assert((float)window.inner_size_px()[0] <= 400 * ppp + 1, "max_inner_size limits the size");

	window.apply_viewport_command(&&viewport_command::resizable(false));
	assert(!window.resizable && (window.style & ffi::WS_THICKFRAME) == 0);
	window.apply_viewport_command(&&viewport_command::resizable(true));
	assert((window.style & ffi::WS_THICKFRAME) != 0);
	window.apply_viewport_command(&&viewport_command::enable_buttons(true, false, true));
	assert((window.style & ffi::WS_MINIMIZEBOX) == 0 && (window.style & ffi::WS_MAXIMIZEBOX) != 0);

	window.apply_viewport_command(&&viewport_command::outer_position({ 40, 60 }));
	int[<2>] pos = window.outer_position()!!;
	assert(math::abs(pos.x - (int)(40 * ppp)) <= 1 && math::abs(pos.y - (int)(60 * ppp)) <= 1, "%s", pos);

	window.apply_viewport_command(&&viewport_command::window_level(ALWAYS_ON_TOP));
	assert(window.level == ALWAYS_ON_TOP);
	window.apply_viewport_command(&&viewport_command::window_level(NORMAL));

	char[4 * 4 * 4] pixels;
	foreach (i, &p : pixels) *p = (char)(i * 3);
	window.apply_viewport_command(&&viewport_command::icon({ .rgba = pixels[..], .width = 4, .height = 4 }));
	assert(window.icon_big != null, "an HICON was made from the RGBA");
	window.apply_viewport_command(&&viewport_command::no_icon());
	assert(window.icon_big == null);

	window.apply_viewport_command(&&viewport_command::fullscreen(true));
	assert(window.is_fullscreen());
	MonitorHandle m = window.current_monitor()!!;
	assert(window.outer_size() == m.size, "fullscreen covers the monitor");
	window.apply_viewport_command(&&viewport_command::fullscreen(false));
	assert(!window.is_fullscreen());
	assert(math::abs((float)window.inner_size_px()[0] - 400 * ppp) <= 2.0f, "the size is restored");

	window.apply_viewport_command(&&viewport_command::maximized(true));
	assert(window.pending_maximize && !window.is_maximized(), "a hidden window maximizes when shown");
	window.apply_viewport_command(&&viewport_command::maximized(false));

	window.apply_viewport_command(&&viewport_command::transparent(true));
	window.apply_viewport_command(&&viewport_command::ime_allowed(true));
	assert(window.ime_allowed);
	window.apply_viewport_command(&&viewport_command::ime_rect(rect::from_min_size({ 10, 10 }, { 5, 20 })));
	window.apply_viewport_command(&&viewport_command::ime_allowed(false));
	window.apply_viewport_command(&&(ViewportCommand){ .kind = CURSOR_VISIBLE, .flag = false });
	assert(!window.cursor_visible);
	window.apply_viewport_command(&&(ViewportCommand){ .kind = MOUSE_PASSTHROUGH, .flag = true });
	assert((ffi::get_window_long_ptr_w(window.hwnd(), ffi::GWL_EXSTYLE) & (iptr)ffi::WS_EX_TRANSPARENT) != 0);
	window.apply_viewport_command(&&(ViewportCommand){ .kind = MOUSE_PASSTHROUGH, .flag = false });
	assert((ffi::get_window_long_ptr_w(window.hwnd(), ffi::GWL_EXSTYLE) & (iptr)ffi::WS_EX_TRANSPARENT) == 0);
	window.apply_viewport_command(&&viewport_command::set_theme(DARK));
	assert(window.theme() == DARK);
	window.apply_viewport_command(&&(ViewportCommand){ .kind = CONTENT_PROTECTED, .flag = true });
	window.apply_viewport_command(&&viewport_command::request_user_attention(RESET));

	// process_viewport_commands: CLOSE is reported through the ViewportInfo, actions are collected.
	ViewportInfo info;
	List{ActionRequested} actions;
	actions.init(mem);
	defer actions.free();
	ViewportCommand[3] cmds = { viewport_command::close(), { .kind = REQUEST_COPY }, { .kind = REQUEST_PAINT_WHILE_HIDDEN } };
	egui_winit::process_viewport_commands(null, &info, cmds[..], &window, &actions);
	assert(info.close_requested());
	assert(actions.len() == 2 && actions[0].kind == COPY && !actions[0].wants_paint() && actions[1].wants_paint());
}

<* REQUEST_CUT / REQUEST_COPY become egui events through the attached State. *>
fn void clipboard_requests_reach_the_state()
{
	Window window;
	window.init({ .title = "requests", .inner_size = { 100, 100 }, .visible = false })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	window.apply_viewport_command(&&(ViewportCommand){ .kind = REQUEST_COPY });
	window.apply_viewport_command(&&(ViewportCommand){ .kind = REQUEST_CUT });
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.events.len() == 2 && raw.events[0].kind == COPY && raw.events[1].kind == CUT);
	assert(raw.viewport.title == "requests" && raw.viewport.has_inner_rect);
}

<* egui_win32::create_window builds a window from a ViewportBuilder. *>
fn void create_window_from_builder()
{
	ViewportBuilder builder = viewport_builder::default_().with_title("built ✓").with_inner_size({ 222, 111 }).with_min_inner_size({ 50, 40 })
		.with_max_inner_size({ 500, 400 }).with_decorations(false).with_resizable(false).with_visible(false).with_window_level(ALWAYS_ON_TOP);
	Window window;
	egui_win32::create_window(&window, null, &builder)!!;
	defer window.destroy();
	float ppp = window.pixels_per_point();
	assert(window.title() == "built ✓");
	assert(math::abs((float)window.inner_size_px()[0] - 222 * ppp) <= 1.0f);
	assert(math::abs((float)window.inner_size_px()[1] - 111 * ppp) <= 1.0f);
	assert(!window.decorations && !window.resizable && window.level == ALWAYS_ON_TOP);
	assert(math::abs(window.min_inner_size.x - 50) < 0.5f && math::abs(window.max_inner_size.y - 400) < 0.5f);
	assert(!window.is_visible()!!);
}

<* WindowSettings: capture a window, persist as text, restore the geometry onto another window. *>
fn void window_settings_roundtrip()
{
	Window window;
	window.init({ .title = "settings", .inner_size = { 260, 160 }, .resizable = true, .visible = false })!!;
	defer window.destroy();
	window.set_outer_position({ 70, 90 });
	WindowSettings settings = window_settings::from_window(1.0f, &window);
	WindowGeometry g = settings.normal_geometry();
	assert(g.has_outer_position_pixels && g.outer_position_pixels == { 70, 90 });
	assert(math::abs(settings.inner_size_points().x - 260) < 1.0f);

	String text = settings.serialize(mem);
	defer text.free(mem);
	WindowSettings loaded = window_settings::deserialize(text)!!;
	assert(loaded.normal_geometry().outer_position_pixels == { 70, 90 } && !loaded.maximized && !loaded.fullscreen);

	ViewportBuilder builder = loaded.initialize_viewport_builder(1.0f, viewport_builder::default_().with_visible(false));
	Window restored;
	egui_win32::create_window(&restored, null, &builder)!!;
	defer restored.destroy();
	loaded.initialize_window(&restored);
	int[<2>] pos = restored.outer_position()!!;
	assert(pos == { 70, 90 }, "Windows places the window after creation: %s", pos);
	assert(math::abs(restored.inner_size_points().x - 260) < 1.0f);
}

<* Key events carry the physical key; WM_CHAR text arrives as text-only key events. *>
fn void keys_through_winit_events()
{
	Window window;
	window.init({ .title = "keys", .inner_size = { 100, 100 }, .visible = false })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	// 'A' with its scancode (0x1E) in lparam bits 16..23.
	ffi::post_message_w(window.hwnd(), ffi::WM_KEYDOWN, 'A', (iptr)(0x1E << 16 | 1));
	ffi::post_message_w(window.hwnd(), ffi::WM_CHAR, 'a', (iptr)(0x1E << 16 | 1));
	window.pump_events(0.1);
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	bool key, text;
	foreach (e : raw.events)
	{
		if (e.kind == KEY)
		{
			key = true;
			assert(e.key.key == A && e.key.pressed && e.key.has_physical_key && e.key.physical_key == A);
		}
		if (e.kind == TEXT)
		{
			text = true;
			assert(e.text == "a");
		}
	}
	assert(key && text);
}

<* WM_SIZING snaps the client area to the resize increments, moving the dragged edge. *>
fn void sizing_rect_snaps_to_increments()
{
	ffi::WinRect r = { 100, 100, 100 + 16 + 205, 100 + 39 + 107 }; // client 205x107 with a 16x39 frame
	ffi::WinRect s = egui_win32::snap_sizing_rect(r, ffi::WMSZ_BOTTOMRIGHT, { 16, 39 }, { 10, 25 });
	assert(s.left == 100 && s.top == 100 && s.right - s.left - 16 == 200 && s.bottom - s.top - 39 == 100);
	s = egui_win32::snap_sizing_rect(r, ffi::WMSZ_TOPLEFT, { 16, 39 }, { 10, 25 });
	assert(s.right == r.right && s.bottom == r.bottom && s.right - s.left - 16 == 200 && s.bottom - s.top - 39 == 100);
	s = egui_win32::snap_sizing_rect(r, ffi::WMSZ_LEFT, { 16, 39 }, { 0, 25 }); // only the height is snapped
	assert(s.left == r.left && s.right == r.right && s.bottom - s.top - 39 == 100);
	ffi::WinRect tiny = { 0, 0, 16 + 3, 39 + 3 };
	s = egui_win32::snap_sizing_rect(tiny, ffi::WMSZ_BOTTOMRIGHT, { 16, 39 }, { 10, 25 });
	assert(s.right - 16 == 10 && s.bottom - 39 == 25, "at least one step");
}

<* The OLE drop target: hovered files on DragEnter, cancelled on DragLeave, dropped files on Drop. *>
fn void ole_drop_target_hover_and_drop()
{
	Window window;
	window.init({ .title = "drop", .inner_size = { 200, 120 }, .visible = false })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	assert(window.drop_target && window.ole_initialized, "OLE drop target registered");
	egui_win32::DropTarget* t = window.drop_target;
	String[*] files = { "C:\\tmp\\é one.txt", "D:\\b.png" };
	fake_data::FakeDataObject data = { &fake_data::g_fake_data_vtbl, files[..], false };
	uint effect = ffi::DROPEFFECT_COPY;
	t.vtbl.drag_enter(t, (ffi::IDataObject*)&data, 0, { 10, 10 }, &effect);
	assert(effect == ffi::DROPEFFECT_COPY);
	assert(state.input.hovered_files.len() == 2 && state.input.hovered_files[0].path == "C:\\tmp\\é one.txt");
	t.vtbl.drag_over(t, 0, { 12, 12 }, &effect);
	assert(effect == ffi::DROPEFFECT_COPY);
	t.vtbl.drag_leave(t);
	assert(state.input.hovered_files.len() == 0);
	t.vtbl.drag_enter(t, (ffi::IDataObject*)&data, 0, { 10, 10 }, &effect);
	t.vtbl.drop(t, (ffi::IDataObject*)&data, 0, { 10, 10 }, &effect);
	assert(effect == ffi::DROPEFFECT_COPY);
	assert(state.input.hovered_files.len() == 0 && state.input.dropped_files.len() == 2);
	assert(state.input.dropped_files[1].path() == "D:\\b.png");
	// A drag without files is refused and sends nothing.
	fake_data::FakeDataObject text = { &fake_data::g_fake_data_vtbl, {}, true };
	t.vtbl.drag_enter(t, (ffi::IDataObject*)&text, 0, { 0, 0 }, &effect);
	assert(effect == ffi::DROPEFFECT_NONE && state.input.hovered_files.len() == 0);
	t.vtbl.drag_leave(t);
	// COM plumbing.
	void* obj;
	assert(t.vtbl.query_interface(t, &ffi::IID_IDROPTARGET, &obj) == ffi::S_OK && obj == t);
	t.vtbl.release(t);
	ffi::Guid other = { 1, 2, 3, {} };
	assert(t.vtbl.query_interface(t, &other, &obj) == ffi::E_NOINTERFACE && !obj);
	// Turning drag and drop off revokes the target.
	window.revoke_drop_target();
	assert(!window.drop_target);
}

<* LOCKED and resize increments are recorded; the clip is only taken while focused (the test window is not). *>
fn void cursor_lock_and_resize_increments()
{
	Window window;
	window.init({ .title = "lock", .inner_size = { 200, 120 }, .visible = false, .resizable = true })!!;
	defer window.destroy();
	WinitWindow w = &window;
	window.focused = false;
	w.set_cursor_grab(LOCKED)!!;
	assert(window.cursor_grab == LOCKED);
	w.set_cursor_grab(NONE)!!;
	assert(window.cursor_grab == NONE);
	w.set_resize_increments({ 8, 16 });
	assert(window.resize_increments == (uint[<2>]){ 8, 16 });
	window.apply_viewport_command(&&(ViewportCommand){ .kind = RESIZE_INCREMENTS, .flag = false });
	assert(window.resize_increments == (uint[<2>]){ 0, 0 });
	// Raw motion reaches the State as egui MouseMoved while focused.
	State state;
	state.init(&window);
	defer state.free();
	window.focused = true;
	window.send(window_event::cursor_moved({ 10, 10 })); // raw motion counts while the pointer is over the window
	assert(state.on_mouse_motion({ 3, -2 }));
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	bool moved;
	foreach (e : raw.events) if (e.kind == MOUSE_MOVED && e.delta == (Vec2){ 3, -2 }) moved = true;
	assert(moved);
}

<* Count the KEY presses of `key` in a State's pending input. *>
macro int win32_key_presses(State* state, Key key)
{
	int n;
	foreach (e : state.input.events) if (e.kind == KEY && e.key.key == key && e.key.pressed) n++;
	return n;
}

<*
 Several windows in one process (egui viewports): pumping either routes each window's messages to it, a close request
 is per window (no WM_QUIT), and either can be destroyed first while the other keeps working.
*>
fn void two_windows()
{
	foreach (bool child_first : (bool[]){ true, false })
	{
		Window root;
		root.init({ .title = "root", .inner_size = { 200, 120 }, .visible = false, .decorations = true })!!;
		Window* child = mem::new(Window);
		ViewportBuilder b = viewport_builder::default_().with_title("child").with_inner_size({ 150, 100 }).with_visible(false);
		egui_win32::create_window(child, null, &b)!!;
		State rs;
		rs.init(&root);
		State cs;
		cs.init(child);
		assert(root.hwnd() != child.hwnd() && child.title() == "child");

		ffi::post_message_w(child.hwnd(), ffi::WM_KEYDOWN, ffi::VK_ESCAPE, 1);
		ffi::post_message_w(root.hwnd(), ffi::WM_KEYDOWN, ffi::VK_TAB, 1);
		assert(root.pump_events(0.1));
		assert(win32_key_presses(&cs, ESCAPE) == 1 && win32_key_presses(&cs, TAB) == 0);
		assert(win32_key_presses(&rs, TAB) == 1 && win32_key_presses(&rs, ESCAPE) == 0);

		// The child's close button closes the child only.
		ffi::post_message_w(child.hwnd(), ffi::WM_CLOSE, 0, 0);
		assert(root.pump_events(0.1));
		assert(!child.is_open() && root.is_open());
		child.cancel_close();

		Window* first = child_first ? child : &root;
		Window* last = child_first ? &root : child;
		State* last_state = child_first ? &rs : &cs;
		(child_first ? &cs : &rs).free();
		first.destroy();
		assert(!first.pump_events());
		ffi::post_message_w(last.hwnd(), ffi::WM_KEYDOWN, ffi::VK_SPACE, 1);
		assert(last.pump_events(0.1));
		assert(win32_key_presses(last_state, SPACE) == 1);
		// Destroying a window posted no WM_QUIT (a later message loop would end at once).
		ffi::Msg msg;
		assert(!ffi::peek_message_w(&msg, null, 0x0012, 0x0012, ffi::PM_REMOVE)); // WM_QUIT
		last_state.free();
		last.destroy();
		free(child);
	}
}

<*
 winit's `EventLoopBuilderExtWindows::with_msg_hook` (eframe `EventLoopBuilder.msg_hook`): the hook sees each message
 `pump_events` takes; returning true drops it before it is dispatched.
*>
fn void msg_hook_sees_and_drops_messages()
{
	Window window;
	window.init({ .title = "hook", .inner_size = { 120, 80 }, .visible = false, .decorations = true })!!;
	defer window.destroy();
	State state;
	state.init(&window);
	defer state.free();
	window.pump_events(0.05);
	int[2] counts;   // [0]: WM_KEYDOWN messages seen by the hook, [1]: all messages seen
	egui_win32::set_msg_hook(fn bool(void* msg, void* user) {
		int[2]* counts = user;
		ffi::Msg* m = msg;
		(*counts)[1]++;
		if (m.message != ffi::WM_KEYDOWN) return false;
		(*counts)[0]++;
		return true;   // drop it: egui never sees the key
	}, &counts);
	defer egui_win32::set_msg_hook(null);
	ffi::post_message_w(window.hwnd(), ffi::WM_KEYDOWN, ffi::VK_ESCAPE, 1);
	assert(window.pump_events(0.1));
	assert(counts[0] == 1 && counts[1] >= 1, "%s", counts);
	assert(win32_key_presses(&state, ESCAPE) == 0, "the hook dropped the key");
	egui_win32::set_msg_hook(null);
	ffi::post_message_w(window.hwnd(), ffi::WM_KEYDOWN, ffi::VK_ESCAPE, 1);
	assert(window.pump_events(0.1));
	assert(counts[0] == 1 && win32_key_presses(&state, ESCAPE) == 1);
}

module egui_win32_test::fake_data @feat(WIN32);
import egui_win32::ffi, std::collections::list;

<* A minimal IDataObject that hands out a CF_HDROP file list, as the shell does during a drag. *>
struct FakeDataObject
{
	ffi::IDataObjectVtbl* vtbl;
	String[] paths;
	bool no_files;
}

fn int fake_get_data(ffi::IDataObject* self, ffi::FormatEtc* format, ffi::StgMedium* medium)
{
	FakeDataObject* d = (FakeDataObject*)self;
	if (d.no_files || format.cf_format != ffi::CF_HDROP) return (int)0x80040064; // DV_E_FORMATETC
	// DROPFILES { DWORD pFiles; POINT pt; BOOL fNC; BOOL fWide; } then the double-null-terminated wide paths.
	sz chars = 1;
	@pool()
	{
		List{Char16} all;
		all.init(tmem);
		foreach (p : d.paths)
		{
			all.push_all(p.to_utf16(tmem)!!);
			all.push(0);
		}
		all.push(0);
		chars = all.len();
		sz header = 20;
		ffi::Handle h = ffi::global_alloc(ffi::GMEM_MOVEABLE, (usz)(header + chars * 2));
		char* mem = ffi::global_lock(h);
		*(uint*)mem = (uint)header;
		mem[4:12] = {};
		*(uint*)(mem + 16) = 1; // fWide
		mem::copy(mem + header, all.entries, chars * 2);
		ffi::global_unlock(h);
		*medium = { .tymed = ffi::TYMED_HGLOBAL, .handle = h };
	};
	return ffi::S_OK;
}

ffi::IDataObjectVtbl g_fake_data_vtbl = { .get_data = &fake_get_data };

