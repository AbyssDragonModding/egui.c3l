module egui_misc_api_test;
import egui, emath, epaint, std::math @norecurse;

// Rust getters renamed `get_x` because the C3 struct has a field `x`, constructors Rust has on the type,
// `ScrollState`, `TypeId`, `TypedPluginHandle`, `callstack::capture` and the window fade defaults.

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

fn void Harness.frame(&self, UiFn run_ui, void* user, double dt = 1.0 / 60.0)
{
	self.time += dt;
	self.raw.time = self.time;
	self.ctx.run_ui(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

// ---------------------------------------------------------------------------
// Getters (rule: Rust `x()` clashing with a C3 field `x` is `get_x()`)

struct GetterProbe
{
	bool ran;
}

fn void getters_ui(Ui* ui, void* user)
{
	GetterProbe* p = user;
	p.ran = true;
	assert(ui.get_id() == ui.id);
	assert(ui.get_ctx() == ui.ctx);
	assert(ui.get_style() == &ui.style);
	assert(ui.get_painter() == &ui.painter);
	Painter* painter = ui.get_painter();
	assert(painter.get_ctx() == ui.ctx);
	assert(painter.get_layer_id().id == ui.layer_id().id);
	assert(painter.get_clip_rect().min == painter.clip_rect.min && painter.get_clip_rect().max == painter.clip_rect.max);
	assert(painter.get_opacity() == 1.0f);
	Layout l = layout::left_to_right(CENTER).with_main_wrap(true).with_cross_justify(true);
	assert(l.get_main_dir() == LEFT_TO_RIGHT);
	assert(l.get_main_wrap());
	assert(l.get_cross_align() == CENTER);
	assert(l.get_cross_justify());
	Response r = ui.label("x");
	assert(r.get_enabled());
	Style* st = ui.get_style();
	assert(st.visuals.get_window_fill() == st.visuals.window_fill);
	assert(st.visuals.get_window_stroke().width == st.visuals.window_stroke.width);
	assert(st.visuals.get_disabled_alpha() == 0.5f);
	TextStyle[] styles = st.get_text_styles();
	assert(styles.len == TextStyle::values.len);
	assert(styles[0] == TextStyle::values[0]);
	InputState* input = ui.ctx.input();
	assert(input.get_pixels_per_point() == 1.0f);
	assert(input.get_smooth_scroll_delta() == (Vec2){ 0, 0 });
	assert(input.pointer.get_delta() == (Vec2){ 0, 0 });
	assert(input.pointer.get_velocity() == (Vec2){ 0, 0 });
	assert(@catch(input.pointer.get_press_origin()));
	assert(ui.ctx.memory().get_areas() == &ui.ctx.memory().areas);
}

fn void field_getters() @test
{
	Harness h;
	h.init();
	defer h.free();
	GetterProbe p;
	h.frame(&getters_ui, &p);
	assert(p.ran);
	assert(h.raw.get_viewport() == &h.raw.viewport);
	assert(area::new(id::new("a")).get_id() == id::new("a"));
	PanelState ps = { .outer_rect = rect::from_min_size({ 0, 0 }, { 20, 30 }) };
	assert(ps.get_size() == (Vec2){ 20, 30 });
}

fn void image_source_getters() @test
{
	ImageSource src = { .uri = "file://a.png" };
	assert(src.get_uri()!! == "file://a.png");
	ImageSource none;
	assert(@catch(none.get_uri()));
	Image img = image::from_uri("bytes://b.png");
	Harness h;
	h.init();
	defer h.free();
	assert(img.get_source(&h.ctx).uri == "bytes://b.png");
	// No image loaders are installed in a bare context: loading fails with a fault, as Rust's `Err(LoadError)`.
	assert(@catch(src.load(&h.ctx, epaint::TEXTURE_LINEAR)));
}

fn void class_name_as_str() @test
{
	ClassName c = class_name::new("primary");
	assert(c.as_str() == "primary");
}

// ---------------------------------------------------------------------------
// Constructors Rust has on the type

fn int square(int key, void* user) => key * key;

fn void frame_cache_and_publisher_new() @test
{
	cache::FrameCache{int, int} c = frame_cache::new{int, int}(&square);
	defer c.free();
	assert(*c.get(7) == 49);
	assert(c.len() == 1);
	c.evict_cache();
	c.evict_cache();
	assert(c.len() == 0);

	cache::FramePublisher{int, String} p = frame_publisher::new{int, String}();
	defer p.free();
	p.set(1, "one");
	assert(*p.get(1)!! == "one");
}

fn void scroll_target_new() @test
{
	Align a = Align.MAX;
	ScrollTarget t = scroll_target::new({ 10, 20 }, &a, scroll_animation::duration(0.5f), 1);
	assert(!t.has[0] && t.has[1]);
	assert(t.range[1].min == 10 && t.range[1].max == 20);
	assert(t.has_align[1] && t.align[1] == Align.MAX);
	assert(t.has_animation[1]);
	ScrollTarget u = scroll_target::new({ 0, 5 }, null, scroll_animation::none(), 0);
	assert(u.has[0] && !u.has_align[0]);
}

fn void type_id_of() @test
{
	TypeId a = type_id::of(int);
	assert(a == int::typeid);
	assert(type_id::of(float) != a);
}

// ---------------------------------------------------------------------------
// ScrollState (Rust: scroll_area::State)

fn void scroll_ui(Ui* ui, void* user)
{
	Id* out = user;
	*out = scroll_area::vertical().id_salt("sa").max_height(50).show(ui, fn void(Ui* ui, void* user) {
		for (int i = 0; i < 20; i++) ui.label("row");
	}).id;
}

fn void scroll_state_load_store() @test
{
	Harness h;
	h.init();
	defer h.free();
	Id id;
	h.frame(&scroll_ui, &id);
	ScrollState st = scroll_state::load(&h.ctx, id)!!;
	assert(st.get_offset() == (Vec2){ 0, 0 });
	st.offset = { 0, 30 };
	st.store(&h.ctx, id);
	ScrollState again = scroll_state::load(&h.ctx, id)!!;
	assert(again.unclamped_offset().y == 30);
}

// ---------------------------------------------------------------------------
// Plugins

struct CounterPlugin (Plugin)
{
	int count;
}
fn String CounterPlugin.debug_name(&self) @dynamic => "Counter";
fn void CounterPlugin.on_begin_pass(&self, Ui* ui) @dynamic => self.count++;

fn void noop_ui(Ui* ui, void* user) {}

fn void typed_plugin_handle_lock() @test
{
	Harness h;
	h.init();
	defer h.free();
	CounterPlugin plugin;
	h.ctx.add_plugin(plugin);
	h.frame(&noop_ui, null);
	typed_plugin::TypedPluginHandle{CounterPlugin} handle = h.ctx.typed_plugin(CounterPlugin);
	typed_plugin::TypedPluginGuard{CounterPlugin} guard = handle.lock();
	assert(guard.get().count == 1);
	guard.get().count = 10;
	h.frame(&noop_ui, null);
	assert(handle.lock().get().count == 11);
}

// ---------------------------------------------------------------------------
// callstack::capture

fn String capture_here() @noinline => callstack::capture();

fn void callstack_capture() @test
{
	String s = capture_here();
	assert(s.len > 0);
	assert(!s.contains("callstack::capture"));
}

// ---------------------------------------------------------------------------
// Window fade (Rust default: fade in and out)

struct FadeProbe
{
	bool open;
	float opacity;
	bool shown;
}

fn void fade_ui(Ui* ui, void* user)
{
	FadeProbe* p = user;
	p.shown = false;
	if (catch window::new("fade").open(&p.open).show(ui.ctx, fn void(Ui* ui, void* user) {
		FadeProbe* p = user;
		p.opacity = ui.opacity();
		p.shown = true;
	}, p)) return;
}

fn void window_fades_in_and_out_by_default() @test
{
	Harness h;
	h.init();
	defer h.free();
	FadeProbe p = { .open = true };
	h.frame(&fade_ui, &p);
	assert(p.shown);
	assert(p.opacity < 1.0f, "a new window starts transparent and fades in");
	for (int i = 0; i < 30; i++) h.frame(&fade_ui, &p);
	assert(p.opacity == 1.0f);

	p.open = false;
	h.frame(&fade_ui, &p);
	assert(p.shown, "a closed window keeps showing while it fades out");
	assert(p.opacity < 1.0f);
	for (int i = 0; i < 30; i++) h.frame(&fade_ui, &p);
	assert(!p.shown);
}

fn void window_fade_can_be_turned_off() @test
{
	Window w = window::new("w").fade_in(false).fade_out(false);
	assert(!w.fade_in_ && !w.fade_out_);
	assert(window::new("x").fade_in_ && window::new("x").fade_out_);
}

// ---------------------------------------------------------------------------
// Response.show_tooltip_ui (Rust: a popup of kind Tooltip below the widget, shown without hovering)

struct ShowTipProbe
{
	Response r;
	bool shown;
}

fn void show_tip_ui(Ui* ui, void* user)
{
	ShowTipProbe* p = user;
	p.r = ui.button("Tutorial");
	p.shown = false;
	p.r.show_tooltip_ui(fn (Ui* ui, void* user) {
		ShowTipProbe* p = user;
		p.shown = true;
		ui.label("Click me");
	}, p);
}

fn void show_tooltip_ui_is_below_the_widget() @test
{
	Harness h;
	h.init();
	defer h.free();
	ShowTipProbe p;
	h.frame(&show_tip_ui, &p);
	h.frame(&show_tip_ui, &p);
	assert(p.shown, "always shown, without hovering");
	AreaState st = area_state::load(&h.ctx, popup::default_response_id(&p.r))!!;
	assert(st.rect().min.y >= p.r.rect.max.y, "below the widget");
	assert(math::abs(st.rect().min.x - p.r.rect.min.x) < 1.0f, "aligned with the widget's left");
}

// ---------------------------------------------------------------------------
// Strings returned with the caller's allocator are single allocations the caller can free

fn void save_window_ui(Ui* ui, void* user)
{
	if (catch window::new("saved").show(ui.ctx, fn void(Ui* ui, void* user) {
		ui.label("hello");
	})) return;
}

<* `Memory.save_to_string(mem)` gives a block `.free(mem)` takes, also when there is nothing to save. *>
fn void memory_save_to_string_can_be_freed() @test
{
	Harness h;
	h.init();
	defer h.free();
	String empty = h.ctx.memory().save_to_string(mem);
	assert(empty.len == 0);
	empty.free(mem);

	h.frame(&save_window_ui, null);
	h.frame(&save_window_ui, null);
	String text = h.ctx.memory().save_to_string(mem);
	assert(text.len > 0, "the window's area is saved");
	text.free(mem);
}

<* `callstack::capture(mem)` gives a block `.free(mem)` takes. *>
fn void callstack_capture_can_be_freed() @test
{
	String s = callstack::capture(mem);
	s.free(mem);
}
