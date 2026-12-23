<*
 Tests of egui_system_font_provider (Rust: the `tests` module of `egui_system_font_provider/src/lib.rs`).

 `scripts` and `simplified_chinese_locales` always run. The other five depend on which fonts are installed on this
 machine (Rust marks them `#[ignore]`): build with `-D EGUI_SYSTEM_FONT_TESTS` to run them (Rust: `--ignored`).
 They are in the provider's module because they test its private functions, as Rust's in-crate tests do.
*>
module egui_font_test_feature;
<* `-D EGUI_SYSTEM_FONT_TESTS` runs the tests that depend on the installed fonts (Rust: `cargo test -- --ignored`). *>
$featdef EGUI_SYSTEM_FONT_TESTS;

module egui_system_font_provider;
import egui, epaint, std::io;

<* Script-less characters that only the CJK fonts have (https://github.com/emilk/egui/issues/8842). *>
const uint[8] FULLWIDTH_FORMS_AND_CJK_PUNCTUATION @private = { '＂', '：', '｜', '、', '。', '「', '〜', '￥' };

fn void scripts() @test
{
	assert(script_of('a')!! == script::from_bytes("Latn"));
	assert(script_of('日')!! == script::from_bytes("Hani"));
	assert(script_of('ع')!! == script::from_bytes("Arab"));
	assert(!@ok(script_of('1')));
	assert(!@ok(script_of('⌥')));
	assert(!@ok(script_of(0x0301))); // combining acute accent

	// Fullwidth forms and CJK punctuation belong to no script, unlike fullwidth letters:
	foreach (c : FULLWIDTH_FORMS_AND_CJK_PUNCTUATION) assert(!@ok(script_of(c)), "U+%04X", c);
	assert(script_of('Ａ')!! == script::from_bytes("Latn"));
	assert(script_of('ｱ')!! == script::from_bytes("Kana"));
}

fn void simplified_chinese_locales() @test
{
	foreach (locale : (String[]){ "zh", "zh-CN", "zh-Hans", "zh-Hans-CN", "zh-SG" })
	{
		Language l = language::parse(locale)!!;
		assert(is_simplified_chinese(&l), "%s", locale);
	}
	foreach (locale : (String[]){ "zh-TW", "zh-HK", "zh-MO", "zh-Hant", "ja", "ko", "de-DE" })
	{
		Language l = language::parse(locale)!!;
		assert(!is_simplified_chinese(&l), "%s", locale);
	}
}

<* The name of the font `provider` finds for `c`, in the temp allocator. *>
fn String? font_name_for(SystemFontProvider* provider, uint c, FontFamily family = font_family::PROPORTIONAL) @private
{
	char[4] buf;
	usz n = (usz)conv::char32_to_utf8(c, &buf)!!;
	FallbackRequest request = { (String)buf[:n], family };
	FontInsert insert = provider.font_for(&request)!;
	defer insert.free();
	assert(insert.families.len() == 1 && insert.families[0].family == family && insert.families[0].priority == LOWEST);
	return insert.name.tcopy();
}

fn void finds_system_fonts() @test @feat(EGUI_SYSTEM_FONT_TESTS)
{
	SystemFontProvider provider = system_font_provider::new();
	defer provider.free();
	uint[8] chars = { 'a', '日', 'ｱ', 'ع', 'א', 'क', 'ก', '⌥' };
	String[8] scripts = { "Latin", "CJK", "Katakana", "Arabic", "Hebrew", "Devanagari", "Thai", "Symbol" };
	foreach (i, c : chars)
	{
		String? name = font_name_for(&provider, c);
		if (catch name) abort("No system font for %s U+%04X", scripts[i], c);
		io::printfn("%s U+%04X: %s", scripts[i], c, name);
		assert(name.starts_with("system:"));
	}
}

<*
 Fullwidth forms and CJK punctuation belong to no script, and the generic families lack them,
 so they must come from the Han fonts, whatever the locale.
*>
fn void finds_fullwidth_forms_and_cjk_punctuation() @test @feat(EGUI_SYSTEM_FONT_TESTS)
{
	String[7] locales = { "", "ja-JP", "zh-SG", "zh-TW", "ko", "de-DE", "en-US" }; // "" = None
	SystemFontProvider base = system_font_provider::new();
	defer base.free();
	foreach (locale : locales)
	{
		SystemFontProvider provider = locale.len ? base.with_locale(locale) : base.without_locale();
		foreach (c : FULLWIDTH_FORMS_AND_CJK_PUNCTUATION)
		{
			String? name = font_name_for(&provider, c);
			if (catch name) abort("No system font for U+%04X with locale \"%s\"", c, locale);
			io::printfn("\"%s\" U+%04X: %s", locale, c, name);
			assert(name.starts_with("system:"));
		}
	}
}

<*
 A `zh-CN` locale should get a Chinese font for characters shared with Japanese,
 even after fontique has looked up Han without a locale.
*>
fn void zh_cn_locale_prefers_chinese_font() @test @feat(EGUI_SYSTEM_FONT_TESTS)
{
	SystemFontProvider base = system_font_provider::new();
	defer base.free();
	SystemFontProvider provider = base.with_locale("zh-CN");
	SystemFontProvider ja_provider = base.with_locale("ja");

	// Each of these does a locale-less Han lookup in fontique:
	foreach (c : (uint[]){ 'ก', '한' }) (void)font_name_for(&provider, c);
	String zh = font_name_for(&provider, '直')!!;
	String ja = font_name_for(&ja_provider, '直')!!;
	io::printfn("zh-CN: %s, ja: %s", zh, ja);
	assert(zh != ja, "zh-CN should not get the Japanese font");
}

<*
 With a non-CJK locale, the Han fallback may be a Japanese font,
 which lacks many Simplified and Traditional Chinese characters.

 Other scripts are looked up first, because that changes what fontique returns for Han.
*>
fn void finds_chinese_chars_with_non_cjk_locale() @test @feat(EGUI_SYSTEM_FONT_TESTS)
{
	SystemFontProvider provider = system_font_provider::new().with_locale("de-DE");
	defer provider.free();
	foreach (c : (uint[]){ 'ไ', '한', 'م', 'न', '这', '还', '測', '個' })
	{
		String? name = font_name_for(&provider, c);
		if (catch name) abort("No system font for U+%04X", c);
		io::printfn("U+%04X: %s", c, name);
	}
}

fn void has_glyph_ri(Fonts* fonts, void* user) @private
{
	bool* out = user;
	*out = fonts.has_glyph(font_id::proportional(14.0f), '日');
}

fn void count_discovered(Fonts* fonts, void* user) @private
{
	*(usz*)user = fonts.discovered_fonts().len;
}

fn void renders_cjk_through_egui_context() @test @feat(EGUI_SYSTEM_FONT_TESTS)
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);

	bool has;
	FullOutput output = ctx.run_ui(&raw, fn void(Ui* ui, void* user) => ui.ctx.fonts_mut(&has_glyph_ri, user), &has);
	output.textures_delta.clear();
	assert(!has);

	SystemFontProvider provider = system_font_provider::new();
	defer provider.free();
	ctx.add_font_provider(&provider);
	output = ctx.run_ui(&raw, fn void(Ui* ui, void* user) => ui.ctx.fonts_mut(&has_glyph_ri, user), &has);
	output.textures_delta.clear();
	assert(has);
	usz discovered;
	ctx.fonts_mut(&count_discovered, &discovered);
	assert(discovered == 1);
}

// Port-specific: the parts of fontique and sys_locale that the provider needs.

fn void language_tags() @test
{
	Language l = language::parse("zh-Hans-CN")!!;
	assert(l.language() == "zh" && l.script()!! == "Hans" && l.region()!! == "CN");
	l = language::parse("DE_de")!!;
	assert(l.language() == "de" && !@ok(l.script()) && l.region()!! == "DE");
	l = language::parse("es-419")!!;
	assert(l.region()!! == "419");
	l = language::parse("sr-Latn-RS-u-ca-gregory")!!;
	assert(l.script()!! == "Latn" && l.region()!! == "RS");
	assert(string::tformat("%s", l) == "sr-Latn-RS");
	foreach (bad : (String[]){ "", "x", "toolonglanguage", "en--US", "en-US!", "1234" })
	{
		assert(!@ok(language::parse(bad)), "%s", bad);
	}
	assert(script::parse("hANI")!! == HAN);
	assert(HAN.to_string() == "Hani");
	assert(script_name(script::from_bytes("Ital"))!! == "Old Italic");
	assert(other_locales(HAN).len == 4 && other_locales(script::from_bytes("Latn")).len == 0);
	Language zh = language::parse("zh-CN")!!;
	assert(fallback_key(HAN, &zh).region()!! == "SG");
	assert(fallback_key(script::from_bytes("Latn"), &zh) == &zh);
	assert(first_char("日本")!! == '日' && !@ok(first_char("")));
}

fn void enumerates_system_fonts() @test
{
	SystemFontProvider provider = system_font_provider::new();
	defer provider.free();
	SystemFonts* fonts = provider.fonts.lock_ready();
	provider.fonts.mutex.unlock(); // single-threaded from here on
	io::printfn("%d system font faces in %d families", fonts.faces.len(), fonts.families.len());
	assert(fonts.faces.len() > 0, "No TrueType fonts in the system font folders");
	// Every face is in its family, at its index:
	foreach (i, &face : fonts.faces) assert(fonts.families[face.family].faces[face.index_in_family] == i);
	// Some installed font has a Latin 'a', and it can be loaded by epaint:
	uint face = fonts.find_any_font('a')!!;
	Blob blob = fonts.source(face)!!;
	assert(@ok(ttf::parse(blob.bytes(), fonts.faces[face].index)));
	// The provider gives Latin a font from the generic sans-serif family:
	String name = font_name_for(&provider, 'a')!!;
	assert(name.starts_with("system:"));
	// Monospace text gets a monospace generic family font first:
	assert(font_name_for(&provider, 'a', font_family::MONOSPACE)!!.starts_with("system:"));
}
