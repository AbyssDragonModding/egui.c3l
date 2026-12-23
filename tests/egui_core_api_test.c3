module egui_core_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

fn void next_auto_id_distinct() @test
{
	egui::Ui ui;
	ui.next_auto_id_salt = 2;
	egui::Id a = ui.next_auto_id();
	ui.next_auto_id_salt = 3;
	assert(a != ui.next_auto_id(), "salts 2 and 3 must give different ids");
}

// ---------------------------------------------------------------------------
// Harness

struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
}

fn void Harness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.frame(&self, ContextFn run_ui = null, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui ? run_ui : fn (Context* ctx, void* user) {}, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.key(&self, Key k, Modifiers m = {})
{
	self.raw.events.push(event::key(k, true, false, m));
	self.raw.events.push(event::key(k, false, false, m));
}

// ---------------------------------------------------------------------------
// IdTypeMap (ported from egui/src/util/id_type_map.rs tests)

fn void id_type_map_two_id_two_type() @test
{
	Id a = id::unique("a");
	Id b = id::unique("b");
	IdTypeMap map;
	map.init();
	defer map.free();
	map.insert_persisted(a, 13.37);
	map.insert_temp(b, 42);
	assert(map.get_persisted(a, double)!! == 13.37);
	assert(map.get_persisted(b, int)!! == 42);
	assert(map.get_temp(a, double)!! == 13.37);
	assert(map.get_temp(b, int)!! == 42);
	assert(map.iter_temp_by_type(double).len == 1);
	assert(map.count(int) == 1);
	assert(map.count_serialized() == 1);
	assert(map.temp_keys().len == 1);
}

fn void id_type_map_one_id_two_types() @test
{
	Id id = id::unique("a");
	IdTypeMap map;
	map.init();
	defer map.free();
	map.insert_persisted(id, 13.37);
	map.insert_temp(id, 42);
	assert(map.get_temp(id, double)!! == 13.37);
	assert(map.get_temp(id, int)!! == 42);
	map.remove(id, int);
	assert(!@ok(map.get_temp(id, int)));
	assert(map.get_persisted(id, double)!! == 13.37);
	map.remove(id, double);
	assert(!@ok(map.get_temp(id, double)));
	assert(map.is_empty());
}

struct Foo { int x; }
struct Bar { float y; }

fn void id_type_map_mix() @test
{
	Id id = id::unique("a");
	IdTypeMap map;
	map.init();
	defer map.free();
	map.insert_persisted(id, (Foo){ 555 });
	map.insert_temp(id, (Bar){ 1.0f });
	assert(map.get_temp(id, Foo)!!.x == 555);
	assert(map.get_temp(id, Bar)!!.y == 1.0f);
	// get_*_mut_or keeps the existing value; remove_temp takes it out.
	assert(map.get_temp_mut_or(id, (Foo){ 1 }).x == 555);
	assert(map.get_temp_mut_or_insert_with(id::unique("b"), fn Foo() => { 7 }).x == 7);
	assert(map.remove_temp(id, Bar)!!.y == 1.0f);
	assert(!@ok(map.get_temp(id, Bar)));
	map.remove_by_type(Foo);
	assert(map.len() == 0);
}

// ---------------------------------------------------------------------------
// Animation (ported from egui/src/animation_manager.rs tests)

fn void zero_duration_value_animation_reaches_target_immediately() @test
{
	AnimationManager animations;
	animations.init();
	defer animations.free();
	InputState input;
	input.init();
	defer input.free();
	Id id = id::unique("value_animation");
	assert(animations.animate_value(&input, 0.0f, id, 0.0f) == 0.0f);
	assert(animations.animate_value(&input, 0.0f, id, 1.0f) == 1.0f);
	assert(animations.animate_value(&input, 0.0f, id, 2.0f) == 2.0f);
}

fn void animate_bool_and_value_over_frames() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	Id id = id::unique("anim");
	assert(ctx.animate_bool_with_time(id, false, 0.1f) == 0.0f, "first call returns the end value");
	assert(ctx.animate_value_with_time(id, 5.0f, 0.5f) == 5.0f, "first call returns the target");
	h.frame();
	float v = ctx.animate_bool_with_time(id, true, 0.1f);
	assert(v > 0.0f && v < 1.0f, "moving towards true");
	assert(ctx.has_requested_repaint(), "animations request repaints");
	ctx.clear_animations();
	assert(ctx.animate_bool_with_time(id, true, 0.1f) == 1.0f, "cleared animations restart at the end value");
}

// ---------------------------------------------------------------------------
// Memory (ported from egui/src/memory/mod.rs tests)

fn void lost_focus_fires_after_mid_frame_focus_transfer() @test
{
	Id a = id::unique("A");
	Id b = id::unique("B");
	Memory m;
	m.init();
	defer m.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	// Frame N-1
	m.begin_pass(&raw);
	m.request_focus(a);
	m.focus_id_last_frame = m.focus_id;
	// Frame N: A is focused at the start; B is clicked mid-frame
	m.begin_pass(&raw);
	assert(m.had_focus_last_frame(a));
	assert(!m.lost_focus(a));
	m.request_focus(b);
	m.focus_id_last_frame = m.focus_id;
	// Frame N+1: A's deferred lost_focus fires
	m.begin_pass(&raw);
	assert(m.focus_id_two_frames_ago == a);
	assert(m.lost_focus(a), "A lost_focus must fire");
	assert(!m.lost_focus(b));
	m.focus_id_last_frame = m.focus_id;
	// Frame N+2
	m.begin_pass(&raw);
	assert(!m.lost_focus(a), "A's lost_focus must stop firing once the two-frame window passes");
}

fn void order_total_ordering() @test
{
	LayerId[7] layers = {
		layer_id::new(TOOLTIP, id::unique("a")), layer_id::new(BACKGROUND, id::unique("b")),
		layer_id::new(BACKGROUND, id::unique("c")), layer_id::new(TOOLTIP, id::unique("d")),
		layer_id::new(BACKGROUND, id::unique("e")), layer_id::new(BACKGROUND, id::unique("f")),
		layer_id::new(TOOLTIP, id::unique("g")),
	};
	Areas areas;
	areas.init();
	defer areas.free();
	foreach (l : layers[3..]) areas.set_state(l, { .interactable = true, .last_frame_nr = 0 });
	areas.end_pass(0);
	foreach (a : layers)
	{
		assert(areas.compare_order(a, a) == 0);
		foreach (b : layers)
		{
			assert(areas.compare_order(a, b) == -areas.compare_order(b, a), "antisymmetric");
			if (a.order.ordinal < b.order.ordinal) assert(areas.compare_order(a, b) < 0, "follows LayerId.order");
		}
	}
}

fn void set_state_makes_layer_hit_testable() @test
{
	Harness h;
	h.init();
	defer h.free();
	LayerId layer = layer_id::new(FOREGROUND, id::unique("layer"));
	Rect r = rect::from_min_size({ 10, 20 }, { 100, 50 });
	h.frame(fn (Context* ctx, void* user) {
		Rect* r = user;
		ctx.memory().areas_mut().set_state(layer_id::new(FOREGROUND, id::unique("layer")),
			{ .pivot_pos = r.min, .size = r.size(), .has_size = true, .interactable = true, .last_frame_nr = ctx.frame_nr });
	}, &r);
	LayerId? inside = h.ctx.layer_id_at(r.center());
	assert(inside!!.eq(layer), "found over its rect");
	assert(!h.ctx.layer_id_at({ 300, 300 })!!.eq(layer), "not found outside of its rect");
	assert(h.ctx.memory().area_rect(layer.id)!!.min == r.min);
}

fn void sublayers_are_painted_above_their_parent() @test
{
	Areas areas;
	areas.init();
	defer areas.free();
	LayerId a = layer_id::new(MIDDLE, id::unique("a"));
	LayerId b = layer_id::new(MIDDLE, id::unique("b"));
	LayerId child = layer_id::new(MIDDLE, id::unique("child"));
	areas.set_state(a, { .interactable = true });
	areas.set_state(child, { .interactable = true });
	areas.set_state(b, { .interactable = true });
	areas.set_sublayer(a, child);
	assert(areas.parent_layer(child)!!.eq(a));
	assert(areas.child_layers(a).len == 1);
	assert(areas.top_layer_id(MIDDLE)!!.eq(b), "sublayers are not top layers");
	areas.end_pass(0);
	assert(areas.order_index(child)!! == areas.order_index(a)!! + 1, "child right above its parent");
}

fn void modal_layer_blocks_layers_below() @test
{
	Memory m;
	m.init();
	defer m.free();
	LayerId window = layer_id::new(MIDDLE, id::unique("window"));
	LayerId modal = layer_id::new(FOREGROUND, id::unique("modal"));
	m.areas.set_state(window, { .interactable = true });
	m.areas.set_state(modal, { .interactable = true });
	m.set_modal_layer(modal);
	assert(!@ok(m.top_modal_layer()), "takes effect next pass");
	m.end_pass({});
	assert(m.top_modal_layer()!!.eq(modal));
	assert(!m.allows_interaction(window));
	assert(m.allows_interaction(modal));
}

struct FocusTest
{
	Id a;
	Id b;
}

fn void tab_moves_focus_between_widgets() @test
{
	Harness h;
	h.init();
	defer h.free();
	FocusTest t;
	ContextFn ui = fn (Context* ctx, void* user) {
		FocusTest* t = user;
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			FocusTest* t = user;
			t.a = ui.button("A").id;
			t.b = ui.button("B").id;
		}, t);
	};
	h.frame(ui, &t);
	h.key(TAB);
	h.frame(ui, &t);
	assert(h.ctx.memory().focused()!! == t.a, "Tab focuses the first widget");
	assert(h.ctx.memory().focused_via()!! == NEXT);
	h.key(TAB);
	h.frame(ui, &t);
	assert(h.ctx.memory().focused()!! == t.b, "Tab moves to the next widget");
	h.key(ESCAPE);
	h.frame(ui, &t);
	assert(!@ok(h.ctx.memory().focused()), "Escape removes the focus");
	assert(!h.ctx.egui_wants_keyboard_input());
}

// ---------------------------------------------------------------------------
// Context: options, themes, zoom

fn void theme_and_styles() @test
{
	Harness h;
	h.init();
	defer h.free();
	Context* ctx = &h.ctx;
	assert(ctx.options().theme_preference == SYSTEM);
	assert(ctx.theme() == DARK, "no system theme: the fallback (dark)");
	assert(!@ok(ctx.system_theme()));
	ctx.set_theme(Theme.LIGHT);
	assert(ctx.theme() == LIGHT);
	assert(!ctx.style.visuals.dark_mode, "the active style is the light one");
	assert(ctx.style_of(DARK).visuals.dark_mode, "the dark style is kept");
	ctx.global_style_mut(fn (Style* s, void* user) { s.spacing.item_spacing = { 10, 20 }; });
	assert(ctx.style_of(LIGHT).spacing.item_spacing == (Vec2){ 10, 20 });
	assert(ctx.style_of(DARK).spacing.item_spacing != (Vec2){ 10, 20 });
	ctx.all_styles_mut(fn (Style* s, void* user) { s.animation_time = 0.5f; });
	assert(ctx.style_of(DARK).animation_time == 0.5f && ctx.style.animation_time == 0.5f);
	Visuals v = visuals::light();
	v.panel_fill = color32::RED;
	ctx.set_visuals_of(DARK, v);
	assert(ctx.style.visuals.panel_fill != color32::RED, "only the dark style changed");
	ctx.set_theme(ThemePreference.SYSTEM);
	h.raw.system_theme = SystemTheme.DARK;
	h.frame();
	assert(ctx.system_theme()!! == DARK);
	assert(ctx.style.visuals.panel_fill == color32::RED, "following the system: dark");
	assert(ThemePreference.LIGHT.name() == "light");
	assert(theme::from_dark_mode(false) == LIGHT);
}

fn void zoom_factor_set_before_the_first_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_zoom_factor(0.5f);
	h.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 400, 300 });
	h.frame();
	assert(h.ctx.zoom_factor() == 0.5f);
	assert(h.ctx.content_rect().size() == (Vec2){ 800, 600 });
	assert(h.ctx.pixels_per_point() == 0.5f);
	assert(h.ctx.native_pixels_per_point()!! == 1.0f);
}

fn void zoom_with_keyboard() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	h.key(PLUS, { .ctrl = true, .command = true });
	h.frame();
	h.frame();
	assert(math::abs(h.ctx.zoom_factor() - 1.1f) < 1e-5f, "Ctrl+Plus zooms in");
	h.key(NUM0, { .ctrl = true, .command = true });
	h.frame();
	h.frame();
	assert(h.ctx.zoom_factor() == 1.0f, "Ctrl+0 resets");
	gui_zoom::zoom_out(&h.ctx);
	h.frame();
	assert(math::abs(h.ctx.zoom_factor() - 0.9f) < 1e-5f);
}

// ---------------------------------------------------------------------------
// Context: passes and repaint (ported from egui/src/context.rs tests)

struct PassCount
{
	int num_calls;
	int discard_until;
	bool always_discard;
	bool ok;
}

fn void single_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.options_mut(fn (Options* o, void* user) { o.max_passes = 1; });
	PassCount c = { .ok = true, .always_discard = true };
	FullOutput out = h.frame(fn (Context* ctx, void* user) {
		PassCount* c = user;
		c.num_calls++;
		ctx.request_discard("test");
		if (ctx.will_discard()) c.ok = false;
	}, &c);
	assert(c.num_calls == 1 && c.ok, "the request is denied");
	assert(out.platform_output.num_completed_passes == 1);
	assert(out.platform_output.requested_discard(), "the request is reported");
	assert(out.platform_output.request_discard_reasons[0].reason == "test");
}

fn void dual_and_multi_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.options_mut(fn (Options* o, void* user) { o.max_passes = 10; });
	PassCount c = { .ok = true, .discard_until = 2 };
	ContextFn f = fn (Context* ctx, void* user) {
		PassCount* c = user;
		if (ctx.output().num_completed_passes != (usz)c.num_calls) c.ok = false;
		if (ctx.current_pass_index() != (usz)c.num_calls) c.ok = false;
		if (c.num_calls <= c.discard_until)
		{
			ctx.request_discard("test");
			if (!ctx.will_discard()) c.ok = false;
		}
		c.num_calls++;
	};
	FullOutput out = h.frame(f, &c);
	assert(c.ok);
	assert(c.num_calls == 4);
	assert(out.platform_output.num_completed_passes == 4);
	assert(!out.platform_output.requested_discard(), "the request is cleared when fulfilled");
	assert(h.ctx.cumulative_frame_nr() == 1);
	assert(h.ctx.cumulative_pass_nr() == 4);
}

struct RepaintLog
{
	double[4] callback;
	usz n_callback;
	double[4] observer;
	usz n_observer;
}

fn void repaint_observer_sees_every_request() @test
{
	Harness h;
	h.init();
	defer h.free();
	RepaintLog log;
	h.ctx.set_request_repaint_callback(fn (RequestRepaintInfo info, void* user) {
		RepaintLog* l = user;
		l.callback[l.n_callback++] = info.delay;
	}, &log);
	h.ctx.set_repaint_observer(fn (RequestRepaintInfo info, void* user) {
		RepaintLog* l = user;
		l.observer[l.n_observer++] = info.delay;
	}, &log);
	h.ctx.request_repaint_after(1.0);
	h.ctx.request_repaint_after(2.0);
	assert(log.n_callback == 1 && log.callback[0] == 1.0, "the callback is only called when the repaint comes sooner");
	assert(log.n_observer == 2 && log.observer[0] == 1.0 && log.observer[1] == 2.0, "the observer sees every request");
}

fn void root_ui_with_run_ui() @test
{
	Harness h;
	h.init();
	defer h.free();
	Rect[2] rects;
	h.time += 1.0 / 60.0;
	h.raw.time = h.time;
	h.ctx.run_ui(&h.raw, fn (Ui* ui, void* user) {
		Rect[2]* rects = user;
		(*rects)[0] = ui.available_rect_before_wrap();
		ui.label("hello");
		ui.ctx.root_ui(fn (Ui* ui, void* user) {
			Rect[2]* rects = user;
			(*rects)[1] = ui.available_rect_before_wrap();
		}, rects);
	}, &rects);
	assert(rects[0].min.y < rects[1].min.y, "root_ui continues in the same Ui");
	assert(h.ctx.globally_used_rect().is_positive());
}

// ---------------------------------------------------------------------------
// Drag state, drag-and-drop and plugins

fn void drag_state() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Id id = id::unique("thing");
	assert(!@ok(h.ctx.dragged_id()));
	h.ctx.set_dragged_id(id);
	assert(h.ctx.is_being_dragged(id));
	assert(h.ctx.dragging_something_else(id::unique("other")));
	assert(h.ctx.drag_started_id()!! == id);
	h.ctx.stop_dragging();
	assert(!h.ctx.is_being_dragged(id));
}

struct Payload { int value; }

fn void drag_and_drop_payload() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	assert(!drag_and_drop::has_any_payload(ctx));
	drag_and_drop::set_payload(ctx, (Payload){ 42 });
	assert(drag_and_drop::has_payload_of_type(ctx, Payload));
	assert(!drag_and_drop::has_payload_of_type(ctx, int));
	assert(drag_and_drop::payload(ctx, Payload)!!.value == 42);
	assert(!@ok(drag_and_drop::payload(ctx, int)));
	FullOutput out = h.frame();
	assert(out.platform_output.cursor_icon == GRABBING, "dragging shows the grabbing cursor");
	assert(drag_and_drop::take_payload(ctx, Payload)!!.value == 42);
	assert(!drag_and_drop::has_any_payload(ctx));
	drag_and_drop::set_payload(ctx, (Payload){ 1 });
	h.key(ESCAPE);
	h.frame();
	assert(!drag_and_drop::has_any_payload(ctx), "Escape aborts the drag");
}

struct CountingPlugin (Plugin)
{
	int setups;
	int begins;
	int ends;
	int inputs;
	int outputs;
}
fn String CountingPlugin.debug_name(&self) @dynamic => "CountingPlugin";
fn void CountingPlugin.setup(&self, Context* ctx) @dynamic => self.setups++;
fn void CountingPlugin.on_begin_pass(&self, Ui* ui) @dynamic => self.begins++;
fn void CountingPlugin.on_end_pass(&self, Ui* ui) @dynamic => self.ends++;
fn void CountingPlugin.input_hook(&self, Context* ctx, RawInput* input) @dynamic => self.inputs++;
fn void CountingPlugin.output_hook(&self, Context* ctx, FullOutput* output) @dynamic => self.outputs++;

fn void plugins_get_pass_hooks() @test
{
	Harness h;
	h.init();
	defer h.free();
	CountingPlugin p;
	h.ctx.add_plugin(p);
	h.ctx.add_plugin(p); // the same type is only added once
	h.frame();
	h.frame();
	CountingPlugin* cp = h.ctx.plugin(CountingPlugin);
	assert(cp.setups == 1 && cp.begins == 2 && cp.ends == 2 && cp.inputs == 2 && cp.outputs == 2);
	int calls;
	h.ctx.on_begin_pass("test", fn (Ui* ui, void* user) { (*(int*)user)++; }, &calls);
	h.frame();
	assert(calls == 1);
	assert(h.ctx.with_plugin(CountingPlugin, fn void(CountingPlugin* p, void* user) { p.begins = 0; }));
	assert(cp.begins == 0);
}

// ---------------------------------------------------------------------------
// Misc

fn void ids_and_misc() @test
{
	Id a = id::new("a");
	assert(a.with_salt(id_salt::new("x")) != a.with_salt(id_salt::new("y")));
	assert(a.short_debug_format().len == 4);
	assert(sense::click().senses_click() && !sense::hover().senses_drag() && sense::drag().is_focusable());
	assert(operating_system::from_user_agent("Mozilla/5.0 (Macintosh; Intel Mac OS X)") == MAC);
	assert(operating_system::from_user_agent("Android Linux") == ANDROID);
	assert(OperatingSystem.IOS.is_mac());
	assert(order::TOP == DEBUG);
}

fn void output_commands_and_shortcuts() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_os(WINDOWS);
	FullOutput out = h.frame(fn (Context* ctx, void* user) {
		ctx.copy_text("hello");
		ctx.open_url("https://example.com");
	});
	assert(out.platform_output.commands.len() == 2);
	assert(out.platform_output.copied_text == "hello");
	assert(h.ctx.format_shortcut(gui_zoom::ZOOM_IN) == "Ctrl+Plus");
	assert(h.ctx.format_modifiers({ .ctrl = true, .shift = true }) == "Ctrl+Shift");
}

fn void embedded_viewport_runs_in_this_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	ViewportClass class = ROOT;
	h.frame(fn (Context* ctx, void* user) {
		ViewportBuilder b = { .has_title = true, .title = "Child" };
		ctx.show_viewport_immediate((ViewportId)7, b, fn (Ui* ui, ViewportClass class, void* user) {
			*(ViewportClass*)user = class;
			ui.label("inside");
		}, user);
	}, &class);
	assert(class == EMBEDDED_WINDOW, "the ui callback runs immediately, embedded in a window");
}

// ---------------------------------------------------------------------------
// Caches, classes, layers, widget rects, themes, loaders

fn String upper_len(ulong key, void* user)
{
	(*(int*)user)++;
	return key == 1 ? "one" : "many";
}

alias TestCache = FrameCache{ulong, String};

fn void frame_cache_evicts_unused_values() @test
{
	int computed;
	TestCache cache;
	cache.init(&upper_len, &computed);
	defer cache.free();
	assert(*cache.get(1) == "one");
	assert(*cache.get(1) == "one" && computed == 1, "the second get is cached");
	cache.evict_cache(); // generation 0 -> 1: value used in gen 0 kept
	assert(cache.len() == 1);
	cache.evict_cache(); // not used in gen 1: evicted
	assert(cache.len() == 0);
	FramePublisher{Id, int} publisher;
	defer publisher.free();
	publisher.set(id::new("x"), 5);
	assert(*publisher.get(id::new("x"))!! == 5);
	publisher.evict_cache();
	publisher.evict_cache();
	assert(!@ok(publisher.get(id::new("x"))));
	FixedCache{ulong, int} fixed;
	fixed.set(7, 70);
	assert(*fixed.get(7)!! == 70 && !@ok(fixed.get(8)));
}

fn void cache_storage_keeps_one_cache_per_type() @test
{
	Harness h;
	h.init();
	defer h.free();
	CacheStorage* caches = &h.ctx.memory().caches;
	TestCache* c = caches.cache(TestCache);
	int computed;
	c.init(&upper_len, &computed);
	assert(caches.cache(TestCache) == c);
	(void)c.get(2);
	assert(caches.num_values() == 1);
	h.frame();
	h.frame();
	assert(caches.num_values() == 0, "unused values are evicted by the passes");
}

fn void classes_keep_order_without_duplicates() @test
{
	Classes c;
	c.add_class("a");
	c.add_class("b");
	c.add_class("a");
	assert(c.as_slice().len == 2 && c.as_slice()[1] == "a", "a re-added class moves to the end");
	Classes d = c.with_class(class::ROOT);
	assert(d.has_class("egui::root") && !c.has_class("egui::root"));
	assert(string::tformat("%s", d) == "b a egui::root");
}

fn void paint_list_and_graphic_layers() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame(fn (Context* ctx, void* user) {
		LayerId layer = layer_id::new(FOREGROUND, id::new("paint"));
		PaintList* list = ctx.graphics_.entry(layer);
		Rect r = rect::from_min_size({ 0, 0 }, { 10, 10 });
		ShapeIdx bg = list.add(r, shape::NOOP);
		list.add(r, shape::NOOP);
		list.set(bg, r, shape::clear(r));
		assert(list.next_idx() == (ShapeIdx)2);
		assert(list.all_entries()[0].shape.kind == CLEAR);
		list.reset_shape(bg);
		assert(list.all_entries()[0].shape.kind == NOOP);
		list.transform(ts_transform::from_translation({ 5, 0 }));
		assert(list.all_entries()[1].clip_rect.min.x == 5);
		assert(ctx.graphics_.get(layer)!! == list);
		assert(ctx.graphics_.painted_layer_ids().len >= 1);
	});
}

struct ReadTest
{
	Id id;
	bool hovered_known;
}

fn void read_response_and_widget_rects() @test
{
	Harness h;
	h.init();
	defer h.free();
	ReadTest t;
	ContextFn ui = fn (Context* ctx, void* user) {
		ReadTest* t = user;
		if (try r = ctx.read_response(id::new("btn_ui").with("b")))
		{
			t.hovered_known = true;
		}
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			ReadTest* t = user;
			Response r = ui.interact(rect::from_min_size({ 10, 10 }, { 50, 20 }), id::new("btn_ui").with("b"), sense::click());
			t.id = r.id;
		}, t);
	};
	h.frame(ui, &t);
	assert(!t.hovered_known, "unknown before the widget was shown");
	h.frame(ui, &t);
	assert(t.hovered_known, "known from the previous pass");
	assert(h.ctx.widgets_prev.contains(t.id));
	assert(h.ctx.widgets_prev.order(t.id)!!.order == BACKGROUND);
	Rect[] rects = h.ctx.interactive_rects_last_pass();
	bool found;
	foreach (r : rects) if (r.min == (Pos2){ 10, 10 }) found = true;
	assert(found, "the clickable rect is reported");
}

fn void widget_rects_merge_duplicates() @test
{
	WidgetRects w;
	w.init(mem);
	defer w.free();
	LayerId l = layer_id::background();
	Rect r = rect::from_min_size({ 0, 0 }, { 1, 1 });
	w.insert(l, { .id = id::new("a"), .rect = r, .sense = sense::hover() });
	w.insert(l, { .id = id::new("b"), .rect = r, .sense = sense::hover() });
	w.insert(l, { .id = id::new("a"), .rect = r, .sense = sense::click() }, { .move_to_top = true });
	assert(w.len() == 2);
	assert(w.get(id::new("a"))!!.sense.click, "senses are combined");
	usz idx;
	(void)w.order(id::new("a"), &idx);
	assert(idx == 1, "moved to the top");
}

struct RedButtons (StyleProvider)
{
	int calls;
}
fn bool RedButtons.style(&self, typeid style_type, StyleArgs* args, void* out) @dynamic
{
	if (style_type != ButtonStyle::typeid) return false;
	self.calls++;
	ButtonStyle* s = out;
	*s = default_style::button_style(args);
	s.atom_layout.text_style.color = color32::RED;
	return true;
}

fn void widget_themes_are_pluggable() @test
{
	Harness h;
	h.init();
	defer h.free();
	Style style = h.ctx.style;
	StyleArgs args = { .state = INACTIVE, .style = &style, .ctx = &h.ctx };
	ButtonStyle normal = h.ctx.get_widget_style(ButtonStyle, &args);
	assert(normal.atom_layout.text_style.color != color32::RED);
	RedButtons red;
	h.ctx.add_widget_theme(ButtonStyle, red);
	assert(h.ctx.get_widget_style(ButtonStyle, &args).atom_layout.text_style.color == color32::RED, "a provider of another type replaces the default");
	DefaultStyle d;
	h.ctx.add_widget_theme(ButtonStyle, d);
	assert(h.ctx.get_widget_style(ButtonStyle, &args).atom_layout.text_style.color != color32::RED);
	d.register(&h.ctx); // same type: kept
	h.ctx.replace_widget_theme(ButtonStyle, red);
	assert(h.ctx.get_widget_style(ButtonStyle, &args).atom_layout.text_style.color == color32::RED, "replace installs it");
	SeparatorStyle sep = h.ctx.get_widget_style(SeparatorStyle, &args);
	assert(sep.spacing == 6.0f, "other styles keep the default provider");
}

fn void included_bytes_are_loaded() @test
{
	Harness h;
	h.init();
	defer h.free();
	char[] data = "abc";
	h.ctx.include_bytes("bytes://test.bin", data);
	assert(h.ctx.try_load_bytes({ .uri = "bytes://test.bin" })!! == "abc");
	assert(h.ctx.is_loader_installed(egui::DEFAULT_BYTES_LOADER_ID));
	assert(!h.ctx.is_loader_installed("nope"));
	assert(!h.ctx.has_pending_images());
	assert(h.ctx.loaders().include.byte_size() == 3);
	h.ctx.forget_all_images();
	assert(!@ok(h.ctx.try_load_bytes({ .uri = "bytes://test.bin" })));
}

fn void highlight_state_and_misc() @test
{
	assert(highlight_state::new(true, true) == ACTIVE);
	assert(highlight_state::new(true, false) == HOVERED);
	assert(highlight_state::default_() == IDLE);
}

fn void image_size_hint() @test
{
	egui::ImageSize s = egui::image_size::default_();
	egui::SizeHint h = s.hint({ 100, 50 }, 2);
	assert(h.kind == SIZE && h.width == 200 && h.height == 100 && h.maintain_aspect_ratio);
	s.fit = egui::image_fit::original(1.5f);
	assert(s.hint({ 100, 50 }, 2).kind == SCALE && s.hint({ 100, 50 }, 2).scale == 3);
	assert(egui::size_hint::width(10).scale_by(2).width == 20);
}

// ---------------------------------------------------------------------------
// Allocator regression tests (AGENTS.md "Memory Management & Allocators")

fn void undoer_history_survives_pool() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	TextEditUndoer u = undoer::default_{TextEditUndoState}(&tracker);
	@pool()
	{
		TextEditUndoState s = { .text = "first".tcopy() };
		u.feed_state(0.0, &s);
		s.text = "second".tcopy();
		u.feed_state(0.5, &s);
		u.feed_state(2.0, &s); // stable: a second undo point
	};
	// Reuse the temp memory the pool released.
	@pool()
	{
		char[] junk = mem::talloc_array(char, 4096);
		junk[..] = 0xAA;
	};
	assert(u.undo_count() == 2);
	TextEditUndoState current = { .text = "second" };
	TextEditUndoState* prev = u.undo(&current)!!;
	assert(prev.text == "first", "the stored states are owned copies: %s", prev.text);
	assert(tracker.allocation_count() > 0, "the history lives in the undoer's allocator");
	u.free();
	assert(tracker.allocation_count() == 0, "free releases everything");
}

fn void image_cache_eviction_frees_texture() @test
{
	Harness h;
	h.init();
	defer h.free();
	sz before = h.ctx.tex_manager().num_allocated();
	h.frame(fn (Context* ctx, void* user) {
		ColorImage img = color_image::filled(tmem, { 4, 4 }, color32::RED);
		ctx.load_texture_cached("cached", id::new("cached"), img, epaint::TEXTURE_LINEAR);
	});
	assert(h.ctx.tex_manager().num_allocated() == before + 1);
	// Still cached (and the same texture) while requested.
	h.frame(fn (Context* ctx, void* user) {
		ColorImage img = color_image::filled(tmem, { 4, 4 }, color32::RED);
		ctx.load_texture_cached("cached", id::new("cached"), img, epaint::TEXTURE_LINEAR);
	});
	assert(h.ctx.tex_manager().num_allocated() == before + 1);
	// Not requested for a full pass: evicted, and its texture freed.
	h.frame();
	h.frame();
	assert(h.ctx.tex_manager().num_allocated() == before, "evicted texture freed: %s", h.ctx.tex_manager().num_allocated());
}

int replaced_drops @local;
struct OwnedValue @local { int x; }
fn void OwnedValue.free(&self) => replaced_drops++;

fn void memory_insert_temp_overwrite_frees_old() @test
{
	IdTypeMap map;
	map.init();
	replaced_drops = 0;
	Id id = id::new("owned");
	map.insert_temp(id, (OwnedValue){ 1 });
	map.insert_temp(id, (OwnedValue){ 2 });
	assert(replaced_drops == 1, "the replaced value is released");
	map.insert_persisted(id, (OwnedValue){ 2 }); // bit-identical copy: not released
	assert(replaced_drops == 1 && map.get(id, OwnedValue).x == 2);
	map.free();
	assert(replaced_drops == 2);
}

fn void send_cmd_between_passes_is_delivered_next_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	@pool()
	{
		h.ctx.copy_text("between passes".tcopy());
	};
	FullOutput out = h.frame();
	bool found = false;
	foreach (c : out.platform_output.commands) if (c.kind == COPY_TEXT && c.text == "between passes") found = true;
	assert(found, "a command sent between passes is delivered by the next pass");
	FullOutput next = h.frame();
	assert(next.platform_output.commands.len() == 0, "and only once");
}

fn void context_on_tracking_allocator_frees_everything() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Context ctx;
	ctx.init(&tracker);
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 400, 300 });
	DString text;
	text.init(mem);
	defer text.free();
	for (int i = 0; i < 3; i++)
	{
		raw.time = i / 60.0;
		@pool()
		{
			ctx.run_ui(&raw, fn (Ui* ui, void* user) {
				ui.label("hello");
				ui.text_edit_singleline((DString*)user);
				ui.ctx.load_texture_cached("t", id::new("t"), color_image::filled(tmem, { 2, 2 }, color32::RED), epaint::TEXTURE_LINEAR);
			}, &text);
		};
		ctx.copy_text("pending"); // between passes: kept in the context's allocator
	}
	assert(tracker.allocation_count() > 0);
	ctx.free();
	assert(tracker.allocation_count() == 0, "everything the context kept is freed: %s left", tracker.allocation_count());
}

fn void raw_input_take_keeps_file_lists_in_its_allocator() @test
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Allocator a = &tracker;
	RawInput raw;
	raw.init(a);
	RawInput taken = raw.take(a);
	taken.free(a);
	assert(raw.dropped_files.allocator == a && raw.hovered_files.allocator == a,
		"the file lists keep the caller's allocator (not tmem)");
	raw.free(&tracker);
	assert(tracker.allocation_count() == 0);
}

int payload_drops @local;
struct OwnedPayload @local { int x; }
fn void OwnedPayload.free(&self) => payload_drops++;

fn void drag_payload_is_released_when_dropped() @test
{
	Harness h;
	h.init();
	defer h.free();
	payload_drops = 0;
	drag_and_drop::set_payload(&h.ctx, (OwnedPayload){ 1 });
	drag_and_drop::set_payload(&h.ctx, (OwnedPayload){ 2 });
	assert(payload_drops == 1, "the replaced payload is released");
	OwnedPayload taken = drag_and_drop::take_payload(&h.ctx, OwnedPayload)!!;
	assert(taken.x == 2 && payload_drops == 1, "a taken payload is moved out, not released");
	drag_and_drop::set_payload(&h.ctx, (OwnedPayload){ 3 });
	drag_and_drop::clear_payload(&h.ctx);
	assert(payload_drops == 2);
}
