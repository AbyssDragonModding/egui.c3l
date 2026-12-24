<* The widget gallery's "Selection" page: combo boxes and selectable values. *>
module widget_gallery::selection_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

const String[*] FIVE_NAMES = { "Zero", "One", "Two", "Three", "Four" };

fn void GalleryState.selection_ui(&self, Ui* ui)
{
	combo_box::from_label("ComboBox::from_label").selected_text(gallery_state::CHOICE_NAMES[self.combo_choice.ordinal]).show_ui(ui, fn (Ui* ui, void* user) {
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
	combo_box::from_label("Wrapping combo").selected_text(gallery_state::LOREM).width(150).wrap().show_ui(ui, fn (Ui* ui, void* user) {
		ui.label(gallery_state::LOREM);
	});
	combo_box::from_label("Truncating combo").selected_text(gallery_state::LOREM).width(150).truncate().close_behavior(CLOSE_ON_CLICK_OUTSIDE)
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
