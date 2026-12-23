// Ports of the Rust `#[test]`s in `crates/epaint/src` outside `text/`
// (corner_radius_f32, mutex, rounded_rect, shadow, shapes/*, stroke, tessellator).
module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

const float FRAC_PI_2 = (float)(math::PI / 2.0);
const float FRAC_PI_4 = (float)(math::PI / 4.0);

// ---------------------------------------------------------------------------
// corner_radius_f32.rs

fn void add_and_sub_saturate_at_zero()
{
	assert(corner_radius_f32::same(2.0f) + corner_radius_f32::same(-5.0f) == corner_radius_f32::ZERO);
	assert(corner_radius_f32::same(2.0f) - corner_radius_f32::same(5.0f) == corner_radius_f32::ZERO);

	CornerRadiusF32 cr = corner_radius_f32::same(1.0f);
	cr += -3.0f;
	assert(cr == corner_radius_f32::ZERO);
	cr -= -2.0f;
	assert(cr == corner_radius_f32::same(2.0f));
}

// ---------------------------------------------------------------------------
// mutex.rs
// Rust guards unlock on drop; here `unlock()` / `read_unlock()` / `write_unlock()` are explicit.
// The `#[should_panic]` reentrancy tests (rwlock_write_write_reentrancy, rwlock_write_read_reentrancy,
// rwlock_read_write_reentrancy, rwlock_read_foreign_read_write_reentrancy) are not ported: the C3 lock
// aborts the whole process after the 10 s deadlock timeout, which a test runner can't catch.

fn void lock_two_different_mutexes_single_thread()
{
	mutex::Mutex{int} one = mutex::new{int}(0);
	mutex::Mutex{int} two = mutex::new{int}(0);
	defer { one.destroy(); two.destroy(); }
	one.lock();
	two.lock();
	two.unlock();
	one.unlock();
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn int lock_mutex_thread(void* arg)
{
	mutex::Mutex{int}* one = arg;
	one.lock();
	one.unlock();
	return 0;
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void lock_multiple_threads()
{
	mutex::Mutex{int} one = mutex::new{int}(0);
	defer one.destroy();
	one.lock();
	Thread other_thread;
	other_thread.create(&lock_mutex_thread, &one)!!;
	thread::sleep_ms(200);
	one.unlock();
	other_thread.join()!!;
}

fn void lock_two_different_rwlocks_single_thread()
{
	RwLock{int} one = rw_lock::new{int}(0);
	RwLock{int} two = rw_lock::new{int}(0);
	defer { one.destroy(); two.destroy(); }
	one.write();
	two.write();
	two.write_unlock();
	one.write_unlock();
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn int rwlock_write_thread(void* arg)
{
	RwLock{int}* one = arg;
	one.write();
	one.write_unlock();
	return 0;
}

fn int rwlock_read_thread(void* arg)
{
	RwLock{int}* one = arg;
	one.read();
	one.read_unlock();
	return 0;
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void rwlock_multiple_threads()
{
	RwLock{int} one = rw_lock::new{int}(0);
	defer one.destroy();
	one.write();
	Thread other_thread1;
	Thread other_thread2;
	other_thread1.create(&rwlock_write_thread, &one)!!;
	other_thread2.create(&rwlock_read_thread, &one)!!;
	thread::sleep_ms(200);
	one.write_unlock();
	other_thread1.join()!!;
	other_thread2.join()!!;
}

fn void rwlock_read_read_reentrancy()
{
	RwLock{int} one = rw_lock::new{int}(0);
	defer one.destroy();
	one.read();
	// Legal: reads are reentrant.
	one.read();
	one.read_unlock();
	one.read_unlock();
}

fn void rwlock_short_read_foreign_read_write_reentrancy()
{
	RwLock{int} lock = rw_lock::new{int}(0);
	defer lock.destroy();

	// Thread #0 grabs a read lock
	lock.read();

	// Thread #1 grabs the same read lock
	Thread other_thread;
	other_thread.create(&rwlock_read_thread, &lock)!!;
	other_thread.join()!!;

	// Thread #0 releases its read lock
	lock.read_unlock();

	// Thread #0 now grabs a write lock, which is legal
	lock.write();
	lock.write_unlock();
}

// ---------------------------------------------------------------------------
// rounded_rect.rs

fn void clamp_pos()
{
	Rect r = rect::from_min_max(pos2(0.0, 0.0), pos2(100.0, 100.0));
	RoundedRect rounded = rounded_rect::new(r, { .nw = 10.0f, .ne = 0.0f, .sw = 0.0f, .se = 20.0f });

	// Interior point is untouched:
	assert(rounded.clamp_pos(pos2(50.0, 50.0)).eq(pos2(50.0, 50.0)));

	// Sharp corner is untouched:
	assert(rounded.clamp_pos(pos2(100.0, 0.0)).eq(pos2(100.0, 0.0)));

	// Outside the rect is clamped to the edge:
	assert(rounded.clamp_pos(pos2(-10.0, 50.0)).eq(pos2(0.0, 50.0)));

	// Rounded corner is projected onto the arc:
	Pos2 clamped = rounded.clamp_pos(pos2(0.0, 0.0));
	Pos2 arc_center = pos2(10.0, 10.0);
	assert((clamped - arc_center).length() - 10.0f < 0.001f);
	float expected = 10.0f - 10.0f / (float)math::SQRT2;
	assert((clamped - pos2(expected, expected)).length() < 0.001f);

	// Point on the arc stays put:
	assert(rounded.clamp_pos(pos2(10.0, 0.0)).eq(pos2(10.0, 0.0)));
}

fn void expand()
{
	Rect r = rect::from_min_max(pos2(10.0, 10.0), pos2(90.0, 90.0));
	RoundedRect expanded = rounded_rect::new(r, corner_radius_f32::from(20.0f)).expand(10.0f);
	assert(expanded.rect.eq(rect::from_min_max(pos2(0.0, 0.0), pos2(100.0, 100.0))));
	assert(expanded.corner_radius == corner_radius_f32::same(30.0f));
}

fn void oversized_radius_is_clamped()
{
	// A radius larger than half the rect is clamped, like in the tessellator:
	Rect r = rect::from_min_max(pos2(0.0, 0.0), pos2(100.0, 100.0));
	assert(rounded_rect::new(r, corner_radius_f32::from(200.0f)) == rounded_rect::new(r, corner_radius_f32::from(50.0f)));
	assert(rounded_rect::new(r, corner_radius_f32::from(200.0f)).corner_radius == corner_radius_f32::same(50.0f));
}

// ---------------------------------------------------------------------------
// shadow.rs

fn void shadow_size()
{
	assert(Shadow::size == 8, "Shadow changed size! If it shrank - good! Update this test. If it grew - bad! Try to find a way to avoid it.");
}

// ---------------------------------------------------------------------------
// shapes/band_shape.rs

fn void band_point_is_finite()
{
	assert(band_point::new(0.0f, { 1.0f, 2.0f }).is_finite());
	assert(!band_point::new(float::nan, { 1.0f, 2.0f }).is_finite());
	assert(!band_point::new(0.0f, { -float::inf, 2.0f }).is_finite());
	assert(!band_point::new(0.0f, { 1.0f, float::inf }).is_finite());
}

fn void band_point_from_pos_and_width()
{
	assert(band_point::from_pos_and_width(pos2(2.0, 3.0), 4.0f) == band_point::new(2.0f, { 1.0f, 5.0f }));
}

fn void transform_preserves_rotation()
{
	BandPoint[2] points = { band_point::new(0.0f, { 1.0f, 3.0f }), band_point::new(2.0f, { 2.0f, 4.0f }) };
	BandShape band = band_shape::filled(&points, color32::WHITE).with_angle_and_pivot(FRAC_PI_2, pos2::ZERO);

	band.transform(ts_transform::from_translation(vec2(2.0, 3.0)));

	assert(math::abs(band.points[0].x - 3.0f) < 1e-6f);
	assert(math::abs(band.points[0].y.min + 1.0f) < 1e-6f);
	assert(math::abs(band.points[0].y.max - 1.0f) < 1e-6f);
}

fn void with_angle_and_pivot_preserves_pivot()
{
	BandPoint[2] points = { band_point::new(1.0f, { 0.0f, 2.0f }), band_point::new(3.0f, { 0.0f, 2.0f }) };
	BandShape band = band_shape::filled(&points, color32::WHITE).with_angle_and_pivot(FRAC_PI_2, pos2(2.0, 1.0));

	assert(math::abs(band.points[0].x - 0.0f) < 1e-6f);
	assert(math::abs(band.points[0].y.min + 3.0f) < 1e-6f);
	assert(math::abs(band.points[0].y.max + 1.0f) < 1e-6f);
}

fn void with_angle_and_pivot_is_relative_to_the_previous_angle()
{
	// Separate arrays: in C3 the band's points slice is shared, not cloned.
	BandPoint[1] points_once = { band_point::new(1.0f, { 0.0f, 2.0f }) };
	BandPoint[1] points_twice = points_once;
	Pos2 pivot = pos2(2.0, 1.0);
	BandShape once = band_shape::filled(&points_once, color32::WHITE).with_angle_and_pivot(FRAC_PI_2, pivot);
	BandShape twice = band_shape::filled(&points_twice, color32::WHITE)
		.with_angle_and_pivot(FRAC_PI_4, pivot)
		.with_angle_and_pivot(FRAC_PI_2, pivot);

	assert(math::abs(once.points[0].x - twice.points[0].x) < 1e-6f);
	assert(math::abs(once.points[0].y.min - twice.points[0].y.min) < 1e-6f);
	assert(math::abs(once.points[0].y.max - twice.points[0].y.max) < 1e-6f);
}

fn void transform_before_with_angle_and_pivot_rotates_around_translated_origin()
{
	BandPoint[1] points = { band_point::new(1.0f, { 0.0f, 2.0f }) };
	BandShape band = band_shape::filled(&points, color32::WHITE);
	Pos2 center = pos2(10.0, 20.0);
	band.transform(ts_transform::from_translation(center));
	band = band.with_angle_and_pivot(FRAC_PI_2, center);

	Rot2 rotation = rot2::from_angle(band.angle);
	Vec2 min = rotation * vec2(band.points[0].x, band.points[0].y.min);
	Vec2 max = rotation * vec2(band.points[0].x, band.points[0].y.max);
	assert(math::abs(min.x - 10.0f) < 1e-6f);
	assert(math::abs(min.y - 21.0f) < 1e-6f);
	assert(math::abs(max.x - 8.0f) < 1e-6f);
	assert(math::abs(max.y - 21.0f) < 1e-6f);
}

// ---------------------------------------------------------------------------
// shapes/bezier_shape.rs

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn void count_point(Pos2 p, float t, void* user) => (*(usz*)user)++;

<* Number of points of the flattened curve, including the start point (like Rust's `result.len()`). *>
macro usz flattened_len(curve, float tolerance)
{
	usz n = 1; // add the start point
	curve.for_each_flattened_with_t(tolerance, &count_point, &n);
	return n;
}

fn QuadraticBezierShape quadratic(Pos2 a, Pos2 b, Pos2 c) => { { a, b, c }, false, {}, {} };
fn CubicBezierShape cubic(Pos2 a, Pos2 b, Pos2 c, Pos2 d) => { { a, b, c, d }, false, {}, {} };

fn float? cross_t(Pos2[4] points)
	=> cubic_bezier_shape::from_points_stroke(points, true, color32::RED, path_stroke::from_stroke(stroke::NONE)).find_cross_t(1e-5f);

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void test_quadratic_bounding_box()
{
	QuadraticBezierShape curve = quadratic(pos2(110.0, 170.0), pos2(10.0, 10.0), pos2(180.0, 30.0));
	Rect bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 72.96f) < 0.01f);
	assert(math::abs(bbox.min.y - 27.78f) < 0.01f);
	assert(math::abs(bbox.max.x - 180.0f) < 0.01f);
	assert(math::abs(bbox.max.y - 170.0f) < 0.01f);
	assert(flattened_len(curve, 0.1f) == 26);

	curve = quadratic(pos2(110.0, 170.0), pos2(180.0, 30.0), pos2(10.0, 10.0));
	bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 10.0f) < 0.01f);
	assert(math::abs(bbox.min.y - 10.0f) < 0.01f);
	assert(math::abs(bbox.max.x - 130.42f) < 0.01f);
	assert(math::abs(bbox.max.y - 170.0f) < 0.01f);
	assert(flattened_len(curve, 0.1f) == 25);
}

fn void test_quadratic_different_tolerance()
{
	QuadraticBezierShape curve = quadratic(pos2(110.0, 170.0), pos2(180.0, 30.0), pos2(10.0, 10.0));
	assert(flattened_len(curve, 1.0f) == 9);
	assert(flattened_len(curve, 0.1f) == 25);
	assert(flattened_len(curve, 0.01f) == 77);
	assert(flattened_len(curve, 0.001f) == 240);
}

fn void test_cubic_bounding_box()
{
	CubicBezierShape curve = cubic(pos2(10.0, 10.0), pos2(110.0, 170.0), pos2(180.0, 30.0), pos2(270.0, 210.0));
	Rect bbox = curve.logical_bounding_rect();
	assert(bbox.min.x == 10.0f);
	assert(bbox.min.y == 10.0f);
	assert(bbox.max.x == 270.0f);
	assert(bbox.max.y == 210.0f);

	curve = cubic(pos2(10.0, 10.0), pos2(110.0, 170.0), pos2(270.0, 210.0), pos2(180.0, 30.0));
	bbox = curve.logical_bounding_rect();
	assert(bbox.min.x == 10.0f);
	assert(bbox.min.y == 10.0f);
	assert(math::abs(bbox.max.x - 206.50f) < 0.01f);
	assert(math::abs(bbox.max.y - 148.48f) < 0.01f);

	curve = cubic(pos2(110.0, 170.0), pos2(10.0, 10.0), pos2(270.0, 210.0), pos2(180.0, 30.0));
	bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 86.71f) < 0.01f);
	assert(math::abs(bbox.min.y - 30.0f) < 0.01f);
	assert(math::abs(bbox.max.x - 199.27f) < 0.01f);
	assert(math::abs(bbox.max.y - 170.0f) < 0.01f);
}

fn void test_cubic_different_tolerance_flattening()
{
	CubicBezierShape curve = cubic(pos2(0.0, 0.0), pos2(100.0, 0.0), pos2(100.0, 100.0), pos2(100.0, 200.0));
	assert(flattened_len(curve, 1.0f) == 10);
	assert(flattened_len(curve, 0.5f) == 13);
	assert(flattened_len(curve, 0.1f) == 28);
	assert(flattened_len(curve, 0.01f) == 83);
	assert(flattened_len(curve, 0.001f) == 248);
}

fn void test_cubic_different_shape_flattening()
{
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(30.0, 170.0), pos2(210.0, 170.0), pos2(170.0, 110.0)), 0.01f) == 117);
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(90.0, 170.0), pos2(170.0, 170.0), pos2(170.0, 110.0)), 0.01f) == 91);
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(110.0, 170.0), pos2(150.0, 170.0), pos2(170.0, 110.0)), 0.01f) == 75);
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(110.0, 170.0), pos2(230.0, 110.0), pos2(170.0, 110.0)), 0.01f) == 100);
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(110.0, 170.0), pos2(210.0, 70.0), pos2(170.0, 110.0)), 0.01f) == 71);
	assert(flattened_len(cubic(pos2(90.0, 110.0), pos2(110.0, 170.0), pos2(150.0, 50.0), pos2(170.0, 110.0)), 0.01f) == 88);
}

fn void test_cubic_find_cross_t()
{
	// Symmetric S-curve: crosses the base line exactly in the middle.
	float? t0 = cross_t({ pos2(0.0, 0.0), pos2(1.0, 1.0), pos2(2.0, -1.0), pos2(3.0, 0.0) });
	assert(t0!! == 0.5f);

	// Asymmetric S-curve: c/a = y1 / (y1 - y2) = 1 / (1 + 3) = 0.25
	float t = cross_t({ pos2(0.0, 0.0), pos2(1.0, 1.0), pos2(2.0, -3.0), pos2(3.0, 0.0) })!!;
	assert(math::abs(t - 0.25f) < 1e-6f, "t = %s", t);

	// Convex arch: only touches the base line at the end points.
	assert(@catch(cross_t({ pos2(0.0, 0.0), pos2(1.0, 1.0), pos2(2.0, 1.0), pos2(3.0, 0.0) })));

	// Straight line and fully degenerate curve (a == 0): no crossing.
	assert(@catch(cross_t({ pos2(0.0, 0.0), pos2(1.0, 1.0), pos2(2.0, 2.0), pos2(3.0, 3.0) })));
	assert(@catch(cross_t({ pos2::ZERO, pos2::ZERO, pos2::ZERO, pos2::ZERO })));
}

fn void test_quadratic_flattening()
{
	QuadraticBezierShape curve = quadratic(pos2(0.0, 0.0), pos2(80.0, 200.0), pos2(100.0, 30.0));
	assert(flattened_len(curve, 1.0f) == 9);
	assert(flattened_len(curve, 0.5f) == 11);
	assert(flattened_len(curve, 0.1f) == 24);
	assert(flattened_len(curve, 0.01f) == 72);
	assert(flattened_len(curve, 0.001f) == 223);
}

// ---------------------------------------------------------------------------
// shapes/paint_callback.rs

fn void test_viewport_rounding()
{
	for (int i = 0; i <= 10_000; i++)
	{
		// Two adjacent viewports should never overlap:
		float x = (float)i / 97.0f;
		Rect left = rect::from_min_max(pos2(0.0, 0.0), pos2(100.0, 100.0)).with_max_x(x);
		Rect right = rect::from_min_max(pos2(0.0, 0.0), pos2(100.0, 100.0)).with_min_x(x);

		float[3] ppps = { 0.618f, 1.0f, (float)math::PI };
		foreach (pixels_per_point : ppps)
		{
			ViewportInPixels l = viewport_in_pixels::from_points(&left, pixels_per_point, { 100, 100 });
			ViewportInPixels r = viewport_in_pixels::from_points(&right, pixels_per_point, { 100, 100 });
			assert(l.left_px + l.width_px == r.left_px);
		}
	}
}

// ---------------------------------------------------------------------------
// shapes/text_shape.rs

fn void text_bounding_box_under_rotation()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		FontId font = font_id::monospace(12.0f);
		Shape t = shape::text(&fonts, pos2::ZERO, emath::CENTER_CENTER, "testing123", font, color32::BLACK);

		Vec2 size_orig = t.visual_bounding_rect().size();

		// 90 degree rotation
		if (t.kind == TEXT) t.text.angle = (float)math::PI * 0.5f;

		Vec2 size_rot = t.visual_bounding_rect().size();

		// make sure the box is actually rotated
		assert(emath::almost_equal(size_orig.x, size_rot.y, 1e-4));
		assert(emath::almost_equal(size_orig.y, size_rot.x, 1e-4));
	};
}

// ---------------------------------------------------------------------------
// tessellator.rs

fn void test_tessellator()
{
	@pool()
	{
		Rect r = rect::from_min_max(pos2(0.0, 0.0), pos2(1.0, 1.0));
		Rect uv = rect::from_min_max(pos2(0.0, 0.0), pos2(1.0, 1.0));

		Shape[2] shapes;
		Mesh mesh = mesh::with_texture(tmem, texture_id::managed(1));
		mesh.add_rect_with_uv(r, uv, color32::WHITE);
		shapes[0] = shape::mesh(mesh);

		mesh = mesh::with_texture(tmem, texture_id::managed(2));
		mesh.add_rect_with_uv(r, uv, color32::WHITE);
		shapes[1] = shape::mesh(mesh);

		Shape s = shape::vec(&shapes);
		ClippedShape[1] clipped_shapes = { clipped_shape::new(r, s) };

		sz[<2>] font_tex_size = { 1024, 1024 }; // unused
		ClippedPrimitiveList primitives = tessellator::new(tmem, 1.0f, tessellation_options::DEFAULT, font_tex_size)
			.tessellate_shapes(&clipped_shapes);

		assert(primitives.len() == 2);
	};
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn Rect tessellated_bounds(ClippedShape clipped_shape)
{
	TessellationOptions options = tessellation_options::DEFAULT;
	options.feathering = false;
	ClippedShape[1] shapes = { clipped_shape };
	ClippedPrimitiveList primitives = tessellator::new(tmem, 1.0f, options, { 1024, 1024 }).tessellate_shapes(&shapes);
	assert(primitives.len() == 1);
	assert(primitives[0].primitive.kind == MESH, "expected a mesh");
	return primitives[0].primitive.mesh.calc_bounds();
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void transform_before_and_after_rounding()
{
	@pool()
	{
		// Off the pixel grid, so the tessellator has to round it:
		Rect r = rect::from_min_max(pos2(0.5, 0.5), pos2(10.5, 10.5));
		Shape s = shape::rect_filled(r, corner_radius::ZERO, color32::WHITE);
		TSTransform transform = ts_transform::from_scaling(3.0f);

		// Transform first, then round: [1.5, 31.5] rounds to [2, 32].
		ClippedShape immediate = clipped_shape::new(rect::EVERYTHING, s);
		immediate.transform(transform);
		assert(tessellated_bounds(immediate).eq(rect::from_min_max(pos2(2.0, 2.0), pos2(32.0, 32.0))));

		// Round first, then transform: [0.5, 10.5] rounds to [1, 11], which scales to [3, 33].
		ClippedShape after_rounding = clipped_shape::new(rect::EVERYTHING, s);
		after_rounding.transform_after_tessellation = transform;
		assert(tessellated_bounds(after_rounding).eq(rect::from_min_max(pos2(3.0, 3.0), pos2(33.0, 33.0))));
	};
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn Color32 path_bounding_box_uv(Rect r, Pos2 p, void* user)
{
	Rect expected_rect = *(Rect*)user;
	assert(r.eq(expected_rect));
	// see https://github.com/emilk/egui/pull/4353#discussion_r1573879940 for why .contains() isn't used here.
	// TL;DR rounding errors.
	assert(r.distance_to_pos(p) <= 0.55f, "passed rect %s didn't contain point %s (distance: %s)", r, p, r.distance_to_pos(p));
	assert(expected_rect.distance_to_pos(p) <= 0.55f, "expected rect %s didn't contain point %s", expected_rect, p);
	return color32::WHITE;
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void path_bounding_box()
{
	@pool()
	{
		for (int i = 1; i <= 100; i++)
		{
			float width = (float)i;

			Rect r = rect::from_min_max(pos2(0.0, 0.0), pos2(10.0, 10.0));
			Rect expected_rect = r.expand((width * 0.5f) + 1.5f);

			Mesh mesh = mesh::new(tmem);

			Path path;
			path.points.init(tmem);
			path.add_open_points({
				pos2(0.0, 0.0),
				pos2(2.0, 0.0),
				pos2(5.0, 5.0),
				pos2(0.0, 5.0),
				pos2(0.0, 7.0),
				pos2(10.0, 10.0),
			});

			PathStroke stroke = path_stroke::new_uv(width, &path_bounding_box_uv, &expected_rect);
			path.stroke(1.5f, CLOSED, &stroke, &mesh);
		}
	};
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn Mesh tessellate_band_with(BandShape band, TessellationOptions options)
{
	Mesh mesh = mesh::new(tmem);
	Shape s = shape::from(band);
	Tessellator t = tessellator::new(tmem, 1.0f, options, { 1, 1 });
	t.tessellate_shape(&s, &mesh);
	return mesh;
}

fn Mesh tessellate_band_without_feathering(BandShape band)
{
	TessellationOptions options = tessellation_options::DEFAULT;
	options.feathering = false;
	return tessellate_band_with(band, options);
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void tessellate_band_fill()
{
	@pool()
	{
		BandPoint[2] points = { band_point::new(0.0f, { 1.0f, 3.0f }), band_point::new(2.0f, { 2.0f, 4.0f }) };
		Mesh mesh = tessellate_band_without_feathering(band_shape::filled(&points, color32::WHITE));

		// The lower boundary, then the upper boundary backwards:
		Pos2[4] expected = { pos2(0.0, 1.0), pos2(2.0, 2.0), pos2(2.0, 4.0), pos2(0.0, 3.0) };
		assert(mesh.vertices.len() == expected.len, "got %d vertices", mesh.vertices.len());
		foreach (i, p : expected) assert(mesh.vertices[i].pos.eq(p), "vertex %d: %s", i, mesh.vertices[i].pos);
		uint[6] indices = { 0, 1, 2, 0, 2, 3 };
		assert(mesh.indices.array_view() == indices[..], "indices %s", mesh.indices);
	};
}

fn void tessellate_band_connects_spans()
{
	@pool()
	{
		BandPoint[3] points = {
			band_point::new(0.0f, { 1.0f, 3.0f }),
			band_point::new(2.0f, { 2.0f, 4.0f }),
			band_point::new(4.0f, { 3.0f, 5.0f }),
		};
		Mesh mesh = tessellate_band_without_feathering(band_shape::filled(&points, color32::WHITE));

		// Each sample contributes one vertex per boundary, shared by the two spans:
		assert(mesh.vertices.len() == 6);
		uint[12] indices = { 0, 1, 4, 0, 4, 5, 1, 2, 3, 1, 3, 4 };
		assert(mesh.indices.array_view() == indices[..], "indices %s", mesh.indices);
	};
}

fn void tessellate_band_splits_at_invalid_points()
{
	@pool()
	{
		// The middle point is invalid, so this is two separate two-sample runs:
		BandPoint[5] points = {
			band_point::new(0.0f, { 0.0f, 1.0f }),
			band_point::new(1.0f, { 0.0f, 1.0f }),
			band_point::new(2.0f, { 1.0f, 0.0f }),
			band_point::new(3.0f, { 0.0f, 1.0f }),
			band_point::new(4.0f, { 0.0f, 1.0f }),
		};
		Mesh mesh = tessellate_band_without_feathering(band_shape::filled(&points, color32::WHITE));

		assert(mesh.vertices.len() == 8);
		uint[12] indices = { 0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7 };
		assert(mesh.indices.array_view() == indices[..], "indices %s", mesh.indices);
	};
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn bool any_vertex_color(Mesh* mesh, Color32 color)
{
	foreach (v : mesh.vertices) if (v.color.same_as(color)) return true;
	return false;
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void tessellate_band_fill_is_feathered()
{
	@pool()
	{
		BandPoint[2] points = { band_point::new(0.0f, { 0.0f, 10.0f }), band_point::new(10.0f, { 0.0f, 10.0f }) };
		Mesh mesh = tessellate_band_with(band_shape::filled(&points, color32::WHITE), tessellation_options::DEFAULT);

		// The fill is inset by half a feather and faded out over the other half,
		// so the band keeps its size but gains a soft edge:
		assert(mesh.calc_bounds().eq(rect::from_min_max(pos2(-0.5, -0.5), pos2(10.5, 10.5))), "bounds %s", mesh.calc_bounds());
		assert(any_vertex_color(&mesh, color32::TRANSPARENT));
	};
}

fn void tessellate_band_skips_invalid_spans()
{
	@pool()
	{
		BandPoint[4] points = {
			band_point::new(0.0f, { 1.0f, 3.0f }),
			band_point::new(0.0f, { 2.0f, 4.0f }),
			band_point::new(2.0f, { 5.0f, 4.0f }),
			band_point::new(float::nan, { 2.0f, 4.0f }),
		};
		Mesh mesh = tessellate_band_with(band_shape::filled(&points, color32::WHITE), tessellation_options::DEFAULT);

		assert(mesh.is_empty());
	};
}

fn void tessellate_band_fades_out_at_a_pinch()
{
	@pool()
	{
		// A band thinner than the feathering is widened so that it cannot turn inside out,
		// then dimmed by as much as it was widened, so that it still fades away:
		BandPoint[2] points = { band_point::new(0.0f, { -2.0f, 2.0f }), band_point::new(10.0f, { 0.0f, 0.0f }) };
		Mesh mesh = tessellate_band_with(band_shape::filled(&points, color32::WHITE), tessellation_options::DEFAULT);

		// The lower boundary's fill vertices, at stride two:
		assert(mesh.vertices[0].color.same_as(color32::WHITE), "the wide end is opaque");
		assert(mesh.vertices[2].color.same_as(color32::TRANSPARENT), "the pinched end has faded away");
	};
}

fn void tessellate_band_stroke_only()
{
	@pool()
	{
		BandPoint[2] points = { band_point::new(0.0f, { 1.0f, 3.0f }), band_point::new(2.0f, { 2.0f, 4.0f }) };
		Mesh mesh = tessellate_band_with(band_shape::stroke(&points, stroke::new(1.0f, color32::WHITE)), tessellation_options::DEFAULT);

		assert(mesh.indices.len() != 0);
		assert(any_vertex_color(&mesh, color32::WHITE));
	};
}

fn void tessellate_band_rotates_around_the_origin()
{
	@pool()
	{
		BandPoint[2] points = { band_point::new(0.0f, { 1.0f, 3.0f }), band_point::new(2.0f, { 2.0f, 4.0f }) };
		Mesh mesh = tessellate_band_without_feathering(
			band_shape::filled(&points, color32::WHITE).with_angle_and_pivot(FRAC_PI_2, pos2::ZERO));

		assert((mesh.vertices[0].pos - pos2(-1.0, 0.0)).length_sq() < 1e-10f);
		assert((mesh.vertices[2].pos - pos2(-4.0, 2.0)).length_sq() < 1e-10f);
	};
}

module epaint_core_test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;

fn Mesh tessellate_band_stroke_kind_mesh(StrokeKind stroke_kind)
{
	BandPoint[] points = mem::temp_array(BandPoint, 2);
	points[0] = band_point::new(0.0f, { 0.0f, 10.0f });
	points[1] = band_point::new(10.0f, { 0.0f, 10.0f });
	BandShape band = band_shape::stroke(points, stroke::new(2.0f, color32::WHITE));
	band.stroke_kind = stroke_kind;
	return tessellate_band_without_feathering(band);
}

module epaint_core_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::thread, std::collections::list;


fn void tessellate_band_stroke_kind()
{
	@pool()
	{
		Rangef inside = tessellate_band_stroke_kind_mesh(INSIDE).calc_bounds().y_range();
		assert(inside.min == 0.0f && inside.max == 10.0f, "inside %s..=%s", inside.min, inside.max);
		Rangef outside = tessellate_band_stroke_kind_mesh(OUTSIDE).calc_bounds().y_range();
		assert(outside.min == -2.0f && outside.max == 12.0f, "outside %s..=%s", outside.min, outside.max);
	};
}

// ---------------------------------------------------------------------------
// stroke.rs: `is_nearest_integer_odd` is `@private` in `epaint`, so this test reopens the module.

module epaint @test;

fn void test_is_nearest_integer_odd()
{
	assert(is_nearest_integer_odd(0.6f));
	assert(is_nearest_integer_odd(1.0f));
	assert(is_nearest_integer_odd(1.4f));
	assert(!is_nearest_integer_odd(1.6f));
	assert(!is_nearest_integer_odd(2.0f));
	assert(!is_nearest_integer_odd(2.4f));
	assert(is_nearest_integer_odd(2.6f));
	assert(is_nearest_integer_odd(3.0f));
	assert(is_nearest_integer_odd(3.4f));
}
