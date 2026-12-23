// Ports of the Rust `#[test]`s in `epaint/src/text/` (text_layout.rs, fonts.rs, font_face.rs, font_provider.rs,
// galley_cache.rs, glyph_rasterizer.rs, index.rs). Each C3 test is named like its Rust test.
// Helpers live in the non-@test section `epaint_text_test_util` at the end (every fn of a @test module is a test).
module epaint_text_test @test;
import epaint, emath, ecolor, std::math @norecurse, std::collections::list, epaint_text_test::util;

// ============================================================================
// index.rs

fn void arithmetic()
{
	// Add a relative offset to a base position:
	assert((CharIndex)2 + (CharIndex)3 == (CharIndex)5);
	CharIndex two = 2;
	assert(two + 3 == (CharIndex)5);

	CharIndex idx = 2;
	idx += (CharIndex)3;
	assert(idx == (CharIndex)5);

	// Subtract a relative offset from a position:
	assert((CharIndex)5 - (CharIndex)2 == (CharIndex)3);
	CharIndex five = 5;
	assert(five - 2 == (CharIndex)3);
}

// ============================================================================
// glyph_rasterizer.rs

fn void emoji_presentation()
{
	foreach (cluster : (String[]){
		"😀",
		"🦀",
		"⏮\uFE0F",              // explicit emoji presentation
		"☝🏻",                   // skin tone modifier sequence
		"🇸🇪",                   // flag
		"👨\u200D👩\u200D👧",   // ZWJ sequence
		"1\uFE0F\u20E3",        // keycap
	})
	{
		assert(epaint::has_emoji_presentation(cluster), "%s", cluster);
	}
}

fn void text_presentation()
{
	foreach (cluster : (String[]){
		"",
		"a",
		"1",
		"⏮",
		"⏮\uFE0E",   // explicit text presentation
		"😀\uFE0E",  // explicit text presentation wins
		"✔",
		"♥",
		"©",
		"→",
		"√",
	})
	{
		assert(!epaint::has_emoji_presentation(cluster), "%s", cluster);
	}
}

// ============================================================================
// fonts.rs

fn void viewport_passes_do_not_evict_each_others_galleys()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	ViewportKey root = viewport_key::new(1);
	ViewportKey child = viewport_key::new(2);
	FontId font_id = font_id::proportional(14);

	fonts.begin_pass(text_options::default_(), root);
	Galley* root_galley = fonts.with_pixels_per_point_for_viewport(1, root).layout_no_wrap("root viewport", font_id, color32::WHITE);
	assert(fonts.used_since_begin_pass(root));

	// A shared GalleyCache would advance its generation here. When the root
	// began its next pass, the child's generation would make the root galley
	// look unused and evict it.
	fonts.begin_pass(text_options::default_(), child);
	assert(fonts.used_since_begin_pass(root));
	assert(!fonts.used_since_begin_pass(child));
	fonts.with_pixels_per_point_for_viewport(1, child).layout_no_wrap("child viewport", font_id, color32::WHITE);
	assert(fonts.used_since_begin_pass(child));

	fonts.begin_pass(text_options::default_(), root);
	assert(!fonts.used_since_begin_pass(root));
	assert(fonts.used_since_begin_pass(child));
	Galley* root_galley_next_pass = fonts.with_pixels_per_point_for_viewport(1, root).layout_no_wrap("root viewport", font_id, color32::WHITE);

	assert(root_galley == root_galley_next_pass); // Rust: Arc::ptr_eq
}

<* The special emojis are in the private use area, so only our own bundled `egui-icons.ttf` has them. *>
fn void special_emojis_come_from_the_bundled_icon_font()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	FontCharacters* characters = view.characters(font_family::PROPORTIONAL);

	// epaint_default_fonts::special_emojis::{GIT, GITHUB, OS_ANDROID, OS_APPLE, OS_WINDOWS}
	foreach (chr : (uint[]){ util::GIT, util::GITHUB, util::OS_ANDROID, util::OS_APPLE, util::OS_WINDOWS })
	{
		String[]? faces = characters.get(chr);
		bool found = false;
		if (try faces) foreach (name : faces) if (name == "egui-icons") found = true;
		assert(found, "U+%04X should be in egui-icons", chr);
	}
}

fn void test_fallback_glyph_width()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::empty());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);

	float width = view.glyph_width(font_id::new(12, font_family::PROPORTIONAL), ' ');
	assert(width == 0.0f);
}

// ============================================================================
// font_face.rs

// SKIPPED: `default_location_with_and_without_coordinates_is_the_same` tests the private skrifa helper
// `same_location(LocationRef, LocationRef)`. The C3 port has no variable-font instancing (no normalized
// variation location type at all, see the header of src/epaint/text/fonts.c3), so there is nothing to port.

<* Regression test for <https://github.com/emilk/egui/issues/9011>: a monochrome `EBDT` bitmap must be tinted. *>
fn void monochrome_bitmap_glyphs_are_not_color_glyphs()
{
	FontDefinitions definitions = font_definitions::empty();
	definitions.font_data.insert("ebdt-mask", font_data::from_static(&util::EBDT_MASK_FONT));
	definitions.families.insert(font_family::PROPORTIONAL, { "ebdt-mask" });

	Fonts fonts = fonts::new(text_options::default_(), definitions);
	defer fonts.free();
	foreach (size : (float[]){ 8.0f, 14.0f })
	{
		Galley* galley = fonts.with_pixels_per_point(1).layout_no_wrap("A", font_id::proportional(size), color32::BLACK);
		Glyph glyph = galley.rows[0].glyphs[0];
		assert(!glyph.uv_rect.is_nothing(), "glyph should be rendered");
		assert(!glyph.is_color, "a 1-bit EBDT bitmap must be tinted with the text color (size %s)", size);
	}
}

// ============================================================================
// font_provider.rs

fn void provider_hit_installs_the_font_once()
{
	util::RecordingProvider p = { .provide = true };
	Fonts fonts = util::fonts_with(&p, false);
	defer { fonts.free(); p.free(); }
	FontId font_id = font_id::proportional(14);

	assert(fonts.has_glyph(font_id, util::SCHWA));
	assert(fonts.has_glyph(font_id, util::SCHWA));
	assert(fonts.has_glyph(font_id, 'a'));
	assert(p.chars.len() == 1 && p.families[0] == PROPORTIONAL && p.chars[0] == util::SCHWA);
	assert(fonts.discovered_fonts().len == 1);

	Glyph glyph = util::first_glyph(&fonts, util::SCHWA);
	assert(!glyph.uv_rect.is_nothing());
	assert(!glyph.is_color);
	assert(p.chars.len() == 1);

	String[] faces = fonts.with_pixels_per_point(1).characters(font_family::PROPORTIONAL).get(util::SCHWA)!!;
	assert(faces.len == 1 && faces[0] == util::DISCOVERED_FONT);
}

fn void provider_miss_is_remembered_per_family()
{
	util::RecordingProvider p = { .provide = false };
	Fonts fonts = util::fonts_with(&p, false);
	defer { fonts.free(); p.free(); }

	assert(!fonts.has_glyph(font_id::proportional(14), util::HANGUL));
	assert(!fonts.has_glyph(font_id::proportional(14), util::HANGUL));
	assert(!fonts.has_glyph(font_id::monospace(14), util::HANGUL));
	assert(p.chars.len() == 2);
	assert(p.families[0] == PROPORTIONAL && p.chars[0] == util::HANGUL);
	assert(p.families[1] == MONOSPACE && p.chars[1] == util::HANGUL);
	assert(fonts.discovered_fonts().len == 0);
}

fn void provider_is_not_asked_for_control_chars_and_combining_marks()
{
	util::RecordingProvider p = { .provide = true };
	Fonts fonts = util::fonts_with(&p, false);
	defer { fonts.free(); p.free(); }
	FontId font_id = font_id::proportional(14);

	fonts.has_glyph(font_id, '\n');
	fonts.has_glyph(font_id, 0x1AB0); // COMBINING DOUBLED CIRCUMFLEX ACCENT
	assert(p.chars.len() == 0);
}

fn void discovered_fonts_and_misses_survive_an_options_change()
{
	util::RecordingProvider p = { .provide = true };
	Fonts fonts = util::fonts_with(&p, false);
	defer { fonts.free(); p.free(); }
	FontId font_id = font_id::proportional(14);

	assert(fonts.has_glyph(font_id, util::SCHWA));
	// The provider returns `Ubuntu-Light` for this too, but it has no glyph for it:
	assert(!fonts.has_glyph(font_id, util::HANGUL));
	assert(p.chars.len() == 2);
	assert(fonts.discovered_fonts().len == 1);

	// Change the text options; the faces and families must survive:
	TextOptions options = text_options::default_();
	options.font_hinting = !options.font_hinting;
	fonts.begin_pass(options, viewport_key::default_());

	assert(fonts.has_glyph(font_id, util::SCHWA));
	assert(!fonts.has_glyph(font_id, util::HANGUL));
	assert(p.chars.len() == 2, "The provider should not be asked again");
	assert(fonts.discovered_fonts().len == 1);
}

fn void discovered_font_beats_the_rasterizer()
{
	util::RecordingProvider p = { .provide = true };
	Fonts fonts = util::fonts_with(&p, true);
	defer { fonts.free(); p.free(); }

	Glyph glyph = util::first_glyph(&fonts, util::SCHWA);
	assert(!glyph.is_color, "Should come from the discovered font");
	assert(p.chars.len() == 1);
}

fn void rasterizer_is_used_when_the_provider_misses()
{
	util::RecordingProvider p = { .provide = false };
	Fonts fonts = util::fonts_with(&p, true);
	defer { fonts.free(); p.free(); }

	Glyph glyph = util::first_glyph(&fonts, util::HANGUL);
	assert(glyph.is_color, "Should come from the rasterizer");
	assert(p.chars.len() == 1);
}

// ============================================================================
// galley_cache.rs

fn void test_split_paragraphs()
{
	foreach (pixels_per_point : (float[]){ 1.0f, math::SQRT2, 2.0f })
	{
		Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
		defer fonts.free();
		foreach (halign : (Align[]){ MIN, CENTER, MAX })
		{
			foreach (justify : (bool[]){ false, true })
			{
				@pool()
				{
					foreach (job : util::jobs())
					{
						job.halign = halign;
						job.justify = justify;

						GalleyCache whole_cache;
						GalleyCache split_cache;
						defer { whole_cache.free(); split_cache.free(); }
						Galley* whole = whole_cache.layout(&fonts, pixels_per_point, job, false);
						Galley* split = split_cache.layout(&fonts, pixels_per_point, job, true);

						// Rust compares `format!("{:#.1?}")` of both galleys: equal to 0.1 precision.
						util::assert_galleys_match(split, whole, pixels_per_point, job.text);
					}
				};
			}
		}
	}
}

fn void test_intrinsic_size()
{
	foreach (pixels_per_point : (float[]){ 1.0f, 1.3f, 2.0f, 0.867f })
	{
		Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
		defer fonts.free();
		foreach (max_width : (float[]){ 40.0f, 80.0f, 133.0f, 200.0f })
		{
			foreach (round_output_to_gui : (bool[]){ false, true })
			{
				@pool()
				{
					foreach (job : util::jobs())
					{
						job.wrap = text_wrapping::wrap_at_width(max_width);
						job.round_output_to_gui = round_output_to_gui;
						Galley* galley_wrapped = fonts.layout_uncached(tmem, pixels_per_point, job);

						job.wrap = text_wrapping::no_max_width();
						Galley* galley_unwrapped = fonts.layout_uncached(tmem, pixels_per_point, job);

						Vec2 intrinsic_size = galley_wrapped.intrinsic_size();
						Vec2 unwrapped_size = galley_unwrapped.size();

						// Rust compares `format!("{:.4?}")`:
						assert(util::fmt4(intrinsic_size) == util::fmt4(unwrapped_size),
							"Wrapped intrinsic size should almost match unwrapped size. %s vs %s, ppp %s, text %s, max_width %s, round %s",
							intrinsic_size, unwrapped_size, pixels_per_point, job.text, max_width, round_output_to_gui);
						assert(util::fmt4(galley_unwrapped.intrinsic_size()) == util::fmt4(galley_unwrapped.size()),
							"Unwrapped galley intrinsic size should exactly match its size. %s vs %s",
							galley_unwrapped.intrinsic_size(), galley_unwrapped.size());
					}
				};
			}
		}
	}
}

// ============================================================================
// text_layout.rs

fn void decorations_stay_in_a_row_with_a_tall_line_height()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	TextFormat plain = text_format::simple(font_id::monospace(14), color32::WHITE);
	plain.line_height = 40;
	Stroke stroke = { 1, color32::RED };

	TextFormat format = plain;
	format.background = color32::GRAY;
	format.underline = stroke;
	@pool()
	{
		Galley* galley = view.layout_job(layout_job::single_section(tmem, "code", format));
		Rangef row = galley.rect.y_range();
		Rangef painted = galley.mesh_bounds.y_range();
		assert(row.contains(painted.min) && row.contains(painted.max),
			"the background and the underline %s are outside the row %s", painted, row);

		format = plain;
		format.strikethrough = stroke;
		galley = view.layout_job(layout_job::single_section(tmem, "code", format));
		PlacedRow* r = &galley.rows[0];
		Rect strikethrough = rect::NOTHING;
		foreach (vertex : r.visuals.mesh.vertices.array_view()[r.visuals.glyph_vertex_range[1]..]) strikethrough.extend_with(vertex.pos);
		float strikethrough_y = strikethrough.center().y;
		assert(r.glyphs[0].font_rect().y_range().expand(0.5f).contains(strikethrough_y),
			"the strikethrough at %s is outside the font %s", strikethrough_y, r.glyphs[0].font_rect());
	};
}

<* Regression test for egui#8968: an indented first row that breaks normally must not shift a later unbreakable row left. *>
fn void indented_text_with_an_unbreakable_word_stays_inside_the_row()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	@pool()
	{
		DString text;
		text.init(tmem);
		text.append("Foo: ");
		for (int i = 0; i < 60; i++) text.append('o');
		LayoutJob job = layout_job::single_section(tmem, text.str_view(), text_format::simple(font_id::monospace(14), color32::WHITE));
		job.sections[0].leading_space = 40;
		job.wrap.max_width = 100;
		Galley* galley = view.layout_job(job);

		assert(1 < galley.rows.len(), "the long word should wrap onto its own row");
		foreach (&row : galley.rows)
		{
			float row_left = row.pos.x + (row.glyphs.len() > 0 ? row.glyphs[0].pos.x : 0.0f);
			assert(0.0f <= row_left, "row starts at %s, left of the galley", row_left);
		}
		assert(0.0f <= galley.rect.min.x, "%s", galley.rect);
	};
}

fn void background_stroke_is_painted_with_or_without_a_fill()
{
	TextFormat plain = text_format::simple(font_id::monospace(14), color32::WHITE);
	Stroke stroke = { 1, color32::RED };

	assert(util::background_vertex_count(plain) == 0);

	TextFormat outline_only = plain;
	outline_only.background_stroke = stroke;
	assert(0 < util::background_vertex_count(outline_only));

	TextFormat filled = plain;
	filled.background = color32::GRAY;
	filled.background_corner_radius = corner_radius::same(2);
	TextFormat filled_and_outlined = filled;
	filled_and_outlined.background_stroke = stroke;
	assert(util::background_vertex_count(filled) < util::background_vertex_count(filled_and_outlined));
}

fn void wrap_indent_moves_only_the_wrapped_rows()
{
	float wrap_width = 100;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = util::layout_with_wrap_indents(&fonts, { "- one two three four five six seven" }, { 12 }, wrap_width);

		assert(3 <= galley.rows.len(), "%s rows", galley.rows.len());
		assert(galley.rows[0].pos.x == 0.0f);
		foreach (&row : galley.rows.array_view()[1..])
		{
			assert(row.pos.x == 12.0f);
			assert(row.rect().max.x <= wrap_width, "%s overflows", row.rect());
		}
	};
}

fn void wrap_indent_comes_from_the_section_that_starts_the_paragraph()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = util::layout_with_wrap_indents(&fonts,
			{ "- one two three four five six seven\n", "- one two three four five six seven" }, { 12, 24 }, 100);

		sz second_paragraph = sz::max;
		foreach (i, &row : galley.rows)
		{
			if (row.ends_with_newline)
			{
				second_paragraph = i + 1;
				break;
			}
		}
		assert(second_paragraph != sz::max);
		assert(galley.rows[second_paragraph].pos.x == 0.0f);
		assert(galley.rows[second_paragraph + 1].pos.x == 24.0f);
	};
}

fn void wrap_indent_does_nothing_to_a_row_that_fits()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = util::layout_with_wrap_indents(&fonts, { "- one" }, { 12 }, 100);
		assert(galley.rows.len() == 1);
		assert(galley.rows[0].pos.x == 0.0f);
	};
}

<* Chinese closes a clause with full-width marks (，：；？！）), and those must never start a row. *>
fn void cjk_row_never_starts_with_full_width_closing_punctuation()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::empty()).with_missing_glyph_policy(TOFU);
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(2);
	FontId font_id = font_id::proportional(14);
	String text = "一二三，四五六：七八九？十一二！三四五）六七八";
	float one = view.layout_no_wrap("一", font_id, color32::WHITE).size().x;
	// Every width that fits a few glyphs, so some row would end just before each mark.
	for (int glyphs = 2; glyphs < 12; glyphs++)
	{
		float width = one * (float)glyphs + 0.5f * one;
		Galley* galley = view.layout(text, font_id, color32::WHITE, width);
		foreach (i, &placed : galley.rows)
		{
			if (i == 0 || placed.glyphs.len() == 0) continue;
			uint first = placed.glyphs[0].chr;
			assert(first != '，' && first != '：' && first != '？' && first != '！' && first != '）',
				"a row starts with U+%04X at %s glyphs wide", first, glyphs);
		}
	}
}

<* Glyphs from a fallback face must sit on the baseline of the primary face (Rust: cfg monochrome_emoji_fonts). *>
fn void glyphs_from_different_faces_share_one_baseline()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontId font_id = font_id::proportional(40);
	FontsView view = fonts.with_pixels_per_point(1);

	// The primary face alone decides the baseline, so latin-only text tells us the
	// y position that every other glyph in the same section has to share:
	Galley* latin = view.layout_no_wrap("Ag", font_id, color32::WHITE);
	float expected_y = latin.rows[0].glyphs[0].pos.y;

	Galley* galley = view.layout_no_wrap("Ag👋", font_id, color32::WHITE);
	Glyph[] glyphs = galley.rows[0].glyphs.array_view();
	// Without this the test would pass trivially if no fallback face was involved:
	bool any_fallback = false;
	foreach (g : glyphs) if (g.font_face_ascent != g.font_ascent) any_fallback = true;
	assert(any_fallback, "no glyph came from a fallback face with different metrics");
	foreach (g : glyphs)
	{
		assert(g.pos.y == expected_y, "U+%04X is not on the baseline of the primary face", g.chr);
	}
}

<* With no font at all we still need one glyph per character and rows with height. *>
fn void no_font_still_gives_one_glyph_per_char()
{
	Fonts fonts;
	Galley* galley = util::layout_without_fonts(&fonts, "ab c", TOFU);
	defer fonts.free();

	assert(galley.rows.len() == 1);
	Row* row = &galley.rows[0].row;
	assert(row.glyphs.len() == 4);
	assert(0.0f < row.height(), "row should have height");
	assert(0.0f < row.size.x, "row should have width");

	// Every character gets a tofu box, whitespace included:
	foreach (i, &glyph : row.glyphs)
	{
		assert(!glyph.uv_rect.is_nothing(), "glyph %s", i);
		assert(0.0f < glyph.advance_width, "glyph %s", i);
		assert((sz)galley.clamp_cursor(&&ccursor::new(i)).index == i);
		assert(math::is_finite(glyph.pos.x) && math::is_finite(glyph.pos.y), "glyph %s", i);
	}
	assert((sz)galley.clamp_cursor(&&ccursor::new(4)).index == 4);
	assert((sz)galley.end().index == 4);
}

fn void no_font_tofu_is_cached_across_layouts()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::empty());
	defer fonts.free();
	FontsView view = fonts.with_pixels_per_point(1);
	Galley* a = view.layout_no_wrap("a", font_id::proportional(14), color32::WHITE);
	Galley* b = view.layout_no_wrap("b", font_id::proportional(14), color32::WHITE);
	assert(a.rows[0].glyphs[0].uv_rect.min == b.rows[0].glyphs[0].uv_rect.min, "the same synthetic tofu box should be reused");
}

// SKIPPED: `missing_glyph_policy_panic_without_fonts` (#[should_panic]): MissingGlyphPolicy.PANIC calls `abort()`
// in C3 (src/epaint/text/fonts.c3 `Fonts.on_missing_glyph`), and the C3 test runner cannot expect a panic.
// SKIPPED: `missing_glyph_policy_panic_without_fonts_includes_whitespace` (#[should_panic]): same reason.

fn void no_font_newline_still_breaks_rows()
{
	Fonts fonts;
	Galley* galley = util::layout_without_fonts(&fonts, " \t\n ", TOFU);
	defer fonts.free();
	assert(galley.rows.len() == 2);
	assert(galley.rows[0].glyphs.len() == 2);
	assert(galley.rows[1].glyphs.len() == 1);
}

// SKIPPED: `missing_glyph_policy_panic_with_fonts` (#[should_panic]): same reason as above.

<* Fonts have no glyphs for control characters like `\t`; that is not a missing glyph. *>
fn void missing_glyph_policy_panic_ignores_tab_with_fonts()
{
	Fonts fonts = fonts::new(text_options::default_(), util::hack_only()).with_missing_glyph_policy(PANIC);
	defer fonts.free();
	Galley* galley = fonts.with_pixels_per_point(1).layout_no_wrap("a\tb", font_id::proportional(14), color32::WHITE);
	assert(galley.rows[0].glyphs.len() == 3);
}

fn void missing_glyph_policy_panic_is_satisfied_by_a_fallback_rasterizer()
{
	util::Recorder rec = { .result = WHITE };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), util::hack_only())
		.with_glyph_rasterizer(rec.rasterizer("test"))
		.with_missing_glyph_policy(PANIC);
	defer fonts.free();
	Galley* galley = fonts.with_pixels_per_point(1).layout_no_wrap("a😀", font_id::proportional(14), color32::WHITE);
	assert(galley.rows[0].glyphs.len() == 2);
}

fn void color_raster_glyph_is_not_tinted()
{
	util::Recorder rec = { .result = COLOR, .only = "한" };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("test"));
	defer fonts.free();

	Color32 half_alpha = color32::from_white_alpha(128);

	// Explicit text color:
	Color32[2] c = util::glyph_colors(&fonts, color32::BLUE, false, {});
	assert(c[0].same_as(color32::BLUE) && c[1].same_as(color32::WHITE), "%s", c);

	// Delayed text color, resolved by the tessellator (used by most widgets):
	c = util::glyph_colors(&fonts, color32::PLACEHOLDER, false, {});
	assert(c[0].same_as(color32::GREEN) && c[1].same_as(color32::WHITE), "%s", c);

	// Override, e.g. for disabled widgets. The alpha should still apply:
	c = util::glyph_colors(&fonts, color32::BLUE, true, color32::from_black_alpha(128));
	assert(c[0].same_as(color32::from_black_alpha(128)) && c[1].same_as(half_alpha), "%s", c);
}

fn void color_raster_glyph_keeps_color_in_atlas()
{
	util::Recorder rec = { .result = COLOR };
	defer rec.free();
	// The default transfer function discards color for regular (white) glyphs:
	TextOptions options = text_options::default_();
	options.color_transfer_function = font_color_transfer_function::TWO_COVERAGE_MINUS_COVERAGE_SQ;
	Fonts fonts = fonts::new(options, font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("test"));
	defer fonts.free();
	Galley* galley = fonts.with_pixels_per_point(1).layout_no_wrap("한", font_id::proportional(14), color32::WHITE);

	ushort[<2>] min = galley.rows[0].glyphs[0].uv_rect.min;
	@pool()
	{
		ColorImage image = fonts.image(tmem);
		assert(image.get(min[0], min[1]).same_as(color32::RED));
	};
}

fn void rasterized_sequence_keeps_one_glyph_per_char()
{
	util::Recorder rec = { .result = COLOR };
	defer rec.free();
	// No font has the emoji, so the rasterizer gets the whole cluster:
	Fonts fonts = fonts::new(text_options::default_(), util::hack_only()).with_glyph_rasterizer(rec.rasterizer("rec"));
	defer fonts.free();
	String family = "👨\u200D👩\u200D👧";
	@pool()
	{
		Galley* galley = util::layout_simple(&fonts, family);

		// One visible glyph for the whole cluster, plus zero-width continuation glyphs:
		util::GlyphSummary[] summary = util::glyph_summary(galley);
		assert(summary.len == epaint::char_count(family));
		assert(summary[0].chr == 0x1F468 && summary[0].is_color && summary[0].has_pixels);
		foreach (s : summary[1..]) assert(!s.has_pixels);
		assert(rec.clusters.len() == 1 && rec.clusters[0] == family && rec.families[0].eq(font_family::PROPORTIONAL));
	};
}

fn void raster_glyph_cache_is_keyed_by_family()
{
	util::Recorder rec = { .result = WHITE };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("rec"));
	defer fonts.free();

	@pool()
	{
		foreach (family : (FontFamily[]){ font_family::PROPORTIONAL, font_family::MONOSPACE })
		{
			fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "한", font_id::new(14, family), color32::WHITE, float::inf));
		}
	};

	assert(rec.clusters.len() == 2);
	assert(rec.clusters[0] == "한" && rec.families[0].eq(font_family::PROPORTIONAL));
	assert(rec.clusters[1] == "한" && rec.families[1].eq(font_family::MONOSPACE));
}

fn void raster_glyph_failure_is_cached_and_falls_back_to_replacement()
{
	util::Recorder rec = { .result = NONE };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("rec"));
	defer fonts.free();
	@pool()
	{
		LayoutJob job = layout_job::simple(tmem, "한", font_id::proportional(14), color32::WHITE, float::inf);

		Galley* galley = fonts.layout_uncached(tmem, 1, job);
		fonts.layout_uncached(tmem, 1, job);

		assert(rec.clusters.len() == 1, "Failures should be cached");
		Glyph* glyph = &galley.rows[0].glyphs[0];
		assert(glyph.chr == 0xD55C);
		assert(!glyph.uv_rect.is_nothing(), "Should render the `.notdef` glyph");
	};
}

fn void priority_rasterizer_overrides_installed_glyph()
{
	util::Recorder rec = { .result = COLOR, .only = "…", .priority = true };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("prio"));
	defer fonts.free();
	assert(fonts.has_glyph(font_id::proportional(14), '…'));

	@pool()
	{
		Galley* galley = util::layout_simple(&fonts, "a…b");
		util::GlyphSummary[] summary = util::glyph_summary(galley);
		assert(summary.len == 3);
		assert(summary[0] == { 'a', false, true });
		assert(summary[1] == { '…', true, true });
		assert(summary[2] == { 'b', false, true });
		assert(rec.clusters.len() == 3 && rec.clusters[0] == "a" && rec.clusters[1] == "…" && rec.clusters[2] == "b",
			"Asked about every cluster");
	};
}

fn void priority_rasterizer_miss_falls_through_to_font_before_fallback()
{
	util::Recorder prio = { .result = COLOR, .only = "never", .priority = true };
	util::Recorder fallback = { .result = COLOR };
	defer { prio.free(); fallback.free(); }
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_())
		.with_glyph_rasterizer(prio.rasterizer("prio"))
		.with_glyph_rasterizer(fallback.rasterizer("fallback"));
	defer fonts.free();

	@pool()
	{
		Galley* galley = util::layout_simple(&fonts, "a한");

		// 'a' comes from the font, '한' from the fallback:
		util::GlyphSummary[] summary = util::glyph_summary(galley);
		assert(summary.len == 2);
		assert(summary[0] == { 'a', false, true });
		assert(summary[1] == { 0xD55C, true, true });
		assert(prio.clusters.len() == 2);
		assert(fallback.clusters.len() == 1 && fallback.clusters[0] == "한" && fallback.families[0].eq(font_family::PROPORTIONAL),
			"The fallback should only see what the fonts lack");
	};
}

fn void rasterizers_are_asked_in_order_until_one_succeeds()
{
	util::Recorder first = { .result = NONE };
	util::Recorder second = { .result = WHITE };
	util::Recorder third = { .result = WHITE };
	defer { first.free(); second.free(); third.free(); }
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_())
		.with_glyph_rasterizer(first.rasterizer("first"))
		.with_glyph_rasterizer(second.rasterizer("second"))
		.with_glyph_rasterizer(third.rasterizer("third"));
	defer fonts.free();

	@pool()
	{
		Galley* galley = util::layout_simple(&fonts, "한");
		assert(!galley.rows[0].glyphs[0].uv_rect.is_nothing());
		assert(first.clusters.len() == 1);
		assert(second.clusters.len() == 1);
		assert(third.clusters.len() == 0, "The second one already succeeded");
	};
}

fn void priority_rasterizer_keeps_one_glyph_per_char()
{
	String family = "👨\u200D👩\u200D👧";
	util::Recorder rec = { .result = COLOR, .only = family, .priority = true };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("prio"));
	defer fonts.free();

	@pool()
	{
		Galley* galley = util::layout_simple(&fonts, family);
		util::GlyphSummary[] summary = util::glyph_summary(galley);
		assert(summary.len == epaint::char_count(family));
		assert(summary[0] == { 0x1F468, true, true });
		foreach (s : summary[1..]) assert(!s.has_pixels);
	};
}

fn void overflow_character_uses_priority_rasterizer()
{
	util::Recorder rec = { .result = COLOR, .only = "…", .priority = true };
	defer rec.free();
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rec.rasterizer("prio"));
	defer fonts.free();

	@pool()
	{
		LayoutJob job = layout_job::simple(tmem, "Hello wide world", font_id::proportional(14), color32::WHITE, float::inf);
		job.wrap = text_wrapping::truncate_at_width(40);
		Galley* galley = fonts.layout_uncached(tmem, 1, job);

		Glyph[] glyphs = galley.rows[0].glyphs.array_view();
		Glyph last = glyphs[^1];
		assert(last.chr == '…');
		assert(last.is_color, "Should come from the priority rasterizer");
		assert(!last.uv_rect.is_nothing());
	};
}

fn void test_zero_max_width()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		LayoutJob layout_job = layout_job::single_section(tmem, "W", text_format::DEFAULT);
		layout_job.wrap.max_width = 0;
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job);
		assert(galley.rows.len() == 1);
	};
}

fn void test_truncate_with_newline()
{
	// No matter where we wrap, we should be appending the newline character.
	float pixels_per_point = 1;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	TextFormat text_format = text_format::DEFAULT;
	text_format.font_id = font_id::monospace(12);

	@pool()
	{
		foreach (text : (String[]){ "Hello\nworld", "\nfoo" })
		{
			foreach (break_anywhere : (bool[]){ false, true })
			{
				foreach (max_width : (float[]){ 0, 5, 10, 20, float::inf })
				{
					LayoutJob layout_job = layout_job::single_section(tmem, text, text_format);
					layout_job.wrap.max_width = max_width;
					layout_job.wrap.max_rows = 1;
					layout_job.wrap.break_anywhere = break_anywhere;

					Galley* galley = fonts.layout_uncached(tmem, pixels_per_point, layout_job);

					assert(galley.elided);
					assert(galley.rows.len() == 1);
					String row_text = galley.rows[0].text(tmem);
					assert(row_text.ends_with("…"),
						"Expected row to end with `…`, got %s when line-breaking the text %s with max_width %s and break_anywhere %s.",
						row_text, text, max_width, break_anywhere);
				}
			}
		}

		LayoutJob layout_job = layout_job::single_section(tmem, "Hello\nworld", text_format);
		layout_job.wrap.max_width = 50;
		layout_job.wrap.max_rows = 1;
		layout_job.wrap.break_anywhere = false;

		Galley* galley = fonts.layout_uncached(tmem, pixels_per_point, layout_job);

		assert(galley.elided);
		assert(galley.rows.len() == 1);
		String row_text = galley.rows[0].text(tmem);
		assert(row_text == "Hello…", "%s", row_text);
	};
}

// No bundled font has CJK glyphs, so the line breaks depend on the width of the `.notdef` glyph of the primary font.
fn void test_cjk()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		LayoutJob layout_job = layout_job::single_section(tmem, "日本語とEnglishの混在した文章", text_format::DEFAULT);
		layout_job.wrap.max_width = 90;
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job);
		String rows = util::row_texts(galley);
		assert(rows == "日本語とEnglishの混|在した文章", "%s", rows);
	};
}

fn void test_pre_cjk()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		LayoutJob layout_job = layout_job::single_section(tmem, "日本語とEnglishの混在した文章", text_format::DEFAULT);
		layout_job.wrap.max_width = 110;
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job);
		String rows = util::row_texts(galley);
		assert(rows == "日本語とEnglishの混在した|文章", "%s", rows);
	};
}

fn void test_no_break_spaces()
{
	@pool()
	{
		String rows = util::no_break_row_texts("Sum: 123\u2009456\u2009789");
		assert(rows == "Sum: 123\u2009456\u2009|789", "%s", rows);
		foreach (no_break_space : (String[]){ "\u00A0", "\u2007", "\u202F" })
		{
			String number = string::tformat("123%s456%s789", no_break_space, no_break_space);
			rows = util::no_break_row_texts(string::tformat("Sum: %s", number));
			String expected = string::tformat("Sum: |%s", number);
			assert(rows == expected, "%s", rows);
		}
	};
}

fn void test_truncate_width()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		LayoutJob layout_job = layout_job::single_section(tmem, "# DNA\nMore text", text_format::DEFAULT);
		layout_job.wrap.max_width = float::inf;
		layout_job.wrap.max_rows = 1;
		layout_job.round_output_to_gui = false;
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job);
		assert(galley.elided);
		String rows = util::row_texts(galley);
		assert(rows == "# DNA…", "%s", rows);
		PlacedRow* row = &galley.rows[0];
		assert(row.pos == (Pos2){ 0, 0 });
		assert(row.rect().max.x == row.glyphs[^1].max_x());
	};
}

fn void test_truncate_with_pixels_per_point()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();

	foreach (pixels_per_point : (float[]){ 0.33f, 0.5f, 0.67f, 1.0f, 1.25f, 1.33f, 1.5f, 1.75f, 2.0f, 3.0f, 4.0f, 5.0f })
	{
		foreach (ch : "WAnti")
		{
			@pool()
			{
				float target_width = 50;
				char[20] text;
				text[..] = ch;

				LayoutJob job = layout_job::single_section(tmem, (String)text[..], text_format::DEFAULT);
				job.wrap.max_width = target_width;
				job.wrap.max_rows = 1;
				Galley* elided_galley = fonts.layout_uncached(tmem, pixels_per_point, job);
				assert(elided_galley.elided);

				DString test_text;
				test_text.init(tmem);
				for (sz i = 0; i < (sz)elided_galley.rows[0].char_count_excluding_newline(); i++) test_text.append(ch);
				test_text.append("…");
				Galley* test_galley = fonts.layout_uncached(tmem, pixels_per_point,
					layout_job::single_section(tmem, test_text.str_view(), text_format::DEFAULT));

				assert(elided_galley.size().x >= 0.0f);
				assert(elided_galley.size().x <= target_width, "ppp %s %c: %s", pixels_per_point, ch, elided_galley.size().x);
				assert(test_galley.size().x > target_width, "ppp %s %c: %s", pixels_per_point, ch, test_galley.size().x);
			};
		}
	}
}

fn void test_empty_row()
{
	float pixels_per_point = 1;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();

	FontId font_id = font_id::default_();
	float font_height = fonts.with_pixels_per_point(pixels_per_point).row_height(font_id); // Rust: family_metrics().row_height

	@pool()
	{
		LayoutJob job = layout_job::simple(tmem, "", font_id, color32::WHITE, float::inf);
		Galley* galley = fonts.layout_uncached(tmem, pixels_per_point, job);

		assert(galley.rows.len() == 1, "Expected one row");
		assert(galley.rows[0].glyphs.len() == 0, "Expected no glyphs in the empty row");
		assert(galley.size() == (Vec2){ 0, math::round(font_height) }, "Unexpected galley size %s", galley.size());
		assert(galley.intrinsic_size() == (Vec2){ 0, math::round(font_height) }, "Unexpected intrinsic size %s", galley.intrinsic_size());
	};
}

fn void test_end_with_newline()
{
	float pixels_per_point = 1;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();

	FontId font_id = font_id::default_();
	float font_height = fonts.with_pixels_per_point(pixels_per_point).row_height(font_id);

	@pool()
	{
		LayoutJob job = layout_job::simple(tmem, "Hi!\n", font_id, color32::WHITE, float::inf);
		Galley* galley = fonts.layout_uncached(tmem, pixels_per_point, job);

		assert(galley.rows.len() == 2, "Expected two rows");
		assert(galley.rows[1].glyphs.len() == 0, "Expected no glyphs in the empty row");
		Vec2 expected = { 17.0f, math::round(font_height) * 2.0f };
		assert(util::round_vec(galley.size()) == expected, "Unexpected galley size %s", galley.size());
		assert(util::round_vec(galley.intrinsic_size()) == expected, "Unexpected intrinsic size %s", galley.intrinsic_size());
	};
}

fn void test_valign_with_custom_line_height()
{
	float pixels_per_point = 1;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();

	FontId font_id = font_id::default_();
	float font_height = fonts.with_pixels_per_point(pixels_per_point).row_height(font_id);
	float extra_height = 20;
	float line_height = math::round(font_height + extra_height);
	float free_space = line_height - font_height;

	float[2] r = util::glyph_y(&fonts, { { 0, text_format::DEFAULT.valign } });
	float default_height = r[0];
	float baseline_y = r[1];
	assert(default_height == math::round(font_height));

	// A custom line height always centers the text, regardless of `valign` (including the default `valign`):
	foreach (valign : (Align[]){ text_format::DEFAULT.valign, MIN, CENTER, MAX })
	{
		r = util::glyph_y(&fonts, { { line_height, valign } });
		assert(r[0] == line_height, "Row should have the custom line height");
		assert(math::abs(r[1] - baseline_y - 0.5f * free_space) <= 1.0f,
			"%s: text should be centered in the line: baseline_y=%s, y=%s, free_space=%s", valign, baseline_y, r[1], free_space);
	}

	// `valign` still governs how a section without a custom line height is placed within a taller row:
	util::LineSpec tall = { line_height, CENTER };
	float top = util::glyph_y(&fonts, { tall, { 0, MIN } })[1];
	float center = util::glyph_y(&fonts, { tall, { 0, CENTER } })[1];
	float bottom = util::glyph_y(&fonts, { tall, { 0, MAX } })[1];
	assert(math::abs(top - baseline_y) <= 1.0f, "top=%s", top);
	assert(math::abs(center - top - 0.5f * free_space) <= 1.0f, "top=%s, center=%s, free_space=%s", top, center, free_space);
	assert(math::abs(bottom - top - free_space) <= 1.0f, "top=%s, bottom=%s, free_space=%s", top, bottom, free_space);
}

fn void test_combining_diacritics()
{
	// ɔ̃ = U+0254 (LATIN SMALL LETTER OPEN O) + U+0303 (COMBINING TILDE)
	// The combining tilde should NOT produce a separate advance.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley_combined = fonts.layout_uncached(tmem, 1,
			layout_job::simple(tmem, "ɔ\u0303", font_id::proportional(14), color32::WHITE, float::inf));
		Galley* galley_base = fonts.layout_uncached(tmem, 1,
			layout_job::simple(tmem, "ɔ", font_id::proportional(14), color32::WHITE, float::inf));

		float width_combined = galley_combined.size().x;
		float width_base = galley_base.size().x;
		assert(math::abs(width_combined - width_base) < 2.0f,
			"Combining diacritic should not add significant width. Base width: %s, Combined width: %s", width_base, width_combined);

		assert(galley_combined.rows[0].glyphs.len() > 0, "Expected at least 1 glyph");
	};
}

fn void test_shaping_basic_latin()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "Hello", font_id::proportional(14), color32::WHITE, float::inf));
		assert(galley.rows.len() == 1);
		assert(galley.rows[0].glyphs.len() == 5);
		assert(galley.size().x > 0.0f);
	};
}

fn void test_shaping_empty_string()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "", font_id::proportional(14), color32::WHITE, float::inf));
		assert(galley.rows.len() == 1);
		assert(galley.rows[0].glyphs.len() == 0);
	};
}

fn void test_shaping_multiple_newlines()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "A\n\nB", font_id::proportional(14), color32::WHITE, float::inf));
		assert(galley.rows.len() == 3, "Expected 3 rows for 'A\\n\\nB'");
		assert(galley.rows[0].glyphs.len() == 1); // "A"
		assert(galley.rows[1].glyphs.len() == 0); // empty line
		assert(galley.rows[2].glyphs.len() == 1); // "B"
	};
}

fn void test_shaping_mixed_font_fallback()
{
	// Text with both Latin and emoji should work, even though they use different font faces.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "Hi 🎉 bye", font_id::proportional(14), color32::WHITE, float::inf));
		assert(galley.rows.len() == 1);
		// "Hi " (3) + "🎉" (1) + " bye" (4) = at least 8 glyphs
		assert(galley.rows[0].glyphs.len() >= 8, "Expected >= 8 glyphs, got %s", galley.rows[0].glyphs.len());
	};
}

fn void test_gpos_kerning()
{
	// GPOS kerning: pairs like "AV", "VA", "AT" should be tighter than the sum of individual character widths.
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontId font_id = font_id::proportional(14);

	foreach (pair : (String[]){ "AV", "VA", "AT" })
	{
		float pair_w = util::measure_text(&fonts, pair, font_id, 1);
		float w1 = util::measure_text(&fonts, pair[0:1], font_id, 1);
		float w2 = util::measure_text(&fonts, pair[1:1], font_id, 1);
		float sum = w1 + w2;
		float kern_adjustment = sum - pair_w;
		assert(kern_adjustment > 0.5f,
			"GPOS kerning for '%s': expected pair to be noticeably tighter than sum of individuals. pair_width=%s, sum=%s, kern_adjustment=%s",
			pair, pair_w, sum, kern_adjustment);
	}
}

<* Regression test for egui#8087: multi-codepoint grapheme clusters must produce exactly as many glyphs as characters. *>
fn void test_grapheme_cluster_glyph_count()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontId font_id = font_id::default_();

	String[5] texts = {
		"\U0001F1EF\U0001F1F5",       // 🇯🇵 Flag emoji: two Regional Indicator codepoints -> one visual glyph
		"A\U0001F1EB\U0001F1F7B",     // A🇫🇷B
		"e\u0301",              // é as decomposed
		"o\u0302\u0323",        // ộ
		"Hello",                // Plain ASCII (sanity check)
	};
	sz[5] expected = { 2, 4, 2, 3, 5 };

	@pool()
	{
		foreach (i, text : texts)
		{
			sz expected_chars = expected[i];
			Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, text, font_id, color32::WHITE, float::inf));

			sz total_glyphs = 0;
			foreach (&r : galley.rows) total_glyphs += r.glyphs.len();
			assert(total_glyphs == expected_chars, "Glyph count mismatch for %s: expected %s glyphs, got %s", text, expected_chars, total_glyphs);

			// Verify that Row::text() reconstructs the input text.
			DString row_text;
			row_text.init(tmem);
			foreach (&r : galley.rows) row_text.append(r.text(tmem));
			assert(row_text.str_view() == text, "Row::text() mismatch for %s", text);

			// Verify cursor round-trip: end cursor index == char count.
			assert((sz)galley.end().index == expected_chars, "Galley::end().index mismatch for %s", text);
		}
	};
}

<* Cursor positioning round-trips for text containing multi-codepoint grapheme clusters (egui#8087). *>
fn void test_grapheme_cluster_cursor_roundtrip()
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	FontId font_id = font_id::default_();

	// "A" + flag emoji (2 codepoints) + "B" = 4 chars
	String text = "A\U0001F1EF\U0001F1F5B";
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, text, font_id, color32::WHITE, float::inf));

		// Walking through every cursor index should produce valid positions.
		for (sz i = 0; i <= (sz)galley.end().index; i++)
		{
			CCursor cursor = { (CharIndex)i, false };
			Rect rect = galley.pos_from_cursor(cursor);
			assert(rect.is_finite(), "pos_from_cursor returned non-finite rect for index %s", i);

			// Round-trip: position -> cursor -> position should be stable.
			CCursor cursor2 = galley.cursor_from_pos(rect.center());
			Rect rect2 = galley.pos_from_cursor(cursor2);
			assert(math::abs(rect.min.x - rect2.min.x) < 1.0f,
				"Cursor round-trip unstable at index %s: first=%s, second=%s, cursor2.index=%s", i, rect.min.x, rect2.min.x, cursor2.index);
		}
	};
}

// ============================================================================
// Helpers (not tests).

module epaint_text_test::util;
import epaint, emath, ecolor, std::math @norecurse, std::collections::list, std::io;

// epaint_default_fonts::special_emojis
const uint OS_APPLE = 0xF8FF;
const uint OS_WINDOWS = 0xE61F;
const uint OS_ANDROID = 0xE618;
const uint GIT = 0xE625;
const uint GITHUB = 0xE624;

const uint SCHWA = 0x018F;  // in Ubuntu-Light, not in Hack
const uint HANGUL = 0xD55C; // in no bundled font
const String DISCOVERED_FONT = "discovered:Ubuntu-Light";

<* Only `Hack`, which has no emoji (Rust: `hack_only`). Both families use it. *>
fn FontDefinitions hack_only()
{
	FontDefinitions definitions = font_definitions::empty();
	definitions.font_data.insert("Hack", font_data::from_static(epaint::FONT_HACK));
	definitions.families.insert(font_family::PROPORTIONAL, { "Hack" });
	definitions.families.insert(font_family::MONOSPACE, { "Hack" });
	return definitions;
}

// ---- font providers

<* A provider that records its requests, and provides Ubuntu-Light for everything if `provide` (Rust: `recording_provider`). *>
struct RecordingProvider (FontProvider)
{
	List{uint} chars;
	List{FontFamilyKind} families;
	bool provide;
}

fn void RecordingProvider.free(&self)
{
	self.chars.free();
	self.families.free();
}

fn FontInsert? RecordingProvider.font_for(&self, FallbackRequest* request) @dynamic
{
	if (!self.chars.allocator) self.chars.init(mem);
	if (!self.families.allocator) self.families.init(mem);
	sz len;
	self.chars.push(epaint::decode_utf8(request.cluster, 0, &len));
	self.families.push(request.family.kind);
	if (!self.provide) return epaint::NO_FONT~;
	return font_insert::new(DISCOVERED_FONT, font_data::from_static(epaint::FONT_UBUNTU_LIGHT), { { request.family, LOWEST } });
}

fn RasterizedGlyph? color_rasterizer(GlyphRasterizerRequest* request, void* user) => color_raster_glyph();

<* Rust: `fonts_with(provider, rasterizer)`. *>
fn Fonts fonts_with(RecordingProvider* provider, bool rasterizer)
{
	Fonts fonts = fonts::new(text_options::default_(), hack_only()).with_font_providers({ provider });
	GlyphRasterizer[] rasterizers = rasterizer ? { glyph_rasterizer::new("test color_rasterizer", &color_rasterizer) } : {};
	fonts.set_glyph_rasterizers(rasterizers);
	return fonts;
}

<* The first glyph of `c` laid out on its own (Rust: `first_glyph`). *>
fn Glyph first_glyph(Fonts* fonts, uint c)
{
	char[4] buf;
	String s = encode(c, &buf);
	Galley* galley = fonts.with_pixels_per_point(1).layout_no_wrap(s, font_id::proportional(14), color32::WHITE);
	return galley.rows[0].glyphs[0];
}

fn String encode(uint c, char[4]* buf)
{
	DString s;
	@pool()
	{
		s.tinit();
		s.append_char32(c);
		String t = s.str_view();
		(*buf)[:t.len] = t[..];
		return (String)(*buf)[:t.len];
	};
}

// ---- glyph rasterizers

enum RasterResult : char
{
	NONE,
	WHITE,
	COLOR,
}

<*
 A rasterizer that records the requests it gets and returns a fixed glyph (Rust: `recording_rasterizer`).
 If `only` is set it only answers for that cluster (Rust: `priority_rasterizer_for` / `.then(..)`).
*>
struct Recorder
{
	RasterResult result;
	String only;
	bool priority;
	List{String} clusters;
	List{FontFamily} families;
}

fn void Recorder.free(&self)
{
	foreach (c : self.clusters) c.free(mem);
	self.clusters.free();
	self.families.free();
}

fn GlyphRasterizer Recorder.rasterizer(&self, String key)
{
	GlyphRasterizer r = glyph_rasterizer::new(key, &record, self);
	return self.priority ? r.with_priority(HIGHEST) : r;
}

fn RasterizedGlyph? record(GlyphRasterizerRequest* request, void* user)
{
	Recorder* self = user;
	if (!self.clusters.allocator) self.clusters.init(mem);
	if (!self.families.allocator) self.families.init(mem);
	self.clusters.push(request.cluster.copy(mem));
	self.families.push(request.family);
	if (self.only.len && request.cluster != self.only) return epaint::NOT_RASTERIZED~;
	switch (self.result)
	{
		case NONE: return epaint::NOT_RASTERIZED~;
		case WHITE: return white_raster_glyph();
		case COLOR: return color_raster_glyph();
	}
}

fn RasterizedGlyph white_raster_glyph()
{
	Color32[] px = alloc::new_array(tmem, Color32, 1);
	px[0] = color32::WHITE;
	return { { color_image::new({ 1, 1 }, px), { 0, 0 }, false }, 10 };
}

fn RasterizedGlyph color_raster_glyph()
{
	Color32[] px = alloc::new_array(tmem, Color32, 1);
	px[0] = color32::RED;
	return { { color_image::new({ 1, 1 }, px), { 0, 0 }, true }, 10 };
}

<* `(chr, is_color, has_pixels)` of a glyph (Rust: the tuple of `glyph_summary`). *>
struct GlyphSummary
{
	uint chr;
	bool is_color;
	bool has_pixels;
}

fn bool GlyphSummary.eq(self, GlyphSummary o) @operator(==)
	=> self.chr == o.chr && self.is_color == o.is_color && self.has_pixels == o.has_pixels;

<* Rust: `glyph_summary`. Allocated with tmem. *>
fn GlyphSummary[] glyph_summary(Galley* galley)
{
	List{GlyphSummary} out;
	out.init(tmem);
	foreach (&row : galley.rows)
	{
		foreach (&g : row.glyphs) out.push({ g.chr, g.is_color, !g.uv_rect.is_nothing() });
	}
	return out.array_view();
}

<* Rust: `layout_simple`: uncached, proportional 14, no wrap. Allocated with tmem. *>
fn Galley* layout_simple(Fonts* fonts, String text)
	=> fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, text, font_id::proportional(14), color32::WHITE, float::inf));

<* Tessellated vertex colors of the glyphs 'a' (normal) and '한' (color) (Rust: the `glyph_colors` closure). *>
fn Color32[2] glyph_colors(Fonts* fonts, Color32 text_color, bool has_override, Color32 override_text_color)
{
	@pool()
	{
		Galley* galley = fonts.layout_uncached(tmem, 1, layout_job::simple(tmem, "a한", font_id::proportional(14), text_color, float::inf));
		Row* row = &galley.rows[0].row;
		assert(!row.glyphs[0].is_color);
		assert(row.glyphs[1].is_color);
		uint[2] first_vertices = { row.glyphs[0].first_vertex, row.glyphs[1].first_vertex };

		TextShape text_shape = text_shape::new({ 0, 0 }, galley, color32::GREEN);
		if (has_override) text_shape = text_shape.with_override_text_color(override_text_color);
		Mesh mesh = mesh::new(tmem);
		Tessellator tess = tessellator::new(tmem, 1.0f, epaint::TESSELLATION_OPTIONS_DEFAULT, { 1024, 1024 });
		tess.tessellate_text(&text_shape, &mesh);
		return { mesh.vertices[first_vertices[0]].color, mesh.vertices[first_vertices[1]].color };
	};
}

// ---- layout helpers

<* Rust: `layout_without_fonts`. `fonts` receives the Fonts, which owns the returned galley. *>
fn Galley* layout_without_fonts(Fonts* fonts, String text, MissingGlyphPolicy policy)
{
	*fonts = fonts::new(text_options::default_(), font_definitions::empty()).with_missing_glyph_policy(policy);
	return fonts.with_pixels_per_point(2).layout_no_wrap(text, font_id::proportional(14), color32::WHITE);
}

<* The number of vertices painted behind the glyphs of a one-row `format` galley (Rust: `background_vertex_count`). *>
fn sz background_vertex_count(TextFormat format)
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	@pool()
	{
		Galley* galley = fonts.with_pixels_per_point(1).layout_job(layout_job::single_section(tmem, "code", format));
		return galley.rows[0].visuals.glyph_vertex_range[0];
	};
}

<* Lay out `texts`, each its own section with the given wrap indent, wrapped at `wrap_width` (Rust: `layout_with_wrap_indents`). *>
fn Galley* layout_with_wrap_indents(Fonts* fonts, String[] texts, float[] wrap_indents, float wrap_width)
{
	LayoutJob job;
	job.init(tmem);
	foreach (i, text : texts)
	{
		sz start = job.text.len;
		job.text = job.text.len ? job.text.concat(tmem, text) : text;
		LayoutSection section = layout_section::new({ (ByteIndex)start, (ByteIndex)job.text.len },
			text_format::simple(font_id::proportional(14), color32::WHITE));
		section.wrap_indent = wrap_indents[i];
		job.sections.push(section);
	}
	job.wrap.max_width = wrap_width;
	return fonts.with_pixels_per_point(1).layout_job(job);
}

<* The rows' texts joined with `|`, allocated with tmem. *>
fn String row_texts(Galley* galley)
{
	DString s;
	s.init(tmem);
	foreach (i, &row : galley.rows)
	{
		if (i) s.append("|");
		s.append(row.text(tmem));
	}
	return s.str_view();
}

<* Rust: the `row_texts` closure of `test_no_break_spaces`. *>
fn String no_break_row_texts(String text)
{
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_());
	defer fonts.free();
	LayoutJob layout_job = layout_job::single_section(tmem, text, text_format::DEFAULT);
	layout_job.wrap.max_width = 90;
	return row_texts(fonts.layout_uncached(tmem, 1, layout_job));
}

<* A `(line_height, valign)` section of `glyph_y` (line_height 0 = None). *>
struct LineSpec
{
	float line_height;
	Align valign;
}

<* Row height, and y-position of the last glyph (in the last section) (Rust: the `glyph_y` closure). *>
fn float[2] glyph_y(Fonts* fonts, LineSpec[] sections)
{
	@pool()
	{
		LayoutJob job;
		job.init(tmem);
		foreach (s : sections)
		{
			TextFormat format = text_format::DEFAULT;
			format.font_id = font_id::default_();
			format.line_height = s.line_height;
			format.valign = s.valign;
			job.append("Hello", 0, format);
		}
		Galley* galley = fonts.layout_uncached(tmem, 1, job);
		assert(galley.rows.len() == 1);
		return { galley.size().y, galley.rows[0].glyphs[^1].pos.y };
	};
}

<* Width of `text` laid out on its own (Rust: `measure_text().0`). *>
fn float measure_text(Fonts* fonts, String text, FontId font_id, float pixels_per_point)
{
	@pool()
	{
		return fonts.layout_uncached(tmem, pixels_per_point, layout_job::simple(tmem, text, font_id, color32::WHITE, float::inf)).size().x;
	};
}

fn Vec2 round_vec(Vec2 v) => { math::round(v.x), math::round(v.y) };

<* Rust's `format!("{:.4?}", vec2)`, allocated with tmem. *>
fn String fmt4(Vec2 v) => string::tformat("[%.4f %.4f]", v.x, v.y);

// ---- galley_cache.rs `jobs()`

<* Rust: `galley_cache::tests::jobs`. Allocated with tmem. *>
fn LayoutJob[] jobs()
{
	List{LayoutJob} out;
	out.init(tmem);
	out.push(layout_job::simple(tmem, "", font_id::new(14, font_family::MONOSPACE), color32::WHITE, float::inf));
	out.push(layout_job::simple(tmem, "ends with newlines\n\n", font_id::new(14, font_family::MONOSPACE), color32::WHITE, float::inf));
	out.push(layout_job::simple(tmem, "Simple test.", font_id::new(14, font_family::MONOSPACE), color32::WHITE, float::inf));
	{
		LayoutJob job = layout_job::simple(tmem, "hi", font_id::default_(), color32::WHITE, float::inf);
		job.append("\n", 0, text_format::DEFAULT);
		job.append("\n", 0, text_format::DEFAULT);
		job.append("world", 0, text_format::DEFAULT);
		job.wrap.max_rows = 2;
		out.push(job);
	}
	{
		LayoutJob job = layout_job::simple(tmem, "Test text with a lot of words\n and a newline.", font_id::new(14, font_family::MONOSPACE), color32::WHITE, 40);
		job.first_row_min_height = 30;
		out.push(job);
	}
	out.push(layout_job::simple(tmem, "This some text that may be long.\nDet kanske också finns lite ÅÄÖ här.",
		font_id::new(14, font_family::PROPORTIONAL), color32::WHITE, 50));
	{
		LayoutJob job;
		job.init(tmem);
		job.first_row_min_height = 20;
		TextFormat f1 = text_format::DEFAULT;
		f1.font_id = font_id::new(15, font_family::MONOSPACE);
		f1.underline = { 1, color32::RED };
		f1.strikethrough = { 1, color32::GREEN };
		job.append("1st paragraph has underline and strikethrough, and has some non-ASCII characters:\n ÅÄÖ.", 0, f1);
		TextFormat f2 = text_format::DEFAULT;
		f2.font_id = font_id::new(14, font_family::PROPORTIONAL);
		job.append("2nd paragraph has some leading space.\n", 16, f2);
		TextFormat f3 = text_format::DEFAULT;
		f3.font_id = font_id::new(10, font_family::PROPORTIONAL);
		f3.italics = true;
		job.append("3rd paragraph is kind of boring, but has italics.\nAnd a newline", 0, f3);
		out.push(job);
	}
	{
		// Regression test for egui#7378
		LayoutJob job;
		job.init(tmem);
		job.append("\n", 0, text_format::DEFAULT);
		job.append("", 0, text_format::DEFAULT);
		out.push(job);
	}
	return out.array_view();
}

<* |a - b| small enough that both print the same with one decimal (Rust compares `{:#.1?}`). *>
fn bool close1(float a, float b) => a == b || math::abs(a - b) <= 0.05f + 1e-4f || (math::is_nan(a) && math::is_nan(b));

fn bool close_rect(Rect a, Rect b) => close1(a.min.x, b.min.x) && close1(a.min.y, b.min.y) && close1(a.max.x, b.max.x) && close1(a.max.y, b.max.y);

<* Compare two galleys like Rust's `{:#.1?}` debug output (everything, to 0.1 precision). *>
fn void assert_galleys_match(Galley* split, Galley* whole, float ppp, String text)
{
	assert(split.rows.len() == whole.rows.len(), "row count %s vs %s (ppp %s, text '%s')", split.rows.len(), whole.rows.len(), ppp, text);
	assert(split.elided == whole.elided, "elided (ppp %s, text '%s')", ppp, text);
	assert(close_rect(split.rect, whole.rect), "rect %s vs %s (ppp %s, text '%s')", split.rect, whole.rect, ppp, text);
	assert(close_rect(split.mesh_bounds, whole.mesh_bounds), "mesh_bounds %s vs %s (ppp %s, text '%s')", split.mesh_bounds, whole.mesh_bounds, ppp, text);
	assert(split.num_vertices == whole.num_vertices && split.num_indices == whole.num_indices, "num_vertices (ppp %s, text '%s')", ppp, text);
	assert(close1(split.intrinsic_size_.x, whole.intrinsic_size_.x) && close1(split.intrinsic_size_.y, whole.intrinsic_size_.y),
		"intrinsic_size %s vs %s (ppp %s, text '%s')", split.intrinsic_size_, whole.intrinsic_size_, ppp, text);
	foreach (i, &a : split.rows)
	{
		PlacedRow* b = &whole.rows[i];
		assert(close1(a.pos.x, b.pos.x) && close1(a.pos.y, b.pos.y), "row %s pos %s vs %s (ppp %s, text '%s')", i, a.pos, b.pos, ppp, text);
		assert(close1(a.size.x, b.size.x) && close1(a.size.y, b.size.y), "row %s size %s vs %s (ppp %s, text '%s')", i, a.size, b.size, ppp, text);
		assert(a.ends_with_newline == b.ends_with_newline, "row %s ends_with_newline (ppp %s, text '%s')", i, ppp, text);
		assert(a.section_index_at_start == b.section_index_at_start, "row %s section_index_at_start", i);
		assert(a.glyphs.len() == b.glyphs.len(), "row %s glyph count (ppp %s, text '%s')", i, ppp, text);
		foreach (j, &ga : a.glyphs)
		{
			Glyph* gb = &b.glyphs[j];
			assert(ga.chr == gb.chr && close1(ga.pos.x, gb.pos.x) && close1(ga.pos.y, gb.pos.y)
				&& close1(ga.advance_width, gb.advance_width) && close1(ga.line_height, gb.line_height)
				&& close1(ga.font_ascent, gb.font_ascent) && close1(ga.font_height, gb.font_height)
				&& ga.uv_rect.min == gb.uv_rect.min && ga.uv_rect.max == gb.uv_rect.max && ga.is_color == gb.is_color
				&& ga.first_vertex == gb.first_vertex && ga.section_index == gb.section_index,
				"row %s glyph %s differs: pos %s vs %s (ppp %s, text '%s')", i, j, ga.pos, gb.pos, ppp, text);
		}
		RowVisuals* va = &a.visuals;
		RowVisuals* vb = &b.visuals;
		assert(close_rect(va.mesh_bounds, vb.mesh_bounds), "row %s mesh_bounds", i);
		assert(va.glyph_index_start == vb.glyph_index_start && va.glyph_vertex_range == vb.glyph_vertex_range, "row %s glyph ranges", i);
		assert(va.mesh.vertices.len() == vb.mesh.vertices.len() && va.mesh.indices.len() == vb.mesh.indices.len(), "row %s mesh size", i);
		foreach (k, v : va.mesh.vertices)
		{
			Vertex w = vb.mesh.vertices[k];
			assert(close1(v.pos.x, w.pos.x) && close1(v.pos.y, w.pos.y) && close1(v.uv.x, w.uv.x) && close1(v.uv.y, w.uv.y)
				&& v.color.same_as(w.color), "row %s vertex %s: %s vs %s (ppp %s, text '%s')", i, k, v.pos, w.pos, ppp, text);
		}
		foreach (k, idx : va.mesh.indices) assert(idx == vb.mesh.indices[k], "row %s index %s", i, k);
	}
}

// ---- font_face.rs: a tiny TrueType font whose only glyph, `A`, has a square outline plus a
// 1-bit `EBDT` bitmap strike at 8 ppem (built with fontTools, bitmap format 1).
const char[*] EBDT_MASK_FONT = {
	0x00, 0x01, 0x00, 0x00, 0x00, 0x0c, 0x00, 0x80, 0x00, 0x03, 0x00, 0x40, 0x45, 0x42, 0x44, 0x54,
	0x91, 0x8b, 0x04, 0x09, 0x00, 0x00, 0x02, 0xa0, 0x00, 0x00, 0x00, 0x11, 0x45, 0x42, 0x4c, 0x43,
	0x18, 0x0b, 0x11, 0x6f, 0x00, 0x00, 0x02, 0xb4, 0x00, 0x00, 0x00, 0x50, 0x4f, 0x53, 0x2f, 0x32,
	0x41, 0x38, 0x41, 0xdd, 0x00, 0x00, 0x01, 0x48, 0x00, 0x00, 0x00, 0x60, 0x63, 0x6d, 0x61, 0x70,
	0x00, 0x0c, 0x00, 0x94, 0x00, 0x00, 0x01, 0xb0, 0x00, 0x00, 0x00, 0x34, 0x67, 0x6c, 0x79, 0x66,
	0x5b, 0xd1, 0x56, 0xce, 0x00, 0x00, 0x01, 0xec, 0x00, 0x00, 0x00, 0x1a, 0x68, 0x65, 0x61, 0x64,
	0x30, 0x4a, 0x03, 0xce, 0x00, 0x00, 0x00, 0xcc, 0x00, 0x00, 0x00, 0x36, 0x68, 0x68, 0x65, 0x61,
	0x05, 0xde, 0x02, 0x5b, 0x00, 0x00, 0x01, 0x04, 0x00, 0x00, 0x00, 0x24, 0x68, 0x6d, 0x74, 0x78,
	0x04, 0xb0, 0x00, 0x64, 0x00, 0x00, 0x01, 0xa8, 0x00, 0x00, 0x00, 0x08, 0x6c, 0x6f, 0x63, 0x61,
	0x00, 0x0d, 0x00, 0x00, 0x00, 0x00, 0x01, 0xe4, 0x00, 0x00, 0x00, 0x06, 0x6d, 0x61, 0x78, 0x70,
	0x00, 0x04, 0x00, 0x06, 0x00, 0x00, 0x01, 0x28, 0x00, 0x00, 0x00, 0x20, 0x6e, 0x61, 0x6d, 0x65,
	0xdb, 0x55, 0x75, 0x45, 0x00, 0x00, 0x02, 0x08, 0x00, 0x00, 0x00, 0x6f, 0x70, 0x6f, 0x73, 0x74,
	0x00, 0x28, 0x00, 0x00, 0x00, 0x00, 0x02, 0x78, 0x00, 0x00, 0x00, 0x26, 0x00, 0x01, 0x00, 0x00,
	0x00, 0x01, 0x00, 0x00, 0x60, 0xed, 0xaf, 0xee, 0x5f, 0x0f, 0x3c, 0xf5, 0x00, 0x03, 0x03, 0xe8,
	0x00, 0x00, 0x00, 0x00, 0xe7, 0x3b, 0xe0, 0x19, 0x00, 0x00, 0x00, 0x00, 0xe7, 0x3b, 0xe0, 0x19,
	0x00, 0x64, 0x00, 0x00, 0x02, 0x58, 0x02, 0xbc, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x03, 0x20, 0xff, 0x38, 0x00, 0x00, 0x02, 0xbc,
	0x00, 0x64, 0x00, 0x64, 0x02, 0x58, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x04,
	0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x02, 0x58, 0x01, 0x90, 0x00, 0x05,
	0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x3f, 0x3f, 0x3f, 0x3f, 0x00, 0x00, 0x00, 0x41, 0x00, 0x41, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x01, 0xf4, 0x00, 0x00, 0x02, 0xbc, 0x00, 0x64,
	0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x14, 0x00, 0x03, 0x00, 0x01,
	0x00, 0x00, 0x00, 0x14, 0x00, 0x04, 0x00, 0x20, 0x00, 0x00, 0x00, 0x04, 0x00, 0x04, 0x00, 0x01,
	0x00, 0x00, 0x00, 0x41, 0xff, 0xff, 0x00, 0x00, 0x00, 0x41, 0xff, 0xff, 0xff, 0xc0, 0x00, 0x01,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0d, 0x00, 0x00, 0x00, 0x01, 0x00, 0x64,
	0x00, 0x00, 0x02, 0x58, 0x02, 0xbc, 0x00, 0x03, 0x00, 0x00, 0x33, 0x11, 0x21, 0x11, 0x64, 0x01,
	0xf4, 0x02, 0xbc, 0xfd, 0x44, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x36, 0x00, 0x01,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x02, 0x00, 0x07, 0x00, 0x0c, 0x00, 0x03, 0x00, 0x01, 0x04, 0x09, 0x00, 0x01, 0x00, 0x18,
	0x00, 0x13, 0x00, 0x03, 0x00, 0x01, 0x04, 0x09, 0x00, 0x02, 0x00, 0x0e, 0x00, 0x2b, 0x45, 0x62,
	0x64, 0x74, 0x4d, 0x61, 0x73, 0x6b, 0x54, 0x65, 0x73, 0x74, 0x52, 0x65, 0x67, 0x75, 0x6c, 0x61,
	0x72, 0x00, 0x45, 0x00, 0x62, 0x00, 0x64, 0x00, 0x74, 0x00, 0x4d, 0x00, 0x61, 0x00, 0x73, 0x00,
	0x6b, 0x00, 0x54, 0x00, 0x65, 0x00, 0x73, 0x00, 0x74, 0x00, 0x52, 0x00, 0x65, 0x00, 0x67, 0x00,
	0x75, 0x00, 0x6c, 0x00, 0x61, 0x00, 0x72, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x24, 0x00, 0x00,
	0x00, 0x02, 0x00, 0x00, 0x08, 0x08, 0x01, 0x07, 0x08, 0xff, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81,
	0xff, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x38,
	0x00, 0x00, 0x00, 0x18, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x07, 0xff, 0x08, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0xff, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x08, 0x08, 0x01, 0x01, 0x00, 0x01, 0x00, 0x01,
	0x00, 0x00, 0x00, 0x08, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x0d,
};

// ---------------------------------------------------------------------------
// Allocator ownership: owners allocate only from the allocator they are given and free all of it.

module epaint_text_test::allocators;
import epaint, emath, ecolor, std::core::mem::allocators;

fn void layout_job_append_then_free_releases_the_text() @test
{
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	LayoutJob job;
	job.init(&t);
	TextFormat format = text_format::simple(font_id::proportional(14.0f), color32::WHITE);
	job.append("Hello ", 0.0f, format);
	job.append("big ", 0.0f, format);
	job.append("world", 4.0f, format);
	assert(job.text == "Hello big world" && job.sections.len() == 2);
	assert(job.owns_text);
	// Only the current text buffer and the section list are live: older buffers were released on growth.
	assert(t.allocation_count() == 2, "live allocations: %d", t.allocation_count());
	job.clear();
	job.append("again", 0.0f, format);
	assert(job.text == "again");
	job.free();
	assert(!t.has_leaks(), "LayoutJob leaked %d allocations", t.allocation_count());
}

fn void layout_job_borrowed_text_is_not_freed() @test
{
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	String text = "borrowed";
	LayoutJob job = layout_job::simple(&t, text, font_id::proportional(14.0f), color32::WHITE, float::inf);
	assert(!job.owns_text && job.text.ptr == text.ptr);
	LayoutJob copy = job.clone(&t);
	assert(copy.owns_text && copy.text == "borrowed" && copy.text.ptr != text.ptr);
	copy.free();
	job.free();
	assert(!t.has_leaks());
}

fn void zero_layout_job_uses_one_allocator() @test => @pool()
{
	LayoutJob job;
	job.append("a", 0.0f, text_format::simple(font_id::proportional(14.0f), color32::WHITE));
	assert(job.sections.allocator == tmem);
	assert(job.text == "a" && job.owns_text);
}

fn void texture_manager_and_atlas_use_their_allocator() @test => @pool()
{
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	TextureManager mgr;
	mgr.init(&t);
	TextureId id = mgr.alloc("tex", image_data::color(color_image::filled(tmem, { 4, 2 }, color32::RED)), epaint::TEXTURE_LINEAR);
	assert(t.allocation_count() > 0);
	mgr.free(id);
	(void)mgr.take_delta(tmem);
	mgr.free_all();
	TextureAtlas atlas = texture_atlas::new({ 1024, 16 }, epaint::TEXT_OPTIONS_DEFAULT, &t);
	assert(t.allocation_count() > 0);
	atlas.free();
	assert(!t.has_leaks(), "leaked %d allocations", t.allocation_count());
}

int drops @local;

fn RasterizedGlyph? never_rasterize(GlyphRasterizerRequest* request, void* user) @local => epaint::NOT_RASTERIZED~;

struct DropState @local
{
	Allocator allocator;
}

fn void drop_state(GlyphRasterizer r) @local
{
	DropState* s = r.user;
	drops++;
	alloc::free(s.allocator, s);
}

fn GlyphRasterizer owned_rasterizer(Allocator allocator) @local
{
	DropState* s = alloc::new(allocator, DropState, { allocator });
	return glyph_rasterizer::new("owned rasterizer", &never_rasterize, s, &drop_state);
}

fn void fonts_release_rejected_and_installed_rasterizers() @test => @pool()
{
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	drops = 0;
	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_(&t), &t);
	assert(fonts.add_glyph_rasterizer(owned_rasterizer(&t)));
	// Adding it again every frame is a no-op that must not leak the rejected copy:
	for (int i = 0; i < 3; i++) assert(!fonts.add_glyph_rasterizer(owned_rasterizer(&t)));
	assert(drops == 3);
	fonts.begin_pass(text_options::default_());
	Galley* galley = fonts.with_pixels_per_point(1.0f).layout_no_wrap("Hello", font_id::proportional(14.0f), color32::WHITE);
	assert(galley.rows.len() == 1);
	// Replacing them releases the installed one:
	fonts.set_glyph_rasterizers({ owned_rasterizer(&t) });
	assert(drops == 4);
	fonts.free();
	assert(drops == 5);
	assert(!t.has_leaks(), "Fonts leaked %d allocations", t.allocation_count());
}

fn void font_definitions_and_inserts_use_their_allocator() @test
{
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	FontDefinitions defs = font_definitions::default_(&t);
	FontDefinitions copy = defs.clone(&t);
	assert(copy.eq(&defs));
	FontInsert insert = font_insert::new("x", font_data::from_static(epaint::FONT_HACK, &t), { { font_family::MONOSPACE, LOWEST } }, &t);
	FontInsert insert2 = insert.clone(&t);
	insert2.add_family(font_family::PROPORTIONAL, HIGHEST);
	assert(insert2.families.len() == 2);
	insert.free();
	insert2.free();
	copy.free();
	defs.free();
	assert(!t.has_leaks(), "leaked %d allocations", t.allocation_count());
}
