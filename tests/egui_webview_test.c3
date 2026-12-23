// egui_webview: the Rust tests of the crate (page_error.rs, web_error.rs, style.rs, trust.rs, runtime.rs,
// win32/page_events.rs, webviews.rs), and logic tests of the platform-independent parts (URLs, status, mailbox,
// instance focus and style handling).
module egui_webview_test;
import egui, emath, ecolor, epaint, eframe, egui_webview, raw_window_handle, std::io, std::core::string, std::collections::list, std::os::env;

// ---------------------------------------------------------------------------
// A fake backend that logs what it is told (Rust: `webviews::tests::FakeBackend`).

struct FakeWorld
{
	List{String} log;    // heap strings
	int creates;         // factory calls
	bool fail_create;    // the factory fails with BACKEND
	bool refuse_load;    // load reports COMMAND_FAILED
	bool refuse_reload;  // reload reports COMMAND_FAILED
	Fake* last;          // the live page, if any
	bool factory_reloads; // the factory asks for a reload of the page it creates
}

FakeWorld g_world;

<* Release the fake world. *>
fn void world_clear()
{
	foreach (s : g_world.log) free(s.ptr);
	g_world.log.free();
	g_world = {};
}

<* Clear the fake world and start an empty log (in the heap: an uninitialized list would use `tmem`). *>
fn void world_reset()
{
	world_clear();
	g_world.log.init(mem);
}

fn void logf(String fmt, args...)
{
	g_world.log.push(string::format(mem, fmt, ...args));
}

<* How many log entries start with `prefix`. *>
fn int logged(String prefix)
{
	int n = 0;
	foreach (s : g_world.log) if (s.starts_with(prefix)) n++;
	return n;
}

<* The index of the first entry that starts with `prefix`, or -1. *>
fn sz log_index(String prefix)
{
	foreach (i, s : g_world.log) if (s.starts_with(prefix)) return i;
	return -1;
}

fn String source_text(WebViewSource* source) => source.kind == HTML ? string::tformat("html:%s", source.html_) : source.url_.as_str();

struct Fake (Backend)
{
	EmbeddedWidget widget_;
	bool focused;
	bool has_left;
	FocusDirection left;
	List{WebViewEvent} queued; // heap
}

fn void Fake.queue(&self, WebViewEvent e) => self.queued.push(e.copy(mem));

fn String Fake.name(&self) @dynamic => "Fake";
fn void Fake.load(&self, WebViewSource* source) @dynamic
{
	logf("load %s", source_text(source));
	if (g_world.refuse_load) self.queue(web_view_event::command_failed(LOAD, egui_webview::BACKEND, "refused"));
}
fn void Fake.evaluate_script(&self, JavaScript script) @dynamic => logf("script %s", (String)script);
fn void Fake.reload(&self) @dynamic
{
	logf("reload");
	if (g_world.refuse_reload) self.queue(web_view_event::command_failed(RELOAD, egui_webview::BACKEND, "refused"));
}
fn void Fake.back(&self) @dynamic => logf("back");
fn void Fake.forward(&self) @dynamic => logf("forward");
fn bool Fake.can_go_back(&self) @dynamic => true;
fn bool Fake.can_go_forward(&self) @dynamic => true;
fn PageWidget Fake.widget(&self) @dynamic => &self.widget_;
fn void Fake.place(&self, Context* ctx, EmbeddedViewOutput* output) @dynamic => logf(output ? "place shown" : "place none");
fn void Fake.set_theme(&self, Theme theme) @dynamic => logf("theme %s", theme);
fn void Fake.set_document_start_script(&self, JavaScript* script) @dynamic => logf(script ? "start_script set" : "start_script none");
fn void Fake.apply_style(&self, JavaScript script) @dynamic => logf("style");
fn void Fake.set_trust(&self, PageTrust trust) @dynamic => logf("trust %s", trust);
fn void Fake.focus(&self, FocusDirection direction) @dynamic
{
	logf("focus %s", direction);
	self.focused = true;
}
fn void Fake.blur(&self) @dynamic
{
	logf("blur");
	self.focused = false;
}
fn bool Fake.has_focus(&self) @dynamic => self.focused;
fn FocusDirection? Fake.poll_focus_left(&self) @dynamic
{
	if (!self.has_left) return NOT_FOUND~;
	self.has_left = false;
	return self.left;
}
fn WebViewEvent[] Fake.take_events(&self, Allocator allocator) @dynamic
{
	WebViewEvent[] out = alloc::new_array(allocator, WebViewEvent, self.queued.len());
	foreach (i, &e : self.queued)
	{
		out[i] = e.copy(allocator);
		e.free(mem);
	}
	self.queued.clear();
	return out;
}
fn void Fake.destroy(&self) @dynamic
{
	logf("destroy");
	if (g_world.last == self) g_world.last = null;
	foreach (&e : self.queued) e.free(mem);
	self.queued.free();
	free(self);
}

fn Fake* new_fake()
{
	Fake* f = mem::new(Fake, { .widget_ = embedded_widget::BELOW });
	f.queued.init(mem);
	g_world.last = f;
	return f;
}

fn WebViewInstance? fake_factory(Allocator allocator, Context* ctx, Id id, WebViewSource* source, void* user)
{
	g_world.creates++;
	logf("create %s", source_text(source));
	if (g_world.fail_create) return egui_webview::BACKEND~;
	Fake* f = new_fake();
	if (g_world.factory_reloads) web_view::reload(ctx, id);
	f.load(source);
	return webview_instance::with_backend(allocator, id, f);
}

// ---------------------------------------------------------------------------
// A harness that runs egui passes with `WebView.show` and `WebViews.update` (Rust: `webviews::tests::Harness`).

const Id PAGE_ID = (Id)0x1234;

struct Show
{
	bool hidden;         // don't show the page
	bool keep_alive;     // call keep_alive when hidden
	bool has_source;
	WebViewSource source;
	PageTrust trust;
	bool no_error_page;
	bool add_button;     // a button after the page
	WebViewResponse response;
	WebViewEvent[] kept_events;
	float row_height;
	Vec2 interact_size;
	Vec2 item_spacing;
	Id button_id;
}

struct Harness
{
	Context ctx;
	RawInput raw;
	WebViews views;
	Show show;
	bool skip_update;
	double time;
	FullOutput output;
}

fn void Harness.init(&self)
{
	*self = {};
	world_reset();
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
	self.views = web_views::with_factory(mem, &self.ctx, &fake_factory);
}


fn void Harness.free(&self)
{
	self.views.free();
	if (self.show.has_source) self.show.source.free(mem);
	self.raw.free(mem);
	self.ctx.free();
	world_clear();
}

fn void Harness.set_url(&self, String text)
{
	bool had = self.show.has_source;
	self.show.has_source = true;
	if (had) self.show.source.free(mem);
	self.show.source = web_view_source::url(url::parse(mem, text)!!);
}

fn void harness_ui(Ui* ui, void* user)
{
	Harness* h = user;
	Show* s = &h.show;
	s.row_height = ui.text_style_height(BODY);
	s.interact_size = ui.spacing().interact_size;
	s.item_spacing = ui.spacing().item_spacing;
	if (s.hidden)
	{
		s.response = {};
		if (s.keep_alive) s.kept_events = web_view::keep_alive(ui.ctx, PAGE_ID);
	}
	else
	{
		WebView view = web_view::new(PAGE_ID).trust(s.trust).error_page_on_failure(!s.no_error_page).size({ 400, 300 });
		if (s.has_source) view = view.source(s.source);
		s.response = view.show(ui);
	}
	if (s.add_button) s.button_id = ui.button("After").id;
}

fn void Harness.frame(&self)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	self.output = self.ctx.run_ui(&self.raw, &harness_ui, self);
	if (!self.skip_update) self.views.update(&self.ctx, &self.output);
	self.raw.clear_events(mem);
}

fn bool Harness.has_view(&self)
{
	foreach (v : self.output.platform_output.embedded_views) if (v.id == PAGE_ID) return true;
	return false;
}

fn bool response_has(WebViewResponse* r, WebViewEventKind kind)
{
	foreach (e : r.events) if (e.kind == kind) return true;
	return false;
}

<* Click the button of the error page (the third row of a block centered in the page's rect). *>
fn void Harness.click_error_page_button(&self)
{
	Show* s = &self.show;
	Rect rect = s.response.response.rect;
	float height = 2 * s.row_height + s.interact_size.y + 2 * s.item_spacing.y;
	float top = rect.center().y - height / 2;
	Pos2 p = { rect.center().x, top + 2 * s.row_height + 2 * s.item_spacing.y + s.interact_size.y / 2 };
	self.raw.events.push(event::pointer_moved(p));
	self.frame();
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame();
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame();
}

// ---------------------------------------------------------------------------
// webviews.rs

fn void a_page_is_created_and_placed_in_its_first_frame() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	assert(g_world.creates == 1);
	assert(h.has_view(), "the page has its rect in the first pass");
	assert(logged("place shown") == 1, "%s", g_world.log);
}

fn void a_trusted_page_loads_its_source_only_once_it_has_its_trust() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.show.trust = FULL;
	h.frame();
	assert(log_index("create html:") >= 0, "%s", g_world.log);
	sz trust = log_index("trust FULL");
	sz load = log_index("load https://example.com/");
	assert(trust >= 0 && load > trust, "%s", g_world.log);
}

fn void a_page_gets_a_new_trust_without_being_created_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	h.show.trust = OWN_ORIGIN;
	h.frame();
	assert(g_world.creates == 1);
	assert(logged("trust OWN_ORIGIN") == 1, "%s", g_world.log);
	h.frame();
	assert(logged("trust") == 1, "an unchanged trust sends nothing: %s", g_world.log);
}

fn void the_factory_can_send_commands_to_the_page_it_creates() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	g_world.factory_reloads = true;
	h.set_url("https://example.com/");
	h.frame();
	assert(logged("reload") == 1, "%s", g_world.log);
}

fn void a_page_that_is_not_shown_is_closed() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	h.show.hidden = true;
	h.frame();
	assert(logged("destroy") == 1, "%s", g_world.log);
	h.show.hidden = false;
	h.frame();
	assert(g_world.creates == 2, "showing it again starts fresh");
}

fn void keep_alive_keeps_a_hidden_page() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	h.show.hidden = true;
	h.show.keep_alive = true;
	h.frame();
	h.frame();
	assert(logged("destroy") == 0, "%s", g_world.log);
	assert(logged("place none") >= 1, "the page is hidden: %s", g_world.log);
	assert(g_world.creates == 1);
}

fn void a_hidden_page_that_takes_the_focus_does_not_take_egui_focus_when_shown_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	h.show.hidden = true;
	h.show.keep_alive = true;
	h.frame();
	g_world.last.focused = true; // the page takes the focus while hidden
	h.frame();
	h.show.hidden = false;
	h.frame();
	h.frame();
	assert(!h.ctx.memory().has_focus(PAGE_ID));
}

fn void asking_for_where_the_page_already_is_does_not_load_it_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	// The user follows a link to b.
	Url b = url::parse(mem, "https://b.example/")!!;
	defer b.free(mem);
	g_world.last.queue(web_view_event::loaded(b));
	h.frame();
	h.set_url("https://b.example/");
	h.frame();
	assert(logged("load https://b.example/") == 0, "%s", g_world.log);
	h.set_url("https://c.example/");
	h.frame();
	assert(logged("load https://c.example/") == 1, "%s", g_world.log);
}

fn void a_page_that_could_not_be_created_is_not_created_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	g_world.fail_create = true;
	h.set_url("https://example.com/");
	h.frame();
	h.frame();
	h.frame();
	assert(g_world.creates == 1);
}

fn void a_page_that_could_not_be_created_fails_its_commands() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	g_world.fail_create = true;
	h.set_url("https://example.com/");
	h.frame();
	web_view::reload(&h.ctx, PAGE_ID);
	h.frame();
	h.frame();
	bool failed = false;
	foreach (e : h.show.response.events) if (e.kind == COMMAND_FAILED && e.command == RELOAD) failed = true;
	assert(failed, "%s", h.show.response.events);
	// A later page doesn't get the command.
	g_world.fail_create = false;
	h.set_url("https://other.example/");
	h.frame();
	assert(g_world.creates == 2);
	assert(logged("reload") == 0, "%s", g_world.log);
}

fn void commands_reach_the_page() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://example.com/");
	h.frame();
	world_reset_log();
	web_view::reload(&h.ctx, PAGE_ID);
	web_view::evaluate_script(&h.ctx, PAGE_ID, (JavaScript)"1 + 1");
	h.frame();
	sz reload = log_index("reload");
	sz script = log_index("script 1 + 1");
	sz place = log_index("place");
	assert(reload >= 0 && script >= 0 && place > reload && place > script, "%s", g_world.log);
}

fn void world_reset_log()
{
	foreach (s : g_world.log) free(s.ptr);
	g_world.log.clear();
}

fn void a_new_source_that_the_page_refuses_is_sent_as_an_event() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	g_world.refuse_load = true;
	h.set_url("https://b.example/");
	h.frame();
	h.frame();
	bool failed = false;
	foreach (e : h.show.response.events) if (e.kind == COMMAND_FAILED && e.command == LOAD) failed = true;
	assert(failed, "%s", h.show.response.events);
	h.frame();
	assert(logged("load https://b.example/") == 1, "the same source isn't sent again: %s", g_world.log);
}

fn void a_command_that_fails_is_sent_as_an_event() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	g_world.refuse_reload = true;
	web_view::reload(&h.ctx, PAGE_ID);
	h.frame();
	h.frame();
	bool failed = false;
	foreach (e : h.show.response.events) if (e.kind == COMMAND_FAILED && e.command == RELOAD) failed = true;
	assert(failed, "%s", h.show.response.events);
}

fn void a_command_for_a_page_that_is_not_shown_does_nothing() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	web_view::reload(&h.ctx, (Id)0x9999);
	web_view::back(&h.ctx, (Id)0x9999);
	h.frame();
	assert(logged("reload") == 0 && logged("back") == 0, "%s", g_world.log);
}

fn void a_new_source_loads_and_the_same_one_does_not() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	h.frame();
	assert(logged("load https://a.example/") == 1, "%s", g_world.log);
	h.set_url("https://b.example/");
	h.frame();
	h.frame();
	assert(logged("load https://b.example/") == 1, "%s", g_world.log);
}

fn void events_arrive_in_the_next_pass() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	g_world.last.queue(web_view_event::message("hello"));
	h.frame(); // update takes the event
	assert(!response_has(&h.show.response, MESSAGE));
	h.frame();
	assert(response_has(&h.show.response, MESSAGE), "%s", h.show.response.events);
	assert(h.show.response.events[0].message == "hello");
}

fn void the_status_follows_the_loads_of_the_page() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	Url a = url::parse(mem, "https://a.example/")!!;
	defer a.free(mem);
	g_world.last.queue(web_view_event::load_failed(a, { NAME_NOT_RESOLVED, "" }));
	h.frame();
	h.frame();
	assert(h.show.response.status.kind == LOAD_FAILED, "%s", h.show.response.status);
	g_world.last.queue(web_view_event::message("unrelated"));
	h.frame();
	h.frame();
	assert(h.show.response.status.kind == LOAD_FAILED, "%s", h.show.response.status);
}

fn void a_failed_load_shows_the_error_page_until_the_page_loads_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	Url a = url::parse(mem, "https://a.example/")!!;
	defer a.free(mem);
	g_world.last.queue(web_view_event::load_failed(a, { NAME_NOT_RESOLVED, "" }));
	h.frame();
	h.frame();
	assert(!h.has_view(), "the error page replaces the page");
	world_reset_log();
	h.click_error_page_button();
	assert(logged("load https://a.example/") == 1, "Try again loads the failed URL: %s", g_world.log);
	g_world.last.queue(web_view_event::loaded(a));
	h.frame();
	h.frame();
	assert(h.has_view(), "a successful load brings the page back");
}

fn void a_failed_load_keeps_the_page_of_an_app_that_shows_its_own_error() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.show.no_error_page = true;
	h.set_url("https://a.example/");
	h.frame();
	Url a = url::parse(mem, "https://a.example/")!!;
	defer a.free(mem);
	g_world.last.queue(web_view_event::load_failed(a, { NAME_NOT_RESOLVED, "" }));
	h.frame();
	h.frame();
	assert(h.show.response.status.kind == LOAD_FAILED);
	assert(h.has_view());
}

fn void the_error_page_of_a_crashed_instance_reloads_it() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	g_world.last.queue(web_view_event::crashed({ CRASHED, "" }));
	h.frame();
	h.frame();
	assert(!h.has_view());
	world_reset_log();
	g_world.refuse_reload = true;
	h.click_error_page_button();
	assert(logged("reload") == 1, "%s", g_world.log);
	h.frame();
	bool failed = false;
	foreach (e : h.show.response.events) if (e.kind == COMMAND_FAILED && e.command == RELOAD) failed = true;
	assert(failed, "a failed reload is reported in the next pass: %s", h.show.response.events);
}

fn void tab_moves_the_focus_into_the_page_and_out_again() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.show.add_button = true;
	h.set_url("https://a.example/");
	h.frame();
	h.raw.events.push(event::key(TAB, true, false, {}));
	h.frame();
	h.frame();
	h.frame();
	assert(h.ctx.memory().has_focus(PAGE_ID), "Tab gives egui's focus to the page");
	assert(logged("focus NEXT") == 1, "%s", g_world.log);
	assert(g_world.last.focused);
	// Tab past the last element of the page.
	g_world.last.has_left = true;
	g_world.last.left = NEXT;
	h.frame();
	h.frame();
	h.frame();
	assert(logged("blur") >= 1, "%s", g_world.log);
	assert(!h.ctx.memory().has_focus(PAGE_ID), "the focus moved on from the page");
}

fn void a_missing_update_is_noticed() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	h.skip_update = true;
	for (int i = 0; i < 5; i++) h.frame();
	assert(!egui_webview::mailbox_of(&h.ctx).is_update_overdue(h.ctx.cumulative_pass_nr()));
	for (int i = 0; i < 10; i++) h.frame();
	assert(egui_webview::mailbox_of(&h.ctx).is_update_overdue(h.ctx.cumulative_pass_nr()));
	assert(!h.has_view(), "the widget says the update is missing");
}

fn void a_page_that_cannot_be_created_is_tried_once_per_source() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	g_world.fail_create = true;
	h.set_url("https://a.example/");
	h.frame();
	h.frame();
	assert(g_world.creates == 1);
	h.set_url("https://b.example/");
	h.frame();
	h.frame();
	assert(g_world.creates == 2);
}

fn void a_page_that_cannot_be_created_says_why() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	g_world.fail_create = true;
	h.set_url("https://a.example/");
	h.frame();
	h.frame();
	assert(h.show.response.error == egui_webview::BACKEND, "%s", h.show.response.error);
}

fn void a_memory_reset_closes_the_pages() @test
{
	Harness* h = mem::new(Harness);
	h.init();
	defer { h.free(); free(h); }
	h.set_url("https://a.example/");
	h.frame();
	// Reset egui's memory (its data, where the mailbox lives).
	IdTypeMap* data = h.ctx.data();
	data.free();
	*data = {};
	h.frame();
	assert(logged("destroy") == 1, "%s", g_world.log);
	h.frame();
	assert(g_world.creates == 2, "the page is created again once the mailbox is back");
}

// ---------------------------------------------------------------------------
// page_error.rs, web_error.rs

fn void errors_add_the_engines_message() @test
{
	PageLoadError e = { NAME_NOT_RESOLVED, "" };
	assert(string::tformat("%s", e) == "Could not find the server's address");
	e.message = "ERR_NAME_NOT_RESOLVED (-105)";
	assert(string::tformat("%s", e) == "Could not find the server's address: ERR_NAME_NOT_RESOLVED (-105)");
	PageCrashError c = { CRASHED, "" };
	assert(string::tformat("%s", c) == "The page's process crashed");
	c.message = "SIGSEGV (code 11)";
	assert(string::tformat("%s", c) == "The page's process crashed: SIGSEGV (code 11)");
}

fn void an_exception_without_a_name_is_only_its_message() @test
{
	WebError e = { .kind = EXCEPTION, .name = "SecurityError", .message = "Blocked a frame" };
	assert(string::tformat("%s", e) == "SecurityError: Blocked a frame");
	e.name = "";
	assert(string::tformat("%s", e) == "Blocked a frame");
}

// ---------------------------------------------------------------------------
// style.rs

fn void strings_cannot_escape_their_quotes() @test
{
	DString css;
	css.init(tmem);
	egui_webview::append_css_string(&css, "a\"b\\c\nd");
	assert(css.str_view() == "\"a\\\"b\\\\c\\a d\"", "%s", css.str_view());
	DString js;
	js.init(tmem);
	egui_webview::append_js_string(&js, "</script>\"\\\n\u2028");
	assert(js.str_view() == "\"\\u003c/script>\\\"\\\\\\u000a\\u2028\"", "%s", js.str_view());
}

fn void fonts_are_tried_by_both_kinds_of_name() @test
{
	FontDefinitions fonts;
	fonts.init(mem);
	defer fonts.free();
	fonts.families.insert(font_family::PROPORTIONAL, { "Ubuntu-Light", "Emoji" });
	fonts.families.insert(font_family::MONOSPACE, { "Hack", "Ubuntu-Light" });
	egui::Style style = style::default_();
	Css css = egui_webview::style_sheet(tmem, &style, &fonts);
	String s = css;
	assert(s.count("@font-face") == 3, "%s", s);
	assert(s.contains("font-family: \"egui Ubuntu-Light\", \"Ubuntu-Light\", \"egui Emoji\", \"Emoji\", system-ui, sans-serif;"), "%s", s);
	assert(s.contains("font-family: \"egui Hack\", \"Hack\", \"egui Ubuntu-Light\", \"Ubuntu-Light\", ui-monospace, monospace;"), "%s", s);
}

fn void a_style_without_fonts_still_has_colors() @test
{
	FontDefinitions fonts;
	fonts.init(mem);
	defer fonts.free();
	egui::Style style = style::default_();
	foreach (&f : style.text_styles) *f = {};
	String s = egui_webview::style_sheet(tmem, &style, &fonts);
	assert(!s.contains("font-family"), "%s", s);
	assert(s.contains("background-color"), "%s", s);
}

fn void no_style_removes_the_element() @test
{
	String removal = egui_webview::style_script(tmem, null);
	assert(removal.contains("remove()"), "%s", removal);
	Css css = (Css)"</style>";
	String script = egui_webview::style_script(tmem, &css);
	assert(script.contains("\\u003c/style>"), "%s", script);
}

// ---------------------------------------------------------------------------
// trust.rs

fn void only_full_trust_has_no_sandbox() @test
{
	foreach (PageTrust t : { PageTrust.ISOLATED, PageTrust.OWN_ORIGIN })
	{
		String sandbox = t.sandbox()!!;
		assert(sandbox.contains("allow-scripts"));
		assert(!sandbox.contains("allow-top-navigation"));
	}
	assert(@catch(PageTrust.FULL.sandbox()) == NOT_FOUND);
}

fn void only_own_origin_keeps_the_origin_in_the_sandbox() @test
{
	assert(!PageTrust.ISOLATED.sandbox()!!.contains("allow-same-origin"));
	assert(PageTrust.OWN_ORIGIN.sandbox()!!.contains("allow-same-origin"));
}

fn void sandboxed_pages_only_load_http_and_https() @test
{
	foreach (PageTrust t : { PageTrust.ISOLATED, PageTrust.OWN_ORIGIN })
	{
		foreach (String ok : { "http://example.com/", "https://example.com/" })
		{
			Url u = url::parse(tmem, ok)!!;
			assert(@ok(t.check_url(&u)), "%s", ok);
		}
		foreach (String bad : { "javascript:alert(1)", "blob:https://example.com/x", "data:text/html,hi", "about:blank", "file:///etc/passwd" })
		{
			Url u = url::parse(tmem, bad)!!;
			assert(@catch(t.check_url(&u)) == egui_webview::UNSUPPORTED_SCHEME, "%s", bad);
		}
	}
}

fn void full_trust_loads_any_url() @test
{
	Url u = url::parse(tmem, "blob:https://example.com/x")!!;
	assert(@ok(PageTrust.FULL.check_url(&u)));
}

// ---------------------------------------------------------------------------
// runtime.rs

fn void one_runtime_at_a_time() @test
{
	assert(@catch(egui_webview::runtime::engine()) == egui_webview::NO_RUNTIME);
	Runtime runtime = runtime::try_new()!!;
	Engine engine = egui_webview::runtime::engine()!!;
	assert(@catch(runtime::try_new()) == egui_webview::RUNTIME_ALIVE, "a second runtime fails");
	runtime.free();
	assert(@catch(egui_webview::runtime::engine()) == egui_webview::NO_RUNTIME);
	// The webview's engine survives the runtime, and a new runtime reuses it.
	Runtime again = runtime::try_new()!!;
	Engine engine2 = egui_webview::runtime::engine()!!;
	engine.release();
	engine2.release();
	again.free();
	assert(@catch(egui_webview::runtime::engine()) == egui_webview::NO_RUNTIME);
}

// ---------------------------------------------------------------------------
// win32/page_events.rs

fn void an_http_error_status_is_a_loaded_page() @test
{
	Url u = url::parse(tmem, "https://example.com/")!!;
	foreach (int http : { 400, 404, 500 })
	{
		assert(egui_webview::webview2_load_end_event(tmem, u, false, -1, http)!!.kind == LOADED, "%d", http);
	}
	foreach (int http : { 0, 302, 399 })
	{
		assert(egui_webview::webview2_load_end_event(tmem, u, false, -1, http)!!.kind == LOAD_FAILED, "%d", http);
	}
}

fn void a_canceled_load_is_not_reported() @test
{
	Url u = url::parse(tmem, "https://example.com/")!!;
	assert(!@ok(egui_webview::webview2_load_end_event(tmem, u, false, egui_webview::WEB_ERROR_STATUS_OPERATION_CANCELED, 0)));
	assert(egui_webview::webview2_load_end_event(tmem, u, false, egui_webview::WEB_ERROR_STATUS_OPERATION_CANCELED, 404)!!.kind == LOADED);
}

fn void load_errors_have_the_name_of_the_status() @test
{
	PageLoadError e = egui_webview::webview2_load_error(tmem, 13);
	assert(e.kind == NAME_NOT_RESOLVED);
	assert(e.message == "HOST_NAME_NOT_RESOLVED (13)", "%s", e.message);
	e = egui_webview::webview2_load_error(tmem, -1);
	assert(e.kind == OTHER);
	assert(e.message == "WebView2 error status -1", "%s", e.message);
}

fn void crash_kinds() @test
{
	assert(egui_webview::webview2_crash_kind(2) == KILLED); // TERMINATED
	assert(egui_webview::webview2_crash_kind(-1) == OTHER);
}

// ---------------------------------------------------------------------------
// C3 logic tests: URLs, sources, status, the instance

fn void urls_are_parsed_like_the_url_crate() @test
{
	Url u = url::parse(tmem, "HTTPS://Example.COM")!!;
	assert(u.as_str() == "https://example.com/", "%s", u.as_str());
	assert(u.scheme() == "https");
	assert(u.host_str()!! == "example.com");
	Url p = url::parse(tmem, "https://user@example.com:8080/a/b?c#d")!!;
	assert(p.as_str() == "https://user@example.com:8080/a/b?c#d");
	assert(p.host_str()!! == "example.com");
	Url about = url::parse(tmem, "about:blank")!!;
	assert(about.scheme() == "about" && !@ok(about.host_str()));
	assert(@catch(url::parse(tmem, "example.com")) == egui_webview::RELATIVE_URL_WITHOUT_BASE);
	assert(@catch(url::parse(tmem, "https://")) == egui_webview::EMPTY_HOST);
	assert(@catch(url::parse(tmem, "https://a b/")) == egui_webview::INVALID_URL_CHARACTER);
}

fn void html_is_loaded_as_a_data_url() @test
{
	String url = egui_webview::html_data_url(tmem, "<p>hi</p>");
	assert(url == "data:text/html;charset=utf-8;base64,PHA+aGk8L3A+", "%s", url);
}

fn void sources_compare_and_copy() @test
{
	Url a = url::parse(tmem, "https://a.example/")!!;
	WebViewSource s = web_view_source::url(a);
	WebViewSource c = s.copy(mem);
	defer c.free(mem);
	assert(s.eq(&c));
	assert(!@ok(s.html()));
	WebViewSource h = web_view_source::html("<p>");
	assert(h.html()!! == "<p>" && !h.eq(&s));
}

fn void the_status_is_replaced_by_loads_and_crashes() @test
{
	PageStatus status;
	defer status.free(mem);
	assert(status.kind == STARTING);
	Url a = url::parse(tmem, "https://a.example/")!!;
	WebViewEvent loading = web_view_event::loading(a);
	status.update(mem, &loading);
	assert(status.kind == LOADING && status.url.as_str() == "https://a.example/");
	WebViewEvent msg = web_view_event::message("x");
	status.update(mem, &msg);
	assert(status.kind == LOADING);
	WebViewEvent crash = web_view_event::crashed({ OUT_OF_MEMORY, "oom" });
	status.update(mem, &crash);
	assert(status.kind == CRASHED && status.crash_error.kind == OUT_OF_MEMORY && !status.url.serialization.len);
}

fn void the_backend_can_be_chosen_with_the_environment() @test
{
	assert(web_backend::ENV_VAR == "EGUI_WEBVIEW_BACKEND");
	assert(web_backend::FOR_TARGET == PLATFORM);
	assert(web_backend::current() == PLATFORM);
}

fn void a_webview_without_a_runtime_fails() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	eframe::EmbeddedViews views = eframe::embedded_views::detached();
	Url a = url::parse(tmem, "https://a.example/")!!;
	WebViewSource s = web_view_source::url(a);
	assert(@catch(webview_instance::new(mem, &ctx, PAGE_ID, &s, &views)) == egui_webview::NO_RUNTIME);
	Runtime runtime = runtime::new();
	defer runtime.free();
	assert(@catch(webview_instance::new(mem, &ctx, PAGE_ID, &s, &views)) == egui_webview::UNSUPPORTED_WINDOW, "a detached frame has no window");
	if (!egui_webview::cef_status().is_installed())
	{
		assert(@catch(webview_instance::new_cef(mem, &ctx, PAGE_ID, &s)) == egui_webview::CEF_NOT_INSTALLED);
	}
}

fn void the_instance_folds_events_and_reapplies_the_style() @test
{
	world_reset();
	defer world_clear();
	Context ctx;
	ctx.init();
	defer ctx.free();
	Fake* fake = new_fake();
	WebViewInstance w = webview_instance::with_backend(mem, PAGE_ID, fake);
	defer w.free();
	assert(w.backend_name() == "Fake");
	assert(w.status().kind == STARTING);
	w.set_page_style(&ctx, page_style::egui());
	assert(logged("start_script set") == 1 && logged("style") == 1, "%s", g_world.log);
	w.set_page_style(&ctx, page_style::egui());
	assert(logged("style") == 1, "an unchanged style sends nothing: %s", g_world.log);
	Url a = url::parse(tmem, "https://a.example/")!!;
	fake.queue(web_view_event::loaded(a));
	WebViewEvent[] events = w.take_events(tmem);
	assert(events.len == 1 && w.status().kind == LOADED);
	assert(logged("style") == 2, "a load re-applies the style: %s", g_world.log);
	w.set_page_style(&ctx, page_style::engine_default());
	assert(logged("start_script none") == 1 && logged("style") == 3, "%s", g_world.log);
}

fn void focus_moves_between_the_instance_and_its_page() @test
{
	world_reset();
	defer world_clear();
	Fake* fake = new_fake();
	WebViewInstance w = webview_instance::with_backend(mem, PAGE_ID, fake);
	defer w.free();
	assert(!@ok(w.poll_focus()));
	fake.focused = true; // the user clicked into the page
	FocusChange gained = w.poll_focus()!!;
	assert(gained.gained && w.page_focused);
	fake.has_left = true;
	fake.left = PREVIOUS;
	FocusChange lost = w.poll_focus()!!;
	assert(!lost.gained && lost.has_direction && lost.direction == PREVIOUS);
	assert(logged("blur") == 1 && !w.page_focused);
	w.apply_focus({ .gained = true, .has_direction = true, .direction = NEXT });
	assert(logged("focus NEXT") == 1);
}

fn void the_embedded_widget_reserves_an_embedded_view() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;
	EmbeddedWidget above = embedded_widget::new(true);
	FullOutput out = ctx.run_ui(&raw, fn (Ui* ui, void* user) {
		EmbeddedWidget* w = user;
		w.allocate(ui, PAGE_ID, { 300, 200 });
	}, &above);
	assert(out.platform_output.embedded_views.len == 1);
	assert(out.platform_output.embedded_views[0].side == ABOVE);
	assert(out.platform_output.embedded_views[0].rect.size() == (Vec2){ 300, 200 });
	assert(embedded_widget::new(false).placement == BELOW);
}

fn void cef_is_reported_missing() @test
{
	if (@ok(env::get_var(tmem, egui_webview::CEF_PATH_ENV))) return; // CEF is there
	assert(!egui_webview::cef_status().is_installed());
	assert(egui_webview::cef_status().kind == NOT_INSTALLED);
	assert(egui_webview::is_supported() == (env::WIN32 || env::DARWIN || env::LINUX));
}



// ---------------------------------------------------------------------------
// The page events of the macOS and Linux engines (plain logic, tested everywhere)

fn void wkwebview_errors_map_to_kinds() @test
{
	Url u = url::parse(tmem, "https://example.com/")!!;
	assert(!@ok(egui_webview::wkwebview_load_failed_event(tmem, u, egui_webview::NSURL_ERROR_CANCELLED, "cancelled")));
	WebViewEvent e = egui_webview::wkwebview_load_failed_event(tmem, u, -1003, "A server with the specified hostname could not be found.")!!;
	assert(e.kind == LOAD_FAILED && e.load_error.kind == NAME_NOT_RESOLVED);
	assert(e.load_error.message == "A server with the specified hostname could not be found. (-1003)", "%s", e.load_error.message);
	assert(egui_webview::wkwebview_load_error_kind(-1202) == CERTIFICATE);
	assert(egui_webview::wkwebview_load_error_kind(-1009) == OFFLINE);
	assert(egui_webview::wkwebview_load_error_kind(-1001) == TIMED_OUT);
	assert(egui_webview::wkwebview_load_error_kind(-1) == OTHER);
}

fn void webkitgtk_errors_map_to_kinds() @test
{
	Url u = url::parse(tmem, "https://example.com/")!!;
	assert(!@ok(egui_webview::webkitgtk_load_failed_event(tmem, u, "WebKitNetworkError", 302, "Load request cancelled")));
	WebViewEvent e = egui_webview::webkitgtk_load_failed_event(tmem, u, "g-resolver-error-quark", 0, "Error resolving host")!!;
	assert(e.load_error.kind == NAME_NOT_RESOLVED);
	assert(e.load_error.message == "Error resolving host (g-resolver-error-quark 0)", "%s", e.load_error.message);
	assert(egui_webview::webkitgtk_load_error_kind("g-io-error-quark", 39) == CONNECTION_FAILED);
	assert(egui_webview::webkitgtk_load_error_kind("g-tls-error-quark", 3) == CERTIFICATE);
	assert(egui_webview::webkitgtk_crash_kind(1) == OUT_OF_MEMORY);
	assert(egui_webview::webkitgtk_crash_kind(0) == CRASHED);
}

fn void the_platform_backend_needs_a_window_of_its_platform() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	WebViewSource s = web_view_source::html("");
	// A window of another platform's kind.
	NativeWindowHandle other = { .kind = env::WIN32 ? SurfaceKind.XLIB : SurfaceKind.WIN32, .window = 1 };
	fault err = @catch(egui_webview::create_platform_backend(mem, &ctx, &s, other));
	assert(err == egui_webview::UNSUPPORTED_WINDOW || (!env::WIN32 && !env::LINUX && !env::DARWIN && err == egui_webview::UNSUPPORTED), "%s", err);
}
module egui_webview_test @feat(LINUX);
import egui, egui_webview, egui_webview::gtk, raw_window_handle;

fn void without_webkitgtk_an_x11_window_gets_no_page() @test
{
	if (gtk::is_available()) return;
	Context ctx;
	ctx.init();
	defer ctx.free();
	WebViewSource s = web_view_source::html("");
	NativeWindowHandle x11 = { .kind = XLIB, .display = (void*)1, .window = 1 };
	assert(@catch(egui_webview::create_platform_backend(mem, &ctx, &s, x11)) == egui_webview::UNSUPPORTED);
}

// ---------------------------------------------------------------------------
// A real WebView2 page (Windows only; skipped when WebView2 is not installed). The page's profile goes to
// %LOCALAPPDATA%\egui_webview\testrun.WebView2.

module egui_webview_test @feat(WIN32);
import egui, emath, egui_webview, egui_webview::win32, raw_window_handle, std::io, std::core::string, std::time;

<* MSG *>
struct Msg
{
	void* hwnd;
	uint message;
	uptr wparam;
	iptr lparam;
	uint time;
	int x;
	int y;
	uint private_;
}

extern fn int peek_message_w(Msg* msg, void* hwnd, uint min, uint max, uint remove) @cname("PeekMessageW");
extern fn int translate_message(Msg* msg) @cname("TranslateMessage");
extern fn iptr dispatch_message_w(Msg* msg) @cname("DispatchMessageW");
extern fn void sleep_ms(uint ms) @cname("Sleep");

const uint WS_OVERLAPPEDWINDOW = 0x00CF0000;
const Char16[*] TEST_CLASS = { 'e', 'w', 'v', '_', 't', 'e', 's', 't', 0 };

<* Run the thread's message loop (where WebView2 calls back) for `ms` milliseconds. *>
fn void pump(uint ms)
{
	Clock start = clock::now();
	while (start.to_now().to_ms() < ms)
	{
		Msg msg;
		while (peek_message_w(&msg, null, 0, 0, 1))
		{
			translate_message(&msg);
			dispatch_message_w(&msg);
		}
		sleep_ms(5);
	}
}

<* Pump messages until the page sends an event of `kind` (with `message`, for MESSAGE), for at most `seconds`. *>
fn bool wait_for(WebViewInstance* page, WebViewEventKind kind, String message = "", int seconds = 30)
{
	for (int i = 0; i < seconds * 50; i++)
	{
		pump(20);
		bool found = false;
		@pool()
		{
			foreach (e : page.take_events(tmem))
			{
				if (e.kind == kind && (kind != MESSAGE || e.message == message)) found = true;
				if (e.kind == COMMAND_FAILED) io::eprintfn("webview2 test: %s", e);
			}
		};
		if (found) return true;
	}
	return false;
}

fn void a_real_webview2_page_loads_talks_and_follows_the_theme() @test
{
	if (!win32::is_available())
	{
		io::printn("WebView2 is not installed: skipped");
		return;
	}
	Context ctx;
	ctx.init();
	defer ctx.free();
	void* instance = win32::get_module_handle_w(null);
	win32::WndClassExW wc = { .cb_size = win32::WndClassExW::size, .wnd_proc = &win32::def_window_proc_w, .instance = instance, .class_name = &TEST_CLASS };
	win32::register_class_ex_w(&wc);
	// Never shown: the page works in a hidden window.
	void* hwnd = win32::create_window_ex_w(0, &TEST_CLASS, null, WS_OVERLAPPEDWINDOW, 0, 0, 800, 600, null, null, instance, null);
	assert(hwnd != null);
	defer win32::destroy_window(hwnd);
	NativeWindowHandle window = { .kind = WIN32, .window = (ulong)(uptr)hwnd };

	WebViewSource source = web_view_source::html("<title>egui</title><script>window.ipc.postMessage('hello from ' + document.title)</script>");
	Backend backend = egui_webview::create_platform_backend(mem, &ctx, &source, window)!!;
	WebViewInstance page = webview_instance::with_backend(mem, (Id)0x77, backend);
	defer page.free();
	assert(page.backend_name() == "WebView2");

	assert(wait_for(&page, MESSAGE, "hello from egui"), "the page's script reaches the app through window.ipc");
	assert(page.status().kind == LOADED || wait_for(&page, LOADED), "%s", *page.status());

	// The page sees egui's theme as its prefers-color-scheme.
	backend.set_theme(DARK);
	page.evaluate_script((JavaScript)"window.ipc.postMessage(matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light')");
	assert(wait_for(&page, MESSAGE, "dark"), "dark theme");
	backend.set_theme(LIGHT);
	page.evaluate_script((JavaScript)"window.ipc.postMessage(matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light')");
	assert(wait_for(&page, MESSAGE, "light"), "light theme");

	// The style sheet of egui's style is in the page.
	page.set_page_style(&ctx, page_style::egui());
	page.evaluate_script((JavaScript)"window.ipc.postMessage(document.getElementById('egui-webview-style') ? 'styled' : 'unstyled')");
	assert(wait_for(&page, MESSAGE, "styled"), "the egui page style");

	// Placing the page shows its window at the view's rect.
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;
	FullOutput out = ctx.run_ui(&raw, fn (Ui* ui, void* user) {
		((WebViewInstance*)user).widget.allocate(ui, (Id)0x77, { 400, 300 });
	}, &page);
	page.place(&ctx, out.platform_output.embedded_views);
	win32::WebView2Backend* wv2 = (win32::WebView2Backend*)backend.ptr;
	assert(wv2.host_visible && wv2.bounds.right - wv2.bounds.left == 400 && wv2.bounds.bottom - wv2.bounds.top == 300);
	page.place(&ctx, {});
	assert(!wv2.host_visible);

	// A page that can't be found fails to load.
	page.load_url(url::parse(tmem, "http://egui-webview-test.invalid/")!!);
	assert(wait_for(&page, LOAD_FAILED), "a failed load");
	assert(page.status().kind == LOAD_FAILED && page.status().load_error.kind == NAME_NOT_RESOLVED, "%s", *page.status());
	assert(page.can_go_back(), "the failed page follows the first one in the history");
}
