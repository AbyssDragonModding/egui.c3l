<*
 Tests of the eframe support of egui_kittest (Rust: the `eframe` feature: `HarnessBuilder::build_eframe`,
 `Harness::new_eframe`, `Harness::spawn_eframe_app`), built with the feature EGUI_KITTEST_EFRAME and the eframe sources
 (see the README for the command). Rust has no tests of its own for these; egui_demo_app's kittest tests use them.
*>
module egui_kittest_eframe_test::helpers;
import egui, eframe, egui_kittest;

<* An eframe app with a counter (Rust: the typical `eframe::App` under test). *>
struct CounterApp (eframe::App)
{
	int count;
	int logic_calls;
	int update_calls;
	bool built;
	bool has_render_state;
}

fn void CounterApp.logic(&self, Context* ctx, eframe::Frame* frame) @dynamic => self.logic_calls++;

fn void CounterApp.update(&self, Context* ctx, eframe::Frame* frame) @dynamic => self.update_calls++;

fn void CounterApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	central_panel::default_().show_inside(ui, fn (Ui* ui, void* user) {
		CounterApp* app = user;
		ui.label(string::tformat("Count: %d", app.count));
		if (ui.button("Increment").clicked()) app.count++;
	}, self);
}

<* The `AppCreator`: `user` is the app to hand out. *>
fn eframe::App? create_counter(eframe::CreationContext* cc, void* user)
{
	CounterApp* app = user;
	app.built = cc.egui_ctx != null;
	return app;
}

module egui_kittest_eframe_test @test;
import egui, eframe, egui_kittest, egui_kittest_eframe_test::helpers;

fn void build_eframe_runs_the_app()
{
	CounterApp app;
	Harness* harness = harness::new_eframe(&helpers::create_counter, &app);
	defer harness.free();
	assert(app.built, "the creator got the harness context");
	assert(app.logic_calls > 0 && app.update_calls == app.logic_calls, "logic and update run every pass");
	harness.get_by_label("Count: 0");
	harness.get_by_label("Increment").click();
	harness.run();
	assert(app.count == 1);
	harness.get_by_label("Count: 1");
	eframe::App kept = harness.eframe_app()!!;
	assert(kept.ptr == &app, "the app is reachable from the harness");
	assert(@ok(harness.eframe_frame()));
}

fn void build_eframe_with_builder_options()
{
	CounterApp app;
	Harness* harness = harness::builder().with_size({ 200, 100 }).with_pixels_per_point(2.0f)
		.build_eframe(&helpers::create_counter, &app);
	defer harness.free();
	RgbaImage image = harness.render()!!;
	defer image.free();
	assert(image.width == 400 && image.height == 200, "%d x %d", image.width, image.height);
}

fn void ui_harness_has_no_eframe_app()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label("plain"); });
	defer harness.free();
	assert(@catch(harness.eframe_app()) == NOT_FOUND);
	assert(@catch(harness.eframe_frame()) == NOT_FOUND);
}

<*
 `spawn_eframe_app` opens a real window; this test only runs it without a renderer compiled in, where eframe returns
 NO_RENDERER at once (the harness is freed either way).
*>
fn void spawn_eframe_app_needs_a_renderer()
{
	$if !$feat(EGUI_GLOW) && !$feat(EGUI_WGPU) && !$feat(EGUI_VULKAN):
		Harness* harness = harness::new_ui(fn (Ui* ui, void* u) { ui.label("spawned"); });
		assert(@catch(harness.spawn_eframe_app()) == eframe::NO_RENDERER);
	$endif
}
