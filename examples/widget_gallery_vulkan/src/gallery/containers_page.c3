<* The widget gallery's "Containers" page: frames, collapsing headers, panels, modals, scenes and drag and drop. *>
module widget_gallery::containers_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

<* An icon for the CollapsingHeader: a circle that fills up as it opens. *>
fn void circle_icon(Ui* ui, float openness, Response* response, void* user) @private
{
	Stroke stroke = ui.style.interact(response).fg_stroke;
	float radius = math::lerp(2.0f, 3.0f, openness);
	ui.painter.circle_filled(response.rect.center(), radius, stroke.color);
}

fn void GalleryState.containers_ui(&self, Ui* ui)
{
	ui.collapsing("ui.collapsing", fn (Ui* ui, void* user) {
		ui.label("Body of ui.collapsing");
		ui.collapsing("Nested", fn (Ui* ui, void* user) {
			ui.label("Nested body");
			ui.collapsing("Nested deeper", fn (Ui* ui, void* user) { ui.label("Deepest"); });
		});
	});
	collapsing_header::new("CollapsingHeader default open").default_open(true).show(ui, fn (Ui* ui, void* user) { ui.label("Open by default"); });
	collapsing_header::new("With custom icon").icon(&circle_icon).show(ui, fn (Ui* ui, void* user) { ui.label("Custom icon"); });
	collapsing_header::new("With background").show_background(true).show(ui, fn (Ui* ui, void* user) { ui.label("Background"); });
	collapsing_header::new("Disabled header").enabled(false).show(ui, fn (Ui* ui, void* user) { ui.label("Can't open"); });
	collapsing_header::new("Unindented").show_unindented(ui, fn (Ui* ui, void* user) { ui.label("Not indented"); });
	collapsing_header::new("Controlled (open)").open(self.collapsing_open).show(ui, fn (Ui* ui, void* user) { ui.label("Opened by the checkbox"); });
	ui.checkbox(&self.collapsing_open, "Open the controlled header");
	CollapsingState state = collapsing_state::load_with_default_open(ui.ctx, ui.make_persistent_id("collapsing_state_demo"), false);
	HeaderResponse header = state.show_header(ui, fn (Ui* ui, void* user) {
		ui.label("CollapsingState with a custom header");
		ui.button("A button in the header");
	});
	header.body(fn (Ui* ui, void* user) { ui.label("CollapsingState body"); });
	collapsing_header::custom(ui, "custom_header",
		fn (Ui* ui, void* user) { ui.strong("collapsing_header::custom"); }, null,
		fn (Ui* ui, void* user) { ui.label("custom body"); }, null);
	ui.separator();

	ui.label("Frames:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("group"); });
		ui.group(fn (Ui* ui, void* user) { ui.label("ui.group"); });
		frame::canvas(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("canvas"); });
		frame::dark_canvas(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("dark canvas"); });
		frame::window(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("window frame"); });
		frame::popup(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("popup frame"); });
		frame::menu(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("menu frame"); });
		frame::new()
			.fill(color32::DARK_BLUE)
			.stroke({ 3, color32::GOLD })
			.inner_margin(margin::same(16))
			.outer_margin(margin::same(8))
			.corner_radius(corner_radius::same(10))
			.shadow({ { 4, 6 }, 12, 2, color32::from_rgba_unmultiplied(0, 0, 0, 160) })
			.show(ui, fn (Ui* ui, void* user) {
				// The fill is fixed, so is the text colour (an explicit colour wins over a theme's label colour).
				ui.add(&&label::new(rich_text::new("custom stroke, margins and shadow").color(color32::WHITE)));
			});
		frame::new().fill(color32::DARK_GREEN).multiply_with_opacity(0.5f).inner_margin(margin::same(6))
			.show(ui, fn (Ui* ui, void* user) { ui.add(&&label::new(rich_text::new("50% opacity").color(color32::WHITE))); });
	});
	ui.separator();

	ui.label("ScrollArea (both axes, always visible bars):");
	scroll_area::both().id_salt("scroll_both").max_height(120).max_width(300).scroll_bar_visibility(ALWAYS_VISIBLE)
		.show(ui, fn (Ui* ui, void* user) {
			for (int i = 0; i < 30; i++) ui.label(string::tformat("Row %d: %s", i, gallery_state::LOREM));
		});
	ui.label("ScrollArea::show_rows (10 000 rows):");
	scroll_area::vertical().id_salt("scroll_rows").max_height(100).show_rows(ui, ui.text_style_height(BODY), 10000,
		fn (Ui* ui, usz start, usz end, void* user) {
			for (usz i = start; i < end; i++) ui.label(string::tformat("Row %d of 10000", i));
		});
	ui.label("ScrollArea::show_viewport:");
	scroll_area::both().id_salt("scroll_viewport").max_height(100).show_viewport(ui, fn (Ui* ui, Rect viewport, void* user) {
		ui.set_width(1000);
		ui.set_height(1000);
		ui.label(string::tformat("viewport %s", viewport));
	});
	ui.label("Stick to bottom:");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		if (ui.button("Add row").clicked()) s.stick_rows++;
		ui.labelf("%d rows", s.stick_rows);
	}, self);
	scroll_area::vertical().id_salt("scroll_stick").max_height(80).stick_to_bottom(true).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		for (int i = 0; i < s.stick_rows; i++) ui.label(string::tformat("Log line %d", i));
	}, self);
	ui.label("Hidden scroll bars, no animation, horizontal:");
	scroll_area::horizontal().id_salt("scroll_hidden").scroll_bar_visibility(ALWAYS_HIDDEN).animated(false).show(ui, fn (Ui* ui, void* user) {
		ui.horizontal(fn (Ui* ui, void* user) {
			for (int i = 0; i < 40; i++) ui.button(string::tformat("B%d", i));
		});
	});
	ui.separator();

	ui.label("Resize:");
	resize::new().id_salt("resize_demo").default_size({ 200, 80 }).min_size({ 50, 30 }).max_size({ 500, 300 }).show(ui, fn (Ui* ui, void* user) {
		ui.label("Drag the corner to resize me");
		ui.add(&&label::new(gallery_state::LOREM).wrap());
	});
	ui.separator();

	ui.label("Panels inside a Ui (show_inside):");
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.set_height(200);
		ui.set_width(ui.available_width());
		panel::top("inner_top").show_inside(ui, fn (Ui* ui, void* user) { ui.label("Top panel"); });
		panel::bottom("inner_bottom").resizable(true).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Bottom panel (resizable)"); });
		panel::left("inner_left").resizable(true).default_width(80).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Left"); });
		panel::right("inner_right").resizable(false).exact_width(70).show_inside(ui, fn (Ui* ui, void* user) { ui.label("Right"); });
		(void)panel::left("inner_collapsible").show_collapsible(ui, &s.panel_expanded, fn (Ui* ui, void* user) { ui.label("Collapsible"); });
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* user) {
			ui.label("Central panel");
			ui.add(&&label::new(gallery_state::LOREM).wrap());
		});
	}, self);
	ui.separator();

	ui.label("Grid (striped, 3 columns):");
	grid::new("striped_grid").striped(true).num_columns(3).min_col_width(60).show(ui, fn (Ui* ui, void* user) {
		for (int r = 0; r < 6; r++)
		{
			for (int c = 0; c < 3; c++) ui.label(string::tformat("cell %d,%d", r, c));
			ui.end_row();
		}
	});
	ui.separator();

	ui.label("Scene (pan and zoom):");
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.set_height(150);
		scene::new().zoom_range({ 0.1f, 4.0f }).show(ui, &s.scene_rect, fn (Ui* ui, void* user) {
			ui.label("Pan with drag, zoom with ctrl+scroll");
			ui.button("A button in a scene");
		});
	}, self);
	ui.separator();

	ui.label("Modal:");
	if (ui.button("Open modal").clicked()) self.modal_open = true;
	ui.labelf("confirmed %d times", self.modal_confirms);
	if (self.modal_open)
	{
		ModalResponse r = modal::new(id::new("gallery_modal")).show(ui.ctx, fn (Ui* ui, void* user) {
			GalleryState* s = user;
			ui.heading("A modal");
			ui.label("Are you sure?");
			ui.horizontal(fn (Ui* ui, void* user) {
				GalleryState* s = user;
				if (ui.button("Yes").clicked()) { s.modal_confirms++; ui.close(); }
				if (ui.button("No").clicked()) ui.close();
			}, s);
		}, self);
		if (r.should_close()) self.modal_open = false;
	}
	ui.separator();

	ui.label("Drag and drop (reorder, or move between columns):");
	self.dnd_ui(ui);
}

<* The drag-and-drop page: two columns of items to reorder. *>
fn void GalleryState.dnd_ui(&self, Ui* ui)
{
	bool has_move = false;
	DndLocation from;
	DndLocation to;
	for (sz col = 0; col < 2; col++)
	{
		DndLocation payload;
		bool dropped;
		DndColumnCtx c = { self, col, &has_move, &from, &to };
		ui.dnd_drop_zone(DndLocation, frame::new().inner_margin(margin::same(4)), fn (Ui* ui, void* user) {
			DndColumnCtx* c = user;
			ui.set_min_size({ 120, 40 });
			List{int}* items = &c.state.dnd_columns[c.col];
			foreach (row, &item : *items)
			{
				Id id = id::new("gallery_dnd").with((ulong)c.col).with((ulong)row);
				DndLocation here = { c.col, row };
				InnerResponse r = ui.dnd_drag_source(id, here, fn (Ui* ui, void* user) {
					ui.label(string::tformat("Item %d", *(int*)user));
				}, item);
				if (try DndLocation dragged = r.response.dnd_release_payload(DndLocation))
				{
					*c.has_move = true;
					*c.from = dragged;
					*c.to = here;
				}
			}
		}, &c, &payload, &dropped);
		if (dropped && !has_move)
		{
			has_move = true;
			from = payload;
			to = { col, self.dnd_columns[col].len() };
		}
	}
	if (!has_move) return;
	List{int}* src = &self.dnd_columns[from.col];
	List{int}* dst = &self.dnd_columns[to.col];
	if (from.row >= src.len()) return;
	int value = (*src)[from.row];
	src.remove_at(from.row);
	sz at = to.row;
	if (from.col == to.col && from.row < at) at--;
	if (at > dst.len()) at = dst.len();
	dst.insert_at(at, value);
}

<* The captures of a drag-and-drop column. *>
struct DndColumnCtx @private
{
	GalleryState* state;
	sz col;
	bool* has_move;
	DndLocation* from;
	DndLocation* to;
}
