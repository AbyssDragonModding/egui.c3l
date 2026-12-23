<*
 Headless tests of the egui_extras crate: sizing, strips, tables, the date picker, syntax
 highlighting and the image decoders/loaders. The Rust `#[test]`s of egui_extras are ported here.
*>
module egui_extras_test;
import egui, emath, ecolor, epaint, egui_extras, std::math @norecurse, std::core::mem::allocators;
import egui_extras::syntax_highlighting, egui_extras::image, egui_extras::syntax_highlighting::syntect_theme;
import egui_extras::bmp, egui_extras::tga, egui_extras::gif, egui_extras::jpeg, egui_extras::svg, egui_extras::webp;

<* Runs frames of a Context with synthetic input. *>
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

<* Run one frame with `run_ui` inside a central panel. *>
fn void Harness.panel_frame(&self, UiFn run_ui, void* user)
{
	UiCall call = { run_ui, user };
	self.frame(fn (Context* ctx, void* u) {
		UiCall* c = u;
		panel::central().show(ctx, c.f, c.user);
	}, &call);
}

struct UiCall
{
	UiFn f;
	void* user;
}

fn bool approx(float a, float b, float eps = 0.01f) => math::abs(a - b) <= eps;

fn bool lengths_eq(float[] got, float[] want)
{
	if (got.len != want.len) return false;
	foreach (i, g : got) if (!approx(g, want[i])) return false;
	return true;
}

// ---------------------------------------------------------------------------
// Sizing (Rust: sizing.rs `test_sizing`)

fn void test_sizing() @test
{
	@pool()
	{
		Sizing s = sizing::from({});
		assert(s.to_lengths(50, 0).len == 0);

		s = sizing::from({ size::remainder().at_least(20), size::remainder() });
		assert(lengths_eq(s.to_lengths(50, 0), { 25, 25 }));
		assert(lengths_eq(s.to_lengths(30, 0), { 20, 10 }));
		assert(lengths_eq(s.to_lengths(20, 0), { 20, 0 }));
		assert(lengths_eq(s.to_lengths(10, 0), { 20, 0 }));
		assert(lengths_eq(s.to_lengths(20, 10), { 20, 0 }));
		assert(lengths_eq(s.to_lengths(30, 10), { 20, 0 }));
		assert(lengths_eq(s.to_lengths(40, 10), { 20, 10 }));
		assert(lengths_eq(s.to_lengths(110, 10), { 50, 50 }));

		s = sizing::from({ size::relative(0.5).at_least(10), size::exact(10) });
		assert(lengths_eq(s.to_lengths(50, 0), { 25, 10 }));
		assert(lengths_eq(s.to_lengths(30, 0), { 15, 10 }));
		assert(lengths_eq(s.to_lengths(20, 0), { 10, 10 }));
		assert(lengths_eq(s.to_lengths(10, 0), { 10, 10 }));
	};
}

fn void size_kinds() @test
{
	Size a = size::exact(10);
	assert(a.is_absolute() && a.range().min == 10 && a.range().max == 10);
	Size r = size::relative(0.25).at_most(40);
	assert(r.is_relative() && r.range().max == 40);
	Size m = size::remainder().with_range({ 5, 6 });
	assert(m.is_remainder() && m.range().min == 5);
	m.range_mut().max = 9;
	assert(m.range().max == 9);
}

// ---------------------------------------------------------------------------
// StripLayout (Rust: layout.rs `skip_space_expands_ui_without_consuming_widget_id`)

struct SkipSpaceTest
{
	bool ran;
	bool same_id;
	float bottom;
	float expected_bottom;
}

fn void skip_space_expands_ui_without_consuming_widget_id() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SkipSpaceTest s;
		h.panel_frame(fn (Ui* ui, void* user) {
			SkipSpaceTest* s = user;
			StripLayout layout = strip_layout::new(ui, HORIZONTAL, layout::left_to_right(Align.CENTER), egui::SENSE_HOVER);
			Id next_auto_id = layout.ui.next_auto_id();
			s.expected_bottom = layout.cursor.y + 100.0f;
			layout.skip_space({ 0, 100 });
			s.same_id = layout.ui.next_auto_id() == next_auto_id;
			s.bottom = layout.ui.min_rect().bottom();
			s.ran = true;
		}, &s);
		assert(s.ran && s.same_id);
		assert(approx(s.bottom, s.expected_bottom), "bottom %s != %s", s.bottom, s.expected_bottom);
	};
}

// ---------------------------------------------------------------------------
// StripBuilder

struct StripTest
{
	Rect[4] cells;
	sz n;
	Rect avail;
}

fn void strip_sizes() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		StripTest s;
		h.panel_frame(fn (Ui* ui, void* user) {
			StripTest* s = user;
			s.avail = ui.available_rect_before_wrap();
			strip_builder::new(ui)
				.size(size::exact(50))
				.size(size::relative(0.5))
				.size(size::remainder())
				.horizontal(fn (Strip* strip, void* user) {
					for (int i = 0; i < 3; i++)
					{
						strip.cell(fn (Ui* ui, void* user) {
							StripTest* s = user;
							s.cells[s.n++] = ui.max_rect();
						}, user);
					}
				}, s);
		}, &s);
		assert(s.n == 3, "cells %s", s.n);
		float spacing = 8;  // item_spacing.x
		float w = s.avail.width();
		assert(approx(s.cells[0].width(), 50, 0.6), "exact %s", s.cells[0].width());
		assert(approx(s.cells[1].width(), w * 0.5f, 0.6), "relative %s of %s", s.cells[1].width(), w);
		assert(approx(s.cells[2].width(), w - 50 - w * 0.5f - 2 * spacing, 1.1), "remainder %s", s.cells[2].width());
		assert(s.cells[1].min.x > s.cells[0].max.x && s.cells[2].min.x > s.cells[1].max.x);
	};
}

fn void strip_nested_vertical() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		StripTest s;
		h.panel_frame(fn (Ui* ui, void* user) {
			strip_builder::new(ui)
				.sizes(size::exact(40), 2)
				.vertical(fn (Strip* strip, void* user) {
					strip.empty();
					strip.strip(fn (StripBuilder b, void* user) {
						b.size(size::exact(30)).size(size::exact(60)).horizontal(fn (Strip* strip, void* user) {
							strip.cell(fn (Ui* ui, void* user) {
								StripTest* s = user;
								s.cells[s.n++] = ui.max_rect();
							}, user);
							strip.cell(fn (Ui* ui, void* user) {
								StripTest* s = user;
								s.cells[s.n++] = ui.max_rect();
							}, user);
						}, user);
					}, user);
				}, user);
		}, &s);
		assert(s.n == 2);
		assert(approx(s.cells[0].width(), 30, 0.6) && approx(s.cells[1].width(), 60, 0.6));
		assert(approx(s.cells[0].height(), 40, 0.6));
		assert(s.cells[0].min.y > 40, "second row of the vertical strip");
	};
}

// ---------------------------------------------------------------------------
// Tables

struct TableTest
{
	Rect[3] header_cells;
	Rect[3] cells;
	int rows_shown;
	sz min_row;
	sz max_row;
	bool scroll_to;
	sz scroll_row;
	float drag_x;
	Rect table_rect;
}

fn void table_build(Ui* ui, void* user)
{
	TableTest* s = user;
	s.rows_shown = 0;
	s.min_row = sz::max;
	s.max_row = 0;
	TableBuilder b = table_builder::new(ui)
		.striped(true)
		.resizable(true)
		.max_scroll_height(200)
		.column(column::exact(100))
		.column(column::initial(80).at_least(40).resizable(true))
		.column(column::remainder());
	if (s.scroll_to) b = b.scroll_to_row(s.scroll_row, &&Align.MIN).animate_scrolling(false);
	b.header(20, fn (TableRow* row, void* user) {
		TableTest* s = user;
		for (int i = 0; i < 3; i++)
		{
			// `CellOutput.rect` is the rect used by the contents (as in Rust); record the cell's max rect.
			CellOutput c = row.col(fn (Ui* ui, void* user) { *(Rect*)user = ui.max_rect(); ui.label("H"); }, &s.header_cells[i]);
			assert(c.rect.width() > 0 && c.rect.width() < s.header_cells[i].width() + 0.5f);
		}
	}, s).body(fn (TableBody* body, void* user) {
		body.rows(18, 1000, fn (TableRow* row, void* user) {
			TableTest* s = user;
			s.rows_shown++;
			s.min_row = math::min(s.min_row, row.index());
			s.max_row = math::max(s.max_row, row.index());
			for (int i = 0; i < 3; i++)
			{
				Rect r;
				row.col(fn (Ui* ui, void* user) { *(Rect*)user = ui.max_rect(); ui.label("x"); }, &r);
				if (row.index() == s.min_row) s.cells[i] = r;
			}
		}, user);
	}, s);
}

fn void table_columns_and_virtual_rows() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TableTest s;
		for (int i = 0; i < 3; i++) h.panel_frame(&table_build, &s);
		assert(s.rows_shown > 0 && s.rows_shown < 20, "only visible rows are shown: %s", s.rows_shown);
		assert(s.min_row == 0);
		assert(approx(s.header_cells[0].width(), 100, 1), "exact %s", s.header_cells[0].width());
		assert(approx(s.header_cells[1].width(), 80, 1), "initial %s", s.header_cells[1].width());
		assert(s.header_cells[2].width() > 100, "remainder %s", s.header_cells[2].width());
		assert(approx(s.cells[0].width(), s.header_cells[0].width(), 0.5));
		assert(s.cells[0].min.y > s.header_cells[0].max.y - 0.5f);
		assert(s.header_cells[1].min.x > s.header_cells[0].max.x);
	};
}

fn void table_scroll_to_row() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TableTest s = { .scroll_to = true, .scroll_row = 500 };
		h.panel_frame(&table_build, &s);
		s.scroll_to = false;
		for (int i = 0; i < 4; i++) h.panel_frame(&table_build, &s);
		assert(s.min_row >= 490 && s.min_row <= 500, "first visible row %s", s.min_row);
		assert(s.rows_shown < 20, "rows shown %s", s.rows_shown);
	};
}

fn void table_column_resize_drag() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TableTest s;
		for (int i = 0; i < 3; i++) h.panel_frame(&table_build, &s);
		float before = s.header_cells[1].width();
		// The resize handle sits in the spacing right of column 1.
		float x = (s.header_cells[1].max.x + s.header_cells[2].min.x) * 0.5f;
		Pos2 p = { x, s.header_cells[1].center().y };
		h.move_to(p);
		h.panel_frame(&table_build, &s);
		h.press(p);
		h.panel_frame(&table_build, &s);
		for (int i = 1; i <= 5; i++)
		{
			h.move_to({ x + 10.0f * i, p.y });
			h.panel_frame(&table_build, &s);
		}
		h.release();
		h.panel_frame(&table_build, &s);
		h.panel_frame(&table_build, &s);
		float after = s.header_cells[1].width();
		assert(after > before + 30, "column resized from %s to %s", before, after);
		// The exact column does not change.
		assert(approx(s.header_cells[0].width(), 100, 1));
	};
}

struct HeteroTest
{
	int shown;
	sz max_row;
	float[] heights;
	Rect first;
}

fn void table_heterogeneous_rows() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		float[500] heights;
		foreach (i, &v : heights) *v = i % 2 == 0 ? 10.0f : 30.0f;
		HeteroTest s = { .heights = &heights };
		for (int f = 0; f < 2; f++)
		{
			s.shown = 0;
			h.panel_frame(fn (Ui* ui, void* user) {
				table_builder::new(ui).max_scroll_height(150).column(column::remainder())
					.body(fn (TableBody* body, void* user) {
						HeteroTest* s = user;
						body.heterogeneous_rows(s.heights, fn (TableRow* row, void* user) {
							HeteroTest* s = user;
							s.shown++;
							s.max_row = row.index();
							Rect r;
							row.col(fn (Ui* ui, void* user) { *(Rect*)user = ui.max_rect(); }, &r);
							if (row.index() == 1) s.first = r;
						}, user);
					}, user);
			}, &s);
		}
		assert(s.shown > 3 && s.shown < 30, "visible rows %s", s.shown);
		assert(approx(s.first.height(), 30, 0.6), "row 1 inner height %s", s.first.height());
	};
}

// ---------------------------------------------------------------------------
// Date picker

fn void date_strftime() @test
{
	@pool()
	{
		Date d = date::new(2024, 3, 5);
		assert(d.strftime(tmem, "%Y-%m-%d") == "2024-03-05");
		assert(d.strftime(tmem, "%d.%m.%y") == "05.03.24");
		assert(d.strftime(tmem, "%A %-d %B %Y") == "Tuesday 5 March 2024", "%s", d.strftime(tmem, "%A %-d %B %Y"));
		assert(d.strftime(tmem, "%a %b %e %j %%") == "Tue Mar  5 065 %");
		assert(d.strftime(tmem, "%F") == "2024-03-05");
	};
}

struct DateButtonTest
{
	Date date;
	Rect rect;
	int frames;
}

fn void date_picker_button_options() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		DateButtonTest s = { .date = date::new(2023, 12, 31) };
		h.panel_frame(fn (Ui* ui, void* user) {
			DateButtonTest* s = user;
			DatePickerButton b = date_picker_button::new(&s.date)
				.id_salt("dp")
				.format("%d %B %Y")
				.combo_boxes(true)
				.arrows(false)
				.calendar(true)
				.calendar_week(false)
				.show_icon(false)
				.highlight_weekends(false)
				.start_end_years(2000, 2030)
				.reverse_years(true)
				.year_scroll_to(2010);
			assert(b.format_ == "%d %B %Y");
			assert(b.reverse_years_ && b.has_year_scroll_to && b.year_scroll_to_ == 2010);
			s.rect = ui.add(&b).rect;
		}, &s);
		assert(s.rect.width() > 40, "button width %s", s.rect.width());
		// Open the popup and run a few frames with the reversed year list and year scroll.
		h.move_to(s.rect.center());
		h.panel_frame(fn (Ui* ui, void* user) {
			DateButtonTest* s = user;
			s.rect = ui.add(&&date_picker_button::new(&s.date).id_salt("dp").reverse_years(true).year_scroll_to(2010)).rect;
		}, &s);
		h.press(s.rect.center());
		h.panel_frame(fn (Ui* ui, void* user) {
			DateButtonTest* s = user;
			s.rect = ui.add(&&date_picker_button::new(&s.date).id_salt("dp").reverse_years(true).year_scroll_to(2010)).rect;
		}, &s);
		h.release();
		for (int i = 0; i < 3; i++)
		{
			h.panel_frame(fn (Ui* ui, void* user) {
				DateButtonTest* s = user;
				s.rect = ui.add(&&date_picker_button::new(&s.date).id_salt("dp").reverse_years(true).year_scroll_to(2010)).rect;
			}, &s);
		}
		assert(s.date.eq(date::new(2023, 12, 31)), "date unchanged without Save");
	};
}

// ---------------------------------------------------------------------------
// Syntax highlighting (Rust: syntax_highlighting.rs tests)

<* The format of the section that starts at `token` (and, if `exact`, ends with it). *>
fn TextFormat*? section_format(LayoutJob* job, String text, String token, bool exact)
{
	sz start = text.index_of(token)!!;
	foreach (&s : job.sections)
	{
		if ((sz)s.byte_range.start != start) continue;
		if (exact && (sz)s.byte_range.end != start + token.len) continue;
		return &s.format;
	}
	return NOT_FOUND~;
}

faultdef NOT_FOUND;

<* The token type of the section that spans exactly `token`, the first time it occurs in `text`. *>
fn TokenType? token_type_of(String text, String language, String token)
{
	CodeTheme theme = code_theme::dark(12);
	LayoutJob job = syntax_highlighting::highlight_impl(tmem, &theme, text, language)!!;
	TextFormat* f = section_format(&job, text, token, true)!;
	foreach (tt : TokenType::values)
	{
		if (*theme.format(tt) == *f) return tt;
	}
	return NOT_FOUND~;
}

fn void json() @test
{
	@pool()
	{
		CodeTheme theme = code_theme::dark(12);
		String text = `{"on": true, "off": null}`;
		LayoutJob job = syntax_highlighting::highlight_impl(tmem, &theme, text, "json")!!;
		assert(*section_format(&job, text, `"on"`, false)!! == *theme.format(STRING_LITERAL));
		assert(*section_format(&job, text, "true", false)!! == *theme.format(KEYWORD));
		assert(*section_format(&job, text, "null", false)!! == *theme.format(KEYWORD));
	};
}

fn void sql() @test
{
	@pool()
	{
		CodeTheme theme = code_theme::dark(12);
		String text = "SELECT order_id FROM t where name = 'bob' -- done";
		LayoutJob job = syntax_highlighting::highlight_impl(tmem, &theme, text, "sql")!!;
		assert(*section_format(&job, text, "SELECT", true)!! == *theme.format(KEYWORD));
		assert(*section_format(&job, text, "where", true)!! == *theme.format(KEYWORD));
		assert(*section_format(&job, text, "order_id", true)!! == *theme.format(LITERAL));
		assert(*section_format(&job, text, "'bob'", true)!! == *theme.format(STRING_LITERAL));
		assert(*section_format(&job, text, "-- done", true)!! == *theme.format(COMMENT));
	};
}

fn void escaped_quotes_stay_inside_the_string() @test
{
	@pool()
	{
		String text = `let s = "say \"hi\""; done()`;
		assert(token_type_of(text, "rust", `"say \"hi\""`)!! == STRING_LITERAL);
		assert(token_type_of(text, "rust", "done")!! == FUNCTION);
	};
}

fn void rust_lifetimes_are_not_strings() @test
{
	@pool()
	{
		assert(token_type_of("fn f<'a>(x: &'a str) {}", "rust", "str")!! == LITERAL);
	};
}

fn void block_comments() @test
{
	@pool()
	{
		String text = "a /* one\ntwo */ b";
		assert(token_type_of(text, "cpp", "/* one\ntwo */")!! == COMMENT);
		assert(token_type_of(text, "cpp", "b")!! == LITERAL);
	};
}

fn void python_strings() @test
{
	@pool()
	{
		String text = `x = 'it' + """doc "quoted" """`;
		assert(token_type_of(text, "py", "'it'")!! == STRING_LITERAL);
		assert(token_type_of(text, "py", `"""doc "quoted" """`)!! == STRING_LITERAL);
	};
}

fn void javascript() @test
{
	@pool()
	{
		String text = "const s = `x ${y}`; console.log(s)";
		assert(token_type_of(text, "ts", "const")!! == KEYWORD);
		assert(token_type_of(text, "ts", "`x ${y}`")!! == STRING_LITERAL);
		assert(token_type_of(text, "ts", "log")!! == FUNCTION);
	};
}

fn void shell() @test
{
	@pool()
	{
		String text = "if true; then echo 'hi'; fi # done";
		assert(token_type_of(text, "bash", "then")!! == KEYWORD);
		assert(token_type_of(text, "bash", "'hi'")!! == STRING_LITERAL);
		assert(token_type_of(text, "bash", "# done")!! == COMMENT);
	};
}

fn void format_mut_changes_the_output() @test
{
	@pool()
	{
		CodeTheme theme = code_theme::dark(12);
		theme.format_mut(KEYWORD).color = color32::RED;
		LayoutJob job = syntax_highlighting::highlight_impl(tmem, &theme, "fn", "rust")!!;
		assert(job.sections[0].format.color == color32::RED);
	};
}

fn void unsupported_language_and_code_view() @test
{
	@pool()
	{
		CodeTheme theme = code_theme::light(12);
		assert(!theme.is_dark());
		assert(@catch(syntax_highlighting::highlight_impl(tmem, &theme, "x", "brainfuck")) == syntax_highlighting::UNSUPPORTED_LANGUAGE);
		Harness h;
		h.init();
		defer h.free();
		Rect r;
		h.panel_frame(fn (Ui* ui, void* user) {
			CodeTheme theme = code_theme::from_style(&ui.style);
			Response resp = syntax_highlighting::code_view_ui(ui, &theme, "fn main() {\n    let x = 1; // one\n}", "rs");
			*(Rect*)user = resp.rect;
			// An unknown language falls back to plain text.
			LayoutJob job = syntax_highlighting::highlight(ui.ctx, &ui.style, &theme, "plain", "unknown-lang");
			assert(job.sections.len() == 1);
		}, &r);
		assert(r.height() > 30 && r.width() > 50, "code view %s", r);
	};
}

// ---------------------------------------------------------------------------
// Images: tiny files written by Pillow (see the generator in the egui_extras port notes)

const char[*] BMP24 = { 0x42, 0x4d, 0x4e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x00, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00 };
const char[*] BMP32 = { 0x42, 0x4d, 0x4e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x00, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00, 0x40, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0xff, 0xff, 0x00, 0xff, 0x00, 0x80, 0xff, 0x00, 0x00, 0x00 };
const char[*] BMP8 = { 0x42, 0x4d, 0xc6, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xbe, 0x03, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0xe2, 0x00, 0x00, 0x00, 0xe2, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x33, 0x00, 0x00, 0x00, 0x66, 0x00, 0x00, 0x00, 0x99, 0x00, 0x00, 0x00, 0xcc, 0x00, 0x00, 0x00, 0xff, 0x00, 0x00, 0x33, 0x00, 0x00, 0x00, 0x33, 0x33, 0x00, 0x00, 0x33, 0x66, 0x00, 0x00, 0x33, 0x99, 0x00, 0x00, 0x33, 0xcc, 0x00, 0x00, 0x33, 0xff, 0x00, 0x00, 0x66, 0x00, 0x00, 0x00, 0x66, 0x33, 0x00, 0x00, 0x66, 0x66, 0x00, 0x00, 0x66, 0x99, 0x00, 0x00, 0x66, 0xcc, 0x00, 0x00, 0x66, 0xff, 0x00, 0x00, 0x99, 0x00, 0x00, 0x00, 0x99, 0x33, 0x00, 0x00, 0x99, 0x66, 0x00, 0x00, 0x99, 0x99, 0x00, 0x00, 0x99, 0xcc, 0x00, 0x00, 0x99, 0xff, 0x00, 0x00, 0xcc, 0x00, 0x00, 0x00, 0xcc, 0x33, 0x00, 0x00, 0xcc, 0x66, 0x00, 0x00, 0xcc, 0x99, 0x00, 0x00, 0xcc, 0xcc, 0x00, 0x00, 0xcc, 0xff, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0xff, 0x33, 0x00, 0x00, 0xff, 0x66, 0x00, 0x00, 0xff, 0x99, 0x00, 0x00, 0xff, 0xcc, 0x00, 0x00, 0xff, 0xff, 0x00, 0x33, 0x00, 0x00, 0x00, 0x33, 0x00, 0x33, 0x00, 0x33, 0x00, 0x66, 0x00, 0x33, 0x00, 0x99, 0x00, 0x33, 0x00, 0xcc, 0x00, 0x33, 0x00, 0xff, 0x00, 0x33, 0x33, 0x00, 0x00, 0x33, 0x33, 0x33, 0x00, 0x33, 0x33, 0x66, 0x00, 0x33, 0x33, 0x99, 0x00, 0x33, 0x33, 0xcc, 0x00, 0x33, 0x33, 0xff, 0x00, 0x33, 0x66, 0x00, 0x00, 0x33, 0x66, 0x33, 0x00, 0x33, 0x66, 0x66, 0x00, 0x33, 0x66, 0x99, 0x00, 0x33, 0x66, 0xcc, 0x00, 0x33, 0x66, 0xff, 0x00, 0x33, 0x99, 0x00, 0x00, 0x33, 0x99, 0x33, 0x00, 0x33, 0x99, 0x66, 0x00, 0x33, 0x99, 0x99, 0x00, 0x33, 0x99, 0xcc, 0x00, 0x33, 0x99, 0xff, 0x00, 0x33, 0xcc, 0x00, 0x00, 0x33, 0xcc, 0x33, 0x00, 0x33, 0xcc, 0x66, 0x00, 0x33, 0xcc, 0x99, 0x00, 0x33, 0xcc, 0xcc, 0x00, 0x33, 0xcc, 0xff, 0x00, 0x33, 0xff, 0x00, 0x00, 0x33, 0xff, 0x33, 0x00, 0x33, 0xff, 0x66, 0x00, 0x33, 0xff, 0x99, 0x00, 0x33, 0xff, 0xcc, 0x00, 0x33, 0xff, 0xff, 0x00, 0x66, 0x00, 0x00, 0x00, 0x66, 0x00, 0x33, 0x00, 0x66, 0x00, 0x66, 0x00, 0x66, 0x00, 0x99, 0x00, 0x66, 0x00, 0xcc, 0x00, 0x66, 0x00, 0xff, 0x00, 0x66, 0x33, 0x00, 0x00, 0x66, 0x33, 0x33, 0x00, 0x66, 0x33, 0x66, 0x00, 0x66, 0x33, 0x99, 0x00, 0x66, 0x33, 0xcc, 0x00, 0x66, 0x33, 0xff, 0x00, 0x66, 0x66, 0x00, 0x00, 0x66, 0x66, 0x33, 0x00, 0x66, 0x66, 0x66, 0x00, 0x66, 0x66, 0x99, 0x00, 0x66, 0x66, 0xcc, 0x00, 0x66, 0x66, 0xff, 0x00, 0x66, 0x99, 0x00, 0x00, 0x66, 0x99, 0x33, 0x00, 0x66, 0x99, 0x66, 0x00, 0x66, 0x99, 0x99, 0x00, 0x66, 0x99, 0xcc, 0x00, 0x66, 0x99, 0xff, 0x00, 0x66, 0xcc, 0x00, 0x00, 0x66, 0xcc, 0x33, 0x00, 0x66, 0xcc, 0x66, 0x00, 0x66, 0xcc, 0x99, 0x00, 0x66, 0xcc, 0xcc, 0x00, 0x66, 0xcc, 0xff, 0x00, 0x66, 0xff, 0x00, 0x00, 0x66, 0xff, 0x33, 0x00, 0x66, 0xff, 0x66, 0x00, 0x66, 0xff, 0x99, 0x00, 0x66, 0xff, 0xcc, 0x00, 0x66, 0xff, 0xff, 0x00, 0x99, 0x00, 0x00, 0x00, 0x99, 0x00, 0x33, 0x00, 0x99, 0x00, 0x66, 0x00, 0x99, 0x00, 0x99, 0x00, 0x99, 0x00, 0xcc, 0x00, 0x99, 0x00, 0xff, 0x00, 0x99, 0x33, 0x00, 0x00, 0x99, 0x33, 0x33, 0x00, 0x99, 0x33, 0x66, 0x00, 0x99, 0x33, 0x99, 0x00, 0x99, 0x33, 0xcc, 0x00, 0x99, 0x33, 0xff, 0x00, 0x99, 0x66, 0x00, 0x00, 0x99, 0x66, 0x33, 0x00, 0x99, 0x66, 0x66, 0x00, 0x99, 0x66, 0x99, 0x00, 0x99, 0x66, 0xcc, 0x00, 0x99, 0x66, 0xff, 0x00, 0x99, 0x99, 0x00, 0x00, 0x99, 0x99, 0x33, 0x00, 0x99, 0x99, 0x66, 0x00, 0x99, 0x99, 0x99, 0x00, 0x99, 0x99, 0xcc, 0x00, 0x99, 0x99, 0xff, 0x00, 0x99, 0xcc, 0x00, 0x00, 0x99, 0xcc, 0x33, 0x00, 0x99, 0xcc, 0x66, 0x00, 0x99, 0xcc, 0x99, 0x00, 0x99, 0xcc, 0xcc, 0x00, 0x99, 0xcc, 0xff, 0x00, 0x99, 0xff, 0x00, 0x00, 0x99, 0xff, 0x33, 0x00, 0x99, 0xff, 0x66, 0x00, 0x99, 0xff, 0x99, 0x00, 0x99, 0xff, 0xcc, 0x00, 0x99, 0xff, 0xff, 0x00, 0xcc, 0x00, 0x00, 0x00, 0xcc, 0x00, 0x33, 0x00, 0xcc, 0x00, 0x66, 0x00, 0xcc, 0x00, 0x99, 0x00, 0xcc, 0x00, 0xcc, 0x00, 0xcc, 0x00, 0xff, 0x00, 0xcc, 0x33, 0x00, 0x00, 0xcc, 0x33, 0x33, 0x00, 0xcc, 0x33, 0x66, 0x00, 0xcc, 0x33, 0x99, 0x00, 0xcc, 0x33, 0xcc, 0x00, 0xcc, 0x33, 0xff, 0x00, 0xcc, 0x66, 0x00, 0x00, 0xcc, 0x66, 0x33, 0x00, 0xcc, 0x66, 0x66, 0x00, 0xcc, 0x66, 0x99, 0x00, 0xcc, 0x66, 0xcc, 0x00, 0xcc, 0x66, 0xff, 0x00, 0xcc, 0x99, 0x00, 0x00, 0xcc, 0x99, 0x33, 0x00, 0xcc, 0x99, 0x66, 0x00, 0xcc, 0x99, 0x99, 0x00, 0xcc, 0x99, 0xcc, 0x00, 0xcc, 0x99, 0xff, 0x00, 0xcc, 0xcc, 0x00, 0x00, 0xcc, 0xcc, 0x33, 0x00, 0xcc, 0xcc, 0x66, 0x00, 0xcc, 0xcc, 0x99, 0x00, 0xcc, 0xcc, 0xcc, 0x00, 0xcc, 0xcc, 0xff, 0x00, 0xcc, 0xff, 0x00, 0x00, 0xcc, 0xff, 0x33, 0x00, 0xcc, 0xff, 0x66, 0x00, 0xcc, 0xff, 0x99, 0x00, 0xcc, 0xff, 0xcc, 0x00, 0xcc, 0xff, 0xff, 0x00, 0xff, 0x00, 0x00, 0x00, 0xff, 0x00, 0x33, 0x00, 0xff, 0x00, 0x66, 0x00, 0xff, 0x00, 0x99, 0x00, 0xff, 0x00, 0xcc, 0x00, 0xff, 0x00, 0xff, 0x00, 0xff, 0x33, 0x00, 0x00, 0xff, 0x33, 0x33, 0x00, 0xff, 0x33, 0x66, 0x00, 0xff, 0x33, 0x99, 0x00, 0xff, 0x33, 0xcc, 0x00, 0xff, 0x33, 0xff, 0x00, 0xff, 0x66, 0x00, 0x00, 0xff, 0x66, 0x33, 0x00, 0xff, 0x66, 0x66, 0x00, 0xff, 0x66, 0x99, 0x00, 0xff, 0x66, 0xcc, 0x00, 0xff, 0x66, 0xff, 0x00, 0xff, 0x99, 0x00, 0x00, 0xff, 0x99, 0x33, 0x00, 0xff, 0x99, 0x66, 0x00, 0xff, 0x99, 0x99, 0x00, 0xff, 0x99, 0xcc, 0x00, 0xff, 0x99, 0xff, 0x00, 0xff, 0xcc, 0x00, 0x00, 0xff, 0xcc, 0x33, 0x00, 0xff, 0xcc, 0x66, 0x00, 0xff, 0xcc, 0x99, 0x00, 0xff, 0xcc, 0xcc, 0x00, 0xff, 0xcc, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0xff, 0xff, 0x33, 0x00, 0xff, 0xff, 0x66, 0x00, 0xff, 0xff, 0x99, 0x00, 0xff, 0xff, 0xcc, 0x00, 0xff, 0xff, 0xff, 0x00, 0x2d, 0xdc, 0xc3, 0x00, 0x0f, 0x28, 0xbe, 0x00 };
const char[*] BMP1 = { 0x42, 0x4d, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3e, 0x00, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0xc4, 0x0e, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0x00, 0x20, 0x00, 0x00, 0x00, 0x60, 0x00, 0x00, 0x00 };
const char[*] TGA24 = { 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x18, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0x00, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x54, 0x52, 0x55, 0x45, 0x56, 0x49, 0x53, 0x49, 0x4f, 0x4e, 0x2d, 0x58, 0x46, 0x49, 0x4c, 0x45, 0x2e, 0x00 };
const char[*] TGA32_RLE = { 0x00, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x20, 0x08, 0x02, 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00, 0x40, 0xff, 0x00, 0xff, 0xff, 0x02, 0x00, 0x00, 0xff, 0xff, 0x00, 0xff, 0x00, 0x80, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x54, 0x52, 0x55, 0x45, 0x56, 0x49, 0x53, 0x49, 0x4f, 0x4e, 0x2d, 0x58, 0x46, 0x49, 0x4c, 0x45, 0x2e, 0x00 };
const char[*] TGA_GRAY = { 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x08, 0x00, 0xe2, 0xb3, 0x69, 0x4c, 0x96, 0x1d, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x54, 0x52, 0x55, 0x45, 0x56, 0x49, 0x53, 0x49, 0x4f, 0x4e, 0x2d, 0x58, 0x46, 0x49, 0x4c, 0x45, 0x2e, 0x00 };
const char[*] TGA_GRAY_EXPECTED = { 76, 150, 29, 226, 179, 105 };
const char[*] GIF2 = { 0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x03, 0x00, 0x02, 0x00, 0x82, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00, 0xff, 0xff, 0x00, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x21, 0xff, 0x0b, 0x4e, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2e, 0x30, 0x03, 0x01, 0x00, 0x00, 0x00, 0x21, 0xf9, 0x04, 0x04, 0x0a, 0x00, 0x00, 0x00, 0x2c, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x00, 0x08, 0x09, 0x00, 0x01, 0x04, 0x18, 0x20, 0xa0, 0x00, 0x81, 0x80, 0x00, 0x21, 0xf9, 0x04, 0x05, 0x19, 0x00, 0x06, 0x00, 0x2c, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x82, 0xff, 0x00, 0x00, 0x00, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00, 0xff, 0xff, 0x00, 0xff, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x09, 0x00, 0x09, 0x14, 0x10, 0x30, 0x20, 0x00, 0x80, 0x80, 0x00, 0x3b };
const char[*] GIF_BIG = { 0x47, 0x49, 0x46, 0x38, 0x37, 0x61, 0x18, 0x00, 0x10, 0x00, 0x84, 0x00, 0x00, 0x77, 0x6b, 0x90, 0x73, 0x58, 0x90, 0x50, 0x6a, 0x93, 0x4d, 0x58, 0x87, 0x7a, 0x6b, 0x0a, 0x54, 0x6b, 0x08, 0x77, 0x48, 0x90, 0x52, 0x48, 0x93, 0x79, 0x3f, 0x08, 0x51, 0x40, 0x09, 0x20, 0x6f, 0x90, 0x1f, 0x5c, 0x93, 0x1c, 0x72, 0x05, 0x1c, 0x5f, 0x10, 0x21, 0x49, 0xb7, 0x21, 0x48, 0x58, 0x2b, 0x3f, 0x07, 0x09, 0x3f, 0x07, 0x79, 0x24, 0xa2, 0x52, 0x23, 0xa2, 0x77, 0x24, 0x24, 0x50, 0x25, 0x20, 0x77, 0x0c, 0x7e, 0x50, 0x0c, 0x77, 0x67, 0x03, 0x00, 0x2f, 0x24, 0xa1, 0x0e, 0x25, 0xa5, 0x2b, 0x24, 0x21, 0x09, 0x22, 0x1b, 0x22, 0x0c, 0xa0, 0x1c, 0x0b, 0x39, 0x1c, 0x03, 0x00, 0x2c, 0x00, 0x00, 0x00, 0x00, 0x18, 0x00, 0x10, 0x00, 0x40, 0x08, 0xff, 0x00, 0x3f, 0x08, 0x1c, 0x48, 0xf0, 0x03, 0x86, 0x83, 0x08, 0x13, 0x22, 0x8c, 0x10, 0xe1, 0xc1, 0x83, 0x05, 0x0e, 0x1c, 0x40, 0xd8, 0xe0, 0xf0, 0xc0, 0x01, 0x07, 0x09, 0x12, 0x54, 0x30, 0x60, 0x40, 0x82, 0x04, 0x04, 0x08, 0x28, 0x70, 0xd0, 0x30, 0xd2, 0x83, 0x83, 0x07, 0x10, 0x32, 0x6c, 0xc8, 0x50, 0x61, 0xc2, 0x85, 0x96, 0x15, 0x24, 0x50, 0x90, 0x60, 0x01, 0x81, 0xcc, 0x06, 0x27, 0x71, 0x2e, 0x78, 0x80, 0x73, 0x40, 0xcf, 0x07, 0x05, 0x04, 0x0c, 0x20, 0x10, 0x20, 0x00, 0x01, 0x02, 0x00, 0x00, 0x7c, 0xf0, 0xd0, 0x41, 0x83, 0x07, 0xa6, 0x4b, 0x3b, 0xb0, 0xbc, 0x30, 0x01, 0x43, 0x05, 0x0b, 0x32, 0xb1, 0x62, 0xa0, 0x60, 0x21, 0x82, 0x03, 0x0d, 0x1a, 0x1c, 0x6e, 0x80, 0xe0, 0x20, 0x43, 0x86, 0x97, 0x15, 0x12, 0x4c, 0x98, 0x40, 0x93, 0x02, 0x05, 0x9b, 0x12, 0x1a, 0x9e, 0x74, 0xd0, 0x60, 0x01, 0x84, 0x07, 0x73, 0x13, 0x1c, 0x48, 0x30, 0xe0, 0x00, 0x85, 0x00, 0x08, 0x0c, 0x04, 0x96, 0xc0, 0xa0, 0xb0, 0xe1, 0xc3, 0x05, 0x12, 0x2b, 0x4e, 0x7c, 0xb4, 0x31, 0x81, 0x0f, 0x1c, 0x9e, 0x76, 0x98, 0xfc, 0x61, 0x83, 0x87, 0x0b, 0x54, 0xab, 0x56, 0xc0, 0x8c, 0x55, 0xc2, 0x56, 0x91, 0x1e, 0x9c, 0x6a, 0xd8, 0xd0, 0xe1, 0xc3, 0x85, 0x0c, 0x1e, 0x26, 0xb4, 0xc4, 0x40, 0x75, 0xe6, 0x4c, 0x0c, 0x58, 0x23, 0x84, 0xe5, 0x50, 0xd6, 0x43, 0xca, 0x0b, 0x1b, 0xd6, 0xa6, 0x75, 0x39, 0x53, 0xa6, 0xcd, 0xae, 0x0c, 0x19, 0x42, 0x18, 0x4e, 0x3c, 0xa3, 0xf1, 0x04, 0x20, 0x93, 0x83, 0x6c, 0x08, 0xb1, 0x01, 0xde, 0xbb, 0x17, 0xf9, 0xee, 0xad, 0x70, 0xe0, 0x23, 0xc7, 0x90, 0x06, 0x22, 0x2c, 0xc0, 0x89, 0x97, 0xe7, 0xf6, 0xb9, 0x03, 0x0a, 0x84, 0x25, 0x0f, 0xf0, 0xd7, 0xa8, 0x51, 0x06, 0x11, 0x15, 0x28, 0xe0, 0x89, 0xde, 0x81, 0x50, 0xa0, 0x41, 0x05, 0x24, 0x6d, 0x9c, 0xb4, 0xf0, 0x03, 0xf5, 0x0a, 0x1c, 0xd8, 0x1f, 0x20, 0xa0, 0xbf, 0xe2, 0xa4, 0xf3, 0x1d, 0x15, 0x10, 0x00, 0x3b };
const char[*] GIF_BIG_EXPECTED = { 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 28,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 103,3,0, 28,3,0, 9,34,27, 28,11,57, 28,11,57, 34,12,160, 34,12,160, 34,12,160, 28,3,0, 43,36,33, 28,11,57, 80,12,119, 80,12,119, 82,35,162, 82,35,162, 103,3,0, 80,37,32, 80,12,119, 80,12,119, 119,12,126, 121,36,162, 121,36,162, 103,3,0, 119,36,36, 119,36,36, 28,3,0, 28,11,57, 34,12,160, 14,37,165, 28,11,57, 28,11,57, 34,12,160, 28,3,0, 28,11,57, 34,12,160, 47,36,161, 80,37,32, 80,12,119, 82,35,162, 103,3,0, 80,37,32, 119,12,126, 121,36,162, 119,36,36, 119,12,126, 121,36,162, 103,3,0, 119,36,36, 119,12,126, 9,34,27, 28,11,57, 14,37,165, 28,11,57, 14,37,165, 43,36,33, 34,12,160, 28,3,0, 80,12,119, 47,36,161, 28,11,57, 82,35,162, 80,37,32, 82,35,162, 103,3,0, 80,12,119, 82,35,162, 119,36,36, 121,36,162, 119,36,36, 121,36,162, 103,3,0, 119,12,126, 121,36,162, 9,34,27, 14,37,165, 9,34,27, 14,37,165, 28,11,57, 33,73,183, 33,72,88, 43,63,7, 47,36,161, 43,36,33, 47,36,161, 80,37,32, 82,35,162, 80,12,119, 80,37,32, 82,35,162, 80,37,32, 121,36,162, 119,36,36, 121,36,162, 119,12,126, 121,63,8, 121,36,162, 119,36,36, 9,63,7, 14,37,165, 33,72,88, 9,34,27, 33,73,183, 47,36,161, 28,11,57, 43,63,7, 47,36,161, 80,12,119, 43,36,33, 82,35,162, 82,35,162, 80,37,32, 81,64,9, 82,35,162, 80,12,119, 119,36,36, 121,36,162, 121,36,162, 119,36,36, 121,63,8, 121,36,162, 119,12,126, 9,63,7, 33,73,183, 14,37,165, 14,37,165, 33,72,88, 33,72,88, 43,36,33, 43,63,7, 33,73,183, 47,36,161, 47,36,161, 80,12,119, 80,37,32, 80,37,32, 81,64,9, 82,35,162, 82,35,162, 121,36,162, 119,12,126, 119,36,36, 119,36,36, 121,63,8, 121,36,162, 121,36,162, 9,63,7, 9,63,7, 9,63,7, 9,63,7, 9,63,7, 43,63,7, 43,63,7, 43,63,7, 43,63,7, 43,63,7, 43,63,7, 81,64,9, 81,64,9, 81,64,9, 81,64,9, 81,64,9, 81,64,9, 121,63,8, 121,63,8, 121,63,8, 121,63,8, 121,63,8, 121,63,8, 121,63,8, 9,63,7, 9,63,7, 33,72,88, 33,72,88, 31,92,147, 33,73,183, 33,73,183, 43,63,7, 43,36,33, 33,72,88, 33,72,88, 82,72,147, 82,72,147, 33,73,183, 81,64,9, 81,64,9, 80,37,32, 119,72,144, 119,72,144, 121,36,162, 121,36,162, 121,63,8, 121,63,8, 119,36,36, 9,63,7, 33,72,88, 31,92,147, 33,73,183, 28,95,16, 33,72,88, 33,73,183, 43,63,7, 33,72,88, 82,72,147, 33,73,183, 81,64,9, 77,88,135, 82,72,147, 81,64,9, 80,37,32, 82,72,147, 121,36,162, 121,63,8, 119,72,144, 119,72,144, 121,63,8, 119,36,36, 119,72,144, 9,63,7, 33,72,88, 33,73,183, 33,72,88, 33,73,183, 28,95,16, 31,92,147, 43,63,7, 33,72,88, 33,73,183, 33,72,88, 33,73,183, 81,64,9, 82,72,147, 81,64,9, 77,88,135, 82,72,147, 119,36,36, 115,88,144, 121,63,8, 119,72,144, 121,63,8, 119,72,144, 121,36,162, 9,63,7, 31,92,147, 28,95,16, 33,73,183, 33,72,88, 33,73,183, 33,72,88, 28,95,16, 31,92,147, 28,95,16, 33,73,183, 33,72,88, 33,73,183, 77,88,135, 84,107,8, 77,88,135, 84,107,8, 115,88,144, 119,36,36, 115,88,144, 115,88,144, 122,107,10, 115,88,144, 122,107,10, 28,95,16, 33,73,183, 33,72,88, 28,95,16, 33,73,183, 31,92,147, 33,72,88, 28,95,16, 33,73,183, 77,88,135, 28,95,16, 33,73,183, 77,88,135, 33,72,88, 84,107,8, 80,106,147, 77,88,135, 122,107,10, 115,88,144, 115,88,144, 122,107,10, 122,107,10, 119,107,144, 119,107,144, 28,114,5, 33,73,183, 33,73,183, 32,111,144, 32,111,144, 33,72,88, 28,95,16, 28,114,5, 33,73,183, 33,73,183, 80,106,147, 77,88,135, 33,72,88, 84,107,8, 84,107,8, 80,106,147, 80,106,147, 119,107,144, 119,107,144, 122,107,10, 122,107,10, 122,107,10, 119,107,144, 119,107,144, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 28,114,5, 84,107,8, 84,107,8, 84,107,8, 84,107,8, 84,107,8, 84,107,8, 84,107,8, 84,107,8, 122,107,10, 122,107,10, 122,107,10, 122,107,10, 122,107,10, 122,107,10, 28,114,5, 28,114,5, 33,72,88, 32,111,144, 32,111,144, 32,111,144, 33,73,183, 28,114,5, 28,114,5, 33,72,88, 77,88,135, 80,106,147, 80,106,147, 80,106,147, 84,107,8, 84,107,8, 84,107,8, 119,107,144, 119,107,144, 119,107,144, 119,107,144, 122,107,10, 122,107,10, 122,107,10 };

const char[3][6] PX = { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 }, { 255, 255, 0 }, { 0, 255, 255 }, { 255, 0, 255 } };
const char[6] PXA = { 255, 128, 0, 255, 64, 255 };

fn void check_rgb(char[] rgba, sz[2] size, bool reversed = false, char[] alpha = {})
{
	assert(size[0] == 3 && size[1] == 2, "size %s", size);
	for (sz i = 0; i < 6; i++)
	{
		char[3] want = PX[reversed ? 5 - i : i];
		assert(rgba[i * 4] == want[0] && rgba[i * 4 + 1] == want[1] && rgba[i * 4 + 2] == want[2],
			"pixel %s: %s %s %s", i, rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]);
		char a = alpha.len ? alpha[i] : 255;
		assert(rgba[i * 4 + 3] == a, "alpha %s: %s", i, rgba[i * 4 + 3]);
	}
}

fn void bmp_decoding() @test
{
	@pool()
	{
		sz[2] size;
		assert(bmp::is_bmp(&BMP24));
		check_rgb(bmp::decode_rgba(tmem, &BMP24, &size)!!, size);
		// 32-bit BI_RGB: the fourth byte is not alpha.
		check_rgb(bmp::decode_rgba(tmem, &BMP32, &size)!!, size);
		check_rgb(bmp::decode_rgba(tmem, &BMP8, &size)!!, size);
		char[] mono = bmp::decode_rgba(tmem, &BMP1, &size)!!;
		char[6] want = { 0, 255, 255, 0, 0, 255 };
		foreach (i, v : want) assert(mono[i * 4] == v && mono[i * 4 + 1] == v && mono[i * 4 + 3] == 255, "mono %s", i);
		ColorImage img = bmp::decode(tmem, &BMP24)!!;
		assert(img.size[0] == 3 && img.pixels[0] == color32::from_rgb(255, 0, 0));
		assert(@catch(bmp::decode_rgba(tmem, BMP24[:20], &size)) == bmp::INVALID_BMP);
		assert(@catch(bmp::decode_rgba(tmem, BMP24[:60], &size)) == bmp::INVALID_BMP);
	};
}

fn void bmp_rle8() @test
{
	@pool()
	{
		// A hand-written 4x2 RLE8 BMP: palette of 2 colors; bottom row = 3 x red + 1 green (absolute run is
		// not used), top row = delta-skipped pixel then 1 green.
		char[] file = {
			'B', 'M', 0, 0, 0, 0, 0, 0, 0, 0, 62, 0, 0, 0,
			40, 0, 0, 0, 4, 0, 0, 0, 2, 0, 0, 0, 1, 0, 8, 0, 1, 0, 0, 0, 0, 0, 0, 0,
			0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0,
			0, 0, 255, 0,   0, 255, 0, 0,        // palette: red, green
			3, 0, 1, 1, 0, 0,                    // 3 x red, 1 x green, end of line
			0, 2, 2, 0, 2, 1, 0, 1               // delta (2, 0), 2 x green, end of bitmap
		};
		sz[2] size;
		char[] rgba = bmp::decode_rgba(tmem, file, &size)!!;
		assert(size[0] == 4 && size[1] == 2);
		// Bottom row (row 1 in the output).
		assert(rgba[16] == 255 && rgba[17] == 0, "red");
		assert(rgba[28] == 0 && rgba[29] == 255, "green");
		// Top row: two untouched (transparent) pixels, then green.
		assert(rgba[3] == 0 && rgba[8 + 1] == 255 && rgba[12 + 1] == 255);
	};
}

fn void tga_decoding() @test
{
	@pool()
	{
		sz[2] size;
		assert(tga::is_tga(&TGA24));
		check_rgb(tga::decode_rgba(tmem, &TGA24, &size)!!, size);
		check_rgb(tga::decode_rgba(tmem, &TGA32_RLE, &size)!!, size, alpha: &PXA);
		char[] gray = tga::decode_rgba(tmem, &TGA_GRAY, &size)!!;
		foreach (i, v : TGA_GRAY_EXPECTED) assert(gray[i * 4] == v && gray[i * 4 + 2] == v && gray[i * 4 + 3] == 255);
		assert(@catch(tga::decode_rgba(tmem, TGA24[:30], &size)) == tga::INVALID_TGA);
		assert(!tga::is_tga(&BMP24));
	};
}

fn void gif_decoding() @test
{
	@pool()
	{
		assert(gif::is_gif(&GIF2) && !gif::is_gif(&BMP24));
		sz[2] size;
		GifFrame[] frames = gif::decode_frames(tmem, &GIF2, &size)!!;
		assert(frames.len == 2, "frames %s", frames.len);
		check_rgb(frames[0].rgba, size);
		check_rgb(frames[1].rgba, size, reversed: true);
		assert(frames[0].delay_ms == 100 && frames[1].delay_ms == 250);
		// Interlaced, 32 colors, larger codes.
		frames = gif::decode_frames(tmem, &GIF_BIG, &size)!!;
		assert(size[0] == 24 && size[1] == 16);
		for (sz i = 0; i < 24 * 16; i++)
		{
			assert(frames[0].rgba[i * 4] == GIF_BIG_EXPECTED[i * 3] && frames[0].rgba[i * 4 + 1] == GIF_BIG_EXPECTED[i * 3 + 1]
				&& frames[0].rgba[i * 4 + 2] == GIF_BIG_EXPECTED[i * 3 + 2], "big pixel %s", i);
		}
		ColorImage second = gif::decode(tmem, &GIF2, 3)!!;  // wraps to frame 1
		assert(second.pixels[0] == color32::from_rgb(255, 0, 255));
		assert(@catch(gif::decode_frames(tmem, GIF2[:10], &size)) == gif::INVALID_GIF);
	};
}

fn void image_loaders() @test
{
	@pool()
	{
		assert(image::load_image_bytes(&BMP24)!!.size[0] == 3);
		assert(image::load_image_bytes(&GIF2)!!.pixels[0] == color32::from_rgb(255, 0, 0));
		assert(image::load_image_bytes(&TGA24)!!.size[1] == 2);
		assert(@catch(image::load_image_bytes("not an image")) == egui::IMAGE_NOT_SUPPORTED);

		sz index;
		assert(image::decode_animated_image_uri("file://a.gif#12", &index)!! == "file://a.gif" && index == 12);
		assert(@catch(image::decode_animated_image_uri("file://a.gif", &index)));
		assert(@catch(image::decode_animated_image_uri("file://a.gif#x", &index)));
		assert(image::encode_animated_image_uri(tmem, "bytes://x.gif", 3) == "bytes://x.gif#3");
		assert(image::has_extension("file://X.TGA#2", "tga") && !image::has_extension("file://x.png", "tga"));

		GifLoader gl;
		defer gl.forget_all();
		assert(gl.id() == gif_loader::ID);
		ColorImage f1 = gl.load(tmem, "bytes://anim.gif#1", &GIF2)!!;
		assert(f1.pixels[0] == color32::from_rgb(255, 0, 255));
		ColorImage f0 = gl.load(tmem, "bytes://anim.gif", &GIF2)!!;
		assert(f0.pixels[0] == color32::from_rgb(255, 0, 0));
		assert(gl.byte_size() > 0);
		assert(@catch(gl.load(tmem, "bytes://x.bmp", &BMP24)) == egui::IMAGE_NOT_SUPPORTED);
		gl.forget("bytes://anim.gif#0");
		assert(gl.byte_size() == 0);

		ImageCrateLoader il;
		assert(il.load(tmem, "bytes://x.bmp", &BMP24)!!.size[0] == 3);
		assert(il.load(tmem, "bytes://x.tga", &TGA24)!!.size[0] == 3);
		assert(@catch(il.load(tmem, "bytes://x.bin", &TGA24)) == egui::IMAGE_NOT_SUPPORTED);
		assert(@catch(il.load(tmem, "bytes://x.gif", &GIF2)) == egui::IMAGE_NOT_SUPPORTED);

		FileLoader fl;
		assert(@catch(fl.load(tmem, "http://example.com/x.png")) == egui::IMAGE_NOT_SUPPORTED);
	};
}

fn void loaders_show_gif_in_ui() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		// A GifLoader of the test (registered first, so the global one is skipped as a duplicate id)
		// keeps its cache freeable for the leak check.
		GifLoader gl;
		defer gl.forget_all();
		h.ctx.add_image_loader(&gl);
		egui_extras::install_image_loaders(&h.ctx);
		egui_extras::install_image_loaders(&h.ctx);
		assert(h.ctx.image_loaders.len() == 4 && h.ctx.image_loaders[0].id() == gif_loader::ID);
		Rect r;
		h.panel_frame(fn (Ui* ui, void* user) {
			*(Rect*)user = ui.image_source({ "bytes://anim.gif#1", &GIF2 }).rect;
		}, &r);
		// Rust: uri images grow to the available width (ImageFit::Fraction(1, 1)), keeping the 3:2 aspect.
		assert(r.width() > 3 && approx(r.width() / r.height(), 1.5f), "image rect %s", r);
	};
}

<* `Context.free` releases the caches of the loaders installed on it (with the allocator each was made with). *>
fn void loaders_freed_by_context_free() @test
{
	@pool()
	{
		TrackingAllocator tracker;
		tracker.init(mem);
		defer tracker.free();
		GifLoader gl = gif_loader::new(&tracker);
		WebPLoader wl = webp_loader::new(&tracker);
		SvgLoader sl = svg_loader::new(&tracker);
		FakeFetcher fetcher;
		HttpLoader hl = http_loader::new(&fetcher, &tracker);
		Context ctx;
		ctx.init();
		ctx.add_image_loader(&gl);
		ctx.add_image_loader(&wl);
		ctx.add_image_loader(&sl);
		ctx.add_bytes_loader(&hl);
		(void)gl.load(tmem, "bytes://anim.gif#1", &GIF2)!!;
		(void)wl.load(tmem, "bytes://anim.webp", &WEBP_ANIM)!!;
		(void)sl.load(tmem, "bytes://r.svg", (char[])rect_svg("red"))!!;
		(void)hl.load(tmem, "http://h/x.bmp")!!;
		assert(gl.byte_size() > 0 && wl.byte_size() > 0 && sl.byte_size() > 0 && hl.byte_size() > 0);
		assert(tracker.allocation_count() > 0, "the caches use the loaders' allocator");
		ctx.free();
		assert(tracker.allocation_count() == 0, "%d cache allocations left after Context.free", tracker.allocation_count());
		assert(gl.byte_size() == 0 && wl.byte_size() == 0 && sl.byte_size() == 0 && hl.byte_size() == 0);
		// The loaders stay usable (a global loader may be installed on several contexts).
		(void)gl.load(tmem, "bytes://anim.gif", &GIF2)!!;
		assert(gl.byte_size() > 0);
		gl.free();
		assert(tracker.allocation_count() == 0);
	};
}

fn void http_helpers() @test
{
	@pool()
	{
		HttpUri u = image::split_http_uri("http://localhost:8080/a/b.png")!!;
		assert(u.host == "localhost" && u.port == 8080 && u.path == "/a/b.png");
		u = image::split_http_uri("http://example.com")!!;
		assert(u.host == "example.com" && u.port == 80 && u.path == "/");
		assert(@catch(image::split_http_uri("https://example.com/x")) == image::HTTPS_NOT_SUPPORTED);

		String plain = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\n\r\nabc";
		HttpFile file = image::parse_http_response(plain)!!;
		assert((String)file.bytes == "abc" && file.mime == "image/png");
		String chunked = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n";
		file = image::parse_http_response(chunked)!!;
		assert((String)file.bytes == "abcde");
		assert(@catch(image::parse_http_response("HTTP/1.1 404 Not Found\r\n\r\n")) == image::HTTP_ERROR);
	};
}

<* A fetcher that answers synchronously from memory. *>
struct FakeFetcher (HttpFetcher)
{
	int calls;
}

fn void FakeFetcher.fetch(&self, String uri, HttpFetchCallback on_done, void* user) @dynamic
{
	self.calls++;
	if (uri.ends_with("missing"))
	{
		on_done(null, image::HTTP_ERROR, user);
		return;
	}
	HttpFile f = { &BMP24, "image/bmp" };
	on_done(&f, {}, user);
}

fn void http_loader_caches() @test
{
	@pool()
	{
		FakeFetcher fetcher;
		HttpLoader loader = http_loader::new(&fetcher);
		defer loader.forget_all();
		assert(loader.id() == http_loader::ID);
		assert(@catch(loader.load(tmem, "file://x")) == egui::IMAGE_NOT_SUPPORTED);
		assert(loader.load(tmem, "http://h/x.bmp")!!.len == BMP24.len);
		assert(loader.load(tmem, "http://h/x.bmp")!!.len == BMP24.len);
		assert(fetcher.calls == 1, "cached");
		assert(loader.mime("http://h/x.bmp") == "image/bmp");
		assert(@catch(loader.load(tmem, "http://h/missing")) == image::HTTP_ERROR);
		assert(!loader.has_pending() && loader.byte_size() >= BMP24.len);
		loader.forget("http://h/x.bmp");
		(void)loader.load(tmem, "http://h/x.bmp");
		assert(fetcher.calls == 3);
	};
}

// ---------------------------------------------------------------------------
// SVG (Rust: svg_glyph.rs and svg_loader.rs tests, plus rasterizer checks)

const char[*] SVGZ = $embed("assets/svg/entities.svgz");

<* A 10x20 rectangle. *>
fn String rect_svg(String fill)
	=> string::tformat(`<svg xmlns="http://www.w3.org/2000/svg" width="10" height="20"><rect width="10" height="20" fill="%s"/></svg>`, fill);

fn SvgGlyph red_rect() => svg_glyph::from_bytes(rect_svg("red"))!!;
fn SvgGlyph gray_rect() => svg_glyph::from_bytes(rect_svg("#808080"))!!;

fn void svg_glyph_gray_is_tinted() @test => @pool()
{
	SvgGlyph g = gray_rect();
	defer g.free();
	RasterizedGlyph glyph = g.rasterize(40.0f)!!;
	assert(glyph.bitmap.image.resolution() == { 20, 40 });
	assert(!glyph.bitmap.is_color);
	foreach (p : glyph.bitmap.image.pixels) assert(p == color32::WHITE);
	assert(glyph.bitmap.offset_px == { 0.0f, -40.0f });
	assert(glyph.advance_px == 20.0f);
}

fn void svg_glyph_color_is_kept() @test => @pool()
{
	SvgGlyph g = red_rect();
	defer g.free();
	RasterizedGlyph glyph = g.rasterize(40.0f)!!;
	assert(glyph.bitmap.is_color);
	foreach (p : glyph.bitmap.image.pixels) assert(p == color32::RED);
}

fn void svg_glyph_color_detection_can_be_overridden() @test => @pool()
{
	SvgGlyph r = red_rect();
	defer r.free();
	SvgGlyph g = gray_rect();
	defer g.free();
	assert(!r.with_color(false).rasterize(40.0f)!!.bitmap.is_color);
	assert(g.with_color(true).rasterize(40.0f)!!.bitmap.is_color);
}

fn void svg_glyph_detects_color_in_gradients_and_nested_groups() @test => @pool()
{
	SvgGlyph a = svg_glyph::from_bytes(`<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
		<defs><linearGradient id="g"><stop offset="0" stop-color="black"/><stop offset="1" stop-color="blue"/></linearGradient></defs>
		<g><g><rect width="10" height="10" fill="url(#g)"/></g></g>
	</svg>`)!!;
	defer a.free();
	assert(a.is_color);
	SvgGlyph b = svg_glyph::from_bytes(`<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
		<g><circle cx="5" cy="5" r="4" fill="none" stroke="white"/></g>
	</svg>`)!!;
	defer b.free();
	assert(!b.is_color);
}

fn void svg_glyph_height_advance_and_baseline_offset() @test => @pool()
{
	SvgGlyph g = red_rect();
	defer g.free();
	RasterizedGlyph glyph = g.with_height(0.5f).with_advance(1.0f).with_baseline_offset(0.25f).rasterize(40.0f)!!;
	assert(glyph.bitmap.image.resolution() == { 10, 20 });
	assert(glyph.advance_px == 40.0f);
	assert(glyph.bitmap.offset_px == { 15.0f, -30.0f }, "Centered in the advance, 10 px above the baseline");
}

fn void svg_glyph_rejects_bad_sizes() @test => @pool()
{
	SvgGlyph g = red_rect();
	defer g.free();
	assert(@catch(g.rasterize(0.0f)) == epaint::NOT_RASTERIZED);
	assert(@catch(g.rasterize(float::nan)) == epaint::NOT_RASTERIZED);
	assert(@catch(g.rasterize(1e6f)) == epaint::NOT_RASTERIZED);
}

fn void svg_glyph_rasterizer_only_handles_its_cluster_and_overrides_layout() @test => @pool()
{
	GlyphRasterizer rasterizer = red_rect().into_rasterizer("…"); // handed to (and freed by) the Fonts below
	assert(rasterizer.priority == HIGHEST);
	assert(rasterizer.key == "egui_extras::SvgGlyph …");
	GlyphRasterizerRequest request = { "…", {}, 20.0f, 0.0f };
	assert(@ok(rasterizer.rasterize(&request, rasterizer.user)));
	request.cluster = "a";
	assert(@catch(rasterizer.rasterize(&request, rasterizer.user)) == epaint::NOT_RASTERIZED);

	Fonts fonts = fonts::new(text_options::default_(), font_definitions::default_()).with_glyph_rasterizer(rasterizer);
	defer fonts.free();
	Galley* galley = fonts.with_pixels_per_point(1.0f).layout_no_wrap("…", font_id::proportional(20.0f), color32::WHITE);
	Glyph glyph = galley.rows[0].row.glyphs[0];
	assert(glyph.chr == '…');
	assert(glyph.advance_width == 10.0f);
	assert(!glyph.uv_rect.is_nothing());
}

fn void svg_loader_check_support() @test
{
	// inverse of same test in `image_loader.rs`
	assert(!svg_loader::is_supported("https://test.png"));
	assert(!svg_loader::is_supported("test.jpeg"));
	assert(!svg_loader::is_supported("http://test.gif"));
	assert(!svg_loader::is_supported("test.webp"));
	assert(!svg_loader::is_supported("file://test"));
	assert(svg_loader::is_supported("test.svg"));
}

fn void svg_load_with_size_hints_and_loader() @test => @pool()
{
	String s = rect_svg("blue");
	ColorImage img = image::load_svg_bytes(s)!!;
	assert(img.size == { 10, 20 } && img.source_size == { 10, 20 });
	assert(image::load_svg_bytes_with_size(s, size_hint::scale(2))!!.size == { 20, 40 });
	assert(image::load_svg_bytes_with_size(s, size_hint::width(30))!!.size == { 30, 60 });
	assert(image::load_svg_bytes_with_size(s, size_hint::height(10))!!.size == { 5, 10 });
	assert(image::load_svg_bytes_with_size(s, size_hint::size(100, 100, true))!!.size == { 50, 100 });
	assert(image::load_svg_bytes_with_size(s, size_hint::size(7, 9, false))!!.size == { 7, 9 });
	assert(@catch(image::load_svg_bytes("<svg")) == svg::INVALID_SVG);
	assert(@catch(image::load_svg_bytes("<html></html>")) == svg::INVALID_SVG);
	assert(@catch(image::load_svg_bytes(`<svg width="0" height="5"/>`)) == svg::UNSUPPORTED_SVG);

	SvgLoader sl;
	defer sl.forget_all();
	assert(sl.id() == svg_loader::ID);
	assert(@catch(sl.load(tmem, "bytes://x.png", s)) == egui::IMAGE_NOT_SUPPORTED);
	ColorImage a = sl.load(tmem, "bytes://x.svg", s)!!;
	assert(a.size == { 10, 20 } && a.pixels[0] == color32::BLUE);
	assert(sl.byte_size() == 10 * 20 * 4);
	assert(@catch(sl.load(tmem, "bytes://bad.svg", "<nope")) == svg::INVALID_SVG);
	sl.forget("bytes://x.svg");
	assert(sl.byte_size() == 0);
}

<*
 `ImageSource.load` honours the `SizeHint` (Rust: `ImageSource::load(ctx, options, size_hint)` and
 `DefaultTextureLoader`, which keeps one texture per uri and hint for SVGs): an SVG `Image` is rasterized at the
 pixel size it is shown at, while its layout size stays the SVG's own size.
*>
fn void svg_texture_follows_size_hint() @test => @pool()
{
	Harness h;
	h.init();
	defer h.free();
	SvgLoader sl;
	defer sl.forget_all();
	h.ctx.add_image_loader(&sl);
	h.raw.pixels_per_point = 2.0f;
	ImageSource src = { "bytes://hint.svg", rect_svg("blue") };
	h.panel_frame(fn (Ui* ui, void* user) {}, null);

	TextureHandle a = src.load(&h.ctx, epaint::TEXTURE_LINEAR, size_hint::scale(2))!!;
	TextureHandle b = src.load(&h.ctx, epaint::TEXTURE_LINEAR, size_hint::width(30))!!;
	TextureHandle a2 = src.load(&h.ctx, epaint::TEXTURE_LINEAR, size_hint::scale(2))!!;
	TextureHandle d = src.load(&h.ctx, epaint::TEXTURE_LINEAR)!!; // the zero hint: scale 1
	assert(a.id.eq(a2.id) && !a.id.eq(b.id) && !d.id.eq(a.id) && !d.id.eq(b.id), "one texture per size hint");
	assert(h.ctx.tex_manager().meta(a.id)!!.resolution == { 20, 40 });
	assert(h.ctx.tex_manager().meta(b.id)!!.resolution == { 30, 60 });
	assert(h.ctx.tex_manager().meta(d.id)!!.resolution == { 10, 20 });
	assert(h.ctx.image_cache.len() == 3 && sl.cache.len() == 3);

	// An Image of exact size 25x50 points at 2 pixels per point is rasterized at 50x100 pixels, and lays out at
	// 25x50 points (the size is not doubled by the hint).
	Rect[2] rects;
	h.panel_frame(fn (Ui* ui, void* user) {
		Rect[2]* rects = user;
		ImageSource src = { "bytes://hint.svg", rect_svg("blue") };
		(*rects)[0] = ui.add(&&image::from_source(src).fit_to_exact_size({ 25, 50 })).rect;
		(*rects)[1] = ui.add(&&image::from_source(src).fit_to_original_size(1)).rect;
	}, &rects);
	assert(rects[0].size() == { 25, 50 }, "%s", rects[0]);
	assert(rects[1].size() == { 10, 20 }, "the SVG's own size in points, not its 2x raster: %s", rects[1]);
	TextureHandle exact = src.load(&h.ctx, epaint::TEXTURE_LINEAR, size_hint::size(50, 100, true))!!;
	assert(h.ctx.tex_manager().meta(exact.id)!!.resolution == { 50, 100 });

	// Forgetting the uri drops every size.
	h.ctx.forget_image("bytes://hint.svg");
	assert(h.ctx.image_cache.len() == 0);
	sl.forget("bytes://hint.svg");
	assert(sl.byte_size() == 0);
}

<* Render an SVG at its own size and return pixel (x, y). *>
fn Color32 svg_pixel(String svg_text, sz x, sz y)
{
	ColorImage img = image::load_svg_bytes(svg_text)!!;
	return img.pixels[y * img.size[0] + x];
}

fn void svg_rasterizer_features() @test => @pool()
{
	// Even-odd vs nonzero, relative path commands, viewBox scaling.
	String evenodd = `<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 20 20"><path fill-rule="evenodd" d="M0 0h20v20H0z m5 5v10h10V5z"/></svg>`;
	assert(svg_pixel(evenodd, 2, 2) == color32::BLACK);
	assert(svg_pixel(evenodd, 20, 20) == color32::TRANSPARENT);
	String nonzero = `<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 20 20"><path d="M0 0h20v20H0z m5 5h10v10H5z"/></svg>`;
	assert(svg_pixel(nonzero, 20, 20) == color32::BLACK);
	// CSS: class, id and style attribute precedence; group opacity; circle (arcs).
	String css = `<svg xmlns="http://www.w3.org/2000/svg" width="30" height="10">
		<style>.c { fill: lime } #b { fill: red }</style>
		<rect class="c" width="10" height="10" fill="blue"/>
		<rect id="b" class="c" x="10" width="10" height="10"/>
		<g opacity="0.5"><circle cx="25" cy="5" r="5" style="fill:#fff"/></g></svg>`;
	assert(svg_pixel(css, 5, 5) == color32::from_rgb(0, 255, 0));
	assert(svg_pixel(css, 15, 5) == color32::RED);
	assert(svg_pixel(css, 25, 5) == color32::from_rgba_premultiplied(128, 128, 128, 128));
	assert(svg_pixel(css, 20, 0) == color32::TRANSPARENT);
	// Strokes: width, caps, dashes; `use`; transforms.
	String stroke = `<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20">
		<defs><path id="l" d="M5 5H35"/></defs>
		<use href="#l" stroke="black" stroke-width="4" stroke-dasharray="10 10"/>
		<line x1="5" y1="15" x2="35" y2="15" stroke="red" stroke-width="2" stroke-linecap="square" transform="translate(0 0)"/></svg>`;
	assert(svg_pixel(stroke, 10, 5) == color32::BLACK);   // first dash
	assert(svg_pixel(stroke, 20, 5) == color32::TRANSPARENT); // gap
	assert(svg_pixel(stroke, 30, 4) == color32::BLACK);   // second dash
	assert(svg_pixel(stroke, 4, 14) == color32::RED);     // square cap
	// Gradients: a horizontal black-to-white ramp.
	String grad = `<svg xmlns="http://www.w3.org/2000/svg" width="100" height="1"><linearGradient id="g"><stop offset="0"/><stop offset="1" stop-color="#fff"/></linearGradient><rect width="100" height="1" fill="url(#g)"/></svg>`;
	Color32 mid = svg_pixel(grad, 50, 0);
	assert(mid.r > 120 && mid.r < 135 && mid.a == 255, "%s", mid);
	assert(svg_pixel(grad, 0, 0).r < 4 && svg_pixel(grad, 99, 0).r > 250);
	// CSS color syntaxes.
	String colors = `<svg xmlns="http://www.w3.org/2000/svg" width="4" height="1"><rect width="1" height="1" fill="rgb(10%, 20, 30)"/>
		<rect x="1" width="1" height="1" fill="hsl(120, 100%, 25%)"/><rect x="2" width="1" height="1" fill="#0f08"/><rect x="3" width="1" height="1" fill="CornflowerBlue"/></svg>`;
	assert(svg_pixel(colors, 0, 0) == color32::from_rgb(26, 20, 30));
	assert(svg_pixel(colors, 1, 0) == color32::from_rgb(0, 128, 0));
	assert(svg_pixel(colors, 2, 0) == color32::from_rgba_premultiplied(0, 136, 0, 136));
	assert(svg_pixel(colors, 3, 0) == color32::from_rgb(100, 149, 237));
	// SVGZ (gzip), a DOCTYPE, comments and character references.
	assert(svg_pixel((String)&SVGZ, 1, 1) == color32::BLUE);
}

// ---------------------------------------------------------------------------
// JPEG: decoded pixels equal Pillow's (libjpeg-turbo); fixtures from tests/assets/jpeg/make_jpeg_fixtures.py

struct JpegCase
{
	String name;
	char[] jpg;
	char[] rgba;
	sz[<2>] size;
}

fn void jpeg_decodes_like_libjpeg() @test => @pool()
{
	JpegCase[*] cases = {
		{ "baseline_420", $embed("assets/jpeg/baseline_420.jpg"), $embed("assets/jpeg/baseline_420.rgba"), { 32, 24 } },
		{ "progressive_420", $embed("assets/jpeg/progressive_420.jpg"), $embed("assets/jpeg/progressive_420.rgba"), { 32, 24 } },
		{ "gray", $embed("assets/jpeg/gray.jpg"), $embed("assets/jpeg/gray.rgba"), { 32, 24 } },
		{ "cmyk", $embed("assets/jpeg/cmyk.jpg"), $embed("assets/jpeg/cmyk.rgba"), { 32, 24 } },
		{ "restart_progressive", $embed("assets/jpeg/restart_progressive.jpg"), $embed("assets/jpeg/restart_progressive.rgba"), { 37, 29 } },
		{ "custom_mixed", $embed("assets/jpeg/custom_mixed.jpg"), $embed("assets/jpeg/custom_mixed.rgba"), { 37, 29 } },
	};
	foreach (c : cases)
	{
		assert(jpeg::is_jpeg(c.jpg));
		sz[<2>] size;
		char[] rgba = jpeg::decode_rgba(tmem, c.jpg, &size)!!;
		assert(size == c.size, "%s: size %s", c.name, size);
		assert(rgba == c.rgba, "%s differs from libjpeg", c.name);
		// Through the loaders: opaque, so premultiplied == unmultiplied.
		ColorImage img = image::load_image_bytes(c.jpg)!!;
		assert(img.size == c.size && img.pixels[0] == { c.rgba[0], c.rgba[1], c.rgba[2], 255 });
	}
	ImageCrateLoader il;
	assert(il.load(tmem, "bytes://x.jpg", cases[0].jpg)!!.size == { 32, 24 });
	char[] bad = mem::temp_array(char, cases[0].jpg.len);
	bad[..] = cases[0].jpg[..];
	foreach (i, b : bad) if (i > 2 && b == 0xFF && bad[i + 1] == 0xC0) { bad[i + 1] = 0xC9; break; } // arithmetic coding
	assert(@catch(jpeg::decode(tmem, bad)) == jpeg::UNSUPPORTED_JPEG);
	assert(@catch(jpeg::decode(tmem, cases[0].jpg[:200])));  // truncated headers
	assert(@catch(jpeg::decode(tmem, "\xFF\xD8\xFF")) == jpeg::INVALID_JPEG);
}

// ---------------------------------------------------------------------------
// The syntect API on the built-in tokenizer

fn void syntect_themes_and_settings() @test => @pool()
{
	assert(syntect_theme::all().len == 7);
	usz dark = 0;
	foreach (t : syntect_theme::all()) if (t.is_dark()) dark++;
	assert(dark == 4);
	assert(SyntectTheme.BASE16_MOCHA_DARK.name() == "Base16 Mocha (dark)");
	assert(SyntectTheme.SOLARIZED_LIGHT.syntect_key_name() == "Solarized (light)");
	assert(!SyntectTheme.INSPIRED_GITHUB.is_dark());

	SyntectSettings settings = syntect_settings::default_();
	defer settings.free();
	assert(settings.find_syntax("rust")!!.name == "Rust");
	assert(settings.find_syntax("rs")!!.name == "Rust");
	assert(settings.find_syntax("YML")!!.name == "YAML");
	assert(@catch(settings.find_syntax("brainfuck")));

	Harness h;
	h.init();
	defer h.free();
	Style style = h.ctx.style;
	CodeTheme theme = code_theme::from_syntect_theme(SOLARIZED_DARK, font_id::monospace(12));
	assert(theme.is_dark());
	LayoutJob job = syntax_highlighting::highlight_with(&h.ctx, &style, &theme, "fn main() {}", "rs", &settings);
	assert(job.sections[0].format.color == color32::from_rgb(0x85, 0x99, 0x00)); // `fn`: Solarized keyword green
	assert(job.sections[2].format.color == color32::from_rgb(0x26, 0x8b, 0xd2)); // `main(`: function blue

	// A syntax of your own.
	static String[] c3_keywords = { "fn", "module", "import" };
	static String[] c3_extensions = { "c3" };
	static String[] c3_strings = { "\"", "`" };
	settings.ps.push({ .name = "C3", .file_extensions = c3_extensions, .double_slash_comments = true,
		.block_comments = true, .string_delimiters = c3_strings, .keywords = c3_keywords });
	job = syntax_highlighting::highlight_with(&h.ctx, &style, &theme, "module x; // hi", "c3", &settings);
	assert(job.sections[0].format.color == color32::from_rgb(0x85, 0x99, 0x00));
	assert(job.sections[^1].format.color == color32::from_rgb(0x58, 0x6e, 0x75)); // comment

	// Unknown languages are plain gray.
	job = syntax_highlighting::highlight_with(&h.ctx, &style, &theme, "x", "unknown", &settings);
	assert(job.sections.len() == 1 && job.sections[0].format.color == color32::LIGHT_GRAY);
}

// ---------------------------------------------------------------------------
// WebP: pixels equal Pillow's (libwebp's); fixtures from tests/assets/webp/make_webp_fixtures.py

const char[*] WEBP_LOSSLESS = $embed("assets/webp/tiny_lossless.webp");
const char[*] WEBP_PAL = $embed("assets/webp/tiny_pal.webp");
const char[*] WEBP_LOSSY = $embed("assets/webp/tiny_lossy.webp");
const char[*] WEBP_LOSSY_ALPHA = $embed("assets/webp/tiny_lossy_alpha.webp");
const char[*] WEBP_ANIM = $embed("assets/webp/tiny_anim.webp");

<* Unmultiplied RGBA of pixel (x, y) of a 24x16 decode. *>
fn char[<4>] webp_px(WebPFrame f, sz x, sz y) => *(char[<4>]*)&f.rgba[(y * 24 + x) * 4];

fn void webp_decodes_like_libwebp() @test => @pool()
{
	sz[<2>] size;
	bool animated;
	// Lossless RGBA (RGB under alpha 0 is kept), palette, lossy, lossy + ALPH.
	WebPFrame[] f = webp::decode_frames(tmem, &WEBP_LOSSLESS, &size, &animated)!!;
	assert(size == { 24, 16 } && !animated && f.len == 1 && f[0].delay_ms == 0);
	assert(webp_px(f[0], 3, 6) == { 36, 108, 39, 229 } && webp_px(f[0], 10, 3) == { 115, 61, 57, 169 });
	assert(webp_px(f[0], 20, 8) == { 222, 138, 113, 82 } && webp_px(f[0], 0, 0) == { 5, 10, 5, 0 });
	f = webp::decode_frames(tmem, &WEBP_PAL, &size, &animated)!!;
	assert(webp_px(f[0], 0, 0) == { 84, 214, 214, 255 } && webp_px(f[0], 5, 5) == { 144, 245, 110, 255 } && webp_px(f[0], 23, 15) == { 243, 93, 120, 255 });
	f = webp::decode_frames(tmem, &WEBP_LOSSY, &size, &animated)!!;
	assert(webp_px(f[0], 0, 0) == { 137, 6, 251, 255 } && webp_px(f[0], 5, 5) == { 229, 41, 177, 255 } && webp_px(f[0], 23, 15) == { 133, 112, 76, 255 });
	f = webp::decode_frames(tmem, &WEBP_LOSSY_ALPHA, &size, &animated)!!;
	assert(webp_px(f[0], 3, 6) == { 184, 43, 152, 229 } && webp_px(f[0], 10, 3) == { 230, 66, 235, 169 });
	assert(webp_px(f[0], 20, 8) == { 135, 103, 73, 82 } && webp_px(f[0], 0, 0) == { 165, 34, 255, 0 });
	// Animation: offsets, blending, durations.
	f = webp::decode_frames(tmem, &WEBP_ANIM, &size, &animated)!!;
	assert(animated && f.len == 3 && f[0].delay_ms == 50 && f[1].delay_ms == 100 && f[2].delay_ms == 150);
	assert(webp_px(f[0], 0, 0) == { 193, 7, 109, 255 } && webp_px(f[0], 5, 5) == { 193, 7, 109, 255 } && webp_px(f[0], 23, 15) == { 130, 17, 156, 255 });
	assert(webp_px(f[1], 5, 5) == { 255, 0, 0, 255 } && webp_px(f[1], 0, 0) == { 193, 7, 109, 255 } && webp_px(f[1], 23, 15) == { 130, 17, 156, 255 });
	assert(webp_px(f[2], 5, 5) == { 255, 0, 0, 255 } && webp_px(f[2], 23, 15) == { 0, 0, 0, 0 });
	assert(webp::decode(tmem, &WEBP_ANIM, 4)!!.pixels[5 * 24 + 5] == color32::RED); // wraps to frame 1
	// Errors.
	assert(!webp::is_webp(&BMP24) && webp::is_webp(&WEBP_LOSSY));
	assert(@catch(webp::decode(tmem, WEBP_LOSSY[:WEBP_LOSSY.len - 40])));
	assert(@catch(webp::decode(tmem, WEBP_LOSSLESS[:20])));
}

fn void webp_loader_and_frames() @test
{
	@pool()
	{
		// Through load_image_bytes (first frame, premultiplied).
		ColorImage img = image::load_image_bytes(&WEBP_LOSSY)!!;
		assert(img.size == { 24, 16 } && img.pixels[0] == color32::from_rgb(137, 6, 251));

		WebPLoader wl;
		defer wl.forget_all();
		assert(wl.id() == webp_loader::ID);
		assert(@catch(wl.load(tmem, "bytes://x.gif", &GIF2)) == egui::IMAGE_NOT_SUPPORTED);
		ColorImage f1 = wl.load(tmem, "bytes://anim.webp#1", &WEBP_ANIM)!!;
		assert(f1.pixels[5 * 24 + 5] == color32::RED);
		ColorImage f0 = wl.load(tmem, "bytes://anim.webp", &WEBP_ANIM)!!;
		assert(f0.pixels[5 * 24 + 5] == color32::from_rgb(193, 7, 109));
		assert(wl.byte_size() > 3 * 24 * 16 * 4);
		WebP w = image::load_webp(tmem, &WEBP_ANIM)!!;
		assert(w.is_animated && w.animation.frame_durations_ms[2] == 150);
		assert(w.animation.get_image_by_index(4).pixels[5 * 24 + 5] == color32::RED);
		assert(w.byte_len() == WebP::size + w.animation.byte_len());
		WebP still = image::load_webp(tmem, &WEBP_PAL)!!;
		assert(!still.is_animated && still.get_image(7).size == { 24, 16 });
		wl.forget("bytes://anim.webp#3");
		assert(wl.byte_size() == 0);
	};
}
