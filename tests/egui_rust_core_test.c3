<*
 The inline `#[test]` functions of the core egui crate (context.rs, id.rs, id_salt.rs, util/id_type_map.rs,
 memory/mod.rs, animation_manager.rs, callstack.rs, hit_test.rs, class/has_classes.rs, data/**, load.rs,
 response.rs, style/interaction.rs), ported one to one under their Rust names.
*>
module egui_rust_core_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse, std::collections::list;

// ---------------------------------------------------------------------------
// Helpers

<* A context with no fonts (cheap), plus the input of its next pass. *>
struct RustCtx
{
	Context ctx;
	RawInput raw;
}

fn void RustCtx.init(&self, bool no_fonts = true)
{
	*self = {};
	self.ctx.init();
	if (no_fonts) self.ctx.set_fonts(font_definitions::empty());
	self.raw.init(mem);
}

fn void RustCtx.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

<* Rust: `ctx.run_ui(Default::default(), ..)`. *>
fn FullOutput RustCtx.run_ui(&self, UiFn run_ui, void* user = null) => self.ctx.run_ui(&self.raw, run_ui, user);

// ---------------------------------------------------------------------------
// context.rs

fn WidgetRect test_widget(Id id, Id parent_id, LayerId layer_id, Rect rect, Sense sense)
	=> { .id = id, .parent_id = parent_id, .layer_id = layer_id, .rect = rect, .interact_rect = rect, .sense = sense, .enabled = true };

fn void rect_id_change_ignores_widget_moving_into_vacated_rect() @test
{
	LayerId layer_id = layer_id::background();
	Id parent_id = id::unique("parent");
	Rect vacated_rect = rect::from_min_max({ 0, 0 }, { 10, 10 });
	Rect previous_rect = vacated_rect.translate({ 0, -10 });
	Id old_id = id::unique("removed");
	Id moved_id = id::unique("moved");

	WidgetRects previous;
	previous.init(mem);
	defer previous.free();
	previous.insert(layer_id, test_widget(old_id, parent_id, layer_id, vacated_rect, sense::hover()), {});
	previous.insert(layer_id, test_widget(moved_id, parent_id, layer_id, previous_rect, sense::hover()), {});

	WidgetRects current;
	current.init(mem);
	defer current.free();
	current.insert(layer_id, test_widget(moved_id, parent_id, layer_id, vacated_rect, sense::hover()), {});

	ClippedShapeList shapes;
	shapes.init(tmem);
	egui::warn_if_rect_changes_id(&shapes, &previous, &current, {});
	assert(shapes.is_empty());
}

<*
 Regression test: consuming one extra automatic id shifts every following widget in the
 same parent by one id, while all rects stay the same. That must warn.
*>
fn void rect_id_change_warns_for_auto_id_shift() @test
{
	LayerId layer_id = layer_id::background();
	Id parent_id = id::unique("parent");

	WidgetRects previous;
	previous.init(mem);
	defer previous.free();
	WidgetRects current;
	current.init(mem);
	defer current.free();
	for (int i = 0; i < 5; i++)
	{
		Rect rect = rect::from_min_size({ 0, 10.0f * i }, { 100, 10 });
		previous.insert(layer_id, test_widget(parent_id.with(i), parent_id, layer_id, rect, sense::click()), {});
		// One hidden auto id was consumed before these widgets this pass:
		current.insert(layer_id, test_widget(parent_id.with(i + 1), parent_id, layer_id, rect, sense::click()), {});
	}

	ClippedShapeList shapes;
	shapes.init(tmem);
	egui::warn_if_rect_changes_id(&shapes, &previous, &current, {});
	assert(!shapes.is_empty(), "An automatic id shift should warn");
}

fn void rect_id_change_warns_for_new_widget_replacing_existing_widget() @test
{
	LayerId layer_id = layer_id::background();
	Id parent_id = id::unique("parent");
	Rect rect = rect::from_min_max({ 0, 0 }, { 10, 10 });

	WidgetRects previous;
	previous.init(mem);
	defer previous.free();
	previous.insert(layer_id, test_widget(id::unique("old"), parent_id, layer_id, rect, sense::hover()), {});

	WidgetRects current;
	current.init(mem);
	defer current.free();
	current.insert(layer_id, test_widget(id::unique("new"), parent_id, layer_id, rect, sense::hover()), {});

	ClippedShapeList shapes;
	shapes.init(tmem);
	egui::warn_if_rect_changes_id(&shapes, &previous, &current, {});
	assert(shapes.len() == 1);

	shapes.clear();
	egui::warn_if_rect_changes_id(&shapes, &previous, &current, { rect });
	assert(shapes.is_empty());
}

<*
 Changing the font providers mid-pass must not drop the `Fonts` that the rest of the pass is still
 laying out text with.
*>
fn void test_font_providers_changed_mid_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
		ui.label("before");
		ui.ctx.set_font_providers({});
		ui.label("after");
	});
	// The shapes laid out before the change must still be usable:
	(void)c.ctx.tessellate(output.shapes.array_view(), output.pixels_per_point);
	output.drop_without_applying_deltas();
}

fn void test_fonts_before_first_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	FontDefinitions empty = font_definitions::empty();
	defer empty.free();
	assert(c.ctx.fonts().definitions().eq(&empty));

	// The fonts exist now, but nothing is laid out with them, so this applies right away.
	c.ctx.set_fonts(font_definitions::default_());
	FontDefinitions defaults = font_definitions::default_();
	defer defaults.free();
	assert(c.ctx.fonts().definitions().eq(&defaults));

	FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
		ui.label("text");
	});
	output.drop_without_applying_deltas();
}

fn void test_root_ui_with_begin_and_end_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	Context* ctx = &c.ctx;
	ctx.begin_pass(&c.raw);

	Rect full_rect;
	ctx.root_ui(fn (Ui* ui, void* user) { *(Rect*)user = ui.available_rect_before_wrap(); }, &full_rect);
	ctx.root_ui(fn (Ui* ui, void* user) {
		panel::left("left").exact_size(100.0f).show_inside(ui, fn (Ui* ui, void* user) {});
	});
	Rect remaining_rect;
	ctx.root_ui(fn (Ui* ui, void* user) { *(Rect*)user = ui.available_rect_before_wrap(); }, &remaining_rect);
	assert(full_rect.left() < remaining_rect.left(), "The panel should consume space in the shared root Ui");
	assert(remaining_rect.right() == full_rect.right());

	FullOutput output = ctx.end_pass();
	output.drop_without_applying_deltas();

	// Rust: `ctx.pass_state(|state| state.root_ui_available_rect).or_else(|| ctx.prev_pass_state(..))`.
	assert(ctx.pass_state_.has_root_ui_available_rect);
	assert(ctx.pass_state_.root_ui_available_rect.min == remaining_rect.min && ctx.pass_state_.root_ui_available_rect.max == remaining_rect.max);
}

fn void test_root_ui_with_run_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	int num_calls = 0;
	FullOutput output = c.ctx.run_pass(&c.raw, fn (Context* ctx, void* user) {
		ctx.root_ui(fn (Ui* ui, void* user) {
			panel::top("top").exact_size(20.0f).show_inside(ui, fn (Ui* ui, void* user) {});
		});
		(*(int*)user)++;
	}, &num_calls);
	assert(num_calls == 1);
	output.drop_without_applying_deltas();
}

struct RepaintDelays
{
	List{double} callback_delays;
	List{double} observer_delays;
}

fn void test_repaint_observer_sees_every_request() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	RepaintDelays d;
	d.callback_delays.init(tmem);
	d.observer_delays.init(tmem);
	c.ctx.set_request_repaint_callback(fn (RequestRepaintInfo info, void* user) {
		((RepaintDelays*)user).callback_delays.push(info.delay);
	}, &d);
	c.ctx.set_repaint_observer(fn (RequestRepaintInfo info, void* user) {
		((RepaintDelays*)user).observer_delays.push(info.delay);
	}, &d);

	c.ctx.request_repaint_after(1.0);
	c.ctx.request_repaint_after(2.0);

	assert(d.callback_delays.len() == 1 && d.callback_delays[0] == 1.0, "The callback is only called when the repaint comes sooner");
	assert(d.observer_delays.len() == 2 && d.observer_delays[0] == 1.0 && d.observer_delays[1] == 2.0, "The observer sees every request");
}

<* What the closures of the pass tests capture. *>
struct PassTest
{
	usz num_calls;
}

fn void test_single_pass() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	c.ctx.options_mut(fn (Options* o, void* user) { o.max_passes = 1; });

	// A single call, no request to discard:
	{
		PassTest t;
		FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
			PassTest* t = user;
			t.num_calls++;
			assert(ui.ctx.output().num_completed_passes == 0);
			assert(!ui.ctx.output().requested_discard());
			assert(!ui.ctx.will_discard());
		}, &t);
		assert(t.num_calls == 1);
		assert(output.platform_output.num_completed_passes == 1);
		assert(!output.platform_output.requested_discard());
		output.drop_without_applying_deltas();
	}

	// A single call, with a denied request to discard:
	{
		PassTest t;
		FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
			PassTest* t = user;
			t.num_calls++;
			ui.ctx.request_discard("test");
			assert(!ui.ctx.will_discard(), "The request should have been denied");
		}, &t);
		assert(t.num_calls == 1);
		assert(output.platform_output.num_completed_passes == 1);
		assert(output.platform_output.requested_discard(), "The request should be reported");
		assert(output.platform_output.request_discard_reasons[0].reason == "test");
		output.drop_without_applying_deltas();
	}
}

fn void test_dual_pass() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	c.ctx.options_mut(fn (Options* o, void* user) { o.max_passes = 2; });

	// Normal single pass:
	{
		PassTest t;
		FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
			PassTest* t = user;
			assert(ui.ctx.output().num_completed_passes == 0);
			assert(!ui.ctx.output().requested_discard());
			assert(!ui.ctx.will_discard());
			t.num_calls++;
		}, &t);
		assert(t.num_calls == 1);
		assert(output.platform_output.num_completed_passes == 1);
		assert(!output.platform_output.requested_discard());
		output.drop_without_applying_deltas();
	}

	// Request discard once:
	{
		PassTest t;
		FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
			PassTest* t = user;
			assert(ui.ctx.output().num_completed_passes == t.num_calls);
			assert(!ui.ctx.will_discard());
			if (t.num_calls == 0)
			{
				ui.ctx.request_discard("test");
				assert(ui.ctx.will_discard());
			}
			t.num_calls++;
		}, &t);
		assert(t.num_calls == 2);
		assert(output.platform_output.num_completed_passes == 2);
		assert(!output.platform_output.requested_discard(), "The request should have been cleared when fulfilled");
		output.drop_without_applying_deltas();
	}

	// Request discard twice:
	{
		PassTest t;
		FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
			PassTest* t = user;
			assert(ui.ctx.output().num_completed_passes == t.num_calls);
			assert(!ui.ctx.will_discard());
			ui.ctx.request_discard("test");
			if (t.num_calls == 0)
			{
				assert(ui.ctx.will_discard(), "First request granted");
			}
			else
			{
				assert(!ui.ctx.will_discard(), "Second request should be denied");
			}
			t.num_calls++;
		}, &t);
		assert(t.num_calls == 2);
		assert(output.platform_output.num_completed_passes == 2);
		assert(output.platform_output.requested_discard(), "The unfulfilled request should be reported");
		output.drop_without_applying_deltas();
	}
}

fn void test_multi_pass() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	c.ctx.options_mut(fn (Options* o, void* user) { o.max_passes = 10; });

	// Request discard three times:
	PassTest t;
	FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
		PassTest* t = user;
		assert(ui.ctx.output().num_completed_passes == t.num_calls);
		assert(!ui.ctx.will_discard());
		if (t.num_calls <= 2)
		{
			ui.ctx.request_discard("test");
			assert(ui.ctx.will_discard());
		}
		t.num_calls++;
	}, &t);
	assert(t.num_calls == 4);
	assert(output.platform_output.num_completed_passes == 4);
	assert(!output.platform_output.requested_discard(), "The request should have been cleared when fulfilled");
	output.drop_without_applying_deltas();
}

fn Rect content_rect_after_pass(RustCtx* c, Vec2 screen_size)
{
	c.raw.screen_rect = rect::from_min_size({ 0, 0 }, screen_size);
	Rect content_rect;
	FullOutput output = c.run_ui(fn (Ui* ui, void* user) { *(Rect*)user = ui.ctx.content_rect(); }, &content_rect);
	output.drop_without_applying_deltas();
	return content_rect;
}

fn void test_zoom_factor_set_before_the_first_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	c.ctx.set_zoom_factor(0.5f);

	// The backend measured the window at the old zoom factor of 1.
	Rect content_rect = content_rect_after_pass(&c, { 400, 300 });

	assert(content_rect.size() == (Vec2){ 800, 600 });
}

fn void test_zoom_factor_changed_after_the_first_pass() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	content_rect_after_pass(&c, { 400, 300 });
	c.ctx.set_zoom_factor(0.5f);

	// A later zoom change scales the previous pass's rect.
	// Rust ignores the stale size the backend sends with it (`{ 123, 45 }`, measured in points at the old zoom).
	// In this port the backend sends the window size unzoomed (egui divides it by the zoom factor), so it is never
	// stale; the previous pass's rect is scaled when the backend sends no size, which is what is checked here.
	Rect content_rect = content_rect_after_pass(&c, { 0, 0 });

	assert(content_rect.size() == (Vec2){ 800, 600 }, "got %s", content_rect.size());
}

// ---------------------------------------------------------------------------
// id.rs

fn void filled_map(id_source::SourceMap* map, usz len)
{
	map.init(mem);
	for (ulong i = 1; i <= len; i++) map.@touch_or_insert_with(i, string::tformat("%d", i));
}

fn void small_map_is_not_purged() @test
{
	id_source::SourceMap map;
	filled_map(&map, id_source::PURGE_THRESHOLD);
	defer map.free();
	map.purge(ulong::max);
	assert(map.get(1)!! == "1");
}

fn void large_map_is_purged() @test
{
	ulong generation_before = id_source::generation;
	id_source::SourceMap map;
	filled_map(&map, id_source::PURGE_THRESHOLD + 1);
	defer map.free();
	ulong generation_after = id_source::generation;
	map.purge(generation_before + 1);
	assert(map.len() == id_source::PURGE_THRESHOLD + 1, "Seen last generation");
	map.purge(generation_after + 2);
	assert(map.len() == 0);
}

fn void id_size() @test
{
	assert(Id::size == 8);
	// Rust also checks `size_of::<Option<Id>>() == 8`; C3 optionals are not stored values.
}

// The debug source map memoizes the first spelling it sees for an `Id`, so every test here uses
// sources no other test uses.

fn void root_string() @test
{
	Id id = id::unique("foo");
	assert(string::tformat("%s", id) == `Id::unique("foo")`);
}

fn void root_integer() @test
{
	Id id = id::unique(42);
	assert(string::tformat("%s", id) == "Id::unique(42)");
}

fn void root_id_salt() @test
{
	Id id = id::unique(id_salt::new("foo"));
	assert(string::tformat("%s", id) == `Id::unique(IdSalt::new("foo"))`);
}

fn void with_salt_matches_with() @test
{
	Id parent = id::unique("salted_parent");
	assert(parent.with_salt(id_salt::new("salted_child")) == parent.with("salted_child"));
}

fn void with_one_child() @test
{
	Id id = id::unique("parent").with("child");
	assert(string::tformat("%s", id) == `Id::unique("parent").with("child")`);
}

fn void with_chain() @test
{
	Id id = id::unique("a").with("b").with("c").with(7);
	assert(string::tformat("%s", id) == `Id::unique("a").with("b").with("c").with(7)`);
}

fn void nested_id_as_source() @test
{
	Id inner = id::unique("foo");
	Id outer = id::unique(inner);
	assert(string::tformat("%s", outer) == `Id::unique(Id::unique("foo"))`);
}

<* Salting an `Id` with itself used to double the stored source at every step. *>
fn void salting_with_self_is_truncated() @test
{
	Id id = id::unique("self_salted");
	for (int i = 0; i < 64; i++) id = id.with(id);
	String formatted = string::tformat("%s", id);
	assert(formatted.starts_with("…"), "%s", formatted);
	assert(formatted.len < 2000, "%d bytes", formatted.len);
}

fn void null_prints_as_null() @test
{
	assert(string::tformat("%s", id::NULL) == "Id::NULL");
}

fn void null_as_parent() @test
{
	Id id = id::NULL.with("foo");
	assert(string::tformat("%s", id) == `Id::NULL.with("foo")`);
}

// ---------------------------------------------------------------------------
// id_salt.rs

fn void debug_format_string_source() @test
{
	IdSalt salt = id_salt::new("foo");
	assert(string::tformat("%s", salt) == `IdSalt::new("foo")`);
}

fn void debug_format_integer_source() @test
{
	IdSalt salt = id_salt::new(42);
	assert(string::tformat("%s", salt) == "IdSalt::new(42)");
}

fn void debug_format_nested_salt() @test
{
	IdSalt inner = id_salt::new("foo");
	IdSalt outer = id_salt::new(inner);
	assert(string::tformat("%s", outer) == `IdSalt::new(IdSalt::new("foo"))`);
}

fn void debug_format_triple_nested_salt() @test
{
	IdSalt a = id_salt::new("foo");
	IdSalt b = id_salt::new(a);
	IdSalt c = id_salt::new(b);
	assert(string::tformat("%s", c) == `IdSalt::new(IdSalt::new(IdSalt::new("foo")))`);
}

// ---------------------------------------------------------------------------
// util/id_type_map.rs

<* Equality of the expected values: `eq` methods for structs, `==` otherwise. *>
macro bool @values_eq(a, b)
{
	$if $defined(a.eq(b)):
		return a.eq(b);
	$else
		return a == b;
	$endif
}

<* Every pointer of `iterator` points to one of `expected`, and every expected element is found. *>
macro assert_iterator_contents(expected, iterator)
{
	List{$Typeof(expected[0])} left;
	left.init(tmem);
	foreach (e : expected) left.push(e);
	foreach (element : iterator)
	{
		bool found = false;
		foreach (i, e : left)
		{
			if (@values_eq(e, *element))
			{
				left.remove_at(i);
				found = true;
				break;
			}
		}
		assert(found, "Iterator should yield only expected elements");
	}
	assert(left.is_empty(), "Iterator should yield all expected elements");
}

macro test_by_type_iterators(IdTypeMap* map, expected)
{
	assert_iterator_contents(expected, map.iter_temp_by_type($Typeof(expected[0])));
	assert_iterator_contents(expected, map.iter_mut_temp_by_type($Typeof(expected[0])));
}

fn void test_two_id_two_type() @test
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

	test_by_type_iterators(&map, (double[]){ 13.37 });
	test_by_type_iterators(&map, (int[]){ 42 });
}

fn void test_two_id_x_two_types() @test
{
	Id a = id::unique("a");
	Id b = id::unique("b");
	IdTypeMap map;
	map.init();
	defer map.free();

	// `a` associated with an f64 and an i32
	map.insert_persisted(a, 3.14);
	map.insert_temp(a, 42);

	// `b` associated with an f64 and a String
	map.insert_persisted(b, 13.37);
	map.insert_temp(b, (String)"Hello World");

	// we can retrieve all four values:
	assert(map.get_temp(a, double)!! == 3.14);
	assert(map.get_temp(a, int)!! == 42);
	assert(map.get_temp(b, double)!! == 13.37);
	assert(map.get_temp(b, String)!! == "Hello World");

	// we can retrieve them like so also:
	assert(map.get_persisted(a, double)!! == 3.14);
	assert(map.get_persisted(a, int)!! == 42);
	assert(map.get_persisted(b, double)!! == 13.37);
	assert(map.get_temp(b, String)!! == "Hello World");

	test_by_type_iterators(&map, (double[]){ 3.14, 13.37 });
	test_by_type_iterators(&map, (int[]){ 42 });
	test_by_type_iterators(&map, (String[]){ "Hello World" });
}

fn void test_one_id_two_types() @test
{
	Id id = id::unique("a");

	IdTypeMap map;
	map.init();
	defer map.free();
	map.insert_persisted(id, 13.37);
	map.insert_temp(id, 42);

	assert(map.get_temp(id, double)!! == 13.37);
	assert(map.get_persisted(id, double)!! == 13.37);
	assert(map.get_temp(id, int)!! == 42);

	test_by_type_iterators(&map, (double[]){ 13.37 });
	test_by_type_iterators(&map, (int[]){ 42 });

	// ------------
	// Test removal:

	// We can remove:
	map.remove(id, int);
	assert(!@ok(map.get_temp(id, int)));

	// Other type is still there, even though it is the same if:
	assert(map.get_temp(id, double)!! == 13.37);
	assert(map.get_persisted(id, double)!! == 13.37);
	test_by_type_iterators(&map, (double[]){ 13.37 });

	// But we can still remove the last:
	map.remove(id, double);
	assert(!@ok(map.get_temp(id, double)));
	assert(!@ok(map.get_persisted(id, double)));
}

struct Foo { int v; }
fn bool Foo.eq(self, Foo o) => self.v == o.v;
struct Bar { float v; }
fn bool Bar.eq(self, Bar o) => self.v == o.v;

fn void test_mix() @test
{
	Id id = id::unique("a");

	IdTypeMap map;
	map.init();
	defer map.free();
	map.insert_persisted(id, (Foo){ 555 });
	map.insert_temp(id, (Bar){ 1.0f });

	assert(map.get_temp(id, Foo)!!.eq({ 555 }));
	assert(map.get_persisted(id, Foo)!!.eq({ 555 }));
	assert(map.get_temp(id, Bar)!!.eq({ 1.0f }));

	test_by_type_iterators(&map, (Foo[]){ { 555 } });
	test_by_type_iterators(&map, (Bar[]){ { 1.0f } });

	// ------------
	// Test removal:

	// We can remove:
	map.remove(id, Bar);
	assert(!@ok(map.get_temp(id, Bar)));

	// Other type is still there, even though it is the same if:
	assert(map.get_temp(id, Foo)!!.eq({ 555 }));
	assert(map.get_persisted(id, Foo)!!.eq({ 555 }));
	test_by_type_iterators(&map, (Foo[]){ { 555 } });

	// But we can still remove the last:
	map.remove(id, Foo);
	assert(!@ok(map.get_temp(id, Foo)));
	assert(!@ok(map.get_persisted(id, Foo)));
}

// ---------------------------------------------------------------------------
// memory/mod.rs

<* Regression test for https://github.com/emilk/egui/issues/2142. Rust's `Focus` is part of this port's `Memory`. *>
fn void lost_focus_fires_after_mid_frame_focus_transfer() @test
{
	Id a = id::unique("A");
	Id b = id::unique("B");
	Memory focus;
	focus.init();
	defer focus.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);

	// Rust's `lost_focus_check`: was focused (last frame or two frames ago) and is not focused now.
	// This port's `Memory.lost_focus` is the same check.

	// Frame N-1
	focus.begin_pass(&raw);
	focus.focus_id = a;

	// Frame N: `A` is focused at start; user clicks `B` mid-frame
	focus.begin_pass(&raw);
	assert(focus.focus_id_last_frame == a);
	assert(!focus.lost_focus(a));
	focus.focus_id = b;

	// Frame N+1: `A` deferred lost_focus signal must fire
	focus.begin_pass(&raw);
	assert(focus.focus_id_two_frames_ago == a);
	assert(focus.focus_id_last_frame == b);
	assert(focus.lost_focus(a), "`A` lost_focus must fire");
	assert(!focus.lost_focus(b));

	// Frame N+2
	focus.begin_pass(&raw);
	assert(!focus.lost_focus(a), "A's lost_focus must stop firing once the two-frame window passes");
}

fn int sign(int x) => x < 0 ? -1 : x > 0 ? 1 : 0;

fn void order_map_total_ordering() @test
{
	LayerId[7] layers = {
		layer_id::new(TOOLTIP, id::unique("a")),
		layer_id::new(BACKGROUND, id::unique("b")),
		layer_id::new(BACKGROUND, id::unique("c")),
		layer_id::new(TOOLTIP, id::unique("d")),
		layer_id::new(BACKGROUND, id::unique("e")),
		layer_id::new(BACKGROUND, id::unique("f")),
		layer_id::new(TOOLTIP, id::unique("g")),
	};
	Areas areas;
	areas.init();
	defer areas.free();

	// skip some of the layers
	foreach (layer : layers[3..]) areas.set_state(layer, { .interactable = true });
	areas.end_pass(0); // sort layers

	// Sort layers (a stable insertion sort with `compare_order`)
	for (usz i = 1; i < layers.len; i++)
	{
		for (usz j = i; j > 0 && areas.compare_order(layers[j - 1], layers[j]) > 0; j--)
		{
			@swap(layers[j - 1], layers[j]);
		}
	}

	// Assert that `areas.compare_order()` forms a total ordering
	int[7] equivalence_classes;
	int class = 0;
	for (usz i = 0; i + 1 < layers.len; i++)
	{
		LayerId a = layers[i];
		LayerId b = layers[i + 1];
		assert(a.order.ordinal <= b.order.ordinal, "does not follow LayerId.order");
		if (areas.compare_order(a, b) != 0) class++;
		equivalence_classes[i + 1] = class;
	}
	foreach (i, l1 : layers)
	{
		foreach (j, l2 : layers)
		{
			int c1 = equivalence_classes[i];
			int c2 = equivalence_classes[j];
			assert(sign(c1 - c2) == sign(areas.compare_order(l1, l2)), "not a total ordering");
		}
	}
}

struct LayerHitTest
{
	bool register;
	LayerId layer_id;
	Rect rect;
	Pos2 outside;
	LayerId inside_found;
	LayerId outside_found;
}

fn void set_state_makes_layer_hit_testable() @test
{
	RustCtx c;
	c.init();
	defer c.free();
	LayerHitTest t = {
		.layer_id = layer_id::new(FOREGROUND, id::unique("layer")),
		.rect = rect::from_min_size({ 10, 20 }, { 100, 50 }),
		.outside = { 200, 200 },
	};
	UiFn run_pass = fn (Ui* ui, void* user) {
		LayerHitTest* t = user;
		if (t.register)
		{
			ui.ctx.memory().areas_mut().set_state(t.layer_id, {
				.pivot_pos = t.rect.min, .size = t.rect.size(), .has_size = true, .interactable = true,
			});
		}
		t.inside_found = ui.ctx.layer_id_at(t.rect.center()) ?? layer_id::background();
		t.outside_found = ui.ctx.layer_id_at(t.outside) ?? layer_id::background();
	};

	t.register = true;
	c.run_ui(run_pass, &t).drop_without_applying_deltas();
	assert(t.inside_found.eq(t.layer_id), "found over its rect");
	assert(!t.outside_found.eq(t.layer_id), "not found outside of its rect");

	t.register = false;
	c.run_ui(run_pass, &t).drop_without_applying_deltas();
	assert(t.inside_found.eq(t.layer_id), "still found the pass after");

	c.run_ui(run_pass, &t).drop_without_applying_deltas();
	assert(!t.inside_found.eq(t.layer_id), "gone once no longer registered");
}

// ---------------------------------------------------------------------------
// animation_manager.rs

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

// ---------------------------------------------------------------------------
// callstack.rs

fn void test_clean_symbol_name() @test
{
	assert(callstack::clean_symbol_name("my_crate::my_function::h3bedd97b1e03baa5") == "my_crate::my_function");
}

fn void test_shorten_path() @test
{
	String[2][4] cases = {
		{
			"/Users/emilk/.cargo/registry/src/github.com-1ecc6299db9ec823/tokio-1.24.1/src/runtime/runtime.rs",
			"tokio-1.24.1/src/runtime/runtime.rs",
		},
		{ "crates/rerun/src/main.rs", "rerun/src/main.rs" },
		{
			"/rustc/d5a82bbd26e1ad8b7401f6a718a9c57c96905483/library/core/src/ops/function.rs",
			"core/src/ops/function.rs",
		},
		{ "/weird/path/file.rs", "/weird/path/file.rs" },
	};
	foreach (c : cases)
	{
		String shortened = callstack::shorten_source_file_path(c[0]);
		assert(shortened == c[1], "%s -> %s", c[0], shortened);
	}
}

// ---------------------------------------------------------------------------
// hit_test.rs

fn WidgetRect wr(Id id, Sense sense, Rect rect)
	=> { .id = id, .parent_id = id::NULL, .layer_id = layer_id::background(), .rect = rect, .interact_rect = rect, .sense = sense, .enabled = true };

fn void buttons_on_window() @test
{
	WidgetRect[] widgets = {
		wr(id::unique("bg-area"), sense::drag(), rect::from_min_size({ 0, 0 }, { 100, 100 })),
		wr(id::unique("click"), sense::click(), rect::from_min_size({ 10, 10 }, { 10, 10 })),
		wr(id::unique("click-and-drag"), sense::click_and_drag(), rect::from_min_size({ 100, 10 }, { 10, 10 })),
	};

	// Perfect hit:
	WidgetHits hits = hit_test::hit_test_on_close(widgets, { 15, 15 });
	assert(hits.click_widget()!!.id == id::unique("click"));
	assert(hits.drag_widget()!!.id == id::unique("bg-area"));

	// Close hit:
	hits = hit_test::hit_test_on_close(widgets, { 5, 5 });
	assert(hits.click_widget()!!.id == id::unique("click"));
	assert(hits.drag_widget()!!.id == id::unique("bg-area"));

	// Perfect hit:
	hits = hit_test::hit_test_on_close(widgets, { 105, 15 });
	assert(hits.click_widget()!!.id == id::unique("click-and-drag"));
	assert(hits.drag_widget()!!.id == id::unique("click-and-drag"));

	// Close hit - should still ignore the drag-background so as not to confuse the user:
	hits = hit_test::hit_test_on_close(widgets, { 105, 5 });
	assert(hits.click_widget()!!.id == id::unique("click-and-drag"));
	assert(hits.drag_widget()!!.id == id::unique("click-and-drag"));
}

fn void thin_resize_handle_next_to_label() @test
{
	WidgetRect[] widgets = {
		wr(id::unique("bg-area"), sense::drag(), rect::from_min_size({ 0, 0 }, { 100, 100 })),
		wr(id::unique("bg-left-label"), sense::click_and_drag(), rect::from_min_size({ 0, 0 }, { 40, 100 })),
		wr(id::unique("thin-drag-handle"), sense::drag(), rect::from_min_size({ 30, 0 }, { 70, 100 })),
		wr(id::unique("fg-right-label"), sense::click_and_drag(), rect::from_min_size({ 60, 0 }, { 50, 100 })),
	};

	foreach (i, w : widgets) io::printfn("Widget %d: %s", i, w.id);

	// In the middle of the bg-left-label:
	WidgetHits hits = hit_test::hit_test_on_close(widgets, { 25, 50 });
	assert(hits.click_widget()!!.id == id::unique("bg-left-label"));
	assert(hits.drag_widget()!!.id == id::unique("bg-left-label"));

	// On both the left click-and-drag and thin handle, but the thin handle is on top and should win:
	hits = hit_test::hit_test_on_close(widgets, { 35, 50 });
	assert(!@ok(hits.click_widget()));
	assert(hits.drag_widget()!!.id == id::unique("thin-drag-handle"));

	// Only on the thin-drag-handle:
	hits = hit_test::hit_test_on_close(widgets, { 50, 50 });
	assert(!@ok(hits.click_widget()));
	assert(hits.drag_widget()!!.id == id::unique("thin-drag-handle"));

	// On both the thin handle and right label. The label is on top and should win
	hits = hit_test::hit_test_on_close(widgets, { 65, 50 });
	assert(hits.click_widget()!!.id == id::unique("fg-right-label"));
	assert(hits.drag_widget()!!.id == id::unique("fg-right-label"));
}

// ---------------------------------------------------------------------------
// class/has_classes.rs

fn void setting_a_class_moves_it_to_end() @test
{
	Classes classes;
	classes.add_class("first");
	classes.add_class("updated");
	classes.add_class("second");

	classes.set_class("updated", true);

	assert(classes.as_slice() == (String[]){ "first", "second", "updated" });
}

fn void adding_a_class_twice_moves_it_to_end() @test
{
	Classes classes;
	classes.add_class("first");
	classes.add_class("updated");
	classes.add_class("second");

	classes.add_class("updated");

	assert(classes.as_slice() == (String[]){ "first", "second", "updated" });
}

// ---------------------------------------------------------------------------
// data/input/raw_input.rs

fn void append_preserves_latest_specified_safe_area_insets() @test
{
	SafeAreaInsets original = { margin_f32::same(1.0f) };
	SafeAreaInsets replacement = { margin_f32::same(2.0f) };
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	input.has_safe_area_insets = true;
	input.safe_area_insets = original;

	RawInput newer;
	newer.init(mem);
	defer newer.free(mem);
	input.append(&newer);
	assert(input.has_safe_area_insets && input.safe_area_insets == original);

	newer.has_safe_area_insets = true;
	newer.safe_area_insets = replacement;
	input.append(&newer);
	assert(input.has_safe_area_insets && input.safe_area_insets == replacement);

	newer.safe_area_insets = {};
	input.append(&newer);
	assert(input.has_safe_area_insets && input.safe_area_insets == (SafeAreaInsets){});
}

// ---------------------------------------------------------------------------
// data/input/keyboard_shortcut.rs

fn void format_kb_shortcut() @test
{
	KeyboardShortcut cmd_shift_f = keyboard_shortcut::new(modifiers::COMMAND | modifiers::SHIFT, Key.F);
	assert(cmd_shift_f.format(&modifier_names::NAMES, false) == "Ctrl+Shift+F");
	assert(cmd_shift_f.format(&modifier_names::NAMES, true) == "Shift+Cmd+F");
	assert(cmd_shift_f.format(&modifier_names::SYMBOLS, false) == "⌃⇧F");
	assert(cmd_shift_f.format(&modifier_names::SYMBOLS, true) == "⇧⌘F");
}

// ---------------------------------------------------------------------------
// data/key.rs

fn void test_key_from_name() @test
{
	assert(key::ALL.len == Key.CLEAR.ordinal + 1, "Some keys are missing in Key::ALL");

	foreach (k : key::ALL)
	{
		String name = k.name();
		assert(key::from_name(name)!! == k, "Failed to roundtrip %s from name %s", k, name);

		String symbol = k.symbol_or_name();
		assert(key::from_name(symbol)!! == k, "Failed to roundtrip %s from symbol %s", k, symbol);
	}
}

// ---------------------------------------------------------------------------
// load.rs

fn void test_has_extension() @test
{
	assert(load::has_extension("cat.svg", "svg"));
	assert(load::has_extension("cat.SVG", "svg"));
	assert(load::has_extension("http://example.com/cat.gif#frame=2", "gif"));
	assert(!load::has_extension("cat.svg.png", "svg"));
	assert(!load::has_extension("svg", "svg"));
	assert(!load::has_extension("cat.jpeg", "jpg"));
	assert(!load::has_extension("cat.svg?v=1", "svg"));
}

// ---------------------------------------------------------------------------
// response.rs

<*
 Keep Response small, because we create them often, and we want to keep it lean and fast.
 Rust asserts exactly 88 bytes; this port's Response is 112 bytes (one bool per flag instead of a bit set, and the
 interact pointer position), so this checks it stays within 128.
*>
fn void test_response_size() @test
{
	assert(Response::size <= response_size_limit, "Response is %d bytes", Response::size);
}
usz response_size_limit = 128; // a variable, so a larger Response fails this test instead of the build

// ---------------------------------------------------------------------------
// style/interaction.rs

fn void strength() @test
{
	DelayedHighlight highlight = { .delay = 0.2f, .easing = Easing.LINEAR };
	assert(highlight.strength(0.1f, 0.0f) == 0.0f);
	assert(highlight.strength(0.1f, 0.2f) == 0.0f);
	assert(math::abs(highlight.strength(0.1f, 0.25f) - 0.5f) < 1e-5f);
	assert(highlight.strength(0.1f, 0.3f) == 1.0f);
	assert(highlight.strength(0.1f, 10.0f) == 1.0f);

	assert(highlight.strength(0.0f, 0.2f) == 1.0f);
}

// =====================================================================================================================
// Behaviour fixes: places where the port used to differ from Rust, checked against Rust's behaviour.
// =====================================================================================================================

// ---------------------------------------------------------------------------
// widget_style/mod.rs: `StyleArgs::has_class` also checks the parents through the `UiStack`.

fn void style_args_has_class_checks_parents() @test
{
	UiStack root;
	root.classes.add_class("from_root");
	UiStack child = { .parent = &root };
	child.classes.add_class("from_child");
	String[1] own = { "own" };
	StyleArgs args = { .classes = &own, .state = INACTIVE, .stack = &child };
	assert(args.has_class("own"));
	assert(args.has_class("from_child"));
	assert(args.has_class("from_root"), "a class of a parent Ui counts (Rust: `UiStack::has_class`)");
	assert(!args.has_class("other"));
	StyleArgs no_stack = { .classes = &own, .state = INACTIVE };
	assert(no_stack.has_class("own") && !no_stack.has_class("from_root"));
}

struct ParentClassButtons @local
{
	Rect plain;
	Rect small;
}

<* A button inside a Ui with `Button::CLASS_SMALL` gets the small style, as if it had the class itself. *>
fn void button_style_follows_parent_ui_classes() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	ParentClassButtons b;
	FullOutput output = c.run_ui(fn (Ui* ui, void* user) {
		ParentClassButtons* b = user;
		b.plain = ui.button("Plain").rect;
		ui.scope_builder(ui_builder::new().with_class(button::CLASS_SMALL), fn (Ui* ui, void* user) {
			((ParentClassButtons*)user).small = ui.button("Small").rect;
		}, b);
	}, &b);
	output.drop_without_applying_deltas();
	assert(b.plain.height() >= c.ctx.style.spacing.interact_size.y, "%s", b.plain);
	assert(b.small.height() < b.plain.height(), "small: %s, plain: %s", b.small, b.plain);
}

// ---------------------------------------------------------------------------
// containers/window.rs: the size given to a `Window` is its *outer* size (frame margins, stroke and title bar
// included). Rust: `egui_kittest/tests/regression_tests.rs`.

struct WindowSizeRun @local
{
	Rect rect;
	bool shown;
}

fn Rect run_window_size_frames(RustCtx* c, UiFn show, int passes = 3)
{
	c.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	WindowSizeRun r;
	for (int i = 0; i < passes; i++)
	{
		FullOutput output = c.run_ui(show, &r);
		output.drop_without_applying_deltas();
	}
	assert(r.shown, "The window was not shown");
	return r.rect;
}

<* Ensure that the size passed to window is actually treated as outer size (including margins and borders). *>
fn void window_fixed_size_is_outer_size() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	Rect rect = run_window_size_frames(&c, fn (Ui* ui, void* user) {
		WindowSizeRun* r = user;
		Frame frame = frame::window(&ui.style).outer_margin(margin::same(10));
		InnerResponse? response = window::new("size_test").frame(frame).fixed_pos({ 50, 50 }).fixed_size({ 300, 200 })
			.show(ui.ctx, fn (Ui* ui, void* user) { ui.label("Body"); });
		if (try response)
		{
			r.rect = response.response.rect;
			r.shown = true;
		}
	});
	assert(rect.eq(rect::from_min_size({ 50, 50 }, { 300, 200 })), "%s", rect);
}

<* Title bar buttons larger than the heading font must not grow the window past its `default_size` (#8833). *>
fn void window_with_large_title_bar_icons_keeps_default_size() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	c.ctx.all_styles_mut(fn (Style* style, void* user) { style.spacing.icon_width = 64.0f; });
	Rect rect = run_window_size_frames(&c, fn (Ui* ui, void* user) {
		WindowSizeRun* r = user;
		bool open = true;
		InnerResponse? response = window::new("Menu").default_size({ 340, 140 }).open(&open)
			.show(ui.ctx, fn (Ui* ui, void* user) { ui.label("Body"); });
		if (try response)
		{
			r.rect = response.response.rect;
			r.shown = true;
		}
	});
	assert(rect.width() == 340.0f, "%s", rect);
	assert(rect.height() == 140.0f, "the default height is the outer height too: %s", rect);
}

<* `min_size` and `max_size` are outer sizes too. *>
fn void window_min_and_max_size_are_outer_sizes() @test
{
	RustCtx c;
	c.init(false);
	defer c.free();
	Rect small = run_window_size_frames(&c, fn (Ui* ui, void* user) {
		WindowSizeRun* r = user;
		InnerResponse? response = window::new("min").fixed_pos({ 10, 10 }).min_size({ 250, 150 })
			.show(ui.ctx, fn (Ui* ui, void* user) { ui.label("x"); });
		if (try response)
		{
			r.rect = response.response.rect;
			r.shown = true;
		}
	});
	assert(small.size() == (Vec2){ 250, 150 }, "%s", small);
	Rect big = run_window_size_frames(&c, fn (Ui* ui, void* user) {
		WindowSizeRun* r = user;
		InnerResponse? response = window::new("max").fixed_pos({ 10, 300 }).default_size({ 500, 100 }).max_size({ 200, 100 })
			.show(ui.ctx, fn (Ui* ui, void* user) { ui.label("x"); });
		if (try response)
		{
			r.rect = response.response.rect;
			r.shown = true;
		}
	});
	assert(big.width() == 200.0f, "%s", big);
}

// ---------------------------------------------------------------------------
// context.rs: `Context::try_load_*` try the most recently added loaders first (`.iter().rev()`).

struct OrderBytesLoader (BytesLoader) @local
{
	String id_;
	String bytes;
}
fn String OrderBytesLoader.id(&self) @dynamic => self.id_;
fn char[]? OrderBytesLoader.load(&self, Allocator allocator, String uri) @dynamic
{
	if (!uri.starts_with("order://")) return egui::IMAGE_NOT_SUPPORTED~;
	return (char[])self.bytes.copy(allocator);
}

struct OrderImageLoader (ImageLoader) @local
{
	String id_;
	sz width;
}
fn String OrderImageLoader.id(&self) @dynamic => self.id_;
fn ColorImage? OrderImageLoader.load(&self, Allocator allocator, String uri, char[] bytes) @dynamic
{
	if (!uri.starts_with("order://")) return egui::IMAGE_NOT_SUPPORTED~;
	return color_image::filled(allocator, { self.width, 1 });
}

fn void newest_loader_is_tried_first() @test
{
	@pool()
	{
		RustCtx c;
		c.init();
		defer c.free();
		OrderBytesLoader old_bytes = { "old bytes", "old" };
		OrderBytesLoader new_bytes = { "new bytes", "new" };
		c.ctx.add_bytes_loader(&old_bytes);
		c.ctx.add_bytes_loader(&new_bytes);
		assert((String)c.ctx.try_load_bytes({ .uri = "order://x" })!! == "new");

		OrderImageLoader old_image = { "old image", 1 };
		OrderImageLoader new_image = { "new image", 2 };
		c.ctx.add_image_loader(&old_image);
		c.ctx.add_image_loader(&new_image);
		ColorImage image = c.ctx.try_load_image({ "order://y", "bytes" }, allocator: tmem)!!;
		assert(image.size[0] == 2, "the newest image loader wins: %s", image.size);
	};
}

// ---------------------------------------------------------------------------
// context.rs: the viewport commands, repaint requests and output a plugin sends from `input_hook` belong to the pass
// that follows (Rust resets the viewport's commands in `end_pass`, not after the hooks), and commands sent from
// `output_hook` reach the next pass instead of being lost.

struct CommandPlugin (Plugin)
{
	int exits;
}
fn String CommandPlugin.debug_name(&self) @dynamic => "CommandPlugin";
fn void CommandPlugin.input_hook(&self, Context* ctx, RawInput* input) @dynamic
{
	ctx.send_viewport_cmd(viewport_command::title("from input_hook"));
	ctx.request_repaint();
}
fn void CommandPlugin.output_hook(&self, Context* ctx, FullOutput* output) @dynamic
{
	ctx.send_viewport_cmd(viewport_command::title("from output_hook"));
}
fn void CommandPlugin.on_exit(&self, Context* ctx) @dynamic => self.exits++;

fn bool has_title(ViewportCommand[] commands, String title)
{
	foreach (c : commands) if (c.kind == TITLE && c.title == title) return true;
	return false;
}

fn void plugin_hook_viewport_commands_are_delivered() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	ctx.add_plugin((CommandPlugin){});
	@pool()
	{
		FullOutput first = ctx.run(&raw, fn (Context* c, void* user) {});
		ViewportCommand[] commands = first.viewport_output.commands.array_view();
		assert(has_title(commands, "from input_hook"), "commands sent from input_hook are kept");
		assert(!has_title(commands, "from output_hook"), "output_hook runs after the output is final");
		assert(first.viewport_output.repaint_delay == 0, "a repaint requested from input_hook counts for the pass");
	};
	@pool()
	{
		FullOutput second = ctx.run(&raw, fn (Context* c, void* user) {});
		assert(has_title(second.viewport_output.commands.array_view(), "from output_hook"), "output_hook commands reach the next pass");
	};
	// Rust: `Context::on_exit` notifies the plugins once only.
	ctx.on_exit();
	ctx.on_exit();
	assert(ctx.plugin(CommandPlugin).exits == 1);
}

// ---------------------------------------------------------------------------
// style/mod.rs, style/interaction.rs, style/text_style.rs: default values.

fn void style_defaults_match_rust() @test
{
	Style s = style::default_();
	assert(s.animation_time == 0.2f, "Rust: `animation_time: 0.2`");
	assert(s.interaction.resize_grab_radius_side == 3.0f && s.interaction.resize_grab_radius_corner == 10.0f);
	Visuals dark = visuals::dark();
	assert(dark.code.bg_color == color32::from_gray(48) && dark.code_bg_color == dark.code.bg_color);
	Visuals light = visuals::light();
	assert(light.code.bg_color == color32::from_gray(230) && light.code_bg_color == light.code.bg_color);
}
