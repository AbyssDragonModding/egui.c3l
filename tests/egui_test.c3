<*
 Headless tests of the egui crate: frames are run with synthetic input and the results checked.
*>
module egui_test @test;
import egui, emath, ecolor, epaint, std::math @norecurse;

<* Runs frames of a Context with synthetic input. *>
struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
	Pos2 pointer;
}

fn void Harness.init(&self)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1.0f;
}

fn void Harness.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

fn FullOutput Harness.frame(&self, ContextFn run_ui, void* user)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}
fn void Harness.press(&self, Pos2 p)
{
	self.move_to(p);
	self.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
}
fn void Harness.release(&self)
{
	self.raw.events.push(event::pointer_button(self.pointer, PRIMARY, false, {}));
}
fn void Harness.type_text(&self, String s) => self.raw.events.push(event::text(s.copy(mem)));
fn void Harness.key(&self, Key k, Modifiers m = {})
{
	self.raw.events.push(event::key(k, true, false, m));
	self.raw.events.push(event::key(k, false, false, m));
}

<* Click at `p` over three frames (move, press, release). *>
fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.press(p);
	self.frame(run_ui, user);
	self.release();
	self.frame(run_ui, user);
}

// ---------------------------------------------------------------------------

struct ButtonTest
{
	Rect rect;
	int clicks;
}

fn void button_click()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ButtonTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ButtonTest* s = user;
				Response r = ui.button("Press me");
				s.rect = r.rect;
				if (r.clicked()) s.clicks++;
			}, user);
		};
		h.frame(f, &s);
		assert(s.rect.width() > 20 && s.rect.height() >= 18, "button rect %s", s.rect);
		Pos2 c = s.rect.center();
		h.move_to(c);
		h.frame(f, &s);
		h.press(c);
		h.frame(f, &s);
		assert(s.clicks == 0, "clicked on press");
		h.release();
		h.frame(f, &s);
		assert(s.clicks == 1, "not clicked on release");
		// Pressing and releasing elsewhere is not a click.
		h.click({ 700, 500 }, f, &s);
		assert(s.clicks == 1);
	};
}

struct LayoutTest
{
	Rect a;
	Rect b;
	Rect c;
	Rect d;
}

fn void layout_vertical_and_horizontal()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		LayoutTest s;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				LayoutTest* s = user;
				s.a = ui.label("First").rect;
				s.b = ui.label("Second").rect;
				ui.horizontal(fn (Ui* ui, void* user) {
					LayoutTest* s = user;
					s.c = ui.button("Left").rect;
					s.d = ui.button("Right").rect;
				}, s);
			}, user);
		}, &s);
		assert(s.b.min.y >= s.a.max.y, "second label below the first");
		assert(s.a.min.x == s.b.min.x, "left aligned");
		assert(s.c.min.y >= s.b.max.y, "row below the labels");
		assert(s.d.min.x >= s.c.max.x, "horizontal: right of the first button");
		assert(math::abs(s.d.center().y - s.c.center().y) < 0.5f, "same row");
		// The central panel has an 8pt margin.
		assert(s.a.min.x == 8.0f && s.a.min.y == 8.0f, "got %s", s.a.min);
	};
}

struct CheckboxTest
{
	bool checked;
	Rect rect;
	bool changed;
}

fn void checkbox_toggle()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CheckboxTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CheckboxTest* s = user;
				Response r = ui.checkbox(&s.checked, "Enable");
				s.rect = r.rect;
				if (r.changed()) s.changed = true;
			}, user);
		};
		h.frame(f, &s);
		h.click(s.rect.center(), f, &s);
		assert(s.checked && s.changed);
		h.click(s.rect.center(), f, &s);
		assert(!s.checked);
	};
}

struct TextEditTest
{
	DString text;
	Rect rect;
	bool changed;
}

fn void text_edit_typing()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TextEditTest s;
		s.text.init(mem);
		defer s.text.free();
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				TextEditTest* s = user;
				Response r = ui.text_edit_singleline(&s.text);
				s.rect = r.rect;
				if (r.changed()) s.changed = true;
			}, user);
		};
		h.frame(f, &s);
		assert(s.rect.width() > 100, "text edit width %f", s.rect.width());
		h.click(s.rect.center(), f, &s);
		assert(h.ctx.wants_keyboard_input(), "focused after click");

		h.type_text("hello");
		h.frame(f, &s);
		assert(s.text.str_view() == "hello", "got '%s'", s.text.str_view());
		assert(s.changed);

		h.key(BACKSPACE);
		h.key(ARROW_LEFT);
		h.type_text("X");
		h.frame(f, &s);
		assert(s.text.str_view() == "helXl", "got '%s'", s.text.str_view());

		// Word delete, select all + replace, unicode.
		h.key(END);
		h.key(BACKSPACE, { .ctrl = true, .command = true });
		h.frame(f, &s);
		assert(s.text.str_view() == "", "got '%s'", s.text.str_view());
		h.type_text("grüße welt");
		h.key(A, { .ctrl = true, .command = true });
		h.type_text("ok");
		h.frame(f, &s);
		assert(s.text.str_view() == "ok", "got '%s'", s.text.str_view());

		// Newlines are not inserted in a single-line edit; Enter surrenders focus.
		h.key(ENTER);
		h.frame(f, &s);
		assert(s.text.str_view() == "ok");
		assert(!h.ctx.wants_keyboard_input(), "enter ends editing");
	};
}

fn void text_edit_copy_paste()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TextEditTest s;
		s.text.init(mem);
		defer s.text.free();
		s.text.append("abc def");
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				TextEditTest* s = user;
				s.rect = text_edit::multiline(&s.text).ui(ui).rect;
			}, user);
		};
		h.frame(f, &s);
		h.click(s.rect.center(), f, &s);
		h.key(A, { .ctrl = true, .command = true });
		h.raw.events.push({ .kind = COPY });
		FullOutput out = h.frame(f, &s);
		assert(out.platform_output.copied_text == "abc def", "copied '%s'", out.platform_output.copied_text);
		h.key(END, { .ctrl = true, .command = true });
		h.key(ENTER);
		h.raw.events.push(event::paste("pasted".copy(mem)));
		h.frame(f, &s);
		assert(s.text.str_view() == "abc def\npasted", "got '%s'", s.text.str_view());
	};
}

struct SliderTest
{
	float value;
	int ivalue;
	Rect rect;
}

fn void slider_drag()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SliderTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				SliderTest* s = user;
				s.rect = slider::new(&s.value, 0.0f, 100.0f).text("value").ui(ui).rect;
				ui.add(&&slider::new(&s.ivalue, 0, 10));
			}, user);
		};
		h.frame(f, &s);
		assert(s.rect.width() > 50, "slider width %f", s.rect.width());
		h.press({ s.rect.max.x - 1, s.rect.center().y });
		h.frame(f, &s);
		assert(s.value == 100.0f, "value %f", s.value);
		h.move_to({ s.rect.center().x, s.rect.center().y });
		h.frame(f, &s);
		assert(s.value > 40.0f && s.value < 60.0f, "value %f", s.value);
		h.release();
		h.frame(f, &s);
	};
}

struct WindowTest
{
	Rect rect;
	bool open;
	int body_frames;
}

fn void window_move_and_close()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		WindowTest s = { .open = true };
		ContextFn f = fn (Context* ctx, void* user) {
			WindowTest* s = user;
			panel::central().show(ctx, fn (Ui* ui, void* user) { ui.label("background"); });
			s.rect = window::new("Test window").open(&s.open).default_pos({ 100, 100 }).resizable(false)
				.show(ctx, fn (Ui* ui, void* user) {
					WindowTest* s = user;
					ui.label("Window body");
					ui.button("A button");
					s.body_frames++;
				}, s).response.rect ?? rect::NOTHING;
		};
		h.frame(f, &s);
		h.frame(f, &s);
		assert(s.rect.min.x == 100 && s.rect.min.y == 100, "window at %s", s.rect.min);
		assert(s.body_frames == 2);
		Rect before = s.rect;

		// Drag the title bar.
		Pos2 grab = { s.rect.min.x + 40, s.rect.min.y + 14 };
		h.press(grab);
		h.frame(f, &s);
		h.move_to(grab + (Vec2){ 50, 30 });
		h.frame(f, &s);
		h.release();
		h.frame(f, &s);
		h.frame(f, &s);
		assert(s.rect.min.x == before.min.x + 50 && s.rect.min.y == before.min.y + 30, "moved to %s", s.rect.min);

		// Close button: in the title bar, at the right.
		Pos2 close = { s.rect.max.x - 6 - 7, s.rect.min.y + 6 + 9 };
		h.click(close, f, &s);
		assert(!s.open, "closed by the close button");
		// Windows fade out by default (Rust: `Window::fade_out(true)`): the body keeps showing for a moment.
		int frames = s.body_frames;
		h.frame(f, &s);
		assert(s.body_frames == frames + 1, "closed window keeps showing while fading out");
		for (int i = 0; i < 60; i++) h.frame(f, &s);
		frames = s.body_frames;
		h.frame(f, &s);
		assert(s.body_frames == frames, "closed window body not shown after fading out");
	};
}

struct CollapsingTest
{
	Rect header;
	bool body_shown;
}

fn void collapsing_header_toggle()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CollapsingTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CollapsingTest* s = user;
				s.body_shown = false;
				CollapsingResponse r = ui.collapsing("More", fn (Ui* ui, void* user) {
					CollapsingTest* s = user;
					s.body_shown = true;
					ui.label("Hidden contents");
				}, s);
				s.header = r.header_response.rect;
			}, user);
		};
		h.frame(f, &s);
		assert(!s.body_shown, "closed by default");
		h.click(s.header.center(), f, &s);
		assert(s.body_shown, "open after click");
	};
}

struct ComboTest
{
	int choice;
	Rect combo;
}

fn void combo_box_select()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ComboTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ComboTest* s = user;
				String[3] names = { "Apple", "Banana", "Cherry" };
				s.combo = combo_box::from_label("Fruit").selected_text(names[s.choice]).show_ui(ui, fn (Ui* ui, void* user) {
					ComboTest* s = user;
					ui.selectable_value(&s.choice, 0, "Apple");
					ui.selectable_value(&s.choice, 1, "Banana");
					ui.selectable_value(&s.choice, 2, "Cherry");
				}, s).response.rect;
			}, user);
		};
		h.frame(f, &s);
		h.click(s.combo.center(), f, &s);
		Id popup = id::new("Fruit").with("__popup");
		assert(h.ctx.memory().is_popup_open(popup), "popup open");
		h.frame(f, &s);
		// Items are listed below the combo box, one row each.
		float row = h.ctx.style.spacing.interact_size.y + h.ctx.style.spacing.item_spacing.y;
		Pos2 third = { s.combo.min.x + 20, s.combo.max.y + 2 + 6 + row * 2 + 8 };
		h.click(third, f, &s);
		assert(s.choice == 2, "choice %d", s.choice);
		assert(!h.ctx.memory().is_popup_open(popup), "closed after selection");
	};
}

struct ScrollTest
{
	Rect first;
}

fn void scroll_area_wheel()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ScrollTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				scroll_area::vertical().max_height(100).show(ui, fn (Ui* ui, void* user) {
					ScrollTest* s = user;
					for (int i = 0; i < 50; i++)
					{
						Response r = ui.label(ui.ctx.format("Line %d", i));
						if (i == 0) s.first = r.rect;
					}
				}, user);
			}, user);
		};
		h.frame(f, &s);
		float y0 = s.first.min.y;
		h.move_to({ 20, 50 });  // over the labels: like in Rust, the area shrinks to the width of its contents
		h.raw.events.push(event::mouse_wheel(POINT, { 0, -60 }, {}));
		for (int i = 0; i < 30; i++) h.frame(f, &s);
		assert(s.first.min.y < y0 - 50, "scrolled from %f to %f", y0, s.first.min.y);
	};
}

struct GridTest
{
	Rect[4] cells;
}

fn void grid_columns_align()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		GridTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				grid::new("g").striped(true).show(ui, fn (Ui* ui, void* user) {
					GridTest* s = user;
					s.cells[0] = ui.label("Short").rect;
					s.cells[1] = ui.label("x").rect;
					ui.end_row();
					s.cells[2] = ui.label("A much longer label").rect;
					s.cells[3] = ui.label("y").rect;
					ui.end_row();
				}, user);
			}, user);
		};
		h.frame(f, &s);
		h.frame(f, &s);
		assert(s.cells[1].min.x == s.cells[3].min.x, "second column aligned: %f vs %f", s.cells[1].min.x, s.cells[3].min.x);
		assert(s.cells[1].min.x > s.cells[2].max.x, "second column after the widest first-column cell");
		assert(s.cells[2].min.y > s.cells[0].max.y, "rows stack");
	};
}

fn void full_output_and_tessellation()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ContextFn f = fn (Context* ctx, void* user) {
			panel::top("top").show(ctx, fn (Ui* ui, void* user) { ui.heading("Title"); });
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ui.label("Hello world");
				ui.separator();
				ui.progress_bar(0.5f);
			});
		};
		FullOutput out = h.frame(f, null);
		assert(out.textures_delta.set.len() >= 1, "font atlas uploaded on the first frame");
		assert(out.shapes.len() > 3, "%d shapes", out.shapes.len());
		ClippedPrimitiveList prims = h.ctx.tessellate(out.shapes.array_view(), out.pixels_per_point);
		assert(prims.len() >= 1);
		foreach (&p : prims) assert(p.primitive.kind != MESH || p.primitive.mesh.is_valid());
		// Nothing changes: no repaint needed, and no new font data.
		h.frame(f, null);
		FullOutput out3 = h.frame(f, null);
		assert(out3.textures_delta.set.len() == 0, "no texture changes when idle");
		assert(out3.viewport_output.repaint_delay > 1.0, "idle: repaint delay %f", out3.viewport_output.repaint_delay);
	};
}

fn void id_and_style()
{
	assert(id::new("a") != id::new("b"));
	assert(id::new("a").with("x") == id::new("a").with("x"));
	Style dark = style::default_();
	assert(dark.visuals.dark_mode);
	assert(!visuals::light().dark_mode);

	// IdTypeMap calls the `free` method of a stored type when the value is removed or the map freed.
	IdTypeMap map;
	map.init();
	dropped = 0;
	map.get_or_default(id::new("a"), Droppable).x = 1;
	map.get_or_default(id::new("b"), Droppable).x = 2;
	assert(map.get(id::new("a"), Droppable).x == 1);
	map.remove(id::new("a"), Droppable);
	assert(dropped == 1 && map.get(id::new("a"), Droppable) == null);
	map.free();
	assert(dropped == 2);
}

int dropped @local;
struct Droppable @local { int x; }
fn void Droppable.free(&self) => dropped++;

struct MenuTest
{
	Rect file;
	Rect recent;
	Rect more;
	Rect deep_item;
	Rect quit;
	int picked;
}

<*
 The number of open menus: the open popup and the chain of open sub-menus below it (each menu's
 `MenuState.open_item`).
*>
macro usz open_menu_depth(Context* ctx)
{
	Id menu = ctx.memory().root_popup();
	if (menu.is_null()) return 0;
	usz depth = 1;
	while (depth < 16)
	{
		MenuState* state = egui::menu_state_ptr(ctx, menu);
		if (!state.has_open_item) break;
		menu = state.open_item;
		depth++;
	}
	return depth;
}

fn void nested_sub_menus()
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		MenuTest s;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::top("menu").show(ctx, fn (Ui* ui, void* user) {
				menu_bar::new().ui(ui, fn (Ui* ui, void* user) {
					MenuTest* s = user;
					s.file = ui.menu_button("File", fn (Ui* ui, void* user) {
						MenuTest* s = user;
						s.recent = ui.menu_button("Recent", fn (Ui* ui, void* user) {
							MenuTest* s = user;
							if (ui.button("a.txt").clicked()) s.picked = 1;
							s.more = ui.menu_button("More", fn (Ui* ui, void* user) {
								MenuTest* s = user;
								Response r = ui.button("deep.txt");
								s.deep_item = r.rect;
								if (r.clicked()) s.picked = 2;
							}, s).response.rect;
						}, s).response.rect;
						s.quit = ui.button("Quit").rect;
					}, s).response.rect;
				}, user);
			}, user);
		};
		h.frame(f, &s);
		h.click(s.file.center(), f, &s);
		assert(open_menu_depth(&h.ctx) == 1, "File menu open");

		// Hovering "Recent" opens its sub-menu, then "More" opens a third level.
		h.move_to(s.recent.center());
		h.frame(f, &s);
		h.frame(f, &s);
		assert(open_menu_depth(&h.ctx) == 2, "Recent open: depth %d", open_menu_depth(&h.ctx));
		assert(s.more.min.x > s.recent.max.x, "sub-menu to the right");
		h.move_to(s.more.center());
		h.frame(f, &s);
		h.frame(f, &s);
		assert(open_menu_depth(&h.ctx) == 3, "More open: depth %d", open_menu_depth(&h.ctx));

		// Clicking a sub-menu button does not close the menus.
		h.click(s.more.center(), f, &s);
		assert(open_menu_depth(&h.ctx) == 3, "still open after clicking a sub-menu button: %d", open_menu_depth(&h.ctx));

		// Hovering a plain item of the File menu closes its sub-menus.
		h.move_to(s.quit.center());
		h.frame(f, &s);
		assert(open_menu_depth(&h.ctx) == 1, "sub-menus closed when hovering a sibling: %d", open_menu_depth(&h.ctx));

		// Reopen and click the deepest item: picks it and closes everything.
		h.move_to(s.recent.center());
		h.frame(f, &s);
		h.frame(f, &s);
		h.move_to(s.more.center());
		h.frame(f, &s);
		h.frame(f, &s);
		h.click(s.deep_item.center(), f, &s);
		assert(s.picked == 2, "picked %d", s.picked);
		assert(open_menu_depth(&h.ctx) == 0, "all menus closed");

		// Escape closes the whole chain.
		h.click(s.file.center(), f, &s);
		h.move_to(s.recent.center());
		h.frame(f, &s);
		h.frame(f, &s);
		assert(open_menu_depth(&h.ctx) == 2);
		h.key(ESCAPE);
		h.frame(f, &s);
		assert(open_menu_depth(&h.ctx) == 0, "escape closes all");
	};
}

<* RawInput.viewport reaches `ctx.input().viewport()`, and viewport commands come back in the output. *>
fn void viewport_info_and_commands()
{
	Harness h;
	h.init();
	defer h.free();
	assert(h.ctx.input().viewport().focused, "focused by default");
	h.raw.viewport = { .maximized = true, .focused = true };
	FullOutput out = h.frame(fn (Context* ctx, void* user) {
		if (ctx.input().viewport().maximized) ctx.send_viewport_cmd(viewport_command::maximized(false));
		ctx.send_viewport_cmd(viewport_command::begin_resize(SOUTH_EAST));
		ctx.send_viewport_cmd({ .kind = START_DRAG });
	}, null);
	assert(h.ctx.input().viewport().maximized && !h.ctx.input().viewport().decorated);
	assert(out.viewport_output.commands.len() == 3);
	assert(out.viewport_output.commands[0].kind == MAXIMIZED && !out.viewport_output.commands[0].flag);
	assert(out.viewport_output.commands[1].kind == BEGIN_RESIZE && out.viewport_output.commands[1].resize_direction == SOUTH_EAST);
	assert(out.viewport_output.commands[2].kind == START_DRAG);
}
