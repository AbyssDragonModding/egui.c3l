<*
 egui_winit, headless: the three Rust tests of egui-winit's clipboard.rs, plus State, viewport commands, window
 settings and the DIB/BMP clipboard codec, driven through a mock window (no OS window needed).
*>
module egui_winit_test @test;
import egui, emath, epaint, ecolor, egui_winit, raw_window_handle, std::collections::list, std::math @norecurse;

alias TouchPhase = egui_winit::TouchPhase;

// ---------------------------------------------------------------------------------------------------------------------
// A window that records what egui_winit asks of it.

struct MockWindow (WinitWindow, ClipboardBackend)
{
	double scale;
	uint[<2>] inner;
	int[<2>] position;
	String title_;
	bool focused;
	bool minimized;
	bool maximized;
	bool fullscreen;
	bool decorated;
	bool visible;
	uint[<2>] min_size;
	uint[<2>] max_size;
	bool resizable;
	CursorIcon cursor;
	bool cursor_visible;
	bool ime_allowed;
	int[<2>] ime_pos;
	IMEPurpose ime_purpose;
	bool dragging;
	ResizeDirection resizing;
	bool closed;
	String clipboard; // heap
	String primary; // heap
	String opened_url; // heap
	MonitorHandle[2] monitors;
}

fn double MockWindow.scale_factor(&self) @dynamic => self.scale;
fn uint[<2>] MockWindow.inner_size(&self) @dynamic => self.minimized ? { 0, 0 } : self.inner;
fn uint[<2>] MockWindow.outer_size(&self) @dynamic => self.inner + { 0, 30 };
fn int[<2>]? MockWindow.inner_position(&self) @dynamic => self.position + { 0, 30 };
fn int[<2>]? MockWindow.outer_position(&self) @dynamic => self.position;
fn String MockWindow.title(&self) @dynamic => self.title_;
fn bool MockWindow.is_minimized(&self) @dynamic => self.minimized;
fn bool MockWindow.is_maximized(&self) @dynamic => self.maximized;
fn bool MockWindow.is_fullscreen(&self) @dynamic => self.fullscreen;
fn bool MockWindow.is_decorated(&self) @dynamic => self.decorated;
fn bool? MockWindow.is_visible(&self) @dynamic => self.visible;
fn bool MockWindow.has_focus(&self) @dynamic => self.focused;
fn MonitorHandle? MockWindow.current_monitor(&self) @dynamic => self.monitors[0];
fn MonitorHandle[] MockWindow.available_monitors(&self, Allocator allocator) @dynamic
{
	MonitorHandle[] m = alloc::new_array(allocator, MonitorHandle, 2);
	m[..] = self.monitors[..];
	return m;
}
fn NativeWindowHandle MockWindow.native_handle(&self) @dynamic => {};
fn void MockWindow.set_title(&self, String title) @dynamic { self.title_ = title; }
fn void MockWindow.set_visible(&self, bool visible) @dynamic { self.visible = visible; }
fn void MockWindow.set_outer_position(&self, int[<2>] position) @dynamic { self.position = position; }
fn bool MockWindow.request_inner_size(&self, uint[<2>] size) @dynamic
{
	self.inner = size;
	return true;
}
fn void MockWindow.set_min_inner_size(&self, uint[<2>] size) @dynamic { self.min_size = size; }
fn void MockWindow.set_max_inner_size(&self, uint[<2>] size) @dynamic { self.max_size = size; }
fn void MockWindow.set_resizable(&self, bool resizable) @dynamic { self.resizable = resizable; }
fn void MockWindow.set_minimized(&self, bool minimized) @dynamic { self.minimized = minimized; }
fn void MockWindow.set_maximized(&self, bool maximized) @dynamic { self.maximized = maximized; }
fn void MockWindow.set_fullscreen(&self, Fullscreen* fullscreen) @dynamic { self.fullscreen = fullscreen != null; }
fn void MockWindow.set_decorations(&self, bool decorations) @dynamic { self.decorated = decorations; }
fn void MockWindow.set_ime_cursor_area(&self, int[<2>] position, uint[<2>] size) @dynamic { self.ime_pos = position; }
fn void MockWindow.set_ime_allowed(&self, bool allowed) @dynamic { self.ime_allowed = allowed; }
fn void MockWindow.set_ime_purpose(&self, IMEPurpose purpose) @dynamic { self.ime_purpose = purpose; }
fn void MockWindow.focus_window(&self) @dynamic { self.focused = true; }
fn void? MockWindow.set_cursor_position(&self, int[<2>] position) @dynamic {}
fn void? MockWindow.set_cursor_grab(&self, CursorGrab grab) @dynamic
{
	if (grab == LOCKED) return egui_winit::NOT_SUPPORTED~;
}
fn void MockWindow.set_cursor_visible(&self, bool visible) @dynamic { self.cursor_visible = visible; }
fn void? MockWindow.set_cursor_hittest(&self, bool hittest) @dynamic {}
fn void? MockWindow.drag_window(&self) @dynamic { self.dragging = true; }
fn void? MockWindow.drag_resize_window(&self, ResizeDirection direction) @dynamic { self.resizing = direction; }
fn void MockWindow.set_cursor(&self, CursorIcon icon) @dynamic { self.cursor = icon; }
fn void MockWindow.request_close(&self) @dynamic { self.closed = true; }
fn void MockWindow.open_url(&self, String url) @dynamic
{
	if (self.opened_url.ptr) self.opened_url.free(mem);
	self.opened_url = url.copy(mem);
}

fn String? MockWindow.get_text(&self, Allocator allocator) @dynamic
{
	if (!self.clipboard.ptr) return egui_winit::CONTENT_NOT_AVAILABLE~;
	return self.clipboard.copy(allocator);
}
fn void? MockWindow.set_text(&self, String text) @dynamic
{
	if (self.clipboard.ptr) self.clipboard.free(mem);
	self.clipboard = text.copy(mem);
}
fn String? MockWindow.get_primary_text(&self, Allocator allocator) @dynamic
{
	if (!self.primary.ptr) return egui_winit::CONTENT_NOT_AVAILABLE~;
	return self.primary.copy(allocator);
}
fn void? MockWindow.set_primary_text(&self, String text) @dynamic
{
	if (self.primary.ptr) self.primary.free(mem);
	self.primary = text.copy(mem);
}

fn void MockWindow.free(&self)
{
	if (self.clipboard.ptr) self.clipboard.free(mem);
	if (self.primary.ptr) self.primary.free(mem);
	if (self.opened_url.ptr) self.opened_url.free(mem);
}

macro MockWindow make_mock(double scale = 2.0)
{
	return {
		.scale = scale, .inner = { 800, 600 }, .position = { 100, 50 }, .title_ = "mock", .focused = true, .decorated = true,
		.visible = true, .cursor_visible = true,
		.monitors = { { .position = { 0, 0 }, .size = { 3840, 2160 }, .scale_factor = scale, .refresh_rate_millihertz = 60000 },
		              { .position = { 3840, 0 }, .size = { 1920, 1080 }, .scale_factor = 1.0 } },
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// clipboard.rs (Rust tests)

<*
 Regression test for the spurious error-level log a maintainer caught by manually testing an image paste: only
 CONTENT_NOT_AVAILABLE - the clipboard simply doesn't hold the requested content type - is expected and should stay
 silent; every other fault is a real failure and must still be logged.
*>
fn void only_content_not_available_is_treated_as_expected()
{
	assert(egui_winit::is_expected_content_absence(egui_winit::CONTENT_NOT_AVAILABLE));
	assert(!egui_winit::is_expected_content_absence(egui_winit::CLIPBOARD_NOT_SUPPORTED));
	assert(!egui_winit::is_expected_content_absence(egui_winit::CLIPBOARD_OCCUPIED));
	assert(!egui_winit::is_expected_content_absence(egui_winit::CONVERSION_FAILURE));
	assert(!egui_winit::is_expected_content_absence(egui_winit::UNKNOWN_CLIPBOARD_ERROR));
}

fn void color_image_from_arboard_converts_straight_to_premultiplied_alpha()
{
	// 2x1 image: opaque red, then half-transparent white - straight (unmultiplied) alpha, as the OS clipboard would
	// hand it to us.
	char[8] bytes = { 255, 0, 0, 255, 255, 255, 255, 128 };
	ClipboardImage image = { 2, 1, bytes[..] };
	ColorImage color_image = egui_winit::color_image_from_image_data(mem, &image)!!;
	defer color_image.free(mem);
	assert(color_image.width() == 2 && color_image.height() == 1);
	assert(color_image.pixels[0] == color32::from_rgba_unmultiplied(255, 0, 0, 255));
	assert(color_image.pixels[1] == color32::from_rgba_unmultiplied(255, 255, 255, 128));
}

fn void arboard_from_color_image_converts_premultiplied_to_straight_alpha()
{
	Color32[3] pixels = { color32::from_rgba_unmultiplied(255, 0, 0, 255), color32::from_rgba_unmultiplied(255, 255, 255, 128), color32::TRANSPARENT };
	ColorImage color_image = color_image::new({ 3, 1 }, pixels[..]);
	ClipboardImage image = egui_winit::image_data_from_color_image(mem, &color_image);
	defer free(image.bytes);
	assert(image.width == 3 && image.height == 1);
	char[12] expected = { 255, 0, 0, 255, 255, 255, 255, 128, 0, 0, 0, 0 };
	assert(image.bytes == expected[..]);
}

// ---------------------------------------------------------------------------------------------------------------------
// Clipboard

fn void clipboard_with_and_without_backend()
{
	Clipboard fallback = clipboard::new();
	defer fallback.free();
	fallback.set_text("in-app");
	String s = fallback.get(mem)!!;
	assert(s == "in-app");
	s.free(mem);
	assert(@catch(fallback.get_image(mem)) == egui_winit::CONTENT_NOT_AVAILABLE, "no OS clipboard: no images");

	MockWindow w = make_mock();
	defer w.free();
	Clipboard os = clipboard::new(&w);
	assert(@catch(os.get(mem)) == egui_winit::CONTENT_NOT_AVAILABLE);
	os.set_text("to the OS");
	assert(w.clipboard == "to the OS");
	os.set_primary_text("selected");
	assert(w.primary == "selected");
	String p = os.get_primary_text(mem)!!;
	assert(p == "selected");
	p.free(mem);
}

fn void dib_and_bmp_codec_roundtrip()
{
	char[2 * 2 * 4] rgba = { 255, 0, 0, 255, 0, 255, 0, 128, 0, 0, 255, 0, 10, 20, 30, 40 };
	ClipboardImage image = { 2, 2, rgba[..] };
	@pool()
	{
		char[] dib = egui_winit::dib_from_image_data(tmem, image);
		assert(dib.len == 124 + 16);
		ClipboardImage back = egui_winit::image_data_from_dib(tmem, dib)!!;
		assert(back.width == 2 && back.height == 2 && back.bytes == rgba[..]);

		char[] bmp = egui_winit::bmp_from_image_data(tmem, image);
		assert(bmp[0] == 'B' && bmp[1] == 'M' && bmp.len == 14 + dib.len);
		back = egui_winit::image_data_from_bmp(tmem, bmp)!!;
		assert(back.bytes == rgba[..]);

		// A classic bottom-up 24-bit DIB: two rows of 2 pixels, each row padded to 8 bytes.
		char[40 + 16] classic;
		classic[0] = 40;
		classic[4] = 2;
		classic[8] = 2; // positive height: bottom-up
		classic[12] = 1;
		classic[14] = 24;
		char[16] rows = { 0, 0, 255, 0, 255, 0, 0, 0, /* bottom row: red, green (BGR) */ 255, 0, 0, 255, 255, 255, 0, 0 /* top: blue, white */ };
		classic[40..] = rows[..];
		ClipboardImage c = egui_winit::image_data_from_dib(tmem, classic[..])!!;
		char[16] expected = { 0, 0, 255, 255, 255, 255, 255, 255, 255, 0, 0, 255, 0, 255, 0, 255 };
		assert(c.bytes == expected[..], "%s", c.bytes);

		assert(@catch(egui_winit::image_data_from_dib(tmem, classic[:20])) == egui_winit::CONVERSION_FAILURE);
		assert(@catch(egui_winit::image_data_from_bmp(tmem, classic[..])) == egui_winit::CONVERSION_FAILURE);
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// lib.rs helpers

fn void lib_helpers()
{
	MockWindow w = make_mock(2.0);
	defer w.free();
	assert(egui_winit::screen_size_in_pixels(&w) == { 800, 600 });
	assert(egui_winit::pixels_per_point(null, &w) == 2.0f);
	Rect inner = egui_winit::inner_rect_in_points(&w, 2.0f)!!;
	assert(inner.min == { 50, 40 } && inner.max == { 450, 340 });
	Rect outer = egui_winit::outer_rect_in_points(&w, 2.0f)!!;
	assert(outer.min == { 50, 25 } && outer.max == { 450, 340 });

	ViewportInfo info;
	egui_winit::update_viewport_info(&info, null, &w, true);
	assert(info.has_inner_rect && info.inner_rect.eq(inner) && info.title == "mock" && info.native_pixels_per_point == 2.0f);
	assert(info.monitor_size == { 1920, 1080 } && info.monitor_refresh_rate == 60.0f);
	assert(info.focused && info.decorated && !info.fullscreen);
	w.minimized = true;
	egui_winit::update_viewport_info(&info, null, &w, false);
	assert(!info.has_inner_rect && !info.has_outer_rect, "a minimized window has no position");

	assert(egui_winit::translate_mouse_button(LEFT)!! == PRIMARY);
	assert(egui_winit::translate_mouse_button(FORWARD)!! == EXTRA2);
	assert(@catch(egui_winit::translate_mouse_button(OTHER)) == egui_winit::NOT_SUPPORTED);
	assert(egui_winit::is_printable_char('a') && !egui_winit::is_printable_char('\r') && !egui_winit::is_printable_char(0xF728));
	assert(egui_winit::is_printable_text("héllo 😀") && !egui_winit::is_printable_text("a\tb"));
	Modifiers cmd = { .ctrl = true, .command = true };
	assert(egui_winit::is_copy_command(cmd, C) && egui_winit::is_cut_command(cmd, X) && egui_winit::is_paste_command(cmd, V));
	assert(egui_winit::is_copy_command({}, COPY) && !egui_winit::is_copy_command({}, C));
	SafeAreaInsets insets = egui_winit::get_safe_area_insets();
	assert(insets.margin.top == 0);
	assert(@catch(scroll_momentum_monitor::install()) == egui_winit::NOT_SUPPORTED || env::DARWIN);
}

fn void window_attributes_from_builder()
{
	char[4] px = { 1, 2, 3, 4 };
	ViewportBuilder b = viewport_builder::default_().with_inner_size({ 300, 200 }).with_decorations(false).with_visible(false)
		.with_close_button(false).with_window_level(ALWAYS_ON_TOP).with_position({ 10, 20 });
	WindowAttributes a = egui_winit::create_winit_window_attributes(null, &b);
	assert(a.title == "egui window", "Rust's default title");
	assert(a.has_inner_size && a.inner_size == { 300, 200 } && !a.decorations && !a.visible && a.undecorated_shadow);
	assert(!a.enabled_buttons.close && a.enabled_buttons.minimize && a.window_level == ALWAYS_ON_TOP);
	assert(a.has_position && a.position == { 10, 20 } && a.resizable && a.active);

	MockWindow w = make_mock();
	defer w.free();
	b.has_monitor = true;
	b.monitor = 1;
	@pool()
	{
		a = egui_winit::apply_monitor_to_window_attributes(a, &b, w.available_monitors(tmem));
	};
	assert(a.has_fullscreen && a.fullscreen.has_monitor && a.fullscreen.monitor.position == { 3840, 0 });

	egui_winit::apply_viewport_builder_to_window(null, &w, &b);
	assert(w.inner == { 600, 400 }, "points times the window's scale");
	assert(w.position == { 20, 40 });
}

fn void viewport_commands_on_mock()
{
	MockWindow w = make_mock(2.0);
	defer w.free();
	ViewportInfo info;
	List{ActionRequested} actions;
	actions.init(mem);
	defer actions.free();
	ViewportCommand[*] cmds = {
		viewport_command::title("titled"), viewport_command::inner_size({ 100, 50 }), viewport_command::min_inner_size({ 20, 10 }),
		viewport_command::max_inner_size({ float::inf, float::inf }), viewport_command::outer_position({ 5, 6 }),
		viewport_command::resizable(false), viewport_command::maximized(true), viewport_command::fullscreen(true),
		viewport_command::decorations(false), viewport_command::visible(false), viewport_command::start_drag(),
		viewport_command::begin_resize(NORTH_WEST), viewport_command::ime_allowed(true), viewport_command::ime_purpose(PASSWORD),
		viewport_command::ime_rect(rect::from_min_size({ 3, 4 }, { 1, 10 })), viewport_command::set_monitor(1),
		{ .kind = REQUEST_PASTE }, { .kind = SCREENSHOT },
	};
	egui_winit::process_viewport_commands(null, &info, cmds[..], &w, &actions);
	assert(w.title_ == "titled");
	assert(w.inner == { 200, 100 } && info.has_inner_rect, "applied at once: the info is updated");
	assert(w.min_size == { 40, 20 } && w.max_size == { 0, 0 }, "infinite max size = no limit");
	assert(w.position == { 10, 12 } && !w.resizable && w.maximized && info.maximized && w.fullscreen && !w.decorated && !w.visible);
	assert(w.dragging && w.resizing == NORTH_WEST);
	assert(w.ime_allowed && w.ime_purpose == PASSWORD && w.ime_pos == { 6, 8 });
	assert(actions.len() == 2 && actions[0].kind == PASTE && actions[1].kind == SCREENSHOT && actions[1].wants_paint());
	assert(!info.close_requested());

	w.focused = false;
	w.dragging = false;
	egui_winit::process_viewport_commands(null, &info, { viewport_command::start_drag(), viewport_command::close() }, &w, &actions);
	assert(!w.dragging, "START_DRAG needs the focus (X11 would grab the pointer forever)");
	assert(info.close_requested());
	egui_winit::apply_viewport_command(null, &w, null, &&viewport_command::close());
	assert(w.closed);
}

// ---------------------------------------------------------------------------------------------------------------------
// State

fn void state_translates_window_events()
{
	MockWindow w = make_mock(2.0);
	defer w.free();
	State state;
	state.init(&w, 2048);
	defer state.free();
	assert(state.egui_input().max_texture_side == 2048 && state.clipboard_shortcuts() && !state.allow_ime());

	assert(state.on_window_event(&w, &&window_event::cursor_moved({ 20, 40 })).repaint);
	assert(state.is_pointer_in_window());
	state.on_window_event(&w, &&window_event::mouse_input(PRESSED, LEFT));
	state.on_window_event(&w, &&window_event::mouse_input(RELEASED, LEFT));
	state.on_window_event(&w, &&window_event::mouse_wheel_lines({ 0, 1 }));
	state.on_window_event(&w, &&window_event::mouse_wheel_pixels({ 4, 8 }));
	state.on_window_event(&w, &&window_event::modifiers_changed({ .shift_key = true }));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(ENTER, true)));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::text_only("é")));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::text_only("\t")));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(A, true), true));
	state.on_window_event(&w, &&window_event::pinch_gesture(0.5));
	state.on_window_event(&w, &&window_event::focused(false));
	state.on_window_event(&w, &&window_event::theme_changed(DARK));
	state.on_window_event(&w, &&window_event::dropped_file("C:/some/file.txt"));
	assert(state.on_window_event(&w, &&window_event::cursor_left()).repaint);
	assert(!state.is_pointer_in_window());
	assert(!state.on_window_event(&w, &&window_event::moved({ 1, 2 })).repaint, "moving needs no repaint");

	RawInput raw = state.take_egui_input(&w);
	defer raw.free(mem);
	assert(raw.pixels_per_point == 2.0f && raw.screen_rect.max == { 400, 300 } && raw.max_texture_side == 2048);
	assert(raw.viewport.title == "mock" && raw.viewport.native_pixels_per_point == 2.0f);
	assert(raw.system_theme == DARK && !raw.focused);
	assert(raw.dropped_files.len() == 1 && raw.dropped_files[0].path() == "C:/some/file.txt");

	EventKind[*] expected = { POINTER_MOVED, POINTER_BUTTON, POINTER_BUTTON, MOUSE_WHEEL, MOUSE_WHEEL, MODIFIERS_CHANGED,
	                          KEY, TEXT, ZOOM, WINDOW_FOCUSED, POINTER_GONE };
	assert(raw.events.len() == expected.len, "%s events", raw.events.len());
	foreach (i, kind : expected) assert(raw.events[i].kind == kind, "event %d: %s", i, raw.events[i].kind);
	assert(raw.events[0].pos == { 10, 20 }, "native points");
	assert(raw.events[3].wheel.unit == LINE && raw.events[3].wheel.delta == { 0, 1 });
	assert(raw.events[4].wheel.unit == POINT && raw.events[4].wheel.delta == { 2, 4 });
	assert(raw.events[6].key.key == ENTER && raw.events[6].key.modifiers.shift);
	assert(raw.events[7].text == "é");
	assert(math::abs(raw.events[8].zoom - (float)math::exp(0.5)) < 0.0001f);

	RawInput next = state.take_egui_input(&w);
	defer next.free(mem);
	assert(next.events.len() == 0 && next.dropped_files.len() == 0);
}

<*
 Audit R2.6: the dropped files handed to egui are released by the next `take_egui_input` (they used to pile up until
 `State.free`), files dropped in between survive it, `keep_dropped_files` keeps a batch for one more take, and every
 allocation of the state goes through the allocator it was made with.
*>
fn void state_releases_dropped_files_after_the_next_take()
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	MockWindow w = make_mock(1.0);
	defer w.free();
	State state;
	state.init(&w, 0, null, &tracker);
	sz base = tracker.allocation_count();   // the state's own lists

	state.on_window_event(&w, &&window_event::dropped_file("a.txt"));
	state.on_window_event(&w, &&window_event::dropped_file("b.txt"));
	assert(state.dropped_files_.len() == 2);
	RawInput raw = state.take_egui_input(&w);
	assert(raw.dropped_files.len() == 2 && raw.dropped_files[1].path() == "b.txt");
	assert(state.dropped_files_.len() == 2, "valid while egui consumes them");
	raw.free(state.allocator);

	state.on_window_event(&w, &&window_event::dropped_file("c.txt"));   // dropped after the first take
	raw = state.take_egui_input(&w);
	assert(state.dropped_files_.len() == 1, "a.txt and b.txt were released by the second take");
	assert(raw.dropped_files.len() == 1 && raw.dropped_files[0].path() == "c.txt", "c.txt survived it");
	raw.free(state.allocator);

	state.keep_dropped_files();   // the RawInput was not consumed: c.txt stays for one more take
	raw = state.take_egui_input(&w);
	assert(state.dropped_files_.len() == 1 && state.dropped_files_[0].path() == "c.txt");
	raw.free(state.allocator);
	raw = state.take_egui_input(&w);
	assert(state.dropped_files_.len() == 0, "released by the take after that");
	raw.free(state.allocator);

	// Nothing piles up: only the state's own lists (and the empty event list of the last take) are left.
	assert(tracker.allocation_count() <= base + 1, "%d allocations left, %d after init", tracker.allocation_count(), base);
	state.free();
	assert(tracker.allocation_count() == 0, "the state freed everything it allocated: %d left", tracker.allocation_count());
}

fn void state_clipboard_shortcuts_and_platform_output()
{
	MockWindow w = make_mock(1.0);
	defer w.free();
	w.clipboard = "pasted\r\nline".copy(mem);
	w.primary = "primary".copy(mem);
	State state;
	state.init(&w);
	defer state.free();

	state.on_window_event(&w, &&window_event::cursor_moved({ 5, 5 }));
	state.on_window_event(&w, &&window_event::modifiers_changed({ .control_key = true }));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(C, true)));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(V, true)));
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(X, true)));
	state.on_window_event(&w, &&window_event::mouse_input(PRESSED, MIDDLE));
	RawInput raw = state.take_egui_input(&w);
	assert(raw.events[2].kind == COPY && raw.events[3].kind == PASTE && raw.events[3].text == "pasted\nline");
	assert(raw.events[4].kind == CUT);
	assert(raw.events[6].kind == MIDDLE_CLICK_PASTE, "%s", raw.events[6].kind);
	raw.free(mem);

	state.set_clipboard_shortcuts(false);
	state.on_window_event(&w, &&window_event::keyboard_input(key_event::new(C, true)));
	raw = state.take_egui_input(&w);
	assert(raw.events.len() == 1 && raw.events[0].kind == KEY, "shortcuts off: plain keys");
	raw.free(mem);

	PlatformOutput out;
	out.commands.init(mem);
	defer out.commands.free();
	out.commands.push({ .kind = COPY_TEXT, .text = "copied" });
	out.commands.push({ .kind = TEXT_SELECTION_SETTLED, .text = "selection" });
	out.commands.push({ .kind = OPEN_URL, .open_url = { .url = "https://example.com" } });
	out.cursor_icon = POINTING_HAND;
	out.has_ime = true;
	out.ime = { .purpose = PASSWORD, .rect = rect::from_min_size({ 1, 2 }, { 3, 4 }), .cursor_rect = rect::from_min_size({ 7, 8 }, { 1, 9 }) };
	state.handle_platform_output(&w, &out);
	assert(w.clipboard == "copied" && w.primary == "selection" && w.opened_url == "https://example.com");
	assert(w.cursor == POINTING_HAND && w.cursor_visible);
	assert(w.ime_allowed && state.allow_ime() && w.ime_purpose == PASSWORD && w.ime_pos == { 7, 8 });

	out.commands.clear();
	out.has_ime = false;
	out.cursor_icon = NONE;
	state.handle_platform_output(&w, &out);
	assert(!w.ime_allowed && !w.cursor_visible);

	String text = state.clipboard_text(mem)!!;
	assert(text == "copied");
	text.free(mem);
}

fn void state_touch_and_ime()
{
	MockWindow w = make_mock(1.0);
	defer w.free();
	State state;
	state.init(&w);
	defer state.free();
	state.on_window_event(&w, &&window_event::touch({ .phase = STARTED, .location = { 10, 20 }, .id = 7 }));
	state.on_window_event(&w, &&window_event::touch({ .phase = ENDED, .location = { 10, 20 }, .id = 7 }));
	state.on_window_event(&w, &&(WindowEvent){ .kind = IME, .ime = { .kind = PREEDIT, .text = "日本", .has_cursor = true, .cursor = { 3, 6 } } });
	state.on_window_event(&w, &&(WindowEvent){ .kind = IME, .ime = { .kind = COMMIT, .text = "日本" } });
	RawInput raw = state.take_egui_input(&w);
	defer raw.free(mem);
	// touch START, pointer moved + pressed, touch END, released, pointer gone, IME preedit, IME commit
	assert(raw.events[0].kind == TOUCH && raw.events[0].touch.phase == START);
	assert(raw.events[1].kind == POINTER_MOVED && raw.events[2].kind == POINTER_BUTTON && raw.events[2].button.pressed);
	assert(raw.events[3].kind == TOUCH && raw.events[3].touch.phase == END);
	assert(raw.events[4].kind == POINTER_BUTTON && !raw.events[4].button.pressed && raw.events[5].kind == POINTER_GONE);
	assert(raw.events[6].kind == IME && raw.events[6].ime.kind == PREEDIT && raw.events[6].ime.text == "日本");
	assert(raw.events[6].ime.has_active_range && raw.events[6].ime.active_range_chars_start == 1 && raw.events[6].ime.active_range_chars_end == 2,
	       "byte range 3..6 = chars 1..2");
	assert(raw.events[7].ime.kind == COMMIT);
	assert(!state.is_pointer_in_window());
	assert(!state.on_mouse_motion({ 1, 1 }), "raw motion outside the window is ignored");
}

// ---------------------------------------------------------------------------------------------------------------------
// window_settings.rs

fn void window_settings_persistence()
{
	MockWindow w = make_mock(2.0);
	defer w.free();
	WindowSettings s = window_settings::from_window(1.0f, &w);
	assert(s.normal_geometry().has_outer_position_pixels && s.normal_geometry().outer_position_pixels == { 100, 50 });
	assert(s.inner_size_points() == { 400, 300 } && s.normal_geometry().scale_factor == 2.0f);

	// Maximized: keep the last normal geometry so the window restores to it.
	WindowGeometry last = s.normal_geometry();
	w.maximized = true;
	w.inner = { 3000, 2000 };
	WindowSettings m = window_settings::from_window(1.0f, &w, &last);
	assert(m.maximized && m.inner_size_points() == { 400, 300 });

	String text = m.serialize(mem);
	defer text.free(mem);
	WindowSettings back = window_settings::deserialize(text)!!;
	assert(back.maximized && !back.fullscreen && back.inner_size_points() == { 400, 300 });
	assert(back.normal_geometry().outer_position_pixels == { 100, 50 });
	assert(@catch(window_settings::deserialize("garbage")) == egui_winit::CONVERSION_FAILURE);

	back.clamp_size_to_sane_values({ 1000, 250 });
	assert(back.inner_size_points() == { 400, 250 });
	back.normal_geometry_.inner_size_points = { 10, 10 };
	back.clamp_size_to_sane_values({ 1000, 1000 });
	assert(back.inner_size_points() == { 64, 64 });

	ViewportBuilder vb = back.initialize_viewport_builder(1.0f, viewport_builder::default_());
	assert(vb.has_inner_size && vb.inner_size == { 64, 64 } && vb.has_position && vb.position == { 50, 25 });
	if (env::WIN32 || env::DARWIN)
	{
		assert(vb.has_maximized && !vb.maximized, "maximized after placing the window");
	}
	else
	{
		assert(vb.maximized);
	}

	// Off every monitor: Windows clamps onto the monitor, Mac drops the position.
	WindowSettings lost = back;
	lost.normal_geometry_.outer_position_pixels = { 9000, 9000 };
	lost.clamp_position_to_monitors(1.0f, w.monitors[..]);
	if (env::WIN32)
	{
		Pos2 p = lost.normal_geometry().outer_position_pixels;
		assert(p == { 3840 - 128, 2160 - 128 - 64 }, "clamped onto the primary monitor, title bar included: %s", p);
	}
}

<* The PNG encoder the native clipboards use for images: signature, IHDR with the size, IEND last. *>
fn void png_from_image_data_layout()
{
	@pool()
	{
		char[] rgba = mem::temp_array(char, 3 * 2 * 4);
		foreach (i, &b : rgba) *b = (char)i;
		char[] png = egui_winit::png_from_image_data(tmem, { 3, 2, rgba })!!;
		assert(png[:8] == (char[]){ 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' });
		assert(png[12:4] == "IHDR");
		assert(png[16:8] == (char[]){ 0, 0, 0, 3, 0, 0, 0, 2 });
		assert(png[24] == 8 && png[25] == 6, "8-bit RGBA");
		assert(png[png.len - 8:4] == "IEND");
		assert(@catch(egui_winit::png_from_image_data(tmem, { 3, 2, rgba[:5] })));
		assert(@catch(egui_winit::png_from_image_data(tmem, { 0, 0, {} })));
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// AccessKit (Rust: the `accesskit` feature of egui-winit)

<* A platform adapter that records what egui_winit gives it. *>
struct MockAccessKitAdapter (AccessKitAdapter)
{
	usz events_seen;
	usz updates;
	usz last_node_count;
	AccessKitNodeId last_focus;
}

fn void MockAccessKitAdapter.process_event(&self, WinitWindow window, WindowEvent* event) @dynamic => self.events_seen++;

fn void MockAccessKitAdapter.update_if_active(&self, AccessKitTreeUpdate* update) @dynamic
{
	self.updates++;
	self.last_node_count = (usz)update.nodes.len();
	self.last_focus = update.focus;
}

struct AccessKitWinitTest
{
	Id button;
	bool clicked;
}

fn void state_feeds_the_accesskit_adapter_and_its_action_requests()
{
	MockWindow w = make_mock(1.0);
	defer w.free();
	Context ctx;
	ctx.init();
	defer ctx.free();
	ctx.enable_accesskit();
	State state;
	state.init(&w, 2048, &ctx);
	defer state.free();
	MockAccessKitAdapter adapter;
	state.init_accesskit(&adapter);

	state.on_window_event(&w, &&window_event::cursor_moved({ 5, 5 }));
	assert(adapter.events_seen == 1, "the adapter sees every window event first");

	AccessKitWinitTest t;
	for (int frame = 0; frame < 3; frame++)
	{
		RawInput raw = state.take_egui_input(&w);
		FullOutput out = ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				AccessKitWinitTest* t = user;
				Response r = ui.button("Press me");
				t.button = r.id;
				if (r.clicked()) t.clicked = true;
			}, user);
		}, &t);
		raw.free(mem);
		state.handle_platform_output(&w, &out.platform_output);
		if (frame == 1)
		{
			// A screen reader presses the button.
			state.on_accesskit_action_request({ .action = CLICK, .target_node = t.button.accesskit_id() });
		}
	}
	assert(adapter.updates == 3, "every frame's tree goes to the adapter: %s", adapter.updates);
	assert(adapter.last_node_count >= 3, "root, panel and button nodes: %s", adapter.last_node_count);
	assert(t.clicked, "the CLICK request clicks the button");
}
