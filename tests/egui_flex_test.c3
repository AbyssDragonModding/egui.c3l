module egui_flex_test;
import egui, emath, std::io, std::math @norecurse;

// Tests of the `Flex` layout container (src/egui/containers/flex.c3): the pure layout algorithm with exact rects,
// then the Ui side (measuring, remembering, discard passes, nesting, scroll areas).

// ---------------------------------------------------------------------------
// Helpers

const float EPS = 0.01f;

fn bool near(float a, float b) => math::abs(a - b) <= EPS;

<* Is `r` the rect at `x, y` with size `w, h` (within EPS)? *>
fn bool is_rect(Rect r, float x, float y, float w, float h)
	=> near(r.min.x, x) && near(r.min.y, y) && near(r.width(), w) && near(r.height(), h);

macro void @expect_rect(Rect r, float x, float y, float w, float h)
{
	assert(is_rect(r, x, y, w, h), "expected [%s %s %s %s], got [%s %s %s %s]", x, y, w, h, r.min.x, r.min.y, r.width(), r.height());
}

fn bool all_finite(Rect[] rects)
{
	foreach (r : rects) if (!r.min.is_finite() || !r.max.is_finite()) return false;
	return true;
}

<* Lay out items with content sizes `sizes` (and no automatic minimum size) in `avail`. *>
fn Vec2 lay(Flex f, FlexItem[] items, Vec2[] sizes, Vec2 avail, Rect[] out, Vec2 gap = { 0, 0 })
{
	LayoutMeasure[] ms = alloc::new_array(tmem, LayoutMeasure, items.len);
	foreach (i, s : sizes) ms[i] = { s, { 0, 0 } };
	return f.compute_layout(items, ms, avail, gap, out);
}

const Vec2 ROW_AVAIL = { 300, float::inf };

<* Three items of 50x20, 30x10, 20x30 in a 300 wide row. *>
fn Vec2 lay3(Flex f, Rect[] out, FlexItem a = flex_item::new(), FlexItem b = flex_item::new(), FlexItem c = flex_item::new(), Vec2 avail = ROW_AVAIL)
{
	FlexItem[3] items = { a, b, c };
	Vec2[3] sizes = { { 50, 20 }, { 30, 10 }, { 20, 30 } };
	return lay(f, &items, &sizes, avail, out);
}

// ---------------------------------------------------------------------------
// justify-content

fn void justify_start() @test
{
	Rect[3] r;
	Vec2 size = lay3(flex::row().justify(START), &r);
	assert(size == (Vec2){ 300, 30 }, "%s", size);
	@expect_rect(r[0], 0, 0, 50, 30);
	@expect_rect(r[1], 50, 0, 30, 30);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void justify_end() @test
{
	Rect[3] r;
	lay3(flex::row().justify(END), &r);
	@expect_rect(r[0], 200, 0, 50, 30);
	@expect_rect(r[1], 250, 0, 30, 30);
	@expect_rect(r[2], 280, 0, 20, 30);
}

fn void justify_center() @test
{
	Rect[3] r;
	lay3(flex::row().justify(CENTER), &r);
	@expect_rect(r[0], 100, 0, 50, 30);
	@expect_rect(r[1], 150, 0, 30, 30);
	@expect_rect(r[2], 180, 0, 20, 30);
}

fn void justify_space_between() @test
{
	Rect[3] r;
	lay3(flex::row().justify(SPACE_BETWEEN), &r);
	@expect_rect(r[0], 0, 0, 50, 30);
	@expect_rect(r[1], 150, 0, 30, 30);
	@expect_rect(r[2], 280, 0, 20, 30);
}

fn void justify_space_around() @test
{
	Rect[3] r;
	lay3(flex::row().justify(SPACE_AROUND), &r);
	float each = 200.0f / 3.0f;
	@expect_rect(r[0], each / 2, 0, 50, 30);
	@expect_rect(r[1], each / 2 + 50 + each, 0, 30, 30);
	@expect_rect(r[2], each / 2 + 80 + 2 * each, 0, 20, 30);
}

fn void justify_space_evenly() @test
{
	Rect[3] r;
	lay3(flex::row().justify(SPACE_EVENLY), &r);
	@expect_rect(r[0], 50, 0, 50, 30);
	@expect_rect(r[1], 150, 0, 30, 30);
	@expect_rect(r[2], 230, 0, 20, 30);
}

fn void justify_space_between_single_item_is_start() @test
{
	FlexItem[1] items = { flex_item::new() };
	Vec2[1] sizes = { { 40, 10 } };
	Rect[1] r;
	lay(flex::row().justify(SPACE_BETWEEN), &items, &sizes, ROW_AVAIL, &r);
	@expect_rect(r[0], 0, 0, 40, 10);
}

fn void justify_space_falls_back_to_start_on_overflow() @test
{
	Rect[3] r;
	FlexItem none = flex_item::none();
	lay3(flex::row().justify(SPACE_EVENLY), &r, none, none, none, { 60, float::inf });
	@expect_rect(r[0], 0, 0, 50, 30);
	@expect_rect(r[1], 50, 0, 30, 30);
	@expect_rect(r[2], 80, 0, 20, 30);
}

// ---------------------------------------------------------------------------
// align-items / align-self

fn void align_items_start() @test
{
	Rect[3] r;
	lay3(flex::row().align_items(START), &r);
	@expect_rect(r[0], 0, 0, 50, 20);
	@expect_rect(r[1], 50, 0, 30, 10);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void align_items_end() @test
{
	Rect[3] r;
	lay3(flex::row().align_items(END), &r);
	@expect_rect(r[0], 0, 10, 50, 20);
	@expect_rect(r[1], 50, 20, 30, 10);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void align_items_center() @test
{
	Rect[3] r;
	lay3(flex::row().align_items(CENTER), &r);
	@expect_rect(r[0], 0, 5, 50, 20);
	@expect_rect(r[1], 50, 10, 30, 10);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void align_items_stretch_is_default() @test
{
	Rect[3] r;
	lay3(flex::row(), &r);
	@expect_rect(r[1], 50, 0, 30, 30);
}

fn void align_items_baseline_lines_up_bottoms() @test
{
	Rect[3] r;
	lay3(flex::row().align_items(BASELINE), &r);
	@expect_rect(r[0], 0, 10, 50, 20);
	@expect_rect(r[1], 50, 20, 30, 10);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void align_self_overrides() @test
{
	Rect[3] r;
	lay3(flex::row().align_items(START), &r, flex_item::new().align_self(END), flex_item::new().align_self(CENTER), flex_item::new().align_self(STRETCH));
	@expect_rect(r[0], 0, 10, 50, 20);
	@expect_rect(r[1], 50, 10, 30, 10);
	@expect_rect(r[2], 80, 0, 20, 30);
}

fn void stretch_respects_max_cross_size() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().max_height(25));
	@expect_rect(r[0], 0, 0, 50, 25);
}

// ---------------------------------------------------------------------------
// gap, grow, shrink, basis, min/max

fn void gap_between_items() @test
{
	FlexItem[3] items = { flex_item::new(), flex_item::new(), flex_item::new() };
	Vec2[3] sizes = { { 50, 20 }, { 30, 10 }, { 20, 30 } };
	Rect[3] r;
	lay(flex::row(), &items, &sizes, ROW_AVAIL, &r, { 10, 10 });
	@expect_rect(r[0], 0, 0, 50, 30);
	@expect_rect(r[1], 60, 0, 30, 30);
	@expect_rect(r[2], 100, 0, 20, 30);
}

fn void grow_distributes_free_space_by_factor() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().grow(1), flex_item::new().grow(2), flex_item::new());
	@expect_rect(r[0], 0, 0, 50 + 200.0f / 3, 30);
	@expect_rect(r[1], 50 + 200.0f / 3, 0, 30 + 400.0f / 3, 30);
	@expect_rect(r[2], 280, 0, 20, 30);
}

fn void grow_with_zero_basis_gives_equal_sizes() @test
{
	Rect[3] r;
	FlexItem g = flex_item::grow(1);
	lay3(flex::row(), &r, g, g, g);
	@expect_rect(r[0], 0, 0, 100, 30);
	@expect_rect(r[1], 100, 0, 100, 30);
	@expect_rect(r[2], 200, 0, 100, 30);
}

fn void grow_fractional_factors_leave_space() @test
{
	// CSS: factors summing to less than 1 take only that fraction of the free space.
	FlexItem[1] items = { flex_item::new().grow(0.5f) };
	Vec2[1] sizes = { { 100, 10 } };
	Rect[1] r;
	lay(flex::row(), &items, &sizes, ROW_AVAIL, &r);
	@expect_rect(r[0], 0, 0, 200, 10);
}

fn void shrink_by_scaled_factor() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, avail: { 60, float::inf });
	@expect_rect(r[0], 0, 0, 30, 30);
	@expect_rect(r[1], 30, 0, 18, 30);
	@expect_rect(r[2], 48, 0, 12, 30);
}

fn void shrink_zero_keeps_size() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::none(), avail: { 60, float::inf });
	@expect_rect(r[0], 0, 0, 50, 30);
	// the 40 point overflow then goes to the other two, weighted by their basis: 30 and 20 -> -24 and -16
	@expect_rect(r[1], 50, 0, 6, 30);
	@expect_rect(r[2], 56, 0, 4, 30);
}

fn void shrink_clamped_by_min_size_freezes() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().min_width(40), avail: { 60, float::inf });
	@expect_rect(r[0], 0, 0, 40, 30);
	@expect_rect(r[1], 40, 0, 12, 30);
	@expect_rect(r[2], 52, 0, 8, 30);
}

fn void grow_clamped_by_max_size_freezes() @test
{
	Rect[3] r;
	FlexItem g = flex_item::new().grow(1);
	lay3(flex::row(), &r, g.max_width(60), g, g);
	@expect_rect(r[0], 0, 0, 60, 30);
	@expect_rect(r[1], 60, 0, 125, 30);
	@expect_rect(r[2], 185, 0, 115, 30);
}

fn void min_size_wins_over_max_size() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().min_width(70).max_width(40));
	@expect_rect(r[0], 0, 0, 70, 30);
}

fn void widget_minimum_is_its_content_size() @test
{
	// Widgets (measured with min_content = content) don't shrink below their size: CSS `min-width: auto`.
	FlexItem[2] items = { flex_item::new(), flex_item::new() };
	LayoutMeasure[2] ms = { { { 50, 10 }, { 50, 10 } }, { { 50, 10 }, { 0, 0 } } };
	Rect[2] r;
	flex::row().compute_layout(&items, &ms, { 60, float::inf }, { 0, 0 }, &r);
	@expect_rect(r[0], 0, 0, 50, 10);
	@expect_rect(r[1], 50, 0, 10, 10);
}

fn void basis_points_and_percent() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().basis_percent(50), flex_item::new().basis_points(75), flex_item::new());
	@expect_rect(r[0], 0, 0, 150, 30);
	@expect_rect(r[1], 150, 0, 75, 30);
	@expect_rect(r[2], 225, 0, 20, 30);
}

fn void basis_percent_of_content_sized_container_is_auto() @test
{
	Rect[3] r;
	Vec2 size = lay3(flex::row(), &r, flex_item::new().basis_percent(50), avail: { float::inf, float::inf });
	@expect_rect(r[0], 0, 0, 50, 30);
	assert(size == (Vec2){ 100, 30 }, "%s", size);
}

// ---------------------------------------------------------------------------
// wrapping and align-content

<* Four items 50x20, 30x10, 40x10, 20x10 wrapping in a 100 wide container. *>
fn Vec2 lay4(Flex f, Rect[] out, Vec2 avail = { 100, float::inf }, Vec2 gap = { 0, 0 })
{
	FlexItem[4] items = { flex_item::new(), flex_item::new(), flex_item::new(), flex_item::new() };
	Vec2[4] sizes = { { 50, 20 }, { 30, 10 }, { 40, 10 }, { 20, 10 } };
	return lay(f, &items, &sizes, avail, out, gap);
}

fn void wrap_breaks_lines() @test
{
	Rect[4] r;
	Vec2 size = lay4(flex::row_wrap(), &r);
	assert(size == (Vec2){ 100, 30 }, "%s", size);
	@expect_rect(r[0], 0, 0, 50, 20);
	@expect_rect(r[1], 50, 0, 30, 20);
	@expect_rect(r[2], 0, 20, 40, 10);
	@expect_rect(r[3], 40, 20, 20, 10);
}

fn void wrap_with_gaps() @test
{
	Rect[4] r;
	Vec2 size = lay4(flex::row_wrap(), &r, gap: { 5, 7 });
	assert(size == (Vec2){ 100, 37 }, "%s", size);
	@expect_rect(r[1], 55, 0, 30, 20);
	@expect_rect(r[2], 0, 27, 40, 10);
	@expect_rect(r[3], 45, 27, 20, 10);
}

fn void wrap_reverse_flips_lines() @test
{
	Rect[4] r;
	lay4(flex::row().wrap(WRAP_REVERSE), &r);
	@expect_rect(r[0], 0, 10, 50, 20);
	@expect_rect(r[2], 0, 0, 40, 10);
}

fn void wrap_grow_per_line() @test
{
	Rect[4] r;
	FlexItem[4] items = { flex_item::new().grow(1), flex_item::new(), flex_item::new().grow(1), flex_item::new().grow(1) };
	Vec2[4] sizes = { { 50, 20 }, { 30, 10 }, { 40, 10 }, { 20, 10 } };
	lay(flex::row_wrap(), &items, &sizes, { 100, float::inf }, &r);
	@expect_rect(r[0], 0, 0, 70, 20);
	@expect_rect(r[1], 70, 0, 30, 20);
	@expect_rect(r[2], 0, 20, 60, 10);
	@expect_rect(r[3], 60, 20, 40, 10);
}

fn void align_content_center() @test
{
	Rect[4] r;
	lay4(flex::row_wrap().height(100).align_content(CENTER), &r);
	@expect_rect(r[0], 0, 35, 50, 20);
	@expect_rect(r[2], 0, 55, 40, 10);
}

fn void align_content_stretch() @test
{
	Rect[4] r;
	lay4(flex::row_wrap().height(100), &r);
	@expect_rect(r[0], 0, 0, 50, 55);
	@expect_rect(r[2], 0, 55, 40, 45);
}

fn void align_content_space_between_and_end() @test
{
	Rect[4] r;
	lay4(flex::row_wrap().height(100).align_content(SPACE_BETWEEN), &r);
	@expect_rect(r[0], 0, 0, 50, 20);
	@expect_rect(r[2], 0, 90, 40, 10);
	lay4(flex::row_wrap().height(100).align_content(END), &r);
	@expect_rect(r[0], 0, 70, 50, 20);
	@expect_rect(r[2], 0, 90, 40, 10);
}

fn void single_item_wider_than_line_gets_its_own_line() @test
{
	FlexItem[3] items = { flex_item::none(), flex_item::none(), flex_item::none() };
	Vec2[3] sizes = { { 30, 10 }, { 150, 10 }, { 30, 10 } };
	Rect[3] r;
	lay(flex::row_wrap(), &items, &sizes, { 100, float::inf }, &r);
	@expect_rect(r[0], 0, 0, 30, 10);
	@expect_rect(r[1], 0, 10, 150, 10);
	@expect_rect(r[2], 0, 20, 30, 10);
}

// ---------------------------------------------------------------------------
// directions and order

fn void row_reverse() @test
{
	Rect[3] r;
	lay3(flex::new(ROW_REVERSE), &r);
	@expect_rect(r[0], 250, 0, 50, 30);
	@expect_rect(r[1], 220, 0, 30, 30);
	@expect_rect(r[2], 200, 0, 20, 30);
}

fn void row_reverse_justify_end_packs_left() @test
{
	Rect[3] r;
	lay3(flex::new(ROW_REVERSE).justify(END), &r);
	@expect_rect(r[0], 50, 0, 50, 30);
	@expect_rect(r[2], 0, 0, 20, 30);
}

fn void column_is_content_high_and_stretches_width() @test
{
	Rect[3] r;
	Vec2 size = lay3(flex::column(), &r);
	assert(size == (Vec2){ 300, 60 }, "%s", size);
	@expect_rect(r[0], 0, 0, 300, 20);
	@expect_rect(r[1], 0, 20, 300, 10);
	@expect_rect(r[2], 0, 30, 300, 30);
}

fn void column_with_height_justifies() @test
{
	Rect[3] r;
	lay3(flex::column().height(100).justify(SPACE_BETWEEN).align_items(CENTER), &r);
	@expect_rect(r[0], 125, 0, 50, 20);
	@expect_rect(r[1], 135, 40, 30, 10);
	@expect_rect(r[2], 140, 70, 20, 30);
}

fn void column_reverse() @test
{
	Rect[3] r;
	lay3(flex::new(COLUMN_REVERSE).height(100).align_items(START), &r);
	@expect_rect(r[0], 0, 80, 50, 20);
	@expect_rect(r[1], 0, 70, 30, 10);
	@expect_rect(r[2], 0, 40, 20, 30);
}

fn void column_grow_fills_fixed_height() @test
{
	Rect[3] r;
	lay3(flex::column().height(100), &r, b: flex_item::new().grow(1));
	@expect_rect(r[1], 0, 20, 300, 50);
	@expect_rect(r[2], 0, 70, 300, 30);
}

fn void order_changes_visual_order() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().order(2), flex_item::new().order(0), flex_item::new().order(1));
	@expect_rect(r[1], 0, 0, 30, 30);
	@expect_rect(r[2], 30, 0, 20, 30);
	@expect_rect(r[0], 50, 0, 50, 30);
}

fn void order_ties_keep_insertion_order() @test
{
	Rect[3] r;
	lay3(flex::row(), &r, flex_item::new().order(1), flex_item::new().order(-1), flex_item::new().order(1));
	@expect_rect(r[1], 0, 0, 30, 30);
	@expect_rect(r[0], 30, 0, 50, 30);
	@expect_rect(r[2], 80, 0, 20, 30);
}

// ---------------------------------------------------------------------------
// container sizes and robustness

fn void max_size_limits_and_wraps_content_sized_container() @test
{
	Rect[4] r;
	Vec2 size = lay4(flex::row_wrap().max_size({ 100, float::inf }), &r, avail: { float::inf, float::inf });
	assert(size == (Vec2){ 100, 30 }, "%s", size);
	@expect_rect(r[2], 0, 20, 40, 10);
}

fn void fixed_width_overrides_available() @test
{
	Rect[3] r;
	Vec2 size = lay3(flex::row().width(120).justify(END), &r);
	assert(size == (Vec2){ 120, 30 }, "%s", size);
	@expect_rect(r[2], 100, 0, 20, 30);
}

fn void zero_children() @test
{
	Rect[1] r;
	Vec2 size = flex::row().compute_layout({}, {}, ROW_AVAIL, { 4, 4 }, &r);
	assert(size == (Vec2){ 300, 0 }, "%s", size);
	size = flex::row_wrap().compute_layout({}, {}, { float::inf, float::inf }, { 4, 4 }, &r);
	assert(size == (Vec2){ 0, 0 }, "%s", size);
}

fn void huge_child_count() @test
{
	@pool()
	{
		sz n = 10000;
		FlexItem[] items = alloc::new_array(tmem, FlexItem, n);
		LayoutMeasure[] ms = alloc::new_array(tmem, LayoutMeasure, n);
		Rect[] r = alloc::new_array(tmem, Rect, n);
		foreach (i, &it : items)
		{
			*it = flex_item::new();
			ms[i] = { { 10, 10 }, { 0, 0 } };
		}
		Vec2 size = flex::row_wrap().compute_layout(items, ms, { 1000, float::inf }, { 0, 0 }, r);
		assert(size == (Vec2){ 1000, 1000 }, "%s", size);
		@expect_rect(r[n - 1], 990, 990, 10, 10);
		@expect_rect(r[150], 500, 10, 10, 10);
		assert(all_finite(r));
	};
}

fn void nan_and_infinite_inputs_give_finite_output() @test
{
	float nan = float::nan;
	float inf = float::inf;
	FlexItem[4] items = {
		flex_item::new().grow(nan),
		flex_item::new().grow(inf).basis_percent(nan),
		flex_item::new().basis_points(inf).min_width(nan),
		flex_item::new().shrink(nan).max_width(nan),
	};
	LayoutMeasure[4] ms = { { { nan, nan }, { nan, 0 } }, { { inf, 5 }, { 0, 0 } }, { { 10, inf }, { 0, 0 } }, { { -5, -5 }, { 0, 0 } } };
	Rect[4] r;
	foreach (dir : (FlexDirection[]){ ROW, ROW_REVERSE, COLUMN, COLUMN_REVERSE })
	{
		foreach (wrap : (FlexWrap[]){ NO_WRAP, WRAP, WRAP_REVERSE })
		{
			foreach (j : (JustifyContent[]){ START, CENTER, SPACE_AROUND, SPACE_EVENLY })
			{
				Vec2 size = flex::new(dir).wrap(wrap).justify(j).compute_layout(&items, &ms, { 200, nan }, { nan, inf }, &r);
				assert(size.is_finite(), "%s", size);
				assert(all_finite(&r), "%s %s %s", dir, wrap, j);
			}
		}
	}
}

// ---------------------------------------------------------------------------
// The Ui side

struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
}

fn void Harness.init(&self, Vec2 screen = { 800, 600 })
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, screen);
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.frame(&self, ContextFn run_ui, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	return out;
}

const int MAX_ITEMS = 8;

<* A flex test scene: the container settings, the item settings and content sizes, and what was laid out. *>
struct Scene
{
	Flex flex;
	FlexItem[MAX_ITEMS] items;
	Vec2[MAX_ITEMS] sizes;
	int count;
	bool use_buttons;      // add `Button`s with `add` (else fixed-size content with `add_ui`)
	bool in_scroll_area;   // inside a vertical ScrollArea
	Rect container;
	Rect[MAX_ITEMS] rects;
	int passes;            // how many times the scene ran during the last frame
}

fn void Scene.set_sizes(&self, Vec2[] sizes)
{
	foreach (i, v : sizes) self.sizes[i] = v;
}

struct ItemCall
{
	Scene* scene;
	int index;
}

fn void Scene.show_flex(&self, Ui* ui)
{
	self.container = self.flex.show(ui, fn (FlexUi* f, void* user) {
		Scene* s = user;
		for (int i = 0; i < s.count; i++)
		{
			if (s.use_buttons)
			{
				s.rects[i] = f.add(s.items[i], &&button::new(string::tformat("B%d", i))).rect;
			}
			else
			{
				ItemCall call = { s, i };
				s.rects[i] = f.add_ui(s.items[i], fn (Ui* ui, void* user) {
					ItemCall* c = user;
					ui.allocate_space(c.scene.sizes[c.index]);
				}, &call).response.rect;
			}
		}
	}, self).response.rect;
}

fn void Scene.run(&self, Harness* h)
{
	self.passes = 0;
	h.frame(fn (Context* ctx, void* user) {
		Scene* s = user;
		s.passes++;
		panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
			Scene* s = user;
			if (s.in_scroll_area)
			{
				scroll_area::vertical().show(ui, fn (Ui* ui, void* user) { ((Scene*)user).show_flex(ui); }, s);
			}
			else
			{
				s.show_flex(ui);
			}
		}, s);
	}, self);
}

<* Item `i`'s rect relative to the container. *>
fn Rect Scene.rel(&self, int i) => self.rects[i].translate(-self.container.min.to_vec2());

fn void ui_first_frame_is_laid_out_by_the_discard_pass() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::row().gap(10).justify(SPACE_BETWEEN), .count = 3 };
		s.set_sizes({ { 50, 20 }, { 30, 10 }, { 20, 30 } });
		foreach (&it : s.items) *it = flex_item::new();
		s.run(&h);
		assert(s.passes >= 2, "a discard pass measured the new items (%d passes)", s.passes);
		assert(s.container.min == (Vec2){ 0, 0 }, "%s", s.container);
		assert(near(s.container.width(), 800) && near(s.container.height(), 30), "%s", s.container);
		@expect_rect(s.rel(0), 0, 0, 50, 30);
		@expect_rect(s.rel(1), 400, 0, 30, 30);
		@expect_rect(s.rel(2), 780, 0, 20, 30);
		s.run(&h);
		assert(s.passes == 1, "stable sizes need no new pass (%d)", s.passes);
		@expect_rect(s.rel(1), 400, 0, 30, 30);
	};
}

fn void ui_setting_change_relays_out_in_the_same_frame() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::row().gap(0), .count = 2 };
		s.set_sizes({ { 50, 20 }, { 30, 20 } });
		foreach (&it : s.items) *it = flex_item::new();
		s.run(&h);
		s.run(&h);
		@expect_rect(s.rel(1), 50, 0, 30, 20);
		s.items[0] = flex_item::new().grow(1);
		s.run(&h);
		assert(s.passes == 2, "%d", s.passes);
		@expect_rect(s.rel(0), 0, 0, 770, 20);
		@expect_rect(s.rel(1), 770, 0, 30, 20);
		// adding an item
		s.count = 3;
		s.sizes[2] = { 40, 40 };
		s.items[2] = flex_item::new();
		s.run(&h);
		@expect_rect(s.rel(0), 0, 0, 730, 40);
		@expect_rect(s.rel(2), 760, 0, 40, 40);
		// removing items
		s.count = 1;
		s.run(&h);
		@expect_rect(s.rel(0), 0, 0, 800, 20);
	};
}

fn void ui_buttons_fill_their_slots() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::row().gap(0), .count = 2, .use_buttons = true };
		s.items[0] = flex_item::grow(1);
		s.items[1] = flex_item::grow(3);
		s.run(&h);
		s.run(&h);
		assert(near(s.rects[0].width(), 200) && near(s.rects[1].width(), 600), "%s %s", s.rects[0], s.rects[1]);
		assert(near(s.rects[1].min.x, s.rects[0].max.x), "adjacent");
		assert(s.passes == 1, "a button's intrinsic size doesn't change when it is stretched");
	};
}

fn void ui_growing_button_with_auto_basis_is_stable() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::row().gap(0).align_items(CENTER), .count = 3, .use_buttons = true };
		s.items[0] = flex_item::new();
		s.items[1] = flex_item::new().grow(1);
		s.items[2] = flex_item::new();
		s.run(&h);
		s.run(&h);
		Rect[3] first = s.rects[:3];
		assert(near(s.rects[2].max.x, 800), "the last button is pushed to the end: %s", s.rects[2]);
		assert(near(s.rects[1].min.x, s.rects[0].max.x) && near(s.rects[1].max.x, s.rects[2].min.x), "the middle one fills the gap");
		for (int i = 0; i < 4; i++)
		{
			s.run(&h);
			assert(s.passes == 1, "frame %d: no new pass (%d)", i, s.passes);
			foreach (k, r : first) assert(is_rect(s.rects[k], r.min.x, r.min.y, r.width(), r.height()), "frame %d: button %d moved", i, k);
		}
		// a button's text doesn't wrap, even in a slot exactly its size
		assert(s.rects[0].height() < 30, "%s", s.rects[0]);
	};
}

fn void ui_inside_scroll_area_has_finite_sizes() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::column().gap(5).justify(CENTER), .count = 3, .in_scroll_area = true };
		s.set_sizes({ { 50, 200 }, { 30, 300 }, { 20, 400 } });
		foreach (&it : s.items) *it = flex_item::new().grow(1);
		s.run(&h);
		s.run(&h);
		assert(s.container.is_finite(), "%s", s.container);
		assert(near(s.container.height(), 910), "content-sized column: %s", s.container);
		@expect_rect(s.rel(2), 0, 510, s.container.width(), 400);
		s.flex = flex::row_wrap().gap(0);
		foreach (&it : s.items) *it = flex_item::new();
		s.run(&h);
		s.run(&h);
		assert(s.container.is_finite() && near(s.container.height(), 400), "%s", s.container);
	};
}

fn void ui_zero_children_and_huge_counts() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .flex = flex::row_wrap(), .count = 0 };
		s.run(&h);
		assert(s.passes == 1 && near(s.container.height(), 0), "%s", s.container);
	};
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		// 2000 items in one flex, added directly
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				flex::row_wrap().gap(2).id_salt("many").show(ui, fn (FlexUi* f, void* user) {
					for (int i = 0; i < 2000; i++) f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 12, 12 }); });
				});
			});
		});
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				InnerResponse r = flex::row_wrap().gap(2).id_salt("many").show(ui, fn (FlexUi* f, void* user) {
					for (int i = 0; i < 2000; i++) f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 12, 12 }); });
					assert(f.len() == 2000);
				});
				assert(r.response.rect.is_finite() && r.response.rect.height() > 12 * 20, "%s", r.response.rect);
			});
		});
	};
}

struct NestedTest
{
	Rect outer;
	Rect inner_a;
	Rect inner_b;
	Rect cell;
}

fn void ui_nested_flex_in_grid() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		NestedTest t;
		for (int frame = 0; frame < 3; frame++)
		{
			h.frame(fn (Context* ctx, void* user) {
				panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
					NestedTest* t = user;
					t.outer = css_grid::new().columns({ track::px(200), track::fr(1) }).gap(0).show(ui, fn (GridUi* g, void* user) {
						NestedTest* t = user;
						t.cell = g.add_ui(grid_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 100, 40 }); }).response.rect;
						g.add_flex(grid_item::new(), flex::row().gap(0).justify(END), fn (FlexUi* f, void* user) {
							NestedTest* t = user;
							t.inner_a = f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 30, 10 }); }).response.rect;
							t.inner_b = f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 20, 10 }); }).response.rect;
						}, t);
					}, t).response.rect;
				}, user);
			}, &t);
		}
		@expect_rect(t.cell, 0, 0, 200, 40);
		// the second column is 600 wide; the nested row is as wide (and as high as its items) and packs them at the end
		@expect_rect(t.inner_a, 750, 0, 30, 10);
		@expect_rect(t.inner_b, 780, 0, 20, 10);
		@expect_rect(t.outer, 0, 0, 800, 40);
	};
}

fn void ui_two_flex_containers_keep_separate_state() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Rect[2] first;
		for (int frame = 0; frame < 3; frame++)
		{
			h.frame(fn (Context* ctx, void* user) {
				panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
					Rect* first = user;
					first[0] = flex::row().gap(0).show(ui, fn (FlexUi* f, void* user) {
						f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 10, 10 }); });
					}).response.rect;
					first[1] = flex::row().gap(0).show(ui, fn (FlexUi* f, void* user) {
						f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 10, 50 }); });
						f.add_ui(flex_item::new(), fn (Ui* ui, void* user) { ui.allocate_space({ 10, 10 }); });
					}).response.rect;
				}, user);
			}, &first);
		}
		assert(near(first[0].height(), 10) && near(first[1].height(), 50), "%s %s", first[0], first[1]);
		assert(first[1].min.y >= first[0].max.y, "the second container goes below the first");
	};
}

Rect readme_settings;
Rect readme_panel;

<* The README's example (a toolbar with a spacer, a responsive card grid) compiles and lays out. *>
fn void readme_example() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		for (int frame = 0; frame < 2; frame++)
		{
			h.frame(fn (Context* ctx, void* user) {
				panel::central().show(ctx, fn (Ui* ui, void* user) {
					// A toolbar: buttons on the left, one pushed to the right by a growing spacer.
					flex::row().gap(8).align_items(CENTER).show(ui, fn (FlexUi* f, void* user) {
						f.add(flex_item::new(), &&button::new("New"));
						f.add(flex_item::new(), &&button::new("Open"));
						f.add_ui(flex_item::grow(1), fn (Ui* ui, void* user) {});   // takes the free space
						readme_settings = f.add(flex_item::new(), &&button::new("Settings")).rect;
					});
					readme_panel = ui.max_rect();

					// A responsive card grid: as many columns of at least 200 points as fit.
					css_grid::new().columns({ track::auto_fill(track::minmax(track::px(200), track::fr(1))) }).gap(8).show(ui, fn (GridUi* g, void* user) {
						g.add(grid_item::new().span_columns(2), &&button::new("Wide"));
						for (int i = 0; i < 6; i++) g.add_ui(grid_item::new(), fn (Ui* ui, void* user) { ui.label("Card"); });
					});
				});
			});
		}
		assert(near(readme_settings.max.x, readme_panel.max.x), "the spacer pushes Settings to the right: %s in %s", readme_settings, readme_panel);
	};
}

// ---------------------------------------------------------------------------
// Auto-sized windows: a container as wide as the available width must not feed back into the window's width.

int auto_window_variant;
Rect auto_window_content;
float auto_window_slider = 32;
bool auto_window_flag;

fn void auto_window_ui(Context* ctx, void* user)
{
	window::new("Auto").auto_sized().default_pos({ 100, 100 }).show(ctx, fn (Ui* ui, void* user) {
		if (auto_window_variant == 0)
		{
			flex::row().id_salt("row").show(ui, fn (FlexUi* f, void* user) {
				f.add(flex_item::new(), &&label::new("Theme"));
			});
		}
		else
		{
			Track[2] columns = { track::auto(), track::fr(1) };
			css_grid::new().id_salt("form").columns(&columns).gap2({ 14, 8 }).align_items(CENTER).show(ui, fn (GridUi* g, void* user) {
				g.add(grid_item::new().justify_self(START), &&label::new("Icon size"));
				g.add_ui(grid_item::new(), fn (Ui* cell, void* user) {
					cell.add(&&slider::new(&auto_window_slider, 16.0f, 96.0f).fixed_decimals(0).suffix(" px"));
				});
				g.add(grid_item::new().span_columns(2).justify_self(START), &&checkbox::new(&auto_window_flag, "Show the Checks window"));
			});
		}
		ui.label("A label wider than the container's content, setting the window width.");
		auto_window_content = ui.min_rect();
	});
}

fn void ui_auto_sized_window_keeps_its_width() @test
{
	for (int v = 0; v < 2; v++)
	{
		@pool()
		{
			Harness h;
			h.init();
			defer h.free();
			auto_window_variant = v;
			float first;
			for (int i = 0; i < 12; i++)
			{
				h.frame(&auto_window_ui);
				if (i == 2) first = auto_window_content.width();
				if (i > 2) assert(auto_window_content.width() == first, "variant %d frame %d: %s, was %s", v, i, auto_window_content.width(), first);
			}
		};
	}
}
