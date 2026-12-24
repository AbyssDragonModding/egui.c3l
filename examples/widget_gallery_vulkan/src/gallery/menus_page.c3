<*
 The widget gallery's "Menus" page: the five menu widgets of the port (C3 extensions, not in egui), each with
 working state:

 - a `Toolbar` whose width is set by a slider, so its items move into the overflow (`»`) menu as it narrows;
 - a `CommandPalette` of twelve commands (some disabled), opened by a button or Ctrl+Shift+P (Cmd+Shift+P on a Mac)
   while the page is shown;
 - a `GridMenu`: an "Insert" grid menu in a menu bar, and a grid context menu on right-click;
 - `SegmentedControl`s (plain, `fill_width`, with icons and a disabled segment) that switch a preview below them;
 - two `RadialMenu`s (pie menus): a plain one (hold the right button in the box, or press "Open pie") and, beside
   it, a nested one ("Open nested pie") whose "Shapes" and "Arrange" sections open an outer ring, and "Polygon" in
   the Shapes ring a second one (two nested levels).

 The theme styles them through their own widget kinds (`toolbar`, `command_palette`, `grid_menu_section`,
 `segmented`, `radial_menu`, ... see themes/*.css).
*>
module widget_gallery::menus_page;
import egui, emath, ecolor, epaint, std::math @norecurse;

<* The number of commands in the palette. *>
const usz PALETTE_COMMAND_COUNT = 12;

<* The views of the "View" segmented control. *>
const String[*] VIEW_NAMES = { "List", "Grid", "Board" };
<* The text alignments of the fill-width segmented control. *>
const String[*] ALIGN_NAMES = { "Left", "Center", "Right" };
<* The text sizes of the segmented control with icons (the last one is disabled). *>
const String[*] SIZE_NAMES = { "Small", "Medium", "Large", "Huge" };
<* The font size of each of `SIZE_NAMES`. *>
const float[*] SIZE_POINTS = { 12, 16, 22, 30 };
<* The cards of the segmented-control preview. *>
const String[*] PREVIEW_CARDS = { "Inbox", "Drafts", "Sent", "Archive", "Spam", "Trash" };

<* The state of the Menus page. `init` it; it owns no memory. *>
struct MenusPage
{
	// Toolbar
	float toolbar_width;  // the width of the toolbar (the slider)
	bool bold;  // the "Bold" toggle of the toolbar
	bool italic;  // the "Italic" toggle of the toolbar
	float zoom;  // the toolbar's drag value
	String toolbar_action;  // the last toolbar button clicked (a static string)
	int toolbar_clicks;
	// Command palette
	PaletteCommand[PALETTE_COMMAND_COUNT] commands;
	bool has_command;  // has a command been run
	usz last_command;  // the index of the last command run
	int commands_run;
	// Grid menu
	String inserted;  // the last item picked in a grid menu (a static string)
	int inserts;
	bool snap_to_grid;  // a checkbox kept open in the grid menu
	// Segmented controls
	usz view;  // VIEW_NAMES
	usz align;  // ALIGN_NAMES
	usz size;  // SIZE_NAMES
	// Radial menus: the plain pie
	RadialMenuItem[6] pie_items;
	usz[egui::RADIAL_MENU_MAX_DEPTH + 1] pick_path;  // the last pick
	usz pick_len;
	int picks;
	// The nested pie (sections)
	RadialMenuItem[3] polygon_items;  // level 2, in the Shapes ring
	RadialMenuItem[5] shape_items;    // level 1: the Shapes section
	RadialMenuItem[4] arrange_items;  // level 1: the Arrange section
	RadialMenuItem[5] nested_items;   // the root ring
	usz[egui::RADIAL_MENU_MAX_DEPTH + 1] nested_pick_path;  // the last pick
	usz nested_pick_len;
	int nested_picks;
}

<* Set up the page's state. *>
fn void MenusPage.init(&self)
{
	*self = {
		.toolbar_width = 520,
		.zoom = 100,
		.toolbar_action = "(none)",
		.inserted = "(nothing yet)",
		.view = 1,
		.align = 1,
		.size = 1,
	};
	Modifiers cmd = modifiers::COMMAND;
	self.commands = {
		palette_command::new("New File").category("File").shortcut(keyboard_shortcut::new(cmd, Key.N)),
		palette_command::new("Open File...").category("File").shortcut(keyboard_shortcut::new(cmd, Key.O)),
		palette_command::new("Save").category("File").shortcut(keyboard_shortcut::new(cmd, Key.S)),
		palette_command::new("Save As...").category("File").enabled(false),
		palette_command::new("Undo").category("Edit").shortcut(keyboard_shortcut::new(cmd, Key.Z)),
		palette_command::new("Redo").category("Edit").enabled(false),
		palette_command::new("Find").category("Edit").shortcut(keyboard_shortcut::new(cmd, Key.F)),
		palette_command::new("Toggle Side Panel").category("View"),
		palette_command::new("Zoom In").category("View"),
		palette_command::new("Zoom Out").category("View"),
		palette_command::new("Reload Theme").category("Preferences"),
		palette_command::new("Report an Issue").category("Help").enabled(false),
	};
	self.polygon_items = {
		radial_menu_item::new("Triangle"),
		radial_menu_item::new("Pentagon"),
		radial_menu_item::new("Hexagon"),
	};
	self.shape_items = {
		radial_menu_item::new("Rectangle").icon("⬛"),
		radial_menu_item::new("Ellipse").icon("⭕"),
		radial_menu_item::section("Polygon", &self.polygon_items),
		radial_menu_item::new("Arrow").icon("➡"),
		radial_menu_item::new("Star").icon("⭐"),
	};
	self.arrange_items = {
		radial_menu_item::new("To front"),
		radial_menu_item::new("Forward"),
		radial_menu_item::new("Backward"),
		radial_menu_item::new("To back").enabled(false),
	};
	self.nested_items = {
		radial_menu_item::new("Select"),
		radial_menu_item::section("Shapes", &self.shape_items),
		radial_menu_item::new("Text").icon("T"),
		radial_menu_item::section("Arrange", &self.arrange_items),
		radial_menu_item::new("Group").enabled(false),
	};
	self.pie_items = {
		radial_menu_item::new("Cut").icon("✂"),
		radial_menu_item::new("Copy").icon("📋"),
		radial_menu_item::new("Paste").icon("📄"),
		radial_menu_item::new("Undo").icon("⟲"),
		radial_menu_item::new("Redo").icon("⟳"),
		radial_menu_item::new("Delete").icon("🗑").enabled(false),
	};
}

<* The id of the page's command palette. *>
fn Id palette_id() => egui::id::new("gallery_command_palette");
<* The id of the page's radial menu. *>
fn Id pie_id() => egui::id::new("gallery_radial_menu");
<* The id of the page's nested radial menu (the one with sections). *>
fn Id nested_pie_id() => egui::id::new("gallery_nested_radial_menu");
<* The page's command palette (Ctrl+Shift+P toggles it). *>
fn CommandPalette palette() => command_palette::new(palette_id())
	.shortcut(keyboard_shortcut::new(modifiers::COMMAND.plus(modifiers::SHIFT), Key.P));

<* Show the page. *>
fn void MenusPage.ui(&self, Ui* ui)
{
	// `palette_ui` and `radial_ui` show the palette and the pie (on layers of their own) every frame the page is
	// shown, also while they are closed: that is when their shortcut and right-press open them.
	self.toolbar_ui(ui);
	ui.separator();
	self.palette_ui(ui);
	ui.separator();
	self.grid_menu_ui(ui);
	ui.separator();
	self.segmented_ui(ui);
	ui.separator();
	self.radial_ui(ui);
}

// ---------------------------------------------------------------------------------------------------------------------
// Toolbar

fn void MenusPage.toolbar_ui(&self, Ui* ui)
{
	ui.strong("Toolbar (overflow menu)");
	ui.@with_class("hint"; Ui* h) { h.label("Narrow the toolbar: the lowest-priority items move into the » menu first."); };
	float max_w = math::max(ui.available_width(), 120.0f);
	ui.add(&&slider::new(&self.toolbar_width, 80.0f, max_w).text("toolbar width").fixed_decimals(0));
	ui.allocate_ui({ math::min(self.toolbar_width, max_w), ui.spacing().interact_size.y }, fn (Ui* ui, void* user) {
		toolbar::new().id_salt("gallery_toolbar").show(ui, fn (ToolbarUi* t, void* user) {
			MenusPage* p = user;
			if (t.priority(3).button("New").clicked()) p.toolbar_clicked("New");
			if (t.priority(3).button("Open").clicked()) p.toolbar_clicked("Open");
			if (t.priority(2).button("Save").clicked()) p.toolbar_clicked("Save");
			t.separator();
			t.add_ui(fn (Ui* ui, bool in_menu, void* user) {
				MenusPage* p = user;
				if (in_menu)
				{
					ui.checkbox(&p.bold, "Bold");
					ui.checkbox(&p.italic, "Italic");
				}
				else
				{
					ui.toggle_value(&p.bold, "B");
					ui.toggle_value(&p.italic, "I");
				}
			}, p);
			t.separator();
			if (t.button("Cut").clicked()) p.toolbar_clicked("Cut");
			if (t.button("Copy").clicked()) p.toolbar_clicked("Copy");
			if (t.button("Paste").clicked()) p.toolbar_clicked("Paste");
			t.separator();
			t.priority(1).add(&&drag_value::new(&p.zoom).range(10.0, 400.0).suffix("%").speed(1.0));
			t.menu_button("Export", fn (Ui* ui, void* user) {
				MenusPage* p = user;
				if (ui.button("PNG").clicked()) p.toolbar_clicked("Export PNG");
				if (ui.button("SVG").clicked()) p.toolbar_clicked("Export SVG");
				if (ui.button("PDF").clicked()) p.toolbar_clicked("Export PDF");
			}, p);
		}, user);
	}, self);
	RichText sample = rich_text::new("Sample text").size(14);
	if (self.bold) sample = sample.strong();
	if (self.italic) sample = sample.italics();
	ui.labelf("last action: %s (%d clicks), zoom %.0f%%", self.toolbar_action, self.toolbar_clicks, self.zoom);
	ui.add(&&label::new(sample));
}

<* Remember the toolbar button `what` (a static string) was clicked. *>
fn void MenusPage.toolbar_clicked(&self, String what)
{
	self.toolbar_action = what;
	self.toolbar_clicks++;
}

// ---------------------------------------------------------------------------------------------------------------------
// Command palette

fn void MenusPage.palette_ui(&self, Ui* ui)
{
	ui.strong("Command palette");
	String shortcut = ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::COMMAND.plus(modifiers::SHIFT), Key.P));
	if (ui.button(string::tformat("Open command palette (%s)", shortcut)).clicked()) palette().open(ui.ctx);
	CommandPaletteOutput out = palette().hint_text("Type a command").show(ui.ctx, &self.commands);
	if (out.has_run)
	{
		self.has_command = true;
		self.last_command = (usz)out.run_index;
		self.commands_run++;
	}
	if (self.has_command)
	{
		PaletteCommand* c = &self.commands[self.last_command];
		ui.labelf("last command: %s: %s (%d run)", c.category_, c.label, self.commands_run);
	}
	else
	{
		ui.label("last command: (none yet)");
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Grid menu

<* The sections of the "Insert" grid menu (also the context menu's). *>
fn void insert_sections(GridMenuUi* m, void* user)
{
	MenusPage* p = user;
	m.add_section(grid_menu_section::new("Shapes").icon("⬛").description("Boxes and lines"), fn (Ui* ui, void* user) {
		MenusPage* p = user;
		foreach (name : (String[]){ "Rectangle", "Ellipse", "Arrow", "Line" })
		{
			if (ui.button(name).clicked()) p.insert(name);
		}
	}, p);
	m.add_section(grid_menu_section::new("Text").icon("T").description("Words and headings"), fn (Ui* ui, void* user) {
		MenusPage* p = user;
		foreach (name : (String[]){ "Heading", "Paragraph", "Quote" })
		{
			if (ui.button(name).clicked()) p.insert(name);
		}
	}, p);
	m.add_section(grid_menu_section::new("Media").icon("🖼").description("Pictures and sound"), fn (Ui* ui, void* user) {
		MenusPage* p = user;
		foreach (name : (String[]){ "Image", "Video", "Audio" })
		{
			if (ui.button(name).clicked()) p.insert(name);
		}
	}, p);
	m.section("Options", fn (Ui* ui, void* user) {
		MenusPage* p = user;
		Response r = ui.checkbox(&p.snap_to_grid, "Snap to grid");
		grid_menu::keep_open(&r);
		if (ui.button("Table").clicked()) p.insert("Table");
	}, p);
}

<* Remember `what` (a static string) was inserted. *>
fn void MenusPage.insert(&self, String what)
{
	self.inserted = what;
	self.inserts++;
}

fn void MenusPage.grid_menu_ui(&self, Ui* ui)
{
	ui.strong("Grid menu");
	menu_bar::new().ui(ui, fn (Ui* ui, void* user) {
		MenusPage* p = user;
		ui.grid_menu_button("Insert", &insert_sections, p);
		ui.menu_button("Format", fn (Ui* ui, void* user) {
			MenusPage* p = user;
			ui.checkbox(&p.bold, "Bold");
			ui.checkbox(&p.italic, "Italic");
		}, p);
	}, self);
	Response area = ui.add(&&button::new("Right-click me for a grid context menu").sense(egui::SENSE_CLICK));
	grid_menu::new("").columns(2).context_menu(&area, &insert_sections, self);
	ui.labelf("last inserted: %s (%d), snap to grid: %s", self.inserted, self.inserts, self.snap_to_grid ? "on" : "off");
}

// ---------------------------------------------------------------------------------------------------------------------
// Segmented controls

fn void MenusPage.segmented_ui(&self, Ui* ui)
{
	ui.strong("Segmented controls");
	ui.horizontal(fn (Ui* ui, void* user) {
		MenusPage* p = user;
		ui.label("View:");
		ui.segmented_control(&p.view, &VIEW_NAMES);
	}, self);
	ui.add(&&segmented_control::from_labels(&self.align, &ALIGN_NAMES).fill_width().accessible_name("Alignment"));
	SegmentItem[4] sizes = {
		segment_item::new(SIZE_NAMES[0]).icon("🔡"),
		segment_item::new(SIZE_NAMES[1]).icon("🔤"),
		segment_item::new(SIZE_NAMES[2]).icon("🔠"),
		segment_item::new(SIZE_NAMES[3]).icon("🔍").enabled(false),
	};
	ui.add(&&segmented_control::new(&self.size, &sizes).accessible_name("Text size"));

	// The preview the three controls switch.
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
		MenusPage* p = user;
		ui.set_width(ui.available_width());
		Align align = p.align == 0 ? Align.MIN : p.align == 1 ? Align.CENTER : Align.MAX;
		ui.with_layout(layout::top_down(align), fn (Ui* ui, void* user) {
			MenusPage* p = user;
			ui.add(&&label::new(rich_text::new(string::tformat("%s view, %s text", VIEW_NAMES[p.view], SIZE_NAMES[p.size])).size(SIZE_POINTS[p.size])));
		}, p);
		switch (p.view)
		{
			case 0:
				foreach (card : PREVIEW_CARDS) ui.label(string::tformat("•  %s", card));
			case 1:
				grid::new("menus_preview_grid").num_columns(3).spacing({ 8, 8 }).show(ui, fn (Ui* ui, void* user) {
					foreach (i, card : PREVIEW_CARDS)
					{
						ui.add_sized({ 90, 40 }, &&button::new(card).frame(true));
						if (i % 3 == 2) ui.end_row();
					}
				});
			default:
				ui.horizontal_top(fn (Ui* ui, void* user) {
					for (usz column = 0; column < 3; column++)
					{
						ui.group(fn (Ui* ui, void* user) {
							usz column = *(usz*)user;
							ui.strong(string::tformat("Column %d", column + 1));
							for (usz i = column; i < PREVIEW_CARDS.len; i += 3) ui.label(PREVIEW_CARDS[i]);
						}, &column);
					}
				});
		}
	}, self);
}

// ---------------------------------------------------------------------------------------------------------------------
// Radial menu

fn void MenusPage.radial_ui(&self, Ui* ui)
{
	ui.strong("Radial menus");
	ui.@with_class("hint"; Ui* h)
	{
		h.label("Hold the right mouse button in the box, move towards an item and release. The nested pie's Shapes and Arrange open an outer ring, Polygon a second one; click the centre to go back a ring.");
	};
	// The two pies' buttons, side by side.
	Response open_button;
	Response nested_button;
	ui.@horizontal(; Ui* row)
	{
		open_button = row.button("Open pie");
		nested_button = row.button("Open nested pie");
	};
	Rect box;
	ui.allocate_exact_size({ math::max(ui.available_width(), 100.0f), 140 }, egui::SENSE_HOVER, &box);
	Visuals* v = &ui.style.visuals;
	ui.painter.rect(box, corner_radius::from(8), v.extreme_bg_color, v.widgets.noninteractive.bg_stroke, INSIDE);
	ui.painter.text(box.center(), emath::CENTER_CENTER, "Right-press and hold here", ui.style.body_font(), v.weak_text_color());

	// The plain pie: the button, or a right-press in the box.
	RadialMenu pie = radial_menu::new(pie_id()).open_on_secondary_press().trigger_rect(box).accessible_name("Edit pie");
	if (open_button.clicked()) pie.open_at(ui.ctx, open_button.rect.center());
	RadialMenuResponse picked = pie.show(ui.ctx, &self.pie_items);
	if (@ok(picked.picked()))
	{
		usz[] path = picked.picked_path();
		self.pick_len = math::min((usz)path.len, (usz)self.pick_path.len);
		self.pick_path[:self.pick_len] = path[:self.pick_len];
		self.picks++;
	}

	// The nested pie: its button.
	RadialMenu nested = radial_menu::new(nested_pie_id()).accessible_name("Nested pie");
	if (nested_button.clicked()) nested.open_at(ui.ctx, nested_button.rect.center());
	RadialMenuResponse nested_picked = nested.show(ui.ctx, &self.nested_items);
	if (@ok(nested_picked.picked()))
	{
		usz[] path = nested_picked.picked_path();
		self.nested_pick_len = math::min((usz)path.len, (usz)self.nested_pick_path.len);
		self.nested_pick_path[:self.nested_pick_len] = path[:self.nested_pick_len];
		self.nested_picks++;
	}

	ui.labelf("pie, last pick: %s (%d picks)", self.pick_text(), self.picks);
	ui.labelf("nested pie, last pick: %s (%d picks)", self.nested_pick_text(), self.nested_picks);
}

<* The last pick of the plain pie (tmem). *>
fn String MenusPage.pick_text(&self) => pick_path_text(&self.pie_items, self.pick_path[:self.pick_len]);
<* The last pick of the nested pie, as "Shapes > Polygon > Hexagon" (tmem). *>
fn String MenusPage.nested_pick_text(&self) => pick_path_text(&self.nested_items, self.nested_pick_path[:self.nested_pick_len]);

<* The labels along `path` in `items`, joined by " > " (tmem); "(none yet)" for an empty path. *>
fn String pick_path_text(RadialMenuItem[] items, usz[] path)
{
	if (!path.len) return "(none yet)";
	DString s;
	s.tinit();
	RadialMenuItem[] level = items;
	foreach (i, idx : path)
	{
		if (idx >= level.len) break;
		if (i) s.append(" > ");
		s.append(level[idx].label);
		level = level[idx].sub_items_;
	}
	return s.str_view();
}
