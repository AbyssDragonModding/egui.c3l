<*
 egui_glfw as an egui_winit window: WinitWindow queries, viewport commands, create_window and the event path into
 egui_winit::State, on a hidden GLFW window (skipped without a display).
*>
module egui_glfw_winit_test @test @feat(EGUI_GLFW);
import egui, emath, egui_winit, egui_glfw, glfw, std::io, std::math @norecurse, std::collections::list;

alias Window = egui_glfw::Window;
alias State = egui_glfw::State;

macro bool @open(Window* window, String name)
{
	if (catch err = window.init({ .title = name, .inner_size = { 240, 160 }, .resizable = true, .visible = false, .decorations = true }))
	{
		io::printfn("%s skipped: no display (%s)", name, err);
		return false;
	}
	return true;
}

fn void glfw_winit_window_queries()
{
	Window window;
	if (!@open(&window, "queries")) return;
	defer window.destroy();
	WinitWindow w = &window;
	assert(w.title() == "queries");
	assert(w.scale_factor() == (double)window.pixels_per_point());
	uint[<2>] inner = w.inner_size();
	assert(inner.x == (uint)window.inner_size_px()[0]);
	assert(!w.is_visible()!! && !w.is_fullscreen());
	@pool()
	{
		MonitorHandle[] monitors = w.available_monitors(tmem);
		assert(monitors.len >= 1 && monitors[0].size.x > 0);
	};
	MonitorHandle m = w.current_monitor()!!;
	assert(m.size.x > 0);
	ViewportInfo info;
	egui_winit::update_viewport_info(&info, null, w, true);
	assert(info.title == "queries" && info.native_pixels_per_point == window.pixels_per_point());
	if (!egui_glfw::is_wayland())
	{
		int[<2>] ip = w.inner_position()!!;
		int[<2>] op = w.outer_position()!!;
		assert(ip.y >= op.y);
		assert(info.has_inner_rect);
	}
}

fn void glfw_viewport_commands()
{
	Window window;
	if (!@open(&window, "commands")) return;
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
	assert(glfw::getWindowAttrib(window.handle, glfw::RESIZABLE) == 0);
	window.apply_viewport_command(&&viewport_command::window_level(ALWAYS_ON_TOP));
	assert(glfw::getWindowAttrib(window.handle, glfw::FLOATING) != 0);
	window.apply_viewport_command(&&viewport_command::decorations(false));
	assert(!window.is_decorated());
	window.apply_viewport_command(&&(ViewportCommand){ .kind = CURSOR_VISIBLE, .flag = false });
	assert(!window.cursor_visible);
	window.apply_viewport_command(&&(ViewportCommand){ .kind = MOUSE_PASSTHROUGH, .flag = true });
	assert(glfw::getWindowAttrib(window.handle, glfw::MOUSE_PASSTHROUGH) != 0);
	char[16] px;
	window.apply_viewport_command(&&viewport_command::icon({ .rgba = px[..], .width = 2, .height = 2 }));
	window.apply_viewport_command(&&viewport_command::close());
	assert(!window.is_open());
}

fn void glfw_events_reach_the_state()
{
	Window window;
	if (!@open(&window, "events")) return;
	defer window.destroy();
	State state;
	state.init(&window, 1024);
	defer state.free();
	// What GLFW's callbacks send:
	window.send(window_event::cursor_moved({ 10, 20 }));
	window.sync_modifiers(egui_glfw::modifiers_state_from_glfw(glfw::MOD_SHIFT));
	window.send(window_event::mouse_input(PRESSED, egui_glfw::glfw_button_to_mouse_button(glfw::MOUSE_BUTTON_LEFT)));
	window.send(window_event::keyboard_input(key_event::text_only("x")));
	window.send(window_event::dropped_file("/tmp/dropped.txt"));
	window.apply_viewport_command(&&(ViewportCommand){ .kind = REQUEST_COPY });
	RawInput raw = state.take_egui_input(&window);
	defer raw.free(mem);
	float ppp = window.pixels_per_point();
	assert(raw.events[0].kind == POINTER_MOVED && raw.events[0].pos == (Pos2){ 10, 20 } / ppp);
	assert(raw.events[1].kind == MODIFIERS_CHANGED && raw.events[2].kind == POINTER_BUTTON && raw.events[2].button.modifiers.shift);
	assert(raw.events[3].kind == TEXT && raw.events[4].kind == COPY);
	assert(raw.dropped_files.len() == 1 && raw.max_texture_side == 1024 && raw.viewport.title == "events");
	assert(egui_glfw::glfw_button_to_mouse_button(7) == OTHER);
	assert(egui_glfw::modifiers_state_after_key({}, glfw::KEY_LEFT_CONTROL, true).control_key);
}

fn void glfw_create_window_from_builder()
{
	ViewportBuilder b = viewport_builder::default_().with_title("built").with_inner_size({ 180, 90 }).with_max_inner_size({ 400, 300 })
		.with_visible(false).with_window_level(ALWAYS_ON_TOP);
	Window window;
	if (catch err = egui_glfw::create_window(&window, null, &b))
	{
		io::printfn("glfw_create_window_from_builder skipped: no display (%s)", err);
		return;
	}
	defer window.destroy();
	assert(window.title() == "built" && math::abs(window.max_inner_size.x - 400) < 1.0f);
	assert(math::abs(window.inner_size_points().x - 180) <= 1.0f);
	assert(glfw::getWindowAttrib(window.handle, glfw::FLOATING) != 0);
}

alias GlGenTexturesFn = fn void(CInt n, CUInt* textures);
alias GlBindTextureFn = fn void(CUInt target, CUInt texture);
alias GlIsTextureFn = fn char(CUInt texture);
alias GlDeleteTexturesFn = fn void(CInt n, CUInt* textures);

<* Pump `w` until `child` asked for a repaint (a resize arrives asynchronously on some platforms). *>
macro bool pump_until_repaint(Window* w, Window* child)
{
	for (int i = 0; i < 100; i++)
	{
		w.pump_events(0.01);
		if (child.take_repaint_request()) return true;
	}
	return false;
}

<*
 Several windows in one process (egui viewports): GLFW stays initialised while any window lives, a child shares the
 root's GL objects (WindowOptions.share), each window keeps its own events / close request, and destroying either
 first leaves the other working.
*>
fn void glfw_two_windows_and_gl_sharing()
{
	foreach (bool child_first : (bool[]){ true, false })
	{
		Window root;
		if (!@open(&root, "root")) return;
		Window* child = mem::new(Window);
		child.init({ .title = "child", .inner_size = { 160, 120 }, .resizable = true, .visible = false, .decorations = true, .share = &root })!!;
		State rs;
		rs.init(&root);
		State cs;
		cs.init(child);
		assert(child.has_gl_context && glfw::getCurrentContext() == child.handle);

		// A texture made in the root's context is visible in the child's (one share group).
		GlGenTexturesFn gen = (GlGenTexturesFn)egui_glfw::get_proc_address("glGenTextures");
		GlBindTextureFn bind = (GlBindTextureFn)egui_glfw::get_proc_address("glBindTexture");
		GlIsTextureFn is_texture = (GlIsTextureFn)egui_glfw::get_proc_address("glIsTexture");
		GlDeleteTexturesFn del = (GlDeleteTexturesFn)egui_glfw::get_proc_address("glDeleteTextures");
		root.make_current();
		CUInt tex;
		gen(1, &tex);
		bind(0x0DE1, tex); // GL_TEXTURE_2D: the name becomes a texture object
		assert(tex != 0 && is_texture(tex));
		child.make_current();
		assert(is_texture(tex), "the child context does not share the root's objects");

		// Events of one window (a resize) reach that window only, whichever window is pumped.
		root.pump_events(0.01);
		root.take_repaint_request();
		child.take_repaint_request();
		child.set_inner_size({ 140, 100 });
		assert(pump_until_repaint(&root, child));
		// The resize went to the child's State, not the root's.
		RawInput craw = cs.take_egui_input(child);
		RawInput rraw = rs.take_egui_input(&root);
		assert(math::abs(craw.screen_rect.width() - 140) <= 1.0f, "%s", craw.screen_rect);
		assert(math::abs(rraw.screen_rect.width() - 240) <= 1.0f, "%s", rraw.screen_rect);
		craw.free(mem);
		rraw.free(mem);

		// A close request of the child is the child's only.
		child.apply_viewport_command(&&viewport_command::close());
		assert(!child.is_open() && root.is_open() && root.pump_events(0.0));
		child.cancel_close();

		// Destroy either first; the other keeps pumping and its context still has the shared texture.
		Window* first = child_first ? child : &root;
		Window* last = child_first ? &root : child;
		(child_first ? &cs : &rs).free();
		first.destroy();
		assert(egui_glfw::glfw_initialized());
		assert(last.pump_events(0.01) && last.is_open());
		last.make_current();
		assert(is_texture(tex));
		del(1, &tex);
		(child_first ? &rs : &cs).free();
		last.destroy();
		free(child);
		assert(!egui_glfw::glfw_initialized());
	}
}
