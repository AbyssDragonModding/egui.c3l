module ecolor_test @test;
import ecolor, std::math @norecurse, std::core::string;

fn void gamma_roundtrip()
{
	for (int i = 0; i < 256; i++)
	{
		char c = (char)i;
		assert(ecolor::gamma_u8_from_linear_f32(ecolor::linear_f32_from_gamma_u8(c)) == c, "roundtrip %d", i);
	}
}

fn void color32_vector_alias()
{
	Color32 a = color32::from_rgb(10, 20, 30);
	assert(a.r == 10 && a.g == 20 && a.b == 30 && a.a == 255);
	assert(a.is_opaque());
	assert(color32::from_gray(7).same_as({ 7, 7, 7, 255 }));
	Color32 half = color32::WHITE.gamma_multiply(0.5f);
	assert(half.same_as({ 128, 128, 128, 128 }));
	assert(color32::RED.additive().is_additive());
	assert(color32::BLACK.lerp_to_gamma(color32::WHITE, 0.5f).same_as({ 128, 128, 128, 255 }));
}

fn void unmultiplied_roundtrip()
{
	Color32 c = color32::from_rgba_unmultiplied(255, 128, 0, 128);
	char[4] back = c.to_srgba_unmultiplied();
	assert(math::abs((int)back[0] - 255) <= 1 && math::abs((int)back[1] - 128) <= 2 && back[2] == 0 && back[3] == 128);
}

fn void hex_parsing()
{
	assert(color32::from_hex("#ff0000")!!.same_as(color32::RED));
	assert(color32::from_hex("0f0")!!.same_as(color32::GREEN));
	assert(color32::from_hex("#0000ffff")!!.same_as(color32::BLUE));
	assert(@catch(color32::from_hex("#12345")) == ecolor::INVALID_HEX_LENGTH);
	assert(@catch(color32::from_hex("#gg0000")) == ecolor::INVALID_HEX_DIGIT);
	@pool()
	{
		assert(color32::RED.to_hex(tmem) == "#ff0000ff");
	};
}

fn void hsva_roundtrip()
{
	Color32 c = color32::from_rgb(200, 100, 50);
	Hsva h = c.to_hsva();
	Color32 back = h.to_color32();
	for (int i = 0; i < 4; i++) assert(math::abs((int)back[i] - (int)c[i]) <= 1);
	HsvaGamma g = h.to_gamma();
	assert(g.to_color32().same_as(back));
	Rgba r = rgba::from_gray(0.5f);
	assert(r.to_color32().same_as(color32::from_gray(188)));
}

const char[4][15] TEST_RGBA = {
	{ 0, 0, 0, 0 }, { 0, 0, 0, 255 }, { 10, 0, 30, 0 }, { 10, 0, 30, 40 }, { 10, 100, 200, 0 },
	{ 10, 100, 200, 100 }, { 10, 100, 200, 200 }, { 10, 100, 200, 255 }, { 10, 100, 200, 40 },
	{ 10, 20, 0, 0 }, { 10, 20, 0, 255 }, { 10, 20, 30, 255 }, { 10, 20, 30, 40 },
	{ 255, 255, 255, 0 }, { 255, 255, 255, 255 },
};

fn void test_srgba_conversion()
{
	for (int b = 0; b < 256; b++)
	{
		float l = ecolor::linear_f32_from_gamma_u8((char)b);
		assert(0.0f <= l && l <= 1.0f);
		assert(ecolor::gamma_u8_from_linear_f32(l) == (char)b);
	}
}

fn void color32_extras()
{
	assert(color32::PURPLE.same_as(color32::from_rgb(0x80, 0, 0x80)));
	Color32 c = color32::from_rgb(10, 20, 30);
	assert(c.r == 10 && c.g == 20 && c.b == 30 && c.a == 255);
	assert(c.to_tuple() == (char[<4>]){ 10, 20, 30, 255 });
	assert(color32::WHITE.gamma_multiply_u8(128).same_as({ 128, 128, 128, 128 }));
	assert(color32::WHITE.gamma_multiply_u8(255).same_as(color32::WHITE));
	float[4] n = color32::from_rgb(255, 0, 51).to_normalized_gamma_f32();
	assert(n[0] == 1.0f && n[1] == 0.0f && n[2] == 0.2f && n[3] == 1.0f);
	assert(color32::WHITE.intensity() > 0.999f && color32::BLACK.intensity() == 0.0f);
	assert(color32::WHITE.mul(color32::from_rgb(128, 0, 255)).same_as(color32::from_rgb(128, 0, 255)));
}

fn void tint()
{
	assert(ecolor::tint_color_towards(color32::from_rgb(100, 100, 100), color32::WHITE).same_as(color32::from_rgb(177, 177, 177)));
	assert(ecolor::tint_color_towards({ 100, 100, 100, 0 }, color32::WHITE).same_as({ 50, 50, 50, 0 }));
	// a = 100: div = 510 / 100 = 5
	assert(ecolor::tint_color_towards({ 100, 100, 100, 100 }, color32::WHITE).same_as({ 101, 101, 101, 50 }));
}

fn void rgba_extras()
{
	assert(rgba::TRANSPARENT.is_additive() && !rgba::RED.is_additive());
	Rgba half = rgba::from_rgba_unmultiplied(1.0f, 0.5f, 0.0f, 0.5f);
	assert(half.to_rgba_unmultiplied() == (float[<4>]){ 1.0f, 0.5f, 0.0f, 0.5f });
	assert(half.to_array() == (float[<4>]){ 0.5f, 0.25f, 0.0f, 0.5f } && half.to_tuple() == half.to_array());
	assert(half.r == 0.5f && half.a == 0.5f);
}

fn void color32_unmultiplied_round_trip()
{
	foreach (v : TEST_RGBA)
	{
		if (v[3] == 0) continue;
		char[4] out = color32::from_rgba_unmultiplied(v[0], v[1], v[2], v[3]).to_srgba_unmultiplied();
		if (v[3] == 255)
		{
			for (int i = 0; i < 4; i++) assert(v[i] == out[i], "%s != %s", v, out);
		}
		else
		{
			for (int i = 0; i < 4; i++) assert(math::abs((int)v[i] - (int)out[i]) <= 3, "%s != %s", v, out);
		}
	}
}

fn void hsva_extras()
{
	Hsva red = hsva::from_srgba_premultiplied({ 255, 0, 0, 255 });
	assert(red.h() == 0.0f && red.s() == 1.0f && red.v() == 1.0f && red.a == 1.0f);
	assert(red.to_srgb() == (char[<3>]){ 255, 0, 0 });
	assert(red.to_rgb() == (float[<3>]){ 1.0f, 0.0f, 0.0f });
	Hsva half = hsva::from_srgba_unmultiplied({ 0, 255, 0, 128 });
	assert(math::abs(half.a - 128.0f / 255.0f) < 1e-6f);
	assert(half.to_srgba_unmultiplied() == (char[<4>]){ 0, 255, 0, 128 });
	assert(half.to_srgba_premultiplied() == color32::from_rgba_unmultiplied(0, 255, 0, 128).to_array());
	assert(half.to_opaque().a == 1.0f);
	Hsva p = hsva::from_rgba_premultiplied(0.25f, 0.0f, 0.0f, 0.5f);
	assert(p.v() == 0.5f && p.a == 0.5f);
	assert(hsva::from_rgba_premultiplied(0, 0, 0, 0) == (Hsva){ 0, 0, 0, 0 });
	Hsva add = hsva::from_rgba_premultiplied(1.0f, 0.0f, 0.0f, 0.0f);
	assert(add.a < 0.0f && add.to_color32().is_additive());
	assert(hsva::from_rgba_unmultiplied(0.0f, 0.0f, 1.0f, 0.3f).a == 0.3f);
	assert(hsva::from_additive_rgb({ 1, 1, 1 }).a < 0 && hsva::from_additive_srgb({ 255, 0, 0 }).to_srgb() == (char[<3>]){ 255, 0, 0 });
	assert(hsva::from_additive_srgb({ 255, 0, 0 }).to_srgba_unmultiplied()[3] == 128);
}

fn void hex_string_formats()
{
	HexColor[*] colors = {
		hex_color::hex3(color32::RED), hex_color::hex4(color32::RED), hex_color::hex6(color32::RED), hex_color::hex8(color32::RED),
		hex_color::hex3(color32::GREEN), hex_color::hex4(color32::GREEN), hex_color::hex6(color32::GREEN), hex_color::hex8(color32::GREEN),
		hex_color::hex3(color32::BLUE), hex_color::hex4(color32::BLUE), hex_color::hex6(color32::BLUE), hex_color::hex8(color32::BLUE),
		hex_color::hex3(color32::WHITE), hex_color::hex4(color32::WHITE), hex_color::hex6(color32::WHITE), hex_color::hex8(color32::WHITE),
		hex_color::hex3(color32::BLACK), hex_color::hex4(color32::BLACK), hex_color::hex6(color32::BLACK), hex_color::hex8(color32::BLACK),
		hex_color::hex4(color32::TRANSPARENT), hex_color::hex8(color32::TRANSPARENT),
	};
	String[*] strings = {
		"#f00", "#f00f", "#ff0000", "#ff0000ff", "#0f0", "#0f0f", "#00ff00", "#00ff00ff",
		"#00f", "#00ff", "#0000ff", "#0000ffff", "#fff", "#ffff", "#ffffff", "#ffffffff",
		"#000", "#000f", "#000000", "#000000ff", "#0000", "#00000000",
	};
	@pool()
	{
		foreach (i, c : colors)
		{
			assert(c.to_string(tmem) == strings[i], "%s != %s", c, strings[i]);
			HexColor parsed = hex_color::from_str(strings[i])!!;
			assert(parsed.kind == c.kind && parsed.color().same_as(c.color()), "%s", strings[i]);
		}
		assert(color32::RED.to_hex(tmem) == "#ff0000ff");
	};
	assert(@catch(hex_color::from_str("ff0000")) == ecolor::MISSING_HASH);
	assert(@catch(hex_color::from_str_without_hash("12345")) == ecolor::INVALID_HEX_LENGTH);
	assert(@catch(hex_color::from_str_without_hash("zzz")) == ecolor::INVALID_HEX_DIGIT);
	ParseHexColorError err = @catch(hex_color::from_str(""));
	assert(err == ecolor::MISSING_HASH);
}

fn void hex_string_round_trip()
{
	char[4][11] cases = {
		{ 0, 20, 30, 0 }, { 10, 0, 30, 40 }, { 10, 100, 200, 0 }, { 10, 100, 200, 100 }, { 10, 100, 200, 200 },
		{ 10, 100, 200, 255 }, { 10, 100, 200, 40 }, { 10, 20, 0, 255 }, { 10, 20, 30, 0 }, { 10, 20, 30, 255 },
		{ 10, 20, 30, 40 },
	};
	@pool()
	{
		foreach (v : cases)
		{
			Color32 c = color32::from_rgba_unmultiplied(v[0], v[1], v[2], v[3]);
			assert(color32::from_hex(c.to_hex(tmem))!!.same_as(c), "%s", v);
		}
	};
}

// ---- Ports of the Rust `#[test]`s of the ecolor crate not already above, one function per Rust test.

// color32.rs

fn void test_color32_additive()
{
	Color32 opaque = color32::from_rgb(40, 50, 60);
	Color32 additive = color32::from_rgb(255, 127, 10).additive();
	assert(additive.blend(opaque).same_as(opaque), "opaque on top of additive");
	assert(opaque.blend(additive).same_as(color32::from_rgb(255, 177, 70)), "additive on top of opaque");
}

fn void test_color32_blend_vs_gamma_blend()
{
	Color32 opaque = color32::from_rgb(0x60, 0x60, 0x60);
	Color32 transparent = color32::from_rgba_unmultiplied(168, 65, 65, 79);
	assert(transparent.blend(opaque).same_as(opaque), "Opaque on top of transparent");
	// Blending in gamma-space is the de-facto standard almost everywhere.
	// Browsers and most image editors do it, and so it is what users expect.
	assert(opaque.blend(transparent).same_as(color32::from_rgb(
		blend_u8(0x60, 168, 79),
		blend_u8(0x60, 65, 79),
		blend_u8(0x60, 65, 79),
	)), "Transparent on top of opaque");
}

macro char blend_u8(char dest, char src, char alpha) @private
{
	float s = (float)src / 255.0f;
	float d = (float)dest / 255.0f;
	float a = (float)alpha / 255.0f;
	return ecolor::fast_round((s * a + d * (1.0f - a)) * 255.0f);
}

fn void from_black_white_alpha()
{
	for (int i = 0; i <= 255; i++)
	{
		char a = (char)i;
		assert(color32::from_white_alpha(a).same_as(color32::from_rgba_unmultiplied(255, 255, 255, a)), "white %d", i);
		assert(color32::from_white_alpha(a).same_as(color32::WHITE.gamma_multiply_u8(a)), "white %d", i);

		assert(color32::from_black_alpha(a).same_as(color32::from_rgba_unmultiplied(0, 0, 0, a)), "black %d", i);
		assert(color32::from_black_alpha(a).same_as(color32::BLACK.gamma_multiply_u8(a)), "black %d", i);
	}
}

fn void to_from_rgba()
{
	foreach (v : TEST_RGBA)
	{
		Color32 original = color32::from_rgba_unmultiplied(v[0], v[1], v[2], v[3]);
		Color32 constfn = color32::from_rgba_unmultiplied_const(v[0], v[1], v[2], v[3]);
		Rgba rgba = original.to_rgba();
		Color32 back = rgba.to_color32();
		assert(back.same_as(original), "%s", v);
		assert(constfn.same_as(original), "%s", v);
	}

	assert(rgba::from_rgba_unmultiplied(1.0f, 0.0f, 0.0f, 0.5f).to_color32().same_as(color32::from_rgba_unmultiplied(255, 0, 0, 128)));
}

fn void mul_frac_round_vs_old()
{
	for (int x = 0; x <= 255; x += 4)
	{
		for (int a = 1; a <= 255; a += 4)
		{
			char old = ecolor::fast_round((float)x * ecolor::linear_f32_from_linear_u8((char)a));
			assert(old == ecolor::mul_frac_round((char)x, (char)a), "%d * %d", x, a);
		}
	}
}

// hex_color_macro.rs: C3 has no `hex_color!` proc macro, the runtime `color32::from_hex` stands in
// (it takes the leading `#` or not, like the macro).

fn void test_from_rgb_hex()
{
	assert(color32::from_rgb(0x20, 0x21, 0x22).same_as(color32::from_hex("#202122")!!));
	assert(color32::from_rgb_additive(0x20, 0x21, 0x22).same_as(color32::from_hex("#202122")!!.additive()));
}

fn void test_from_rgba_hex()
{
	assert(color32::from_rgba_unmultiplied(0x20, 0x21, 0x22, 0x50).same_as(color32::from_hex("20212250")!!));
}

// hsva.rs: `#[ignore = "too expensive"]` in Rust; it only takes a few seconds here, so it runs.

fn void test_hsv_roundtrip()
{
	for (int r = 0; r <= 255; r++)
	{
		for (int g = 0; g <= 255; g++)
		{
			for (int b = 0; b <= 255; b++)
			{
				Color32 srgba = color32::from_rgb((char)r, (char)g, (char)b);
				Hsva hsva = srgba.to_hsva();
				assert(srgba.same_as(hsva.to_color32()), "%s", srgba);
			}
		}
	}
}

// rgba.rs

fn void test_rgba_blend()
{
	Rgba opaque = rgba::from_rgb(0.4f, 0.5f, 0.6f);
	Rgba transparent = rgba::from_rgb(1.0f, 0.5f, 0.0f).multiply(0.3f);
	assert(transparent.blend(opaque) == opaque, "Opaque on top of transparent");
	// Kept in a variable: C3 folds float literal arithmetic at higher precision than Rust's f32.
	float[<4>] k = { 0.7f, 0.3f, 0.4f, 0.5f };
	float b06 = opaque.b;
	assert(opaque.blend(transparent) == rgba::from_rgb(
		k.x * k.z + k.y * 1.0f,
		k.x * k.w + k.y * 0.5f,
		k.x * b06 + k.y * 0.0f,
	), "Transparent on top of opaque");
}

fn void test_rgba_roundtrip()
{
	foreach (v : TEST_RGBA)
	{
		if (v[3] == 0) continue;
		Rgba rgba = rgba::from_srgba_unmultiplied(v[0], v[1], v[2], v[3]);
		char[4] out = rgba.to_srgba_unmultiplied();
		if (v[3] == 255)
		{
			for (int i = 0; i < 4; i++) assert(v[i] == out[i], "%s != %s", v, out);
		}
		else
		{
			// There will be small rounding errors whenever the alpha is not 0 or 255,
			// because we multiply and then unmultiply the alpha.
			for (int i = 0; i < 4; i++) assert(math::abs((int)v[i] - (int)out[i]) <= 3, "%s != %s", v, out);
		}
	}
}
