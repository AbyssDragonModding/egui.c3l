<*
 webview_vulkan: a web page with a URL bar in a minimal eframe app, rendered with Vulkan (egui_vulkan) on the native
 window (egui_win32 / egui_x11 / egui_cocoa), in eframe's egui-drawn window frame.

 The page is an egui_webview `WebView`: WebView2 on Windows, WKWebView on macOS, WebKitGTK on Linux. Type a URL and
 press Enter (or Go); ◀ ▶ ⟳ go back, forward and reload. The page's events (loads, messages, new windows) are listed
 under it.

 With `--cef`, or the environment variable `EGUI_WEBVIEW_BACKEND=cef`, CEF (Chromium) renders the page into an egui
 texture instead. CEF is looked for in `CEF_PATH`, next to the executable and in egui_webview's cache folder; if it
 isn't there, the page offers to download it (about 173 MiB on Windows).

   c3c run               (from this folder; needs VULKAN_SDK set)
   c3c run -- --cef      (CEF)
*>
module webview_vulkan;
import std::io, egui, eframe, egui_webview;

<* The title drawn in the window's title bar. *>
const String TITLE = "WebView (Vulkan)";
<* The page shown at start. *>
const String HOME = "https://c3-lang.org";
<* The id of the page. *>
const Id PAGE = (Id)0x7765_6276;

<* The app: the page registry, the URL bar and the last events. *>
struct MyEguiApp (eframe::App)
{
	Allocator allocator;   // the app and its memory come from here; `on_exit` frees them
	WebViews views;
	Url url;               // what the page shows (allocator)
	DString url_text;      // the URL bar
	DString last_event;    // the latest page event, as text
	bool editing;
}

<* Show `text` as the page's URL (https:// is added when there is no scheme). *>
fn void MyEguiApp.go(&self, String text)
{
	text = text.trim();
	Url? url = url::parse(self.allocator, text);
	if (catch url) url = url::parse(self.allocator, string::tformat("https://%s", text));
	if (try u = url)
	{
		self.url.free(self.allocator);
		self.url = u;
	}
}

fn void browser_ui(Ui* ui, void* user)
{
	MyEguiApp* app = user;
	Context* ctx = ui.ctx;
	ui.horizontal(fn (Ui* ui, void* user) {
		MyEguiApp* app = user;
		if (ui.button("◀").on_hover_text("Back").clicked()) web_view::back(ui.ctx, PAGE);
		if (ui.button("▶").on_hover_text("Forward").clicked()) web_view::forward(ui.ctx, PAGE);
		if (ui.button("⟳").on_hover_text("Reload").clicked()) web_view::reload(ui.ctx, PAGE);
		float go_width = 40;
		Response edit = ui.add(&&text_edit::singleline(&app.url_text).hint_text("URL").desired_width(ui.available_width() - go_width));
		app.editing = edit.has_focus();
		bool enter = edit.lost_focus() && ui.ctx.input().key_pressed(ENTER);
		if (ui.button("Go").clicked() || enter) app.go(app.url_text.str_view());
	}, app);
	ui.label(app.last_event.str_view());
	WebViewResponse page = web_view::new(PAGE).url(app.url).style(page_style::egui()).show(ui);
	foreach (e : page.events)
	{
		app.last_event.clear();
		app.last_event.appendf("%s", e);
		// Follow links in the URL bar, unless the user is typing in it.
		if ((e.kind == LOADED || e.kind == LOADING) && !app.editing && e.url.scheme() != "data")
		{
			app.url_text.clear();
			app.url_text.append(e.url.as_str());
		}
	}
	if (page.error)
	{
		app.last_event.clear();
		app.last_event.appendf("No page: %s %s", egui_webview::error_to_string(page.error), page.error_message);
	}
	(void)ctx;
}

<* Show the page inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void MyEguiApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	eframe::custom_frame::new(TITLE).show(ui.ctx, &browser_ui, self);
}

<* Create, place and close the pages after each pass (Rust: `App::output_hook` calling `WebViews::update`). *>
fn void MyEguiApp.output_hook(&self, Context* ctx, FullOutput* output) @dynamic => self.views.update(ctx, output);

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call (Rust: dropping the boxed app): close the pages and free the app's memory. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	self.views.free();
	self.url.free(self.allocator);
	self.url_text.free();
	self.last_event.free();
	alloc::free(self.allocator, self);
}

module webview_vulkan::my_egui_app;
import webview_vulkan, eframe, egui_webview;

<* Create the app (Rust: `MyEguiApp::new(cc)`): the page registry lives in the app, which stays where it is. *>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, { .allocator = allocator });
	app.views = web_views::new(allocator, cc.egui_ctx, cc.embedded_views());
	app.url_text.init(allocator);
	app.last_event.init(allocator);
	app.url_text.append(webview_vulkan::HOME);
	app.go(webview_vulkan::HOME);
	return app;
}

module webview_vulkan;
import std::io, std::os::env, eframe, eframe::native_options, egui_webview;

fn int main() @winmain
{
	// The web engine lives as long as this (Rust: `let _runtime = egui_webview::Runtime::new();`). First: when CEF
	// starts this executable as one of its helper processes, this runs the helper and exits.
	Runtime runtime = runtime::new();
	defer runtime.free();
	// `--cef` picks the CEF backend, like `EGUI_WEBVIEW_BACKEND=cef`.
	@pool()
	{
		foreach (arg : egui_webview::cef_command_line(tmem))
		{
			if (arg == "--cef") env::set_var("EGUI_WEBVIEW_BACKEND", "cef");
		}
	};
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 960, 720 })
		.with_min_inner_size({ 320, eframe::TITLE_BAR_HEIGHT + 2 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.renderer_fallback = false;   // Vulkan only
	if (catch err = eframe::run_native(TITLE, native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
