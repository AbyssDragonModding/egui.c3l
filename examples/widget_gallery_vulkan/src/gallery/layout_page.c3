<* The widget gallery's "Layout" page: the Ui layouts, spacing and alignment. *>
module widget_gallery::layout_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

fn void GalleryState.layout_ui(&self, Ui* ui)
{
	ui.label("horizontal:");
	ui.horizontal(fn (Ui* ui, void* user) {
		for (int i = 0; i < 5; i++) ui.button(string::tformat("H%d", i));
	});
	ui.label("horizontal_wrapped:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		for (int i = 0; i < 40; i++) ui.button(string::tformat("W%d", i));
	});
	ui.label("horizontal_centered / horizontal_top:");
	ui.allocate_ui({ 400, 40 }, fn (Ui* ui, void* user) {
		ui.horizontal_centered(fn (Ui* ui, void* user) { ui.label("centered"); ui.button("button"); });
	});
	ui.horizontal_top(fn (Ui* ui, void* user) { ui.label("top"); ui.add(&&button::new("tall").min_size({ 0, 40 })); });
	ui.label("vertical_centered:");
	ui.vertical_centered(fn (Ui* ui, void* user) { ui.label("centered"); ui.button("button"); });
	ui.vertical_centered_justified(fn (Ui* ui, void* user) { ui.button("vertical_centered_justified"); });
	ui.label("columns(3):");
	ui.columns(3, fn (Ui[] cols, void* user) {
		foreach (i, &col : cols)
		{
			col.labelf("Column %d", i);
			col.button("button");
		}
	});
	ui.separator();

	ui.label("with_layout, every direction and alignment:");
	egui::Direction[4] dirs = { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_DOWN, BOTTOM_UP };
	Align[3] aligns = { MIN, CENTER, MAX };
	foreach (dir : dirs)
	{
		foreach (align : aligns)
		{
			Layout l = layout::from_main_dir_and_cross_align(dir, align);
			frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) {
				Layout* l = user;
				ui.allocate_ui_with_layout({ 300, 60 }, *l, fn (Ui* ui, void* user) {
					ui.label("a");
					ui.button("b");
					ui.label("c");
				});
			}, &l);
		}
	}
	// (with_layout would center the row in all the visible height: give it a fixed height instead.)
	ui.allocate_ui_with_layout({ ui.available_width(), 60 }, layout::right_to_left(CENTER).with_main_wrap(true), fn (Ui* ui, void* user) {
		for (int i = 0; i < 10; i++) ui.button(string::tformat("RTL wrap %d", i));
	});
	ui.with_layout(layout::top_down_justified(CENTER), fn (Ui* ui, void* user) { ui.button("top_down_justified"); });
	ui.allocate_ui({ 300, 40 }, fn (Ui* ui, void* user) {
		ui.centered_and_justified(fn (Ui* ui, void* user) { ui.button("centered_and_justified"); });
	});
	ui.separator();

	ui.label("indent:");
	ui.indent("indent_demo", fn (Ui* ui, void* user) {
		ui.label("indented");
		ui.indent("indent_demo2", fn (Ui* ui, void* user) { ui.label("more indented"); });
	});
	ui.add_space(20);
	ui.label("(20 points of add_space above)");
	ui.allocate_ui({ 200, 50 }, fn (Ui* ui, void* user) {
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("allocate_ui 200x50"); });
	});
	ui.scope(fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.style_mut().spacing.item_spacing = { s.tweak_spacing, s.tweak_spacing };
		ui.visuals_mut().override_text_color = color32::LIGHT_GREEN;
		ui.visuals_mut().has_override_text_color = true;
		ui.label("scope with style_mut tweaks:");
		ui.add(&&slider::new(&s.tweak_spacing, 0.0f, 30.0f).text("item spacing"));
		ui.horizontal(fn (Ui* ui, void* user) { ui.button("a"); ui.button("b"); ui.button("c"); });
	}, self);
	ui.label("add_enabled_ui(false):");
	ui.add_enabled_ui(false, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.button("disabled button");
		ui.checkbox(&s.checked, "disabled checkbox");
		ui.add(&&slider::new(&s.slider_f, 0.0f, 100.0f));
	}, self);
	ui.label("add_visible_ui(false) / set_invisible:");
	ui.add_visible_ui(false, fn (Ui* ui, void* user) { ui.button("invisible"); });
	ui.scope(fn (Ui* ui, void* user) { ui.set_invisible(); ui.label("invisible label"); });
	ui.scope(fn (Ui* ui, void* user) { ui.multiply_opacity(0.4f); ui.button("40% opacity"); });
	ui.push_id("pushed", fn (Ui* ui, void* user) { ui.button("push_id"); });
	ui.push_id_int(42, fn (Ui* ui, void* user) { ui.button("push_id_int"); });
	ui.scope(fn (Ui* ui, void* user) {
		ui.set_width(220);
		ui.set_min_height(40);
		frame::group(&ui.style).show(ui, fn (Ui* ui, void* user) { ui.label("set_width 220 / set_min_height 40"); });
	});
	ui.horizontal(fn (Ui* ui, void* user) {
		sides::new().show(ui,
			fn (Ui* ui, void* user) { ui.label("Sides: left"); }, null,
			fn (Ui* ui, void* user) { ui.button("right"); }, null);
	});
	aligned::new(emath::RIGHT_CENTER).id_salt("aligned_demo").show(ui, fn (Ui* ui, void* user) { ui.label("Aligned right"); });
	ui.with_visual_transform(ts_transform::from_translation({ 20, 0 }), fn (Ui* ui, void* user) { ui.label("with_visual_transform (moved 20 right)"); });
}
