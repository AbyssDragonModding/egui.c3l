<*
 The widget gallery's "Basic" page: buttons, checkboxes, radio buttons, selectable labels, links, labels and
 spinners.
*>
module widget_gallery::basic_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
