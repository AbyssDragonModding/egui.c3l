<* The widget gallery's "Values" page: sliders, range sliders, drag values, angles and progress bars. *>
module widget_gallery::values_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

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
