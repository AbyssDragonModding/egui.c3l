<*
 Tests of the ported egui data API: input/output data types, InputState/PointerState, touch and wheel state,
 viewport types (egui/src/data/**, input_state/**, viewport.rs).
*>
module egui_data_api_test;
import egui, emath, ecolor, epaint, std::collections::list, std::math @norecurse;

// ---- keys

fn void key_count() @test
{
	assert(egui::NUM_KEYS == 145);
	assert(key::ALL.len == Key.CLEAR.ordinal + 1, "Some keys are missing in Key::ALL");
}

<* Rust: `test_key_from_name`. *>
fn void key_from_name_roundtrip() @test
{
	foreach (k : key::ALL)
	{
		assert(key::from_name(k.name())!! == k, "name %s", k.name());
		assert(key::from_name(k.symbol_or_name())!! == k, "symbol %s", k.symbol_or_name());
	}
	assert(key::from_name("Numpad7")!! == Key.NUM7);
	assert(key::from_name("KeyQ")!! == Key.Q);
	assert(key::from_name("MetaLeft")!! == Key.SUPER_LEFT);
	assert(@catch(key::from_name("NoSuchKey")));
	assert(Key.ARROW_DOWN.symbol_or_name() == "⏷" && Key.ARROW_DOWN.name() == "Down");
	assert(Key.F35.name() == "F35" && Key.MEDIA_PLAY_PAUSE.name() == "MediaPlayPause");
}

// ---- modifiers, names, shortcuts

fn void modifiers_matching() @test
{
	Modifiers cmd_shift = modifiers::COMMAND | modifiers::SHIFT;
	assert(cmd_shift.eq(modifiers::COMMAND.plus(modifiers::SHIFT)));
	assert(cmd_shift.any_() && !cmd_shift.is_none() && !cmd_shift.all());
	assert(modifiers::NONE.is_none() && !modifiers::NONE.any_());
	Modifiers pressed = { .ctrl = true, .command = true, .shift = true };
	assert(pressed.matches_logically(modifiers::COMMAND), "extra shift is fine logically");
	assert(!pressed.matches_exact(modifiers::COMMAND), "but not exactly");
	assert(pressed.matches_exact(cmd_shift));
	assert(pressed.matches_any(modifiers::CTRL) && !pressed.matches_any(modifiers::ALT));
	assert(!modifiers::NONE.matches_logically(modifiers::COMMAND));
	assert(modifiers::NONE.cmd_ctrl_matches(modifiers::NONE) && !pressed.cmd_ctrl_matches(modifiers::NONE));
	// Rust doc examples of `Modifiers::contains`
	assert(modifiers::CTRL.contains(modifiers::NONE));
	assert((modifiers::CTRL | modifiers::SHIFT).contains(modifiers::CTRL));
	assert(!modifiers::CTRL.contains(modifiers::CTRL | modifiers::SHIFT));
	assert((modifiers::CTRL | modifiers::COMMAND).contains(modifiers::COMMAND));
	assert((modifiers::MAC_CMD | modifiers::COMMAND).contains(modifiers::COMMAND));
	assert(!modifiers::ALT.contains(modifiers::SHIFT));
	assert(modifiers::SHIFT.shift_only() && modifiers::COMMAND.command_only());
}

<* Rust: `format_kb_shortcut`. *>
fn void format_kb_shortcut() @test
{
	KeyboardShortcut cmd_shift_f = keyboard_shortcut::new(modifiers::COMMAND | modifiers::SHIFT, Key.F);
	assert(cmd_shift_f.format(&modifier_names::NAMES, false) == "Ctrl+Shift+F");
	assert(cmd_shift_f.format(&modifier_names::NAMES, true) == "Shift+Cmd+F");
	assert(cmd_shift_f.format(&modifier_names::SYMBOLS, false) == "⌃⇧F");
	assert(cmd_shift_f.format(&modifier_names::SYMBOLS, true) == "⇧⌘F");
	assert(modifier_names::NAMES.format(modifiers::ALT, true) == "Option");
}

fn void shortcut_conflicts_with_text_editing() @test
{
	assert(keyboard_shortcut::new(modifiers::NONE, Key.SPACE).conflicts_with_text_editing());
	assert(keyboard_shortcut::new(modifiers::ALT, Key.ARROW_LEFT).conflicts_with_text_editing());
	assert(!keyboard_shortcut::new(modifiers::COMMAND, Key.S).conflicts_with_text_editing());
}

// ---- events, filter, raw input

fn void event_filter_and_free() @test
{
	EventFilter f = { .tab = true };
	Event tab = event::key(TAB, true, false, {});
	Event up = event::key(ARROW_UP, true, false, {});
	Event txt = event::text("x".copy(mem));
	assert(f.matches(&tab) && !f.matches(&up) && f.matches(&txt));
	txt.free(mem);
	Event ime = event::ime(ime_event::preedit_with_range("ka".copy(mem), 0, 2));
	assert(ime.ime.kind == PREEDIT && ime.ime.has_active_range && ime.ime.active_range_chars_end == 2);
	ime.free(mem);
	Event mcp = event::middle_click_paste({ 1, 2 }, "sel".copy(mem));
	mcp.free(mem);
	ColorImage* img = mem::new(ColorImage);
	*img = color_image::filled(mem, { 2, 2 }, { 1, 2, 3, 4 });
	Event pi = event::paste_image(img);
	pi.free(mem);
	Event phys = event::key_with_physical(Z, Y, true, false, modifiers::COMMAND);
	assert(phys.key.has_physical_key && phys.key.physical_key == Y);
	Event w = event::mouse_wheel(LINE, { 0, 1 }, {});
	assert(w.wheel.phase == MOVE && w.wheel.source == UNKNOWN);
}

fn void raw_input_take_and_append() @test
{
	RawInput a;
	a.init(mem);
	defer a.free(mem);
	RawInput b;
	b.init(mem);
	defer b.free(mem);
	a.events.push(event::text("a".copy(mem)));
	b.events.push(event::text("b".copy(mem)));
	b.has_safe_area_insets = true;
	b.safe_area_insets = { margin_f32::same(2) };
	b.system_theme = DARK;
	b.hovered_files.init(mem);
	b.hovered_files.push({ "x.txt".copy(mem), "".copy(mem) });
	a.append(&b);
	assert(a.events.len() == 2 && b.events.len() == 0 && a.hovered_files.len() == 1);
	assert(a.has_safe_area_insets && a.safe_area_insets.margin.left == 2 && a.system_theme == DARK);
	// Rust `append_preserves_latest_specified_safe_area_insets`: an append without insets keeps them.
	RawInput c;
	c.init(mem);
	a.append(&c);
	c.free(mem);
	assert(a.has_safe_area_insets && a.safe_area_insets.margin.left == 2);
	RawInput taken = a.take(mem);
	assert(taken.events.len() == 2 && a.events.len() == 0 && !a.has_safe_area_insets);
	taken.free(mem);
}

fn void viewport_info_visibility() @test
{
	ViewportInfo info;
	assert(@catch(info.visible()));
	info.has_occluded = true;
	assert(info.visible()!!);
	info.minimized = true;
	assert(!info.visible()!!);
	ViewportEvent[1] evs = { CLOSE };
	info.events = &evs;
	assert(info.close_requested());
	ViewportInfo t = info.take();
	assert(t.close_requested() && !info.close_requested());
}

fn void safe_area_insets_shrink_rect() @test
{
	Rect r = rect::from_min_size({ 0, 0 }, { 100, 50 });
	SafeAreaInsets s = { margin_f32::symmetric(10, 5) };
	Rect c = r - s;
	assert(c.min == (Pos2){ 10, 5 } && c.max == (Pos2){ 90, 45 });
}

// ---- output

fn void output_types() @test
{
	assert(cursor_icon::ALL.len == 35 && cursor_icon::ALL[34] == ZOOM_OUT && CursorIcon::values.len == 35);
	PlatformOutput o;
	o.cursor_icon = TEXT;
	o.commands.push(output_command::copy_text("hi"));
	o.commands.push(output_command::open_url(open_url::new_tab("https://example.com")));
	o.events.push(output_event::clicked(widget_info::labeled(BUTTON, true, "OK")));
	PlatformOutput newer;
	newer.cursor_icon = POINTING_HAND;
	newer.events.push(output_event::value_changed(widget_info::selected(CHECK_BOX, true, true, "Check")));
	newer.num_completed_passes = 1;
	o.append(&newer);
	assert(o.commands.len() == 2 && o.events.len() == 2 && o.cursor_icon == POINTING_HAND && o.num_completed_passes == 1);
	assert(o.commands[1].open_url.new_tab && !o.requested_discard());
	assert(o.events_description() == "Check: checked check box", "%s", o.events_description());
	PlatformOutput t = o.take();
	assert(t.commands.len() == 2 && o.commands.len() == 0 && o.cursor_icon == POINTING_HAND);
}

fn void widget_info_descriptions() @test
{
	assert(egui::role_description(TEXT_INPUT) == "text input" && egui::role_description(UNKNOWN) == "");
	assert(widget_info::labeled(BUTTON, false, "OK").description() == "OK: button: disabled");
	assert(widget_info::slider(true, 0.5, "Speed").description() == "Speed: slider 0.5", "%s", widget_info::slider(true, 0.5, "Speed").description());
	assert(widget_info::text_edit(true, "a", "a", "hint").description() == "a: text input");
	assert(!widget_info::text_edit(true, "a", "a", "").has_prev_text_value && widget_info::text_edit(true, "a", "b", "").has_prev_text_value);
	assert(widget_info::text_edit(true, "", "", "").description() == "blank: text input");
	assert(widget_info::drag_value(true, 3).role == SPIN_BUTTON);
}

// ---- viewport types

fn void viewport_builder_patch() @test
{
	ViewportBuilder b = viewport_builder::default_().with_title("A").with_inner_size({ 300, 200 }).with_decorations(true);
	assert(b.has_title && b.title == "A" && b.has_inner_size && !b.has_position);
	List{ViewportCommand} cmds;
	cmds.init(tmem);
	ViewportBuilder n = viewport_builder::default_().with_title("B").with_inner_size({ 300, 200 }).with_always_on_top().with_monitor(1);
	bool recreate = b.patch(n, &cmds);
	assert(!recreate && cmds.len() == 3, "%d", cmds.len());
	assert(cmds[0].kind == TITLE && cmds[0].title == "B");
	assert(cmds[1].kind == WINDOW_LEVEL && cmds[1].window_level == ALWAYS_ON_TOP);
	assert(cmds[2].kind == SET_MONITOR && cmds[2].monitor == 1);
	cmds.clear();
	assert(b.patch(viewport_builder::default_().with_app_id("x").with_title("B"), &cmds) && cmds.len() == 0);
	char[16] px;
	IconData icon = { &px, 2, 2 };
	cmds.clear();
	b.patch(viewport_builder::default_().with_icon(icon), &cmds);
	b.patch(viewport_builder::default_().with_icon(icon), &cmds);
	assert(cmds.len() == 1 && cmds[0].kind == ICON && cmds[0].flag && !icon.is_empty());
	ColorImage ci = icon.to_color_image(mem)!!;
	ci.free(mem);
}

int g_shots;
fn void count_shot(ColorImage* image, void* user) => g_shots += *(int*)user;

fn void viewport_commands_and_ids() @test
{
	assert(viewport_command::close().requires_parent_repaint() && !viewport_command::focus().requires_parent_repaint());
	assert(ViewportCommandKind::values.len == 37);
	ViewportCommand e = viewport_command::enable_buttons(true, false, true);
	assert(e.close && !e.minimized && e.maximize);
	assert(!viewport_command::no_resize_increments().flag && viewport_command::resize_increments({ 1, 1 }).flag);
	int add = 2;
	ScreenshotCallback cb = screenshot_callback::new(&count_shot, &add);
	ViewportCommand s = viewport_command::screenshot(cb);
	s.screenshot.complete(null);
	s.screenshot.complete(null);
	assert(g_shots == 2, "called once");
	assert(viewport_id_pair::from_self_and_parent(viewport_id::ROOT, viewport_id::ROOT) == viewport_id_pair::ROOT);
	ViewportId v = viewport_id::from_hash_of("my viewport");
	assert(v != viewport_id::ROOT && v.root_ui_id() != viewport_id::ROOT.root_ui_id());
	ViewportIdMap{int} m;
	m.init(tmem);
	m.set(v, 5);
	assert(m.get(v)!! == 5);
	assert(SystemTheme.DARK.theme()!! == Theme.DARK && @catch(SystemTheme.SYSTEM_DEFAULT.theme()));
}

// ---- InputState / PointerState (driven directly with RawInputs)

struct Input
{
	InputState state;
	RawInput raw;
}

fn void Input.init(&self)
{
	self.state.init();
	self.raw.init(mem);
	self.raw.screen_rect = rect::from_min_size({ 0, 0 }, { 800, 600 });
	self.raw.pixels_per_point = 1;
}

fn void Input.free(&self)
{
	self.raw.free(mem);
	self.state.free();
}

<* Run one frame at `time` with the queued events. *>
fn void Input.frame(&self, double time)
{
	self.raw.time = time;
	self.state.begin_pass(tmem, &self.raw);
	self.raw.clear_events(mem);
}

fn void Input.push(&self, Event e) => self.raw.events.push(e);

fn void pointer_clicks() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(event::pointer_moved({ 10, 10 }));
	i.frame(0.0);
	PointerState* p = &i.state.pointer;
	assert(p.has_pointer() && p.hover_pos()!! == (Pos2){ 10, 10 } && @catch(p.press_start_time()));
	i.push(event::pointer_button({ 10, 10 }, PRIMARY, true, modifiers::SHIFT));
	i.frame(0.05);
	assert(p.primary_pressed() && p.any_pressed() && p.primary_down() && p.could_any_button_be_click());
	assert(p.press_modifiers()!!.shift && p.press_start_time()!! == 0.05 && !p.is_decidedly_dragging());
	i.push(event::pointer_button({ 10, 10 }, PRIMARY, false, {}));
	i.frame(0.1);
	assert(p.primary_clicked() && p.any_click() && p.button_clicked(PRIMARY) && !p.button_double_clicked(PRIMARY));
	assert(p.clicked && p.primary_released() && !p.any_down() && p.time_since_last_click() == 0);
	// a second click soon after is a double click
	i.push(event::pointer_button({ 11, 10 }, PRIMARY, true, {}));
	i.push(event::pointer_button({ 11, 10 }, PRIMARY, false, {}));
	i.frame(0.2);
	assert(p.button_double_clicked(PRIMARY) && p.double_clicked && p.press_click_count() == 2);
	i.push(event::pointer_button({ 11, 10 }, PRIMARY, true, {}));
	i.push(event::pointer_button({ 11, 10 }, PRIMARY, false, {}));
	i.frame(0.3);
	assert(p.button_triple_clicked(PRIMARY) && p.triple_clicked);
	// a middle click
	i.push(event::pointer_button({ 11, 10 }, MIDDLE, true, {}));
	i.frame(0.4);
	assert(p.middle_down() && !p.primary_down());
	i.push(event::pointer_button({ 11, 10 }, MIDDLE, false, {}));
	i.frame(0.5);
	assert(p.button_clicked(MIDDLE) && !p.primary_clicked());
}

fn void pointer_drag() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(event::pointer_button({ 10, 10 }, PRIMARY, true, {}));
	i.frame(0.0);
	double t = 0;
	for (int k = 1; k <= 5; k++)
	{
		t += 1.0 / 60.0;
		i.push(event::pointer_moved({ 10.0f + 10.0f * (float)k, 10 }));
		i.frame(t);
	}
	PointerState* p = &i.state.pointer;
	assert(p.is_decidedly_dragging() && !p.could_any_button_be_click() && p.has_moved_too_much_for_a_click);
	assert(p.total_drag_delta()!! == (Vec2){ 50, 0 } && p.delta == (Vec2){ 10, 0 });
	assert(p.is_moving() && !p.is_still() && p.velocity.x > 0 && p.direction().x > 0.99f);
	assert(p.is_moving_towards_rect(rect::from_min_size({ 200, 0 }, { 20, 20 })));
	assert(!p.is_moving_towards_rect(rect::from_min_size({ -200, 0 }, { 20, 20 })));
	assert(p.time_since_last_movement() == 0);
	i.push(event::pointer_button({ 60, 10 }, PRIMARY, false, {}));
	i.frame(t + 0.02);
	assert(!p.primary_clicked() && p.primary_released() && @catch(p.total_drag_delta()));
	i.push(event::mouse_moved({ 3, 4 }));
	i.push(event::pointer_gone());
	i.frame(t + 0.04);
	assert(p.motion()!! == (Vec2){ 3, 4 } && !p.has_pointer() && @catch(p.latest_pos()));
}

fn void ctrl_click_becomes_secondary() @test
{
	PointerState p;
	p.init();
	Event[2] evs = { event::pointer_button({ 1, 1 }, PRIMARY, true, modifiers::CTRL), event::pointer_button({ 1, 1 }, PRIMARY, false, {}) };
	p.ctrl_click_to_secondary(&evs);
	assert(evs[0].button.button == SECONDARY && evs[1].button.button == SECONDARY);
}

fn void keys_and_shortcuts() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(event::key(A, true, false, {}));
	i.push(event::key(A, true, false, {})); // held: egui recomputes `repeat`
	i.push(event::key(S, true, false, modifiers::COMMAND | modifiers::SHIFT));
	i.frame(0.0);
	InputState* s = &i.state;
	assert(s.key_down(A) && s.num_presses(A) == 2 && s.key_pressed(A) && !s.key_released(A));
	assert(!s.events[0].key.repeat && s.events[1].key.repeat);
	assert(s.count_and_consume_key({}, A) == 2 && s.num_presses(A) == 0);
	assert(!s.consume_shortcut(keyboard_shortcut::new(modifiers::ALT, S)));
	assert(s.consume_shortcut(keyboard_shortcut::new(modifiers::COMMAND, S)), "matches logically (extra shift)");
	i.push(event::key(A, false, false, {}));
	i.push(event::modifiers_changed(modifiers::ALT));
	i.frame(0.1);
	assert(s.key_released(A) && !s.key_down(A) && s.modifiers.alt);
	i.push(event::key(B, true, false, {}));
	i.push(event::window_focused(false));
	i.frame(0.2);
	assert(!s.key_down(B) && s.modifiers.is_none());
	i.push(event::key(TAB, true, false, {}));
	i.push(event::key(C, true, false, {}));
	i.frame(0.3);
	EventFilter f = {};
	assert(s.filtered_events(&f).len == 1);
	assert(s.aim_radius() == 1 && s.physical_pixel_size() == 1);
}

fn void zoom_rotate_and_insets() @test
{
	Input i;
	i.init();
	defer i.free();
	i.raw.has_safe_area_insets = true;
	i.raw.safe_area_insets = { margin_f32::same(10) };
	i.push(event::zoom(2));
	i.push(event::rotate(0.5f));
	i.frame(0.0);
	InputState* s = &i.state;
	assert(s.zoom_delta() == 2 && s.zoom_delta_2d() == (Vec2){ 2, 2 } && s.rotation_delta() == 0.5f);
	assert(s.content_rect().min == (Pos2){ 10, 10 } && s.viewport_rect().max == (Pos2){ 800, 600 });
	assert(s.safe_area_insets().margin.top == 10);
	i.push(event::zoom(2));
	i.raw.modifiers = modifiers::SHIFT;
	i.frame(0.1);
	assert(s.zoom_delta_2d() == (Vec2){ 2, 1 }, "shift: horizontal zoom only");
	i.raw.modifiers = {};
	i.frame(0.2);
	assert(s.zoom_delta() == 1 && s.rotation_delta() == 0);
}

// ---- wheel (Rust: wheel_state.rs tests, run on InputState)

fn Event wheel(TouchPhase phase, Modifiers m, MouseWheelSource source = UNKNOWN)
	=> event::mouse_wheel(POINT, { 0, -5 }, m, phase, source);

fn void modifiers_should_not_stick_when_touch_phase_end_never_arrives() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(wheel(START, modifiers::COMMAND));
	i.push(wheel(MOVE, modifiers::COMMAND));
	i.frame(0.0);
	assert(i.state.smooth_scroll_delta == (Vec2){}, "ctrl+scroll should not scroll");
	assert(i.state.zoom_delta() != 1, "ctrl+scroll should zoom");
	// Let go of ctrl, and scroll again a while later, with no frame in-between:
	i.push(wheel(MOVE, {}));
	i.frame(1.0);
	assert(i.state.zoom_delta() == 1, "scrolling without ctrl should not zoom");
	assert(i.state.smooth_scroll_delta == (Vec2){ 0, -5 }, "scrolling without ctrl should scroll");
}

fn void scroll_action_should_end_when_touch_phase_end_never_arrives() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(wheel(START, {}));
	i.push(wheel(MOVE, {}));
	i.frame(0.0);
	assert(i.state.is_scrolling() && i.state.scroll_source()!! == UNKNOWN, "we just scrolled");
	i.frame(1.0);
	assert(!i.state.is_scrolling(), "no scroll events for a second: the scroll action is over");
	assert(i.state.time_since_last_scroll() == 1);
}

fn void modifiers_should_stick_until_touch_phase_end() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(wheel(START, modifiers::SHIFT));
	i.push(wheel(MOVE, modifiers::SHIFT));
	i.frame(0.0);
	assert(i.state.smooth_scroll_delta == (Vec2){ -5, 0 }, "shift+scroll should scroll horizontally");
	i.push(wheel(MOVE, {}));
	i.frame(0.05);
	assert(i.state.smooth_scroll_delta == (Vec2){ -5, 0 }, "should still scroll horizontally");
	assert(i.state.is_scrolling());
	i.push(wheel(END, {}));
	i.frame(0.1);
	assert(!i.state.is_scrolling(), "the scroll action ended");
	i.push(wheel(START, {}));
	i.push(wheel(MOVE, {}));
	i.frame(0.2);
	assert(i.state.smooth_scroll_delta == (Vec2){ 0, -5 }, "a new scroll action without shift is vertical");
}

fn void resting_fingers_keep_the_scroll_action_alive() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(wheel(START, {}, TRACKPAD));
	i.push(wheel(MOVE, {}, TRACKPAD));
	i.frame(0.0);
	i.frame(0.5);
	assert(i.state.is_scrolling(), "fingers are resting on the trackpad");
	i.frame(1.5);
	assert(!i.state.is_scrolling(), "but we give up eventually");
	i.push(wheel(START, {}));
	i.frame(2.0);
	i.frame(2.5);
	assert(!i.state.is_scrolling());
}

fn void line_wheel_is_smoothed() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(event::mouse_wheel(LINE, { 0, -1 }, {}));
	i.frame(0.0);
	float first = i.state.smooth_scroll_delta.y;
	assert(first < 0 && first > -40 && i.state.unprocessed_scroll_delta.y < 0 && i.state.wants_repaint());
	float total = first;
	for (int k = 1; k < 60; k++)
	{
		i.frame(k / 60.0);
		total += i.state.smooth_scroll_delta.y;
	}
	assert(math::abs(total + 40) < 0.01f, "all %f", total);
}

// ---- touch

fn void multi_touch_pinch() @test
{
	Input i;
	i.init();
	defer i.free();
	i.push(event::pointer_moved({ 100, 100 }));
	i.frame(0.0);
	assert(!i.state.has_touch_screen() && @catch(i.state.multi_touch()));
	i.push(event::touch(7, 1, START, { 90, 100 }));
	i.push(event::touch_with_force(7, 2, START, { 110, 100 }, 0.5f));
	i.frame(0.1);
	InputState* s = &i.state;
	assert(s.has_touch_screen() && s.any_touches());
	MultiTouchInfo info = s.multi_touch()!!;
	assert(info.num_touches == 2 && info.zoom_delta == 1 && info.start_pos == (Pos2){ 100, 100 } && info.force == 0.25f);
	// spread the fingers horizontally: a horizontal pinch
	i.push(event::touch(7, 1, MOVE, { 80, 100 }));
	i.push(event::touch(7, 2, MOVE, { 120, 100 }));
	i.frame(0.2);
	info = s.multi_touch()!!;
	assert(math::abs(info.zoom_delta - 2) < 1e-4 && math::abs(s.zoom_delta() - 2) < 1e-4);
	assert(info.zoom_delta_2d.y == 1 && math::abs(s.zoom_delta_2d().x - 2) < 1e-4);
	assert(s.translation_delta() == (Vec2){} && s.rotation_delta() == 0);
	// move both: a pan
	i.push(event::touch(7, 1, MOVE, { 90, 110 }));
	i.push(event::touch(7, 2, MOVE, { 130, 110 }));
	i.frame(0.3);
	assert(s.translation_delta() == (Vec2){ 10, 10 });
	// rotate around the center by 90 degrees
	i.push(event::touch(7, 1, MOVE, { 110, 90 }));
	i.push(event::touch(7, 2, MOVE, { 110, 130 }));
	i.frame(0.4);
	assert(math::abs(math::abs(s.rotation_delta()) - (float)math::PI / 2) < 1e-4, "%f", s.rotation_delta());
	i.push(event::touch(7, 1, END, { 110, 90 }));
	i.frame(0.5);
	assert(@catch(s.multi_touch()) && s.any_touches());
	i.push(event::touch(7, 2, CANCEL, { 110, 90 }));
	i.frame(0.6);
	assert(!s.any_touches() && s.has_touch_screen());
}
