<* The widget gallery's "Tables/egui_extras" page: egui_extras tables, strips and date pickers. *>
module widget_gallery::tables_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

fn void GalleryState.tables_ui(&self, Ui* ui)
{
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.checkbox(&s.table_striped, "Striped");
		ui.checkbox(&s.table_resizable, "Resizable");
		ui.checkbox(&s.table_clickable, "Clickable rows");
	}, self);
	ui.allocate_ui({ ui.available_width(), 260 }, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		table_builder::new(ui)
			.id_salt("gallery_table")
			.striped(s.table_striped)
			.resizable(s.table_resizable)
			.sense(s.table_clickable ? egui::SENSE_CLICK : egui::SENSE_HOVER)
			.cell_layout(layout::left_to_right(CENTER))
			.column(column::auto())
			.column(column::initial(120).at_least(40).clip(true))
			.column(column::initial(100).range({ 40, 300 }))
			.column(column::remainder())
			.max_scroll_height(220)
			.header(20, fn (TableRow* row, void* user) {
				row.col(fn (Ui* ui, void* user) { ui.strong("Row"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Clipped text"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Interaction"); });
				row.col(fn (Ui* ui, void* user) { ui.strong("Content"); });
			})
			.body(fn (TableBody* body, void* user) {
				body.rows(18, 1000, fn (TableRow* row, void* user) {
					GalleryState* s = user;
					sz index = row.index();
					row.set_selected(s.selected_row == (sz)index);
					row.col(fn (Ui* ui, void* user) { ui.label(string::tformat("%d", *(sz*)user)); }, &index);
					row.col(fn (Ui* ui, void* user) { ui.label(gallery_state::LOREM); });
					row.col(fn (Ui* ui, void* user) {
						if (*(sz*)user % 10 == 0)
						{
							ui.button("button");
						}
						else
						{
							bool b = *(sz*)user % 3 == 0;
							ui.checkbox(&b, "check");
						}
					}, &index);
					row.col(fn (Ui* ui, void* user) { ui.label(*(sz*)user % 2 == 0 ? "even" : "odd"); }, &index);
					if (row.response().clicked()) s.selected_row = s.selected_row == (sz)index ? -1 : (sz)index;
				}, user);
			}, s);
	}, self);
	ui.labelf("selected row: %d", self.selected_row);
	ui.separator();

	ui.label("A table with heterogeneous rows:");
	ui.allocate_ui({ ui.available_width(), 160 }, fn (Ui* ui, void* user) {
		table_builder::new(ui).id_salt("hetero_table").columns(column::auto(), 2).max_scroll_height(140)
			.body(fn (TableBody* body, void* user) {
				float[] heights = alloc::new_array(tmem, float, 50);
				foreach (i, &h : heights) *h = 16.0f + (float)(i % 4) * 10.0f;
				body.heterogeneous_rows(heights, fn (TableRow* row, void* user) {
					sz index = row.index();
					row.col(fn (Ui* ui, void* user) { ui.label(string::tformat("row %d", *(sz*)user)); }, &index);
					row.col(fn (Ui* ui, void* user) { ui.label("variable height"); });
				});
			});
	});
	ui.separator();

	ui.label("StripBuilder:");
	ui.allocate_ui({ ui.available_width(), 180 }, fn (Ui* ui, void* user) {
		strip_builder::new(ui)
			.size(size::exact(30))
			.size(size::remainder())
			.size(size::relative(0.2f).at_least(20))
			.vertical(fn (Strip* strip, void* user) {
				strip.cell(fn (Ui* ui, void* user) {
					ui.painter.rect_filled(ui.available_rect_before_wrap(), corner_radius::same(0), color32::DARK_BLUE);
					ui.add(&&label::new(rich_text::new("exact 30").color(color32::WHITE))); // on a fixed fill
				});
				strip.strip(fn (StripBuilder builder, void* user) {
					builder.sizes(size::remainder(), 3).horizontal(fn (Strip* strip, void* user) {
						strip.cell(fn (Ui* ui, void* user) { ui.label("remainder 1/3"); });
						strip.empty();
						strip.cell(fn (Ui* ui, void* user) { ui.add(&&label::new(gallery_state::LOREM).wrap()); });
					});
				});
				strip.cell(fn (Ui* ui, void* user) { ui.label("relative 0.2"); });
			});
	});
	ui.separator();

	ui.label("DatePickerButton:");
	ui.horizontal(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.add(&&date_picker_button::new(&s.date).id_salt("date_a"));
		ui.add(&&date_picker_button::new(&s.date2).id_salt("date_b").combo_boxes(false).arrows(true).calendar_week(false)
			.highlight_weekends(false).format("%d.%m.%Y").show_icon(false));
		ui.label(s.date.format(tmem));
	}, self);
}
