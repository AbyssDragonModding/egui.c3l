// egui_webview's CEF backend: the Rust tests of the crate's `chromium` module (mod.rs, context.rs, layer.rs,
// input.rs, keys.rs, handlers/context_menu.rs, install/download.rs, temp_cache.rs, runtime/open_browsers.rs) under
// their Rust names, logic tests of the rest, and on Windows a test with a real CEF browser.
//
// The real browser needs CEF 158.0.7: set `CEF_PATH` to a folder with the files of the minimal distribution's
// `Release` and `Resources` folders side by side (the layout of `cef_install`). Without `CEF_PATH` that test is
// skipped. CEF starts its helper processes from this test executable: `cef_helper_entry` below runs them.
module egui_webview_cef_test;
import egui, emath, ecolor, epaint, egui_webview, std::io, std::core::string, std::collections::list;
import std::io::path, std::os::env, std::time, std::thread, libc;
import egui_webview::cef_capi;

<*
 When CEF starts this executable as a helper process (with `--type=`), run the helper and exit, before the test
 runner starts (an app does this with `runtime::new` first in `main`).
*>
fn void cef_helper_entry() @init
{
	if (!egui_webview::cef_is_helper()) return;
	CefProcess p = egui_webview::run_cef_subprocess(cef_init_options::default_());
	libc::exit(p.exit_code);
}

// ---------------------------------------------------------------------------
// mod.rs

fn void page_frame_rate_follows_the_monitor_unless_fixed() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	CefOptions automatic = cef_options::default_();
	float[3] hz = { 143.98f, 75.0f, 0.0f };
	int[3] expected = { 144, 75, 60 };
	foreach (i, h : hz)
	{
		ctx.input_for(viewport_id::ROOT).viewport().monitor_refresh_rate = h;
		assert(egui_webview::cef_page_frame_rate(&ctx, automatic.has_frame_rate, automatic.frame_rate) == expected[i]);
		assert(egui_webview::cef_page_frame_rate(&ctx, true, 30) == 30);
	}
	assert(egui_webview::cef_page_frame_rate(&ctx, true, 0) == 1, "at least 1");
}

fn void disabled_page_releases_capture_and_ignores_input() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	CefPage* page = alloc::new(mem, CefPage, { .refs = 1, .egui_ctx = &ctx, .size = { 1, 1 }, .scale = 1 });
	page.events.init(mem);
	defer
	{
		page.egui_ctx = null;
		page.release();
	}
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;
	raw.events.push({ .kind = POINTER_MOVED, .pos = { 10, 10 } });
	ctx.run_ui(&raw, fn (Ui* ui, void* user) {
		CefPage* page = user;
		ui.disable();
		Response response = page.allocate(ui, ui.make_persistent_id("page"), { 100, 100 });
		page.show(ui, &response);
	}, page);
	assert(page.inbox.batches.len() == 0);
	assert(page.inbox.release_pointer);
	assert(page.has_shown_pass);
}

fn void cef_colors() @test
{
	assert(egui_webview::cef_color(color32::TRANSPARENT) == 0);
	assert(egui_webview::cef_color(color32::from_rgb(1, 2, 3)) == 0xFF01_0203);
	Color32 translucent = color32::from_rgba_unmultiplied(255, 0, 0, 1);
	assert(egui_webview::cef_color(translucent) >> 24 == 0xFF);
}

fn void source_urls() @test
{
	String url = "https://example.com/a?c=d";
	WebViewSource s = web_view_source::url(url::parse(tmem, url)!!);
	assert(egui_webview::cef_source_url(tmem, &s) == url);
	s = web_view_source::html("<a>é%#");
	assert(egui_webview::cef_source_url(tmem, &s) == "data:text/html;charset=utf-8;base64,PGE+w6klIw==");
	s = web_view_source::html("");
	assert(egui_webview::cef_source_url(tmem, &s) == "data:text/html;charset=utf-8;base64,");
}

// ---------------------------------------------------------------------------
// context.rs

fn void shifted_popup_maps_only_its_painted_pixels() @test
{
	Rect requested = rect::from_min_size({ 80, 90 }, { 40, 30 });
	PopupPlacement popup = popup_placement::new({ 100, 100 }, requested);
	assert(popup.cef_position({ 60, 70 }) == requested.min);
	assert(popup.cef_position({ 99, 99 }) == (Pos2){ 119, 119 });
	Pos2[3] outside = { { 59, 80 }, { 100, 80 }, { 80, 100 } };
	foreach (p : outside) assert(popup.cef_position(p) == p);
}

// ---------------------------------------------------------------------------
// layer.rs

const usz[<2>] SIZE = { 4, 3 };

fn cef_capi::CefRect cef_rect(int x, int y, int width, int height) => { x, y, width, height };

<* A frame of `size` whose pixel `i` is gray `i`. *>
fn char[] frame(usz[<2>] size)
{
	char[] bytes = alloc::new_array(tmem, char, (sz)(size[0] * size[1] * 4));
	for (usz i = 0; i < size[0] * size[1]; i++)
	{
		char gray = i > 255 ? 255 : (char)i;
		bytes[i * 4 + 0] = gray;
		bytes[i * 4 + 1] = gray;
		bytes[i * 4 + 2] = gray;
		bytes[i * 4 + 3] = 255;
	}
	return bytes;
}

<* Does the layer's pending image cover `r` of a frame of `size`, with that frame's pixels? *>
fn bool pending_is(Layer* layer, usz[<2>] size, usz[<4>] r)
{
	if (!layer.has_pending) return false;
	if (layer.pending_pos != r.xy || layer.pending.size[0] != (sz)r[2] || layer.pending.size[1] != (sz)r[3]) return false;
	for (usz row = 0; row < r[3]; row++)
	{
		for (usz col = 0; col < r[2]; col++)
		{
			usz i = (r[1] + row) * size[0] + r[0] + col;
			char gray = i > 255 ? 255 : (char)i;
			if (layer.pending.pixels[row * r[2] + col] != color32::from_rgb(gray, gray, gray)) return false;
		}
	}
	return true;
}

fn Layer uploaded_layer(Context* ctx)
{
	Layer layer;
	layer.paint(frame(SIZE), SIZE, {});
	(void)layer.upload(ctx, "test");
	return layer;
}

fn void new_size_takes_whole_frame() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Layer layer = uploaded_layer(&ctx);
	defer layer.free();
	usz[<2>] size = { 2, 2 };
	cef_capi::CefRect[1] dirty = { cef_rect(0, 0, 1, 1) };
	layer.paint(frame(size), size, &dirty);
	assert(pending_is(&layer, size, { 0, 0, 2, 2 }));
	assert(layer.resized);
}

fn void dirty_rects_are_united() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Layer layer = uploaded_layer(&ctx);
	defer layer.free();
	cef_capi::CefRect[2] dirty = { cef_rect(0, 0, 1, 1), cef_rect(2, 1, 1, 1) };
	layer.paint(frame(SIZE), SIZE, &dirty);
	assert(pending_is(&layer, SIZE, { 0, 0, 3, 2 }));
	assert(!layer.resized);
}

fn void dirty_rect_joins_pending_upload() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Layer layer = uploaded_layer(&ctx);
	defer layer.free();
	cef_capi::CefRect[1] first = { cef_rect(3, 2, 1, 1) };
	cef_capi::CefRect[1] second = { cef_rect(1, 0, 1, 1) };
	layer.paint(frame(SIZE), SIZE, &first);
	layer.paint(frame(SIZE), SIZE, &second);
	assert(pending_is(&layer, SIZE, { 1, 0, 3, 3 }));
}

fn void empty_and_outside_dirty_rects_are_ignored() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Layer layer = uploaded_layer(&ctx);
	defer layer.free();
	cef_capi::CefRect[4] dirty = { cef_rect(1, 1, 0, 2), cef_rect(1, 1, 2, 0), cef_rect(4, 0, 1, 1), cef_rect(-2, 0, 2, 3) };
	layer.paint(frame(SIZE), SIZE, &dirty);
	assert(!layer.has_pending);
}

fn void union_of_rects() @test
{
	assert(egui_webview::pixel_rect_union({ 1, 1, 1, 1 }, { 1, 1, 1, 1 }) == (PixelRect){ 1, 1, 1, 1 });
	assert(egui_webview::pixel_rect_union({ 0, 0, 2, 2 }, { 1, 1, 1, 1 }) == (PixelRect){ 0, 0, 2, 2 });
	assert(egui_webview::pixel_rect_union({ 3, 0, 1, 1 }, { 0, 2, 1, 1 }) == (PixelRect){ 0, 0, 4, 3 });
}

fn void rects_are_clamped_to_the_frame() @test
{
	assert(egui_webview::clamp_cef_rect(cef_rect(1, 1, 2, 1), SIZE) == (PixelRect){ 1, 1, 2, 1 });
	assert(egui_webview::clamp_cef_rect(cef_rect(-1, -2, 3, 4), SIZE) == (PixelRect){ 0, 0, 2, 2 });
	assert(egui_webview::clamp_cef_rect(cef_rect(3, 2, 5, 5), SIZE) == (PixelRect){ 3, 2, 1, 1 });
	assert(egui_webview::clamp_cef_rect(cef_rect(-5, 0, 2, 1), SIZE) == (PixelRect){ 0, 0, 0, 1 });
	assert(egui_webview::clamp_cef_rect(cef_rect(9, 9, 1, 1), SIZE) == (PixelRect){ 4, 3, 0, 0 });
	assert(egui_webview::clamp_cef_rect(cef_rect(1, 1, -1, 1), SIZE) == (PixelRect){ 1, 1, 0, 1 });
	assert(egui_webview::clamp_cef_rect(cef_rect(int::max, int::min, int::max, int::max), SIZE) == (PixelRect){ 4, 0, 0, 0 });
}

fn void the_texture_follows_the_frames() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	Layer layer;
	defer layer.free();
	assert(@catch(layer.upload(&ctx, "test")) == NOT_FOUND, "no frame, no texture");
	layer.paint(frame(SIZE), SIZE, {});
	TextureHandle t = layer.upload(&ctx, "test")!!;
	assert(t.resolution_vec2() == (Vec2){ 4, 3 });
	assert(!layer.has_pending);
	cef_capi::CefRect[1] dirty = { cef_rect(1, 1, 1, 1) };
	layer.paint(frame(SIZE), SIZE, &dirty);
	TextureHandle same = layer.upload(&ctx, "test")!!;
	assert(same.id.eq(t.id), "a partial update keeps the texture");
	assert(egui_webview::bgra_to_color({ 1, 2, 3, 4 }) == (Color32){ 3, 2, 1, 4 });
}

// ---------------------------------------------------------------------------
// input.rs

fn CefMouseButton left() => egui_webview::cef_mouse_button(PRIMARY)!!;
fn CefMouseButton right() => egui_webview::cef_mouse_button(SECONDARY)!!;

fn void click_counting() @test
{
	CefInput input;
	Pos2 pos = { 0, 0 };
	assert(input.count_click(0.0, pos, left()) == 1);
	assert(input.count_click(0.4, pos + (Vec2){ 2, 2 }, left()) == 2);
	assert(input.count_click(0.8, pos, left()) == 3);
}

fn void click_count_restarts() @test
{
	CefInput input;
	Pos2 pos = { 0, 0 };
	input.count_click(0.0, pos, left());
	assert(input.count_click(0.5, pos, left()) == 1, "too late");
	assert(input.count_click(0.6, pos + (Vec2){ 4, 0 }, left()) == 1, "too far");
	assert(input.count_click(0.7, pos + (Vec2){ 4, 0 }, right()) == 1, "other button");
}

fn void mouse_buttons_and_modifiers() @test
{
	assert(@catch(egui_webview::cef_mouse_button(EXTRA1)) == NOT_FOUND);
	assert(left().type == cef_capi::MBT_LEFT && left().flag == cef_capi::EVENTFLAG_LEFT_MOUSE_BUTTON);
	Modifiers m = { .shift = true, .mac_cmd = true };
	assert(egui_webview::cef_event_flags(m) == (cef_capi::EVENTFLAG_SHIFT_DOWN | cef_capi::EVENTFLAG_COMMAND_DOWN));
}

// ---------------------------------------------------------------------------
// keys.rs

fn void windows_key_codes() @test
{
	assert(egui_webview::cef_windows_key_code(A)!! == 0x41);
	assert(egui_webview::cef_windows_key_code(NUM7)!! == 0x37);
	assert(egui_webview::cef_windows_key_code(F1)!! == 0x70);
	assert(egui_webview::cef_windows_key_code(F24)!! == 0x87);
	assert(@catch(egui_webview::cef_windows_key_code(F25)) == NOT_FOUND);
	assert(egui_webview::cef_windows_key_code(QUESTIONMARK)!! == 0xBF);
}

fn void native_key_codes() @test
{
	int[3] expected;
	$switch:
		$case env::DARWIN: expected = { 0x00, 0x33, 0x7B };
		$case env::WIN32: expected = { (0x1E << 16) | 1, (0x0E << 16) | 1, (0x4B << 16) | (1 << 24) | 1 };
		$default: expected = { 30 + 8, 14 + 8, 105 + 8 };
	$endswitch
	Key[3] keys = { A, BACKSPACE, ARROW_LEFT };
	foreach (i, k : keys) assert(egui_webview::cef_native_key_code(k) == expected[i]);
}

fn void mac_function_chars() @test
{
	assert(egui_webview::cef_mac_function_char(F1)!! == 0xF704);
	assert(@catch(egui_webview::cef_mac_function_char(A)) == NOT_FOUND);
	assert(egui_webview::cef_unmodified_char(A)!! == 'a');
}

// ---------------------------------------------------------------------------
// handlers/context_menu.rs, load.rs, display.rs, request.rs

fn void menu_labels() @test
{
	assert(egui_webview::cef_menu_label(tmem, "&Copy") == "Copy");
	assert(egui_webview::cef_menu_label(tmem, "Save &As") == "Save As");
	assert(egui_webview::cef_menu_label(tmem, "Fish && Chips") == "Fish & Chips");
	assert(egui_webview::cef_menu_label(tmem, "&&&x") == "&x");
	assert(egui_webview::cef_menu_label(tmem, "Trailing&") == "Trailing");
	assert(egui_webview::cef_menu_label(tmem, "") == "");
}

fn void menu_separators_are_squeezed() @test
{
	List{CefMenuItem} items;
	items.init(tmem);
	egui_webview::cef_menu_push(&items, { .kind = SEPARATOR });
	egui_webview::cef_menu_push(&items, { .kind = COMMAND, .id = 1 });
	egui_webview::cef_menu_push(&items, { .kind = SEPARATOR });
	egui_webview::cef_menu_push(&items, { .kind = SEPARATOR });
	egui_webview::cef_menu_push(&items, { .kind = COMMAND, .id = 2 });
	egui_webview::cef_menu_push(&items, { .kind = SEPARATOR });
	egui_webview::cef_menu_finish(&items);
	assert(items.len() == 3);
	assert(items[0].id == 1 && items[1].kind == SEPARATOR && items[2].id == 2);
}

fn void load_errors_map_to_kinds() @test
{
	assert(egui_webview::cef_load_error_kind(cef_capi::ERR_INTERNET_DISCONNECTED) == OFFLINE);
	assert(egui_webview::cef_load_error_kind(cef_capi::ERR_NAME_NOT_RESOLVED) == NAME_NOT_RESOLVED);
	assert(egui_webview::cef_load_error_kind(cef_capi::ERR_TIMED_OUT) == TIMED_OUT);
	assert(egui_webview::cef_load_error_kind(-102) == CONNECTION_FAILED); // CONNECTION_REFUSED
	assert(egui_webview::cef_load_error_kind(-202) == CERTIFICATE); // CERT_AUTHORITY_INVALID
	assert(egui_webview::cef_load_error_kind(-800) == NAME_NOT_RESOLVED);
	assert(egui_webview::cef_load_error_kind(-2) == OTHER);
	assert(egui_webview::cef_crash_kind(cef_capi::TS_PROCESS_CRASHED) == CRASHED);
	assert(egui_webview::cef_crash_kind(cef_capi::TS_PROCESS_OOM) == OUT_OF_MEMORY);
	assert(egui_webview::cef_crash_kind(99) == OTHER);
}

fn void cursors_map_to_egui() @test
{
	assert(egui_webview::cef_cursor_icon(cef_capi::CT_HAND) == POINTING_HAND);
	assert(egui_webview::cef_cursor_icon(cef_capi::CT_IBEAM) == TEXT);
	assert(egui_webview::cef_cursor_icon(cef_capi::CT_DND_MOVE) == GRABBING);
	assert(egui_webview::cef_cursor_icon(cef_capi::CT_POINTER) == DEFAULT);
	assert(egui_webview::cef_cursor_icon(cef_capi::CT_NONE) == NONE);
}

fn void log_severities_map_to_cef() @test
{
	assert(CefLogSeverity.VERBOSE.to_cef() == 1);
	assert(CefLogSeverity.ERROR.to_cef() == 4);
	assert(CefLogSeverity.DISABLE.to_cef() == 99);
	assert(cef_init_options::default_().log_severity == ERROR);
	assert(cef_options::default_().background_color == color32::WHITE);
}

// ---------------------------------------------------------------------------
// install.rs, install/download.rs

fn void runtime_files_go_into_one_flat_folder() @test
{
	String top = "cef_binary_1.2.3+gabc+chromium-1.0.0.0_linux64_minimal";
	assert(egui_webview::cef_runtime_path(string::tformat("%s/Release/libcef.so", top))!! == "libcef.so");
	String? locale = egui_webview::cef_runtime_path(string::tformat("%s/Resources/locales/en-US.pak", top));
	if (env::DARWIN)
	{
		assert(@catch(locale) == NOT_FOUND);
	}
	else
	{
		assert(locale!! == "locales/en-US.pak");
	}
	assert(@catch(egui_webview::cef_runtime_path(string::tformat("%s/include/cef_app.h", top))) == NOT_FOUND);
	assert(@catch(egui_webview::cef_runtime_path(string::tformat("%s/CMakeLists.txt", top))) == NOT_FOUND);
	assert(@catch(egui_webview::cef_runtime_path(string::tformat("%s/Release", top))) == NOT_FOUND);
	assert(@catch(egui_webview::cef_runtime_path(string::tformat("%s/Release/../../evil", top))) == NOT_FOUND);
}

fn void archive_url_keeps_the_path_and_the_query_of_the_server() @test
{
	String server = egui_webview::CEF_DEFAULT_DOWNLOAD_URL;
	assert(egui_webview::cef_archive_url(tmem, server, "cef_1+g2.tar.bz2") == string::tformat("%s/cef_1%%2Bg2.tar.bz2", server));
	assert(egui_webview::cef_archive_url(tmem, "https://example.com/cef/", "cef_1+g2.tar.bz2") == "https://example.com/cef/cef_1%2Bg2.tar.bz2");
	assert(egui_webview::cef_archive_url(tmem, "https://example.com/cef?token=1", "cef_1+g2.tar.bz2") == "https://example.com/cef/cef_1%2Bg2.tar.bz2?token=1");
}

<* A path in the system's temporary directory, in `tmem`. *>
fn String temp_path(String name) => egui_webview::cef_join_path(tmem, (String)path::temp_directory(tmem)!!, name);

fn void a_body_that_fails_is_a_failed_download() @test
{
	// curl reads a missing file, as a body that fails.
	String archive = temp_path(string::tformat("egui_webview_test_%d.tar.bz2", egui_webview::current_pid()));
	defer (void)file::delete(archive);
	String url = string::tformat("file:///%s", temp_path("egui_webview_no_such_file.tar.bz2").treplace("\\", "/"));
	fault err = @catch(egui_webview::cef_download(url, archive));
	assert(err == egui_webview::CEF_INSTALL_DOWNLOAD, "%s", err);
}

fn void a_short_download_is_cut_off() @test
{
	String body = temp_path(string::tformat("egui_webview_test_body_%d", egui_webview::current_pid()));
	String archive = string::tformat("%s.tar.bz2", body);
	defer
	{
		(void)file::delete(body);
		(void)file::delete(archive);
	}
	// Shorter than the archive: the download stopped early.
	file::save(body, "not CEF")!!;
	String url = string::tformat("file:///%s", body.treplace("\\", "/"));
	assert(@catch(egui_webview::cef_download(url, archive)) == egui_webview::CEF_INSTALL_CUT_OFF);
}

fn void versioned_dirs_and_candidates() @test
{
	String dir = egui_webview::cef_versioned_dir(tmem, "base");
	String expected = string::tformat("base%s158.0.7%scef_%s_%s", env::WIN32 ? "\\" : "/", env::WIN32 ? "\\" : "/", egui_webview::CEF_OS, egui_webview::CEF_ARCH);
	assert(dir == expected, "%s", dir);
	assert(egui_webview::CEF_ARCHIVE_NAME.starts_with("cef_binary_158.0.7+g8900448+chromium-158.0.8127.108_"));
	assert(egui_webview::CEF_ARCHIVE_NAME.ends_with("_minimal.tar.bz2"));
	assert(egui_webview::cef_download_size() > 100 * egui_webview::MIB);
	assert(egui_webview::cef_archive_sha1().len == 40);
	CefInitOptions options = { .cef_dir = "base", .no_cef_dir = false };
	String exe = env::WIN32 ? "C:\\app\\bin\\app.exe" : "/app/bin/app";
	String[] candidates = egui_webview::cef_candidates(tmem, &options, exe);
	assert(candidates.len >= 3);
	assert(candidates[0].ends_with(expected));
	assert(candidates[1].ends_with("base"));
	options.no_cef_dir = true;
	assert(@catch(egui_webview::cef_options_dir(tmem, &options)) == NOT_FOUND);
	assert(@catch(egui_webview::cef_find(tmem, &options, "app")) == egui_webview::CEF_NO_EXE_DIR);
}

<*
 Rust: `install_puts_cef_where_find_looks` (`#[ignore]`d there, as it downloads CEF): runs only with
 `EGUI_WEBVIEW_TEST_INSTALL=1`. Set `CEF_DOWNLOAD_URL` to a mirror (a `file:///` folder works) to install offline.
*>
fn void install_puts_cef_where_find_looks() @test
{
	if (!@ok(env::get_var(tmem, "EGUI_WEBVIEW_TEST_INSTALL"))) return;
	String base = temp_path(string::tformat("egui_webview_install_%d", egui_webview::current_pid()));
	defer (void)egui_webview::cef_remove_dir(base);
	Clock start = clock::now();
	egui_webview::cef_install_run(base, "")!!;
	io::printfn("[installed in %.1fs]", start.mark().to_sec());
	CefInitOptions options = { .cef_dir = base };
	String found = egui_webview::cef_find(tmem, &options, egui_webview::cef_join_path(tmem, base, "app"))!!;
	assert(found == egui_webview::cef_versioned_dir(tmem, base));
	assert(file::exists(egui_webview::cef_join_path(tmem, found, "locales")) != env::DARWIN);
}

fn void a_cef_folder_is_found_until_rejected() @test
{
	String base = temp_path(string::tformat("egui_webview_find_%d", egui_webview::current_pid()));
	defer (void)egui_webview::cef_remove_dir(base);
	String dir = egui_webview::cef_versioned_dir(tmem, base);
	path::mkdir(path::tnew(dir)!!, true)!!;
	file::save(egui_webview::cef_join_path(tmem, dir, cef_capi::LIBRARY_PATH), "")!!;
	CefInitOptions options = { .cef_dir = base };
	String exe = egui_webview::cef_join_path(tmem, base, "app");
	assert(egui_webview::cef_find(tmem, &options, exe)!! == dir);
	egui_webview::cef_reject(dir);
	String? next = egui_webview::cef_find(tmem, &options, exe);
	if (try next) assert(next != dir, "a rejected folder is skipped");
	assert(egui_webview::cef_take_rejected(dir));
	assert(egui_webview::cef_find(tmem, &options, exe)!! == dir);
}

fn void the_download_server_comes_from_the_environment_first() @test
{
	String old = env::get_var(tmem, egui_webview::CEF_DOWNLOAD_URL_ENV) ?? "";
	defer
	{
		if (old.len)
		{
			env::set_var(egui_webview::CEF_DOWNLOAD_URL_ENV, old);
		}
		else
		{
			env::clear_var(egui_webview::CEF_DOWNLOAD_URL_ENV);
		}
	}
	env::clear_var(egui_webview::CEF_DOWNLOAD_URL_ENV);
	assert(egui_webview::cef_download_server(tmem, "")!! == egui_webview::CEF_DEFAULT_DOWNLOAD_URL);
	assert(egui_webview::cef_download_server(tmem, "https://mirror.example/cef")!! == "https://mirror.example/cef");
	env::set_var(egui_webview::CEF_DOWNLOAD_URL_ENV, "https://env.example/");
	assert(egui_webview::cef_download_server(tmem, "https://mirror.example/cef")!! == "https://env.example/");
	env::set_var(egui_webview::CEF_DOWNLOAD_URL_ENV, "not a url");
	assert(@catch(egui_webview::cef_download_server(tmem, "")) == egui_webview::CEF_INSTALL_DOWNLOAD_URL_ENV);
}

fn void install_errors_have_texts() @test
{
	assert(egui_webview::cef_install_error_to_string(egui_webview::CEF_INSTALL_WRONG_SHA1).len > 0);
	assert(egui_webview::cef_error_to_string(egui_webview::CEF_NOT_FOUND)!! == "CEF isn't installed");
	assert(@catch(egui_webview::cef_error_to_string(egui_webview::BACKEND)) == NOT_FOUND);
	assert(egui_webview::error_to_string(egui_webview::CEF_CREATE_BROWSER) == "CEF failed to create a browser");
}

// ---------------------------------------------------------------------------
// temp_cache.rs

<* A new folder with the prefix of the cache directories, without a lock file (Rust: `new_dir`). *>
fn String new_dir(String name)
{
	String dir = temp_path(string::tformat("%s%s_%d", egui_webview::CEF_TEMP_PREFIX, name, egui_webview::current_pid()));
	path::mkdir(path::tnew(dir)!!, true)!!;
	return dir;
}

fn void removes_unlocked_dirs_only() @test
{
	TempCacheDir in_use = temp_cache_dir::new()!!;
	// The lock file of a process that is gone (C3 deviation: the lock file holds the process id).
	String abandoned = new_dir("abandoned");
	file::save(egui_webview::cef_join_path(tmem, abandoned, egui_webview::CEF_TEMP_LOCK_FILE), "0")!!;
	String unknown = new_dir("unknown");
	TempCacheDir next = temp_cache_dir::new()!!;
	assert(file::exists(in_use.path));
	assert(!file::exists(abandoned));
	assert(file::exists(unknown));
	egui_webview::cef_remove_dir(unknown)!!;
	String[2] paths = { in_use.path.tcopy(), next.path.tcopy() };
	in_use.free();
	next.free();
	foreach (p : paths) assert(!file::exists(p));
}

// ---------------------------------------------------------------------------
// runtime/open_browsers.rs

struct PumpState
{
	OpenBrowsers* browsers;
	int closes;
}

fn void pump_keeps_running_after_the_warning_until_all_browsers_close() @test
{
	OpenBrowsers browsers;
	browsers.opened();
	browsers.opened();
	PumpState state = { &browsers, 0 };
	browsers.wait_until_closed(fn (void* user) {
		PumpState* s = user;
		s.browsers.closed();
		s.closes++;
	}, &state, 0);
	assert(state.closes == 2);
}

// ---------------------------------------------------------------------------
// runtime.rs

fn void the_status_and_the_install_need_the_runtime() @test
{
	if (@ok(env::get_var(tmem, egui_webview::CEF_PATH_ENV))) return; // CEF is there
	assert(!egui_webview::cef_status().is_installed());
	assert(@catch(egui_webview::cef_can_install()) == egui_webview::CEF_INSTALL_NO_RUNTIME);
	Runtime runtime = runtime::try_new()!!;
	defer runtime.free();
	assert(@ok(egui_webview::cef_can_install()));
	CefInstallStatus status = egui_webview::cef_status();
	assert(status.kind == NOT_INSTALLED, "%s", status);
}

// ---------------------------------------------------------------------------
// A real CEF browser (Windows, with CEF_PATH)

struct RealPage
{
	WebViewInstance instance;
	bool loaded;
	bool hello;
	bool pong;
	bool painted;
	List{String} log;
}

fn void real_page_ui(Ui* ui, void* user)
{
	RealPage* p = user;
	WebViewResponse r = p.instance.ui(ui, { 320, 240 });
	foreach (e : r.events)
	{
		switch (e.kind)
		{
			case LOADED: p.loaded = true;
			case MESSAGE:
				if (e.message == "hello") p.hello = true;
				if (e.message == "pong:3") p.pong = true;
			default:
		}
		p.log.push(string::format(mem, "%s", e));
	}
}

fn void a_real_cef_page_loads_and_talks_to_the_app() @test
{
	if (!env::WIN32) return;
	String? cef_path = env::get_var(tmem, egui_webview::CEF_PATH_ENV);
	if (catch cef_path)
	{
		io::printn("[skipped: CEF_PATH is not set]");
		return;
	}
	Runtime runtime = runtime::try_new()!!;
	Context ctx;
	ctx.init();
	RawInput raw;
	raw.init(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 640, 480 });
	raw.pixels_per_point = 1.0f;
	String html = "<html><body style='background:#0f0'><h1>CEF</h1><script>window.ipc.postMessage('hello')</script></body></html>";
	WebViewSource source = web_view_source::html(html);
	RealPage page;
	page.log.init(mem);
	page.instance = webview_instance::new_cef(mem, &ctx, (Id)0x1234, &source)!!;
	assert(page.instance.backend_name() == "CEF (Chromium)");
	Clock start = clock::now();
	bool asked;
	while (start.mark().to_sec() < 30 && !(page.loaded && page.hello && page.pong && page.painted))
	{
		raw.time = start.mark().to_sec();
		@pool()
		{
			FullOutput out = ctx.run_ui(&raw, &real_page_ui, &page);
			page.instance.place(&ctx, out.platform_output.embedded_views);
		};
		CefBackend* backend = (CefBackend*)page.instance.backend.ptr;
		if (backend.page.view.has_texture) page.painted = true;
		// The app asks the page; the page answers through `window.ipc`.
		if (page.loaded && !asked)
		{
			page.instance.evaluate_script((JavaScript)"window.ipc.postMessage('pong:' + (1 + 2))");
			asked = true;
		}
		thread::sleep_ns((NanoDuration)10_000_000);
	}
	foreach (l : page.log) io::printfn("  event: %s", l);
	assert(page.loaded, "the page loaded");
	assert(page.hello, "the page's message arrived");
	assert(page.pong, "the answer to the app's script arrived");
	assert(page.painted, "CEF painted the page into a texture");
	page.instance.free();
	foreach (l : page.log) free(l.ptr);
	page.log.free();
	// The runtime is the last owner of the engine: this closes the browser and shuts CEF down.
	runtime.free();
	assert(!egui_webview::cef_is_running());
	raw.free(mem);
	ctx.free();
}
