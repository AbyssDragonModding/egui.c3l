<*
 Tests for egui_sdl3 (SDL3 window/input backend). The mapping tests are pure. `window_roundtrip`
 creates a hidden SDL window, pushes synthetic events through SDL's queue and checks the egui
 input that comes out; it is skipped (with a message) when SDL cannot initialise video.
 Needs the vendor library sdl3 (`c3c vendor-fetch sdl3`) and the EGUI_SDL3 feature:

   c3c compile-test -D EGUI_SDL3 --libdir vendor --lib sdl3 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' \
     'src/egui/**' 'src/raw_window_handle/**' 'src/egui_winit/**' 'src/egui_sdl3/**' tests/egui_sdl3_test.c3
*>
module egui_sdl3_test @test @feat(EGUI_SDL3);
import egui_sdl3, egui, emath, egui_winit, sdl3, sdl3::sdlgl, raw_window_handle, std::io, std::math @norecurse;

fn void keycode_mapping()
{
	assert(egui_sdl3::sdl_keycode_to_key(KEY_A)!! == egui::Key.A);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_Z)!! == egui::Key.Z);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_0)!! == egui::Key.NUM0);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_9)!! == egui::Key.NUM9);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_KP_0)!! == egui::Key.NUM0);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_KP_7)!! == egui::Key.NUM7);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_F1)!! == egui::Key.F1);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_F12)!! == egui::Key.F12);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_RETURN)!! == egui::Key.ENTER);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_KP_ENTER)!! == egui::Key.ENTER);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_BACKSPACE)!! == egui::Key.BACKSPACE);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_DELETE)!! == egui::Key.DELETE);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_LEFT)!! == egui::Key.ARROW_LEFT);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_PAGEDOWN)!! == egui::Key.PAGE_DOWN);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_GRAVE)!! == egui::Key.BACKTICK);
	assert(egui_sdl3::sdl_keycode_to_key(KEY_APOSTROPHE)!! == egui::Key.QUOTE);
	assert(@catch(egui_sdl3::sdl_keycode_to_key(KEY_LSHIFT)));
	assert(@catch(egui_sdl3::sdl_keycode_to_key(KEY_CAPSLOCK)));
}

fn void scancode_fallback()
{
	// A Cyrillic layout: the keycode is a non-Latin character, the scancode is still "C".
	assert(egui_sdl3::sdl_key_to_key((SdlKeycode)0x0441, SdlScancode.C)!! == egui::Key.C);
	assert(egui_sdl3::sdl_scancode_to_key(SdlScancode.CODE_1)!! == egui::Key.NUM1);
	assert(egui_sdl3::sdl_scancode_to_key((SdlScancode)39)!! == egui::Key.NUM0);
	// The keycode wins when it has a name (AZERTY: the "Q" position types A).
	assert(egui_sdl3::sdl_key_to_key(KEY_A, SdlScancode.Q)!! == egui::Key.A);
	assert(@catch(egui_sdl3::sdl_key_to_key((SdlKeycode)0x0441, (SdlScancode)200)));
}

fn void modifiers_mapping()
{
	Modifiers m = egui_sdl3::modifiers_from_sdl(KMOD_LSHIFT | KMOD_RCTRL);
	assert(m.shift && m.ctrl && !m.alt);
	$if env::DARWIN:
		assert(!m.command);
		assert(egui_sdl3::modifiers_from_sdl(KMOD_LGUI).command);
	$else
		assert(m.command);
		assert(!egui_sdl3::modifiers_from_sdl(KMOD_LGUI).command);
	$endif
	assert(egui_sdl3::modifiers_from_sdl(KMOD_NONE).is_none());
	assert(egui_sdl3::modifiers_after_key({}, KEY_LSHIFT, true).shift);
	assert(!egui_sdl3::modifiers_after_key({ .alt = true }, KEY_RALT, false).alt);
}

fn void button_and_wheel_mapping()
{
	assert(egui_sdl3::sdl_button_to_pointer(1)!! == PRIMARY);
	assert(egui_sdl3::sdl_button_to_pointer(2)!! == MIDDLE);
	assert(egui_sdl3::sdl_button_to_pointer(3)!! == SECONDARY);
	assert(egui_sdl3::sdl_button_to_pointer(4)!! == EXTRA1);
	assert(egui_sdl3::sdl_button_to_pointer(5)!! == EXTRA2);
	assert(@catch(egui_sdl3::sdl_button_to_pointer(6)));
	Vec2 d = egui_sdl3::wheel_delta(0.5f, 1.0f, false);
	assert(d.x == -0.5f && d.y == 1.0f);
	d = egui_sdl3::wheel_delta(0.5f, 1.0f, true);
	assert(d.x == 0.5f && d.y == -1.0f);
}

fn void cursor_and_text_rules()
{
	assert(egui_sdl3::cursor_icon_to_system(TEXT) == SdlSystemCursor.TEXT);
	assert(egui_sdl3::cursor_icon_to_system(POINTING_HAND) == SdlSystemCursor.POINTER);
	assert(egui_sdl3::cursor_icon_to_system(RESIZE_NW_SE) == SdlSystemCursor.NWSE_RESIZE);
	assert(egui_sdl3::cursor_icon_to_system(RESIZE_EAST) == SdlSystemCursor.E_RESIZE);
	assert(egui_sdl3::should_emit_text("a", {}));
	assert(egui_sdl3::should_emit_text("é", { .shift = true }));
	assert(!egui_sdl3::should_emit_text("", {}));
	assert(!egui_sdl3::should_emit_text("\t", {}));
	assert(!egui_sdl3::should_emit_text("c", { .ctrl = true, .command = true }));
	assert(egui_sdl3::should_emit_text("@", { .ctrl = true, .alt = true })); // AltGr
	assert(egui_sdl3::is_copy_command({ .ctrl = true, .command = true }, C));
	assert(egui_sdl3::is_paste_command({ .shift = true }, INSERT));
	assert(egui_sdl3::is_cut_command({ .shift = true }, DELETE));
	assert(!egui_sdl3::is_copy_command({}, C));
	Pos2 p = egui_sdl3::window_to_points(100, 50, 2.0f, 2.0f);
	assert(p.x == 100 && p.y == 50);
	p = egui_sdl3::window_to_points(150, 30, 1.0f, 1.5f);
	assert(p.x == 100 && p.y == 20);
}

fn void drag_math()
{
	int[<4>] start = { 100, 100, 400, 300 };
	int[4] r = egui_sdl3::drag_result(MOVE, NORTH, start, 10, -5);
	assert(r == (int[4]){ 110, 95, 400, 300 });
	r = egui_sdl3::drag_result(RESIZE, SOUTH_EAST, start, 20, 30);
	assert(r == (int[4]){ 100, 100, 420, 330 });
	r = egui_sdl3::drag_result(RESIZE, NORTH_WEST, start, 20, 30);
	assert(r == (int[4]){ 120, 130, 380, 270 });
	r = egui_sdl3::drag_result(RESIZE, WEST, start, 500, 0, 50, 50);
	assert(r == (int[4]){ 450, 100, 50, 300 });
}

<* Pushes an SDL event for `window` into SDL's queue. *>
macro void push(SdlEvent ev)
{
	assert(sdl3::pushEvent(&ev));
}

fn void window_roundtrip()
{
	egui_sdl3::Window window;
	if (catch err = window.init({ .title = "egui_sdl3 test", .inner_size = { 320, 240 }, .resizable = true, .visible = false, .decorations = true }))
	{
		io::printfn("egui_sdl3_test: skipping window_roundtrip (%s)", err);
		return;
	}
	defer window.destroy();
	egui_sdl3::State state;
	state.init(&window, 2048);
	defer state.free();
	window.pump_events(0);
	RawInput raw0 = state.take_egui_input(&window);
	assert(raw0.max_texture_side == 2048); // like Rust's RawInput::take: only the first frame carries it
	raw0.free(mem);

	SdlWindowID id = window.id;
	float k = window.pixel_density() / window.pixels_per_point();
	SdlEvent ev;
	ev.motion = { .type = MOUSE_MOTION, .windowID = id, .x = 40, .y = 20 };
	push(ev);
	ev = {};
	ev.button = { .type = MOUSE_BUTTON_DOWN, .windowID = id, .button = 1, .down = true, .clicks = 1, .x = 40, .y = 20 };
	push(ev);
	ev = {};
	ev.wheel = { .type = MOUSE_WHEEL, .windowID = id, .x = 0, .y = 2, .direction = NORMAL };
	push(ev);
	ev = {};
	ev.key = { .type = KEY_DOWN, .windowID = id, .key = KEY_A, .scancode = SdlScancode.A, .mod = KMOD_NONE, .down = true };
	push(ev);
	ev = {};
	ev.text = { .type = TEXT_INPUT, .windowID = id, .text = "hé" };
	push(ev);
	ev = {};
	ev.window = { .type = WINDOW_CLOSE_REQUESTED, .windowID = id };
	push(ev);

	assert(!window.pump_events(0.5), "close request");
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	assert(raw.pixels_per_point > 0);
	bool moved, pressed, wheel, key, text;
	foreach (e : raw.events)
	{
		switch (e.kind)
		{
			case POINTER_MOVED:
				assert(math::abs(e.pos.x - 40 * k) < 0.01f && math::abs(e.pos.y - 20 * k) < 0.01f);
				moved = true;
			case POINTER_BUTTON:
				assert(e.button.button == PRIMARY && e.button.pressed);
				pressed = true;
			case MOUSE_WHEEL:
				assert(e.wheel.unit == LINE && e.wheel.delta.y == 2);
				wheel = true;
			case KEY:
				assert(e.key.key == A && e.key.pressed);
				key = true;
			case TEXT:
				assert(e.text == "hé");
				text = true;
			default:
				break;
		}
	}
	assert(moved && pressed && wheel && key && text);
	window.cancel_close();
	assert(window.is_open());

	// wake() makes a waiting pump return early.
	window.wake();
	assert(window.pump_events(5.0));
	assert(window.native_handle().kind == (env::WIN32 ? raw_window_handle::SurfaceKind.WIN32 : env::DARWIN ? raw_window_handle::SurfaceKind.METAL : raw_window_handle::SurfaceKind.XLIB));
}

macro bool @open_sdl(egui_sdl3::Window* window, String name)
{
	if (catch err = window.init({ .title = name, .inner_size = { 240, 160 }, .resizable = true, .visible = false, .decorations = true }))
	{
		io::printfn("egui_sdl3_test: skipping %s (%s)", name, err);
		return false;
	}
	return true;
}

fn void sdl_winit_window_queries()
{
	egui_sdl3::Window window;
	if (!@open_sdl(&window, "queries")) return;
	defer window.destroy();
	WinitWindow w = &window;
	assert(w.title() == "queries" && w.scale_factor() == (double)window.pixels_per_point());
	assert(w.inner_size().x == (uint)window.inner_size_px()[0]);
	assert(!w.is_visible()!! && !w.is_fullscreen());
	@pool()
	{
		MonitorHandle[] monitors = w.available_monitors(tmem);
		assert(monitors.len >= 1 && monitors[0].size.x > 0 && monitors[0].scale_factor > 0);
	};
	assert(w.current_monitor()!!.size.x > 0);
	ViewportInfo info;
	egui_winit::update_viewport_info(&info, null, w, true);
	assert(info.title == "queries" && info.native_pixels_per_point == window.pixels_per_point());
	// set_outer_position / outer_position round trip (physical pixels).
	if (try int[<2>] op = w.outer_position())
	{
		w.set_outer_position(op + { 16, 8 });
		window.pump_events(0);
		int[<2>] op2 = w.outer_position()!!;
		assert(math::abs(op2.x - op.x - 16) <= 2 && math::abs(op2.y - op.y - 8) <= 2);
	}
}

fn void sdl_viewport_commands()
{
	egui_sdl3::Window window;
	if (!@open_sdl(&window, "commands")) return;
	defer window.destroy();
	float ppp = window.pixels_per_point();
	window.apply_viewport_command(&&viewport_command::title("renamed ✓"));
	assert(window.title() == "renamed ✓");
	window.apply_viewport_command(&&viewport_command::inner_size({ 200, 100 }));
	assert(math::abs((float)window.inner_size_px()[0] - 200 * ppp) <= 2.0f);
	window.apply_viewport_command(&&viewport_command::min_inner_size({ 50, 40 }));
	assert(math::abs(window.min_inner_size.x - 50) < 1.0f);
	window.apply_viewport_command(&&viewport_command::max_inner_size({ 300, 200 }));
	assert(math::abs(window.max_inner_size.y - 200) < 1.0f);
	window.apply_viewport_command(&&viewport_command::resizable(false));
	assert(!window.flags().resizable);
	window.apply_viewport_command(&&viewport_command::window_level(ALWAYS_ON_TOP));
	assert(window.flags().always_on_top);
	window.apply_viewport_command(&&viewport_command::decorations(false));
	assert(!window.is_decorated());
	char[16] px;
	window.apply_viewport_command(&&viewport_command::icon({ .rgba = px[..], .width = 2, .height = 2 }));
	window.apply_viewport_command(&&viewport_command::close());
	assert(!window.is_open());
}

fn void sdl_events_reach_the_state()
{
	egui_sdl3::Window window;
	if (!@open_sdl(&window, "events")) return;
	defer window.destroy();
	egui_sdl3::State state;
	state.init(&window, 1024);
	defer state.free();
	window.pump_events(0);
	RawInput raw0 = state.take_egui_input(&window);
	raw0.free(mem);
	SdlEvent ev;
	ev.edit = { .type = TEXT_EDITING, .windowID = window.id, .text = "ka", .start = 2, .length = 0 };
	window.handle_event(&ev);
	ev = {};
	ev.text = { .type = TEXT_INPUT, .windowID = window.id, .text = "か" };
	window.handle_event(&ev);
	ev = {};
	ev.drop = { .type = DROP_FILE, .windowID = window.id, .data = "/tmp/dropped.txt" };
	window.handle_event(&ev);
	ev = {};
	ev.tfinger = { .type = FINGER_DOWN, .windowID = window.id, .touchID = (SdlTouchID)7, .fingerID = (SdlFingerID)1, .x = 0.5f, .y = 0.5f, .pressure = 1 };
	window.handle_event(&ev);
	ev = {};
	ev.motion = { .type = MOUSE_MOTION, .windowID = window.id, .x = 10, .y = 10, .xrel = 3, .yrel = -2 };
	window.handle_event(&ev);
	window.apply_viewport_command(&&(ViewportCommand){ .kind = REQUEST_CUT });
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	bool preedit, commit, touch, cut, moved;
	foreach (e : raw.events)
	{
		switch (e.kind)
		{
			case IME:
				if (e.ime.kind == PREEDIT && e.ime.text == "ka") preedit = true;
				if (e.ime.kind == COMMIT && e.ime.text == "か") commit = true;
			case TOUCH: touch = true;
			case CUT: cut = true;
			case MOUSE_MOVED: moved = e.delta == (Vec2){ 3, -2 };
			default: break;
		}
	}
	assert(preedit && commit && touch && cut && moved);
	assert(raw.dropped_files.len() == 1 && raw.viewport.title == "events");
	assert(egui_sdl3::sdl_button_to_mouse_button(4) == BACK && egui_sdl3::sdl_button_to_mouse_button(9) == OTHER);
	assert(egui_sdl3::modifiers_state_from_sdl(KMOD_LSHIFT | KMOD_LGUI).super_key);
	assert(egui_sdl3::modifiers_state_after_key({}, KEY_RCTRL, true).control_key);
}

fn void sdl_create_window_from_builder()
{
	ViewportBuilder b = viewport_builder::default_().with_title("built").with_inner_size({ 180, 90 }).with_max_inner_size({ 400, 300 })
		.with_visible(false).with_window_level(ALWAYS_ON_TOP);
	egui_sdl3::Window window;
	if (catch err = egui_sdl3::create_window(&window, null, &b))
	{
		io::printfn("egui_sdl3_test: skipping sdl_create_window_from_builder (%s)", err);
		return;
	}
	defer window.destroy();
	assert(window.title() == "built" && math::abs(window.max_inner_size.x - 400) < 1.0f);
	assert(math::abs(window.inner_size_points().x - 180) <= 1.0f);
	assert(window.flags().always_on_top);
}

<* Count the KEY presses of `key` in a State's pending input. *>
macro int sdl_key_presses(egui_sdl3::State* state, Key key)
{
	int n;
	foreach (e : state.input.events) if (e.kind == KEY && e.key.key == key && e.key.pressed) n++;
	return n;
}

<* Push a key press for the window `id`. *>
macro void push_key(SdlWindowID id, SdlKeycode key, SdlScancode scancode)
{
	SdlEvent ev;
	ev.key = { .type = KEY_DOWN, .windowID = id, .key = key, .scancode = scancode, .mod = KMOD_NONE, .down = true };
	push(ev);
}

<*
 Several windows in one process (egui viewports): pumping either routes each window's events to it, a close request
 is per window, and either can be destroyed first while the other keeps working (SDL stays initialised).
*>
fn void sdl_two_windows()
{
	foreach (bool child_first : (bool[]){ true, false })
	{
		egui_sdl3::Window root;
		if (!@open_sdl(&root, "root")) return;
		egui_sdl3::Window* child = mem::new(egui_sdl3::Window);
		child.init({ .title = "child", .inner_size = { 160, 120 }, .visible = false })!!;
		egui_sdl3::State rs;
		rs.init(&root);
		egui_sdl3::State cs;
		cs.init(child);
		assert(egui_sdl3::window_from_id(root.id) == &root && egui_sdl3::window_from_id(child.id) == child);

		push_key(child.id, KEY_A, SdlScancode.A);
		push_key(root.id, KEY_B, SdlScancode.B);
		root.pump_events(0.2);
		assert(sdl_key_presses(&cs, A) == 1 && sdl_key_presses(&cs, B) == 0);
		assert(sdl_key_presses(&rs, B) == 1 && sdl_key_presses(&rs, A) == 0);

		// The child's close button closes the child only.
		SdlEvent ev;
		ev.window = { .type = WINDOW_CLOSE_REQUESTED, .windowID = child.id };
		push(ev);
		assert(root.pump_events(0.2));
		assert(!child.is_open() && root.is_open());
		child.cancel_close();

		egui_sdl3::Window* first = child_first ? child : &root;
		egui_sdl3::Window* last = child_first ? &root : child;
		egui_sdl3::State* last_state = child_first ? &rs : &cs;
		(child_first ? &cs : &rs).free();
		first.destroy();
		assert(!first.pump_events());
		push_key(last.id, KEY_C, SdlScancode.C);
		assert(last.pump_events(0.2));
		assert(sdl_key_presses(last_state, C) == 1);
		last_state.free();
		last.destroy();
		free(child);
	}
}

alias SdlGlGenTexturesFn = fn void(CInt n, CUInt* textures);
alias SdlGlBindTextureFn = fn void(CUInt target, CUInt texture);
alias SdlGlIsTextureFn = fn char(CUInt texture);

<* A child window that draws with the root's GL context (WindowOptions.share_gl_context). *>
fn void sdl_gl_shared_context_child()
{
	egui_sdl3::Window root;
	if (catch err = root.init({ .title = "gl root", .inner_size = { 200, 150 }, .visible = false, .decorations = true, .graphics = OPENGL }))
	{
		io::printfn("egui_sdl3_test: skipping sdl_gl_shared_context_child (%s)", err);
		return;
	}
	defer root.destroy();
	egui_sdl3::Window child;
	child.init({ .title = "gl child", .inner_size = { 120, 90 }, .visible = false, .decorations = true, .share_gl_context = &root })!!;
	assert(child.graphics == OPENGL && child.gl_context == root.gl_context && child.gl_context_owner == &root);
	assert(root.gl_context_borrowers == 1);
	assert(child.gl_context_version().major == root.gl_context_version().major && child.gl_context_version().minor == root.gl_context_version().minor);
	assert(sdlgl::getCurrentContext() == root.gl_context && sdlgl::getCurrentWindow() == child.handle);

	SdlGlGenTexturesFn gen = (SdlGlGenTexturesFn)egui_sdl3::get_proc_address("glGenTextures");
	SdlGlBindTextureFn bind = (SdlGlBindTextureFn)egui_sdl3::get_proc_address("glBindTexture");
	SdlGlIsTextureFn is_texture = (SdlGlIsTextureFn)egui_sdl3::get_proc_address("glIsTexture");
	CUInt tex;
	gen(1, &tex);
	bind(0x0DE1, tex); // GL_TEXTURE_2D
	root.make_current();
	assert(sdlgl::getCurrentWindow() == root.handle && is_texture(tex));
	child.make_current();
	assert(sdlgl::getCurrentWindow() == child.handle && is_texture(tex));
	child.swap_buffers();

	// Destroying the borrower leaves the context to its owner.
	child.destroy();
	assert(root.gl_context_borrowers == 0 && root.gl_context);
	root.make_current();
	assert(is_texture(tex));
	assert(root.pump_events(0.0));
}
