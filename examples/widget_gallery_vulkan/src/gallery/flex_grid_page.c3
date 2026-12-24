<*
 The gallery's "Flex & Grid" page: the two CSS-style layout containers of the port (C3 extensions, see
 src/egui/containers/flex.c3 and css_grid.c3).

 - a Flex playground: combo boxes for the direction, wrapping, `justify-content`, `align-items` and
   `align-content`, sliders for the gap, the item count, one item's `grow` and the container height, driving a live
   `Flex` (its controls are themselves laid out by a wrapping Flex);
 - a holy-grail page layout made with a `CssGrid` and named areas (`grid-template-areas`), stacked in one column
   in a narrow window;
 - a responsive card grid: `repeat(auto-fill, minmax(<min>, 1fr))` columns, each card with a nested Flex footer.

 Every row of controls is a wrapping Flex, so that the page shrinks with the window down to its widest control.
*>
module widget_gallery::flex_grid_page;
import egui, emath, ecolor, epaint, std::math @norecurse;

<* The labels of the playground's items: different widths, so that the alignment shows. *>
const String[*] LAYOUT_ITEM_LABELS = { "One", "Two (grows)", "Three", "A longer fourth", "5", "Six", "Seven", "Eight!", "Nine", "Ten", "Eleven", "Twelve" };
<* The CSS names of the directions, wraps, justifications and alignments, for the combo boxes. *>
const String[*] FLEX_DIRECTION_NAMES = { "row", "row-reverse", "column", "column-reverse" };
const String[*] FLEX_WRAP_NAMES = { "nowrap", "wrap", "wrap-reverse" };
const String[*] JUSTIFY_CONTENT_NAMES = { "start", "end", "center", "stretch", "space-between", "space-around", "space-evenly" };
const String[*] ALIGN_ITEMS_NAMES = { "stretch", "start", "end", "center", "baseline" };

<* The state of the Flex & Grid page (no allocations). *>
struct LayoutPage
{
	FlexDirection direction;
	FlexWrap wrap;
	JustifyContent justify;
	AlignItems align_items;
	JustifyContent align_content;
	float gap;
	int item_count;
	float grow;         // the `grow` of the second item
	float height;       // the container height (0: as high as the content)
	float card_min_width;
	int card_count;
	bool dense;
	int card_columns;   // the card grid's columns last laid out
	int clicks;         // playground items clicked
}

<* Default settings. *>
fn void LayoutPage.init(&self)
{
	*self = {
		.wrap = WRAP,
		.justify = START,
		.align_items = CENTER,
		.align_content = START,
		.gap = 8,
		.item_count = 6,
		.grow = 1,
		.card_min_width = 180,
		.card_count = 7,
	};
}

<* A combo box choosing one of `names` for the enum at `value` (stored as a char). *>
fn void layout_combo(Ui* ui, String label, char* value, String[] names)
{
	LayoutComboCall call = { value, names };
	combo_box::from_label(label).width(120).selected_text(names[(sz)*value < names.len ? (sz)*value : 0]).show_ui(ui, fn (Ui* ui, void* user) {
		LayoutComboCall* c = user;
		foreach (i, name : c.names)
		{
			if (ui.selectable_label((sz)*c.value == i, name).clicked()) *c.value = (char)i;
		}
	}, &call);
}

<* The arguments of `layout_combo`'s menu. *>
struct LayoutComboCall
{
	char* value;
	String[] names;
}

<* The page. *>
fn void LayoutPage.ui(&self, Ui* ui)
{
	ui.label("Flex and CssGrid are layout containers modelled on CSS Flexbox and CSS Grid (C3 extensions; egui_flex inspired the design).");
	ui.add_space(4);
	self.playground_ui(ui);
	ui.add_space(12);
	ui.separator();
	self.holy_grail_ui(ui);
	ui.add_space(12);
	ui.separator();
	self.cards_ui(ui);
}

<* The Flex playground: controls and a live container. *>
fn void LayoutPage.playground_ui(&self, Ui* ui)
{
	ui.heading("Flex playground");
	// The controls, laid out by a wrapping Flex.
	flex::row_wrap().gap2({ 16, 6 }).align_items(CENTER).id_salt("flex_controls").show(ui, fn (FlexUi* f, void* user) {
		LayoutPage* p = user;
		FlexItem none = flex_item::none();
		f.add_ui(none, fn (Ui* ui, void* user) { layout_combo(ui, "direction", (char*)&((LayoutPage*)user).direction, &FLEX_DIRECTION_NAMES); }, p);
		f.add_ui(none, fn (Ui* ui, void* user) { layout_combo(ui, "wrap", (char*)&((LayoutPage*)user).wrap, &FLEX_WRAP_NAMES); }, p);
		f.add_ui(none, fn (Ui* ui, void* user) { layout_combo(ui, "justify-content", (char*)&((LayoutPage*)user).justify, &JUSTIFY_CONTENT_NAMES); }, p);
		f.add_ui(none, fn (Ui* ui, void* user) { layout_combo(ui, "align-items", (char*)&((LayoutPage*)user).align_items, &ALIGN_ITEMS_NAMES); }, p);
		f.add_ui(none, fn (Ui* ui, void* user) { layout_combo(ui, "align-content", (char*)&((LayoutPage*)user).align_content, &JUSTIFY_CONTENT_NAMES); }, p);
		f.add(none, &&slider::new(&p.gap, 0.0f, 32.0f).text("gap"));
		f.add(none, &&slider::new(&p.item_count, 0, 12).text("items"));
		f.add(none, &&slider::new(&p.grow, 0.0f, 4.0f).text("grow of item 2"));
		f.add(none, &&slider::new(&p.height, 0.0f, 300.0f).text("height (0: auto)"));
	}, self);
	ui.add_space(6);
	self.item_count = math::clamp(self.item_count, 0, (int)LAYOUT_ITEM_LABELS.len);

	// The live container, with its outline.
	Flex flex = flex::new(self.direction).wrap(self.wrap).justify(self.justify).align_items(self.align_items)
		.align_content(self.align_content).gap(self.gap).id_salt("flex_playground");
	if (self.height > 0) flex = flex.height(self.height);
	InnerResponse r = flex.show(ui, fn (FlexUi* f, void* user) {
		LayoutPage* p = user;
		for (int i = 0; i < p.item_count; i++)
		{
			FlexItem item = flex_item::new();
			if (i == 1) item = item.grow(p.grow);
			if (i == 3) item = item.min_height(40); // a taller item, for the cross-axis alignment
			if (f.add(item, &&button::new(LAYOUT_ITEM_LABELS[i])).clicked()) p.clicks++;
		}
	}, self);
	ui.painter.rect_stroke(r.response.rect, corner_radius::same(3), { 1.0f, ui.style.visuals.selection.stroke.color }, OUTSIDE);
	ui.label(string::tformat("container: %.0f x %.0f, items clicked: %d", r.response.rect.width(), r.response.rect.height(), self.clicks));
}

<* A filled, outlined box behind the area `ui` was given, with a label. *>
fn void layout_box(Ui* ui, String label, Color32 fill)
{
	Rect rect = ui.max_rect();
	ui.painter.rect_filled(rect, corner_radius::same(4), fill);
	ui.painter.rect_stroke(rect, corner_radius::same(4), ui.style.visuals.widgets.noninteractive.bg_stroke, INSIDE);
	ui.add_space(4);
	ui.horizontal(fn (Ui* ui, void* user) {
		ui.add_space(6);
		ui.strong(*(String*)user);
	}, &label);
}

<* The holy-grail layout: header, navigation, content, aside and footer from named areas. *>
fn void LayoutPage.holy_grail_ui(&self, Ui* ui)
{
	ui.heading("Holy-grail layout (CssGrid, named areas)");
	String[3] areas = { "header header header", "nav main aside", "footer footer footer" };
	// minmax(100, 1fr) rather than 1fr, so that the main column never shrinks to nothing under the aside.
	Track[3] columns = { track::px(120), track::minmax(track::px(100), track::fr(1)), track::px(120) };
	Track[3] rows = { track::auto(), track::minmax(track::px(140), track::fr(1)), track::auto() };
	CssGrid grid = css_grid::new().areas(&areas).columns(&columns).rows(&rows).height(260);
	// Narrower than the three columns fit (CSS: a media query): one column, the areas stacked.
	String[5] stacked_areas = { "header", "nav", "main", "aside", "footer" };
	Track[1] stacked_columns = { track::fr(1) };
	if (ui.available_width() < 480) grid = css_grid::new().areas(&stacked_areas).columns(&stacked_columns);
	grid.gap(6).id_salt("holy_grail").show(ui, fn (GridUi* g, void* user) {
		g.add_ui(grid_item::area("header"), fn (Ui* ui, void* user) {
			layout_box(ui, "Header", ui.style.visuals.selection.bg_fill.gamma_multiply(0.5f));
			ui.add_space(4);
		});
		g.add_ui(grid_item::area("nav"), fn (Ui* ui, void* user) {
			layout_box(ui, "Nav", ui.style.visuals.faint_bg_color);
			ui.indent("nav", fn (Ui* ui, void* user) {
				ui.link("Home");
				ui.link("Docs");
				ui.link("About");
			});
		});
		g.add_ui(grid_item::area("main"), fn (Ui* ui, void* user) {
			layout_box(ui, "Main content", ui.style.visuals.extreme_bg_color);
			ui.indent("main", fn (Ui* ui, void* user) {
				ui.label("The middle column is minmax(100, 1fr): it takes the width the fixed 120 point side columns leave. "
					"The middle row is minmax(140, 1fr) of a 260 point high grid. Below 480 points the areas stack in one column.");
			});
		});
		g.add_ui(grid_item::area("aside"), fn (Ui* ui, void* user) {
			layout_box(ui, "Aside", ui.style.visuals.faint_bg_color);
			ui.indent("aside", fn (Ui* ui, void* user) { ui.small("Related links"); });
		});
		g.add_ui(grid_item::area("footer"), fn (Ui* ui, void* user) {
			layout_box(ui, "Footer", ui.style.visuals.selection.bg_fill.gamma_multiply(0.3f));
			ui.add_space(4);
		});
	}, self);
}

<* A responsive card grid: as many columns of at least `card_min_width` as fit. *>
fn void LayoutPage.cards_ui(&self, Ui* ui)
{
	ui.heading("Responsive cards (CssGrid, auto-fill)");
	// A wrapping Flex rather than `ui.horizontal`: a row wider than a narrow window would widen the page, and every
	// container after it with it.
	flex::row_wrap().gap2({ 16, 6 }).align_items(CENTER).id_salt("card_controls").show(ui, fn (FlexUi* f, void* user) {
		LayoutPage* p = user;
		FlexItem none = flex_item::none();
		f.add(none, &&slider::new(&p.card_min_width, 80.0f, 400.0f).text("min card width"));
		f.add(none, &&slider::new(&p.card_count, 0, 24).text("cards"));
		f.add(none, &&checkbox::new(&p.dense, "dense"));
	}, self);
	ui.add_space(4);
	Track[1] columns = { track::auto_fill(track::minmax(track::px(self.card_min_width), track::fr(1))) };
	// The wide cards span two columns only when two fit: a span wider than the auto-fill columns would add an
	// implicit column past the right edge, as in CSS.
	float width = ui.available_width();
	self.card_columns = math::is_finite(width) ? math::max(1, (int)math::floor((width + 8) / (self.card_min_width + 8))) : 1;
	css_grid::new().columns(&columns).gap(8).dense(self.dense).id_salt("cards").show(ui, fn (GridUi* g, void* user) {
		LayoutPage* p = user;
		for (int i = 0; i < p.card_count; i++)
		{
			// Every fifth card is wide, so that `dense` has holes to fill.
			GridItem item = i % 5 == 1 && p.card_columns >= 2 ? grid_item::new().span_columns(2) : grid_item::new();
			CardCall call = { p, i };
			g.add_ui(item, fn (Ui* ui, void* user) {
				CardCall* c = user;
				layout_box(ui, string::tformat("Card %d", c.index + 1), ui.style.visuals.faint_bg_color);
				ui.indent("card", fn (Ui* ui, void* user) {
					CardCall* c = user;
					ui.label(c.index % 3 == 0 ? "A card with a longer description that wraps onto more lines when the card is narrow." : "A short card.");
					// a nested Flex: rating on the left, button on the right
					flex::row().justify(SPACE_BETWEEN).align_items(CENTER).gap(4).show(ui, fn (FlexUi* f, void* user) {
						CardCall* c = user;
						f.add(flex_item::none(), &&label::new(string::tformat("%d.%d stars", 3 + c.index % 3, c.index % 10)));
						if (f.add(flex_item::none(), &&button::new("Open")).clicked()) c.page.clicks++;
					}, c);
				}, c);
				ui.add_space(4);
			}, &call);
		}
	}, self);
}

<* A card of the card grid: the page and the card's index. *>
struct CardCall
{
	LayoutPage* page;
	int index;
}
