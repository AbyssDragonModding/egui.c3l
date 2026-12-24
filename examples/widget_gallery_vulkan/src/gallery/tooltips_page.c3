<* The widget gallery's "Tooltips" page: the tooltips. *>
module widget_gallery::tooltips_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
	ui.label("A long tooltip").on_hover_text(gallery_state::LOREM);
	ui.add(&&label::new("Elided label with a tooltip of the full text: " +++ gallery_state::LOREM).truncate());
	Response r = ui.button("Tooltip::for_widget");
	(void)tooltip::for_widget(&r).show(fn (Ui* ui, void* user) { ui.label("Tooltip shown with Tooltip::for_widget"); });
	ui.label("Shown with show_tooltip_text when hovered").show_tooltip_text("show_tooltip_text");
}
