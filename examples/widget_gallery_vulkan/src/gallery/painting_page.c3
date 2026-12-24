<* The widget gallery's "Painting" page: a painting canvas and the painter. *>
module widget_gallery::painting_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

fn void GalleryState.painting_ui(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("Stroke:");
		ui.add(&&drag_value::new(&s.paint_width).speed(0.1).range(0.5, 20));
		ui.color_edit_button_srgba(&s.paint_color);
		ui.label("Dash:");
		ui.add(&&drag_value::new(&s.dash_length).speed(0.1).range(1, 40));
		if (ui.button("Clear").clicked())
		{
			s.paint_points.clear();
			s.paint_starts.clear();
		}
	}, self);
	Painter painter;
	Response response = ui.allocate_painter({ ui.available_width(), 300 }, egui::SENSE_DRAG, &painter);
	Rect r = response.rect;
	painter.rect_filled(r, corner_radius::same(4), ui.visuals().extreme_bg_color);
	Allocator fa = ui.ctx.frame_allocator();

	// Static shapes.
	painter.circle(r.min + (Vec2){ 40, 40 }, 25, color32::DARK_RED, { 2, color32::WHITE });
	painter.circle_stroke(r.min + (Vec2){ 100, 40 }, 20, { 3, color32::GOLD });
	painter.rect(rect::from_min_size(r.min + (Vec2){ 140, 15 }, { 60, 50 }), corner_radius::same(8), color32::DARK_GREEN, { 2, color32::LIGHT_GREEN }, OUTSIDE);
	painter.rect_stroke(rect::from_min_size(r.min + (Vec2){ 210, 15 }, { 60, 50 }), corner_radius::same(0), { 1, color32::GRAY });
	painter.line_segment(r.min + (Vec2){ 280, 15 }, r.min + (Vec2){ 340, 65 }, { 3, color32::LIGHT_BLUE });
	painter.hline({ r.min.x + 10, r.min.x + 340 }, r.min.y + 80, { 1, color32::GRAY });
	painter.vline(r.min.x + 350, { r.min.y + 10, r.min.y + 80 }, { 1, color32::GRAY });
	painter.arrow(r.min + (Vec2){ 370, 60 }, { 40, -40 }, { 2, color32::YELLOW });
	Pos2[] zigzag = alloc::new_array(fa, Pos2, 6);
	foreach (i, &p : zigzag) *p = r.min + (Vec2){ 20 + (float)i * 25, (i % 2 == 0) ? 100.0f : 130.0f };
	painter.line(zigzag, { 2, color32::MAGENTA });
	Pos2[] triangle = alloc::new_array(fa, Pos2, 3);
	triangle[0] = r.min + (Vec2){ 180, 100 };
	triangle[1] = r.min + (Vec2){ 230, 100 };
	triangle[2] = r.min + (Vec2){ 205, 140 };
	painter.convex_polygon(triangle, color32::from_rgba_unmultiplied(0, 128, 255, 120), { 1, color32::WHITE });
	painter.add(shape::closed_line(triangle, { 1, color32::RED }));
	painter.add(shape::ellipse_filled(r.min + (Vec2){ 280, 120 }, { 30, 15 }, color32::BROWN));
	painter.add(shape::ellipse_stroke(r.min + (Vec2){ 350, 120 }, { 20, 30 }, { 2, color32::KHAKI }));
	painter.add(shape::gradient_rect(rect::from_min_size(r.min + (Vec2){ 400, 90 }, { 80, 40 }), LEFT_TO_RIGHT, { color32::RED, color32::BLUE }, fa));
	Pos2[] dash_path = alloc::new_array(fa, Pos2, 3);
	dash_path[0] = r.min + (Vec2){ 20, 160 };
	dash_path[1] = r.min + (Vec2){ 200, 160 };
	dash_path[2] = r.min + (Vec2){ 260, 200 };
	painter.extend(shape::dashed_line(dash_path, { 2, color32::LIGHT_RED }, self.dash_length, self.dash_length / 2, fa));
	Pos2[] dot_path = alloc::new_array(fa, Pos2, 2);
	dot_path[0] = r.min + (Vec2){ 20, 180 };
	dot_path[1] = r.min + (Vec2){ 180, 180 };
	painter.extend(shape::dotted_line(dot_path, color32::GREEN, 8, 2, fa));
	CubicBezierShape cubic = cubic_bezier_shape::from_points_stroke(
		{ r.min + (Vec2){ 280, 160 }, r.min + (Vec2){ 320, 220 }, r.min + (Vec2){ 380, 140 }, r.min + (Vec2){ 420, 200 } },
		false, color32::TRANSPARENT, path_stroke::new(2, color32::CYAN));
	painter.add(shape::from(cubic));
	QuadraticBezierShape quad = quadratic_bezier_shape::from_points_stroke(
		{ r.min + (Vec2){ 430, 150 }, r.min + (Vec2){ 470, 230 }, r.min + (Vec2){ 510, 150 } },
		true, color32::from_rgba_unmultiplied(255, 255, 0, 40), path_stroke::new(1, color32::YELLOW));
	painter.add(shape::from(quad));
	painter.text(r.min + (Vec2){ 20, 230 }, emath::LEFT_TOP, "Painter.text: drag here to draw", font_id::proportional(16), ui.visuals().text_color());
	Mesh mesh = mesh::new(fa);
	mesh.colored_vertex(r.min + (Vec2){ 420, 230 }, color32::RED);
	mesh.colored_vertex(r.min + (Vec2){ 500, 230 }, color32::GREEN);
	mesh.colored_vertex(r.min + (Vec2){ 460, 290 }, color32::BLUE);
	mesh.add_triangle(0, 1, 2);
	mesh.add_colored_rect(rect::from_min_size(r.min + (Vec2){ 510, 230 }, { 30, 30 }), color32::ORANGE);
	painter.add(shape::mesh(mesh));
	if (self.has_texture) painter.image(self.texture.id, rect::from_min_size(r.min + (Vec2){ 550, 20 }, { 64, 64 }), rect::from_min_max({ 0, 0 }, { 1, 1 }), color32::WHITE);

	// Free drawing: the points are kept normalized to the canvas, so they follow its size.
	Vec2 size = r.size();
	if (size.x > 0 && size.y > 0)
	{
		if (response.drag_started()) self.paint_starts.push(self.paint_points.len());
		if (response.dragged())
		{
			if (try pos = response.interact_pointer_pos())
			{
				if (!self.paint_starts.len()) self.paint_starts.push(self.paint_points.len());
				Pos2 n = (pos - r.min) / size;
				sz last_start = self.paint_starts[self.paint_starts.len() - 1];
				if (self.paint_points.len() == last_start || self.paint_points[self.paint_points.len() - 1] != n) self.paint_points.push(n);
			}
		}
		if (self.paint_points.len() > gallery_state::MAX_PAINT_POINTS)
		{
			self.paint_points.clear();
			self.paint_starts.clear();
		}
		for (sz i = 0; i < self.paint_starts.len(); i++)
		{
			sz start = self.paint_starts[i];
			sz end = i + 1 < self.paint_starts.len() ? self.paint_starts[i + 1] : self.paint_points.len();
			if (end <= start + 1) continue;
			Pos2[] pts = alloc::new_array(fa, Pos2, end - start);
			for (sz j = start; j < end; j++) pts[j - start] = r.min + self.paint_points[j] * size;
			painter.line(pts, { self.paint_width, self.paint_color });
		}
	}
	ui.labelf("%d strokes, %d points", self.paint_starts.len(), self.paint_points.len());
}
