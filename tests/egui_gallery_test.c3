<*
 Headless tests of the widgets used by the egui demo's Widget Gallery that live outside the
 basic set: selectable values, the toggle switch, image buttons, egui_extras' date picker and
 egui_plot.
*>
module egui_gallery_test @test;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse;

<* Runs frames of a Context with synthetic input (same as tests/egui_test.c3). *>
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
fn void Harness.press(&self, Pos2 p)
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
}
fn void Harness.release(&self)
{
	self.raw.events.push(event::pointer_button(self.pointer, PRIMARY, false, {}));
}

<* Click at `p` over three frames (move, press, release). *>
fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.press(p);
	self.frame(run_ui, user);
	self.release();
	self.frame(run_ui, user);
}

// ---------------------------------------------------------------------------

enum Enum
{
	FIRST,
	SECOND,
	THIRD,
}

struct SelectableTest
{
	Enum value;
	Rect[3] rects;
	bool changed;
}

fn void selectable_value_changes_on_click()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SelectableTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ui.horizontal(fn (Ui* ui, void* user) {
					SelectableTest* s = user;
					Response r0 = ui.selectable_value(&s.value, Enum.FIRST, "First");
					Response r1 = ui.selectable_value(&s.value, Enum.SECOND, "Second");
					Response r2 = ui.selectable_value(&s.value, Enum.THIRD, "Third");
					s.rects = { r0.rect, r1.rect, r2.rect };
					s.changed |= r0.changed() || r1.changed() || r2.changed();
				}, user);
			}, user);
		};
		h.frame(f, &s);
		assert(s.rects[1].min.x > s.rects[0].max.x, "laid out horizontally");
		h.click(s.rects[1].center(), f, &s);
		assert(s.value == SECOND, "value %s", s.value);
		assert(s.changed);
		s.changed = false;
		h.click(s.rects[1].center(), f, &s);   // clicking the selected one changes nothing
		assert(s.value == SECOND && !s.changed);
		h.click(s.rects[2].center(), f, &s);
		assert(s.value == THIRD && s.changed);
	};
}

struct ToggleTest
{
	bool on;
	Rect rect;
	int changes;
	Id id;
	Id check_id;
	bool checked;
}

fn void toggle_switch_flips()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ToggleTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ToggleTest* s = user;
				Response r = ui.add(&&egui::toggle(&s.on));
				s.rect = r.rect;
				if (r.changed()) s.changes++;
			}, user);
		};
		h.frame(f, &s);
		assert(math::abs(s.rect.width() - 2 * s.rect.height()) < 0.01f, "toggle size %s", s.rect);
		h.click(s.rect.center(), f, &s);
		assert(s.on && s.changes == 1);
		h.click(s.rect.center(), f, &s);
		assert(!s.on && s.changes == 2);
	};
}

fn void toggle_switch_ui_method_reports_a_checkbox()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		ToggleTest s;
		s.on = true;
		s.checked = true;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ToggleTest* s = user;
				Response r = ui.toggle(&s.on);
				s.rect = r.rect;
				s.id = r.id;
				s.check_id = ui.checkbox(&s.checked, "reference").id;
			}, user);
		};
		FullOutput out = h.frame(f, &s);
		assert(out.platform_output.has_accesskit_update);
		AccessKitNode* n = out.platform_output.accesskit_update.node(s.id.accesskit_id());
		AccessKitNode* c = out.platform_output.accesskit_update.node(s.check_id.accesskit_id());
		assert(n != null && c != null, "the toggle has an AccessKit node");
		assert(n.role() == c.role(), "a toggle switch is a check box to screen readers");
		assert(n.toggled()!! == c.toggled()!!, "a toggle that is on reads as checked");
		h.click(s.rect.center(), f, &s);
		assert(!s.on, "ui.toggle flips the value");
	};
}

struct ImageButtonTest
{
	TextureHandle tex;
	Rect button;
	Rect text_only;
	Rect image;
	int clicks;
}

fn void button_with_image()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ImageButtonTest s;
		s.tex = h.ctx.load_texture("icon", color_image::filled(tmem, { 64, 64 }, color32::RED));
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ImageButtonTest* s = user;
				Response r = button::image_and_text(image::from_texture(&s.tex), "Click me!").ui(ui);
				s.button = r.rect;
				if (r.clicked()) s.clicks++;
				s.text_only = ui.button("Click me!").rect;
				s.image = ui.add(&&image::from_texture(&s.tex).max_width(32)).rect;
			}, user);
		};
		h.frame(f, &s);
		assert(s.button.width() > s.text_only.width() + 10, "image widens the button: %s vs %s", s.button, s.text_only);
		assert(s.button.height() >= 64, "a texture image keeps its exact size (Rust ImageFit::Exact): %s", s.button);
		assert(math::abs(s.image.width() - 32) < 0.01f && math::abs(s.image.height() - 32) < 0.01f, "image %s", s.image);
		h.click(s.button.center(), f, &s);
		assert(s.clicks == 1);
	};
}

// ---------------------------------------------------------------------------
// egui_extras::DatePickerButton

fn void date_arithmetic()
{
	Date d = date::new(2023, 9, 26);
	assert(d.weekday() == 1, "2023-09-26 is a Tuesday, got %d", d.weekday());
	assert(date::from_days(d.to_days()).eq(d));
	assert(d.add_days(5).eq(date::new(2023, 10, 1)));
	assert(date::new(2024, 1, 31).add_months(1).eq(date::new(2024, 2, 29)));
	assert(date::new(2024, 2, 29).add_years(1).eq(date::new(2025, 2, 28)));
	assert(date::new(2021, 1, 3).iso_week() == 53);
	assert(d.iso_week() == 39);
	assert(d.format(tmem) == "2023-09-26");
}

struct DatePickerTest
{
	Date date;
	Rect button;
	Id id;
	int changes;
}

fn void date_picker_opens_and_saves()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		DatePickerTest s = { .date = date::new(2023, 9, 26) };
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				DatePickerTest* s = user;
				s.id = ui.make_persistent_id("date_picker_button");
				Response r = ui.add(&&egui_extras::date_picker_button::new(&s.date));
				s.button = r.rect;
				if (r.changed()) s.changes++;
			}, user);
		};
		h.frame(f, &s);
		DatePickerButtonState* bs = h.ctx.memory().data.get_or_default(s.id, DatePickerButtonState);
		assert(!bs.picker_visible);

		// Open
		h.click(s.button.center(), f, &s);
		assert(bs.picker_visible, "picker did not open");
		h.frame(f, &s);
		AreaState* area = h.ctx.memory().areas.get(s.id.with("__picker"));
		assert(area != null, "no picker area");
		Rect ar = area.rect();
		assert(ar.width() > 300 && ar.height() > 150, "picker rect %s", ar);
		assert(ar.min.y >= s.button.max.y - 1, "picker opens below the button");

		// Pick another day in the popup (unsaved until Save) ...
		DatePickerPopupState* ps = h.ctx.memory().data.get_or_default(s.id.with("__popup_state"), DatePickerPopupState);
		assert(ps.setup && ps.day == 26);
		ps.day = 27;
		h.frame(f, &s);
		assert(s.date.day == 26, "date changed before Save");

		// ... then Save (bottom right of the popup).
		h.click({ ar.max.x - 40, ar.max.y - 16 }, f, &s);
		assert(s.date.eq(date::new(2023, 9, 27)), "date %d-%d-%d", s.date.year, s.date.month, s.date.day);
		assert(s.changes == 1);
		assert(!bs.picker_visible, "picker still open after Save");

		// Re-open and close by clicking elsewhere: nothing changes.
		h.click(s.button.center(), f, &s);
		assert(bs.picker_visible);
		h.click({ 790, 590 }, f, &s);
		assert(!bs.picker_visible, "picker still open after clicking elsewhere");
		assert(s.date.day == 27 && s.changes == 1);
	};
}

// ---------------------------------------------------------------------------
// egui_plot

struct PlotTest
{
	PlotPoints points;
	PlotTransform transform;
	Rect rect;
}

fn void plot_pans_on_drag()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotTest s;
		s.points = egui_plot::plot_points::from_explicit_callback(fn double(double x, void* u) => math::sin(x), null,
			-math::PI * 2, math::PI * 2, 129);
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotTest* s = user;
				PlotResponse r = egui_plot::plot::new("example_plot").height(200).show(ui, fn (PlotUi* p, void* user) {
					PlotTest* s = user;
					p.line(egui_plot::line::new("sin", s.points));
				}, s);
				s.transform = r.transform;
				s.rect = r.response.rect;
			}, user);
		};
		h.frame(f, &s);
		PlotBounds start = s.transform.bounds();
		// The response covers the plot area; the x axis (min thickness 14) is below it.
		assert(math::abs(s.rect.height() - (200 - 14)) < 0.01f, "plot height %s", s.rect);
		// Auto bounds: the data plus a 5% margin.
		assert(start.min_[0] < -6.28 && start.min_[0] > -7.0 && start.max_[0] > 6.28 && start.max_[0] < 7.0, "x bounds %f..%f", start.min_[0], start.max_[0]);
		assert(start.min_[1] < -1.0 && start.max_[1] > 1.0);

		// Drag right by 100 points: the view moves left.
		Pos2 c = s.transform.frame().center();
		h.move_to(c);
		h.frame(f, &s);
		h.press(c);
		h.frame(f, &s);
		for (int i = 1; i <= 4; i++)
		{
			h.move_to(c + (Vec2){ 25.0f * i, 0 });
			h.frame(f, &s);
		}
		h.release();
		h.frame(f, &s);
		h.frame(f, &s);
		PlotBounds moved = s.transform.bounds();
		double dx = 100.0 * start.width() / s.transform.frame().width();
		assert(math::abs((start.min_[0] - moved.min_[0]) - dx) < dx * 0.05, "panned by %f, expected %f", start.min_[0] - moved.min_[0], dx);
		assert(math::abs(moved.min_[1] - start.min_[1]) < 1e-9, "y must not move");

		// Ctrl+scroll zooms in around the pointer.
		h.move_to(c);
		h.raw.events.push(event::mouse_wheel(POINT, { 0, 100 }, { .command = true }));
		for (int i = 0; i < 60; i++) h.frame(f, &s); // ctrl+scroll zoom is smoothed over several frames (Rust WheelState)
		assert(s.transform.bounds().width() < moved.width() * 0.9, "zoom %f -> %f", moved.width(), s.transform.bounds().width());

		// Double-click resets to the automatic bounds.
		h.click(c, f, &s);
		h.press(c);
		h.frame(f, &s);
		h.release();
		h.frame(f, &s);
		h.frame(f, &s);
		assert(math::abs(s.transform.bounds().min_[0] - start.min_[0]) < 1e-9, "reset %f vs %f", s.transform.bounds().min_[0], start.min_[0]);
	};
}

fn void plot_data_aspect()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		PlotTest s;
		s.points = egui_plot::plot_points::from_explicit_callback(fn double(double x, void* u) => math::sin(x), null,
			-math::PI * 2, math::PI * 2, 129);
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				PlotTest* s = user;
				PlotResponse r = egui_plot::plot::new("example_plot").show_axes(false).height(32).data_aspect(1)
					.show(ui, fn (PlotUi* p, void* user) { p.line(egui_plot::line::new("", ((PlotTest*)user).points)); }, s);
				s.transform = r.transform;
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		double[2] d = s.transform.dvalue_dpos();
		assert(math::abs(d[0] + d[1]) < 1e-6, "one unit on x and y must be the same length: %f %f", d[0], d[1]);
		assert(math::abs(s.transform.frame().height() - 32) < 0.01f);
	};
}

// ---------------------------------------------------------------------------
// Icon glyphs used by the gallery

<* The GitHub icon of the gallery's hyperlinks (U+E624) and the date picker's 📆 must be in the fallback fonts. *>
fn void gallery_icon_glyphs()
{
	FontFile icons = epaint::ttf::parse(epaint::FONT_EMOJI_ICONS)!!;
	assert(icons.glyph_index(0xE624) != 0, "GitHub icon missing from emoji-icon-font");
	FontFile emoji = epaint::ttf::parse(epaint::FONT_NOTO_EMOJI)!!;
	FontFile ubuntu = epaint::ttf::parse(epaint::FONT_UBUNTU_LIGHT)!!;
	assert(emoji.glyph_index(0x1F4C6) != 0 || icons.glyph_index(0x1F4C6) != 0 || ubuntu.glyph_index(0x1F4C6) != 0, "📆 missing");
}
