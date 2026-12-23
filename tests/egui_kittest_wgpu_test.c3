<*
 Tests of the wgpu test renderer of egui_kittest (Rust: `egui_kittest/src/wgpu.rs`, `texture_to_image.rs`), built with
 the feature EGUI_WGPU (see the README for the command). Without a usable wgpu adapter (no GPU and no software
 rasterizer), each test prints why and returns.
*>
module egui_kittest_wgpu_test::helpers;
import egui_kittest, std::io;

<* A wgpu renderer, or null (and a note) when no adapter is available. *>
fn WgpuTestRenderer* try_renderer()
{
	WgpuTestRenderer*? r = wgpu_test_renderer::try_new();
	if (catch err = r)
	{
		io::eprintfn("egui_kittest_wgpu_test: no wgpu device (%s), skipped", err);
		return null;
	}
	return r;
}

module egui_kittest_wgpu_test @test;
import egui, egui_kittest, egui_kittest::dify, egui_wgpu, egui_kittest_wgpu_test::helpers;

fn void wgpu_renderer_matches_the_software_renderer()
{
	WgpuTestRenderer* renderer = helpers::try_renderer();
	if (!renderer) return;
	UiFn ui_fn = fn (Ui* ui, void* u) {
		ui.heading("wgpu");
		ui.label("The quick brown fox jumps over the lazy dog.");
		ui.button("A button");
		bool on = true;
		ui.checkbox(&on, "Checked");
	};
	Harness* gpu = harness::builder().with_size({ 300, 160 }).renderer(renderer).build_ui(ui_fn);
	defer gpu.free();
	Harness* cpu = harness::builder().with_size({ 300, 160 }).build_ui(ui_fn);
	defer cpu.free();

	RgbaImage a = gpu.render()!!;
	defer a.free();
	RgbaImage b = cpu.render()!!;
	defer b.free();
	assert(a.width == 300 && a.height == 160, "%d x %d", a.width, a.height);
	// The GPU rasterizes edges and blends slightly differently: compare with egui_kittest's default threshold.
	int different = dify::get_results(&a, &b, 0.6f, true);
	assert(different < 300 * 160 / 50, "%d pixels differ", different);
}

fn void wgpu_renderer_respects_pixels_per_point()
{
	WgpuTestRenderer* renderer = helpers::try_renderer();
	if (!renderer) return;
	Harness* h = harness::builder().with_size({ 50, 20 }).with_pixels_per_point(2.0f).renderer(renderer)
		.build_ui(fn (Ui* ui, void* u) { ui.label("ppp"); });
	defer h.free();
	RgbaImage img = h.render()!!;
	defer img.free();
	// 100 * 4 bytes per row is not a multiple of 256: the readback rows were unpadded.
	assert(img.width == 100 && img.height == 40 && img.pixels.len == 100 * 40 * 4);
}

fn void wgpu_render_options_are_kept_by_the_builder()
{
	HarnessBuilder b = harness::builder();
	assert(b.render_options.msaa_samples == 1 && !b.render_options.dithering, "PREDICTABLE by default");
	b = b.with_render_options(egui_wgpu::DEFAULT_RENDERER_OPTIONS);
	assert(b.render_options.dithering);
}
