<*
 Tests of egui_kittest's snapshot support: the PNG encoder, the dify image comparison, the CPU renderer and
 the snapshot files. Snapshot files are written to `<temp dir>/egui_kittest_snapshot_test`, never to tests/snapshots.
*>
module egui_kittest_snapshot_test @test;
import egui, egui_kittest, emath, ecolor, epaint, std::io, std::os::env, std::math @norecurse, std::time, std::core::mem::allocators;
import egui_kittest_snapshot_test::helpers;

<* A headless Context with a SoftwareRenderer (works without the Harness). *>
struct Frame
{
	Context ctx;
	RawInput raw;
	SoftwareRenderer* renderer;
	Rect button_rect;
}

fn void Frame.init(&self, Vec2 size = { 200, 100 }, float pixels_per_point = 1.0f)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, size);
	self.raw.pixels_per_point = pixels_per_point;
	self.renderer = software_renderer::new_boxed();
}

fn void Frame.free(&self)
{
	self.renderer.destroy();
	self.raw.free(mem);
	self.ctx.free();
}

<* Run one frame showing a central panel with a button, then render it. *>
fn RgbaImage Frame.run_button(&self)
{
	FullOutput out = self.ctx.run(&self.raw, fn void(Context* ctx, void* user)
	{
		Frame* f = user;
		central_panel::default_().show(ctx, fn void(Ui* ui, void* user)
		{
			Frame* f = user;
			f.button_rect = ui.button("Hello kittest").rect;
		}, f);
	}, self);
	self.raw.clear_events(mem);
	self.renderer.handle_delta(&out.textures_delta);
	return self.renderer.render(&self.ctx, &out)!!;
}

<* Run one frame of a busier UI (text styles, check boxes, a progress bar, a window), then render it. *>
fn RgbaImage Frame.run_gallery(&self)
{
	FullOutput out = self.ctx.run(&self.raw, fn void(Context* ctx, void* user)
	{
		central_panel::default_().show(ctx, fn void(Ui* ui, void* user)
		{
			ui.heading("Snapshot gallery");
			ui.label("The quick brown fox jumps over the lazy dog. 0123456789");
			bool on = true;
			bool off = false;
			ui.checkbox(&on, "Checked");
			ui.checkbox(&off, "Unchecked");
			ui.separator();
			ui.progress_bar(0.37f);
			ui.selectable_label(true, "Selected");
			ui.hyperlink("https://www.egui.rs");
		}, null);
		(void)window::new("A window").default_pos({ 300, 200 }).show(ctx, fn void(Ui* ui, void* user)
		{
			ui.label("Inside a window, with a shadow and rounded corners.");
			ui.small_button("Small");
		}, null);
	}, self);
	self.raw.clear_events(mem);
	self.renderer.handle_delta(&out.textures_delta);
	return self.renderer.render(&self.ctx, &out)!!;
}

<* A directory for test output, created if needed (allocated with tmem). *>
fn String Frame.out_dir(&self, String sub)
{
	String base = (String)path::temp_directory(tmem)!!;
	String dir = string::tformat("%s/egui_kittest_snapshot_test/%s", base, sub);
	(void)path::mkdir(dir, recursive: true);
	return dir;
}

// ---------------------------------------------------------------------------
// PNG

fn void png_round_trip()
{
	RgbaImage img = helpers::test_image(37, 23);
	defer img.free();
	char[] png = img.encode_png(mem);
	defer free(png.ptr);
	assert(png.len > 8 && png[1] == 'P' && png[2] == 'N' && png[3] == 'G');
	RgbaImage decoded = egui_kittest::decode_png(png)!!;
	defer decoded.free();
	assert(decoded.width == 37 && decoded.height == 23);
	foreach (i, c : img.pixels) assert(decoded.pixels[i] == c, "pixel byte %d differs", i);
}

fn void png_compresses_flat_images()
{
	RgbaImage img = { 400, 300, alloc::new_array(mem, char, 400 * 300 * 4), mem };
	defer img.free();
	char[] png = img.encode_png(mem);
	defer free(png.ptr);
	assert(png.len < 4000, "a flat 400x300 image should compress well, got %d bytes", png.len);
	RgbaImage decoded = egui_kittest::decode_png(png)!!;
	defer decoded.free();
	foreach (c : decoded.pixels) assert(c == 0);
}

// ---------------------------------------------------------------------------
// Diff (dify)

fn void diff_identical_images_pass()
{
	RgbaImage a = helpers::test_image(16, 16);
	defer a.free();
	RgbaImage b = a.copy();
	defer b.free();
	RgbaImage diff;
	assert(dify::get_results(&a, &b, 0.0f, true, &diff) == 0);
	assert(diff.pixels.len == 0, "no diff image when nothing differs");
}

fn void diff_small_change_is_below_threshold()
{
	RgbaImage a = { 8, 8, alloc::new_array(mem, char, 8 * 8 * 4), mem };
	defer a.free();
	foreach (&c : a.pixels) *c = 100;
	foreach (i, &c : a.pixels) if (i % 4 == 3) *c = 255;
	RgbaImage b = a.copy();
	defer b.free();
	// One channel of one pixel off by one: a squared YIQ distance well below 0.6.
	b.pixels[(3 * 8 + 3) * 4] = 101;
	assert(dify::get_results(&a, &b, 0.6f, true) == 0);
	// ... but above 0.
	assert(dify::get_results(&a, &b, 0.0f, true) == 1);
}

fn void diff_counts_different_pixels()
{
	RgbaImage a = { 8, 8, alloc::new_array(mem, char, 8 * 8 * 4), mem };
	defer a.free();
	foreach (i, &c : a.pixels) *c = i % 4 == 3 ? 255 : 0;
	RgbaImage b = a.copy();
	defer b.free();
	// A white 2x2 block in a black image.
	for (uint y = 2; y < 4; y++) for (uint x = 2; x < 4; x++) b.pixels[(y * 8 + x) * 4 : 3] = 255;
	RgbaImage diff;
	int n = dify::get_results(&a, &b, 0.6f, true, &diff);
	defer diff.free();
	assert(n == 4, "expected 4 failing pixels, got %d", n);
	assert(diff.width == 8 && diff.height == 8);
	char[] red = diff.pixels[(2 * 8 + 2) * 4 : 4];
	assert(red[0] == 255 && red[1] == 0 && red[2] == 0 && red[3] == 255, "failing pixels are red");
	char[] untouched = diff.pixels[0 : 4];
	assert(untouched[3] == 0, "unchanged pixels stay transparent");
}

fn void diff_yiq_distance()
{
	Yiq black = dify::yiq_from_rgba_with_pos({ 0, 0, 0, 255 }, 0);
	Yiq white = dify::yiq_from_rgba_with_pos({ 255, 255, 255, 255 }, 0);
	float d = black.squared_distance(white);
	assert(d > 32000.0f && d < dify::MAX_YIQ_POSSIBLE_DELTA + 1.0f, "black/white distance %f", d);
	assert(white.squared_distance(black) == -d, "a brighter self gives a negative distance");
	// Fully transparent pixels compare equal whatever their color.
	Yiq t0 = dify::yiq_from_rgba_with_pos({ 0, 0, 0, 0 }, 42);
	Yiq t1 = dify::yiq_from_rgba_with_pos({ 255, 0, 0, 0 }, 42);
	assert(t0.squared_distance(t1) == 0.0f);
}

// ---------------------------------------------------------------------------
// Renderer

fn void renderer_draws_a_button()
{
	Frame f;
	f.init();
	defer f.free();
	for (int i = 0; i < 2; i++)
	{
		RgbaImage img = f.run_button();
		img.free();
	}
	RgbaImage img = f.run_button();
	defer img.free();
	assert(img.width == 200 && img.height == 100);

	// The panel fill covers the background.
	Color32 panel = f.ctx.style.visuals.panel_fill;
	char[] corner = img.pixels[((sz)95 * 200 + 195) * 4 : 4];
	assert(corner[0] == panel[0] && corner[1] == panel[1] && corner[2] == panel[2] && corner[3] == 255,
		"background %s should be the panel fill %s", corner, panel);

	// The button (frame and text) differs from the panel.
	Rect r = f.button_rect;
	assert(r.width() > 20 && r.height() > 10);
	int different;
	int brighter;
	for (uint y = (uint)r.min.y; y < (uint)r.max.y; y++)
	{
		for (uint x = (uint)r.min.x; x < (uint)r.max.x; x++)
		{
			char[] p = img.pixels[((sz)y * 200 + x) * 4 : 4];
			if (p[0] != panel[0] || p[1] != panel[1] || p[2] != panel[2]) different++;
			if (p[0] > 150) brighter++; // text pixels
		}
	}
	assert(different > (int)(r.width() * r.height() / 2), "the button fill should cover the button, %d pixels", different);
	assert(brighter > 10, "the label should be visible, %d bright pixels", brighter);
}

fn void renderer_scales_with_pixels_per_point()
{
	Frame f;
	f.init({ 100, 50 }, 2.0f);
	defer f.free();
	RgbaImage img = f.run_button();
	img.free();
	img = f.run_button();
	defer img.free();
	assert(img.width == 200 && img.height == 100);
}

<* Two triangles sharing an edge, both half transparent: every covered pixel must be blended exactly once. *>
fn void renderer_fill_rule_has_no_double_blending()
{
	Frame f;
	f.init({ 64, 64 });
	defer f.free();
	RgbaImage first = f.run_button(); // uploads the font texture (with the white texel)
	first.free();

	Mesh mesh = mesh::new(tmem);
	Color32 half = { 64, 0, 0, 128 }; // premultiplied
	// A quad split along an irregular diagonal, plus a fan around a center point.
	mesh.colored_vertex({ 3.3f, 2.7f }, half);
	mesh.colored_vertex({ 40.6f, 4.1f }, half);
	mesh.colored_vertex({ 37.2f, 30.9f }, half);
	mesh.colored_vertex({ 5.5f, 33.25f }, half);
	mesh.add_triangle(0, 1, 2);
	mesh.add_triangle(0, 3, 2); // opposite winding
	Pos2 c = { 48.5f, 48.5f };
	mesh.colored_vertex(c, half); // 4
	for (int i = 0; i < 6; i++)
	{
		float a = (float)i * 1.0471976f;
		mesh.colored_vertex(c + (Vec2){ math::cos(a), math::sin(a) } * 12.3f, half);
	}
	for (uint i = 0; i < 6; i++) mesh.add_triangle(4, 5 + i, 5 + (i + 1) % 6);

	FullOutput out;
	out.shapes.init(tmem);
	out.shapes.push(clipped_shape::new(rect::EVERYTHING, shape::mesh(mesh)));
	out.pixels_per_point = 1.0f;
	RgbaImage img = f.renderer.render(&f.ctx, &out)!!;
	defer img.free();
	int covered;
	for (sz i = 0; i < img.pixels.len; i += 4)
	{
		char a = img.pixels[i + 3];
		assert(a == 0 || a == 128, "pixel %d has alpha %d: blended twice", i / 4, a);
		if (a == 128)
		{
			covered++;
			assert(img.pixels[i] == 64 && img.pixels[i + 1] == 0, "pixel %d color", i / 4);
		}
	}
	assert(covered > 1000, "covered %d", covered);
}

fn void renderer_handles_partial_texture_updates()
{
	Frame f;
	f.init({ 16, 16 });
	defer f.free();
	RgbaImage first = f.run_button();
	first.free();

	TextureId id = texture_id::user(7);
	Color32[16] white;
	foreach (&p : white) *p = { 255, 255, 255, 255 };
	Color32[4] red = { { 255, 0, 0, 255 }, { 255, 0, 0, 255 }, { 255, 0, 0, 255 }, { 255, 0, 0, 255 } };
	TexturesDelta delta;
	delta.init(tmem);
	delta.push(id, image_delta::full({ .size = { 4, 4 }, .pixels = &white }, texture_options::NEAREST));
	delta.push(id, image_delta::partial({ 2, 2 }, { .size = { 2, 2 }, .pixels = &red }, texture_options::NEAREST));
	f.renderer.handle_delta(&delta);

	Mesh mesh = mesh::with_texture(tmem, id);
	mesh.add_rect_with_uv(rect::from_min_size({ 0, 0 }, { 16, 16 }), { { 0, 0 }, { 1, 1 } }, color32::WHITE);
	FullOutput out;
	out.shapes.init(tmem);
	out.shapes.push(clipped_shape::new(rect::EVERYTHING, shape::mesh(mesh)));
	out.pixels_per_point = 1.0f;
	RgbaImage img = f.renderer.render(&f.ctx, &out)!!;
	defer img.free();
	char[] top_left = img.pixels[0 : 4];
	char[] bottom_right = img.pixels[((sz)15 * 16 + 15) * 4 : 4];
	assert(top_left[0] == 255 && top_left[1] == 255, "white texel, got %s", top_left);
	assert(bottom_right[0] == 255 && bottom_right[1] == 0, "red texel from the partial update, got %s", bottom_right);

	// Freed textures are no longer drawn.
	TexturesDelta free_delta;
	free_delta.init(tmem);
	free_delta.free_id(id);
	f.renderer.handle_delta(&free_delta);
	RgbaImage after = f.renderer.render(&f.ctx, &out)!!;
	defer after.free();
	assert(after.pixels[3] == 0, "a mesh with a missing texture is skipped");
}

<* A busy 800x600 frame at a fractional scale: fast enough, and written out for the cross-platform comparison. *>
fn void renderer_complex_frame()
{
	Frame f;
	f.init({ 640, 480 }, 1.25f);
	defer f.free();
	for (int i = 0; i < 3; i++)
	{
		RgbaImage img = f.run_gallery();
		img.free();
	}
	Clock clock = clock::now();
	RgbaImage img = f.run_gallery();
	defer img.free();
	long ms = clock.mark().to_ms();
	assert(img.width == 800 && img.height == 600);
	assert(ms < 1000, "rendering took %d ms", ms);
	img.save(string::tformat("%s/complex_frame.png", f.out_dir("")))!!;
}

// ---------------------------------------------------------------------------
// Snapshots

fn void snapshot_missing_baseline_fails()
{
	if (helpers::update_snapshots_set()) return;
	Frame f;
	String dir = f.out_dir("missing");
	SnapshotOptions options = snapshot_options::new().with_output_path(dir);
	String new_path = string::tformat("%s/does_not_exist.new.png", dir);
	(void)file::delete(string::tformat("%s/does_not_exist.png", dir));

	RgbaImage img = helpers::test_image(8, 8);
	defer img.free();
	SnapshotError error;
	defer error.free();
	if (catch err = egui_kittest::try_image_snapshot_options(&img, "does_not_exist", &options, &error))
	{
		assert(err == egui_kittest::SNAPSHOT_OPEN);
		assert(error.kind == egui_kittest::SNAPSHOT_OPEN);
		assert(error.err == io::FILE_NOT_FOUND);
		String message = string::tformat("%s", &error);
		assert(message.starts_with("Missing snapshot: "), "message: %s", message);
		assert(message.contains("UPDATE_SNAPSHOTS=1"), "message: %s", message);
		assert(file::exists(new_path), "the new image is written next to the missing snapshot");
		return;
	}
	assert(false, "a missing baseline must fail");
}

fn void snapshot_round_trip()
{
	if (helpers::update_snapshots_set()) return;
	Frame f;
	f.init();
	defer f.free();
	String dir = f.out_dir("round_trip");
	SnapshotOptions options = snapshot_options::new().with_output_path(dir);
	RgbaImage img = f.run_button();
	img.free();
	img = f.run_button();
	defer img.free();

	// Write the baseline (in a subfolder) as UPDATE_SNAPSHOTS would.
	(void)path::mkdir(string::tformat("%s/sub", dir), recursive: true);
	String baseline = string::tformat("%s/sub/button.png", dir);
	img.save(baseline)!!;

	// The same image passes and leaves no new or diff files.
	SnapshotError error;
	defer error.free();
	egui_kittest::try_image_snapshot_options(&img, "sub/button", &options, &error)!!;
	assert(!error.is_err());
	assert(!file::exists(string::tformat("%s/sub/button.new.png", dir)));
	assert(!file::exists(string::tformat("%s/sub/button.diff.png", dir)));

	// A changed image fails with a diff.
	RgbaImage changed = img.copy();
	defer changed.free();
	for (sz y = 10; y < 20; y++) for (sz x = 100; x < 120; x++) changed.pixels[(y * changed.width + x) * 4 : 3] = 255;
	if (catch err = egui_kittest::try_image_snapshot_options(&changed, "sub/button", &options, &error))
	{
		assert(err == egui_kittest::SNAPSHOT_DIFF);
		assert(error.diff == 200, "diff %d", error.diff);
		assert(error.name == "sub/button");
		assert(error.failing_pixels_by_threshold[0].threshold == 0.0f && error.failing_pixels_by_threshold[0].count == 200);
		assert(file::exists(string::tformat("%s/sub/button.new.png", dir)));
		assert(file::exists(string::tformat("%s/sub/button.diff.png", dir)));
		String message = string::tformat("%s", &error);
		assert(message.starts_with("'sub/button' Image did not match snapshot. Diff: 200, "), "message: %s", message);
		assert(message.contains("Failing pixels by threshold: 0.0: 200"), "message: %s", message);
	}
	else
	{
		assert(false, "a changed image must fail");
	}
	error.free();

	// Allowing enough failing pixels makes it pass.
	SnapshotOptions lenient = options.with_max_failed_pixels(200);
	egui_kittest::try_image_snapshot_options(&changed, "sub/button", &lenient, &error)!!;

	// The stored baseline decodes to the rendered image.
	RgbaImage stored = egui_kittest::open_image(baseline)!!;
	defer stored.free();
	assert(stored.width == img.width && stored.height == img.height);
	foreach (i, c : img.pixels) assert(stored.pixels[i] == c);

	// Write the frame for the cross-platform comparison (see the report of the port).
	img.save(string::tformat("%s/button_frame.png", f.out_dir("")))!!;
}

fn void snapshot_size_mismatch()
{
	if (helpers::update_snapshots_set()) return;
	Frame f;
	String dir = f.out_dir("size");
	SnapshotOptions options = snapshot_options::new().with_output_path(dir);
	RgbaImage small = helpers::test_image(10, 10);
	defer small.free();
	small.save(string::tformat("%s/sized.png", dir))!!;
	RgbaImage big = helpers::test_image(12, 10);
	defer big.free();
	SnapshotError error;
	defer error.free();
	if (catch err = egui_kittest::try_image_snapshot_options(&big, "sized", &options, &error))
	{
		assert(err == egui_kittest::SNAPSHOT_SIZE_MISMATCH);
		assert(error.expected == (uint[<2>]){ 10, 10 } && error.actual == (uint[<2>]){ 12, 10 });
		String message = string::tformat("%s", &error);
		assert(message.starts_with("'sized' Image size did not match snapshot. Expected: (10, 10), Actual: (12, 10)."), "message: %s", message);
		return;
	}
	assert(false, "a size mismatch must fail");
}

fn void snapshot_results_collect_errors()
{
	SnapshotResults results = snapshot_results::new();
	defer results.free();
	assert(!results.has_errors());
	assert(@ok(results.into_result()));
	SnapshotError none;
	results.add(&none);
	assert(!results.has_errors() && !results.handled);

	SnapshotError error = { .kind = egui_kittest::SNAPSHOT_SIZE_MISMATCH, .name = "a".copy(mem), .expected = { 1, 2 }, .actual = { 3, 4 } };
	results.add(&error);
	assert(!error.is_err(), "add takes the error");
	assert(results.has_errors());
	if (catch err = results.into_result()) assert(err == egui_kittest::SNAPSHOT_SIZE_MISMATCH);

	SnapshotResults other = snapshot_results::new();
	SnapshotError e2 = { .kind = egui_kittest::SNAPSHOT_RENDER_ERROR, .err = egui_kittest::RENDER_ZERO_SIZE };
	other.add(&e2);
	results.extend(&other);
	assert(!other.has_errors());
	assert(results.errors.len() == 2);
	String message = string::tformat("%s", &results);
	assert(message.starts_with("Snapshot errors:\n  'a' Image size did not match snapshot."), "message: %s", message);
	assert(message.contains("Error rendering image: "), "message: %s", message);
}

<* The errors live in the results' allocator, not in tmem: they survive the pools they were added in. *>
fn void snapshot_results_outlive_pools()
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	SnapshotResults results = snapshot_results::new(&tracker);
	@pool()
	{
		SnapshotError error = { .kind = egui_kittest::SNAPSHOT_RENDER_ERROR, .err = egui_kittest::RENDER_ZERO_SIZE };
		results.add(&error);
	};
	@pool()
	{
		for (int i = 0; i < 1000; i++) (void)string::tformat("overwrite the temp memory %d", i);
	};
	assert(results.errors.len() == 1 && results.errors[0].kind == egui_kittest::SNAPSHOT_RENDER_ERROR);
	assert(tracker.allocation_count() > 0, "the errors use the results' allocator");
	results.free();
	assert(tracker.allocation_count() == 0);
}

<*
 The output of a step lives in the harness's own frame arena: it stays valid after the caller's `@pool` that ran
 the step, and everything the harness allocates is released by `Harness.free`.
*>
fn void harness_output_outlives_caller_pool()
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Harness* h = harness::builder().with_allocator(&tracker).build_ui(fn (Ui* ui, void* u) {
		ui.label("Hello arena");
	});
	@pool()
	{
		h.step();
	};
	@pool()
	{
		for (int i = 0; i < 1000; i++) (void)string::tformat("overwrite the temp memory %d", i);
	};
	assert(h.get_output().shapes.len() > 0);
	RgbaImage image = h.render()!!;
	assert(image.width == 800 && image.height == 600);
	image.free();
	(void)h.get_by_label("Hello arena");
	assert(tracker.allocation_count() > 0, "the harness uses its allocator");
	h.free();
	assert(tracker.allocation_count() == 0, "%d allocations left after Harness.free", tracker.allocation_count());
}

fn void snapshot_options_builder()
{
	SnapshotOptions o = snapshot_options::new();
	assert(o.threshold_ == 0.6f && o.max_failed_pixels_ == 0 && o.output_path_ == "tests/snapshots");
	o = o.with_os_threshold(os_threshold_f32::new(1.0f).with_windows(2.0f).with_linux(3.0f).with_macos(4.0f))
		.with_os_max_failed_pixels(os_threshold_usz::default_().with_windows(5).with_linux(6).with_macos(7));
	$switch:
		$case env::WIN32: assert(o.threshold_ == 2.0f && o.max_failed_pixels_ == 5);
		$case env::LINUX: assert(o.threshold_ == 3.0f && o.max_failed_pixels_ == 6);
		$case env::DARWIN: assert(o.threshold_ == 4.0f && o.max_failed_pixels_ == 7);
	$endswitch
}

// ---------------------------------------------------------------------------

<* Helpers (outside the @test section, which only allows test functions). *>
module egui_kittest_snapshot_test::helpers;
import egui_kittest, std::os::env;

<* An image with a gradient, some transparency and a checker pattern. *>
fn RgbaImage test_image(uint w, uint h)
{
	RgbaImage img = { w, h, alloc::alloc_array(mem, char, (sz)w * h * 4), mem };
	for (uint y = 0; y < h; y++)
	{
		for (uint x = 0; x < w; x++)
		{
			char* p = &img.pixels[((sz)y * w + x) * 4];
			p[0] = (char)(x * 7);
			p[1] = (char)(y * 11);
			p[2] = ((x / 4 + y / 4) % 2) ? 200 : 30;
			p[3] = (char)(255 - x);
		}
	}
	return img;
}

fn bool update_snapshots_set() => @pool()
{
	return @ok(env::tget_var("UPDATE_SNAPSHOTS"));
}
