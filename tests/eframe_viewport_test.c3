<*
 eframe's multi-viewport runner (`eframe::runner`, Rust: the `Viewport` / `handle_viewport_output` /
 `render_immediate_viewport` parts of eframe's wgpu and glow integrations) driven headless: a mock window backend that
 can open any number of windows and a mock painter with a surface per viewport. Checks that deferred and immediate
 viewports get their own windows, that their uis run, that closing a child window reaches its ui as
 `ViewportInfo.close_requested()` and the window is destroyed once egui drops the viewport, that builder patches reach
 the window, that hidden child windows are not painted, and that embedded mode opens no windows.
*>
module eframe_viewport_test;
import eframe, eframe::runner, eframe::native_options, egui, emath, ecolor, epaint, raw_window_handle, egui_winit, std::io, std::math @norecurse, std::thread, eframe::user_event, eframe::frame;

int g_windows_opened;     // child windows created
int g_windows_closed;     // child windows destroyed
int g_surfaces;           // painter surfaces alive (add_viewport - remove_viewport)
int g_viewport_paints;    // paint_viewport calls
ulong g_counted_viewport; // the viewport whose paints `g_counted_paints` counts
int g_counted_paints;     // paint_viewport calls of `g_counted_viewport`

struct MockWindow
{
	bool close_requested;
	bool destroyed;
	bool visible;
	char[64] title_buf;    // the last title (builder or TITLE command)
	sz title_len;
	int title_commands;    // TITLE commands applied
}

fn void MockWindow.set_title(&self, String title)
{
	self.title_len = math::min(title.len, self.title_buf.len);
	self.title_buf[:self.title_len] = title[:self.title_len];
}
fn String MockWindow.title(&self) => (String)self.title_buf[:self.title_len];
fn bool MockWindow.is_open(&self) => !self.close_requested && !self.destroyed;
fn void MockWindow.request_close(&self) { self.close_requested = true; }
fn void MockWindow.cancel_close(&self) { self.close_requested = false; }
fn bool MockWindow.pump_events(&self, double timeout_seconds = 0.0) => !self.destroyed;
fn bool MockWindow.take_repaint_request(&self) => false;
fn bool MockWindow.is_minimized(&self) => false;
fn bool MockWindow.is_maximized(&self) => false;
fn sz[<2>] MockWindow.inner_size_px(&self) => { 200, 100 };
fn Vec2 MockWindow.inner_size_points(&self) => { 200, 100 };
fn int[<2>]? MockWindow.outer_position(&self) => { 0, 0 };
fn void MockWindow.set_outer_position(&self, int[<2>] pos) {}
fn void MockWindow.set_maximized(&self, bool maximized) {}
fn void MockWindow.show(&self) { self.visible = true; }
fn void MockWindow.apply_viewport_command(&self, ViewportCommand* cmd)
{
	switch (cmd.kind)
	{
		case CLOSE: self.request_close();
		case TITLE:
			self.title_commands++;
			self.set_title(cmd.title);
		default: break;
	}
}

struct MockState
{
	RawInput input;
	double now;
}

fn double MockState.time(&self) => self.now;
fn void MockState.set_egui_ctx(&self, Context* ctx) {}
fn RawInput MockState.take_egui_input(&self, MockWindow* window)
{
	self.now += 1.0 / 60.0;
	self.input.time = self.now;
	self.input.screen_rect = { { 0, 0 }, { 200, 100 } };
	return self.input.take(mem);
}
fn void MockState.handle_platform_output(&self, MockWindow* window, PlatformOutput* output) {}

struct MockWindowBackend
{
	MockWindow window;
	MockState state;
	bool child;
}

fn void? MockWindowBackend.open(&self, eframe::WindowSpec* spec) { self.window.visible = spec.visible; }
fn void? MockWindowBackend.open_viewport(&self, Context* ctx, ViewportBuilder* builder, eframe::WindowSpec* spec, MockWindowBackend* share)
{
	assert(share != null && !share.child, "child windows are made with the root window");
	self.child = true;
	self.window.visible = !builder.has_visible || builder.visible;
	self.window.set_title(builder.title);
	self.state.input.init(mem);
	g_windows_opened++;
}
fn bool MockWindowBackend.supports_viewports(&self) => true;
fn void MockWindowBackend.init_state(&self, sz max_texture_side, Allocator allocator = mem) {}
fn void MockWindowBackend.set_viewport_id(&self, ViewportId id) {}
fn void MockWindowBackend.free_state(&self) => self.state.input.free(mem);
fn void MockWindowBackend.close(&self)
{
	self.window.destroyed = true;
	if (self.child) g_windows_closed++;
}
fn eframe::WindowSurface MockWindowBackend.surface(&self) => {};
fn void MockWindowBackend.make_current(&self) {}
fn void MockWindowBackend.swap_buffers(&self) {}
fn Vec2? MockWindowBackend.monitor_size_points(&self) => NOT_FOUND~;
fn void MockWindowBackend.set_position_points(&self, Pos2 pos) {}
fn void* MockWindowBackend.platform_window(&self) => null;
fn egui_winit::WinitWindow MockWindowBackend.winit_window(&self) => null;
fn void MockWindowBackend.wake(&self) {}
fn void MockWindowBackend.set_redraw(&self, eframe::RedrawHook hook, void* user) {}

struct MockPainter { int frames; }

fn eframe::GraphicsApi MockPainter.graphics_api(&self) => NONE;
fn eframe::Renderer MockPainter.renderer(&self) => WGPU;
fn void? MockPainter.init(&self, eframe::WindowSurface surface, eframe::NativeOptions* options, bool transparent, Allocator allocator = mem) {}
fn sz MockPainter.max_texture_side(&self) => 2048;
fn String MockPainter.adapter_name(&self, Allocator allocator) => "mock".copy(allocator);
fn void? MockPainter.paint(&self, sz[2] size_px, float pixels_per_point, Color32 clear, ClippedPrimitive[] primitives, TexturesDelta* delta)
{
	self.frames++;
}
fn void MockPainter.destroy(&self) {}
fn void MockPainter.fill_frame(&self, eframe::Frame* frame) {}
fn void MockPainter.fill_creation_context(&self, eframe::CreationContext* cc) {}
fn bool MockPainter.supports_viewports(&self) => true;
fn void? MockPainter.add_viewport(&self, ulong viewport_id, eframe::WindowSurface* surface)
{
	assert(viewport_id != 0, "the root has its own surface");
	g_surfaces++;
}
fn void MockPainter.remove_viewport(&self, ulong viewport_id) { g_surfaces--; }
fn void? MockPainter.paint_viewport(&self, ulong viewport_id, sz[2] size_px, float pixels_per_point, Color32 clear, ClippedPrimitive[] primitives, TexturesDelta* delta)
{
	g_viewport_paints++;
	if (viewport_id == g_counted_viewport) g_counted_paints++;
}

alias MockRunner = runner::Runner{MockWindowBackend, MockPainter};

<* The example's app: an immediate and a deferred viewport that stop being shown when their window is closed. *>
struct ViewportApp (eframe::App)
{
	bool show_immediate;
	bool show_deferred;
	String deferred_title;
	int immediate_runs;
	int deferred_runs;
	int embedded_runs;
	int immediate_close_seen;
	int deferred_close_seen;
}

fn bool ViewportApp.persist_egui_memory(&self) @dynamic => false;

fn void ViewportApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	if (self.show_immediate)
	{
		ui.ctx.show_viewport_immediate(viewport_id::from_hash_of("immediate_viewport"),
			viewport_builder::default_().with_title("Immediate Viewport").with_inner_size({ 200, 100 }),
			fn (Ui* ui, ViewportClass class, void* data) {
				ViewportApp* app = data;
				if (class == EMBEDDED_WINDOW)
				{
					app.embedded_runs++;
					return;
				}
				assert(class == IMMEDIATE);
				assert(ui.ctx.viewport_id() == viewport_id::from_hash_of("immediate_viewport"));
				app.immediate_runs++;
				ui.label("Hello from immediate viewport");
				if (ui.input().viewport().close_requested())
				{
					app.immediate_close_seen++;
					app.show_immediate = false;
				}
			}, self);
	}
	if (self.show_deferred)
	{
		ui.ctx.show_viewport_deferred(viewport_id::from_hash_of("deferred_viewport"),
			viewport_builder::default_().with_title(self.deferred_title).with_inner_size({ 200, 100 }),
			fn (Ui* ui, ViewportClass class, void* data) {
				ViewportApp* app = data;
				if (class == EMBEDDED_WINDOW)
				{
					app.embedded_runs++;
					return;
				}
				assert(class == DEFERRED);
				assert(ui.ctx.viewport_id() == viewport_id::from_hash_of("deferred_viewport"));
				app.deferred_runs++;
				ui.label("Hello from deferred viewport");
				if (ui.input().viewport().close_requested())
				{
					app.deferred_close_seen++;
					app.show_deferred = false;
				}
			}, self);
	}
}

fn eframe::App? create_app(eframe::CreationContext* cc, void* user) => (ViewportApp*)user;

fn MockRunner* start(ViewportApp* app)
{
	g_windows_opened = 0;
	g_windows_closed = 0;
	g_surfaces = 0;
	g_viewport_paints = 0;
	g_counted_viewport = 0;
	g_counted_paints = 0;
	eframe::NativeOptions options = native_options::default_();
	options.persist_window = false;
	bool started;
	eframe::WinitApp w = runner::create{MockWindowBackend, MockPainter}(eframe::WindowBackend.NATIVE, "viewport test",
		&options, &create_app, app, null, &started)!!;
	assert(started);
	return (MockRunner*)w;
}

<* Pump until nothing is due (at most `n` times). *>
fn void pump_n(MockRunner* r, int n)
{
	for (int i = 0; i < n; i++)
	{
		r.repaint_at = 0;   // keep the root painting, like an app that animates
		assert(r.pump(0)!!.kind == CONTINUE);
	}
}

fn MockWindowBackend* child_window(MockRunner* r, String name)
{
	runner::Viewport{MockWindowBackend, MockPainter}* vp = r.find_viewport(viewport_id::from_hash_of(name));
	return vp ? vp.win : null;
}

fn void viewports_are_not_embedded() @test
{
	ViewportApp app = { .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	assert(!r.ctx.embed_viewports(), "the runner supports real viewports");
}

fn void deferred_viewport_gets_a_window() @test
{
	ViewportApp app = { .show_deferred = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	pump_n(r, 3);
	assert(r.viewports.len() == 1, "%d viewports", r.viewports.len());
	assert(g_windows_opened == 1 && g_surfaces == 1);
	MockWindowBackend* w = child_window(r, "deferred_viewport");
	assert(w != null);
	assert(w.window.title() == "Deferred Viewport");
	assert(app.deferred_runs >= 1, "the deferred ui ran");
	assert(app.embedded_runs == 0);
	assert(g_viewport_paints >= 1);
	assert(w.window.visible, "shown once painted");

	// A changed builder title reaches the window as a TITLE command (ViewportBuilder.patch).
	app.deferred_title = "Renamed";
	pump_n(r, 2);
	w = child_window(r, "deferred_viewport");
	assert(w.window.title_commands >= 1 && w.window.title() == "Renamed", "title %s", w.window.title());
	assert(g_windows_opened == 1, "no recreation for a title change");

	// The app stops showing it: egui drops the viewport, the window is destroyed.
	app.show_deferred = false;
	pump_n(r, 2);
	assert(r.viewports.len() == 0);
	assert(g_windows_closed == 1 && g_surfaces == 0);
}

fn void immediate_viewport_gets_a_window() @test
{
	ViewportApp app = { .show_immediate = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	pump_n(r, 2);
	assert(r.viewports.len() == 1);
	MockWindowBackend* w = child_window(r, "immediate_viewport");
	assert(w != null && w.window.title() == "Immediate Viewport");
	assert(app.immediate_runs >= 2, "runs with every root frame (%d)", app.immediate_runs);
	assert(g_viewport_paints >= 2);
}

fn void closing_child_windows() @test
{
	ViewportApp app = { .show_immediate = true, .show_deferred = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	pump_n(r, 3);
	assert(r.viewports.len() == 2);
	assert(g_windows_opened == 2);

	// The close button of the deferred window: its ui sees the request, the app stops showing it, the window goes.
	child_window(r, "deferred_viewport").window.request_close();
	for (int i = 0; i < 4; i++) assert(r.pump(0)!!.kind == CONTINUE);
	assert(app.deferred_close_seen == 1, "%d", app.deferred_close_seen);
	assert(!app.show_deferred);
	assert(child_window(r, "deferred_viewport") == null);
	assert(r.viewports.len() == 1);
	assert(g_windows_closed == 1);

	// Same for the immediate one (its close event arrives through the parent's pass).
	child_window(r, "immediate_viewport").window.request_close();
	for (int i = 0; i < 4; i++) assert(r.pump(0)!!.kind == CONTINUE);
	assert(app.immediate_close_seen == 1);
	assert(r.viewports.len() == 0);
	assert(g_windows_closed == 2 && g_surfaces == 0);
	assert(r.win.window.is_open(), "closing children does not close the app");
}

fn void embedded_viewports_open_no_windows() @test
{
	ViewportApp app = { .show_immediate = true, .show_deferred = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	r.ctx.set_embed_viewports(true);
	pump_n(r, 2);
	assert(g_windows_opened == 0 && r.viewports.len() == 0);
	assert(app.embedded_runs >= 2);

	// Switching back at run time opens the windows.
	r.ctx.set_embed_viewports(false);
	pump_n(r, 3);
	assert(g_windows_opened == 2 && r.viewports.len() == 2);
}

fn void destroy_closes_child_windows() @test
{
	ViewportApp app = { .show_immediate = true, .show_deferred = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	pump_n(r, 2);
	assert(g_windows_opened == 2);
	r.destroy();
	assert(g_windows_closed == 2 && g_surfaces == 0);
}

<* Force the frame of child viewport `name` to be due at the next pump. *>
fn void make_due(MockRunner* r, String name)
{
	r.find_viewport(viewport_id::from_hash_of(name)).repaint_at = -double::inf;
}

<* Rust: eframe's `is_visible` / `show_ui` of `run_ui_and_paint` (wgpu_integration.rs, glow_integration.rs). *>
fn void hidden_deferred_viewport_is_not_painted() @test
{
	ViewportApp app = { .show_deferred = true, .deferred_title = "Deferred Viewport" };
	MockRunner* r = start(&app);
	defer r.destroy();
	pump_n(r, 3);
	ViewportId id = viewport_id::from_hash_of("deferred_viewport");
	g_counted_viewport = (ulong)id;
	MockWindowBackend* w = child_window(r, "deferred_viewport");
	assert(w != null);
	assert(r.is_viewport_or_descendant_visible(id));

	// Minimized: no pass, no paint.
	w.state.input.viewport.minimized = true;
	int runs = app.deferred_runs;
	int paints = g_counted_paints;
	make_due(r, "deferred_viewport");
	pump_n(r, 1);
	make_due(r, "deferred_viewport");
	pump_n(r, 1);
	assert(!r.is_viewport_or_descendant_visible(id));
	assert(app.deferred_runs == runs, "no pass for a hidden viewport (%d -> %d)", runs, app.deferred_runs);
	assert(g_counted_paints == paints, "a hidden viewport is not painted");
	assert(child_window(r, "deferred_viewport") == w, "the viewport and its window stay");

	// REQUEST_PAINT_WHILE_HIDDEN: one frame is run and painted anyway.
	r.ctx.send_viewport_cmd_to(id, viewport_command::request_paint_while_hidden());
	pump_n(r, 1);
	assert(r.find_viewport(id).wants_paint);
	make_due(r, "deferred_viewport");
	pump_n(r, 1);
	assert(app.deferred_runs == runs + 1, "%d", app.deferred_runs);
	assert(g_counted_paints == paints + 1, "%d", g_counted_paints);
	assert(!r.find_viewport(id).wants_paint, "painting the frame is all that was asked for");
	make_due(r, "deferred_viewport");
	pump_n(r, 1);
	assert(app.deferred_runs == runs + 1 && g_counted_paints == paints + 1, "hidden again");

	// Restored: painted again.
	w.state.input.viewport.minimized = false;
	make_due(r, "deferred_viewport");
	pump_n(r, 1);
	assert(app.deferred_runs == runs + 2 && g_counted_paints == paints + 2);
}

<* A deferred viewport that shows an immediate viewport. *>
struct NestedApp (eframe::App)
{
	int outer_runs;
	int inner_runs;
}

fn bool NestedApp.persist_egui_memory(&self) @dynamic => false;

fn void NestedApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	ui.ctx.show_viewport_deferred(viewport_id::from_hash_of("outer_viewport"),
		viewport_builder::default_().with_title("Outer").with_inner_size({ 200, 100 }),
		fn (Ui* ui, ViewportClass class, void* data) {
			NestedApp* app = data;
			app.outer_runs++;
			ui.ctx.show_viewport_immediate(viewport_id::from_hash_of("inner_viewport"),
				viewport_builder::default_().with_title("Inner").with_inner_size({ 200, 100 }),
				fn (Ui* ui, ViewportClass class, void* data) {
					NestedApp* app = data;
					app.inner_runs++;
					ui.label("inner");
				}, app);
		}, self);
}

fn eframe::App? create_nested_app(eframe::CreationContext* cc, void* user) => (NestedApp*)user;

<* Rust: `is_viewport_or_descendant_visible` — a hidden viewport still runs its ui for a visible immediate child. *>
fn void hidden_viewport_with_visible_descendant_runs_its_ui() @test
{
	NestedApp app;
	g_windows_opened = 0;
	g_windows_closed = 0;
	g_surfaces = 0;
	g_viewport_paints = 0;
	eframe::NativeOptions options = native_options::default_();
	options.persist_window = false;
	bool started;
	MockRunner* r = (MockRunner*)runner::create{MockWindowBackend, MockPainter}(eframe::WindowBackend.NATIVE, "viewport test",
		&options, &create_nested_app, &app, null, &started)!!;
	defer r.destroy();
	pump_n(r, 3);
	make_due(r, "outer_viewport");
	pump_n(r, 1);
	assert(r.viewports.len() == 2, "%d viewports", r.viewports.len());
	ViewportId outer = viewport_id::from_hash_of("outer_viewport");
	ViewportId inner = viewport_id::from_hash_of("inner_viewport");
	assert(r.find_viewport(inner).ids.parent == outer);
	g_counted_viewport = (ulong)outer;

	child_window(r, "outer_viewport").state.input.viewport.minimized = true;
	assert(r.is_viewport_or_descendant_visible(outer), "its immediate child is visible");
	int outer_runs = app.outer_runs;
	int inner_runs = app.inner_runs;
	int outer_paints = g_counted_paints;
	int paints = g_viewport_paints;
	make_due(r, "outer_viewport");
	pump_n(r, 1);
	assert(app.outer_runs == outer_runs + 1, "the hidden viewport's ui runs for its visible child");
	assert(app.inner_runs == inner_runs + 1);
	assert(g_counted_paints == outer_paints, "but the hidden viewport is not painted");
	assert(g_viewport_paints == paints + 1, "the visible child is");

	// Both hidden: nothing runs.
	child_window(r, "inner_viewport").state.input.viewport.minimized = true;
	assert(!r.is_viewport_or_descendant_visible(outer));
	make_due(r, "outer_viewport");
	pump_n(r, 1);
	assert(app.outer_runs == outer_runs + 1 && app.inner_runs == inner_runs + 1);
	assert(g_viewport_paints == paints + 1);
}

// ---------------------------------------------------------------------------
// The root window while hidden (Rust `run_ui_and_paint` / `update_logic_only`), UserEvent repaint requests,
// Frame/CreationContext.winit_window, NativeOptions.event_loop_builder and App.as_any_mut.

struct LogicApp (eframe::App)
{
	int logic_runs;
	int ui_runs;
	int raw_hook_runs;
	bool cancel_close;
	bool had_window;
	bool request_repaint_in_logic;
}

fn bool LogicApp.persist_egui_memory(&self) @dynamic => false;
fn void LogicApp.logic(&self, Context* ctx, eframe::Frame* frame) @dynamic
{
	self.logic_runs++;
	if (self.cancel_close && ctx.input().viewport().close_requested()) ctx.send_viewport_cmd(viewport_command::cancel_close());
	if (self.request_repaint_in_logic) ctx.request_repaint();
}
fn void LogicApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	self.ui_runs++;
	self.had_window = @ok(frame.winit_window());
}
fn void LogicApp.raw_input_hook(&self, Context* ctx, RawInput* raw) @dynamic => self.raw_hook_runs++;
fn any? LogicApp.as_any_mut(&self) @dynamic => self;

int g_event_loop_hook_runs;
bool g_cc_had_window;

fn eframe::App? create_logic_app(eframe::CreationContext* cc, void* user)
{
	g_cc_had_window = @ok(cc.winit_window());
	return (LogicApp*)user;
}

fn MockRunner* start_logic(LogicApp* app)
{
	g_event_loop_hook_runs = 0;
	eframe::NativeOptions options = native_options::default_();
	options.persist_window = false;
	options.event_loop_builder = fn (eframe::EventLoopBuilder* b, void* user) {
		// Rust: `Box<dyn FnOnce(&mut EventLoopBuilder<UserEvent>)>`, called once before the event loop is built.
		assert(b.dpi_aware && b.default_menu && b.activate_ignoring_other_apps && b.activation_policy == REGULAR);
		b.with_any_thread(true).with_dpi_aware(true);
		(*(int*)user)++;
	};
	options.event_loop_builder_user = &g_event_loop_hook_runs;
	bool started;
	eframe::WinitApp w = runner::create{MockWindowBackend, MockPainter}(eframe::WindowBackend.NATIVE, "logic test",
		&options, &create_logic_app, app, null, &started)!!;
	assert(started && g_event_loop_hook_runs == 1);
	return (MockRunner*)w;
}

fn void hidden_root_runs_logic_only() @test
{
	LogicApp app;
	MockRunner* r = start_logic(&app);
	defer r.destroy();
	pump_n(r, 2);
	assert(app.ui_runs == 2 && app.logic_runs == 2);
	int frames = r.painter.frames;

	// Minimized: App.logic (and the raw input hook) tick, no pass, no paint; the input waits for the next pass.
	r.win.state.input.viewport.minimized = true;
	r.win.state.input.events.push(event::text("x".copy(mem)));
	pump_n(r, 2);
	assert(app.ui_runs == 2 && app.logic_runs == 4 && app.raw_hook_runs == 4, "ui %d logic %d", app.ui_runs, app.logic_runs);
	assert(r.painter.frames == frames, "a hidden root window is not painted");
	assert(r.has_pending_raw_input && r.pending_raw_input.events.len() == 1);

	// A close request while hidden is seen by App.logic; it may cancel it.
	app.cancel_close = true;
	r.close_requested = true;
	pump_n(r, 1);
	assert(!r.close, "canceled from App.logic");

	// REQUEST_PAINT_WHILE_HIDDEN: one painted frame.
	r.ctx.send_viewport_cmd(viewport_command::request_paint_while_hidden());
	pump_n(r, 1);   // logic tick: takes the command
	assert(r.root_wants_paint);
	pump_n(r, 1);
	assert(app.ui_runs == 3 && r.painter.frames == frames + 1 && !r.root_wants_paint);
	assert(!r.has_pending_raw_input, "the pass consumed the pending input");

	// Visible again: passes and paints resume.
	r.win.state.input.viewport.minimized = false;
	pump_n(r, 1);
	assert(app.ui_runs == 4 && r.painter.frames == frames + 2);
}

fn void user_event_schedules_repaint() @test
{
	LogicApp app;
	MockRunner* r = start_logic(&app);
	defer r.destroy();
	pump_n(r, 1);
	r.repaint_at = double::inf;
	r.handle_user_events();   // drop what the pass sent
	// A repaint request between passes goes through the event queue (Rust: the event loop proxy), from any thread.
	Thread t;
	t.create(fn int(void* arg) {
		((Context*)arg).request_repaint_after_secs(0.5f);
		return 0;
	}, r.ctx)!!;
	(void)t.join();
	assert(r.user_events.events.len() == 1);
	eframe::UserEvent ev = r.user_events.events[0];
	assert(ev.kind == REQUEST_REPAINT && ev.viewport_id == viewport_id::ROOT);
	assert(ev.cumulative_pass_nr == r.ctx.cumulative_pass_nr());
	r.handle_user_events();
	assert(math::abs(r.repaint_at - (r.win.state.time() + 0.5)) < 1e-6, "repaint at %f", r.repaint_at);
	assert(r.user_events.events.len() == 0);

	// Outdated (two passes old): ignored.
	r.repaint_at = double::inf;
	r.user_events.send_event(user_event::request_repaint(viewport_id::ROOT, 0, r.ctx.cumulative_pass_nr() - 2));
	r.handle_user_events();
	assert(r.repaint_at == double::inf);

	// Hidden: throttled.
	r.win.state.input.viewport.minimized = true;
	r.user_events.send_event(user_event::request_repaint(viewport_id::ROOT, r.win.state.time(), r.ctx.cumulative_pass_nr()));
	r.handle_user_events();
	assert(r.repaint_at >= r.win.state.time() + runner::INVISIBLE_WINDOW_REPAINT_INTERVAL{MockWindowBackend, MockPainter} - 1e-9);
}

fn void winit_window_and_as_any_mut() @test
{
	LogicApp app;
	MockRunner* r = start_logic(&app);
	defer r.destroy();
	pump_n(r, 1);
	// The mock backend has no egui_winit window: as headless (Rust `None`).
	assert(!g_cc_had_window && !app.had_window);
	assert(@catch(r.frame.winit_window()) == eframe::NO_WINDOW_HANDLE);
	eframe::Frame kittest = eframe::frame::new_kittest();
	assert(@catch(kittest.winit_window()) == eframe::NO_WINDOW_HANDLE);
	// App.as_any_mut: the concrete app.
	any a = eframe::app_as_any(r.app_);
	assert(a.type == LogicApp::typeid && a.ptr == &app);
	ViewportApp plain;
	any b = eframe::app_as_any(&plain);
	assert(b.type == ViewportApp::typeid && b.ptr == &plain);
}
