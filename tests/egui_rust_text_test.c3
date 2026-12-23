// Ports of the inline `#[test]` functions of egui's text, embedded view and atoms modules.
module egui_rust_text_test;
import egui, emath, ecolor, epaint, std::io, std::time, std::math @norecurse;

// ---------------------------------------------------------------------------
// Helpers

struct ViewHarness
{
	Context ctx;
	RawInput raw;
}

fn void ViewHarness.init(&self, bool screen_rect = true)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	if (screen_rect) self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void ViewHarness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput ViewHarness.run(&self, UiFn add, void* user = null) => self.ctx.run_ui(&self.raw, add, user);

<* Runs three passes of `add` and returns the views of the last one (Rust: `views_of`). *>
fn EmbeddedViewOutput[] views_of(ViewHarness* h, UiFn add, void* user = null)
{
	EmbeddedViewOutput[] views;
	for (int i = 0; i < 3; i++) views = h.run(add, user).platform_output.embedded_views;
	return views;
}

struct ViewWith
{
	UiFn more;
	void* user;
}

<* Adds a 400x300 view, then `more`, for three passes; the first view of the last one (Rust: `view_with`). *>
fn EmbeddedViewOutput? view_with(ViewHarness* h, UiFn more = null, void* user = null)
{
	ViewWith w = { more, user };
	EmbeddedViewOutput[] views = views_of(h, fn (Ui* ui, void* data) {
		ViewWith* w = data;
		ui.add(&&embedded_view::new(id::new("view")).size({ 400, 300 }));
		if (w.more) w.more(ui, w.user);
	}, &w);
	if (views.len == 0) return NOT_FOUND~;
	return views[0];
}

fn bool rects_contain(Rect[] rects, Rect r)
{
	foreach (x : rects) if (x.eq(r)) return true;
	return false;
}

// ---------------------------------------------------------------------------
// embedded_view.rs

fn void a_view_alone_has_no_egui_areas() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	EmbeddedViewOutput view = view_with(&h)!!;
	assert(view.egui_paint_areas.len == 0, "%s", view.egui_paint_areas);
	assert(view.egui_input_areas.len == 0, "%s", view.egui_input_areas);
}

fn void a_window_over_a_view_is_an_egui_paint_and_input_area() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	EmbeddedViewOutput view = view_with(&h, fn (Ui* ui, void* user) {
		window::new("Over the view").fixed_pos({ 100, 100 }).show(ui.ctx, fn (Ui* ui, void* user) { ui.label("Hello"); });
	})!!;
	assert(view.egui_paint_areas.len == 1, "%s", view.egui_paint_areas);
	assert(view.egui_paint_areas[0].contains({ 110, 110 }), "%s", view.egui_paint_areas);
	// The window's own interact rect covers all of its contents, and its resize handles reach a little past them,
	// so one input area contains the whole paint area.
	bool found = false;
	foreach (area : view.egui_input_areas) if (area.contains_rect(view.egui_paint_areas[0])) found = true;
	assert(found, "%s / %s", view.egui_input_areas, view.egui_paint_areas);
}

fn void a_modal_takes_all_the_input_of_a_view() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	EmbeddedViewOutput view = view_with(&h, fn (Ui* ui, void* user) {
		modal::new(id::new("modal")).show(ui.ctx, fn (Ui* ui, void* user) { ui.label("Modal"); });
	})!!;
	assert(rects_contain(view.egui_input_areas, view.visible), "%s / %s", view.egui_input_areas, view.visible);
	assert(view.view_input_areas().len == 0, "%s", view.view_input_areas());
}

fn bool view_clears(EmbeddedView view)
{
	ViewHarness h;
	h.init(false);
	defer h.free();
	FullOutput output = h.run(fn (Ui* ui, void* data) {
		ui.add(&&((EmbeddedView*)data).size({ 100, 100 }));
	}, &view);
	assert(output.platform_output.embedded_views[0].side == view.side);
	foreach (&shape : output.shapes.array_view())
	{
		if (shape.shape.kind == CLEAR) return true;
	}
	return false;
}

fn void only_a_view_below_clears_its_rect() @test
{
	EmbeddedView view = embedded_view::new(id::new("view"));
	assert(view_clears(view));
	assert(!view_clears(view.clear(false)));
	assert(!view_clears(view.above()));
	assert(view_clears(view.above().clear(true)));
}

fn void a_view_in_an_invisible_ui_is_not_shown() @test
{
	ViewHarness h;
	h.init(false);
	defer h.free();
	FullOutput output = h.run(fn (Ui* ui, void* data) {
		ui.set_invisible();
		ui.add(&&embedded_view::new(id::new("view")).size({ 400, 300 }));
	});
	assert(output.platform_output.embedded_views.len == 0);
}

fn void a_clipped_out_view_is_not_shown() @test
{
	ViewHarness h;
	h.init(false);
	defer h.free();
	FullOutput output = h.run(fn (Ui* ui, void* data) {
		ui.set_clip_rect(rect::from_min_size({ 0, 0 }, { 10, 10 }));
		ui.add_space(100);
		ui.add(&&embedded_view::new(id::new("view")).size({ 400, 300 }));
	});
	assert(output.platform_output.embedded_views.len == 0);
}

struct MovedLayer
{
	LayerId layer;
	TSTransform to_global;
}

fn void a_view_in_a_transformed_layer_is_reported_where_it_is_on_screen() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	MovedLayer m = { layer_id::new(MIDDLE, id::new("moved")), ts_transform::new({ 100, 50 }, 2.0f) };
	EmbeddedViewOutput[] views = views_of(&h, fn (Ui* ui, void* data) {
		MovedLayer* m = data;
		ui.ctx.set_transform_layer(m.layer, m.to_global);
		area::new(m.layer.id).order(m.layer.order).fixed_pos({ 10, 20 }).show(ui.ctx, fn (Ui* ui, void* user) {
			ui.add(&&embedded_view::new(id::new("view")).size({ 100, 80 }));
		});
	}, &m);
	Rect in_layer = rect::from_min_size({ 10, 20 }, { 100, 80 });
	assert(views.len >= 1);
	assert(views[0].rect.eq(m.to_global * in_layer), "%s", views[0].rect);
	assert(views[0].visible.eq(m.to_global * in_layer), "%s", views[0].visible);
}

fn void a_button_put_over_a_view_in_its_own_layer_is_not_reported() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	EmbeddedViewOutput view = view_with(&h, fn (Ui* ui, void* user) {
		ui.put(rect::from_min_size({ 50, 50 }, { 80, 20 }), &&button::new("Over the view"));
	})!!;
	// Neither as painted over the view nor as taking its input: the two lists agree.
	assert(view.egui_paint_areas.len == 0, "%s", view.egui_paint_areas);
	assert(view.egui_input_areas.len == 0, "%s", view.egui_input_areas);
}

fn void a_view_in_a_layer_that_is_not_an_area_knows_what_is_above_it() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	EmbeddedViewOutput[] views = views_of(&h, fn (Ui* ui, void* data) {
		LayerId layer = layer_id::new(BACKGROUND, id::new("not an area"));
		ui.scope_builder(ui_builder::new().layer_id(layer), fn (Ui* ui, void* user) {
			ui.add(&&embedded_view::new(id::new("view")).size({ 400, 300 }));
		});
		window::new("Over the view").fixed_pos({ 100, 100 }).show(ui.ctx, fn (Ui* ui, void* user) { ui.label("Hello"); });
	});
	assert(views.len >= 1);
	assert(views[0].egui_paint_areas.len == 1, "%s", views[0].egui_paint_areas);
	assert(views[0].egui_input_areas.len != 0, "%s", views[0].egui_input_areas);
}

fn void painting_to_a_layer_in_front_that_is_not_an_area_is_a_paint_area() @test
{
	ViewHarness h;
	h.init();
	defer h.free();
	// Like the preview of a drag-and-drop.
	Rect painted = rect::from_min_size({ 50, 50 }, { 40, 30 });
	EmbeddedViewOutput view = view_with(&h, fn (Ui* ui, void* data) {
		LayerId layer = layer_id::new(TOOLTIP, id::new("preview"));
		ui.ctx.layer_painter(layer).rect_filled(*(Rect*)data, corner_radius::same(0), color32::RED);
	}, &painted)!!;
	assert(view.egui_paint_areas.len == 1, "%s", view.egui_paint_areas);
	assert(view.egui_paint_areas[0].contains_rect(painted), "%s", view.egui_paint_areas);
	assert(view.egui_input_areas.len == 0, "%s", view.egui_input_areas);
}

// ---------------------------------------------------------------------------
// text_selection/text_cursor_state.rs (`mod test`)

fn void test_next_word_boundary_char_index() @test
{
	// ASCII only
	String text = "abc d3f g_h i-j";
	assert(text_selection::next_word_boundary_char_index(text, 1) == 3);
	assert(text_selection::next_word_boundary_char_index(text, 3) == 7);
	assert(text_selection::next_word_boundary_char_index(text, 9) == 11);
	assert(text_selection::next_word_boundary_char_index(text, 12) == 13);
	assert(text_selection::next_word_boundary_char_index(text, 13) == 15);
	assert(text_selection::next_word_boundary_char_index(text, 15) == 15);

	assert(text_selection::next_word_boundary_char_index("", 0) == 0);
	assert(text_selection::next_word_boundary_char_index("", 1) == 0);

	// ASCII only
	text = "abc.def.ghi";
	assert(text_selection::next_word_boundary_char_index(text, 1) == 3);
	assert(text_selection::next_word_boundary_char_index(text, 3) == 7);
	assert(text_selection::next_word_boundary_char_index(text, 7) == 11);

	// Unicode graphemes, some of which consist of multiple Unicode characters.
	text = "❤️👍 skvělá knihovna 👍❤️";
	assert(text_selection::next_word_boundary_char_index(text, 0) == 2);
	assert(text_selection::next_word_boundary_char_index(text, 2) == 3); // this does not skip the space between thumbs-up and 'skvělá'
	assert(text_selection::next_word_boundary_char_index(text, 6) == 10);
	assert(text_selection::next_word_boundary_char_index(text, 9) == 10);
	assert(text_selection::next_word_boundary_char_index(text, 12) == 19);
	assert(text_selection::next_word_boundary_char_index(text, 15) == 19);
	assert(text_selection::next_word_boundary_char_index(text, 19) == 20);
	assert(text_selection::next_word_boundary_char_index(text, 20) == 21);
}

fn void test_previous_word() @test
{
	String text = "abc def ghi";
	assert(text_selection::ccursor_previous_word(text, ccursor::new(7)).index == 4);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(5)).index == 4);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(4)).index == 0);
	assert(text_selection::ccursor_previous_word(text, ccursor::new(0)).index == 0);
}

fn void test_next_word() @test
{
	String text = "abc def ghi";
	assert(text_selection::ccursor_next_word(text, ccursor::new(0)).index == 3);
	assert(text_selection::ccursor_next_word(text, ccursor::new(3)).index == 7);
	assert(text_selection::ccursor_next_word(text, ccursor::new(7)).index == 11);
	assert(text_selection::ccursor_next_word(text, ccursor::new(11)).index == 11);
}

fn void test_index_conversion_roundtrip() @test
{
	// "é" is 2 bytes, "👍" is 4 bytes.
	String text = "aé👍b";
	assert(epaint::char_count(text) == 4);

	// char -> byte, including the end index
	assert(text_selection::byte_index_from_char_index(text, 0) == 0);
	assert(text_selection::byte_index_from_char_index(text, 1) == 1);
	assert(text_selection::byte_index_from_char_index(text, 2) == 3);
	assert(text_selection::byte_index_from_char_index(text, 3) == 7);
	assert(text_selection::byte_index_from_char_index(text, 4) == 8);
	// Past the end clamps to the byte length:
	assert(text_selection::byte_index_from_char_index(text, 99) == text.len);

	// byte -> char, including the end index
	assert(text_selection::char_index_from_byte_index(text, 0) == 0);
	assert(text_selection::char_index_from_byte_index(text, 1) == 1);
	assert(text_selection::char_index_from_byte_index(text, 3) == 2);
	assert(text_selection::char_index_from_byte_index(text, 7) == 3);
	// The end byte index must map to the character count, not to some byte offset:
	assert(text_selection::char_index_from_byte_index(text, (ByteIndex)text.len) == 4);
	// Past the end clamps to the character count:
	assert(text_selection::char_index_from_byte_index(text, 99) == 4);

	// Empty string:
	assert(text_selection::byte_index_from_char_index("", 0) == 0);
	assert(text_selection::char_index_from_byte_index("", 0) == 0);
}

fn void test_select_word_at() @test
{
	// ccursor_range::two(min, max) sets primary=max, secondary=min
	String text = "hello world";
	CCursorRange range = text_selection::select_word_at(text, ccursor::new(2));
	assert(math::min(range.primary.index, range.secondary.index) == 0);
	assert(math::max(range.primary.index, range.secondary.index) == 5);

	range = text_selection::select_word_at(text, ccursor::new(8));
	assert(math::min(range.primary.index, range.secondary.index) == 6);
	assert(math::max(range.primary.index, range.secondary.index) == 11);
}

fn void test_extend_granular_select_words() @test
{
	String text = "alpha beta gamma";
	CCursorRange anchor = text_selection::select_word_at(text, ccursor::new(8)); // "beta"
	assert(anchor.slice_str(text) == "beta");

	// Dragging forward into "gamma" extends the selection to the end of that word:
	CCursorRange range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(13));
	assert(range.slice_str(text) == "beta gamma", "%s", range.slice_str(text));
	assert(range.primary.index == 16, "primary should be at the pointer end");

	// Dragging backward into "alpha" extends the selection to the start of that word:
	range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(2));
	assert(range.slice_str(text) == "alpha beta", "%s", range.slice_str(text));
	assert(range.primary.index == 0, "primary should be at the pointer end");

	// With the pointer still inside the anchor word, the selection stays the anchor word:
	range = text_selection::extend_granular_select(WORD, anchor, text, ccursor::new(7));
	assert(range.slice_str(text) == "beta", "%s", range.slice_str(text));
}

fn void test_extend_granular_select_lines() @test
{
	String text = "first\nsecond\nthird";
	CCursorRange anchor = text_selection::select_line_at(text, ccursor::new(8)); // "second"
	assert(anchor.slice_str(text) == "second", "%s", anchor.slice_str(text));

	CCursorRange range = text_selection::extend_granular_select(LINE, anchor, text, ccursor::new(15));
	assert(range.slice_str(text) == "second\nthird", "%s", range.slice_str(text));

	range = text_selection::extend_granular_select(LINE, anchor, text, ccursor::new(2));
	assert(range.slice_str(text) == "first\nsecond", "%s", range.slice_str(text));
}

fn void test_word_boundary_large_text_performance() @test
{
	@pool()
	{
		// Before the O(n²) → O(n) fix, this would take minutes on large text.
		DString large;
		large.init(tmem);
		for (int i = 0; i < 200_000; i++) large.append("word "); // ~1MB
		String large_text = large.str_view();
		sz len = epaint::char_count(large_text);

		Clock start = clock::now();

		CCursor next = text_selection::ccursor_next_word(large_text, ccursor::new(len - 10));
		assert(next.index <= len);

		CCursor prev = text_selection::ccursor_previous_word(large_text, ccursor::new(len - 10));
		assert(prev.index < len);

		CCursorRange range = text_selection::select_word_at(large_text, ccursor::new(len - 3));
		CharIndex lo = math::min(range.primary.index, range.secondary.index);
		CharIndex hi = math::max(range.primary.index, range.secondary.index);
		assert(lo < hi, "Expected a non-empty word selection");

		NanoDuration elapsed = start.mark();
		assert(elapsed < (NanoDuration)5_000_000_000, "Word boundary operations on 1MB text took %s ns, expected < 5s", (long)elapsed);
	};
}

// ---------------------------------------------------------------------------
// text_selection/text_cursor_state.rs (`mod tests`)

struct PrevWordCase
{
	String text;
	sz cursor;
	sz expected;
}

fn void test_previous_word_graphemes() @test
{
	PrevWordCase[] cases = {
		{ "", 0, 0 },
		{ "hello", 0, 0 },
		{ "hello", epaint::char_count("hello"), 0 },
		{ "hello world", 6, 0 },
		{ "hello world", 8, 6 },
		{ "hello world", epaint::char_count("hello world"), 6 },
		{ "hello world   ", epaint::char_count("hello world   "), 6 },
		{ "hello   world", epaint::char_count("hello   world"), 8 },
		{ "   ", epaint::char_count("   "), 0 },
		{ "hello, world", epaint::char_count("hello, world"), 7 },
		{ "www.example.com", epaint::char_count("www.example.com"), 12 },
		{ "안녕! 😊 세상", 8, 6 },
		{ "❤️👍 skvělá knihovna 👍❤️", 18, 11 },
		{ "a e\u0301 b", epaint::char_count("a e\u0301 b"), epaint::char_count("a e\u0301 ") },
		{ "hi 🙂 world", epaint::char_count("hi 🙂 world"), epaint::char_count("hi 🙂 ") },
		{ "hi 👨‍👩‍👧‍👦 world", epaint::char_count("hi 👨‍👩‍👧‍👦 world"), epaint::char_count("hi 👨‍👩‍👧‍👦 ") },
	};
	foreach (c : cases)
	{
		CCursor result = text_selection::ccursor_previous_word(c.text, ccursor::new(c.cursor));
		assert(result.index == c.expected, "text=%s, cursor=%d, got=%d, expected=%d", c.text, c.cursor, (sz)result.index, c.expected);
	}
}

// ---------------------------------------------------------------------------
// text_selection/label_text_selection.rs
//
// Skipped: `viewport_passes_only_clean_up_their_own_label_selection` (multi-viewport: the port runs a single
// viewport and `Context.viewport_id` is always ROOT). The cross-label selection is tested in egui_selection_api_test.c3.

// ---------------------------------------------------------------------------
// widgets/text_edit/text_buffer.rs

struct TxtNSel
{
	String text;
	CCursorRange range;
}

<* `input` with one `[` and one `]` marking the selection: the text without them, and the cursor range. *>
fn TxtNSel txt_n_sel(String input)
{
	assert(input.count("[") == 1 && input.count("]") == 1,
		"`input` must contain exactly one `[` and one `]` to indicate the selection (cursor range)");
	sz primary_index = epaint::char_count(input[:input.index_of_char(']')!!]);
	sz secondary_index = epaint::char_count(input[:input.index_of_char('[')!!]);
	String text = input.replace(tmem, "[", "").replace(tmem, "]", "");
	if (primary_index > secondary_index)
	{
		primary_index -= 1;
	}
	else
	{
		secondary_index -= 1;
	}
	return { text, { .primary = ccursor::new(primary_index), .secondary = ccursor::new(secondary_index) } };
}

fn bool ccursor_eq(CCursor a, CCursor b) => a.index == b.index && a.prefer_next_row == b.prefer_next_row;
fn bool range_eq(CCursorRange a, CCursorRange b) => ccursor_eq(a.primary, b.primary) && ccursor_eq(a.secondary, b.secondary);
fn bool txt_n_sel_eq(TxtNSel a, TxtNSel b) => a.text == b.text && range_eq(a.range, b.range);

fn void test_txt_n_sel() @test
{
	assert(txt_n_sel_eq(txt_n_sel("<<L[]R>>"), { "<<LR>>", ccursor_range::one(ccursor::new(3)) }));
	assert(txt_n_sel_eq(txt_n_sel("<<L[_]R>>"), { "<<L_R>>", ccursor_range::two(ccursor::new(3), ccursor::new(4)) }));
	assert(txt_n_sel_eq(txt_n_sel("<<左[_]右>>"), { "<<左_右>>", ccursor_range::two(ccursor::new(3), ccursor::new(4)) }));
	assert(txt_n_sel_eq(txt_n_sel("<<L]_[R>>"), { "<<L_R>>", ccursor_range::two(ccursor::new(4), ccursor::new(3)) }));
}

fn void delete_surrounding_case(TxtNSel input, sz before_chars, sz after_chars, TxtNSel expected)
{
	DString text;
	text.init(tmem);
	text.append(input.text);
	CCursorRange new_cursor_range = ((TextBuffer)&text).delete_surrounding_chars(input.range, before_chars, after_chars);
	assert(text.str_view() == expected.text, "%s != %s", text.str_view(), expected.text);
	assert(range_eq(new_cursor_range, expected.range), "%s: %s", input.text, new_cursor_range);
}

fn void test_delete_surrounding_chars() @test
{
	// 1 byte per char
	delete_surrounding_case(txt_n_sel("<<L[]R>>"), 1, 1, txt_n_sel("<<[]>>"));
	delete_surrounding_case(txt_n_sel("<<L[_]R>>"), 1, 0, txt_n_sel("<<[_]R>>"));
	delete_surrounding_case(txt_n_sel("<<L[_]R>>"), 0, 1, txt_n_sel("<<L[_]>>"));
	delete_surrounding_case(txt_n_sel("<<L[_]R>>"), 1, 1, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<L[__]R>>"), 1, 1, txt_n_sel("<<[__]>>"));
	delete_surrounding_case(txt_n_sel("<<LL[_]RR>>"), 2, 2, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<L]_[R>>"), 1, 0, txt_n_sel("<<]_[R>>"));
	delete_surrounding_case(txt_n_sel("<<L]_[R>>"), 0, 1, txt_n_sel("<<L]_[>>"));
	delete_surrounding_case(txt_n_sel("<<L]_[R>>"), 1, 1, txt_n_sel("<<]_[>>"));

	// 2 bytes per char: `˻` = `0xCB 0xBB`, `˼` = `0xCB 0xBC`
	delete_surrounding_case(txt_n_sel("<<˻[]˼>>"), 1, 1, txt_n_sel("<<[]>>"));
	delete_surrounding_case(txt_n_sel("<<˻[_]˼>>"), 1, 0, txt_n_sel("<<[_]˼>>"));
	delete_surrounding_case(txt_n_sel("<<˻[_]˼>>"), 0, 1, txt_n_sel("<<˻[_]>>"));
	delete_surrounding_case(txt_n_sel("<<˻[_]˼>>"), 1, 1, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<˻[__]˼>>"), 1, 1, txt_n_sel("<<[__]>>"));
	delete_surrounding_case(txt_n_sel("<<˻˻[_]˼˼>>"), 2, 2, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<˻]_[˼>>"), 1, 0, txt_n_sel("<<]_[˼>>"));
	delete_surrounding_case(txt_n_sel("<<˻]_[˼>>"), 0, 1, txt_n_sel("<<˻]_[>>"));
	delete_surrounding_case(txt_n_sel("<<˻]_[˼>>"), 1, 1, txt_n_sel("<<]_[>>"));

	// 3 bytes per char: `左` = `0xE5 0xB7 0xA6`, `右` = `0xE5 0x8F 0xB3`
	delete_surrounding_case(txt_n_sel("<<左[]右>>"), 1, 1, txt_n_sel("<<[]>>"));
	delete_surrounding_case(txt_n_sel("<<左[_]右>>"), 1, 0, txt_n_sel("<<[_]右>>"));
	delete_surrounding_case(txt_n_sel("<<左[_]右>>"), 0, 1, txt_n_sel("<<左[_]>>"));
	delete_surrounding_case(txt_n_sel("<<左[_]右>>"), 1, 1, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<左[__]右>>"), 1, 1, txt_n_sel("<<[__]>>"));
	delete_surrounding_case(txt_n_sel("<<左左[_]右右>>"), 2, 2, txt_n_sel("<<[_]>>"));
	delete_surrounding_case(txt_n_sel("<<左]_[右>>"), 1, 0, txt_n_sel("<<]_[右>>"));
	delete_surrounding_case(txt_n_sel("<<左]_[右>>"), 0, 1, txt_n_sel("<<左]_[>>"));
	delete_surrounding_case(txt_n_sel("<<左]_[右>>"), 1, 1, txt_n_sel("<<]_[>>"));

	// mixed
	delete_surrounding_case(txt_n_sel("<<L˻左[_]R˼右>>"), 3, 3, txt_n_sel("<<[_]>>"));
}

// ---------------------------------------------------------------------------
// widgets/text_edit/completion.rs

fn sz[2] word_range(String text, sz cursor)
{
	CharRange range = egui::word_range_before_cursor(text, cursor, fn bool(uint c, void* user) => egui::is_whitespace_char(c));
	return { range.start, range.end };
}

fn void word_range_before_cursor_works() @test
{
	assert(word_range("", 0) == { 0, 0 });
	assert(word_range("/gr", 3) == { 0, 3 });
	assert(word_range("hello /gr", 9) == { 6, 9 });
	assert(word_range("hello /gr", 6) == { 6, 6 });
	assert(word_range("hello /gr", 8) == { 6, 8 });
	assert(word_range("héllo wörld", 11) == { 6, 11 });

	CharRange range = egui::word_range_before_cursor("a.b", 3, fn bool(uint c, void* user) => c == '.');
	assert(range.start == 2 && range.end == 3);
}

// ---------------------------------------------------------------------------
// widget_text.rs

struct TextAndColor
{
	RichText text;
	Color32 resolved_color;
}

fn void rich_text_color_override_is_explicit() @test
{
	Visuals visuals = visuals::default_();
	visuals.has_override_text_color = true;
	visuals.override_text_color = color32::GREEN;
	TextAndColor[] cases = {
		{ rich_text::new("plain"), visuals.override_text_color },
		{ rich_text::new("strong").strong(), visuals.strong_text_color() },
		{ rich_text::new("weak").weak(), visuals.weak_text_color() },
	};
	foreach (c : cases)
	{
		assert(!@ok(c.text.color_override()));
		assert(c.text.get_text_color(&visuals)!! == c.resolved_color);

		foreach (color : (Color32[]){ color32::RED, color32::TRANSPARENT, color32::PLACEHOLDER })
		{
			RichText colored = c.text.color(color).strong().weak();
			assert(colored.color_override()!! == color);
			assert(colored.get_text_color(&visuals)!! == color);
		}
	}
}

fn void rich_text_color_override_tracks_latest_color() @test
{
	RichText text = rich_text::new("Hello").color(color32::RED);
	assert(text.color_override()!! == color32::RED);

	text = text.color(color32::BLUE);
	assert(text.color_override()!! == color32::BLUE);
	assert(text.text() == "Hello");
}

// Skipped: `ensure_small_widget_text` (asserts Rust's enum/`Arc` memory layout: `size_of::<WidgetText>() ==
// size_of::<String>()`; the C3 `WidgetText` is a flat struct of its styling fields by design).

// ---------------------------------------------------------------------------
// atomics/atoms.rs

fn void collect_atoms() @test
{
	Atoms a = atoms::new("Hello", "World");
	assert(a.len == 2);
	Atoms b = atoms::new("Hi");
	assert(b.len == 1);
	Atoms c = atoms::from_slice({ atom::from("Hi") });
	assert(c.len == 1);
}
