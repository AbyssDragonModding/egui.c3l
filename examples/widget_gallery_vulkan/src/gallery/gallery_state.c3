<*
 The widget gallery's state and its frame: every widget and container of the egui port in one UI, to look for bugs
 by hand (in the widget_gallery_vulkan app) and automatically (tests/egui_widget_gallery_stress_test.c3 runs it
 headless).

 It depends only on egui, egui_extras, egui_plot, egui_dock, egui_graph, emath, ecolor and epaint: no eframe, no
 renderer. Each file of src/gallery/ is one module: this one (`widget_gallery::gallery_state`) holds the state
 (`GalleryState`), the side panel and the page switch; each page is its own module (`widget_gallery::basic_page`,
 `::text_page`, ... `::menus_page`; the other pages add their `GalleryState.*_ui` methods, the Docking, Node
 graph, Flex & Grid and Menus pages have state types of their own), `widget_gallery::themes` loads the two themes
 from `themes/*.css` and `widget_gallery::windows_page` shows the windows of "Show all windows".

 ```
 GalleryState gallery;
 gallery.init(mem);
 gallery.themes.add_dir("themes");   // where to look for midnight.css / paper.css (else: the embedded copies)
 gallery.themes.selected = 1;        // Midnight (0 is egui's own look)
 defer gallery.free();      // before the Context: it uninstalls the stylesheet and frees the texture
 ...
 gallery.ui(ui);            // each frame
 ```
*>
module widget_gallery::gallery_state;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::themes, widget_gallery::dock_page, widget_gallery::graph_page, widget_gallery::flex_grid_page,
	widget_gallery::menus_page, widget_gallery::windows_page;
import widget_gallery::basic_page, widget_gallery::text_page, widget_gallery::values_page,
	widget_gallery::selection_page, widget_gallery::color_page, widget_gallery::images_page, widget_gallery::layout_page,
	widget_gallery::containers_page, widget_gallery::menus_popups_page, widget_gallery::tooltips_page,
	widget_gallery::plots_page, widget_gallery::tables_page, widget_gallery::theme_page, widget_gallery::painting_page,
	widget_gallery::misc_page;

<* The pages of the gallery, in the order of the side panel. *>
const String[*] CATEGORY_NAMES = {
	"Basic", "Text", "Values", "Selection", "Color", "Images", "Layout", "Containers", "Menus/Popups", "Tooltips",
	"Plots", "Tables/egui_extras", "Toggle/Theme", "Painting", "Misc", "Docking", "Node graph", "Flex & Grid", "Menus",
};

<* The Docking page (egui_dock), shown without the page's scroll area. *>
const int CATEGORY_DOCKING = 15;
<* The Node graph page (egui_graph), shown without the page's scroll area. *>
const int CATEGORY_GRAPH = 16;
<* The Flex & Grid page (the CSS-style layout containers, see flex_grid_page.c3). *>
const int CATEGORY_LAYOUTS = 17;
<* The Menus page (the toolbar, command palette, grid menu, segmented control and radial menu, see menus_page.c3). *>
const int CATEGORY_MENUS = 18;

<* The number of categories. *>
const int CATEGORY_COUNT = CATEGORY_NAMES.len;

<* The Window variants opened by "Show all windows". *>
const String[*] WINDOW_NAMES = {
	"Resizable window", "Collapsible window (starts closed)", "Anchored window", "No title bar", "Scrolling window",
	"Constrained window", "Fixed size window", "Immovable window", "Auto-sized window", "Disabled window",
	"Custom frame window", "Window with title-bar buttons",
};

<* The number of Window variants. *>
const int WINDOW_COUNT = WINDOW_NAMES.len;

<* The choices of the radio buttons, selectable labels and combo boxes. *>
enum Choice : int
{
	FIRST,
	SECOND,
	THIRD,
}

<* Display names of `Choice`. *>
const String[*] CHOICE_NAMES = { "First", "Second", "Third" };

<* A long text, to wrap, truncate and scroll. *>
const String LOREM = "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.";

<* The source shown by the code editor and the code view. *>
const String CODE_SAMPLE = `// A very simple example
fn main() {
	println!("Hello world!");
	let x = 42; /* answer */
}
`;

<* A small SVG, loaded through egui_extras' SVG loader. *>
const String SVG_SAMPLE = `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<circle cx="32" cy="32" r="28" fill="#4a90d9" stroke="#ffffff" stroke-width="4"/>
<rect x="20" y="20" width="24" height="24" fill="#f5a623"/>
</svg>`;

<* Where a drag-and-drop item is: its column and row (the payload of the drag-and-drop page). *>
struct DndLocation
{
	sz col;
	sz row;
}

<* The most points kept by the painting canvas (older strokes are dropped). *>
const sz MAX_PAINT_POINTS = 4000;

<*
 The state of the whole gallery: what every widget edits. Allocated with `allocator`; `free` releases it
 (call it while the Context of the last `ui` is still alive).
*>
struct GalleryState
{
	Allocator allocator;  // the state's memory comes from here
	int category;  // the page shown (index into CATEGORY_NAMES)
	bool show_all_windows;  // "Show all windows"
	bool windows_were_shown;  // last frame's `show_all_windows` (to open them all when it is turned on)
	bool[WINDOW_COUNT] window_open;  // the open flag of each Window variant
	bool show_area;  // the free-floating Area of "Show all windows"
	GalleryThemes themes;  // the theme picker: None, Midnight, Paper (see themes.c3)
	DockPage dock_page;  // the Docking page (see dock_page.c3)
	GraphPage graph_page;  // the Node graph page (see graph_page.c3)
	LayoutPage layout_page;  // the Flex & Grid page (see flex_grid_page.c3)
	MenusPage menus_page;  // the Menus page (see menus_page.c3)
	Context* ctx;  // the context of the last frame (to free the texture)
	bool has_texture;  // is `texture` loaded
	TextureHandle texture;  // a generated gradient, for images, image buttons and the plot image
	ulong frame_count;  // frames shown

	// Basic
	int clicks;
	bool checked;
	bool indeterminate;
	Choice choice;
	bool selected_button;
	int label_clicks;
	// Text
	DString single;
	DString multi;
	DString password;
	DString code;
	DString limited;
	DString hinted;
	DString completion;
	DString read_only;
	// Values
	float slider_f;
	int slider_i;
	double slider_log;
	float slider_unclamped;
	float slider_step;
	float slider_vertical;
	float slider_trailing;
	float slider_handle;
	float slider_prefix;
	float[3] slider_fill;  // the fill-width sliders (C3 extension)
	double range_low;
	double range_high;
	int range_int_low;
	int range_int_high;
	int drag_int;
	double drag_f;
	int drag_hex;
	double drag_custom;
	uint drag_bin;
	float angle;
	float angle_tau;
	float progress;
	bool animate_progress;
	// Selection
	Choice combo_choice;
	int many_index;
	usz combo_index;
	Choice selectable_choice;
	bool toggle_value;
	// Color
	Color32 color32;
	char[<3>] srgb;
	float[<3>] rgb;
	Hsva hsva;
	char[<4>] srgba_unmul;
	char[<4>] srgba_premul;
	float[<4>] rgba_premul;
	float[<4>] rgba_unmul;
	Rgba rgba;
	Color32 picker_color;
	Hsva picker_hsva;
	Color32 picker_opaque;
	// Images
	float image_angle;
	int image_clicks;
	// Layout
	float tweak_spacing;
	// Containers
	bool modal_open;
	int modal_confirms;
	bool popup_open;
	bool panel_expanded;
	Rect scene_rect;
	bool collapsing_open;
	List{int}[2] dnd_columns;
	int stick_rows;
	// Menus
	int menu_actions;
	bool menu_checkbox;
	Choice menu_radio;
	// Plots
	bool plot_linked;
	// Tables
	bool table_striped;
	bool table_resizable;
	bool table_clickable;
	sz selected_row;
	Date date;
	Date date2;
	// Toggle / theme
	bool toggle_a;
	bool toggle_b;
	// Painting
	List{Pos2} paint_points;  // normalized to the canvas (0..1)
	List{sz} paint_starts;  // the first point of each stroke
	Color32 paint_color;
	float paint_width;
	float dash_length;
	// Misc
	bool continuous_repaint;
	float zoom;
	int shortcut_count;
	bool show_settings;
}

<*
 Set up the gallery's state, allocated with `allocator`.
*>
fn void GalleryState.init(&self, Allocator allocator)
{
	*self = {
		.allocator = allocator,
		.checked = true,
		.indeterminate = true,
		.slider_f = 42.0f,
		.slider_i = 7,
		.slider_log = 10.0,
		.slider_unclamped = 150.0f,
		.slider_step = 20.0f,
		.slider_vertical = 0.5f,
		.slider_trailing = 0.7f,
		.slider_handle = 3.0f,
		.slider_prefix = 9.99f,
		.slider_fill = { 35.0f, 0.6f, 128.0f },
		.range_low = 20.0,
		.range_high = 60.0,
		.range_int_low = 2,
		.range_int_high = 8,
		.drag_int = 12,
		.drag_f = 3.25,
		.drag_hex = 0xBEEF,
		.drag_custom = 3600.0,
		.drag_bin = 0b1011,
		.angle = (float)math::PI / 4.0f,
		.angle_tau = 1.0f,
		.progress = 0.35f,
		.combo_choice = Choice.SECOND,
		.many_index = 5,
		.color32 = color32::LIGHT_BLUE,
		.srgb = { 200, 100, 50 },
		.rgb = { 0.2f, 0.6f, 0.9f },
		.hsva = hsva::new(0.3f, 0.8f, 0.9f, 1.0f),
		.srgba_unmul = { 255, 0, 128, 128 },
		.srgba_premul = { 128, 0, 64, 128 },
		.rgba_premul = { 0.5f, 0.25f, 0.0f, 0.5f },
		.rgba_unmul = { 1.0f, 0.5f, 0.0f, 0.5f },
		.rgba = { 0.1f, 0.7f, 0.3f, 1.0f },
		.picker_color = color32::GOLD,
		.picker_hsva = hsva::new(0.6f, 0.5f, 0.8f, 0.7f),
		.picker_opaque = color32::PURPLE,
		.tweak_spacing = 8.0f,
		.scene_rect = rect::from_min_size({ 0, 0 }, { 200, 120 }),
		.stick_rows = 20,
		.table_striped = true,
		.table_resizable = true,
		.table_clickable = true,
		.selected_row = -1,
		.date = date::new(2024, 2, 29),
		.date2 = date::new(2023, 12, 31),
		.toggle_b = true,
		.paint_color = color32::from_rgb(25, 200, 100),
		.paint_width = 2.0f,
		.dash_length = 6.0f,
		.zoom = 1.0f,
	};
	self.single.init(allocator);
	self.single.append("Single line");
	self.multi.init(allocator);
	self.multi.append("Several lines\nof text\nto edit.");
	self.password.init(allocator);
	self.password.append("hunter2");
	self.code.init(allocator);
	self.code.append(CODE_SAMPLE);
	self.limited.init(allocator);
	self.limited.append("max 12 chars");
	self.hinted.init(allocator);
	self.completion.init(allocator);
	self.read_only.init(allocator);
	self.read_only.append("You can select but not edit this.");
	foreach (c, &column : self.dnd_columns)
	{
		column.init(allocator);
		for (int i = 0; i < 4; i++) column.push((int)c * 10 + i);
	}
	self.paint_points.init(allocator);
	self.paint_starts.init(allocator);
	self.themes.init(allocator);
	self.dock_page.init(allocator);
	self.graph_page.init(allocator);
	self.layout_page.init();
	self.menus_page.init();
}

<*
 Free the state. Call it before the Context of the last `ui` is freed: it uninstalls the gallery's theme from
 that context and frees the texture it loaded there.
*>
fn void GalleryState.free(&self)
{
	if (self.ctx && self.has_texture) self.texture.free();
	self.has_texture = false;
	self.themes.free();
	self.dock_page.free();
	self.graph_page.free();
	self.single.free();
	self.multi.free();
	self.password.free();
	self.code.free();
	self.limited.free();
	self.hinted.free();
	self.completion.free();
	self.read_only.free();
	foreach (&column : self.dnd_columns) column.free();
	self.paint_points.free();
	self.paint_starts.free();
}

<* Load the gallery's texture (a 64x64 gradient) on the first frame. *>
fn void GalleryState.ensure_texture(&self, Context* ctx)
{
	if (self.has_texture) return;
	Color32[] pixels = alloc::new_array(tmem, Color32, 64 * 64);
	for (usz y = 0; y < 64; y++)
	{
		for (usz x = 0; x < 64; x++)
		{
			bool checker = ((x / 8) + (y / 8)) % 2 == 0;
			pixels[y * 64 + x] = { (char)(x * 4), (char)(y * 4), checker ? 200 : 60, 255 };
		}
	}
	self.texture = ctx.load_texture("gallery-gradient", color_image::new({ 64, 64 }, pixels));
	self.has_texture = true;
}

<*
 Show the whole gallery in `ui`: a side panel with the categories, the selected category in a scroll area, and the
 windows of "Show all windows".
*>
fn void GalleryState.ui(&self, Ui* ui)
{
	self.ctx = ui.ctx;
	self.frame_count++;
	egui_extras::install_image_loaders(ui.ctx);
	self.ensure_texture(ui.ctx);
	self.themes.apply(ui.ctx);
	if (self.continuous_repaint) ui.ctx.request_repaint();

	if (self.show_all_windows && !self.windows_were_shown)
	{
		foreach (&open : self.window_open) *open = true;
		self.show_area = true;
	}
	self.windows_were_shown = self.show_all_windows;

	panel::left("gallery_categories").resizable(true).default_width(205).show_inside(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.@with_class("gallery-title"; Ui* t) { t.heading("Widget gallery"); };
		ui.checkbox(&s.show_all_windows, "Show all windows");
		ui.separator();
		s.themes.ui(ui);
		ui.separator();
		scroll_area::vertical().id_salt("gallery_category_list").show(ui, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			foreach (i, name : CATEGORY_NAMES)
			{
				if (ui.selectable_label(s.category == (int)i, name).clicked()) s.category = (int)i;
			}
		}, s);
	}, self);

	central_panel::default_().show_inside(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.@with_class("page-title"; Ui* t) { t.heading(CATEGORY_NAMES[s.category]); };
		ui.separator();
		// The dock and the graph fill the page (they pan and scroll themselves).
		if (s.category == CATEGORY_DOCKING || s.category == CATEGORY_GRAPH)
		{
			ui.push_id_int((ulong)s.category, fn (Ui* ui, void* user) {
				((GalleryState*)user).category_ui(ui);
			}, s);
			return;
		}
		scroll_area::vertical().id_salt("gallery_page").auto_shrink(false, false).show(ui, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.push_id_int((ulong)s.category, fn (Ui* ui, void* user) {
				((GalleryState*)user).category_ui(ui);
			}, s);
		}, s);
	}, self);

	if (self.show_all_windows) self.windows_ui(ui.ctx);
}

<* The page of the selected category. *>
fn void GalleryState.category_ui(&self, Ui* ui)
{
	switch (self.category)
	{
		case 0: self.basic_ui(ui);
		case 1: self.text_ui(ui);
		case 2: self.values_ui(ui);
		case 3: self.selection_ui(ui);
		case 4: self.color_ui(ui);
		case 5: self.images_ui(ui);
		case 6: self.layout_ui(ui);
		case 7: self.containers_ui(ui);
		case 8: self.menus_ui(ui);
		case 9: self.tooltips_ui(ui);
		case 10: self.plots_ui(ui);
		case 11: self.tables_ui(ui);
		case 12: self.theme_ui(ui);
		case 13: self.painting_ui(ui);
		case 14: self.misc_ui(ui);
		case CATEGORY_DOCKING: self.dock_page.ui(ui);
		case CATEGORY_GRAPH: self.graph_page.ui(ui);
		case CATEGORY_LAYOUTS: self.layout_page.ui(ui);
		case CATEGORY_MENUS: self.menus_page.ui(ui);
		default: ui.label("Unknown category");
	}
}
