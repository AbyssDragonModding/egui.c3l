<*
 Tests of the widgets port: Style, RichText / WidgetText, atoms, widget styles and the basic widgets
 (ports of the Rust #[test]s of these modules plus headless frames).
*>
module egui_widgets_api_test;
import egui, emath, ecolor, epaint, std::math @norecurse;

<* Runs frames of a Context headlessly. *>
struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
}

fn void Harness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}

fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame(run_ui, user);
}

<* Run `body` in a central panel for one frame. *>
macro void @in_ui(UiFn body, void* user)
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		void*[2] data = { (void*)body, user };
		h.frame(fn (Context* ctx, void* d) {
			void*[2]* data = d;
			panel::central().show(ctx, (UiFn)(*data)[0], (*data)[1]);
		}, &data);
	};
}

// ---------------------------------------------------------------------------
// Style

fn void style_default_exists() @test
{
	Style s = style::default_();
	assert(s.spacing.item_spacing.x > 0);
	assert(s.interaction.tooltip_grace_time == 0.2f);
	assert(s.drag_value_text_style == BUTTON);
	assert(s.url_in_tooltip == false);
	assert(s.visuals.table.striped);
}

<* Rust: `style::interaction::tests::strength`. *>
fn void delayed_highlight_strength() @test
{
	DelayedHighlight highlight = { 0.2f, LINEAR };
	assert(highlight.strength(0.1f, 0.0f) == 0.0f);
	assert(highlight.strength(0.1f, 0.2f) == 0.0f);
	assert(math::abs(highlight.strength(0.1f, 0.25f) - 0.5f) < 1e-5f);
	assert(highlight.strength(0.1f, 0.3f) == 1.0f);
	assert(highlight.strength(0.1f, 10.0f) == 1.0f);
	assert(highlight.strength(0.0f, 0.2f) == 1.0f);
}

fn void visuals_weak_text_color_and_table_defaults() @test
{
	Visuals v = visuals::dark();
	assert(v.weak_text_color().a > 0);
	assert(v.table_stripe_fill() == v.faint_bg_color);
	v.has_weak_text_color = true;
	v.weak_text_color_ = color32::RED;
	assert(v.weak_text_color() == color32::RED);
	assert(visuals::light().dark_mode == false);
}

fn void number_formatter_default_and_custom() @test
{
	@pool()
	{
		NumberFormatter f = number_formatter::default_();
		assert(f.format(1.5, 1, 3) == "1.5");
		NumberFormatter custom = number_formatter::new(fn String(Allocator a, double v, usz min, usz max, void* user) => "x");
		assert(custom.format(1.0, 0, 0) == "x");
	};
}

// ---------------------------------------------------------------------------
// RichText / WidgetText

<* Rust: `widget_text::tests::rich_text_color_override_is_explicit`. *>
fn void rich_text_color_override_is_explicit() @test
{
	Visuals visuals = visuals::default_();
	visuals.has_override_text_color = true;
	visuals.override_text_color = color32::GREEN;
	RichText[3] texts = { rich_text::new("plain"), rich_text::new("strong").strong(), rich_text::new("weak").weak() };
	Color32[3] resolved = { color32::GREEN, visuals.strong_text_color(), visuals.weak_text_color() };
	foreach (i, text : texts)
	{
		assert(@catch(text.color_override()));
		assert(text.get_text_color(&visuals)!! == resolved[i]);
		Color32[3] colors = { color32::RED, color32::TRANSPARENT, color32::PLACEHOLDER };
		foreach (color : colors)
		{
			RichText colored = text.color(color).strong().weak();
			assert(colored.color_override()!! == color);
			assert(colored.get_text_color(&visuals)!! == color);
		}
	}
}

<* Rust: `widget_text::tests::rich_text_color_override_tracks_latest_color`. *>
fn void rich_text_color_override_tracks_latest_color() @test
{
	RichText text = rich_text::new("Hello").color(color32::RED);
	assert(text.color_override()!! == color32::RED);
	text = text.color(color32::BLUE);
	assert(text.color_override()!! == color32::BLUE);
	assert(text.text() == "Hello");
}

fn void widget_text_from_variants() @test
{
	WidgetText a = widget_text::from("plain");
	assert(a.kind == TEXT && a.text() == "plain");
	WidgetText b = widget_text::from(rich_text::new("rich").heading());
	assert(b.kind == RICH_TEXT && b.text() == "rich");
	WidgetText c = a.strong();
	assert(c.kind == RICH_TEXT && c.strong_);
	WidgetText d = rich_text::new("inline"); // RichText converts to WidgetText
	assert(d.text() == "inline" && !d.is_empty());
	assert(widget_text::from("").is_empty());
}

// ---------------------------------------------------------------------------
// Atoms

<* Rust: `atomics::atoms::tests::collect_atoms`. *>
fn void collect_atoms() @test
{
	Atom[2] items = { atom::from("Hello"), atom::from("World") };
	Atoms a = atoms::from_slice(&items);
	assert(a.len == 2);
	Atoms b = atoms::new("Hi");
	assert(b.len == 1);
	@pool()
	{
		assert(a.text()!! == "Hello World");
	};
}

fn void atoms_push_and_extend() @test
{
	Atoms a = atoms::new("b", atom::grow(), rich_text::new("c").weak());
	assert(a.len == 3 && a[1].grow);
	a.push_left(atom::from("a"));
	assert(a[0].kind.text.text() == "a");
	a.extend_left(atoms::new("x", "y"));
	assert(a.len == 6 && a[0].kind.text.text() == "x" && a[2].kind.text.text() == "a");
	assert(a.iter_texts().len == 5);
	assert(!a.any_shrink());
	a.items[0] = a[0].atom_shrink(true);
	assert(a.any_shrink());
	Atoms nested = atoms::new(a, "z");
	assert(nested.len == 7);
}

struct AtomTest
{
	Rect custom;
	Rect button;
	bool has_custom;
}

fn void widget_atom_reports_custom_rect() @test
{
	AtomTest s;
	@in_ui(fn (Ui* ui, void* user) {
		AtomTest* s = user;
		Id id = id::new("my_custom");
		WidgetAtomResponse r = widget_atom::new("A", atom::custom(id, { 10, 12 }), "B").sense(egui::SENSE_CLICK).show(ui);
		s.button = r.response.rect;
		if (try rect = r.rect(id))
		{
			s.custom = rect;
			s.has_custom = true;
		}
	}, &s);
	assert(s.has_custom);
	assert(s.custom.width() == 10 && s.custom.height() == 12, "%s", s.custom);
	assert(s.button.contains_rect(s.custom));
}

// ---------------------------------------------------------------------------
// Widgets

struct ButtonTest
{
	Rect plain;
	Rect shortcut;
	Rect small;
	int clicks;
}

fn void button_layout_and_click() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ButtonTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ButtonTest* s = user;
				Response r = ui.add(&&button::new("Save"));
				s.plain = r.rect;
				if (r.clicked()) s.clicks++;
				s.shortcut = ui.add(&&button::new("Save").shortcut_text("Ctrl+S")).rect;
				s.small = ui.add(&&button::new("Save").small()).rect;
			}, user);
		};
		h.frame(f, &s);
		assert(s.plain.height() >= 18, "%s", s.plain);
		assert(s.shortcut.width() > s.plain.width());
		assert(s.small.height() < s.plain.height(), "%s %s", s.small, s.plain);
		h.click(s.plain.center(), f, &s);
		assert(s.clicks == 1);
	};
}

fn void button_classes() @test
{
	Button b = button::new("x").frame(false).selected(true).small();
	assert(b.has_class(button::CLASS_NO_FRAME) && !b.has_class(button::CLASS_FRAME));
	assert(b.has_class(button::CLASS_SELECTED) && b.has_class(button::CLASS_SMALL));
	b = b.frame(true);
	assert(b.has_class(button::CLASS_FRAME) && !b.has_class(button::CLASS_NO_FRAME));
	Button sel = button::selectable(false, "y");
	assert(sel.has_class(button::CLASS_HIDE_FRAME_WHEN_INACTIVE) && sel.has_class(button::CLASS_FRAME));
	assert(button::new("a", "b").atoms().len == 2);
}

fn void default_button_style_follows_classes() @test
{
	Style style = style::default_();
	String[1] small = { button::CLASS_SMALL };
	StyleArgs args = { &small, INACTIVE, null, &style, null };
	ButtonStyle s = default_style::button_style(&args);
	assert(s.atom_layout.min_size.y == 0);
	assert(s.atom_layout.frame.inner_margin_.top == 0);
	StyleArgs plain = { {}, HOVERED, null, &style, null };
	ButtonStyle p = default_style::button_style(&plain);
	assert(p.atom_layout.min_size.y == style.spacing.interact_size.y);
	assert(p.atom_layout.frame.fill_ == style.visuals.widgets.hovered.weak_bg_fill);
	SeparatorStyle sep = default_style::separator_style(&plain);
	assert(sep.spacing == 6.0f);
}

fn void widgets_can_be_boxed() @test
{
	BoxedWidget w = boxed_widget::new(fn Response(Ui* ui, void* user) => ui.button("boxed"));
	Widget iface = &w;
	assert(iface != null);
}

struct CheckTest
{
	bool checked;
	Rect rect;
	bool changed;
}

fn void checkbox_toggles() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CheckTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CheckTest* s = user;
				Response r = ui.add(&&checkbox::new(&s.checked, "Enable"));
				s.rect = r.rect;
				if (r.changed()) s.changed = true;
			}, user);
		};
		h.frame(f, &s);
		assert(s.rect.height() >= 18 && s.rect.width() > 30, "%s", s.rect);
		h.click(s.rect.center(), f, &s);
		assert(s.checked && s.changed);
	};
}

struct LabelTest
{
	Rect wrapped;
	Rect truncated;
	Rect extended;
	Rect link;
	Rect sep;
	Rect progress;
	Rect radio;
}

fn void label_wrap_modes() @test
{
	LabelTest s;
	@in_ui(fn (Ui* ui, void* user) {
		LabelTest* s = user;
		ui.set_max_width(100);
		String text = "a long text that does not fit in one hundred points of width";
		s.wrapped = ui.add(&&label::new(text).wrap()).rect;
		s.truncated = ui.add(&&label::new(text).truncate()).rect;
		s.extended = ui.add(&&label::new(text).extend()).rect;
		s.link = ui.add(&&hyperlink::from_label_and_url("docs", "https://example.com").open_in_new_tab(true)).rect;
		s.sep = ui.add(&&separator::new().grow(4)).rect;
		s.progress = ui.add(&&progress_bar::new(0.5f).corner_radius(corner_radius::same(2)).show_percentage()).rect;
		bool on = true;
		s.radio = ui.add(&&radio_button::new(on, "choice")).rect;
	}, &s);
	assert(s.wrapped.height() > s.truncated.height(), "%s %s", s.wrapped, s.truncated);
	assert(s.truncated.width() <= 100.5f, "%s", s.truncated);
	assert(s.extended.width() > 100, "%s", s.extended);
	assert(s.link.width() > 0 && s.sep.height() == 6.0f);
	assert(s.progress.height() > 0 && s.radio.height() >= 18);
}

<* Rust: `widgets::image::tests::an_image_that_fails_to_load_takes_only_the_space_of_its_error_message`. *>
fn void an_image_that_fails_to_load_takes_only_the_space_of_its_error_message() @test
{
	LabelTest s;
	@in_ui(fn (Ui* ui, void* user) {
		LabelTest* s = user;
		float available_width = ui.available_width();
		Response response = ui.add(&&image::from_uri("does-not-exist.png").alt_text("alt text").max_width(available_width));
		Vec2 size = response.rect.size();
		assert(size.x < available_width / 2.0f, "%s", size);
		assert(size.y < 2.0f * ui.text_style_height(BODY), "%s", size);
		Vec2 exact_size = vec2::splat(100.0f);
		response = ui.add(&&image::from_uri("does-not-exist.png").fit_to_exact_size(exact_size));
		assert(response.rect.size() == exact_size, "%s", response.rect.size());
	}, &s);
}

fn void image_size_and_fit() @test
{
	ImageSize size = image_size::default_();
	assert(size.calc_size({ 100, 100 }, { 50, 25 }) == (Vec2){ 100, 50 });
	size.fit = image_fit::original(2);
	assert(size.calc_size({ 10, 10 }, { 50, 25 }) == (Vec2){ 100, 50 });
	size.max_size = { 50, 50 };
	assert(size.calc_size({ 10, 10 }, { 50, 25 }) == (Vec2){ 50, 25 });
	assert(image_fit::exact({ 3, 4 }).resolve({ 9, 9 }, { 1, 1 }) == (Vec2){ 3, 4 });
	Image img = image::new(epaint::TEXTURE_DEFAULT, { 16, 8 }).rotate(1.0f, { 0.5f, 0.5f });
	assert(img.size()!! == (Vec2){ 16, 8 } && img.image_options().has_rotation);
	assert(@catch(image::from_uri("a.png").size()));
	assert(image::from_uri("a.png").uri()!! == "a.png");
}

fn void animated_image_helpers() @test
{
	usz index;
	assert(egui::decode_animated_image_uri("file.gif#12", &index)!! == "file.gif" && index == 12);
	assert(@catch(egui::decode_animated_image_uri("file.gif", &index)));
	assert(egui::has_gif_magic_header("GIF89a...."));
	assert(!egui::has_gif_magic_header("PNG"));
	assert(egui::has_webp_header("RIFF\0\0\0\0WEBPVP8 "));
	assert(!egui::has_webp_header("RIFF"));
}

fn void style_ui_editors_run() @test
{
	Style s = style::default_();
	@in_ui(fn (Ui* ui, void* user) {
		Style* s = user;
		s.ui(ui);
		s.spacing.ui(ui);
		s.spacing.scroll.details_ui(ui);
		s.interaction.ui(ui);
		s.hover_highlight.ui(ui);
		s.visuals.ui(ui);
		s.visuals.widgets.ui(ui);
		s.visuals.widgets.inactive.ui(ui);
		s.visuals.selection.ui(ui);
		s.visuals.code.ui(ui);
		s.visuals.ime_composition.ui(ui);
		s.visuals.grid.ui(ui);
		s.visuals.table.ui(ui);
		s.visuals.handle_shape.ui(ui);
		s.scroll_animation.ui(ui);
		s.debug.ui(ui);
		FontTweak tweak = { .scale = 1 };
		egui::font_tweak_ui(ui, &tweak);
		egui::reset_button(ui, &s.animation_time, "Reset");
		egui::global_theme_preference_buttons(ui);
	}, &s);
	assert(s.animation_time > 0);
}

// ---------------------------------------------------------------------------
// C3 extension: `Slider.fill_width` / `desired_width` (the whole widget, value box included, fits the space)

struct FillSliderTest
{
	float value;
	float width;        // `desired_width`; 0: `fill_width` inside a `cell` wide scope
	float cell;
	float font_size;    // 0: the default
	String suffix;
	bool with_text;
	Rect widget;        // the whole widget (rail + value + text)
	Rect rail;          // `response.rect`
	Rect value_rect;    // where the value box went (the widget minus the rail)
}

fn void FillSliderTest.frame(&self, Context* ctx)
{
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		FillSliderTest* t = user;
		if (t.font_size > 0) ui.style.text_styles[TextStyle.BODY.ordinal].size = t.font_size;
		Rect cell = rect::from_min_size(ui.cursor().min, { t.width > 0 ? 800 : t.cell, 40 });
		Ui child = ui.new_child_at(cell, layout::left_to_right(CENTER), "cell");
		Slider s = slider::new(&t.value, 0.0f, 1000.0f).suffix(t.suffix).fixed_decimals(3);
		if (t.with_text) s = s.text("A long slider label");
		s = t.width > 0 ? s.desired_width(t.width) : s.fill_width();
		Response r = child.add(&s);
		t.widget = child.min_rect();
		t.rail = r.rect;
	}, self);
}

fn void slider_fill_width_case(float width, float cell, float font_size, String suffix, bool with_text)
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		FillSliderTest t = { .value = 512.25f, .width = width, .cell = cell, .font_size = font_size, .suffix = suffix, .with_text = with_text };
		ContextFn f = fn (Context* ctx, void* user) { FillSliderTest* t = user; t.frame(ctx); };
		for (int i = 0; i < 3; i++) h.frame(f, &t);
		float want = width > 0 ? width : cell;
		assert(math::abs(t.widget.width() - want) < 0.51f, "the widget is %f wide, asked for %f (rail %s)", t.widget.width(), want, t.rail);
		assert(t.rail.width() >= h.ctx.style.spacing.interact_size.x - 0.01f, "rail %s", t.rail);
		assert(t.rail.min.x <= t.widget.min.x + 0.01f, "the rail comes first: %s in %s", t.rail, t.widget);
		// Stable: a later frame gives the same rects.
		Rect before = t.widget;
		h.frame(f, &t);
		assert(t.widget.min == before.min && t.widget.max == before.max, "stable: %s -> %s", before, t.widget);
	};
}

fn void slider_desired_width_includes_the_value_box() @test
{
	slider_fill_width_case(300, 0, 0, "", false);
	slider_fill_width_case(300, 0, 0, " ms", true);
}

fn void slider_fill_width_fills_the_cell() @test
{
	slider_fill_width_case(0, 260, 0, "", false);
	slider_fill_width_case(0, 420, 0, " units", true);
	// Bigger text: the value box grows and the rail shrinks, the widget stays the cell's width.
	slider_fill_width_case(0, 260, 17, " pt", false);
	slider_fill_width_case(0, 260, 24, " pt", false);
}

fn void slider_fill_width_keeps_a_minimum_rail() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		FillSliderTest t = { .value = 1, .cell = 60, .suffix = " very long suffix" };
		ContextFn f = fn (Context* ctx, void* user) { FillSliderTest* t = user; t.frame(ctx); };
		for (int i = 0; i < 2; i++) h.frame(f, &t);
		assert(math::abs(t.rail.width() - h.ctx.style.spacing.interact_size.x) < 0.01f, "the rail keeps its minimum: %s", t.rail);
		assert(math::is_finite(t.widget.max.x), "finite: %s", t.widget);
	};
}

struct FillWindowTest
{
	float value;
	Rect window;
}

<* The overlay's case: a fill-width slider in a resizable window must not make the window grow frame after frame. *>
fn void slider_fill_width_in_a_resizable_window_keeps_its_size() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.style.text_styles[TextStyle.BODY.ordinal].size = 17;
		FillWindowTest t = { .value = 42 };
		ContextFn f = fn (Context* ctx, void* user) {
			FillWindowTest* t = user;
			InnerResponse? r = window::new("Sliders").resizable(true).default_width(300).show(ctx, fn (Ui* ui, void* user) {
				FillWindowTest* t = user;
				for (int i = 0; i < 3; i++) ui.add(&&slider::new(&t.value, 0.0f, 100.0f).suffix(" %").fill_width());
			}, t);
			if (try r) t.window = r.response.rect;
		};
		h.frame(f, &t);
		h.frame(f, &t);
		Rect first = t.window;
		for (int i = 0; i < 20; i++) h.frame(f, &t);
		assert(math::abs(t.window.width() - first.width()) < 0.01f, "the window keeps its width: %s -> %s", first, t.window);
	};
}
