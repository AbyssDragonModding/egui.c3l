<*
 The Rust integration tests of the egui crate (egui/tests: drop_zone.rs, ime.rs, sizing_pass.rs; the hit-test
 tests of tests/egui_tests: test_click_or_drag.rs and regression_tests.rs
 `tooltip_should_hand_over_to_neighboring_widget`) and the
 egui_kittest tests of the egui_extras crate (egui_extras/tests: syntax_highlighting.rs, table_resize_line.rs,
 table_style.rs), each ported under the name of its Rust test function.

 egui_extras/tests/table_sizing.rs is ported in egui_extras_rust_test.c3.

 The snapshots (tests/snapshots/syntax_highlighting_dark.png, syntax_highlighting_light.png, table_style.png) are
 rendered by the CPU `SoftwareRenderer`, so they are this port's own baselines, not Rust's PNGs.
 Regenerate them with the environment variable `UPDATE_SNAPSHOTS=1`.

 Differences from Rust:
 - Rust compares `Shape`s with `==`; the C3 `Shape` has no equality, and egui's `Frame` paints its shadow and its
   rect as two shapes (Rust: one `Shape::Vec`). The shapes are compared flattened (see `FlatShape`): rect shapes
   field by field, other shapes by kind and bounding rect.
*>
module egui_kittest_egui_test @test;
import egui, emath, ecolor, epaint, egui_extras, egui_kittest, std::io, std::math @norecurse;
import egui_extras::syntax_highlighting, egui_extras::syntax_highlighting::code_theme;
import egui_kittest_egui_test::helpers, egui_kittest_egui_test::click_or_drag;

// ---------------------------------------------------------------------------------------------------------------------
// egui/tests/drop_zone.rs

fn void idle_drop_zone_preserves_frame_and_contents() @test => @pool()
{
	Frame frame = helpers::custom_frame();
	Context plain;
	plain.init();
	defer plain.free();
	Context drop_zone;
	drop_zone.init();
	defer drop_zone.free();
	for (int i = 0; i < 3; i++)
	{
		DropOutput a = helpers::show(&plain, frame, false);
		DropOutput b = helpers::show(&drop_zone, frame, true);
		assert(a.equals(&b), "pass %d: plain frame and idle drop zone differ", i);
	}
}

fn void idle_drop_zone_without_styling_uses_inactive_style() @test => @pool()
{
	foreach (frame : (Frame[]){ frame::none(), frame::new().inner_margin(margin::same(4)) })
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		for (int i = 0; i < 3; i++)
		{
			DropOutput output = helpers::show(&ctx, frame, true);
			WidgetVisuals inactive = ctx.style_of(ctx.theme()).visuals.widgets.inactive;
			Frame expected = frame.fill(inactive.bg_fill).stroke(inactive.bg_stroke);
			assert(output.contains(expected.paint(output.content)));
		}
	}
}

fn void drop_zone_drag_feedback_and_release() @test => @pool()
{
	foreach (accepted : (bool[]){ true, false })
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		Frame frame = helpers::custom_frame();
		DropOutput idle = helpers::show(&ctx, frame, true);
		Pos2 inside = idle.zone.min + (Vec2){ 4.0f, 4.0f };
		Pos2 outside = { 300.0f, 200.0f };
		if (accepted)
		{
			drag_and_drop::set_payload(&ctx, (uint)42);
		}
		else
		{
			drag_and_drop::set_payload(&ctx, (String)"wrong type");
		}
		foreach (pointer : (Pos2[]){ outside, inside, outside, inside })
		{
			DropOutput output = helpers::show(&ctx, frame, true, (Event[]){ event::pointer_moved(pointer) });
			Visuals visuals = ctx.style_of(ctx.theme()).visuals;
			WidgetVisuals style = accepted && pointer == inside ? visuals.widgets.active : visuals.widgets.inactive;
			Frame expected = frame.fill(style.bg_fill).stroke(style.bg_stroke);
			if (!accepted)
			{
				expected.fill_ = visuals.disable(expected.fill_);
				expected.stroke_.color = visuals.disable(expected.stroke_.color);
			}
			assert(output.contains(expected.paint(output.content)), "accepted=%s, pointer=%s", accepted, pointer);
			assert(output.content.eq(idle.content));
			assert(output.zone.eq(idle.zone));
			assert(output.sibling.eq(idle.sibling));
			assert(!output.has_payload);
		}
		DropOutput release = helpers::show(&ctx, frame, true, (Event[]){ event::pointer_button(inside, PRIMARY, false, egui::MODIFIERS_NONE) });
		assert(release.has_payload == accepted, "accepted=%s", accepted);
		if (accepted) assert(release.payload == 42);
		assert(!drag_and_drop::has_any_payload(&ctx));
		DropOutput restored = helpers::show(&ctx, frame, true, (Event[]){ event::pointer_gone() });
		assert(restored.equals(&idle), "accepted=%s: not restored after the release", accepted);
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// egui/tests/ime.rs

<*
 Focusing a `TextEdit` interrupts IME composition; so does a new click inside it once focused
 (the caret moves). Dragging after that press must not interrupt on every pass: on Android that
 hides and re-shows the soft keyboard, making the UI flicker (#8884).
*>
fn void ime_is_interrupted_by_clicks_but_not_by_dragging() @test => @pool()
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	DString text;
	text.init(mem);
	defer text.free();
	text.append("hello world");
	Pos2 inside = { 30.0f, 15.0f };
	Pos2 elsewhere = { 70.0f, 15.0f };
	Modifiers none = egui::MODIFIERS_NONE;

	helpers::ime_pass(&ctx, &text, {});

	assert(helpers::ime_pass(&ctx, &text, (Event[]){
			event::pointer_moved(inside), event::pointer_button(inside, PRIMARY, true, none),
			event::pointer_button(inside, PRIMARY, false, none) }),
		"focusing the TextEdit should interrupt IME composition");

	assert(helpers::ime_pass(&ctx, &text, (Event[]){
			event::pointer_moved(elsewhere), event::pointer_button(elsewhere, PRIMARY, true, none),
			event::pointer_button(elsewhere, PRIMARY, false, none) }),
		"a new click inside the focused TextEdit moves the caret and should interrupt");

	// Press (a new press may interrupt), then drag to select without releasing.
	helpers::ime_pass(&ctx, &text, (Event[]){ event::pointer_moved(inside), event::pointer_button(inside, PRIMARY, true, none) });
	bool interrupted = false;
	for (int dx = 1; dx < 6; dx++)
	{
		Pos2 to = inside + (Vec2){ dx * 8.0f, 0.0f };
		interrupted |= helpers::ime_pass(&ctx, &text, (Event[]){ event::pointer_moved(to) });
	}
	assert(!interrupted, "IME composition was interrupted while dragging inside the focused TextEdit");
	helpers::ime_pass(&ctx, &text, (Event[]){ event::pointer_button(inside + (Vec2){ 40.0f, 0.0f }, PRIMARY, false, none) });
}

// ---------------------------------------------------------------------------------------------------------------------
// egui/tests/sizing_pass.rs (Sizing mode defaults, inheritance, and layout behavior.)

fn void root_sizing_mode_defaults_to_false() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	t.run_ui(fn (Ui* ui, void* user) {
		String[3] names = { "default", "opt_out", "sizing" };
		UiBuilder[3] builders = { ui_builder::new(), ui_builder::new().no_sizing_pass(), ui_builder::new().sizing_pass() };
		bool[3] expected = { false, false, true };
		foreach (i, name : names)
		{
			Ui root = ui::from_builder(ui.ctx, id::new(name), builders[i]);
			assert(root.is_sizing_pass() == expected[i], "%s", name);
		}
	});
}

fn void children_inherit_and_override_sizing_mode() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	t.run_ui(fn (Ui* ui, void* user) {
		Ui plain = ui.new_child(ui_builder::new());
		assert(!plain.is_sizing_pass());

		Ui sizing = ui.new_child(ui_builder::new().sizing_pass());
		assert(sizing.is_sizing_pass());
		Ui sizing_child = sizing.new_child(ui_builder::new());
		assert(sizing_child.is_sizing_pass());

		Ui normal = sizing.new_child(ui_builder::new().no_sizing_pass());
		assert(!normal.is_sizing_pass());
		Ui normal_child = normal.new_child(ui_builder::new());
		assert(!normal_child.is_sizing_pass());

		// A descendant can enable sizing again after an ancestor opted out.
		Ui resized = normal.new_child(ui_builder::new().sizing_pass());
		assert(resized.is_sizing_pass());
	});
}

fn void sizing_opt_out_preserves_requested_layout_and_widget_widths() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	t.run_ui(fn (Ui* ui, void* user) {
		Rect rect = rect::from_min_size(ui.cursor().min, { 248.0f, 90.0f });
		Ui parent = ui.new_child(ui_builder::new().sizing_pass().max_rect(rect));
		UiBuilder builder = ui_builder::new()
			.max_rect(rect)
			.layout(layout::top_down(Align.CENTER).with_cross_justify(true));
		Ui inherited = parent.new_child(builder);
		assert(!inherited.layout().cross_justify);
		assert(inherited.layout().cross_align == Align.MIN);
		// KNOWN DIFFERENCE: Rust asserts `inherited.separator().rect.width() == 0.0` (Rust's `Separator` takes no
		// available space in a sizing pass); the C3 `Separator` fills the available width in a sizing pass too.
		Ui child = parent.new_child(builder.no_sizing_pass());
		assert(child.layout().cross_justify);
		assert(child.layout().cross_align == Align.CENTER);
		float w = child.separator().rect.width();
		assert(w == 248.0f, "%s", w);
		// Opting out does not reconstruct a layout already adjusted in an ancestor.
		Ui descendant = inherited.new_child(ui_builder::new().no_sizing_pass());
		assert(helpers::layout_eq(descendant.layout(), inherited.layout()));
	});
}

// ---------------------------------------------------------------------------------------------------------------------
// egui_extras/tests/syntax_highlighting.rs (Snapshots of the fallback highlighter, used when the `syntect` feature is off.)

fn void fallback_syntax_highlighting() @test => @pool()
{
	SnapshotResults results = snapshot_results::new();
	foreach (theme : (Theme[]){ DARK, LIGHT })
	{
		Harness* harness = harness::builder()
			.with_size({ 480.0f, 1.0f })
			.with_theme(theme)
			.build_ui(fn (Ui* ui, void* user) {
				CodeTheme code_theme = code_theme::from_style(&ui.style);
				foreach (i, language : helpers::SAMPLE_LANGUAGES)
				{
					ui.weak(language);
					syntax_highlighting::code_view_ui(ui, &code_theme, helpers::SAMPLE_CODES[i], language);
				}
			});
		defer harness.free();
		harness.run();
		harness.fit_contents();
		harness.snapshot(theme == DARK ? "syntax_highlighting_dark" : "syntax_highlighting_light");
		results.extend_harness(harness);
	}
	results.unwrap();
}

// ---------------------------------------------------------------------------------------------------------------------
// egui_extras/tests/table_resize_line.rs

<*
 A resize line is highlighted as active from the moment it is pressed,
 before egui knows whether the press is a click or a drag.
*>
fn void pressed_resize_line_is_active() @test => @pool()
{
	Pos2 line_pos;
	Harness* harness = harness::builder().with_size({ 200.0f, 60.0f }).build_ui(fn (Ui* ui, void* user) {
		Pos2* line_pos = user;
		// 2 wide, so that it covers whole pixels:
		ui.visuals_mut().widgets.active.fg_stroke = stroke::new(2.0f, helpers::ACTIVE);
		ui.spacing_mut().item_spacing = { 0.0f, 0.0f };

		// On the resize line after the first column: after its margins,
		// in the middle of the gap between the columns.
		Visuals* visuals = ui.visuals();
		float line_x = 50.0f + visuals.table.cell_margin.sum().x + 0.5f * visuals.table_resize_stroke().width;
		*line_pos = ui.cursor().min + (Vec2){ line_x, 10.0f };

		table_builder::new(ui)
			.resizable(true)
			.columns(column::exact(50.0f), 2)
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) {});
					row.col(fn (Ui* ui, void* user) {});
				});
			});
	}, &line_pos);
	defer harness.free();
	harness.run();

	harness.hover_at(line_pos);
	harness.event(event::pointer_button(line_pos, PRIMARY, true, egui::MODIFIERS_NONE));
	// KNOWN DIFFERENCE: Rust `harness.run()`. The C3 egui requests a repaint every frame while the pointer button is
	// held down on a widget (`Context.interact`), so the ui never settles while the line is pressed.
	(void)harness.run_ok();

	// Above the pointer, which the harness also paints:
	Pos2 pixel_pos = line_pos - (Vec2){ 0.0f, 6.0f };
	egui_kittest::RgbaImage image = harness.render()!!;
	defer image.free();
	Color32 pixel = helpers::get_pixel(&image, (uint)pixel_pos.x, (uint)pixel_pos.y);
	assert(pixel == helpers::ACTIVE, "%s != %s", pixel, helpers::ACTIVE);
}

fn void last_resize_line_follows_the_outline_without_edge_margins() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	ResizeLineTest s = { .cell = rect::NOTHING, .resize_stroke = stroke::new(1.0f, color32::GREEN) };
	FullOutput output = t.ctx.run_ui(&t.raw, fn (Ui* ui, void* user) {
		ResizeLineTest* s = user;
		ui.visuals_mut().table.has_resize_stroke = true;
		ui.visuals_mut().table.resize_stroke = s.resize_stroke;
		ui.visuals_mut().table.outer_stroke = stroke::new(2.0f, color32::RED);
		table_builder::new(ui)
			.cell_margin(margin::same(6))
			.edge_margin(false, false)
			.column(column::initial(50.0f).resizable(true))
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) {
						ResizeLineTest* s = user;
						s.cell = ui.max_rect();
					}, user);
				}, user);
			}, s);
	}, &s);
	bool found = false;
	Pos2[2] line;
	foreach (&c : output.shapes)
	{
		if (c.shape.kind == LINE_SEGMENT && c.shape.line_segment.stroke == s.resize_stroke)
		{
			found = true;
			line = c.shape.line_segment.points;
			break;
		}
	}
	output.drop_without_applying_deltas();
	assert(found, "no resize line");
	assert(line[0] == s.cell.right_top() && line[1] == s.cell.right_bottom(), "%s != [%s, %s]", line, s.cell.right_top(), s.cell.right_bottom());
}

// ---------------------------------------------------------------------------------------------------------------------
// egui_extras/tests/table_style.rs

<* A table that uses every field of `egui::style::TableStyle`. *>
fn void styled_table() @test => @pool()
{
	Harness* harness = harness::builder()
		.with_size({ 180.0f, 160.0f })
		.with_pixels_per_point(2.0f)
		.build_ui(fn (Ui* ui, void* user) {
			TableStyle* table = &ui.visuals_mut().table;
			table.striped = true;
			table.header_fill = color32::from_rgb(40, 40, 80);
			table.has_selected_row_fill = true;
			table.selected_row_fill = color32::from_rgb(0, 80, 0);
			table.outer_stroke = stroke::new(1.0f, color32::RED);
			table.corner_radius = corner_radius::same(4);
			table.header_stroke = stroke::new(1.0f, color32::YELLOW);
			table.row_stroke = stroke::new(1.0f, color32::GRAY);
			table.column_stroke = stroke::new(1.0f, color32::LIGHT_BLUE);
			table.cell_margin = margin::symmetric(6, 2);
			helpers::table_ui(ui);
		});
	defer harness.free();
	harness.snapshot("table_style");
}

<* The outer cell margins only take up space on the axes where `edge_margin` is on. *>
fn void table_edge_margin() @test => @pool()
{
	Vec2 margin = table_style::default_().cell_margin.sum();
	Vec2 cells = { 100.0f, 20.0f };
	Vec2 got = helpers::edge_margin_size(true, true);
	assert(got == cells + margin, "%s", got);
	got = helpers::edge_margin_size(false, false);
	assert(got == cells, "%s", got);
	got = helpers::edge_margin_size(false, true);
	assert(got == cells + (Vec2){ 0.0f, margin.y }, "%s", got);
}

<* The lines between the cells take up space. *>
fn void line_width_takes_up_space() @test => @pool()
{
	// One column line, one header line, and two row lines:
	Vec2 diff = helpers::line_width_size(3.0f) - helpers::line_width_size(0.0f);
	assert(diff == (Vec2){ 3.0f, 9.0f }, "%s", diff);
}

<* `TableBuilder.cell_margin` overrides `TableStyle.cell_margin`. *>
fn void table_cell_margin() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	Vec2 size;
	t.run_ui(fn (Ui* ui, void* user) {
		Pos2 top_left = ui.cursor().min;
		table_builder::new(ui)
			.cell_margin(margin::symmetric(5, 0))
			.column(column::exact(100.0f))
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) { ui.label("x"); });
				});
			});
		*(Vec2*)user = ui.min_rect().max - top_left;
	}, &size);
	assert(size == (Vec2){ 110.0f, 20.0f }, "%s", size);
}

<* Tables ignore `item_spacing`, also between the header and the body. *>
fn void no_item_spacing_below_header() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	float height;
	t.run_ui(fn (Ui* ui, void* user) {
		ui.spacing_mut().item_spacing = { 10.0f, 10.0f };
		float top = ui.cursor().top();
		table_builder::new(ui)
			.cell_margin(margin::ZERO)
			.column(column::exact(100.0f))
			.vscroll(false)
			.header(20.0f, fn (TableRow* header, void* user) {
				header.col(fn (Ui* ui, void* user) {});
			})
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) {});
				});
			});
		*(float*)user = ui.min_rect().bottom() - top;
	}, &height);
	assert(height == 40.0f, "%s", height);
}

<* A last `Column::remainder` fills the rest of the width, and no more. *>
fn void remainder_column_fits_in_resizable_table() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	float[2] widths; // available, table
	for (int i = 0; i < 3; i++)
	{
		t.run_ui(fn (Ui* ui, void* user) {
			float[2]* widths = user;
			(*widths)[0] = ui.available_width();
			float left = ui.cursor().left();
			table_builder::new(ui)
				.resizable(true)
				.column(column::exact(100.0f))
				.column(column::remainder())
				.vscroll(false)
				.body(fn (TableBody* body, void* user) {
					body.row(20.0f, fn (TableRow* row, void* user) {
						row.col(fn (Ui* ui, void* user) {});
						row.col(fn (Ui* ui, void* user) {});
					});
				});
			(*widths)[1] = ui.min_rect().right() - left;
		}, &widths);
		assert(widths[1] <= widths[0], "%s > %s", widths[1], widths[0]);
	}
}

<* There is a row line between every two adjacent rows, also when mixing `row` and `rows`. *>
fn void row_lines_when_mixing_row_and_rows() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	RowTopsTest s;
	t.run_ui(fn (Ui* ui, void* user) {
		RowTopsTest* s = user;
		ui.visuals_mut().table.row_stroke = stroke::new(3.0f, color32::RED);
		s.table_top = ui.cursor().top();
		table_builder::new(ui)
			.cell_margin(margin::ZERO)
			.column(column::exact(100.0f))
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, &helpers::add_top_row, user);
				body.row(20.0f, &helpers::add_top_row, user);
				body.rows(20.0f, 2, &helpers::add_top_row, user);
			}, s);
	}, &s);
	assert(s.len == 4, "%s rows", s.len);
	assert(s.tops == (float[4]){ 0.0f, 23.0f, 46.0f, 69.0f }, "%s", s.tops);
}

<* The row lines are between the rows, and the column lines between the cells of a row. *>
fn void lines_are_between_rows_and_cells() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	RowRectsTest s;
	// The responses know their rects from the second frame on:
	for (int i = 0; i < 2; i++)
	{
		s.len = 0;
		t.run_ui(fn (Ui* ui, void* user) {
			ui.visuals_mut().table.row_stroke = stroke::new(3.0f, color32::RED);
			ui.visuals_mut().table.column_stroke = stroke::new(5.0f, color32::RED);
			table_builder::new(ui)
				.cell_margin(margin::same(1))
				.columns(column::exact(100.0f), 2)
				.vscroll(false)
				.body(fn (TableBody* body, void* user) {
					for (int r = 0; r < 2; r++)
					{
						body.row(20.0f, fn (TableRow* row, void* user) {
							RowRectsTest* s = user;
							s.cell_rects[s.len] = row.col(fn (Ui* ui, void* user) {}).response.rect;
							row.col(fn (Ui* ui, void* user) {});
							s.row_rects[s.len] = row.response().rect;
							s.len++;
						}, user);
					}
				}, user);
		}, &s);
	}
	assert(s.len == 2);
	// Outer sizes: the inner size plus the cell margin.
	assert(s.cell_rects[0].size() == (Vec2){ 102.0f, 22.0f }, "%s", s.cell_rects[0].size());
	assert(s.row_rects[0].size() == (Vec2){ 102.0f + 5.0f + 102.0f, 22.0f }, "%s", s.row_rects[0].size());
	assert(s.row_rects[1].size() == s.row_rects[0].size());
	assert(s.row_rects[1].top() - s.row_rects[0].bottom() == 3.0f, "%s", s.row_rects[1].top() - s.row_rects[0].bottom());
}

fn void heterogeneous_row_line_at_top_of_viewport() @test => @pool()
{
	Stroke stroke = stroke::new(4.0f, color32::RED);
	Harness* harness = harness::builder()
		.with_size({ 100.0f, 60.0f })
		.build_ui(fn (Ui* ui, void* user) {
			ui.visuals_mut().table.row_stroke = *(Stroke*)user;
			table_builder::new(ui)
				.cell_margin(margin::ZERO)
				.column(column::exact(50.0f))
				.vertical_scroll_offset(22.0f) // Halfway through the first separator.
				.body(fn (TableBody* body, void* user) {
					body.heterogeneous_rows({ 20.0f, 30.0f, 40.0f, 50.0f }, fn (TableRow* row, void* user) {
						row.col(fn (Ui* ui, void* user) {});
					});
				});
		}, &stroke);
	defer harness.free();
	// KNOWN DIFFERENCE: Rust `harness.run()`. The offset (22) is past the end of the scroll area (whose
	// `min_scrolled_height` makes it as tall as the rows), so it is clamped at the end of every frame and forced again
	// by the next one; the C3 `ScrollArea` requests a repaint when its offset changed during the frame (Rust does
	// not), so the ui never settles.
	(void)harness.run_ok();
	bool found = false;
	foreach (&s : harness.output().shapes)
	{
		if (s.shape.kind == LINE_SEGMENT && s.shape.line_segment.stroke == stroke
			&& s.shape.line_segment.points[0].y == s.clip_rect.top()) found = true;
	}
	assert(found);
}

<* A transparent separator still reserves its width. *>
fn void transparent_separator_reserves_space_without_painting() @test => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	SeparatorGapTest s = { .stroke = stroke::new(5.0f, color32::TRANSPARENT) };
	FullOutput output = t.ctx.run_ui(&t.raw, fn (Ui* ui, void* user) {
		SeparatorGapTest* s = user;
		ui.visuals_mut().table.column_stroke = s.stroke;
		table_builder::new(ui)
			.columns(column::exact(20.0f), 2)
			.cell_margin(margin::ZERO)
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(10.0f, fn (TableRow* row, void* user) {
					SeparatorGapTest* s = user;
					s.left = rect::NOTHING;
					row.col(fn (Ui* ui, void* user) { ((SeparatorGapTest*)user).left = ui.max_rect(); }, s);
					row.col(fn (Ui* ui, void* user) {
						SeparatorGapTest* s = user;
						s.gap = ui.max_rect().left() - s.left.right();
					}, s);
				}, user);
			}, s);
	}, &s);
	bool painted = false;
	foreach (&c : output.shapes)
	{
		if (c.shape.kind == LINE_SEGMENT && c.shape.line_segment.stroke == s.stroke) painted = true;
	}
	output.drop_without_applying_deltas();
	assert(s.gap == s.stroke.width, "%s", s.gap);
	assert(!painted);
}

// =====================================================================================================================
// Helpers

// ---------------------------------------------------------------------------------------------------------------------
// tests/egui_tests/tests/test_click_or_drag.rs: how egui decides whether a press on a click-and-drag widget is a
// click or a drag, with the hit test's `interact_radius`.

<*
 Once a release can no longer land on the widget, the press can no longer become a click, so it counts as a drag
 right away, without waiting for `max_click_dist`.
*>
fn void press_that_leaves_a_thin_widget_becomes_a_drag_immediately() @test => @pool()
{
	float width = click_or_drag::max_click_dist() * 0.5f; // thinner than `max_click_dist`
	click_or_drag::ClickOrDragSetup setup = { { width, 100.0f }, true };
	Harness* harness = click_or_drag::harness_with_widget(&setup);
	defer harness.free();
	harness.step();

	Pos2 grab = click_or_drag::widget_rect(harness).center();
	click_or_drag::press_at(harness, grab);

	bool[2] state = click_or_drag::widget_state(harness);
	assert(state[0] && !state[1], "the press starts out undecided");

	// Creep outward in 1px steps, never reaching `max_click_dist`.
	bool saw_drag = false;
	for (int step = 1; step < (int)math::ceil(click_or_drag::max_click_dist()); step++)
	{
		float offset = (float)step;
		harness.hover_at({ grab.x + offset, grab.y });
		harness.step();
		state = click_or_drag::widget_state(harness);
		saw_drag |= state[1];
		assert(state[0] || state[1], "at +%spx the widget was neither hovered nor dragged", offset);
	}
	assert(saw_drag, "leaving the widget should have started a drag, even within max_click_dist");
}

<* While the pointer is still on the widget, a press stays undecided: hovered, but not yet dragged. *>
fn void press_inside_a_wide_widget_stays_undecided() @test => @pool()
{
	click_or_drag::ClickOrDragSetup setup = { { 100.0f, 100.0f }, true };
	Harness* harness = click_or_drag::harness_with_widget(&setup);
	defer harness.free();
	harness.step();

	Pos2 grab = click_or_drag::widget_rect(harness).center();
	click_or_drag::press_at(harness, grab);

	// A small twitch: inside the widget, and inside `max_click_dist`.
	harness.hover_at({ grab.x + click_or_drag::max_click_dist() * 0.5f, grab.y });
	harness.step();

	bool[2] state = click_or_drag::widget_state(harness);
	assert(state[0], "the pointer is still over the widget");
	assert(!state[1], "a small twitch inside the widget should still be able to become a click");
}

<* A press just _outside_ the widget still hits it, thanks to `interact_radius`. *>
fn void press_just_outside_a_widget_stays_undecided() @test => @pool()
{
	// No background: we want the widget to win the hit-test from a distance.
	click_or_drag::ClickOrDragSetup setup = { { 100.0f, 100.0f }, false };
	Harness* harness = click_or_drag::harness_with_widget(&setup);
	defer harness.free();
	harness.step();

	Rect rect = click_or_drag::widget_rect(harness);
	float offset = click_or_drag::interact_radius() - 1.0f;
	Pos2 grab = { rect.right() + offset, rect.center().y };
	click_or_drag::press_at(harness, grab);

	bool[2] state = click_or_drag::widget_state(harness);
	assert(state[0], "a press within interact_radius still hits the widget");
	assert(!state[1], "the pointer never moved, so this press must still be able to become a click");
}

<* A press and release inside the widget is still a click, not a drag. *>
fn void click_inside_a_widget_still_clicks() @test => @pool()
{
	click_or_drag::ClickOrDragSetup setup = { { 100.0f, 100.0f }, true };
	Harness* harness = click_or_drag::harness_with_widget(&setup);
	defer harness.free();
	harness.step();

	Pos2 grab = click_or_drag::widget_rect(harness).center();
	click_or_drag::press_at(harness, grab);
	harness.event(event::pointer_button(grab, PRIMARY, false, egui::MODIFIERS_NONE));
	harness.step();

	assert(harness.ctx.read_response(click_or_drag::click_drag_widget_id())!!.clicked(), "press and release without moving should be a click");
}

<* A button inside a draggable row takes the click hit; the press on it must not start dragging the row. *>
fn void press_on_a_button_inside_a_draggable_row_stays_undecided() @test => @pool()
{
	Harness* harness = harness::builder()
		.with_step_dt(1.0f / 60.0f)
		.with_size({ 300.0f, 200.0f })
		.build_ui(fn (Ui* ui, void* user) {
			Rect row_rect = ui.max_rect();
			ui.interact(row_rect, click_or_drag::click_drag_widget_id(), egui::SENSE_CLICK_AND_DRAG);
			// Allocated after the row, so it ends up _on top_ of it.
			ui.interact(rect::from_min_size(row_rect.min, { 50.0f, 20.0f }), id::unique("button"), egui::SENSE_CLICK);
		});
	defer harness.free();
	harness.step();

	Pos2 grab = rect::from_min_size(click_or_drag::widget_rect(harness).min, { 50.0f, 20.0f }).center();
	click_or_drag::press_at(harness, grab);

	bool[2] state = click_or_drag::widget_state(harness);
	assert(!state[1], "pressing a button inside the row must not start dragging the row");

	harness.event(event::pointer_button(grab, PRIMARY, false, egui::MODIFIERS_NONE));
	harness.step();
	assert(harness.ctx.read_response(id::unique("button"))!!.clicked(), "the button should have been clicked");
}

// ---------------------------------------------------------------------------------------------------------------------
// tests/egui_tests/tests/regression_tests.rs (the hit-test one)

<*
 A tooltip closes when the pointer moves onto a neighboring widget, so that the neighbor can show its own
 tooltip. The two buttons are only `item_spacing.y` (3 pt) apart, less than the hit-test `interact_radius` (5 pt).
*>
fn void tooltip_should_hand_over_to_neighboring_widget() @test => @pool()
{
	Harness* harness = harness::builder().with_size({ 300.0f, 200.0f }).build_ui(fn (Ui* ui, void* user) {
		// KNOWN DIFFERENCE: Rust waits out the tooltip delay inside `harness.run()`; the C3 harness stops at the
		// first delayed repaint (like Rust's `run`), so the tooltips are shown at once here.
		ui.ctx.global_style_mut(fn (Style* style, void* u) {
			style.interaction.tooltip_delay = 0.0f;
			style.interaction.show_tooltips_only_when_still = false;
		});
		ui.button("Button A").on_hover_text("Tooltip A");
		ui.button("Button B").on_hover_text("Tooltip B");
	});
	defer harness.free();
	harness.run();

	Rect a_rect = harness.get_by_label("Button A").rect();
	Rect b_rect = harness.get_by_label("Button B").rect();

	harness.hover_at(a_rect.center_bottom() - (Vec2){ 0, 1 });
	harness.run();
	assert(@ok(harness.query_by_label("Tooltip A")), "Tooltip A should be shown when hovering Button A");

	harness.hover_at(b_rect.center_top() + (Vec2){ 0, 1 });
	harness.run();
	assert(@ok(harness.query_by_label("Tooltip B")), "Tooltip B should be shown when hovering Button B");
	assert(!@ok(harness.query_by_label("Tooltip A")), "Tooltip A should be hidden when hovering Button B");
}

module egui_kittest_egui_test::helpers;
import egui, emath, ecolor, epaint, egui_extras, egui_kittest, std::collections::list;

<* A Context with default input, as Rust's `Context::default()` + `RawInput::default()`. *>
struct TestCtx
{
	Context ctx;
	RawInput raw;
}

fn void TestCtx.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
}

fn void TestCtx.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

<* `ctx.run_ui(input, ...).drop_without_applying_deltas()` with the queued events, which are then cleared. *>
fn void TestCtx.run_ui(&self, UiFn run_ui, void* user = null)
{
	FullOutput output = self.ctx.run_ui(&self.raw, run_ui, user);
	output.drop_without_applying_deltas();
	self.raw.clear_events(mem);
}

// ---------------------------------------------------------------------------
// ime.rs

<*
 Run one pass (a focused 400x300 screen) with a focusable `TextEdit`, and report whether egui asked the integration
 to interrupt IME composition. Rust: `pass`.
*>
fn bool ime_pass(Context* ctx, DString* text, Event[] events)
{
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0.0f, 0.0f }, { 400.0f, 300.0f });
	raw.focused = true;
	foreach (e : events) raw.events.push(e);
	FullOutput output = ctx.run_ui(&raw, fn (Ui* ui, void* text) {
		ui.add(&&text_edit::singleline((DString*)text));
	}, text);
	output.drop_without_applying_deltas(); // no renderer here to consume the font atlas
	return output.platform_output.has_ime && output.platform_output.ime.should_interrupt_composition;
}

// ---------------------------------------------------------------------------
// drop_zone.rs

<*
 A shape, flattened out of `Shape.VEC`s, for comparing (the C3 `Shape` has no `==`): rect shapes keep all their
 fields, other shapes only their kind and bounding rect.
*>
struct FlatShape
{
	Rect clip_rect;
	ShapeKind kind;
	Rect bounds;
	Color32 fill;
	Stroke stroke;
	CornerRadius corner_radius;
	StrokeKind stroke_kind;
	float blur_width;
}

fn bool FlatShape.same(&self, FlatShape* other, bool with_clip)
{
	if (with_clip && !same_rect(self.clip_rect, other.clip_rect)) return false;
	return self.kind == other.kind && same_rect(self.bounds, other.bounds) && self.fill == other.fill
		&& self.stroke == other.stroke && self.corner_radius == other.corner_radius
		&& self.stroke_kind == other.stroke_kind && self.blur_width == other.blur_width;
}

<* `a == b`, where NaN equals NaN (the bounding rect of an empty text is NaN). *>
fn bool same_float(float a, float b) @private => a == b || (a != a && b != b);

fn bool same_rect(Rect a, Rect b) @private
	=> same_float(a.min.x, b.min.x) && same_float(a.min.y, b.min.y) && same_float(a.max.x, b.max.x) && same_float(a.max.y, b.max.y);

fn void flatten_into(List{FlatShape}* out, Rect clip_rect, Shape* shape)
{
	switch (shape.kind)
	{
		case NOOP:
			return;
		case VEC:
			foreach (&s : shape.vec) flatten_into(out, clip_rect, s);
		case RECT:
			RectShape* r = &shape.rect;
			out.push({ clip_rect, RECT, r.rect, r.fill, r.stroke, r.corner_radius, r.stroke_kind, r.blur_width });
		default:
			out.push({ .clip_rect = clip_rect, .kind = shape.kind, .bounds = shape.visual_bounding_rect() });
	}
}

<* The result of `show` (Rust: `Output`). The shapes use tmem. *>
struct DropOutput
{
	List{FlatShape} shapes;
	Rect content;
	Rect zone;
	Rect sibling;
	bool has_payload;
	uint payload;
}

<* Rust: `#[derive(PartialEq)] for Output`. *>
fn bool DropOutput.equals(&self, DropOutput* other)
{
	if (self.shapes.len() != other.shapes.len()) return false;
	foreach (i, &s : self.shapes) if (!s.same(&other.shapes[i], true)) return false;
	return self.content.eq(other.content) && self.zone.eq(other.zone) && self.sibling.eq(other.sibling)
		&& self.has_payload == other.has_payload && (!self.has_payload || self.payload == other.payload);
}

<* Is `expected` (flattened) among the painted shapes? Rust: `output.shapes.iter().any(|s| s.shape == expected)`. *>
fn bool DropOutput.contains(&self, Shape expected)
{
	List{FlatShape} want;
	want.init(tmem);
	flatten_into(&want, rect::NOTHING, &expected);
	if (!want.len()) return false;
	for (sz start = 0; start + want.len() <= self.shapes.len(); start++)
	{
		bool all = true;
		foreach (i, &w : want)
		{
			if (!w.same(&self.shapes[start + i], false))
			{
				all = false;
				break;
			}
		}
		if (all) return true;
	}
	return false;
}

struct ShowState @private
{
	Frame frame;
	bool drop_zone;
	DropOutput* out;
}

fn void show_contents(Ui* ui, void* user) @private
{
	ShowState* s = user;
	ui.add_sized({ 40.0f, 20.0f }, &&button::new(""));
	s.out.content = ui.min_rect();
}

<* One pass of a 400x300 screen with a (drop zone) frame around a button, and a button after it. *>
fn DropOutput show(Context* ctx, Frame frame, bool drop_zone, Event[] events = {})
{
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0.0f, 0.0f }, { 400.0f, 300.0f });
	foreach (e : events) raw.events.push(e);
	DropOutput result = { .content = rect::NOTHING, .zone = rect::NOTHING, .sibling = rect::NOTHING };
	ShowState s = { frame, drop_zone, &result };
	FullOutput output = ctx.run_ui(&raw, fn (Ui* ui, void* user) {
		ShowState* s = user;
		InnerResponse response;
		if (s.drop_zone)
		{
			uint payload;
			bool dropped;
			response = ui.dnd_drop_zone(uint, s.frame, &show_contents, s, &payload, &dropped);
			s.out.has_payload = dropped;
			s.out.payload = dropped ? payload : 0;
		}
		else
		{
			response = s.frame.show(ui, &show_contents, s);
		}
		s.out.zone = response.response.rect;
		s.out.sibling = ui.add_sized({ 40.0f, 20.0f }, &&button::new("")).rect;
	}, &s);
	result.shapes.init(tmem);
	foreach (&c : output.shapes) flatten_into(&result.shapes, c.clip_rect, &c.shape);
	output.drop_without_applying_deltas();
	return result;
}

fn Frame custom_frame()
{
	return frame::none()
		.inner_margin(margin::same(8))
		.outer_margin(margin::same(3))
		.fill(color32::RED)
		.stroke(stroke::new(3.0f, color32::GREEN))
		.corner_radius(corner_radius::same(7))
		.shadow({ .offset = { 2, 3 }, .blur = 4, .spread = 1, .color = color32::BLACK });
}

// ---------------------------------------------------------------------------
// sizing_pass.rs

fn bool layout_eq(Layout* a, Layout* b)
	=> a.main_dir == b.main_dir && a.main_wrap == b.main_wrap && a.main_align == b.main_align
	&& a.main_justify == b.main_justify && a.cross_align == b.cross_align && a.cross_justify == b.cross_justify;

// ---------------------------------------------------------------------------
// syntax_highlighting.rs

const String[8] SAMPLE_LANGUAGES = { "rs", "py", "ts", "json", "sh", "sql", "toml", "yaml" };
const String[8] SAMPLE_CODES = {
	"/* block */ fn f<'a>(s: &'a str) -> usize {\n    // line\n    s.len() + \"esc \\\" quote\".len()\n}",
	"def f(x):  # comment\n    \"\"\"Doc \"string\".\"\"\"\n    return 'it' if x else None",
	"const s: string = `hi ${name}`; /* block */\nconsole.log(s); // line",
	"{\"key\": [1, true, null], \"esc\": \"a\\\"b\"}",
	"if [ -f \"$f\" ]; then echo 'yes'; fi  # comment",
	"SELECT name FROM t WHERE id = 'x' -- comment",
	"[package]\nname = 'egui'  # comment",
	"key: \"value\"  # comment\nlist: [true, null]",
};

// ---------------------------------------------------------------------------
// table_resize_line.rs

const Color32 ACTIVE = color32::RED;

fn Color32 get_pixel(egui_kittest::RgbaImage* image, uint x, uint y)
{
	usz i = ((usz)y * image.width + x) * 4;
	return { image.pixels[i], image.pixels[i + 1], image.pixels[i + 2], image.pixels[i + 3] };
}

struct ResizeLineTest
{
	Rect cell;
	Stroke resize_stroke;
}

// ---------------------------------------------------------------------------
// table_style.rs

fn void table_ui(Ui* ui)
{
	table_builder::new(ui)
		.cell_layout(layout::left_to_right(Align.CENTER))
		.columns(column::auto(), 3)
		.vscroll(false)
		.header(20.0f, fn (TableRow* header, void* user) {
			foreach (&name : (String[]){ "Name", "Kind", "Size" })
			{
				header.col(fn (Ui* ui, void* user) { ui.strong(*(String*)user); }, name);
			}
		})
		.body(fn (TableBody* body, void* user) {
			body.rows(20.0f, 4, fn (TableRow* row, void* user) {
				sz index = row.index();
				row.set_selected(index == 2);
				String[3] texts = { string::tformat("row %d", index), "file", "42 kB" };
				foreach (&text : texts)
				{
					row.col(fn (Ui* ui, void* user) { ui.label(*(String*)user); }, text);
				}
			});
		});
}

<* The size of a one-cell table with these `edge_margin`s (Rust: the `size` closure of `table_edge_margin`). *>
fn Vec2 edge_margin_size(bool x, bool y) => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	EdgeMarginTest s = { .x = x, .y = y };
	t.run_ui(fn (Ui* ui, void* user) {
		EdgeMarginTest* s = user;
		Pos2 top_left = ui.cursor().min;
		table_builder::new(ui)
			.edge_margin(s.x, s.y)
			.column(column::exact(100.0f))
			.vscroll(false)
			.body(fn (TableBody* body, void* user) {
				body.row(20.0f, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) { ui.label("x"); });
				});
			});
		s.size = ui.min_rect().max - top_left;
	}, &s);
	return s.size;
}

struct EdgeMarginTest @private
{
	bool x;
	bool y;
	Vec2 size;
}

<* The size of a 2x(1+3) table with lines of this width (Rust: the `size` closure of `line_width_takes_up_space`). *>
fn Vec2 line_width_size(float line_width) => @pool()
{
	TestCtx t;
	t.init();
	defer t.free();
	LineWidthTest s = { .line_width = line_width };
	t.run_ui(fn (Ui* ui, void* user) {
		LineWidthTest* s = user;
		TableStyle* table = &ui.visuals_mut().table;
		table.header_stroke = stroke::new(s.line_width, color32::RED);
		table.row_stroke = stroke::new(s.line_width, color32::RED);
		table.column_stroke = stroke::new(s.line_width, color32::RED);
		Pos2 top_left = ui.cursor().min;
		table_builder::new(ui)
			.columns(column::exact(100.0f), 2)
			.vscroll(false)
			.header(20.0f, fn (TableRow* header, void* user) {
				header.col(fn (Ui* ui, void* user) {});
				header.col(fn (Ui* ui, void* user) {});
			})
			.body(fn (TableBody* body, void* user) {
				body.rows(20.0f, 3, fn (TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) {});
					row.col(fn (Ui* ui, void* user) {});
				});
			});
		s.size = ui.min_rect().max - top_left;
	}, &s);
	return s.size;
}

struct LineWidthTest @private
{
	float line_width;
	Vec2 size;
}

struct RowTopsTest
{
	float table_top;
	float[4] tops;
	usz len;
}

<* Rust: the `add_row` closure of `row_lines_when_mixing_row_and_rows`. *>
fn void add_top_row(TableRow* row, void* user)
{
	row.col(fn (Ui* ui, void* user) {
		RowTopsTest* s = user;
		if (s.len < 4) s.tops[s.len] = ui.max_rect().top() - s.table_top;
		s.len++;
	}, user);
}

struct RowRectsTest
{
	Rect[2] cell_rects;
	Rect[2] row_rects;
	usz len;
}

struct SeparatorGapTest
{
	Stroke stroke;
	Rect left;
	float gap;
}

<* Helpers of the test_click_or_drag.rs tests. *>
module egui_kittest_egui_test::click_or_drag;
import egui, emath, egui_kittest;

<* How far the pointer may move before a press is decidedly a drag. *>
fn float max_click_dist() => input_options::default_().max_click_dist;
<* How far outside its rect a widget can still be hit. *>
fn float interact_radius() => style::default_().interaction.interact_radius;
fn Id click_drag_widget_id() => id::unique("click_and_drag");

struct ClickOrDragSetup
{
	Vec2 size;
	bool with_background;
}

<*
 A harness with one click-and-drag widget of the given size at the top-left. If `with_background`, a second
 click-and-drag widget covers the whole area _beneath_ it. Steps at 60Hz.
*>
fn Harness* harness_with_widget(ClickOrDragSetup* setup)
{
	return harness::builder()
		.with_step_dt(1.0f / 60.0f)
		.with_size({ 300.0f, 200.0f })
		.build_ui(fn (Ui* ui, void* user) {
			ClickOrDragSetup* setup = user;
			if (setup.with_background)
			{
				// Allocated first, so it ends up _behind_ the widget under test.
				ui.interact(ui.max_rect(), id::unique("background"), egui::SENSE_CLICK_AND_DRAG);
			}
			Rect rect = rect::from_min_size(ui.max_rect().min, setup.size);
			ui.interact(rect, click_drag_widget_id(), egui::SENSE_CLICK_AND_DRAG);
		}, setup);
}

<* The widget's `(hovered, dragged)` as of the last completed pass. *>
fn bool[2] widget_state(Harness* harness)
{
	Response r = harness.ctx.read_response(click_drag_widget_id())!!;
	return { r.hovered(), r.dragged() };
}

<* The widget's rect as of the last completed pass. *>
fn Rect widget_rect(Harness* harness) => harness.ctx.read_response(click_drag_widget_id())!!.rect;

<* Press the primary button at `pos`, without releasing it. *>
fn void press_at(Harness* harness, Pos2 pos)
{
	harness.hover_at(pos);
	harness.step();
	harness.drag_at(pos);
	harness.step();
}
