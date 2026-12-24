<*
 The gallery's "Docking" page: an egui_dock `DockArea` shown inside the page (`show_inside`), with a small IDE-like
 layout (Files | Editor + Preview over Console | Properties) and one floating window (Inspector). Every tab shows
 a few widgets. The dock is themed by the stylesheet's `dock_*` rules.
*>
module widget_gallery::dock_page;
import egui, emath, ecolor, epaint, egui_dock, egui_dock::dock_state, std::collections::list, std::math @norecurse,
	widget_gallery::gallery_state;

<* The tabs of the Docking page. *>
enum DockTab : char
{
	FILES,
	EDITOR,
	PREVIEW,
	CONSOLE,
	PROPERTIES,
	INSPECTOR,
}

<* Tab titles, by `DockTab`. *>
const String[*] DOCK_TAB_TITLES = { "Files", "Editor", "Preview", "Console", "Properties", "Inspector" };

<* The files listed by the Files tab. *>
const String[*] DOCK_FILES = { "main.c3", "gallery_state.c3", "dock_page.c3", "graph_page.c3", "midnight.css", "paper.css" };

<* The least height of the dock region (it fills the rest of the page). *>
const float DOCK_MIN_HEIGHT = 240.0f;

<* Draws each tab (Rust: `impl TabViewer for ...`); it also holds the tabs' state. *>
struct DockViewer (TabViewer{DockTab})
{
	int selected_file;
	DString editor;
	List{String} console;      // static strings
	int builds;
	float prop_size;
	bool prop_visible;
	Color32 prop_color;
	Choice prop_choice;
	float preview_zoom;
	bool inspector_pinned;
	double inspector_value;
}

fn Id DockViewer.id(&self, DockTab* tab) @dynamic => egui::id::new("gallery_dock_tab").with_int((ulong)tab.ordinal);
fn WidgetText DockViewer.title(&self, DockTab* tab) @dynamic => widget_text::from_str(DOCK_TAB_TITLES[tab.ordinal]);

fn void DockViewer.ui(&self, Ui* ui, DockTab* tab) @dynamic
{
	switch (*tab)
	{
		case FILES:
			foreach (i, name : DOCK_FILES)
			{
				if (ui.selectable_label(self.selected_file == (int)i, name).clicked()) self.selected_file = (int)i;
			}
		case EDITOR:
			ui.horizontal(fn (Ui* ui, void* user) {
				DockViewer* v = user;
				ui.label(DOCK_FILES[v.selected_file]);
				if (ui.button("Build").clicked())
				{
					v.builds++;
					v.console.push(v.builds % 2 ? "Build succeeded" : "Build succeeded (no changes)");
				}
			}, self);
			ui.add(&&text_edit::multiline(&self.editor).code_editor().desired_rows(6).desired_width(float::inf));
		case PREVIEW:
			ui.add(&&slider::new(&self.preview_zoom, 0.25f, 4.0f).text("Zoom").logarithmic(true));
			Vec2 size = { 120, 70 };
			size *= self.preview_zoom;
			Rect r;
			ui.allocate_exact_size(size.at_most({ 400, 300 }), egui::SENSE_HOVER, &r);
			ui.painter.rect_filled(r, corner_radius::same(6), self.prop_visible ? self.prop_color : color32::GRAY);
			ui.painter.circle_stroke(r.center(), r.height() * 0.3f * self.prop_size / 100.0f + 4.0f, { 2, color32::WHITE });
		case CONSOLE:
			if (ui.button("Clear").clicked()) self.console.clear();
			foreach (line : self.console) ui.monospace(line);
			if (!self.console.len()) ui.weak("(empty)");
		case PROPERTIES:
			grid::new("dock_props").num_columns(2).striped(true).show(ui, fn (Ui* ui, void* user) {
				DockViewer* v = user;
				ui.label("Size");
				ui.add(&&slider::new(&v.prop_size, 0.0f, 100.0f));
				ui.end_row();
				ui.label("Visible");
				ui.checkbox(&v.prop_visible, "");
				ui.end_row();
				ui.label("Color");
				ui.color_edit_button_srgba(&v.prop_color);
				ui.end_row();
				ui.label("Mode");
				ui.horizontal(fn (Ui* ui, void* user) {
					DockViewer* v = user;
					foreach (i, name : gallery_state::CHOICE_NAMES) ui.radio_value(&v.prop_choice, Choice::from_ordinal(i), name);
				}, v);
				ui.end_row();
			}, self);
		case INSPECTOR:
			ui.checkbox(&self.inspector_pinned, "Pinned");
			ui.add(&&drag_value::new(&self.inspector_value).speed(0.1).prefix("value: "));
			ui.add(&&progress_bar::new((float)math::abs(self.inspector_value - (long)self.inspector_value)).show_percentage());
	}
}

<* The state of the Docking page. *>
struct DockPage
{
	Allocator allocator;
	DockState{DockTab} dock;
	DockViewer viewer;
	SurfaceIndex window;      // the Inspector window
	bool window_placed;       // was the window moved over the dock region yet
	bool window_drag_docks;   // `DockArea.window_drag_docks`
	bool close_buttons;       // `DockArea.show_close_buttons`
	Rect last_rect;           // the dock region of the last frame (for tests)
}

<* The first layout: Files | (Editor + Preview over Console) | Properties, and an Inspector window. *>
fn void DockPage.reset_layout(&self)
{
	self.dock.free();
	self.dock = dock_state::new{DockTab}(self.allocator, { FILES });
	NodeIndex[2] n = self.dock.main_surface().split_right(node_index::root(), 0.2f, { EDITOR, PREVIEW });
	NodeIndex[2] m = self.dock.main_surface().split_right(n[1], 0.7f, { PROPERTIES });
	self.dock.main_surface().split_below(m[0], 0.62f, { CONSOLE });
	self.window = self.dock.add_window({ INSPECTOR });
	self.window_placed = false;
}

<* Set up the page's state, allocated with `allocator`. *>
fn void DockPage.init(&self, Allocator allocator)
{
	*self = { .allocator = allocator, .window_drag_docks = true, .close_buttons = true };
	self.dock = dock_state::new{DockTab}(allocator, { FILES });
	self.reset_layout();
	self.viewer = {
		.prop_size = 60.0f,
		.prop_visible = true,
		.prop_color = color32::from_rgb(34, 160, 200),
		.preview_zoom = 1.0f,
		.inspector_value = 2.5,
	};
	self.viewer.editor.init(allocator);
	self.viewer.editor.append("fn void main()\n{\n\tio::printn(\"Hello, dock!\");\n}\n");
	self.viewer.console.init(allocator);
	self.viewer.console.push("Ready.");
}

<* Free the page's state. *>
fn void DockPage.free(&self)
{
	self.dock.free();
	self.viewer.editor.free();
	self.viewer.console.free();
}

<* The Docking page. *>
fn void DockPage.ui(&self, Ui* ui)
{
	ui.@with_class("hint"; Ui* h) {
		h.label("Drag a tab by its title: to an edge of a pane to split it, onto a tab bar to group it, into a pane away from the drop buttons to float it.");
		h.label("window_drag_docks is on: drag the floating Inspector window by its tab bar onto a pane to dock it back.");
	};
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		DockPage* p = user;
		ui.checkbox(&p.window_drag_docks, "window_drag_docks");
		ui.checkbox(&p.close_buttons, "Close buttons");
		if (ui.button("Reset layout").clicked()) p.reset_layout();
	}, self);
	float height = math::max(ui.available_height(), DOCK_MIN_HEIGHT);
	ui.allocate_ui({ ui.available_width(), height }, fn (Ui* ui, void* user) {
		DockPage* p = user;
		Rect rect = ui.available_rect_before_wrap();
		p.last_rect = rect;
		if (!p.window_placed)
		{
			p.window_placed = true;
			if (try ws = p.dock.get_window_state_mut(p.window))
			{
				ws.set_position(rect.min + (Vec2){ rect.width() * 0.55f, rect.height() * 0.25f });
				ws.set_size({ 220, 130 });
			}
		}
		dock_area::new{DockTab}(&p.dock)
			.id(egui::id::new("gallery_dock"))
			.window_bounds(rect)
			.window_drag_docks(p.window_drag_docks)
			.show_close_buttons(p.close_buttons)
			.show_inside(ui, &p.viewer);
	}, self);
}
