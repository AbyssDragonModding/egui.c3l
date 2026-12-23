<*
 Tests of the egui_dock dock-area internals: `utils.rs`, `AllowedSplits`, the drag-and-drop destination resolution
 for both `OverlayType`s, the separator math and the dock area `State`. Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_dock/**' tests/egui_dock_dnd_test.c3
*>
module egui_dock_dnd_test;
import egui_dock, egui, emath, epaint, ecolor, std::io, std::math @norecurse;

// ----------------------------------------------------------------------------
// utils.rs

fn void utils_map_to_pixel() @test
{
	assert(egui_dock::map_to_pixel(1.3f, 2.0f, &egui_dock::floor_f32) == 1.0f);
	assert(egui_dock::map_to_pixel(1.3f, 2.0f, &egui_dock::ceil_f32) == 1.5f);
	assert(egui_dock::map_to_pixel(1.3f, 2.0f, &egui_dock::round_f32) == 1.5f);
	assert(egui_dock::map_to_pixel(1.2f, 2.0f, &egui_dock::round_f32) == 1.0f);
	Pos2 p = egui_dock::map_to_pixel_pos({ 0.4f, 2.6f }, 1.0f, &egui_dock::floor_f32);
	assert(p == (Pos2){ 0.0f, 2.0f });
}

fn void utils_expand_to_pixel() @test
{
	Rect r = egui_dock::expand_to_pixel({ { 0.3f, 1.6f }, { 10.2f, 20.7f } }, 1.0f);
	assert(r.min == (Pos2){ 0.0f, 1.0f });
	assert(r.max == (Pos2){ 11.0f, 21.0f });
	r = egui_dock::expand_to_pixel({ { 0.3f, 1.6f }, { 10.2f, 20.7f } }, 2.0f);
	assert(r.min == (Pos2){ 0.0f, 1.5f });
	assert(r.max == (Pos2){ 10.5f, 21.0f });
}

fn void utils_rect_set_size_centered() @test
{
	Rect r = { { 0.0f, 0.0f }, { 10.0f, 20.0f } };
	egui_dock::rect_set_size_centered(&r, { 4.0f, 6.0f });
	assert(r.min == (Pos2){ 3.0f, 7.0f });
	assert(r.max == (Pos2){ 7.0f, 13.0f });
}

fn void utils_rect_stroke_box() @test
{
	Rect r = egui_dock::rect_stroke_box({ { 0.0f, 0.0f }, { 10.0f, 10.0f } }, 1.0f);
	assert(r.min == (Pos2){ 1.0f, 1.0f });
	assert(r.max == (Pos2){ 9.0f, 9.0f });
	r = egui_dock::rect_stroke_box({ { 0.0f, 0.0f }, { 10.0f, 10.0f } }, 3.0f);
	assert(r.min == (Pos2){ 2.0f, 2.0f });
}

fn void utils_fade_dock_style() @test
{
	egui_dock::Style style = egui_dock::style::default_();
	egui_dock::Style faded = style;
	egui_dock::fade_dock_style(&faded, 0.5f);
	assert(faded.separator.color_dragged == style.separator.color_dragged.linear_multiply(0.5f));
	assert(faded.separator.color_dragged != style.separator.color_dragged);
	assert(faded.tab.active.bg_fill == style.tab.active.bg_fill.linear_multiply(0.5f));
	assert(faded.tab_bar.bg_fill == style.tab_bar.bg_fill.linear_multiply(0.5f));
	assert(faded.buttons.close_tab_color == style.buttons.close_tab_color.linear_multiply(0.5f));
	// Untouched by Rust's fade:
	assert(faded.buttons.close_all_tabs_color == style.buttons.close_all_tabs_color);
}

fn void utils_fade_visuals() @test
{
	Visuals v = egui::visuals::dark();
	Visuals faded = v;
	egui_dock::fade_visuals(&faded, 0.25f);
	assert(faded.window_fill == v.window_fill.linear_multiply(0.25f));
	// Rust fades the panel fill from the already faded window fill.
	assert(faded.panel_fill == faded.window_fill.linear_multiply(0.25f));
	assert(faded.widgets.hovered.bg_fill == v.widgets.hovered.bg_fill.linear_multiply(0.25f));
}

// ----------------------------------------------------------------------------
// allowed_splits.rs

fn void allowed_splits_bitand() @test
{
	AllowedSplits def;
	assert(def == ALL);
	assert(egui_dock::allowed_splits::default_() == ALL);
	AllowedSplits all = ALL;
	AllowedSplits lr = LEFT_RIGHT_ONLY;
	AllowedSplits tb = TOP_BOTTOM_ONLY;
	AllowedSplits none = NONE;
	assert((all & all) == ALL);
	assert((all & lr) == LEFT_RIGHT_ONLY);
	assert((tb & all) == TOP_BOTTOM_ONLY);
	assert((tb & lr) == NONE);
	assert((all & none) == NONE);
	assert(all.bits == 0b11 && lr.bits == 0b10 && tb.bits == 0b01 && none.bits == 0);
}

// ----------------------------------------------------------------------------
// drag_and_drop.rs: TreeComponent

fn void tree_component_destinations() @test
{
	TreeComponent s = tree_component::surface(3);
	TabDestination d = s.as_tab_destination();
	assert(d.kind == EMPTY_SURFACE && d.surface == 3);
	assert(s.is_surface() && s.surface_address() == 3 && !s.node_address().has_node);

	TreeComponent n = tree_component::node(node_path::new(1, 4));
	d = n.as_tab_destination();
	assert(d.kind == NODE && d.node == node_path::new(1, 4) && d.insert.kind == APPEND);
	assert(n.surface_address() == 1 && n.node_address().has_node && n.node_address().node == 4);

	TreeComponent t = tree_component::tab(tab_path::new(2, 5, 1));
	d = t.as_tab_destination();
	assert(d.kind == NODE && d.node == node_path::new(2, 5) && d.insert.kind == INSERT && d.insert.index == 1);
	assert(!t.is_surface() && t.surface_address() == 2 && t.node_address().node == 5);
}

// ----------------------------------------------------------------------------
// drag_and_drop.rs: OverlayType.HIGHLIGHTED_AREAS math

const Rect LEAF = { { 0.0f, 0.0f }, { 400.0f, 400.0f } };

fn void check_insertion(AllowedSplits splits, bool windows, Pos2 pointer, bool expect_insert, TabInsertKind kind = APPEND,
	Split split = LEFT)
{
	egui_dock::Style style = egui_dock::style::default_();
	bool has;
	TabInsert insert;
	Rect overlay;
	egui_dock::traditional_insertion(LEAF, pointer, &style, splits, windows, &has, &insert, &overlay);
	assert(has == expect_insert, "insertion at %s", pointer);
	if (!has) return;
	assert(insert.kind == kind, "kind at %s", pointer);
	if (kind == SPLIT) assert(insert.split == split, "split at %s: %s", pointer, insert.split);
}

fn void traditional_center_appends() @test
{
	check_insertion(ALL, true, { 200.0f, 200.0f }, true, APPEND);
	check_insertion(ALL, true, { 160.0f, 240.0f }, true, APPEND);
}

fn void traditional_window_ring() @test
{
	// Between the center (25%) and the window coverage (50%): a new window, or append if windows are not allowed.
	check_insertion(ALL, true, { 120.0f, 200.0f }, false);
	check_insertion(ALL, false, { 120.0f, 200.0f }, true, APPEND);
}

fn void traditional_edges_split() @test
{
	check_insertion(ALL, true, { 390.0f, 200.0f }, true, SPLIT, RIGHT);
	check_insertion(ALL, true, { 10.0f, 200.0f }, true, SPLIT, LEFT);
	check_insertion(ALL, true, { 200.0f, 10.0f }, true, SPLIT, ABOVE);
	check_insertion(ALL, true, { 200.0f, 390.0f }, true, SPLIT, BELOW);
	// Diagonal quadrants: closer to the right edge than to the top.
	check_insertion(ALL, true, { 395.0f, 20.0f }, true, SPLIT, RIGHT);
	check_insertion(ALL, true, { 20.0f, 395.0f }, true, SPLIT, BELOW);
}

fn void traditional_restricted_splits() @test
{
	check_insertion(LEFT_RIGHT_ONLY, true, { 390.0f, 200.0f }, true, SPLIT, RIGHT);
	check_insertion(LEFT_RIGHT_ONLY, true, { 200.0f, 10.0f }, false);
	check_insertion(LEFT_RIGHT_ONLY, false, { 200.0f, 10.0f }, true, APPEND);
	// Only the x offset counts, so a top-right pointer splits right.
	check_insertion(LEFT_RIGHT_ONLY, true, { 390.0f, 10.0f }, true, SPLIT, RIGHT);
	check_insertion(TOP_BOTTOM_ONLY, true, { 200.0f, 390.0f }, true, SPLIT, BELOW);
	check_insertion(TOP_BOTTOM_ONLY, true, { 390.0f, 200.0f }, false);
	check_insertion(NONE, true, { 390.0f, 200.0f }, false);
	check_insertion(NONE, false, { 390.0f, 200.0f }, true, APPEND);
}

fn void traditional_central_refuses_append() @test
{
	// C3 extension: over the central node nothing appends; the middle makes a window, or nothing.
	egui_dock::Style style = egui_dock::style::default_();
	bool has;
	TabInsert insert;
	Rect overlay;
	foreach (windows : (bool[]){ true, false })
	{
		egui_dock::traditional_insertion(LEAF, { 200, 200 }, &style, ALL, windows, &has, &insert, &overlay, false);
		assert(!has, "the middle of the central node takes no tab");
		egui_dock::traditional_insertion(LEAF, { 120, 200 }, &style, ALL, windows, &has, &insert, &overlay, false);
		assert(!has, "nor does the window ring");
		egui_dock::traditional_insertion(LEAF, { 390, 200 }, &style, ALL, windows, &has, &insert, &overlay, false);
		assert(has && insert.kind == SPLIT && insert.split == RIGHT, "its edges split it");
		egui_dock::traditional_insertion(LEAF, { 390, 200 }, &style, NONE, windows, &has, &insert, &overlay, false);
		assert(!has, "without splits there is nothing to do");
	}
}

// ----------------------------------------------------------------------------
// drag_and_drop.rs: resolving inside a frame (both overlay types)

struct ResolveCase
{
	DragDropState dnd;
	bool icons;
	AllowedSplits splits;
	bool windows;
	bool has_result;
	TabDestination result;
	bool locked;
}

fn DragDropState make_dnd(Pos2 pointer, TreeComponent dst = tree_component::node(node_path::new(0, 0)))
{
	return {
		.hover = { .rect = LEAF, .dst = dst },
		.drag = { .src = tree_component::tab(tab_path::new(0, 1, 0)), .rect = { { 0, 0 }, { 100, 150 } } },
		.pointer = pointer,
	};
}

fn void run_resolve(ResolveCase* c)
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	input.screen_rect = { { 0, 0 }, { 800, 600 } };
	FullOutput output = ctx.run_ui(&input, fn (Ui* ui, void* user) {
		ResolveCase* c = user;
		egui_dock::Style style = egui_dock::style::default_();
		Rect bounds = { { 0, 0 }, { 800, 600 } };
		TabDestination? d = c.icons
			? c.dnd.resolve_icon_based(ui, &style, c.splits, c.windows, bounds)
			: c.dnd.resolve_traditional(ui, &style, c.splits, c.windows, bounds);
		c.has_result = @ok(d);
		if (try dest = d) c.result = dest;
		c.locked = c.dnd.is_locked(&style, ui.ctx);
	}, c);
	output.drop_without_applying_deltas();
}

fn void resolve_traditional_split_right() @test
{
	@pool()
	{
		ResolveCase c = { .dnd = make_dnd({ 390, 200 }), .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == NODE && c.result.insert.kind == SPLIT && c.result.insert.split == RIGHT);
		assert(c.result.node == node_path::new(0, 0));
		assert(c.locked, "a traditional resolve soft-locks");
	};
}

fn void resolve_traditional_window() @test
{
	@pool()
	{
		ResolveCase c = { .dnd = make_dnd({ 120, 200 }), .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == WINDOW);
		assert(c.result.window_rect.min == (Pos2){ 120, 200 } && c.result.window_rect.size() == (Vec2){ 100, 150 });

		c = { .dnd = make_dnd({ 120, 200 }), .splits = ALL, .windows = false };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == NODE && c.result.insert.kind == APPEND);
	};
}

fn void resolve_traditional_tab_bar() @test
{
	@pool()
	{
		// Over a tab title: insert before that tab, whatever the overlay type.
		ResolveCase c = { .dnd = make_dnd({ 30, 10 }, tree_component::tab(tab_path::new(0, 2, 1))), .splits = NONE };
		c.dnd.hover.has_tab = true;
		c.dnd.hover.tab = { { 0, 0 }, { 60, 24 } };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == NODE && c.result.node == node_path::new(0, 2));
		assert(c.result.insert.kind == INSERT && c.result.insert.index == 1);

		// Over the empty part of a tab bar: append.
		c = { .dnd = make_dnd({ 300, 10 }, tree_component::node(node_path::new(0, 2))), .splits = NONE };
		c.dnd.hover.has_tab = true;
		c.dnd.hover.tab = { { 60, 0 }, { 400, 24 } };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == NODE && c.result.insert.kind == APPEND);
	};
}

fn void resolve_traditional_window_surface_disallowed() @test
{
	@pool()
	{
		ResolveCase c = { .dnd = make_dnd({ 390, 200 }, tree_component::node(node_path::new(1, 0))), .splits = ALL };
		run_resolve(&c);
		assert(!c.has_result, "no drops into windows when the tab is not allowed in windows");
	};
}

fn void resolve_traditional_empty_surface() @test
{
	@pool()
	{
		ResolveCase c = { .dnd = make_dnd({ 200, 200 }, tree_component::surface(0)), .splits = NONE };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == EMPTY_SURFACE && c.result.surface == 0);
	};
}

fn void resolve_icons() @test
{
	@pool()
	{
		// Hover rect 400x400: buttons of 100 points, 10 apart, around the center (200, 200).
		ResolveCase c = { .dnd = make_dnd({ 200, 200 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == NODE && c.result.insert.kind == APPEND);
		assert(c.locked, "hovering a button hard-locks");

		c = { .dnd = make_dnd({ 330, 200 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.insert.kind == SPLIT && c.result.insert.split == RIGHT);

		c = { .dnd = make_dnd({ 200, 90 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.insert.kind == SPLIT && c.result.insert.split == ABOVE);

		c = { .dnd = make_dnd({ 70, 200 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.insert.kind == SPLIT && c.result.insert.split == LEFT);

		c = { .dnd = make_dnd({ 200, 330 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.insert.kind == SPLIT && c.result.insert.split == BELOW);

		// Off the buttons: a new window, or nothing when windows are not allowed.
		c = { .dnd = make_dnd({ 30, 30 }), .icons = true, .splits = ALL, .windows = true };
		run_resolve(&c);
		assert(c.has_result && c.result.kind == WINDOW);
		c = { .dnd = make_dnd({ 30, 30 }), .icons = true, .splits = ALL, .windows = false };
		run_resolve(&c);
		assert(!c.has_result);

		// A split button that is not allowed is not shown.
		c = { .dnd = make_dnd({ 330, 200 }), .icons = true, .splits = TOP_BOTTOM_ONLY, .windows = false };
		run_resolve(&c);
		assert(!c.has_result);
	};
}

fn void resolve_central_node() @test
{
	@pool()
	{
		// C3 extension: over the central node there is no centre drop target, in either overlay type.
		foreach (icons : (bool[]){ true, false })
		{
			ResolveCase c = { .dnd = make_dnd({ 200, 200 }), .icons = icons, .splits = ALL, .windows = false };
			c.dnd.hover.central = true;
			run_resolve(&c);
			assert(!c.has_result, "no drop in the middle of the central node (icons: %s)", icons);

			c = { .dnd = make_dnd({ 200, 200 }), .icons = icons, .splits = ALL, .windows = true };
			c.dnd.hover.central = true;
			run_resolve(&c);
			assert(c.has_result && c.result.kind == WINDOW, "the middle makes a window when windows are allowed");

			c = { .dnd = make_dnd(icons ? (Pos2){ 330, 200 } : (Pos2){ 390, 200 }), .icons = icons, .splits = ALL, .windows = false };
			c.dnd.hover.central = true;
			run_resolve(&c);
			assert(c.has_result && c.result.kind == NODE && c.result.insert.kind == SPLIT && c.result.insert.split == RIGHT);
		}
	};
}

fn void constrain_rect_keeps_window_on_screen() @test
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		RawInput input;
		input.init(mem);
		defer input.free(mem);
		input.screen_rect = { { 0, 0 }, { 800, 600 } };
		Rect[2] out;
		FullOutput output = ctx.run_ui(&input, fn (Ui* ui, void* user) {
			Rect[2]* out = user;
			(*out)[0] = egui_dock::constrain_rect_to_area(ui, { { 750, 580 }, { 850, 680 } }, { { 0, 0 }, { 800, 600 } });
			(*out)[1] = egui_dock::constrain_rect_to_area(ui, { { -20, 10 }, { 80, 60 } }, { { 0, 0 }, { 800, 600 } });
		}, &out);
		output.drop_without_applying_deltas();
		assert(out[0].min == (Pos2){ 700, 500 } && out[0].size() == (Vec2){ 100, 100 });
		assert(out[1].min == (Pos2){ 0, 10 });
	};
}

// ----------------------------------------------------------------------------
// separator.rs

fn void separator_fraction_clamped() @test
{
	egui_dock::SeparatorStyle style = egui_dock::separator_style::default_(); // extra = 175
	SplitNode split = split_node::new({ { 0, 0 }, { 1000, 500 } }, 0.5f, false, 0);
	egui_dock::apply_separator_delta(&split, X, { 100, 0 }, &style);
	assert(math::abs(split.fraction - 0.6f) < 1e-6);
	egui_dock::apply_separator_delta(&split, X, { 1000, 0 }, &style);
	assert(math::abs(split.fraction - 0.825f) < 1e-6, "clamped to 1 - 175/1000");
	egui_dock::apply_separator_delta(&split, X, { -5000, 0 }, &style);
	assert(math::abs(split.fraction - 0.175f) < 1e-6, "clamped to 175/1000");
	// The Y axis uses the height (500): min = 0.35.
	split.fraction = 0.5f;
	egui_dock::apply_separator_delta(&split, Y, { 999, -100 }, &style);
	assert(math::abs(split.fraction - 0.35f) < 1e-6);
	// Too small to keep `extra` on both sides: the bounds swap to [25/200, 175/200].
	split = split_node::new({ { 0, 0 }, { 200, 200 } }, 0.05f, false, 0);
	egui_dock::apply_separator_delta(&split, X, { 0, 0 }, &style);
	assert(math::abs(split.fraction - 0.125f) < 1e-6);
	// Zero-sized: untouched.
	split = split_node::new({ { 0, 0 }, { 0, 0 } }, 0.3f, false, 0);
	egui_dock::apply_separator_delta(&split, X, { 50, 0 }, &style);
	assert(split.fraction == 0.3f);
}

fn void separator_junctions() @test
{
	@pool()
	{
		// A vertical separator at x = 100 (left/right split of the root) and a horizontal one at y = 50 in its
		// right child, starting at x = 100: they meet in a T.
		SeparatorHandle[3] handles = {
			{ node_path::new(0, 0), X, { { 99.5, 0 }, { 100.5, 200 } }, { { 98.5, 0 }, { 101.5, 200 } } },
			{ node_path::new(0, 2), Y, { { 100, 49.5 }, { 300, 50.5 } }, { { 100, 48.5 }, { 300, 51.5 } } },
			{ node_path::new(0, 1), Y, { { 0, 149.5 }, { 50, 150.5 } }, { { 0, 148.5 }, { 50, 151.5 } } },
		};
		SeparatorJunction[] js = egui_dock::find_junctions(&handles, 8.0f);
		assert(js.len == 1, "only the T is a junction: %d", js.len);
	};
}

fn void separator_junction_merge() @test
{
	@pool()
	{
		// Two horizontal separators close together, both crossing the vertical one: merged into one junction.
		SeparatorHandle[3] handles = {
			{ node_path::new(0, 0), X, { { 99.5, 0 }, { 100.5, 200 } }, { { 98.5, 0 }, { 101.5, 200 } } },
			{ node_path::new(0, 1), Y, { { 0, 49.5 }, { 100, 50.5 } }, { { 0, 48.5 }, { 100, 51.5 } } },
			{ node_path::new(0, 2), Y, { { 100, 52.5 }, { 300, 53.5 } }, { { 100, 51.6 }, { 300, 54.5 } } },
		};
		SeparatorJunction[] js = egui_dock::find_junctions(&handles, 8.0f);
		assert(js.len == 1);
		assert(js[0].members.len() == 3);
		assert(js[0].members[0] == 0 && js[0].members[1] == 1 && js[0].members[2] == 2);
		Rect r = egui_dock::junction_rect(&handles, js[0].members.array_view());
		assert(r.min.y == 48.5f && r.max.y == 54.5f);

		// Without merging, two junctions.
		js = egui_dock::find_junctions(&handles, 0.0f);
		assert(js.len == 2);
	};
}

fn void separator_frozen_members() @test
{
	@pool()
	{
		SeparatorHandle[2] handles = {
			{ node_path::new(0, 0), X, {}, {} },
			{ node_path::new(0, 2), Y, {}, {} },
		};
		State state;
		assert(@catch(egui_dock::junction_frozen_members(&state, 0, &handles)));
		state.has_dragged_junction = true;
		state.dragged_junction.push({ node_path::new(0, 2), Y });
		state.dragged_junction.push({ node_path::new(0, 0), X });
		usz[] m = egui_dock::junction_frozen_members(&state, 0, &handles)!!;
		assert(m.len == 2 && m[0] == 1 && m[1] == 0);
		// Another surface: none.
		assert(@catch(egui_dock::junction_frozen_members(&state, 1, &handles)));
		assert(state.has_dragged_junction);
		// A member is gone: forgotten.
		state.dragged_junction.push({ node_path::new(0, 6), X });
		assert(@catch(egui_dock::junction_frozen_members(&state, 0, &handles)));
		assert(!state.has_dragged_junction);
	};
}

// ----------------------------------------------------------------------------
// state.rs / tab_removal.rs

fn void state_load_store() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Id id = egui::id::new("dock");
	State s = egui_dock::state::load(&ctx, id);
	assert(!s.has_dnd && !s.has_drag_start && !s.has_window_fade);
	s.has_last_hover_pos = true;
	s.last_hover_pos = { 3, 4 };
	s.has_dnd = true;
	s.dnd = make_dnd({ 1, 2 });
	s.store(&ctx, id);
	State t = egui_dock::state::load(&ctx, id);
	assert(t.has_last_hover_pos && t.last_hover_pos == (Pos2){ 3, 4 });
	assert(t.has_dnd && t.dnd.pointer == (Pos2){ 1, 2 });
	t.reset_drag();
	assert(!t.has_dnd && t.has_last_hover_pos);
}

fn void tab_removal_variants() @test
{
	TabRemoval r = tab_removal::tab(tab_path::new(0, 1, 2), true);
	assert(r.kind == TAB && r.tab == tab_path::new(0, 1, 2) && r.forced);
	r = tab_removal::node(node_path::new(1, 3));
	assert(r.kind == NODE && r.node == node_path::new(1, 3));
	r = tab_removal::window(2);
	assert(r.kind == WINDOW && r.window == 2);
}

// ----------------------------------------------------------------------------
// Headless interaction: a `DockArea` over the whole 800x600 screen, driven by pointer events.

struct IntViewer (TabViewer{int})
{
	bool in_windows;
}

fn Id IntViewer.id(&self, int* tab) @dynamic => egui::id::new("tab").with_int((ulong)*tab);

fn WidgetText IntViewer.title(&self, int* tab) @dynamic
{
	switch (*tab)
	{
		case 0: return widget_text::from_str("Zero");
		case 1: return widget_text::from_str("One");
		case 2: return widget_text::from_str("Two");
		default: return widget_text::from_str("Other");
	}
}

fn void IntViewer.ui(&self, Ui* ui, int* tab) @dynamic => ui.label("body");

fn bool IntViewer.allowed_in_windows(&self, int* tab) @dynamic => self.in_windows;

struct Sim
{
	Context ctx;
	double time;
	DockState{int}* dock;
	egui_dock::Style style;
	IntViewer viewer;
	<* Show with `DockArea.central_pass_through`. *>
	bool central;
	<* Show with `DockArea.window_drag_docks`. *>
	bool window_drag;
}

fn void Sim.init(&self, DockState{int}* dock, OverlayType overlay)
{
	self.ctx.init();
	self.dock = dock;
	self.style = egui_dock::style::default_();
	self.style.overlay.overlay_type = overlay;
	self.viewer.in_windows = true;
}

fn void Sim.free(&self) => self.ctx.free();

fn void Sim.frame(&self, Event[] events = {})
{
	RawInput input;
	input.init(mem);
	defer input.free(mem);
	input.screen_rect = { { 0, 0 }, { 800, 600 } };
	input.time = self.time;
	// Long frames, so the drop-target locks (`max_preference_time`, 0.3 s) expire between frames.
	self.time += 0.5;
	foreach (e : events) input.events.push(e);
	FullOutput output = self.ctx.run_ui(&input, fn (Ui* ui, void* user) {
		Sim* sim = user;
		dock_area::new{int}(sim.dock).style(sim.style).central_pass_through(sim.central)
			.window_drag_docks(sim.window_drag).show_inside(ui, &sim.viewer);
	}, self);
	output.drop_without_applying_deltas();
}

fn void Sim.drag(&self, Pos2 from, Pos2 to, usz steps = 6)
{
	self.frame({ event::pointer_moved(from) });
	self.frame({ event::pointer_moved(from), event::pointer_button(from, PRIMARY, true, egui::MODIFIERS_NONE) });
	for (usz i = 1; i <= steps; i++)
	{
		Pos2 p = from + (to - from) * ((float)i / (float)steps);
		self.frame({ event::pointer_moved(p) });
	}
	self.frame({ event::pointer_moved(to) });
	self.frame({ event::pointer_button(to, PRIMARY, false, egui::MODIFIERS_NONE) });
	self.frame();
}

fn void drag_tab_to_leaf_edge_splits() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
		defer dock.free();
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		defer sim.free();
		sim.frame();
		Rect leaf = dock.main_surface().node_at(0).rect()!!;
		// Tab "Zero" is the first tab of the tab bar (after the 24-point collapse button); drop it near the right edge
		// of the body.
		sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, { leaf.max.x - 10, leaf.center().y });
		Tree{int}* tree = dock.main_surface();
		assert(tree.node_at(0).kind == HORIZONTAL, "the root is now split left/right: %s", tree.node_at(0).kind);
		assert(tree.node_at(1).iter_tabs().len == 1 && tree.node_at(1).iter_tabs()[0] == 1);
		assert(tree.node_at(2).iter_tabs().len == 1 && tree.node_at(2).iter_tabs()[0] == 0);
	};
}

fn void drag_tab_to_split_icon_splits() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
		defer dock.free();
		Sim sim;
		sim.init(&dock, WIDGETS);
		defer sim.free();
		sim.frame();
		Rect leaf = dock.main_surface().node_at(0).rect()!!;
		// The "below" button sits one button (at most 100) plus spacing (10) under the center of the hovered rect.
		Rect hovered = dock.main_surface().node_at(0).leaf_.viewport;
		Pos2 below = hovered.center() + (Vec2){ 0, 110 };
		sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, below);
		Tree{int}* tree = dock.main_surface();
		assert(tree.node_at(0).kind == VERTICAL, "the root is now split top/bottom: %s", tree.node_at(0).kind);
		assert(tree.node_at(2).iter_tabs().len == 1 && tree.node_at(2).iter_tabs()[0] == 0);
	};
}

fn void drag_tab_onto_tab_bar_inserts() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		dock.main_surface().split_right(0, 0.5, { 1, 2 });
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		defer sim.free();
		sim.frame();
		Rect left = dock.main_surface().node_at(1).rect()!!;
		Rect right = dock.main_surface().node_at(2).rect()!!;
		// Drop "Zero" on the empty end of the right leaf's tab bar: appended there; the left leaf goes away.
		sim.drag({ left.min.x + 40, left.min.y + 10 }, { right.max.x - 20, right.min.y + 10 });
		Tree{int}* tree = dock.main_surface();
		assert(tree.node_at(0).is_leaf(), "the emptied leaf is removed: %s", tree.node_at(0).kind);
		int[] tabs = tree.node_at(0).iter_tabs();
		assert(tabs.len == 3 && tabs[0] == 1 && tabs[1] == 2 && tabs[2] == 0, "%s", tabs);
	};
}

fn void drag_tab_onto_tab_title_inserts_before_it() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		dock.main_surface().split_right(0, 0.5, { 1, 2 });
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		defer sim.free();
		sim.frame();
		Rect left = dock.main_surface().node_at(1).rect()!!;
		Rect right = dock.main_surface().node_at(2).rect()!!;
		// Drop "Zero" on the title of "One", the first tab of the right leaf.
		sim.drag({ left.min.x + 40, left.min.y + 10 }, { right.min.x + 40, right.min.y + 10 });
		int[] tabs = dock.main_surface().node_at(0).iter_tabs();
		assert(tabs.len == 3 && tabs[0] == 0 && tabs[1] == 1 && tabs[2] == 2, "%s", tabs);
	};
}

fn void drag_tab_out_makes_window() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
		defer dock.free();
		Sim sim;
		sim.init(&dock, WIDGETS);
		defer sim.free();
		sim.frame();
		Rect leaf = dock.main_surface().node_at(0).rect()!!;
		// Away from the drop buttons: a new floating window.
		sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, { leaf.min.x + 40, leaf.max.y - 40 });
		assert(dock.valid_surface_indices().len == 2, "a window surface was added");
		assert(dock.main_surface().node_at(0).iter_tabs().len == 1 && dock.main_surface().node_at(0).iter_tabs()[0] == 1);
		Tree{int}* window = dock.tree_at(1);
		assert(window.node_at(0).iter_tabs().len == 1 && window.node_at(0).iter_tabs()[0] == 0);
		sim.frame(); // the window shows
	};
}

fn void drag_tab_out_not_allowed_in_windows() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0, 1 });
		defer dock.free();
		Sim sim;
		sim.init(&dock, WIDGETS);
		sim.viewer.in_windows = false;
		defer sim.free();
		sim.frame();
		Rect leaf = dock.main_surface().node_at(0).rect()!!;
		sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, { leaf.min.x + 40, leaf.max.y - 40 });
		assert(dock.valid_surface_indices().len == 1, "no window");
		assert(dock.main_surface().node_at(0).iter_tabs().len == 2);
	};
}

fn void drag_separator_changes_fraction() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		dock.main_surface().split_right(0, 0.5, { 1 });
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		defer sim.free();
		sim.frame();
		Node{int}* root = dock.main_surface().node_at(0);
		Rect rect = root.split_.rect;
		float x = rect.min.x + rect.width() * 0.5f;
		float y = rect.center().y;
		sim.drag({ x, y }, { x + 100, y });
		float expected = 0.5f + 100.0f / rect.width();
		assert(math::abs(root.split_.fraction - expected) < 0.01f, "fraction %f, expected %f", root.split_.fraction, expected);

		// Dragging far past the edge clamps at `SeparatorStyle.extra` (175) points from it.
		x = rect.min.x + rect.width() * root.split_.fraction;
		sim.drag({ x, y }, { 790, y });
		float max = 1.0f - 175.0f / rect.width();
		assert(math::abs(root.split_.fraction - max) < 0.01f, "fraction %f, expected %f", root.split_.fraction, max);

		// A double click resets it to 0.5.
		x = rect.min.x + rect.width() * root.split_.fraction;
		Pos2 p = { x, y };
		sim.frame({ event::pointer_moved(p) });
		sim.frame({ event::pointer_button(p, PRIMARY, true, egui::MODIFIERS_NONE), event::pointer_button(p, PRIMARY, false, egui::MODIFIERS_NONE),
			event::pointer_button(p, PRIMARY, true, egui::MODIFIERS_NONE), event::pointer_button(p, PRIMARY, false, egui::MODIFIERS_NONE) });
		sim.frame();
		assert(root.split_.fraction == 0.5f, "fraction %f after a double click", root.split_.fraction);
	};
}

// ----------------------------------------------------------------------------
// C3 extension: dropping tabs on the central node (`DockArea.central_pass_through`)

<* A dock with the tabs 0 and 1 in a leaf left of the central node (node 1), the central node on the right (node 2). *>
fn DockState{int} dock_with_central()
{
	DockState{int} dock = dock_state::new_with_central{int}(mem);
	dock.push_to_first_leaf(0);
	dock.push_to_first_leaf(1);
	return dock;
}

fn void drag_tab_to_central_edge_splits() @test
{
	// Both overlay types, with `central_pass_through` and in an ordinary `DockArea`.
	foreach (k : (int[]){ 0, 1, 2, 3 })
	{
		OverlayType overlay = k % 2 == 0 ? HIGHLIGHTED_AREAS : WIDGETS;
		@pool()
		{
			DockState{int} dock = dock_with_central();
			defer dock.free();
			Sim sim;
			sim.init(&dock, overlay);
			sim.central = k < 2;
			defer sim.free();
			sim.frame();
			Rect leaf = dock.main_surface().node_at(1).rect()!!;
			Rect central = dock.main_surface().node_at(2).rect()!!;
			assert(central.width() > leaf.width() * 2, "the central node keeps most of the space");
			// The right edge (traditional) or the right split button (icons) of the central node.
			float button = math::min(math::min((central.width() - 20.0f - 20.0f) / 3.0f, (central.height() - 20.0f - 20.0f) / 3.0f), 100.0f);
			Pos2 to = overlay == HIGHLIGHTED_AREAS ? (Pos2){ central.max.x - 10, central.center().y } : central.center() + (Vec2){ button + 10, 0 };
			sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, to);

			Tree{int}* tree = dock.main_surface();
			NodeIndex c = tree.central_node()!!;
			TabPath zero = dock.find_tab(0)!!;
			NodeIndex parent = c.parent()!!;
			assert(parent == 2 && c == parent.left() && zero.node == parent.right(), "%s: the central node was split", overlay);
			// The new leaf gets `CENTRAL_SPLIT_FRACTION`, or the separator's minimum size (`SeparatorStyle.extra`).
			float fraction = tree.node_at(parent).split_.fraction;
			float expected = math::min(1.0f - egui_dock::CENTRAL_SPLIT_FRACTION, 1.0f - sim.style.separator.extra / central.width());
			assert(tree.node_at(parent).kind == HORIZONTAL && math::abs(fraction - expected) < 0.01f, "fraction %f, expected %f", fraction, expected);
			assert(tree.node_at(c).tabs_count() == 0 && tree.node_at(1).iter_tabs() == (int[]){ 1 });
		};
	}
}

fn void drag_tab_to_central_middle_is_refused() @test
{
	foreach (overlay : (OverlayType[]){ HIGHLIGHTED_AREAS, WIDGETS })
	{
		@pool()
		{
			DockState{int} dock = dock_with_central();
			defer dock.free();
			Sim sim;
			sim.init(&dock, overlay);
			sim.central = true;
			sim.viewer.in_windows = false;
			defer sim.free();
			sim.frame();
			Rect leaf = dock.main_surface().node_at(1).rect()!!;
			Rect central = dock.main_surface().node_at(2).rect()!!;
			sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, central.center());
			Tree{int}* tree = dock.main_surface();
			assert(tree.is_central(2) && tree.node_at(2).tabs_count() == 0, "%s: no tab went into the central node", overlay);
			assert(tree.node_at(1).iter_tabs() == (int[]){ 0, 1 } && dock.valid_surface_indices().len == 1);

			// With windows allowed, the middle of the central node makes a floating window.
			sim.viewer.in_windows = true;
			sim.drag({ leaf.min.x + 40, leaf.min.y + 10 }, central.center());
			assert(tree.is_central(2) && tree.node_at(2).tabs_count() == 0);
			assert(dock.valid_surface_indices().len == 2 && !dock.find_tab(0)!!.surface.is_main(), "%s: tab 0 floats", overlay);
		};
	}
}

// ----------------------------------------------------------------------------
// C3 extension: docking a floating window by dragging it (`DockArea.window_drag_docks`)

<* The main surface holds tab 0; a window at (450, 300) holds tabs 1 and 2, tab 2 active. *>
fn SurfaceIndex window_beside_main(DockState{int}* dock)
{
	SurfaceIndex w = dock.add_window({ 1, 2 });
	dock.tree_at(w).node_at(0).leaf_.active = 1;
	dock.get_window_state_mut(w)!!.set_position({ 450, 300 }).set_size({ 300, 200 });
	return w;
}

<* A point on the empty part of the tab bar of the window `w` (left of the close-all button). *>
fn Pos2 window_tab_bar(DockState{int}* dock, SurfaceIndex w)
{
	Rect leaf = dock.tree_at(w).node_at(0).rect()!!;
	return { leaf.max.x - 60, leaf.min.y + 10 };
}

fn void drag_window_to_leaf_edge_splits_with_the_whole_leaf() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		SurfaceIndex w = window_beside_main(&dock);
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		sim.window_drag = true;
		defer sim.free();
		sim.frame();
		sim.frame();
		// Near the left edge of the main leaf (the whole screen).
		sim.drag(window_tab_bar(&dock, w), { 15, 300 });
		Tree{int}* tree = dock.main_surface();
		assert(tree.node_at(0).kind == HORIZONTAL, "the main leaf was split: %s", tree.node_at(0).kind);
		assert(tree.node_at(1).iter_tabs() == (int[]){ 1, 2 } && tree.node_at(1).leaf_.active == 1, "the whole window leaf, tab 2 still active");
		assert(tree.node_at(2).iter_tabs() == (int[]){ 0 });
		assert(dock.valid_surface_indices().len == 1, "the window is gone");
	};
}

fn void drag_window_onto_tab_bar_merges() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		SurfaceIndex w = window_beside_main(&dock);
		Sim sim;
		sim.init(&dock, WIDGETS);
		sim.window_drag = true;
		defer sim.free();
		sim.frame();
		sim.frame();
		// The empty part of the main leaf's tab bar.
		sim.drag(window_tab_bar(&dock, w), { 300, 10 });
		LeafNode{int}* leaf = &dock.main_surface().node_at(0).leaf_;
		assert(leaf.get_tabs() == (int[]){ 0, 1, 2 } && leaf.active == 2, "merged, tab 2 active: %d", leaf.active);
		assert(dock.valid_surface_indices().len == 1, "the window is gone");
	};
}

fn void drag_window_without_the_flag_only_moves_it() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		SurfaceIndex w = window_beside_main(&dock);
		Sim sim;
		sim.init(&dock, HIGHLIGHTED_AREAS);
		defer sim.free();
		sim.frame();
		sim.frame();
		Rect before = dock.get_window_state(w)!!.rect();
		sim.drag(window_tab_bar(&dock, w), { 200, 100 });
		assert(dock.is_surface_valid(w) && dock.tree_at(w).num_tabs() == 2 && dock.main_surface().num_tabs() == 1, "nothing docked");
		Rect after = dock.get_window_state(w)!!.rect();
		assert(after.min.x < before.min.x - 100 && after.min.y < before.min.y - 100, "the window moved: %s -> %s", before, after);
	};
}

fn void drag_window_off_the_targets_only_moves_it() @test
{
	@pool()
	{
		DockState{int} dock = dock_state::new{int}(mem, { 0 });
		defer dock.free();
		SurfaceIndex w = window_beside_main(&dock);
		Sim sim;
		sim.init(&dock, WIDGETS);
		sim.window_drag = true;
		defer sim.free();
		sim.frame();
		sim.frame();
		Rect before = dock.get_window_state(w)!!.rect();
		// Over the main leaf but away from its drop buttons (in the middle of the screen).
		sim.drag(window_tab_bar(&dock, w), { 150, 500 });
		assert(dock.is_surface_valid(w) && dock.tree_at(w).num_tabs() == 2 && dock.main_surface().num_tabs() == 1, "nothing docked");
		assert(dock.get_window_state(w)!!.rect().min.x < before.min.x - 100, "the window moved");
	};
}
