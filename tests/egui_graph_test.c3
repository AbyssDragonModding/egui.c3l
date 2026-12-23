<*
 Data and logic tests of egui_graph: the Rust tests of `bezier.rs`, `paint.rs` and the pure helpers of `lib.rs`
 (view math, dot grid, snapping, alignment, auto-pan), plus checks of `NodeId` hashing, `EdgeShape` and the socket
 layout helpers. Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_graph/**' tests/egui_graph_test.c3
*>
module egui_graph_test;
import egui_graph, egui_graph::paint, egui, emath, std::math @norecurse;

fn Pos2 pos(float x, float y) => { x, y };
fn Vec2 vec(float x, float y) => { x, y };
fn bool near(float a, float b, float eps = 1e-4f) => math::abs(a - b) < eps;
fn bool pos_near(Pos2 a, Pos2 b, float eps = 1e-4f) => (a - b).length() < eps;

// ----------------------------------------------------------------------------
// bezier.rs

fn void no_waypoints_matches_cubic() @test
{
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(100, 50), vec(-1, 0) };
	Path path = path::from_edge_points_via(a, {}, b, 0.5f);
	Cubic cubic = cubic::from_edge_points(a, b, 0.5f);
	assert(path.segments().len == 1);
	Cubic seg = path.segments()[0];
	assert(seg.from == cubic.from);
	assert(seg.ctrl1 == cubic.ctrl1);
	assert(seg.ctrl2 == cubic.ctrl2);
	assert(seg.to == cubic.to);
}

fn void path_passes_through_waypoints() @test
{
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(200, 0), vec(-1, 0) };
	Pos2[1] waypoints = { pos(100, 60) };
	Path path = path::from_edge_points_via(a, &waypoints, b, 0.5f);
	assert(path.segments().len == 2);
	// The joint sits exactly on the waypoint.
	assert(path.segments()[0].to == waypoints[0]);
	assert(path.segments()[1].from == waypoints[0]);
}

fn void joints_are_smooth() @test
{
	// C1 continuity: the handles either side of a joint are collinear.
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(300, 40), vec(-1, 0) };
	Pos2[2] waypoints = { pos(120, 80), pos(210, -30) };
	Path path = path::from_edge_points_via(a, &waypoints, b, 0.5f);
	Cubic[] segs = path.segments();
	for (sz i = 0; i + 1 < segs.len; i++)
	{
		Pos2 joint = segs[i].to;
		Vec2 into = (joint - segs[i].ctrl2).normalize();
		Vec2 out = (segs[i + 1].ctrl1 - joint).normalize();
		assert((into - out).length() < 1e-4f);
	}
}

fn void waypoint_tangents_are_flow_aligned() @test
{
	// Flow along +x: the handles at each waypoint stay horizontal.
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(300, 0), vec(-1, 0) };
	Pos2[1] waypoints = { pos(150, 100) };
	Path path = path::from_edge_points_via(a, &waypoints, b, 0.5f);
	assert(path.segments()[0].ctrl2.y == waypoints[0].y);
	assert(path.segments()[1].ctrl1.y == waypoints[0].y);
}

fn void degenerate_waypoints_collapse_to_direct_curve() @test
{
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(100, 0), vec(-1, 0) };
	// Waypoints coinciding with the endpoints are dropped.
	Pos2[2] waypoints = { pos(0, 0), pos(100, 0) };
	Path path = path::from_edge_points_via(a, &waypoints, b, 0.5f);
	assert(path.segments().len == 1);
	foreach (p : path.flatten(5.0f)) assert(math::is_finite(p.x) && math::is_finite(p.y));
}

fn void cubic_flatten_closest_and_bounds() @test
{
	Cubic c = cubic::line(pos(0, 0), pos(100, 0));
	Pos2[] pts = c.flatten(10.0f);
	assert(pts.len == 11);
	assert(pts[0] == pos(0, 0) && pts[^1] == pos(100, 0));
	assert(pos_near(c.closest_point(10.0f, pos(42, 30)), pos(40, 0), 1e-3f));
	Rect bounds = c.max_bounds();
	assert(bounds.min == pos(0, 0) && bounds.max == pos(100, 0));
	assert(c.intersects_rect(5.0f, rect::from_min_max(pos(40, -5), pos(60, 5))));
	assert(!c.intersects_rect(5.0f, rect::from_min_max(pos(40, 5), pos(60, 15))));
}

fn void step_path_runs_along_the_flow() @test
{
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(200, 100), vec(-1, 0) };
	Path path = path::step_via(a, {}, b, 10.0f);
	Pos2[] pts = path.flatten(2.0f);
	assert(pts[0] == pos(0, 0));
	assert(pos_near(pts[^1], pos(200, 100), 1e-3f));
	// The path leaves and enters the sockets along the flow.
	assert(near(pts[1].y, 0.0f, 1e-3f));
	assert(near(pts[^2].y, 100.0f, 1e-3f));
}

// ----------------------------------------------------------------------------
// paint.rs

fn void offset_zero_and_degenerate_inputs_unchanged() @test
{
	Pos2[2] pts = { pos(0, 0), pos(10, 0) };
	Pos2[] o = paint::offset_polyline(&pts, 0.0f);
	assert(o.len == 2 && o[0] == pts[0] && o[1] == pts[1]);
	assert(paint::offset_polyline({}, 2.0f).len == 0);
	Pos2[] one = paint::offset_polyline(pts[:1], 2.0f);
	assert(one.len == 1 && one[0] == pts[0]);
}

fn void offset_straight_line_shifts_perpendicular() @test
{
	Pos2[3] pts = { pos(0, 0), pos(5, 0), pos(10, 0) };
	Pos2[] off = paint::offset_polyline(&pts, 2.0f);
	foreach (i, o : off) assert(pos_near(o, pts[i] + vec(0, 2)));
}

fn void offset_right_angle_corner_averages_directions() @test
{
	Pos2[3] pts = { pos(0, 0), pos(10, 0), pos(10, 10) };
	Pos2[] off = paint::offset_polyline(&pts, 2.0f);
	assert(pos_near(off[0], pos(0, 2)));
	float d = (float)(1.0 / math::SQRT2);
	assert(pos_near(off[1], pts[1] + vec(-d, d) * 2.0f));
	assert(pos_near(off[2], pos(8, 10)));
}

fn void parallel_polylines_centre_and_symmetry() @test
{
	Pos2[2] pts = { pos(0, 0), pos(10, 0) };
	assert(paint::parallel_polylines(&pts, 0, 3.0f).len == 0);
	Pos2[][] single = paint::parallel_polylines(&pts, 1, 3.0f);
	assert(single.len == 1 && single[0].len == 2 && single[0][0] == pts[0] && single[0][1] == pts[1]);
	Pos2[][] strands = paint::parallel_polylines(&pts, 3, 3.0f);
	assert(strands.len == 3);
	assert(strands[1][0] == pts[0] && strands[1][1] == pts[1]);
	foreach (i, a : strands[0])
	{
		Pos2 b = strands[2][i];
		// Outer strands sit symmetrically about the centre.
		assert(pos_near(pos(a.x, -a.y), b));
	}
}

fn void hatch_marks_space_and_orient() @test
{
	Pos2[2] pts = { pos(0, 0), pos(30, 0) };
	paint::Tick[] ticks = paint::hatch_marks(&pts, 10.0f, 8.0f, 0.0f);
	assert(ticks.len == 3);
	foreach (i, t : ticks)
	{
		float x = 5.0f + (float)i * 10.0f;
		assert(pos_near(t[0], pos(x, -4)));
		assert(pos_near(t[1], pos(x, 4)));
	}
	// A forward lean tilts the tick toward the travel direction.
	paint::Tick[] leaned = paint::hatch_marks(&pts, 10.0f, 8.0f, 0.5f);
	assert(leaned[0][1].x > leaned[0][0].x, "top end leans forward");
}

fn void hatch_marks_degenerate_inputs_empty() @test
{
	Pos2[2] pts = { pos(0, 0), pos(10, 0) };
	assert(paint::hatch_marks(&pts, 0.0f, 8.0f, 0.0f).len == 0);
	assert(paint::hatch_marks(pts[:1], 10.0f, 8.0f, 0.0f).len == 0);
}

// ----------------------------------------------------------------------------
// node.rs: NodeId

fn void node_id_new_is_stable() @test
{
	// The ids Rust's `NodeId::new` makes from the same values (SipHash-1-3 with zero keys).
	assert(node_id::new("node_1").value() == 0x8448cd7200baabf5);
	assert(node_id::new("").value() == 0x30406ea523c53def);
	assert(node_id::new("a longer id that spans several words").value() == 0x8d53347dbcaf72d1);
	SipHasher13 h = siphash13::new();
	h.write_u64(0);
	assert(node_id::from_u64(h.finish()).value() == 0xbd60acb658c79e45);
	h = siphash13::new();
	h.write_str("graph");
	h.write_u32(7);
	assert(h.finish() == 0x6771a91e081e9a6b);
	// Distinct ids for distinct values, and the same for the same.
	assert(node_id::new("a") != node_id::new("b"));
	assert(node_id::new("a") == node_id::new("a"));
	assert(node::new("node_1").id == node_id::new("node_1"));
}

// ----------------------------------------------------------------------------
// edge.rs: EdgeShape

fn void edge_shape_constructors() @test
{
	assert(edge_shape::DEFAULT == edge_shape::bezier(cubic::DEFAULT_CURVATURE));
	assert(edge_shape::bezier(0.3f).max_handle == edge_shape::DEFAULT_MAX_HANDLE);
	assert(edge_shape::flow(0.3f).min_span == edge_shape::DEFAULT_MIN_SPAN);
	assert(edge_shape::step().radius == edge_shape::DEFAULT_RADIUS);
	assert(edge_shape::step() != edge_shape::step_with(4.0f));
	assert(edge_shape::flow(0.5f) != edge_shape::bezier(0.5f));
	// A zero curvature is a straight line in every curved shape.
	PosNormal a = { pos(0, 0), vec(1, 0) };
	PosNormal b = { pos(100, 50), vec(-1, 0) };
	foreach (shape : (EdgeShape[]){ edge_shape::bezier(0.0f), edge_shape::flow(0.0f) })
	{
		Path p = shape.path(a, {}, b);
		Cubic c = p.segments()[0];
		assert(c.ctrl1 == a.pos && c.ctrl2 == b.pos);
	}
	// The default handles are capped at `max_handle`.
	PosNormal far = { pos(1000, 0), vec(-1, 0) };
	Cubic c = edge_shape::DEFAULT.path(a, {}, far).segments()[0];
	assert(near(c.ctrl1.x, edge_shape::DEFAULT_MAX_HANDLE));
}

// ----------------------------------------------------------------------------
// socket layout helpers

fn void evenly_spaced_offsets() @test
{
	float[] none = egui_graph::evenly_spaced_cross_offsets(0, 100.0f, 10.0f);
	assert(none.len == 0);
	float[] one = egui_graph::evenly_spaced_cross_offsets(1, 100.0f, 10.0f);
	assert(one.len == 1 && near(one[0], 10.0f));
	float[] three = egui_graph::evenly_spaced_cross_offsets(3, 100.0f, 10.0f);
	assert(three.len == 3 && near(three[0], 10.0f) && near(three[1], 50.0f) && near(three[2], 90.0f));
	Rect r = rect::from_min_max(pos(0, 0), pos(40, 100));
	assert(egui_graph::socket_pos(LEFT_TO_RIGHT, r, true, 30.0f) == pos(0, 30));
	assert(egui_graph::socket_pos(LEFT_TO_RIGHT, r, false, 30.0f) == pos(40, 30));
	assert(egui_graph::socket_pos(TOP_DOWN, r, true, 20.0f) == pos(20, 0));
	assert(egui_graph::socket_pos(BOTTOM_UP, r, true, 20.0f) == pos(20, 100));
}

// ----------------------------------------------------------------------------
// lib.rs: view math

<* The scale egui's `Scene` would apply when fitting `scene_rect` into a viewport of `size`. *>
fn float fit_scale(Vec2 size, Rect scene_rect)
{
	Vec2 s = size / scene_rect.size();
	return math::min(s.x, s.y);
}

fn void preserves_scale_and_center_on_resize() @test
{
	Rangef unbounded = rangef::new(0.0f, float::inf);
	Rect scene = rect::from_center_size(pos(10, 20), vec(100, 80));
	Vec2 prev = vec(300, 240);
	Vec2 cur = vec(600, 240);
	float scale_before = fit_scale(prev, scene);
	Rect out = egui_graph::maintain_zoom_scene_rect(scene, prev, cur, unbounded);
	assert(near(fit_scale(cur, out), scale_before));
	assert((out.center() - scene.center()).length() < 1e-4f);
}

fn void noop_when_size_unchanged() @test
{
	Rangef r = rangef::new(0.0f, float::inf);
	Rect scene = rect::from_center_size(pos(0, 0), vec(100, 100));
	Vec2 size = vec(200, 200);
	Rect out = egui_graph::maintain_zoom_scene_rect(scene, size, size, r);
	assert(out.min == scene.min && out.max == scene.max);
}

fn void noop_on_degenerate_scene_rect() @test
{
	Rangef r = rangef::new(0.0f, float::inf);
	Vec2 prev = vec(200, 200);
	Vec2 cur = vec(400, 200);
	Rect zero = rect::from_center_size(pos(0, 0), vec(0, 100));
	Rect out = egui_graph::maintain_zoom_scene_rect(zero, prev, cur, r);
	assert(out.min == zero.min && out.max == zero.max);
	Rect nan = rect::from_center_size(pos(0, 0), vec(float::nan, 100));
	out = egui_graph::maintain_zoom_scene_rect(nan, prev, cur, r);
	assert(out.min.x != out.min.x && out.max.x != out.max.x);
	assert(out.min.y == nan.min.y);
	assert(out.max.y == nan.max.y);
}

fn void clamps_to_zoom_range() @test
{
	Rangef range = rangef::new(0.25f, 1.0f);
	Rect scene = rect::from_center_size(pos(0, 0), vec(100, 100));
	Rect out = egui_graph::maintain_zoom_scene_rect(scene, vec(10, 10), vec(200, 200), range);
	assert(near(fit_scale(vec(200, 200), out), 0.25f));
}

fn void dot_grid_step_bounds_dot_count() @test
{
	float base = 18.0f;
	Rect small = rect::from_min_size(pos(0, 0), vec(1920, 1080));
	assert(egui_graph::dot_grid_step(base, small) == base);
	foreach (scale : (float[]){ 4.0f, 16.0f, 256.0f, 1e6f })
	{
		Rect r = rect::from_min_size(pos(0, 0), vec(3000.0f * scale, 1600.0f * scale));
		float step = egui_graph::dot_grid_step(base, r);
		float dots = (r.width() / step) * (r.height() / step);
		assert(dots <= 16_384.0f);
		float l = math::log2(step / base);
		assert(l - math::floor(l) == 0.0f, "not a power of two");
	}
	Rect inf = rect::from_min_size(pos(0, 0), vec(float::inf, 100));
	assert(egui_graph::dot_grid_step(base, inf) > 0.0f);
}

// ----------------------------------------------------------------------------
// lib.rs: snapping

fn void snap_round_and_floor() @test
{
	assert(egui_graph::snap_f32(ROUND, 1.0f, 2.4f) == 2.0f);
	assert(egui_graph::snap_f32(ROUND, 1.0f, 2.6f) == 3.0f);
	assert(egui_graph::snap_f32(FLOOR, 1.0f, 2.9f) == 2.0f);
	assert(egui_graph::snap_f32(FLOOR, 1.0f, -0.1f) == -1.0f);
	assert(egui_graph::snap_f32(ROUND, 1.0f, -0.4f) == 0.0f);
	assert(egui_graph::snap_f32(ROUND, 8.0f, 11.0f) == 8.0f);
	assert(egui_graph::snap_f32(ROUND, 8.0f, 13.0f) == 16.0f);
	assert(egui_graph::snap_f32(FLOOR, 8.0f, 15.0f) == 8.0f);
}

fn void snap_is_idempotent() @test
{
	foreach (mode : (Snap[]){ ROUND, FLOOR })
	{
		foreach (step : (float[]){ 1.0f, 8.0f })
		{
			foreach (v : (float[]){ 2.4f, 2.6f, -0.1f, 13.0f, 100.49f })
			{
				float once = egui_graph::snap_f32(mode, step, v);
				assert(egui_graph::snap_f32(mode, step, once) == once);
			}
		}
	}
}

fn void snap_guards_bad_inputs() @test
{
	assert(egui_graph::snap_f32(ROUND, 0.0f, 3.7f) == 3.7f);
	assert(egui_graph::snap_f32(ROUND, -1.0f, 3.7f) == 3.7f);
	assert(egui_graph::snap_f32(ROUND, float::nan, 3.7f) == 3.7f);
	float inf = egui_graph::snap_f32(ROUND, 1.0f, float::inf);
	assert(inf == float::inf);
	float nan = egui_graph::snap_f32(ROUND, 1.0f, float::nan);
	assert(nan != nan);
	assert(egui_graph::snap_pos(ROUND, 1.0f, pos(2.4f, 2.6f)) == pos(2, 3));
	assert(egui_graph::snap_vec(FLOOR, 1.0f, vec(2.4f, 2.6f)) == vec(2, 2));
}

// ----------------------------------------------------------------------------
// lib.rs: alignment

fn Rect rect_(float x, float y, float w, float h) => rect::from_min_size(pos(x, y), vec(w, h));

const AlignTargets EDGES = { .edges = true };
const AlignTargets CENTERS = { .centers = true };

<* `align_adjust` reduced to the per-axis adjustments; NaN stands for none. *>
fn float[<2>] align(AlignTargets targets, Rect[] sel, Rect[] refs, Vec2 raw, float threshold)
{
	AlignAxes l = egui_graph::align_adjust(targets, sel, refs, raw, threshold);
	return { l.x.has ? l.x.line.adjust : float::nan, l.y.has ? l.y.line.adjust : float::nan };
}

fn bool is_none(float v) => v != v;

fn void align_no_candidates() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	float[<2>] a = align(EDGES, &sel, {}, vec(0, 0), 5.0f);
	assert(is_none(a.x) && is_none(a.y));
	Rect[1] refs = { rect_(0, 0, 10, 10) };
	a = align(EDGES, {}, &refs, vec(0, 0), 5.0f);
	assert(is_none(a.x) && is_none(a.y));
}

fn void align_edge_within_and_beyond_threshold() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] near_ = { rect_(2, 100, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &near_, vec(0, 0), 5.0f);
	assert(a.x == 2.0f && is_none(a.y));
	Rect[1] far = { rect_(20, 200, 10, 10) };
	a = align(EDGES, &sel, &far, vec(0, 0), 5.0f);
	assert(is_none(a.x) && is_none(a.y));
}

fn void align_touching_edge() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] refs = { rect_(12, 100, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &refs, vec(0, 0), 5.0f);
	assert(a.x == 2.0f && is_none(a.y));
}

fn void align_closest_candidate_wins() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[2] refs = { rect_(4, 100, 10, 10), rect_(2, 200, 10, 10) };
	assert(align(EDGES, &sel, &refs, vec(0, 0), 5.0f).x == 2.0f);
}

fn void align_axes_independent() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] x_only = { rect_(3, 200, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &x_only, vec(0, 0), 5.0f);
	assert(a.x == 3.0f && is_none(a.y));
	Rect[1] y_only = { rect_(200, 3, 10, 10) };
	a = align(EDGES, &sel, &y_only, vec(0, 0), 5.0f);
	assert(is_none(a.x) && a.y == 3.0f);
}

fn void align_centers_only() @test
{
	Rect[1] sel = { rect_(0, 0, 20, 10) };
	Rect[1] refs = { rect_(6, 100, 8, 10) };
	float[<2>] a = align(CENTERS, &sel, &refs, vec(0, 0), 5.0f);
	assert(a.x == 0.0f && is_none(a.y));
	a = align(EDGES, &sel, &refs, vec(0, 0), 5.0f);
	assert(is_none(a.x) && is_none(a.y));
}

fn void align_uses_group_bbox_union() @test
{
	Rect[2] sel = { rect_(0, 0, 10, 10), rect_(20, 0, 10, 10) };
	Rect[1] refs = { rect_(28, 200, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &refs, vec(0, 0), 5.0f);
	assert(a.x == -2.0f && is_none(a.y));
}

fn void align_applies_raw_delta() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] refs = { rect_(102, 100, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &refs, vec(100, 0), 5.0f);
	assert(a.x == 2.0f && is_none(a.y));
}

fn void align_threshold_guards() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] refs = { rect_(0, 0, 10, 10) };
	float[<2>] a = align(EDGES, &sel, &refs, vec(0, 0), 0.0f);
	assert(is_none(a.x) && is_none(a.y));
	a = align(EDGES, &sel, &refs, vec(0, 0), float::nan);
	assert(is_none(a.x) && is_none(a.y));
}

fn void align_deterministic_tie_break() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[2] refs = { rect_(-2, 100, 10, 10), rect_(2, 200, 10, 10) };
	assert(align(EDGES, &sel, &refs, vec(0, 0), 5.0f).x == -2.0f);
}

fn void align_line_geometry() @test
{
	Rect[1] sel = { rect_(0, 0, 10, 10) };
	Rect[1] refs = { rect_(2, 20, 10, 8) };
	AlignAxes l = egui_graph::align_adjust(EDGES, &sel, &refs, vec(0, 0), 5.0f);
	assert(l.x.has, "x axis should align");
	assert(l.x.line.adjust == 2.0f);
	assert(l.x.line.pos == 2.0f);
	assert(l.x.line.span.min == 0.0f && l.x.line.span.max == 28.0f);
	assert(!l.y.has);
}

<* A node with one input at `input` and one output at `output`. *>
fn AlignSockets sockets(egui::Direction flow, Pos2 input, Pos2 output)
{
	Pos2[] ins = mem::temp_array(Pos2, 1);
	Pos2[] outs = mem::temp_array(Pos2, 1);
	ins[0] = input;
	outs[0] = output;
	return { flow, ins, outs };
}

fn float[<2>] socket_align(AlignSockets[] sel, AlignSockets[] refs, Vec2 raw)
{
	AlignAxes l = egui_graph::socket_align_adjust(sel, refs, raw, 5.0f);
	return { l.x.has ? l.x.line.adjust : float::nan, l.y.has ? l.y.line.adjust : float::nan };
}

fn void socket_align_output_to_input_below() @test
{
	AlignSockets[1] sel = { sockets(TOP_DOWN, pos(10, 0), pos(10, 20)) };
	AlignSockets[1] below = { sockets(TOP_DOWN, pos(13, 50), pos(13, 70)) };
	float[<2>] a = socket_align(&sel, &below, vec(0, 0));
	assert(a.x == 3.0f && is_none(a.y));
	AlignSockets[1] above = { sockets(TOP_DOWN, pos(13, -70), pos(13, -50)) };
	a = socket_align(&sel, &above, vec(0, 0));
	assert(a.x == 3.0f && is_none(a.y));
	AlignSockets[1] far = { sockets(TOP_DOWN, pos(112, 50), pos(112, 70)) };
	a = socket_align(&sel, &far, vec(100, 0));
	assert(a.x == 2.0f && is_none(a.y));
}

fn void socket_align_needs_flow_order_and_range() @test
{
	AlignSockets[1] sel = { sockets(TOP_DOWN, pos(10, 0), pos(10, 20)) };
	AlignSockets[1] beside = { sockets(TOP_DOWN, pos(13, 0), pos(13, 20)) };
	float[<2>] a = socket_align(&sel, &beside, vec(0, 0));
	assert(is_none(a.x) && is_none(a.y));
	AlignSockets[1] wide = { sockets(TOP_DOWN, pos(16, 50), pos(16, 70)) };
	a = socket_align(&sel, &wide, vec(0, 0));
	assert(is_none(a.x) && is_none(a.y));
	AlignSockets[1] across = { sockets(LEFT_TO_RIGHT, pos(13, 50), pos(13, 70)) };
	a = socket_align(&sel, &across, vec(0, 0));
	assert(is_none(a.x) && is_none(a.y));
}

fn void socket_align_follows_the_flow_axis() @test
{
	AlignSockets[1] sel = { sockets(LEFT_TO_RIGHT, pos(0, 10), pos(20, 10)) };
	AlignSockets[1] next = { sockets(LEFT_TO_RIGHT, pos(50, 12), pos(70, 12)) };
	float[<2>] a = socket_align(&sel, &next, vec(0, 0));
	assert(is_none(a.x) && a.y == 2.0f);
}

fn void socket_align_group_takes_the_closest_match() @test
{
	AlignSockets[2] sel = { sockets(TOP_DOWN, pos(0, 0), pos(0, 20)), sockets(TOP_DOWN, pos(40, 0), pos(40, 20)) };
	AlignSockets[2] below = { sockets(TOP_DOWN, pos(4, 50), pos(4, 70)), sockets(TOP_DOWN, pos(39, 50), pos(39, 70)) };
	float[<2>] a = socket_align(&sel, &below, vec(0, 0));
	assert(a.x == -1.0f && is_none(a.y));
}

fn void socket_align_line_runs_between_the_sockets() @test
{
	AlignSockets[1] sel = { sockets(TOP_DOWN, pos(10, 0), pos(10, 20)) };
	AlignSockets[1] below = { sockets(TOP_DOWN, pos(12, 50), pos(12, 70)) };
	AlignAxes l = egui_graph::socket_align_adjust(&sel, &below, vec(0, 0), 5.0f);
	assert(l.x.has, "x axis should align");
	assert(l.x.line.pos == 12.0f);
	assert(l.x.line.span.min == 20.0f && l.x.line.span.max == 50.0f);
}

fn AlignLineOpt line(float adjust) => { true, { adjust, 0.0f, rangef::new(0.0f, 1.0f) } };

fn void nearer_prefers_the_smaller_adjust_then_the_first() @test
{
	AlignLineOpt none;
	assert(egui_graph::nearer(line(3.0f), line(-1.0f)).line.adjust == -1.0f);
	assert(egui_graph::nearer(line(2.0f), line(-2.0f)).line.adjust == 2.0f);
	AlignLineOpt r = egui_graph::nearer(none, line(1.0f));
	assert(r.has && r.line.adjust == 1.0f);
	assert(!egui_graph::nearer(none, none).has);
}

fn void infer_alignment_from_spread() @test
{
	Pos2[3] column = { pos(0, 0), pos(1, 50), pos(-1, 100) };
	assert(egui_graph::infer_alignment(&column) == COLUMN);
	Pos2[3] row = { pos(0, 0), pos(50, 1), pos(100, -1) };
	assert(egui_graph::infer_alignment(&row) == ROW);
	Pos2[2] tied = { pos(5, 5), pos(5, 5) };
	assert(egui_graph::infer_alignment(&tied) == COLUMN);
	Pos2[3] with_nan = { pos(float::nan, float::nan), pos(0, 0), pos(0, 80) };
	assert(egui_graph::infer_alignment(&with_nan) == COLUMN);
}

struct Row
{
	ulong id;
	float x, y, w, h;
}

<* Build a layout/sizes pair from `(id, x, y, w, h)` rows (tmem). *>
fn void nodes(Row[] rows, egui_graph::Layout* layout, NodeSizes* sizes)
{
	layout.init(tmem);
	sizes.init(tmem);
	foreach (r : rows)
	{
		NodeId id = node_id::from_u64(r.id);
		layout.set(id, pos(r.x, r.y));
		sizes.set(id, vec(r.w, r.h));
	}
}

fn Pos2 at(egui_graph::Layout* layout, ulong id) => layout.get(node_id::from_u64(id))!!;

fn void align_nodes_centers_to_mean() @test
{
	egui_graph::Layout layout;
	NodeSizes sizes;
	nodes({ { 0, 0, 0, 10, 10 }, { 1, 1, 50, 20, 10 }, { 2, 3, 100, 10, 10 } }, &layout, &sizes);
	NodeId[3] ids = { node_id::from_u64(0), node_id::from_u64(1), node_id::from_u64(2) };
	Alignment al = egui_graph::align_nodes(&layout, &ids, &sizes, CENTER)!!;
	assert(al == COLUMN);
	float[3] widths = { 10, 20, 10 };
	foreach (i, w : widths) assert(near(at(&layout, (ulong)i).x + w / 2.0f, 8.0f));
	assert(at(&layout, 1).y == 50.0f);
}

fn void align_nodes_min_and_max() @test
{
	Row[2] rows = { { 0, 0, 0, 10, 10 }, { 1, 4, 80, 30, 10 } };
	NodeId[2] ids = { node_id::from_u64(0), node_id::from_u64(1) };
	egui_graph::Layout layout;
	NodeSizes sizes;
	nodes(&rows, &layout, &sizes);
	(void)egui_graph::align_nodes(&layout, &ids, &sizes, MIN);
	assert(near(at(&layout, 0).x, 2.0f));
	assert(near(at(&layout, 1).x, 2.0f));
	egui_graph::Layout layout2;
	NodeSizes sizes2;
	nodes(&rows, &layout2, &sizes2);
	(void)egui_graph::align_nodes(&layout2, &ids, &sizes2, MAX);
	assert(near(at(&layout2, 0).x + 10.0f, 22.0f));
	assert(near(at(&layout2, 1).x + 30.0f, 22.0f));
}

fn void align_nodes_explicit_overrides_inference() @test
{
	egui_graph::Layout layout;
	NodeSizes sizes;
	nodes({ { 0, 0, 0, 10, 10 }, { 1, 1, 100, 10, 10 } }, &layout, &sizes);
	NodeId[2] ids = { node_id::from_u64(0), node_id::from_u64(1) };
	Alignment row = ROW;
	assert(egui_graph::align_nodes(&layout, &ids, &sizes, MIN, &row)!! == ROW);
	assert(at(&layout, 0).y == 50.0f);
	assert(at(&layout, 1).y == 50.0f);
}

fn void align_nodes_needs_two_nodes() @test
{
	egui_graph::Layout layout;
	NodeSizes sizes;
	nodes({ { 0, 7, 7, 10, 10 } }, &layout, &sizes);
	NodeId[1] lone = { node_id::from_u64(0) };
	assert(!@ok(egui_graph::align_nodes(&layout, &lone, &sizes, CENTER)));
	NodeId[2] missing = { node_id::from_u64(0), node_id::from_u64(99) };
	assert(!@ok(egui_graph::align_nodes(&layout, &missing, &sizes, CENTER)));
	assert(layout.len() == 1 && at(&layout, 0) == pos(7, 7));
}

// ----------------------------------------------------------------------------
// lib.rs: auto-pan math

const Rect SCREEN = { { 0, 0 }, { 800, 600 } };

fn Vec2 velocity(Pos2 ptr) => egui_graph::auto_pan_velocity(auto_pan::DEFAULT, SCREEN, ptr);

fn void velocity_is_zero_away_from_the_edges() @test
{
	assert(velocity(SCREEN.center()) == vec(0, 0));
	assert(velocity(pos(33, 33)) == vec(0, 0));
	assert(velocity(pos(767, 567)) == vec(0, 0));
}

fn void velocity_grows_toward_each_edge() @test
{
	float margin = auto_pan::DEFAULT.margin;
	float max_speed = auto_pan::DEFAULT.max_speed;
	float half = max_speed * 0.5f;
	Pos2 mid = SCREEN.center();
	assert(velocity(pos(SCREEN.max.x - margin * 0.5f, mid.y)) == vec(half, 0));
	assert(velocity(pos(margin * 0.5f, mid.y)) == vec(-half, 0));
	assert(velocity(pos(mid.x, margin * 0.5f)) == vec(0, -half));
	assert(velocity(pos(mid.x, SCREEN.max.y - margin * 0.5f)) == vec(0, half));
	assert(velocity(pos(SCREEN.max.x, mid.y)) == vec(max_speed, 0));
	assert(velocity(pos(-100, mid.y)) == vec(-max_speed, 0));
	assert(velocity(SCREEN.max) == vec(max_speed, max_speed));
}

fn void velocity_is_zero_for_a_bad_config() @test
{
	AutoPan[3] configs = { { 0.0f, 1000.0f }, { 32.0f, 0.0f }, { float::nan, 1000.0f } };
	foreach (c : configs) assert(egui_graph::auto_pan_velocity(c, SCREEN, SCREEN.max) == vec(0, 0));
}

fn void pan_scene_rect_pans_by_screen_pixels() @test
{
	Rangef unbounded = rangef::new(0.0f, float::inf);
	Rect scene = rect::from_min_size(pos(0, 0), vec(100, 100));
	Rect out = egui_graph::pan_scene_rect(scene, vec(200, 200), unbounded, vec(10, -4));
	Rect expected = scene.translate(vec(5, -2));
	assert(out.min == expected.min && out.max == expected.max);
	out = egui_graph::pan_scene_rect(scene, vec(10, 10), rangef::new(0.25f, 1.0f), vec(10, 0));
	expected = scene.translate(vec(40, 0));
	assert(out.min == expected.min && out.max == expected.max);
}

fn void pan_scene_rect_skips_degenerate_inputs() @test
{
	Rangef unbounded = rangef::new(0.0f, float::inf);
	Vec2 size = vec(200, 200);
	Rect zero = rect::from_min_size(pos(0, 0), vec(0, 100));
	Rect out = egui_graph::pan_scene_rect(zero, size, unbounded, vec(1, 1));
	assert(out.min == zero.min && out.max == zero.max);
	Rect scene = rect::from_min_size(pos(0, 0), vec(100, 100));
	out = egui_graph::pan_scene_rect(scene, size, unbounded, vec(float::nan, 0));
	assert(out.min == scene.min && out.max == scene.max);
}

fn void immutable_graph_pans_only_for_selection() @test
{
	Socket socket = { node_id::from_u64(0), OUTPUT, 0 };
	PressAction select = { .kind = SELECT };
	PressAction drag = { .kind = DRAG_NODES };
	PressAction edge = { .kind = SOCKET, .socket = socket };
	assert(egui_graph::drag_pans(&select, false));
	assert(egui_graph::drag_pans(&drag, false));
	assert(egui_graph::drag_pans(&edge, false));
	assert(egui_graph::drag_pans(&select, true));
	assert(!egui_graph::drag_pans(&drag, true));
	assert(!egui_graph::drag_pans(&edge, true));
}

fn void graph_builder_defaults() @test
{
	Graph g = graph::new("graph");
	assert(g.id == egui_graph::id("graph"));
	assert(g.zoom_range_.min == graph::DEFAULT_ZOOM_RANGE.min && g.zoom_range_.max == graph::DEFAULT_ZOOM_RANGE.max);
	assert(g.has_snap && g.snap_ == ROUND && g.snap_step_ == 1.0f);
	assert(g.has_auto_pan && g.auto_pan_.margin == 32.0f);
	assert(g.align_ && g.align_targets_.edges && !g.align_targets_.centers && g.align_targets_.sockets);
	g = g.no_snap().no_auto_pan().immutable(true).snap_step(8.0f);
	assert(!g.has_snap && !g.has_auto_pan && g.immutable_ && g.snap_step_ == 8.0f);
	Node n = node::from_id(node_id::from_u64(3)).inputs(2).outputs(1).flow(TOP_DOWN);
	assert(n.inputs_ == 2 && n.outputs_ == 1 && n.flow_ == TOP_DOWN && n.socket_radius_ == 3.0f);
}

// ----------------------------------------------------------------------------
// node.rs: NodeResponse::inner / inner_mut

fn void node_response_inner_mut_replaces_the_inner_value() @test
{
	int first = 1;
	int second = 2;
	NodeResponse r;
	r.response_.inner = &first;
	assert(r.inner() == &first);
	*r.inner_mut() = &second;
	assert(r.inner() == &second && r.into_inner().inner == &second);
	*(int*)*r.inner_mut() = 7;
	assert(second == 7);
}
