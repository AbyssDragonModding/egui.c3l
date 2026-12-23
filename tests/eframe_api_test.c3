<*
 Tests of the eframe public API that need no window or renderer: Renderer parsing, NativeOptions defaults,
 web helpers (percent decoding, query maps, Location, logger, panic handler), try_get_value, storage_dir, the
 kittest Frame / CreationContext, the App pass (hooks, logic, ui) and icon PNG encoding / decoding.
 See README "Tests" for the command (egui_win32 / egui_x11 / egui_cocoa per OS).
*>
module eframe_api_test @test;
import eframe, eframe::renderer, eframe::native_options, eframe::frame, eframe::creation_context;
import eframe::embedded_views, eframe::icon_data, eframe::web, eframe::web::web_logger, eframe::web::panic_summary;
import egui, emath, ecolor, epaint, raw_window_handle, egui_extras::png, std::io, std::math, std::core::log, std::collections::list;

fn void renderer_names_and_parsing()
{
	assert(eframe::Renderer.VULKAN.name() == "vulkan");
	assert(eframe::Renderer.GLOW.name() == "glow");
	assert(eframe::Renderer.WGPU.name() == "wgpu");
	assert(string::tformat("%s", eframe::Renderer.GLOW) == "glow");
	// No renderer feature is enabled in this test build: every name is "not compiled in".
	assert(@catch(renderer::from_str("vulkan")) == eframe::UNKNOWN_RENDERER);
	assert(@catch(renderer::from_str("opengl")) == eframe::UNKNOWN_RENDERER);
	assert(@catch(renderer::from_str("")) == eframe::UNKNOWN_RENDERER);
}

fn void native_options_defaults()
{
	eframe::NativeOptions o = native_options::default_();
	assert(o.depth_buffer == 0 && o.stencil_buffer == 0 && o.multisampling == 0);
	assert(o.run_and_return);
	assert(o.persist_window);
	assert(o.dithering);
	assert(o.clipboard_shortcuts);
	assert(o.centered == false);
	assert(o.window_builder == null);
	assert(o.renderer_fallback);
	assert(o.renderer == renderer::default_());
}

fn void percent_decode_cases()
{
	assert(web::percent_decode("abc", tmem) == "abc");
	assert(web::percent_decode("a%20b", tmem) == "a b");
	assert(web::percent_decode("%41%42%43", tmem) == "ABC");
	assert(web::percent_decode("%e2%82%ac", tmem) == "€");
	assert(web::percent_decode("100%", tmem) == "100%");        // dangling '%' is kept
	assert(web::percent_decode("%zz", tmem) == "%zz");          // not hex: kept
	assert(web::percent_decode("a+b", tmem) == "a+b");          // '+' is not a space (Rust's percent_decode)
	assert(web::percent_decode("%ff", tmem) == "\uFFFD");       // invalid UTF-8 -> U+FFFD (from_utf8_lossy)
}

fn void query_map_parsing()
{
	List{eframe::QueryEntry} map = web::parse_query_map("foo=bar&baz=1&foo=qux&empty&x=a%20b", tmem);
	defer web::free_query_map(&map, tmem);
	assert(map.len() == 4);
	// Sorted by key (Rust: BTreeMap).
	assert(map[0].key == "baz" && map[0].values.len() == 1 && map[0].values[0] == "1");
	assert(map[1].key == "empty" && map[1].values.len() == 1 && map[1].values[0] == "");
	assert(map[2].key == "foo" && map[2].values.len() == 2 && map[2].values[0] == "bar" && map[2].values[1] == "qux");
	assert(map[3].key == "x" && map[3].values[0] == "a b");

	List{eframe::QueryEntry} none = web::parse_query_map("", tmem);
	defer web::free_query_map(&none, tmem);
	assert(none.len() == 0);
}

fn void location_from_url_parts()
{
	eframe::Location loc = web::location_from_url("http://localhost:8080/app/index.html?renderer=glow&x=1#frag", mem);
	defer loc.free(mem);
	assert(loc.protocol == "http:");
	assert(loc.host == "localhost:8080");
	assert(loc.hostname == "localhost");
	assert(loc.port == "8080");
	assert(loc.hash == "#frag");
	assert(loc.query == "renderer=glow&x=1");
	assert(loc.origin == "http://localhost:8080");
	String[] r = loc.query_values("renderer")!!;
	assert(r.len == 1 && r[0] == "glow");
	assert(@catch(loc.query_values("missing")) == NOT_FOUND);
}

fn void shorten_file_path_cases()
{
	// Rust's web_logger::test_shorten_file_path.
	assert(web::shorten_file_path("/Users/emilk/.cargo/registry/src/github.com-1ecc6299db9ec823/tokio-1.24.1/src/runtime/runtime.rs")
		== "tokio-1.24.1/src/runtime/runtime.rs");
	assert(web::shorten_file_path("crates/rerun/src/main.rs") == "rerun/src/main.rs");
	assert(web::shorten_file_path("/rustc/d5a82bbd26e1ad8b7401f6a718a9c57c96905483/library/core/src/ops/function.rs")
		== "core/src/ops/function.rs");
	assert(web::shorten_file_path("/weird/path/file.rs") == "/weird/path/file.rs");
}

fn void web_logger_filter_and_format()
{
	web::WebLogger logger = web_logger::new(WARN);
	assert(!logger.enabled(DEBUG));
	assert(!logger.enabled(INFO));
	assert(logger.enabled(WARN));
	assert(logger.enabled(ERROR));
	String line = logger.format_record(tmem, log::CATEGORY_APPLICATION, "/home/me/proj/src/main.c3", 12, "hi");
	assert(line.ends_with("proj/src/main.c3:12: hi"), "%s", line);
	String bare = logger.format_record(tmem, log::CATEGORY_APPLICATION, "", 0, "hi");
	assert(bare.ends_with("] hi"), "%s", bare);
}

fn void panic_handler_records_first_panic()
{
	web::reset_panic();
	web::PanicHandler h;
	assert(!h.has_panicked());
	assert(@catch(h.panic_summary()) == web::NO_PANIC);
	web::record_panic("boom", "do_it", "src/x.c3", 7);
	web::record_panic("second", "other", "src/y.c3", 9);   // only the first one is kept
	assert(h.has_panicked());
	web::PanicSummary s = h.panic_summary()!!;
	assert(s.message() == "boom");
	assert(s.callstack().contains("do_it"));
	assert(s.callstack().contains("src/x.c3:7"));
	web::reset_panic();
	assert(!h.has_panicked());

	web::PanicSummary made = panic_summary::new("msg", "here");
	defer made.free();
	assert(made.message() == "msg" && made.callstack() == "here");

	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	web::PanicSummary tracked = panic_summary::new("msg", "here", &tracker);
	assert(tracker.allocation_count() == 2);
	tracked.free();
	assert(tracker.allocation_count() == 0, "freed with the allocator it was made with");
}

// ---- try_get_value (Rust: epi.rs tests)

struct MemoryStorage (eframe::Storage)
{
	List{String} keys;
	List{String} values;
}

fn String? MemoryStorage.get_string(&self, String key) @dynamic
{
	foreach (i, k : self.keys) if (k == key) return self.values[i];
	return eframe::NO_SUCH_KEY~;
}

fn void MemoryStorage.set_string(&self, String key, String value) @dynamic
{
	foreach (i, k : self.keys)
	{
		if (k == key) { self.values[i].free(mem); self.values[i] = value.copy(mem); return; }
	}
	self.keys.push(key.copy(mem));
	self.values.push(value.copy(mem));
}

fn void MemoryStorage.init(&self)
{
	self.keys.init(mem);
	self.values.init(mem);
}

fn void MemoryStorage.free(&self)
{
	foreach (k : self.keys) k.free(mem);
	foreach (v : self.values) v.free(mem);
	self.keys.free();
	self.values.free();
}

fn void MemoryStorage.remove_string(&self, String key) @dynamic {}
fn void? MemoryStorage.flush(&self) @dynamic {}

fn void try_get_value_missing_key()
{
	MemoryStorage s;
	s.init();
	defer s.free();
	assert(@catch(eframe::try_get_value(&s, "missing", uint)) == eframe::NO_SUCH_KEY);
	assert(@catch(eframe::get_value(&s, "missing", uint)) == eframe::NO_SUCH_KEY);
}

fn void try_get_value_valid_value()
{
	MemoryStorage s;
	s.init();
	defer s.free();
	eframe::set_value(&s, "value", 42u);
	assert(eframe::try_get_value(&s, "value", uint)!! == 42);
	assert(eframe::get_value(&s, "value", uint)!! == 42);
}

fn void try_get_value_invalid_value()
{
	MemoryStorage s;
	s.init();
	defer s.free();
	foreach (value : (String[]){ "(", "\"not a number\"", "-1", "4294967296" })
	{
		s.set_string("value", value);
		assert(@catch(eframe::try_get_value(&s, "value", uint)) == eframe::INVALID_VALUE, "%s", value);
		assert(@catch(eframe::get_value(&s, "value", uint)) == eframe::NO_SUCH_KEY);
		assert(s.get_string("value")!! == value);   // the broken value is left alone
	}
}

fn void storage_dir_rules()
{
	String? dir = eframe::storage_dir("My App", tmem);
	if (try d = dir)
	{
		$switch:
			$case env::WIN32:
				assert(d.ends_with("\\My App\\data"), "%s", d);
			$case env::DARWIN:
				assert(d.ends_with("/Library/Application Support/My-App"), "%s", d);
			$default:
				assert(d.ends_with("/myapp"), "%s", d);
		$endswitch
	}
}

// ---- Frame / CreationContext without a window (Rust: `_new_kittest`)

fn void kittest_frame_and_creation_context()
{
	eframe::Frame f = frame::new_kittest();
	assert(!f.is_web());
	assert(@catch(f.storage()) == eframe::NO_STORAGE);
	assert(@catch(f.window_handle()) == eframe::NO_WINDOW_HANDLE);
	assert(@catch(f.take_activation_token()) == eframe::NO_ACTIVATION_TOKEN);
	assert(!f.info().has_cpu_usage);
	f.close();          // no backend: nothing happens
	assert(!f.is_minimized());

	Context ctx;
	ctx.init();
	defer ctx.free();
	eframe::CreationContext cc = creation_context::new_kittest(&ctx);
	assert(cc.egui_ctx == &ctx);
	assert(cc.storage == null);
	assert(@catch(cc.window_handle()) == eframe::NO_WINDOW_HANDLE);

	eframe::EmbeddedViews attached = embedded_views::new(raw_window_handle::win32_window_handle((void*)1, (void*)2));
	assert(attached.window_handle()!!.window == 2);
	assert(@catch(embedded_views::detached().window_handle()) == eframe::NO_WINDOW_HANDLE);
}

// ---- One App pass: raw_input_hook -> logic -> update -> ui -> output_hook

struct HookApp (eframe::App)
{
	int[8] order;
	int n;
	bool saw_ui_rect;
}

fn void HookApp.raw_input_hook(&self, Context* ctx, RawInput* raw) @dynamic { self.order[self.n++] = 1; }
fn void HookApp.logic(&self, Context* ctx, eframe::Frame* frame) @dynamic { self.order[self.n++] = 2; }
fn void HookApp.update(&self, Context* ctx, eframe::Frame* frame) @dynamic { self.order[self.n++] = 3; }
fn void HookApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	self.order[self.n++] = 4;
	self.saw_ui_rect = ui.max_rect().width() > 0;
	ui.label("hello");
}
fn void HookApp.output_hook(&self, Context* ctx, FullOutput* out) @dynamic { self.order[self.n++] = 5; }

fn void app_pass_runs_hooks_in_order()
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	HookApp app;
	eframe::Frame f = frame::new_kittest();
	RawInput raw;
	raw.screen_rect = { { 0, 0 }, { 400, 300 } };
	@pool()
	{
		eframe::run_app_pass(&ctx, &app, &f, &raw);
	};
	assert(app.n == 5);
	for (int i = 0; i < 5; i++) assert(app.order[i] == i + 1, "step %d was %d", i, app.order[i]);
	assert(app.saw_ui_rect);
}

struct PlainApp (eframe::App) { int dummy; }

fn void app_defaults()
{
	PlainApp app;
	Visuals v = visuals::dark();
	float[<4>] c = eframe::app_clear_color(&app, &v);
	// Rust: Color32::from_rgba_unmultiplied(12, 12, 12, 180).to_normalized_gamma_f32() (premultiplied: 9/255 RGB)
	assert(c == color32::from_rgba_unmultiplied(12, 12, 12, 180).to_normalized_gamma_f32(), "%s", c);
	assert(math::abs(c[3] - 180.0f / 255.0f) < 0.002f, "%s", c);
	assert(eframe::app_persists_egui_memory(&app));
	assert(eframe::app_auto_save_interval(&app) == 30.0);
}

// ---- icon_data

fn void icon_png_round_trip()
{
	char[16 * 8 * 4] pixels;
	for (int i = 0; i < 16 * 8; i++)
	{
		pixels[i * 4 + 0] = (char)(i * 3);
		pixels[i * 4 + 1] = (char)(255 - i);
		pixels[i * 4 + 2] = (char)(i * 7);
		pixels[i * 4 + 3] = (char)(i % 2 ? 255 : 128);
	}
	IconData icon = { .rgba = pixels[..], .width = 16, .height = 8 };
	char[] png_bytes = icon.to_png_bytes(mem)!!;
	defer free(png_bytes);
	assert(png::is_png(png_bytes));

	IconData back = icon_data::from_png_bytes(png_bytes, mem)!!;
	defer icon_data::free(&back, mem);
	assert(back.width == 16 && back.height == 8);
	assert(back.rgba == pixels[..]);

	png::RgbaImage image = icon.to_image(mem)!!;
	defer image.free(mem);
	assert(image.size[0] == 16 && image.size[1] == 8 && image.pixels == pixels[..]);

	IconData bad = { .rgba = pixels[:10], .width = 16, .height = 8 };
	assert(@catch(bad.to_png_bytes(mem)) == icon_data::INVALID_ICON_DATA);
	assert(@catch(bad.to_image(mem)) == icon_data::INVALID_ICON_DATA);
	assert(@catch(icon_data::from_png_bytes("not a png", mem)) == png::INVALID_PNG);
}

fn void default_icon_decodes()
{
	// Rust: `load_default_egui_icon` (eframe/data/icon.png, 512x512 RGBA).
	IconData icon = icon_data::default_icon(mem)!!;
	defer icon_data::free(&icon, mem);
	assert(icon.width == 512 && icon.height == 512, "%d x %d", icon.width, icon.height);
	assert(icon.rgba.len == 512 * 512 * 4);
}

<*
 eframe's native run loop (`eframe::runner`) driven headless: a mock window backend and painter stand in for
 egui_win32 / egui_x11 / egui_cocoa and a renderer. Checks the default window icon and that a close request can be
 cancelled with ViewportCommand CANCEL_CLOSE (Rust: `EpiIntegration::update` / `handle_close_request`).
*>
module eframe_runner_test;
import eframe, eframe::runner, eframe::native_options, egui, emath, ecolor, epaint, raw_window_handle, egui_winit, std::io, std::os::env;

struct MockWindow
{
	bool close_requested;
	bool destroyed;
	bool visible;
	int icons_set;          // ICON commands with pixels
	uint icon_width;
}

fn bool MockWindow.is_open(&self) => !self.close_requested && !self.destroyed;
fn void MockWindow.request_close(&self) { self.close_requested = true; }
fn void MockWindow.cancel_close(&self) { self.close_requested = false; }
fn bool MockWindow.pump_events(&self, double timeout_seconds = 0.0) => !self.destroyed;
fn bool MockWindow.take_repaint_request(&self) => false;
fn bool MockWindow.is_minimized(&self) => false;
fn bool MockWindow.is_maximized(&self) => false;
fn sz[<2>] MockWindow.inner_size_px(&self) => { 800, 600 };
fn Vec2 MockWindow.inner_size_points(&self) => { 800, 600 };
fn int[<2>]? MockWindow.outer_position(&self) => { 0, 0 };
fn void MockWindow.set_outer_position(&self, int[<2>] pos) {}
fn void MockWindow.set_maximized(&self, bool maximized) {}
fn void MockWindow.show(&self) { self.visible = true; }
fn void MockWindow.apply_viewport_command(&self, ViewportCommand* cmd)
{
	switch (cmd.kind)
	{
		case ICON:
			if (cmd.flag && cmd.icon.rgba.len)
			{
				self.icons_set++;
				self.icon_width = cmd.icon.width;
			}
		case CLOSE: self.request_close();
		default: break;
	}
}

struct MockState
{
	RawInput input;
	double now;
}

fn double MockState.time(&self) => self.now;
fn void MockState.set_egui_ctx(&self, Context* ctx) {}
fn RawInput MockState.take_egui_input(&self, MockWindow* window)
{
	self.now += 1.0 / 60.0;
	self.input.time = self.now;
	self.input.screen_rect = { { 0, 0 }, { 800, 600 } };
	return self.input.take(mem);
}
fn void MockState.handle_platform_output(&self, MockWindow* window, PlatformOutput* output) {}

struct MockWindowBackend
{
	MockWindow window;
	MockState state;
}

fn void? MockWindowBackend.open(&self, eframe::WindowSpec* spec) { self.window.visible = spec.visible; }
fn void? MockWindowBackend.open_viewport(&self, Context* ctx, ViewportBuilder* builder, eframe::WindowSpec* spec, MockWindowBackend* share)
{
	self.window.visible = !builder.has_visible || builder.visible;
}
fn bool MockWindowBackend.supports_viewports(&self) => false;
fn void MockWindowBackend.set_viewport_id(&self, ViewportId id) {}
fn void MockWindowBackend.init_state(&self, sz max_texture_side, Allocator allocator = mem) {}
fn void MockWindowBackend.free_state(&self) => self.state.input.free(mem);
fn void MockWindowBackend.close(&self) { self.window.destroyed = true; }
fn eframe::WindowSurface MockWindowBackend.surface(&self) => {};
fn void MockWindowBackend.make_current(&self) {}
fn void MockWindowBackend.swap_buffers(&self) {}
fn Vec2? MockWindowBackend.monitor_size_points(&self) => NOT_FOUND~;
fn void MockWindowBackend.set_position_points(&self, Pos2 pos) {}
fn void* MockWindowBackend.platform_window(&self) => null;
fn egui_winit::WinitWindow MockWindowBackend.winit_window(&self) => null;
fn void MockWindowBackend.wake(&self) {}
fn void MockWindowBackend.set_redraw(&self, eframe::RedrawHook hook, void* user) {}

struct MockPainter { int frames; }

fn eframe::GraphicsApi MockPainter.graphics_api(&self) => NONE;
fn eframe::Renderer MockPainter.renderer(&self) => WGPU;
fn void? MockPainter.init(&self, eframe::WindowSurface surface, eframe::NativeOptions* options, bool transparent, Allocator allocator = mem) {}
fn sz MockPainter.max_texture_side(&self) => 2048;
fn String MockPainter.adapter_name(&self, Allocator allocator) => "mock".copy(allocator);
fn void? MockPainter.paint(&self, sz[2] size_px, float pixels_per_point, Color32 clear, ClippedPrimitive[] primitives, TexturesDelta* delta)
{
	self.frames++;
}
fn void MockPainter.destroy(&self) {}
fn bool MockPainter.supports_viewports(&self) => true;
fn void? MockPainter.add_viewport(&self, ulong viewport_id, eframe::WindowSurface* surface) {}
fn void MockPainter.remove_viewport(&self, ulong viewport_id) {}
fn void? MockPainter.paint_viewport(&self, ulong viewport_id, sz[2] size_px, float pixels_per_point, Color32 clear, ClippedPrimitive[] primitives, TexturesDelta* delta) {}
fn void MockPainter.fill_frame(&self, eframe::Frame* frame) {}
fn void MockPainter.fill_creation_context(&self, eframe::CreationContext* cc) {}

alias MockRunner = runner::Runner{MockWindowBackend, MockPainter};

<* Cancels the first `cancels` close requests, then lets the window close. *>
struct CloseApp (eframe::App)
{
	int cancels;
	int close_requests_seen;
	int saves;
	int exits;
}

fn void CloseApp.logic(&self, Context* ctx, eframe::Frame* frame) @dynamic
{
	if (!ctx.viewport().close_requested()) return;
	self.close_requests_seen++;
	if (self.cancels > 0)
	{
		self.cancels--;
		ctx.send_viewport_cmd(viewport_command::cancel_close());
	}
}
fn void CloseApp.save(&self, eframe::Storage storage) @dynamic { self.saves++; }
fn void CloseApp.on_exit(&self, Context* ctx) @dynamic { self.exits++; }

fn eframe::App? create_close_app(eframe::CreationContext* cc, void* user) => (CloseApp*)user;

<* A Runner on the mock backend, with its storage in a temporary file (removed by the caller). *>
fn MockRunner* start(CloseApp* app, eframe::NativeOptions* options, String storage_file)
{
	options.persistence_path = storage_file;
	options.persist_window = false;
	bool started;
	eframe::WinitApp w = runner::create{MockWindowBackend, MockPainter}(eframe::WindowBackend.NATIVE, "runner test",
		options, &create_close_app, app, null, &started)!!;
	assert(started);
	return (MockRunner*)w;
}

fn String temp_storage_file(String name)
{
	String dir = env::tget_var(env::WIN32 ? "TEMP" : "TMPDIR") ?? "/tmp";
	return string::tformat("%s%seframe_runner_test_%s.ron", dir, env::WIN32 ? "\\" : "/", name);
}

fn void close_request_can_be_cancelled() @test
{
	String file = temp_storage_file("close");
	defer (void)file::delete(file);
	CloseApp app = { .cancels = 1 };
	eframe::NativeOptions options = native_options::default_();
	MockRunner* r = start(&app, &options, file);
	defer r.destroy();

	// A frame without a close request: no close event.
	assert(r.pump(0)!!.kind == CONTINUE);
	assert(app.close_requests_seen == 0);

	// The user presses the close button: the app sees it and cancels, the window stays open.
	r.win.window.request_close();
	assert(r.pump(0)!!.kind == CONTINUE);
	assert(app.close_requests_seen == 1);
	assert(r.win.window.is_open());
	assert(app.exits == 0);

	// Close again (here through ViewportCommand CLOSE, like a custom close button): not cancelled -> exit.
	ViewportCommand close = { .kind = CLOSE };
	r.win.window.apply_viewport_command(&close);
	assert(r.pump(0)!!.kind == EXIT);
	assert(app.close_requests_seen == 2);
	assert(!r.win.window.is_open());
	assert(app.exits == 1);
	assert(app.saves >= 1);   // App.save on exit
	assert(r.pump(0)!!.kind == EXIT);
	assert(app.exits == 1);
}

fn void close_request_without_cancel_exits() @test
{
	String file = temp_storage_file("exit");
	defer (void)file::delete(file);
	CloseApp app;
	eframe::NativeOptions options = native_options::default_();
	MockRunner* r = start(&app, &options, file);
	defer r.destroy();

	eframe::Frame* f = &r.frame;
	f.close();   // Frame.close -> a close request the app could cancel
	assert(r.pump(0)!!.kind == EXIT);
	assert(app.close_requests_seen == 1);
	assert(app.exits == 1);
}

fn void runner_sets_default_icon() @test
{
	String file = temp_storage_file("icon");
	defer (void)file::delete(file);
	CloseApp app;
	eframe::NativeOptions options = native_options::default_();
	MockRunner* r = start(&app, &options, file);
	assert(r.win.window.icons_set == 1);
	assert(r.win.window.icon_width == 512);
	r.destroy();

	// An icon set by the app wins; an empty icon means no icon at all (Rust: `IconData::default()`).
	char[4 * 4 * 4] pixels;
	options = native_options::default_();
	options.viewport = options.viewport.with_icon({ .rgba = pixels[..], .width = 4, .height = 4 });
	r = start(&app, &options, file);
	assert(r.win.window.icons_set == 1 && r.win.window.icon_width == 4);
	r.destroy();

	options = native_options::default_();
	options.viewport = options.viewport.with_icon({});
	r = start(&app, &options, file);
	assert(r.win.window.icons_set == 0);
	r.destroy();
}
