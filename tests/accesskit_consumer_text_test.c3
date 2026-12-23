<*
 Unit tests of accesskit_consumer's text.rs under their Rust names: the text-range tests of `mod tests`, and the tests
 the `inherited_properties!` / `inherited_flags!` macros generate for each text attribute (Rust `mod <getter>` with
 `directly_set`, `set_on_parent`, ...; here `<getter>_directly_set`, ...), written out from one template per Rust macro.
 Not ported: the `#[should_panic]` tests (none in text.rs). C3 additions are marked as such.
*>
module accesskit_consumer_text_test;
import accesskit, accesskit_consumer, std::io;

fn double abs_diff(double a, double b) => a > b ? a - b : b - a;

fn Node n(Role role) => node::new(role, tmem);

<* The id of node `id` of the root tree (Rust: `crate::tests::nid`). *>
macro FullNodeId nid(id) => full_node_id::new((NodeId)id, (TreeIndex)0);

macro NodeRef node_ref(Tree* tree, id) => tree.get_state().node_by_id(nid(id))!!;

fn TreeUpdate new_update(NodeId focus)
{
	TreeUpdate u;
	u.init(tmem);
	u.has_tree = true;
	u.tree = tree_info::new((NodeId)0);
	u.focus = focus;
	return u;
}

fn void assert_rects(Rect[] got, Rect[] expected)
{
	assert(got.len == expected.len, "expected %d rects, got %d", expected.len, got.len);
	foreach (i, r : got)
	{
		Rect e = expected[i];
		assert(abs_diff(r.x0, e.x0) < 1e-6 && abs_diff(r.y0, e.y0) < 1e-6 && abs_diff(r.x1, e.x1) < 1e-6
			&& abs_diff(r.y1, e.y1) < 1e-6, "rect %d: expected %s, got %s", i, e, r);
	}
}

<* `range.text()` of a degenerate range at `pos` extended to the next character end. *>
fn String next_character_text(Position pos)
{
	TextRange range = pos.to_degenerate_range();
	range.set_end(pos.forward_to_character_end());
	return range.text();
}

const TextDecoration TEST_TEXT_DECORATION_1 = { SOLID, { 0, 0, 0, 255 } };
const TextDecoration TEST_TEXT_DECORATION_2 = { DOTTED, { 255, 0, 0, 255 } };
const TextDecoration TEST_TEXT_DECORATION_3 = { DASHED, { 0, 255, 0, 255 } };
const TextDecoration TEST_TEXT_DECORATION_4 = { DOUBLE, { 0, 0, 255, 255 } };

// This was originally based on an actual tree produced by egui but has since been heavily modified by hand to cover
// various test cases.
fn Tree main_multiline_tree(TextSelection* selection = null)
{
	TreeUpdate u = new_update((NodeId)1);
	Node window = n(WINDOW);
	window.set_transform(affine::scale(1.5));
	window.set_children({ (NodeId)1 });
	u.push((NodeId)0, window);

	Node input = n(MULTILINE_TEXT_INPUT);
	input.set_bounds({ 8.0, 31.666664123535156, 296.0, 123.66666412353516 });
	input.set_children({ (NodeId)2, (NodeId)3, (NodeId)4, (NodeId)5, (NodeId)6, (NodeId)7, (NodeId)8, (NodeId)9 });
	input.add_action(FOCUS);
	input.set_text_direction(LEFT_TO_RIGHT);
	if (selection) input.set_text_selection(*selection);
	u.push((NodeId)1, input);

	Node run2 = n(TEXT_RUN);
	run2.set_bounds({ 12.0, 33.666664123535156, 290.9189147949219, 48.33333206176758 });
	// The non-breaking space in the following text is in an arbitrary spot; its only purpose is to test conversion
	// between UTF-8 and UTF-16 indices.
	run2.set_value("This paragraph is\u00a0long enough to wrap ");
	run2.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 1,
		1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 });
	run2.set_character_positions({ 0.0f, 7.3333335f, 14.666667f, 22.0f, 29.333334f, 36.666668f, 44.0f, 51.333332f,
		58.666668f, 66.0f, 73.333336f, 80.666664f, 88.0f, 95.333336f, 102.666664f, 110.0f,
		117.333336f, 124.666664f, 132.0f, 139.33333f, 146.66667f, 154.0f, 161.33333f,
		168.66667f, 176.0f, 183.33333f, 190.66667f, 198.0f, 205.33333f, 212.66667f, 220.0f,
		227.33333f, 234.66667f, 242.0f, 249.33333f, 256.66666f, 264.0f, 271.33334f });
	float[38] widths2;
	foreach (&w : widths2) *w = 7.58557f;
	run2.set_character_widths(&widths2);
	run2.set_word_starts({ 5, 15, 18, 23, 30, 33 });
	u.push((NodeId)2, run2);

	Node run3 = n(TEXT_RUN);
	run3.set_bounds({ 12.0, 48.33333206176758, 34.252257, 63.0 });
	run3.set_value("to ");
	run3.set_character_lengths({ 1, 1, 1 });
	run3.set_character_positions({ 0.0f, 7.3333435f, 14.666687f });
	run3.set_character_widths({ 7.58557f, 7.58557f, 7.58557f });
	run3.set_word_starts({ 0 });
	run3.set_next_on_line((NodeId)4);
	u.push((NodeId)3, run3);

	Node run4 = n(TEXT_RUN);
	run4.set_bounds({ 34.0, 48.33333206176758, 85.58557, 63.0 });
	run4.set_value("another");
	run4.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1 });
	run4.set_character_positions({ 0.0f, 7.333344f, 14.666687f, 22.0f, 29.333344f, 36.666687f, 44.0f });
	run4.set_character_widths({ 7.58557f, 7.58557f, 7.58557f, 7.58557f, 7.58557f, 7.58557f, 7.58557f });
	run4.set_word_starts({ 0 });
	run4.set_underline(TEST_TEXT_DECORATION_1);
	run4.set_previous_on_line((NodeId)3);
	run4.set_next_on_line((NodeId)5);
	u.push((NodeId)4, run4);

	Node run5 = n(TEXT_RUN);
	run5.set_bounds({ 85.33334, 48.33333206176758, 129.5855712890625, 63.0 });
	run5.set_value(" line.\n");
	run5.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1 });
	run5.set_character_positions({ 0.0f, 7.333344f, 14.666687f, 22.0f, 29.333344f, 36.666687f, 44.25226f });
	run5.set_character_widths({ 7.58557f, 7.58557f, 7.58557f, 7.58557f, 7.58557f, 7.58557f, 0.0f });
	run5.set_word_starts({ 1 });
	run5.set_previous_on_line((NodeId)4);
	u.push((NodeId)5, run5);

	Node run6 = n(TEXT_RUN);
	run6.set_bounds({ 12.0, 63.0, 144.25222778320313, 77.66666412353516 });
	run6.set_value("Another paragraph.\n");
	run6.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 });
	run6.set_character_positions({ 0.0f, 7.3333335f, 14.666667f, 22.0f, 29.333334f, 36.666668f, 44.0f, 51.333332f,
		58.666668f, 66.0f, 73.333336f, 80.666664f, 88.0f, 95.333336f, 102.666664f, 110.0f,
		117.333336f, 124.666664f, 132.25223f });
	float[19] widths6;
	foreach (&w : widths6) *w = 7.58557f;
	widths6[18] = 0.0f;
	run6.set_character_widths(&widths6);
	run6.set_word_starts({ 8 });
	u.push((NodeId)6, run6);

	Node run7 = n(TEXT_RUN);
	run7.set_bounds({ 12.0, 77.66666412353516, 12.0, 92.33332824707031 });
	run7.set_value("\n");
	run7.set_character_lengths({ 1 });
	run7.set_character_positions({ 0.0f });
	run7.set_character_widths({ 0.0f });
	u.push((NodeId)7, run7);

	Node run8 = n(TEXT_RUN);
	run8.set_bounds({ 12.0, 92.33332824707031, 158.9188995361328, 107.0 });
	// Use an arbitrary emoji consisting of two code points (combining characters), each of which encodes to two
	// UTF-16 code units, to fully test conversion between UTF-8, UTF-16, and AccessKit character indices.
	run8.set_value("Last non-blank line\U0001f44d\U0001f3fb\n");
	run8.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 8, 1 });
	run8.set_character_positions({ 0.0f, 7.3333335f, 14.666667f, 22.0f, 29.333334f, 36.666668f, 44.0f, 51.333332f,
		58.666668f, 66.0f, 73.333336f, 80.666664f, 88.0f, 95.333336f, 102.666664f, 110.0f,
		117.333336f, 124.666664f, 132.0f, 139.33333f, 146.9189f });
	float[21] widths8;
	foreach (&w : widths8) *w = 7.58557f;
	widths8[20] = 0.0f;
	run8.set_character_widths(&widths8);
	run8.set_word_starts({ 5, 9, 15 });
	u.push((NodeId)8, run8);

	Node run9 = n(TEXT_RUN);
	run9.set_bounds({ 12.0, 107.0, 12.0, 121.66666412353516 });
	run9.set_value("");
	run9.set_character_lengths({});
	run9.set_character_positions({});
	run9.set_character_widths({});
	u.push((NodeId)9, run9);

	return tree::new(&u, true, tmem);
}

fn TextSelection caret(ulong node, usz character_index)
	=> { .anchor = { (NodeId)node, character_index }, .focus = { (NodeId)node, character_index } };

fn TextSelection multiline_end_selection() => caret(9, 0);
fn TextSelection multiline_past_end_selection() => caret(9, 3);
fn TextSelection multiline_wrapped_line_end_selection() => caret(2, 38);
fn TextSelection multiline_first_line_middle_selection() => caret(2, 5);
fn TextSelection multiline_second_line_middle_selection() => caret(4, 3);

fn Tree multiline_tree_with(TextSelection selection) => main_multiline_tree(&selection);

const Rect LINE_1 = { 18.0, 50.499996185302734, 436.3783721923828, 72.49999809265137 };
const Rect LINE_2_TO = { 18.0, 72.49999809265137, 51.3783855, 94.5 };
const Rect LINE_2_ANOTHER = { 51.0, 72.49999809265137, 128.378355, 94.5 };
const Rect LINE_2_LINE = { 128.00001, 72.49999809265137, 194.37835693359375, 94.5 };
const Rect LINE_3 = { 18.0, 94.5, 216.3783416748047, 116.49999618530273 };
const Rect LINE_4 = { 18.0, 116.49999618530273, 18.0, 138.49999237060547 };
const Rect LINE_5 = { 18.0, 138.49999237060547, 238.37834930419922, 160.5 };

fn void supports_text_ranges() @test
{
	Tree tree = main_multiline_tree();
	assert(!node_ref(&tree, 0).supports_text_ranges());
	assert(node_ref(&tree, 1).supports_text_ranges());
}

fn void multiline_document_range() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	TextRange range = node.document_range();
	Position start = range.start_position();
	assert(start.is_word_start());
	assert(start.is_line_start());
	assert(!start.is_line_end());
	assert(start.is_paragraph_start());
	assert(start.is_document_start());
	assert(!start.is_document_end());
	Position end = range.end_position();
	assert(start.lt(&end));
	assert(end.is_word_start());
	assert(end.is_line_start());
	assert(end.is_line_end());
	assert(end.is_paragraph_start());
	assert(!end.is_document_start());
	assert(end.is_document_end());
	assert(range.text() == "This paragraph is\u00a0long enough to wrap to another line.\nAnother paragraph.\n\nLast non-blank line\U0001f44d\U0001f3fb\n");
	assert_rects(range.bounding_boxes(), { LINE_1, LINE_2_TO, LINE_2_ANOTHER, LINE_2_LINE, LINE_3, LINE_4, LINE_5 });
}

fn void multiline_document_range_to_first_format_change() @test
{
	Tree tree = main_multiline_tree();
	TextRange range = node_ref(&tree, 1).document_range();
	range.set_end(range.start_position().forward_to_format_end());
	assert(range.text() == "This paragraph is\u00a0long enough to wrap to ");
	assert_rects(range.bounding_boxes(), { LINE_1, LINE_2_TO });
}

fn void multiline_document_range_from_last_format_change() @test
{
	Tree tree = main_multiline_tree();
	TextRange range = node_ref(&tree, 1).document_range();
	range.set_start(range.end_position().backward_to_format_start());
	assert(range.text() == " line.\nAnother paragraph.\n\nLast non-blank line\U0001f44d\U0001f3fb\n");
	assert_rects(range.bounding_boxes(), { LINE_2_LINE, LINE_3, LINE_4, LINE_5 });
}

fn void multiline_end_degenerate_range() @test
{
	Tree tree = multiline_tree_with(multiline_end_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(pos.is_word_start());
	assert(pos.is_line_start());
	assert(pos.is_line_end());
	assert(pos.is_paragraph_start());
	assert(!pos.is_document_start());
	assert(pos.is_document_end());
	assert(range.text() == "");
	assert_rects(range.bounding_boxes(), { { 18.0, 160.5, 18.0, 182.49999618530273 } });
}

fn void multiline_wrapped_line_end_range() @test
{
	Tree tree = multiline_tree_with(multiline_wrapped_line_end_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_word_start());
	assert(!pos.is_line_start());
	assert(pos.is_line_end());
	assert(!pos.is_paragraph_start());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	assert(range.text() == "");
	assert_rects(range.bounding_boxes(), { { 436.3783721923828, 50.499996185302734, 436.3783721923828, 72.49999809265137 } });
	Position char_end_pos = pos.forward_to_character_end();
	TextRange line_start_range = range;
	line_start_range.set_end(char_end_pos);
	assert(!line_start_range.is_degenerate());
	assert(line_start_range.start_position().is_line_start());
	assert(line_start_range.text() == "t");
	assert_rects(line_start_range.bounding_boxes(), { { 18.0, 72.49999809265137, 29.378354787826538, 94.5 } });
	Position prev_char_pos = pos.backward_to_character_start();
	TextRange prev_char_range = range;
	prev_char_range.set_start(prev_char_pos);
	assert(!prev_char_range.is_degenerate());
	assert(prev_char_range.end_position().is_line_end());
	assert(prev_char_range.text() == " ");
	assert_rects(prev_char_range.bounding_boxes(), { { 425.00001525878906, 50.499996185302734, 436.3783721923828, 72.49999809265137 } });
	assert(prev_char_pos.forward_to_character_end().is_line_end());
	assert(prev_char_pos.forward_to_word_end().is_line_end());
	assert(prev_char_pos.forward_to_line_end().is_line_end());
	assert(prev_char_pos.forward_to_character_start().is_line_start());
	assert(prev_char_pos.forward_to_word_start().is_line_start());
	assert(prev_char_pos.forward_to_line_start().is_line_start());
}

fn void multiline_find_line_ends_from_middle() @test
{
	Tree tree = multiline_tree_with(multiline_second_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_line_start());
	assert(!pos.is_line_end());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	Position line_start = pos.backward_to_line_start();
	range.set_start(line_start);
	Position line_end = line_start.forward_to_line_end();
	range.set_end(line_end);
	assert(!range.is_degenerate());
	assert(range.start_position().is_line_start());
	assert(range.end_position().is_line_end());
	assert(range.text() == "to another line.\n");
	assert_rects(range.bounding_boxes(), { LINE_2_TO, LINE_2_ANOTHER, LINE_2_LINE });
	assert(line_start.forward_to_line_start().is_line_start());
}

fn void multiline_find_wrapped_line_ends_from_middle() @test
{
	Tree tree = multiline_tree_with(multiline_first_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_line_start());
	assert(!pos.is_line_end());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	Position line_start = pos.backward_to_line_start();
	range.set_start(line_start);
	Position line_end = line_start.forward_to_line_end();
	range.set_end(line_end);
	assert(!range.is_degenerate());
	assert(range.start_position().is_line_start());
	assert(range.end_position().is_line_end());
	assert(range.text() == "This paragraph is\u00a0long enough to wrap ");
	assert_rects(range.bounding_boxes(), { LINE_1 });
	assert(line_start.forward_to_line_start().is_line_start());
}

fn void multiline_find_paragraph_ends_from_middle() @test
{
	Tree tree = multiline_tree_with(multiline_second_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_paragraph_start());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	Position paragraph_start = pos.backward_to_paragraph_start();
	range.set_start(paragraph_start);
	Position paragraph_end = paragraph_start.forward_to_paragraph_end();
	range.set_end(paragraph_end);
	assert(!range.is_degenerate());
	assert(range.start_position().is_paragraph_start());
	assert(range.end_position().is_paragraph_end());
	assert(range.text() == "This paragraph is\u00a0long enough to wrap to another line.\n");
	assert_rects(range.bounding_boxes(), { LINE_1, LINE_2_TO, LINE_2_ANOTHER, LINE_2_LINE });
	assert(paragraph_start.forward_to_paragraph_start().is_paragraph_start());
}

fn void multiline_find_format_ends_from_middle() @test
{
	Tree tree = multiline_tree_with(multiline_second_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_format_start());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	Position format_start = pos.backward_to_format_start();
	range.set_start(format_start);
	Position format_end = pos.forward_to_format_end();
	range.set_end(format_end);
	assert(!range.is_degenerate());
	assert(range.text() == "another");
	assert_rects(range.bounding_boxes(), { LINE_2_ANOTHER });
}

fn void multiline_find_word_ends_from_middle() @test
{
	Tree tree = multiline_tree_with(multiline_second_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	assert(range.is_degenerate());
	Position pos = range.start_position();
	assert(!pos.is_word_start());
	assert(!pos.is_document_start());
	assert(!pos.is_document_end());
	Position word_start = pos.backward_to_word_start();
	range.set_start(word_start);
	Position word_end = word_start.forward_to_word_end();
	Position word_end2 = pos.forward_to_word_end();
	assert(word_end == word_end2);
	Position word_start2 = word_end.backward_to_word_start();
	assert(word_start == word_start2);
	range.set_end(word_end);
	assert(!range.is_degenerate());
	assert(range.text() == "another ");
	assert_rects(range.bounding_boxes(), { LINE_2_ANOTHER, { 128.00001, 72.49999809265137, 139.37836478782654, 94.5 } });
}

fn void text_position_at_point() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);

	assert(node.text_position_at_point(point::new(8.0, 31.666664123535156)).is_document_start());
	assert(node.text_position_at_point(point::new(12.0, 33.666664123535156)).is_document_start());
	assert(node.text_position_at_point(point::new(16.0, 40.0)).is_document_start());

	{
		Position pos = node.text_position_at_point(point::new(144.0, 40.0));
		assert(!pos.is_document_start());
		assert(!pos.is_document_end());
		assert(!pos.is_line_end());
		assert(next_character_text(pos) == "l");
	}
	{
		Position pos = node.text_position_at_point(point::new(150.0, 40.0));
		assert(!pos.is_document_start());
		assert(!pos.is_document_end());
		assert(!pos.is_line_end());
		assert(next_character_text(pos) == "l");
	}
	{
		Position pos = node.text_position_at_point(point::new(291.0, 40.0));
		assert(!pos.is_document_start());
		assert(!pos.is_document_end());
		assert(pos.is_line_end());
		TextRange range = pos.to_degenerate_range();
		range.set_start(pos.backward_to_word_start());
		assert(range.text() == "wrap ");
	}
	{
		Position pos = node.text_position_at_point(point::new(12.0, 50.0));
		assert(!pos.is_document_start());
		assert(pos.is_line_start());
		assert(!pos.is_paragraph_start());
		TextRange range = pos.to_degenerate_range();
		range.set_end(pos.forward_to_word_end());
		assert(range.text() == "to ");
	}
	{
		Position pos = node.text_position_at_point(point::new(130.0, 50.0));
		assert(!pos.is_document_start());
		assert(!pos.is_document_end());
		assert(pos.is_line_end());
		TextRange range = pos.to_degenerate_range();
		range.set_start(pos.backward_to_word_start());
		assert(range.text() == "line.\n");
	}
	{
		Position pos = node.text_position_at_point(point::new(12.0, 80.0));
		assert(!pos.is_document_start());
		assert(!pos.is_document_end());
		assert(pos.is_line_end());
		TextRange range = pos.to_degenerate_range();
		range.set_start(pos.backward_to_line_start());
		assert(range.text() == "\n");
	}
	assert(node.text_position_at_point(point::new(12.0, 120.0)).is_document_end());
	assert(node.text_position_at_point(point::new(250.0, 122.0)).is_document_end());
}

fn void to_global_usv_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	TextRange range = node.document_range();
	assert(range.start_position().to_global_usv_index() == 0);
	assert(range.end_position().to_global_usv_index() == 97);
	Position pos = range.start_position().forward_to_line_end();
	assert(pos.to_global_usv_index() == 38);
	pos = range.start_position().forward_to_line_start();
	assert(pos.to_global_usv_index() == 38);
	pos = pos.forward_to_character_start();
	assert(pos.to_global_usv_index() == 39);
	pos = pos.forward_to_line_start();
	assert(pos.to_global_usv_index() == 55);
}

fn void to_global_utf16_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	TextRange range = node.document_range();
	assert(range.start_position().to_global_utf16_index() == 0);
	assert(range.end_position().to_global_utf16_index() == 99);
	Position pos = range.start_position().forward_to_line_end();
	assert(pos.to_global_utf16_index() == 38);
	pos = range.start_position().forward_to_line_start();
	assert(pos.to_global_utf16_index() == 38);
	pos = pos.forward_to_character_start();
	assert(pos.to_global_utf16_index() == 39);
	pos = pos.forward_to_line_start();
	assert(pos.to_global_utf16_index() == 55);
}

fn void to_line_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	TextRange range = node.document_range();
	assert(range.start_position().to_line_index() == 0);
	assert(range.end_position().to_line_index() == 5);
	Position pos = range.start_position().forward_to_line_end();
	assert(pos.to_line_index() == 0);
	pos = range.start_position().forward_to_line_start();
	assert(pos.to_line_index() == 1);
	pos = pos.forward_to_character_start();
	assert(pos.to_line_index() == 1);
	assert(pos.forward_to_line_end().to_line_index() == 1);
	pos = pos.forward_to_line_start();
	assert(pos.to_line_index() == 2);
}

fn void line_range_from_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	assert(node.line_range_from_index(0)!!.text() == "This paragraph is\u00a0long enough to wrap ");
	assert(node.line_range_from_index(1)!!.text() == "to another line.\n");
	assert(node.line_range_from_index(2)!!.text() == "Another paragraph.\n");
	assert(node.line_range_from_index(3)!!.text() == "\n");
	assert(node.line_range_from_index(4)!!.text() == "Last non-blank line\U0001f44d\U0001f3fb\n");
	assert(node.line_range_from_index(5)!!.text() == "");
	assert(!@ok(node.line_range_from_index(6)));
}

fn void text_position_from_global_usv_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	assert(node.text_position_from_global_usv_index(0)!!.is_document_start());
	assert(next_character_text(node.text_position_from_global_usv_index(17)!!) == "\u00a0");
	assert(next_character_text(node.text_position_from_global_usv_index(18)!!) == "l");
	assert(next_character_text(node.text_position_from_global_usv_index(37)!!) == " ");
	{
		Position pos = node.text_position_from_global_usv_index(38)!!;
		assert(!pos.is_paragraph_start());
		assert(pos.is_line_start());
		assert(next_character_text(pos) == "t");
	}
	assert(next_character_text(node.text_position_from_global_usv_index(54)!!) == "\n");
	{
		Position pos = node.text_position_from_global_usv_index(55)!!;
		assert(pos.is_paragraph_start());
		assert(pos.is_line_start());
		assert(next_character_text(pos) == "A");
	}
	for (usz i = 94; i <= 95; i++)
	{
		assert(next_character_text(node.text_position_from_global_usv_index(i)!!) == "\U0001f44d\U0001f3fb");
	}
	assert(next_character_text(node.text_position_from_global_usv_index(96)!!) == "\n");
	assert(node.text_position_from_global_usv_index(97)!!.is_document_end());
	assert(!@ok(node.text_position_from_global_usv_index(98)));
}

fn void text_position_from_global_utf16_index() @test
{
	Tree tree = main_multiline_tree();
	NodeRef node = node_ref(&tree, 1);
	assert(node.text_position_from_global_utf16_index(0)!!.is_document_start());
	assert(next_character_text(node.text_position_from_global_utf16_index(17)!!) == "\u00a0");
	assert(next_character_text(node.text_position_from_global_utf16_index(18)!!) == "l");
	assert(next_character_text(node.text_position_from_global_utf16_index(37)!!) == " ");
	{
		Position pos = node.text_position_from_global_utf16_index(38)!!;
		assert(!pos.is_paragraph_start());
		assert(pos.is_line_start());
		assert(next_character_text(pos) == "t");
	}
	assert(next_character_text(node.text_position_from_global_utf16_index(54)!!) == "\n");
	{
		Position pos = node.text_position_from_global_utf16_index(55)!!;
		assert(pos.is_paragraph_start());
		assert(pos.is_line_start());
		assert(next_character_text(pos) == "A");
	}
	for (usz i = 94; i <= 97; i++)
	{
		assert(next_character_text(node.text_position_from_global_utf16_index(i)!!) == "\U0001f44d\U0001f3fb");
	}
	assert(next_character_text(node.text_position_from_global_utf16_index(98)!!) == "\n");
	assert(node.text_position_from_global_utf16_index(99)!!.is_document_end());
	assert(!@ok(node.text_position_from_global_utf16_index(100)));
}

fn void multiline_selection_clamping() @test
{
	Tree tree = multiline_tree_with(multiline_past_end_selection());
	assert(@ok(node_ref(&tree, 1).text_selection()));
}

fn Tree word_starts_tree(Role role)
{
	TreeUpdate u = new_update((NodeId)1);
	Node window = n(WINDOW);
	window.set_children({ (NodeId)1 });
	u.push((NodeId)0, window);
	Node input = n(role);
	input.set_children({ (NodeId)2, (NodeId)3 });
	input.set_text_selection(caret(2, 3));
	u.push((NodeId)1, input);
	Node run2 = n(TEXT_RUN);
	run2.set_value("ab cd");
	run2.set_character_lengths({ 1, 1, 1, 1, 1 });
	run2.set_word_starts({ 3 });
	run2.set_next_on_line((NodeId)3);
	u.push((NodeId)2, run2);
	Node run3 = n(TEXT_RUN);
	run3.set_value(" ef");
	run3.set_character_lengths({ 1, 1, 1 });
	run3.set_word_starts({ 1 });
	run3.set_previous_on_line((NodeId)2);
	u.push((NodeId)3, run3);
	return tree::new(&u, true, tmem);
}

fn void word_starts_are_exposed_on_text_input() @test
{
	Tree tree = word_starts_tree(TEXT_INPUT);
	NodeRef node = node_ref(&tree, 1);
	Position pos = node.text_selection()!!.start_position();
	assert(pos.is_word_start());
	TextRange range = node.document_range();
	Position next = range.start_position().forward_to_word_start();
	assert(next == pos);
	assert(pos.backward_to_word_start() == range.start_position());
	next = next.forward_to_word_start();
	assert(next.inner.node.full_id() == nid(3));
	assert(next.inner.character_index == 1);
	assert(range.end_position().backward_to_word_start() == next);
}

fn void word_starts_are_ignored_on_password_input() @test
{
	Tree tree = word_starts_tree(PASSWORD_INPUT);
	NodeRef node = node_ref(&tree, 1);
	Position pos = node.text_selection()!!.start_position();
	assert(!pos.is_word_start());
	TextRange range = node.document_range();
	assert(pos.forward_to_word_start() == range.end_position());
	assert(range.start_position().forward_to_word_start() == range.end_position());
	assert(pos.backward_to_word_start() == range.start_position());
	assert(range.end_position().backward_to_word_start() == range.start_position());
}

fn Tree password_tree(Role role, String first_value, char[2] first_lengths, String second_value, char[1] second_lengths)
{
	TreeUpdate u = new_update((NodeId)1);
	Node window = n(WINDOW);
	window.set_children({ (NodeId)1 });
	u.push((NodeId)0, window);
	Node input = n(role);
	input.set_bounds({ 0.0, 0.0, 100.0, 10.0 });
	input.set_children({ (NodeId)2, (NodeId)3 });
	u.push((NodeId)1, input);
	Node run2 = n(TEXT_RUN);
	run2.set_bounds({ 10.0, 0.0, 24.0, 10.0 });
	run2.set_value(first_value);
	run2.set_character_lengths(&first_lengths);
	run2.set_character_positions({ 0.0f, 6.0f });
	run2.set_character_widths({ 5.0f, 8.0f });
	run2.set_text_direction(LEFT_TO_RIGHT);
	run2.set_next_on_line((NodeId)3);
	u.push((NodeId)2, run2);
	Node run3 = n(TEXT_RUN);
	run3.set_bounds({ 24.0, 0.0, 27.0, 10.0 });
	run3.set_value(second_value);
	run3.set_character_lengths(&second_lengths);
	run3.set_character_positions({ 0.0f });
	run3.set_character_widths({ 3.0f });
	run3.set_text_direction(LEFT_TO_RIGHT);
	run3.set_previous_on_line((NodeId)2);
	u.push((NodeId)3, run3);
	return tree::new(&u, true, tmem);
}

fn void masked_password_text_is_exposed_as_is() @test
{
	Tree tree = password_tree(PASSWORD_INPUT, "**", { 1, 1 }, "*", { 1 });
	NodeRef node = node_ref(&tree, 1);
	assert(node.document_range().text() == "***");
	assert(node.value()!! == "***");
}

fn void unmasked_password_text_is_masked() @test
{
	Tree tree = password_tree(PASSWORD_INPUT, "a\U0001f44d", { 1, 4 }, "b", { 1 });
	NodeRef node = node_ref(&tree, 1);
	assert(node.document_range().text() == "\u2022\u2022\u2022");
	assert(node.value()!! == "\u2022\u2022\u2022");
	Position end = node.document_range().end_position();
	assert(end.to_global_usv_index() == 3);
	assert(end.to_global_utf16_index() == 3);
	Position pos = node.text_position_from_global_usv_index(1)!!;
	assert(pos.inner.node.full_id() == nid(2));
	assert(pos.inner.character_index == 1);
	pos = node.text_position_from_global_utf16_index(2)!!;
	assert(pos.inner.node.full_id() == nid(3));
	assert(pos.inner.character_index == 0);
	assert(pos.to_global_utf16_index() == 2);
}

fn void text_input_text_is_not_masked() @test
{
	Tree tree = password_tree(TEXT_INPUT, "a\U0001f44d", { 1, 4 }, "b", { 1 });
	NodeRef node = node_ref(&tree, 1);
	assert(node.document_range().text() == "a\U0001f44db");
	Position end = node.document_range().end_position();
	assert(end.to_global_usv_index() == 3);
	assert(end.to_global_utf16_index() == 4);
	Position pos = node.text_position_from_global_utf16_index(3)!!;
	assert(pos.inner.node.full_id() == nid(3));
	assert(pos.inner.character_index == 0);
}

fn Rect second_character_metrics(Role role, usz* character_index)
{
	Tree tree = password_tree(role, "**", { 1, 1 }, "*", { 1 });
	NodeRef node = node_ref(&tree, 1);
	Position start = node.text_position_from_global_usv_index(1)!!;
	TextRange range = node.document_range();
	range.set_start(start);
	range.set_end(start.forward_to_character_end());
	Position pos = node.text_position_at_point({ 22.0, 5.0 });
	assert(pos.inner.node.full_id() == nid(2));
	*character_index = pos.inner.character_index;
	return range.bounding_boxes()[0];
}

fn void text_input_character_metrics_are_exposed_as_is() @test
{
	usz character_index;
	Rect rect = second_character_metrics(TEXT_INPUT, &character_index);
	assert(rect == rect::new(16.0, 0.0, 24.0, 10.0));
	assert(character_index == 1);
}

fn void password_character_metrics_are_normalized() @test
{
	usz character_index;
	Rect rect = second_character_metrics(PASSWORD_INPUT, &character_index);
	assert(rect == rect::new(16.0, 0.0, 21.0, 10.0));
	assert(character_index == 2);
}

fn void range_property_value_map() @test
{
	assert(range_property_value::single{usz}(0).map(usz, fn usz(usz x) => x + 1) == range_property_value::single{usz}(1));
	assert(range_property_value::single_none{usz}().map(usz, fn usz(usz x) => x + 1) == range_property_value::single_none{usz}());
	assert(range_property_value::mixed{usz}().map(usz, fn usz(usz x) => x + 1) == range_property_value::mixed{usz}());
}

// C3 addition: a weak range survives an update and upgrades to the same range.
fn void weak_range_round_trip() @test
{
	Tree tree = multiline_tree_with(multiline_second_line_middle_selection());
	TextRange range = node_ref(&tree, 1).text_selection()!!;
	range.set_end(range.start_position().forward_to_line_end());
	WeakTextRange weak = range.downgrade(mem);
	defer weak.free();
	WeakTextRange copy = weak.clone(mem);
	defer copy.free();
	assert(weak == copy);
	TextRange upgraded = weak.upgrade(tree.get_state())!!;
	assert(upgraded == range);
	assert(upgraded.text() == "ther line.\n");
	assert(range.to_text_selection() == (TextSelection){ .anchor = { (NodeId)4, 3 }, .focus = { (NodeId)5, 7 } });
}

// ---------------------------------------------------------------------------------------------------------------------
// Inherited text attributes (Rust: `inherited_properties!` / `inherited_flags!`)

alias NodeSetter = fn void(Node* node);

<* A text input (0) with one run "text" (1), or with two runs "text 1\n" (1) and "text 2" (2). *>
fn Tree attribute_tree(NodeSetter parent_setter, NodeSetter run_setter, bool two_runs = false)
{
	TreeUpdate u = new_update((NodeId)0);
	Node input = n(TEXT_INPUT);
	input.set_children(two_runs ? (NodeId[]){ (NodeId)1, (NodeId)2 } : (NodeId[]){ (NodeId)1 });
	if (parent_setter) parent_setter(&input);
	u.push((NodeId)0, input);
	Node run1 = n(TEXT_RUN);
	if (two_runs)
	{
		run1.set_value("text 1\n");
		run1.set_character_lengths({ 1, 1, 1, 1, 1, 1, 1 });
	}
	else
	{
		run1.set_value("text");
		run1.set_character_lengths({ 1, 1, 1, 1 });
	}
	if (run_setter) run_setter(&run1);
	u.push((NodeId)1, run1);
	if (two_runs)
	{
		Node run2 = n(TEXT_RUN);
		run2.set_value("text 2");
		run2.set_character_lengths({ 1, 1, 1, 1, 1, 1 });
		u.push((NodeId)2, run2);
	}
	return tree::new(&u, false, tmem);
}

// --- text_direction ---

fn void text_direction_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_text_direction(TextDirection.LEFT_TO_RIGHT); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().text_direction()!! == TextDirection.LEFT_TO_RIGHT);
	assert(node.document_range().text_direction() == range_property_value::single{TextDirection}(TextDirection.LEFT_TO_RIGHT));
}

fn void text_direction_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_direction(TextDirection.LEFT_TO_RIGHT); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().text_direction()!! == TextDirection.LEFT_TO_RIGHT);
	assert(node.document_range().text_direction() == range_property_value::single{TextDirection}(TextDirection.LEFT_TO_RIGHT));
}

fn void text_direction_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_direction(TextDirection.LEFT_TO_RIGHT); }, fn void(Node* node) { node.set_text_direction(TextDirection.RIGHT_TO_LEFT); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.text_direction()!! == TextDirection.LEFT_TO_RIGHT);
	assert(node.document_start().text_direction()!! == TextDirection.RIGHT_TO_LEFT);
	assert(node.document_range().text_direction() == range_property_value::single{TextDirection}(TextDirection.RIGHT_TO_LEFT));
}

fn void text_direction_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().text_direction()));
	assert(node.document_range().text_direction() == range_property_value::single_none{TextDirection}());
}

fn void text_direction_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_text_direction(TextDirection.LEFT_TO_RIGHT); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().text_direction() == range_property_value::mixed{TextDirection}());
}

fn void text_direction_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_direction(TextDirection.LEFT_TO_RIGHT); }, fn void(Node* node) { node.set_text_direction(TextDirection.RIGHT_TO_LEFT); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.text_direction()!! == TextDirection.LEFT_TO_RIGHT);
	Position start = node.document_start();
	assert(start.text_direction()!! == TextDirection.RIGHT_TO_LEFT);
	assert(start.to_degenerate_range().text_direction() == range_property_value::single{TextDirection}(TextDirection.RIGHT_TO_LEFT));
	Position end = node.document_end();
	assert(end.text_direction()!! == TextDirection.LEFT_TO_RIGHT);
	assert(end.to_degenerate_range().text_direction() == range_property_value::single{TextDirection}(TextDirection.LEFT_TO_RIGHT));
	assert(node.document_range().text_direction() == range_property_value::mixed{TextDirection}());
}

// --- font_family ---

fn void font_family_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_family("Noto"); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_family()!! == "Noto");
	assert(node.document_range().font_family() == range_property_value::single{String}("Noto"));
}

fn void font_family_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_family("Noto"); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_family()!! == "Noto");
	assert(node.document_range().font_family() == range_property_value::single{String}("Noto"));
}

fn void font_family_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_family("Noto"); }, fn void(Node* node) { node.set_font_family("Inconsolata"); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_family()!! == "Noto");
	assert(node.document_start().font_family()!! == "Inconsolata");
	assert(node.document_range().font_family() == range_property_value::single{String}("Inconsolata"));
}

fn void font_family_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().font_family()));
	assert(node.document_range().font_family() == range_property_value::single_none{String}());
}

fn void font_family_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_family("Noto"); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().font_family() == range_property_value::mixed{String}());
}

fn void font_family_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_family("Noto"); }, fn void(Node* node) { node.set_font_family("Inconsolata"); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_family()!! == "Noto");
	Position start = node.document_start();
	assert(start.font_family()!! == "Inconsolata");
	assert(start.to_degenerate_range().font_family() == range_property_value::single{String}("Inconsolata"));
	Position end = node.document_end();
	assert(end.font_family()!! == "Noto");
	assert(end.to_degenerate_range().font_family() == range_property_value::single{String}("Noto"));
	assert(node.document_range().font_family() == range_property_value::mixed{String}());
}

// --- language ---

fn void language_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_language("en"); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().language()!! == "en");
	assert(node.document_range().language() == range_property_value::single{String}("en"));
}

fn void language_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_language("en"); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().language()!! == "en");
	assert(node.document_range().language() == range_property_value::single{String}("en"));
}

fn void language_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_language("en"); }, fn void(Node* node) { node.set_language("fr"); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.language()!! == "en");
	assert(node.document_start().language()!! == "fr");
	assert(node.document_range().language() == range_property_value::single{String}("fr"));
}

fn void language_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().language()));
	assert(node.document_range().language() == range_property_value::single_none{String}());
}

fn void language_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_language("en"); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().language() == range_property_value::mixed{String}());
}

fn void language_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_language("en"); }, fn void(Node* node) { node.set_language("fr"); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.language()!! == "en");
	Position start = node.document_start();
	assert(start.language()!! == "fr");
	assert(start.to_degenerate_range().language() == range_property_value::single{String}("fr"));
	Position end = node.document_end();
	assert(end.language()!! == "en");
	assert(end.to_degenerate_range().language() == range_property_value::single{String}("en"));
	assert(node.document_range().language() == range_property_value::mixed{String}());
}

// --- font_size ---

fn void font_size_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_size(12.0f); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_size()!! == 12.0f);
	assert(node.document_range().font_size() == range_property_value::single{float}(12.0f));
}

fn void font_size_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_size(12.0f); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_size()!! == 12.0f);
	assert(node.document_range().font_size() == range_property_value::single{float}(12.0f));
}

fn void font_size_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_size(12.0f); }, fn void(Node* node) { node.set_font_size(24.0f); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_size()!! == 12.0f);
	assert(node.document_start().font_size()!! == 24.0f);
	assert(node.document_range().font_size() == range_property_value::single{float}(24.0f));
}

fn void font_size_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().font_size()));
	assert(node.document_range().font_size() == range_property_value::single_none{float}());
}

fn void font_size_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_size(12.0f); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().font_size() == range_property_value::mixed{float}());
}

fn void font_size_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_size(12.0f); }, fn void(Node* node) { node.set_font_size(24.0f); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_size()!! == 12.0f);
	Position start = node.document_start();
	assert(start.font_size()!! == 24.0f);
	assert(start.to_degenerate_range().font_size() == range_property_value::single{float}(24.0f));
	Position end = node.document_end();
	assert(end.font_size()!! == 12.0f);
	assert(end.to_degenerate_range().font_size() == range_property_value::single{float}(12.0f));
	assert(node.document_range().font_size() == range_property_value::mixed{float}());
}

// --- font_weight ---

fn void font_weight_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_weight(400.0f); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_weight()!! == 400.0f);
	assert(node.document_range().font_weight() == range_property_value::single{float}(400.0f));
}

fn void font_weight_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_weight(400.0f); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().font_weight()!! == 400.0f);
	assert(node.document_range().font_weight() == range_property_value::single{float}(400.0f));
}

fn void font_weight_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_weight(400.0f); }, fn void(Node* node) { node.set_font_weight(700.0f); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_weight()!! == 400.0f);
	assert(node.document_start().font_weight()!! == 700.0f);
	assert(node.document_range().font_weight() == range_property_value::single{float}(700.0f));
}

fn void font_weight_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().font_weight()));
	assert(node.document_range().font_weight() == range_property_value::single_none{float}());
}

fn void font_weight_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_font_weight(400.0f); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().font_weight() == range_property_value::mixed{float}());
}

fn void font_weight_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_font_weight(400.0f); }, fn void(Node* node) { node.set_font_weight(700.0f); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.font_weight()!! == 400.0f);
	Position start = node.document_start();
	assert(start.font_weight()!! == 700.0f);
	assert(start.to_degenerate_range().font_weight() == range_property_value::single{float}(700.0f));
	Position end = node.document_end();
	assert(end.font_weight()!! == 400.0f);
	assert(end.to_degenerate_range().font_weight() == range_property_value::single{float}(400.0f));
	assert(node.document_range().font_weight() == range_property_value::mixed{float}());
}

// --- background_color ---

fn void background_color_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_background_color((Color){ 255, 255, 255, 255 }); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().background_color()!! == (Color){ 255, 255, 255, 255 });
	assert(node.document_range().background_color() == range_property_value::single{Color}((Color){ 255, 255, 255, 255 }));
}

fn void background_color_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_background_color((Color){ 255, 255, 255, 255 }); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().background_color()!! == (Color){ 255, 255, 255, 255 });
	assert(node.document_range().background_color() == range_property_value::single{Color}((Color){ 255, 255, 255, 255 }));
}

fn void background_color_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_background_color((Color){ 255, 255, 255, 255 }); }, fn void(Node* node) { node.set_background_color((Color){ 255, 0, 0, 255 }); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.background_color()!! == (Color){ 255, 255, 255, 255 });
	assert(node.document_start().background_color()!! == (Color){ 255, 0, 0, 255 });
	assert(node.document_range().background_color() == range_property_value::single{Color}((Color){ 255, 0, 0, 255 }));
}

fn void background_color_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().background_color()));
	assert(node.document_range().background_color() == range_property_value::single_none{Color}());
}

fn void background_color_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_background_color((Color){ 255, 255, 255, 255 }); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().background_color() == range_property_value::mixed{Color}());
}

fn void background_color_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_background_color((Color){ 255, 255, 255, 255 }); }, fn void(Node* node) { node.set_background_color((Color){ 255, 0, 0, 255 }); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.background_color()!! == (Color){ 255, 255, 255, 255 });
	Position start = node.document_start();
	assert(start.background_color()!! == (Color){ 255, 0, 0, 255 });
	assert(start.to_degenerate_range().background_color() == range_property_value::single{Color}((Color){ 255, 0, 0, 255 }));
	Position end = node.document_end();
	assert(end.background_color()!! == (Color){ 255, 255, 255, 255 });
	assert(end.to_degenerate_range().background_color() == range_property_value::single{Color}((Color){ 255, 255, 255, 255 }));
	assert(node.document_range().background_color() == range_property_value::mixed{Color}());
}

// --- foreground_color ---

fn void foreground_color_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 0, 255 }); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().foreground_color()!! == (Color){ 0, 0, 0, 255 });
	assert(node.document_range().foreground_color() == range_property_value::single{Color}((Color){ 0, 0, 0, 255 }));
}

fn void foreground_color_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 0, 255 }); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().foreground_color()!! == (Color){ 0, 0, 0, 255 });
	assert(node.document_range().foreground_color() == range_property_value::single{Color}((Color){ 0, 0, 0, 255 }));
}

fn void foreground_color_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 0, 255 }); }, fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 255, 255 }); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.foreground_color()!! == (Color){ 0, 0, 0, 255 });
	assert(node.document_start().foreground_color()!! == (Color){ 0, 0, 255, 255 });
	assert(node.document_range().foreground_color() == range_property_value::single{Color}((Color){ 0, 0, 255, 255 }));
}

fn void foreground_color_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().foreground_color()));
	assert(node.document_range().foreground_color() == range_property_value::single_none{Color}());
}

fn void foreground_color_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 0, 255 }); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().foreground_color() == range_property_value::mixed{Color}());
}

fn void foreground_color_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 0, 255 }); }, fn void(Node* node) { node.set_foreground_color((Color){ 0, 0, 255, 255 }); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.foreground_color()!! == (Color){ 0, 0, 0, 255 });
	Position start = node.document_start();
	assert(start.foreground_color()!! == (Color){ 0, 0, 255, 255 });
	assert(start.to_degenerate_range().foreground_color() == range_property_value::single{Color}((Color){ 0, 0, 255, 255 }));
	Position end = node.document_end();
	assert(end.foreground_color()!! == (Color){ 0, 0, 0, 255 });
	assert(end.to_degenerate_range().foreground_color() == range_property_value::single{Color}((Color){ 0, 0, 0, 255 }));
	assert(node.document_range().foreground_color() == range_property_value::mixed{Color}());
}

// --- overline ---

fn void overline_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_1); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().overline()!! == TEST_TEXT_DECORATION_1);
	assert(node.document_range().overline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_1));
}

fn void overline_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_1); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().overline()!! == TEST_TEXT_DECORATION_1);
	assert(node.document_range().overline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_1));
}

fn void overline_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_1); }, fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_2); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.overline()!! == TEST_TEXT_DECORATION_1);
	assert(node.document_start().overline()!! == TEST_TEXT_DECORATION_2);
	assert(node.document_range().overline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_2));
}

fn void overline_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().overline()));
	assert(node.document_range().overline() == range_property_value::single_none{TextDecoration}());
}

fn void overline_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_1); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().overline() == range_property_value::mixed{TextDecoration}());
}

fn void overline_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_1); }, fn void(Node* node) { node.set_overline(TEST_TEXT_DECORATION_2); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.overline()!! == TEST_TEXT_DECORATION_1);
	Position start = node.document_start();
	assert(start.overline()!! == TEST_TEXT_DECORATION_2);
	assert(start.to_degenerate_range().overline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_2));
	Position end = node.document_end();
	assert(end.overline()!! == TEST_TEXT_DECORATION_1);
	assert(end.to_degenerate_range().overline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_1));
	assert(node.document_range().overline() == range_property_value::mixed{TextDecoration}());
}

// --- strikethrough ---

fn void strikethrough_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_2); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().strikethrough()!! == TEST_TEXT_DECORATION_2);
	assert(node.document_range().strikethrough() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_2));
}

fn void strikethrough_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_2); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().strikethrough()!! == TEST_TEXT_DECORATION_2);
	assert(node.document_range().strikethrough() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_2));
}

fn void strikethrough_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_2); }, fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_3); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.strikethrough()!! == TEST_TEXT_DECORATION_2);
	assert(node.document_start().strikethrough()!! == TEST_TEXT_DECORATION_3);
	assert(node.document_range().strikethrough() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_3));
}

fn void strikethrough_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().strikethrough()));
	assert(node.document_range().strikethrough() == range_property_value::single_none{TextDecoration}());
}

fn void strikethrough_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_2); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().strikethrough() == range_property_value::mixed{TextDecoration}());
}

fn void strikethrough_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_2); }, fn void(Node* node) { node.set_strikethrough(TEST_TEXT_DECORATION_3); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.strikethrough()!! == TEST_TEXT_DECORATION_2);
	Position start = node.document_start();
	assert(start.strikethrough()!! == TEST_TEXT_DECORATION_3);
	assert(start.to_degenerate_range().strikethrough() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_3));
	Position end = node.document_end();
	assert(end.strikethrough()!! == TEST_TEXT_DECORATION_2);
	assert(end.to_degenerate_range().strikethrough() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_2));
	assert(node.document_range().strikethrough() == range_property_value::mixed{TextDecoration}());
}

// --- underline ---

fn void underline_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_3); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().underline()!! == TEST_TEXT_DECORATION_3);
	assert(node.document_range().underline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_3));
}

fn void underline_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_3); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().underline()!! == TEST_TEXT_DECORATION_3);
	assert(node.document_range().underline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_3));
}

fn void underline_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_3); }, fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_4); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.underline()!! == TEST_TEXT_DECORATION_3);
	assert(node.document_start().underline()!! == TEST_TEXT_DECORATION_4);
	assert(node.document_range().underline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_4));
}

fn void underline_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().underline()));
	assert(node.document_range().underline() == range_property_value::single_none{TextDecoration}());
}

fn void underline_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_3); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().underline() == range_property_value::mixed{TextDecoration}());
}

fn void underline_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_3); }, fn void(Node* node) { node.set_underline(TEST_TEXT_DECORATION_4); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.underline()!! == TEST_TEXT_DECORATION_3);
	Position start = node.document_start();
	assert(start.underline()!! == TEST_TEXT_DECORATION_4);
	assert(start.to_degenerate_range().underline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_4));
	Position end = node.document_end();
	assert(end.underline()!! == TEST_TEXT_DECORATION_3);
	assert(end.to_degenerate_range().underline() == range_property_value::single{TextDecoration}(TEST_TEXT_DECORATION_3));
	assert(node.document_range().underline() == range_property_value::mixed{TextDecoration}());
}

// --- text_align ---

fn void text_align_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_text_align(TextAlign.LEFT); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().text_align()!! == TextAlign.LEFT);
	assert(node.document_range().text_align() == range_property_value::single{TextAlign}(TextAlign.LEFT));
}

fn void text_align_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_align(TextAlign.LEFT); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().text_align()!! == TextAlign.LEFT);
	assert(node.document_range().text_align() == range_property_value::single{TextAlign}(TextAlign.LEFT));
}

fn void text_align_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_align(TextAlign.LEFT); }, fn void(Node* node) { node.set_text_align(TextAlign.JUSTIFY); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.text_align()!! == TextAlign.LEFT);
	assert(node.document_start().text_align()!! == TextAlign.JUSTIFY);
	assert(node.document_range().text_align() == range_property_value::single{TextAlign}(TextAlign.JUSTIFY));
}

fn void text_align_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().text_align()));
	assert(node.document_range().text_align() == range_property_value::single_none{TextAlign}());
}

fn void text_align_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_text_align(TextAlign.LEFT); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().text_align() == range_property_value::mixed{TextAlign}());
}

fn void text_align_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_text_align(TextAlign.LEFT); }, fn void(Node* node) { node.set_text_align(TextAlign.JUSTIFY); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.text_align()!! == TextAlign.LEFT);
	Position start = node.document_start();
	assert(start.text_align()!! == TextAlign.JUSTIFY);
	assert(start.to_degenerate_range().text_align() == range_property_value::single{TextAlign}(TextAlign.JUSTIFY));
	Position end = node.document_end();
	assert(end.text_align()!! == TextAlign.LEFT);
	assert(end.to_degenerate_range().text_align() == range_property_value::single{TextAlign}(TextAlign.LEFT));
	assert(node.document_range().text_align() == range_property_value::mixed{TextAlign}());
}

// --- vertical_offset ---

fn void vertical_offset_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUBSCRIPT); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().vertical_offset()!! == VerticalOffset.SUBSCRIPT);
	assert(node.document_range().vertical_offset() == range_property_value::single{VerticalOffset}(VerticalOffset.SUBSCRIPT));
}

fn void vertical_offset_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUBSCRIPT); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().vertical_offset()!! == VerticalOffset.SUBSCRIPT);
	assert(node.document_range().vertical_offset() == range_property_value::single{VerticalOffset}(VerticalOffset.SUBSCRIPT));
}

fn void vertical_offset_only_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUBSCRIPT); }, fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUPERSCRIPT); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.vertical_offset()!! == VerticalOffset.SUBSCRIPT);
	assert(node.document_start().vertical_offset()!! == VerticalOffset.SUPERSCRIPT);
	assert(node.document_range().vertical_offset() == range_property_value::single{VerticalOffset}(VerticalOffset.SUPERSCRIPT));
}

fn void vertical_offset_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!@ok(node.document_start().vertical_offset()));
	assert(node.document_range().vertical_offset() == range_property_value::single_none{VerticalOffset}());
}

fn void vertical_offset_mixed_some_and_none() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUBSCRIPT); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().vertical_offset() == range_property_value::mixed{VerticalOffset}());
}

fn void vertical_offset_mixed_one_child_overrides_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUBSCRIPT); }, fn void(Node* node) { node.set_vertical_offset(VerticalOffset.SUPERSCRIPT); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.vertical_offset()!! == VerticalOffset.SUBSCRIPT);
	Position start = node.document_start();
	assert(start.vertical_offset()!! == VerticalOffset.SUPERSCRIPT);
	assert(start.to_degenerate_range().vertical_offset() == range_property_value::single{VerticalOffset}(VerticalOffset.SUPERSCRIPT));
	Position end = node.document_end();
	assert(end.vertical_offset()!! == VerticalOffset.SUBSCRIPT);
	assert(end.to_degenerate_range().vertical_offset() == range_property_value::single{VerticalOffset}(VerticalOffset.SUBSCRIPT));
	assert(node.document_range().vertical_offset() == range_property_value::mixed{VerticalOffset}());
}

// --- is_italic ---

fn void is_italic_directly_set() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_italic(); });
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().is_italic());
	assert(node.document_range().is_italic() == range_property_value::single{bool}(true));
}

fn void is_italic_set_on_parent() @test
{
	Tree tree = attribute_tree(fn void(Node* node) { node.set_italic(); }, null);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_start().is_italic());
	assert(node.document_range().is_italic() == range_property_value::single{bool}(true));
}

fn void is_italic_unset() @test
{
	Tree tree = attribute_tree(null, null);
	NodeRef node = node_ref(&tree, 0);
	assert(!node.document_start().is_italic());
	assert(node.document_range().is_italic() == range_property_value::single{bool}(false));
}

fn void is_italic_mixed() @test
{
	Tree tree = attribute_tree(null, fn void(Node* node) { node.set_italic(); }, true);
	NodeRef node = node_ref(&tree, 0);
	assert(node.document_range().is_italic() == range_property_value::mixed{bool}());
}
