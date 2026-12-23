<*
 Ports of the Rust tests of the egui_kittest features added on top of the harness: `kittest.toml` (src/config.rs),
 the painted vertical alignment check (src/alignment.rs), recording (src/recording.rs), the readback row layout
 (src/texture_to_image.rs) and the missing-glyph check (tests/missing_glyphs.rs), plus C3 tests of the TOML subset
 parser, `LazyRenderer`, `debug_open_snapshot`'s file, the APNG encoder and recording (animated PNG and PNG frames) and
 the Rust-named accessors. Each ported test keeps its Rust name.
*>
module egui_kittest_features_test::helpers;
import egui, egui_kittest, emath, ecolor, epaint, std::io, libc, std::core::mem::allocators, std::collections::list, std::hash::crc32;

// ---------------------------------------------------------------------------------------------------------------------
// Catching a panic (Rust: `#[should_panic]`)

JmpBuf g_panic_jmp;
PanicFn g_previous_panic;
String g_panic_message;

<* The panic handler while `@catch_panic` runs: keep the message and jump back. *>
fn void catching_panic(String summary, String file, String function, int line, String fmt, any[] args)
{
	builtin::panic = g_previous_panic;
	g_panic_message = fmt.len ? string::format(&allocators::LIBC_ALLOCATOR, fmt, ...args) : summary.copy(&allocators::LIBC_ALLOCATOR);
	libc::longjmp(&g_panic_jmp, 1);
}

<*
 Run `#body` and return the message of its panic, or "" if it did not panic. While it runs, `mem` is the libc
 allocator, so what the interrupted code leaves allocated is not reported as a leak.
*>
macro String @catch_panic(;@body)
{
	g_panic_message = "";
	g_previous_panic = builtin::panic;
	mem::@scoped(&allocators::LIBC_ALLOCATOR)
	{
		if (libc::setjmp(&g_panic_jmp) == 0)
		{
			builtin::panic = &catching_panic;
			@body();
			builtin::panic = g_previous_panic;
		}
	};
	return g_panic_message;
}

// ---------------------------------------------------------------------------------------------------------------------
// alignment.rs

<* How the last item in `paint_row` is clipped, relative to its background (Rust: `Clip`). *>
enum Clip
{
	SAME,
	TIGHTER,
	LOOSER,
}

<* The arguments of `paint_row`. *>
struct RowParams
{
	float offset;
	Clip clip;
}

<* Rust: `paint_row`. *>
fn void paint_row(Ui* ui, float offset, Clip clip)
{
	Rect rect = rect::from_min_size({ 20, 20 }, { 160, 24 });
	Painter painter = ui.painter;
	Rect background_clip = painter.clip_rect;
	Rect item_clip = painter.clip_rect;
	switch (clip)
	{
		case SAME: break;
		case TIGHTER: item_clip = rect;
		case LOOSER: background_clip = rect.expand(1.0f);
	}
	Shape[] shapes = alloc::alloc_array(tmem, Shape, 1);
	shapes[0] = shape::rect_filled(rect, corner_radius::same(4), color32::BLACK);
	painter.with_clip_rect(background_clip).add(shape::vec(shapes));
	(void)painter.with_clip_rect(background_clip).text(rect.left_center() + (Vec2){ 8, 0 }, emath::LEFT_CENTER,
		"A centered label", font_id::default_(), color32::WHITE);
	painter.with_clip_rect(item_clip).circle_filled(rect.right_center() + (Vec2){ -8, offset }, 3.0f, color32::WHITE);
}

fn void paint_row_ui(Ui* ui, void* user)
{
	RowParams* p = user;
	paint_row(ui, p.offset, p.clip);
}

<* A case of `reports_near_misses_clipped_inside_the_background`. *>
struct NearMissCase
{
	float pixels_per_point;
	float offset;
	Clip clip;
	bool expected;
}

<* A case of `a_background_needs_a_visible_fill_or_outline`. *>
struct BackgroundCase
{
	Color32 fill;
	Stroke stroke;
	usz expected;
}

<* The renderer of `snapshot_alignment_saves_crops`: a 400x92 gradient (Rust: `Renderer`). *>
struct GradientRenderer (TestRenderer)
{
	int unused;
}

fn void GradientRenderer.handle_delta(&self, TexturesDelta* delta) @dynamic {}

fn RgbaImage? GradientRenderer.render(&self, Context* ctx, FullOutput* output) @dynamic
{
	RgbaImage image = { 400, 92, alloc::alloc_array(mem, char, 400 * 92 * 4), mem };
	for (uint y = 0; y < 92; y++)
	{
		for (uint x = 0; x < 400; x++)
		{
			char* p = &image.pixels[((sz)y * 400 + x) * 4];
			p[0] = x < 256 ? (char)x : 0; // Rust: `u8::try_from(x).unwrap_or_default()`
			p[1] = (char)y;
			p[2] = 0;
			p[3] = 255;
		}
	}
	return image;
}

fn void GradientRenderer.destroy(&self) @dynamic {}

<* A fresh directory for test output (allocated with tmem). *>
fn String out_dir(String sub)
{
	String base = (String)path::temp_directory(tmem)!!;
	String dir = string::tformat("%s/egui_kittest_features_test/%s", base, sub);
	if (path::exists(path::tnew(dir)!!)) (void)path::rmtree(path::tnew(dir)!!);
	(void)path::mkdir(dir, recursive: true);
	return dir;
}

// ---------------------------------------------------------------------------------------------------------------------
// recording

<* An image of one color. *>
fn RgbaImage filled_image(uint w, uint h, char[4] rgba)
{
	RgbaImage img = { w, h, alloc::alloc_array(mem, char, (sz)w * h * 4), mem };
	for (sz i = 0; i < (sz)w * h; i++) img.pixels[i * 4 : 4] = rgba[..];
	return img;
}

fn char[4] pixel_at(RgbaImage* img, uint x, uint y)
{
	char[4] p;
	p[..] = img.pixels[((sz)y * img.width + x) * 4 : 4];
	return p;
}

fn uint be32_at(char[] b, usz at) => (uint)b[at] << 24 | (uint)b[at + 1] << 16 | (uint)b[at + 2] << 8 | (uint)b[at + 3];

<* A decoded animated PNG: the full canvas after each frame, and each frame's delay in milliseconds. *>
struct Apng
{
	uint width;
	uint height;
	uint num_frames; // from acTL
	List{RgbaImage} frames;
	List{uint} delays_ms;
	List{uint[<4>]} rects; // x, y, width, height of each fcTL
}

fn void Apng.free(&self)
{
	foreach (&f : self.frames) f.free();
	self.frames.free();
	self.delays_ms.free();
	self.rects.free();
}

<*
 Decode an animated PNG as written by `ApngEncoder` (dispose NONE, blend SOURCE): each frame's data is turned into a
 standalone PNG (IHDR of the frame's size + its IDAT/fdAT data), decoded and copied onto the canvas at its offset.
*>
fn Apng decode_apng(char[] bytes)
{
	Apng a;
	a.frames.init(mem);
	a.delays_ms.init(mem);
	a.rects.init(mem);
	assert(bytes.len > 8 && bytes[1:3] == "PNG");
	RgbaImage canvas;
	uint[<4>] rect;
	uint expected_sequence = 0;
	usz at = 8;
	@pool()
	{
		while (at + 8 <= bytes.len)
		{
			uint len = be32_at(bytes, at);
			String type = (String)bytes[at + 4 : 4];
			char[] data = bytes[at + 8 : len];
			at += 12 + (usz)len;
			switch (type)
			{
				case "IHDR":
					a.width = be32_at(data, 0);
					a.height = be32_at(data, 4);
					canvas = { a.width, a.height, alloc::new_array(mem, char, (sz)a.width * a.height * 4), mem };
				case "acTL":
					a.num_frames = be32_at(data, 0);
					assert(be32_at(data, 4) == 0, "plays forever");
				case "fcTL":
					assert(be32_at(data, 0) == expected_sequence++, "fcTL sequence number");
					rect = { be32_at(data, 12), be32_at(data, 16), be32_at(data, 4), be32_at(data, 8) };
					uint num = (uint)data[20] << 8 | data[21];
					uint den = (uint)data[22] << 8 | data[23];
					assert(den == 1000);
					assert(data[24] == 0 && data[25] == 0, "dispose NONE, blend SOURCE");
					a.delays_ms.push(num);
					a.rects.push(rect);
				case "IDAT":
				case "fdAT":
					char[] zlib = data;
					if (type == "fdAT")
					{
						assert(be32_at(data, 0) == expected_sequence++, "fdAT sequence number");
						zlib = data[4..];
					}
					// A standalone PNG of the frame's rectangle.
					List{char} png;
					png.init(tmem);
					foreach (c : bytes[:8]) png.push(c);
					char[13] ihdr = bytes[16 : 13];
					for (int i = 0; i < 4; i++)
					{
						ihdr[i] = (char)(rect[2] >> (24 - 8 * i));
						ihdr[4 + i] = (char)(rect[3] >> (24 - 8 * i));
					}
					put_test_chunk(&png, "IHDR", &ihdr);
					put_test_chunk(&png, "IDAT", zlib);
					put_test_chunk(&png, "IEND", {});
					RgbaImage part = egui_kittest::decode_png(png.array_view())!!;
					defer part.free();
					for (uint y = 0; y < rect[3]; y++)
					{
						canvas.pixels[((sz)(rect[1] + y) * a.width + rect[0]) * 4 : (sz)rect[2] * 4] = part.pixels[(sz)y * rect[2] * 4 : (sz)rect[2] * 4];
					}
					a.frames.push(canvas.copy(mem));
				default:
					break;
			}
		}
	};
	canvas.free();
	return a;
}

fn void put_test_chunk(List{char}* out, String type, char[] data)
{
	uint len = (uint)data.len;
	for (int i = 0; i < 4; i++) out.push((char)(len >> (24 - 8 * i)));
	Crc32 crc;
	crc.init();
	crc.update(type);
	crc.update(data);
	foreach (c : type) out.push(c);
	foreach (c : data) out.push(c);
	uint sum = crc.final();
	for (int i = 0; i < 4; i++) out.push((char)(sum >> (24 - 8 * i)));
}

module egui_kittest_features_test @test;
import egui, egui_kittest, egui_kittest::config, emath, ecolor, epaint, std::io, std::collections::list;
import egui_kittest_features_test::helpers;

// ---------------------------------------------------------------------------------------------------------------------
// config.rs

fn void deprecated_failed_pixel_count_threshold_key_is_accepted()
{
	Config config = config::parse(`
		failed_pixel_count_threshold = 1

		[windows]
		failed_pixel_count_threshold = 2

		[mac]
		failed_pixel_count_threshold = 3

		[linux]
		failed_pixel_count_threshold = 4
	`)!!;
	defer config.free(mem);
	assert(config.max_failed_pixels_ == 1);
	assert(config.windows.max_failed_pixels.has_value && config.windows.max_failed_pixels.value == 2);
	assert(config.mac.max_failed_pixels.has_value && config.mac.max_failed_pixels.value == 3);
	assert(config.linux.max_failed_pixels.has_value && config.linux.max_failed_pixels.value == 4);
}

<* C3: the defaults of an empty file, and `global()` without a `kittest.toml`. *>
fn void config_defaults()
{
	Config config = config::parse("")!!;
	assert(config.output_path() == "tests/snapshots");
	assert(config.threshold() == 0.6f);
	assert(config.max_failed_pixels() == 0);
	assert(config.diagnostic_max_steps() == 100);
	assert(config.check_painted_vertical_alignment());
	assert(config.wait_for_loading());
	// This repository has no kittest.toml, so the global config is the default.
	if (!config::global_path().len)
	{
		Config* global = config::global();
		assert(global.output_path() == "tests/snapshots" && global.threshold() == 0.6f);
		SnapshotOptions options = snapshot_options::new();
		assert(options.threshold_ == 0.6f && options.max_failed_pixels_ == 0 && options.output_path_ == "tests/snapshots");
	}
}

<* C3: the documented keys, per-OS overrides, comments, strings and numbers (the egui repository's kittest.toml and more). *>
fn void config_parses_the_documented_keys()
{
	String text = `
# The egui repository's kittest.toml:
output_path = "tests/snapshots"

# Other OSes get a higher threshold
threshold = 2.0

[mac]
# Since our CI runs snapshot tests on macOS, this is our source of truth.
threshold = 0.6
max_failed_pixels = 1_000   # with separators
`;
	Config config = config::parse(text)!!;
	defer config.free(mem);
	assert(config.output_path() == "tests/snapshots");
	OsThresholdF32 t = config.os_threshold();
	assert(t.windows == 2.0f && t.linux == 2.0f && t.macos == 0.6f && t.fallback == 2.0f);
	OsThresholdUsz m = config.os_max_failed_pixels();
	assert(m.macos == 1000 && m.windows == 0 && m.linux == 0);
	$switch:
		$case env::DARWIN: assert(config.threshold() == 0.6f);
		$default: assert(config.threshold() == 2.0f);
	$endswitch

	Config c2 = config::parse(`output_path = 'C:\snapshots\new'
threshold = 1
diagnostic_max_steps = 0x10
check_painted_vertical_alignment = false
wait_for_loading = false
windows = { threshold = 3.5, max_failed_pixels = 7 }
linux.threshold = 1e1
"mac".max_failed_pixels = 2
`)!!;
	defer c2.free(mem);
	assert(c2.output_path() == `C:\snapshots\new`, "literal strings keep backslashes: %s", c2.output_path());
	assert(c2.threshold_ == 1.0f);
	assert(c2.diagnostic_max_steps() == 16);
	assert(!c2.check_painted_vertical_alignment() && !c2.wait_for_loading());
	assert(c2.windows.threshold.value == 3.5f && c2.windows.max_failed_pixels.value == 7);
	assert(c2.linux.threshold.value == 10.0f);
	assert(c2.mac.max_failed_pixels.value == 2 && !c2.mac.threshold.has_value);

	Config c3 = config::parse(`output_path = "a\tb\u00e9\"q\""`)!!;
	defer c3.free(mem);
	assert(c3.output_path() == "a\tb\u00e9\"q\"");
}

<* C3: unknown keys and wrong types are errors (Rust: `#[serde(deny_unknown_fields)]`). *>
fn void config_rejects_unknown_keys_and_bad_values()
{
	String[] bad = {
		"tolerance = 1.0",
		"[freebsd]\nthreshold = 1.0",
		"[mac]\noutput_path = \"x\"",
		"threshold = \"high\"",
		"max_failed_pixels = 1.5",
		"max_failed_pixels = -1",
		"wait_for_loading = 1",
		"threshold = 1.0\nthreshold = 2.0",
		"[mac]\n[mac]",
		"output_path = \"unterminated",
		"threshold = 1.0 2.0",
		"threshold = .5",
		"threshold = 01",
		"threshold",
	};
	foreach (text : bad)
	{
		String message;
		Config? config = config::parse(text, &message, mem);
		if (catch err = config)
		{
			assert(err == egui_kittest::INVALID_KITTEST_TOML);
			assert(message.len > 0);
			continue;
		}
		assert(false, "`%s` should not parse", text);
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// snapshot.rs

<* C3: the deprecated `failed_pixel_count_threshold` builder is `max_failed_pixels`. *>
fn void failed_pixel_count_threshold_is_max_failed_pixels()
{
	SnapshotOptions options = snapshot_options::new().with_failed_pixel_count_threshold(5);
	assert(options.max_failed_pixels_ == 5);
	options = options.with_os_failed_pixel_count_threshold(os_threshold_usz::new(3).with_windows(3).with_macos(3).with_linux(3));
	assert(options.max_failed_pixels_ == 3);
}

<* C3: `debug_open_snapshot` writes the rendered frame to a temp file (opening it is not tested). *>
fn void debug_snapshot_is_written_to_a_temp_file()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label("Debug me"); });
	defer harness.free();
	String path = harness.debug_write_snapshot(tmem);
	defer (void)file::delete(path);
	assert(path.contains("kittest-snapshot") && path.ends_with(".png"), "%s", path);
	RgbaImage written = egui_kittest::open_image(path)!!;
	defer written.free();
	RgbaImage rendered = harness.render()!!;
	defer rendered.free();
	assert(written.width == rendered.width && written.height == rendered.height && written.pixels == rendered.pixels);
}

// ---------------------------------------------------------------------------------------------------------------------
// renderer.rs

<* C3: a `LazyRenderer` builds its renderer on the first render and hands it the textures set before. *>
fn void lazy_renderer_builds_on_first_render()
{
	Harness* lazy = harness::builder()
		.renderer(lazy_renderer::new(fn TestRenderer(void* u) => (TestRenderer)software_renderer::new_boxed()))
		.build_ui(fn (Ui* ui, void* u) { ui.button("Lazy"); });
	defer lazy.free();
	Harness* direct = harness::new_ui(fn (Ui* ui, void* u) { ui.button("Lazy"); });
	defer direct.free();
	LazyRenderer* r = (LazyRenderer*)lazy.renderer.ptr;
	assert(!r.initialized);
	RgbaImage a = lazy.render()!!;
	defer a.free();
	assert(r.initialized);
	RgbaImage b = direct.render()!!;
	defer b.free();
	assert(a.width == b.width && a.height == b.height, "%dx%d vs %dx%d", a.width, a.height, b.width, b.height);
	usz different;
	foreach (i, p : a.pixels) if (p != b.pixels[i]) different++;
	assert(different == 0, "the font texture was handed over: %d bytes differ", different);
	// After initialization the deltas go to the renderer directly.
	lazy.get_by_label("Lazy").hover();
	lazy.run();
	RgbaImage c = lazy.render()!!;
	c.free();
}

<* C3: `LazyRenderer` without a builder (Rust: `Uninitialized { builder: None }`) can not render. *>
fn void lazy_renderer_without_builder_fails()
{
	Harness* harness = harness::builder().renderer(lazy_renderer::none()).build_ui(fn (Ui* ui, void* u) { ui.label("x"); });
	defer harness.free();
	RgbaImage? image = harness.render();
	assert(@catch(image) == egui_kittest::NO_DEFAULT_RENDERER);
	SnapshotError error;
	defer error.free();
	assert(@catch(harness.try_snapshot("never_written", &error)) == egui_kittest::SNAPSHOT_RENDER_ERROR);
	assert(error.err == egui_kittest::NO_DEFAULT_RENDERER);
}

// ---------------------------------------------------------------------------------------------------------------------
// texture_to_image.rs

fn void unpad_drops_the_row_padding()
{
	BufferDimensions dimensions = egui_kittest::buffer_dimensions(3, 2);
	assert(dimensions.padded_bytes_per_row > dimensions.unpadded_bytes_per_row);

	char[] data = alloc::alloc_array(tmem, char, dimensions.padded_bytes_per_row * dimensions.height);
	foreach (i, &d : data) *d = (char)(i % 251);

	List{char} expected;
	expected.init(tmem);
	for (sz row = 0; row < dimensions.height; row++)
	{
		foreach (c : data[row * dimensions.padded_bytes_per_row : dimensions.unpadded_bytes_per_row]) expected.push(c);
	}
	assert(dimensions.unpad(tmem, data) == expected.array_view());
	assert(expected.len() == 3 * 4 * 2);
}

<*
 C3: the Rust names of the accessors and builders whose fields have other names (`output`, `kittest_state`,
 `into_state`, `Node::new`, `EventQueue`, `SnapshotOptions::threshold` / `max_failed_pixels` / `output_path`).
*>
fn void rust_named_accessors()
{
	int state = 7;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* s) { ui.label("Hello"); }, &state);
	harness.run();
	assert(harness.output() == harness.get_output());
	assert(harness.output().platform_output.has_accesskit_update);
	Node root = egui_kittest::node::new(harness.kittest_state().get_state().root_node(), harness);
	root.get_by_label("Hello").hover();
	EventQueue* queue = &harness.queued_events;
	assert(queue.len() == 1, "the node queued its event on the harness");
	SnapshotOptions o = snapshot_options::new().threshold(1.5f).max_failed_pixels(4).output_path("elsewhere");
	assert(o.threshold_ == 1.5f && o.max_failed_pixels_ == 4 && o.output_path_ == "elsewhere");
	assert(harness.into_state() == &state, "into_state frees the harness and gives back the state");
}

// ---------------------------------------------------------------------------------------------------------------------
// recording.rs

fn void smaller_frames_are_padded()
{
	RgbaImage image = helpers::filled_image(2, 2, { 255, 0, 0, 255 });
	RgbaImage fitted = egui_kittest::fit_to_canvas(image, { 4, 4 });
	defer fitted.free();

	assert(fitted.width == 4 && fitted.height == 4);
	assert(helpers::pixel_at(&fitted, 0, 0) == (char[4]){ 255, 0, 0, 255 });
	assert(helpers::pixel_at(&fitted, 3, 3) == (char[4]){ 0, 0, 0, 0 });
}

fn void larger_frames_are_scaled_to_fit_and_padded()
{
	RgbaImage image = helpers::filled_image(8, 4, { 255, 0, 0, 255 });
	RgbaImage fitted = egui_kittest::fit_to_canvas(image, { 4, 4 });
	defer fitted.free();

	assert(fitted.width == 4 && fitted.height == 4);
	assert(helpers::pixel_at(&fitted, 3, 1) == (char[4]){ 255, 0, 0, 255 });
	assert(helpers::pixel_at(&fitted, 3, 3) == (char[4]){ 0, 0, 0, 0 });
}

<* C3: the APNG encoder stores the first frame whole, then the changed rectangles, and merges unchanged frames. *>
fn void apng_encoder_round_trips()
{
	RgbaImage a = helpers::filled_image(4, 3, { 255, 0, 0, 255 });
	defer a.free();
	RgbaImage b = a.copy(mem);
	defer b.free();
	b.pixels[((sz)1 * 4 + 2) * 4 : 4] = (char[4]){ 0, 255, 0, 128 }[..];
	b.pixels[((sz)2 * 4 + 1) * 4 : 4] = (char[4]){ 0, 0, 0, 0 }[..];

	ApngEncoder apng;
	apng.init(mem, 4, 3, 10.0f);
	defer apng.free();
	apng.push(&a, null);
	apng.push(&b, &a);
	apng.push(&b, &b);   // unchanged: shows `b` one frame time longer
	apng.hold_last(2);
	assert(apng.len() == 2);

	char[] bytes = apng.encode(mem);
	defer free(bytes);
	Apng decoded = helpers::decode_apng(bytes);
	defer decoded.free();
	assert(decoded.width == 4 && decoded.height == 3);
	assert(decoded.num_frames == 2 && decoded.frames.len() == 2);
	assert(decoded.frames[0].pixels == a.pixels, "the first frame");
	assert(decoded.frames[1].pixels == b.pixels, "the second frame, composed from its changed rectangle");
	assert(decoded.rects[0] == (uint[<4>]){ 0, 0, 4, 3 });
	assert(decoded.rects[1] == (uint[<4>]){ 1, 1, 2, 2 }, "%s", decoded.rects[1]);
	assert(decoded.delays_ms[0] == 100 && decoded.delays_ms[1] == 400, "%s %s", decoded.delays_ms[0], decoded.delays_ms[1]);

	// A viewer without APNG support shows the first frame.
	RgbaImage first = egui_kittest::decode_png(bytes)!!;
	defer first.free();
	assert(first.pixels == a.pixels);
}

<*
 C3: `start_recording` / `finish_recording` encode an animated PNG (Rust: an MP4 through ffmpeg): one frame per
 changed pass, the last one held for a second more.
*>
fn void recording_writes_an_animated_png()
{
	String dir = helpers::out_dir("recording_apng");
	bool clicked = false;
	Harness* harness = harness::builder().with_size({ 120, 60 }).build_ui_state(fn (Ui* ui, void* clicked) {
		if (ui.button("Click me").clicked()) *(bool*)clicked = true;
		if (*(bool*)clicked) ui.label("Clicked!");
	}, &clicked);
	defer harness.free();

	assert(@catch(harness.finish_recording()) == egui_kittest::RECORDING_NOT_RECORDING);
	harness.start_recording(egui_kittest::recording_options(string::tformat("%s/session.mp4", dir), 10.0f));
	assert(harness.is_recording());
	harness.get_by_label("Click me").click();
	harness.run();
	String video = harness.finish_recording(allocator: tmem)!!;
	assert(!harness.is_recording());
	assert(clicked);
	assert(video.ends_with("session.png"), "%s", video);

	Apng decoded = helpers::decode_apng(file::load(tmem, video)!!);
	defer decoded.free();
	assert(decoded.width == 120 && decoded.height == 60);
	assert(decoded.num_frames >= 2 && decoded.num_frames == decoded.frames.len(), "the click changed the ui");
	assert(decoded.delays_ms[0] == 100);
	assert(decoded.delays_ms[^1] == 1100, "the last frame is held (Rust: `hold`)");
	RgbaImage last = harness.render()!!;
	defer last.free();
	// The frames are premultiplied (Rust: `Color32::to_array` of the screenshot), `render` is not: compare the opaque pixels.
	usz opaque = 0;
	for (usz i = 0; i < last.pixels.len; i += 4)
	{
		if (last.pixels[i + 3] != 255) continue;
		opaque++;
		assert(decoded.frames[^1].pixels[i:4] == last.pixels[i:4], "the last frame is the ui as rendered (with the pointer)");
	}
	assert(opaque > 1000);

	// A recording without a single frame.
	harness.start_recording(egui_kittest::recording_options(string::tformat("%s/empty.mp4", dir), 10.0f));
	assert(@catch(harness.finish_recording()) == egui_kittest::RECORDING_NO_FRAMES);
	assert(!file::exists(string::tformat("%s/empty.png", dir)));
}

<* C3: with `RecordingFormat.PNG_FRAMES`, recording writes one PNG per changed frame and an ffmpeg concat list. *>
fn void recording_writes_png_frames()
{
	String dir = helpers::out_dir("recording");
	bool clicked = false;
	Harness* harness = harness::builder().with_size({ 120, 60 }).build_ui_state(fn (Ui* ui, void* clicked) {
		if (ui.button("Click me").clicked()) *(bool*)clicked = true;
		if (*(bool*)clicked) ui.label("Clicked!");
	}, &clicked);
	defer harness.free();

	assert(@catch(harness.finish_recording()) == egui_kittest::RECORDING_NOT_RECORDING);
	assert(!harness.is_recording());

	RecordingOptions options = egui_kittest::recording_options(string::tformat("%s/session.mp4", dir), 10.0f);
	options.format = PNG_FRAMES;
	harness.start_recording(options);
	assert(harness.is_recording());
	harness.get_by_label("Click me").click();
	harness.run();
	harness.step();
	String frames = harness.finish_recording(allocator: tmem)!!;
	assert(!harness.is_recording());
	assert(frames.ends_with("session"), "%s", frames);
	assert(clicked);
	assert(file::exists(string::tformat("%s/frame_00001.png", frames)));
	assert(file::exists(string::tformat("%s/frame_00002.png", frames)), "the click changed the ui");
	String list = (String)file::load(tmem, string::tformat("%s/frames.ffconcat", frames))!!;
	assert(list.starts_with("ffconcat version 1.0"));
	RgbaImage first = egui_kittest::open_image(string::tformat("%s/frame_00001.png", frames))!!;
	defer first.free();
	assert(first.width == 120 && first.height == 60);

	// Finishing twice: nothing is recording any more.
	assert(@catch(harness.finish_recording()) == egui_kittest::RECORDING_NOT_RECORDING);

	// A recording without a single frame.
	options.path = string::tformat("%s/empty.mp4", dir);
	harness.start_recording(options);
	assert(@catch(harness.finish_recording()) == egui_kittest::RECORDING_NO_FRAMES);
}

<* C3: restarting a recording throws away the frames captured so far; `auto_save` saves when the harness is freed. *>
fn void recording_restart_and_auto_save()
{
	String dir = helpers::out_dir("recording_auto");
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label("Auto"); });
	RecordingOptions frames = egui_kittest::recording_options(string::tformat("%s/first", dir), 10.0f);
	frames.format = PNG_FRAMES;
	harness.start_recording(frames);
	harness.step();
	assert(file::exists(string::tformat("%s/first/frame_00001.png", dir)));
	RecordingOptions options = egui_kittest::recording_options(string::tformat("%s/second", dir), 10.0f);
	options.auto_save = true;
	harness.start_recording(options);
	assert(!file::exists(string::tformat("%s/first/frame_00001.png", dir)), "the old frames are thrown away");
	harness.step();
	harness.free();
	assert(file::exists(string::tformat("%s/second.png", dir)), "the animated PNG was saved");
	Apng decoded = helpers::decode_apng(file::load(tmem, string::tformat("%s/second.png", dir))!!);
	defer decoded.free();
	assert(decoded.frames.len() == 1);
}

// ---------------------------------------------------------------------------------------------------------------------
// alignment.rs

fn void another_background_can_center_the_same_row()
{
	float[2] widths = { 160.0f, 100.0f };
	usz[2] expected = { 0, 1 };
	foreach (i, earlier_width : widths)
	{
		Harness* harness = harness::new_ui(fn (Ui* ui, void* w) {
			Painter painter = ui.painter;
			painter.rect_filled(rect::from_min_size({ 10, 10 }, { *(float*)w, 24 }), corner_radius::same(4), color32::BLUE);
			painter.rect_filled(rect::from_min_size({ 20, 10 }, { 140, 28 }), corner_radius::same(4), color32::BLACK);
			(void)painter.text({ 28, 22 }, emath::LEFT_CENTER, "A centered label", font_id::default_(), color32::WHITE);
			painter.circle_filled({ 150, 22 }, 3.0f, color32::WHITE);
		}, &earlier_width);
		defer harness.free();
		AlignmentIssue[] issues = egui_kittest::alignment_issues(harness.output());
		assert(issues.len == expected[i], "%s", issues);
	}
}

fn void a_shifted_text_line_is_reported_beside_a_centered_icon()
{
	float[2] shifts = { 0.0f, -3.0f };
	usz[2] expected = { 0, 1 };
	foreach (i, text_shift : shifts)
	{
		Harness* harness = harness::new_ui(fn (Ui* ui, void* s) {
			Painter painter = ui.painter;
			Rect bounds = rect::from_min_size({ 10, 10 }, { 532, 42 });
			painter.rect_filled(bounds, corner_radius::same(9), color32::BLACK);
			(void)painter.text(bounds.left_center() + (Vec2){ 14, *(float*)s }, emath::LEFT_CENTER,
				"file:///path/to/asset.rrd", font_id::monospace(12.0f), color32::WHITE);
			painter.circle_filled(bounds.right_center() - (Vec2){ 24, 0 }, 7.0f, color32::WHITE);
		}, &text_shift);
		defer harness.free();
		AlignmentIssue[] issues = egui_kittest::alignment_issues(harness.output());
		assert(issues.len == expected[i], "%s", issues);
		if (issues.len)
		{
			String issue = string::tformat("%s", issues[0]);
			assert(issue.contains("-3.00 px: text"), "%s", issue);
		}
	}
}

fn void a_nested_background_alone_is_not_row_content()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		Painter painter = ui.painter;
		painter.rect_filled(rect::from_min_size({ 10, 10 }, { 80, 28 }), corner_radius::same(4), color32::BLUE);
		painter.rect_filled(rect::from_min_size({ 20, 10 }, { 60, 20 }), corner_radius::same(4), color32::BLACK);
	});
	defer harness.free();
	AlignmentIssue[] issues = egui_kittest::alignment_issues(harness.output());
	assert(!issues.len, "%s", issues);
}

fn void reports_near_misses_clipped_inside_the_background()
{
	NearMissCase[*] cases = {
		{ 1.0f, 0.0f, SAME, false },
		{ 1.0f, 0.5f, SAME, false },
		{ 2.0f, 0.5f, SAME, true },
		{ 1.0f, 1.0f, SAME, true },
		{ 1.0f, 5.5f, SAME, true },
		{ 1.0f, 7.0f, SAME, false },
		{ 1.0f, 1.0f, TIGHTER, true },
		{ 1.0f, 1.0f, LOOSER, false },
	};
	foreach (c : cases)
	{
		RowParams params = { c.offset, c.clip };
		Harness* harness = harness::builder().with_pixels_per_point(c.pixels_per_point).build_ui(&helpers::paint_row_ui, &params);
		defer harness.free();
		AlignmentIssue[] issues = egui_kittest::alignment_issues(harness.output());
		assert(issues.len == (usz)c.expected, "ppp %s offset %s clip %s: %s", c.pixels_per_point, c.offset, c.clip, issues);
		if (issues.len)
		{
			String issue = string::tformat("%s", issues[0]);
			assert(issue.contains("A centered label"), "%s", issue);
			float offset_px = c.offset * c.pixels_per_point;
			assert(issue.contains(string::tformat("+%.2f px", offset_px)), "%s", issue);
		}
	}
}

fn void a_background_needs_a_visible_fill_or_outline()
{
	BackgroundCase[*] cases = {
		{ color32::BLACK, stroke::NONE, 1 },
		{ color32::TRANSPARENT, stroke::new(1.0f, color32::WHITE), 1 },
		{ color32::TRANSPARENT, stroke::NONE, 0 },
	};
	foreach (c : cases)
	{
		Harness* harness = harness::new_ui(fn (Ui* ui, void* p) {
			BackgroundCase* c = p;
			Painter painter = ui.painter;
			Rect rect = rect::from_min_size({ 20, 20 }, { 24, 24 });
			painter.rect(rect, corner_radius::same(4), c.fill, c.stroke, INSIDE);
			painter.circle_filled(rect.center() + (Vec2){ 0, 2 }, 3.0f, color32::WHITE);
		}, &c);
		defer harness.free();
		AlignmentIssue[] issues = egui_kittest::alignment_issues(harness.output());
		assert(issues.len == c.expected, "%s", issues);
	}
}

fn void snapshot_alignment_check_can_be_disabled()
{
	RowParams params = { 2.0f, SAME };
	Harness* harness = harness::builder().renderer(lazy_renderer::none()).build_ui(&helpers::paint_row_ui, &params);
	defer harness.free();
	SnapshotOptions options = snapshot_options::new();
	for (int i = 0; i < 2; i++)
	{
		SnapshotError error;
		defer error.free();
		fault result = i == 0 ? @catch(harness.try_snapshot("shifted row", &error)) : @catch(harness.try_snapshot_options("shifted row", &options, &error));
		assert(result == egui_kittest::SNAPSHOT_PAINTED_VERTICAL_ALIGNMENT, "%s", result);
		assert(error.name == "shifted row");
		assert(error.issues.len == 2, "the issue and the failed crop render: %s", &error);
	}

	Harness* unchecked = harness::builder().with_painted_vertical_alignment_check(false).renderer(lazy_renderer::none())
		.build_ui(&helpers::paint_row_ui, &params);
	defer unchecked.free();
	assert(@catch(unchecked.try_snapshot("shifted row")) == egui_kittest::SNAPSHOT_RENDER_ERROR);
}

fn void snapshot_alignment_saves_crops()
{
	String directory = helpers::out_dir("alignment_crops");
	String default_path = string::tformat("%s/default", directory);
	String custom_path = string::tformat("%s/custom", directory);
	SnapshotOptions custom_options = snapshot_options::new().with_output_path(custom_path);
	GradientRenderer renderer;
	RowParams params = { 2.0f, SAME };
	Harness* harness = harness::builder()
		.with_options(snapshot_options::new().with_output_path(default_path))
		.with_pixels_per_point(2.0f)
		.with_size({ 200, 46 })
		.renderer(&renderer)
		.build_ui(&helpers::paint_row_ui, &params);
	defer harness.free();

	for (int i = 0; i < 2; i++)
	{
		SnapshotError error;
		defer error.free();
		fault result = i == 0 ? @catch(harness.try_snapshot("nested/row", &error)) : @catch(harness.try_snapshot_options("nested/row", &custom_options, &error));
		assert(result == egui_kittest::SNAPSHOT_PAINTED_VERTICAL_ALIGNMENT, "Expected an alignment error");
		String output_path = i == 0 ? default_path : custom_path;
		String path = string::tformat("%s/nested/row.alignment-1.new.png", output_path);
		String message = string::tformat("%s", &error);
		assert(message.contains("nested") && message.contains("row.alignment-1.new.png") && message.contains("Crop: "), "%s", message);
		RgbaImage crop = egui_kittest::open_image(path)!!;
		defer crop.free();
		assert(crop.width == 384 && crop.height == 84, "%d x %d", crop.width, crop.height);
		assert(helpers::pixel_at(&crop, 0, 0) == (char[4]){ 8, 8, 0, 255 });
	}
}

<* C3: `assert_painted_vertical_alignment` panics with the issues. *>
fn void assert_painted_vertical_alignment_panics()
{
	RowParams params = { 2.0f, SAME };
	Harness* centered = harness::new_ui(fn (Ui* ui, void* u) { helpers::paint_row(ui, 0.0f, SAME); });
	defer centered.free();
	centered.assert_painted_vertical_alignment();

	String message = helpers::@catch_panic()
	{
		Harness* harness = harness::builder().build_ui(&helpers::paint_row_ui, &params);
		harness.assert_painted_vertical_alignment();
	};
	assert(message.starts_with("Painted rows that are almost vertically centered:"), "%s", message);
	assert(message.contains("+2.00 px"), "%s", message);
}

// ---------------------------------------------------------------------------------------------------------------------
// missing_glyphs.rs

<* A private-use character no bundled font has a glyph for (Rust: `NO_FONT_HAS_THIS`). *>
const String NO_FONT_HAS_THIS = "\U0010FFFD";

fn void missing_glyph_panics_by_default()
{
	String message = helpers::@catch_panic()
	{
		Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label(NO_FONT_HAS_THIS); });
		harness.run();
	};
	assert(message.contains(`(U+10FFFD) in Proportional. Installed fonts: ["Ubuntu-Light"`) || message.contains(`U+10FFFD in Proportional. Installed fonts: ["Ubuntu-Light"`),
		"expected a missing glyph panic, got: %s", message);
}

fn void missing_glyph_is_allowed_on_request()
{
	Harness* harness = harness::builder().allow_missing_glyphs().build_ui(fn (Ui* ui, void* u) { ui.label(NO_FONT_HAS_THIS); });
	defer harness.free();
	harness.run();
}

<* `RecordingError`: the fault plus the data of Rust's variant, and Rust's `Display` messages. *>
fn void recording_error_has_the_rust_variant_data()
{
	String dir = helpers::out_dir("recording_error");
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label("Error"); });
	defer harness.free();

	RecordingError error = { .allocator = tmem };
	assert(@catch(harness.finish_recording(&error)) == egui_kittest::RECORDING_NOT_RECORDING);
	assert(error.is_err() && error.kind == egui_kittest::RECORDING_NOT_RECORDING);
	assert(string::tformat("%s", &error) == "No recording is running");

	harness.start_recording(egui_kittest::recording_options(string::tformat("%s/empty.mp4", dir), 10.0f));
	assert(@catch(harness.finish_recording(&error)) == egui_kittest::RECORDING_NO_FRAMES);
	assert(string::tformat("%s", &error) == "The recording contains no frames");

	// A file where the recording's directory should be: the directory can't be created (Rust: `RecordingError::Io`).
	String blocker = string::tformat("%s/blocker", dir);
	file::save(blocker, "not a directory")!!;
	RecordingOptions options = egui_kittest::recording_options(string::tformat("%s/sub/frames.mp4", blocker), 10.0f);
	options.format = PNG_FRAMES;
	harness.start_recording(options);
	harness.step();
	assert(@catch(harness.finish_recording(&error)) == egui_kittest::RECORDING_IO);
	assert(error.kind == egui_kittest::RECORDING_IO && error.err && error.path.starts_with(blocker), "%s", error.path);
	assert(string::tformat("%s", &error).starts_with(string::tformat("Failed to write %s", blocker)));
	error.free();
	assert(!error.is_err() && !error.path.len);
}
