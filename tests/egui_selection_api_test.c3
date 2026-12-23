// Tests of the cross-label text selection (egui/src/text_selection/label_text_selection.rs):
// drag-selecting across labels, copying the joined text, double/triple click, shift-click, deselecting.
module egui_selection_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// ---------------------------------------------------------------------------
// Helpers

const String[3] LINES = { "Alpha one", "Beta two", "Gamma three" };

struct SelHarness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
	Rect[3] rects; // the label rects of the last pass
	bool[3] selectable; // which labels are selectable
	String copied; // the text copied in the last pass (heap)
	String settled; // the last `TEXT_SELECTION_SETTLED` text (heap)
}

fn void SelHarness.init(&self)
{
	*self = { .selectable = { true, true, true } };
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void SelHarness.free(&self)
{
	if (self.copied.len) self.copied.free(mem);
	if (self.settled.len) self.settled.free(mem);
	self.raw.free(mem);
	self.ctx.free();
}

fn void labels_ui(Ui* ui, void* user)
{
	SelHarness* h = user;
	ui.add_space(20);
	foreach (i, line : LINES)
	{
		h.rects[i] = ui.add(&&label::new(line).selectable(h.selectable[i])).rect;
	}
}

<* Run one pass, remembering the copied and settled text. *>
fn void SelHarness.frame(&self)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run_ui(&self.raw, &labels_ui, self);
	self.raw.clear_events(mem);
	if (self.copied.len) self.copied.free(mem);
	self.copied = out.platform_output.copied_text.len ? out.platform_output.copied_text.copy(mem) : "";
	foreach (cmd : out.platform_output.commands)
	{
		if (cmd.kind != TEXT_SELECTION_SETTLED) continue;
		if (self.settled.len) self.settled.free(mem);
		self.settled = cmd.text.copy(mem);
	}
}

fn void SelHarness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}
fn void SelHarness.press(&self, Pos2 p, Modifiers m = {})
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, m));
}
fn void SelHarness.release(&self, Modifiers m = {}) => self.raw.events.push(event::pointer_button(self.pointer, PRIMARY, false, m));

<* Click at `p`: press and release in separate passes. *>
fn void SelHarness.click(&self, Pos2 p, Modifiers m = {})
{
	self.raw.modifiers = m;
	self.press(p, m);
	self.frame();
	self.release(m);
	self.frame();
	self.raw.modifiers = {};
}

<* Drag from `from` to `to` in a few steps, then release. *>
fn void SelHarness.drag(&self, Pos2 from, Pos2 to)
{
	self.move_to(from);
	self.frame();
	self.press(from);
	self.frame();
	for (int i = 1; i <= 4; i++)
	{
		self.move_to(from + (to - from) * (float)i / 4.0f);
		self.frame();
	}
	self.release();
	self.frame();
}

<* Send a Copy event (Ctrl+C) and return the copied text. *>
fn String SelHarness.copy(&self)
{
	self.raw.events.push(event::copy());
	self.frame();
	return self.copied;
}

fn LabelSelectionState* SelHarness.state(&self) => self.ctx.plugin(LabelSelectionState);

<* The start of label `i` (before its first character). *>
fn Pos2 SelHarness.start_of(&self, sz i) => { self.rects[i].min.x + 0.5f, self.rects[i].center().y };
<* The end of label `i` (after its last character). *>
fn Pos2 SelHarness.end_of(&self, sz i) => { self.rects[i].max.x - 0.5f, self.rects[i].center().y };

fn SelHarness* new_harness()
{
	SelHarness* h = mem::new(SelHarness);
	h.init();
	h.move_to({ 700, 550 });
	h.frame();
	h.frame();
	return h;
}

fn void free_harness(SelHarness* h)
{
	h.free();
	mem::free(h);
}

// ---------------------------------------------------------------------------
// Tests

fn void label_selection_plugin_is_registered() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	assert(@ok(h.ctx.plugin_opt(LabelSelectionState)), "Context.init registers the LabelSelectionState plugin");
	assert(!h.state().has_selection());
	assert(label_selection_state::load(&h.ctx) == h.state());
}

fn void drag_selects_across_three_labels() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(2));
	assert(h.state().has_selection(), "a drag across labels selects");
	assert(!h.state().is_dragging(), "the drag is over");
	String copied = h.copy();
	assert(copied == "Alpha one\nBeta two\nGamma three", "copied '%s'", copied);
}

fn void drag_selects_across_two_labels_partially() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	// From the middle of the first label to the middle of the second one:
	Pos2 from = { h.rects[0].center().x, h.rects[0].center().y };
	Pos2 to = { h.rects[1].center().x, h.rects[1].center().y };
	h.drag(from, to);
	String copied = h.copy();
	sz nl = copied.index_of_char('\n') ?? 999;
	assert(nl < copied.len, "the two labels are joined with a newline: '%s'", copied);
	String first = copied[:nl];
	String second = copied[nl + 1..];
	assert(first.len > 0 && first.len < LINES[0].len && LINES[0].ends_with(first), "tail of the first label: '%s'", first);
	assert(second.len > 0 && second.len < LINES[1].len && LINES[1].starts_with(second), "head of the second label: '%s'", second);
}

fn void drag_upwards_selects_across_labels() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.end_of(2), h.start_of(1));
	String copied = h.copy();
	assert(copied == "Beta two\nGamma three", "copied '%s'", copied);
}

fn void selection_settled_is_reported() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(1));
	assert(h.settled == "Alpha one\nBeta two", "settled '%s'", h.settled);
}

fn void double_click_selects_word() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	Pos2 p = { h.rects[1].max.x - 3.0f, h.rects[1].center().y }; // in "two"
	h.move_to(p);
	h.frame();
	h.click(p);
	h.click(p);
	assert(h.state().has_selection());
	String copied = h.copy();
	assert(copied == "two", "copied '%s'", copied);
}

fn void triple_click_selects_line() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	Pos2 p = { h.rects[2].min.x + 3.0f, h.rects[2].center().y }; // in "Gamma"
	h.move_to(p);
	h.frame();
	h.click(p);
	h.click(p);
	h.click(p);
	String copied = h.copy();
	assert(copied == "Gamma three", "copied '%s'", copied);
}

fn void shift_click_extends_across_labels() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.move_to(h.start_of(0));
	h.frame();
	h.click(h.start_of(0));
	assert(h.state().has_selection(), "a click places an (empty) selection");
	h.move_to(h.end_of(1));
	h.frame();
	h.click(h.end_of(1), modifiers::SHIFT);
	String copied = h.copy();
	assert(copied == "Alpha one\nBeta two", "copied '%s'", copied);
}

fn void click_elsewhere_clears_selection() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(2));
	assert(h.state().has_selection());
	h.move_to({ 700, 550 });
	h.frame();
	h.click({ 700, 550 });
	assert(!h.state().has_selection(), "a click outside the labels deselects");
	assert(h.copy() == "", "nothing to copy");
}

fn void escape_clears_selection() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(1));
	assert(h.state().has_selection());
	h.raw.events.push(event::key(ESCAPE, true, false, {}));
	h.frame();
	assert(!h.state().has_selection(), "escape deselects");
}

fn void clear_selection_clears_all() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(1));
	assert(h.state().has_selection());
	h.state().clear_selection();
	assert(!h.state().has_selection());
	assert(h.copy() == "");
}

fn void non_selectable_label_is_skipped() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.selectable[1] = false;
	h.frame();
	h.drag(h.start_of(0), h.end_of(2));
	String copied = h.copy();
	assert(copied == "Alpha one\n\nGamma three", "copied '%s'", copied);
}

fn void non_selectable_labels_do_not_select() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.selectable = { false, false, false };
	h.frame();
	h.drag(h.start_of(0), h.end_of(2));
	assert(!h.state().has_selection());
	assert(h.copy() == "");
}

fn void selection_disappears_with_its_labels() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.drag(h.start_of(0), h.end_of(1));
	assert(h.state().has_selection());
	h.selectable = { false, false, false };
	h.frame();
	assert(!h.state().has_selection(), "both ends must be seen each pass, else the selection is dropped");
}

fn void multi_widget_text_select_off_keeps_one_label() @test
{
	SelHarness* h = new_harness();
	defer free_harness(h);
	h.ctx.style.interaction.multi_widget_text_select = false;
	h.drag(h.start_of(0), h.end_of(2));
	String copied = h.copy();
	assert(copied == "Alpha one", "copied '%s'", copied);
}

// ---------------------------------------------------------------------------
// Rust unit tests of label_text_selection.rs

<* Rust test helper `child_viewport_input`: the input of a pass of child viewport `viewport_id` of ROOT. *>
fn void child_viewport_input(RawInput* input, ViewportId viewport_id)
{
	input.viewport_id = viewport_id;
	// Rust: `input.viewports.insert(viewport_id, ViewportInfo { parent: Some(ViewportId::ROOT), .. })`.
	input.viewport.has_parent = true;
	input.viewport.parent = viewport_id::ROOT;
}

<* Rust test helper `test_selection`. *>
fn CurrentSelection test_selection()
{
	WidgetTextCursor cursor = { .widget_id = id::unique("selected_label"), .ccursor = {}, .pos = { 0, 0 } };
	return { .layer_id = layer_id::background(), .primary = cursor, .secondary = cursor };
}

fn void empty_ui(Ui* ui, void* user) {}

fn void viewport_passes_only_clean_up_their_own_label_selection() @test
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	ViewportId child_viewport_id = viewport_id::from_hash_of("child_viewport");
	LabelSelectionState* plugin = ctx.plugin(LabelSelectionState);
	ViewportLabelSelectionState* child_state = plugin.entry(child_viewport_id);
	child_state.selection = test_selection();
	child_state.has_selection_ = true;

	RawInput input;
	input.init(mem);
	defer input.free(mem);
	FullOutput output = ctx.run_ui(&input, &empty_ui);
	ViewportLabelSelectionState*? state = plugin.states.get_ref(child_viewport_id);
	assert(@ok(state) && state!!.has_selection(),
		"a pass in another viewport must not clear the child viewport selection");
	output.drop_without_applying_deltas();

	RawInput child_input;
	child_input.init(mem);
	defer child_input.free(mem);
	child_viewport_input(&child_input, child_viewport_id);
	output = ctx.run_ui(&child_input, &empty_ui);
	assert(!plugin.has_selection(), "the selection must be cleared when its labels disappear from the same viewport");
	output.drop_without_applying_deltas();
}
