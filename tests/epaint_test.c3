module epaint_test @test;
import epaint, emath, ecolor, std::math @norecurse;

fn void mesh_rect()
{
	@pool()
	{
		Mesh m = mesh::new(tmem);
		m.add_colored_rect(rect::from_min_size(pos2(0, 0), vec2(10, 10)), color32::RED);
		assert(m.vertices.len() == 4 && m.indices.len() == 6 && m.is_valid());
		assert(m.calc_bounds().eq(rect::from_min_size(pos2(0, 0), vec2(10, 10))));
	};
}

fn void tessellate_filled_rect()
{
	@pool()
	{
		ClippedShape[1] shapes = { clipped_shape::new(rect::EVERYTHING, shape::rect_filled(rect::from_min_size(pos2(10, 10), vec2(100, 50)), epaint::CORNER_RADIUS_ZERO, color32::WHITE)) };
		Tessellator tess = tessellator::new(tmem, 1.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, { 1024, 64 });
		ClippedPrimitiveList prims = tess.tessellate_shapes(&shapes);
		assert(prims.len() == 1);
		Mesh* m = &prims[0].primitive.mesh;
		assert(m.is_valid());
		// 4 corners * 2 (inner + feather) vertices
		assert(m.vertices.len() == 8, "got %d", m.vertices.len());
		Rect b = m.calc_bounds();
		assert(b.min.x >= 9.4f && b.max.x <= 110.6f);
	};
}

fn void tessellate_rounded_and_circle()
{
	@pool()
	{
		ClippedShape[3] shapes = {
			clipped_shape::new(rect::EVERYTHING, shape::rect(rect::from_min_size(pos2(0, 0), vec2(40, 20)), corner_radius::same(6), color32::GRAY, stroke::new(1, color32::WHITE))),
			clipped_shape::new(rect::EVERYTHING, shape::circle_filled(pos2(50, 50), 10, color32::RED)),
			clipped_shape::new(rect::from_min_size(pos2(1000, 1000), vec2(1, 1)), shape::circle_filled(pos2(50, 50), 10, color32::RED)), // culled
		};
		Tessellator tess = tessellator::new(tmem, 2.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, { 1024, 64 });
		ClippedPrimitiveList prims = tess.tessellate_shapes(&shapes);
		assert(prims.len() == 1, "merged into one primitive, culled one: %d", prims.len());
		assert(prims[0].primitive.mesh.is_valid());
		assert(prims[0].primitive.mesh.indices.len() > 100);
	};
}

fn void stroke_open_line()
{
	@pool()
	{
		Pos2[*] pts = { { 0, 0 }, { 10, 0 }, { 10, 10 } };
		ClippedShape[1] shapes = { clipped_shape::new(rect::EVERYTHING, shape::line(&pts, stroke::new(3, color32::WHITE))) };
		Tessellator tess = tessellator::new(tmem, 1.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, { 1024, 64 });
		ClippedPrimitiveList prims = tess.tessellate_shapes(&shapes);
		assert(prims.len() == 1 && prims[0].primitive.mesh.is_valid());
		assert(prims[0].primitive.mesh.vertices.len() == 12);
	};
}

fn void utf8_helpers()
{
	String s = "aé€😀";
	assert(epaint::char_count(s) == 4);
	sz len;
	assert(epaint::decode_utf8(s, 1, &len) == 0xE9 && len == 2);
	assert(epaint::decode_utf8(s, 3, &len) == 0x20AC && len == 3);
	assert(epaint::decode_utf8(s, 6, &len) == 0x1F600 && len == 4);
	assert(epaint::byte_index_from_char_index(s, 3) == 6);
	assert(epaint::byte_index_from_char_index(s, 9) == s.len);
}

fn void atlas_alloc()
{
	TextureAtlas atlas = texture_atlas::new({ 1024, 16 }, epaint::TEXT_OPTIONS_DEFAULT);
	defer atlas.free();
	for (int i = 0; i < 20; i++) atlas.allocate({ 500, 10 });
	assert(atlas.resolution()[1] >= 64);
	@pool()
	{
		ImageDelta d = atlas.take_delta(tmem)!!;
		assert(!d.has_pos);
		assert(d.image.pixels[0].same_as({ 255, 255, 255, 255 }), "white texel");
		assert(!@ok(atlas.take_delta(tmem)));
		atlas.allocate({ 3, 3 });
		assert(atlas.take_delta(tmem)!!.has_pos);
	};
}

fn void text_layout_with_system_font()
{
	Fonts fonts = fonts::new(epaint::TEXT_OPTIONS_DEFAULT, font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		FontId body = font_id::proportional(14);
		Galley* g = fonts.layout_no_wrap(tmem, "Hello", body, color32::WHITE);
		assert(g.rows.len() == 1);
		assert(g.rows[0].glyphs.len() == 5);
		assert(g.size().x > 20 && g.size().x < 60, "width %f", g.size().x);
		assert(g.size().y >= 14);
		// Newlines and wrapping
		Galley* g2 = fonts.layout(tmem, "one two three four five six seven", body, color32::WHITE, 60);
		assert(g2.rows.len() >= 3, "rows %d", g2.rows.len());
		foreach (&row : g2.rows) assert(row.rect().width() <= 70, "row too wide %f", row.rect().width());
		Galley* g3 = fonts.layout(tmem, "a\nb\n", body, color32::WHITE, float::inf);
		assert(g3.rows.len() == 3);
		assert(g3.end().index == 4);
		// cursor round-trip
		CCursor c = g3.cursor_from_pos({ 100, g3.rows[1].rect().center().y });
		assert(c.index == 3, "index %d", c.index);
		assert(g3.layout_from_cursor(ccursor::new(2)).row == 1);
		// Tessellate text
		ClippedShape[1] shapes = { clipped_shape::new(rect::EVERYTHING, shape::galley(pos2(0, 0), g, color32::WHITE)) };
		Tessellator tess = tessellator::new(tmem, 1.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, fonts.font_image_resolution());
		ClippedPrimitiveList prims = tess.tessellate_shapes(&shapes);
		assert(prims.len() == 1 && prims[0].primitive.mesh.vertices.len() == 20);
		assert(@ok(fonts.font_image_delta(tmem)));
	};
}

<*
 The text shape of a galley without glyphs (an empty text, as in a cleared TextEdit) has no visual bounds: it used to
 be all NaN (the infinite corners of `rect::NOTHING` rotated by a zero angle are multiplied by zero).
*>
fn void text_shape_of_empty_galley_has_no_nan_bounds()
{
	Fonts fonts = fonts::new(epaint::TEXT_OPTIONS_DEFAULT, font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* g = fonts.layout_no_wrap(tmem, "", font_id::proportional(14), color32::WHITE);
		assert(!g.is_empty(), "an empty text is still one empty section");
		foreach (angle : (float[]){ 0.0f, 0.5f })
		{
			Shape s = shape::from(text_shape::new(pos2(136, 10), g, color32::WHITE).with_angle(angle));
			Rect b = s.visual_bounding_rect();
			assert(!b.any_nan(), "angle %f: %s", angle, b);
			assert(b.min == rect::NOTHING.min && b.max == rect::NOTHING.max, "angle %f: %s", angle, b);
		}
		// A galley with glyphs still has its bounds.
		Galley* hello = fonts.layout_no_wrap(tmem, "Hello", font_id::proportional(14), color32::WHITE);
		Rect hb = shape::galley(pos2(10, 20), hello, color32::WHITE).visual_bounding_rect();
		assert(hb.is_positive() && hb.min.x >= 10 && hb.min.y >= 20, "%s", hb);
	};
}

// ==== shapes / stroke / tessellator tests (agent A) ====

module a_helpers;
import epaint, emath, ecolor, std::math @norecurse;

fn void push_count(Pos2 p, float t, void* user) => (*(int*)user)++;

fn int count_quadratic(QuadraticBezierShape* c, float tolerance)
{
	int n = 1; // the start point
	c.for_each_flattened_with_t(tolerance, &push_count, &n);
	return n;
}

fn int count_cubic(CubicBezierShape* c, float tolerance)
{
	int n = 1; // the start point
	c.for_each_flattened_with_t(tolerance, &push_count, &n);
	return n;
}

fn float? cross_t(Pos2[4] points)
	=> cubic_bezier_shape::from_points_stroke(points, true, color32::RED, path_stroke::NONE).find_cross_t(1e-5f);

fn Mesh band(BandShape b, TessellationOptions options)
{
	Mesh m = mesh::new(tmem);
	Tessellator t = tessellator::new(tmem, 1, options, { 1, 1 });
	Shape s = shape::from(b);
	t.tessellate_shape(&s, &m);
	return m;
}

fn Mesh band_no_feather(BandShape b)
{
	TessellationOptions options = epaint::TESSELLATION_OPTIONS_DEFAULT;
	options.feathering = false;
	return band(b, options);
}

fn Rect tessellated_bounds(ClippedShape clipped_shape)
{
	TessellationOptions options = epaint::TESSELLATION_OPTIONS_DEFAULT;
	options.feathering = false;
	Tessellator t = tessellator::new(tmem, 1, options, { 1024, 1024 });
	ClippedShape[1] shapes = { clipped_shape };
	ClippedPrimitiveList prims = t.tessellate_shapes(&shapes);
	assert(prims.len() == 1 && prims[0].primitive.kind == MESH);
	return prims[0].primitive.mesh.calc_bounds();
}

fn Color32 uv_red_if_left(Rect bbox, Pos2 pos, void* user) => pos.x < bbox.center().x ? color32::RED : color32::BLUE;

fn Color32 uv_check_bbox(Rect r, Pos2 p, void* user)
{
	Rect* expected = user;
	assert(r.eq(*expected), "%s != %s", r, *expected);
	assert(r.distance_to_pos(p) <= 0.55f && expected.distance_to_pos(p) <= 0.55f);
	return color32::WHITE;
}

fn Pos2 uv_identity(Pos2 p, void* user) => p;

fn bool same_indices(Mesh* m, uint[] expected)
{
	if (m.indices.len() != expected.len) return false;
	foreach (i, idx : expected) if (m.indices[i] != idx) return false;
	return true;
}

fn void make_green(Color32* color, void* user) => *color = color32::GREEN;

module epaint_test @test;
import epaint, emath, ecolor, std::math @norecurse, a_helpers;

fn void a_bezier_quadratic_bounding_box()
{
	QuadraticBezierShape curve = { { { 110, 170 }, { 10, 10 }, { 180, 30 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	Rect bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 72.96f) < 0.01f && math::abs(bbox.min.y - 27.78f) < 0.01f);
	assert(math::abs(bbox.max.x - 180.0f) < 0.01f && math::abs(bbox.max.y - 170.0f) < 0.01f);
	assert(a_helpers::count_quadratic(&curve, 0.1f) == 26);
	curve = { { { 110, 170 }, { 180, 30 }, { 10, 10 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 10.0f) < 0.01f && math::abs(bbox.min.y - 10.0f) < 0.01f);
	assert(math::abs(bbox.max.x - 130.42f) < 0.01f && math::abs(bbox.max.y - 170.0f) < 0.01f);
	assert(a_helpers::count_quadratic(&curve, 0.1f) == 25);
	// test_quadratic_different_tolerance
	assert(a_helpers::count_quadratic(&curve, 1.0f) == 9);
	assert(a_helpers::count_quadratic(&curve, 0.01f) == 77);
	assert(a_helpers::count_quadratic(&curve, 0.001f) == 240);
	// test_quadratic_flattening
	curve = { { { 0, 0 }, { 80, 200 }, { 100, 30 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	assert(a_helpers::count_quadratic(&curve, 1.0f) == 9);
	assert(a_helpers::count_quadratic(&curve, 0.5f) == 11);
	assert(a_helpers::count_quadratic(&curve, 0.1f) == 24);
	assert(a_helpers::count_quadratic(&curve, 0.01f) == 72);
	assert(a_helpers::count_quadratic(&curve, 0.001f) == 223);
}

fn void a_bezier_cubic_bounding_box()
{
	CubicBezierShape curve = { { { 10, 10 }, { 110, 170 }, { 180, 30 }, { 270, 210 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	Rect bbox = curve.logical_bounding_rect();
	assert(bbox.min.x == 10 && bbox.min.y == 10 && bbox.max.x == 270 && bbox.max.y == 210);
	curve = { { { 10, 10 }, { 110, 170 }, { 270, 210 }, { 180, 30 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	bbox = curve.logical_bounding_rect();
	assert(bbox.min.x == 10 && bbox.min.y == 10);
	assert(math::abs(bbox.max.x - 206.50f) < 0.01f && math::abs(bbox.max.y - 148.48f) < 0.01f);
	curve = { { { 110, 170 }, { 10, 10 }, { 270, 210 }, { 180, 30 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	bbox = curve.logical_bounding_rect();
	assert(math::abs(bbox.min.x - 86.71f) < 0.01f && math::abs(bbox.min.y - 30.0f) < 0.01f);
	assert(math::abs(bbox.max.x - 199.27f) < 0.01f && math::abs(bbox.max.y - 170.0f) < 0.01f);
}

fn void a_bezier_cubic_flattening()
{
	CubicBezierShape curve = { { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 100, 200 } }, false, color32::TRANSPARENT, path_stroke::NONE };
	assert(a_helpers::count_cubic(&curve, 1.0f) == 10);
	assert(a_helpers::count_cubic(&curve, 0.5f) == 13);
	assert(a_helpers::count_cubic(&curve, 0.1f) == 28);
	assert(a_helpers::count_cubic(&curve, 0.01f) == 83);
	assert(a_helpers::count_cubic(&curve, 0.001f) == 248);
	// test_cubic_different_shape_flattening
	Pos2[4][6] shapes = {
		{ { 90, 110 }, { 30, 170 }, { 210, 170 }, { 170, 110 } },
		{ { 90, 110 }, { 90, 170 }, { 170, 170 }, { 170, 110 } },
		{ { 90, 110 }, { 110, 170 }, { 150, 170 }, { 170, 110 } },
		{ { 90, 110 }, { 110, 170 }, { 230, 110 }, { 170, 110 } },
		{ { 90, 110 }, { 110, 170 }, { 210, 70 }, { 170, 110 } },
		{ { 90, 110 }, { 110, 170 }, { 150, 50 }, { 170, 110 } },
	};
	int[6] expected = { 117, 91, 75, 100, 71, 88 };
	foreach (i, pts : shapes)
	{
		curve.points = pts;
		int n = a_helpers::count_cubic(&curve, 0.01f);
		assert(n == expected[i], "shape %d: %d points", i, n);
	}
}

fn void a_bezier_cubic_find_cross_t()
{
	assert(a_helpers::cross_t({ { 0, 0 }, { 1, 1 }, { 2, -1 }, { 3, 0 } })!! == 0.5f);
	float t = a_helpers::cross_t({ { 0, 0 }, { 1, 1 }, { 2, -3 }, { 3, 0 } })!!;
	assert(math::abs(t - 0.25f) < 1e-6f, "t = %f", t);
	assert(!@ok(a_helpers::cross_t({ { 0, 0 }, { 1, 1 }, { 2, 1 }, { 3, 0 } })));
	assert(!@ok(a_helpers::cross_t({ { 0, 0 }, { 1, 1 }, { 2, 2 }, { 3, 3 } })));
	assert(!@ok(a_helpers::cross_t({ { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } })));
}

fn void a_bezier_paths_and_helpers()
{
	@pool()
	{
		CubicBezierShape c = cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 20 }, { 20, -20 }, { 30, 0 } }, false, color32::TRANSPARENT, path_stroke::new(2, color32::RED));
		// Visual bounds include half the stroke:
		Rect vis = c.visual_bounding_rect();
		Rect log = c.logical_bounding_rect();
		assert(vis.eq(log.expand(1)));
		assert(c.sample(0).eq({ 0, 0 }) && c.sample(1).eq({ 30, 0 }));
		Pos2[] flat = c.flatten();
		assert(flat.len > 4 && flat[0].eq({ 0, 0 }) && flat[^1].eq({ 30, 0 }));
		PathShape[] paths = c.to_path_shapes();
		assert(paths.len == 1 && !paths[0].closed);
		CubicBezierShape half = c.split_range(0, 0.5f);
		assert((half.points[3] - c.sample(0.5f)).length() < 1e-4f);
		assert(c.num_quadratics(0.1f) >= 1);
		// A closed S-curve is split where it crosses its base line:
		CubicBezierShape s = cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 10 }, { 20, -10 }, { 30, 0 } }, true, color32::RED, path_stroke::NONE);
		Pos2[][] parts = s.flatten_closed();
		assert(parts.len == 2, "parts %d", parts.len);
		assert(s.to_path_shapes().len == 2);
		// Transform by a RectTransform:
		RectTransform rt = rect_transform::from_to(rect::from_min_max({ 0, 0 }, { 30, 30 }), rect::from_min_max({ 0, 0 }, { 60, 60 }));
		assert(c.transform(&rt).points[3].eq({ 60, 0 }));
		assert(c.visual_bounding_rect().is_finite());
		// Empty stroke: no stroke in the visual bounding rect
		CubicBezierShape thin = c;
		thin.stroke = path_stroke::NONE;
		assert(!thin.visual_bounding_rect().is_positive()); // nothing to paint

		QuadraticBezierShape q = quadratic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 20 }, { 20, 0 } }, false, color32::TRANSPARENT, path_stroke::new(2, color32::RED));
		assert(q.visual_bounding_rect().eq(q.logical_bounding_rect().expand(1)));
		assert((q.sample(0.5f) - (Pos2){ 10, 10 }).length() < 1e-5f);
		Pos2[] qf = q.flatten();
		assert(qf.len > 3 && qf[^1].eq({ 20, 0 }));
		assert(q.to_path_shape().points.len == qf.len);
		assert(q.transform(&rt).points[2].eq({ 40, 0 }));
		q.stroke = path_stroke::NONE;
		assert(!q.visual_bounding_rect().is_positive());
	};
}

fn void a_band_point_and_shape()
{
	assert(band_point::new(0, { 1, 2 }).is_finite());
	assert(!band_point::new(float::nan, { 1, 2 }).is_finite());
	assert(!band_point::new(0, { -float::inf, 2 }).is_finite());
	assert(!band_point::new(0, { 1, float::inf }).is_finite());
	assert(band_point::from_pos_and_width({ 2, 3 }, 4) == band_point::new(2, { 1, 5 }));
	assert(!band_point::new(0, { 2, 1 }).is_valid());

	// transform_preserves_rotation
	BandPoint[2] pts = { band_point::new(0, { 1, 3 }), band_point::new(2, { 2, 4 }) };
	BandShape band = band_shape::filled(&pts, color32::WHITE).with_angle_and_pivot((float)math::PI / 2, { 0, 0 });
	band.transform(ts_transform::from_translation({ 2, 3 }));
	assert(math::abs(band.points[0].x - 3) < 1e-6f && math::abs(band.points[0].y.min + 1) < 1e-6f && math::abs(band.points[0].y.max - 1) < 1e-6f);

	// with_angle_and_pivot_preserves_pivot
	BandPoint[2] pts2 = { band_point::new(1, { 0, 2 }), band_point::new(3, { 0, 2 }) };
	band = band_shape::filled(&pts2, color32::WHITE).with_angle_and_pivot((float)math::PI / 2, { 2, 1 });
	assert(math::abs(band.points[0].x) < 1e-6f && math::abs(band.points[0].y.min + 3) < 1e-6f && math::abs(band.points[0].y.max + 1) < 1e-6f);

	// with_angle_and_pivot_is_relative_to_the_previous_angle
	BandPoint[1] p1 = { band_point::new(1, { 0, 2 }) };
	BandPoint[1] p2 = { band_point::new(1, { 0, 2 }) };
	BandShape once = band_shape::filled(&p1, color32::WHITE).with_angle_and_pivot((float)math::PI / 2, { 2, 1 });
	BandShape twice = band_shape::filled(&p2, color32::WHITE).with_angle_and_pivot((float)math::PI / 4, { 2, 1 }).with_angle_and_pivot((float)math::PI / 2, { 2, 1 });
	assert(math::abs(once.points[0].x - twice.points[0].x) < 1e-5f);
	assert(math::abs(once.points[0].y.min - twice.points[0].y.min) < 1e-5f);
	assert(math::abs(once.points[0].y.max - twice.points[0].y.max) < 1e-5f);

	// transform_before_with_angle_and_pivot_rotates_around_translated_origin
	BandPoint[1] p3 = { band_point::new(1, { 0, 2 }) };
	band = band_shape::filled(&p3, color32::WHITE);
	band.transform(ts_transform::from_translation({ 10, 20 }));
	band = band.with_angle_and_pivot((float)math::PI / 2, { 10, 20 });
	Rot2 rot = rot2::from_angle(band.angle);
	Vec2 mn = rot * (Vec2){ band.points[0].x, band.points[0].y.min };
	Vec2 mx = rot * (Vec2){ band.points[0].x, band.points[0].y.max };
	assert(math::abs(mn.x - 10) < 1e-4f && math::abs(mn.y - 21) < 1e-4f);
	assert(math::abs(mx.x - 8) < 1e-4f && math::abs(mx.y - 21) < 1e-4f);

	// Bounding rect, with stroke and stroke kind
	BandPoint[2] p4 = { band_point::new(0, { 0, 10 }), band_point::new(10, { 0, 10 }) };
	BandShape b = band_shape::stroke(&p4, { 2, color32::WHITE });
	assert(b.visual_bounding_rect().eq(rect::from_min_max({ -1, -1 }, { 11, 11 })));
	assert(b.with_stroke_kind(INSIDE).visual_bounding_rect().eq(rect::from_min_max({ -2, -2 }, { 12, 12 }))); // widened to fit, as in Rust
	assert(b.with_stroke_kind(OUTSIDE).visual_bounding_rect().eq(rect::from_min_max({ -2, -2 }, { 12, 12 })));
	BandPoint[1] bad = { band_point::new(float::nan, { 0, 1 }) };
	assert(!band_shape::filled(&bad, color32::WHITE).visual_bounding_rect().is_positive());
	Shape s = shape::from(b);
	s.scale(2);
	assert(s.band.points[1].x == 20 && s.band.stroke.width == 4);
}

fn void a_tessellate_bands()
{
	@pool()
	{
		// tessellate_band_fill
		BandPoint[2] p = { band_point::new(0, { 1, 3 }), band_point::new(2, { 2, 4 }) };
		Mesh m = a_helpers::band_no_feather(band_shape::filled(&p, color32::WHITE));
		assert(m.vertices.len() == 4);
		assert(m.vertices[0].pos.eq({ 0, 1 }) && m.vertices[1].pos.eq({ 2, 2 }) && m.vertices[2].pos.eq({ 2, 4 }) && m.vertices[3].pos.eq({ 0, 3 }));
		assert(a_helpers::same_indices(&m, { 0, 1, 2, 0, 2, 3 }));

		// tessellate_band_connects_spans
		BandPoint[3] p3 = { band_point::new(0, { 1, 3 }), band_point::new(2, { 2, 4 }), band_point::new(4, { 3, 5 }) };
		m = a_helpers::band_no_feather(band_shape::filled(&p3, color32::WHITE));
		assert(m.vertices.len() == 6);
		assert(a_helpers::same_indices(&m, { 0, 1, 4, 0, 4, 5, 1, 2, 3, 1, 3, 4 }));

		// tessellate_band_splits_at_invalid_points
		BandPoint[5] p5 = { band_point::new(0, { 0, 1 }), band_point::new(1, { 0, 1 }), band_point::new(2, { 1, 0 }), band_point::new(3, { 0, 1 }), band_point::new(4, { 0, 1 }) };
		m = a_helpers::band_no_feather(band_shape::filled(&p5, color32::WHITE));
		assert(m.vertices.len() == 8);
		assert(a_helpers::same_indices(&m, { 0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7 }));

		// tessellate_band_fill_is_feathered
		BandPoint[2] sq = { band_point::new(0, { 0, 10 }), band_point::new(10, { 0, 10 }) };
		m = a_helpers::band(band_shape::filled(&sq, color32::WHITE), epaint::TESSELLATION_OPTIONS_DEFAULT);
		assert(m.calc_bounds().eq(rect::from_min_max({ -0.5f, -0.5f }, { 10.5f, 10.5f })));
		bool any_transparent = false;
		foreach (v : m.vertices) any_transparent |= v.color.same_as(color32::TRANSPARENT);
		assert(any_transparent);

		// tessellate_band_skips_invalid_spans
		BandPoint[4] inv = { band_point::new(0, { 1, 3 }), band_point::new(0, { 2, 4 }), band_point::new(2, { 5, 4 }), band_point::new(float::nan, { 2, 4 }) };
		m = a_helpers::band(band_shape::filled(&inv, color32::WHITE), epaint::TESSELLATION_OPTIONS_DEFAULT);
		assert(m.is_empty());

		// tessellate_band_fades_out_at_a_pinch
		BandPoint[2] pinch = { band_point::new(0, { -2, 2 }), band_point::new(10, { 0, 0 }) };
		m = a_helpers::band(band_shape::filled(&pinch, color32::WHITE), epaint::TESSELLATION_OPTIONS_DEFAULT);
		assert(m.vertices[0].color.same_as(color32::WHITE), "the wide end is opaque");
		assert(m.vertices[2].color.same_as(color32::TRANSPARENT), "the pinched end has faded away");

		// tessellate_band_stroke_only
		m = a_helpers::band(band_shape::stroke(&p, { 1, color32::WHITE }), epaint::TESSELLATION_OPTIONS_DEFAULT);
		assert(m.indices.len() > 0);
		bool any_white = false;
		foreach (v : m.vertices) any_white |= v.color.same_as(color32::WHITE);
		assert(any_white);

		// tessellate_band_rotates_around_the_origin
		m = a_helpers::band_no_feather(band_shape::filled(&p, color32::WHITE).with_angle_and_pivot((float)math::PI / 2, { 0, 0 }));
		assert((m.vertices[0].pos - (Pos2){ -1, 0 }).length_sq() < 1e-10f);
		assert((m.vertices[2].pos - (Pos2){ -4, 2 }).length_sq() < 1e-10f);

		// tessellate_band_stroke_kind
		Rangef yr = a_helpers::band_no_feather(band_shape::stroke(&sq, { 2, color32::WHITE }).with_stroke_kind(INSIDE)).calc_bounds().y_range();
		assert(yr.min == 0 && yr.max == 10);
		yr = a_helpers::band_no_feather(band_shape::stroke(&sq, { 2, color32::WHITE }).with_stroke_kind(OUTSIDE)).calc_bounds().y_range();
		assert(yr.min == -2 && yr.max == 12);
		yr = a_helpers::band_no_feather(band_shape::stroke(&sq, { 2, color32::WHITE })).calc_bounds().y_range();
		assert(yr.min == -1 && yr.max == 11);

		// A non-finite angle paints nothing:
		m = a_helpers::band_no_feather(band_shape::filled(&sq, color32::WHITE).with_angle_and_pivot(float::nan, { 0, 0 }));
		assert(m.is_empty());
	};
}

fn void a_rounded_rect()
{
	Rect r = rect::from_min_max({ 0, 0 }, { 100, 100 });
	RoundedRect rounded = rounded_rect::new(r, { 10, 0, 0, 20 });
	assert(rounded.clamp_pos({ 50, 50 }).eq({ 50, 50 }));
	assert(rounded.clamp_pos({ 100, 0 }).eq({ 100, 0 }));
	assert(rounded.clamp_pos({ -10, 50 }).eq({ 0, 50 }));
	Pos2 clamped = rounded.clamp_pos({ 0, 0 });
	assert((clamped - (Pos2){ 10, 10 }).length() - 10 < 0.001f);
	float expected = 10.0f - 10.0f / (float)math::SQRT2;
	assert((clamped - (Pos2){ expected, expected }).length() < 0.001f);
	assert(rounded.clamp_pos({ 10, 0 }).eq({ 10, 0 }));
	// The south-east corner too:
	Pos2 se = rounded.clamp_pos({ 100, 100 });
	assert(math::abs((se - (Pos2){ 80, 80 }).length() - 20) < 0.001f);

	// expand
	RoundedRect expanded = rounded_rect::new(rect::from_min_max({ 10, 10 }, { 90, 90 }), corner_radius_f32::same(20)).expand(10);
	assert(expanded.rect.eq(r) && expanded.corner_radius == corner_radius_f32::same(30));
	assert(expanded.shrink(10).rect.eq(rect::from_min_max({ 10, 10 }, { 90, 90 })));

	// oversized_radius_is_clamped
	assert(rounded_rect::new(r, corner_radius_f32::same(200)) == rounded_rect::new(r, corner_radius_f32::same(50)));
	assert(rounded_rect::new(r, corner_radius_f32::same(200)).corner_radius == corner_radius_f32::same(50));

	Rect rr;
	CornerRadiusF32 cr;
	rounded_rect::from_rect(r).into_parts(&rr, &cr);
	assert(rr.eq(r) && cr == corner_radius_f32::ZERO);
}

fn void a_corner_radius()
{
	// add_and_sub_saturate_at_zero
	assert(corner_radius_f32::same(2) + corner_radius_f32::same(-5) == corner_radius_f32::ZERO);
	assert(corner_radius_f32::same(2) - corner_radius_f32::same(5) == corner_radius_f32::ZERO);
	CornerRadiusF32 crf = corner_radius_f32::same(1);
	crf += -3.0f;
	assert(crf == corner_radius_f32::ZERO);
	crf -= -2.0f;
	assert(crf == corner_radius_f32::same(2));
	assert((crf * 2.0f) == corner_radius_f32::same(4) && (crf / 2.0f) == corner_radius_f32::same(1));
	assert(crf.is_same() && !crf.with_east(1).is_same());
	assert(crf.with_north(5).nw == 5 && crf.with_south(5).sw == 5 && crf.with_west(5).sw == 5);
	assert(crf.at_least(3) == corner_radius_f32::same(3) && crf.at_most(1) == corner_radius_f32::same(1));
	assert(corner_radius_f32::from(3) == corner_radius_f32::same(3));
	assert(corner_radius_f32::from(corner_radius::same(4)) == corner_radius_f32::same(4));
	assert(corner_radius_f32::from(2.5f) == corner_radius_f32::same(2.5f));

	// u8 version: saturating arithmetic
	CornerRadius c = corner_radius::same(200);
	assert(c + c == corner_radius::same(255));
	assert(c + (char)100 == corner_radius::same(255));
	assert(corner_radius::same(5) - corner_radius::same(10) == corner_radius::ZERO);
	assert(corner_radius::same(5) - (char)10 == corner_radius::ZERO);
	assert(c * 2.0f == corner_radius::same(255) && c / 2.0f == corner_radius::same(100));
	assert(c.is_same() && !corner_radius::ZERO.at_least(1).is_zero() && corner_radius::ZERO.is_zero());
	assert(c.at_most(10) == corner_radius::same(10) && c.average() == 200);
	assert(corner_radius::from(2.6f) == corner_radius::same(3));
	assert(corner_radius::from(-3.0f) == corner_radius::ZERO);
	assert(corner_radius::from(1000.0f) == corner_radius::same(255));
	assert(corner_radius::from(7) == corner_radius::same(7));
	assert(corner_radius::from(corner_radius_f32::same(4.4f)) == corner_radius::same(4));
	assert(corner_radius::from_f32(float::nan) == corner_radius::ZERO);
}

fn void a_margin()
{
	Margin m = margin::symmetric(4, 2);
	assert(m.sum().eq({ 8, 4 }) && m.left_top().eq({ 4, 2 }) && m.right_bottom().eq({ 4, 2 }));
	assert(m.leftf() == 4 && m.rightf() == 4 && m.topf() == 2 && m.bottomf() == 2);
	assert(!m.is_same() && margin::same(3).is_same());
	Rect r = rect::from_min_max({ 10, 10 }, { 20, 20 });
	assert((r + m).eq(rect::from_min_max({ 6, 8 }, { 24, 22 })) && (r - m).eq(rect::from_min_max({ 14, 12 }, { 16, 18 })));
	assert(m.expand_rect(r).eq(r + m) && m.shrink_rect(r).eq(r - m));
	assert(m.gate_xy({ true, false }) == (Margin){ 4, 4, 0, 0 });
	assert(margin::same(100) + margin::same(100) == margin::same(127));
	assert(margin::same(-100) - margin::same(100) == margin::same(-128));
	assert(margin::same(100) + (ichar)100 == margin::same(127) && margin::same(1) - (ichar)2 == margin::same(-1));
	assert(margin::same(3) * 1.5f == margin::same(5) && margin::same(9) / 2.0f == margin::same(5));
	assert(margin::from(2.4f) == margin::same(2) && margin::from(300.0f) == margin::same(127) && margin::from(5) == margin::same(5));
	assert(margin::from((Vec2){ 1, 2 }) == margin::symmetric(1, 2));
	assert(margin::from(margin_f32::same(2.6f)) == margin::same(2)); // truncates, like Rust's `as`
	assert(margin::from(m) == m);

	MarginF32 mf = margin_f32::symmetric(4, 2);
	assert(mf == margin_f32::from(m) && mf == margin_f32::from_i8s(m));
	assert(mf.sum().eq({ 8, 4 }) && mf.left_top().eq({ 4, 2 }) && mf.right_bottom().eq({ 4, 2 }) && !mf.is_same());
	assert((r + mf).eq(r + m) && (r - mf).eq(r - m));
	assert(mf + mf == margin_f32::symmetric(8, 4) && mf - mf == margin_f32::ZERO);
	assert(mf + 1.0f == margin_f32::symmetric(5, 3) && mf - 1.0f == margin_f32::symmetric(3, 1));
	assert(mf * 2.0f == margin_f32::symmetric(8, 4) && mf / 2.0f == margin_f32::symmetric(2, 1));
	assert(margin_f32::from(1.5f) == margin_f32::same(1.5f) && margin_f32::from(2) == margin_f32::same(2) && margin_f32::from(mf) == mf);
	assert(margin_f32::from((Vec2){ 1, 2 }) == margin_f32::symmetric(1, 2));
}

fn void a_stroke_and_color_mode()
{
	Stroke s = stroke::new(2, color32::RED);
	assert(!s.is_empty() && stroke::NONE.is_empty() && stroke::new(0, color32::RED).is_empty());
	assert(s == s && !(s == stroke::NONE));
	Stroke l = stroke::new(0, color32::BLACK).lerp(stroke::new(2, color32::WHITE), 0.5f);
	assert(l.width == 1);

	// round_center_to_pixel: odd widths are centered on pixel centers, even ones on pixel edges
	float x = 10.2f;
	stroke::new(1, color32::RED).round_center_to_pixel(1, &x);
	assert(x == 10.5f);
	x = 10.2f;
	stroke::new(2, color32::RED).round_center_to_pixel(1, &x);
	assert(x == 10);
	Rect r = rect::from_min_max({ 0.2f, 0.2f }, { 9.7f, 9.7f });
	stroke::new(1, color32::RED).round_rect_to_pixel(1, &r);
	assert(r.eq(rect::from_min_max({ 0.5f, 0.5f }, { 9.5f, 9.5f })), "%s", r);
	r = rect::from_min_max({ 0.2f, 0.2f }, { 9.7f, 9.7f });
	stroke::new(2, color32::RED).round_rect_to_pixel(1, &r);
	assert(r.eq(rect::from_min_max({ 0, 0 }, { 10, 10 })), "%s", r);

	ColorMode solid = color_mode::solid(color32::RED);
	assert(solid.color_at(rect::NOTHING, { 0, 0 }).same_as(color32::RED));
	ColorMode uv = color_mode::uv(&a_helpers::uv_red_if_left);
	assert(uv.color_at(rect::from_min_max({ 0, 0 }, { 10, 10 }), { 1, 5 }).same_as(color32::RED));
	assert(uv.color_at(rect::from_min_max({ 0, 0 }, { 10, 10 }), { 9, 5 }).same_as(color32::BLUE));
	assert(solid == solid && !(solid == uv) && !(uv == uv) && !(color_mode::TRANSPARENT == solid)); // uv modes never compare equal (Rust)

	PathStroke ps = path_stroke::new(2, color32::RED);
	assert(ps.kind == MIDDLE && ps.outside().kind == OUTSIDE && ps.inside().kind == INSIDE && ps.outside().middle().kind == MIDDLE);
	assert(ps.with_kind(INSIDE).kind == INSIDE);
	assert(!ps.is_empty() && path_stroke::NONE.is_empty() && path_stroke::new(0, color32::RED).is_empty());
	assert(ps == path_stroke::from(s) && path_stroke::from(stroke::NONE) == path_stroke::NONE);
	assert(path_stroke::from(ps) == ps && !(ps == ps.outside()));
	assert(path_stroke::new_uv(1, &a_helpers::uv_red_if_left).color.kind == UV);
	assert(stroke::new(3, color32::RED).width == 3);
}

fn void a_shadow_brush_direction_viewport()
{
	Shadow sh = { { 10, 20 }, 15, 2, color32::from_black_alpha(96) };
	MarginF32 m = sh.margin();
	assert(m == (MarginF32){ -0.5f, 19.5f, -10.5f, 29.5f });
	RectShape rs = sh.as_shape(rect::from_min_max({ 0, 0 }, { 100, 100 }), corner_radius::same(4));
	assert(rs.blur_width == 15 && rs.rect.center().eq({ 60, 70 }) && rs.rect.width() == 104);
	assert(sh.visual_bounding_rect(rect::from_min_max({ 0, 0 }, { 100, 100 })).contains_rect(rs.rect));
	assert(sh == sh && !(sh == shadow::NONE));
	Brush b = { texture_id::managed(3), rect::from_min_max({ 0, 0 }, { 1, 1 }) };
	assert(b == b);
	assert(Direction.LEFT_TO_RIGHT.is_horizontal() && Direction.RIGHT_TO_LEFT.is_horizontal() && !Direction.TOP_DOWN.is_horizontal());
	assert(Direction.TOP_DOWN.is_vertical() && Direction.BOTTOM_UP.is_vertical() && !Direction.LEFT_TO_RIGHT.is_vertical());

	// test_viewport_rounding: two adjacent viewports should never overlap
	float[3] ppps = { 0.618f, 1.0f, (float)math::PI };
	for (int i = 0; i <= 10_000; i += 7)
	{
		float x = (float)i / 97.0f;
		Rect left = rect::from_min_max({ 0, 0 }, { 100, 100 }).with_max_x(x);
		Rect right = rect::from_min_max({ 0, 0 }, { 100, 100 }).with_min_x(x);
		foreach (ppp : ppps)
		{
			ViewportInPixels lv = viewport_in_pixels::from_points(&left, ppp, { 100, 100 });
			ViewportInPixels rv = viewport_in_pixels::from_points(&right, ppp, { 100, 100 });
			assert(lv.left_px + lv.width_px == rv.left_px);
		}
	}
	PaintCallbackInfo info = { rect::from_min_max({ 0, 0 }, { 50, 50 }), rect::from_min_max({ 10, 10 }, { 20, 20 }), 2, { 100, 100 } };
	ViewportInPixels vp = info.viewport_in_pixels();
	assert(vp.left_px == 0 && vp.width_px == 100 && vp.height_px == 100 && vp.from_bottom_px == 0);
	ViewportInPixels cp = info.clip_rect_in_pixels();
	assert(cp.left_px == 20 && cp.top_px == 20 && cp.width_px == 20 && cp.from_bottom_px == 60);
}

fn void a_shape_constructors_and_bounds()
{
	@pool()
	{
		Shape c = shape::circle_filled({ 10, 10 }, 5, color32::RED);
		assert(c.kind == CIRCLE && c.visual_bounding_rect().eq(rect::from_min_max({ 5, 5 }, { 15, 15 })));
		assert(shape::circle_stroke({ 10, 10 }, 5, { 2, color32::RED }).visual_bounding_rect().eq(rect::from_min_max({ 4, 4 }, { 16, 16 })));
		assert(!shape::circle_filled({ 0, 0 }, 5, color32::TRANSPARENT).visual_bounding_rect().is_positive());
		Shape e = shape::ellipse_filled({ 0, 0 }, { 10, 5 }, color32::RED);
		assert(e.visual_bounding_rect().eq(rect::from_min_max({ -10, -5 }, { 10, 5 })));
		Rect erb = shape::from(ellipse_shape::stroke({ 0, 0 }, { 10, 5 }, { 2, color32::RED }).with_angle((float)math::PI / 2)).visual_bounding_rect();
		assert(math::abs(erb.width() - 12) < 1e-3f && math::abs(erb.height() - 22) < 1e-3f, "%s", erb);
		EllipseShape ep = ellipse_shape::filled({ 10, 0 }, { 2, 1 }, color32::RED).with_angle_and_pivot((float)math::PI, { 0, 0 });
		assert((ep.center - (Pos2){ -10, 0 }).length() < 1e-4f);

		Shape seg = shape::line_segment({ 0, 0 }, { 10, 0 }, { 2, color32::RED });
		assert(seg.visual_bounding_rect().eq(rect::from_min_max({ -1, -1 }, { 11, 1 })));
		assert(shape::hline({ 0, 10 }, 5, { 1, color32::RED }).line_segment.points[1].eq({ 10, 5 }));
		assert(shape::vline(5, { 0, 10 }, { 1, color32::RED }).line_segment.points[1].eq({ 5, 10 }));

		Pos2[3] tri = { { 0, 0 }, { 10, 0 }, { 0, 10 } };
		Shape poly = shape::convex_polygon(&tri, color32::RED, { 2, color32::BLUE });
		assert(poly.kind == PATH && poly.path.closed && poly.visual_bounding_rect().eq(rect::from_min_max({ -1, -1 }, { 11, 11 })));
		assert(shape::closed_line(&tri, { 1, color32::RED }).path.closed && !shape::line(&tri, { 1, color32::RED }).path.closed);
		assert(!path_shape::line(&tri, path_stroke::NONE).visual_bounding_rect().is_positive());
		assert(path_shape::closed_line(&tri, path_stroke::NONE).closed && path_shape::convex_polygon(&tri, color32::RED, path_stroke::NONE).closed);

		Shape rs = shape::rect_stroke(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius::same(2), { 2, color32::RED }, OUTSIDE);
		assert(rs.visual_bounding_rect().eq(rect::from_min_max({ -2, -2 }, { 12, 12 })));
		assert(shape::rect(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius::ZERO, color32::RED, { 2, color32::RED }, MIDDLE).visual_bounding_rect().eq(rect::from_min_max({ -1, -1 }, { 11, 11 })));
		RectShape rsh = rect_shape::filled(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius::ZERO, color32::RED).with_blur_width(4);
		assert(rsh.visual_bounding_rect().eq(rect::from_min_max({ -2, -2 }, { 12, 12 })));
		assert(rsh.with_angle((float)math::PI / 4).visual_bounding_rect().width() > 14);
		RectShape piv = rect_shape::filled(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius::ZERO, color32::RED).with_angle_and_pivot((float)math::PI, { 0, 0 });
		assert((piv.rect.center() - (Pos2){ -5, -5 }).length() < 1e-4f);
		RectShape tex = rect_shape::filled(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius::ZERO, color32::WHITE).with_texture(texture_id::managed(7), rect::from_min_max({ 0, 0 }, { 1, 1 }));
		assert(tex.fill_texture_id().eq(texture_id::managed(7)) && shape::from(tex).texture_id().eq(texture_id::managed(7)));
		assert(rsh.fill_texture_id().eq(epaint::TEXTURE_DEFAULT) && rsh.with_round_to_pixels(false).round_to_pixels.has_value);
		assert(!shape::rect_filled(rect::NOTHING, corner_radius::ZERO, color32::TRANSPARENT).visual_bounding_rect().is_positive());

		Shape img = shape::image(texture_id::managed(9), rect::from_min_max({ 0, 0 }, { 4, 4 }), rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::WHITE);
		assert(img.kind == MESH && img.texture_id().eq(texture_id::managed(9)) && img.visual_bounding_rect().eq(rect::from_min_max({ 0, 0 }, { 4, 4 })));
		Shape grad = shape::gradient_rect(rect::from_min_max({ 0, 0 }, { 4, 4 }), TOP_DOWN, { color32::RED, color32::BLUE });
		assert(grad.mesh.vertices[0].color.same_as(color32::RED) && grad.mesh.vertices[3].color.same_as(color32::BLUE));
		assert(shape::gradient_rect(rect::from_min_max({ 0, 0 }, { 4, 4 }), BOTTOM_UP, { color32::RED, color32::BLUE }).mesh.vertices[0].color.same_as(color32::BLUE));
		assert(shape::gradient_rect(rect::from_min_max({ 0, 0 }, { 4, 4 }), LEFT_TO_RIGHT, { color32::RED, color32::BLUE }).mesh.vertices[1].color.same_as(color32::BLUE));
		assert(shape::gradient_rect(rect::from_min_max({ 0, 0 }, { 4, 4 }), RIGHT_TO_LEFT, { color32::RED, color32::BLUE }).mesh.vertices[1].color.same_as(color32::RED));
		Shape rt = shape::rotated_triangle(rect::from_min_max({ 0, 0 }, { 10, 10 }), 0, color32::RED);
		assert(rt.kind == PATH && rt.path.points.len == 3);

		Shape clear = shape::clear(rect::from_min_max({ 0, 0 }, { 5, 5 }));
		assert(clear.visual_bounding_rect().eq(rect::from_min_max({ 0, 0 }, { 5, 5 })));
		Shape cb = shape::paint_callback(rect::from_min_max({ 0, 0 }, { 5, 5 }), null);
		assert(cb.kind == CALLBACK && cb.visual_bounding_rect().eq(rect::from_min_max({ 0, 0 }, { 5, 5 })) && cb.callback == cb.callback);
		assert(!shape::NOOP.visual_bounding_rect().is_positive());
		Shape[2] parts = { c, seg };
		Shape v = shape::vec(&parts);
		assert(v.visual_bounding_rect().eq(rect::from_min_max({ -1, -1 }, { 15, 15 })));
		assert(v.texture_id().eq(epaint::TEXTURE_DEFAULT));

		// Dashed and dotted lines
		Pos2[2] line = { { 0, 0 }, { 100, 0 } };
		Shape[] dashes = shape::dashed_line(&line, { 1, color32::RED }, 10, 10);
		assert(dashes.len == 5, "dashes %d", dashes.len);
		Shape[] dots = shape::dotted_line(&line, color32::RED, 10, 1);
		assert(dots.len == 10, "dots %d", dots.len);
		float[2] dl = { 10, 20 };
		float[2] gl = { 5, 5 };
		Shape[] off = shape::dashed_line_with_offset(&line, { 1, color32::RED }, &dl, &gl, 5);
		assert(off.len > 0);
		ShapeList list;
		list.init(tmem);
		shape::dashed_line_many(&line, { 1, color32::RED }, 10, 10, &list);
		shape::dashed_line_many_with_offset(&line, { 1, color32::RED }, &dl, &gl, 0, &list);
		assert(list.len() > dashes.len);
	};
}

fn void a_shape_transform_and_adjust_colors()
{
	@pool()
	{
		Shape c = shape::circle_stroke({ 10, 10 }, 5, { 2, color32::RED });
		c.transform({ 2, { 1, 1 } });
		assert(c.circle.center.eq({ 21, 21 }) && c.circle.radius == 10 && c.circle.stroke.width == 4);
		Shape e = shape::ellipse_filled({ 1, 1 }, { 2, 1 }, color32::RED);
		e.scale(2);
		assert(e.ellipse.radius.eq({ 4, 2 }) && e.ellipse.center.eq({ 2, 2 }));
		Shape seg = shape::line_segment({ 0, 0 }, { 1, 0 }, { 1, color32::RED });
		seg.translate({ 5, 5 });
		assert(seg.line_segment.points[1].eq({ 6, 5 }));
		Pos2[2] pts = { { 0, 0 }, { 1, 1 } };
		Shape p = shape::line(&pts, { 1, color32::RED });
		p.scale(3);
		assert(p.path.points[1].eq({ 3, 3 }) && p.path.stroke.width == 3);
		Shape r = shape::from(rect_shape::filled(rect::from_min_max({ 0, 0 }, { 1, 1 }), corner_radius::same(2), color32::RED).with_blur_width(2));
		r.scale(2);
		assert(r.rect.rect.max.eq({ 2, 2 }) && r.rect.corner_radius == corner_radius::same(4) && r.rect.blur_width == 4);
		Shape m = shape::image(epaint::TEXTURE_DEFAULT, rect::from_min_max({ 0, 0 }, { 1, 1 }), rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::WHITE);
		m.translate({ 1, 0 });
		assert(m.mesh.calc_bounds().eq(rect::from_min_max({ 1, 0 }, { 2, 1 })));
		Shape q = shape::from(quadratic_bezier_shape::from_points_stroke({ { 0, 0 }, { 1, 1 }, { 2, 0 } }, false, color32::TRANSPARENT, path_stroke::new(1, color32::RED)));
		q.scale(2);
		assert(q.quadratic_bezier.points[2].eq({ 4, 0 }) && q.quadratic_bezier.stroke.width == 2);
		Shape cu = shape::from(cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 1, 1 }, { 2, 0 }, { 3, 0 } }, false, color32::TRANSPARENT, path_stroke::new(1, color32::RED)));
		cu.scale(2);
		assert(cu.cubic_bezier.points[3].eq({ 6, 0 }));
		Shape cb = shape::paint_callback(rect::from_min_max({ 0, 0 }, { 1, 1 }), null);
		cb.scale(2);
		assert(cb.callback.rect.max.eq({ 2, 2 }));
		Shape cl = shape::clear(rect::from_min_max({ 0, 0 }, { 1, 1 }));
		cl.scale(2);
		assert(cl.clear.max.eq({ 2, 2 }));
		Shape[2] parts = { shape::circle_filled({ 1, 1 }, 1, color32::RED), shape::NOOP };
		Shape v = shape::vec(&parts);
		v.scale(2);
		assert(parts[0].circle.center.eq({ 2, 2 }));

		// ClippedShape.transform: with a transform_after_tessellation, the new transform composes with it
		ClippedShape cs = clipped_shape::new(rect::from_min_max({ 0, 0 }, { 10, 10 }), shape::circle_filled({ 1, 1 }, 1, color32::RED));
		cs.transform(ts_transform::from_scaling(2));
		assert(cs.clip_rect.max.eq({ 20, 20 }) && cs.shape.circle.center.eq({ 2, 2 }));
		cs.transform_after_tessellation = ts_transform::from_translation({ 1, 0 });
		cs.transform(ts_transform::from_scaling(2));
		assert(cs.shape.circle.center.eq({ 2, 2 }) && cs.transform_after_tessellation.scaling == 2);
		ClippedShape zero = { .clip_rect = rect::EVERYTHING, .shape = shape::NOOP };
		assert(zero.effective_transform().scaling == 1);

		// adjust_colors
		Pos2[3] tri = { { 0, 0 }, { 10, 0 }, { 0, 10 } };
		Shape[8] all = {
			shape::circle_stroke({ 0, 0 }, 1, { 1, color32::RED }),
			shape::ellipse_filled({ 0, 0 }, { 1, 1 }, color32::RED),
			shape::line_segment({ 0, 0 }, { 1, 1 }, { 1, color32::RED }),
			shape::convex_polygon(&tri, color32::RED, { 1, color32::RED }),
			shape::rect(rect::from_min_max({ 0, 0 }, { 1, 1 }), corner_radius::ZERO, color32::RED, { 1, color32::RED }),
			shape::image(epaint::TEXTURE_DEFAULT, rect::from_min_max({ 0, 0 }, { 1, 1 }), rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::RED),
			shape::from(quadratic_bezier_shape::from_points_stroke({ { 0, 0 }, { 1, 1 }, { 2, 0 } }, true, color32::RED, path_stroke::new(1, color32::RED))),
			shape::from(cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 1, 1 }, { 2, 0 }, { 3, 0 } }, true, color32::RED, path_stroke::new_uv(1, &a_helpers::uv_red_if_left))),
		};
		Shape all_vec = shape::vec(&all);
		shape_transform::adjust_colors(&all_vec, &a_helpers::make_green);
		assert(all[0].circle.stroke.color.same_as(color32::GREEN));
		assert(all[1].ellipse.fill.same_as(color32::GREEN));
		assert(all[2].line_segment.stroke.color.same_as(color32::GREEN));
		assert(all[3].path.fill.same_as(color32::GREEN) && all[3].path.stroke.color.solid.same_as(color32::GREEN));
		assert(all[4].rect.fill.same_as(color32::GREEN) && all[4].rect.stroke.color.same_as(color32::GREEN));
		assert(all[5].mesh.vertices[0].color.same_as(color32::GREEN));
		assert(all[6].quadratic_bezier.fill.same_as(color32::GREEN));
		ColorMode adj = all[7].cubic_bezier.stroke.color;
		assert(adj.kind == UV && adj.color_at(rect::from_min_max({ 0, 0 }, { 10, 10 }), { 1, 1 }).same_as(color32::GREEN));
		BandPoint[2] bp = { band_point::new(0, { 0, 1 }), band_point::new(1, { 0, 1 }) };
		Shape b = shape::from(band_shape::new(&bp, color32::RED, { 1, color32::RED }));
		shape_transform::adjust_colors(&b, &a_helpers::make_green);
		assert(b.band.fill.same_as(color32::GREEN) && b.band.stroke.color.same_as(color32::GREEN));
		Shape n = shape::NOOP;
		shape_transform::adjust_colors(&n, &a_helpers::make_green);
		Shape cbs = shape::paint_callback(rect::ZERO, null);
		shape_transform::adjust_colors(&cbs, &a_helpers::make_green);
	};
}

fn void a_text_shape_and_tessellation()
{
	Fonts fonts = fonts::new(epaint::TEXT_OPTIONS_DEFAULT, font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		// text_bounding_box_under_rotation
		Shape t = shape::text(&fonts, { 0, 0 }, emath::CENTER_CENTER, "testing123", font_id::monospace(12), color32::BLACK);
		Vec2 size_orig = t.visual_bounding_rect().size();
		t.text.angle = (float)math::PI * 0.5f;
		Vec2 size_rot = t.visual_bounding_rect().size();
		assert(emath::almost_equal(size_orig.x, size_rot.y, 1e-4) && emath::almost_equal(size_orig.y, size_rot.x, 1e-4));

		Galley* g = fonts.layout_no_wrap(tmem, "Hi there", font_id::proportional(14), color32::PLACEHOLDER);
		TextShape ts = text_shape::new({ 10, 10 }, g, color32::RED);
		assert(ts.opacity_factor == 1 && !ts.override_text_color.has_value);
		Tessellator tess = tessellator::new(tmem, 1.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, fonts.font_image_resolution());
		Mesh m = mesh::new(tmem);
		tess.tessellate_text(&ts, &m);
		assert(m.vertices.len() > 0);
		bool all_red = true;
		foreach (v : m.vertices) all_red &= v.color.same_as(color32::RED);
		assert(all_red, "placeholder colors are replaced by the fallback color");

		// override, opacity, underline, rotation
		Mesh m2 = mesh::new(tmem);
		TextShape ts2 = ts.with_override_text_color(color32::BLUE).with_opacity_factor(0.5f).with_underline({ 1, color32::GREEN }).with_angle(0.3f);
		tess.tessellate_text(&ts2, &m2);
		assert(m2.vertices.len() > m.vertices.len());
		assert(m2.vertices[0].color.same_as(color32::BLUE.gamma_multiply(0.5f)));
		// zero opacity: nothing
		Mesh m3 = mesh::new(tmem);
		TextShape ts3 = ts.with_opacity_factor(0);
		tess.tessellate_text(&ts3, &m3);
		assert(m3.is_empty());
		// culled
		tess.set_clip_rect(rect::from_min_max({ 1000, 1000 }, { 1001, 1001 }));
		tess.tessellate_text(&ts, &m3);
		assert(m3.is_empty());

		TextShape anchored = ts.with_angle_and_anchor((float)math::PI, emath::CENTER_CENTER);
		assert(anchored.angle == (float)math::PI && !anchored.pos.eq(ts.pos));

		// TextShape.transform copies the galley:
		TextShape moved = ts.with_underline({ 1, color32::GREEN });
		moved.transform({ 2, { 5, 0 } });
		assert(moved.pos.eq({ 25, 20 }) && moved.underline.width == 2 && moved.galley != g);
		assert(math::abs(moved.galley.rect.width() - 2 * g.rect.width()) < 1e-3f);
		Shape shp = shape::from(ts);
		shp.scale(2);
		assert(shp.text.galley != g && g.rect.width() * 2 == shp.text.galley.rect.width());
		// adjust_colors copies too:
		Shape adj = shape::galley_with_override_text_color({ 0, 0 }, g, color32::BLUE);
		assert(adj.text.override_text_color.value.same_as(color32::BLUE));
		shape_transform::adjust_colors(&adj, &a_helpers::make_green);
		assert(adj.text.galley != g && adj.text.override_text_color.value.same_as(color32::GREEN));

		// Debug text rects and a text shape through tessellate_shapes:
		TessellationOptions opts = epaint::TESSELLATION_OPTIONS_DEFAULT;
		opts.debug_paint_text_rects = true;
		opts.round_text_to_pixels = false;
		Tessellator dbg = tessellator::new(tmem, 1.0f, opts, fonts.font_image_resolution());
		ClippedShape[1] shapes = { clipped_shape::new(rect::EVERYTHING, shape::galley({ 0.3f, 0.3f }, g, color32::WHITE)) };
		ClippedPrimitiveList prims = dbg.tessellate_shapes(&shapes);
		assert(prims.len() == 1 && prims[0].primitive.mesh.vertices.len() > m.vertices.len());
	};
}

fn void a_tessellator_rust_tests()
{
	@pool()
	{
		// test_tessellator
		Rect rect = rect::from_min_max({ 0, 0 }, { 1, 1 });
		Mesh m1 = mesh::with_texture(tmem, texture_id::managed(1));
		m1.add_rect_with_uv(rect, rect, color32::WHITE);
		Mesh m2 = mesh::with_texture(tmem, texture_id::managed(2));
		m2.add_rect_with_uv(rect, rect, color32::WHITE);
		Shape[2] parts = { shape::mesh(m1), shape::mesh(m2) };
		ClippedShape[1] clipped = { clipped_shape::new(rect, shape::vec(&parts)) };
		Tessellator tess = tessellator::new(tmem, 1.0f, tessellation_options::DEFAULT, { 1024, 1024 });
		assert(tess.tessellate_shapes(&clipped).len() == 2);

		// transform_before_and_after_rounding
		Shape s = shape::rect_filled(rect::from_min_max({ 0.5f, 0.5f }, { 10.5f, 10.5f }), corner_radius::ZERO, color32::WHITE);
		ClippedShape immediate = clipped_shape::new(rect::EVERYTHING, s);
		immediate.transform(ts_transform::from_scaling(3));
		assert(a_helpers::tessellated_bounds(immediate).eq(rect::from_min_max({ 2, 2 }, { 32, 32 })));
		ClippedShape after = clipped_shape::new(rect::EVERYTHING, s);
		after.transform_after_tessellation = ts_transform::from_scaling(3);
		Rect ab = a_helpers::tessellated_bounds(after);
		assert(ab.eq(rect::from_min_max({ 3, 3 }, { 33, 33 })), "%s", ab);

		// path_bounding_box
		for (int i = 1; i <= 100; i++)
		{
			float width = (float)i;
			Rect expected = rect::from_min_max({ 0, 0 }, { 10, 10 }).expand(width * 0.5f + 1.5f);
			Mesh mesh = mesh::new(tmem);
			epaint::Path path;
			path.points.init(tmem);
			Pos2[6] pts = { { 0, 0 }, { 2, 0 }, { 5, 5 }, { 0, 5 }, { 0, 7 }, { 10, 10 } };
			path.add_open_points(&pts);
			PathStroke ps = path_stroke::new_uv(width, &a_helpers::uv_check_bbox, &expected);
			path.stroke(1.5f, CLOSED, &ps, &mesh);
			assert(mesh.vertices.len() > 0);
		}
	};
}

fn void a_tessellate_all_kinds()
{
	@pool()
	{
		Pos2[4] quad = { { 0, 0 }, { 10, 0 }, { 10, 10 }, { 0, 10 } };
		Pos2[3] open3 = { { 0, 0 }, { 10, 0 }, { 10, 10 } };
		// A sharp corner (cut off) and a duplicated point:
		Pos2[5] sharp = { { 0, 0 }, { 10, 0 }, { 10, 0 }, { 0, 1 }, { 5, 5 } };
		BandPoint[2] bp = { band_point::new(0, { 0, 5 }), band_point::new(10, { 0, 5 }) };
		Shape[] shapes = {
			shape::circle_filled({ 50, 50 }, 1, color32::RED),
			shape::circle_filled({ 50, 50 }, 4, color32::RED),
			shape::from((CircleShape){ { 50, 50 }, 10, color32::RED, { 1, color32::WHITE } }),
			shape::circle_stroke({ 50, 50 }, 30, { 1, color32::WHITE }),
			shape::circle_filled({ 50, 50 }, 100, color32::RED),
			shape::circle_filled({ 50, 50 }, 0, color32::RED),
			shape::ellipse_filled({ 50, 50 }, { 20, 10 }, color32::RED),
			shape::from(ellipse_shape::stroke({ 50, 50 }, { 20, 10 }, { 2, color32::RED }).with_angle(0.5f)),
			shape::ellipse_filled({ 50, 50 }, { 0, 10 }, color32::RED),
			shape::line_segment({ 0.3f, 0 }, { 0.3f, 10 }, { 1, color32::RED }),
			shape::line_segment({ 0.3f, 10 }, { 0.3f, 0 }, { 1, color32::RED }),
			shape::line_segment({ 0, 5.2f }, { 10, 5.2f }, { 2, color32::RED }),
			shape::line_segment({ 10, 5.2f }, { 0, 5.2f }, { 2, color32::RED }),
			shape::line_segment({ 0, 0 }, { 10, 10 }, stroke::NONE),
			shape::convex_polygon(&quad, color32::RED, { 2, color32::WHITE }),
			shape::convex_polygon(&quad, color32::RED, { 0.5f, color32::WHITE }),
			shape::line(&open3, { 3, color32::WHITE }),
			shape::line(&sharp, { 3, color32::WHITE }),
			shape::closed_line(&sharp, { 3, color32::WHITE }),
			shape::from(path_shape::convex_polygon(&quad, color32::RED, path_stroke::new(2, color32::WHITE).inside())),
			shape::from(path_shape::convex_polygon(&quad, color32::RED, path_stroke::new(2, color32::WHITE).outside())),
			shape::from(path_shape::convex_polygon(&quad, color32::RED, (PathStroke){ 2, color_mode::TRANSPARENT, INSIDE })),
			shape::from(path_shape::convex_polygon(&quad, color32::RED, (PathStroke){ 2, color_mode::TRANSPARENT, MIDDLE })),
			shape::from(path_shape::closed_line(&quad, path_stroke::new_uv(2, &a_helpers::uv_red_if_left))),
			shape::from(path_shape::line(&open3, path_stroke::new_uv(0.5f, &a_helpers::uv_red_if_left))),
			shape::from(band_shape::new(&bp, color32::RED, { 1, color32::WHITE })),
			shape::rect(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(4), color32::RED, { 1, color32::WHITE }, INSIDE),
			shape::rect(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(4), color32::RED, { 1, color32::WHITE }, MIDDLE),
			shape::rect(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(4), color32::RED, { 1, color32::WHITE }, OUTSIDE),
			shape::rect(rect::from_min_max({ 0, 0 }, { 3, 3 }), corner_radius::ZERO, color32::RED, { 2, color32::WHITE }, OUTSIDE),
			shape::rect_filled(rect::from_min_max({ 0, 0 }, { 1, 20 }), corner_radius::ZERO, color32::RED),
			shape::rect_filled(rect::from_min_max({ 0, 0 }, { 20, 1 }), corner_radius::ZERO, color32::RED),
			shape::rect_filled(rect::from_min_max({ -float::inf, 0 }, { float::inf, 20 }), corner_radius::ZERO, color32::RED),
			shape::from(rect_shape::filled(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(30), color32::RED).with_blur_width(8)),
			shape::from(rect_shape::new(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(2), color32::RED, { 1, color32::WHITE }, INSIDE).with_angle(0.5f).with_round_to_pixels(false)),
			shape::from(rect_shape::new(rect::from_min_max({ 0, 0 }, { 20, 20 }), corner_radius::same(2), color32::WHITE, { 1, color32::WHITE }, INSIDE).with_texture(texture_id::managed(1), rect::from_min_max({ 0, 0 }, { 1, 1 }))),
			shape::from(quadratic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 20 }, { 20, 0 } }, true, color32::RED, path_stroke::new(1, color32::WHITE))),
			shape::from(quadratic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 20 }, { 20, 0 } }, false, color32::TRANSPARENT, path_stroke::new(1, color32::WHITE))),
			shape::from(cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 10 }, { 20, -10 }, { 30, 0 } }, true, color32::RED, path_stroke::new(1, color32::WHITE))),
			shape::from(cubic_bezier_shape::from_points_stroke({ { 0, 0 }, { 10, 10 }, { 20, -10 }, { 30, 0 } }, false, color32::TRANSPARENT, path_stroke::new(1, color32::WHITE))),
			shape::NOOP,
			shape::paint_callback(rect::from_min_max({ 0, 0 }, { 5, 5 }), null),
			shape::clear(rect::from_min_max({ 0, 0 }, { 5, 5 })),
			shape::clear(rect::from_min_max({ 500, 500 }, { 501, 501 })),
		};
		ClippedShapeList list;
		list.init(tmem);
		foreach (s : shapes) list.push(clipped_shape::new(rect::from_min_max({ -100, -100 }, { 200, 200 }), s));
		// An empty clip rect and an invalid transform are skipped:
		list.push(clipped_shape::new(rect::NOTHING, shape::circle_filled({ 0, 0 }, 3, color32::RED)));
		ClippedShape bad = clipped_shape::new(rect::EVERYTHING, shape::circle_filled({ 0, 0 }, 3, color32::RED));
		bad.transform_after_tessellation = { float::nan, { 0, 0 } };
		list.push(bad);

		PreparedDisc[2] discs = { { 2, 4, rect::from_min_max({ 0, 0 }, { 0.1f, 0.1f }) }, { 8, 12, rect::from_min_max({ 0.1f, 0 }, { 0.2f, 0.1f }) } };
		Tessellator tess = tessellator::new(tmem, 1.5f, epaint::TESSELLATION_OPTIONS_DEFAULT, { 64, 64 }, &discs);
		ClippedPrimitiveList prims = tess.tessellate_shapes(list.array_view());
		int meshes, callbacks, clears;
		foreach (p : prims)
		{
			switch (p.primitive.kind)
			{
				case MESH: meshes++; assert(p.primitive.mesh.is_valid() && !p.primitive.mesh.is_empty());
				case CALLBACK: callbacks++;
				case CLEAR: clears++;
			}
		}
		assert(callbacks == 1 && clears == 1 && meshes == 3, "%d %d %d", meshes, callbacks, clears);

		// Without feathering, and with the debug options:
		TessellationOptions opts = epaint::TESSELLATION_OPTIONS_DEFAULT;
		opts.feathering = false;
		opts.prerasterized_discs = false;
		opts.coarse_tessellation_culling = false;
		opts.round_line_segments_to_pixels = false;
		opts.round_rects_to_pixels = false;
		opts.debug_paint_clip_rects = true;
		opts.debug_ignore_clip_rects = true;
		opts.validate_meshes = true;
		Tessellator plain = tessellator::new(tmem, 1, opts, { 64, 64 });
		ClippedPrimitiveList prims2 = plain.tessellate_shapes(list.array_view());
		assert(prims2.len() > prims.len());
		foreach (p : prims2) assert(p.clip_rect.eq(rect::EVERYTHING));

		// tessellate_mesh / invalid mesh
		Mesh out = mesh::new(tmem);
		Mesh inv = mesh::new(tmem);
		inv.indices.push(5);
		plain.tessellate_mesh(&inv, &out);
		Shape inv_shape = shape::mesh(inv);
		plain.tessellate_shape(&inv_shape, &out);
		assert(out.is_empty());
		Mesh ok = mesh::new(tmem);
		ok.add_colored_rect(rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::RED);
		plain.tessellate_mesh(&ok, &out);
		assert(out.vertices.len() == 4);

		// Thin rect with feathering and a rotated, transformed shape:
		ClippedShape tr = clipped_shape::new(rect::from_min_max({ 0, 0 }, { 100, 100 }), shape::circle_filled({ 10, 10 }, 5, color32::RED));
		tr.transform_after_tessellation = { 2, { 3, 3 } };
		ClippedShape[1] trs = { tr };
		ClippedPrimitiveList tp = tess.tessellate_shapes(&trs);
		assert(tp.len() == 1 && (tp[0].primitive.mesh.calc_bounds().center() - (Pos2){ 23, 23 }).length() < 0.5f);
		// A callback with a transform:
		ClippedShape cbt = clipped_shape::new(rect::EVERYTHING, shape::paint_callback(rect::from_min_max({ 0, 0 }, { 1, 1 }), null));
		cbt.transform_after_tessellation = ts_transform::from_scaling(2);
		ClippedShape[1] cbts = { cbt };
		ClippedPrimitiveList cbp = tess.tessellate_shapes(&cbts);
		assert(cbp.len() == 1 && cbp[0].primitive.callback.rect.max.eq({ 2, 2 }));
	};
}

fn void a_path_helpers()
{
	@pool()
	{
		List{Pos2} pts;
		pts.init(tmem);
		// A rounded rect without straight edges between some corners has no duplicated vertices:
		path::rounded_rectangle(&pts, rounded_rect::new(rect::from_min_max({ 0, 0 }, { 10, 10 }), corner_radius_f32::same(5)));
		for (sz i = 0; i < pts.len(); i++) assert(!pts[i].eq(pts[(i + 1) % pts.len()]), "duplicate at %d", i);
		path::rounded_rectangle(&pts, rounded_rect::from_rect(rect::from_min_max({ 0, 0 }, { 10, 10 })));
		assert(pts.len() == 4);
		pts.clear();
		path::add_circle_quadrant(&pts, { 0, 0 }, 0, 0);
		assert(pts.len() == 1);
		float[5] radii = { 1, 4, 10, 30, 100 };
		foreach (r : radii)
		{
			pts.clear();
			path::add_circle_quadrant(&pts, { 0, 0 }, r, 1);
			assert(pts.len() >= 3 && (pts[0] - (Pos2){ 0, r }).length() < 1e-4f);
			epaint::Path p;
			p.points.init(tmem);
			p.add_circle({ 0, 0 }, r);
			assert(p.points.len() >= 9);
		}
		epaint::Path p;
		p.points.init(tmem);
		Pos2[2] seg = { { 0, 0 }, { 10, 0 } };
		p.add_open_points(&seg);
		Mesh m = mesh::new(tmem);
		PathStroke ps = path_stroke::new(1, color32::RED);
		p.stroke_open(1, &ps, &m);
		p.stroke_closed(0, &ps, &m);
		p.fill(1, color32::RED, &m);
		p.clear();
		Pos2[4] ccw = { { 0, 0 }, { 0, 10 }, { 10, 10 }, { 10, 0 } };
		p.add_line_loop(&ccw);
		p.fill(1, color32::RED, &m);
		p.fill_with_uv(1, color32::WHITE, epaint::TEXTURE_DEFAULT, &a_helpers::uv_identity, null, &m);
		p.fill_with_uv(0, color32::WHITE, epaint::TEXTURE_DEFAULT, &a_helpers::uv_identity, null, &m);
		p.fill_with_uv(0, color32::TRANSPARENT, epaint::TEXTURE_DEFAULT, &a_helpers::uv_identity, null, &m);
		Mesh fresh = mesh::new(tmem);
		p.fill_with_uv(1, color32::WHITE, texture_id::managed(4), &a_helpers::uv_identity, null, &fresh);
		assert(fresh.texture_id.eq(texture_id::managed(4)));
		p.fill_and_stroke(0, color32::RED, &ps, &m);
		PathStroke thin = path_stroke::new(0.5f, color32::RED);
		p.fill_and_stroke(0, color32::RED, &thin, &m);
		p.fill_and_stroke(1, color32::RED, &thin, &m);
		p.fill_and_stroke(1, color32::TRANSPARENT, &ps, &m);
		assert(m.is_valid() && m.vertices.len() > 50);
		// Degenerate paths:
		p.clear();
		p.add_point({ 0, 0 }, { 0, 1 });
		p.fill_and_stroke(1, color32::RED, &ps, &m);
		p.fill(1, color32::RED, &m);
		assert(m.is_valid());

		Tessellator t = tessellator::new(tmem, 2, epaint::TESSELLATION_OPTIONS_DEFAULT, { 1, 1 });
		assert(t.round_to_pixel(1.3f) == 1.5f && t.round_pos_to_pixel({ 1.3f, 0.2f }).eq({ 1.5f, 0 }) && t.round_to_pixel_center(1.1f) == 1.25f);
	};
}

// ==== mesh / image / textures / atlas / stats tests (agent B) ====
import std::thread, std::io, std::collections::list;

fn void mesh_append_and_triangles()
{
	@pool()
	{
		Mesh a = mesh::new(tmem);
		a.add_colored_rect(rect::from_min_size(pos2(0, 0), vec2(10, 10)), color32::RED);
		Mesh b = mesh::new(tmem);
		b.add_colored_rect(rect::from_min_size(pos2(20, 0), vec2(10, 10)), color32::BLUE);
		a.append_ref(&b);
		assert(a.vertices.len() == 8 && a.indices.len() == 12 && a.is_valid());
		assert(b.vertices.len() == 4, "append_ref keeps the other mesh");
		uint[3][] tris = a.triangles();
		assert(tris.len == 4 && tris[2] == { 4, 5, 6 } && tris[3] == { 6, 5, 7 });
		assert(a.bytes_used() == Mesh::size + 8 * Vertex::size + 12 * uint::size);

		Mesh empty = mesh::with_texture(tmem, texture_id::user(3));
		empty.append(&b);
		assert(empty.vertices.len() == 4 && empty.texture_id.eq(epaint::TEXTURE_DEFAULT), "empty mesh takes the other");
		assert(b.is_empty(), "append takes ownership");

		a.translate(vec2(1, 2));
		assert(a.calc_bounds().eq(rect::from_min_max(pos2(1, 2), pos2(31, 12))));
		a.transform({ 2, vec2(10, 0) });
		assert(a.calc_bounds().eq(rect::from_min_max(pos2(12, 4), pos2(72, 24))));
		Mesh r = mesh::new(tmem);
		r.colored_vertex(pos2(2, 1), color32::WHITE);
		r.rotate(rot2::from_angle((float)math::PI / 2), pos2(1, 1));
		assert(math::abs(r.vertices[0].pos.x - 1) < 1e-5f && math::abs(r.vertices[0].pos.y - 2) < 1e-5f);
		assert(vertex::untextured(pos2(1, 2), color32::RED).uv == epaint::WHITE_UV);

		r.indices.push(5);
		assert(!r.is_valid());
	};
}

fn void mesh_split_to_u16()
{
	@pool()
	{
		Mesh m = mesh::new(tmem);
		m.add_colored_rect(rect::from_min_size(pos2(0, 0), vec2(1, 1)), color32::RED);
		List{Mesh16} small = m.split_to_u16(tmem);
		assert(small.len() == 1 && small[0].indices.len() == 6 && small[0].is_valid());

		// 70000 vertices: needs more than one 16-bit mesh.
		Mesh big = mesh::new(tmem);
		for (uint i = 0; i < 17500; i++) big.add_colored_rect(rect::from_min_size(pos2(i, 0), vec2(1, 1)), color32::RED);
		List{Mesh16} parts = big.split_to_u16(tmem);
		assert(parts.len() == 2, "got %d", parts.len());
		sz tris = 0;
		foreach (&p : parts)
		{
			assert(p.is_valid());
			tris += p.indices.len() / 3;
		}
		assert(tris == 35000);
	};
}

fn void clipped_primitive_kinds()
{
	@pool()
	{
		ClippedPrimitive p;
		assert(p.primitive.kind == MESH);
		p.primitive = primitive::clear(rect::from_min_size(pos2(0, 0), vec2(4, 4)));
		assert(p.primitive.kind == CLEAR && p.primitive.clear.width() == 4);
		assert(!epaint::HAS_RAYON);
		assert(texture_id::managed(0).eq(epaint::TEXTURE_DEFAULT) && texture_id::user(0).compare_to(texture_id::managed(9)) > 0);
	};
}

fn void color_image_basics()
{
	@pool()
	{
		ColorImage img = color_image::filled(tmem, { 4, 3 }, color32::RED);
		assert(img.resolution() == { 4, 3 } && img.width() == 4 && img.height() == 3 && img.pixels.len == 12);
		assert(img.source_size == { 4, 3 });
		img[{ 1, 2 }] = color32::BLUE;
		assert(img[{ 1, 2 }] == color32::BLUE && img.get(1, 2) == color32::BLUE);
		*&img[{ 0, 0 }] = color32::GREEN;
		assert(img.pixels[0] == color32::GREEN && img.as_raw().len == 48 && img.as_raw()[1] == 255);
		ColorImage sub = img.region_by_pixels(tmem, { 1, 1 }, { 2, 2 });
		assert(sub.size == { 2, 2 } && sub.get(0, 1) == color32::BLUE);
		ColorImage reg = img.region(tmem, rect::from_min_max(pos2(0.5f, 0.5f), pos2(1, 1.5f)), 2.0f);
		assert(reg.size == { 1, 2 } && reg.get(0, 1) == color32::BLUE);
		assert(img.with_source_size(vec2(8, 6)).source_size == { 8, 6 });
		assert(sub.eq(sub.clone(tmem)) && !sub.eq(reg));

		assert(@catch(color_image::from_rgb(tmem, { 2, 2 }, { 1, 2, 3 })) == epaint::IMAGE_SIZE_MISMATCH);
		ColorImage rgb = color_image::from_rgb(tmem, { 1, 1 }, { 1, 2, 3 })!!;
		assert(rgb.pixels[0] == { 1, 2, 3, 255 });
		ColorImage gray = color_image::from_gray(tmem, { 2, 1 }, { 0, 200 })!!;
		assert(gray.pixels[1] == { 200, 200, 200, 255 });
		ColorImage pre = color_image::from_rgba_premultiplied(tmem, { 1, 1 }, { 10, 20, 30, 40 })!!;
		assert(pre.pixels[0] == { 10, 20, 30, 40 });
		ColorImage un = color_image::from_rgba_unmultiplied(tmem, { 1, 1 }, { 255, 255, 255, 0 })!!;
		assert(un.pixels[0] == { 0, 0, 0, 0 });

		char counter = 0;
		ColorImage it = color_image::from_gray_iter(tmem, { 3, 1 }, fn char?(void* user) {
			char* c = user;
			if (*c >= 3) return io::EOF~;
			return (*c)++ * 10;
		}, &counter)!!;
		assert(it.pixels[2] == { 20, 20, 20, 255 });
		counter = 0;
		assert(@catch(color_image::from_gray_iter(tmem, { 2, 1 }, fn char?(void* user) {
			char* c = user;
			if (*c >= 3) return io::EOF~;
			return (*c)++;
		}, &counter)) == epaint::IMAGE_SIZE_MISMATCH);

		ColorImage ex = color_image::example(tmem);
		assert(ex.size == { 128, 64 } && ex.get(0, 0).a == 0);

		ImageData data = image_data::color(img);
		assert(data.resolution() == { 4, 3 } && data.width() == 4 && data.height() == 3 && data.bytes_per_pixel() == 4);
		ColorImage* back = &data;
		assert(back.pixels.len == 12);
	};
}

fn void font_color_transfer_function()
{
	FontColorTransferFunction def;
	assert(def.eq(font_color_transfer_function::DARK_MODE_DEFAULT));
	assert(font_color_transfer_function::LIGHT_MODE_DEFAULT.eq(font_color_transfer_function::OFF));
	assert(def.alpha_from_coverage(0.5f) == 0.75f && def.to_gamma() == 0.5f);
	assert(font_color_transfer_function::OFF.alpha_from_coverage(2.0f) == 1.0f);
	FontColorTransferFunction g = font_color_transfer_function::gamma(2.0f);
	assert(math::abs(g.alpha_from_coverage(0.5f) - 0.25f) < 1e-6f && g.to_gamma() == 2.0f);
	assert(font_color_transfer_function::OFF.to_atlas_color({ 1, 2, 3, 4 }) == { 1, 2, 3, 4 });
	assert(def.color_from_coverage(1.0f) == color32::WHITE && def.color_from_coverage(0.0f) == color32::TRANSPARENT);
}

fn void textures_delta_push_append()
{
	@pool()
	{
		ColorImage img = color_image::filled(tmem, { 2, 2 });
		TextureId a = texture_id::managed(1);
		TextureId b = texture_id::managed(2);
		TexturesDelta d;
		d.init(tmem);
		d.push(a, image_delta::full(img, texture_options::NEAREST_REPEAT));
		d.push(a, image_delta::partial({ 1, 1 }, img.region_by_pixels(tmem, { 0, 0 }, { 1, 1 }), epaint::TEXTURE_LINEAR));
		assert(d.set.len() == 2 && !d.set[1].delta.is_whole());
		d.push(a, image_delta::full(img, epaint::TEXTURE_LINEAR));
		assert(d.set.len() == 1, "a whole delta replaces the previous ones");
		TexturesDelta newer;
		newer.init(tmem);
		newer.push(b, image_delta::full(img, epaint::TEXTURE_LINEAR));
		newer.free_id(a);
		newer.free_id(a);
		assert(newer.free.len() == 1);
		d.append(&newer);
		assert(newer.is_empty());
		assert(d.set.len() == 1 && d.set[0].id.eq(b) && d.free.len() == 1 && d.free[0].eq(a));
		d.clear();
		assert(d.is_empty());

		assert(texture_options::LINEAR.eq(epaint::TEXTURE_LINEAR) && !texture_options::LINEAR.eq(texture_options::LINEAR_MIRRORED_REPEAT));
		TextureOptions mip = epaint::TEXTURE_LINEAR.with_mipmap_mode(NEAREST);
		assert(mip.has_mipmap_mode && mip.mipmap_mode == NEAREST && !mip.eq(epaint::TEXTURE_LINEAR));
		assert(mip.with_mipmap_mode(LINEAR, false).eq(epaint::TEXTURE_LINEAR));
	};
}

fn void texture_manager_and_handle()
{
	@pool()
	{
		TextureManager mgr;
		mgr.init();
		defer mgr.free_all();
		TextureId id = mgr.alloc("tex", image_data::color(color_image::filled(tmem, { 4, 2 }, color32::RED)), epaint::TEXTURE_LINEAR);
		assert(mgr.num_allocated() == 1 && mgr.allocated()[0].id.eq(id));
		TextureMeta* meta = mgr.meta(id)!!;
		assert(meta.name == "tex" && meta.resolution == { 4, 2 } && meta.bytes_used() == 32 && meta.retain_count == 1);

		TextureHandle h = texture_handle::new(&mgr, id);
		assert(h.resolution() == { 4, 2 } && h.resolution_vec2() == { 4, 2 } && h.aspect_ratio() == 2.0f);
		assert(h.byte_size() == 32 && h.name() == "tex");
		h.set(color_image::filled(tmem, { 8, 8 }), epaint::TEXTURE_NEAREST);
		assert(h.resolution() == { 8, 8 });
		h.set_partial({ 1, 1 }, color_image::filled(tmem, { 2, 2 }), epaint::TEXTURE_NEAREST);

		TexturesDelta d = mgr.take_delta(tmem);
		assert(d.set.len() == 2, "the whole update replaced the alloc upload: %d", d.set.len());
		assert(d.set[0].delta.image.size == { 8, 8 } && d.set[1].delta.has_pos);
		assert(mgr.take_delta(tmem).is_empty());

		TextureHandle h2 = h.clone();
		assert(mgr.meta(id)!!.retain_count == 2 && h2.eq(h));
		h.free();
		assert(mgr.num_allocated() == 1);
		h2.free();
		assert(mgr.num_allocated() == 0 && @catch(mgr.meta(id)) == epaint::TEXTURE_NOT_ALLOCATED);
		assert(h2.resolution() == { 0, 0 } && h2.name() == "<none>");
		TexturesDelta freed = mgr.take_delta(tmem);
		assert(freed.free.len() == 1 && freed.free[0].eq(id));
	};
}

fn void texture_atlas_discs_and_delta()
{
	@pool()
	{
		TextureAtlas atlas = texture_atlas::new({ 1024, 32 }, epaint::TEXT_OPTIONS_DEFAULT);
		defer atlas.free();
		assert(atlas.image.get(0, 0) == color32::WHITE, "WHITE_UV texel");
		PreparedDisc[] discs = atlas.prepared_discs(tmem);
		assert(discs.len == 9, "radii 0.5 .. 8: %d", discs.len);
		assert(discs[0].r == 0.5f && discs[8].r == 8.0f && discs[8].w == 19.0f);
		assert(discs[1].uv.min.x > 0 && discs[1].uv.max.x <= 1);
		ImageDelta full = atlas.take_delta(tmem)!!;
		assert(full.is_whole() && full.image.size == atlas.resolution());
		assert(@catch(atlas.take_delta(tmem)) == epaint::NO_DELTA);
		sz[<2>] pos = atlas.allocate({ 10, 5 });
		ImageDelta part = atlas.take_delta(tmem)!!;
		assert(!part.is_whole() && part.pos == pos && part.image.size == { 10, 5 });
		assert(atlas.fill_ratio() > 0 && atlas.fill_ratio() < 1);
		// Growing the height makes the next delta a full one.
		atlas.allocate({ 1000, 200 });
		assert(atlas.resolution()[1] >= 200 && atlas.take_delta(tmem)!!.is_whole());
		assert(texture_atlas::texture_options().eq(epaint::TEXTURE_LINEAR));
	};
}

fn void alloc_info_and_paint_stats()
{
	@pool()
	{
		int[4] four;
		AllocInfo a = alloc_info::from_slice(four[..]);
		assert(a.num_allocs() == 1 && a.num_elements() == 4 && a.num_bytes() == 16);
		AllocInfo b = a + alloc_info::from_slice((long[])&&(long[2]){ 1, 2 });
		assert(b.num_allocs() == 2 && b.num_bytes() == 32);
		assert(a.format(tmem, "ints").starts_with("     4 ints"));
		assert(a.megabytes(tmem) == "0.00 MB");

		Mesh m = mesh::new(tmem);
		m.add_colored_rect(rect::from_min_size(pos2(0, 0), vec2(1, 1)), color32::RED);
		ClippedShape[2] shapes = {
			{ .clip_rect = rect::EVERYTHING, .shape = { .kind = MESH, .mesh = m } },
			{ .clip_rect = rect::EVERYTHING, .shape = { .kind = NOOP } },
		};
		PaintStats stats = paint_stats::from_shapes(&shapes);
		assert(stats.shapes.num_allocs() == 1 && stats.shape_mesh.num_bytes() == 6 * 4 + 4 * Vertex::size);
		ClippedPrimitive[1] prims = { { rect::EVERYTHING, primitive::mesh(m) } };
		stats = stats.with_clipped_primitives(&prims);
		assert(stats.vertices.num_elements() == 4 && stats.indices.num_elements() == 6);
	};
}

fn void util_hash()
{
	assert(util::hash(42) == util::hash(42) && util::hash(42) != util::hash(43));
	String s1 = "hello";
	String s2 = "hel";
	assert(util::hash(s1) == util::hash("hello") && util::hash(s1) != util::hash(s2));
	util::FnvHasher h;
	assert(util::hash_with(42, &h) == util::hash(42));
}

// Rust: mutex::tests and mutex::tests_rwlock (the #[should_panic] reentrancy tests are not portable).
fn void mutex_lock_two_different_single_thread()
{
	mutex::Mutex{int} one = mutex::new{int}(1);
	mutex::Mutex{int} two = mutex::new{int}(2);
	int* a = one.lock();
	int* b = two.lock();
	assert(*a + *b == 3);
	two.unlock();
	one.unlock();
	one.destroy();
	two.destroy();
}

fn void mutex_lock_multiple_threads()
{
	mutex::Mutex{int} one = mutex::new{int}(0);
	defer one.destroy();
	int* v = one.lock();
	Thread t;
	t.create(fn int(void* arg) {
		mutex::Mutex{int}* m = arg;
		m.@lock(; int* v) { *v += 1; };
		return 0;
	}, &one)!!;
	thread::sleep_ms(50);
	assert(*v == 0, "the other thread waits for our lock");
	one.unlock();
	t.join()!!;
	assert(*one.lock() == 1);
	one.unlock();
	mutex::Mutex{int} copy = one.clone();
	assert(copy.value == 1);
	copy.destroy();
}

fn void rwlock_threads_and_reentrancy()
{
	mutex::RwLock{int} one = rw_lock::new{int}(0);
	defer one.destroy();
	// read-read reentrancy is legal
	int* r1 = one.read();
	int* r2 = one.read();
	assert(*r1 == *r2);
	one.read_unlock();
	one.read_unlock();

	int* w = one.write();
	Thread t1;
	Thread t2;
	t1.create(fn int(void* arg) {
		mutex::RwLock{int}* l = arg;
		l.@write(; int* v) { *v += 1; };
		return 0;
	}, &one)!!;
	t2.create(fn int(void* arg) {
		mutex::RwLock{int}* l = arg;
		l.@read(; int* v) { };
		return 0;
	}, &one)!!;
	thread::sleep_ms(50);
	*w = 10;
	one.write_unlock();
	t1.join()!!;
	t2.join()!!;
	one.@read(; int* v) { assert(*v == 11); };

	// short read on a foreign thread, then a write on ours
	int* r = one.read();
	Thread t3;
	t3.create(fn int(void* arg) {
		mutex::RwLock{int}* l = arg;
		l.read();
		l.read_unlock();
		return 0;
	}, &one)!!;
	t3.join()!!;
	one.read_unlock();
	one.write();
	one.write_unlock();
}


// ==== fonts / font definitions tests (agent C1) ====

fn void font_id_and_family()
{
	assert(font_id::default_().eq(font_id::new(14, font_family::PROPORTIONAL)));
	assert(font_id::proportional(12).eq({ 12, font_family::PROPORTIONAL }));
	assert(!font_id::monospace(12).eq(font_id::proportional(12)));
	assert(font_family::name("arial").eq(font_family::name("arial")));
	assert(!font_family::name("arial").eq(font_family::name("serif")));
	assert(font_family::name("arial").hash() == font_family::name("arial").hash());
	assert(font_family::PROPORTIONAL.cmp(font_family::MONOSPACE) < 0);
	assert(font_family::MONOSPACE.cmp(font_family::name("a")) < 0);
	assert(font_family::name("a").cmp(font_family::name("b")) < 0);
	@pool()
	{
		assert(string::tformat("%s", font_family::MONOSPACE) == "Monospace");
		assert(string::tformat("%s", font_family::name("serif")) == "serif");
	};
	assert(font_id::proportional(10).hash() != font_id::proportional(11).hash());
}

fn void font_tweak_and_options_defaults()
{
	FontTweak t = font_tweak::default_();
	assert(t.scale == 1 && t.tab_size == 4 && t.thin_space_width == 0.5f && t.hinting == NONE);
	assert(t.hinting_target.eq(hinting_target::smooth(smooth_hinting::default_())));
	assert(!t.hinting_target.eq(hinting_target::MONO));
	assert(t.subpixel_binning.unwrap_or(true) && !OptionBool.NO.unwrap_or(true));
	TextOptions o = text_options::default_();
	assert(o.max_texture_side == 2048 && o.font_hinting && o.subpixel_binning);
	assert(epaint::PASSWORD_REPLACEMENT_CHAR == 0x2022);
}

fn void font_data_and_definitions()
{
	FontData a = font_data::from_static(epaint::FONT_HACK);
	FontData b = a.clone();
	assert(a.eq(&b) && a.bytes().len == epaint::FONT_HACK.len);
	b.tweak.scale = 2;
	assert(!a.eq(&b));
	@pool()
	{
		assert(a.variation_axes(tmem).len == 0); // static font
	};
	b.free();
	a.free();

	FontDefinitions empty = font_definitions::empty();
	defer empty.free();
	assert(empty.font_data.len() == 0 && empty.families.len() == 2);
	assert(empty.families.get(font_family::PROPORTIONAL)!!.len() == 0);

	FontDefinitions defs = font_definitions::default_();
	defer defs.free();
	assert(defs.font_data.len() == 5);
	foreach (name : font_definitions::builtin_font_names()) assert(defs.font_data.contains_key(name), "%s", name);
	List{String}* prop = defs.families.get(font_family::PROPORTIONAL)!!;
	assert(prop.len() == 4 && (*prop)[0] == "Ubuntu-Light" && (*prop)[1] == "egui-icons");
	assert((*defs.families.get(font_family::MONOSPACE)!!)[0] == "Hack");
	assert(defs.font_data.get("NotoEmoji-Regular")!!.tweak.scale == 0.81f);
	FontDefinitions copy = defs.clone();
	defer copy.free();
	assert(copy.eq(&defs));
	copy.families.insert_font(font_family::name("custom"), 0, "Hack");
	assert(!copy.eq(&defs) && copy.families.len() == 3);
}

fn void has_emoji_presentation_tests()
{
	// Port of glyph_rasterizer.rs `emoji_presentation` / `text_presentation`.
	foreach (s : (String[]){ "😀", "🦀", "⏮\uFE0F", "☝🏻", "🇸🇪", "👨\u200D👩\u200D👧", "1\uFE0F\u20E3" })
	{
		assert(epaint::has_emoji_presentation(s), "%s", s);
	}
	foreach (s : (String[]){ "", "a", "1", "⏮", "⏮\uFE0E", "😀\uFE0E", "✔", "♥", "©", "→", "√" })
	{
		assert(!epaint::has_emoji_presentation(s), "%s", s);
	}
}

fn void fonts_viewport_passes_do_not_evict_each_others_galleys()
{
	// Port of fonts.rs `viewport_passes_do_not_evict_each_others_galleys`.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	ViewportKey root = viewport_key::new(1);
	ViewportKey child = viewport_key::new(2);
	FontId font_id = font_id::proportional(14);
	fonts.begin_pass(text_options::default_(), root);
	Galley* root_galley = fonts.with_pixels_per_point_for_viewport(1, root).layout_no_wrap("root viewport", font_id, color32::WHITE);
	assert(fonts.used_since_begin_pass(root));
	fonts.begin_pass(text_options::default_(), child);
	assert(fonts.used_since_begin_pass(root));
	assert(!fonts.used_since_begin_pass(child));
	fonts.with_pixels_per_point_for_viewport(1, child).layout_no_wrap("child viewport", font_id, color32::WHITE);
	assert(fonts.used_since_begin_pass(child));
	fonts.begin_pass(text_options::default_(), root);
	assert(!fonts.used_since_begin_pass(root));
	assert(fonts.used_since_begin_pass(child));
	Galley* next = fonts.with_pixels_per_point_for_viewport(1, root).layout_no_wrap("root viewport", font_id, color32::WHITE);
	assert(root_galley == next);
	assert(fonts.num_galleys_in_cache() == 2);
	// Unused for a whole pass: evicted.
	fonts.begin_pass(text_options::default_(), root);
	fonts.begin_pass(text_options::default_(), root);
	assert(fonts.with_pixels_per_point_for_viewport(1, root).num_galleys_in_cache() == 0);
	fonts.retain_galley_caches(fn bool(ViewportKey k, void* u) => k.value != 2);
	assert(fonts.num_galleys_in_cache() == 0);
}

fn void fonts_special_emojis_come_from_the_bundled_icon_font()
{
	// Port of fonts.rs `special_emojis_come_from_the_bundled_icon_font`.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	FontCharacters* characters = view.characters(font_family::PROPORTIONAL);
	assert(characters.len() > 1000);
	foreach (chr : (uint[]){ 0xE625, 0xE624, 0xE618, 0xF8FF, 0xE61F })
	{
		String[] faces = characters.get(chr)!!;
		bool found = false;
		foreach (f : faces) if (f == "egui-icons") found = true;
		assert(found, "U+%04X should be in egui-icons", chr);
	}
	assert(characters.get('a')!![0] == "Ubuntu-Light");
	FontFamily[] families = view.families(mem);
	defer free(families);
	assert(families.len == 2 && families[0].eq(font_family::PROPORTIONAL));
}

fn void fonts_fallback_glyph_width()
{
	// Port of fonts.rs `test_fallback_glyph_width`.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::empty());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	assert(view.glyph_width(font_id::new(12, font_family::PROPORTIONAL), ' ') == 0);
	// A family with no fonts draws the synthetic tofu box.
	GlyphInfo info = fonts.glyph_info(fonts.font(font_id::proportional(14)), 'x');
	assert(!info.uv_rect.is_nothing() && info.font_index == epaint::NO_FACE);
	Fonts fonts2 = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts2.free();
	assert(fonts2.with_pixels_per_point(1).glyph_width(font_id::proportional(14), 'W') > 5);
	assert(fonts2.with_pixels_per_point(2).row_height(font_id::proportional(14)) > 14);
	assert(fonts2.has_glyphs(font_id::proportional(14), "Hello √") && !fonts2.has_glyph(font_id::proportional(14), 0xD55C));
}

// ---- font_provider.rs tests (helpers live in a non-test module: every function of a @test module is a test)

module c1h;
import epaint, emath, ecolor, std::collections::list;

const uint SCHWA = 0x018F;  // in Ubuntu-Light, not in Hack
const uint HANGUL = 0xD55C; // in neither
const String DISCOVERED_FONT = "discovered:Ubuntu-Light";

<* Only Hack, so that e.g. SCHWA is missing. *>
fn FontDefinitions hack_only()
{
	FontDefinitions definitions = font_definitions::empty();
	definitions.font_data.insert("Hack", font_data::from_static(epaint::FONT_HACK));
	definitions.families.insert(font_family::PROPORTIONAL, { "Hack" });
	definitions.families.insert(font_family::MONOSPACE, { "Hack" });
	return definitions;
}

<* A provider that records its requests, and returns Ubuntu-Light for everything if `provide`. *>
struct RecordingProvider (FontProvider)
{
	List{uint} chars;
	List{FontFamilyKind} families;
	bool provide;
}

fn FontInsert? RecordingProvider.font_for(&self, FallbackRequest* request) @dynamic
{
	sz len;
	self.chars.push(epaint::decode_utf8(request.cluster, 0, &len));
	self.families.push(request.family.kind);
	if (!self.provide) return epaint::NO_FONT~;
	return font_insert::new(DISCOVERED_FONT, font_data::from_static(epaint::FONT_UBUNTU_LIGHT), { { request.family, LOWEST } });
}

fn RasterizedGlyph? color_rasterizer(GlyphRasterizerRequest* request, void* user)
{
	Color32[] px = alloc::new_array(tmem, Color32, 1);
	px[0] = color32::RED;
	return { { color_image::new({ 1, 1 }, px), { 0, 0 }, true }, 10 };
}

fn Fonts fonts_with(RecordingProvider* provider, bool rasterizer)
{
	provider.chars.init(mem);
	provider.families.init(mem);
	Fonts fonts = fonts::new(text_options::default_(), hack_only()).with_font_providers({ provider });
	if (rasterizer) fonts.set_glyph_rasterizers({ glyph_rasterizer::new("test color_rasterizer", &color_rasterizer) });
	return fonts;
}

fn GlyphInfo first_glyph(Fonts* fonts, uint c)
{
	fonts.pixels_per_point = 1;
	return fonts.glyph_info(fonts.font(font_id::proportional(14)), c);
}

module epaint_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::collections::list, c1h;

fn void font_provider_hit_installs_the_font_once()
{
	c1h::RecordingProvider p = { .provide = true };
	Fonts fonts = c1h::fonts_with(&p, false);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	FontId id = font_id::proportional(14);
	assert(fonts.has_glyph(id, c1h::SCHWA));
	assert(fonts.has_glyph(id, c1h::SCHWA));
	assert(fonts.has_glyph(id, 'a'));
	assert(p.chars.len() == 1 && p.chars[0] == c1h::SCHWA && p.families[0] == PROPORTIONAL);
	assert(fonts.discovered_fonts().len == 1 && fonts.discovered_fonts()[0].name == c1h::DISCOVERED_FONT);
	GlyphInfo glyph = c1h::first_glyph(&fonts, c1h::SCHWA);
	assert(!glyph.uv_rect.is_nothing() && !glyph.is_color);
	assert(p.chars.len() == 1);
	String[] faces = fonts.with_pixels_per_point(1).characters(font_family::PROPORTIONAL).get(c1h::SCHWA)!!;
	assert(faces.len == 1 && faces[0] == c1h::DISCOVERED_FONT);
}

fn void font_provider_miss_is_remembered_per_family()
{
	c1h::RecordingProvider p = { .provide = false };
	Fonts fonts = c1h::fonts_with(&p, false);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	assert(!fonts.has_glyph(font_id::proportional(14), c1h::HANGUL));
	assert(!fonts.has_glyph(font_id::proportional(14), c1h::HANGUL));
	assert(!fonts.has_glyph(font_id::monospace(14), c1h::HANGUL));
	assert(p.chars.len() == 2 && p.families[0] == PROPORTIONAL && p.families[1] == MONOSPACE);
	assert(fonts.discovered_fonts().len == 0);
}

fn void font_provider_is_not_asked_for_control_chars_and_combining_marks()
{
	c1h::RecordingProvider p = { .provide = true };
	Fonts fonts = c1h::fonts_with(&p, false);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	fonts.has_glyph(font_id::proportional(14), '\n');
	fonts.has_glyph(font_id::proportional(14), 0x1AB0); // COMBINING DOUBLED CIRCUMFLEX ACCENT
	assert(p.chars.len() == 0);
}

fn void font_provider_discovered_fonts_and_misses_survive_an_options_change()
{
	c1h::RecordingProvider p = { .provide = true };
	Fonts fonts = c1h::fonts_with(&p, false);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	FontId id = font_id::proportional(14);
	assert(fonts.has_glyph(id, c1h::SCHWA));
	assert(!fonts.has_glyph(id, c1h::HANGUL));
	assert(p.chars.len() == 2 && fonts.discovered_fonts().len == 1);
	TextOptions options = text_options::default_();
	options.font_hinting = !options.font_hinting;
	fonts.begin_pass(options, viewport_key::default_());
	assert(fonts.has_glyph(id, c1h::SCHWA));
	assert(!fonts.has_glyph(id, c1h::HANGUL));
	assert(p.chars.len() == 2, "The provider should not be asked again");
	assert(fonts.discovered_fonts().len == 1);
}

fn void font_provider_discovered_font_beats_the_rasterizer()
{
	c1h::RecordingProvider p = { .provide = true };
	Fonts fonts = c1h::fonts_with(&p, true);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	GlyphInfo glyph = c1h::first_glyph(&fonts, c1h::SCHWA);
	assert(!glyph.is_color, "Should come from the discovered font");
	assert(p.chars.len() == 1);
}

fn void font_provider_rasterizer_is_used_when_the_provider_misses()
{
	c1h::RecordingProvider p = { .provide = false };
	Fonts fonts = c1h::fonts_with(&p, true);
	defer { fonts.free(); p.chars.free(); p.families.free(); }
	GlyphInfo glyph = c1h::first_glyph(&fonts, c1h::HANGUL);
	assert(glyph.is_color, "Should come from the rasterizer");
	assert(glyph.advance_width == 10);
	assert(p.chars.len() == 1);
}

fn void glyph_rasterizer_priority_and_keys()
{
	Fonts fonts = fonts::new(text_options::default_(), c1h::hack_only());
	defer fonts.free();
	assert(fonts.add_glyph_rasterizer(glyph_rasterizer::new("a", &c1h::color_rasterizer).with_priority(HIGHEST)));
	assert(!fonts.add_glyph_rasterizer(glyph_rasterizer::new("a", &c1h::color_rasterizer)), "same key: no-op");
	GlyphInfo glyph = c1h::first_glyph(&fonts, 'x'); // Hack has 'x', but HIGHEST asks first
	assert(glyph.is_color);
	fonts.set_glyph_rasterizers({});
	assert(!c1h::first_glyph(&fonts, 'x').is_color);
	// Tofu: Hack's .notdef glyph for a char nothing can draw.
	GlyphInfo tofu = c1h::first_glyph(&fonts, c1h::HANGUL);
	assert(tofu.glyph_id == 0 && tofu.font_index != epaint::NO_FACE && tofu.advance_width > 0);
	assert(fonts.missing_glyph_policy() == TOFU);
	fonts.set_missing_glyph_policy(PANIC);
	assert(fonts.missing_glyph_policy() == PANIC);
	assert(c1h::first_glyph(&fonts, '\t').advance_width > 0); // control chars never panic
}

fn void fonts_atlas_and_options()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	assert(fonts.options().eq(text_options::default_()));
	assert(fonts.font_image_resolution()[0] == 2048);
	fonts.with_pixels_per_point(1).layout("Hello world", font_id::proportional(14), color32::WHITE, 100);
	assert(fonts.font_atlas_fill_ratio() > 0);
	@pool()
	{
		assert(@ok(fonts.font_image_delta(tmem)));
		ColorImage img = fonts.image(tmem);
		assert(img.size[0] == 2048);
	};
	TextOptions small = text_options::default_();
	small.max_texture_side = 1024;
	fonts.begin_pass(small);
	assert(fonts.font_image_resolution()[0] == 1024 && fonts.num_galleys_in_cache() == 0);
	assert(fonts.definitions().font_data.len() == 5 && fonts.texture_atlas().options.max_texture_side == 1024);
}


// ==== text layout / galley / cursor tests (agent C2) ====

fn void char_index_arithmetic()
{
	// Port of index.rs `arithmetic`.
	assert((CharIndex)2 + (CharIndex)3 == 5);
	CharIndex two = 2;
	assert(two + 3 == 5);
	CharIndex idx = 2;
	idx += (CharIndex)3;
	assert(idx == 5);
	assert((CharIndex)5 - (CharIndex)2 == 3);
	CharIndex five = 5;
	assert(five - 2 == 3);
	assert(five.saturating_sub(9) == 0 && five.saturating_add(1) == 6);
	assert(byte_range::full("héllo").len() == 6 && char_range::full("héllo").len() == 5);
	assert(((ByteRange){ 1, 3 }).slice("héllo") == "é");
}

fn void ccursor_basics()
{
	assert(ccursor::end_of_str("ö").index == 1);
	CCursor c = ccursor::new(3);
	assert((c + (sz)2).index == 5 && (c - (sz)9).index == 0 && (c + (CharIndex)1).index == 4);
	CCursor d = { 3, true };
	assert(c == d);
	assert(((LayoutCursor){ 1, 2 }) == ((LayoutCursor){ 1, 2 }));
}

fn void layout_job_building()
{
	@pool()
	{
		LayoutJob job;
		job.init(tmem);
		assert(job.is_empty());
		TextFormat a = text_format::simple(font_id::proportional(14), color32::WHITE);
		TextFormat b = text_format::simple(font_id::monospace(14), color32::WHITE);
		job.append("Hello ", 0, a);
		job.append("you ", 0, a); // merged
		job.append("World", 0, b);
		job.append("!", 4, b);   // leading space: new section
		assert(job.text == "Hello you World!");
		assert(job.sections.len() == 3);
		assert(job.sections[0].byte_range == (ByteRange){ 0, 10 });
		job.debug_sanity_check();
		assert(job.format_at_byte(0).font_id.eq(a.font_id));
		assert(job.format_at_byte(12).font_id.eq(b.font_id));
		assert(job.format_at_byte(100).font_id.eq(b.font_id));
		LayoutJob copy = job.clone(tmem);
		assert(copy.eq(&job) && copy.hash() == job.hash());
		copy.sections[0].format.italics = true;
		assert(!copy.eq(&job) && copy.hash() != job.hash());
		job.clear();
		assert(job.is_empty() && job.text.len == 0);
		assert(text_wrapping::truncate_at_width(5).max_rows == 1);
		assert(text_wrapping::from_wrap_mode_and_width(EXTEND, 5).max_width == float::inf);
		assert(text_wrapping::from_wrap_mode_and_width(WRAP, 5).max_width == 5);
		VariationCoords vc;
		vc.push("wght", 500);
		vc.push(tag::new("wdth"), 75);
		assert(vc.as_ref().len == 2 && vc.items[0].tag == tag::from_u32(0x77676874));
		vc.remove(0);
		assert(vc.as_ref()[0].coord == 75);
	};
}



fn void text_layout_rust_tests()
{
	Fonts fonts;
	if (!c2_fonts(&fonts)) return;
	defer fonts.free();
	@pool()
	{
		TextFormat def = text_format::DEFAULT;
		// test_zero_max_width
		LayoutJob job = layout_job::single_section(tmem, "W", def);
		job.wrap.max_width = 0;
		assert(fonts.layout_job(tmem, job).rows.len() == 1);

		// test_truncate_with_newline
		TextFormat mono = def;
		mono.font_id = font_id::monospace(12);
		foreach (text : (String[]){ "Hello\nworld", "\nfoo" })
		{
			foreach (break_anywhere : (bool[]){ false, true })
			{
				foreach (max_width : (float[]){ 0, 5, 10, 20, float::inf })
				{
					job = layout_job::single_section(tmem, text, mono);
					job.wrap.max_width = max_width;
					job.wrap.max_rows = 1;
					job.wrap.break_anywhere = break_anywhere;
					Galley* g = fonts.layout_job(tmem, job);
					assert(g.elided);
					assert(g.rows.len() == 1);
					assert(g.rows[0].text(tmem).ends_with("…"), "got %s (%s, %s, %s)", g.rows[0].text(tmem), text, max_width, break_anywhere);
				}
			}
		}
		job = layout_job::single_section(tmem, "Hello\nworld", mono);
		job.wrap.max_width = 50;
		job.wrap.max_rows = 1;
		Galley* g = fonts.layout_job(tmem, job);
		assert(g.elided && g.rows.len() == 1 && g.rows[0].text(tmem) == "Hello…", "%s", g.rows[0].text(tmem));

		// test_truncate_width
		job = layout_job::single_section(tmem, "# DNA\nMore text", def);
		job.wrap.max_rows = 1;
		job.round_output_to_gui = false;
		g = fonts.layout_job(tmem, job);
		assert(g.elided && c2_row_texts(g) == "# DNA…", "%s", c2_row_texts(g));
		assert(g.rows[0].pos.x == 0 && g.rows[0].pos.y == 0);
		assert(g.rows[0].rect().max.x == g.rows[0].glyphs[g.rows[0].glyphs.len() - 1].max_x());

		// test_empty_row
		float font_height = fonts.row_height(def.font_id);
		g = fonts.layout_job(tmem, layout_job::simple(tmem, "", def.font_id, color32::WHITE, float::inf));
		assert(g.rows.len() == 1 && g.rows[0].glyphs.len() == 0);
		assert(g.size().x == 0 && g.size().y == math::round(font_height), "%s %s", g.size(), font_height);
		assert(g.intrinsic_size().x == 0 && g.intrinsic_size().y == math::round(font_height));

		// test_end_with_newline (Rust expects a width of 17 for "Hi!" in its default font)
		g = fonts.layout_job(tmem, layout_job::simple(tmem, "Hi!\n", def.font_id, color32::WHITE, float::inf));
		assert(g.rows.len() == 2 && g.rows[1].glyphs.len() == 0);
		assert(math::round(g.size().y) == math::round(font_height) * 2);
		assert(math::round(g.intrinsic_size().y) == math::round(font_height) * 2);
		assert(math::abs(g.size().x - g.intrinsic_size().x) <= 1);

		// test_shaping_basic_latin / empty_string / multiple_newlines
		g = fonts.layout(tmem, "Hello", font_id::proportional(14), color32::WHITE, float::inf);
		assert(g.rows.len() == 1 && g.rows[0].glyphs.len() == 5 && g.size().x > 0);
		g = fonts.layout(tmem, "A\n\nB", font_id::proportional(14), color32::WHITE, float::inf);
		assert(g.rows.len() == 3 && g.rows[0].glyphs.len() == 1 && g.rows[1].glyphs.len() == 0 && g.rows[2].glyphs.len() == 1);

		// test_grapheme_cluster_glyph_count (one glyph per char without a shaper too)
		foreach (text : (String[]){ "\U0001F1EF\U0001F1F5", "A\U0001F1EB\U0001F1F7B", "e\u0301", "o\u0302\u0323", "Hello" })
		{
			g = fonts.layout(tmem, text, def.font_id, color32::WHITE, float::inf);
			sz total = 0;
			foreach (&row : g.rows) total += row.glyphs.len();
			assert(total == epaint::char_count(text));
			assert(c2_row_texts(g) == text);
			assert(g.end().index == epaint::char_count(text));
			// test_grapheme_cluster_cursor_roundtrip
			for (sz i = 0; i <= (sz)g.end().index; i++)
			{
				Rect r = g.pos_from_cursor(ccursor::new(i));
				assert(r.is_finite());
				CCursor c2 = g.cursor_from_pos(r.center());
				assert(math::abs(r.min.x - g.pos_from_cursor(c2).min.x) < 1.0f);
			}
		}

		// test_valign_with_custom_line_height
		float extra_height = 20;
		float line_height = math::round(font_height + extra_height);
		float free_space = line_height - font_height;
		float[2] base = c2_glyph_y(&fonts, { 0, 0 }, { MAX, MAX }, 1);
		assert(base[0] == math::round(font_height));
		float baseline_y = base[1];
		foreach (valign : (Align[]){ MAX, MIN, CENTER })
		{
			float[2] r = c2_glyph_y(&fonts, { line_height, 0 }, { valign, MAX }, 1);
			assert(r[0] == line_height);
			assert(math::abs(r[1] - baseline_y - 0.5f * free_space) <= 1.0f, "%s %s %s", r[1], baseline_y, free_space);
		}
		float top = c2_glyph_y(&fonts, { line_height, 0 }, { CENTER, MIN }, 2)[1];
		float center = c2_glyph_y(&fonts, { line_height, 0 }, { CENTER, CENTER }, 2)[1];
		float bottom = c2_glyph_y(&fonts, { line_height, 0 }, { CENTER, MAX }, 2)[1];
		assert(math::abs(top - baseline_y) <= 1.0f, "top %s base %s", top, baseline_y);
		assert(math::abs(center - top - 0.5f * free_space) <= 1.0f);
		assert(math::abs(bottom - top - free_space) <= 1.0f);
	};
}


fn void text_layout_truncate_with_pixels_per_point()
{
	foreach (ppp : (float[]){ 0.33f, 0.5f, 0.67f, 1.0f, 1.25f, 1.33f, 1.5f, 1.75f, 2.0f, 3.0f, 4.0f, 5.0f })
	{
		Fonts fonts;
		if (!c2_fonts(&fonts, ppp)) return;
		defer fonts.free();
		@pool()
		{
			foreach (ch : "WAnti")
			{
				float target_width = 50;
				char[20] buf;
				buf[..] = ch;
				LayoutJob job = layout_job::single_section(tmem, (String)buf[..], text_format::DEFAULT);
				job.wrap.max_width = target_width;
				job.wrap.max_rows = 1;
				Galley* elided = fonts.layout_job(tmem, job);
				assert(elided.elided);
				DString t;
				t.init(tmem);
				for (sz i = 0; i < (sz)elided.rows[0].char_count_excluding_newline(); i++) t.append(ch); // one more than kept
				t.append("…");
				Galley* test = fonts.layout_job(tmem, layout_job::single_section(tmem, t.str_view(), text_format::DEFAULT));
				assert(elided.size().x >= 0);
				assert(elided.size().x <= target_width, "ppp %s ch %c: %s", ppp, ch, elided.size().x);
				assert(test.size().x > target_width, "ppp %s ch %c: %s", ppp, ch, test.size().x);
			}
		};
	}
}


fn void text_layout_indents_and_decorations()
{
	Fonts fonts;
	if (!c2_fonts(&fonts)) return;
	defer fonts.free();
	@pool()
	{
		// wrap_indent_moves_only_the_wrapped_rows
		Galley* g = c2_wrap_indents(&fonts, { "- one two three four five six seven" }, { 12 }, 100);
		assert(g.rows.len() >= 3, "%s rows", g.rows.len());
		assert(g.rows[0].pos.x == 0);
		foreach (&row : g.rows.array_view()[1..])
		{
			assert(row.pos.x == 12);
			assert(row.rect().max.x <= 100);
		}
		// wrap_indent_comes_from_the_section_that_starts_the_paragraph
		g = c2_wrap_indents(&fonts, { "- one two three four five six seven\n", "- one two three four five six seven" }, { 12, 24 }, 100);
		sz second = 0;
		foreach (i, &row : g.rows) if (row.ends_with_newline) { second = i + 1; break; }
		assert(g.rows[second].pos.x == 0 && g.rows[second + 1].pos.x == 24);
		// wrap_indent_does_nothing_to_a_row_that_fits
		g = c2_wrap_indents(&fonts, { "- one" }, { 12 }, 100);
		assert(g.rows.len() == 1 && g.rows[0].pos.x == 0);

		// indented_text_with_an_unbreakable_word_stays_inside_the_row
		DString s;
		s.init(tmem);
		s.append("Foo: ");
		for (int i = 0; i < 60; i++) s.append('o');
		LayoutJob job = layout_job::single_section(tmem, s.str_view(), text_format::simple(font_id::monospace(14), color32::WHITE));
		job.sections[0].leading_space = 40;
		job.wrap.max_width = 100;
		g = fonts.layout_job(tmem, job);
		assert(g.rows.len() > 1);
		foreach (&row : g.rows) assert(row.pos.x + (row.glyphs.len() ? row.glyphs[0].pos.x : 0) >= 0);
		assert(g.rect.min.x >= 0);

		// decorations_stay_in_a_row_with_a_tall_line_height
		TextFormat plain = text_format::simple(font_id::monospace(14), color32::WHITE);
		plain.line_height = 40;
		Stroke stroke = { 1, color32::RED };
		TextFormat f = plain;
		f.background = color32::GRAY;
		f.underline = stroke;
		g = fonts.layout_job(tmem, layout_job::single_section(tmem, "code", f));
		assert(g.rect.min.y <= g.mesh_bounds.min.y && g.mesh_bounds.max.y <= g.rect.max.y, "%s %s", g.rect, g.mesh_bounds);
		f = plain;
		f.strikethrough = stroke;
		g = fonts.layout_job(tmem, layout_job::single_section(tmem, "code", f));
		PlacedRow* row = &g.rows[0];
		Rect st = rect::NOTHING;
		foreach (v : row.visuals.mesh.vertices.array_view()[row.visuals.glyph_vertex_range[1]..]) st = st.union_(rect::from_min_max(v.pos, v.pos));
		Rect fr = row.glyphs[0].font_rect();
		assert(fr.min.y - 0.5f <= st.center().y && st.center().y <= fr.max.y + 0.5f);

		// background_stroke_is_painted_with_or_without_a_fill
		TextFormat p2 = text_format::simple(font_id::monospace(14), color32::WHITE);
		assert(c2_background_vertex_count(&fonts, p2) == 0);
		TextFormat outline_only = p2;
		outline_only.background_stroke = stroke;
		assert(c2_background_vertex_count(&fonts, outline_only) > 0);
		TextFormat filled = p2;
		filled.background = color32::GRAY;
		filled.background_corner_radius = { 2, 2, 2, 2 };
		TextFormat filled_and_outlined = filled;
		filled_and_outlined.background_stroke = stroke;
		assert(c2_background_vertex_count(&fonts, filled) < c2_background_vertex_count(&fonts, filled_and_outlined));
	};
}


fn void galley_cursor_navigation()
{
	Fonts fonts;
	if (!c2_fonts(&fonts)) return;
	defer fonts.free();
	@pool()
	{
		FontId body = font_id::proportional(14);
		// Two paragraphs, the first wrapping into several rows.
		Galley* g = fonts.layout(tmem, "one two three four five six\nseven", body, color32::WHITE, 60);
		assert(g.rows.len() >= 4);
		sz last = g.rows.len() - 1;
		assert(!g.rows[last].ends_with_newline && g.rows[last - 1].ends_with_newline);
		CCursor end = g.end();
		assert(end.index == 33);
		assert(g.layout_from_cursor(end) == (LayoutCursor){ last, 5 });
		assert(g.cursor_end_of_paragraph(&&g.begin()).index == 27);
		assert(g.cursor_begin_of_paragraph(&end).index == 28);
		assert(g.cursor_begin_of_paragraph(&&ccursor::new(20)).index == 0);
		// Row navigation: start of row 1, then up and down again.
		CCursor row1 = g.cursor_from_layout({ 1, 0 });
		assert(g.layout_from_cursor(row1).row == 1);
		float h = float::nan;
		CCursor up = g.cursor_up_one_row(&row1, &h);
		assert(g.layout_from_cursor(up).row == 0 && up.index == 0 && h == h);
		CCursor down = g.cursor_down_one_row(&up, &h);
		assert(down.index == row1.index);
		assert(g.cursor_down_one_row(&&g.cursor_from_layout({ last, 1 })) == end);
		assert(g.cursor_up_one_row(&&g.begin()).index == 0);
		CCursor eor = g.cursor_end_of_row(&row1);
		assert(g.layout_from_cursor(eor).row == 1 && !eor.prefer_next_row);
		assert(g.cursor_begin_of_row(&eor) == row1);
		assert(g.cursor_left_one_character(&row1).index == row1.index - 1);
		assert(g.cursor_right_one_character(&end) == end);
		assert(g.clamp_cursor(&&ccursor::new(1000)) == end);
		// Positions: above the galley gives the start, below the end.
		assert(g.cursor_from_pos({ 0, -100 }).index == 0);
		assert(g.cursor_from_pos({ 0, 1000 }) == end);
		Rect r = g.pos_from_cursor(row1);
		assert(r.width() == 0 && r.min.y == g.rows[1].min_y());
		assert(g.rows[0].rect_without_leading_space().min.x >= g.rows[0].rect().min.x);

		// Galley::concat
		Galley* a = fonts.layout(tmem, "abc", body, color32::WHITE, float::inf);
		Galley* b = fonts.layout(tmem, "de", body, color32::WHITE, float::inf);
		LayoutJob job = layout_job::simple(tmem, "abc\nde", body, color32::WHITE, float::inf);
		Galley* c = galley::concat(tmem, job, { a, b }, 1.0f);
		assert(c.rows.len() == 2 && c.rows[0].ends_with_newline && !c.rows[1].ends_with_newline);
		assert(c.rows[1].pos.y == a.rect.height());
		assert(c.end().index == 6);
		assert(c.num_vertices == a.num_vertices + b.num_vertices);
		assert(c.intrinsic_size().y == a.intrinsic_size().y + b.intrinsic_size().y);
	};
}

// C2 test helpers (a non-@test section: @test functions may not take parameters).
module epaint_test;
import epaint, emath, ecolor, std::math @norecurse, std::core::string;

fn bool c2_fonts(Fonts* fonts, float pixels_per_point = 1.0f)
{
	*fonts = fonts::new(epaint::TEXT_OPTIONS_DEFAULT, font_definitions::default_());
	fonts.pixels_per_point = pixels_per_point;
	return true;
}

fn String c2_row_texts(Galley* g)
{
	DString s;
	s.init(tmem);
	foreach (i, &row : g.rows)
	{
		if (i) s.append("|");
		s.append(row.text(tmem));
	}
	return s.str_view();
}

<* Row height and y of the last glyph for one or two "Hello" sections with the given line heights / valigns. *>
fn float[2] c2_glyph_y(Fonts* fonts, float[2] line_heights, Align[2] valigns, int count)
{
	LayoutJob job;
	job.init(tmem);
	for (int i = 0; i < count; i++)
	{
		TextFormat f = text_format::DEFAULT;
		f.line_height = line_heights[i];
		f.valign = valigns[i];
		job.append("Hello", 0, f);
	}
	Galley* g = fonts.layout_job(tmem, job);
	assert(g.rows.len() == 1);
	return { g.size().y, g.rows[0].glyphs[g.rows[0].glyphs.len() - 1].pos.y };
}

fn Galley* c2_wrap_indents(Fonts* fonts, String[] texts, float[] indents, float wrap_width)
{
	LayoutJob job;
	job.init(tmem);
	foreach (i, text : texts)
	{
		sz start = job.text.len;
		job.text = job.text.len ? job.text.concat(tmem, text) : text;
		LayoutSection s = layout_section::new({ (ByteIndex)start, (ByteIndex)job.text.len }, text_format::simple(font_id::proportional(14), color32::WHITE));
		s.wrap_indent = indents[i];
		job.sections.push(s);
	}
	job.wrap.max_width = wrap_width;
	return fonts.layout_job(tmem, job);
}

fn sz c2_background_vertex_count(Fonts* fonts, TextFormat format)
	=> fonts.layout_job(tmem, layout_job::single_section(tmem, "code", format)).rows[0].visuals.glyph_vertex_range[0];
