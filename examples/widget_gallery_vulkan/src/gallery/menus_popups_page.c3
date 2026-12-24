<* The widget gallery's "Menus/Popups" page: the menu bar, menu buttons, popups and context menus. *>
module widget_gallery::menus_popups_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
