<*
 Tests of the value and text editing widgets: Slider, RangeSlider, DragValue, ValueFormat, TextEdit, TextBuffer,
 text selection, Undoer, CompletionPopup and the color picker. Ported Rust #[test]s name their Rust test.
*>
module egui_edit_api_test;
import egui, emath, ecolor, epaint, std::math @norecurse, std::collections::list;

fn void edit_api_suite_exists() @test { assert(egui::auto_decimals(0.01) == 2); }

// ---------------------------------------------------------------------------
// Harness

struct EditHarness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
}

fn void EditHarness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void EditHarness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn void EditHarness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

fn void EditHarness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}
fn void EditHarness.press(&self, Pos2 p)
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
}
fn void EditHarness.release_pointer(&self) => self.raw.events.push(event::pointer_button(self.pointer, PRIMARY, false, {}));
fn void EditHarness.type_text(&self, String s) => self.raw.events.push(event::text(s.copy(mem)));
fn void EditHarness.key(&self, Key k, Modifiers m = {})
{
	self.raw.events.push(event::key(k, true, false, m));
	self.raw.events.push(event::key(k, false, false, m));
}

<* Click at `p` over three frames (move, press, release). *>
fn void EditHarness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.press(p);
	self.frame(run_ui, user);
	self.release_pointer();
	self.frame(run_ui, user);
}

fn bool approx(double a, double b, double eps = 1e-9) => math::abs(a - b) <= eps;

// ---------------------------------------------------------------------------
// slider_core.rs tests

fn SliderGeometry test_geometry(SliderOrientation orientation)
	=> { orientation, handle_shape::circle(), { 0.0, 100.0 }, { false, 1e-6, double::inf },
	     rect::from_min_max({ 0.0f, 0.0f }, { 200.0f, 20.0f }) };

<* Rust: `slider_core::tests::value_position_round_trip`. *>
fn void value_position_round_trip() @test
{
	foreach (orientation : (SliderOrientation[]){ HORIZONTAL, VERTICAL })
	{
		SliderGeometry geom = test_geometry(orientation);
		foreach (value : (double[]){ 0.0, 1.0, 50.0, 99.0, 100.0 })
		{
			double round_tripped = geom.value_from_position(geom.position_from_value(value));
			assert(math::abs(round_tripped - value) < 0.1, "%s: %s came back as %s", orientation, value, round_tripped);
		}
	}
}

<* Rust: `slider_core::tests::rail_ends_map_to_range_ends`. *>
fn void rail_ends_map_to_range_ends() @test
{
	SliderGeometry geom = test_geometry(HORIZONTAL);
	Rangef positions = geom.position_range();
	assert(geom.value_from_position(positions.min) == 0.0);
	assert(geom.value_from_position(positions.max) == 100.0);
}

fn void logarithmic_normalized_round_trip() @test
{
	SliderSpec spec = slider_spec::default_();
	spec.logarithmic = true;
	foreach (value : (double[]){ 0.001, 0.1, 1.0, 10.0, 1000.0 })
	{
		double n = egui::slider_normalized_from_value(value, { 0.0, 1000.0 }, &spec);
		double back = egui::slider_value_from_normalized(n, { 0.0, 1000.0 }, &spec);
		assert(math::abs(back - value) / value < 1e-6, "%s -> %s", value, back);
	}
	// Crossing zero: the cutoff lies between the ends.
	double zero = egui::slider_normalized_from_value(0.0, { -100.0, 100.0 }, &spec);
	assert(zero > 0.0 && zero < 1.0);
}

// ---------------------------------------------------------------------------
// range_slider.rs tests

fn double never_called(double* v, void* user) => 0.0;
fn RangeSlider test_range_slider(double start, double end) => range_slider::from_get_set(start, end, &never_called, null, &never_called, null);

<* Rust: `range_slider::tests::handles_meet_but_never_cross`. *>
fn void handles_meet_but_never_cross() @test
{
	RangeSlider slider = test_range_slider(0.0, 100.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 10.0, 80.0, rail) == (double[<2>]){ 0.0, 80.0 });
	assert(slider.bounds(HIGH, 10.0, 80.0, rail) == (double[<2>]){ 10.0, 100.0 });
}

<* Rust: `range_slider::tests::handles_keep_their_separation`. *>
fn void handles_keep_their_separation() @test
{
	RangeSlider slider = test_range_slider(0.0, 100.0).min_separation(5.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 10.0, 80.0, rail) == (double[<2>]){ 0.0, 75.0 });
	assert(slider.bounds(HIGH, 10.0, 80.0, rail) == (double[<2>]){ 15.0, 100.0 });
}

<* Rust: `range_slider::tests::separation_never_pushes_past_the_rail`. *>
fn void separation_never_pushes_past_the_rail() @test
{
	RangeSlider slider = test_range_slider(0.0, 100.0).min_separation(10.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 0.0, 0.0, rail) == (double[<2>]){ 0.0, 0.0 });
	slider = test_range_slider(0.0, 100.0).min_separation(200.0);
	rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 0.0, 100.0, rail) == (double[<2>]){ 0.0, 0.0 });
	assert(slider.bounds(HIGH, 0.0, 100.0, rail) == (double[<2>]){ 100.0, 100.0 });
}

<* Rust: `range_slider::tests::a_rail_may_run_high_to_low`. *>
fn void a_rail_may_run_high_to_low() @test
{
	RangeSlider slider = test_range_slider(100.0, 0.0);
	double[<2>] rail = slider.core.sorted_range();
	assert(slider.bounds(LOW, 20.0, 80.0, rail) == (double[<2>]){ 0.0, 80.0 });
	assert(slider.bounds(HIGH, 20.0, 80.0, rail) == (double[<2>]){ 20.0, 100.0 });
}

<* Rust: `range_slider::tests::without_clamping_only_the_neighbor_bounds_a_handle`. *>
fn void without_clamping_only_the_neighbor_bounds_a_handle() @test
{
	RangeSlider slider = test_range_slider(0.0, 100.0).clamping(NEVER);
	double[<2>] editable = slider.core.editable_range();
	assert(slider.bounds(LOW, 20.0, 80.0, editable) == (double[<2>]){ -double::inf, 80.0 });
	assert(slider.bounds(HIGH, 20.0, 80.0, editable) == (double[<2>]){ 20.0, double::inf });
}

// ---------------------------------------------------------------------------
// drag_value.rs tests

fn void total_assert_eq(double a, double b) { assert(egui::total_cmp(a, b) == 0, "%s != %s", a, b); }

<* Rust: `drag_value::tests::test_total_cmp_clamp_value_to_range`. *>
fn void test_total_cmp_clamp_value_to_range() @test
{
	total_assert_eq(0.0, egui::clamp_value_to_range(-0.0, { 0.0, double::max }));
	total_assert_eq(-0.0, egui::clamp_value_to_range(0.0, { -1.0, -0.0 }));
	total_assert_eq(-1.0, egui::clamp_value_to_range(-25.0, { -1.0, 1.0 }));
	total_assert_eq(5.0, egui::clamp_value_to_range(5.0, { -1.0, 10.0 }));
	total_assert_eq(15.0, egui::clamp_value_to_range(25.0, { -1.0, 15.0 }));
	total_assert_eq(1.0, egui::clamp_value_to_range(1.0, { 1.0, 10.0 }));
	total_assert_eq(10.0, egui::clamp_value_to_range(10.0, { 1.0, 10.0 }));
	total_assert_eq(5.0, egui::clamp_value_to_range(5.0, { 10.0, 1.0 }));
	total_assert_eq(5.0, egui::clamp_value_to_range(15.0, { 5.0, 1.0 }));
	total_assert_eq(1.0, egui::clamp_value_to_range(-5.0, { 5.0, 1.0 }));
}

<* Rust: `drag_value::tests::test_default_parser`. *>
fn void test_default_parser() @test
{
	assert(egui::default_parser("123")!! == 123.0);
	assert(egui::default_parser("1.23")!! == 1.23);
	assert(egui::default_parser(" 1.23 ")!! == 1.23, "We should handle leading and trailing spaces");
	assert(egui::default_parser("1\u2009234\u2009567")!! == 1234567.0, "We should handle thousands separators using half-space");
	assert(egui::default_parser("-1.23")!! == -1.23, "Should handle normal hyphen as minus character");
	assert(egui::default_parser("\u22121.23")!! == -1.23, "Should handle special minus character");
	assert(@catch(egui::default_parser("abc")));
}

fn void value_format_radix_and_decimals() @test
{
	ValueFormat f = value_format::default_().hexadecimal(4, false, true);
	assert(f.format_value(tmem, 255.0, 0, 0) == "00FF");
	assert(f.parse("ff")!! == 255.0);
	f = value_format::default_().binary(1, false);
	assert(f.format_value(tmem, 5.0, 0, 0) == "101");
	f = value_format::default_().octal(1, false);
	assert(f.format_value(tmem, 8.0, 0, 0) == "10");
	f = value_format::default_().fixed_decimals(2);
	assert(f.round(1.2345) == 1.23);
	assert(f.format_value(tmem, 1.5, f.min_decimals_, f.max_decimals_) == "1.50");
	f = value_format::default_().prefix("x: ").suffix(" m");
	assert(f.prefix_ == "x: " && f.suffix_ == " m");
}

// ---------------------------------------------------------------------------
// text_edit/completion.rs tests

fn bool is_dot(uint c, void* user) => c == '.';

<* Rust: `completion::tests::word_range_before_cursor_works`. *>
fn void word_range_before_cursor_works() @test
{
	assert(egui::word_range_before_cursor("", 0) == (CharRange){ 0, 0 });
	assert(egui::word_range_before_cursor("/gr", 3) == (CharRange){ 0, 3 });
	assert(egui::word_range_before_cursor("hello /gr", 9) == (CharRange){ 6, 9 });
	assert(egui::word_range_before_cursor("hello /gr", 6) == (CharRange){ 6, 6 });
	assert(egui::word_range_before_cursor("hello /gr", 8) == (CharRange){ 6, 8 });
	assert(egui::word_range_before_cursor("héllo wörld", 11) == (CharRange){ 6, 11 });
	assert(egui::word_range_before_cursor("a.b", 3, &is_dot) == (CharRange){ 2, 3 });
}

// ---------------------------------------------------------------------------
// text_edit/text_buffer.rs tests

struct TxtNSel
{
	String text;
	CCursorRange range;
}

<* `[` marks the secondary and `]` the primary cursor. Rust: `text_buffer::tests::txt_n_sel`. *>
fn TxtNSel txt_n_sel(String input)
{
	uint[] cs = text_selection::chars_of(input);
	sz primary_index = -1;
	sz secondary_index = -1;
	DString text;
	text.tinit();
	foreach (i, c : cs)
	{
		switch (c)
		{
			case ']': primary_index = i;
			case '[': secondary_index = i;
			default: text.append_char32(c);
		}
	}
	assert(primary_index >= 0 && secondary_index >= 0);
	if (primary_index > secondary_index)
	{
		primary_index--;
	}
	else
	{
		secondary_index--;
	}
	return { text.str_view(), { ccursor::new(primary_index), ccursor::new(secondary_index) } };
}

fn bool same_range(CCursorRange a, CCursorRange b) => a.primary.index == b.primary.index && a.secondary.index == b.secondary.index;

<* Rust: `text_buffer::tests::test_txt_n_sel`. *>
fn void test_txt_n_sel() @test
{
	TxtNSel t = txt_n_sel("<<L[]R>>");
	assert(t.text == "<<LR>>" && same_range(t.range, ccursor_range::one(ccursor::new(3))));
	t = txt_n_sel("<<L[_]R>>");
	assert(t.text == "<<L_R>>" && same_range(t.range, ccursor_range::two(ccursor::new(3), ccursor::new(4))));
	t = txt_n_sel("<<左[_]右>>");
	assert(t.text == "<<左_右>>" && same_range(t.range, ccursor_range::two(ccursor::new(3), ccursor::new(4))));
	t = txt_n_sel("<<L]_[R>>");
	assert(t.text == "<<L_R>>" && same_range(t.range, ccursor_range::two(ccursor::new(4), ccursor::new(3))));
}

fn void surrounding_case(String input, sz before_chars, sz after_chars, String expected)
{
	TxtNSel i = txt_n_sel(input);
	TxtNSel e = txt_n_sel(expected);
	DString s;
	s.init(mem);
	defer s.free();
	s.append(i.text);
	TextBuffer tb = (TextBuffer)&s;
	CCursorRange r = tb.delete_surrounding_chars(i.range, before_chars, after_chars);
	assert(s.str_view() == e.text, "%s: got %s, expected %s", input, s.str_view(), e.text);
	assert(same_range(r, e.range), "%s: wrong cursor range", input);
}

<* Rust: `text_buffer::tests::test_delete_surrounding_chars`. *>
fn void test_delete_surrounding_chars() @test
{
	// 1 byte per char
	surrounding_case("<<L[]R>>", 1, 1, "<<[]>>");
	surrounding_case("<<L[_]R>>", 1, 0, "<<[_]R>>");
	surrounding_case("<<L[_]R>>", 0, 1, "<<L[_]>>");
	surrounding_case("<<L[_]R>>", 1, 1, "<<[_]>>");
	surrounding_case("<<L[__]R>>", 1, 1, "<<[__]>>");
	surrounding_case("<<LL[_]RR>>", 2, 2, "<<[_]>>");
	surrounding_case("<<L]_[R>>", 1, 0, "<<]_[R>>");
	surrounding_case("<<L]_[R>>", 0, 1, "<<L]_[>>");
	surrounding_case("<<L]_[R>>", 1, 1, "<<]_[>>");
	// 2 bytes per char
	surrounding_case("<<˻[]˼>>", 1, 1, "<<[]>>");
	surrounding_case("<<˻[_]˼>>", 1, 0, "<<[_]˼>>");
	surrounding_case("<<˻[_]˼>>", 0, 1, "<<˻[_]>>");
	surrounding_case("<<˻[_]˼>>", 1, 1, "<<[_]>>");
	surrounding_case("<<˻[__]˼>>", 1, 1, "<<[__]>>");
	surrounding_case("<<˻˻[_]˼˼>>", 2, 2, "<<[_]>>");
	surrounding_case("<<˻]_[˼>>", 1, 0, "<<]_[˼>>");
	surrounding_case("<<˻]_[˼>>", 0, 1, "<<˻]_[>>");
	surrounding_case("<<˻]_[˼>>", 1, 1, "<<]_[>>");
	// 3 bytes per char
	surrounding_case("<<左[]右>>", 1, 1, "<<[]>>");
	surrounding_case("<<左[_]右>>", 1, 0, "<<[_]右>>");
	surrounding_case("<<左[_]右>>", 0, 1, "<<左[_]>>");
	surrounding_case("<<左[_]右>>", 1, 1, "<<[_]>>");
	surrounding_case("<<左[__]右>>", 1, 1, "<<[__]>>");
	surrounding_case("<<左左[_]右右>>", 2, 2, "<<[_]>>");
	surrounding_case("<<左]_[右>>", 1, 0, "<<]_[右>>");
	surrounding_case("<<左]_[右>>", 0, 1, "<<左]_[>>");
	surrounding_case("<<左]_[右>>", 1, 1, "<<]_[>>");
	// mixed
	surrounding_case("<<L˻左[_]R˼右>>", 3, 3, "<<[_]>>");
}

fn void text_buffer_provided_methods() @test
{
	DString s;
	s.init(mem);
	defer s.free();
	TextBuffer tb = (TextBuffer)&s;
	tb.replace_with("hello world");
	assert(s.str_view() == "hello world");
	assert(tb.char_range({ 6, 11 }) == "world");
	CCursor c = tb.delete_previous_word(ccursor::new(11));
	assert(s.str_view() == "hello " && c.index == 6);
	CCursor at = ccursor::new(6);
	tb.insert_text_at(&at, "there!", 10);
	assert(s.str_view() == "hello ther" && at.index == 10, "char limit: %s", s.str_view());
	c = tb.delete_previous_char(ccursor::new(10));
	assert(s.str_view() == "hello the" && c.index == 9);
	c = tb.delete_next_char(ccursor::new(0));
	assert(s.str_view() == "ello the" && c.index == 0);
	String taken = tb.take(tmem);
	assert(taken == "ello the" && s.str_view() == "");
	tb.replace_with("    indented");
	CCursor ind = ccursor::new(6);
	tb.decrease_indentation(&ind);
	assert(s.str_view() == "indented" && ind.index == 2, "%s %s", s.str_view(), ind.index);
	assert(tb.type_id() == DString::typeid);
	StrBuffer ro = { "fixed" };
	TextBuffer rb = &ro;
	assert(!rb.is_mutable() && rb.as_str() == "fixed");
}

// ---------------------------------------------------------------------------
// text_selection/text_cursor_state.rs tests

<* Rust: `text_cursor_state::test::test_next_word_boundary_char_index`. *>
fn void test_next_word_boundary_char_index() @test
{
	String text = "abc d3f g_h i-j";
	assert(text_selection::next_word_boundary_char_index(text, 1) == 3);
	assert(text_selection::next_word_boundary_char_index(text, 3) == 7);
	assert(text_selection::next_word_boundary_char_index(text, 9) == 11);
	assert(text_selection::next_word_boundary_char_index(text, 12) == 13);
	assert(text_selection::next_word_boundary_char_index(text, 13) == 15);
	assert(text_selection::next_word_boundary_char_index(text, 15) == 15);
	assert(text_selection::next_word_boundary_char_index("", 0) == 0);
	assert(text_selection::next_word_boundary_char_index("", 1) == 0);
	text = "abc.def.ghi";
	assert(text_selection::next_word_boundary_char_index(text, 1) == 3);
	assert(text_selection::next_word_boundary_char_index(text, 3) == 7);
	assert(text_selection::next_word_boundary_char_index(text, 7) == 11);
	text = "❤️👍 skvělá knihovna 👍❤️";
	assert(text_selection::next_word_boundary_char_index(text, 0) == 2);
	assert(text_selection::next_word_boundary_char_index(text, 2) == 3);
	assert(text_selection::next_word_boundary_char_index(text, 6) == 10);
	assert(text_selection::next_word_boundary_char_index(text, 9) == 10);
	assert(text_selection::next_word_boundary_char_index(text, 12) == 19);
	assert(text_selection::next_word_boundary_char_index(text, 15) == 19);
	assert(text_selection::next_word_boundary_char_index(text, 19) == 20);
	assert(text_selection::next_word_boundary_char_index(text, 20) == 21);
}

<* Rust: `text_cursor_state::test::test_previous_word`. *>
fn void test_previous_word() @test
{
	String text = "abc def ghi";
	assert(text_selection::ccursor_previous_word(text, ccursor::new(7)).index == 4);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(5)).index == 4);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(4)).index == 0);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(0)).index == 0);
}

<* Rust: `text_cursor_state::test::test_next_word`. *>
fn void test_next_word() @test
{
	String text = "abc def ghi";
	assert(text_selection::ccursor_next_word(text, ccursor::new(0)).index == 3);
	assert(text_selection::ccursor_next_word(text, ccursor::new(3)).index == 7);
	assert(text_selection::ccursor_next_word(text, ccursor::new(7)).index == 11);
	assert(text_selection::ccursor_next_word(text, ccursor::new(11)).index == 11);
}

<* Rust: `text_cursor_state::test::test_index_conversion_roundtrip`. *>
fn void test_index_conversion_roundtrip() @test
{
	String text = "aé👍b";
	assert(epaint::char_count(text) == 4);
	assert(text_selection::byte_index_from_char_index(text, 0) == 0);
	assert(text_selection::byte_index_from_char_index(text, 1) == 1);
	assert(text_selection::byte_index_from_char_index(text, 2) == 3);
	assert(text_selection::byte_index_from_char_index(text, 3) == 7);
	assert(text_selection::byte_index_from_char_index(text, 4) == 8);
	assert(text_selection::byte_index_from_char_index(text, 99) == text.len);
	assert(text_selection::char_index_from_byte_index(text, 0) == 0);
	assert(text_selection::char_index_from_byte_index(text, 1) == 1);
	assert(text_selection::char_index_from_byte_index(text, 3) == 2);
	assert(text_selection::char_index_from_byte_index(text, 7) == 3);
	assert(text_selection::char_index_from_byte_index(text, (ByteIndex)text.len) == 4);
	assert(text_selection::char_index_from_byte_index(text, 99) == 4);
	assert(text_selection::byte_index_from_char_index("", 0) == 0);
	assert(text_selection::char_index_from_byte_index("", 0) == 0);
}

fn sz[2] lo_hi(CCursorRange r) => { math::min((sz)r.primary.index, (sz)r.secondary.index), math::max((sz)r.primary.index, (sz)r.secondary.index) };

<* Rust: `text_cursor_state::test::test_select_word_at`. *>
fn void test_select_word_at() @test
{
	String text = "hello world";
	sz[2] r = lo_hi(text_selection::select_word_at(text, ccursor::new(2)));
	assert(r[0] == 0 && r[1] == 5);
	r = lo_hi(text_selection::select_word_at(text, ccursor::new(8)));
	assert(r[0] == 6 && r[1] == 11);
}

<* Rust: `text_cursor_state::test::test_extend_granular_select_words`. *>
fn void test_extend_granular_select_words() @test
{
	String text = "alpha beta gamma";
	CCursorRange anchor = text_selection::select_word_at(text, ccursor::new(8));
	assert(anchor.slice_str(text) == "beta");
	CCursorRange range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(13));
	assert(range.slice_str(text) == "beta gamma");
	assert(range.primary.index == 16, "primary should be at the pointer end");
	range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(2));
	assert(range.slice_str(text) == "alpha beta");
	assert(range.primary.index == 0, "primary should be at the pointer end");
	range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(7));
	assert(range.slice_str(text) == "beta");
}

<* Rust: `text_cursor_state::test::test_extend_granular_select_lines`. *>
fn void test_extend_granular_select_lines() @test
{
	String text = "first\nsecond\nthird";
	CCursorRange anchor = text_selection::select_line_at(text, ccursor::new(8));
	assert(anchor.slice_str(text) == "second");
	CCursorRange range = text_selection::extend_granular_select(LINE, anchor, text, ccursor::new(15));
	assert(range.slice_str(text) == "second\nthird");
	range = text_selection::extend_granular_select(LINE, anchor, text, ccursor::new(2));
	assert(range.slice_str(text) == "first\nsecond");
}

<* Rust: `text_cursor_state::test::test_word_boundary_large_text_performance` (smaller text). *>
fn void test_word_boundary_large_text_performance() @test
{
	DString big;
	big.init(mem);
	defer big.free();
	for (int i = 0; i < 20_000; i++) big.append("word ");
	String large_text = big.str_view();
	sz len = epaint::char_count(large_text);
	CCursor next = text_selection::ccursor_next_word(large_text, ccursor::new(len - 10));
	assert(next.index <= len);
	CCursor prev = text_selection::ccursor_previous_word(large_text, ccursor::new(len - 10));
	assert(prev.index < len);
	sz[2] r = lo_hi(text_selection::select_word_at(large_text, ccursor::new(len - 3)));
	assert(r[0] < r[1], "Expected a non-empty word selection");
}

struct PrevWordCase
{
	String text;
	sz cursor;
	sz expected;
}

<* Rust: `text_cursor_state::tests::test_previous_word_graphemes`. *>
fn void test_previous_word_graphemes() @test
{
	PrevWordCase[] cases = {
		{ "", 0, 0 },
		{ "hello", 0, 0 },
		{ "hello", 5, 0 },
		{ "hello world", 6, 0 },
		{ "hello world", 8, 6 },
		{ "hello world", 11, 6 },
		{ "hello world   ", 14, 6 },
		{ "hello   world", 13, 8 },
		{ "   ", 3, 0 },
		{ "hello, world", 12, 7 },
		{ "www.example.com", 15, 12 },
		{ "안녕! 😊 세상", 8, 6 },
		{ "❤️👍 skvělá knihovna 👍❤️", 18, 11 },
		{ "a e\u0301 b", 6, 5 },
		{ "hi 🙂 world", 10, 5 },
	};
	foreach (c : cases)
	{
		sz got = text_selection::ccursor_previous_word(c.text, ccursor::new(c.cursor)).index;
		assert(got == c.expected, "text=%s, cursor=%s, got=%s, expected=%s", c.text, c.cursor, got, c.expected);
	}
	// "hi 👨‍👩‍👧‍👦 world": a ZWJ family emoji is one grapheme.
	String family = "hi \U0001F468\u200D\U0001F469\u200D\U0001F467\u200D\U0001F466 world";
	sz n = epaint::char_count(family);
	assert(text_selection::ccursor_previous_word(family, ccursor::new(n)).index == n - 5);
}

fn void cursor_range_helpers() @test
{
	String text = "hello world";
	CCursorRange r = { ccursor::new(8), ccursor::new(2) };
	assert(!r.is_sorted());
	assert(r.slice_str(text) == "llo wo");
	assert(r.as_sorted_char_range() == (CharRange){ 2, 8 });
	assert(r.contains(ccursor_range::two(ccursor::new(3), ccursor::new(5))));
	assert(!ccursor_range::two(ccursor::new(2), ccursor::new(8)).is_sorted() && ((CCursorRange){ ccursor::new(2), ccursor::new(8) }).is_sorted());
	assert(@catch(r.single()));
	assert(ccursor_range::one(ccursor::new(4)).single()!!.index == 4);
	CCursorRange all = ccursor_range::select_all_str(text);
	assert(all.slice_str(text) == text);
}

fn void text_cursor_state_char_range() @test
{
	TextCursorState s = text_cursor_state::default_();
	assert(s.is_empty() && @catch(s.char_range()));
	CCursorRange r = ccursor_range::two(ccursor::new(1), ccursor::new(3));
	s.set_char_range(&r);
	assert(!s.is_empty() && same_range(s.char_range()!!, r));
	s.clear();
	assert(s.is_empty());
}

// ---------------------------------------------------------------------------
// Undoer

fn void undoer_algorithm() @test
{
	undoer::Undoer{int} u = undoer::default_{int}();
	defer u.free();
	int s = 1;
	u.feed_state(0.0, &s);
	assert(u.undo_count() == 1 && !u.has_undo(&s));
	s = 2;
	u.feed_state(0.5, &s);  // starts a flux
	assert(u.is_in_flux() && u.undo_count() == 1);
	u.feed_state(1.0, &s);  // not stable yet
	assert(u.undo_count() == 1);
	u.feed_state(1.6, &s);  // stable for more than a second
	assert(u.undo_count() == 2);
	assert(u.has_undo(&s));
	int* prev = u.undo(&s)!!;
	assert(*prev == 1 && u.redo_count() == 1);
	s = 1;
	assert(u.has_redo(&s));
	int* next = u.redo(&s)!!;
	assert(*next == 2);
	// Something new clears the redo stack:
	s = 2;
	u.undo(&s)!!;
	s = 7;
	u.feed_state(10.0, &s);
	assert(u.redo_count() == 0);
	// Auto save while continuously changing:
	for (int i = 0; i < 40; i++)
	{
		s = 100 + i;
		u.feed_state(11.0 + i, &s);
	}
	assert(u.undo_count() == 2, "one auto save after 30 s of changes: %s", u.undo_count());
	undoer::Undoer{int} c = u.clone();
	defer c.free();
	assert(c.undo_count() == u.undo_count());
}

// ---------------------------------------------------------------------------
// Headless widget tests

struct SliderRun
{
	float value;
	int ivalue;
	double low;
	double high;
	Rect rect;
	Rect range_rect;
	bool changed;
}

fn void slider_run_ui(Context* ctx, void* user)
{
	SliderRun* s = user;
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		SliderRun* s = user;
		Response r = slider::new(&s.value, 0.0f, 10.0f).step_by(0.5).show_value(false).ui(ui);
		s.rect = r.rect;
		s.changed |= r.changed();
		slider::new(&s.ivalue, 0, 10).ui(ui);
		Response rr = range_slider::new(&s.low, &s.high, 0.0, 100.0).show_value(false).ui(ui);
		s.range_rect = rr.rect;
	}, s);
}

fn void slider_steps_and_clamps() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	SliderRun s = { .value = 20.0f, .ivalue = 3, .low = 10.0, .high = 90.0 };
	h.frame(&slider_run_ui, &s);
	assert(s.value == 10.0f, "existing values are clamped by default: %s", s.value);
	assert(s.ivalue == 3);
	// Press near the left end: the value snaps to the step grid.
	h.click({ s.rect.min.x + s.rect.width() * 0.26f, s.rect.center().y }, &slider_run_ui, &s);
	assert((s.value % 0.5f) == 0.0f, "on the step grid: %s", s.value);
	assert(s.value > 1.0f && s.value < 4.0f, "%s", s.value);
	assert(s.changed);
	// Range slider: press near the right end moves the high handle only.
	h.click({ s.range_rect.max.x - 1.0f, s.range_rect.center().y }, &slider_run_ui, &s);
	assert(s.high > 95.0 && s.low == 10.0, "%s %s", s.low, s.high);
	h.click({ s.range_rect.min.x + 1.0f, s.range_rect.center().y }, &slider_run_ui, &s);
	assert(s.low < 5.0 && s.high > 95.0, "%s %s", s.low, s.high);
}

fn double gamma_get_set(double* v, void* user)
{
	double* g = user;
	if (v) *g = *v;
	return *g;
}

struct DragRun
{
	double value;
	int count;
	double gamma;
	Rect rect;
	Id id;
	bool changed;
}

fn void drag_run_ui(Context* ctx, void* user)
{
	DragRun* d = user;
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		DragRun* d = user;
		Response r = drag_value::new(&d.value).range(0.0, 50.0).speed(1.0).ui(ui);
		d.rect = r.rect;
		d.id = r.id;
		d.changed |= r.changed();
		drag_value::new(&d.count).ui(ui);
		slider::from_get_set(0.0, 1.0, &gamma_get_set, &d.gamma).ui(ui);
	}, d);
}

fn void drag_value_click_type_and_drag() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	DragRun d = { .value = 5.0, .count = 2, .gamma = 0.5 };
	h.frame(&drag_run_ui, &d);
	// Click: enter edit mode with everything selected, then type a value and press enter.
	h.click(d.rect.center(), &drag_run_ui, &d);
	assert(h.ctx.memory().has_focus(d.id), "clicking a DragValue focuses it");
	h.type_text("42");
	h.frame(&drag_run_ui, &d);
	assert(d.value == 42.0, "updates while editing: %s", d.value);
	h.type_text("0");
	h.frame(&drag_run_ui, &d);
	assert(d.value == 50.0, "typed values are clamped to the range: %s", d.value);
	h.key(ESCAPE);
	h.frame(&drag_run_ui, &d);
	h.frame(&drag_run_ui, &d);
	assert(!h.ctx.memory().has_focus(d.id));
	// Drag to the left: the value decreases.
	d.changed = false;
	Pos2 c = d.rect.center();
	h.press(c);
	h.frame(&drag_run_ui, &d);
	for (int i = 1; i <= 5; i++)
	{
		h.move_to(c - (Vec2){ (float)i * 4.0f, 0.0f });
		h.frame(&drag_run_ui, &d);
	}
	h.release_pointer();
	h.frame(&drag_run_ui, &d);
	assert(d.value < 50.0, "dragging left decreases the value: %s", d.value);
	assert(d.changed);
	assert(d.gamma == 0.5, "a get/set slider reads its value through the function");
}

struct IntDragRun
{
	int value;
	Rect rect;
}

fn void int_drag_run_ui(Context* ctx, void* user)
{
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		IntDragRun* d = user;
		d.rect = drag_value::new(&d.value).ui(ui).rect;
	}, user);
}

<* Rust stores a typed fraction into an integer with `Numeric::from_f64` (`as`), which truncates: 12.7 becomes 12. *>
fn void int_drag_value_truncates_a_typed_fraction() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	IntDragRun d = { .value = 5 };
	h.frame(&int_drag_run_ui, &d);
	h.click(d.rect.center(), &int_drag_run_ui, &d);
	h.type_text("12.7");
	h.key(ENTER);
	h.frame(&int_drag_run_ui, &d);
	h.frame(&int_drag_run_ui, &d);
	assert(d.value == 12, "a typed 12.7 is truncated like Rust's `as i32`: %s", d.value);

	// The same goes for `Numeric.set` directly, saturating at the type's range.
	int i;
	Numeric n = egui::numeric(&i);
	n.set(-3.9);
	assert(i == -3, "%s", i);
	n.set(1e20);
	assert(i == int::max, "%s", i);
	char c;
	Numeric nc = egui::numeric(&c);
	nc.set(255.9);
	assert(c == 255, "%s", c);
}

struct TextRun
{
	DString text;
	DString notes;
	Rect rect;
	Rect notes_rect;
	Id notes_id;
	TextEditOutput out;
	bool password;
	sz limit;
}

fn void text_run_ui(Context* ctx, void* user)
{
	TextRun* t = user;
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		TextRun* t = user;
		t.out = text_edit::singleline(&t.text).password(t.password).char_limit(t.limit).hint_text("name").show(ui);
		t.rect = t.out.response.rect;
		Response r = text_edit::multiline(&t.notes).id_salt("notes").ui(ui);
		t.notes_rect = r.rect;
		t.notes_id = r.id;
	}, t);
}

fn void text_edit_char_limit_undo_and_state() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	TextRun t = { .limit = 5 };
	t.text.init(mem);
	t.notes.init(mem);
	defer { t.text.free(); t.notes.free(); }
	h.frame(&text_run_ui, &t);
	assert(t.out.galley != null);
	h.click(t.rect.center(), &text_run_ui, &t);
	assert(t.out.response.has_focus());
	h.type_text("abcdefgh");
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "abcde", "char limit: %s", t.text.str_view());
	assert(t.out.has_cursor_range && t.out.cursor_range.primary.index == 5);
	TextEditState state = text_edit::load_state(&h.ctx, t.out.response.id)!!;
	assert(same_range(state.cursor.char_range()!!, ccursor_range::one(ccursor::new(5))));
	// Undo goes back to the empty text.
	h.time += 2.0; // let the edit settle
	h.frame(&text_run_ui, &t);
	h.key(Z, modifiers::COMMAND);
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "", "undo: %s", t.text.str_view());
	h.key(Z, { .shift = true, .command = true });
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "abcde", "redo: %s", t.text.str_view());
	// The undoer can be inspected and cleared.
	state = text_edit::load_state(&h.ctx, t.out.response.id)!!;
	TextEditUndoer u = state.undoer();
	assert(u.undo_count() >= 1);
	u.free();
	state.clear_undoer();
	TextEditUndoer cleared = state.undoer();
	assert(cleared.undo_count() == 0);
	cleared.free();
	// Programmatic selection through the state:
	CCursorRange sel = ccursor_range::two(ccursor::new(1), ccursor::new(3));
	state.cursor.set_char_range(&sel);
	state.store(&h.ctx, t.out.response.id);
	h.type_text("X");
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "aXde", "typing replaces the selection: %s", t.text.str_view());
}

fn void text_edit_password_and_multiline() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	TextRun t = { .limit = sz::max, .password = true };
	t.text.init(mem);
	t.notes.init(mem);
	defer { t.text.free(); t.notes.free(); }
	t.text.append("secret");
	h.frame(&text_run_ui, &t);
	assert(t.out.galley.text() == "••••••", "password: %s", t.out.galley.text());
	// Multiline: Enter inserts a newline, Tab moves focus by default.
	h.click(t.notes_rect.center(), &text_run_ui, &t);
	assert(h.ctx.memory().has_focus(t.notes_id));
	h.type_text("a");
	h.key(ENTER);
	h.type_text("b");
	h.frame(&text_run_ui, &t);
	assert(t.notes.str_view() == "a\nb", "%s", t.notes.str_view());
	h.key(BACKSPACE);
	h.key(BACKSPACE);
	h.frame(&text_run_ui, &t);
	assert(t.notes.str_view() == "a", "%s", t.notes.str_view());
}

<* IME events: the pre-edit text is inserted and selected (as a composition), replaced by later pre-edits, and
   replaced by the committed text. *>
fn void text_edit_ime_preedit_and_commit() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	TextRun t = { .limit = sz::max };
	t.text.init(mem);
	t.notes.init(mem);
	defer { t.text.free(); t.notes.free(); }
	t.text.append("ab");
	h.frame(&text_run_ui, &t);
	h.click(t.rect.center(), &text_run_ui, &t);
	assert(t.out.response.has_focus());
	// Empty pre-edits without a composition are ignored (they would clear the selection).
	h.raw.events.push(event::ime(ime_event::preedit("".copy(mem))));
	h.raw.events.push(event::ime(ime_event::preedit_with_range("xy".copy(mem), 1, 1)));
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "abxy", "preedit: %s", t.text.str_view());
	TextEditState state = text_edit::load_state(&h.ctx, t.out.response.id)!!;
	assert(state.cursor_purpose.is_ime_composition() && state.cursor_purpose.has_active_range);
	CCursor[2] c = t.out.cursor_range.sorted_cursors();
	assert(c[0].index == 2 && c[1].index == 4);
	// A new pre-edit replaces the old one.
	h.raw.events.push(event::ime(ime_event::preedit("xyz".copy(mem))));
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "abxyz", "preedit 2: %s", t.text.str_view());
	// The commit replaces the pre-edit text and ends the composition.
	h.raw.events.push(event::ime(ime_event::commit("Z".copy(mem))));
	h.frame(&text_run_ui, &t);
	assert(t.text.str_view() == "abZ", "commit: %s", t.text.str_view());
	state = text_edit::load_state(&h.ctx, t.out.response.id)!!;
	assert(state.cursor_purpose.is_selection());
	assert(t.out.cursor_range.is_empty() && t.out.cursor_range.primary.index == 3);
}

fn void text_edit_builder_fields() @test
{
	DString s;
	TextEdit e = text_edit::singleline(&s);
	assert(!e.multiline_ && e.clip_text_ && e.desired_height_rows == 1);
	assert(e.get_event_filter().horizontal_arrows && !e.get_event_filter().tab);
	e = e.prefix("a").prefix("b").suffix("c").suffix("d");
	assert(e.prefix_ == "ba" && e.suffix_ == "cd");
	e = e.horizontal_align(CENTER).vertical_align(MAX);
	assert(e.align_ == (Align2){ CENTER, MAX });
	e = e.return_key(null);
	assert(!e.has_return_key);
	KeyboardShortcut k = { modifiers::SHIFT, ENTER };
	e = e.return_key(&k);
	assert(e.has_return_key && e.return_key_.logical_key == ENTER);
	TextEdit m = text_edit::multiline(&s).code_editor().clip_text(true);
	assert(m.multiline_ && !m.clip_text_ && m.get_event_filter().tab);
	assert(m.font_selection.kind == STYLE);
}

struct CompletionRun
{
	DString text;
	CompletionOutput out;
	Rect rect;
	int accepted;
}

fn Suggestion[] suggest_commands(CompletionQuery* query, void* user)
{
	if (!query.is_at_start()) return {};
	List{Suggestion} out;
	out.tinit();
	foreach (c : (String[]){ "/help", "/clear", "/quit" })
	{
		if (c.starts_with(query.word)) out.push(suggestion::new(c).description("cmd"));
	}
	return out.array_view();
}

fn void completion_run_ui(Context* ctx, void* user)
{
	CompletionRun* c = user;
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		CompletionRun* c = user;
		c.out = completion_popup::new(ui.make_persistent_id("prompt")).show(ui, text_edit::singleline(&c.text), &suggest_commands);
		c.rect = c.out.text_edit.response.rect;
		if (c.out.has_accepted) c.accepted++;
	}, c);
}

fn void completion_popup_accepts_with_keys() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	CompletionRun c;
	c.text.init(mem);
	defer c.text.free();
	h.frame(&completion_run_ui, &c);
	h.click(c.rect.center(), &completion_run_ui, &c);
	h.type_text("/");
	h.frame(&completion_run_ui, &c);
	assert(c.out.is_open, "suggestions for '/'");
	h.frame(&completion_run_ui, &c);
	h.key(ARROW_DOWN);
	h.frame(&completion_run_ui, &c);
	h.key(ENTER);
	h.frame(&completion_run_ui, &c);
	assert(c.accepted == 1);
	assert(c.text.str_view() == "/clear", "accepted the second suggestion: %s", c.text.str_view());
	assert(!c.out.is_open);
}

struct ColorRun
{
	Color32 c32;
	Hsva hsva;
	char[<3>] srgb;
	float[<3>] rgb;
	float[<4>] rgba;
	float angle;
	Rect button;
}

fn void color_run_ui(Context* ctx, void* user)
{
	ColorRun* c = user;
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		ColorRun* c = user;
		c.button = ui.color_edit_button_srgb(&c.srgb).rect;
		ui.color_edit_button_hsva(&c.hsva);
		ui.color_edit_button_rgb(&c.rgb);
		ui.color_edit_button_rgba_unmultiplied(&c.rgba);
		ui.color_edit_button_srgba(&c.c32);
		color_picker::show_color(ui, c.c32, { 20, 20 });
		ui.drag_angle(&c.angle);
		ui.drag_angle_tau(&c.angle);
	}, c);
}

fn void color_buttons_and_angles_keep_values() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	ColorRun c = { .c32 = { 10, 20, 30, 255 }, .hsva = { 0.5f, 0.5f, 0.5f, 1.0f }, .srgb = { 1, 2, 3 }, .rgb = { 0.25f, 0.5f, 0.75f },
	               .rgba = { 0.1f, 0.2f, 0.3f, 0.5f }, .angle = 1.0f };
	h.frame(&color_run_ui, &c);
	h.frame(&color_run_ui, &c);
	assert(c.srgb == (char[<3>]){ 1, 2, 3 });
	assert(c.c32 == (Color32){ 10, 20, 30, 255 });
	assert(c.angle == 1.0f);
	// Clicking the button opens the picker popup.
	h.click(c.button.center(), &color_run_ui, &c);
	h.frame(&color_run_ui, &c);
	assert(c.srgb == (char[<3>]){ 1, 2, 3 }, "opening the picker does not change the color");
}

fn void color_picker_hsva_2d_reports_no_change() @test
{
	EditHarness h;
	h.init();
	defer h.free();
	Hsva hsva = { 0.25f, 0.5f, 0.75f, 1.0f };
	bool changed = true;
	Hsva* hp = &hsva;
	void*[2] data = { hp, &changed };
	h.frame(fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			void*[2]* d = user;
			*(bool*)(*d)[1] = color_picker::color_picker_hsva_2d(ui, (Hsva*)(*d)[0], OPAQUE);
		}, user);
	}, &data);
	assert(!changed);
}

fn void label_selection_state_clear() @test
{
	LabelSelectionState s;
	defer s.free();
	assert(!s.has_selection());
	ViewportLabelSelectionState state = viewport_label_selection_state::default_();
	state.has_selection_ = true;
	state.selection.primary.ccursor = ccursor::new(0);
	state.selection.secondary.ccursor = ccursor::new(2);
	s.states.init(mem);
	s.states.set(viewport_id::ROOT, state);
	assert(s.has_selection());
	s.clear_selection();
	assert(!s.has_selection());
}
