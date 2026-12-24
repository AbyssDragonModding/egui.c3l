<* The widget gallery's "Color" page: the color edit buttons and pickers. *>
module widget_gallery::color_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
