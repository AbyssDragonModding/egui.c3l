<* The widget gallery's "Misc" page: keyboard shortcuts, ids, repainting and the settings and inspection UIs. *>
module widget_gallery::misc_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
