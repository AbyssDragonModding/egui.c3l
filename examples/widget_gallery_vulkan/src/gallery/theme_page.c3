<* The widget gallery's "Toggle/Theme" page: the toggle switches and the theme preference buttons. *>
module widget_gallery::theme_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
