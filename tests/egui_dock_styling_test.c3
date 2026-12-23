<*
 Tests of egui_dock and the styling framework (`egui_dock/styling.c3`, `leaf.c3`): the `dock_tab`, `dock_tab_bar`,
 `dock_tab_body`, `dock_separator`, `dock_overlay` and `dock_button` rules, laid over `egui_dock::Style` and painted
 by the framework. Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_dock/**' tests/egui_dock_styling_test.c3
*>
module egui_dock_styling_test;
import egui_dock, egui_dock::dock_state, egui, emath, epaint, ecolor, std::io, std::math @norecurse, std::collections::list, std::sort;

// ----------------------------------------------------------------------------
// Test app: `int` tabs named "Tab N", shown headless with `Context.run`

struct StyledViewer (TabViewer{int})
{
	int unused;
}

fn Id StyledViewer.id(&self, int* tab) @dynamic => egui::id::from_int((ulong)*tab + 1000);
fn WidgetText StyledViewer.title(&self, int* tab) @dynamic => widget_text::from_str(string::tformat("Tab %d", *tab));
fn void StyledViewer.ui(&self, Ui* ui, int* tab) @dynamic => ui.label(string::tformat("Body of tab %d", *tab));

struct DockApp
{
	DockState{int} dock;
	StyledViewer viewer;
}

<* Two leaves: [0 1 2] | [3]. *>
fn DockState{int} two_leaves()
{
	DockState{int} dock = dock_state::new{int}(mem, { 0, 1, 2 });
	dock.main_surface().split_right(node_index::root(), 0.5f, { 3 });
	return dock;
}

<* Show the dock for a few passes with `sheet` (null: none) and return the last output (valid until the caller's `@pool` ends). *>
fn FullOutput run_dock(Context* ctx, DockApp* app, StyleSheet* sheet, int frames = 3)
{
	ctx.set_style_sheet(sheet);
	RawInput raw;
	raw.init(tmem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;
	FullOutput out;
	for (int i = 0; i < frames; i++)
	{
		raw.time = (double)i / 60.0;
		out = ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				DockApp* app = user;
				dock_area::new{int}(&app.dock).show_inside(ui, &app.viewer);
			}, user);
		}, app);
	}
	return out;
}

<* Every shape of `out`, flattened, as text (to compare two outputs). *>
fn String shapes_text(FullOutput* out)
{
	DString s;
	s.init(tmem);
	foreach (&c : out.shapes) shape_text(&s, &c.shape, c.clip_rect);
	return s.str_view();
}

fn void shape_text(DString* s, Shape* sh, Rect clip)
{
	switch (sh.kind)
	{
		case VEC:
			foreach (&x : sh.vec) shape_text(s, x, clip);
		case RECT:
			CornerRadius r = sh.rect.corner_radius;
			s.appendf("RECT %s %s %s %s %d %d %d %d %s\n", sh.rect.rect, sh.rect.fill, sh.rect.stroke.width, sh.rect.stroke.color,
				r.nw, r.ne, r.se, r.sw, clip);
		case TEXT:
			s.appendf("TEXT %s %s %s\n", sh.text.pos, sh.text.fallback_color, sh.text.galley.rect);
		case LINE_SEGMENT:
			s.appendf("LINE %s %s %s\n", sh.line_segment.points, sh.line_segment.stroke.width, sh.line_segment.stroke.color);
		case MESH:
			s.appendf("MESH %d\n", sh.mesh.vertices.len());
		default:
			s.appendf("%s\n", sh.kind);
	}
}

<* All rect shapes filled with `c`. *>
fn Rect[] rects_filled(FullOutput* out, Color32 c, CornerRadius* radius = null)
{
	List{Rect} found;
	found.init(tmem);
	foreach (&cs : out.shapes) collect_rects(&found, &cs.shape, c, radius);
	return found.array_view();
}

fn void collect_rects(List{Rect}* found, Shape* sh, Color32 c, CornerRadius* radius)
{
	switch (sh.kind)
	{
		case VEC:
			foreach (&x : sh.vec) collect_rects(found, x, c, radius);
		case RECT:
			if (sh.rect.fill != c) return;
			if (radius) *radius = sh.rect.corner_radius;
			found.push(sh.rect.rect);
		default: break;
	}
}

<* The text shapes painted in `c` (their rects on screen). *>
fn Rect[] texts_in(FullOutput* out, Color32 c)
{
	List{Rect} found;
	found.init(tmem);
	foreach (&cs : out.shapes) collect_texts(&found, &cs.shape, c);
	return found.array_view();
}

fn void collect_texts(List{Rect}* found, Shape* sh, Color32 c)
{
	switch (sh.kind)
	{
		case VEC:
			foreach (&x : sh.vec) collect_texts(found, x, c);
		case TEXT:
			if (sh.text.fallback_color == c) found.push(sh.text.galley.rect.translate(sh.text.pos.to_vec2()));
		default: break;
	}
}

<* Is there a mesh (the framework's gradient fill) with an opaque vertex of about color `c` (within 40 per channel)? *>
fn bool mesh_has(FullOutput* out, Color32 c)
{
	foreach (&cs : out.shapes) if (mesh_in(&cs.shape, c)) return true;
	return false;
}

fn bool mesh_in(Shape* sh, Color32 c)
{
	switch (sh.kind)
	{
		case VEC:
			foreach (&x : sh.vec) if (mesh_in(x, c)) return true;
		case MESH:
			foreach (v : sh.mesh.vertices)
			{
				if (v.color[3] != 255) continue;
				int[<4>] d = (int[<4>])v.color - (int[<4>])c;
				if (math::abs(d[0]) <= 40 && math::abs(d[1]) <= 40 && math::abs(d[2]) <= 40) return true;
			}
		default: break;
	}
	return false;
}

<* `Style.apply_style_sheet` for `css` on a fresh style from the default egui style (null sheet: none). *>
fn egui_dock::Style styled(Context* ctx, StyleSheet* sheet)
{
	ctx.set_style_sheet(sheet);
	egui_dock::Style st = egui_dock::style::from_egui(&ctx.style);
	RawInput raw;
	raw.init(tmem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	StyleCall call = { &st };
	ctx.run(&raw, fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			StyleCall* c = user;
			c.style.apply_style_sheet(ui);
		}, user);
	}, &call);
	return st;
}

struct StyleCall
{
	egui_dock::Style* style;
}

macro StyleSheet @sheet(String css) => style_sheet::parse(mem, css)!!;

const Color32 TAB_BG = { 0xa0, 0x10, 0x10, 255 };
const Color32 TAB_TEXT = { 0x10, 0xa0, 0x10, 255 };
const Color32 ACTIVE_BG = { 0x10, 0x10, 0xa0, 255 };
const Color32 ACTIVE_TEXT = { 0xa0, 0xa0, 0x10, 255 };
const Color32 BAR_BG = { 0xa0, 0x10, 0xa0, 255 };
const Color32 BODY_BG = { 0x10, 0xa0, 0xa0, 255 };

// ----------------------------------------------------------------------------
// Tests

fn void no_sheet_or_no_dock_rules_paint_the_same() @test
{
	@pool()
	{
		DockApp app = { .dock = two_leaves() };
		defer app.dock.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		FullOutput plain = run_dock(&ctx, &app, null);
		String a = shapes_text(&plain);
		// Rules for other kinds (and an unrelated class of `dock_tab`) leave the dock alone.
		StyleSheet s = @sheet("checkbox { color: red; } dock_tab.never { background: red; padding: 30; }");
		defer s.free();
		Context ctx2;
		ctx2.init();
		defer { ctx2.set_style_sheet(null); ctx2.free(); }
		FullOutput other = run_dock(&ctx2, &app, &s);
		String b = shapes_text(&other);
		assert(a.len > 0 && a == b, "a stylesheet without dock rules changed the dock:\n%s\n----\n%s", a, b);
		// And `apply_style_sheet` without a sheet changes nothing.
		egui_dock::Style st = styled(&ctx, null);
		egui_dock::Style def = egui_dock::style::from_egui(&ctx.style);
		assert(mem::equals(&st, &def, 1));
	};
}

fn void tab_states_map_onto_the_style() @test
{
	@pool()
	{
		StyleSheet s = @sheet(`
			dock_tab { background: #a01010; color: #10a010; border-color: #505050; border-radius: 8 8 0 0; min-width: 90; margin: 0 3; }
			dock_tab:hover { background: #a0a0a0; }
			dock_tab:selected { background: #1010a0; color: #a0a010; }
			dock_tab:selected:focus { color: #ff0000; }
			dock_tab:focus { color: #00ff00; }
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		egui_dock::Style st = styled(&ctx, &s);
		assert(st.tab.inactive.bg_fill == TAB_BG && st.tab.inactive.text_color == TAB_TEXT);
		assert(st.tab.inactive.outline_color == (Color32){ 0x50, 0x50, 0x50, 255 });
		assert(st.tab.inactive.corner_radius == (CornerRadius){ 8, 8, 0, 0 });
		assert(st.tab.hovered.bg_fill == (Color32){ 0xa0, 0xa0, 0xa0, 255 });
		assert(st.tab.active.bg_fill == ACTIVE_BG && st.tab.active.text_color == ACTIVE_TEXT);
		assert(st.tab.active.corner_radius == (CornerRadius){ 8, 8, 0, 0 }, "radii cascade from the plain rule");
		assert(st.tab.focused.text_color == (Color32){ 255, 0, 0, 255 } && st.tab.focused.bg_fill == ACTIVE_BG);
		assert(st.tab.active_with_kb_focus.text_color == (Color32){ 255, 0, 0, 255 });
		assert(st.tab.inactive_with_kb_focus.text_color == (Color32){ 0, 255, 0, 255 });
		assert(st.tab.has_minimum_width && st.tab.minimum_width == 90);
		assert(st.tab.spacing == 6);
	};
}

fn void bar_body_separator_overlay_and_buttons_map_onto_the_style() @test
{
	@pool()
	{
		StyleSheet s = @sheet(`
			dock_tab_bar { background: #a010a0; border-bottom: 1 #123456; padding: 2 4; height: 30; gap: 5; border-radius: 4; }
			dock_tab_body { background: #10a0a0; border: 2 #654321; padding: 6; border-radius: 3; }
			dock_separator { background: #111111; width: 4; }
			dock_separator:hover { background: #222222; }
			dock_separator:active { background: #333333; }
			dock_overlay { background: #444444; color: #555555; border: 3 #666666; outline-width: 2; }
			dock_overlay:hover { background: #777777; expansion: 4; }
			dock_button.close { color: #888888; }
			dock_button.close:hover { color: #999999; background: #aaaaaa; }
			dock_button.add { border-left-color: #bbbbbb; }
			dock_button.close_all:disabled { color: #cccccc; }
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		egui_dock::Style st = styled(&ctx, &s);
		assert(st.tab_bar.bg_fill == BAR_BG && st.tab_bar.hline_color == (Color32){ 0x12, 0x34, 0x56, 255 });
		assert(st.tab_bar.height == 30 && st.tab.spacing == 5 && st.tab_bar.corner_radius == corner_radius::same(4));
		assert(st.tab_bar.inner_margin.top == 2 && st.tab_bar.inner_margin.left == 4);
		assert(st.tab.tab_body.bg_fill == BODY_BG && st.tab.tab_body.stroke.width == 2);
		assert(st.tab.tab_body.stroke.color == (Color32){ 0x65, 0x43, 0x21, 255 } && st.tab.tab_body.inner_margin.left == 6);
		assert(st.tab.tab_body.corner_radius == corner_radius::same(3));
		assert(st.separator.color_idle == (Color32){ 0x11, 0x11, 0x11, 255 } && st.separator.width == 4);
		assert(st.separator.color_hovered == (Color32){ 0x22, 0x22, 0x22, 255 });
		assert(st.separator.color_dragged == (Color32){ 0x33, 0x33, 0x33, 255 });
		assert(st.overlay.selection_color == (Color32){ 0x44, 0x44, 0x44, 255 } && st.overlay.button_color == (Color32){ 0x55, 0x55, 0x55, 255 });
		assert(st.overlay.button_border_stroke.width == 3 && st.overlay.selection_stroke_width == 2);
		assert(st.overlay.hovered_leaf_highlight.color == (Color32){ 0x77, 0x77, 0x77, 255 });
		assert(st.overlay.hovered_leaf_highlight.expansion == 4);
		egui_dock::Style def = egui_dock::style::from_egui(&ctx.style);
		assert(st.overlay.hovered_leaf_highlight.stroke == def.overlay.hovered_leaf_highlight.stroke, "only what :hover changes");
		assert(st.buttons.close_tab_color == (Color32){ 0x88, 0x88, 0x88, 255 });
		assert(st.buttons.close_tab_active_color == (Color32){ 0x99, 0x99, 0x99, 255 });
		assert(st.buttons.close_tab_bg_fill == (Color32){ 0xaa, 0xaa, 0xaa, 255 });
		assert(st.buttons.add_tab_border_color == (Color32){ 0xbb, 0xbb, 0xbb, 255 });
		assert(st.buttons.close_all_tabs_disabled_color == (Color32){ 0xcc, 0xcc, 0xcc, 255 });
	};
}

fn void tab_rules_change_the_painted_tabs() @test
{
	@pool()
	{
		StyleSheet s = @sheet(`
			dock_tab { background: #a01010; color: #10a010; border-radius: 9 9 0 0; }
			dock_tab:selected { background: #1010a0; color: #a0a010; }
			dock_tab_bar { background: #a010a0; }
			dock_tab_body { background: #10a0a0; }
		`);
		defer s.free();
		DockApp app = { .dock = two_leaves() };
		defer app.dock.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		FullOutput out = run_dock(&ctx, &app, &s);
		CornerRadius r;
		Rect[] inactive = rects_filled(&out, TAB_BG, &r);
		assert(inactive.len == 2, "the two inactive tabs (Tab 1, Tab 2): %d", inactive.len);
		assert(r == (CornerRadius){ 9, 9, 0, 0 }, "per-corner radii: %s", r);
		assert(rects_filled(&out, ACTIVE_BG).len == 2, "the two active tabs");
		assert(texts_in(&out, TAB_TEXT).len == 2 && texts_in(&out, ACTIVE_TEXT).len == 2);
		assert(rects_filled(&out, BAR_BG).len == 2, "the two tab bars");
		assert(rects_filled(&out, BODY_BG).len == 2, "the two tab bodies");
	};
}

fn void padding_min_width_and_font_size_lay_out_the_tabs() @test
{
	@pool()
	{
		DockApp app = { .dock = two_leaves() };
		defer app.dock.free();
		StyleSheet base = @sheet("dock_tab { background: #a01010; color: #10a010; }");
		defer base.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		FullOutput out = run_dock(&ctx, &app, &base);
		Rect[] tabs = rects_filled(&out, TAB_BG);
		Rect text = texts_in(&out, TAB_TEXT)[0];
		float width = tabs[0].width();
		float height = tabs[0].height();
		// The title, 8 a side, and the close button.
		float close = egui_dock::style::TAB_CLOSE_BUTTON_SIZE;
		assert(math::abs(width - (text.width() + 16 + close)) < 1.0f, "the default padding is 8 a side: %s %s", width, text.width());

		// Padding on four sides widens the tab; font-size makes the bar taller (it follows the font).
		StyleSheet s = @sheet("dock_tab { background: #a01010; color: #10a010; padding: 6 30 6 10; font-size: 24; }");
		defer s.free();
		Context ctx2;
		ctx2.init();
		defer { ctx2.set_style_sheet(null); ctx2.free(); }
		out = run_dock(&ctx2, &app, &s);
		tabs = rects_filled(&out, TAB_BG);
		Rect text2 = texts_in(&out, TAB_TEXT)[0];
		assert(text2.height() > text.height(), "font-size");
		assert(math::abs(tabs[0].width() - (text2.width() + 40 + close)) < 1.0f, "padding left + right: %s %s", tabs[0].width(), text2.width());
		assert(tabs[0].height() > height, "the bar follows the font: %s > %s", tabs[0].height(), height);
		assert(tabs[0].height() >= text2.height() + 12 - 0.5f, "vertical padding");
		assert(text2.min.x - tabs[0].min.x > 9.5f && text2.min.x - tabs[0].min.x < 10.5f + 15, "left padding");

		// min-width and spacing between the tabs.
		StyleSheet w = @sheet("dock_tab { background: #a01010; min-width: 100; } dock_tab_bar { gap: 12; }");
		defer w.free();
		Context ctx3;
		ctx3.init();
		defer { ctx3.set_style_sheet(null); ctx3.free(); }
		out = run_dock(&ctx3, &app, &w);
		tabs = rects_filled(&out, TAB_BG);
		// Every tab (the active ones too: `dock_tab` matches all states) is at least 100 wide.
		assert(tabs.len == 4, "%d", tabs.len);
		foreach (t : tabs) assert(t.width() >= 100 - 0.5f, "min-width: %s", t.width());
		// Tab 0, Tab 1 and Tab 2 sit next to each other in the left leaf, 12 apart.
		float[3] xs;
		int n;
		foreach (t : tabs) if (t.min.x < 400 && n < 3) xs[n++] = t.min.x;
		assert(n == 3);
		std::sort::quicksort(&xs);
		float gap = xs[1] - xs[0] - tabs[0].width();
		assert(math::abs(gap - 12) < 1.0f, "gap: %s", gap);
	};
}

fn void gradients_and_bar_height_use_the_framework() @test
{
	@pool()
	{
		StyleSheet s = @sheet(`
			dock_tab:selected { background: linear-gradient(to bottom, #ff0000, #0000ff); box-shadow: 0 2 4 #00000080; }
			dock_tab_bar { background: linear-gradient(to right, #00ff00, #ffff00); height: 40; }
			dock_tab_body { background: linear-gradient(to bottom, #00ffff, #ff00ff); }
		`);
		defer s.free();
		DockApp app = { .dock = two_leaves() };
		defer app.dock.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		FullOutput out = run_dock(&ctx, &app, &s);
		assert(mesh_has(&out, { 255, 0, 0, 255 }) && mesh_has(&out, { 0, 0, 255, 255 }), "the active tab's gradient");
		assert(mesh_has(&out, { 0, 255, 0, 255 }), "the tab bar's gradient");
		assert(mesh_has(&out, { 0, 255, 255, 255 }), "the tab body's gradient");
		egui_dock::Style st = styled(&ctx, &s);
		assert(st.tab_bar.height == 40);
	};
}
