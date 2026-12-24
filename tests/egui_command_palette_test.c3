<*
 Tests of the command palette (C3 extension, not in egui): fuzzy matching and ranking, highlighting, and headless
 frames for the shortcut, keyboard navigation, running, closing and recent commands.
*>
module egui_command_palette_test;
import egui, emath, ecolor, epaint, std::math @norecurse;

// ---------------------------------------------------------------------------------------------------------------------
// Harness

<* Runs frames of a Context headlessly. *>
struct PaletteHarness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
}

fn void PaletteHarness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void PaletteHarness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn void PaletteHarness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
}

fn void PaletteHarness.type_text(&self, String s) => self.raw.events.push(event::text(s.copy(mem)));
fn void PaletteHarness.key(&self, Key k, Modifiers m = {})
{
	self.raw.events.push(event::key(k, true, false, m));
	self.raw.events.push(event::key(k, false, false, m));
}

fn void PaletteHarness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}

<* Click at `p` over three frames (move, press, release). *>
fn void PaletteHarness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame(run_ui, user);
}

const Modifiers CTRL_SHIFT = { .ctrl = true, .shift = true };
const KeyboardShortcut OPEN_SHORTCUT = { CTRL_SHIFT, P };

struct PaletteRun
{
	PaletteCommand[] commands;
	CommandPaletteOutput out;
	int runs;
	sz last_run;
	ulong last_run_id;
	int closes;
}

fn CommandPalette test_palette() => command_palette::new(id::new("palette")).shortcut(OPEN_SHORTCUT);

fn void palette_run_ui(Context* ctx, void* user)
{
	PaletteRun* r = user;
	r.out = test_palette().show(ctx, r.commands);
	if (r.out.has_run)
	{
		r.runs++;
		r.last_run = r.out.run_index;
		r.last_run_id = r.out.run_id;
	}
	if (r.out.closed) r.closes++;
}

<* Open the palette with the shortcut and run the frame after (the area's sizing pass). *>
fn void open_with_shortcut(PaletteHarness* h, PaletteRun* r)
{
	h.frame(&palette_run_ui, r);
	h.key(P, CTRL_SHIFT);
	h.frame(&palette_run_ui, r);
	h.frame(&palette_run_ui, r);
}

// ---------------------------------------------------------------------------------------------------------------------
// Matching

fn void fuzzy_match_kinds_and_ranges() @test
{
	CommandMatch m = command_palette::fuzzy_match("File: Save", "file", 6)!!;
	assert(m.kind == PREFIX && m.ranges.len == 1 && m.ranges[0].start == 0 && m.ranges[0].end == 4);

	m = command_palette::fuzzy_match("File: Save", "SAVE", 6)!!;
	assert(m.kind == PREFIX, "the label after the category is a prefix");
	assert(m.ranges.len == 1 && m.ranges[0].start == 6 && m.ranges[0].end == 10);

	m = command_palette::fuzzy_match("View: Toggle Sidebar", "side", 6)!!;
	assert(m.kind == WORD_START && m.ranges[0].start == 13 && m.ranges[0].end == 17);

	m = command_palette::fuzzy_match("openFile", "file")!!;
	assert(m.kind == WORD_START, "a lower-to-upper case change starts a word");

	m = command_palette::fuzzy_match("View: Toggle Sidebar", "bar", 6)!!;
	assert(m.kind == CONTIGUOUS && m.ranges[0].start == 17 && m.ranges[0].end == 20);

	m = command_palette::fuzzy_match("File: Save", "fs", 6)!!;
	assert(m.kind == WORD_START, "initials");
	assert(m.ranges.len == 2 && m.ranges[0].start == 0 && m.ranges[0].end == 1 && m.ranges[1].start == 6 && m.ranges[1].end == 7);

	m = command_palette::fuzzy_match("File: Save", "fle", 6)!!;
	assert(m.kind == SCATTERED);
	assert(m.ranges.len == 2 && m.ranges[0].start == 0 && m.ranges[0].end == 1 && m.ranges[1].start == 2 && m.ranges[1].end == 4,
		"neighbouring matched characters merge into one range");

	m = command_palette::fuzzy_match("File: Save", "f s", 6)!!;
	assert(m.kind == WORD_START, "spaces in the query are ignored for initials");

	m = command_palette::fuzzy_match("Anything", "")!!;
	assert(m.kind == PREFIX && m.ranges.len == 0);

	assert(@catch(command_palette::fuzzy_match("File: Save", "xyz", 6)) == command_palette::NO_MATCH);
	assert(@catch(command_palette::fuzzy_match("Save", "saves")) == command_palette::NO_MATCH);
}

fn void filter_ranks_prefix_word_contiguous_scattered() @test
{
	PaletteCommand[] commands = {
		palette_command::new("Toggle Comment"),  // 0: word start
		palette_command::new("Copy"),  // 1: prefix
		palette_command::new("Decorate"),  // 2: contiguous
		palette_command::new("Close Other"),  // 3: initials (word start)
		palette_command::new("Scroll"),  // 4: scattered
		palette_command::new("Colors"),  // 5: prefix
		palette_command::new("Paste"),  // 6: no match
	};
	PaletteRow[] rows = command_palette::filter(commands, "co");
	sz[] expected = { 1, 5, 0, 3, 2, 4 };
	assert(rows.len == expected.len, "matches: %d", rows.len);
	foreach (i, e : expected) assert(rows[i].index == e, "row %d is command %d, not %d", i, rows[i].index, e);
	assert(rows[0].matched.kind == PREFIX && rows[2].matched.kind == WORD_START && rows[4].matched.kind == CONTIGUOUS
		&& rows[5].matched.kind == SCATTERED);

	// The category is matched too.
	PaletteCommand[] categorized = { palette_command::new("Save").category("File"), palette_command::new("Find").category("Edit") };
	rows = command_palette::filter(categorized, "file");
	assert(rows.len == 1 && rows[0].index == 0 && rows[0].matched.kind == PREFIX);
	assert(categorized[0].text() == "File: Save" && categorized[0].label_start() == 6);

	// An empty query keeps every command, in order.
	rows = command_palette::filter(commands, "  ");
	assert(rows.len == commands.len);
	foreach (i, row : rows) assert(row.index == i);
}

fn void filter_lists_recent_commands_first_for_an_empty_query() @test
{
	PaletteCommand[] commands = {
		palette_command::new("Alpha"),
		palette_command::new("Beta").id(42),
		palette_command::new("Gamma").category("G"),
	};
	Id[] recent = { commands[2].recent_key(), commands[1].recent_key() };
	PaletteRow[] rows = command_palette::filter(commands, "", recent);
	assert(rows.len == 3 && rows[0].index == 2 && rows[1].index == 1 && rows[2].index == 0);
	// A query ignores the recent list.
	rows = command_palette::filter(commands, "a", recent);
	assert(rows[0].index == 0, "Alpha is the only prefix match");
}

fn void highlighted_job_sections() @test
{
	Color32 normal = { 200, 200, 200, 255 };
	Color32 weak = { 100, 100, 100, 255 };
	Color32 hl = { 0, 150, 255, 255 };
	ByteRange[] ranges = { { 0, 1 }, { 6, 7 } };
	LayoutJob job = command_palette::highlighted_job(tmem, "File: Save", 6, ranges, font_id::proportional(14.0f), normal, weak, hl);
	assert(job.text == "File: Save");
	assert(job.sections.len() == 4, "sections: %d", job.sections.len());
	assert(job.sections[0].byte_range.start == 0 && job.sections[0].byte_range.end == 1 && job.sections[0].format.color == hl);
	assert(job.sections[1].byte_range.end == 6 && job.sections[1].format.color == weak, "the category is weak");
	assert(job.sections[2].byte_range.end == 7 && job.sections[2].format.color == hl);
	assert(job.sections[3].byte_range.end == 10 && job.sections[3].format.color == normal);
}

fn void builders_and_state() @test
{
	PaletteCommand c = palette_command::new("Save").category("File").shortcut_text("Ctrl+S").enabled(false).id(7);
	assert(c.label == "Save" && c.category_ == "File" && c.shortcut_text_ == "Ctrl+S" && !c.is_enabled() && c.id_ == 7);
	CommandPalette p = command_palette::new(id::new("p")).hint_text("Run").no_matches_text("Nothing").width(400).max_rows(4).max_recent(0);
	assert(p.hint_text_ == "Run" && p.no_matches_text_ == "Nothing" && p.width_ == 400 && p.max_rows_ == 4 && p.max_recent_ == 0);
	assert(!p.has_shortcut && p.shortcut(OPEN_SHORTCUT).has_shortcut);
}

// ---------------------------------------------------------------------------------------------------------------------
// Frames

fn PaletteCommand[] three_commands()
{
	PaletteCommand[] commands = alloc::new_array(tmem, PaletteCommand, 3);
	commands[0] = palette_command::new("Save").category("File").id(10);
	commands[1] = palette_command::new("Open").category("File").shortcut_text("Ctrl+O").id(11);
	commands[2] = palette_command::new("Toggle Sidebar").category("View").shortcut(OPEN_SHORTCUT).id(12);
	return commands;
}

fn void shortcut_toggles_and_focuses_the_query() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	h.frame(&palette_run_ui, &r);
	assert(!r.out.is_open && !r.out.has_response);
	open_with_shortcut(&h, &r);
	assert(r.out.is_open && r.out.has_response);
	assert(h.ctx.memory().has_focus(test_palette().query_id()), "the search box has focus");
	assert(r.out.num_matches == 3 && r.out.has_selection && r.out.selected_index == 0);
	// Centred near the top of the screen.
	Rect area = r.out.response.rect;
	assert(math::abs(area.center().x - 400.0f) <= 1.0f, "centred: %s", area);
	assert(area.min.y < 100.0f && area.width() <= 600.0f);

	h.key(P, CTRL_SHIFT);
	h.frame(&palette_run_ui, &r);
	assert(!r.out.is_open && r.out.closed && r.closes == 1);
	assert(!h.ctx.memory().has_focus(test_palette().query_id()));
}

fn void open_and_close_through_the_state() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	h.frame(&palette_run_ui, &r);
	test_palette().open(&h.ctx);
	assert(test_palette().is_open(&h.ctx) && command_palette::is_open(&h.ctx, id::new("palette")));
	h.frame(&palette_run_ui, &r);
	assert(r.out.is_open);
	command_palette::close(&h.ctx, id::new("palette"));
	h.frame(&palette_run_ui, &r);
	assert(!r.out.is_open && r.out.closed);
}

fn void typing_filters_and_selects_the_best_match() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	open_with_shortcut(&h, &r);
	h.type_text("op");
	h.frame(&palette_run_ui, &r);
	assert(r.out.num_matches == 1 && r.out.selected_index == 1, "only File: Open: %d", r.out.num_matches);
	h.type_text("x");
	h.frame(&palette_run_ui, &r);
	assert(r.out.is_open && r.out.num_matches == 0 && !r.out.has_selection, "the empty-result row");
	h.key(ENTER);
	h.frame(&palette_run_ui, &r);
	assert(r.runs == 0 && r.out.is_open, "Enter with nothing matching runs nothing");
}

fn void arrows_wrap_and_enter_runs() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	open_with_shortcut(&h, &r);
	assert(r.out.selected_index == 0);
	h.key(ARROW_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 1);
	h.key(ARROW_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 2);
	h.key(ARROW_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 0, "Down wraps to the top");
	h.key(ARROW_UP);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 2, "Up wraps to the bottom");
	h.key(HOME, modifiers::COMMAND);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 0, "Ctrl+Home");
	h.key(END, modifiers::COMMAND);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 2, "Ctrl+End");
	h.key(PAGE_UP);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 0, "Page Up stops at the top");
	h.key(ARROW_DOWN);
	h.key(ENTER);
	h.frame(&palette_run_ui, &r);
	assert(r.runs == 1 && r.last_run == 1 && r.last_run_id == 11, "ran File: Open");
	assert(r.out.closed && !r.out.is_open);
	assert(!h.ctx.memory().has_focus(test_palette().query_id()));
}

fn void escape_closes() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	open_with_shortcut(&h, &r);
	h.key(ESCAPE);
	h.frame(&palette_run_ui, &r);
	assert(!r.out.is_open && r.out.closed && r.runs == 0);
	// Opening again starts with an empty query.
	h.key(P, CTRL_SHIFT);
	h.frame(&palette_run_ui, &r);
	assert(r.out.is_open && r.out.num_matches == 3);
}

fn void disabled_commands_are_skipped_and_never_run() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteCommand[] commands = {
		palette_command::new("Disabled first").enabled(false),
		palette_command::new("Alpha"),
		palette_command::new("Beta").enabled(false),
		palette_command::new("Gamma"),
	};
	PaletteRun r = { .commands = commands };
	open_with_shortcut(&h, &r);
	assert(r.out.num_matches == 4 && r.out.selected_index == 1, "the first enabled command is selected");
	h.key(ARROW_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 3, "Beta is skipped");
	h.key(ARROW_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 1, "wraps past the disabled first command");
	h.type_text("beta");
	h.frame(&palette_run_ui, &r);
	assert(r.out.num_matches == 1 && !r.out.has_selection, "a disabled match is not selected");
	h.key(ENTER);
	h.frame(&palette_run_ui, &r);
	assert(r.runs == 0 && r.out.is_open);
}

fn void clicking_outside_closes_and_clicking_a_row_runs() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	open_with_shortcut(&h, &r);
	h.click({ 20, 580 }, &palette_run_ui, &r);
	assert(!r.out.is_open && r.closes == 1 && r.runs == 0, "a click outside closes");

	h.key(P, CTRL_SHIFT);
	h.frame(&palette_run_ui, &r);
	h.frame(&palette_run_ui, &r);
	Rect area = r.out.response.rect;
	// The last row is at the bottom of the popup (minus the frame's margin).
	h.click({ area.center().x, area.max.y - 14.0f }, &palette_run_ui, &r);
	assert(r.runs == 1 && r.last_run == 2, "clicked the last row: runs %d, last %d", r.runs, r.last_run);
	assert(!r.out.is_open);
}

fn void recently_run_commands_come_first() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteRun r = { .commands = three_commands() };
	open_with_shortcut(&h, &r);
	h.type_text("sidebar");
	h.frame(&palette_run_ui, &r);
	h.key(ENTER);
	h.frame(&palette_run_ui, &r);
	assert(r.runs == 1 && r.last_run == 2);
	h.key(P, CTRL_SHIFT);
	h.frame(&palette_run_ui, &r);
	assert(r.out.num_matches == 3 && r.out.selected_index == 2, "the recent command is listed first");
	Id[] keys = test_palette().state(&h.ctx).recent_keys();
	assert(keys.len == 1 && keys[0] == r.commands[2].recent_key());
}

fn void recent_list_is_bounded() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	CommandPaletteState* s = command_palette::state(&h.ctx, id::new("bounded"));
	s.recent.init(mem);
	for (ulong i = 0; i < 10; i++) s.push_recent(id::new("x").with_int(i), 3);
	s.push_recent(id::new("x").with_int(8), 3);
	Id[] keys = s.recent_keys();
	assert(keys.len == 3 && keys[0] == id::new("x").with_int(8) && keys[1] == id::new("x").with_int(9) && keys[2] == id::new("x").with_int(7));
}

fn void the_list_scrolls_to_keep_the_selection_visible() @test
{
	PaletteHarness h;
	h.init();
	defer h.free();
	PaletteCommand[] commands = alloc::new_array(mem, PaletteCommand, 30);
	defer free(commands);
	for (int i = 0; i < 30; i++) commands[i] = palette_command::new(string::format(mem, "Command %02d", i));
	defer foreach (c : commands) c.label.free(mem);
	PaletteRun r = { .commands = commands };
	open_with_shortcut(&h, &r);
	Rect area = r.out.response.rect;
	float row = h.ctx.style.spacing.interact_size.y;
	assert(area.height() < 13.0f * row + 40.0f, "at most 10 rows are visible: %s", area);
	h.key(PAGE_DOWN);
	h.frame(&palette_run_ui, &r);
	assert(r.out.selected_index == 9, "Page Down moves a page: %d", r.out.selected_index);
	h.key(END, modifiers::COMMAND);
	for (int i = 0; i < 60; i++) h.frame(&palette_run_ui, &r);  // let the scroll animation finish
	assert(r.out.selected_index == 29);
	// The last command was scrolled into view, at the bottom of the list.
	area = r.out.response.rect;
	h.click({ area.center().x, area.max.y - 14.0f }, &palette_run_ui, &r);
	assert(r.runs == 1 && r.last_run == 29, "clicked the last command: runs %d, last %d", r.runs, r.last_run);
}
