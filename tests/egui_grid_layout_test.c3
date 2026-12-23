module egui_grid_layout_test;
import egui, emath, std::io, std::math @norecurse;

// Tests of the `CssGrid` layout container (src/egui/containers/css_grid.c3): track sizing, placement and alignment
// with exact rects, then the Ui side (measuring, remembering, nesting, scroll areas).

// ---------------------------------------------------------------------------
// Helpers

const float EPS = 0.01f;

fn bool near(float a, float b) => math::abs(a - b) <= EPS;

fn bool is_rect(Rect r, float x, float y, float w, float h)
	=> near(r.min.x, x) && near(r.min.y, y) && near(r.width(), w) && near(r.height(), h);

macro void @expect_rect(Rect r, float x, float y, float w, float h)
{
	assert(is_rect(r, x, y, w, h), "expected [%s %s %s %s], got [%s %s %s %s]", x, y, w, h, r.min.x, r.min.y, r.width(), r.height());
}

macro void @expect_cell(GridPlacement p, sz column, sz row)
{
	assert(p.column == column && p.row == row, "expected cell (%d, %d), got (%d, %d)", column, row, p.column, p.row);
}

fn bool all_finite(Rect[] rects)
{
	foreach (r : rects) if (!r.min.is_finite() || !r.max.is_finite()) return false;
	return true;
}

const Vec2 AVAIL = { 300, float::inf };

<* Lay out items with content sizes `sizes` (no automatic minimum, like `add_ui` content) in `avail`. *>
fn Vec2 glay(CssGrid g, GridItem[] items, Vec2[] sizes, Rect[] out, GridPlacement[] placements = {}, Vec2 avail = AVAIL, Vec2 gap = { 0, 0 })
{
	LayoutMeasure[] ms = alloc::new_array(tmem, LayoutMeasure, items.len);
	foreach (i, s : sizes) ms[i] = { s, { 0, 0 } };
	return g.compute_layout(items, ms, avail, gap, out, placements);
}

<* `n` auto-placed items of `size`. *>
fn GridItem[] autos(sz n)
{
	GridItem[] items = alloc::new_array(tmem, GridItem, n);
	foreach (&it : items) *it = grid_item::new();
	return items;
}

fn Vec2[] sizes_of(sz n, Vec2 size)
{
	Vec2[] s = alloc::new_array(tmem, Vec2, n);
	foreach (&v : s) *v = size;
	return s;
}

// ---------------------------------------------------------------------------
// Track sizing

fn void px_and_fr_tracks() @test
{
	@pool()
	{
		Rect[3] r;
		Vec2 size = glay(css_grid::new().columns({ track::px(100), track::fr(1), track::fr(3) }), autos(3), sizes_of(3, { 10, 10 }), &r);
		assert(size == (Vec2){ 300, 10 }, "%s", size);
		@expect_rect(r[0], 0, 0, 100, 10);
		@expect_rect(r[1], 100, 0, 50, 10);
		@expect_rect(r[2], 150, 0, 150, 10);
	};
}

fn void auto_tracks_size_to_content_then_stretch() @test
{
	@pool()
	{
		Vec2[3] sizes = { { 30, 10 }, { 70, 10 }, { 10, 10 } };
		Track[3] cols = { track::auto(), track::auto(), track::px(50) };
		Rect[3] r;
		glay(css_grid::new().columns(&cols), autos(3), &sizes, &r);
		@expect_rect(r[0], 0, 0, 105, 10);
		@expect_rect(r[1], 105, 0, 145, 10);
		@expect_rect(r[2], 250, 0, 50, 10);
	};
}

fn void justify_content_modes() @test
{
	@pool()
	{
		Vec2[3] sizes = { { 30, 10 }, { 70, 10 }, { 10, 10 } };
		Track[3] cols = { track::auto(), track::auto(), track::px(50) };
		Rect[3] r;
		glay(css_grid::new().columns(&cols).justify_content(START), autos(3), &sizes, &r);
		@expect_rect(r[0], 0, 0, 30, 10);
		@expect_rect(r[1], 30, 0, 70, 10);
		@expect_rect(r[2], 100, 0, 50, 10);
		glay(css_grid::new().columns(&cols).justify_content(END), autos(3), &sizes, &r);
		@expect_rect(r[0], 150, 0, 30, 10);
		@expect_rect(r[2], 250, 0, 50, 10);
		glay(css_grid::new().columns(&cols).justify_content(CENTER), autos(3), &sizes, &r);
		@expect_rect(r[0], 75, 0, 30, 10);
		glay(css_grid::new().columns(&cols).justify_content(SPACE_BETWEEN), autos(3), &sizes, &r);
		@expect_rect(r[1], 105, 0, 70, 10);
		@expect_rect(r[2], 250, 0, 50, 10);
		glay(css_grid::new().columns(&cols).justify_content(SPACE_EVENLY), autos(3), &sizes, &r);
		@expect_rect(r[0], 37.5f, 0, 30, 10);
		@expect_rect(r[1], 105, 0, 70, 10);
		@expect_rect(r[2], 212.5f, 0, 50, 10);
	};
}

fn void minmax_tracks() @test
{
	@pool()
	{
		Rect[2] r;
		glay(css_grid::new().columns({ track::minmax(track::px(200), track::fr(1)), track::fr(1) }), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 0, 200, 10);
		@expect_rect(r[1], 200, 0, 100, 10);
		// with room, both get 1fr
		glay(css_grid::new().columns({ track::minmax(track::px(100), track::fr(1)), track::fr(1) }), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 0, 150, 10);
		@expect_rect(r[1], 150, 0, 150, 10);
		// minmax(px, px) caps an auto-ish track
		glay(css_grid::new().columns({ track::minmax(track::px(20), track::px(60)), track::px(10) }).justify_content(START), autos(2), sizes_of(2, { 100, 10 }), &r);
		@expect_rect(r[0], 0, 0, 60, 10);
	};
}

fn void percent_tracks() @test
{
	@pool()
	{
		Rect[2] r;
		glay(css_grid::new().columns({ track::percent(25), track::fr(1) }), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 0, 75, 10);
		@expect_rect(r[1], 75, 0, 225, 10);
	};
}

fn void repeat_tracks_and_implicit_rows() @test
{
	@pool()
	{
		Rect[4] r;
		GridPlacement[4] p;
		Vec2 size = glay(css_grid::new().columns({ track::repeat(3, track::fr(1)) }), autos(4), sizes_of(4, { 10, 10 }), &r, &p);
		@expect_rect(r[0], 0, 0, 100, 10);
		@expect_rect(r[2], 200, 0, 100, 10);
		@expect_rect(r[3], 0, 10, 100, 10);
		@expect_cell(p[3], 0, 1);
		assert(size == (Vec2){ 300, 20 }, "%s", size);
	};
}

fn void auto_fill_and_auto_fit() @test
{
	@pool()
	{
		Rect[4] r;
		glay(css_grid::new().columns({ track::auto_fill(track::px(90)) }), autos(4), sizes_of(4, { 10, 10 }), &r, gap: { 10, 10 });
		@expect_rect(r[0], 0, 0, 90, 10);
		@expect_rect(r[1], 100, 0, 90, 10);
		@expect_rect(r[2], 200, 0, 90, 10);
		@expect_rect(r[3], 0, 20, 90, 10);
		// auto-fill keeps the empty tracks, auto-fit collapses them
		Rect[1] one;
		glay(css_grid::new().columns({ track::auto_fill(track::px(90)) }).justify_content(CENTER), autos(1), sizes_of(1, { 10, 10 }), &one, gap: { 10, 10 });
		@expect_rect(one[0], 5, 0, 90, 10);
		glay(css_grid::new().columns({ track::auto_fit(track::px(90)) }).justify_content(CENTER), autos(1), sizes_of(1, { 10, 10 }), &one, gap: { 10, 10 });
		@expect_rect(one[0], 105, 0, 90, 10);
	};
}

fn void responsive_auto_fill_minmax() @test
{
	@pool()
	{
		Track[1] cols = { track::auto_fill(track::minmax(track::px(100), track::fr(1))) };
		Rect[4] r;
		glay(css_grid::new().columns(&cols), autos(4), sizes_of(4, { 10, 10 }), &r, avail: { 350, float::inf });
		@expect_rect(r[0], 0, 0, 350.0f / 3, 10);
		@expect_rect(r[3], 0, 10, 350.0f / 3, 10);
		glay(css_grid::new().columns(&cols), autos(4), sizes_of(4, { 10, 10 }), &r, avail: { 199, float::inf });
		@expect_rect(r[0], 0, 0, 199, 10); // never fewer than one column
		@expect_rect(r[1], 0, 10, 199, 10);
		glay(css_grid::new().columns(&cols), autos(4), sizes_of(4, { 10, 10 }), &r, avail: { 400, float::inf });
		@expect_rect(r[3], 300, 0, 100, 10);
	};
}

fn void fr_rows_with_fixed_height() @test
{
	@pool()
	{
		Rect[2] r;
		Vec2 size = glay(css_grid::new().rows({ track::fr(1), track::fr(3) }).height(100), autos(2), sizes_of(2, { 10, 10 }), &r);
		assert(size == (Vec2){ 300, 100 }, "%s", size);
		@expect_rect(r[0], 0, 0, 300, 25);
		@expect_rect(r[1], 0, 25, 300, 75);
	};
}

fn void fr_in_content_sized_container() @test
{
	@pool()
	{
		Rect[2] r;
		Vec2 size = glay(css_grid::new().columns({ track::fr(1), track::fr(2) }), autos(2), sizes_of(2, { 30, 10 }), &r, avail: { float::inf, float::inf });
		assert(size == (Vec2){ 90, 10 }, "%s", size);
		@expect_rect(r[0], 0, 0, 30, 10);
		@expect_rect(r[1], 30, 0, 60, 10);
	};
}

fn void widget_minimum_keeps_fr_column_wide() @test
{
	@pool()
	{
		// `1fr` is `minmax(auto, 1fr)`: a widget (min content 250) keeps its column from shrinking to 1fr.
		GridItem[2] items = { grid_item::new(), grid_item::new() };
		LayoutMeasure[2] ms = { { { 250, 10 }, { 250, 10 } }, { { 10, 10 }, { 0, 0 } } };
		Rect[2] r;
		css_grid::new().columns({ track::fr(1), track::fr(1) }).compute_layout(&items, &ms, AVAIL, { 0, 0 }, &r);
		@expect_rect(r[0], 0, 0, 250, 10);
		@expect_rect(r[1], 250, 0, 50, 10);
	};
}

// ---------------------------------------------------------------------------
// Spans and placement

fn void column_spans() @test
{
	@pool()
	{
		GridItem[3] items = { grid_item::new().span_columns(2), grid_item::new(), grid_item::new() };
		Rect[3] r;
		Track[1] cols = { track::repeat(3, track::px(50)) };
		glay(css_grid::new().columns(&cols), &items, sizes_of(3, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 0, 100, 10);
		@expect_rect(r[1], 100, 0, 50, 10);
		@expect_rect(r[2], 0, 10, 50, 10);
		glay(css_grid::new().columns(&cols), &items, sizes_of(3, { 10, 10 }), &r, gap: { 10, 10 });
		@expect_rect(r[0], 0, 0, 110, 10);
		@expect_rect(r[1], 120, 0, 50, 10);
		@expect_rect(r[2], 0, 20, 50, 10);
	};
}

fn void spanning_item_grows_auto_tracks() @test
{
	@pool()
	{
		GridItem[3] items = { grid_item::new().span_columns(2), grid_item::new(), grid_item::new() };
		Vec2[3] sizes = { { 100, 10 }, { 20, 10 }, { 20, 10 } };
		Rect[3] r;
		glay(css_grid::new().columns({ track::auto(), track::auto() }).justify_content(START), &items, &sizes, &r);
		@expect_rect(r[0], 0, 0, 100, 10);
		@expect_rect(r[1], 0, 10, 50, 10);
		@expect_rect(r[2], 50, 10, 50, 10);
	};
}

fn void row_spans() @test
{
	@pool()
	{
		GridItem[3] items = { grid_item::new().span_rows(2), grid_item::new(), grid_item::new() };
		Vec2[3] sizes = { { 10, 10 }, { 10, 20 }, { 10, 30 } };
		Rect[3] r;
		glay(css_grid::new().columns({ track::px(50), track::px(50) }), &items, &sizes, &r);
		@expect_rect(r[0], 0, 0, 50, 50);
		@expect_rect(r[1], 50, 0, 50, 20);
		@expect_rect(r[2], 50, 20, 50, 30);
	};
}

fn void explicit_placement_and_auto_fill_around() @test
{
	@pool()
	{
		GridItem[4] items = { grid_item::at(1, 0), grid_item::new(), grid_item::new(), grid_item::new() };
		Rect[4] r;
		GridPlacement[4] p;
		glay(css_grid::new().columns({ track::repeat(3, track::px(50)) }), &items, sizes_of(4, { 10, 10 }), &r, &p);
		@expect_cell(p[0], 1, 0);
		@expect_cell(p[1], 0, 0);
		@expect_cell(p[2], 2, 0);
		@expect_cell(p[3], 0, 1);
		@expect_rect(r[0], 50, 0, 50, 10);
	};
}

fn void column_only_placement_moves_to_next_row_when_behind() @test
{
	@pool()
	{
		GridItem[3] items = { grid_item::new(), grid_item::new().column(0), grid_item::new() };
		GridPlacement[3] p;
		Rect[3] r;
		glay(css_grid::new().columns({ track::repeat(3, track::px(50)) }), &items, sizes_of(3, { 10, 10 }), &r, &p);
		@expect_cell(p[0], 0, 0);
		@expect_cell(p[1], 0, 1);
		@expect_cell(p[2], 1, 1);
	};
}

fn void row_only_placement_is_placed_first() @test
{
	@pool()
	{
		GridItem[5] items = { grid_item::new().row(1), grid_item::new(), grid_item::new(), grid_item::new(), grid_item::new() };
		GridPlacement[5] p;
		Rect[5] r;
		glay(css_grid::new().columns({ track::repeat(3, track::px(50)) }), &items, sizes_of(5, { 10, 10 }), &r, &p);
		@expect_cell(p[0], 0, 1);
		@expect_cell(p[1], 0, 0);
		@expect_cell(p[2], 1, 0);
		@expect_cell(p[3], 2, 0);
		@expect_cell(p[4], 1, 1);
	};
}

fn void dense_fills_holes() @test
{
	@pool()
	{
		GridItem[3] items = { grid_item::new().span_columns(2), grid_item::new().span_columns(2), grid_item::new() };
		GridPlacement[3] p;
		Rect[3] r;
		Track[1] cols = { track::repeat(3, track::px(50)) };
		glay(css_grid::new().columns(&cols), &items, sizes_of(3, { 10, 10 }), &r, &p);
		@expect_cell(p[0], 0, 0);
		@expect_cell(p[1], 0, 1);
		@expect_cell(p[2], 2, 1);
		glay(css_grid::new().columns(&cols).dense(), &items, sizes_of(3, { 10, 10 }), &r, &p);
		@expect_cell(p[2], 2, 0);
		@expect_rect(r[2], 100, 0, 50, 10);
	};
}

fn void auto_flow_column() @test
{
	@pool()
	{
		GridPlacement[3] p;
		Rect[3] r;
		Vec2 size = glay(css_grid::new().rows({ track::repeat(2, track::px(20)) }).auto_flow(COLUMN).justify_content(START), autos(3), sizes_of(3, { 30, 5 }), &r, &p);
		@expect_cell(p[0], 0, 0);
		@expect_cell(p[1], 0, 1);
		@expect_cell(p[2], 1, 0);
		@expect_rect(r[1], 0, 20, 30, 20);
		@expect_rect(r[2], 30, 0, 30, 20);
		assert(size == (Vec2){ 300, 40 }, "%s", size);
	};
}

fn void implicit_rows_use_auto_rows() @test
{
	@pool()
	{
		Rect[3] r;
		Vec2 size = glay(css_grid::new().columns({ track::fr(1) }).rows({ track::px(20) }).auto_rows(track::px(40)), autos(3), sizes_of(3, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 0, 300, 20);
		@expect_rect(r[1], 0, 20, 300, 40);
		@expect_rect(r[2], 0, 60, 300, 40);
		assert(size == (Vec2){ 300, 100 }, "%s", size);
	};
}

fn void implicit_columns_from_explicit_placement() @test
{
	@pool()
	{
		GridItem[2] items = { grid_item::new(), grid_item::at(2, 0) };
		Rect[2] r;
		Vec2 size = glay(css_grid::new().columns({ track::px(50) }).auto_columns(track::px(30)).justify_content(START), &items, sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[1], 80, 0, 30, 10);
		assert(size.x == 300, "%s", size);
	};
}

fn void named_areas() @test
{
	@pool()
	{
		String[3] areas = { "head head", "nav  main", "foot foot" };
		GridItem[4] items = { grid_item::area("main"), grid_item::area("foot"), grid_item::area("nav"), grid_item::area("head") };
		Rect[4] r;
		Vec2 size = glay(css_grid::new().areas(&areas).columns({ track::px(100), track::fr(1) }), &items, sizes_of(4, { 10, 10 }), &r);
		@expect_rect(r[3], 0, 0, 300, 10);
		@expect_rect(r[2], 0, 10, 100, 10);
		@expect_rect(r[0], 100, 10, 200, 10);
		@expect_rect(r[1], 0, 20, 300, 10);
		assert(size == (Vec2){ 300, 30 }, "%s", size);
	};
}

fn void named_areas_with_dots_and_implicit_columns() @test
{
	@pool()
	{
		// two named columns, no column template: the areas make two implicit auto columns
		String[2] areas = { "a .", ". b" };
		GridItem[3] items = { grid_item::area("b"), grid_item::area("a"), grid_item::new() };
		GridPlacement[3] p;
		Rect[3] r;
		glay(css_grid::new().areas(&areas), &items, sizes_of(3, { 10, 10 }), &r, &p);
		@expect_cell(p[0], 1, 1);
		@expect_cell(p[1], 0, 0);
		@expect_cell(p[2], 1, 0);
	};
}

// ---------------------------------------------------------------------------
// Alignment

fn void justify_and_align_items() @test
{
	@pool()
	{
		Vec2[2] sizes = { { 40, 10 }, { 20, 30 } };
		Track[2] cols = { track::px(100), track::px(100) };
		Rect[2] r;
		glay(css_grid::new().columns(&cols).justify_items(START).align_items(END), autos(2), &sizes, &r);
		@expect_rect(r[0], 0, 20, 40, 10);
		@expect_rect(r[1], 100, 0, 20, 30);
		glay(css_grid::new().columns(&cols).justify_items(CENTER).align_items(CENTER), autos(2), &sizes, &r);
		@expect_rect(r[0], 30, 10, 40, 10);
		glay(css_grid::new().columns(&cols).justify_items(END).align_items(START), autos(2), &sizes, &r);
		@expect_rect(r[0], 60, 0, 40, 10);
		glay(css_grid::new().columns(&cols), autos(2), &sizes, &r);
		@expect_rect(r[0], 0, 0, 100, 30);
	};
}

fn void justify_and_align_self() @test
{
	@pool()
	{
		Vec2[2] sizes = { { 40, 10 }, { 20, 30 } };
		GridItem[2] items = { grid_item::new().justify_self(CENTER).align_self(STRETCH), grid_item::new().justify_self(END) };
		Rect[2] r;
		glay(css_grid::new().columns({ track::px(100), track::px(100) }).align_items(START), &items, &sizes, &r);
		@expect_rect(r[0], 30, 0, 40, 30);
		@expect_rect(r[1], 180, 0, 20, 30);
	};
}

fn void non_stretched_item_fits_its_area() @test
{
	@pool()
	{
		Rect[1] r;
		glay(css_grid::new().columns({ track::px(100) }).justify_items(START), autos(1), sizes_of(1, { 150, 10 }), &r);
		@expect_rect(r[0], 0, 0, 100, 10);
	};
}

fn void align_content_with_fixed_height() @test
{
	@pool()
	{
		Track[2] rows = { track::px(20), track::px(20) };
		Rect[2] r;
		glay(css_grid::new().rows(&rows).height(100).align_content(CENTER), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 30, 300, 20);
		@expect_rect(r[1], 0, 50, 300, 20);
		glay(css_grid::new().rows(&rows).height(100).align_content(SPACE_BETWEEN), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[1], 0, 80, 300, 20);
		glay(css_grid::new().rows(&rows).height(100).align_content(END), autos(2), sizes_of(2, { 10, 10 }), &r);
		@expect_rect(r[0], 0, 60, 300, 20);
	};
}

// ---------------------------------------------------------------------------
// Robustness

fn void zero_items() @test
{
	@pool()
	{
		Rect[1] r;
		Vec2 size = css_grid::new().columns({ track::px(100), track::fr(1) }).compute_layout({}, {}, AVAIL, { 4, 4 }, &r);
		assert(size == (Vec2){ 300, 0 }, "%s", size);
		size = css_grid::new().rows({ track::px(50) }).compute_layout({}, {}, AVAIL, { 4, 4 }, &r);
		assert(size == (Vec2){ 300, 50 }, "%s", size);
		size = css_grid::new().compute_layout({}, {}, { float::inf, float::inf }, { 4, 4 }, &r);
		assert(size == (Vec2){ 0, 0 }, "%s", size);
	};
}

fn void huge_item_count() @test
{
	@pool()
	{
		sz n = 5000;
		Rect[] r = alloc::new_array(tmem, Rect, n);
		Vec2 size = glay(css_grid::new().columns({ track::repeat(10, track::fr(1)) }), autos(n), sizes_of(n, { 10, 10 }), r, avail: { 1000, float::inf });
		assert(size == (Vec2){ 1000, 5000 }, "%s", size);
		@expect_rect(r[n - 1], 900, 4990, 100, 10);
		assert(all_finite(r));
	};
}

fn void nan_and_infinite_inputs_give_finite_output() @test
{
	@pool()
	{
		float nan = float::nan;
		float inf = float::inf;
		Track[5] cols = { track::px(nan), track::fr(nan), track::percent(nan), track::fr(inf), track::minmax(track::px(inf), track::auto()) };
		GridItem[4] items = { grid_item::new().span_columns(3), grid_item::new(), grid_item::new().span_rows(2), grid_item::at(4, 1) };
		LayoutMeasure[4] ms = { { { nan, nan }, { nan, 0 } }, { { inf, 5 }, { 0, 0 } }, { { 10, inf }, { 0, 0 } }, { { -5, -5 }, { 0, 0 } } };
		Rect[4] r;
		foreach (avail : (Vec2[]){ { 300, inf }, { nan, nan }, { inf, inf }, { 0, 0 } })
		{
			foreach (j : (JustifyContent[]){ STRETCH, CENTER, SPACE_AROUND, SPACE_EVENLY })
			{
				Vec2 size = css_grid::new().columns(&cols).justify_content(j).align_content(j).compute_layout(&items, &ms, avail, { nan, inf }, &r);
				assert(size.is_finite(), "%s", size);
				assert(all_finite(&r), "%s %s", avail, j);
			}
		}
	};
}

// ---------------------------------------------------------------------------
// The Ui side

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

fn FullOutput Harness.frame(&self, ContextFn run_ui, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	return out;
}

struct GridScene
{
	int count;
	bool in_scroll_area;
	Rect container;
	Rect[8] rects;
	GridPlacement[8] placements;
	int passes;
}

fn void GridScene.show_grid(&self, Ui* ui)
{
	self.container = css_grid::new().columns({ track::px(100), track::fr(1) }).gap(0).show(ui, fn (GridUi* g, void* user) {
		GridScene* s = user;
		for (int i = 0; i < s.count; i++)
		{
			GridItem item = i == 2 ? grid_item::new().span_columns(2) : grid_item::new();
			s.rects[i] = g.add_ui(item, fn (Ui* ui, void* user) { ui.allocate_space({ 50, 20 }); }).response.rect;
			s.placements[i] = g.placement(i) ?? (GridPlacement){ 99, 0, 99, 0 };
		}
	}, self).response.rect;
}

fn void GridScene.run(&self, Harness* h)
{
	self.passes = 0;
	h.frame(fn (Context* ctx, void* user) {
		GridScene* s = user;
		s.passes++;
		panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
			GridScene* s = user;
			if (s.in_scroll_area)
			{
				scroll_area::vertical().show(ui, fn (Ui* ui, void* user) { ((GridScene*)user).show_grid(ui); }, s);
			}
			else
			{
				s.show_grid(ui);
			}
		}, s);
	}, self);
}

fn Rect GridScene.rel(&self, int i) => self.rects[i].translate(-self.container.min.to_vec2());

fn void ui_grid_lays_out_and_settles() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		GridScene s = { .count = 4 };
		s.run(&h);
		assert(s.passes >= 2, "a discard pass measured the new items (%d)", s.passes);
		@expect_rect(s.rel(0), 0, 0, 100, 20);
		@expect_rect(s.rel(1), 100, 0, 700, 20);
		@expect_rect(s.rel(2), 0, 20, 800, 20);
		@expect_rect(s.rel(3), 0, 40, 100, 20);
		@expect_cell(s.placements[2], 0, 1);
		@expect_cell(s.placements[3], 0, 2);
		assert(near(s.container.width(), 800) && near(s.container.height(), 60), "%s", s.container);
		s.run(&h);
		assert(s.passes == 1, "stable: no new pass (%d)", s.passes);
		s.count = 2;
		s.run(&h);
		assert(near(s.container.height(), 20), "%s", s.container);
	};
}

fn void ui_grid_inside_scroll_area() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		GridScene s = { .count = 4, .in_scroll_area = true };
		s.run(&h);
		s.run(&h);
		assert(s.container.is_finite() && near(s.container.height(), 60), "%s", s.container);
		foreach (r : s.rects[:4]) assert(r.is_finite(), "%s", r);
	};
}

fn void ui_grid_zero_children() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		GridScene s = { .count = 0 };
		s.run(&h);
		assert(s.passes == 1 && near(s.container.height(), 0), "%s", s.container);
	};
}

struct CardTest
{
	Rect[6] cards;
	Rect button;
	Rect grid;
}

fn void ui_responsive_cards_and_buttons() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CardTest t;
		for (int frame = 0; frame < 3; frame++)
		{
			h.frame(fn (Context* ctx, void* user) {
				panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
					CardTest* t = user;
					Track[1] cols = { track::auto_fill(track::minmax(track::px(200), track::fr(1))) };
					t.grid = css_grid::new().columns(&cols).gap(0).show(ui, fn (GridUi* g, void* user) {
						CardTest* t = user;
						t.button = g.add(grid_item::new().span_columns(4), &&button::new("Wide button")).rect;
						for (int i = 0; i < 6; i++)
						{
							t.cards[i] = g.add_ui(grid_item::new(), fn (Ui* ui, void* user) {
								frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("Card"); ui.separator(); });
							}).response.rect;
						}
					}, t).response.rect;
				}, user);
			}, &t);
		}
		assert(near(t.button.width(), 800) && near(t.button.min.x, 0), "the button fills its 4 columns: %s", t.button);
		@expect_rect(t.cards[0].translate({ 0, -t.cards[0].min.y }), 0, 0, 200, t.cards[0].height());
		assert(near(t.cards[3].min.x, 600) && near(t.cards[4].min.x, 0), "4 columns: %s %s", t.cards[3], t.cards[4]);
		assert(t.cards[4].min.y >= t.cards[0].max.y, "the fifth card wraps");
		assert(t.grid.is_finite());
	};
}
