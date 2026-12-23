module ttf_test @test;
import epaint, epaint::ttf, ttf_test_util, std::math @norecurse;

fn void raster_square()
{
	Rasterizer r;
	r.init(mem, 10, 10);
	defer r.free();
	// 6x6 square from (2,2) to (8,8), closed contour
	Point[4] p = { { 2, 2 }, { 8, 2 }, { 8, 8 }, { 2, 8 } };
	for (int i = 0; i < 4; i++) r.draw_line(p[i], p[(i + 1) % 4]);
	float[100] cov;
	r.accumulate(&cov);
	float total = ttf_test_util::sum_coverage(&cov);
	assert(math::abs(total - 36.0f) < 0.36f, "square area %f", total);
	assert(math::abs(cov[5 * 10 + 5] - 1.0f) < 1e-4f, "inside %f", cov[55]);
	assert(cov[0] == 0.0f && cov[9 * 10 + 9] == 0.0f, "outside");
}

fn void raster_triangle_fractional()
{
	Rasterizer r;
	r.init(mem, 12, 12);
	defer r.free();
	// right triangle with legs 10, offset by fractions: area 50
	Point a = { 1.25f, 1.5f };
	Point b = { 11.25f, 1.5f };
	Point c = { 1.25f, 11.5f };
	r.draw_line(a, b);
	r.draw_line(b, c);
	r.draw_line(c, a);
	float[144] cov;
	r.accumulate(&cov);
	float total = ttf_test_util::sum_coverage(&cov);
	assert(math::abs(total - 50.0f) < 0.5f, "triangle area %f", total);
	assert(math::abs(cov[3 * 12 + 3] - 1.0f) < 1e-4f, "inside %f", cov[3 * 12 + 3]);
	assert(cov[11 * 12 + 11] == 0.0f, "outside");
}

fn void raster_quad_circleish()
{
	Rasterizer r;
	r.init(mem, 20, 20);
	defer r.free();
	// rounded shape: 4 quadratic arcs around (10,10)
	Point[4] pts = { { 18, 10 }, { 10, 18 }, { 2, 10 }, { 10, 2 } };
	Point[4] ctrl = { { 18, 18 }, { 2, 18 }, { 2, 2 }, { 18, 2 } };
	for (int i = 0; i < 4; i++) r.draw_quad(pts[i], ctrl[i], pts[(i + 1) % 4]);
	float[400] cov;
	r.accumulate(&cov);
	float total = ttf_test_util::sum_coverage(&cov);
	// exact area of this shape: square 16x16 minus 4 * (corner region outside parabola) = 256 - 4 * 64/3...
	// each parabolic arc encloses 2/3 of its control triangle beyond the chord: area = 128 + 4 * (2/3 * 32)
	float expected = 128.0f + 4.0f * (2.0f / 3.0f * 32.0f);
	assert(math::abs(total - expected) < expected * 0.01f, "quad area %f vs %f", total, expected);
	assert(math::abs(cov[10 * 20 + 10] - 1.0f) < 1e-4f, "center");
}

fn void garbage_is_invalid()
{
	char[64] junk;
	for (int i = 0; i < 64; i++) junk[i] = (char)(i * 37 + 11);
	assert(@catch(ttf::parse(&junk)) == ttf::INVALID_FONT, "junk");
	char[] empty;
	assert(@catch(ttf::parse(empty)) == ttf::INVALID_FONT, "empty");
	// sfnt header claiming many tables, truncated
	char[12] hdr = { 0, 1, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0 };
	assert(@catch(ttf::parse(&hdr)) == ttf::INVALID_FONT, "truncated header");
	// CFF-only OpenType: "OTTO" with one CFF table record
	char[28] otto = { 'O', 'T', 'T', 'O', 0, 1, 0, 0, 0, 0, 0, 0,
		'C', 'F', 'F', ' ', 0, 0, 0, 0, 0, 0, 0, 12, 0, 0, 0, 4 };
	assert(@catch(ttf::parse(&otto)) == ttf::UNSUPPORTED_FONT, "otto");
}

fn void segoe_ui()
{
	char[]? data = ttf_test_util::load_font("C:/Windows/Fonts/segoeui.ttf");
	if (catch data) return;
	defer alloc::free(mem, data.ptr);
	FontFile f = ttf::parse(data)!!;
	assert(f.units_per_em == 2048, "upem %d", f.units_per_em);
	assert(f.ascender > 0 && f.descender < 0, "asc/desc");
	uint a = f.glyph_index('A');
	assert(a != 0, "A");
	assert(f.glyph_index(0x10FFFE) == 0, "missing glyph");
	uint gi = f.glyph_index('i');
	uint gw = f.glyph_index('W');
	assert(f.h_metrics(gi).advance_width < f.h_metrics(gw).advance_width, "i < W");
	int[4] box = f.glyph_box(a)!!;
	assert(box[0] < box[2] && box[1] < box[3] && box[1] <= 0, "A box values");

	float scale = f.scale_for_pixel_height(16);
	CoverageBitmap bm = f.rasterize(mem, a, scale, 0)!!;
	defer bm.free(mem);
	assert(bm.width >= 5 && bm.width <= 20 && bm.height >= 5 && bm.height <= 20, "A size %dx%d", bm.width, bm.height);
	assert(ttf_test_util::sum_coverage(bm.coverage) > 10, "A coverage %f", ttf_test_util::sum_coverage(bm.coverage));
	assert(bm.top < 0, "A top %d", bm.top);
	foreach (c : bm.coverage) assert(c >= 0 && c <= 1, "coverage range");
	// subpixel shift keeps the ink roughly the same
	CoverageBitmap bm2 = f.rasterize(mem, a, scale, 0.5f)!!;
	defer bm2.free(mem);
	assert(math::abs(ttf_test_util::sum_coverage(bm2.coverage) - ttf_test_util::sum_coverage(bm.coverage)) < 0.5f, "subpixel ink");

	CoverageBitmap sp = f.rasterize(mem, f.glyph_index(' '), scale, 0)!!;
	assert(sp.width == 0 && sp.is_empty(), "space empty");
	assert(!@ok(f.glyph_box(f.glyph_index(' '))), "space has no box");

	// Every glyph in the font rasterizes without faults.
	for (uint g = 0; g < f.num_glyphs; g++)
	{
		CoverageBitmap? b = f.rasterize(mem, g, scale, 0.25f);
		if (catch err = b) assert(false, "glyph %d failed", g);
		b.free(mem);
	}

	// Composite glyphs
	uint composite = 0;
	foreach (cp : (uint[]){ 0xC5, 0xE9, 0xC9, 0xE0, 0xF1, 0xFC })
	{
		uint g = f.glyph_index(cp);
		if (g != 0 && f.is_composite(g))
		{
			composite = g;
			break;
		}
	}
	if (composite == 0)
	{
		for (uint g = 0; g < f.num_glyphs; g++)
		{
			if (f.is_composite(g))
			{
				composite = g;
				break;
			}
		}
	}
	assert(composite != 0, "segoeui has composite glyphs");
	{
		CoverageBitmap cb = f.rasterize(mem, composite, f.scale_for_pixel_height(32), 0)!!;
		defer cb.free(mem);
		assert(!cb.is_empty() && ttf_test_util::sum_coverage(cb.coverage) > 10, "composite %d coverage", composite);
	}

	// truncated font data is rejected (or at least does not crash)
	assert(@catch(ttf::parse(data[:100])) == ttf::INVALID_FONT, "truncated");
}

fn void consolas()
{
	char[]? data = ttf_test_util::load_font("C:/Windows/Fonts/consola.ttf");
	if (catch data) return;
	defer alloc::free(mem, data.ptr);
	FontFile f = ttf::parse(data)!!;
	assert(f.units_per_em == 2048, "upem %d", f.units_per_em);
	int ai = f.h_metrics(f.glyph_index('i')).advance_width;
	int aw = f.h_metrics(f.glyph_index('W')).advance_width;
	int am = f.h_metrics(f.glyph_index('m')).advance_width;
	assert(ai == aw && aw == am && ai > 0, "monospace %d %d %d", ai, aw, am);
	CoverageBitmap bm = f.rasterize(mem, f.glyph_index('A'), f.scale_for_pixel_height(16), 0)!!;
	defer bm.free(mem);
	assert(bm.width >= 5 && bm.width <= 20 && bm.height >= 5 && bm.height <= 20, "A size %dx%d", bm.width, bm.height);
	assert(bm.top < 0);
}

fn void kerning_lookup()
{
	char[]? data = ttf_test_util::load_font("C:/Windows/Fonts/arial.ttf");
	if (catch data) return;
	defer alloc::free(mem, data.ptr);
	FontFile f = ttf::parse(data)!!;
	assert(f.kern_npairs > 0, "arial has a kern table");
	int k = f.kerning(f.glyph_index('A'), f.glyph_index('V'));
	assert(k < 0, "AV kerning %d", k);
	assert(f.kerning(f.glyph_index('i'), f.glyph_index('i')) == 0, "ii");
}

fn void collection_ttc()
{
	char[]? data = ttf_test_util::load_font("C:/Windows/Fonts/msgothic.ttc");
	if (catch data) return;
	defer alloc::free(mem, data.ptr);
	FontFile f = ttf::parse(data)!!;
	uint g = f.glyph_index('A');
	assert(g != 0, "A in ttc");
	CoverageBitmap bm = f.rasterize(mem, g, f.scale_for_pixel_height(16), 0)!!;
	defer bm.free(mem);
	assert(!bm.is_empty() && bm.top < 0, "ttc A");
	assert(f.glyph_index(0x3042) != 0, "hiragana a");
}

// `FontFile.localized_name` returns a String the caller owns and frees with its own allocator
// (it used to return a view into a DString, which corrupted the heap when freed).
fn void localized_name_is_owned_by_the_caller()
{
	FontFile file = ttf::parse(epaint::FONT_HACK, 0)!!;
	String family = file.localized_name(mem, 1)!!;
	assert(family == "Hack", "family %s", family);
	family.free(mem);
	String again = file.localized_name(mem, 1)!!;
	defer again.free(mem);
	assert(again == "Hack");
	assert(@catch(file.localized_name(mem, 0xFFFF)) == ttf::NO_NAME);
}

module ttf_test_util;
import std::io;

fn float sum_coverage(float[] cov)
{
	float s = 0;
	foreach (c : cov) s += c;
	return s;
}

fn char[]? load_font(String path)
{
	return file::load(mem, path);
}
