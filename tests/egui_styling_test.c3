<*
 Unit tests of the widget styling framework (src/egui/styling, a C3 extension): the stylesheet parser and
 writer with its errors, selector matching and specificity, cascading and inheritance through the Ui tree, the
 resolution cache, state resolution, transitions, easing and gradient math, and a rule changing the painted result
 for every widget kind (egui_extras tables and date pickers, egui_plot plots and the menu widgets included):

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_extras/**' 'src/egui_plot/**' tests/egui_styling_test.c3
*>
module egui_styling_test @test;
import egui, emath, ecolor, epaint, egui_extras, egui_plot, sty, std::math @norecurse, std::collections::list, std::io, std::io::file, std::time;

const String SAMPLE = `
// A sample theme.
@theme "Sample";
@base dark;
$accent: #7c5cff;
@visuals {
	panel-fill: #10121a;
	hovered-bg-fill: #2a2f45;
	selection-stroke: 1 $accent;
	button-frame: true;
}
button {
	background: #303030;
	border: 1 solid #505050;
	border-radius: 6;
	padding: 4 10;
	transition: 120ms ease-out;
}
button:hover { background: linear-gradient(90deg, $accent, #00c2ff); }
button.primary { color: white; box-shadow: 0 2 6 0 rgba(0, 0, 0, 0.5), inset 0 1 0 0 #ffffff20; }
.toolbar > button, window .toolbar label { font-size: 12; letter-spacing: 0.5; }
text_edit:focus { outline: 2 $accent; outline-offset: 1; cursor: text; }
`;

<* Parse `text`, failing the test on error. *>
macro StyleSheet parse_ok(String text)
{
	StyleParseError err;
	StyleSheet? s = style_sheet::parse(mem, text, &err);
	if (catch f = s)
	{
		assert(false, "parse failed: %s (%s)", err, f);
		unreachable();
	}
	return s;
}

<* The first rule whose selector text is `sel`. *>
macro StyleRule* find_rule(StyleSheet* s, String sel)
{
	foreach (&r : s.rules)
	{
		DString d;
		d.tinit();
		r.selector.write(&d);
		if (d.str_view() == sel) return r;
	}
	assert(false, "no rule '%s'", sel);
	unreachable();
}

fn void parse_sample_sheet()
{
	@pool()
	{
		StyleSheet s = parse_ok(SAMPLE);
		defer s.free();
		assert(s.name == "Sample");
		assert(s.has_base && s.base == DARK);
		assert(s.rule_count() == 6, "%d rules", s.rule_count());
		assert(s.visuals_settings.len() == 4);
		StyleRule* b = find_rule(&s, "button");
		assert(b.props.has(BACKGROUND) && b.props.background.kind == SOLID);
		assert(b.props.background.stops[0].color == (Color32){ 0x30, 0x30, 0x30, 255 });
		assert(b.props.border_width == (float[<4>]){ 1, 1, 1, 1 });
		assert(b.props.border_color[2] == (Color32){ 0x50, 0x50, 0x50, 255 });
		assert(b.props.radius == (float[<4>]){ 6, 6, 6, 6 });
		assert(b.props.padding == (float[<4>]){ 4, 10, 4, 10 });
		assert(math::abs(b.props.transition_duration - 0.12f) < 1e-6f);
		assert(b.props.transition_easing.kind == EASE_OUT);
		StyleRule* h = find_rule(&s, "button:hover");
		assert(h.props.background.kind == LINEAR && h.props.background.angle == 90.0f);
		assert(h.props.background.stops[0].color == (Color32){ 0x7c, 0x5c, 0xff, 255 }, "variable expanded");
		StyleRule* p = find_rule(&s, "button.primary");
		assert(p.props.shadow_count == 2);
		assert(!p.props.shadows[0].inset && p.props.shadows[0].blur == 6 && p.props.shadows[0].offset == (Vec2){ 0, 2 });
		assert(p.props.shadows[0].color == egui::premultiply(0, 0, 0, 128));
		assert(p.props.shadows[1].inset && p.props.shadows[1].color[3] == 0x20);
		StyleRule* t = find_rule(&s, "text_edit:focus");
		assert(t.props.outline_width == 2 && t.props.outline_offset == 1 && t.props.cursor == TEXT);
		// The selector list made two rules with the same declarations.
		StyleRule* c1 = find_rule(&s, ".toolbar > button");
		StyleRule* c2 = find_rule(&s, "window .toolbar label");
		assert(c1.props.font_size == 12 && c2.props.letter_spacing == 0.5f);
		Visuals v = s.visuals(true);
		assert(v.panel_fill == (Color32){ 0x10, 0x12, 0x1a, 255 });
		assert(v.widgets.hovered.bg_fill == (Color32){ 0x2a, 0x2f, 0x45, 255 });
		assert(v.selection.stroke.width == 1 && v.selection.stroke.color == (Color32){ 0x7c, 0x5c, 0xff, 255 });
	};
}

fn void parse_colors_and_values()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			a1 { color: #fff; }
		`.replace(tmem, "a1", "label"));
		defer s.free();
		assert(s.rules[0].props.color == (Color32){ 255, 255, 255, 255 });
		s.add_rule("button", "color: #11223380; accent-color: rgba(255, 0, 0, 0.5); background: transparent")!!;
		StyleProps* p = &s.rules[1].props;
		assert(p.color == egui::premultiply(0x11, 0x22, 0x33, 0x80));
		assert(p.accent_color == (Color32){ 128, 0, 0, 128 }, "%s", p.accent_color);
		assert(p.background.stops[0].color == (Color32){ 0, 0, 0, 0 });
		s.add_rule("slider", "border-radius: 1 2 3 4; margin: 1 2 3; opacity: 50%; font-weight: bold; text-align: center")!!;
		p = &s.rules[2].props;
		assert(p.radius == (float[<4>]){ 1, 2, 3, 4 });
		assert(p.margin == (float[<4>]){ 1, 2, 3, 2 });
		assert(p.opacity == 0.5f && p.font_weight == 700 && p.text_align == CENTER);
		s.add_rule("checkbox", "transition: 0.25s cubic-bezier(0.1, 0.7, 1.0, 0.1); font-family: monospace; cursor: not-allowed")!!;
		p = &s.rules[3].props;
		assert(p.transition_duration == 0.25f && p.transition_easing.kind == CUBIC_BEZIER);
		assert(p.transition_easing.bezier == (float[<4>]){ 0.1f, 0.7f, 1.0f, 0.1f });
		assert(p.font_family.kind == MONOSPACE && p.cursor == NOT_ALLOWED);
		s.add_rule("frame", "background-image: texture(panel9); background-slice: 8; background-tint: #ff000080; border-top: 3 red; border-left-color: blue")!!;
		p = &s.rules[4].props;
		assert(p.background_image == "texture:panel9" && p.background_slice == (float[<4>]){ 8, 8, 8, 8 });
		assert(p.has(BORDER_TOP_WIDTH) && p.border_width[0] == 3 && p.border_color[0] == (Color32){ 255, 0, 0, 255 });
		assert(!p.has(BORDER_RIGHT_WIDTH) && p.has(BORDER_LEFT_COLOR) && p.border_color[3] == (Color32){ 0, 0, 255, 255 });
	};
}

fn void parse_gradient_stops()
{
	@pool()
	{
		StyleSheet s = parse_ok("button { background: linear-gradient(to right, red, green, blue 80%, white); }");
		defer s.free();
		StyleFill* f = &s.rules[0].props.background;
		assert(f.kind == LINEAR && math::abs(f.angle - 90.0f) < 1e-4f);
		assert(f.stop_count == 4);
		// Missing positions: first 0, last 1, the middle one halfway between its neighbours (0 and 0.8).
		assert(f.stops[0].pos == 0 && math::abs(f.stops[1].pos - 0.4f) < 1e-6f && math::abs(f.stops[2].pos - 0.8f) < 1e-6f && f.stops[3].pos == 1);
		s.add_rule("frame", "background: radial-gradient(circle at 25% 75%, #fff, #000)")!!;
		StyleFill* r = &s.rules[1].props.background;
		assert(r.kind == RADIAL && r.center == (Vec2){ 0.25f, 0.75f });
		s.add_rule("label", "background: linear-gradient(to bottom left, #000, #fff)")!!;
		assert(math::abs(s.rules[2].props.background.angle - 225.0f) < 1e-3f, "%f", s.rules[2].props.background.angle);
	};
}

<* Parse `text`, expecting fault `expected` at `line`:`column`. *>
macro void expect_error(String text, fault expected, uint line, uint column)
{
	StyleParseError err;
	StyleSheet? s = style_sheet::parse(mem, text, &err);
	if (try sheet = s)
	{
		sheet.free();
		assert(false, "'%s' parsed", text);
	}
	fault f = @catch(s);
	assert(f == expected, "'%s': got %s, expected %s (%s)", text, f, expected, err);
	assert(err.code == expected);
	assert(err.line == line && err.column == column, "'%s': at %d:%d, expected %d:%d (%s)", text, err.line, err.column, line, column, err);
	assert(err.message().len > 0);
}

fn void parse_errors_report_line_and_column()
{
	@pool()
	{
		expect_error("button { colour: red; }", egui::STYLE_UNKNOWN_PROPERTY, 1, 10);
		expect_error("button {\n  color: #12;\n}", egui::STYLE_BAD_VALUE, 2, 10);
		expect_error("\n\nbutton:hovver { color: red; }", egui::STYLE_UNKNOWN_SELECTOR, 3, 8);
		expect_error("buton { color: red; }", egui::STYLE_UNKNOWN_SELECTOR, 1, 1);
		expect_error("button { color: $nope; }", egui::STYLE_UNKNOWN_VARIABLE, 1, 17);
		expect_error("button { color: red; ", egui::STYLE_SYNTAX_ERROR, 1, 1);
		expect_error("button color: red; }", egui::STYLE_SYNTAX_ERROR, 1, 1);
		expect_error("@base purple;", egui::STYLE_BAD_VALUE, 1, 7);
		expect_error("@media x;", egui::STYLE_SYNTAX_ERROR, 1, 1);
		expect_error("button { padding: 4em; }", egui::STYLE_BAD_VALUE, 1, 19);
		expect_error("button { background: linear-gradient(red); }", egui::STYLE_BAD_VALUE, 1, 42);
		expect_error("a b c d e f g { color: red; }".replace(tmem, "a b c d e f g", "ui ui ui ui ui ui ui"), egui::STYLE_TOO_MANY, 1, 19);
		expect_error("button > { color: red; }", egui::STYLE_SYNTAX_ERROR, 1, 10);
		expect_error("@visuals { panel-fil: red; }", egui::STYLE_UNKNOWN_PROPERTY, 1, 12);
	};
}

fn void write_and_reparse_round_trip()
{
	@pool()
	{
		StyleSheet s = parse_ok(SAMPLE);
		defer s.free();
		s.add_rule("frame", "background: radial-gradient(#ffffff80, #000); border-width: 1 2 3 4; border-color: red green blue white; font-family: \"Fira Code\"; transition-timing-function: cubic-bezier(0.1, 0.2, 0.3, 0.4); background-image: texture(nine); background-slice: 1 2 3 4; opacity: 0.25")!!;
		String text1 = s.to_text(tmem);
		StyleSheet s2 = parse_ok(text1);
		defer s2.free();
		String text2 = s2.to_text(tmem);
		assert(text1 == text2, "round trip differs:\n%s\n---\n%s", text1, text2);
		assert(s2.rule_count() == s.rule_count());
		foreach (i, &r : s.rules)
		{
			StyleRule* r2 = &s2.rules[i];
			assert(r.props.set == r2.props.set, "rule %d props differ", i);
			assert(r.specificity == r2.specificity);
		}
		assert(text1.contains("@theme \"Sample\";") && text1.contains("@base dark;"));
	};
}

fn void save_and_load_file()
{
	@pool()
	{
		StyleSheet s = parse_ok(SAMPLE);
		defer s.free();
		String path = "out/egui_styling_test_theme.css";
		s.save_file(path)!!;
		defer (void)file::delete(path);
		StyleSheet l = style_sheet::load_file(mem, path)!!;
		defer l.free();
		assert(l.to_text(tmem) == s.to_text(tmem));
		assert(!@ok(style_sheet::load_file(mem, "out/does_not_exist.css")));
	};
}

// ---------------------------------------------------------------------------
// Selectors

<* A subject node. *>
macro StyleNode widget(WidgetKind kind, ClassName[] classes = {}) => { .kind = kind, .classes = classes };
<* An ancestor (Ui) node. *>
macro StyleNode ui_node(WidgetKind kind, ClassName[] classes = {}) => { .kind = kind, .is_ui = true, .classes = classes };

macro StyleSelector sel(StyleSheet* s, String text)
{
	s.add_rule(text, "color: red")!!;
	foreach (&r : s.rules) if (r.order == s.next_order - 1) return r.selector;
	unreachable();
}

fn void selector_matching()
{
	@pool()
	{
		StyleSheet s = style_sheet::new(mem);
		defer s.free();
		StyleNode b = widget(BUTTON, { "primary" });
		StyleNode[3] anc = { ui_node(UI, { "toolbar" }), ui_node(WINDOW), ui_node(PANEL) };
		StyleStates hover = { .hovered = true };
		assert(sel(&s, "button").matches(&b, {}, {}, &anc));
		assert(sel(&s, "*").matches(&b, {}, {}, &anc));
		assert(!sel(&s, "checkbox").matches(&b, {}, {}, &anc));
		assert(sel(&s, "button.primary").matches(&b, {}, {}, &anc));
		assert(!sel(&s, "button.primary.big").matches(&b, {}, {}, &anc));
		assert(sel(&s, ".primary").matches(&b, {}, {}, &anc));
		assert(!sel(&s, "button:hover").matches(&b, {}, {}, &anc));
		assert(sel(&s, "button:hover").matches(&b, {}, hover, &anc));
		assert(sel(&s, ".toolbar > button").matches(&b, {}, {}, &anc));
		assert(sel(&s, "ui.toolbar button").matches(&b, {}, {}, &anc));
		assert(sel(&s, "window button").matches(&b, {}, {}, &anc));
		assert(!sel(&s, "window > button").matches(&b, {}, {}, &anc));
		assert(sel(&s, "panel window > .toolbar > button").matches(&b, {}, {}, &anc));
		assert(!sel(&s, "window panel button").matches(&b, {}, {}, &anc), "order matters");
		assert(!sel(&s, "menu button").matches(&b, {}, {}, &anc));
		assert(sel(&s, "panel").matches(&&ui_node(CENTRAL_PANEL), {}, {}, {}), "panel matches the central panel");
		// Scope classes count as the widget's own.
		assert(sel(&s, "button.danger").matches(&b, { "danger" }, {}, &anc));
		// Ids.
		StyleNode w = { .kind = WINDOW, .is_ui = true, .id = id::new("Settings") };
		assert(sel(&s, "window#Settings").matches(&w, {}, {}, {}));
		assert(!sel(&s, "window#Other").matches(&w, {}, {}, {}));
		assert(s.uses_ids);
		// `ui` matches Uis, not widgets.
		assert(!sel(&s, "ui").matches(&b, {}, {}, {}));
	};
}

fn void selector_specificity()
{
	@pool()
	{
		StyleSheet s = style_sheet::new(mem);
		defer s.free();
		assert(sel(&s, "*").specificity() == 0);
		assert(sel(&s, "button").specificity() == 1);
		assert(sel(&s, ".a").specificity() == 100);
		assert(sel(&s, "button:hover").specificity() == 101);
		assert(sel(&s, "button.a:hover:focus").specificity() == 301);
		assert(sel(&s, "#x").specificity() == 10000);
		assert(sel(&s, "window .toolbar > button.primary").specificity() == 202);
		// Rules are kept sorted by specificity, then source order.
		for (sz i = 1; i < s.rules.len(); i++)
		{
			StyleRule* a = &s.rules[i - 1];
			StyleRule* b = &s.rules[i];
			assert(a.specificity < b.specificity || (a.specificity == b.specificity && a.order < b.order));
		}
	};
}

fn void states_and_pseudo_classes()
{
	StyleStates s = { .hovered = true, .selected = true };
	assert((StyleStates){ .hovered = true }.subset_of(s));
	assert(!(StyleStates){ .active = true }.subset_of(s));
	assert(!s.with_inactive().inactive);
	assert((StyleStates){ .selected = true }.with_inactive().inactive, "selected alone is still inactive");
	assert(!(StyleStates){ .disabled = true }.with_inactive().inactive);
	assert(egui::style_state_from_css("pressed")!!.active);
	assert(egui::style_state_from_css("checked")!!.selected);
	assert(egui::style_state_from_css("on")!!.selected);
	assert(@catch(egui::style_state_from_css("bogus")) == egui::STYLE_UNKNOWN_SELECTOR);
	assert((StyleStates){ .hovered = true, .focused = true, .open = true }.count() == 3);
}

// ---------------------------------------------------------------------------
// Cascading (the engine over a real Ui tree)

struct CascadeTest
{
	StyleEngine engine;
	StyleProps button;
	StyleProps button_hover;
	StyleProps toolbar_button;
	StyleProps toolbar_label;
	StyleProps danger_button;
	StyleProps nested_label;
	StyleProps win_label;
}

fn void cascade_and_inheritance()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		StyleSheet s = parse_ok(`
			button { background: #101010; color: #202020; padding: 1; }
			button { padding: 2; }                       /* same specificity, later wins */
			button:hover { background: #303030; }
			.toolbar { color: #ff0000; font-size: 20; }  /* inherited by everything inside */
			.toolbar > button { padding: 5; }
			button.danger { background: #aa0000; }
			label { letter-spacing: 1; }
			window label { color: #00ff00; }
			* { font-weight: 500; }
		`);
		defer s.free();
		CascadeTest t;
		t.engine.init(mem);
		defer t.engine.free();
		t.engine.set_sheet(&s);
		RawInput raw;
		raw.init(mem);
		defer raw.free(mem);
		raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
		(void)ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CascadeTest* t = user;
				StyleQuery q = { .kind = BUTTON, .parent = ui.stack_ };
				t.button = t.engine.resolve(&q);
				q.states = { .hovered = true };
				t.button_hover = t.engine.resolve(&q);
				ui.@scope_builder(ui_builder::new().with_class("toolbar"); Ui* bar) {
					StyleQuery q2 = { .kind = BUTTON, .parent = bar.stack_ };
					t.toolbar_button = t.engine.resolve(&q2);
					bar.@scope(; Ui* inner) {
						StyleQuery q3 = { .kind = LABEL, .parent = inner.stack_ };
						t.toolbar_label = t.engine.resolve(&q3);
					};
				};
				ui.@with_class("danger"; Ui* d) {
					d.@scope(; Ui* deeper) {
						StyleQuery q4 = { .kind = BUTTON, .parent = deeper.stack_ };
						t.danger_button = t.engine.resolve(&q4);
					};
				};
			}, user);
		}, &t);
		// Same specificity: the later rule wins; the hover rule overrides the background only.
		assert(t.button.padding == (float[<4>]){ 2, 2, 2, 2 });
		assert(t.button.background.stops[0].color == (Color32){ 0x10, 0x10, 0x10, 255 });
		assert(t.button_hover.background.stops[0].color == (Color32){ 0x30, 0x30, 0x30, 255 });
		assert(t.button_hover.color == (Color32){ 0x20, 0x20, 0x20, 255 });
		assert(t.button.font_weight == 500);
		// Inside .toolbar: own color beats the inherited one, the child rule beats `button`.
		assert(t.toolbar_button.padding == (float[<4>]){ 5, 5, 5, 5 });
		assert(t.toolbar_button.color == (Color32){ 0x20, 0x20, 0x20, 255 });
		assert(t.toolbar_button.font_size == 20, "font-size is inherited");
		// A label two levels inside .toolbar inherits color and font size, and has its own letter spacing.
		assert(t.toolbar_label.color == (Color32){ 255, 0, 0, 255 });
		assert(t.toolbar_label.font_size == 20 && t.toolbar_label.letter_spacing == 1);
		assert(!t.toolbar_label.has(PADDING_TOP), "padding is not inherited");
		// A scope class applies to the widgets inside as their own class.
		assert(t.danger_button.background.stops[0].color == (Color32){ 0xaa, 0, 0, 255 });
		// The cache was used: resolving the same thing again is a hit.
		ulong hits = t.engine.cache_hits;
		(void)ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CascadeTest* t = user;
				StyleQuery q = { .kind = BUTTON, .parent = ui.stack_ };
				t.button = t.engine.resolve(&q);
			}, user);
		}, &t);
		assert(t.engine.cache_hits == hits + 1, "cache hit expected");
		// Changing the sheet invalidates the cache.
		s.add_rule("button", "padding: 9")!!;
		(void)ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CascadeTest* t = user;
				StyleQuery q = { .kind = BUTTON, .parent = ui.stack_ };
				t.button = t.engine.resolve(&q);
			}, user);
		}, &t);
		assert(t.button.padding == (float[<4>]){ 9, 9, 9, 9 });
	};
}

fn void inherited_props_from_containers()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		StyleSheet s = parse_ok("window { color: #00ff00; font-size: 17; } window#Tools label { color: #0000ff; }");
		defer s.free();
		ctx.set_style_sheet(&s);
		RawInput raw;
		raw.init(mem);
		defer raw.free(mem);
		raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
		StyleProps[2] got;
		for (int frame = 0; frame < 2; frame++)
		{
			(void)ctx.run(&raw, fn (Context* ctx, void* user) {
				StyleProps* got = user;
				window::new("Tools").show(ctx, fn (Ui* ui, void* user) {
					StyleProps* got = user;
					got[0] = *ui.style_props(LABEL);
					got[1] = *ui.style_props(BUTTON);
				}, user);
			}, &got);
		}
		assert(got[0].color == (Color32){ 0, 0, 255, 255 }, "the id rule wins for labels: %s", got[0].color);
		assert(got[0].font_size == 17);
		assert(got[1].color == (Color32){ 0, 255, 0, 255 }, "buttons inherit the window's color");
	};
}

// ---------------------------------------------------------------------------
// Looks and transitions

fn void look_over_visuals()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		WidgetVisuals base = ctx.style.visuals.widgets.inactive;
		LookValues v = egui::look_values_from_visuals(&base);
		assert(v.fill.stops[0].color == base.bg_fill && v.border_width[2] == base.bg_stroke.width);
		assert(v.text_color == base.fg_stroke.color && v.uniform_border());
		StyleProps p;
		p.color = { 1, 2, 3, 255 };
		p.set |= egui::prop_bit(COLOR);
		p.border_width[1] = 4;
		p.set |= egui::prop_bit(BORDER_RIGHT_WIDTH);
		v.apply_props(&p);
		assert(v.text_color == (Color32){ 1, 2, 3, 255 } && v.accent_color == v.text_color, "accent follows color");
		assert(!v.uniform_border() && v.border_width[1] == 4 && v.border_width[0] == base.bg_stroke.width);
		WidgetLook look = { .v = v };
		assert(look.is_rich(), "per-side borders need the framework's painter");
		WidgetVisuals out = base;
		look.write_visuals(&out);
		assert(out.fg_stroke.color == (Color32){ 1, 2, 3, 255 });
		// Opacity fades everything written out.
		look.v = egui::look_values_from_visuals(&base);
		look.v.opacity = 0.5f;
		look.write_visuals(&out);
		assert(out.bg_fill == base.bg_fill.gamma_multiply(0.5f));
		assert(!look.is_rich());
	};
}

fn void transitions_interpolate_and_finish()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		StyleEngine e;
		e.init(mem);
		defer e.free();
		LookValues a = { .fill = style_fill::solid({ 0, 0, 0, 255 }), .opacity = 1, .radius = { 0, 0, 0, 0 } };
		LookValues b = a;
		b.fill = style_fill::solid({ 200, 100, 0, 255 });
		b.radius = { 10, 10, 10, 10 };
		b.shadows[0] = { .offset = { 0, 4 }, .blur = 8, .color = { 0, 0, 0, 100 } };
		b.shadow_count = 1;
		Id id = id::new("t");
		StyleEasing lin = { .kind = LINEAR };
		ctx.input_.time = 1.0;
		LookValues v = e.transition(&ctx, id, a, 0.2f, lin);
		assert(v.eq(&a), "first sight: no animation");
		ctx.input_.time = 1.1;
		v = e.transition(&ctx, id, b, 0.2f, lin);
		assert(v.eq(&a), "a new target starts from the current value");
		ctx.input_.time = 1.2;
		v = e.transition(&ctx, id, b, 0.2f, lin);
		assert(v.fill.stops[0].color == (Color32){ 100, 50, 0, 255 }, "%s", v.fill.stops[0].color);
		assert(math::abs(v.radius[0] - 5) < 1e-4f);
		assert(v.shadow_count == 1 && v.shadows[0].color[3] == 50, "a new shadow fades in: %s", v.shadows[0].color);
		// Reversing midway starts from where it is.
		v = e.transition(&ctx, id, a, 0.2f, lin);
		assert(math::abs(v.radius[0] - 5) < 1e-4f);
		ctx.input_.time = 1.3;
		v = e.transition(&ctx, id, a, 0.2f, lin);
		assert(math::abs(v.radius[0] - 2.5f) < 1e-3f, "%f", v.radius[0]);
		ctx.input_.time = 2.0;
		v = e.transition(&ctx, id, a, 0.2f, lin);
		assert(v.eq(&a), "finished");
	};
}

fn void easing_curves()
{
	StyleEasing lin = { .kind = LINEAR };
	assert(lin.apply(0.3f) == 0.3f && lin.apply(-1) == 0 && lin.apply(2) == 1);
	foreach (k : StyleEasingKind::values)
	{
		if (k == CUBIC_BEZIER) continue;
		StyleEasing e = { .kind = k };
		assert(e.apply(0) == 0 && e.apply(1) == 1);
		float prev = 0;
		for (int i = 1; i <= 20; i++)
		{
			float y = e.apply((float)i / 20);
			assert(y >= prev - 1e-5f, "%s is monotonic", k);
			prev = y;
		}
	}
	// CSS reference values: ease-in-out is symmetric, ease-out(0.5) is about 0.9 of the way... (0.8 within tolerance).
	StyleEasing io = { .kind = EASE_IN_OUT };
	assert(math::abs(io.apply(0.5f) - 0.5f) < 1e-3f);
	assert(math::abs(io.apply(0.25f) + io.apply(0.75f) - 1.0f) < 1e-3f);
	StyleEasing eo = { .kind = EASE_OUT };
	assert(eo.apply(0.5f) > 0.6f && eo.apply(0.5f) < 0.9f, "%f", eo.apply(0.5f));
	StyleEasing ei = { .kind = EASE_IN };
	assert(ei.apply(0.5f) < 0.4f);
	// A bezier equal to the diagonal is linear.
	StyleEasing diag = { .kind = CUBIC_BEZIER, .bezier = { 0.25f, 0.25f, 0.75f, 0.75f } };
	assert(math::abs(diag.apply(0.37f) - 0.37f) < 1e-3f);
}

// ---------------------------------------------------------------------------
// Gradient math and painting

fn void gradient_math()
{
	Rect r = rect::from_min_max({ 0, 0 }, { 100, 50 });
	StyleFill right = style_fill::linear(90, { 0, 0, 0, 255 }, { 255, 255, 255, 255 });
	assert(math::abs(right.t_at(r, { 0, 25 })) < 1e-5f);
	assert(math::abs(right.t_at(r, { 100, 0 }) - 1) < 1e-5f);
	assert(math::abs(right.t_at(r, { 50, 10 }) - 0.5f) < 1e-5f);
	StyleFill down = style_fill::linear(180, { 0, 0, 0, 255 }, { 255, 255, 255, 255 });
	assert(math::abs(down.t_at(r, { 30, 0 })) < 1e-5f && math::abs(down.t_at(r, { 30, 50 }) - 1) < 1e-5f);
	// 45 degrees: the gradient line's ends are the corners (CSS's "magic corners").
	StyleFill diag = style_fill::linear(45, { 0, 0, 0, 255 }, { 255, 255, 255, 255 });
	assert(math::abs(diag.t_at(r, { 0, 50 })) < 1e-5f && math::abs(diag.t_at(r, { 100, 0 }) - 1) < 1e-5f);
	// Colors between stops.
	assert(right.color_at(0.5f) == (Color32){ 128, 128, 128, 255 });
	assert(right.color_at(-1) == (Color32){ 0, 0, 0, 255 } && right.color_at(2) == (Color32){ 255, 255, 255, 255 });
	StyleFill three = { .kind = LINEAR, .stop_count = 3, .stops = { [0] = { 0, { 0, 0, 0, 255 } }, [1] = { 0.2f, { 200, 0, 0, 255 } }, [2] = { 1, { 200, 200, 0, 255 } } } };
	assert(three.color_at(0.1f) == (Color32){ 100, 0, 0, 255 });
	assert(three.color_at(0.6f) == (Color32){ 200, 100, 0, 255 });
	// Radial: 0 at the center, 1 at the corners.
	StyleFill rad = style_fill::radial({ 255, 255, 255, 255 }, { 0, 0, 0, 255 });
	assert(rad.t_at(r, { 50, 25 }) == 0);
	assert(math::abs(rad.t_at(r, { 0, 0 }) - 1) < 1e-5f && math::abs(rad.t_at(r, { 100, 50 }) - 1) < 1e-5f);
	// Solid <-> gradient interpolation.
	StyleFill solid = style_fill::solid({ 100, 100, 100, 255 });
	StyleFill half = solid.lerp(right, 0.5f);
	assert(half.kind == LINEAR && half.stops[0].color == (Color32){ 50, 50, 50, 255 } && half.stops[1].color == (Color32){ 178, 178, 178, 255 });
	StyleFill back = right.lerp(solid, 0.5f);
	assert(back.kind == LINEAR && back.stops[0].color == (Color32){ 50, 50, 50, 255 });
}

fn void gradient_mesh_and_clipping()
{
	@pool()
	{
		// Half-plane clipping of a square.
		Pos2[4] sq = { { 0, 0 }, { 10, 0 }, { 10, 10 }, { 0, 10 } };
		List{Pos2} out;
		out.tinit();
		egui::clip_half_plane(&sq, { 1, 0 }, 4, &out);
		assert(out.len() == 4);
		foreach (p : out) assert(p.x >= 4 - 1e-4f);
		// A rounded rect polygon has every corner's points, stays inside the rect.
		List{Pos2} poly;
		poly.tinit();
		Rect r = rect::from_min_max({ 10, 10 }, { 110, 40 });
		int[4] seg = egui::look_segments({ 8, 0, 8, 4 });
		egui::rounded_rect_polygon(&poly, r, { 8, 0, 8, 4 }, seg);
		assert(poly.len() == (sz)(seg[0] + seg[1] + seg[2] + seg[3] + 4));
		foreach (p : poly) assert(r.expand(1e-3f).contains(p), "%s", p);
		// A linear gradient mesh: every vertex has the color of its position (inner ones), and covers the rect.
		StyleFill f = style_fill::linear(90, { 0, 0, 0, 255 }, { 255, 0, 0, 255 });
		f.stop_count = 3;
		f.stops[1] = f.stops[1];
		f.stops[2] = f.stops[1];
		f.stops[1] = { 0.5f, { 0, 255, 0, 255 } };
		Mesh m = mesh::new(tmem);
		egui::fill_gradient(&m, poly.array_view(), &f, r, 1.0f, 1.0f, tmem);
		assert(m.is_valid() && m.indices.len() > 0);
		Rect bounds = m.calc_bounds();
		assert(bounds.min.x <= r.min.x && bounds.max.x >= r.max.x, "covers the rect with its feathering");
		// A vertex in the middle of the green stop's band edge is green.
		bool found_green = false;
		foreach (v : m.vertices) if (math::abs(v.pos.x - 60) < 0.01f && v.color == (Color32){ 0, 255, 0, 255 }) found_green = true;
		assert(found_green, "the band edges are cut at the stops");
		// Radial meshes are valid too.
		Mesh mr = mesh::new(tmem);
		StyleFill rad = style_fill::radial({ 255, 255, 255, 255 }, { 0, 0, 0, 255 });
		egui::fill_gradient(&mr, poly.array_view(), &rad, r, 1.0f, 1.0f, tmem);
		assert(mr.is_valid() && mr.vertices[0].color == (Color32){ 255, 255, 255, 255 });
	};
}

fn void look_shapes()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		Rect r = rect::from_min_max({ 0, 0 }, { 80, 30 });
		WidgetLook look;
		look.v = { .fill = style_fill::solid({ 10, 20, 30, 255 }), .opacity = 1 };
		Shape s = look.to_shape(r, &ctx, tmem);
		assert(s.kind == RECT, "a plain fill is egui's rect");
		look.v.fill = style_fill::linear(0, { 0, 0, 0, 255 }, { 255, 255, 255, 255 });
		look.v.shadows[0] = { .offset = { 0, 3 }, .blur = 6, .color = { 0, 0, 0, 80 } };
		look.v.shadows[1] = { .offset = { 0, 1 }, .color = { 255, 255, 255, 30 }, .inset = true };
		look.v.shadow_count = 2;
		look.v.border_width = { 1, 2, 1, 2 };
		look.v.border_color = { { 255, 0, 0, 255 }, { 255, 0, 0, 255 }, { 255, 0, 0, 255 }, { 255, 0, 0, 255 } };
		look.v.outline_width = 2;
		look.v.outline_color = { 0, 0, 255, 255 };
		look.v.radius = { 6, 6, 6, 6 };
		s = look.to_shape(r, &ctx, tmem);
		assert(s.kind == VEC && s.vec.len == 5, "shadow, gradient, inset shadow, border ring, outline: %d", s.vec.len);
		assert(s.vec[0].kind == RECT && s.vec[0].rect.blur_width == 6);
		assert(s.vec[1].kind == MESH && s.vec[2].kind == MESH && s.vec[3].kind == MESH);
		assert(s.vec[4].kind == RECT);
		// Nine-slice: 9 quads, uvs at the slice lines.
		Mesh m = mesh::with_texture(tmem, epaint::TEXTURE_DEFAULT);
		egui::nine_slice(&m, rect::from_min_max({ 0, 0 }, { 100, 60 }), { epaint::TEXTURE_DEFAULT, { 32, 32 } }, { 8, 8, 8, 8 }, color32::WHITE);
		assert(m.vertices.len() == 36 && m.indices.len() == 54);
		assert(m.vertices[1].pos == (Pos2){ 8, 0 } && math::abs(m.vertices[1].uv.x - 0.25f) < 1e-6f);
	};
}

fn void premultiplied_colors_round_trip()
{
	for (int a = 0; a < 256; a += 5)
	{
		for (int c = 0; c < 256; c += 7)
		{
			Color32 p = egui::premultiply((char)c, (char)c, (char)c, (char)a);
			char[<4>] u = egui::unpremultiply(p);
			assert(egui::premultiply(u[0], u[1], u[2], u[3]) == p, "%d %d", c, a);
		}
	}
}

fn void no_sheet_no_change()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		assert(!ctx.has_style_sheet() && ctx.style_engine() == null);
		RawInput raw;
		raw.init(mem);
		defer raw.free(mem);
		raw.screen_rect = rect::from_min_size({ 0, 0 }, { 400, 300 });
		bool[2] ok;
		(void)ctx.run(&raw, fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				bool* ok = user;
				Response r = ui.button("x");
				WidgetVisuals v = ui.style.interact(&r);
				WidgetVisuals before = v;
				ok[0] = ui.style_widget(BUTTON, &r, &v) == null && v.bg_fill == before.bg_fill && v.fg_stroke == before.fg_stroke;
				ok[1] = ui.style_props(BUTTON) == null && !ui.paint_styled(null, r.rect);
			}, user);
		}, &ok);
		assert(ok[0] && ok[1]);
		assert(ctx.style_engine() == null, "nothing was allocated");
		// Installing and removing a sheet.
		StyleSheet s = parse_ok("button { color: red; }");
		defer s.free();
		ctx.set_style_sheet(&s);
		assert(ctx.has_style_sheet() && ctx.style_sheet() == &s);
		ctx.set_style_sheet(null);
		assert(!ctx.has_style_sheet());
	};
}

fn void use_theme_applies_visuals()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		StyleSheet light = parse_ok("@base light; @visuals { panel-fill: #fafafa; inactive-radius: 9; } button { color: black; }");
		defer light.free();
		ctx.use_theme(&light);
		assert(!ctx.style.visuals.dark_mode && ctx.style.visuals.panel_fill == (Color32){ 0xfa, 0xfa, 0xfa, 255 });
		assert(ctx.style.visuals.widgets.inactive.corner_radius.nw == 9);
		assert(ctx.style_sheet() == &light);
	};
}

// ---------------------------------------------------------------------------
// Themes

fn void builtin_themes_parse_and_switch()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		ThemeLibrary lib;
		lib.init(mem);
		defer lib.free();
		lib.add_builtin();
		assert(!lib.has_error, "%s", lib.last_error);
		assert(lib.len() == 4);
		assert(lib.name(0) == "Light" && lib.name(1) == "Dark" && lib.name(2) == "Aurora" && lib.name(3) == "Sunset");
		assert(lib.get(2).rule_count() > 10);
		lib.select_name(&ctx, "Sunset")!!;
		assert(ctx.style_sheet() == lib.get(3) && !ctx.style.visuals.dark_mode);
		assert(ctx.style.visuals.panel_fill == (Color32){ 0xff, 0xf7, 0xed, 255 });
		lib.select_name(&ctx, "Aurora")!!;
		assert(ctx.style_sheet() == lib.get(2) && ctx.style.visuals.dark_mode);
		assert(@catch(lib.select_name(&ctx, "Nope")) == NOT_FOUND);
		// Every built-in theme writes back to text and parses to the same text.
		for (sz i = 0; i < lib.len(); i++)
		{
			String t1 = lib.get(i).to_text(tmem);
			StyleSheet s2 = style_sheet::parse(mem, t1)!!;
			defer s2.free();
			assert(s2.to_text(tmem) == t1, "theme %s round trip", lib.name(i));
		}
		lib.select(&ctx, -1);
		assert(!ctx.has_style_sheet());
	};
}

fn void hot_reload_from_file()
{
	@pool()
	{
		Context ctx;
		ctx.init();
		defer ctx.free();
		String path = "out/egui_styling_hot_reload.css";
		file::save(path, "@theme \"Hot\"; button { color: #ff0000; }")!!;
		defer (void)file::delete(path);
		ThemeLibrary lib;
		lib.init(mem);
		defer { ctx.set_style_sheet(null); lib.free(); }
		sz i = lib.add_file(path)!!;
		assert(lib.name(i) == "Hot");
		lib.select(&ctx, i);
		StyleSheet* sheet = ctx.style_sheet();
		assert(sheet.rules[0].props.color == (Color32){ 255, 0, 0, 255 });
		uint gen = sheet.generation;
		// Nothing changed: no reload.
		ctx.input_.time = 1.0;
		assert(!lib.poll_reload(&ctx));
		// A broken edit keeps the old theme and reports the error.
		file::save(path, "@theme \"Hot\"; button { color: #ff00f; }")!!;
		lib.entries[i].mtime = (Time)0; // as if the file time changed (timestamps can be coarse)
		ctx.input_.time = 2.0;
		assert(!lib.poll_reload(&ctx));
		assert(lib.has_error && lib.last_error.code == egui::STYLE_BAD_VALUE && lib.last_error.line == 1);
		assert(ctx.style_sheet().rules[0].props.color == (Color32){ 255, 0, 0, 255 });
		// A good edit is picked up, in place (the Context keeps the same pointer), with a new generation.
		file::save(path, "@theme \"Hot\"; button { color: #00ff00; } label { color: #0000ff; }")!!;
		lib.entries[i].mtime = (Time)0;
		ctx.input_.time = 3.0;
		assert(lib.poll_reload(&ctx));
		assert(!lib.has_error);
		assert(ctx.style_sheet() == sheet && sheet.rule_count() == 2 && sheet.generation > gen);
		assert(sheet.rules[0].props.color == (Color32){ 0, 255, 0, 255 } || sheet.rules[1].props.color == (Color32){ 0, 255, 0, 255 });
	};
}

// ---------------------------------------------------------------------------
// Every widget themeable: the kinds added for the widgets and containers that had none

fn void new_kinds_parse_and_sub_kinds()
{
	@pool()
	{
		String[*] names = {
			"image_button", "menu_item", "menu_bar", "window_title", "window_button", "resize_grip", "modal_backdrop",
			"spinner", "color_button", "range_slider", "image", "table_row", "table_header", "date_picker", "plot",
			"plot_grid", "plot_axis", "dock_tab", "dock_tab_bar", "dock-tab-bar", "dock_tab_body", "dock_separator",
			"dock_overlay", "dock_button",
		};
		foreach (n : names) assert(@ok(egui::widget_kind_from_css(n)), "kind %s", n);
		// Sub-kinds: `button` matches menu items, image buttons and date pickers, `slider` range sliders.
		assert(WidgetKind.BUTTON.matches(MENU_ITEM) && WidgetKind.BUTTON.matches(IMAGE_BUTTON) && WidgetKind.BUTTON.matches(DATE_PICKER));
		assert(WidgetKind.SLIDER.matches(RANGE_SLIDER));
		assert(!WidgetKind.MENU_ITEM.matches(BUTTON) && !WidgetKind.MENU.matches(MENU_BAR) && !WidgetKind.BUTTON.matches(COLOR_BUTTON));
		// A sub-kind rule beats its base kind's, wherever it is in the sheet; `gap` parses and is written back.
		StyleSheet s = parse_ok(`
			menu_item { background: #010203; }
			button { background: #040506; }
			dock_tab_bar { gap: 7; }
			dock_tab.x { padding: 4 20; border-radius: 8 8 0 0; }
			dock_button.close_all:hover { color: red; }
		`);
		defer s.free();
		assert(find_rule(&s, "menu_item").specificity > find_rule(&s, "button").specificity);
		assert(find_rule(&s, "dock_tab_bar").props.gap == 7);
		StyleProps* tab = &find_rule(&s, "dock_tab.x").props;
		assert(tab.radius == (float[<4>]){ 8, 8, 0, 0 } && tab.padding == (float[<4>]){ 4, 20, 4, 20 });
		String text = s.to_text(tmem);
		assert(text.contains("gap: 7"), "%s", text);
		StyleSheet s2 = parse_ok(text);
		defer s2.free();
		assert(s2.to_text(tmem) == text);
	};
}

const Color32 C_A = { 0xa0, 0x10, 0x10, 255 };
const Color32 C_B = { 0x10, 0xa0, 0x10, 255 };
const Color32 C_C = { 0x10, 0x10, 0xa0, 255 };
const Color32 C_D = { 0xa0, 0xa0, 0x10, 255 };
const Color32 C_E = { 0xa0, 0x10, 0xa0, 255 };
const Color32 C_F = { 0x10, 0xa0, 0xa0, 255 };
const Color32 C_G = { 0x50, 0x5a, 0x5f, 255 };

struct MenuTest @private
{
	float bar_height;
}

fn void menu_items_menu_bar_and_image_buttons()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			menu_item { background: #a01010; }            /* beats the later button rule: more specific */
			button { background: #10a010; }
			image_button { background: #1010a0; }
			menu_bar { background: #a0a010; height: 40; }
			menu { background: #a010a0; }                 /* menus, not the bar */
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		MenuTest t;
		FullOutput out = sty::run_styled(&ctx, &s, fn (Ui* ui, void* user) {
			MenuTest* t = user;
			t.bar_height = egui::menu_bar::new().ui(ui, fn (Ui* ui, void* user) { ui.label("File"); }).response.rect.height();
			ui.scope_builder(ui_builder::new().ui_stack_info(ui_stack_info::new(MENU)), fn (Ui* ui, void* user) {
				ui.button("Menu entry");
			});
			ui.add(&&button::image(egui::image::new(epaint::TEXTURE_DEFAULT, { 16, 16 })));
			ui.button("Plain");
		}, &t);
		assert(sty::painted(&out, C_A), "menu_item");
		assert(sty::painted(&out, C_B), "button");
		assert(sty::painted(&out, C_C), "image_button");
		assert(sty::painted(&out, C_D), "menu_bar");
		assert(!sty::painted(&out, C_E), "a `menu` rule doesn't paint the bar");
		assert(t.bar_height >= 40, "menu_bar height: %s", t.bar_height);
		// Without the sheet none of it is painted.
		FullOutput plain = sty::run_styled(&ctx, null, fn (Ui* ui, void* user) {
			egui::menu_bar::new().ui(ui, fn (Ui* ui, void* user) { ui.label("File"); });
			ui.button("Plain");
		}, null);
		assert(!sty::painted(&plain, C_D) && !sty::painted(&plain, C_B));
	};
}

struct WindowTest @private
{
	bool open;
}

fn void window_title_buttons_and_resize_grip()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			window_title { background: #a01010; color: #10a010; border-bottom: 2 #1010a0; }
			window_button.close { color: #a0a010; background: #10a0a0; }
			window_button.collapse { color: #a010a0; }
			resize_grip { color: #505a5f; stroke-width: 2; }
		`);
		defer s.free();
		WindowTest t = { .open = true };
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		ctx.set_style_sheet(&s);
		RawInput raw;
		raw.init(tmem);
		raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
		FullOutput out;
		for (int i = 0; i < 30; i++) // past the fade-in of windows and popups
		{
			raw.time = (double)i / 60.0;
			out = ctx.run(&raw, fn (Context* ctx, void* user) {
				WindowTest* t = user;
				window::new("Styled").open(&t.open).default_size({ 200, 150 }).show(ctx, fn (Ui* ui, void* user) { ui.label("body"); });
			}, &t);
		}
		assert(@ok(sty::rect_filled_with(&out, C_A)), "window_title background");
		assert(sty::painted(&out, C_B), "window_title color (the title text)");
		assert(sty::painted(&out, C_C), "window_title border-bottom (the line under the title)");
		assert(sty::painted(&out, C_D) && @ok(sty::rect_filled_with(&out, C_F)), "window_button.close");
		assert(sty::painted(&out, C_E), "window_button.collapse");
		assert(sty::painted(&out, C_G), "resize_grip");
	};
}

fn void popups_tooltips_modals_and_spinners()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			popup { background: #a01010; }
			tooltip { background: #10a010; }
			modal { background: #1010a0; }
			modal_backdrop { background: #a0a010; }
			spinner { color: #a010a0; stroke-width: 5; }
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		ctx.set_style_sheet(&s);
		RawInput raw;
		raw.init(tmem);
		raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
		FullOutput out;
		for (int i = 0; i < 30; i++) // past the fade-in of windows and popups
		{
			raw.time = (double)i / 60.0;
			out = ctx.run(&raw, fn (Context* ctx, void* user) {
				panel::central().show(ctx, fn (Ui* ui, void* user) {
					Response r = ui.label("anchor");
					egui::popup::new(egui::id::new("pop"), ui.ctx, egui::popup_anchor::parent_rect(r.rect), ui.layer_id())
						.open(true).show(fn (Ui* ui, void* user) { ui.label("in a popup"); });
					egui::tooltip::always_open(ui.ctx, ui.layer_id(), r.id, egui::popup_anchor::position({ 300, 300 }))
						.show(fn (Ui* ui, void* user) { ui.label("a tooltip"); });
					ui.add(&&spinner::new());
				});
				egui::modal::new(egui::id::new("modal")).show(ctx, fn (Ui* ui, void* user) { ui.label("modal"); });
			}, null);
		}
		assert(sty::painted(&out, C_A), "popup");
		assert(sty::painted(&out, C_B), "tooltip");
		assert(sty::painted(&out, C_C), "modal");
		assert(@ok(sty::rect_filled_with(&out, C_D)), "modal_backdrop");
		bool spinner_ok;
		foreach (&cs : out.shapes)
		{
			if (cs.shape.kind == PATH && cs.shape.path.stroke.color.solid == C_E && cs.shape.path.stroke.width == 5) spinner_ok = true;
		}
		assert(spinner_ok, "spinner color and stroke-width");
	};
}

struct ColorTest @private
{
	Color32 color;
	float low;
	float high;
	Rect color_rect;
}

fn void color_buttons_images_and_range_sliders()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			color_button { border: 2 #a01010; border-radius: 6; width: 70; }
			image { background: #10a010; border-radius: 5; }
			range_slider { accent-color: #1010a0; }
			slider { accent-color: #a0a010; }       /* the base kind: the range slider's own rule wins */
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		ColorTest t = { .color = { 200, 100, 50, 255 }, .low = 20, .high = 60 };
		FullOutput out = sty::run_styled(&ctx, &s, fn (Ui* ui, void* user) {
			ColorTest* t = user;
			t.color_rect = ui.color_edit_button_srgba(&t.color).rect;
			ui.add(&&egui::image::new(epaint::TEXTURE_DEFAULT, { 32, 32 }));
			ui.add(&&range_slider::new(&t.low, &t.high, 0.0f, 100.0f));
		}, &t);
		assert(sty::painted(&out, C_A), "color_button border");
		assert(t.color_rect.width() == 70, "color_button width: %s", t.color_rect.width());
		CornerRadius r;
		assert(@ok(sty::rect_filled_with(&out, C_B, &r)) && r.nw == 5, "image background and corner radius");
		assert(sty::painted(&out, C_C), "range_slider accent");
		assert(!sty::painted(&out, C_D), "the range slider's own rule beats `slider`");
	};
}

fn void tables_date_pickers_and_plots()
{
	@pool()
	{
		StyleSheet s = parse_ok(`
			table_header { background: #a01010; color: #10a010; }
			table_row.striped { background: #1010a0; }
			date_picker { background: #a0a010; }
			plot { background: #a010a0; }
			plot_grid { color: #00ff00; }
			plot_axis { color: #0000ff; }
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		egui_extras::Date date = egui_extras::date::new(2024, 5, 17);
		FullOutput out = sty::run_styled(&ctx, &s, fn (Ui* ui, void* user) {
			egui_extras::Date* date = user;
			ui.add(&&egui_extras::date_picker_button::new(date).id_salt("dp"));
			egui_extras::table_builder::new(ui).striped(true).column(egui_extras::column::exact(100)).column(egui_extras::column::remainder())
				.header(20, fn (egui_extras::TableRow* row, void* user) {
					row.col(fn (Ui* ui, void* user) { ui.label("Head"); });
					row.col(fn (Ui* ui, void* user) { ui.label("Head 2"); });
				})
				.body(fn (egui_extras::TableBody* body, void* user) {
					body.rows(18, 4, fn (egui_extras::TableRow* row, void* user) {
						row.col(fn (Ui* ui, void* user) { ui.label("cell"); });
						row.col(fn (Ui* ui, void* user) { ui.label("cell"); });
					});
				});
			egui_plot::plot::new("styled_plot").height(150).show(ui, fn (egui_plot::PlotUi* p, void* user) {});
		}, &date, 3, { 800, 900 });
		assert(sty::painted(&out, C_A), "table_header background");
		assert(sty::painted(&out, C_B), "table_header color");
		assert(sty::painted(&out, C_C), "table_row.striped background");
		assert(sty::painted(&out, C_D), "date_picker");
		assert(sty::painted(&out, C_E), "plot background");
		assert(sty::painted_faded(&out, { 0, 255, 0, 255 }), "plot_grid color");
		assert(sty::painted_faded(&out, { 0, 0, 255, 255 }), "plot_axis color");
		// Without a sheet: egui's own table, plot and date picker colors.
		FullOutput plain = sty::run_styled(&ctx, null, fn (Ui* ui, void* user) {
			egui_plot::plot::new("styled_plot").height(150).show(ui, fn (egui_plot::PlotUi* p, void* user) {});
		}, null);
		assert(!sty::painted(&plain, C_E) && !sty::painted_faded(&plain, { 0, 255, 0, 255 }));
	};
}

<*
 A `panel` rule with a border, padding and margin must not make a side panel grow: the panel sized its contents from
 the unstyled frame while `Frame.begin` added the styled border and padding, so a resizable side panel grew by them
 every frame (the widget gallery's panel filled the window after a few seconds). Its width stays put, and matches the
 width without a sheet minus nothing: the styled margins are taken from inside the panel.
*>
fn void styled_side_panel_keeps_its_width()
{
	@pool()
	{
		StyleSheet s = parse_ok(`panel { border: 2 #a01010; padding: 9; margin: 3; background: #1010a0; }`);
		defer s.free();
		foreach (bool styled : { false, true })
		{
			Context ctx;
			ctx.init();
			defer { ctx.set_style_sheet(null); ctx.free(); }
			ctx.set_style_sheet(styled ? &s : null);
			RawInput raw;
			raw.init(tmem);
			raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
			raw.pixels_per_point = 1.0f;
			float[60] widths;
			for (int i = 0; i < widths.len; i++)
			{
				raw.time = (double)i / 60.0;
				FullOutput out = ctx.run(&raw, fn (Context* ctx, void* user) {
					float* w = user;
					panel::central().show(ctx, fn (Ui* ui, void* user) {
						float* w = user;
						InnerResponse r = panel::left("styled_side").resizable(true).default_width(170).show_inside(ui, fn (Ui* ui, void* user) {
							ui.label("Side panel");
							ui.separator();
						});
						*w = r.response.rect.width();
					}, w);
				}, &widths[i]);
				if (styled && i == 2) assert(sty::painted(&out, C_C), "the panel rule applies");
			}
			assert(widths[0] == 170, "styled %s: first width %s", styled, widths[0]);
			foreach (i, w : widths) assert(w == widths[0], "styled %s: frame %d is %s wide, the first %s", styled, i, w, widths[0]);
		}
	};
}

// ---------------------------------------------------------------------------
// Helpers of the tests above (not tests)

// ---------------------------------------------------------------------------
// The menu widgets (toolbar, command palette, grid menu, segmented control, radial menu)

const Color32 C_H = { 0x5f, 0x10, 0x30, 255 };
const Color32 C_I = { 0x30, 0x5f, 0x10, 255 };
const Color32 C_J = { 0x10, 0x5f, 0x30, 255 };
const Color32 C_K = { 0x7a, 0x40, 0x20, 255 };
const Color32 C_L = { 0x20, 0x7a, 0x40, 255 };

fn void menu_widget_kinds()
{
	@pool()
	{
		// The kinds parse, and their bases match them (also two levels up: `button` matches `radial_menu_item`).
		String[*] names = {
			"toolbar", "toolbar_overflow", "command_palette", "command_palette_item", "grid_menu_section", "menu_heading",
			"segmented", "segment", "segment_indicator", "radial_menu", "radial_menu_item", "radial_menu_center",
		};
		foreach (n : names) assert(@ok(egui::widget_kind_from_css(n)), "kind %s", n);
		assert(WidgetKind.BUTTON.matches(TOOLBAR_OVERFLOW) && WidgetKind.SELECTABLE.matches(COMMAND_PALETTE_ITEM));
		assert(WidgetKind.POPUP.matches(COMMAND_PALETTE) && WidgetKind.LABEL.matches(MENU_HEADING));
		assert(WidgetKind.FRAME.matches(SEGMENTED) && WidgetKind.SELECTABLE.matches(SEGMENT) && WidgetKind.SELECTABLE.matches(SEGMENT_INDICATOR));
		assert(WidgetKind.POPUP.matches(RADIAL_MENU) && WidgetKind.POPUP.matches(RADIAL_MENU_CENTER));
		assert(WidgetKind.MENU_ITEM.matches(RADIAL_MENU_ITEM) && WidgetKind.BUTTON.matches(RADIAL_MENU_ITEM));
		assert(!WidgetKind.RADIAL_MENU_ITEM.matches(MENU_ITEM) && !WidgetKind.SEGMENT.matches(SEGMENT_INDICATOR));
		assert(!WidgetKind.TOOLBAR.is_sub_kind() && !WidgetKind.GRID_MENU_SECTION.is_sub_kind());
		StyleSheet spec = parse_ok(`
			radial_menu_item { color: red; }
			menu_item { color: green; }
			button { color: blue; }
		`);
		defer spec.free();
		assert(find_rule(&spec, "radial_menu_item").specificity > find_rule(&spec, "menu_item").specificity);
		assert(find_rule(&spec, "menu_item").specificity > find_rule(&spec, "button").specificity);

		// A rule on each new kind changes its look.
		StyleSheet s = parse_ok(`
			toolbar { background: #a01010; border-radius: 4; }
			toolbar_overflow { background: #10a010; }
			command_palette { background: #1010a0; }
			command_palette_item:selected { background: #a0a010; }
			grid_menu_section { background: #a010a0; }
			menu_heading { color: #10a0a0; }
			segmented { background: #505a5f; }
			segment { color: #5f1030; }
			segment_indicator { background: #305f10; }
			radial_menu { background: #105f30; }
			radial_menu_item { color: #7a4020; }
			radial_menu_center { background: #207a40; }
		`);
		defer s.free();
		Context ctx;
		ctx.init();
		defer { ctx.set_style_sheet(null); ctx.free(); }
		MenuWidgetsTest t;
		t.init();
		FullOutput out = sty::run_menu_widgets(&ctx, &s, &t);
		assert(@ok(sty::rect_filled_with(&out, C_A)), "toolbar background");
		assert(sty::painted(&out, C_B), "toolbar_overflow background");
		assert(sty::painted(&out, C_C), "command_palette background");
		assert(sty::painted(&out, C_D), "command_palette_item:selected background");
		assert(@ok(sty::rect_filled_with(&out, C_E)), "grid_menu_section background");
		assert(sty::painted(&out, C_F), "menu_heading color");
		assert(sty::painted(&out, C_G), "segmented background");
		assert(sty::painted(&out, C_H), "segment color");
		assert(sty::painted(&out, C_I), "segment_indicator background");
		assert(sty::painted(&out, C_J), "radial_menu background");
		assert(sty::painted(&out, C_K), "radial_menu_item color");
		assert(sty::painted(&out, C_L), "radial_menu_center background");

		// The selectors on the base kinds and classes the widgets had before still apply.
		StyleSheet old = parse_ok(`
			.toolbar button { background: #a01010; }
			button.toolbar_overflow { background: #10a010; }
			popup { background: #1010a0; }
			selectable:selected { background: #a0a010; }
			.grid_menu_heading label { color: #10a0a0; }
			frame.segmented { background: #505a5f; }
			selectable.segment_indicator { background: #305f10; }
			menu_item { color: #7a4020; }
		`);
		defer old.free();
		MenuWidgetsTest u;
		u.init();
		out = sty::run_menu_widgets(&ctx, &old, &u);
		assert(sty::painted(&out, C_A), ".toolbar button");
		assert(sty::painted(&out, C_B), "button.toolbar_overflow");
		assert(sty::painted(&out, C_C), "popup (the palette and the pie)");
		assert(sty::painted(&out, C_D), "selectable:selected (the palette's selected row)");
		assert(sty::painted(&out, C_F), ".grid_menu_heading label");
		assert(sty::painted(&out, C_G), "frame.segmented");
		assert(sty::painted(&out, C_I), "selectable.segment_indicator");
		assert(sty::painted(&out, C_K), "menu_item (the pie's items)");

		// Without a sheet none of it is painted.
		MenuWidgetsTest v;
		v.init();
		out = sty::run_menu_widgets(&ctx, null, &v);
		assert(!sty::painted(&out, C_A) && !sty::painted(&out, C_E) && !sty::painted(&out, C_I));
	};
}

module sty;

<* No rect shape has that fill. *>
excuse NO_SUCH_RECT;
import egui, emath, ecolor, epaint;

<* Run `f` in a central panel of `ctx` for `frames` passes with `sheet` installed; returns the last output (valid until the caller's `@pool` ends). *>
fn FullOutput run_styled(Context* ctx, StyleSheet* sheet, UiFn f, void* user, int frames = 3, Vec2 size = { 800, 600 })
{
	ctx.set_style_sheet(sheet);
	RawInput raw;
	raw.init(tmem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, size);
	raw.pixels_per_point = 1.0f;
	FullOutput out;
	PanelCall call = { f, user };
	for (int i = 0; i < frames; i++)
	{
		raw.time = (double)i / 60.0;
		out = ctx.run(&raw, fn (Context* ctx, void* user) {
			PanelCall* c = user;
			panel::central().show(ctx, c.f, c.user);
		}, &call);
	}
	return out;
}

struct PanelCall
{
	UiFn f;
	void* user;
}

<* Is `c` painted by any shape of `out` (fills, strokes, text colors, mesh vertices)? *>
fn bool painted(FullOutput* out, Color32 c)
{
	foreach (&s : out.shapes) if (shape_has_color(&s.shape, c, false)) return true;
	return false;
}

<* Is a multiple of `c` (`c.gamma_multiply(f)`, f > 0; `c` a pure primary color) painted? *>
fn bool painted_faded(FullOutput* out, Color32 c)
{
	foreach (&s : out.shapes) if (shape_has_color(&s.shape, c, true)) return true;
	return false;
}

fn bool color_is(Color32 a, Color32 c, bool faded)
{
	if (!faded) return a == c;
	if (a[3] == 0) return false;
	for (int i = 0; i < 4; i++) if ((c[i] == 0) != (a[i] == 0)) return false;
	return true;
}

fn bool shape_has_color(Shape* s, Color32 c, bool faded)
{
	switch (s.kind)
	{
		case VEC:
			foreach (&x : s.vec) if (shape_has_color(x, c, faded)) return true;
			return false;
		case RECT: return color_is(s.rect.fill, c, faded) || (s.rect.stroke.width > 0 && color_is(s.rect.stroke.color, c, faded));
		case CIRCLE: return color_is(s.circle.fill, c, faded) || color_is(s.circle.stroke.color, c, faded);
		case LINE_SEGMENT: return color_is(s.line_segment.stroke.color, c, faded);
		case PATH: return color_is(s.path.fill, c, faded) || color_is(s.path.stroke.color.solid, c, faded);
		case TEXT:
			if (s.text.override_text_color.has_value && color_is(s.text.override_text_color.value, c, faded)) return true;
			return color_is(s.text.fallback_color, c, faded);
		case MESH:
			foreach (v : s.mesh.vertices) if (color_is(v.color, c, faded)) return true;
			return false;
		default: return false;
	}
}

<* The first rect shape filled with `c` (its corner radius in `radius`). *>
fn Rect? rect_filled_with(FullOutput* out, Color32 c, CornerRadius* radius = null)
{
	foreach (&s : out.shapes)
	{
		if (try r = rect_in(&s.shape, c, radius)) return r;
	}
	return NO_SUCH_RECT~;
}

fn Rect? rect_in(Shape* s, Color32 c, CornerRadius* radius)
{
	switch (s.kind)
	{
		case VEC:
			foreach (&x : s.vec) if (try r = rect_in(x, c, radius)) return r;
		case RECT:
			if (s.rect.fill == c)
			{
				if (radius) *radius = s.rect.corner_radius;
				return s.rect.rect;
			}
		default: break;
	}
	return NO_SUCH_RECT~;
}

<* The state of `menu_widgets_frame`. *>
struct MenuWidgetsTest
{
	bool open_menus;   // open the palette and the radial menu in the first frame
	usz segment;
	RadialMenuItem[3] pie;
	PaletteCommand[3] commands;
}

<* Open the palette and the pie in the first frame; the middle segment selected. *>
fn void MenuWidgetsTest.init(&self)
{
	*self = { .open_menus = true, .segment = 1 };
	self.pie = { radial_menu_item::new("Cut"), radial_menu_item::new("Copy"), radial_menu_item::new("Paste") };
	self.commands = { palette_command::new("Open file"), palette_command::new("Save file"), palette_command::new("Close") };
}

<* One frame of all five menu widgets, the palette and the pie open. *>
fn void menu_widgets_frame(Context* ctx, void* user)
{
	MenuWidgetsTest* t = user;
	CommandPalette palette = command_palette::new(id::new("styled_palette"));
	RadialMenu pie = radial_menu::new(id::new("styled_pie"));
	if (t.open_menus)
	{
		palette.open(ctx);
		pie.open_at(ctx, { 600, 400 });
		t.open_menus = false;
	}
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		MenuWidgetsTest* t = user;
		// A narrow toolbar, so that the overflow button shows.
		ui.allocate_ui({ 90, 30 }, fn (Ui* ui, void* user) {
			toolbar::new().id_salt("styled").show(ui, fn (ToolbarUi* tb, void* user) {
				tb.button("One");
				tb.button("Two");
				tb.button("Three");
				tb.button("Four");
			});
		});
		grid_menu::new("").columns(2).grid_ui(ui, fn (GridMenuUi* m, void* user) {
			m.add_section(grid_menu_section::new("Shapes").description("Boxes and circles"), fn (Ui* ui, void* user) {
				ui.button("Rectangle");
			});
			m.section("Text", fn (Ui* ui, void* user) { ui.button("Heading"); });
		});
		ui.segmented_control(&t.segment, { "Day", "Week", "Month" });
	}, t);
	palette.show(ctx, &t.commands);
	pie.show(ctx, &t.pie);
}

<* Run `menu_widgets_frame` with `sheet` for 30 frames (past the fade-in of popups and the pie). *>
fn FullOutput run_menu_widgets(Context* ctx, StyleSheet* sheet, MenuWidgetsTest* t)
{
	ctx.set_style_sheet(sheet);
	RawInput raw;
	raw.init(tmem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	raw.pixels_per_point = 1.0f;
	FullOutput out;
	for (int i = 0; i < 30; i++)
	{
		raw.time = (double)i / 60.0;
		out = ctx.run(&raw, &menu_widgets_frame, t);
	}
	return out;
}
