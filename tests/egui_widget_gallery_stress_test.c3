<*
 A headless stress test of the widget gallery (examples/widget_gallery_vulkan/src/gallery/, one module per file:
 `widget_gallery::gallery_state` and a module per page), driven by egui_kittest.

 Every frame of every test is checked: the shapes of the output have no NaN clip rect or bounding rect, the
 tessellated meshes are valid (indices in range) with finite vertex positions and UVs, and the AccessKit nodes have
 no NaN bounds. The tests:
 - every category at two window sizes and two pixels-per-point;
 - selecting the categories by clicking the side panel;
 - an interaction fuzz per category: every input node found through the AccessKit tree is scrolled to, clicked,
   right-clicked, hovered, focused, typed into, dragged or stepped (AccessKit increment / decrement / set value),
   then a deterministic pseudo-random sequence of pointer, wheel, key and text events;
 - "Show all windows": every Window variant, dragged, resized, collapsed and closed;
 - the Docking page (egui_dock): tabs dragged to split, regroup and float, the floating window docked back by its
   tab bar, tabs closed and the layout reset;
 - the Node graph page (egui_graph): every node clicked and dragged, an edge drawn between two sockets, a node
   selected and deleted, the graph reset;
 - the Flex & Grid page: every playground setting (direction, wrap, justify, align, gap, grow, height, item and
   card counts), settling with no discard pass, and the window narrowed from 1280 to 320 points and widened back,
   with the items inside the page and not overlapping at every width;
 - the two themes (Midnight and Paper) read from examples/widget_gallery_vulkan/themes: both parse with no error,
   every page runs under each, a broken theme file keeps the previous theme and reports where it broke;
 - dark / light and the themes switched and reloaded mid-run;
 - dragging the side panel's edge and the sliders, in a tiny window too;
 - the Menus page: the toolbar's buttons and overflow menu, the command palette (its shortcut and button, typing,
   Enter, Escape), the grid menu and the grid context menu, the segmented controls, and the radial menu (its button,
   a click pick, right-press-and-hold in its box) and the nested radial menu beside it (a pick one and two rings out).

 The C3 test runner reports leaks: the gallery and the harnesses must free everything.
*>
module egui_widget_gallery_stress_test;
import egui, egui_kittest, egui_dock, egui_dock::dock_state, widget_gallery::gallery_state, widget_gallery::themes,
	widget_gallery::graph_page, widget_gallery::flex_grid_page, widget_gallery::dock_page, widget_gallery::menus_page, emath, ecolor, epaint, accesskit_consumer, std::math @norecurse, std::io, std::io::file, std::io::path, std::collections::list;

// ---------------------------------------------------------------------------------------------------------------------
// Helpers

<* Print every event (to find the steps to reproduce a failure). *>
const bool TRACE = false;

<* A deterministic pseudo-random generator (xorshift64*), so every run does the same thing. *>
struct Rng
{
	ulong state;
}

fn ulong Rng.next(&self)
{
	ulong x = self.state;
	x ^= x >> 12;
	x ^= x << 25;
	x ^= x >> 27;
	self.state = x;
	return x * 0x2545F4914F6CDD1D;
}

<* A number in `0..n`. *>
fn int Rng.below(&self, int n) => (int)((self.next() >> 33) % (ulong)n);

<* A float in `lo..hi`. *>
fn float Rng.range(&self, float lo, float hi) => lo + (float)((self.next() >> 40) & 0xFFFFFF) / (float)0xFFFFFF * (hi - lo);

<* The gallery's ui closure for `build_ui_state`. *>
fn void gallery_ui(Ui* ui, void* state) => ((GalleryState*)state).ui(ui);

<* Where the theme files are, from the egui.c3l folder the tests run in. *>
const String THEME_DIR = "examples/widget_gallery_vulkan/themes";

<* Set up a gallery state that looks for its themes in the repository (`free` it). *>
fn void init_gallery(GalleryState* g, int theme = 0)
{
	g.init(mem);
	g.themes.add_dir(THEME_DIR, "repository");
	g.themes.selected = theme;
}

<* A harness running `g` in a window of `size` points at `ppp` pixels per point. *>
fn Harness* new_harness(GalleryState* g, Vec2 size = { 1280, 800 }, float ppp = 1.0f)
{
	return harness::builder()
		.with_size(size)
		.with_pixels_per_point(ppp)
		.with_accessibility_check(false)  // reported by `report_unnamed` instead
		.with_wait_for_loading(false)     // the gallery always shows spinners
		.with_step_dt(1.0f / 30.0f)
		.build_ui_state(&gallery_ui, g);
}

<* The checks of the paint and layout invariants, made after every frame. *>
struct Checker
{
	String action;  // the last action, for failure messages (static strings or tmem of the current pool)
	ulong frames;
	ulong shapes;
	ulong vertices;
}

<* Abort with `what` if `r` has a NaN. *>
macro void check_rect(Rect r, String what, String context)
{
	assert(!r.any_nan(), "%s: NaN in %s: %s", context, what, r);
}

<*
 Check the last frame of `h`: shapes, tessellated meshes and AccessKit bounds. `context` names the test step in
 the failure message.
*>
fn void Checker.check(&self, Harness* h, String context_)
{
	self.frames++;
	String context = string::tformat("%s (frame %d, after %s)", context_, self.frames, self.action);
	FullOutput* out = h.output();
	assert(math::is_finite(out.pixels_per_point) && out.pixels_per_point > 0, "%s: pixels_per_point %f", context, out.pixels_per_point);
	foreach (&cs : out.shapes)
	{
		check_rect(cs.clip_rect, "a clip rect", context);
		Rect b = cs.shape.visual_bounding_rect();
		if (b.any_nan()) describe_nan_shape(&cs.shape, context);
		check_rect(b, "a shape's bounding rect", context);
		self.shapes++;
	}
	ClippedPrimitiveList prims = h.ctx.tessellate(out.shapes.array_view(), out.pixels_per_point);
	foreach (&p : prims)
	{
		check_rect(p.clip_rect, "a primitive's clip rect", context);
		if (p.primitive.kind != MESH) continue;
		Mesh* m = &p.primitive.mesh;
		assert(m.indices.len() % 3 == 0, "%s: %d indices (not triangles)", context, m.indices.len());
		foreach (i : m.indices) assert((sz)i < m.vertices.len(), "%s: index %d out of %d vertices", context, i, m.vertices.len());
		foreach (&v : m.vertices)
		{
			assert(v.pos.is_finite(), "%s: vertex position %s", context, v.pos);
			assert(v.uv.is_finite(), "%s: vertex uv %s", context, v.uv);
		}
		self.vertices += (ulong)m.vertices.len();
	}
	foreach (&n : h.root().children_recursive())
	{
		if (try b = n.node.raw_bounds())
		{
			assert(!math::is_nan(b.x0) && !math::is_nan(b.y0) && !math::is_nan(b.x1) && !math::is_nan(b.y1),
				"%s: NaN bounds of %s node", context, n.role().rust_name());
		}
	}
}

<* Print a shape whose bounding rect is NaN (before failing). *>
fn void describe_nan_shape(Shape* shape, String context)
{
	io::printfn("[gallery] %s: shape kind %s with a NaN bounding rect", context, shape.kind);
	switch (shape.kind)
	{
		case PATH: io::printfn("  path points %s stroke %s", shape.path.points, shape.path.stroke.width);
		case RECT: io::printfn("  rect %s", shape.rect.rect);
		case CIRCLE: io::printfn("  circle %s r %s", shape.circle.center, shape.circle.radius);
		case LINE_SEGMENT: io::printfn("  segment %s", shape.line_segment.points);
		case TEXT: io::printfn("  text at %s, galley rect %s", shape.text.pos, shape.text.galley.rect);
		case MESH: io::printfn("  mesh of %d vertices", shape.mesh.vertices.len());
		default: break;
	}
}

<* Run one frame per queued event (one frame if none), checking each. *>
fn void Checker.step(&self, Harness* h, String context)
{
	@pool()
	{
		h.step();
		self.check(h, context);
	};
}

<* Queue `e` and run one checked frame for it. *>
fn void Checker.event(&self, Harness* h, Event e, String context)
{
	switch (e.kind)
	{
		case POINTER_MOVED: self.action = string::tformat("pointer moved to %s", e.pos);
		case POINTER_BUTTON: self.action = string::tformat("%s %s at %s", e.button.button, e.button.pressed ? "press" : "release", e.button.pos);
		case KEY: self.action = string::tformat("key %s %s", e.key.key, e.key.pressed ? "down" : "up");
		case TEXT: self.action = string::tformat("text %s", e.text);
		case MOUSE_WHEEL: self.action = string::tformat("wheel %s", e.wheel.delta);
		default: self.action = string::tformat("%s", e.kind);
	}
	if (TRACE) io::printfn("    %s", self.action);
	h.event(e);
	self.step(h, context);
}

<* Run `n` checked frames. *>
fn void Checker.frames_(&self, Harness* h, int n, String context)
{
	for (int i = 0; i < n; i++) self.step(h, context);
}

<* Click at `pos` (move, press, release: three checked frames). *>
fn void Checker.click_at(&self, Harness* h, Pos2 pos, PointerButton button, String context)
{
	self.event(h, event::pointer_moved(pos), context);
	self.event(h, event::pointer_button(pos, button, true, egui::MODIFIERS_NONE), context);
	self.event(h, event::pointer_button(pos, button, false, egui::MODIFIERS_NONE), context);
}

<*
 Drag from `from` to `to` in `steps` moves (checked frames), resting `rest` frames over `to` before releasing
 (egui_dock takes the drop target from the hover position of the frame before).
*>
fn void Checker.drag(&self, Harness* h, Pos2 from, Pos2 to, int steps, String context, int rest = 0)
{
	self.event(h, event::pointer_moved(from), context);
	self.event(h, event::pointer_button(from, PRIMARY, true, egui::MODIFIERS_NONE), context);
	for (int i = 1; i <= steps; i++) self.event(h, event::pointer_moved(from + (to - from) * ((float)i / steps)), context);
	self.frames_(h, rest, context);
	self.event(h, event::pointer_button(to, PRIMARY, false, egui::MODIFIERS_NONE), context);
}

<* Press and release `key` (two checked frames). *>
fn void Checker.key(&self, Harness* h, Key key, String context, Modifiers modifiers = {})
{
	if (modifiers != egui::MODIFIERS_NONE) self.event(h, event::modifiers_changed(modifiers), context);
	self.event(h, event::key(key, true, false, modifiers), context);
	self.event(h, event::key(key, false, false, modifiers), context);
	if (modifiers != egui::MODIFIERS_NONE) self.event(h, event::modifiers_changed(egui::MODIFIERS_NONE), context);
}

<* Close popups and menus and move the pointer away. *>
fn void Checker.settle(&self, Harness* h, String context)
{
	self.key(h, ESCAPE, context);
	self.event(h, event::pointer_gone(), context);
	self.step(h, context);
}

<* The node with id `id` in the current tree. *>
fn Node? find_node(Harness* h, Id id)
{
	return h.query_by(fn bool(Node* n, void* u) => n.id() == *(Id*)u, &id);
}

<* The first node labelled `label` (`query_by_label` panics when there are several). *>
fn Node? first_by_label(Harness* h, String label)
{
	Node[] nodes = h.query_all_by_label(label);
	if (!nodes.len) return NOT_FOUND~;
	return nodes[0];
}

<* An input node of the tree: its id and role. *>
struct Target
{
	Id id;
	Role role;
}

<* The visible, enabled input nodes of the current tree (allocated with tmem). *>
fn Target[] input_targets(Harness* h)
{
	List{Target} out;
	out.tinit();
	foreach (&n : h.root().children_recursive())
	{
		if (!egui::accessibility::is_input(n.role()) || n.is_hidden() || n.is_disabled()) continue;
		out.push({ n.id(), n.role() });
	}
	return out.array_view();
}

<* Print the input widgets without an accessible name (not a failure: a report). *>
fn void report_unnamed(Harness* h, String context)
{
	String[] unnamed = h.unnamed_widgets();
	if (!unnamed.len) return;
	io::printfn("[gallery] %s: %d input widget(s) without an accessible name:", context, unnamed.len);
	foreach (i, u : unnamed)
	{
		if (i >= 5) { io::printfn("  ..."); break; }
		io::printfn("  %s", u);
	}
}

<* The keys of the random sequences. *>
const Key[*] FUZZ_KEYS = { TAB, ENTER, ESCAPE, SPACE, ARROW_LEFT, ARROW_RIGHT, ARROW_UP, ARROW_DOWN, BACKSPACE, DELETE,
	HOME, END, PAGE_UP, PAGE_DOWN, A, Z };

<* The texts the fuzz types. *>
const String[*] FUZZ_TEXTS = { "a", "Hello", "123", "-4.5e3", "\u00e9\u00fc", "  ", "x\ny", "0x1F", "/he", "ap" };

<* One random event: a pointer move, press, release, wheel, key, text or modifier change in `screen`. *>
fn void Checker.random_event(&self, Harness* h, Rng* rng, Rect screen, bool* pressed, String context)
{
	Pos2 p = { rng.range(screen.min.x, screen.max.x), rng.range(screen.min.y, screen.max.y) };
	switch (rng.below(11))
	{
		case 0:
		case 1:
		case 2:
			self.event(h, event::pointer_moved(p), context);
		case 3:
			self.event(h, event::pointer_button(p, rng.below(6) == 0 ? PointerButton.SECONDARY : PointerButton.PRIMARY, true, egui::MODIFIERS_NONE), context);
			*pressed = true;
		case 4:
			self.event(h, event::pointer_button(p, PRIMARY, false, egui::MODIFIERS_NONE), context);
			self.event(h, event::pointer_button(p, SECONDARY, false, egui::MODIFIERS_NONE), context);
			*pressed = false;
		case 5:
			self.event(h, event::mouse_wheel(rng.below(3) == 0 ? MouseWheelUnit.LINE : MouseWheelUnit.POINT,
				{ rng.range(-60, 60), rng.range(-200, 200) }, rng.below(5) == 0 ? (Modifiers){ .command = true, .ctrl = true } : egui::MODIFIERS_NONE), context);
		case 6:
		case 7:
			self.key(h, FUZZ_KEYS[rng.below(FUZZ_KEYS.len)], context, rng.below(4) == 0 ? (Modifiers){ .shift = true } : egui::MODIFIERS_NONE);
		case 8:
			self.event(h, event::text(FUZZ_TEXTS[rng.below(FUZZ_TEXTS.len)]), context);
		case 9:
			// A short drag.
			Pos2 to = p + (Vec2){ rng.range(-80, 80), rng.range(-80, 80) };
			self.drag(h, p, to, 3, context);
			*pressed = false;
		default:
			self.event(h, event::pointer_gone(), context);
	}
}

<* Act on the input node `t` (if it is still there) with a random action. *>
fn void Checker.poke(&self, Harness* h, Rng* rng, Target t, String context)
{
	Node? n = find_node(h, t.id);
	if (catch n) return;
	// Bring it into view first (an AccessKit SCROLL_INTO_VIEW action).
	n.scroll_to_me();
	self.step(h, context);
	Node? again = find_node(h, t.id);
	if (catch again) return;
	n = again;
	Pos2 c = n.rect().center();
	if (!c.is_finite()) return;
	switch (rng.below(8))
	{
		case 0:
		case 1:
			self.click_at(h, c, PRIMARY, context);
		case 2:
			self.click_at(h, c, SECONDARY, context);
			self.step(h, context);
		case 3:
			self.event(h, event::pointer_moved(c), context);
			self.frames_(h, 3, context);  // long enough for a tooltip
		case 4:
			n.focus();
			self.step(h, context);
			n.type_text(FUZZ_TEXTS[rng.below(FUZZ_TEXTS.len)]);
			self.step(h, context);
			self.key(h, FUZZ_KEYS[rng.below(FUZZ_KEYS.len)], context);
			self.key(h, A, context, { .command = true, .ctrl = true });  // select all
			self.key(h, BACKSPACE, context);
		case 5:
			self.drag(h, c, c + (Vec2){ rng.range(-120, 120), rng.range(-40, 40) }, 4, context);
		case 6:
			switch (rng.below(4))
			{
				case 0: n.increment_accesskit();
				case 1: n.decrement_accesskit();
				case 2: n.set_value_accesskit((double)rng.range(-1000, 1000));
				default: n.click_accesskit();
			}
			self.step(h, context);
		default:
			self.click_at(h, c, PRIMARY, context);
			self.click_at(h, c, PRIMARY, context);  // a double click
	}
	if (rng.below(3) == 0) self.key(h, ESCAPE, context);
}

<* The most input nodes poked per category. *>
const int MAX_TARGETS = 45;
<* The random events per category. *>
const int RANDOM_EVENTS = 160;

<* Fuzz category `cat` of a fresh gallery at `size`, under theme `theme` (0: egui's own look). *>
fn void fuzz_category(int cat, Vec2 size = { 1280, 800 }, int max_targets = MAX_TARGETS, int random_events = RANDOM_EVENTS, int theme = 0)
{
	GalleryState g;
	init_gallery(&g, theme);
	g.category = cat;
	Harness* h = new_harness(&g, size);
	defer
	{
		g.free();
		h.free();
	}
	Checker ck;
	String context = string::tformat("fuzz %s", gallery_state::CATEGORY_NAMES[cat]);
	Rng rng = { 0x9E3779B97F4A7C15 ^ (ulong)(cat + 1) * 0x100000001B3 };
	ck.frames_(h, 3, context);
	report_unnamed(h, context);

	@pool()
	{
		Target[] targets = input_targets(h);
		io::printfn("[gallery] %s: %d input nodes", context, targets.len);
		// Visit a deterministic subset when there are many.
		int stride = targets.len > max_targets ? (int)(targets.len + max_targets - 1) / max_targets : 1;
		for (usz i = 0; i < targets.len; i += (usz)stride)
		{
			if (g.category != cat) g.category = cat;  // the side panel may have been clicked
			ck.poke(h, &rng, targets[i], context);
		}
	};
	ck.settle(h, context);

	bool pressed;
	Rect screen = rect::from_min_size({ 0, 0 }, size);
	for (int i = 0; i < random_events; i++)
	{
		if (g.category != cat && rng.below(4) != 0) g.category = cat;
		ck.random_event(h, &rng, screen, &pressed, context);
	}
	if (pressed) ck.event(h, event::pointer_button({ 1, 1 }, PRIMARY, false, egui::MODIFIERS_NONE), context);
	ck.settle(h, context);
	ck.frames_(h, 2, context);
	io::printfn("[gallery] %s: %d frames, %d shapes, %d vertices checked", context, ck.frames, ck.shapes, ck.vertices);
	assert(ck.frames > 0 && ck.shapes > 0 && ck.vertices > 0);
}

// ---------------------------------------------------------------------------------------------------------------------
// Tests

<* Every category, a few frames each, at 1280x800 and 320x240, at 1 and 2 pixels per point. *>
fn void gallery_every_category_sizes_and_scales() @test
{
	Vec2[2] sizes = { { 1280, 800 }, { 320, 240 } };
	float[2] scales = { 1.0f, 2.0f };
	foreach (size : sizes)
	{
		foreach (ppp : scales)
		{
			GalleryState g;
			init_gallery(&g);
			Harness* h = new_harness(&g, size, ppp);
			Checker ck;
			for (int cat = 0; cat < gallery_state::CATEGORY_COUNT; cat++)
			{
				g.category = cat;
				String context = string::tformat("%s at %sx%s, ppp %s", gallery_state::CATEGORY_NAMES[cat], size.x, size.y, ppp);
				ck.frames_(h, 4, context);
				// Scroll the page to the bottom and back.
				Pos2 mid = { size.x * 0.75f, size.y * 0.5f };
				ck.event(h, event::pointer_moved(mid), context);
				for (int i = 0; i < 4; i++) ck.event(h, event::mouse_wheel(POINT, { 0, -400 }, egui::MODIFIERS_NONE), context);
				for (int i = 0; i < 4; i++) ck.event(h, event::mouse_wheel(POINT, { 0, 400 }, egui::MODIFIERS_NONE), context);
				ck.frames_(h, 2, context);
			}
			g.free();
			h.free();
		}
	}
}

<* Clicking each entry of the side panel shows its category. *>
fn void gallery_side_panel_selects_categories() @test
{
	GalleryState g;
	init_gallery(&g);
	Harness* h = new_harness(&g);
	defer
	{
		g.free();
		h.free();
	}
	Checker ck;
	for (int cat = gallery_state::CATEGORY_COUNT - 1; cat >= 0; cat--)
	{
		@pool()
		{
			// The category's name is a selectable label in the side panel (the leftmost node with that name).
			Node[] nodes = h.query_all_by_label(gallery_state::CATEGORY_NAMES[cat]);
			assert(nodes.len > 0, "no node named %s", gallery_state::CATEGORY_NAMES[cat]);
			Node best = nodes[0];
			foreach (n : nodes) if (n.rect().min.x < best.rect().min.x) best = n;
			ck.click_at(h, best.rect().center(), PRIMARY, "side panel");
		};
		ck.frames_(h, 2, "side panel");
		assert(g.category == cat, "clicked %s, shows %s", gallery_state::CATEGORY_NAMES[cat], gallery_state::CATEGORY_NAMES[g.category]);
	}
}

fn void gallery_fuzz_basic() @test => fuzz_category(0);
fn void gallery_fuzz_text() @test => fuzz_category(1);
fn void gallery_fuzz_values() @test => fuzz_category(2);
fn void gallery_fuzz_selection() @test => fuzz_category(3);
fn void gallery_fuzz_color() @test => fuzz_category(4);
fn void gallery_fuzz_images() @test => fuzz_category(5);
fn void gallery_fuzz_layout() @test => fuzz_category(6);
fn void gallery_fuzz_containers() @test => fuzz_category(7);
fn void gallery_fuzz_menus_popups() @test => fuzz_category(8);
fn void gallery_fuzz_tooltips() @test => fuzz_category(9);
fn void gallery_fuzz_plots() @test => fuzz_category(10);
fn void gallery_fuzz_tables() @test => fuzz_category(11);
fn void gallery_fuzz_toggle_theme() @test => fuzz_category(12);
fn void gallery_fuzz_painting() @test => fuzz_category(13);
fn void gallery_fuzz_misc() @test => fuzz_category(14);
fn void gallery_fuzz_docking() @test => fuzz_category(gallery_state::CATEGORY_DOCKING, theme: 1);
fn void gallery_fuzz_node_graph() @test => fuzz_category(gallery_state::CATEGORY_GRAPH, theme: 2);
fn void gallery_fuzz_flex_grid() @test => fuzz_category(gallery_state::CATEGORY_LAYOUTS, theme: 1);

<*
 The Flex & Grid page under every playground setting: each direction, wrap, justify-content, align-items and
 align-content, with zero to twelve items, gaps, grow factors and heights; the card grid with every card count,
 minimum width and `dense`; at a normal and a tiny window. The layouts must settle (no discard pass when nothing
 changes) and every frame is checked for NaN.
*>
fn void gallery_flex_grid_every_setting() @test
{
	Vec2[2] sizes = { { 1280, 800 }, { 320, 240 } };
	foreach (size : sizes)
	{
		GalleryState g;
		init_gallery(&g);
		g.category = gallery_state::CATEGORY_LAYOUTS;
		Harness* h = new_harness(&g, size);
		Checker ck;
		LayoutPage* p = &g.layout_page;
		int step = 0;
		for (char dir = 0; dir < 4; dir++)
		{
			for (char wrap = 0; wrap < 3; wrap++)
			{
				for (char justify = 0; justify < 7; justify++)
				{
					p.direction = (FlexDirection)dir;
					p.wrap = (FlexWrap)wrap;
					p.justify = (JustifyContent)justify;
					p.align_items = (AlignItems)(char)(step % 5);
					p.align_content = (JustifyContent)(char)(step % 7);
					p.item_count = step % 13;
					p.gap = (float)(step % 4) * 9.0f;
					p.grow = (float)(step % 3) * 1.5f;
					p.height = step % 4 == 0 ? 0.0f : (float)(step % 5) * 60.0f;
					p.card_count = step % 25;
					p.card_min_width = 80.0f + (float)(step % 7) * 50.0f;
					p.dense = step % 2 == 0;
					String context = string::tformat("Flex & Grid step %d at %sx%s", step, size.x, size.y);
					ck.frames_(h, 2, context);
					step++;
				}
			}
		}
		// Unchanged settings settle: no more discard passes.
		ck.frames_(h, 3, "Flex & Grid settled");
		assert(h.output().platform_output.request_discard_reasons.len() == 0, "the layouts settle");
		g.free();
		h.free();
	}
}

<* The rect of the AccessKit node labelled `label`, the first if there are several. *>
fn Rect flex_page_rect(Harness* h, String label) => h.get_all_by_label(label)[0].rect();

<* `a` and `b` overlap by more than half a point on both axes. *>
fn bool flex_page_overlap(Rect a, Rect b) => a.max.x > b.min.x + 0.5f && b.max.x > a.min.x + 0.5f && a.max.y > b.min.y + 0.5f && b.max.y > a.min.y + 0.5f;

<*
 The page's layout at one window width: the playground buttons, the card titles and the "Open" buttons lie inside
 the page (as wide as the playground container, read from its "container: W x H" label) without overlapping, and
 the holy-grail areas stay inside the page without overlapping. Returns where "Two (grows)" is, to compare runs.
*>
fn Rect check_flex_page_layout(Harness* h, String context)
{
	Node info = h.get_by_label_contains("container: ");
	String text = (info.label() ?? info.value())!!;
	float width = text["container: ".len..].tsplit(" ")[0].to_float()!!;
	float left = info.rect().min.x;
	float right = left + width;
	Rect[6] items;
	foreach (i, label : flex_grid_page::LAYOUT_ITEM_LABELS[:6])
	{
		items[i] = flex_page_rect(h, label);
		assert(items[i].min.x >= left - 0.5f && items[i].max.x <= right + 0.5f, "%s: %s at %s is outside %s..%s", context, label, items[i], left, right);
		for (sz j = 0; j < i; j++) assert(!flex_page_overlap(items[i], items[j]), "%s: %s overlaps item %d", context, label, j);
	}
	// "Two (grows)" ends where the next item on its line starts, or at the right edge.
	Rect three = items[2];
	if (three.min.y < items[1].max.y && three.max.y > items[1].min.y)
	{
		assert(math::abs(three.min.x - items[1].max.x - 8) < 0.75f, "%s: Two (grows) fills up to Three: %s, %s", context, items[1], three);
	}
	else
	{
		assert(math::abs(items[1].max.x - right) < 0.75f, "%s: Two (grows) fills its line: %s, right %s", context, items[1], right);
	}
	Rect main = flex_page_rect(h, "Main content");
	Rect aside = flex_page_rect(h, "Aside");
	assert(!flex_page_overlap(main, aside), "%s: the main area %s runs into the aside %s", context, main, aside);
	assert(main.max.x <= right + 0.5f && aside.max.x <= right + 0.5f, "%s: the holy grail is inside the page", context);
	Node[] opens = h.get_all_by_label("Open");
	for (int i = 1; i <= 7; i++)
	{
		Rect title = flex_page_rect(h, string::tformat("Card %d", i));
		assert(title.min.x >= left - 0.5f && title.max.x <= right + 0.5f, "%s: Card %d at %s is outside %s..%s", context, i, title, left, right);
	}
	foreach (i, open : opens)
	{
		Rect r = open.rect();
		assert(r.min.x >= left - 0.5f && r.max.x <= right + 0.5f, "%s: Open button %d at %s is outside %s..%s", context, i, r, left, right);
		for (sz j = 0; j < i; j++) assert(!flex_page_overlap(r, opens[j].rect()), "%s: Open buttons %d and %d overlap", context, i, j);
	}
	return items[1];
}

<*
 The Flex & Grid page while the window is resized: narrowed step by step from 1280 to 320 points wide and widened
 back, every step checked by `check_flex_page_layout` with no discard pass left once it settles, and the page the
 same at 1280 after the round trip.
*>
fn void gallery_flex_grid_resizes() @test
{
	GalleryState g;
	init_gallery(&g);
	defer g.free();
	g.category = gallery_state::CATEGORY_LAYOUTS;
	Harness* h = new_harness(&g);
	defer h.free();
	Checker ck;
	ck.frames_(h, 3, "Flex & Grid at 1280");
	Rect first = check_flex_page_layout(h, "1280 wide");
	float w = 1280;
	for (; w > 320; w -= 60) flex_page_resize_step(h, &ck, w);
	for (; w <= 1280; w += 60) flex_page_resize_step(h, &ck, w);
	flex_page_resize_step(h, &ck, 1280);
	Rect again = check_flex_page_layout(h, "1280 wide again");
	assert(again.min == first.min && again.max == first.max, "the page is the same after the round trip: %s vs %s", again, first);
}

fn void flex_page_resize_step(Harness* h, Checker* ck, float width)
{
	h.set_size({ width, 800 });
	String context = string::tformat("Flex & Grid at %s wide", width);
	ck.frames_(h, 3, context);
	assert(h.output().platform_output.request_discard_reasons.len() == 0, "%s: the layouts settle", context);
	check_flex_page_layout(h, context);
}

<* A tiny window (320x240 at 2 pixels per point): fewer pokes and random events, on every category. *>
fn void gallery_fuzz_tiny_window() @test
{
	for (int cat = 0; cat < gallery_state::CATEGORY_COUNT; cat++) fuzz_category(cat, { 320, 240 }, 6, 25);
}

<* "Show all windows": every Window variant and the Area, dragged, resized, collapsed and closed. *>
fn void gallery_all_windows() @test
{
	GalleryState g;
	init_gallery(&g);
	Harness* h = new_harness(&g);
	defer
	{
		g.free();
		h.free();
	}
	Checker ck;
	g.show_all_windows = true;
	ck.frames_(h, 4, "windows");
	foreach (i, open : g.window_open) assert(open, "window %s did not open", gallery_state::WINDOW_NAMES[i]);
	assert(g.show_area);

	// Each window's title: drag it, then click its body; drag its bottom-right corner.
	Rng rng = { 12345 };
	foreach (name : gallery_state::WINDOW_NAMES)
	{
		@pool()
		{
			Node? title = first_by_label(h, name);
			if (catch title) continue;
			Rect r = title.rect();
			ck.drag(h, r.center(), r.center() + (Vec2){ rng.range(-60, 60), rng.range(-40, 40) }, 3, "drag window");
		};
	}
	foreach (&n : h.query_all_by_role(WINDOW))
	{
		Rect r = n.rect();
		if (!r.is_finite()) continue;
		ck.drag(h, r.max - (Vec2){ 2, 2 }, r.max + (Vec2){ 40, 30 }, 3, "resize window");
		ck.drag(h, r.min + (Vec2){ 1, 30 }, r.min + (Vec2){ -20, 30 }, 3, "resize window left edge");
	}
	// Poke every input in the windows and the main page.
	@pool()
	{
		Target[] targets = input_targets(h);
		for (usz i = 0; i < targets.len; i += 3) ck.poke(h, &rng, targets[i], "windows poke");
	};
	ck.settle(h, "windows");
	// The "Close this window" buttons.
	for (int round = 0; round < gallery_state::WINDOW_COUNT; round++)
	{
		Node? close = first_by_label(h, "Close this window");
		if (catch close) break;
		ck.click_at(h, close.rect().center(), PRIMARY, "close window");
	}
	// Turn the checkbox off and on again: they all reopen, then all close.
	g.show_all_windows = false;
	ck.frames_(h, 2, "windows hidden");
	g.show_all_windows = true;
	ck.frames_(h, 3, "windows reopened");
	foreach (open : g.window_open) assert(open);
	g.show_all_windows = false;
	ck.frames_(h, 3, "windows closed");
	assert(h.query_all_by_role(WINDOW).len == 0, "windows still shown");
}

<* Dark / light and the themes (None, Midnight, Paper), switched and reloaded mid-run on every category, with input in between. *>
fn void gallery_theme_and_style_toggles() @test
{
	GalleryState g;
	init_gallery(&g);
	Harness* h = new_harness(&g);
	defer
	{
		g.free();
		h.free();
	}
	Checker ck;
	Rng rng = { 777 };
	bool pressed;
	Rect screen = rect::from_min_size({ 0, 0 }, { 1280, 800 });
	for (int cat = 0; cat < gallery_state::CATEGORY_COUNT; cat++)
	{
		g.category = cat;
		h.ctx.set_theme(cat % 2 == 0 ? ThemePreference.LIGHT : ThemePreference.DARK);
		ck.frames_(h, 2, "theme");
		g.themes.selected = (cat + 1) % (themes::THEME_COUNT + 1);
		ck.frames_(h, 2, "styled");
		assert(h.ctx.has_style_sheet() == (g.themes.selected != 0), "the stylesheet follows the picker");
		if (g.themes.selected)
		{
			assert(h.ctx.style_sheet() == &g.themes.themes[g.themes.selected - 1].sheet, "the selected theme is installed");
			if (cat % 4 == 1)
			{
				// "Reload from file" while it is installed: the Context gets the new sheet.
				assert(g.themes.load(g.themes.selected - 1), "reload");
				ck.frames_(h, 1, "reloaded");
				assert(h.ctx.style_sheet() == &g.themes.themes[g.themes.selected - 1].sheet);
			}
		}
		for (int i = 0; i < 20; i++) ck.random_event(h, &rng, screen, &pressed, "theme fuzz");
		if (cat % 3 == 0) h.ctx.set_theme(ThemePreference.SYSTEM);
		ck.frames_(h, 1, "system theme");
	}
	// Switch through the UI: the Toggle/Theme page's buttons.
	g.category = 12;
	ck.frames_(h, 2, "theme page");
	foreach (label : (String[]){ "Light", "Dark", "System" })
	{
		Node? b = first_by_label(h, label);
		if (catch b) continue;
		ck.click_at(h, b.rect().center(), PRIMARY, "theme button");
	}
	ck.settle(h, "theme");
	// The picker's entries and "Reload from file", clicked.
	foreach (label : (String[]){ "Paper", "Reload from file", "Midnight", "Reload from file", "None" })
	{
		@pool()
		{
			Node? b = first_by_label(h, label);
			if (catch b) continue;
			ck.click_at(h, b.rect().center(), PRIMARY, "theme picker");
		};
	}
	ck.frames_(h, 2, "theme picker");
	assert(g.themes.selected == 0 && !h.ctx.has_style_sheet(), "None uninstalls the theme");
	// GalleryState.free uninstalls a theme before freeing it.
	g.themes.selected = 1;
	ck.frames_(h, 1, "styled again");
	assert(h.ctx.has_style_sheet());
}

<* Drag the side panel's edge (wider, narrower, past both ends) and every slider of the Values page. *>
fn void gallery_drag_sliders_and_panel_edges() @test
{
	Vec2[2] sizes = { { 1280, 800 }, { 320, 240 } };
	foreach (size : sizes)
	{
		GalleryState g;
		init_gallery(&g);
		g.category = 2;
		Harness* h = new_harness(&g, size);
		Checker ck;
		ck.frames_(h, 3, "values");
		float edge = 0;
		@pool()
		{
			// The central page's heading starts just right of the panel.
			Node[] nodes = h.query_all_by_label("Values");
			foreach (n : nodes) edge = math::max(edge, n.rect().min.x);
		};
		if (edge > 4)
		{
			float y = size.y * 0.5f;
			ck.drag(h, { edge - 6, y }, { edge + 150, y }, 5, "panel edge wider");
			ck.drag(h, { edge + 144, y }, { 2, y }, 5, "panel edge narrower");
			ck.drag(h, { 40, y }, { size.x + 200, y }, 5, "panel edge past the window");
			ck.frames_(h, 2, "panel edges");
		}
		@pool()
		{
			foreach (t : input_targets(h))
			{
				if (t.role != SLIDER) continue;
				Node? n = find_node(h, t.id);
				if (catch n) continue;
				n.scroll_to_me();
				ck.step(h, "slider");
				Node? again = find_node(h, t.id);
				if (catch again) continue;
				Rect r = again.rect();
				if (!r.is_finite()) continue;
				ck.drag(h, r.center(), r.center() + (Vec2){ 2000, 0 }, 3, "slider right");
				ck.drag(h, r.center(), r.center() + (Vec2){ -2000, 300 }, 3, "slider left");
				ck.key(h, ARROW_RIGHT, "slider key");
				ck.key(h, HOME, "slider key");
				ck.key(h, END, "slider key");
			}
		};
		ck.settle(h, "sliders");
		assert(math::is_finite(g.slider_f) && math::is_finite(g.slider_log) && math::is_finite(g.slider_vertical), "a slider produced a non-finite value");
		assert(g.range_low <= g.range_high, "range slider low %f > high %f", g.range_low, g.range_high);
		g.free();
		h.free();
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Themes

<* Both theme files are found in the repository and parse with no error; every page runs under each theme. *>
fn void gallery_every_page_under_each_theme() @test
{
	GalleryState g;
	init_gallery(&g);
	Harness* h = new_harness(&g);
	defer
	{
		g.free();
		h.free();
	}
	for (int i = 0; i < themes::THEME_COUNT; i++)
	{
		bool ok = g.themes.load(i);
		GalleryTheme* t = &g.themes.themes[i];
		assert(ok && !t.has_error, "%s: %s", themes::THEME_NAMES[i], t.error_text());
		assert(t.loaded && t.from_file, "%s was not read from %s", themes::THEME_NAMES[i], THEME_DIR);
		assert(t.sheet.name == themes::THEME_NAMES[i], "theme name %s", t.sheet.name);
		assert(t.sheet.rule_count() > 100, "%s has %d rules", t.sheet.name, t.sheet.rule_count());
		// The embedded copy parses too (the fallback of a moved exe).
		StyleParseError err;
		StyleSheet? embedded = style_sheet::parse(mem, themes::THEME_EMBEDDED[i], &err);
		if (catch f = embedded)
		{
			assert(false, "embedded %s: %s", themes::THEME_NAMES[i], err);
			unreachable();
		}
		embedded.free();
	}
	Checker ck;
	Rng rng = { 4242 };
	bool pressed;
	Rect screen = rect::from_min_size({ 0, 0 }, { 1280, 800 });
	for (int theme = 1; theme <= themes::THEME_COUNT; theme++)
	{
		g.themes.selected = theme;
		g.show_all_windows = theme == 2;
		for (int cat = 0; cat < gallery_state::CATEGORY_COUNT; cat++)
		{
			g.category = cat;
			String context = string::tformat("%s under %s", gallery_state::CATEGORY_NAMES[cat], themes::THEME_NAMES[theme - 1]);
			ck.frames_(h, 3, context);
			assert(h.ctx.style_sheet() == &g.themes.themes[theme - 1].sheet, "%s: the theme is installed", context);
			for (int i = 0; i < 12; i++) ck.random_event(h, &rng, screen, &pressed, context);
			if (pressed) ck.event(h, event::pointer_button({ 1, 1 }, PRIMARY, false, egui::MODIFIERS_NONE), context);
			pressed = false;
			ck.settle(h, context);
		}
		g.show_all_windows = false;
	}
	g.themes.selected = 0;
	ck.frames_(h, 2, "no theme");
	assert(!h.ctx.has_style_sheet());
}

<* A theme file that fails to parse keeps the previous theme and reports where it broke; fixing it reloads it. *>
fn void gallery_broken_theme_file_keeps_the_previous_theme() @test
{
	@pool()
	{
		String dir = (String)path::temp_directory(tmem)!!;
		String file = string::tformat("%s/midnight.css", dir);
		// The directory is searched first: the file there wins over the repository's.
		file::save(file, "@theme \"Midnight\";\nbutton { background: #102030; }\n")!!;
		defer (void)file::delete(file);
		GalleryState g;
		g.init(mem);
		g.themes.add_dir(dir, "temp");
		g.themes.add_dir(THEME_DIR, "repository");
		g.themes.selected = 1;
		Harness* h = new_harness(&g);
		defer
		{
			g.free();
			h.free();
		}
		Checker ck;
		ck.frames_(h, 2, "temp theme");
		GalleryTheme* t = &g.themes.themes[0];
		assert(t.loaded && t.from_file && !t.has_error && t.file == file && t.dir == 0, "loaded from %s", t.file);
		assert(t.sheet.rule_count() == 1);
		assert(h.ctx.style_sheet() == &t.sheet);

		// Break it (line 2: an unknown property): the previous sheet stays installed and the error is shown.
		file::save(file, "@theme \"Midnight\";\nbutton { no-such-property: 1; }\n")!!;
		assert(!g.themes.load(0), "a broken file fails to load");
		assert(t.has_error && t.error.line == 2, "the error is on line %d", t.error.line);
		assert(t.loaded && t.sheet.rule_count() == 1, "the previous theme is kept");
		assert(h.ctx.style_sheet() == &t.sheet);
		assert(t.error_text().contains("midnight.css:2:"), "%s", t.error_text());
		ck.frames_(h, 3, "broken theme");
		assert(h.query_all_by_label_contains("Parse error").len > 0, "the error is shown in the side panel");

		// Fix it: the next load takes it and the error goes away.
		file::save(file, "@theme \"Midnight\";\nbutton { background: #203040; }\nlabel { color: #ffffff; }\n")!!;
		assert(g.themes.load(0));
		assert(!t.has_error && t.sheet.rule_count() == 2);
		ck.frames_(h, 2, "fixed theme");
		assert(h.ctx.style_sheet() == &t.sheet);

		// No file anywhere: the embedded copy.
		(void)file::delete(file);
		GalleryState e;
		e.init(mem);
		defer e.free();
		e.themes.add_dir(dir, "temp");
		assert(e.themes.load(0) && e.themes.themes[0].loaded && !e.themes.themes[0].from_file, "the embedded copy");
		assert(e.themes.themes[0].sheet.rule_count() > 100);
	};
}

// ---------------------------------------------------------------------------------------------------------------------
// Docking and node graph

<* The center of the first node labelled `label`. @return? NOT_FOUND *>
fn Pos2? label_center(Harness* h, String label)
{
	Node n = first_by_label(h, label)!;
	Pos2 c = n.rect().center();
	if (!c.is_finite()) return NOT_FOUND~;
	return c;
}

<* The Docking page: tabs dragged to split, regroup and float, the window docked back, tabs closed, the layout reset. *>
fn void gallery_docking_drag_tabs() @test
{
	foreach (theme : (int[]){ 0, 1, 2 })
	{
		GalleryState g;
		init_gallery(&g, theme);
		g.category = gallery_state::CATEGORY_DOCKING;
		Harness* h = new_harness(&g);
		Checker ck;
		String context = string::tformat("docking (theme %d)", theme);
		ck.frames_(h, 4, context);
		Rect dock = g.dock_page.last_rect;
		assert(dock.width() > 200 && dock.height() > 200, "the dock region %s", dock);
		assert(g.dock_page.dock.surfaces_count() == 2, "a main surface and the Inspector window");
		@pool()
		{
			// Editor to the right edge of the dock (a split), Console onto the Files tab (grouped), Preview into the corner
			// of a pane, away from the drop buttons (floats).
			String[3] tabs = { "Editor", "Console", "Preview" };
			foreach (i, tab : tabs)
			{
				Pos2 from = label_center(h, tab)!!;
				Pos2 to;
				switch (i)
				{
					case 0: to = { dock.max.x - 12, dock.center().y };
					case 1: to = label_center(h, "Files")!!;
					default:
						Rect leaf = g.dock_page.dock.node_at(g.dock_page.dock.find_tab(DockTab.FILES)!!.node_path()).rect()!!;
						to = leaf.min + (Vec2){ 30, 60 };
				}
				ck.drag(h, from, to, 8, context, rest: 6);
				ck.frames_(h, 2, context);
			}
		};
		DockState{DockTab}* ds = &g.dock_page.dock;
		TabPath files = ds.find_tab(DockTab.FILES)!!;
		TabPath console = ds.find_tab(DockTab.CONSOLE)!!;
		assert(console.surface == files.surface && console.node == files.node, "%s: Console was dropped onto the Files tab bar", context);
		assert(ds.find_tab(DockTab.PREVIEW)!!.surface != 0, "%s: Preview dropped away from the drop buttons floats", context);
		assert(ds.find_tab(DockTab.INSPECTOR)!!.surface != 0, "%s: the Inspector starts floating", context);
		@pool()
		{
			// The floating Inspector window, by the empty part of its tab bar, onto a pane (window_drag_docks).
			Node? n = first_by_label(h, "Inspector");
			if (try n)
			{
				Rect r = n.rect();
				// Right of the title and its close button, left of the window's close-all button.
				Pos2 grab = { r.max.x + 40, r.center().y };
				// Rest over the target longer than egui_dock's `OverlayFeel.max_preference_time`.
				// Onto the centre drop button of the Properties pane (the floated Preview covers the Files pane).
				Rect target_leaf = g.dock_page.dock.node_at(g.dock_page.dock.find_tab(DockTab.PROPERTIES)!!.node_path()).rect()!!;
				ck.drag(h, grab, target_leaf.center(), 10, context, rest: 30);
				ck.frames_(h, 3, context);
			}
		};
		assert(ds.find_tab(DockTab.INSPECTOR)!!.surface == 0, "%s: the Inspector window was docked by its tab bar", context);
		// Random drags over the dock (separators, tab bars, bodies), then close the tabs.
		Rng rng = { 99 + (ulong)theme };
		for (int i = 0; i < 25; i++)
		{
			Pos2 a = { rng.range(dock.min.x, dock.max.x), rng.range(dock.min.y, dock.max.y) };
			Pos2 b = { rng.range(dock.min.x - 80, dock.max.x + 40), rng.range(dock.min.y - 40, dock.max.y + 40) };
			ck.drag(h, a, b, 4, context);
		}
		ck.settle(h, context);
		for (int round = 0; round < 10; round++)
		{
			@pool()
			{
				Node[] closes = h.query_all_by_label("Close tab");
				if (closes.len) ck.click_at(h, closes[0].rect().center(), PRIMARY, context);
			};
		}
		ck.frames_(h, 2, context);
		@pool()
		{
			if (try reset = label_center(h, "Reset layout")) ck.click_at(h, reset, PRIMARY, context);
		};
		ck.frames_(h, 3, context);
		assert(g.dock_page.dock.surfaces_count() >= 2, "the reset layout has the Inspector window again");
		g.free();
		h.free();
	}
}

<* The Node graph page: every node clicked and dragged, an edge drawn between two sockets, a node deleted, the graph reset. *>
fn void gallery_node_graph_interactions() @test
{
	foreach (theme : (int[]){ 0, 1, 2 })
	{
		GalleryState g;
		init_gallery(&g, theme);
		g.category = gallery_state::CATEGORY_GRAPH;
		Harness* h = new_harness(&g);
		Checker ck;
		String context = string::tformat("node graph (theme %d)", theme);
		ck.frames_(h, 6, context);  // measure, lay out
		GraphPage* p = &g.graph_page;
		for (sz n = 0; n < graph_page::GRAPH_NODES; n++)
		{
			Rect r = p.node_rects[n];
			assert(r.is_finite() && r.width() > 20 && r.height() > 20, "node %d at %s", n, r);
			// The header's right end (the node's frame, not the title label): click it to select the node, then drag it.
			Pos2 header = { r.max.x - 5, r.min.y + 6 };
			ck.click_at(h, header, PRIMARY, context);
			assert(p.selected[n], "clicking node %d selects it", n);
			ck.drag(h, header, header + (Vec2){ 30, 18 }, 4, context);
		}
		ck.frames_(h, 2, context);
		// Draw an edge: from the Time node's output to the Note node's input.
		sz edges = p.edges.len();
		Pos2 out = p.output_pos[0];
		Pos2 in = p.input_pos[5];
		assert(out.is_finite() && in.is_finite() && out != in, "socket positions %s %s", out, in);
		ck.drag(h, out, in, 8, context);
		ck.frames_(h, 2, context);
		assert(p.edges_created == 1 && p.edges.len() == edges + 1, "an edge was drawn (%d edges, %d created)", p.edges.len(), p.edges_created);
		// An edge dropped on nothing is cancelled.
		ck.drag(h, p.output_pos[1], p.output_pos[1] + (Vec2){ 40, 300 }, 6, context);
		ck.frames_(h, 2, context);
		assert(p.edges.len() == edges + 1 && !p.has_pending, "a cancelled edge");
		// Select the Note node and delete it with its edges.
		Rect note = p.node_rects[5];
		ck.click_at(h, { note.max.x - 5, note.min.y + 6 }, PRIMARY, context);
		ck.key(h, DELETE, context);
		ck.frames_(h, 2, context);
		assert(!p.nodes[5].alive, "Delete removes the selected node");
		foreach (e : p.edges) assert(e.a != 5 && e.b != 5, "its edges go too");
		// Random input over the page, then Reset.
		Rng rng = { 7 + (ulong)theme };
		bool pressed;
		Rect screen = rect::from_min_size({ 0, 0 }, { 1280, 800 });
		for (int i = 0; i < 40; i++) ck.random_event(h, &rng, screen, &pressed, context);
		if (pressed) ck.event(h, event::pointer_button({ 1, 1 }, PRIMARY, false, egui::MODIFIERS_NONE), context);
		ck.settle(h, context);
		g.category = gallery_state::CATEGORY_GRAPH;
		ck.frames_(h, 2, context);
		@pool()
		{
			if (try reset = label_center(h, "Reset")) ck.click_at(h, reset, PRIMARY, context);
		};
		ck.frames_(h, 5, context);
		foreach (&n : p.nodes) assert(n.alive, "Reset brings the nodes back");
		g.free();
		h.free();
	}
}

<* Click the first node labelled `label` (it must be there). *>
fn void Checker.click_label(&self, Harness* h, String label, String context, PointerButton button = PRIMARY)
{
	Pos2? c = label_center(h, label);
	assert(@ok(c), "%s: no node labelled '%s'", context, label);
	self.click_at(h, c!!, button, context);
}

<* Click the centre of the menu item labelled `label` (a radial menu's wedge, not a button of the same name elsewhere). *>
fn void Checker.click_menu_item(&self, Harness* h, String label, String context)
{
	Pos2 c;
	bool found;
	@pool()
	{
		foreach (n : h.query_all_by_label(label))
		{
			if (n.role() != MENU_ITEM) continue;
			c = n.rect().center();
			found = c.is_finite();
			break;
		}
	};
	assert(found, "%s: no menu item labelled '%s'", context, label);
	self.click_at(h, c, PRIMARY, context);
}

<*
 The Menus page: the toolbar's buttons and overflow menu, the command palette (its shortcut, typing, Enter, its
 button, Escape), the grid menu (from the menu bar and as a context menu), the segmented controls and the radial menu
 (its button, a click pick, and the right-press-and-hold in its box) and the nested radial menu beside it (a pick one
 and two rings out), under each theme.
*>
fn void gallery_menus_page() @test
{
	foreach (theme : (int[]){ 0, 1, 2 })
	{
		GalleryState g;
		init_gallery(&g, theme);
		g.category = gallery_state::CATEGORY_MENUS;
		Harness* h = new_harness(&g, { 1280, 1600 });  // tall enough to show the whole page
		Checker ck;
		String context = string::tformat("menus page (theme %d)", theme);
		MenusPage* p = &g.menus_page;
		ck.frames_(h, 6, context);

		// Toolbar: a button, then narrowed so that items overflow into the » menu.
		ck.click_label(h, "Save", context);
		assert(p.toolbar_clicks == 1 && p.toolbar_action == "Save", "%s: toolbar Save (%s)", context, p.toolbar_action);
		p.toolbar_width = 110;
		ck.frames_(h, 4, context);
		ck.click_label(h, "More", context);
		assert(popup::is_any_open(&h.ctx), "%s: the overflow menu opens", context);
		ck.settle(h, context);
		p.toolbar_width = 520;
		ck.frames_(h, 4, context);

		// Command palette: the shortcut opens it, typing filters, Enter runs the best match.
		Modifiers cmd_shift = modifiers::COMMAND.plus(modifiers::SHIFT);
		ck.key(h, P, context, cmd_shift);
		assert(command_palette::is_open(&h.ctx, menus_page::palette_id()), "%s: Ctrl+Shift+P opens the palette", context);
		ck.event(h, event::text("zoom in"), context);
		ck.key(h, ENTER, context);
		assert(p.has_command && p.commands[p.last_command].label == "Zoom In", "%s: Enter ran Zoom In", context);
		assert(!command_palette::is_open(&h.ctx, menus_page::palette_id()), "%s: running a command closes the palette", context);
		@pool()
		{
			String button = string::tformat("Open command palette (%s)", h.ctx.format_shortcut(keyboard_shortcut::new(cmd_shift, Key.P)));
			ck.click_label(h, button, context);
		};
		assert(command_palette::is_open(&h.ctx, menus_page::palette_id()), "%s: the button opens the palette", context);
		ck.key(h, ESCAPE, context);
		assert(!command_palette::is_open(&h.ctx, menus_page::palette_id()), "%s: Escape closes the palette", context);
		ck.frames_(h, 2, context);

		// Grid menu: from the menu bar, then as a context menu.
		ck.click_label(h, "Insert", context);
		ck.frames_(h, 2, context);
		ck.click_label(h, "Ellipse", context);
		assert(p.inserts == 1 && p.inserted == "Ellipse", "%s: grid menu item (%s)", context, p.inserted);
		ck.frames_(h, 2, context);
		ck.click_label(h, "Right-click me for a grid context menu", context, SECONDARY);
		ck.frames_(h, 2, context);
		ck.click_label(h, "Quote", context);
		assert(p.inserts == 2 && p.inserted == "Quote", "%s: grid context menu item (%s)", context, p.inserted);
		ck.frames_(h, 2, context);

		// Segmented controls.
		ck.click_label(h, "Board", context);
		ck.click_label(h, "Right", context);
		assert(p.view == 2 && p.align == 2, "%s: segments picked (view %d, align %d)", context, p.view, p.align);
		ck.frames_(h, 2, context);

		// Radial menu: "Open pie", click a plain item.
		ck.click_label(h, "Open pie", context);
		assert(radial_menu::is_open(&h.ctx, menus_page::pie_id()), "%s: Open pie opens the radial menu", context);
		ck.frames_(h, 8, context);  // past the opening animation
		ck.click_menu_item(h, "Copy", context);
		ck.frames_(h, 2, context);
		@pool()
		{
			assert(p.picks == 1 && p.pick_text() == "Copy", "%s: pie pick (%s)", context, p.pick_text());
		};
		// The nested pie beside it: a leaf one ring out (Shapes > Ellipse), then two rings out (Shapes > Polygon > Hexagon).
		ck.click_label(h, "Open nested pie", context);
		assert(radial_menu::is_open(&h.ctx, menus_page::nested_pie_id()), "%s: Open nested pie opens the nested radial menu", context);
		assert(!radial_menu::is_open(&h.ctx, menus_page::pie_id()), "%s: the plain pie stays closed", context);
		ck.frames_(h, 8, context);
		ck.click_menu_item(h, "Shapes", context);
		ck.frames_(h, 8, context);
		ck.click_menu_item(h, "Ellipse", context);
		ck.frames_(h, 2, context);
		@pool()
		{
			assert(p.nested_picks == 1 && p.nested_pick_text() == "Shapes > Ellipse", "%s: nested pie pick (%s)", context, p.nested_pick_text());
		};
		ck.click_label(h, "Open nested pie", context);
		ck.frames_(h, 8, context);
		ck.click_menu_item(h, "Shapes", context);
		ck.frames_(h, 8, context);
		ck.click_menu_item(h, "Polygon", context);
		ck.frames_(h, 8, context);
		ck.click_menu_item(h, "Hexagon", context);
		ck.frames_(h, 2, context);
		@pool()
		{
			assert(p.nested_picks == 2 && p.nested_pick_text() == "Shapes > Polygon > Hexagon", "%s: two-level pie pick (%s)", context, p.nested_pick_text());
		};
		assert(p.picks == 1, "%s: the nested pie's picks are its own", context);
		// Hold the right button in the box below "Open pie", move up and release: the top item (Cut).
		Pos2 open_center;
		@pool()
		{
			open_center = label_center(h, "Open pie")!!;
		};
		Pos2 hold = { open_center.x + 300, open_center.y + 90 };
		ck.event(h, event::pointer_moved(hold), context);
		ck.event(h, event::pointer_button(hold, SECONDARY, true, egui::MODIFIERS_NONE), context);
		ck.frames_(h, 2, context);
		assert(radial_menu::is_open(&h.ctx, menus_page::pie_id()), "%s: holding the right button in the box opens the pie", context);
		for (int i = 1; i <= 6; i++) ck.event(h, event::pointer_moved(hold - (Vec2){ 0, 12.0f * i }), context);
		ck.event(h, event::pointer_button(hold - (Vec2){ 0, 72 }, SECONDARY, false, egui::MODIFIERS_NONE), context);
		ck.frames_(h, 2, context);
		@pool()
		{
			assert(p.picks == 2 && p.pick_text() == "Cut", "%s: hold-and-release pick (%s)", context, p.pick_text());
		};
		assert(!radial_menu::is_open(&h.ctx, menus_page::pie_id()), "%s: the pie closes after a pick", context);
		g.free();
		h.free();
	}
}

fn void gallery_fuzz_menus() @test => fuzz_category(gallery_state::CATEGORY_MENUS, theme: 1);
