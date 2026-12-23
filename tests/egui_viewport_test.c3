module egui_viewport_test;
import egui, emath, epaint, ecolor, std::math @norecurse;

// Multiple viewports (Rust: `ContextImpl::begin_pass` / `end_pass` with the viewport stack, `ViewportState`,
// `show_viewport_deferred`, `show_viewport_immediate`, `send_viewport_cmd_to`, per-viewport repaint and
// `FullOutput::viewport_output`). Headless: a fake immediate viewport renderer runs the nested passes.

const ViewportId CHILD = (ViewportId)0x1234;
const ViewportId GRAND = (ViewportId)0x5678;
const Color32 ROOT_COLOR = { 10, 20, 30, 255 };
const Color32 CHILD_COLOR = { 200, 100, 50, 255 };

// ---------------------------------------------------------------------------
// Harness

struct Harness
{
	Context ctx;
	RawInput raw; // of the root viewport
	RawInput child_raw; // of CHILD (or another viewport, see `run_viewport`)
}

fn void Harness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
	self.child_raw.init(mem);
	self.child_raw.viewport_id = CHILD;
	self.child_raw.screen_rect = rect::from_min_size({ 0, 0 }, { 300, 200 });
	self.child_raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.child_raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.root(&self, UiFn run_ui, void* user) => self.ctx.run_ui(&self.raw, run_ui, user);

<* Run a pass of the deferred viewport `id` with its callback from `out` (as an integration does). *>
fn FullOutput Harness.run_viewport(&self, FullOutput* out, ViewportId id)
{
	ViewportOutput vo = out.viewport_outputs.get(id)!!;
	assert(vo.viewport_ui_cb != null);
	self.child_raw.viewport_id = id;
	return self.ctx.run_ui(&self.child_raw, vo.viewport_ui_cb, vo.viewport_ui_user);
}

fn bool has_rect_of(FullOutput* out, Color32 color)
{
	foreach (s : out.shapes) if (s.shape.kind == RECT && s.shape.rect.fill == color) return true;
	return false;
}

<* What a viewport callback saw. *>
struct Seen
{
	int calls;
	ViewportClass class;
	ViewportId id;
	ViewportId parent;
	Rect screen_rect;
	bool close_requested;
	LayerId layer;
	bool show_grand; // the child shows GRAND (deferred)
	bool send_title; // the child sends itself a TITLE command
}

fn void child_ui(Ui* ui, ViewportClass class, void* user)
{
	Seen* seen = user;
	seen.calls++;
	seen.class = class;
	seen.id = ui.ctx.viewport_id();
	seen.parent = ui.ctx.parent_viewport_id();
	seen.screen_rect = ui.ctx.input().screen_rect;
	seen.close_requested = ui.ctx.input().viewport().close_requested();
	seen.layer = ui.layer_id();
	ui.label("child");
	ui.painter.rect_filled(rect::from_min_size(ui.max_rect().min, { 10, 10 }), corner_radius::ZERO, CHILD_COLOR);
	if (seen.send_title) ui.ctx.send_viewport_cmd(viewport_command::title("from child"));
	if (seen.show_grand)
	{
		ui.ctx.show_viewport_deferred(GRAND, viewport_builder::default_().with_title("Grand"), fn (Ui* ui, ViewportClass class, void* user) {
			ui.label("grand");
		});
	}
}

<* The root ui of the tests: shows CHILD deferred (if `deferred`) or immediate (if `immediate`). *>
struct RootUi
{
	bool deferred;
	bool immediate;
	Seen seen; // what the child's callback saw
	// Checked around an immediate child:
	ViewportId id_after;
	Rect screen_rect_after;
	bool in_pass_after;
	sz shapes_before;
	sz shapes_after;
	Id root_id;
}

fn void root_ui(Ui* ui, void* user)
{
	RootUi* r = user;
	ui.label("root");
	ui.painter.rect_filled(rect::from_min_size({ 50, 50 }, { 10, 10 }), corner_radius::ZERO, ROOT_COLOR);
	r.root_id = ui.id;
	ViewportBuilder builder = viewport_builder::default_().with_title("Child").with_inner_size({ 300, 200 });
	if (r.deferred) ui.ctx.show_viewport_deferred(CHILD, builder, &child_ui, &r.seen);
	if (r.immediate)
	{
		r.shapes_before = ui.ctx.layer_shapes(ui.layer_id()).len();
		ui.ctx.show_viewport_immediate(CHILD, builder, &child_ui, &r.seen);
		r.id_after = ui.ctx.viewport_id();
		r.screen_rect_after = ui.ctx.input().screen_rect;
		r.in_pass_after = ui.ctx.in_pass;
		ui.label("after");
		r.shapes_after = ui.ctx.layer_shapes(ui.layer_id()).len();
	}
}

<* A fake immediate viewport renderer: runs the nested pass of the child and records its output. *>
struct FakeRenderer
{
	int calls;
	ViewportIdPair ids;
	String title;
	ViewportClass class;
	sz num_commands;
	sz num_viewports;
	bool has_child_rect;
	bool has_root_rect;
	bool close; // give the child a CLOSE event
}

fn void fake_renderer(Context* ctx, ImmediateViewport* viewport, void* user)
{
	FakeRenderer* r = user;
	r.calls++;
	r.ids = viewport.ids;
	r.title = viewport.builder.title;
	ViewportEvent[1] close = { CLOSE };
	RawInput raw;
	raw.init(tmem);
	raw.viewport_id = viewport.ids.this;
	raw.screen_rect = rect::from_min_size({ 0, 0 }, viewport.builder.inner_size);
	raw.pixels_per_point = 1.0f;
	if (r.close) raw.viewport.events = &close;
	FullOutput out = ctx.run_ui(&raw, viewport.viewport_ui_cb, viewport.user);
	r.class = out.viewport_output.class;
	r.num_commands = 0;
	out.viewport_outputs.@each(; ViewportId id, ViewportOutput vo) { r.num_commands += vo.commands.len(); };
	r.num_viewports = out.viewport_outputs.len();
	r.has_child_rect = has_rect_of(&out, CHILD_COLOR);
	r.has_root_rect = has_rect_of(&out, ROOT_COLOR);
}

// ---------------------------------------------------------------------------
// Ids

fn void viewport_id_basics() @test
{
	ViewportId a = viewport_id::from_hash_of("a");
	assert(a == viewport_id::from_hash_of("a"));
	assert(a != viewport_id::from_hash_of("b"));
	assert(a != viewport_id::ROOT);
	assert(viewport_id::ROOT.id() == (Id)0);

	ViewportIdPair pair = viewport_id_pair::from_self_and_parent(a, viewport_id::ROOT);
	assert(pair.this == a && pair.parent == viewport_id::ROOT);
	assert(pair != viewport_id_pair::ROOT);
	assert(viewport_id_pair::ROOT == viewport_id_pair::from_self_and_parent(viewport_id::ROOT, viewport_id::ROOT));

	ViewportIdMap{int} map;
	map.init(mem);
	defer map.free();
	map.set(a, 1);
	map.set(viewport_id::ROOT, 2);
	map.set(a, 3);
	assert(map.len() == 2);
	assert(map.get(a)!! == 3);
	assert(map.get(viewport_id::ROOT)!! == 2);
	assert(!map.has_key(viewport_id::from_hash_of("b")));

	ViewportIdSet set;
	set.init(mem);
	defer set.free();
	set.add(a);
	set.add(a);
	assert(set.len() == 1 && set.contains(a) && !set.contains(viewport_id::ROOT));
}

// ---------------------------------------------------------------------------
// Deferred viewports

fn void deferred_viewport_output_and_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	assert(r.seen.calls == 0, "a deferred viewport's ui runs later, by the integration");
	assert(out.viewport_outputs.len() == 2);
	ViewportOutput root = out.viewport_outputs.get(viewport_id::ROOT)!!;
	assert(root.class == ROOT && root.viewport_ui_cb == null);
	ViewportOutput child = out.viewport_outputs.get(CHILD)!!;
	assert(child.class == DEFERRED);
	assert(child.parent == viewport_id::ROOT);
	assert(child.builder.has_title && child.builder.title == "Child");
	assert(child.builder.inner_size == (Vec2){ 300, 200 });
	assert(child.viewport_ui_cb != null);
	assert(out.viewport_output.class == ROOT);
	assert(has_rect_of(&out, ROOT_COLOR) && !has_rect_of(&out, CHILD_COLOR));

	// The integration runs the child when it needs a repaint.
	FullOutput cout = h.run_viewport(&out, CHILD);
	assert(r.seen.calls == 1);
	assert(r.seen.class == DEFERRED);
	assert(r.seen.id == CHILD && r.seen.parent == viewport_id::ROOT);
	assert(r.seen.screen_rect.size() == (Vec2){ 300, 200 });
	assert(has_rect_of(&cout, CHILD_COLOR) && !has_rect_of(&cout, ROOT_COLOR), "the child's own shapes");
	assert(cout.viewport_output.class == DEFERRED);
	assert(cout.viewport_outputs.has_key(viewport_id::ROOT) && cout.viewport_outputs.has_key(CHILD));

	// Outside a pass the root is current again, with its own state.
	assert(h.ctx.viewport_id() == viewport_id::ROOT);
	assert(h.ctx.input().screen_rect.size() == (Vec2){ 800, 600 });
	assert(h.ctx.input_for(CHILD).screen_rect.size() == (Vec2){ 300, 200 });
	assert(h.ctx.cumulative_pass_nr_for(CHILD) == 1);
	assert(h.ctx.cumulative_pass_nr_for(viewport_id::ROOT) == 1);

	// The child keeps living while the root shows it, and can be repainted on its own.
	out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.has_key(CHILD));
	cout = h.run_viewport(&out, CHILD);
	cout = h.run_viewport(&out, CHILD);
	assert(r.seen.calls == 3);
	assert(h.ctx.cumulative_pass_nr_for(CHILD) == 3);
	assert(h.ctx.cumulative_frame_nr_for(CHILD) == 3);
	assert(h.ctx.cumulative_pass_nr_for(viewport_id::ROOT) == 2);
}

<* The root Ui of other viewports gets an id of their own (Rust: `ViewportId::root_ui_id`). *>
fn void deferred_viewport_root_ui_id() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	Id root_id = r.root_id;
	Id child_id;
	ViewportOutput vo = out.viewport_outputs.get(CHILD)!!;
	h.child_raw.viewport_id = CHILD;
	h.ctx.run_ui(&h.child_raw, fn (Ui* ui, void* user) { *(Id*)user = ui.id; }, &child_id);
	assert(child_id != root_id);
}

// ---------------------------------------------------------------------------
// Immediate viewports

fn void immediate_viewport_nested_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	FakeRenderer fake;
	h.ctx.set_immediate_viewport_renderer(&fake_renderer, &fake);
	RootUi r = { .immediate = true };
	r.seen.send_title = true;
	FullOutput out = h.root(&root_ui, &r);

	assert(fake.calls == 1);
	assert(fake.ids.this == CHILD && fake.ids.parent == viewport_id::ROOT);
	assert(fake.title == "Child");
	assert(r.seen.calls == 1);
	assert(r.seen.class == IMMEDIATE);
	assert(r.seen.id == CHILD && r.seen.parent == viewport_id::ROOT);
	assert(r.seen.screen_rect.size() == (Vec2){ 300, 200 });
	assert(fake.class == IMMEDIATE, "the nested pass's output");
	assert(fake.has_child_rect && !fake.has_root_rect);
	assert(fake.num_viewports == 2);
	assert(fake.num_commands == 0, "nested passes hand out no commands");

	// The parent's state is intact after the nested pass.
	assert(r.id_after == viewport_id::ROOT);
	assert(r.screen_rect_after.size() == (Vec2){ 800, 600 });
	assert(r.in_pass_after);
	assert(r.shapes_after > r.shapes_before, "the root ui goes on painting into its own layer");
	assert(has_rect_of(&out, ROOT_COLOR) && !has_rect_of(&out, CHILD_COLOR));

	ViewportOutput child = out.viewport_outputs.get(CHILD)!!;
	assert(child.class == IMMEDIATE);
	assert(child.parent == viewport_id::ROOT);
	assert(child.viewport_ui_cb == null);
	// The commands of all viewports are handed out by the outermost pass.
	assert(child.commands.len() == 1 && child.commands[0].kind == TITLE && child.commands[0].title == "from child");
	assert(out.viewport_output.commands.len() == 0, "the root's own commands");

	// Handed out once.
	r.seen.send_title = false;
	out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.get(CHILD)!!.commands.len() == 0);
	assert(fake.calls == 2 && r.seen.calls == 2);
}

fn void immediate_viewport_close_event() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	FakeRenderer fake = { .close = true };
	h.ctx.set_immediate_viewport_renderer(&fake_renderer, &fake);
	RootUi r = { .immediate = true };
	h.root(&root_ui, &r);
	assert(r.seen.close_requested, "the child's input has the CLOSE event");
	assert(!h.ctx.input().viewport().close_requested(), "not the root's");
	assert(h.ctx.viewport_for(CHILD).close_requested(), "the child's latest window info");
	assert(!h.ctx.viewport_for(viewport_id::ROOT).close_requested());
}

// ---------------------------------------------------------------------------
// Embedded fallback

fn void embedded_fallback() @test
{
	// embed_viewports (the default): both kinds are shown in a Window, right away.
	Harness h;
	h.init();
	defer h.free();
	assert(h.ctx.embed_viewports());
	FakeRenderer fake;
	h.ctx.set_immediate_viewport_renderer(&fake_renderer, &fake);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	assert(r.seen.calls == 1 && r.seen.class == EMBEDDED_WINDOW);
	assert(r.seen.layer.order == MIDDLE, "in a Window");
	assert(r.seen.id == viewport_id::ROOT);
	assert(out.viewport_outputs.len() == 1 && out.viewport_outputs.has_key(viewport_id::ROOT));
	for (int i = 0; i < 30; i++) out = h.root(&root_ui, &r); // a new Window is invisible at first, then fades in
	assert(has_rect_of(&out, CHILD_COLOR) && has_rect_of(&out, ROOT_COLOR), "painted in the root viewport");

	r = { .immediate = true };
	out = h.root(&root_ui, &r);
	assert(r.seen.calls == 1 && r.seen.class == EMBEDDED_WINDOW && r.seen.layer.order == MIDDLE);
	assert(fake.calls == 0);
	assert(out.viewport_outputs.len() == 1);

	// No immediate renderer: immediate viewports are embedded even with embed_viewports false.
	Harness h2;
	h2.init();
	defer h2.free();
	h2.ctx.set_embed_viewports(false);
	assert(!h2.ctx.embed_viewports());
	RootUi r2 = { .immediate = true };
	out = h2.root(&root_ui, &r2);
	assert(r2.seen.calls == 1 && r2.seen.class == EMBEDDED_WINDOW && r2.seen.layer.order == MIDDLE);
	assert(out.viewport_outputs.len() == 1);
}

// ---------------------------------------------------------------------------
// Lifetime

fn void child_removed_when_not_shown() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.has_key(CHILD));
	r.deferred = false;
	out = h.root(&root_ui, &r);
	assert(!out.viewport_outputs.has_key(CHILD), "not shown during its parent's pass");
	assert(out.viewport_outputs.has_key(viewport_id::ROOT));
	assert(out.viewport_outputs.len() == 1);
}

fn void grandchildren_removed_with_parent() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	r.seen.show_grand = true;
	FullOutput out = h.root(&root_ui, &r);
	FullOutput cout = h.run_viewport(&out, CHILD);
	ViewportOutput grand = cout.viewport_outputs.get(GRAND)!!;
	assert(grand.parent == CHILD && grand.class == DEFERRED && grand.builder.title == "Grand");

	// The root's pass keeps the grand-child (it is not the root's child).
	out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.has_key(CHILD) && out.viewport_outputs.has_key(GRAND));
	FullOutput gout = h.run_viewport(&out, GRAND);
	assert(gout.viewport_output.parent == CHILD);

	// A child pass without it drops it.
	r.seen.show_grand = false;
	cout = h.run_viewport(&out, CHILD);
	assert(!cout.viewport_outputs.has_key(GRAND));

	// Shown again, then the child goes: both are gone.
	r.seen.show_grand = true;
	out = h.root(&root_ui, &r);
	cout = h.run_viewport(&out, CHILD);
	assert(cout.viewport_outputs.has_key(GRAND));
	r.deferred = false;
	out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.len() == 1 && out.viewport_outputs.has_key(viewport_id::ROOT));
}

fn void root_never_removed() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	for (int i = 0; i < 3; i++)
	{
		FullOutput cout = h.run_viewport(&out, CHILD);
		assert(cout.viewport_outputs.has_key(viewport_id::ROOT));
		assert(cout.viewport_outputs.get(viewport_id::ROOT)!!.class == ROOT);
	}
	// A pass of a viewport nobody shows does not remove the root either.
	RawInput other;
	other.init(mem);
	defer other.free(mem);
	other.viewport_id = (ViewportId)99;
	out = h.ctx.run_ui(&other, fn (Ui* ui, void* user) {});
	assert(out.viewport_outputs.has_key(viewport_id::ROOT));
	out = h.root(&root_ui, &r);
	assert(out.viewport_outputs.has_key(viewport_id::ROOT));
	assert(!out.viewport_outputs.has_key((ViewportId)99), "never shown by its parent, the root");
}

// ---------------------------------------------------------------------------
// Commands and repaint

fn void send_viewport_cmd_to_lands_in_that_viewport() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(&root_ui, &r);
	FullOutput cout = h.run_viewport(&out, CHILD);
	assert(cout.viewport_outputs.get(CHILD)!!.repaint_delay == double::inf);

	out = h.root(fn (Ui* ui, void* user) {
		root_ui(ui, user);
		ui.ctx.send_viewport_cmd_to(CHILD, viewport_command::inner_size({ 123, 45 }));
	}, &r);
	ViewportOutput child = out.viewport_outputs.get(CHILD)!!;
	assert(child.commands.len() == 1 && child.commands[0].kind == INNER_SIZE && child.commands[0].size == (Vec2){ 123, 45 });
	assert(child.repaint_delay == 0.0, "the target viewport is repainted");
	assert(out.viewport_outputs.get(viewport_id::ROOT)!!.commands.len() == 0);
	assert(out.viewport_output.commands.len() == 0);

	// Sent outside a pass: kept for the next outermost pass.
	h.ctx.send_viewport_cmd_to(CHILD, viewport_command::title("later"));
	cout = h.run_viewport(&out, CHILD);
	child = cout.viewport_outputs.get(CHILD)!!;
	assert(child.commands.len() == 1 && child.commands[0].title == "later");
	assert(cout.viewport_output.commands.len() == 1, "the ended viewport's own output");
}

fn void per_viewport_repaint_delay() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(fn (Ui* ui, void* user) {
		root_ui(ui, user);
		ui.ctx.request_repaint_after_for(5.0, CHILD);
	}, &r);
	assert(out.viewport_outputs.get(CHILD)!!.repaint_delay == 5.0);
	assert(out.viewport_outputs.get(viewport_id::ROOT)!!.repaint_delay == double::inf);
	assert(out.viewport_output.repaint_delay == double::inf);
	ViewportId child_id = CHILD;
	assert(h.ctx.has_requested_repaint_for(&child_id));

	h.child_raw.viewport_id = CHILD;
	FullOutput cout = h.ctx.run_ui(&h.child_raw, fn (Ui* ui, void* user) {
		ui.ctx.request_repaint_after(2.0);
	});
	assert(cout.viewport_output.repaint_delay == 2.0);
	assert(cout.viewport_outputs.get(CHILD)!!.repaint_delay == 2.0);
	assert(cout.viewport_outputs.get(viewport_id::ROOT)!!.repaint_delay == double::inf, "the root was not asked");
	ViewportId root_id = viewport_id::ROOT;
	assert(!h.ctx.has_requested_repaint_for(&root_id));

	// The root asks for itself.
	out = h.root(fn (Ui* ui, void* user) {
		root_ui(ui, user);
		ui.ctx.request_repaint();
	}, &r);
	assert(out.viewport_output.repaint_delay == 0.0);
	assert(out.viewport_outputs.get(CHILD)!!.repaint_delay == 2.0, "the child's own request stands");
}

<* Passes alternating between viewports with the same pixels_per_point keep the font atlas. *>
fn void fonts_do_not_thrash() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	h.raw.max_texture_side = 4096; // the child's integration doesn't tell
	RootUi r = { .deferred = true };
	FullOutput out;
	FullOutput cout;
	for (int i = 0; i < 3; i++)
	{
		out = h.root(&root_ui, &r);
		cout = h.run_viewport(&out, CHILD);
	}
	assert(out.textures_delta.set.len() == 0, "no new glyphs, no new atlas");
	assert(cout.textures_delta.set.len() == 0);
}

<* A deferred viewport's pass can run while its window is closed and shown again: its state stays. *>
fn void viewport_memory_is_per_viewport() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out = h.root(fn (Ui* ui, void* user) {
		root_ui(ui, user);
		ui.ctx.memory().request_focus(id::new("root focus"));
	}, &r);
	h.child_raw.viewport_id = CHILD;
	h.ctx.run_ui(&h.child_raw, fn (Ui* ui, void* user) {
		assert(ui.ctx.memory().focus_id != id::new("root focus"), "focus is per viewport");
		ui.ctx.memory().request_focus(id::new("child focus"));
	});
	assert(h.ctx.memory().focus_id == id::new("root focus"), "the root's focus is back");
}

<*
 C3: a viewport's pointer events stay readable through `Context.input_for` after the pass's frame allocator is freed
 (egui_dock's native windows read the last pass of another viewport). Regression: they pointed into the freed tmem.
*>
fn void input_for_pointer_events_outlive_the_pass() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.ctx.set_embed_viewports(false);
	RootUi r = { .deferred = true };
	FullOutput out;
	@pool() { out = h.root(&root_ui, &r); };
	@pool()
	{
		out = h.root(&root_ui, &r);
		h.child_raw.events.push(event::pointer_moved({ 20, 20 }));
		h.child_raw.events.push(event::pointer_button({ 20, 20 }, PRIMARY, true, {}));
		h.child_raw.events.push(event::pointer_button({ 20, 20 }, PRIMARY, false, {}));
		h.run_viewport(&out, CHILD);
		h.child_raw.events.clear();
	};
	// Reuse (and scribble over) the temporary memory the child's pass used.
	@pool()
	{
		char[] junk = mem::talloc_array(char, 1 << 16);
		junk[..] = 0xAB;
	};
	@pool()
	{
		out = h.root(&root_ui, &r);
		PointerState* p = &h.ctx.input_for(CHILD).pointer;
		assert(p.pointer_events.entries == p.kept_events.entries, "the events are the owned copy");
		assert(p.any_pressed() && p.any_released(), "the child's press and release are still there");
		assert(!h.ctx.input().pointer.any_released(), "the root's own input is its own");
	};
}
