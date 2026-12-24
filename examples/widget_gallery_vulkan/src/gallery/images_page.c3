<* The widget gallery's "Images" page: images, image buttons and images from the egui_extras loaders (SVG). *>
module widget_gallery::images_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
	ui.add(&&image::from_bytes("bytes://gallery.svg", gallery_state::SVG_SAMPLE).fit_to_exact_size({ 64, 64 }));
	ui.label("A missing file (shows an error):");
	ui.add(&&image::from_uri("file://does/not/exist.png").fit_to_exact_size({ 32, 32 }).show_loading_spinner(true));
}
