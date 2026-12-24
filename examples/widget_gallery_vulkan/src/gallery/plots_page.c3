<* The widget gallery's "Plots" page: egui_plot plots. *>
module widget_gallery::plots_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

<* A custom x axis formatter: the value as a time of day. *>
fn String time_axis(GridMark mark, double[2] range, void* user) @private
{
	double h = mark.value;
	if (h < 0 || h > 24) return "";
	return string::tformat("%02d:00", (int)h);
}

<* A label formatter: the name and the coordinates. *>
fn String? point_label(HoverPosition* pos, void* user) @private
{
	if (pos.kind == NEAR_DATA_POINT) return string::tformat("%s #%d\nx = %.2f\ny = %.2f", pos.plot_name, pos.index, pos.position[0], pos.position[1]);
	return string::tformat("x = %.2f\ny = %.2f", pos.position[0], pos.position[1]);
}

fn void GalleryState.plots_ui(&self, Ui* ui)
{
	ui.checkbox(&self.plot_linked, "Link the x axes of the two small plots");
	egui_plot::plot::new("lines_plot").height(220).legend(legend::default_().position(LEFT_TOP))
		.x_axis_label("x").y_axis_label("y").show_crosshair(true).label_formatter(&point_label)
		.show(ui, fn (PlotUi* p, void* user) {
			GalleryState* s = user;
			p.line(egui_plot::line::new("sin", plot_points::from_explicit_callback(fn double(double x, void* u) => math::sin(x), null, -10, 10, 256)).width(2));
			p.line(egui_plot::line::new("cos dashed", plot_points::from_explicit_callback(fn double(double x, void* u) => math::cos(x), null, -10, 10, 256))
				.style(line_style::dashed(8)));
			p.line(egui_plot::line::new("filled", plot_points::from_ys_f64({ 0.1, 0.5, 0.3, 0.9, 0.4 })).fill(0));
			p.points(egui_plot::points::new("points", plot_points::from_xy({ { -2, 1.5 }, { -1, 1.2 }, { 0, 1.8 }, { 1, 1.1 } }))
				.radius(4).shape(DIAMOND).filled(true));
			p.points(egui_plot::points::new("stems", plot_points::from_xy({ { 2, 0.5 }, { 3, -0.5 }, { 4, 0.8 } })).stems(0).shape(CROSS));
			p.polygon(egui_plot::polygon::new("polygon", plot_points::from_xy({ { 5, -1 }, { 7, -1 }, { 6, 0.5 } })).fill_color(color32::from_rgba_unmultiplied(255, 0, 0, 60)));
			p.text(egui_plot::text::new("text", plot_point::new(-6, -1), "A text item").anchor(emath::LEFT_BOTTOM));
			p.hline(egui_plot::hline::new("hline", 1.0).color(color32::GOLD));
			p.vline(egui_plot::vline::new("vline", -8).style(line_style::dotted(4)));
			p.arrows(egui_plot::arrows::new("arrows", plot_points::from_xy({ { 0, 0 }, { 1, 0 } }), plot_points::from_xy({ { 1, 1 }, { 2, -1 } })).tip_length(10));
			p.span(egui_plot::span::new("span", 8, 9).fill(color32::from_rgba_unmultiplied(0, 255, 0, 30)));
			if (s.has_texture) p.image(egui_plot::plot_image::new("image", s.texture.id, plot_point::new(-4, -0.5), { 2, 1 }));
		}, self);
	egui_plot::plot::new("bar_plot").height(160).legend(legend::default_()).allow_zoom(false).allow_drag(false)
		.show(ui, fn (PlotUi* p, void* user) {
			Bar[] bars = alloc::new_array(tmem, Bar, 8);
			foreach (i, &b : bars) *b = bar::new((double)i, math::sin((double)i) * 2 + 2).width(0.8);
			p.bar_chart(bar_chart::new("bars", bars).color(color32::LIGHT_BLUE));
			BoxElem[] boxes = alloc::new_array(tmem, BoxElem, 3);
			for (int i = 0; i < 3; i++)
			{
				boxes[i] = box_elem::new(10.0 + i * 1.5, box_spread::new(1.0 + i, 2.0 + i, 2.5 + i, 3.0 + i, 4.0 + i));
			}
			p.box_plot(box_plot::new("boxes", boxes).color(color32::ORANGE));
		});
	egui_plot::plot::new("heatmap_plot").height(140).show_axes(false).show_grid(false).show(ui, fn (PlotUi* p, void* user) {
		double[] values = alloc::new_array(tmem, double, 64);
		foreach (i, &v : values) *v = math::sin((double)i * 0.3) * math::cos((double)i * 0.11);
		p.heatmap(heatmap::new(values, 8).show_labels(false));
		p.add(egui_plot::filled_area::new("area", { 9, 10, 11, 12 }, { 0, 1, 0, 1 }, { 2, 3, 2.5, 3.5 }));
	});
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		Id group = id::new("gallery_linked_plots");
		egui_plot::plot::new("linked_a").width(260).height(140).link_axis(group, (Vec2b){ s.plot_linked, false })
			.x_axis_formatter(&time_axis).show(ui, fn (PlotUi* p, void* user) {
				p.line(egui_plot::line::new("a", plot_points::from_ys_f64({ 1, 3, 2, 5, 4, 6, 3 })));
			});
		egui_plot::plot::new("linked_b").width(260).height(140).link_axis(group, (Vec2b){ s.plot_linked, false })
			.data_aspect(1).y_axis_position(RIGHT).show(ui, fn (PlotUi* p, void* user) {
				p.line(egui_plot::line::new("b", plot_points::from_ys_f64({ 6, 3, 4, 2, 5, 1, 2 })));
			});
	}, self);
}
