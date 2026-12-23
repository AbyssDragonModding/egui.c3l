<*
 PNG decoding and image loading. The fixtures come from tests/assets/make_png_fixtures.py.
*>
module egui_image_test;
import egui, emath, ecolor, epaint, egui_extras, std::hash::crc32, std::math @norecurse;
import egui_extras::png, egui_extras::image;

const char[*] SUITE = $embed("assets/png_suite.bin");

fn uint be32(char[] b, sz at)
	=> (uint)b[at] << 24 | (uint)b[at + 1] << 16 | (uint)b[at + 2] << 8 | (uint)b[at + 3];

<* The first fixture of the suite: a 1-bit gray image. *>
fn char[] first_png(char[] suite) => suite[4 : (sz)be32(suite, 0)];

fn void decodes_every_format() @test
{
	char[] suite = (char[])&SUITE;
	sz pos = 0;
	int count = 0;
	while (pos < suite.len)
	{
		sz len = (sz)be32(suite, pos);
		char[] file = suite[pos + 4 : len];
		pos += 4 + len;
		sz w = (sz)be32(suite, pos);
		sz h = (sz)be32(suite, pos + 4);
		char[] expected = suite[pos + 8 : w * h * 4];
		pos += 8 + w * h * 4;

		png::RgbaImage? got = png::decode_rgba(mem, file);
		if (catch err = got)
		{
			assert(false, "fixture %d: %s", count, err);
		}
		defer got.free(mem);
		assert(got.size[0] == w && got.size[1] == h, "fixture %d: size", count);
		assert((String)got.pixels == (String)expected, "fixture %d: pixels (ct %d depth %d interlace %d)",
			count, file[25], file[24], file[28]);
		count++;
	}
	assert(count == 61, "%d fixtures", count);
}

fn void color_image_is_premultiplied() @test
{
	@pool()
	{
		char[] file = first_png((char[])&SUITE);
		ColorImage img = image::load_image_bytes(file)!!;
		assert(img.size[0] == 11 && img.size[1] == 10);
		assert(img.get(0, 0).same_as({ 0, 0, 0, 255 }));
		assert(img.get(1, 0).same_as({ 255, 255, 255, 255 }));
	};
}

fn fault decode_fault(char[] file)
{
	ColorImage? img = png::decode(tmem, file);
	if (catch err = img) return err;
	return {};
}

<* Overwrite one byte of a copy and, unless `keep_crc`, repair the CRC of the chunk at `chunk`. *>
fn char[] patched(char[] file, sz at, char value, sz chunk, bool keep_crc = false)
{
	char[] copy = alloc::clone_slice(tmem, file);
	copy[at] = value;
	if (!keep_crc)
	{
		sz len = (sz)be32(copy, chunk);
		uint crc = crc32::hash(copy[chunk + 4 : len + 4]);
		for (int i = 0; i < 4; i++) copy[chunk + 8 + len + i] = (char)(crc >> (24 - 8 * i));
	}
	return copy;
}

fn void rejects_bad_files() @test
{
	@pool()
	{
		char[] file = first_png((char[])&SUITE);
		assert(decode_fault(file) == (fault){});
		assert(decode_fault({}) == png::INVALID_PNG);
		assert(decode_fault(patched(file, 0, 0, 8, true)) == png::INVALID_PNG);
		assert(decode_fault(file[:20]) == png::INVALID_PNG);
		assert(decode_fault(file[:file.len - 12]) == png::INVALID_PNG);   // no IEND
		// Byte 16 starts the IHDR data.
		assert(decode_fault(patched(file, 19, 99, 8, true)) == png::CORRUPT_DATA);   // CRC
		assert(decode_fault(patched(file, 19, 0, 8)) == png::INVALID_PNG);           // zero width
		assert(decode_fault(patched(file, 24, 3, 8)) == png::UNSUPPORTED_PNG);       // bit depth
		assert(decode_fault(patched(file, 25, 5, 8)) == png::UNSUPPORTED_PNG);       // color type
		assert(decode_fault(patched(file, 26, 1, 8)) == png::UNSUPPORTED_PNG);       // compression
		assert(decode_fault(patched(file, 23, 200, 8)) == png::CORRUPT_DATA);        // too little data
		// The last IDAT ends with the zlib checksum, 16 bytes before the end of the file.
		sz last_idat = 8 + 25;
		while ((String)file[last_idat + 4 : 4] != "IEND")
		{
			sz next = last_idat + 12 + (sz)be32(file, last_idat);
			if ((String)file[next + 4 : 4] == "IEND") break;
			last_idat = next;
		}
		sz adler = file.len - 17;
		assert(decode_fault(patched(file, adler, (char)(file[adler] ^ 1), last_idat)) == png::CORRUPT_DATA);
	};
}

fn void include_image_makes_a_source() @test
{
	ImageSource source = egui::@include_image("assets/egui_icon.png");
	assert(source.uri == "bytes://assets/egui_icon.png");
	assert(png::is_png(source.bytes));
	@pool()
	{
		ColorImage img = image::load_image_bytes(source.bytes)!!;
		assert(img.size[0] == 64 && img.size[1] == 64);
	};
}

fn void loader_caches_textures() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	ImageSource source = egui::@include_image("assets/egui_icon.png");

	TextureHandle? none = ctx.try_load_texture(source);
	assert(@catch(none) == egui::NO_IMAGE_LOADER);

	egui_extras::install_image_loaders(&ctx);
	egui_extras::install_image_loaders(&ctx);
	assert(ctx.image_loaders.len() == 4);  // ImageCrateLoader, GifLoader, WebPLoader and SvgLoader (tried in reverse)
	TextureHandle a = ctx.try_load_texture(source)!!;
	TextureHandle b = ctx.try_load_texture(source)!!;
	assert(a.id.eq(b.id));
	assert(a.resolution()[0] == 64 && a.resolution()[1] == 64);

	ctx.forget_image(source.uri);
	TextureHandle c = ctx.try_load_texture(source)!!;
	assert(!c.id.eq(a.id));

	TextureHandle? bad = ctx.try_load_texture({ "bytes://bad", "not a png" });
	assert(@catch(bad) == egui::NO_IMAGE_LOADER);
	TextureHandle? missing = ctx.try_load_texture({ .uri = "file://does/not/exist.png" });
	assert(@catch(missing));

	TextureHandle d = ctx.try_load_texture({ .uri = "file://tests/assets/icon_copy.png" })!!;
	assert(d.resolution()[0] == 64);
}

struct ImageUi
{
	Response ok;
	Response broken;
	Response button;
}

fn void widgets_show_sources() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	egui_extras::install_image_loaders(&ctx);
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;

	ImageUi result;
	@pool()
	{
		ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ImageUi* r = user;
				ImageSource source = egui::@include_image("assets/egui_icon.png");
				r.ok = ui.image_source(source);
				r.broken = ui.image_source({ "bytes://broken", "nope" });
				r.button = ui.add(&&button::image_and_text(image::from_source(source), "Go"));
			}, user);
		}, &result);
	};
	// Rust: a uri image defaults to ImageFit::Fraction(1, 1), so it grows to the available width, keeping its aspect.
	assert(result.ok.rect.width() > 64 && math::abs(result.ok.rect.width() - result.ok.rect.height()) < 0.01f, "%s", result.ok.rect);
	assert(result.broken.rect.width() > 0);
	assert(result.button.rect.width() > 20 && result.button.rect.height() < 40);
}
