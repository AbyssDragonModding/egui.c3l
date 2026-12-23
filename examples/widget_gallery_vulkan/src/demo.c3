<*
 widget_gallery_demo: every widget and container of the egui port in one UI, to look for bugs by hand (in the
 widget_gallery_vulkan app) and automatically (tests/egui_widget_gallery_stress_test.c3 runs it headless).

 It depends only on egui, egui_extras, egui_plot, egui_dock, egui_graph, emath, ecolor and epaint: no eframe, no
 renderer. The module spans demo.c3 (the pages), demo_themes.c3 (the two themes, loaded from `themes/*.css`),
 demo_dock.c3 (the Docking page), demo_graph.c3 (the Node graph page) and demo_layout.c3 (the Flex & Grid page).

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
module widget_gallery_demo;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;

<* The pages of the gallery, in the order of the side panel. *>
const String[*] CATEGORY_NAMES = {
	"Basic", "Text", "Values", "Selection", "Color", "Images", "Layout", "Containers", "Menus/Popups", "Tooltips",
	"Plots", "Tables/egui_extras", "Toggle/Theme", "Painting", "Misc", "Docking", "Node graph", "Flex & Grid",
};

<* The Docking page (egui_dock), shown without the page's scroll area. *>
const int CATEGORY_DOCKING = 15;
<* The Node graph page (egui_graph), shown without the page's scroll area. *>
const int CATEGORY_GRAPH = 16;
<* The Flex & Grid page (the CSS-style layout containers, see demo_layout.c3). *>
const int CATEGORY_LAYOUTS = 17;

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
	GalleryThemes themes;  // the theme picker: None, Midnight, Paper (see demo_themes.c3)
	DockPage dock_page;  // the Docking page (see demo_dock.c3)
	GraphPage graph_page;  // the Node graph page (see demo_graph.c3)
	LayoutPage layout_page;  // the Flex & Grid page (see demo_layout.c3)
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
		default: ui.label("Unknown category");
	}
}

// ---------------------------------------------------------------------------------------------------------------------
// Basic

fn void GalleryState.basic_ui(&self, Ui* ui)
{
	grid::new("basic_grid").num_columns(2).striped(true).spacing({ 40, 4 }).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("Button");
		ui.horizontal(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			if (ui.button("Click me").clicked()) s.clicks++;
			ui.labelf("clicked %d times", s.clicks);
		}, s);
		ui.end_row();

		ui.label("Small button");
		if (ui.small_button("small").clicked()) s.clicks++;
		ui.end_row();

		ui.label("Button variants");
		// In a vertical, so a grid cell keeps the wrapped rows top-aligned (a grid centres a cell's first row).
		ui.vertical(fn (Ui* ui, void* user) { ui.horizontal_wrapped(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			if (ui.add(&&button::new("Selected").selected(s.selected_button)).clicked()) s.selected_button = !s.selected_button;
			ui.add(&&button::new("No frame").frame(false));
			ui.add(&&button::new("Min size").min_size({ 120, 40 }));
			ui.add(&&button::new(rich_text::new("Filled").color(color32::WHITE)).fill(color32::DARK_RED).stroke({ 2, color32::GOLD }));
			ui.add(&&button::new("Rounded").corner_radius(corner_radius::same(12)));
			ui.add(&&button::new("Small").small());
			ui.add(&&button::new("Colored text").text_color(color32::LIGHT_GREEN));
			ui.add(&&button::new("Frame when hovered").frame_when_inactive(false));
			ui.add(&&button::new("Right").right_text(">"));
			ui.add(&&button::new("Left text").left_text("<"));
			ui.add(&&button::new("Save").shortcut_text(ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::COMMAND, Key.S))));
			ui.add(&&button::new("Secondary click").sense(egui::SENSE_CLICK));
			if (s.has_texture)
			{
				ui.add(&&button::image(image::from_texture(&s.texture).fit_to_exact_size({ 16, 16 })));
				ui.add(&&button::image_and_text(image::from_texture(&s.texture).fit_to_exact_size({ 16, 16 }), "Image and text"));
				ui.add(&&button::image_and_text(image::from_texture(&s.texture).fit_to_exact_size({ 16, 16 }), "Tinted image").image_tint_follows_text_color(true));
			}
		}, user); }, s);
		ui.end_row();

		ui.label("Button wrap modes");
		ui.allocate_ui_with_layout({ 160, 120 }, layout::top_down(MIN), fn (Ui* ui, void* user) {
			ui.add(&&button::new("A button with a very long label that wraps").wrap());
			ui.add(&&button::new("A button with a very long label that is truncated").truncate());
			ui.add(&&button::new("Extended button with a long label").wrap_mode(EXTEND));
		});
		ui.end_row();

		ui.label("Checkbox");
		ui.horizontal(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.checkbox(&s.checked, "Checkbox");
			ui.add(&&checkbox::new(&s.indeterminate, "Indeterminate").indeterminate(true));
			ui.add(&&checkbox::without_text(&s.checked));
		}, s);
		ui.end_row();

		ui.label("RadioButton");
		ui.horizontal(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.radio_value(&s.choice, Choice.FIRST, "First");
			ui.radio_value(&s.choice, Choice.SECOND, "Second");
			ui.radio_value(&s.choice, Choice.THIRD, "Third");
			if (ui.radio(s.choice == Choice.FIRST, "ui.radio").clicked()) s.choice = Choice.FIRST;
			if (ui.add(&&radio_button::new(s.choice == Choice.THIRD, "RadioButton")).clicked()) s.choice = Choice.THIRD;
		}, s);
		ui.end_row();

		ui.label("SelectableLabel");
		ui.horizontal(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.selectable_value(&s.choice, Choice.FIRST, "First");
			ui.selectable_value(&s.choice, Choice.SECOND, "Second");
			if (ui.add(&&selectable_label::new(s.choice == Choice.THIRD, "Third")).clicked()) s.choice = Choice.THIRD;
		}, s);
		ui.end_row();

		ui.label("Hyperlink");
		ui.horizontal(fn (Ui* ui, void* user) {
			ui.hyperlink("https://github.com/emilk/egui");
			ui.hyperlink_to("egui on docs.rs", "https://docs.rs/egui");
			ui.add(&&hyperlink::from_label_and_url("new tab", "https://example.com").open_in_new_tab(true));
		});
		ui.end_row();

		ui.label("Link");
		if (ui.link("A link that acts like a button").clicked()) s.clicks++;
		ui.end_row();

		ui.label("Label");
		ui.vertical(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.label("A plain label");
			if (ui.add(&&label::new("A clickable label (Sense::click)").sense(egui::SENSE_CLICK)).clicked()) s.label_clicks++;
			ui.labelf("label clicks: %d", s.label_clicks);
			ui.add(&&label::new("A selectable label: drag over me to select").selectable(true));
			ui.add(&&label::new("Not selectable").selectable(false));
			ui.add(&&label::new(rich_text::new("Rich text").color(color32::ORANGE).strong().underline()));
		}, s);
		ui.end_row();

		ui.label("Spinner");
		ui.horizontal(fn (Ui* ui, void* user) {
			ui.spinner();
			ui.add(&&spinner::new().size(24).color(color32::LIGHT_RED));
		});
		ui.end_row();

		ui.label("Separator");
		ui.horizontal(fn (Ui* ui, void* user) {
			ui.label("left");
			ui.add(&&separator::new().vertical());
			ui.label("middle");
			ui.separator();
			ui.label("right");
		});
		ui.end_row();

		ui.label("Enabled / visible");
		ui.horizontal(fn (Ui* ui, void* user) {
			ui.add_enabled(false, &&button::new("Disabled button")).on_disabled_hover_text("This button is disabled");
			ui.add_visible(false, &&button::new("Invisible button"));
			ui.label("<- invisible");
		});
		ui.end_row();
	}, self);
	ui.add(&&separator::new().spacing(20));
	ui.add(&&separator::new().horizontal().grow(10));
	ui.add(&&separator::new().horizontal().shrink(30));
}

// ---------------------------------------------------------------------------------------------------------------------
// Text

<* The suggestions of the completion popup. *>
fn Suggestion[] suggest_words(CompletionQuery* query, void* user) @private
{
	List{Suggestion} out;
	out.tinit();
	foreach (w : (String[]){ "/help", "/hello", "/clear", "/quit", "apple", "apricot", "banana", "blueberry" })
	{
		if (query.word.len && w.starts_with(query.word)) out.push(suggestion::new(w).description("word"));
	}
	return out.array_view();
}

fn void GalleryState.text_ui(&self, Ui* ui)
{
	ui.heading("Heading");
	ui.label("Plain label");
	ui.strong("Strong");
	ui.weak("Weak");
	ui.small("Small");
	ui.monospace("Monospace");
	ui.code("code");
	ui.colored_label(color32::LIGHT_RED, "Colored label");
	ui.add(&&label::new(rich_text::new("italics").italics()));
	ui.add(&&label::new(rich_text::new("strikethrough").strikethrough()));
	ui.add(&&label::new(rich_text::new("background").background_color(color32::DARK_BLUE).color(color32::WHITE)));
	ui.add(&&label::new(rich_text::new("raised").raised()));
	ui.add(&&label::new(rich_text::new("Big").size(28)));
	ui.add(&&label::new(rich_text::new("Heading style").heading()));
	ui.add(&&label::new(widget_text::concat(ui, { rich_text::new("Concatenated "), rich_text::new("rich ").strong(), rich_text::new("text").color(color32::YELLOW) })));
	ui.separator();

	ui.label("Wrapping, truncation and extension:");
	ui.allocate_ui({ 260, 200 }, fn (Ui* ui, void* user) {
		ui.add(&&label::new(LOREM).wrap());
		ui.add(&&label::new(LOREM).truncate());
		ui.add(&&label::new("Halign right").halign(MAX));
	});
	ui.add(&&label::new("This label extends past the edge without wrapping: " +++ LOREM).extend());
	ui.separator();

	grid::new("text_edit_grid").num_columns(2).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("Single line");
		ui.text_edit_singleline(&s.single);
		ui.end_row();

		ui.label("With hint");
		ui.add(&&text_edit::singleline(&s.hinted).hint_text("Type something here"));
		ui.end_row();

		ui.label("Password");
		ui.add(&&text_edit::singleline(&s.password).password(true));
		ui.end_row();

		ui.label("Char limit 12");
		ui.add(&&text_edit::singleline(&s.limited).char_limit(12));
		ui.end_row();

		ui.label("Read only");
		ui.add(&&text_edit::singleline(&s.read_only).interactive(false));
		ui.end_row();

		ui.label("Immutable buffer");
		ui.add(&&text_edit::singleline(&&(StrBuffer){ "This is a &str: you cannot edit it" }));
		ui.end_row();

		ui.label("Fixed width, aligned");
		ui.add(&&text_edit::singleline(&s.single).desired_width(120).horizontal_align(CENTER));
		ui.end_row();

		ui.label("Completion");
		CompletionOutput out = completion_popup::new(ui.make_persistent_id("gallery_completion")).max_height(120)
			.show(ui, text_edit::singleline(&s.completion).hint_text("Type /h or a fruit"), &suggest_words);
		ui.end_row();

		ui.label("Multiline");
		ui.add(&&text_edit::multiline(&s.multi).desired_rows(4).hint_text("Many lines"));
		ui.end_row();

		ui.label("Without frame");
		ui.add(&&text_edit::multiline(&s.multi).frame(frame::none()).desired_rows(2));
		ui.end_row();
	}, self);

	ui.label("Code editor (egui_extras syntax highlighting):");
	ui.add(&&text_edit::multiline(&self.code).code_editor().desired_rows(6).desired_width(float::inf)
		.layouter(fn Galley*(Ui* ui, TextBuffer text, float wrap_width, void* user) {
			CodeTheme theme = code_theme::from_memory(ui.ctx, &ui.style);
			LayoutJob job = syntax_highlighting::highlight(ui.ctx, &ui.style, &theme, text.as_str(), "rs");
			job.wrap.max_width = wrap_width;
			return ui.ctx.layout_job(job);
		}));
	ui.label("ui.code_editor:");
	ui.code_editor(&self.code);
	ui.label("Code view:");
	CodeTheme theme = code_theme::from_memory(ui.ctx, &ui.style);
	syntax_highlighting::code_view_ui(ui, &theme, CODE_SAMPLE, "rs");
	syntax_highlighting::code_view_ui(ui, &theme, "SELECT * FROM t; -- unknown language", "nosuchlang");
}

// ---------------------------------------------------------------------------------------------------------------------
// Values

<* A DragValue formatter showing seconds as h:mm:ss. *>
fn String format_hms(Allocator allocator, double value, sz min_decimals, sz max_decimals, void* user) @private
{
	long total = (long)math::floor(value);
	if (total < 0) total = 0;
	return string::format(allocator, "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60);
}

<* The parser of `format_hms`: h:mm:ss or plain seconds. *>
fn double? parse_hms(String text, void* user) @private
{
	String[] parts = text.trim().tsplit(":");
	double total = 0;
	foreach (p : parts)
	{
		double? v = p.trim().to_double();
		if (catch err = v) return err~;
		total = total * 60 + v;
	}
	return total;
}

fn void GalleryState.values_ui(&self, Ui* ui)
{
	ui.label("Sliders:");
	ui.add(&&slider::new(&self.slider_f, 0.0f, 100.0f).text("float"));
	ui.add(&&slider::new(&self.slider_i, -10, 10).text("integer"));
	ui.add(&&slider::new(&self.slider_log, 0.01, 10000.0).logarithmic(true).text("logarithmic"));
	ui.add(&&slider::new(&self.slider_unclamped, 0.0f, 100.0f).clamping(NEVER).text("never clamped"));
	ui.add(&&slider::new(&self.slider_unclamped, 0.0f, 100.0f).clamping(EDITS).text("clamp edits"));
	ui.add(&&slider::new(&self.slider_step, 0.0f, 100.0f).step_by(5).text("step 5"));
	ui.add(&&slider::new(&self.slider_trailing, 0.0f, 1.0f).trailing_fill(true).text("trailing fill"));
	ui.add(&&slider::new(&self.slider_handle, 0.0f, 10.0f).handle_shape(handle_shape::rect(0.5f)).text("rect handle"));
	ui.add(&&slider::new(&self.slider_prefix, 0.0f, 100.0f).prefix("$").suffix(" USD").text("prefix/suffix"));
	ui.add(&&slider::new(&self.slider_f, 0.0f, 100.0f).show_value(false).text("no value"));
	ui.add(&&slider::new(&self.slider_f, 0.0f, 100.0f).smart_aim(false).fixed_decimals(3).text("3 decimals"));
	ui.add(&&slider::new(&self.slider_f, 100.0f, 0.0f).text("reversed range"));
	ui.add(&&slider::new(&self.slider_f, 0.0f, 100.0f).width(300).text("width 300"));
	ui.add(&&slider::new(&self.slider_i, -10, 10).text_color(color32::YELLOW).text("text color"));
	ui.add(&&slider::from_get_set(0, 360, fn double(double* new_value, void* user) {
		GalleryState* s = user;
		if (new_value) s.angle = (float)(*new_value * math::PI / 180.0);
		return s.angle * 180.0 / math::PI;
	}, self).suffix("°").text("from_get_set (degrees)"));
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.add(&&slider::new(&s.slider_vertical, 0.0f, 1.0f).vertical().text("vertical"));
		ui.add(&&slider::new(&s.slider_trailing, 0.0f, 1.0f).vertical().trailing_fill(true));
		ui.add(&&slider::new(&s.slider_i, -10, 10).orientation(VERTICAL));
	}, self);
	ui.separator();

	// C3 extension: the whole slider (rail, value box and text) fits the width it is given; the value box is laid
	// out first at its real size and the rail gets the rest.
	ui.label("Fill-width sliders (C3 extension):");
	ui.add(&&slider::new(&self.slider_fill[0], 0.0f, 100.0f).suffix(" %").text("fill_width").fill_width());
	ui.add(&&slider::new(&self.slider_fill[0], 0.0f, 100.0f).suffix(" %").text("desired_width(320)").desired_width(320));
	ui.label("In a settings form: a CssGrid with a fr(1) column, so the sliders follow the page width:");
	Track[2] columns = { track::auto(), track::fr(1) };
	css_grid::new().columns(&columns).gap2({ 12, 4 }).align_items(CENTER).id_salt("fill_sliders").show(ui, fn (GridUi* g, void* user) {
		GalleryState* s = user;
		g.add(grid_item::new(), &&label::new("Volume"));
		g.add(grid_item::new(), &&slider::new(&s.slider_fill[0], 0.0f, 100.0f).suffix(" %").fill_width());
		g.add(grid_item::new(), &&label::new("Opacity"));
		g.add(grid_item::new(), &&slider::new(&s.slider_fill[1], 0.0f, 1.0f).fixed_decimals(2).fill_width());
		g.add(grid_item::new(), &&label::new("Buffer size"));
		g.add(grid_item::new(), &&slider::new(&s.slider_fill[2], 16.0f, 4096.0f).logarithmic(true).integer().suffix(" KiB").min_rail_length(60).fill_width());
	}, self);
	ui.separator();

	ui.label("Range sliders:");
	ui.add(&&range_slider::new(&self.range_low, &self.range_high, 0.0, 100.0).text("range"));
	ui.add(&&range_slider::new(&self.range_int_low, &self.range_int_high, 0, 10).min_separation(1).text("integer range"));
	ui.add(&&range_slider::new(&self.range_low, &self.range_high, 0.0, 100.0).vertical().show_value(false));
	ui.separator();

	ui.label("DragValues:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.add(&&drag_value::new(&s.drag_int));
		ui.add(&&drag_value::new(&s.drag_f).speed(0.01).range(-10, 10).prefix("x: "));
		ui.add(&&drag_value::new(&s.drag_f).fixed_decimals(4).suffix(" m"));
		ui.add(&&drag_value::new(&s.drag_hex).hexadecimal(4, false, true).prefix("0x"));
		ui.add(&&drag_value::new(&s.drag_bin).binary(8, false).prefix("0b"));
		ui.add(&&drag_value::new(&s.drag_int).octal(3, false).prefix("0o"));
		ui.add(&&drag_value::new(&s.drag_custom).speed(10).range(0, 360000)
			.custom_formatter(&format_hms).custom_parser(&parse_hms));
		ui.add(&&drag_value::new(&s.drag_f).clamp_existing_to_range(false).range(0, 1));
		ui.add(&&drag_value::new(&s.drag_f).update_while_editing(false).min_size({ 80, 0 }));
	}, self);
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("drag_angle:");
		ui.drag_angle(&s.angle);
		ui.label("drag_angle_tau:");
		ui.drag_angle_tau(&s.angle_tau);
	}, self);
	ui.separator();

	ui.label("Progress bars:");
	ui.add(&&slider::new(&self.progress, 0.0f, 1.0f).text("progress"));
	ui.checkbox(&self.animate_progress, "Animate");
	ui.add(&&progress_bar::new(self.progress));
	ui.add(&&progress_bar::new(self.progress).show_percentage().animate(self.animate_progress));
	ui.add(&&progress_bar::new(self.progress).text("Loading...").desired_width(200));
	ui.add(&&progress_bar::new(self.progress).fill(color32::DARK_GREEN).corner_radius(corner_radius::same(2)).desired_height(8));
	ui.progress_bar(1.5f);
	ui.progress_bar(-0.5f);
	ui.separator();

	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		egui::reset_button(ui, &s.slider_f, "Reset float");
		egui::reset_button_with(ui, &s.slider_i, "Reset int to 3", 3);
	}, self);
}

// ---------------------------------------------------------------------------------------------------------------------
// Selection

const String[*] FIVE_NAMES = { "Zero", "One", "Two", "Three", "Four" };

fn void GalleryState.selection_ui(&self, Ui* ui)
{
	combo_box::from_label("ComboBox::from_label").selected_text(CHOICE_NAMES[self.combo_choice.ordinal]).show_ui(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.selectable_value(&s.combo_choice, Choice.FIRST, "First");
		ui.selectable_value(&s.combo_choice, Choice.SECOND, "Second");
		ui.selectable_value(&s.combo_choice, Choice.THIRD, "Third");
	}, self);
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("from_id_salt, width 200, 100 items:");
		combo_box::from_id_salt("many_items").selected_text(string::tformat("Item %d", s.many_index)).width(200).height(150)
			.show_ui(ui, fn (Ui* ui, void* user) {
				GalleryState* s = user;
				for (int i = 0; i < 100; i++) ui.selectable_value(&s.many_index, i, string::tformat("Item %d", i));
			}, s);
	}, self);
	combo_box::new("show_index_combo", "ComboBox::show_index").show_index(ui, &self.combo_index, FIVE_NAMES.len,
		fn String(usz i, void* user) => FIVE_NAMES[i]);
	combo_box::from_label("Wrapping combo").selected_text(LOREM).width(150).wrap().show_ui(ui, fn (Ui* ui, void* user) {
		ui.label(LOREM);
	});
	combo_box::from_label("Truncating combo").selected_text(LOREM).width(150).truncate().close_behavior(CLOSE_ON_CLICK_OUTSIDE)
		.show_ui(ui, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.checkbox(&s.checked, "Stays open on click");
		}, self);
	combo_box::from_label("Custom icon").selected_text("icon").icon(fn (Ui* ui, Rect rect, WidgetVisuals* visuals, bool is_open, void* user) {
		ui.painter.circle_filled(rect.center(), rect.width() / 2, is_open ? color32::GREEN : visuals.fg_stroke.color);
	}).show_ui(ui, fn (Ui* ui, void* user) { ui.label("Nothing to pick"); });
	ui.separator();

	ui.label("Selectable values:");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.selectable_value(&s.selectable_choice, Choice.FIRST, "First");
		ui.selectable_value(&s.selectable_choice, Choice.SECOND, "Second");
		ui.selectable_value(&s.selectable_choice, Choice.THIRD, "Third");
	}, self);
	ui.toggle_value(&self.toggle_value, "toggle_value");
	ui.add(&&button::selectable(self.toggle_value, "button::selectable"));
}

// ---------------------------------------------------------------------------------------------------------------------
// Color

fn void GalleryState.color_ui(&self, Ui* ui)
{
	grid::new("color_grid").num_columns(2).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("color_edit_button_srgba (Color32)");
		ui.color_edit_button_srgba(&s.color32);
		ui.end_row();
		ui.label("color_edit_button_srgb");
		ui.color_edit_button_srgb(&s.srgb);
		ui.end_row();
		ui.label("color_edit_button_rgb");
		ui.color_edit_button_rgb(&s.rgb);
		ui.end_row();
		ui.label("color_edit_button_hsva");
		ui.color_edit_button_hsva(&s.hsva);
		ui.end_row();
		ui.label("color_edit_button_srgba_unmultiplied");
		ui.color_edit_button_srgba_unmultiplied(&s.srgba_unmul);
		ui.end_row();
		ui.label("color_edit_button_srgba_premultiplied");
		ui.color_edit_button_srgba_premultiplied(&s.srgba_premul);
		ui.end_row();
		ui.label("color_edit_button_rgba_premultiplied");
		ui.color_edit_button_rgba_premultiplied(&s.rgba_premul);
		ui.end_row();
		ui.label("color_edit_button_rgba_unmultiplied");
		ui.color_edit_button_rgba_unmultiplied(&s.rgba_unmul);
		ui.end_row();
		ui.label("color_picker::color_edit_button_rgba (additive)");
		color_picker::color_edit_button_rgba(ui, &s.rgba, BLEND_OR_ADDITIVE);
		ui.end_row();
		ui.label("color_picker::color_edit_button_srgba (opaque)");
		color_picker::color_edit_button_srgba(ui, &s.picker_opaque, OPAQUE);
		ui.end_row();
		ui.label("show_color");
		color_picker::show_color(ui, s.color32, { 40, 20 });
		ui.end_row();
	}, self);
	ui.separator();
	ui.horizontal_top(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.vertical(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.label("Inline color picker (Color32):");
			color_picker::color_picker_color32(ui, &s.picker_color, Alpha.ONLY_BLEND);
		}, s);
		ui.vertical(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.label("Inline HSVA picker:");
			color_picker::color_picker_hsva_2d(ui, &s.picker_hsva, BLEND_OR_ADDITIVE);
		}, s);
	}, self);
}

// ---------------------------------------------------------------------------------------------------------------------
// Images

fn void GalleryState.images_ui(&self, Ui* ui)
{
	if (!self.has_texture)
	{
		ui.spinner();
		return;
	}
	TextureId id = self.texture.id;
	ui.label("ui.image (a texture made with ctx.load_texture from a ColorImage):");
	ui.image(id, { 64, 64 });
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		TextureId id = s.texture.id;
		ui.add(&&image::from_texture(&s.texture));
		ui.add(&&image::new(id, { 96, 48 }).tint(color32::LIGHT_RED));
		ui.add(&&image::new(id, { 64, 64 }).uv(rect::from_min_max({ 0, 0 }, { 0.5f, 0.5f })));
		ui.add(&&image::new(id, { 64, 64 }).corner_radius(corner_radius::same(16)));
		ui.add(&&image::new(id, { 64, 64 }).bg_fill(color32::WHITE).rotate(s.image_angle, { 0.5f, 0.5f }));
		ui.add(&&image::new(id, { 64, 64 }).fit_to_original_size(0.5f));
		ui.add(&&image::from_texture(&s.texture).max_width(32).maintain_aspect_ratio(true));
		ui.add(&&image::from_texture(&s.texture).fit_to_fraction({ 0.2f, 0.2f }));
		if (ui.add(&&image::new(id, { 48, 48 }).sense(egui::SENSE_CLICK).alt_text("clickable image")).clicked()) s.image_clicks++;
		ui.labelf("image clicks: %d", s.image_clicks);
	}, self);
	ui.add(&&slider::new(&self.image_angle, 0.0f, (float)math::PI * 2).text("rotation"));
	ui.separator();
	ui.label("Image buttons (Button::image):");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		if (ui.add(&&button::image(image::new(s.texture.id, { 32, 32 }))).clicked()) s.image_clicks++;
		if (ui.add(&&button::image(image::new(s.texture.id, { 32, 32 })).selected(true)).clicked()) s.image_clicks++;
		if (ui.add(&&button::image(image::new(s.texture.id, { 32, 32 })).frame(false)).clicked()) s.image_clicks++;
	}, self);
	ui.separator();
	ui.label("SVG from bytes (egui_extras loaders):");
	ui.add(&&image::from_bytes("bytes://gallery.svg", SVG_SAMPLE).fit_to_exact_size({ 64, 64 }));
	ui.label("A missing file (shows an error):");
	ui.add(&&image::from_uri("file://does/not/exist.png").fit_to_exact_size({ 32, 32 }).show_loading_spinner(true));
}

// ---------------------------------------------------------------------------------------------------------------------
// Layout

fn void GalleryState.layout_ui(&self, Ui* ui)
{
	ui.label("horizontal:");
	ui.horizontal(fn (Ui* ui, void* user) {
		for (int i = 0; i < 5; i++) ui.button(string::tformat("H%d", i));
	});
	ui.label("horizontal_wrapped:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		for (int i = 0; i < 40; i++) ui.button(string::tformat("W%d", i));
	});
	ui.label("horizontal_centered / horizontal_top:");
	ui.allocate_ui({ 400, 40 }, fn (Ui* ui, void* user) {
		ui.horizontal_centered(fn (Ui* ui, void* user) { ui.label("centered"); ui.button("button"); });
	});
	ui.horizontal_top(fn (Ui* ui, void* user) { ui.label("top"); ui.add(&&button::new("tall").min_size({ 0, 40 })); });
	ui.label("vertical_centered:");
	ui.vertical_centered(fn (Ui* ui, void* user) { ui.label("centered"); ui.button("button"); });
	ui.vertical_centered_justified(fn (Ui* ui, void* user) { ui.button("vertical_centered_justified"); });
	ui.label("columns(3):");
	ui.columns(3, fn (Ui[] cols, void* user) {
		foreach (i, &col : cols)
		{
			col.labelf("Column %d", i);
			col.button("button");
		}
	});
	ui.separator();

	ui.label("with_layout, every direction and alignment:");
	egui::Direction[4] dirs = { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_DOWN, BOTTOM_UP };
	Align[3] aligns = { MIN, CENTER, MAX };
	foreach (dir : dirs)
	{
		foreach (align : aligns)
		{
			Layout l = layout::from_main_dir_and_cross_align(dir, align);
			frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
				Layout* l = user;
				ui.allocate_ui_with_layout({ 300, 60 }, *l, fn (Ui* ui, void* user) {
					ui.label("a");
					ui.button("b");
					ui.label("c");
				});
			}, &l);
		}
	}
	// (with_layout would center the row in all the visible height: give it a fixed height instead.)
	ui.allocate_ui_with_layout({ ui.available_width(), 60 }, layout::right_to_left(CENTER).with_main_wrap(true), fn (Ui* ui, void* user) {
		for (int i = 0; i < 10; i++) ui.button(string::tformat("RTL wrap %d", i));
	});
	ui.with_layout(layout::top_down_justified(CENTER), fn (Ui* ui, void* user) { ui.button("top_down_justified"); });
	ui.allocate_ui({ 300, 40 }, fn (Ui* ui, void* user) {
		ui.centered_and_justified(fn (Ui* ui, void* user) { ui.button("centered_and_justified"); });
	});
	ui.separator();

	ui.label("indent:");
	ui.indent("indent_demo", fn (Ui* ui, void* user) {
		ui.label("indented");
		ui.indent("indent_demo2", fn (Ui* ui, void* user) { ui.label("more indented"); });
	});
	ui.add_space(20);
	ui.label("(20 points of add_space above)");
	ui.allocate_ui({ 200, 50 }, fn (Ui* ui, void* user) {
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("allocate_ui 200x50"); });
	});
	ui.scope(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.style_mut().spacing.item_spacing = { s.tweak_spacing, s.tweak_spacing };
		ui.visuals_mut().override_text_color = color32::LIGHT_GREEN;
		ui.visuals_mut().has_override_text_color = true;
		ui.label("scope with style_mut tweaks:");
		ui.add(&&slider::new(&s.tweak_spacing, 0.0f, 30.0f).text("item spacing"));
		ui.horizontal(fn (Ui* ui, void* user) { ui.button("a"); ui.button("b"); ui.button("c"); });
	}, self);
	ui.label("add_enabled_ui(false):");
	ui.add_enabled_ui(false, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.button("disabled button");
		ui.checkbox(&s.checked, "disabled checkbox");
		ui.add(&&slider::new(&s.slider_f, 0.0f, 100.0f));
	}, self);
	ui.label("add_visible_ui(false) / set_invisible:");
	ui.add_visible_ui(false, fn (Ui* ui, void* user) { ui.button("invisible"); });
	ui.scope(fn (Ui* ui, void* user) { ui.set_invisible(); ui.label("invisible label"); });
	ui.scope(fn (Ui* ui, void* user) { ui.multiply_opacity(0.4f); ui.button("40% opacity"); });
	ui.push_id("pushed", fn (Ui* ui, void* user) { ui.button("push_id"); });
	ui.push_id_int(42, fn (Ui* ui, void* user) { ui.button("push_id_int"); });
	ui.scope(fn (Ui* ui, void* user) {
		ui.set_width(220);
		ui.set_min_height(40);
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("set_width 220 / set_min_height 40"); });
	});
	ui.horizontal(fn (Ui* ui, void* user) {
		sides::new().show(ui,
			fn (Ui* ui, void* user) { ui.label("Sides: left"); }, null,
			fn (Ui* ui, void* user) { ui.button("right"); }, null);
	});
	aligned::new(emath::RIGHT_CENTER).id_salt("aligned_demo").show(ui, fn (Ui* ui, void* user) { ui.label("Aligned right"); });
	ui.with_visual_transform(ts_transform::from_translation({ 20, 0 }), fn (Ui* ui, void* user) { ui.label("with_visual_transform (moved 20 right)"); });
}

// ---------------------------------------------------------------------------------------------------------------------
// Containers

<* An icon for the CollapsingHeader: a circle that fills up as it opens. *>
fn void circle_icon(Ui* ui, float openness, Response* response, void* user) @private
{
	Stroke stroke = ui.style.interact(response).fg_stroke;
	float radius = math::lerp(2.0f, 3.0f, openness);
	ui.painter.circle_filled(response.rect.center(), radius, stroke.color);
}

fn void GalleryState.containers_ui(&self, Ui* ui)
{
	ui.collapsing("ui.collapsing", fn (Ui* ui, void* user) {
		ui.label("Body of ui.collapsing");
		ui.collapsing("Nested", fn (Ui* ui, void* user) {
			ui.label("Nested body");
			ui.collapsing("Nested deeper", fn (Ui* ui, void* user) { ui.label("Deepest"); });
		});
	});
	collapsing_header::new("CollapsingHeader default open").default_open(true).show(ui, fn (Ui* ui, void* user) { ui.label("Open by default"); });
	collapsing_header::new("With custom icon").icon(&circle_icon).show(ui, fn (Ui* ui, void* user) { ui.label("Custom icon"); });
	collapsing_header::new("With background").show_background(true).show(ui, fn (Ui* ui, void* user) { ui.label("Background"); });
	collapsing_header::new("Disabled header").enabled(false).show(ui, fn (Ui* ui, void* user) { ui.label("Can't open"); });
	collapsing_header::new("Unindented").show_unindented(ui, fn (Ui* ui, void* user) { ui.label("Not indented"); });
	collapsing_header::new("Controlled (open)").open(self.collapsing_open).show(ui, fn (Ui* ui, void* user) { ui.label("Opened by the checkbox"); });
	ui.checkbox(&self.collapsing_open, "Open the controlled header");
	CollapsingState state = collapsing_state::load_with_default_open(ui.ctx, ui.make_persistent_id("collapsing_state_demo"), false);
	HeaderResponse header = state.show_header(ui, fn (Ui* ui, void* user) {
		ui.label("CollapsingState with a custom header");
		ui.button("A button in the header");
	});
	header.body(fn (Ui* ui, void* user) { ui.label("CollapsingState body"); });
	collapsing_header::custom(ui, "custom_header",
		fn (Ui* ui, void* user) { ui.strong("collapsing_header::custom"); }, null,
		fn (Ui* ui, void* user) { ui.label("custom body"); }, null);
	ui.separator();

	ui.label("Frames:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("group"); });
		ui.group(fn (Ui* ui, void* user) { ui.label("ui.group"); });
		frame::canvas(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("canvas"); });
		frame::dark_canvas(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("dark canvas"); });
		frame::window(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("window frame"); });
		frame::popup(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("popup frame"); });
		frame::menu(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("menu frame"); });
		frame::new()
			.fill(color32::DARK_BLUE)
			.stroke({ 3, color32::GOLD })
			.inner_margin(margin::same(16))
			.outer_margin(margin::same(8))
			.corner_radius(corner_radius::same(10))
			.shadow({ { 4, 6 }, 12, 2, color32::from_rgba_unmultiplied(0, 0, 0, 160) })
			.show(ui, fn (Ui* ui, void* user) {
				// The fill is fixed, so is the text colour (an explicit colour wins over a theme's label colour).
				ui.add(&&label::new(rich_text::new("custom stroke, margins and shadow").color(color32::WHITE)));
			});
		frame::new().fill(color32::DARK_GREEN).multiply_with_opacity(0.5f).inner_margin(margin::same(6))
			.show(ui, fn (Ui* ui, void* user) { ui.add(&&label::new(rich_text::new("50% opacity").color(color32::WHITE))); });
	});
	ui.separator();

	ui.label("ScrollArea (both axes, always visible bars):");
	scroll_area::both().id_salt("scroll_both").max_height(120).max_width(300).scroll_bar_visibility(ALWAYS_VISIBLE)
		.show(ui, fn (Ui* ui, void* user) {
			for (int i = 0; i < 30; i++) ui.label(string::tformat("Row %d: %s", i, LOREM));
		});
	ui.label("ScrollArea::show_rows (10 000 rows):");
	scroll_area::vertical().id_salt("scroll_rows").max_height(100).show_rows(ui, ui.text_style_height(BODY), 10000,
		fn (Ui* ui, usz start, usz end, void* user) {
			for (usz i = start; i < end; i++) ui.label(string::tformat("Row %d of 10000", i));
		});
	ui.label("ScrollArea::show_viewport:");
	scroll_area::both().id_salt("scroll_viewport").max_height(100).show_viewport(ui, fn (Ui* ui, Rect viewport, void* user) {
		ui.set_width(1000);
		ui.set_height(1000);
		ui.label(string::tformat("viewport %s", viewport));
	});
	ui.label("Stick to bottom:");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		if (ui.button("Add row").clicked()) s.stick_rows++;
		ui.labelf("%d rows", s.stick_rows);
	}, self);
	scroll_area::vertical().id_salt("scroll_stick").max_height(80).stick_to_bottom(true).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		for (int i = 0; i < s.stick_rows; i++) ui.label(string::tformat("Log line %d", i));
	}, self);
	ui.label("Hidden scroll bars, no animation, horizontal:");
	scroll_area::horizontal().id_salt("scroll_hidden").scroll_bar_visibility(ALWAYS_HIDDEN).animated(false).show(ui, fn (Ui* ui, void* user) {
		ui.horizontal(fn (Ui* ui, void* user) {
			for (int i = 0; i < 40; i++) ui.button(string::tformat("B%d", i));
		});
	});
	ui.separator();

	ui.label("Resize:");
	resize::new().id_salt("resize_demo").default_size({ 200, 80 }).min_size({ 50, 30 }).max_size({ 500, 300 }).show(ui, fn (Ui* ui, void* user) {
		ui.label("Drag the corner to resize me");
		ui.add(&&label::new(LOREM).wrap());
	});
	ui.separator();

	ui.label("Panels inside a Ui (show_inside):");
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.set_height(200);
		ui.set_width(ui.available_width());
		panel::top("inner_top").show_inside(ui, fn (Ui* ui, void* user) { ui.label("Top panel"); });
		panel::bottom("inner_bottom").resizable(true).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Bottom panel (resizable)"); });
		panel::left("inner_left").resizable(true).default_width(80).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Left"); });
		panel::right("inner_right").resizable(false).exact_width(70).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Right"); });
		(void)panel::left("inner_collapsible").show_collapsible(ui, &s.panel_expanded, fn (Ui* ui, void* user) { ui.label("Collapsible"); });
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* user) {
			ui.label("Central panel");
			ui.add(&&label::new(LOREM).wrap());
		});
	}, self);
	ui.separator();

	ui.label("Grid (striped, 3 columns):");
	grid::new("striped_grid").striped(true).num_columns(3).min_col_width(60).show(ui, fn (Ui* ui, void* user) {
		for (int r = 0; r < 6; r++)
		{
			for (int c = 0; c < 3; c++) ui.label(string::tformat("cell %d,%d", r, c));
			ui.end_row();
		}
	});
	ui.separator();

	ui.label("Scene (pan and zoom):");
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.set_height(150);
		scene::new().zoom_range({ 0.1f, 4.0f }).show(ui, &s.scene_rect, fn (Ui* ui, void* user) {
			ui.label("Pan with drag, zoom with ctrl+scroll");
			ui.button("A button in a scene");
		});
	}, self);
	ui.separator();

	ui.label("Modal:");
	if (ui.button("Open modal").clicked()) self.modal_open = true;
	ui.labelf("confirmed %d times", self.modal_confirms);
	if (self.modal_open)
	{
		ModalResponse r = modal::new(id::new("gallery_modal")).show(ui.ctx, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.heading("A modal");
			ui.label("Are you sure?");
			ui.horizontal(fn (Ui* ui, void* user) {
				GalleryState* s = user;
				if (ui.button("Yes").clicked()) { s.modal_confirms++; ui.close(); }
				if (ui.button("No").clicked()) ui.close();
			}, s);
		}, self);
		if (r.should_close()) self.modal_open = false;
	}
	ui.separator();

	ui.label("Drag and drop (reorder, or move between columns):");
	self.dnd_ui(ui);
}

<* The drag-and-drop page: two columns of items to reorder. *>
fn void GalleryState.dnd_ui(&self, Ui* ui)
{
	bool has_move = false;
	DndLocation from;
	DndLocation to;
	for (sz col = 0; col < 2; col++)
	{
		DndLocation payload;
		bool dropped;
		DndColumnCtx c = { self, col, &has_move, &from, &to };
		ui.dnd_drop_zone(DndLocation, frame::new().inner_margin(margin::same(4)), fn (Ui* ui, void* user) {
			DndColumnCtx* c = user;
			ui.set_min_size({ 120, 40 });
			List{int}* items = &c.state.dnd_columns[c.col];
			foreach (row, &item : *items)
			{
				Id id = id::new("gallery_dnd").with((ulong)c.col).with((ulong)row);
				DndLocation here = { c.col, row };
				InnerResponse r = ui.dnd_drag_source(id, here, fn (Ui* ui, void* user) {
					ui.label(string::tformat("Item %d", *(int*)user));
				}, item);
				if (try DndLocation dragged = r.response.dnd_release_payload(DndLocation))
				{
					*c.has_move = true;
					*c.from = dragged;
					*c.to = here;
				}
			}
		}, &c, &payload, &dropped);
		if (dropped && !has_move)
		{
			has_move = true;
			from = payload;
			to = { col, self.dnd_columns[col].len() };
		}
	}
	if (!has_move) return;
	List{int}* src = &self.dnd_columns[from.col];
	List{int}* dst = &self.dnd_columns[to.col];
	if (from.row >= src.len()) return;
	int value = (*src)[from.row];
	src.remove_at(from.row);
	sz at = to.row;
	if (from.col == to.col && from.row < at) at--;
	if (at > dst.len()) at = dst.len();
	dst.insert_at(at, value);
}

<* The captures of a drag-and-drop column. *>
struct DndColumnCtx @private
{
	GalleryState* state;
	sz col;
	bool* has_move;
	DndLocation* from;
	DndLocation* to;
}

// ---------------------------------------------------------------------------------------------------------------------
// Menus / popups

fn void GalleryState.menus_ui(&self, Ui* ui)
{
	menu_bar::new().ui(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.menu_button("File", fn (Ui* ui, void* user) {
			GalleryState* s = user;
			if (ui.add(&&button::new("New").shortcut_text(ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::COMMAND, Key.N)))).clicked()) s.menu_actions++;
			if (ui.add(&&button::new("Open...").shortcut_text(ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::COMMAND, Key.O)))).clicked()) s.menu_actions++;
			ui.menu_button("Open recent", fn (Ui* ui, void* user) {
				GalleryState* s = user;
				for (int i = 0; i < 5; i++) if (ui.button(string::tformat("recent_%d.txt", i)).clicked()) s.menu_actions++;
				ui.menu_button("Even more", fn (Ui* ui, void* user) {
					ui.button("Deeply nested");
					ui.menu_button("Deeper", fn (Ui* ui, void* user) { ui.button("The bottom"); });
				}, s);
			}, s);
			ui.separator();
			if (ui.button("Quit (does nothing)").clicked()) s.menu_actions++;
		}, s);
		ui.menu_button("Edit", fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.checkbox(&s.menu_checkbox, "A checkbox in a menu");
			ui.radio_value(&s.menu_radio, Choice.FIRST, "Radio one");
			ui.radio_value(&s.menu_radio, Choice.SECOND, "Radio two");
			ui.add(&&slider::new(&s.slider_f, 0.0f, 100.0f).text("slider"));
			sub_menu_button::new("SubMenuButton").ui(ui, fn (Ui* ui, void* user) {
				GalleryState* s = user;
				if (ui.button("Inside the sub menu").clicked()) s.menu_actions++;
				ui.close_menu();
			}, s);
			if (ui.button("Close menu").clicked()) ui.close();
		}, s);
		if (s.has_texture)
		{
			ui.menu_image_button(image::new(s.texture.id, { 14, 14 }), fn (Ui* ui, void* user) { ui.label("menu_image_button"); });
			ui.menu_image_text_button(image::new(s.texture.id, { 14, 14 }), widget_text::from("Image menu"), fn (Ui* ui, void* user) { ui.label("menu_image_text_button"); });
		}
		menu_button::new("MenuButton").config(menu_config::new().close_behavior(CLOSE_ON_CLICK_OUTSIDE)).ui(ui, fn (Ui* ui, void* user) {
			ui.label("Closes only on a click outside");
			ui.button("Click me, I stay open");
		});
	}, self);
	ui.labelf("menu actions: %d", self.menu_actions);
	ui.separator();

	ui.label("Popups:");
	Response r = ui.button("Toggle popup (popup::from_toggle_button_response)");
	(void)popup::from_toggle_button_response(&r).show(fn (Ui* ui, void* user) {
		ui.label("A popup below the button");
		ui.button("A button in the popup");
	});
	Response r2 = ui.button("Popup with close_behavior IGNORE_CLICKS");
	if (r2.clicked()) self.popup_open = !self.popup_open;
	(void)popup::from_response(&r2).open_bool(&self.popup_open).close_behavior(IGNORE_CLICKS).align(rect_align::RIGHT_START)
		.show(fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.label("Stays open until the button is clicked again");
			if (ui.button("Close").clicked()) s.popup_open = false;
		}, self);
	Response r3 = ui.label("Right-click me for a context menu");
	r3.context_menu(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		if (ui.button("Context action").clicked()) { s.menu_actions++; ui.close(); }
		ui.menu_button("Context submenu", fn (Ui* ui, void* user) { ui.button("Nested action"); });
	}, self);
	Response r4 = ui.add(&&button::new("Context menu on a button (popup::context_menu)"));
	(void)popup::context_menu(&r4).show(fn (Ui* ui, void* user) { ui.label("popup::context_menu"); });
	Response r5 = ui.button("Popup at the pointer");
	(void)popup::from_response(&r5).at_pointer_fixed().show(fn (Ui* ui, void* user) { ui.label("at the pointer"); });
}

// ---------------------------------------------------------------------------------------------------------------------
// Tooltips

fn void GalleryState.tooltips_ui(&self, Ui* ui)
{
	ui.button("on_hover_text").on_hover_text("A plain tooltip");
	ui.button("on_hover_ui").on_hover_ui(fn (Ui* ui, void* user) {
		ui.heading("Rich tooltip");
		ui.label("with several widgets");
		ui.spinner();
	});
	ui.add_enabled(false, &&button::new("on_disabled_hover_text")).on_disabled_hover_text("Shown when disabled");
	ui.add_enabled(false, &&button::new("on_disabled_hover_ui")).on_disabled_hover_ui(fn (Ui* ui, void* user) { ui.label("disabled ui tooltip"); });
	ui.button("on_hover_text_at_pointer").on_hover_text_at_pointer("Follows the pointer");
	ui.button("on_hover_ui_at_pointer").on_hover_ui_at_pointer(fn (Ui* ui, void* user) { ui.label("ui at the pointer"); });
	ui.button("Interactive tooltip").on_hover_ui(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("You can interact with me:");
		ui.checkbox(&s.checked, "A checkbox in a tooltip");
	}, self);
	ui.button("Hover cursor: pointing hand").on_hover_cursor(POINTING_HAND).on_hover_text("hand cursor");
	ui.label("A long tooltip").on_hover_text(LOREM);
	ui.add(&&label::new("Elided label with a tooltip of the full text: " +++ LOREM).truncate());
	Response r = ui.button("Tooltip::for_widget");
	(void)tooltip::for_widget(&r).show(fn (Ui* ui, void* user) { ui.label("Tooltip shown with Tooltip::for_widget"); });
	ui.label("Shown with show_tooltip_text when hovered").show_tooltip_text("show_tooltip_text");
}

// ---------------------------------------------------------------------------------------------------------------------
// Plots

<* A custom x axis formatter: the value as a time of day. *>
fn String time_axis(GridMark mark, double[2] range, void* user) @private
{
	double h = mark.value;
	if (h < 0 || h > 24) return "";
	return string::tformat("%02d:00", (int)h);
}

<* A label formatter: the name and the coordinates. *>
fn String? point_label(HoverPosition* pos, void* user) @private
{
	if (pos.kind == NEAR_DATA_POINT) return string::tformat("%s #%d\nx = %.2f\ny = %.2f", pos.plot_name, pos.index, pos.position[0], pos.position[1]);
	return string::tformat("x = %.2f\ny = %.2f", pos.position[0], pos.position[1]);
}

fn void GalleryState.plots_ui(&self, Ui* ui)
{
	ui.checkbox(&self.plot_linked, "Link the x axes of the two small plots");
	egui_plot::plot::new("lines_plot").height(220).legend(legend::default_().position(LEFT_TOP))
		.x_axis_label("x").y_axis_label("y").show_crosshair(true).label_formatter(&point_label)
		.show(ui, fn (PlotUi* p, void* user) {
			GalleryState* s = user;
			p.line(egui_plot::line::new("sin", plot_points::from_explicit_callback(fn double(double x, void* u) => math::sin(x), null, -10, 10, 256)).width(2));
			p.line(egui_plot::line::new("cos dashed", plot_points::from_explicit_callback(fn double(double x, void* u) => math::cos(x), null, -10, 10, 256))
				.style(line_style::dashed(8)));
			p.line(egui_plot::line::new("filled", plot_points::from_ys_f64({ 0.1, 0.5, 0.3, 0.9, 0.4 })).fill(0));
			p.points(egui_plot::points::new("points", plot_points::from_xy({ { -2, 1.5 }, { -1, 1.2 }, { 0, 1.8 }, { 1, 1.1 } }))
				.radius(4).shape(DIAMOND).filled(true));
			p.points(egui_plot::points::new("stems", plot_points::from_xy({ { 2, 0.5 }, { 3, -0.5 }, { 4, 0.8 } })).stems(0).shape(CROSS));
			p.polygon(egui_plot::polygon::new("polygon", plot_points::from_xy({ { 5, -1 }, { 7, -1 }, { 6, 0.5 } })).fill_color(color32::from_rgba_unmultiplied(255, 0, 0, 60)));
			p.text(egui_plot::text::new("text", plot_point::new(-6, -1), "A text item").anchor(emath::LEFT_BOTTOM));
			p.hline(egui_plot::hline::new("hline", 1.0).color(color32::GOLD));
			p.vline(egui_plot::vline::new("vline", -8).style(line_style::dotted(4)));
			p.arrows(egui_plot::arrows::new("arrows", plot_points::from_xy({ { 0, 0 }, { 1, 0 } }), plot_points::from_xy({ { 1, 1 }, { 2, -1 } })).tip_length(10));
			p.span(egui_plot::span::new("span", 8, 9).fill(color32::from_rgba_unmultiplied(0, 255, 0, 30)));
			if (s.has_texture) p.image(egui_plot::plot_image::new("image", s.texture.id, plot_point::new(-4, -0.5), { 2, 1 }));
		}, self);
	egui_plot::plot::new("bar_plot").height(160).legend(legend::default_()).allow_zoom(false).allow_drag(false)
		.show(ui, fn (PlotUi* p, void* user) {
			Bar[] bars = alloc::new_array(tmem, Bar, 8);
			foreach (i, &b : bars) *b = bar::new((double)i, math::sin((double)i) * 2 + 2).width(0.8);
			p.bar_chart(bar_chart::new("bars", bars).color(color32::LIGHT_BLUE));
			BoxElem[] boxes = alloc::new_array(tmem, BoxElem, 3);
			for (int i = 0; i < 3; i++)
			{
				boxes[i] = box_elem::new(10.0 + i * 1.5, box_spread::new(1.0 + i, 2.0 + i, 2.5 + i, 3.0 + i, 4.0 + i));
			}
			p.box_plot(box_plot::new("boxes", boxes).color(color32::ORANGE));
		});
	egui_plot::plot::new("heatmap_plot").height(140).show_axes(false).show_grid(false).show(ui, fn (PlotUi* p, void* user) {
		double[] values = alloc::new_array(tmem, double, 64);
		foreach (i, &v : values) *v = math::sin((double)i * 0.3) * math::cos((double)i * 0.11);
		p.heatmap(heatmap::new(values, 8).show_labels(false));
		p.add(egui_plot::filled_area::new("area", { 9, 10, 11, 12 }, { 0, 1, 0, 1 }, { 2, 3, 2.5, 3.5 }));
	});
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		Id group = id::new("gallery_linked_plots");
		egui_plot::plot::new("linked_a").width(260).height(140).link_axis(group, (Vec2b){ s.plot_linked, false })
			.x_axis_formatter(&time_axis).show(ui, fn (PlotUi* p, void* user) {
				p.line(egui_plot::line::new("a", plot_points::from_ys_f64({ 1, 3, 2, 5, 4, 6, 3 })));
			});
		egui_plot::plot::new("linked_b").width(260).height(140).link_axis(group, (Vec2b){ s.plot_linked, false })
			.data_aspect(1).y_axis_position(RIGHT).show(ui, fn (PlotUi* p, void* user) {
				p.line(egui_plot::line::new("b", plot_points::from_ys_f64({ 6, 3, 4, 2, 5, 1, 2 })));
			});
	}, self);
}

// ---------------------------------------------------------------------------------------------------------------------
// Tables / egui_extras

fn void GalleryState.tables_ui(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.checkbox(&s.table_striped, "Striped");
		ui.checkbox(&s.table_resizable, "Resizable");
		ui.checkbox(&s.table_clickable, "Clickable rows");
	}, self);
	ui.allocate_ui({ ui.available_width(), 260 }, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		table_builder::new(ui)
			.id_salt("gallery_table")
			.striped(s.table_striped)
			.resizable(s.table_resizable)
			.sense(s.table_clickable ? egui::SENSE_CLICK : egui::SENSE_HOVER)
			.cell_layout(layout::left_to_right(CENTER))
			.column(column::auto())
			.column(column::initial(120).at_least(40).clip(true))
			.column(column::initial(100).range({ 40, 300 }))
			.column(column::remainder())
			.max_scroll_height(220)
			.header(20, fn (TableRow* row, void* user) {
				row.col(fn (Ui* ui, void* user) { ui.strong("Row"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Clipped text"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Interaction"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Content"); });
			})
			.body(fn (TableBody* body, void* user) {
				body.rows(18, 1000, fn (TableRow* row, void* user) {
					GalleryState* s = user;
					sz index = row.index();
					row.set_selected(s.selected_row == (sz)index);
					row.col(fn (Ui* ui, void* user) { ui.label(string::tformat("%d", *(sz*)user)); }, &index);
					row.col(fn (Ui* ui, void* user) { ui.label(LOREM); });
					row.col(fn (Ui* ui, void* user) {
						if (*(sz*)user % 10 == 0)
						{
							ui.button("button");
						}
						else
						{
							bool b = *(sz*)user % 3 == 0;
							ui.checkbox(&b, "check");
						}
					}, &index);
					row.col(fn (Ui* ui, void* user) { ui.label(*(sz*)user % 2 == 0 ? "even" : "odd"); }, &index);
					if (row.response().clicked()) s.selected_row = s.selected_row == (sz)index ? -1 : (sz)index;
				}, user);
			}, s);
	}, self);
	ui.labelf("selected row: %d", self.selected_row);
	ui.separator();

	ui.label("A table with heterogeneous rows:");
	ui.allocate_ui({ ui.available_width(), 160 }, fn (Ui* ui, void* user) {
		table_builder::new(ui).id_salt("hetero_table").columns(column::auto(), 2).max_scroll_height(140)
			.body(fn (TableBody* body, void* user) {
				float[] heights = alloc::new_array(tmem, float, 50);
				foreach (i, &h : heights) *h = 16.0f + (float)(i % 4) * 10.0f;
				body.heterogeneous_rows(heights, fn (TableRow* row, void* user) {
					sz index = row.index();
					row.col(fn (Ui* ui, void* user) { ui.label(string::tformat("row %d", *(sz*)user)); }, &index);
					row.col(fn (Ui* ui, void* user) { ui.label("variable height"); });
				});
			});
	});
	ui.separator();

	ui.label("StripBuilder:");
	ui.allocate_ui({ ui.available_width(), 180 }, fn (Ui* ui, void* user) {
		strip_builder::new(ui)
			.size(size::exact(30))
			.size(size::remainder())
			.size(size::relative(0.2f).at_least(20))
			.vertical(fn (Strip* strip, void* user) {
				strip.cell(fn (Ui* ui, void* user) {
					ui.painter.rect_filled(ui.available_rect_before_wrap(), corner_radius::same(0), color32::DARK_BLUE);
					ui.add(&&label::new(rich_text::new("exact 30").color(color32::WHITE))); // on a fixed fill
				});
				strip.strip(fn (StripBuilder builder, void* user) {
					builder.sizes(size::remainder(), 3).horizontal(fn (Strip* strip, void* user) {
						strip.cell(fn (Ui* ui, void* user) { ui.label("remainder 1/3"); });
						strip.empty();
						strip.cell(fn (Ui* ui, void* user) { ui.add(&&label::new(LOREM).wrap()); });
					});
				});
				strip.cell(fn (Ui* ui, void* user) { ui.label("relative 0.2"); });
			});
	});
	ui.separator();

	ui.label("DatePickerButton:");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.add(&&date_picker_button::new(&s.date).id_salt("date_a"));
		ui.add(&&date_picker_button::new(&s.date2).id_salt("date_b").combo_boxes(false).arrows(true).calendar_week(false)
			.highlight_weekends(false).format("%d.%m.%Y").show_icon(false));
		ui.label(s.date.format(tmem));
	}, self);
}

// ---------------------------------------------------------------------------------------------------------------------
// Toggle / theme

fn void GalleryState.theme_ui(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.toggle(&s.toggle_a);
		ui.label("ui.toggle");
		ui.add(&&egui::toggle(&s.toggle_b));
		ui.label("ToggleSwitch widget");
	}, self);
	ui.toggle_value(&self.toggle_a, "toggle_value");
	ui.separator();
	ui.label("Theme preference buttons:");
	egui::global_theme_preference_buttons(ui);
	ui.horizontal(fn (Ui* ui, void* user) {
		ui.label("Theme switch:");
		egui::global_theme_preference_switch(ui);
	});
	ui.horizontal(fn (Ui* ui, void* user) {
		if (ui.button("Dark").clicked()) ui.ctx.set_theme(ThemePreference.DARK);
		if (ui.button("Light").clicked()) ui.ctx.set_theme(ThemePreference.LIGHT);
		if (ui.button("System").clicked()) ui.ctx.set_theme(ThemePreference.SYSTEM);
	});
	self.themes.ui(ui);
	ui.label(ui.visuals().dark_mode ? "Dark mode is on" : "Light mode is on");
}

// ---------------------------------------------------------------------------------------------------------------------
// Painting

fn void GalleryState.painting_ui(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("Stroke:");
		ui.add(&&drag_value::new(&s.paint_width).speed(0.1).range(0.5, 20));
		ui.color_edit_button_srgba(&s.paint_color);
		ui.label("Dash:");
		ui.add(&&drag_value::new(&s.dash_length).speed(0.1).range(1, 40));
		if (ui.button("Clear").clicked())
		{
			s.paint_points.clear();
			s.paint_starts.clear();
		}
	}, self);
	Painter painter;
	Response response = ui.allocate_painter({ ui.available_width(), 300 }, egui::SENSE_DRAG, &painter);
	Rect r = response.rect;
	painter.rect_filled(r, corner_radius::same(4), ui.visuals().extreme_bg_color);
	Allocator fa = ui.ctx.frame_allocator();

	// Static shapes.
	painter.circle(r.min + (Vec2){ 40, 40 }, 25, color32::DARK_RED, { 2, color32::WHITE });
	painter.circle_stroke(r.min + (Vec2){ 100, 40 }, 20, { 3, color32::GOLD });
	painter.rect(rect::from_min_size(r.min + (Vec2){ 140, 15 }, { 60, 50 }), corner_radius::same(8), color32::DARK_GREEN, { 2, color32::LIGHT_GREEN }, OUTSIDE);
	painter.rect_stroke(rect::from_min_size(r.min + (Vec2){ 210, 15 }, { 60, 50 }), corner_radius::same(0), { 1, color32::GRAY });
	painter.line_segment(r.min + (Vec2){ 280, 15 }, r.min + (Vec2){ 340, 65 }, { 3, color32::LIGHT_BLUE });
	painter.hline({ r.min.x + 10, r.min.x + 340 }, r.min.y + 80, { 1, color32::GRAY });
	painter.vline(r.min.x + 350, { r.min.y + 10, r.min.y + 80 }, { 1, color32::GRAY });
	painter.arrow(r.min + (Vec2){ 370, 60 }, { 40, -40 }, { 2, color32::YELLOW });
	Pos2[] zigzag = alloc::new_array(fa, Pos2, 6);
	foreach (i, &p : zigzag) *p = r.min + (Vec2){ 20 + (float)i * 25, (i % 2 == 0) ? 100.0f : 130.0f };
	painter.line(zigzag, { 2, color32::MAGENTA });
	Pos2[] triangle = alloc::new_array(fa, Pos2, 3);
	triangle[0] = r.min + (Vec2){ 180, 100 };
	triangle[1] = r.min + (Vec2){ 230, 100 };
	triangle[2] = r.min + (Vec2){ 205, 140 };
	painter.convex_polygon(triangle, color32::from_rgba_unmultiplied(0, 128, 255, 120), { 1, color32::WHITE });
	painter.add(shape::closed_line(triangle, { 1, color32::RED }));
	painter.add(shape::ellipse_filled(r.min + (Vec2){ 280, 120 }, { 30, 15 }, color32::BROWN));
	painter.add(shape::ellipse_stroke(r.min + (Vec2){ 350, 120 }, { 20, 30 }, { 2, color32::KHAKI }));
	painter.add(shape::gradient_rect(rect::from_min_size(r.min + (Vec2){ 400, 90 }, { 80, 40 }), LEFT_TO_RIGHT, { color32::RED, color32::BLUE }, fa));
	Pos2[] dash_path = alloc::new_array(fa, Pos2, 3);
	dash_path[0] = r.min + (Vec2){ 20, 160 };
	dash_path[1] = r.min + (Vec2){ 200, 160 };
	dash_path[2] = r.min + (Vec2){ 260, 200 };
	painter.extend(shape::dashed_line(dash_path, { 2, color32::LIGHT_RED }, self.dash_length, self.dash_length / 2, fa));
	Pos2[] dot_path = alloc::new_array(fa, Pos2, 2);
	dot_path[0] = r.min + (Vec2){ 20, 180 };
	dot_path[1] = r.min + (Vec2){ 180, 180 };
	painter.extend(shape::dotted_line(dot_path, color32::GREEN, 8, 2, fa));
	CubicBezierShape cubic = cubic_bezier_shape::from_points_stroke(
		{ r.min + (Vec2){ 280, 160 }, r.min + (Vec2){ 320, 220 }, r.min + (Vec2){ 380, 140 }, r.min + (Vec2){ 420, 200 } },
		false, color32::TRANSPARENT, path_stroke::new(2, color32::CYAN));
	painter.add(shape::from(cubic));
	QuadraticBezierShape quad = quadratic_bezier_shape::from_points_stroke(
		{ r.min + (Vec2){ 430, 150 }, r.min + (Vec2){ 470, 230 }, r.min + (Vec2){ 510, 150 } },
		true, color32::from_rgba_unmultiplied(255, 255, 0, 40), path_stroke::new(1, color32::YELLOW));
	painter.add(shape::from(quad));
	painter.text(r.min + (Vec2){ 20, 230 }, emath::LEFT_TOP, "Painter.text: drag here to draw", font_id::proportional(16), ui.visuals().text_color());
	Mesh mesh = mesh::new(fa);
	mesh.colored_vertex(r.min + (Vec2){ 420, 230 }, color32::RED);
	mesh.colored_vertex(r.min + (Vec2){ 500, 230 }, color32::GREEN);
	mesh.colored_vertex(r.min + (Vec2){ 460, 290 }, color32::BLUE);
	mesh.add_triangle(0, 1, 2);
	mesh.add_colored_rect(rect::from_min_size(r.min + (Vec2){ 510, 230 }, { 30, 30 }), color32::ORANGE);
	painter.add(shape::mesh(mesh));
	if (self.has_texture) painter.image(self.texture.id, rect::from_min_size(r.min + (Vec2){ 550, 20 }, { 64, 64 }), rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::WHITE);

	// Free drawing: the points are kept normalized to the canvas, so they follow its size.
	Vec2 size = r.size();
	if (size.x > 0 && size.y > 0)
	{
		if (response.drag_started()) self.paint_starts.push(self.paint_points.len());
		if (response.dragged())
		{
			if (try pos = response.interact_pointer_pos())
			{
				if (!self.paint_starts.len()) self.paint_starts.push(self.paint_points.len());
				Pos2 n = (pos - r.min) / size;
				sz last_start = self.paint_starts[self.paint_starts.len() - 1];
				if (self.paint_points.len() == last_start || self.paint_points[self.paint_points.len() - 1] != n) self.paint_points.push(n);
			}
		}
		if (self.paint_points.len() > MAX_PAINT_POINTS)
		{
			self.paint_points.clear();
			self.paint_starts.clear();
		}
		for (sz i = 0; i < self.paint_starts.len(); i++)
		{
			sz start = self.paint_starts[i];
			sz end = i + 1 < self.paint_starts.len() ? self.paint_starts[i + 1] : self.paint_points.len();
			if (end <= start + 1) continue;
			Pos2[] pts = alloc::new_array(fa, Pos2, end - start);
			for (sz j = start; j < end; j++) pts[j - start] = r.min + self.paint_points[j] * size;
			painter.line(pts, { self.paint_width, self.paint_color });
		}
	}
	ui.labelf("%d strokes, %d points", self.paint_starts.len(), self.paint_points.len());
}

// ---------------------------------------------------------------------------------------------------------------------
// Misc

fn void GalleryState.misc_ui(&self, Ui* ui)
{
	ui.label("Keyboard shortcuts:");
	KeyboardShortcut save = keyboard_shortcut::new(modifiers::COMMAND, Key.S);
	if (ui.input().consume_shortcut(save)) self.shortcut_count++;
	ui.labelf("Press %s: pressed %d times", ui.ctx.format_shortcut(save), self.shortcut_count);
	ui.labelf("%s / %s / %s", ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::SHIFT, Key.F5)),
		ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::ALT, Key.ENTER)),
		ui.ctx.format_shortcut(keyboard_shortcut::new(modifiers::CTRL, Key.ARROW_UP)));
	Modifiers m = ui.input().modifiers;
	ui.labelf("Modifiers held: ctrl %s, shift %s, alt %s", m.ctrl, m.shift, m.alt);
	ui.separator();

	ui.checkbox(&self.continuous_repaint, "Continuous repaint (ctx.request_repaint every frame)");
	ui.labelf("frame %d", self.frame_count);
	if (ui.button("request_repaint").clicked()) ui.ctx.request_repaint();
	if (ui.button("request_discard").clicked()) ui.ctx.request_discard("gallery button");
	ui.separator();

	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		if (ui.add(&&slider::new(&s.zoom, 0.5f, 3.0f).text("Zoom (zoom factor)")).drag_stopped()) ui.ctx.set_zoom_factor(s.zoom);
		if (ui.button("Apply").clicked()) ui.ctx.set_zoom_factor(s.zoom);
		if (ui.button("Reset").clicked())
		{
			s.zoom = 1.0f;
			ui.ctx.set_zoom_factor(1.0f);
		}
	}, self);
	ui.labelf("pixels_per_point %.2f, zoom_factor %.2f", ui.pixels_per_point(), ui.ctx.zoom_factor());
	ui.separator();

	ui.label("Ids:");
	ui.labelf("ui id %s, next auto id %s", ui.get_id(), ui.next_auto_id());
	ui.labelf("persistent id of \"x\": %s", ui.make_persistent_id("x"));
	ui.separator();

	ui.collapsing("ctx.settings_ui", fn (Ui* ui, void* user) { ui.ctx.settings_ui(ui); });
	ui.collapsing("ctx.style_ui (dark)", fn (Ui* ui, void* user) { ui.ctx.style_ui(ui, DARK); });
	ui.collapsing("ctx.inspection_ui", fn (Ui* ui, void* user) { ui.ctx.inspection_ui(ui); });
	ui.collapsing("ctx.memory_ui", fn (Ui* ui, void* user) { ui.ctx.memory_ui(ui); });
	ui.collapsing("ctx.texture_ui", fn (Ui* ui, void* user) { ui.ctx.texture_ui(ui); });
	ui.collapsing("ctx.loaders_ui", fn (Ui* ui, void* user) { ui.ctx.loaders_ui(ui); });
	ui.collapsing("Style.ui of this Ui", fn (Ui* ui, void* user) { ui.style.ui(ui); });
}

// ---------------------------------------------------------------------------------------------------------------------
// Windows

<* The contents of every Window variant: its name and a few widgets. *>
fn void window_body(Ui* ui, void* user) @private
{
	WindowCtx* w = user;
	ui.label(WINDOW_NAMES[w.index]);
	ui.checkbox(&w.state.checked, "Checkbox");
	ui.add(&&slider::new(&w.state.slider_f, 0.0f, 100.0f).text("Slider"));
	if (ui.button("Close this window").clicked()) w.state.window_open[w.index] = false;
}

<* The captures of a window's body. *>
struct WindowCtx @private
{
	GalleryState* state;
	usz index;
}

fn void GalleryState.windows_ui(&self, Context* ctx)
{
	WindowCtx[WINDOW_COUNT] w;
	foreach (i, &c : w) *c = { self, (usz)i };
	Rect screen = ctx.screen_rect();

	if (self.window_open[0])
	{
		(void)window::new(WINDOW_NAMES[0]).open(&self.window_open[0]).resizable(true).default_size({ 260, 160 })
			.default_pos({ 220, 80 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				ui.add(&&label::new(LOREM).wrap());
			}, &w[0]);
	}
	if (self.window_open[1])
	{
		(void)window::new(WINDOW_NAMES[1]).open(&self.window_open[1]).collapsible(true).default_open(false)
			.default_pos({ 240, 120 }).show(ctx, &window_body, &w[1]);
	}
	if (self.window_open[2])
	{
		(void)window::new(WINDOW_NAMES[2]).open(&self.window_open[2]).anchor(emath::RIGHT_TOP, { -10, 10 })
			.show(ctx, &window_body, &w[2]);
	}
	if (self.window_open[3])
	{
		(void)window::new(WINDOW_NAMES[3]).open(&self.window_open[3]).title_bar(false).default_pos({ 260, 300 })
			.show(ctx, &window_body, &w[3]);
	}
	if (self.window_open[4])
	{
		(void)window::new(WINDOW_NAMES[4]).open(&self.window_open[4]).scroll(true).default_height(150).default_width(220)
			.default_pos({ 300, 160 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				for (int i = 0; i < 50; i++) ui.label(string::tformat("Scrolling line %d", i));
			}, &w[4]);
	}
	if (self.window_open[5])
	{
		(void)window::new(WINDOW_NAMES[5]).open(&self.window_open[5]).constrain(true)
			.constrain_to(rect::from_min_size(screen.min + (Vec2){ 100, 100 }, screen.size() * 0.5f))
			.default_pos({ 120, 120 }).show(ctx, &window_body, &w[5]);
	}
	if (self.window_open[6])
	{
		(void)window::new(WINDOW_NAMES[6]).open(&self.window_open[6]).fixed_size({ 220, 120 }).resizable(false)
			.default_pos({ 400, 260 }).show(ctx, fn (Ui* ui, void* user) {
				window_body(ui, user);
				ui.add(&&label::new(LOREM).wrap());
			}, &w[6]);
	}
	if (self.window_open[7])
	{
		(void)window::new(WINDOW_NAMES[7]).open(&self.window_open[7]).movable(false).fixed_pos({ 500, 60 })
			.show(ctx, &window_body, &w[7]);
	}
	if (self.window_open[8])
	{
		(void)window::new(WINDOW_NAMES[8]).open(&self.window_open[8]).auto_sized().default_pos({ 520, 320 })
			.show(ctx, &window_body, &w[8]);
	}
	if (self.window_open[9])
	{
		(void)window::new(WINDOW_NAMES[9]).open(&self.window_open[9]).enabled(false).default_pos({ 560, 400 })
			.show(ctx, &window_body, &w[9]);
	}
	if (self.window_open[10])
	{
		Frame f = frame::window(&ctx.style).fill(color32::from_rgb(40, 20, 60)).stroke({ 2, color32::GOLD }).corner_radius(corner_radius::same(0));
		(void)window::new(WINDOW_NAMES[10]).open(&self.window_open[10]).frame(f).min_width(200).max_width(400)
			.default_pos({ 600, 120 }).show(ctx, &window_body, &w[10]);
	}
	if (self.window_open[11])
	{
		(void)window::new(WINDOW_NAMES[11]).open(&self.window_open[11]).default_pos({ 640, 200 })
			.title_bar_buttons(fn (Ui* ui, void* user) { ui.small_button("?").on_hover_text("A title-bar button"); })
			.drag_to_scroll(NEVER).show(ctx, &window_body, &w[11]);
	}
	if (self.show_area)
	{
		area::new(id::new("gallery_free_area")).default_pos({ 700, 500 }).movable(true).show(ctx, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			frame::popup(&ui.style).show(ui, fn (Ui* ui, void* user) {
				GalleryState* s = user;
				ui.label("A free-floating Area (drag me)");
				if (ui.button("Hide the area").clicked()) s.show_area = false;
			}, s);
		}, self);
	}
}
