module emath_test @test;
import emath, std::math @norecurse, std::core::string;

fn void vec2_ops()
{
	Vec2 a = vec2(1, 2);
	Vec2 b = vec2::splat(3);
	assert((a + b).eq(vec2(4, 5)));
	assert(vec2(3, 4).length() == 5.0f);
	assert(a.at_most(b).eq(vec2(1, 2)));
	assert(a.at_least(vec2(0, 5)).eq(vec2(1, 5)));
	assert(vec2::ZERO.normalized().eq(vec2::ZERO));
	assert(vec2(10, 0).normalized().eq(vec2::X));
	assert(vec2(1, 0).rot90().eq(vec2(0, -1)));
}

fn void rect_basics()
{
	Rect r = rect::from_min_size(pos2(10, 20), vec2(100, 50));
	assert(r.width() == 100 && r.height() == 50);
	assert(r.center().eq(pos2(60, 45)));
	assert(r.contains(pos2(10, 20)) && r.contains(pos2(110, 70)));
	assert(!r.contains(pos2(9, 20)));
	assert(r.expand(5).size().eq(vec2(110, 60)));
	Rect u = rect::NOTHING;
	u.extend_with(pos2(1, 1));
	u.extend_with(pos2(-1, 3));
	assert(u.eq(rect::from_min_max(pos2(-1, 1), pos2(1, 3))));
	assert(!rect::NOTHING.is_positive());
	assert(rect::EVERYTHING.contains(pos2(1e30, -1e30)));
	Rect i = r.intersect(rect::from_min_max(pos2(0, 0), pos2(50, 50)));
	assert(i.eq(rect::from_min_max(pos2(10, 20), pos2(50, 50))));
	assert(r.distance_to_pos(pos2(0, 20)) == 10.0f);
	assert(r.signed_distance_to_pos(r.center()) < 0);
}

fn void align_within()
{
	Rect frame = rect::from_min_size(pos2(0, 0), vec2(100, 100));
	Rect c = emath::CENTER_CENTER.align_size_within_rect(vec2(10, 20), frame);
	assert(c.eq(rect::from_min_size(pos2(45, 40), vec2(10, 20))));
	Rect rb = emath::RIGHT_BOTTOM.align_size_within_rect(vec2(10, 10), frame);
	assert(rb.max.eq(pos2(100, 100)));
	assert(emath::RIGHT_TOP.anchor_size(pos2(50, 0), vec2(10, 10)).min.eq(pos2(40, 0)));
}

fn void remap_and_lerp()
{
	assert(emath::remap(5, rangef::new(0, 10), rangef::new(0, 100)) == 50);
	assert(emath::remap_clamp(20, rangef::new(0, 10), rangef::new(0, 100)) == 100);
	assert(emath::remap_clamp(5, rangef::new(10, 0), rangef::new(0, 100)) == 50);
	assert(emath::lerp(2.0f, 4.0f, 0.5f) == 3.0f);
	assert(emath::inverse_lerp(0, 10, 5)!! == 0.5f);
	assert(@catch(emath::inverse_lerp(1, 1, 5)) == emath::NOTHING_TO_LERP);
}

fn void rect_transform()
{
	RectTransform t = rect_transform::from_to(rect::from_min_size(pos2(0, 0), vec2(1, 1)), rect::from_min_size(pos2(100, 100), vec2(200, 100)));
	assert(t.transform_pos(pos2(0.5, 0.5)).eq(pos2(200, 150)));
	assert(t.inverse().transform_pos(pos2(300, 200)).eq(pos2(1, 1)));
}

macro bool near(a, b, eps = 1e-5) => math::abs(a - b) < eps;

fn void vec2_pos2_extras()
{
	assert(vec2::ONE.eq(vec2(1, 1)));
	assert(vec2::new(3, 4).to_pos2().eq(pos2::new(3, 4)));
	assert(pos2(3, 4).to_vec2().length() == 5.0f);
	assert(vec2(0, 1).is_normalized() && !vec2(0, 2).is_normalized());
	assert(vec2::NAN.any_nan() && !pos2::NAN.is_finite());
	assert(pos2(0, 0).lerp(pos2(10, 20), 0.5f).eq(pos2(5, 10)));
	assert(math::min(vec2(1, 5), vec2(3, 2)).eq(vec2(1, 2)));
	assert(near(vec2(1, 1).angle_rad(), (float)math::QUARTER_PI));
	assert(emath::round_to_decimals(3.14159, 2) == 3.14);
}

fn void lib_fns()
{
	assert(emath::fast_midpoint(1.0f, 5.0f) == 3.0f);
	assert(emath::ease_in_ease_out(0) == 0 && emath::ease_in_ease_out(1) == 1 && emath::ease_in_ease_out(0.5f) == 0.5f);
	// halfway through, with dt = 0: no move; at the end: 1
	EasingFn lin = fn float(float t, void* user) => t;
	assert(emath::interpolation_factor(0.0, 1.0, 2.0, 0.1f, lin) == 1.0f);
	assert(near(emath::interpolation_factor(0.0, 1.0, 0.5, 0.25f, lin), 0.25f / 0.75f));
}

fn void test_gui_rounding()
{
	assert(0.0f.round_ui() == 0.0f);
	assert((emath::GUI_ROUNDING * 1.11f).round_ui() == emath::GUI_ROUNDING);
	assert((-emath::GUI_ROUNDING * 1.11f).round_ui() == -emath::GUI_ROUNDING);
	assert((-float::inf).round_ui() == -float::inf);
	assert(float::inf.round_ui() == float::inf);
	assert(0.17f.round_to_pixel_center(2.0f) == 0.25f);

	// extras
	assert(0.17.round_to_pixel_center(2.0f) == 0.25);
	assert(vec2(1.01f, 2.9f).round_to_pixels(1.0f).eq(vec2(1, 3)));
	assert(rect::from_min_max(pos2(0.1f, 0.2f), pos2(9.9f, 9.8f)).round_ui().eq(rect::from_min_max(pos2(0.09375f, 0.1875f), pos2(9.90625f, 9.8125f))));
}

fn void rect_extras()
{
	Rect r = rect::from_min_max(pos2(10, 10), pos2(20, 20));
	assert(rect::everything_right_of(5).left() == 5 && rect::everything_right_of(5).right() == float::inf);
	assert(rect::everything_left_of(5).right() == 5 && rect::everything_below(5).top() == 5 && rect::everything_above(5).bottom() == 5);
	Rect f = rect::from_min_max(pos2(0.4f, 0.6f), pos2(2.5f, 3.7f));
	assert(f.floor().eq(rect::from_min_max(pos2(0, 0), pos2(2, 3))));
	assert(f.ceil().eq(rect::from_min_max(pos2(1, 1), pos2(3, 4))));
	assert(f.round().eq(rect::from_min_max(pos2(0, 1), pos2(3, 4))));
	assert(r.union_(f).eq(rect::from_min_max(pos2(0.4f, 0.6f), pos2(20, 20))));
	assert((r | f).eq(r.union_(f)));
	assert((r * 2.0f).eq(rect::from_min_max(pos2(20, 20), pos2(40, 40))));
	assert((2.0f * r / 2.0f).eq(r));
	assert(rect::from_min_size(pos2(0, 0), vec2(4, 2)).square_proportions().eq(vec2(2, 1)));
	assert(r.lerp_towards(rect::ZERO, 0.5f).eq(rect::from_min_max(pos2(5, 5), pos2(10, 10))));
	assert(r.range_along(1).min == 10 && r.size_along(0) == 10);
	Rect m = r;
	*m.left_mut() = 0;
	*m.bottom_mut() = 30;
	assert(m.eq(rect::from_min_max(pos2(0, 10), pos2(20, 30))));
	Rect[2] tb = r.split_top_bottom_at_fraction(0.5f);
	assert(tb[0].bottom() == 15 && tb[1].top() == 15);
	// rotate_bb: a quarter turn of [0,0]-[2,1] is [-1,0]-[0,2]
	Rect bb = rect::from_min_max(pos2(0, 0), pos2(2, 1)).rotate_bb(rot2::from_angle((float)math::HALF_PI));
	assert(near(bb.min.x, -1) && near(bb.min.y, 0) && near(bb.max.x, 0) && near(bb.max.y, 2));
}

fn void rangef_extras()
{
	Rangef r = rangef::new(5, 1);
	assert(r.as_positive().min == 1 && r.as_positive().max == 5);
	assert(r.flipped().min == 1);
	Rangef u = rangef::new(0, 1).union_(rangef::new(3, 4));
	assert(u.min == 0 && u.max == 4);
	Rangef d = rangef::new(1, 2) * 2.0f;
	assert(d.min == 2 && d.max == 4 && (d / 2.0f).max == 2);
	assert(math::is_nan(rangef::NAN.min));
}

fn void align2_extras()
{
	Align2 a = align2::new(emath::LEFT, emath::BOTTOM);
	assert(a.x == MIN && a[1] == MAX);
	assert(a.with_x(CENTER).x == CENTER && a.with_y(CENTER).y == CENTER);
	a.set_x(MAX);
	assert(a.x == MAX);
	a[0] = Align.MIN;
	assert(a.x == Align.MIN);
	assert(emath::LEFT_TOP.flipped() == emath::RIGHT_BOTTOM);
	assert(emath::LEFT_TOP.flipped_x() == emath::RIGHT_TOP && emath::LEFT_TOP.flipped_y() == emath::LEFT_BOTTOM);
	assert(Align.CENTER.flipped() == Align.CENTER && Align.MIN.flipped() == Align.MAX);
	Rect r = rect::from_min_size(pos2(10, 10), vec2(4, 2));
	assert(emath::RIGHT_BOTTOM.anchor_rect(r).eq(rect::from_min_size(pos2(6, 8), vec2(4, 2))));
	assert(emath::CENTER_CENTER.anchor_rect(r).eq(rect::from_min_size(pos2(8, 9), vec2(4, 2))));
	assert(emath::center_size_in_rect(vec2(2, 2), rect::from_min_size(pos2(0, 0), vec2(10, 10))).eq(rect::from_min_size(pos2(4, 4), vec2(2, 2))));
}

fn void rect_align()
{
	Rect parent = rect::from_min_size(pos2(100, 100), vec2(50, 20));
	// BOTTOM_START: below, left-aligned, gap 4
	Rect child = rect_align::BOTTOM_START.align_rect(&parent, vec2(30, 40), 4);
	assert(child.eq(rect::from_min_size(pos2(100, 124), vec2(30, 40))));
	child = rect_align::RIGHT.align_rect(&parent, vec2(30, 40), 4);
	assert(child.eq(rect::from_min_size(pos2(154, 90), vec2(30, 40))));
	child = rect_align::TOP_END.align_rect(&parent, vec2(30, 40), 0);
	assert(child.eq(rect::from_min_size(pos2(120, 60), vec2(30, 40))));
	assert(rect_align::BOTTOM_START.gap_vector().eq(vec2(0, 1)));
	assert(rect_align::LEFT_START.gap_vector().eq(vec2(-1, 0)));
	assert(rect_align::TOP.gap_vector().eq(vec2(0, -1)));
	assert(rect_align::BOTTOM_START.flipped_y() == rect_align::TOP_START);
	assert(rect_align::BOTTOM_START.flipped_x() == rect_align::BOTTOM_END);
	assert(rect_align::RIGHT_START.flipped() == rect_align::LEFT_END);
	RectAlign[3] sym = rect_align::BOTTOM_START.symmetries();
	assert(sym[0] == rect_align::BOTTOM_END && sym[1] == rect_align::TOP_START && sym[2] == rect_align::TOP_END);
	assert(rect_align::MENU_ALIGNS[0] == rect_align::DEFAULT);
	assert(rect_align::from_align2(emath::LEFT_TOP).child == emath::LEFT_TOP);
	assert(rect_align::over_corner(emath::LEFT_TOP).child == emath::CENTER_CENTER);
	assert(rect_align::outside(emath::LEFT_TOP).child == emath::RIGHT_BOTTOM);
	Pos2 p;
	assert(rect_align::BOTTOM_START.pivot_pos(&parent, 0, &p) == emath::LEFT_TOP && p.eq(pos2(100, 120)));
	// Near the bottom of the screen the menu goes above.
	Rect screen = rect::from_min_size(pos2(0, 0), vec2(800, 140));
	RectAlign best = rect_align::find_best_align(&rect_align::MENU_ALIGNS, screen, parent, 4, vec2(30, 40))!!;
	assert(best == rect_align::TOP_START);
	assert(rect_align::find_best_align(&rect_align::MENU_ALIGNS, rect::ZERO, parent, 4, vec2(30, 40))!! == rect_align::BOTTOM_START);
	assert(@catch(rect_align::find_best_align({}, screen, parent, 4, vec2(30, 40))) == emath::NO_CANDIDATES);
}

fn void rot2_extras()
{
	Rot2 scaled = 3.0f * rot2::from_angle((float)math::TAU / 4.0f);
	assert(near(scaled.length_squared(), 9.0f) && near(scaled.normalized().length(), 1.0f));
	assert(rot2::IDENTITY.is_finite() && !((Rot2){ float::nan, 1 }).is_finite());
	assert(near((scaled / 3.0f).length(), 1.0f));
	@pool()
	{
		assert(string::tformat("%s", rot2::IDENTITY) == "Rot2 { angle: 0.0°, length: 1.000000 }");
	};
}

fn void vec2b_ops()
{
	Vec2b a = vec2b::new(true, false);
	assert(a.any_() && !a.all() && vec2b::TRUE.all() && !vec2b::FALSE.any_());
	assert(a.and(vec2b::TRUE) == a && a.or(vec2b::TRUE) == vec2b::TRUE);
	assert(!a == vec2b::new(false, true));
	assert(a.to_vec2().eq(vec2(1, 0)) && vec2b::splat(true) == vec2b::TRUE && a[0]);
}

fn void ts_transform_extras()
{
	TSTransform t = ts_transform::new(vec2(10, 20), 2);
	assert((t * pos2(1, 1)).eq(pos2(12, 22)));
	assert((t * rect::from_min_max(pos2(0, 0), pos2(1, 1))).eq(rect::from_min_max(pos2(10, 20), pos2(12, 22))));
	assert(ts_transform::from_translation(vec2(1, 2)).mul_pos(pos2(0, 0)).eq(pos2(1, 2)));
	assert(ts_transform::from_scaling(3).mul_pos(pos2(1, 1)).eq(pos2(3, 3)));
	TSTransform both = t * t.inverse();
	assert(both.scaling == 1 && both.translation.eq(vec2(0, 0)));
	assert(t.is_valid() && !ts_transform::from_scaling(0).is_valid());
	RectTransform id = rect_transform::identity(rect::from_min_size(pos2(0, 0), vec2(4, 4)));
	assert((id * pos2(1, 3)).eq(pos2(1, 3)) && id.from.eq(id.to));
}

fn void history_stats()
{
	// doc example of History::new
	History{float} h = history::new{float}(2, 100, 1.0f);
	defer h.free();
	assert(@catch(h.average()) == emath::NOT_ENOUGH_DATA);
	h.add(0.0, 40.0f);
	h.add(0.0, 44.0f);
	assert(h.average()!! == 42.0f);
	assert(h.len() == 2 && h.total_count() == 2 && h.sum() == 84.0f && h.latest()!! == 44.0f);
	assert(h.mean_time_interval()!! == 0.0f);
	assert(@catch(h.velocity()) == emath::NOT_ENOUGH_DATA);
	h.clear();
	assert(h.is_empty() && h.max_len() == 100 && h.max_age() == 1.0f);
	for (int i = 0; i <= 10; i++) h.add((double)i * 0.25, (float)i);
	// Older than 1 s is dropped: kept are t = 1.5 .. 2.5
	assert(h.len() == 5 && h.total_count() == 13); // clear() keeps the total count
	assert(h.duration() == 1.0f && h.mean_time_interval()!! == 0.25f && h.rate()!! == 4.0f);
	assert(h.velocity()!! == 4.0f);
	assert(h.bandwidth()!! == 8.0f * 4.0f);
	float sum;
	foreach (v : h.values()) sum += v;
	assert(sum == 40.0f);
	double first_time = -1;
	foreach (e : h.iter())
	{
		if (first_time < 0) first_time = e.time;
	}
	assert(first_time == 1.5);
	*h.latest_mut()!! = 100.0f;
	assert(h.latest()!! == 100.0f);
	// max_len
	History{Vec2} hv = history::new{Vec2}(0, 3, 100.0f);
	defer hv.free();
	for (int i = 0; i < 10; i++) hv.add((double)i, vec2(i, 2 * i));
	assert(hv.len() == 3 && hv.velocity()!!.eq(vec2(1, 2)) && hv.average()!!.eq(vec2(8, 16)));
}

fn void ordered_float()
{
	OrderedFloat{float} a = 1.0f.ord();
	OrderedFloat{float} nan = ordered_float::new{float}(float::nan);
	assert(a.into_inner() == 1.0f);
	assert(nan == ordered_float::new{float}(float::nan) && a != nan);
	assert(a < nan && !(nan < a) && a < 2.0f.ord());
	assert(0.0f.ord().hash() == (-0.0f).ord().hash() && 0.0f.ord() == (-0.0f).ord());
	assert(2.5.ord().compare_to(2.0.ord()) == 1);
	float[3] values = { 1.0f, 2.5f, 2.0f };
	float max = values[0];
	foreach (v : values) if (max.ord() < v.ord()) max = v;
	assert(max == 2.5f);
}

fn void numeric_traits()
{
	assert(numeric::integral(int) && !numeric::integral(float));
	assert(numeric::min(float) == -float::max && numeric::max(char) == 255 && numeric::min(ichar) == -128);
	assert(numeric::to_f64(3) == 3.0 && numeric::from_f64(int, 2.7) == 2);
	assert(emath::at_least(3, 5) == 5 && emath::at_most(3, 5) == 3);
}

// ---- Ports of the Rust `#[test]`s of the emath crate, one function per Rust test.

// easing.rs

fn void endpoints()
{
	foreach (e : easing::ALL)
	{
		assert(math::abs(e.apply(0.0f)) < 1e-5f, "%s", e);
		assert(math::abs(e.apply(1.0f) - 1.0f) < 1e-5f, "%s", e);
	}
	assert(easing::ALL.len == 22);
}

fn void stays_in_unit_range()
{
	foreach (e : easing::ALL)
	{
		if (e == BACK_IN || e == BACK_OUT || e == BACK_IN_OUT) continue;
		for (int i = 0; i <= 100; i++)
		{
			float t = (float)i / 100.0f;
			float y = e.apply(t);
			assert(-1e-5f <= y && y <= 1.0f + 1e-5f, "%s(%f) = %f", e, t, y);
		}
	}
}

fn void sine_and_circular_match_reference()
{
	for (int i = 0; i <= 1000; i++)
	{
		float t = (float)i / 1000.0f;
		float ref_in_sine = 1.0f - math::cos(t * (float)math::PI / 2.0f);
		float ref_out_sine = math::sin(t * (float)math::PI / 2.0f);
		float ref_out_circ = math::sqrt(1.0f - (t - 1.0f) * (t - 1.0f));
		assert(math::abs(easing::sin_in(t) - ref_in_sine) < 1e-4f, "sin_in mismatch at %f", t);
		assert(math::abs(easing::sin_out(t) - ref_out_sine) < 1e-4f, "sin_out mismatch at %f", t);
		assert(math::abs(easing::circular_out(t) - ref_out_circ) < 1e-4f, "circular_out mismatch at %f", t);
	}
}

// lib.rs

fn void test_round_to_decimals_with_large_precision()
{
	double[*] values = {
		0.0, -0.0, 1.23456789,
		bitcast(1UL, double), // Smallest positive subnormal.
		-double::max, double::max, double::inf, -double::inf,
	};
	foreach (value : values)
	{
		// Rust: [1074, usize::MAX]; the C3 parameter is an int.
		foreach (decimal_places : (int[2]){ 1074, int::max })
		{
			assert(bitcast(emath::round_to_decimals(value, decimal_places), ulong) == bitcast(value, ulong),
				"value: %s, decimal_places: %d", value, decimal_places);
		}
	}
}

fn void test_format()
{
	@pool()
	{
		assert(emath::format_with_minimum_decimals(tmem, 1234567.0, 0) == "1234567");
		assert(emath::format_with_minimum_decimals(tmem, 1234567.0, 1) == "1234567.0");
		assert(emath::format_with_minimum_decimals(tmem, 3.14, 2) == "3.14");
		assert(emath::format_with_minimum_decimals(tmem, 3.14, 3) == "3.140");
		assert(emath::format_with_minimum_decimals(tmem, math::PI, 2) == "3.14159");
	};
}

// f32::to_degrees / to_radians
const float DEGS_PER_RAD @private = 57.2957795130823208767981548141051703f;
macro float deg_rad(float x) @private
{
	float deg = x * DEGS_PER_RAD;
	return deg * ((float)math::PI / 180.0f);
}
macro float rad_deg(float x) @private
{
	float rad = x * ((float)math::PI / 180.0f);
	return rad * DEGS_PER_RAD;
}

fn void test_almost_equal()
{
	float[*] values = {
		0.0f, 1.17549435e-38f /* f32::MIN_POSITIVE */, 1e-20f, 1e-10f, math::FLOAT_EPSILON, 0.1f, 0.99f, 1.0f, 1.001f, 1e10f,
		float::max / 100.0f,
		float::inf,
	};
	foreach (v : values)
	{
		foreach (x : (float[2]){ -v, v })
		{
			foreach (y : (float[2]){ deg_rad(x), rad_deg(x) })
			{
				assert(emath::almost_equal(x, y, math::FLOAT_EPSILON), "%s vs %s", x, y);
			}
		}
	}
}

fn void test_remap()
{
	assert(emath::remap_clamp(1.0f, rangef::new(0, 1), rangef::new(0, 16)) == 16.0f);
	assert(emath::remap_clamp(1.0f, rangef::new(1, 0), rangef::new(16, 0)) == 16.0f);
	assert(emath::remap_clamp(0.5f, rangef::new(1, 0), rangef::new(16, 0)) == 8.0f);
}

fn void test_normalized_angle()
{
	float tau = (float)math::TAU;
	assert(near(emath::normalized_angle(-3.0f * tau), 0.0f, 1e-6f));
	assert(near(emath::normalized_angle(-2.3f * tau), -0.3f * tau, 1e-6f));
	assert(near(emath::normalized_angle(-tau), 0.0f, 1e-6f));
	assert(near(emath::normalized_angle(0.0f), 0.0f, 1e-6f));
	assert(near(emath::normalized_angle(tau), 0.0f, 1e-6f));
	assert(near(emath::normalized_angle(2.7f * tau), -0.3f * tau, 1e-6f));
}

// rect.rs

fn void test_rect()
{
	Rect r = rect::from_min_max(pos2(10, 10), pos2(20, 20));
	assert(r.distance_sq_to_pos(pos2(15, 15)) == 0.0f);
	assert(r.distance_sq_to_pos(pos2(10, 15)) == 0.0f);
	assert(r.distance_sq_to_pos(pos2(10, 10)) == 0.0f);

	assert(r.distance_sq_to_pos(pos2(5, 15)) == 25.0f); // left of
	assert(r.distance_sq_to_pos(pos2(25, 15)) == 25.0f); // right of
	assert(r.distance_sq_to_pos(pos2(15, 5)) == 25.0f); // above
	assert(r.distance_sq_to_pos(pos2(15, 25)) == 25.0f); // below
	assert(r.distance_sq_to_pos(pos2(25, 5)) == 50.0f); // right and above
}

fn void scale_rect()
{
	Pos2 c = pos2(100, 50);
	Rect r = rect::from_center_size(c, vec2(30, 60));

	assert(r.scale_from_center(2).eq(rect::from_center_size(c, vec2(60, 120))));
	assert(r.scale_from_center(0.5f).eq(rect::from_center_size(c, vec2(15, 30))));
	assert(r.scale_from_center2(vec2(2, 3)).eq(rect::from_center_size(c, vec2(60, 180))));
}

fn void test_ray_intersection()
{
	Rect rect = rect::from_min_max(pos2(1, 1), pos2(3, 3));
	assert(rect.intersects_ray(pos2(0, 2), vec2::RIGHT));
	assert(rect.intersects_ray(pos2(2, 2), vec2::RIGHT));
	assert(!rect.intersects_ray(pos2(4, 2), vec2::RIGHT));
	assert(!rect.intersects_ray(pos2(0, 2), vec2::LEFT));
	assert(rect.intersects_ray(pos2(2, 2), vec2::LEFT));
	assert(rect.intersects_ray(pos2(4, 2), vec2::LEFT));
}

fn void test_ray_from_center_intersection()
{
	Rect rect = rect::from_min_max(pos2(1, 1), pos2(3, 3));
	assert(rect.intersects_ray_from_center(vec2::RIGHT).eq(pos2(3, 2)), "rightward ray");
	assert(rect.intersects_ray_from_center(vec2::UP).eq(pos2(2, 1)), "upward ray");
	assert(rect.intersects_ray_from_center(vec2::LEFT).eq(pos2(1, 2)), "leftward ray");
	assert(rect.intersects_ray_from_center(vec2::DOWN).eq(pos2(2, 3)), "downward ray");
	assert(rect.intersects_ray_from_center((vec2::LEFT + vec2::DOWN).normalized()).eq(pos2(1, 3)), "bottom-left corner ray");
	assert(rect.intersects_ray_from_center((vec2::LEFT + vec2::UP).normalized()).eq(pos2(1, 1)), "top-left corner ray");
	assert(rect.intersects_ray_from_center((vec2::RIGHT + vec2::DOWN).normalized()).eq(pos2(3, 3)), "bottom-right corner ray");
	assert(rect.intersects_ray_from_center((vec2::RIGHT + vec2::UP).normalized()).eq(pos2(3, 1)), "top-right corner ray");
}

macro void assert_disjoint(Rect[] parts)
{
	foreach (i, a : parts)
	{
		foreach (b : parts[i + 1..]) assert(!a.intersect(b).is_positive(), "%s overlaps %s", a, b);
	}
}

macro float total_area(Rect[] parts)
{
	float area = 0;
	foreach (p : parts) area += p.area();
	return area;
}

fn void subtracting_a_rect_in_the_middle_leaves_a_frame_around_it()
{
	@pool()
	{
		Rect rect = rect::from_min_size(pos2(0, 0), vec2(100, 80));
		Rect other = rect::from_min_size(pos2(10, 20), vec2(50, 30));
		Rect[] parts = rect.subtract(tmem, { other });
		assert(parts.len == 4);
		assert_disjoint(parts);
		assert(total_area(parts) == rect.area() - other.area());
		foreach (p : parts) assert(!p.intersect(other).is_positive(), "%s covers it", p);
	};
}

fn void subtracting_overlapping_rects_removes_the_overlap_once()
{
	@pool()
	{
		Rect rect = rect::from_min_size(pos2(0, 0), vec2(100, 100));
		Rect[2] others = {
			rect::from_min_size(pos2(0, 0), vec2(60, 60)),
			rect::from_min_size(pos2(40, 40), vec2(60, 60)),
		};
		Rect[] parts = rect.subtract(tmem, &others);
		assert_disjoint(parts);
		float covered = 2.0f * 60.0f * 60.0f - 20.0f * 20.0f;
		assert(total_area(parts) == rect.area() - covered);
	};
}

fn void subtracting_a_ring_of_rects_leaves_few_rects()
{
	@pool()
	{
		// A page with margins around it, and a window over it whose own page is cut out too:
		// what is left is the margins and the window's frame.
		Rect canvas = rect::from_min_size(pos2(0, 0), vec2(1000, 700));
		Rect page = rect::from_min_max(pos2(8, 33), pos2(992, 640));
		Rect window = rect::from_min_max(pos2(300, 200), pos2(780, 560));
		Rect window_page = rect::from_min_max(pos2(306, 250), pos2(774, 554));
		// The page around the window, as four rects.
		Rect[5] others = {
			rect::from_min_max(page.min, pos2(page.max.x, window.min.y)),
			rect::from_min_max(pos2(page.min.x, window.max.y), page.max),
			rect::from_min_max(pos2(page.min.x, window.min.y), pos2(window.min.x, window.max.y)),
			rect::from_min_max(pos2(window.max.x, window.min.y), pos2(page.max.x, window.max.y)),
			window_page,
		};
		Rect[] parts = canvas.subtract(tmem, &others);
		assert_disjoint(parts);
		float frame = window.area() - window_page.area();
		assert(total_area(parts) == canvas.area() - page.area() + frame);
		assert(parts.len == 8, "four margins and the window's four sides");
	};
}

fn void subtracting_nothing_everything_or_a_rect_outside()
{
	@pool()
	{
		Rect rect = rect::from_min_size(pos2(0, 0), vec2(100, 80));
		Rect[] parts = rect.subtract(tmem, {});
		assert(parts.len == 1 && parts[0].eq(rect));
		assert(rect.subtract(tmem, { rect.expand(5) }).len == 0);
		parts = rect.subtract(tmem, { rect::from_min_size(pos2(200, 0), vec2(50, 50)) });
		assert(parts.len == 1 && parts[0].eq(rect));
	};
}

// rot2.rs

fn void test_rotation2()
{
	{
		float angle = (float)math::TAU / 6.0f;
		Rot2 rot = rot2::from_angle(angle);
		assert(math::abs(rot.angle() - angle) < 1e-5f);
		assert(math::abs((rot * rot.inverse()).angle()) < 1e-5f);
		assert(math::abs((rot.inverse() * rot).angle()) < 1e-5f);
	}
	{
		float angle = (float)math::TAU / 4.0f;
		Rot2 rot = rot2::from_angle(angle);
		assert(((rot * vec2(1, 0)) - vec2(0, 1)).length() < 1e-5f);
	}
	{
		// Test rotation and scaling
		float angle = (float)math::TAU / 4.0f;
		Rot2 rot = 3.0f * rot2::from_angle(angle);
		Vec2 rotated = rot * vec2(1, 0);
		Vec2 expected = vec2(0, 3);
		assert((rotated - expected).length() < 1e-5f, "Expected %s to equal %s. rot: %s", rotated, expected, rot);

		Rot2 undone = rot.inverse() * rot;
		assert(math::abs(undone.angle()) < 1e-5f);
		assert(math::abs(undone.length() - 1.0f) < 1e-5f);
	}
}

// smart_aim.rs

macro void test_aim_f64(double min, double max, double expected) @private
{
	double aimed = emath::best_in_range_f64(min, max);
	assert(aimed == expected, "smart_aim(%s - %s) => %s, but expected %s", min, max, aimed, expected);
}
macro void test_aim_i64(long min, long max, long expected) @private
{
	test_aim_f64((double)min, (double)max, (double)expected);
}

fn void test_aim()
{
	test_aim_f64(0.0799999999999996, 0.09999999999999995, 0.08);
	test_aim_f64(-0.2, 0.0, 0.0); // Prefer zero
	test_aim_f64(-10004.23, 3.14, 0.0); // Prefer zero
	test_aim_f64(-0.2, 100.0, 0.0); // Prefer zero
	test_aim_f64(0.2, 0.0, 0.0); // Prefer zero
	test_aim_f64(7.8, 17.8, 10.0);
	test_aim_f64(99.0, 300.0, 100.0);
	test_aim_f64(-99.0, -300.0, -100.0);
	test_aim_f64(0.4, 0.9, 0.5); // Prefer ending on 5
	test_aim_f64(14.1, 19.99, 15.0); // Prefer ending on 5
	test_aim_f64(12.3, 65.9, 50.0); // Prefer leading 5
	test_aim_f64(493.0, 879.0, 500.0); // Prefer leading 5
	test_aim_f64(0.37, 0.48, 0.40);
	test_aim_f64(7.5, 16.3, 10.0);
	test_aim_f64(7.5, 76.3, 10.0);
	test_aim_f64(7.5, 763.3, 100.0);
	test_aim_f64(7.5, 1345.0, 100.0);
	test_aim_f64(7.5, 123456.0, 1000.0); // Geometric mean
	test_aim_f64(9.9999, 99.999, 10.0);
	test_aim_f64(10.000, 99.999, 10.0);
	test_aim_f64(10.001, 99.999, 50.0);
	test_aim_f64(10.001, 100.000, 100.0);
	test_aim_f64(99.999, 100.000, 100.0);
	test_aim_f64(10.001, 100.001, 100.0);

	double nan = double::nan;
	double inf = double::inf;
	assert(math::is_nan(emath::best_in_range_f64(nan, nan)));
	test_aim_f64(nan, 1.2, 1.2);
	test_aim_f64(nan, inf, inf);
	test_aim_f64(1.2, nan, 1.2);
	test_aim_f64(1.2, inf, 1.2);
	test_aim_f64(inf, 1.2, 1.2);
	test_aim_f64(-inf, 1.2, 0.0);
	test_aim_f64(-inf, -2.7, -2.7);
	test_aim_f64(inf, inf, inf);
	test_aim_f64(-inf, -inf, -inf);
	test_aim_f64(-inf, inf, 0.0);
	test_aim_f64(inf, -inf, 0.0);

	test_aim_i64(99, 300, 100);
	test_aim_i64(300, 99, 100);
	test_aim_i64(-99, -300, -100);
	test_aim_i64(-99, 123, 0); // Prefer zero
	test_aim_i64(4, 9, 5); // Prefer ending on 5
	test_aim_i64(14, 19, 15); // Prefer ending on 5
	test_aim_i64(12, 65, 50); // Prefer leading 5
	test_aim_i64(493, 879, 500); // Prefer leading 5
	test_aim_i64(37, 48, 40);
	test_aim_i64(100, 123, 100);
	test_aim_i64(101, 1000, 1000);
	test_aim_i64(999, 1000, 1000);
	test_aim_i64(123, 500, 500);
	test_aim_i64(500, 777, 500);
	test_aim_i64(500, 999, 500);
	test_aim_i64(12345, 12780, 12500);
	test_aim_i64(12371, 12376, 12375);
	test_aim_i64(12371, 12376, 12375);

	test_aim_f64(7.5, 16.3, 10.0);
	test_aim_f64(7.5, 76.3, 10.0);
	test_aim_f64(7.5, 763.3, 100.0);
	test_aim_f64(7.5, 1345.0, 100.0); // Geometric mean
	test_aim_f64(7.5, 123456.0, 1000.0); // Geometric mean
	test_aim_f64(-0.2, 0.0, 0.0); // Prefer zero
	test_aim_f64(-10004.23, 4.14, 0.0); // Prefer zero
	test_aim_f64(-0.2, 100.0, 0.0); // Prefer zero
	test_aim_f64(0.2, 0.0, 0.0); // Prefer zero
	test_aim_f64(7.8, 17.8, 10.0);
	test_aim_f64(14.1, 19.1, 15.0); // Prefer ending on 5
	test_aim_f64(12.3, 65.9, 50.0); // Prefer leading 5
}

// vec2.rs

fn void test_vec2()
{
	float tau = (float)math::TAU;

	assert(vec2::ZERO.angle_rad() == 0.0f);
	assert(vec2::angled(0.0f).angle_rad() == 0.0f);
	assert(vec2::angled(1.0f).angle_rad() == 1.0f);
	assert(vec2::X.angle_rad() == 0.0f);
	assert(vec2::Y.angle_rad() == 0.25f * tau);

	assert(vec2::RIGHT.angle_rad() == 0.0f);
	assert(vec2::DOWN.angle_rad() == 0.25f * tau);
	assert(near(vec2::LEFT.angle_rad(), 0.50f * tau, 1e-6f));
	assert(vec2::UP.angle_rad() == -0.25f * tau);

	Vec2 assignment = vec2(1, 2);
	assignment += vec2(3, 4);
	assert(assignment.eq(vec2(4, 6)));

	assignment = vec2(4, 6);
	assignment -= vec2(1, 2);
	assert(assignment.eq(vec2(3, 4)));

	assignment = vec2(1, 2);
	assignment *= 2.0f;
	assert(assignment.eq(vec2(2, 4)));

	assignment = vec2(2, 4);
	assignment /= 2.0f;
	assert(assignment.eq(vec2(1, 2)));
}

fn void test_vec2_normalized()
{
	Vec2 start = vec2::splat(0.1f);
	Vec2 end = vec2::splat(2.0f);
	int n = 40;
	float angle_step = 2.0f * (float)math::PI / (float)n;
	float radius_step = (end.length() - start.length()) / (float)n;

	for (int i = 0; i < n; i++)
	{
		float angle = (float)i * angle_step;
		float radius = start.length() + (float)i * radius_step;
		Vec2 v = vec2(radius * math::cos(angle), radius * math::sin(angle));
		Vec2 vn = v.normalized();
		assert(near(vn.length(), 1.0f, 1e-6f));
		assert(vn.is_normalized());
	}
}

// Rust's marker traits `One` and `Real` (lib.rs; no Rust test): implemented for f32 and f64 only.
fn void test_one_and_real_traits()
{
	$assert one::implemented(float) && one::implemented(double);
	$assert !one::implemented(int) && !one::implemented(Vec2);
	$assert real::implemented(float) && real::implemented(double) && !real::implemented(long);
	float x = 0.25f;
	$assert real::@is_real(x);
	assert(one::of(float) == 1.0f && one::of(double) == 1.0);
	// Rust's `lerp`: `(T::ONE - t) * start + t * end`.
	float t = 0.5f;
	assert((one::of(float) - t) * 1.0f + t * 5.0f == emath::lerp(1.0f, 5.0f, t));
}

<*
 An infinite size in a half-infinite range keeps the range for every alignment (Rust: the first check of
 `Align::align_size_within_range`). It used to give `{ -inf, inf }` for CENTER, so `Ui.horizontal_top` in a vertical
 scroll area (whose top-down layout is vertically centered) had a max rect starting at -inf, and widgets in it were
 placed at y = -inf.
*>
fn void align_size_within_range_infinite_size_keeps_infinite_range()
{
	foreach (a : (Align[]){ Align.MIN, Align.CENTER, Align.MAX })
	{
		Rangef r = a.align_size_within_range(float::inf, { 10, float::inf });
		assert(r.min == 10 && r.max == float::inf, "%s: %s", a, r);
		r = a.align_size_within_range(float::inf, { -float::inf, 20 });
		assert(r.min == -float::inf && r.max == 20, "%s: %s", a, r);
	}
	// The documented finite cases are unchanged.
	Rangef c = Align.CENTER.align_size_within_range(2.0f, { 10, 20 });
	assert(c.min == 14 && c.max == 16);
	Rangef m = Align.MIN.align_size_within_range(2.0f, { 10, float::inf });
	assert(m.min == 10 && m.max == 12);
	Rangef f = Align.CENTER.align_size_within_range(float::inf, { 10, 20 });
	assert(f.min == -float::inf && f.max == float::inf);
}
