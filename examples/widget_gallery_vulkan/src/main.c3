<*
 widget_gallery_vulkan: every widget and container of the egui port in one eframe app, to look for bugs, in eframe's
 egui-drawn window frame, rendered with Vulkan (egui_vulkan) on the native window (egui_win32 / egui_x11 /
 egui_cocoa). The UI and its state are in demo.c3 (module `widget_gallery_demo`); this file only hosts them.

   c3c run    (from this folder; needs VULKAN_SDK set)
 EGUI_GALLERY_CATEGORY=<0..17> starts on that page, EGUI_GALLERY_ALL_WINDOWS=1 with every window open, and
 EGUI_GALLERY_THEME=<0|1|2> with no theme (egui's own look), Midnight or Paper (the default is Midnight).

 The themes are read at run time from `themes/midnight.css` and `themes/paper.css`, looked for next to the exe,
 then in the project folder (the exe's folder's parent: the exe is in build/), then in the working directory; a
 copy embedded at compile time is used when no file is found. Edit a file while the app runs to see it reload.
*>
module widget_gallery_vulkan;
import egui, eframe, widget_gallery_demo;

<* The title drawn in the window's title bar. *>
const String TITLE = "egui widget gallery (Vulkan)";

<* The app: the gallery's state. *>
struct GalleryApp (eframe::App)
{
	Allocator allocator;   // the app was allocated with this; `on_exit` frees it
	GalleryState gallery;  // everything the widgets edit
	bool screenshot_mode;  // started with an EGUI_GALLERY_* variable: ignore and don't save the egui memory
}

<* In screenshot mode the egui memory (panel sizes, window positions) is not saved (Rust: `App::persist_egui_memory`). *>
fn bool GalleryApp.persist_egui_memory(&self) @dynamic => !self.screenshot_mode;

<* Show the gallery inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void GalleryApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	eframe::custom_frame::new(TITLE).show(ui.ctx, fn (Ui* ui, void* user) {
		GalleryApp* app = user;
		app.gallery.ui(ui);
	}, self);
}

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] GalleryApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<*
 The app's last call (Rust: dropping the boxed app): free the gallery while the context is alive (it uninstalls its
 stylesheet and frees its texture there), then the app. eframe does not touch the app after `on_exit`.
*>
fn void GalleryApp.on_exit(&self, Context* ctx) @dynamic
{
	self.gallery.free();
	alloc::free(self.allocator, self);
}

module widget_gallery_vulkan::gallery_app;
import widget_gallery_vulkan, widget_gallery_demo, eframe, std::os::env, std::math @norecurse, std::io, std::io::os, std::io::path;

<* Win32 `GetModuleFileNameW`: the path of the executable when `hmodule` is null. *>
extern fn uint get_module_file_name_w(void* hmodule, Char16* filename, uint size) @cname("GetModuleFileNameW") @feat(WIN32);

<* The path of the running executable, allocated with `allocator`. @return? NOT_FOUND *>
fn String? exe_path(Allocator allocator)
{
	$switch:
		$case env::WIN32:
			Char16[1024] buf;
			uint n = get_module_file_name_w(null, &buf, buf.len);
			if (!n || n >= buf.len) return NOT_FOUND~;
			return string::from_utf16(allocator, buf[:n]);
		$case env::DARWIN:
			return env::executable_path()!.copy(allocator);
		$case env::LINUX:
			return os::native_readlink(allocator, path::temp("/proc/self/exe")!);
		$default:
			return NOT_FOUND~;
	$endswitch
}

<* Look for the theme files in `themes/` next to the exe, in the project folder (the exe's parent), then in the working directory. *>
fn void add_theme_dirs(GalleryThemes* themes)
{
	@pool()
	{
		if (try exe = exe_path(tmem))
		{
			if (try dir = exe.path_tdirname())
			{
				themes.add_dir(string::tformat("%s/themes", dir), "next to the exe");
				if (try parent = dir.path_tdirname()) themes.add_dir(string::tformat("%s/themes", parent), "project folder");
			}
		}
	};
	themes.add_dir("themes", "working directory");
}

<* Create the app (Rust: `GalleryApp::new(cc)`), allocated with `allocator`; eframe owns it from here. *>
fn GalleryApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	GalleryApp* app = alloc::new(allocator, GalleryApp, { .allocator = allocator });
	app.gallery.init(allocator);
	add_theme_dirs(&app.gallery.themes);
	app.gallery.themes.selected = 1;   // Midnight
	// For screenshots: EGUI_GALLERY_CATEGORY=<0..17> opens that page, EGUI_GALLERY_ALL_WINDOWS=1 shows every window,
	// EGUI_GALLERY_THEME=<0..2> picks the theme (0: egui's own look).
	@pool()
	{
		foreach (name : (String[]){ "EGUI_GALLERY_CATEGORY", "EGUI_GALLERY_ALL_WINDOWS", "EGUI_GALLERY_THEME" })
		{
			if (@ok(env::get_var(tmem, name))) app.screenshot_mode = true;
		}
		// Screenshots start from the default layout, not from the last session's.
		if (app.screenshot_mode) cc.egui_ctx.memory().data.clear();
		if (try cat = env::get_var(tmem, "EGUI_GALLERY_CATEGORY"))
		{
			if (try n = cat.to_int()) app.gallery.category = math::clamp(n, 0, widget_gallery_demo::CATEGORY_COUNT - 1);
		}
		if (try all = env::get_var(tmem, "EGUI_GALLERY_ALL_WINDOWS")) app.gallery.show_all_windows = all == "1";
		if (try theme = env::get_var(tmem, "EGUI_GALLERY_THEME"))
		{
			if (try n = theme.to_int()) app.gallery.themes.selected = math::clamp(n, 0, widget_gallery_demo::THEME_COUNT);
		}
	};
	return app;
}

module widget_gallery_vulkan;
import std::io, std::io::path, std::os::env, eframe, eframe::native_options;

fn int main() @winmain
{
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 1100, 760 })
		.with_min_inner_size({ 320, eframe::TITLE_BAR_HEIGHT + 2 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.window_backend = NATIVE;
	native_options.renderer_fallback = false;   // show this renderer, or fail
	// Screenshots (an EGUI_GALLERY_* variable set) don't read or write the user's saved egui memory.
	String screenshot_path;
	defer if (screenshot_path.len) screenshot_path.free(mem);
	@pool()
	{
		foreach (name : (String[]){ "EGUI_GALLERY_CATEGORY", "EGUI_GALLERY_ALL_WINDOWS", "EGUI_GALLERY_THEME" })
		{
			if (!@ok(env::get_var(tmem, name))) continue;
			if (try tmp = path::temp_directory(tmem))
			{
				screenshot_path = string::format(mem, "%s/egui_widget_gallery_screenshot.ron", tmp);
				native_options.persistence_path = screenshot_path;
			}
			break;
		}
	};
	if (catch err = eframe::run_native(TITLE, native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => gallery_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
