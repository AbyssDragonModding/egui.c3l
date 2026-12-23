<*
 Headless tests of egui_plot: the ported Rust unit tests, bounds and transform math, grid spacers, item bounds,
 and whole plots run with synthetic input (legend hiding, box zoom, linking, hover).
*>
module egui_plot_test @test;
import egui, egui_plot, emath, ecolor, epaint, plot_test_helpers, std::math @norecurse, std::collections::list;

<* Runs frames of a Context with synthetic input. *>
struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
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

fn FullOutput Harness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}
fn void Harness.press(&self, Pos2 p, PointerButton b = PRIMARY)
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, b, true, {}));
}
fn void Harness.release(&self, PointerButton b = PRIMARY)
{
	self.raw.events.push(event::pointer_button(self.pointer, b, false, {}));
}
<* Click at `p` over three frames (move, press, release). *>
fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.press(p);
	self.frame(run_ui, user);
	self.release();
	self.frame(run_ui, user);
}

macro bool approx(double a, double b, double eps = 1e-9) => math::abs(a - b) <= eps;

struct BoundsState
{
	PlotBounds bounds;
	PlotPoint[2] corners;
}

<* Rust: plot.rs `auto_bounds_true`. *>
fn void auto_bounds_true()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		BoundsState s = { .corners = { { -10.0, -10.0 }, { 10.0, 10.0 } } };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				egui_plot::plot::new("test_plot").auto_bounds(true).set_margin_fraction({ 0, 0 })
					.show(ui, fn (PlotUi* plot_ui, void* user) {
						BoundsState* s = user;
						plot_ui.points(egui_plot::points::new("filler", egui_plot::plot_points::new(&s.corners)));
						s.bounds = plot_ui.plot_bounds();
					}, user);
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		PlotBounds b = s.bounds;
		assert(math::abs(b.min().x + 10.0) <= math::DOUBLE_EPSILON && math::abs(b.min().y + 10.0) <= math::DOUBLE_EPSILON);
		assert(math::abs(b.max().x - 10.0) <= math::DOUBLE_EPSILON && math::abs(b.max().y - 10.0) <= math::DOUBLE_EPSILON,
			"bounds %f %f %f %f", b.min().x, b.min().y, b.max().x, b.max().y);
	};
}

// ---------------------------------------------------------------------------
// Bounds, transforms, grid

fn void plot_bounds_math()
{
	PlotBounds b = plot_bounds::NOTHING;
	assert(!b.is_valid() && !b.is_finite());
	b.extend_with({ 1, 2 });
	assert(b.is_finite() && !b.is_valid(), "a single point has no size");
	b.extend_with({ 3, -2 });
	assert(b.is_valid() && b.width() == 2 && b.height() == 4);
	assert(b.center().x == 2 && b.center().y == 0);
	b.translate(1, 1);
	assert(b.min().x == 2 && b.max().y == 3);
	b.zoom({ 2, 2 }, b.center());
	assert(approx(b.width(), 1) && approx(b.height(), 2));
	b.add_relative_margin_x({ 0.5f, 0.5f });
	assert(approx(b.width(), 2));
	PlotBounds o = plot_bounds::from_min_max({ -5, -5 }, { 0, 0 });
	b.merge(o);
	assert(b.min().x == -5 && b.min().y == -5);
	b.make_x_symmetrical();
	assert(b.min().x == -b.max().x);
	PlotBounds s = plot_bounds::new_symmetrical(3);
	assert(s.range_x()[0] == -3 && s.range_y()[1] == 3);
	s.set_x_center_width(10, 4);
	assert(s.min().x == 8 && s.max().x == 12);
	s.translate_x(double::nan);
	assert(s.min().x == 8, "non-finite translations are ignored");
}

fn void plot_transform_roundtrip()
{
	Rect frame = rect::from_min_max({ 100, 50 }, { 300, 250 });
	PlotTransform t = plot_transform::new(frame, plot_bounds::from_min_max({ 0, 0 }, { 10, 20 }), vec2b::FALSE);
	Pos2 p = t.position_from_point({ 0, 0 });
	assert(p.x == 100 && p.y == 250, "origin at the bottom left: %s", p);
	p = t.position_from_point({ 10, 20 });
	assert(p.x == 300 && p.y == 50);
	PlotPoint v = t.value_from_position({ 200, 150 });
	assert(approx(v.x, 5, 1e-5) && approx(v.y, 10, 1e-5));
	assert(approx(t.dpos_dvalue_x(), 20) && approx(t.dpos_dvalue_y(), -10));
	assert(approx(t.dvalue_dpos().x, 0.05));
	t.translate_bounds(20, 0);
	assert(approx(t.bounds().min().x, 1));
	t.zoom({ 2, 1 }, frame.center());
	assert(approx(t.bounds().width(), 5));

	PlotTransform inv = plot_transform::new_with_invert_axis(frame, plot_bounds::from_min_max({ 0, 0 }, { 10, 20 }), vec2b::FALSE, vec2b::TRUE);
	p = inv.position_from_point({ 0, 0 });
	assert(p.x == 300 && p.y == 50, "inverted: %s", p);
	v = inv.value_from_position(p);
	assert(approx(v.x, 0, 1e-5) && approx(v.y, 0, 1e-5));

	// Sanitizing: non-finite axes become [-1, 1], zero-size ones get the other axis' size.
	PlotTransform z = plot_transform::new(frame, plot_bounds::NOTHING, vec2b::FALSE);
	assert(z.bounds().min().x == -1 && z.bounds().max().y == 1);
	z = plot_transform::new(frame, plot_bounds::from_min_max({ 5, 0 }, { 5, 4 }), vec2b::FALSE);
	assert(z.bounds().min().x == 3 && z.bounds().max().x == 7);
	z = plot_transform::new(frame, plot_bounds::from_min_max({ 1, 1 }, { 3, 2 }), vec2b::TRUE);
	assert(z.bounds().min().x == -3 && z.bounds().max().y == 2, "centered axes are symmetric");

	// Aspect: one unit is the same length on both axes.
	PlotTransform a = plot_transform::new(frame, plot_bounds::from_min_max({ 0, 0 }, { 10, 20 }), vec2b::FALSE);
	a.set_aspect_by_expanding(1);
	assert(approx(a.dpos_dvalue_x(), -a.dpos_dvalue_y(), 1e-6));
	assert(a.bounds().height() == 20, "expanding never shrinks");
}


fn void grid_spacers()
{
	@pool()
	{
		GridSpacer log = egui_plot::log_grid_spacer(10);
		GridMark[] marks = log.call({ { 0.0, 100.0 }, 3.0 });
		// smallest visible unit 10: marks at 0, 10, ..., 90 (max is exclusive)
		assert(marks.len == 10, "got %d marks", marks.len);
		assert(marks[0].value == 0 && marks[0].step_size == 1000, "0 is a multiple of every step: %f", marks[0].step_size);
		assert(marks[5].value == 50 && marks[5].step_size == 10);
		assert(log.call({ { 0.0, 1.0 }, 0.0 }).len == 0, "degenerate step size");

		GridSpacer uniform = egui_plot::uniform_grid_spacer(&plot_test_helpers::fixed_steps);
		marks = uniform.call({ { -2.0, 10.5 }, 1.0 });
		assert(marks.len == 13, "got %d", marks.len);
		foreach (m : marks)
		{
			double expected = m.value == 0 ? 25 : (m.value / 5 == math::floor(m.value / 5) ? 5 : 1);
			assert(m.step_size == expected, "%f has step %f", m.value, m.step_size);
		}
	};
}

// ---------------------------------------------------------------------------
// Data and items


fn void plot_points_data()
{
	@pool()
	{
		PlotPoints ys = egui_plot::plot_points::from_ys_f64({ 3.0, 1.0, 2.0 });
		assert(ys.points().len == 3 && ys.points()[2].x == 2 && ys.points()[2].y == 2);
		PlotBounds b = ys.bounds();
		assert(b.min().x == 0 && b.max().x == 2 && b.min().y == 1 && b.max().y == 3);
		assert(egui_plot::plot_points::from_ys_f32({ 1.0f }).points()[0].y == 1);

		PlotPoints c = egui_plot::plot_points::from_parametric_callback(&plot_test_helpers::circle, null, 0, math::PI * 2, 5, false);
		assert(c.len() == 5 && approx(c.points()[0].x, 1) && approx(c.points()[1].y, math::sin(math::PI * 2 / 5)));
		c = egui_plot::plot_points::from_parametric_callback(&plot_test_helpers::circle, null, 0, math::PI, 3);
		assert(approx(c.points()[2].x, -1), "end is inclusive by default");

		PlotPoints g = egui_plot::plot_points::from_explicit_callback(&plot_test_helpers::square, null, -double::inf, double::inf, 11);
		assert(!g.is_empty() && g.points().len == 0, "generated lazily");
		b = g.bounds();
		assert(b.min().x == -1 && b.max().x == 1 && b.min().y == 0 && b.max().y == 1, "estimated on -1, 0, 1");
		g.generate_points(0, 10);
		assert(g.points().len == 11 && g.points()[10].x == 10 && g.points()[10].y == 100);

		PlotPoints xy = egui_plot::plot_points::from_xy({ { 1.0, 2.0 }, { 3.0, 4.0 } });
		assert(xy.points()[1].y == 4);
	};
}

fn void item_bounds()
{
	@pool()
	{
		PlotPoint[*] pts = { { 0, 0 }, { 2, 4 } };
		PlotPoints series = egui_plot::plot_points::new(&pts);
		PlotItem item = &&egui_plot::line::new("l", series);
		assert(item.bounds().max().y == 4 && item.name() == "l" && item.allow_hover() && !item.highlighted());

		HLine hl = egui_plot::hline::new("h", 3);
		PlotBounds b = ((PlotItem)&hl).bounds();
		assert(b.min().y == 3 && b.max().y == 3 && !b.is_finite_x(), "an hline only bounds y");
		VLine vl = egui_plot::vline::new("v", -2);
		b = ((PlotItem)&vl).bounds();
		assert(b.min().x == -2 && !b.is_finite_y());

		Text t = egui_plot::text::new("t", { 1, 2 }, "hi");
		b = ((PlotItem)&t).bounds();
		assert(b.min().x == 1 && b.max().y == 2);

		Bar[*] bars = { egui_plot::bar::new(1, 5), egui_plot::bar::new(2, -3).width(1), egui_plot::bar::new(3, 2).base_offset(1) };
		BarChart chart = egui_plot::bar_chart::new("bars", &bars);
		b = ((PlotItem)&chart).bounds();
		assert(b.min().x == 0.75 && b.max().x == 3.25 && b.min().y == -3 && b.max().y == 5,
			"bar bounds %f %f %f %f", b.min().x, b.min().y, b.max().x, b.max().y);
		assert(bars[2].lower() == 1 && bars[2].upper() == 3);
		BarChart h = egui_plot::bar_chart::new("hbars", &bars).horizontal();
		b = ((PlotItem)&h).bounds();
		assert(b.min().y == 0.75 && b.max().x == 5, "horizontal bars swap the axes");

		// Stacking
		Bar[*] top = { egui_plot::bar::new(1, 2), egui_plot::bar::new(2, -1) };
		BarChart stacked = egui_plot::bar_chart::new("top", &top).stack_on({ &chart });
		assert(stacked.bars[0].lower() == 5 && stacked.bars[0].upper() == 7);
		assert(stacked.bars[1].upper() == -3 && stacked.bars[1].lower() == -4);

		BoxElem[*] boxes = { egui_plot::box_elem::new(1, egui_plot::box_spread::new(0, 1, 2, 3, 4)) };
		BoxPlot bp = egui_plot::box_plot::new("boxes", &boxes);
		b = ((PlotItem)&bp).bounds();
		assert(b.min().y == 0 && b.max().y == 4 && b.min().x == 0.875 && b.max().x == 1.125);

		PlotImage img = egui_plot::plot_image::new("img", epaint::TEXTURE_DEFAULT, { 0, 0 }, { 4, 2 });
		b = ((PlotItem)&img).bounds();
		assert(b.min().x == -2 && b.max().y == 1);

		Span span = egui_plot::span::new("span", 1, 2);
		b = ((PlotItem)&span).bounds();
		assert(!b.is_finite(), "spans don't affect auto bounds");

		FilledArea area = egui_plot::filled_area::new("area", { 0.0, 1.0, 2.0 }, { -1.0, 0.0, -1.0 }, { 1.0, 2.0, 1.0 });
		b = ((PlotItem)&area).bounds();
		assert(b.min().y == -1 && b.max().y == 2 && b.max().x == 2);

		Heatmap hm = egui_plot::heatmap::new({ 1.0, 2.0, 3.0, 4.0, 5.0, 6.0 }, 3).at({ 1, 1 });
		b = ((PlotItem)&hm).bounds();
		assert(b.min().x == 1 && b.max().x == 4 && b.max().y == 3);
		assert(egui_plot::heatmap::new({ 1.0, 2.0, 3.0 }, 2).values.len == 0, "cols must divide the values");

		Arrows ar = egui_plot::arrows::new("ar", series, series);
		assert(((PlotItem)&ar).bounds().max().x == 2);
		Polygon poly = egui_plot::polygon::new("poly", series);
		assert(((PlotItem)&poly).bounds().max().y == 4);
		Points p = egui_plot::points::new("p", series).id(42);
		assert(((PlotItem)&p).id() == item_id::new(42) && ((PlotItem)&p).id() != item_id::new("p"));
	};
}

fn void misc_types()
{
	@pool()
	{
		assert(item_id::new("a") == item_id::new("a") && item_id::new("a") != item_id::new("b") && item_id::new("") != 0);
		ItemIdSet set;
		assert(set.insert(item_id::new("x")) && !set.insert(item_id::new("x")) && set.size() == 1);
		assert(set.remove(item_id::new("x")) && set.is_empty());

		assert(egui_plot::format_number(3.0, 2) == "3");
		assert(egui_plot::format_number(3.25, 2) == "3.25");
		assert(egui_plot::format_number(3.5, 0) == "3.5", "at least one decimal");
		HoverPosition hp = { .kind = ELSEWHERE, .position = { 1, 2 } };
		assert(egui_plot::default_label_formatter(&hp)!! == "x = 1.000\ny = 2.000");
		assert(string::tformat("%s", egui_plot::line_style::dashed_loose()) == "Dashed(10.0 px)" ||
			string::tformat("%s", egui_plot::line_style::dashed_loose()).starts_with("Dashed(10"));
		assert(egui_plot::marker_shape::all().len == 10 && egui_plot::corner::all().len == 4);
		assert(egui_plot::coordinates_formatter::with_decimals(1).format({ 1, 2 }, plot_bounds::NOTHING) == "x: 1.0\ny: 2.0");
		assert(HPlacement.LEFT.to_placement() == Placement.LEFT_BOTTOM && Placement.RIGHT_TOP.to_vplacement() == VPlacement.TOP);
		AxisHints ah = egui_plot::axis_hints::new_x().label("time").max_digits(2);
		assert(ah.min_thickness_ == 24 && ah.label_spacing_.min == 60);
		// The dashed and dotted lines of the line styles
		List{Shape} shapes;
		shapes.init(tmem);
		egui_plot::line_style::dashed(10).style_line({ { 0, 0 }, { 100, 0 } }, path_stroke::new(1, color32::WHITE), false, &shapes);
		assert(shapes.len() == 7, "dashes of 10 with gaps of 6.18 on 100 points: %d", shapes.len());
		shapes.clear();
		egui_plot::line_style::dotted(10).style_line({ { 0, 0 }, { 100, 0 } }, path_stroke::new(1, color32::WHITE), false, &shapes);
		assert(shapes.len() == 10, "dots every 10 points: %d", shapes.len());
	};
}

// ---------------------------------------------------------------------------
// Whole plots

struct PlotState
{
	PlotResponse r;
	PlotPoint[2] small;
	PlotPoint[2] big;
	int mode;
	PlotBounds bounds;
	Rect plot_rect;
}

fn void plot_ui_bounds_modifications()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotState s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotState* s = user;
				s.r = egui_plot::plot::new("mods").show(ui, fn (PlotUi* p, void* user) {
					PlotState* s = user;
					switch (s.mode)
					{
						case 0: p.set_plot_bounds(plot_bounds::from_min_max({ 0, 0 }, { 10, 5 }));
						case 1: p.translate_bounds({ 1, 1 });
						case 2: p.zoom_bounds({ 2, 2 }, { 6, 3.5 });
						case 3: p.set_auto_bounds(true);
					}
					s.bounds = p.plot_bounds();
				}, s);
			}, user);
		};
		h.frame(f, &s);
		PlotBounds b = s.r.transform.bounds();
		assert(b.min().x == 0 && b.max().x == 10 && b.max().y == 5, "set bounds: %f %f", b.min().x, b.max().x);
		s.mode = 1;
		h.frame(f, &s);
		b = s.r.transform.bounds();
		assert(b.min().x == 1 && b.max().y == 6, "translated");
		s.mode = 2;
		h.frame(f, &s);
		b = s.r.transform.bounds();
		assert(approx(b.width(), 5) && approx(b.center().x, 6), "zoomed");
		s.mode = 3;
		h.frame(f, &s);
		b = s.r.transform.bounds();
		// Like Rust: the empty bounds are clamped to finite (inverted) values, then centered on 0 with size 1.
		assert(b.min().x == -0.5 && b.max().x == 0.5, "auto bounds of nothing: [-0.5, 0.5], got %f", b.min().x);
	};
}

fn void plot_legend_hides_items()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotState s = { .small = { { 0, 0 }, { 1, 1 } }, .big = { { 0, 0 }, { 100, 1 } } };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotState* s = user;
				Legend legend = egui_plot::legend::default_().position(LEFT_TOP);
				if (s.mode == 1) legend = legend.hidden_items({ item_id::new("b big") });
				s.r = egui_plot::plot::new("legend").id(id::new("legend_plot")).legend(legend).set_margin_fraction({ 0, 0 })
					.show(ui, fn (PlotUi* p, void* user) {
						PlotState* s = user;
						p.line(egui_plot::line::new("a small", egui_plot::plot_points::new(&s.small)));
						p.line(egui_plot::line::new("b big", egui_plot::plot_points::new(&s.big)));
					}, s);
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		assert(s.r.transform.bounds().max().x == 100, "both lines visible");

		// The first entry (sorted by name: "a small") is at the top left of the plot.
		Rect frame = s.r.transform.frame();
		Pos2 entry = frame.min + (Vec2){ 4 + 1 + 8 + 4, 4 + 1 + 4 + 6 };
		h.click(entry, f, &s);
		h.move_to({ 790, 590 });
		h.frame(f, &s);
		h.frame(f, &s);
		PlotMemory m = plot_memory::load(&h.ctx, id::new("legend_plot"))!!;
		assert(m.hidden_items.contains(item_id::new("a small")), "clicking the entry hides the item");
		assert(s.r.transform.bounds().max().x == 100);

		// Hiding the big line via the config: the auto bounds only fit the small one.
		s.mode = 1;
		h.frame(f, &s);
		h.frame(f, &s);
		assert(s.r.transform.bounds().max().x == 1, "hidden items don't count for auto bounds: %f", s.r.transform.bounds().max().x);
	};
}

fn void plot_box_zoom()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotState s = { .big = { { 0, 0 }, { 100, 100 } } };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotState* s = user;
				s.r = egui_plot::plot::new("zoom").show(ui, fn (PlotUi* p, void* user) {
					p.points(egui_plot::points::new("pts", egui_plot::plot_points::new(&((PlotState*)user).big)));
				}, s);
			}, user);
		};
		h.frame(f, &s);
		PlotTransform start = s.r.transform;
		Pos2 c = start.frame().center();
		Pos2 a = c - (Vec2){ 100, 80 };
		Pos2 b = c + (Vec2){ 60, 40 };
		h.move_to(a);
		h.frame(f, &s);
		h.press(a, SECONDARY);
		h.frame(f, &s);
		for (int i = 1; i <= 4; i++)
		{
			h.move_to(a + (b - a) * (0.25f * i));
			h.frame(f, &s);
		}
		assert(start.bounds().min().x == s.r.transform.bounds().min().x, "a secondary drag doesn't pan");
		// The axes may have changed the plot frame since the first frame: use the latest transform.
		start = s.r.transform;
		h.release(SECONDARY);
		h.frame(f, &s);
		h.frame(f, &s);
		PlotPoint pa = start.value_from_position(a);
		PlotPoint pb = start.value_from_position(b);
		PlotBounds z = s.r.transform.bounds();
		assert(approx(z.min().x, pa.x, 1e-3) && approx(z.max().x, pb.x, 1e-3), "x %f..%f vs %f..%f", z.min().x, z.max().x, pa.x, pb.x);
		assert(approx(z.min().y, pb.y, 1e-3) && approx(z.max().y, pa.y, 1e-3), "y %f..%f vs %f..%f", z.min().y, z.max().y, pb.y, pa.y);

		// Scrolling (without ctrl) pans.
		h.move_to(c);
		h.raw.events.push(event::mouse_wheel(POINT, { 0, 50 }, {}));
		for (int i = 0; i < 20; i++) h.frame(f, &s);
		assert(s.r.transform.bounds().min().y != z.min().y, "scrolling moves the view");
		assert(approx(s.r.transform.bounds().min().x, z.min().x, 1e-6), "a vertical scroll doesn't move x");
	};
}

fn void plot_linked_axes()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotState s = { .big = { { 0, 0 }, { 100, 100 } } };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotState* s = user;
				egui_plot::plot::new("a").height(100).default_x_bounds(0, 10).link_axis(id::new("group"), vec2b::new(true, false))
					.show(ui, null, null);
				s.r = egui_plot::plot::new("b").height(100).link_axis(id::new("group"), vec2b::new(true, false))
					.show(ui, fn (PlotUi* p, void* user) {
						p.points(egui_plot::points::new("pts", egui_plot::plot_points::new(&((PlotState*)user).big)));
					}, s);
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		h.frame(f, &s);
		PlotBounds b = s.r.transform.bounds();
		assert(b.min().x == 0 && b.max().x == 10, "x linked to plot a: %f..%f", b.min().x, b.max().x);
		assert(b.max().y > 100, "y still automatic");
	};
}

struct AllItemsState
{
	PlotResponse r;
	PlotPoint[5] pts;
	Bar[3] bars;
	BoxElem[2] boxes;
	double[6] heat;
	bool reference_line_added;
}


fn void plot_shows_every_item_type()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		AllItemsState s = {
			.pts = { { -2, -1 }, { -1, 1 }, { 0, 0 }, { 1, 2 }, { 2, 1 } },
			.bars = { egui_plot::bar::new(-1, 1), egui_plot::bar::new(0, 2), egui_plot::bar::new(1, -1) },
			.boxes = { egui_plot::box_elem::new(-1, egui_plot::box_spread::new(-1, 0, 0.5, 1, 2)),
			           egui_plot::box_elem::new(1, egui_plot::box_spread::new(-2, -1, 0, 1, 1.5)).horizontal() },
			.heat = { 1, 2, 3, 4, 5, 6 },
		};
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				AllItemsState* s = user;
				s.r = egui_plot::plot::new("all").legend(egui_plot::legend::default_().title("Items"))
					.x_axis_label("x").y_axis_label("y").x_axis_formatter(&plot_test_helpers::axis_fmt)
					.coordinates_formatter(LEFT_BOTTOM, egui_plot::coordinates_formatter::default_())
					.label_formatter(fn String?(HoverPosition* pos, void* user) => egui_plot::default_label_formatter(pos))
					.show_grid(vec2b::new(true, true)).clamp_grid(true).link_cursor(id::new("cursors"), true)
					.show(ui, fn (PlotUi* p, void* user) {
						AllItemsState* s = user;
						PlotPoints series = egui_plot::plot_points::new(&s.pts);
						p.line(egui_plot::line::new("line", series).fill(0).style(egui_plot::line_style::dashed_dense()));
						p.line(egui_plot::line::new("gradient", series).gradient_color(&plot_test_helpers::gradient, null, true).fill(-1));
						p.line(egui_plot::line::new("dense", egui_plot::plot_points::from_explicit_callback(&plot_test_helpers::square, null, -2, 2, 2000)));
						p.points(egui_plot::points::new("points", series).radius(4).stems(0));
						foreach (shape : egui_plot::marker_shape::all())
						{
							p.points(egui_plot::points::new("markers", series).shape(shape).radius(3).filled(false));
						}
						p.polygon(egui_plot::polygon::new("polygon", series).style(egui_plot::line_style::dotted_dense()));
						p.text(egui_plot::text::new("text", { 0, 1 }, "hello").anchor(emath::LEFT_BOTTOM).highlight(true));
						p.hline(egui_plot::hline::new("hline", 0.5));
						p.vline(egui_plot::vline::new("vline", 0.5).style(egui_plot::line_style::dotted_loose()));
						p.arrows(egui_plot::arrows::new("arrows", series, egui_plot::plot_points::from_ys_f64({ 0.0, 1.0, 0.0, 1.0, 0.0 })));
						p.image(egui_plot::plot_image::new("image", epaint::TEXTURE_DEFAULT, { 0, 0 }, { 1, 1 }).rotate(0.5).bg_fill(color32::WHITE).highlight(true));
						p.span(egui_plot::span::new("x span", -0.5, 0.5));
						p.span(egui_plot::span::new("y span", -0.5, 0.5).axis(Y).border_style(egui_plot::line_style::dashed_loose()));
						p.bar_chart(egui_plot::bar_chart::new("bars", &s.bars).width(0.3));
						p.box_plot(egui_plot::box_plot::new("boxes", &s.boxes));
						p.heatmap(egui_plot::heatmap::new(&s.heat, 3).at({ -2, -2 }).tile_size(0.5f, 0.5f).name("heat"));
						p.add(egui_plot::filled_area::new("area", { -2.0, 0.0, 2.0 }, { -1.0, -2.0, -1.0 }, { 0.0, 1.0, 0.0 }).stroke({ 1, color32::WHITE }));
					}, s);
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		PlotTransform t = s.r.transform;
		assert(t.bounds().min().x <= -2 && t.bounds().max().x >= 2);
		// Hover the point (1, 2): it's an item.
		Pos2 p = t.position_from_point({ 1, 2 });
		h.move_to(p);
		h.frame(f, &s);
		FullOutput out = h.frame(f, &s);
		assert(s.r.hovered_plot_item != item_id::NONE, "hovering a data point hovers an item");
		assert(out.shapes.len() > 50, "lots of shapes: %d", out.shapes.len());
		// Hover empty space, then leave.
		h.move_to(t.frame().min + (Vec2){ 2, 2 });
		h.frame(f, &s);
		h.move_to({ 799, 599 });
		h.frame(f, &s);
		assert(s.r.hovered_plot_item == item_id::NONE);
	};
}


<* Callbacks used by the tests (functions of a `@test` module would be run as tests). *>
module plot_test_helpers;
import egui_plot, ecolor, std::math @norecurse;

fn double[3] fixed_steps(GridInput input, void* user) => { 1.0, 5.0, 25.0 };
fn double square(double x, void* user) => x * x;
fn PlotPoint circle(double t, void* user) => { math::cos(t), math::sin(t) };
fn Color32 gradient(PlotPoint p, void* user) => p.y > 0 ? color32::WHITE : color32::BLACK;
fn String axis_fmt(GridMark mark, double[2] range, void* user) => string::tformat("<%.0f>", mark.value);

<*
 The ported Rust unit tests of private functions (grid.rs, items/series.rs) run inside the module.
*>
module egui_plot @test;
import emath, epaint, std::math @norecurse;


<* Rust: grid.rs `test_generate_marks`. *>
fn void test_generate_marks()
{
	@pool()
	{
		GridMark[] marks = generate_marks({ 0.01, 0.1, 1.0 }, { 2.855, 3.015 });
		GridMark[*] expected = {
			{ 2.86, 0.01 }, { 2.87, 0.01 }, { 2.88, 0.01 }, { 2.89, 0.01 }, { 2.90, 0.1 }, { 2.91, 0.01 },
			{ 2.92, 0.01 }, { 2.93, 0.01 }, { 2.94, 0.01 }, { 2.95, 0.01 }, { 2.96, 0.01 }, { 2.97, 0.01 },
			{ 2.98, 0.01 }, { 2.99, 0.01 }, { 3.00, 1.0 }, { 3.01, 0.01 },
		};
		assert(marks.len == expected.len, "Different lengths: got %d, expected %d", marks.len, expected.len);
		foreach (i, m : marks)
		{
			assert(math::abs(m.value - expected[i].value) < 1e-10 && m.step_size == expected[i].step_size,
				"Mismatch at index %d: %f/%f != %f/%f", i, m.value, m.step_size, expected[i].value, expected[i].step_size);
		}
	};
}

<* Rust: series.rs `culls_segments_outside_the_clip_x_range`. *>
fn void culls_segments_outside_the_clip_x_range()
{
	double[2] x_range = { 0.0, 1.0 };
	assert(!segment_intersects_x_range({ -2.0, 0.0 }, { -1.0, 0.0 }, x_range));
	assert(segment_intersects_x_range({ -1.0, 0.0 }, { 0.0, 0.0 }, x_range));
}

<* Rust: series.rs `bands_points_more_than_a_pixel_from_the_bucket_start`. *>
fn void bands_points_more_than_a_pixel_from_the_bucket_start()
{
	@pool()
	{
		BandPoint[] b = band_points({ { 0.0f, 2.0f }, { 0.4f, -1.0f }, { 1.01f, 3.0f } });
		assert(b.len == 2, "got %d band points", b.len);
		assert(b[0].x == 0.0f && b[0].y.min == -1.0f && b[0].y.max == 2.0f);
		assert(b[1].x == 1.01f && b[1].y.min == 3.0f && b[1].y.max == 3.0f);
	};
}

<* Rust: series.rs `bands_keep_points_more_than_a_pixel_apart`. *>
fn void bands_keep_points_more_than_a_pixel_apart()
{
	@pool()
	{
		BandPoint[] b = band_points({ { 0.0f, 2.0f }, { 1.01f, -1.0f } });
		assert(b.len == 2, "got %d band points", b.len);
		assert(b[0].x == 0.0f && b[0].y.min == 2.0f && b[0].y.max == 2.0f);
		assert(b[1].x == 1.01f && b[1].y.min == -1.0f && b[1].y.max == -1.0f);
	};
}

<* Rust: `next_power` (private). *>
fn void next_power_rounds_up()
{
	assert(math::abs(next_power(0.02, 10) - 0.1) < 1e-12);
	assert(math::abs(next_power(100, 10) - 100) < 1e-9);
}

