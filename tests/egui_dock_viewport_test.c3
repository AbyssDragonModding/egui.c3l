<*
 Tests of the C3 extension `DockArea.windows_leave_bounds`: floating windows that leave the root viewport become
 native immediate viewports (Dear ImGui's multi-viewport windows). Headless: a fake immediate viewport renderer runs
 the nested pass of each native window with its own `RawInput` (`viewport_id`, `ViewportInfo.inner_rect`), applies
 the `OuterPosition` / `InnerSize` commands to its simulated OS window, and the pointer is simulated on the desktop:
 the viewport under it gets the events, in its own points, and the one that got the button press keeps them until
 the release (mouse capture).

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_dock/**' tests/egui_dock_viewport_test.c3
*>
module egui_dock_viewport_test;
import egui_dock, egui_dock::dock_state, egui, emath, epaint, std::math @norecurse;

<* The root viewport's content on the desktop: an 800x600 window at (100, 100). *>
const Rect ROOT_DESKTOP = { { 100, 100 }, { 900, 700 } };
<* A native window's desktop rect, right of the root viewport. *>
const Rect OUTSIDE = { { 1000, 200 }, { 1250, 380 } };

// ----------------------------------------------------------------------------
// Tabs

struct Viewer (TabViewer{int})
{
	int dummy;
}

fn Id Viewer.id(&self, int* tab) @dynamic => egui::id::from_int((ulong)*tab + 1000);
fn WidgetText Viewer.title(&self, int* tab) @dynamic => widget_text::from_str(string::tformat("Tab %d", *tab));
fn void Viewer.ui(&self, Ui* ui, int* tab) @dynamic => ui.label(string::tformat("Body of tab %d", *tab));

// ----------------------------------------------------------------------------
// The simulated desktop

<* A native window the fake renderer keeps for a viewport. *>
struct NativeSim
{
	ViewportId id;
	<* Its content rect on the desktop (moved and resized by the viewport commands). *>
	Rect rect;
	RawInput raw;
	bool alive;
	bool ran;
	int passes;
	ViewportBuilder builder;
	int position_commands;
	int size_commands;
}

struct Sim
{
	Context ctx;
	RawInput raw;
	double time;
	DockState{int} dock;
	Viewer viewer;
	<* Show with `DockArea.windows_leave_bounds(true)`. *>
	bool leave;
	<* Show with `DockArea.window_drag_docks(..)`. *>
	bool drag_docks;
	NativeSim[4] natives;
	usz native_count;
	int renderer_calls;
	<* The pointer, on the desktop; the viewport it is over; the viewport holding the button. *>
	Pos2 pointer;
	ViewportId hovered;
	bool has_capture;
	ViewportId capture;
	FullOutput last;
	<*
	 Run each native window's pass in its own scratch pool, freed (and scribbled over) right after it, as an
	 integration that passes a per-pass `tmem` does.
	*>
	bool scratch_native_passes;
}

fn void Sim.init(&self, DockState{int} dock, bool leave = true)
{
	*self = {};
	self.ctx.init();
	self.ctx.set_embed_viewports(false);
	self.ctx.set_immediate_viewport_renderer(&sim_renderer, self);
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, ROOT_DESKTOP.size());
	self.raw.pixels_per_point = 1.0f;
	self.raw.viewport.has_inner_rect = true;
	self.raw.viewport.inner_rect = ROOT_DESKTOP;
	self.dock = dock;
	self.leave = leave;
	self.drag_docks = true;
	for (int i = 0; i < 3; i++) self.frame();
}

fn void Sim.free(&self)
{
	for (usz i = 0; i < self.native_count; i++) self.natives[i].raw.free(mem);
	self.dock.free();
	self.raw.free(mem);
	self.ctx.free();
}

fn NativeSim* Sim.native(&self, ViewportId id)
{
	for (usz i = 0; i < self.native_count; i++)
	{
		if (self.natives[i].id == id) return &self.natives[i];
	}
	return null;
}

<* The fake immediate viewport renderer: opens (or reuses) the OS window and runs the nested pass. *>
fn void sim_renderer(Context* ctx, ImmediateViewport* viewport, void* user)
{
	Sim* s = user;
	s.renderer_calls++;
	NativeSim* n = s.native(viewport.ids.this);
	if (!n)
	{
		assert(s.native_count < s.natives.len);
		n = &s.natives[s.native_count++];
		*n = { .id = viewport.ids.this };
		n.raw.init(mem);
	}
	if (!n.alive)
	{
		// A new OS window, created from the builder.
		n.alive = true;
		n.rect = rect::from_min_size(viewport.builder.position, viewport.builder.inner_size);
	}
	n.builder = viewport.builder;
	n.ran = true;
	n.raw.viewport_id = n.id;
	n.raw.screen_rect = rect::from_min_size({ 0, 0 }, n.rect.size());
	n.raw.pixels_per_point = 1.0f;
	n.raw.time = s.time;
	n.raw.viewport.has_inner_rect = true;
	n.raw.viewport.inner_rect = n.rect;
	if (s.scratch_native_passes)
	{
		@pool() { ctx.run_ui(&n.raw, viewport.viewport_ui_cb, viewport.user); };
		@pool()
		{
			char[] junk = mem::talloc_array(char, 1 << 16);
			junk[..] = 0xAB;
		};
	}
	else
	{
		ctx.run_ui(&n.raw, viewport.viewport_ui_cb, viewport.user);
	}
	n.raw.clear_events(mem);
	n.passes++;
}

fn void sim_frame(Context* ctx, void* user)
{
	Sim* s = user;
	dock_area::new{int}(&s.dock)
		.windows_leave_bounds(s.leave)
		.window_drag_docks(s.drag_docks)
		.show(ctx, &s.viewer);
}

<* Run a root frame (and the nested passes of the native windows), then apply the viewport commands. *>
fn FullOutput Sim.frame(&self)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	for (usz i = 0; i < self.native_count; i++) self.natives[i].ran = false;
	FullOutput out = self.ctx.run(&self.raw, &sim_frame, self);
	self.raw.clear_events(mem);
	for (usz i = 0; i < self.native_count; i++)
	{
		NativeSim* n = &self.natives[i];
		if (n.ran) continue;
		n.alive = false; // closed: not shown this frame
		n.raw.clear_events(mem);
	}
	out.viewport_outputs.@each(; ViewportId id, ViewportOutput vo) {
		NativeSim* n = self.native(id);
		if (n)
		{
			foreach (cmd : vo.commands)
			{
				switch (cmd.kind)
				{
					case OUTER_POSITION:
						n.rect = rect::from_min_size(cmd.pos, n.rect.size());
						n.position_commands++;
					case INNER_SIZE:
						n.rect.max = n.rect.min + cmd.size;
						n.size_commands++;
					default:
						break;
				}
			}
		}
	};
	self.last = out;
	return out;
}

fn void Sim.frames(&self, int count)
{
	for (int i = 0; i < count; i++) self.frame();
}

<* The topmost native window under `p`, else the root viewport. *>
fn ViewportId Sim.viewport_at(&self, Pos2 p)
{
	for (usz i = self.native_count; i > 0; i--)
	{
		NativeSim* n = &self.natives[i - 1];
		if (n.alive && n.rect.contains(p)) return n.id;
	}
	return viewport_id::ROOT;
}

fn RawInput* Sim.raw_of(&self, ViewportId id)
{
	if (id == viewport_id::ROOT) return &self.raw;
	return &self.native(id).raw;
}

<* `p` (desktop) in the points of viewport `id`. *>
fn Pos2 Sim.local(&self, ViewportId id, Pos2 p)
{
	if (id == viewport_id::ROOT) return p - ROOT_DESKTOP.min;
	return p - self.native(id).rect.min;
}

fn void Sim.move(&self, Pos2 p)
{
	self.pointer = p;
	ViewportId target = self.has_capture ? self.capture : self.viewport_at(p);
	if (target != self.hovered) self.raw_of(self.hovered).events.push(event::pointer_gone());
	self.hovered = target;
	self.raw_of(target).events.push(event::pointer_moved(self.local(target, p)));
}

fn void Sim.press(&self)
{
	self.capture = self.viewport_at(self.pointer);
	self.has_capture = true;
	self.raw_of(self.capture).events.push(event::pointer_button(self.local(self.capture, self.pointer), PRIMARY, true, {}));
}

fn void Sim.release(&self)
{
	self.raw_of(self.capture).events.push(event::pointer_button(self.local(self.capture, self.pointer), PRIMARY, false, {}));
	self.has_capture = false;
}

<* Press at `from` and move to `to` in `steps` frames, keeping the button down. *>
fn void Sim.drag_to(&self, Pos2 from, Pos2 to, int steps = 10)
{
	self.move(from);
	self.frame();
	self.press();
	self.frame();
	for (int i = 1; i <= steps; i++)
	{
		self.move(from + (to - from) * ((float)i / (float)steps));
		self.frame();
	}
}

<* Rest (longer than the overlay's preference time), release and settle. *>
fn void Sim.drop(&self)
{
	self.frames(30);
	self.release();
	self.frames(4);
}

<* The window state of the window holding `tab`. *>
fn egui_dock::WindowState* Sim.window_of(&self, int tab) => self.dock.get_window_state_mut(self.dock.find_tab(tab)!!.surface)!!;

<* Where the content of the viewport showing the window of `tab` starts on the desktop. *>
fn Pos2 Sim.window_origin(&self, int tab)
{
	egui_dock::WindowState* ws = self.window_of(tab);
	if (!ws.is_native()) return ROOT_DESKTOP.min;
	return self.native(ws.viewport_id()!!).rect.min;
}

<* A point on the empty part of the tab bar of the window holding `tab`, on the desktop. *>
fn Pos2 Sim.tab_bar(&self, int tab)
{
	Rect leaf = self.dock.node_at(self.dock.find_tab(tab)!!.node_path()).rect()!!;
	return self.window_origin(tab) + (Vec2){ leaf.max.x - 60, leaf.min.y + 12 };
}

<* The centre of the main surface's leaf holding `tab`, on the desktop. *>
fn Pos2 Sim.main_leaf_center(&self, int tab)
{
	Rect leaf = self.dock.node_at(self.dock.find_tab(tab)!!.node_path()).rect()!!;
	return ROOT_DESKTOP.min + (leaf.center() - pos2::ZERO);
}

<* The rect of the first text shape showing `text` in the last root frame (root points). *>
fn Rect? Sim.text_rect(&self, String text)
{
	foreach (&s : self.last.shapes)
	{
		if (s.shape.kind == TEXT && s.shape.text.galley.text() == text) return s.shape.visual_bounding_rect();
	}
	return NOT_FOUND~;
}

fn bool near(Vec2 a, Vec2 b, float tolerance = 2.0f) => math::abs(a.x - b.x) <= tolerance && math::abs(a.y - b.y) <= tolerance;

fn bool same_rect(Rect a, Rect b) => a.min.x == b.min.x && a.min.y == b.min.y && a.max.x == b.max.x && a.max.y == b.max.y;

<* Tabs 0 and 1 docked in the root viewport, tab 2 in a floating window (250x180 at (480, 300)). *>
fn DockState{int} dock_with_window(Rect* native_at = null)
{
	DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
	SurfaceIndex w = dock.add_window({ 2 });
	egui_dock::WindowState* ws = dock.get_window_state_mut(w)!!;
	ws.set_position({ 480, 300 }).set_size({ 250, 180 });
	if (native_at) ws.set_native(*native_at);
	return dock;
}

// ----------------------------------------------------------------------------
// Tests

fn void drag_past_the_bounds_becomes_a_native_viewport() @test
{
	@pool()
	{
		Sim s;
		s.init(dock_with_window());
		defer s.free();
		egui_dock::WindowState* ws = s.window_of(2);
		assert(!ws.is_native() && s.renderer_calls == 0);
		Rect before = ws.rect();

		Pos2 from = s.tab_bar(2);
		s.drag_to(from, from + (Vec2){ 300, 0 });
		ws = s.window_of(2);
		assert(ws.is_native(), "dragged past the right edge: native");
		ViewportId id = ws.viewport_id()!!;
		assert(id != viewport_id::ROOT);
		NativeSim* n = s.native(id);
		assert(n && n.ran, "shown with show_viewport_immediate this frame");
		assert(n.builder.has_decorations && !n.builder.decorations, "undecorated");
		assert(n.builder.has_transparent && n.builder.transparent);
		Rect desktop = ws.desktop_rect()!!;
		assert(n.builder.has_position && near(n.builder.position, desktop.min));
		assert(n.builder.has_inner_size && near(n.builder.inner_size, desktop.size()));
		assert(near(desktop.size(), before.size()), "same size: %s vs %s", desktop, before);
		assert(near(desktop.min, ROOT_DESKTOP.min + (before.min - pos2::ZERO) + (Vec2){ 300, 0 }), "followed the pointer: %s", desktop);
		assert(n.position_commands > 0, "the root viewport's pointer kept moving it");
		assert(near(n.rect.min, desktop.min), "the OS window is where the window is");
		assert(ws.dragged());

		s.drop();
		ws = s.window_of(2);
		assert(ws.is_native() && !ws.dragged(), "still outside: stays native");
		assert(ws.viewport_id()!! == id, "same viewport");
		assert(s.native(id).ran);
		// The window's rect is still reported in the root viewport's points.
		assert(near(ws.rect().min, ws.desktop_rect()!!.min - ROOT_DESKTOP.min));
	};
}

fn void moving_a_native_window_sends_its_position() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		Sim s;
		s.init(dock_with_window(&at));
		defer s.free();
		egui_dock::WindowState* ws = s.window_of(2);
		assert(ws.is_native(), "loaded native");
		NativeSim* n = s.native(ws.viewport_id()!!);
		assert(n && n.alive && near(n.rect.min, OUTSIDE.min) && near(n.rect.size(), OUTSIDE.size()));
		int commands = n.position_commands;

		Pos2 from = s.tab_bar(2);
		s.drag_to(from, from + (Vec2){ 50, 40 });
		ws = s.window_of(2);
		assert(n.position_commands > commands, "OuterPosition sent while moving");
		assert(near(ws.desktop_rect()!!.min, OUTSIDE.min + (Vec2){ 50, 40 }), "moved: %s", ws.desktop_rect()!!);
		assert(near(n.rect.min, OUTSIDE.min + (Vec2){ 50, 40 }), "the OS window moved: %s", n.rect);
		assert(n.size_commands == 0, "not resized");
		assert(ws.dragged());
		s.drop();
		assert(s.window_of(2).is_native() && !s.window_of(2).dragged());
	};
}

fn void resizing_a_native_window_from_its_edge() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		Sim s;
		s.init(dock_with_window(&at));
		defer s.free();
		NativeSim* n = s.native(s.window_of(2).viewport_id()!!);
		Pos2 edge = { OUTSIDE.max.x - 2, OUTSIDE.center().y };
		s.drag_to(edge, edge + (Vec2){ 60, 0 });
		s.drop();
		egui_dock::WindowState* ws = s.window_of(2);
		assert(near(ws.desktop_rect()!!.size(), OUTSIDE.size() + (Vec2){ 60, 0 }), "wider: %s", ws.desktop_rect()!!);
		assert(near(ws.desktop_rect()!!.min, OUTSIDE.min), "the left edge stays");
		assert(n.size_commands > 0 && near(n.rect.size(), OUTSIDE.size() + (Vec2){ 60, 0 }), "InnerSize sent: %s", n.rect);
	};
}

fn void dragged_back_inside_is_embedded_again() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		Sim s;
		s.init(dock_with_window(&at));
		defer s.free();
		s.drag_docks = false;
		ViewportId id = s.window_of(2).viewport_id()!!;
		Pos2 from = s.tab_bar(2);
		// To desktop (300, 200): root points (200, 100), fully inside.
		s.drag_to(from, from + (Vec2){ -700, 0 });
		assert(s.window_of(2).is_native(), "native while the button is down");
		s.drop();
		egui_dock::WindowState* ws = s.window_of(2);
		assert(!ws.is_native(), "embedded again");
		assert(!s.native(id).ran, "its viewport is no longer shown");
		assert(near(ws.rect().min, { 200, 100 }), "at the matching position: %s", ws.rect());
		assert(near(ws.rect().size(), OUTSIDE.size()), "with its size: %s", ws.rect());
		assert(s.dock.find_tab(2)!!.surface != surface_index::MAIN, "still a floating window");
	};
}

fn void native_window_docks_onto_the_main_dock() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		Sim s;
		s.init(dock_with_window(&at));
		defer s.free();
		ViewportId id = s.window_of(2).viewport_id()!!;
		// Dragging the window by its tab bar over the centre of the main leaf docks it there.
		s.drag_to(s.tab_bar(2), s.main_leaf_center(0));
		s.drop();
		assert(s.dock.find_tab(2)!!.surface == surface_index::MAIN, "docked in the root viewport");
		assert(s.dock.main_surface().num_tabs() == 3);
		assert(!s.native(id).ran, "the native window is gone");
	};
}

fn void native_window_tab_docks_onto_the_main_dock() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
		SurfaceIndex w = dock.add_window({ 2, 3 });
		dock.get_window_state_mut(w)!!.set_native(OUTSIDE);
		Sim s;
		s.init(dock);
		defer s.free();
		s.drag_docks = false;
		ViewportId id = s.window_of(2).viewport_id()!!;
		// Tab 2's title: the first tab of the window's tab bar.
		Rect leaf = s.dock.node_at(s.dock.find_tab(2)!!.node_path()).rect()!!;
		Pos2 title = s.window_origin(2) + (Vec2){ leaf.min.x + 25, leaf.min.y + 12 };
		s.drag_to(title, s.main_leaf_center(0));
		s.drop();
		assert(s.dock.find_tab(2)!!.surface == surface_index::MAIN, "the tab is docked in the root viewport");
		assert(s.dock.find_tab(3)!!.surface != surface_index::MAIN, "the other tab stays in the window");
		assert(s.window_of(3).is_native() && s.native(id).ran, "which stays native");
	};
}

fn void tab_dropped_outside_the_root_becomes_a_native_window() @test
{
	@pool()
	{
		Sim s;
		s.init(dock_state::new{int}(mem, { 0, 1 }));
		defer s.free();
		Rect title = s.text_rect("Tab 1")!!;
		Pos2 from = ROOT_DESKTOP.min + (title.center() - pos2::ZERO);
		s.drag_to(from, { 1200, 300 });
		s.drop();
		SurfaceIndex surface = s.dock.find_tab(1)!!.surface;
		assert(surface != surface_index::MAIN, "torn off into a window");
		egui_dock::WindowState* ws = s.window_of(1);
		assert(ws.is_native(), "outside the root viewport: native");
		assert(near(ws.desktop_rect()!!.min, { 1200, 300 }), "at the pointer: %s", ws.desktop_rect()!!);
		assert(s.native(ws.viewport_id()!!).ran);
	};
}

fn void native_window_text_round_trip() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		DockState{int} dock = dock_with_window(&at);
		defer dock.free();
		String text = dock.to_text(tmem);
		assert(text.contains(" native=1 desktop=1000,200,1250,380"), "%s", text);
		DockState{int} loaded = dock_state::from_text{int}(mem, text)!!;
		SurfaceIndex w = loaded.find_tab(2)!!.surface;
		egui_dock::WindowState* ws = loaded.get_window_state_mut(w)!!;
		assert(ws.is_native() && same_rect(ws.desktop_rect()!!, OUTSIDE));
		assert(loaded.to_text(tmem) == text, "round trip");

		// Shown, it opens at the saved desktop rect; saved again after being shown, it keeps it.
		Sim s;
		s.init(loaded);
		defer s.free();
		NativeSim* n = s.native(s.window_of(2).viewport_id()!!);
		assert(n && n.ran && near(n.rect.min, OUTSIDE.min) && near(n.rect.size(), OUTSIDE.size()));
		DockState{int} again = dock_state::from_text{int}(mem, s.dock.to_text(tmem))!!;
		defer again.free();
		assert(same_rect(again.get_window_state_mut(again.find_tab(2)!!.surface)!!.desktop_rect()!!, OUTSIDE));

		// An embedded window writes no native fields.
		DockState{int} plain = dock_with_window();
		defer plain.free();
		assert(!plain.to_text(tmem).contains("native="));
	};
}

fn void without_the_option_nothing_changes() @test
{
	@pool()
	{
		// The option off: the window is constrained to the root viewport as before.
		Sim s;
		s.init(dock_with_window(), leave: false);
		defer s.free();
		Pos2 from = s.tab_bar(2);
		s.drag_to(from, from + (Vec2){ 300, 0 });
		s.drop();
		egui_dock::WindowState* ws = s.window_of(2);
		assert(!ws.is_native() && @catch(ws.viewport_id()));
		assert(s.renderer_calls == 0, "no viewport shown");
		assert(ws.rect().max.x <= ROOT_DESKTOP.width() + 0.5f, "constrained: %s", ws.rect());

		// The option on, but viewports are embedded: the same.
		Sim e;
		e.init(dock_with_window());
		defer e.free();
		e.ctx.set_embed_viewports(true);
		from = e.tab_bar(2);
		e.drag_to(from, from + (Vec2){ 300, 0 });
		e.drop();
		assert(!e.window_of(2).is_native() && e.renderer_calls == 0);
		assert(e.window_of(2).rect().max.x <= ROOT_DESKTOP.width() + 0.5f);

		// A window loaded native while native viewports are not available is embedded at the matching position.
		Rect at = OUTSIDE.translate({ -600, 0 }); // desktop (400, 200): root points (300, 100)
		Sim l;
		l.init(dock_with_window(&at), leave: false);
		defer l.free();
		assert(!l.window_of(2).is_native() && l.renderer_calls == 0);
		assert(near(l.window_of(2).rect().min, { 300, 100 }), "%s", l.window_of(2).rect());
	};
}

<*
 C3 regression: a native window's pass may use a scratch allocator that only lives for that pass. The next root
 pass reads that window's input (`DockArea.pointer_source` through `Context.input_for`), so its pointer events must
 be the Context's own copy, not a view into the freed scratch memory.
*>
fn void native_window_pass_with_a_scratch_allocator() @test
{
	@pool()
	{
		Rect at = OUTSIDE;
		Sim s;
		s.init(dock_with_window(&at));
		defer s.free();
		s.scratch_native_passes = true;
		egui_dock::WindowState* ws = s.window_of(2);
		ViewportId id = ws.viewport_id()!!;
		assert(ws.is_native());

		Pos2 from = s.tab_bar(2);
		s.drag_to(from, from + (Vec2){ 50, 40 });
		PointerState* p = &s.ctx.input_for(id).pointer;
		assert(p.pointer_events.entries == p.kept_events.entries, "the native window's events are an owned copy");
		assert(near(s.window_of(2).desktop_rect()!!.min, OUTSIDE.min + (Vec2){ 50, 40 }), "moved");
		s.drop();
		assert(s.window_of(2).is_native() && !s.window_of(2).dragged(), "the release from the native pass was seen");
	};
}
