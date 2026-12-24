<*
 The widget gallery's "Text" page: labels, rich text, wrapping, and the text edits (single line, multi-line,
 password, limited, read only, with completion).
*>
module widget_gallery::text_page;
import egui, egui_extras, egui_plot, emath, ecolor, epaint, std::math @norecurse, std::collections::list;
import widget_gallery::gallery_state;

<* The suggestions of the completion popup. *>
fn Suggestion[] suggest_words(CompletionQuery* query, void* user) @private
{
	List{Suggestion} out;
	out.tinit();
	foreach (w : (String[]){ "/help", "/hello", "/clear", "/quit", "apple", "apricot", "banana", "blueberry" })
	{
		if (query.word.len && w.starts_with(query.word)) out.push(suggestion::new(w).description("word"));
	}
	return out.array_view();
}

fn void GalleryState.text_ui(&self, Ui* ui)
{
	ui.heading("Heading");
	ui.label("Plain label");
	ui.strong("Strong");
	ui.weak("Weak");
	ui.small("Small");
	ui.monospace("Monospace");
	ui.code("code");
	ui.colored_label(color32::LIGHT_RED, "Colored label");
	ui.add(&&label::new(rich_text::new("italics").italics()));
	ui.add(&&label::new(rich_text::new("strikethrough").strikethrough()));
	ui.add(&&label::new(rich_text::new("background").background_color(color32::DARK_BLUE).color(color32::WHITE)));
	ui.add(&&label::new(rich_text::new("raised").raised()));
	ui.add(&&label::new(rich_text::new("Big").size(28)));
	ui.add(&&label::new(rich_text::new("Heading style").heading()));
	ui.add(&&label::new(widget_text::concat(ui, { rich_text::new("Concatenated "), rich_text::new("rich ").strong(), rich_text::new("text").color(color32::YELLOW) })));
	ui.separator();

	ui.label("Wrapping, truncation and extension:");
	ui.allocate_ui({ 260, 200 }, fn (Ui* ui, void* user) {
		ui.add(&&label::new(gallery_state::LOREM).wrap());
		ui.add(&&label::new(gallery_state::LOREM).truncate());
		ui.add(&&label::new("Halign right").halign(MAX));
	});
	ui.add(&&label::new("This label extends past the edge without wrapping: " +++ gallery_state::LOREM).extend());
	ui.separator();

	grid::new("text_edit_grid").num_columns(2).show(ui, fn (Ui* ui, void* user) {
		GalleryState* s = user;
		ui.label("Single line");
		ui.text_edit_singleline(&s.single);
		ui.end_row();

		ui.label("With hint");
		ui.add(&&text_edit::singleline(&s.hinted).hint_text("Type something here"));
		ui.end_row();

		ui.label("Password");
		ui.add(&&text_edit::singleline(&s.password).password(true));
		ui.end_row();

		ui.label("Char limit 12");
		ui.add(&&text_edit::singleline(&s.limited).char_limit(12));
		ui.end_row();

		ui.label("Read only");
		ui.add(&&text_edit::singleline(&s.read_only).interactive(false));
		ui.end_row();

		ui.label("Immutable buffer");
		ui.add(&&text_edit::singleline(&&(StrBuffer){ "This is a &str: you cannot edit it" }));
		ui.end_row();

		ui.label("Fixed width, aligned");
		ui.add(&&text_edit::singleline(&s.single).desired_width(120).horizontal_align(CENTER));
		ui.end_row();

		ui.label("Completion");
		CompletionOutput out = completion_popup::new(ui.make_persistent_id("gallery_completion")).max_height(120)
			.show(ui, text_edit::singleline(&s.completion).hint_text("Type /h or a fruit"), &suggest_words);
		ui.end_row();

		ui.label("Multiline");
		ui.add(&&text_edit::multiline(&s.multi).desired_rows(4).hint_text("Many lines"));
		ui.end_row();

		ui.label("Without frame");
		ui.add(&&text_edit::multiline(&s.multi).frame(frame::none()).desired_rows(2));
		ui.end_row();
	}, self);

	ui.label("Code editor (egui_extras syntax highlighting):");
	ui.add(&&text_edit::multiline(&self.code).code_editor().desired_rows(6).desired_width(float::inf)
		.layouter(fn Galley*(Ui* ui, TextBuffer text, float wrap_width, void* user) {
			CodeTheme theme = code_theme::from_memory(ui.ctx, &ui.style);
			LayoutJob job = syntax_highlighting::highlight(ui.ctx, &ui.style, &theme, text.as_str(), "rs");
			job.wrap.max_width = wrap_width;
			return ui.ctx.layout_job(job);
		}));
	ui.label("ui.code_editor:");
	ui.code_editor(&self.code);
	ui.label("Code view:");
	CodeTheme theme = code_theme::from_memory(ui.ctx, &ui.style);
	syntax_highlighting::code_view_ui(ui, &theme, gallery_state::CODE_SAMPLE, "rs");
	syntax_highlighting::code_view_ui(ui, &theme, "SELECT * FROM t; -- unknown language", "nosuchlang");
}
