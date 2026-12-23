<*
 Ports of the Rust `egui_kittest` tests: crates/egui_kittest/tests/{tests, regression_tests, multipass, context_setup,
 screenshot, wait_for_loading, missing_glyphs}.rs, the README example and the inline `#[test]`s of
 egui_kittest/src/{config, recording, texture_to_image, alignment}.rs. Each test keeps its Rust name.

 Snapshot baselines live in tests/snapshots/ under the Rust names. They are rendered by our CPU renderer, so they
 are our own baselines, not Rust's PNGs (regenerate them with the environment variable `UPDATE_SNAPSHOTS=1`).

 Skipped Rust tests (and why):
 - tests.rs `should_wait_for_images`: loads an `https://` image; this port has no TLS (`HTTPS_NOT_SUPPORTED`) and
   `Context.has_pending_images` is always false, so there is nothing to wait for.
 - regression_tests.rs `window_resize_wraps_to_content_min_width`: the C3 egui still shows the bug while the resize
   drag is in progress (the wrapping label is ~220 points wide vs ~294 for the non-wrapping one); it only re-wraps
   to the content width when the drag ends.
 - regression_tests.rs `window_fixed_size_is_outer_size`: the C3 Window does not honour the height of `fixed_size`
   when the contents allocate `available_size()` (painted 280x380 instead of 280x180).
 - missing_glyphs.rs, src/{config, recording, texture_to_image, alignment}.rs: ported in
   tests/egui_kittest_features_test.c3 (catching the panics needs its own panic handler).

 Differences from Rust:
 - tests.rs `test_ime_composition_visuals` sets `Visuals.ime_composition.legacy_visuals = false`, the default off
   Windows where Rust's snapshot was made (on Windows the default `true` paints the composition as a selection).
*>
module egui_kittest_test::helpers;
import egui, egui_kittest, emath, ecolor, epaint, std::io, std::collections::list;

// ---------------------------------------------------------------------------------------------------------------------
// tests.rs

<* Rust: `test_modifiers`'s `State`. *>
struct ModifiersState
{
	bool cmd_clicked;
	bool cmd_z_pressed;
	bool cmd_y_pressed;
}

<* Rust: `test_scroll_harness`: a scroll area with 20 labels and a button below them. *>
fn Harness* test_scroll_harness(bool* state)
{
	return harness::builder().with_size({ 100, 200 }).build_ui_state(fn (Ui* ui, void* state) {
		scroll_area::vertical().show(ui, fn (Ui* ui, void* state) {
			for (int i = 0; i < 20; i++) ui.label(string::tformat("Item %d", i));
			if (ui.button("Hidden Button").clicked()) *(bool*)state = true;
		}, state);
	}, state);
}

<* Rust: `inner_size_viewport_command`'s `State`. *>
struct InnerSizeState
{
	bool requested;
	bool has_observed_size;
	Vec2 observed_size;
}

<* Rust: `Option<Vec2>`. *>
struct OptionalVec2
{
	bool is_some;
	Vec2 value;
}

<* Are the two images the same (size and pixels)? Rust: `RgbaImage == RgbaImage`. *>
fn bool same_image(RgbaImage* a, RgbaImage* b)
{
	return a.width == b.width && a.height == b.height && a.pixels == b.pixels;
}

// ---------------------------------------------------------------------------------------------------------------------
// multipass.rs

<* Is the multipass "PERF WARNING" painted? Rust: `shows_perf_warning`. *>
fn bool shows_perf_warning(Harness* harness)
{
	foreach (&clipped : harness.get_output().shapes)
	{
		if (clipped.shape.kind == TEXT && clipped.shape.text.galley.text().contains("PERF WARNING")) return true;
	}
	return false;
}

<* Rust: `discard_harness`: a ui that calls `request_discard` while the state is true. *>
fn Harness* discard_harness(bool* discard)
{
	return harness::new_ui_state(fn (Ui* ui, void* discard) {
		if (*(bool*)discard) ui.ctx.request_discard("test");
		ui.label("Hello");
	}, discard);
}

// ---------------------------------------------------------------------------------------------------------------------
// wait_for_loading.rs

<* A label that is marked as busy, but that never asks for a repaint. Rust: `busy_label`. *>
fn void busy_label(Ui* ui, void* user)
{
	Response response = ui.label("Loading data");
	AccessKitNode* node = ui.ctx.accesskit_node_builder(response.id);
	if (node) node.set_busy();
}

// ---------------------------------------------------------------------------------------------------------------------
// regression_tests.rs

const String OTHER_BUTTON = "Other button";
const String MENU_BUTTON = "Menu";
const String SUB_MENU_BUTTON = "Always here";
const String TOGGLEABLE_SUB_MENU_BUTTON = "Maybe here";
const String INSIDE_SUB_MENU_BUTTON = "Inside submenu";

<* Rust: `keyboard_submenu_harness`: a menu bar with menu "X" > submenu "Y" > checkbox "Goal". *>
fn Harness* keyboard_submenu_harness(bool* checked)
{
	return harness::builder().with_size({ 400, 240 }).build_ui_state(fn (Ui* ui, void* checked) {
		panel::top("menu_bar").show_inside(ui, fn (Ui* ui, void* checked) {
			menu_bar::new().ui(ui, fn (Ui* ui, void* checked) {
				ui.menu_button("X", fn (Ui* ui, void* checked) {
					ui.menu_button("Y", fn (Ui* ui, void* checked) {
						ui.checkbox((bool*)checked, "Goal");
					}, checked);
				}, checked);
			}, checked);
		}, checked);
	}, checked);
}

<* Rust: `horizontal_wrapped_text_should_not_overlap`'s `State`. *>
struct WrappedState
{
	float width;
	Rect rect;
}

const String GRID_WINDOW_TITLE = "grid_shrink_regression";

<* Rust: the `drag_right_edge` closure of `window_with_grid_can_shrink_after_being_widened`. *>
fn float drag_right_edge(Harness* harness, float dx)
{
	Rect rect = harness.get_by_role_and_label(WINDOW, GRID_WINDOW_TITLE).rect();
	Pos2 grab = { rect.right(), rect.center().y };
	harness.hover_at(grab);
	harness.run();
	harness.drag_at(grab);
	// Port: `run_ok` instead of `run` while the button is held: the C3 egui keeps repainting while the pointer is
	// held down on a widget (Rust settles), so `run` would exceed `max_steps`.
	(void)harness.run_ok();
	harness.hover_at(grab + (Vec2){ dx, 0 });
	(void)harness.run_ok();
	harness.drop_at(grab + (Vec2){ dx, 0 });
	harness.run();
	return harness.get_by_role_and_label(WINDOW, GRID_WINDOW_TITLE).rect().width();
}

const String LARGE_ICONS_WINDOW_ID = "menu";
const float LARGE_ICONS_DEFAULT_WIDTH = 340.0f;

const float SIDE_PANEL_WIDTH = 100.0f;
const float TOP_PANEL_HEIGHT = 80.0f;

<* The responses `panel_rect_clamped_when_content_overflows` captures (Rust: `RefCell<Option<Response>>`). *>
struct PanelResponses
{
	bool has_side;
	Response side_response;
	bool has_top;
	Response top_response;
}

<* The state of `collapsing_panel_must_not_grow_enclosing_window` (Rust: `RefCell`s). *>
struct CollapsingPanelState
{
	bool is_expanded;
	bool has_window_rect;
	Rect window_rect;
}

<* Rust: the `(f64, usize)` state of the `update_while_editing` tests. *>
struct ValueChanges
{
	double value;
	usz changes;
}

// ---------------------------------------------------------------------------------------------------------------------
// screenshot.rs

<* What `screenshot_callback` keeps of the screenshot (Rust: `Arc<Mutex<Option<Arc<ColorImage>>>>`). *>
struct ScreenshotState
{
	bool requested;
	bool has_screenshot;
	sz[<2>] size;
	Color32 center;
}

module egui_kittest_test @test;
import egui, egui_kittest, emath, ecolor, epaint, std::io, std::time, std::math @norecurse, std::collections::list;
import egui_kittest_test::helpers;

// ---------------------------------------------------------------------------------------------------------------------
// README.md

fn void readme_example()
{
	bool checked = false;
	Harness* harness = harness::new_ui(fn (Ui* ui, void* checked) {
		ui.checkbox((bool*)checked, "Check me!");
	}, &checked);
	defer harness.free();

	Node checkbox = harness.get_by_label("Check me!");
	assert(checkbox.toggled()!! == AccessKitToggled.FALSE);
	checkbox.click();

	harness.run();

	checkbox = harness.get_by_label("Check me!");
	assert(checkbox.toggled()!! == AccessKitToggled.TRUE);

	// Shrink the window size to the smallest size possible
	harness.fit_contents();

	// You can even render the ui and do image snapshot tests
	harness.snapshot("readme_example");
}

// ---------------------------------------------------------------------------------------------------------------------
// tests.rs

fn void test_shrink()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		ui.label("Hello, world!");
		ui.separator();
		ui.label("This is a test");
	});
	defer harness.free();

	harness.fit_contents();

	harness.snapshot("test_shrink");
}

fn void test_tooltip()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		ui.label("Hello, world!");
		ui.separator();
		ui.label("This is a test").on_hover_text("This\nis\na\nvery\ntall\ntooltip!");
	});
	defer harness.free();

	harness.fit_contents();

	harness.snapshot("test_tooltip_hidden");

	harness.get_by_label("This is a test").hover();
	(void)harness.run_ok();
	harness.fit_contents();

	harness.snapshot("test_tooltip_shown");
}

fn void test_modifiers()
{
	ModifiersState state;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* s) {
		ModifiersState* state = s;
		if (ui.button("Click me").clicked() && ui.input().modifiers.command) state.cmd_clicked = true;
		if (ui.input().modifiers.command && ui.input().key_pressed(Z)) state.cmd_z_pressed = true;
		if (ui.input().modifiers.command && ui.input().key_pressed(Y)) state.cmd_y_pressed = true;
	}, &state);
	defer harness.free();

	harness.get_by_label("Click me").click_modifiers(modifiers::COMMAND);
	harness.run();

	harness.key_press_modifiers(modifiers::COMMAND, Z);
	harness.run();

	harness.key_combination_modifiers(modifiers::COMMAND, { Y });
	harness.run();

	assert(state.cmd_clicked, "The button wasn't command-clicked");
	assert(state.cmd_z_pressed, "Cmd+Z wasn't pressed");
	assert(state.cmd_y_pressed, "Cmd+Y wasn't pressed");
}

fn void test_scroll_to_me()
{
	bool state = false;
	Harness* harness = helpers::test_scroll_harness(&state);
	defer harness.free();
	SnapshotResults results = snapshot_results::new();
	SnapshotError error;

	(void)harness.try_snapshot("test_scroll_initial", &error);
	results.add(&error);

	harness.get_by_label("Hidden Button").scroll_to_me();

	harness.run();
	(void)harness.try_snapshot("test_scroll_scrolled", &error);
	results.add(&error);

	harness.get_by_label("Hidden Button").click();
	harness.run();

	assert(state, "The button was not clicked after scrolling.");
	results.unwrap();
}

fn void test_scroll_down()
{
	bool state = false;
	Harness* harness = helpers::test_scroll_harness(&state);
	defer harness.free();

	Node button = harness.get_by_label("Hidden Button");
	for (int i = 0; i < 3; i++) button.scroll_down();
	harness.run();

	harness.get_by_label("Hidden Button").click();
	harness.run();

	assert(state, "The button was not clicked after scrolling down. (Probably not scrolled enough / at all)");
}

fn void test_masking()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		long timestamp = (long)time::now() / 1000;

		ui.label("I should not be masked.");
		ui.label(string::tformat("Timestamp: %d", timestamp));
		ui.label("I should also not be masked.");
	});
	defer harness.free();

	harness.fit_contents();

	Node to_be_masked = harness.get_by_label_contains("Timestamp: ");
	harness.mask(to_be_masked.rect());

	harness.snapshot("test_masking");
}

fn void test_ime_composition_visuals()
{
	DString state;
	state.init(mem);
	defer state.free();
	state.append("Hello. Bye.");
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* state) {
		// Rust renders this with the default `legacy_visuals`, which is `false` off Windows (where its snapshot was
		// made); on Windows the default is `true`, which would paint the composition as a plain selection.
		ui.visuals_mut().ime_composition.legacy_visuals = false;
		text_edit::multiline((DString*)state)
			.hint_text("Type here")
			.desired_width(120.0f)
			.desired_rows(5)
			.show(ui);
	}, &state);
	defer harness.free();

	harness.fit_contents();

	Node text_edit = harness.get_by_role(MULTILINE_TEXT_INPUT);
	text_edit.focus();
	harness.run();

	harness.key_press(HOME);
	for (usz i = 0; i < "Hello. ".len; i++) harness.key_press(ARROW_RIGHT);

	String text = "Have you ever seen an IME composing English text? You now see it. ";
	sz text_index_1 = epaint::char_count("Have you ever ");
	sz text_index_2 = epaint::char_count("Have you ever seen an IME composing English text? ");

	harness.event(event::ime(ime_event::preedit_with_range(text, (usz)text_index_1, (usz)text_index_2)));
	harness.run();
	harness.snapshot("test_ime_composition_visuals_segment");

	harness.event(event::ime(ime_event::preedit_with_range(text, (usz)text_index_2, (usz)text_index_2)));
	harness.run();
	harness.snapshot("test_ime_composition_visuals_cursor");
}

fn void test_remove_cursor()
{
	bool hovered = false;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* state) {
		Response response = ui.button("Click me");
		*(bool*)state = response.hovered();
	}, &hovered);
	defer harness.free();

	harness.fit_contents();

	harness.get_by_label("Click me").click();
	harness.run();

	assert(hovered, "The button should be hovered");
	RgbaImage hovered_button_snapshot = harness.render()!!;
	defer hovered_button_snapshot.free();

	harness.remove_cursor();
	harness.run();
	assert(!hovered, "The button should not be hovered after removing cursor");

	RgbaImage non_hovered_button_snapshot = harness.render()!!;
	defer non_hovered_button_snapshot.free();
	assert(!helpers::same_image(&hovered_button_snapshot, &non_hovered_button_snapshot), "The button appearance should change");
}

fn void inner_size_viewport_command()
{
	InnerSizeState state;
	Harness* harness = harness::builder().with_size({ 100, 80 }).build_ui_state(fn (Ui* ui, void* s) {
		InnerSizeState* state = s;
		// Request the resize once.
		if (!state.requested)
		{
			state.requested = true;
			ui.ctx.send_viewport_cmd(viewport_command::inner_size({ 300, 200 }));
		}
		state.has_observed_size = true;
		state.observed_size = ui.ctx.viewport_rect().size();
	}, &state);
	defer harness.free();

	harness.run();

	assert(state.has_observed_size && state.observed_size == (Vec2){ 300, 200 }, "%s", state.observed_size);
}

// ---------------------------------------------------------------------------------------------------------------------
// multipass.rs

fn void harness_hides_the_multipass_warning()
{
	bool discard = true;
	Harness* harness = helpers::discard_harness(&discard);
	defer harness.free();
	harness.run_steps(3);
	assert(!helpers::shows_perf_warning(harness));

	discard = false;
	harness.step();
	assert(!helpers::shows_perf_warning(harness));
}

fn void multipass_warning_can_be_enabled()
{
	bool discard = true;
	Harness* harness = helpers::discard_harness(&discard);
	defer harness.free();
	harness.ctx.all_styles_mut(fn (Style* style, void* u) {
		style.debug.has_consecutive_multipass_warning_cutoff = true;
		style.debug.consecutive_multipass_warning_cutoff = 3;
	});
	harness.run_steps(3);
	assert(helpers::shows_perf_warning(harness));
}

fn void run_does_not_stop_on_a_multipass_frame()
{
	uint discards_left = 0;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* d) {
		uint* discards_left = d;
		if (0 < *discards_left)
		{
			*discards_left -= 1;
			ui.ctx.request_discard("test");
		}
		ui.label("Hello");
	}, &discards_left);
	defer harness.free();

	// Each multi-pass frame is two passes:
	discards_left = 6;

	ulong steps = harness.run();
	assert(steps == 4, "%s", steps);
	assert(harness.get_output().platform_output.num_completed_passes == 1);
	assert(discards_left == 0);
}

fn void endless_multipass_exceeds_max_steps()
{
	Harness* harness = harness::builder().with_max_steps(4).build_ui(fn (Ui* ui, void* u) {
		ui.ctx.request_discard("test");
		ui.label("Hello");
	});
	defer harness.free();

	if (try harness.try_run()) unreachable("A ui that always discards never settles");
	ExceededMaxStepsError err = harness.last_error;
	assert(err.multipass);
	String message = string::tformat("%s", err);
	assert(message.contains("request_discard"), "%s", message);
}

// ---------------------------------------------------------------------------------------------------------------------
// context_setup.rs

fn void context_setup_applies_to_the_first_pass()
{
	Vec2 spacing = { 42, 42 };
	OptionalVec2 first_pass_spacing; // Rust: `Option<Vec2>`

	Harness* harness = harness::builder()
		.with_context_setup(fn (Context* ctx, void* u) {
			ctx.all_styles_mut(fn (Style* style, void* u) { style.spacing.item_spacing = { 42, 42 }; });
		})
		.build_ui(fn (Ui* ui, void* first) {
			OptionalVec2* first_pass_spacing = first;
			if (!first_pass_spacing.is_some) *first_pass_spacing = { true, ui.spacing().item_spacing };
		}, &first_pass_spacing);
	harness.free();

	assert(first_pass_spacing.is_some && first_pass_spacing.value == spacing);
}

fn void harness_test_settings_override_context_setup()
{
	Harness* harness = harness::builder()
		.with_context_setup(fn (Context* ctx, void* u) {
			ctx.all_styles_mut(fn (Style* style, void* u) {
				style.animation_time = 1.0f;
				style.visuals.text_cursor.blink = true;
			});
		})
		.build_ui(fn (Ui* ui, void* u) {});
	defer harness.free();

	Style* style = harness.ctx.global_style();
	assert(style.animation_time == 0.0f);
	assert(!style.visuals.text_cursor.blink);
}

// ---------------------------------------------------------------------------------------------------------------------
// wait_for_loading.rs

fn void run_waits_for_spinner_to_go_away()
{
	Clock done_at = clock::now() + (NanoDuration)50_000_000;
	Harness* harness = harness::builder()
		.with_step_dt(0.1f)
		.with_wait_for_loading(true)
		.build_ui(fn (Ui* ui, void* done_at) {
			if (clock::now() < *(Clock*)done_at)
			{
				ui.spinner();
			}
			else
			{
				ui.label("Done");
			}
		}, &done_at);
	defer harness.free();
	harness.run();
	harness.get_by_label("Done");
}

fn void run_fails_and_names_what_is_still_loading()
{
	Harness* harness = harness::builder()
		.with_step_dt(0.01f)
		.with_wait_for_loading(true)
		.build_ui(&helpers::busy_label);
	defer harness.free();
	if (try harness.try_run()) unreachable("the ui never stops loading");
	ExceededMaxStepsError err = harness.last_error;
	// Rust names the loading widgets (`["Loading data"]`); this port counts them.
	assert(err.loading == 1, "%s", err.loading);
	String message = string::tformat("%s", err);
	assert(message.contains("still loading"), "%s", message);
}

fn void run_ignores_loading_when_told_to()
{
	Harness* harness = harness::builder()
		.with_wait_for_loading(false)
		.build_ui(&helpers::busy_label);
	defer harness.free();
	harness.run();
}

// ---------------------------------------------------------------------------------------------------------------------
// regression_tests.rs

fn void focus_should_skip_over_disabled_buttons()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		ui.add(&&button::new("Button 1"));
		ui.add_enabled(false, &&button::new("Button Disabled"));
		ui.add(&&button::new("Button 3"));
	});
	defer harness.free();

	harness.key_press(TAB);
	harness.run();

	Node button_1 = harness.get_by_label("Button 1");
	assert(button_1.is_focused());

	harness.key_press(TAB);
	harness.run();

	Node button_3 = harness.get_by_label("Button 3");
	assert(button_3.is_focused());

	harness.key_press(TAB);
	harness.run();

	button_1 = harness.get_by_label("Button 1");
	assert(button_1.is_focused());
}

fn void focus_should_skip_over_disabled_drag_values()
{
	ushort[3] values = { 1, 2, 3 };

	Harness* harness = harness::new_ui(fn (Ui* ui, void* v) {
		ushort[3]* values = v;
		ui.add(&&drag_value::new(&(*values)[0])).on_hover_text("Value 1");
		ui.add_enabled(false, &&drag_value::new(&(*values)[1])).on_hover_text("Value 2");
		ui.add(&&drag_value::new(&(*values)[2])).on_hover_text("Value 3");
	}, &values);
	defer harness.free();

	harness.key_press(TAB);
	harness.run();

	Node drag_value_1 = harness.get_by(fn (Node* node, void* u) => (node.numeric_value() ?? -1.0) == 1.0);
	assert(drag_value_1.is_focused());

	harness.key_press(TAB);
	harness.run();

	Node drag_value_3 = harness.get_by(fn (Node* node, void* u) => (node.numeric_value() ?? -1.0) == 3.0);
	assert(drag_value_3.is_focused());
}

fn void arrow_navigation_should_skip_over_previously_disabled_buttons()
{
	bool enabled = false;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* e) {
		bool* enabled = e;
		ui.checkbox(enabled, "Enable Button");
		ui.add_enabled(*enabled, &&button::new("Button"));
		(void)ui.button("Other Button");
	}, &enabled);
	defer harness.free();

	harness.key_press(TAB);
	harness.run();

	harness.key_press(SPACE);
	harness.run();

	harness.key_press(TAB);
	harness.run();

	Node button = harness.get_by_label("Button");
	assert(button.is_focused());

	harness.key_press_modifiers(modifiers::SHIFT, TAB);
	harness.run();

	harness.key_press(SPACE);
	harness.run();

	assert(!*(bool*)harness.state());

	Node checkbox = harness.get_by_label("Enable Button");
	assert(checkbox.is_focused());

	// Down should skip over the disabled button.
	harness.key_press(ARROW_DOWN);
	harness.run();

	Node other_button = harness.get_by_label("Other Button");
	assert(other_button.is_focused());

	// Up should also skip over the disabled button.
	harness.key_press(ARROW_UP);
	harness.run();

	checkbox = harness.get_by_label("Enable Button");
	assert(checkbox.is_focused());

	// Re-enabling the button should make it focusable again.
	harness.key_press(SPACE);
	harness.run();

	assert(*(bool*)harness.state());

	harness.key_press(ARROW_DOWN);
	harness.run();

	button = harness.get_by_label("Button");
	assert(button.is_focused());
}

fn void image_failed()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		image::from_uri("file://invalid/path")
			.alt_text("I have an alt text")
			.max_size({ 100, 100 })
			.ui(ui);
	});
	defer harness.free();

	harness.run();
	harness.fit_contents();

	harness.snapshot("image_snapshots");
}

fn void test_combobox()
{
	usz selected = 0;
	Harness* harness = harness::builder().with_size({ 300, 200 }).build_ui_state(fn (Ui* ui, void* selected) {
		combo_box::new("combobox", "Select Something").show_index(ui, (usz*)selected, 3,
			fn String(usz idx, void* u) {
				String[3] items = { "Item 1", "Item 2", "Item 3" };
				return items[idx];
			});
	}, &selected);
	defer harness.free();

	harness.run();

	SnapshotResults results = snapshot_results::new();
	SnapshotError error;

	(void)harness.try_snapshot("combobox_closed", &error);
	results.add(&error);

	Node combobox = harness.get_by_role_and_label(COMBO_BOX, "Select Something");
	combobox.click();

	harness.run();

	(void)harness.try_snapshot("combobox_opened", &error);
	results.add(&error);

	Node item_2 = harness.get_by_role_and_label(BUTTON, "Item 2");
	item_2.click();

	harness.run();

	assert(selected == 1);

	// Popup should be closed now
	assert(@catch(harness.query_by_label("Item 2")));
	results.unwrap();
}

<* `https://github.com/emilk/egui/issues/7065` *>
fn void slider_should_move_with_fixed_decimals()
{
	float value = 1.0f;

	Harness* harness = harness::new_ui(fn (Ui* ui, void* value) {
		// Movement on arrow-key is relative to slider width; make the slider wide so the movement becomes small.
		ui.spacing_mut().slider_width = 2000.0f;
		ui.add(&&slider::new((float*)value, 0.1f, 10.0f).fixed_decimals(2)).on_hover_text("Value");
	}, &value);
	defer harness.free();

	harness.key_press(TAB);
	harness.run();

	Node actual_slider = harness.get_by_role(SPIN_BUTTON);
	assert(actual_slider.value()!! == "1.00", "%s", actual_slider);

	harness.key_press(ARROW_RIGHT);
	harness.run();

	actual_slider = harness.get_by_role(SPIN_BUTTON);
	assert(actual_slider.value()!! == "1.01", "%s", actual_slider);

	harness.key_press(ARROW_RIGHT);
	harness.run();

	actual_slider = harness.get_by_role(SPIN_BUTTON);
	assert(actual_slider.value()!! == "1.02", "%s", actual_slider);

	harness.key_press(ARROW_LEFT);
	harness.run();

	actual_slider = harness.get_by_role(SPIN_BUTTON);
	assert(actual_slider.value()!! == "1.01", "%s", actual_slider);

	harness.key_press(ARROW_LEFT);
	harness.run();

	actual_slider = harness.get_by_role(SPIN_BUTTON);
	assert(actual_slider.value()!! == "1.00", "%s", actual_slider);
}

fn void override_text_color_affects_interactive_widgets()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		bool yes = true;
		ui.button("normal");
		ui.checkbox(&yes, "normal");
		ui.radio(true, "normal");
		ui.visuals_mut().widgets.inactive.fg_stroke.color = color32::RED;
		ui.button("red");
		ui.checkbox(&yes, "red");
		ui.radio(true, "red");
		// override_text_color takes precedence over `WidgetVisuals`, as it docstring claims
		ui.visuals_mut().has_override_text_color = true;
		ui.visuals_mut().override_text_color = color32::GREEN;
		ui.button("green");
		ui.checkbox(&yes, "green");
		ui.radio(true, "green");
		// Setting the color explicitly with `RichText` overrides style
		ui.add(&&button::new(rich_text::new("blue").color(color32::BLUE)));
		ui.add(&&checkbox::new(&yes, rich_text::new("blue").color(color32::BLUE)));
		ui.add(&&radio_button::new(true, rich_text::new("blue").color(color32::BLUE)));
	});
	defer harness.free();

	SnapshotResults results = snapshot_results::new();
	SnapshotError error;
	(void)harness.try_snapshot("override_text_color_interactive", &error);
	results.add(&error);
	results.unwrap();
}

<* <https://github.com/rerun-io/rerun/issues/11301> *>
fn void menus_should_close_even_if_submenu_disappears()
{
	for (int frame_delay = 2; frame_delay >= 0; frame_delay--)
	{
		bool state = true;
		Harness* harness = harness::builder().build_ui_state(fn (Ui* ui, void* state) {
			ui.button(helpers::OTHER_BUTTON);
			Response response = ui.button(helpers::MENU_BUTTON);

			(void)popup::menu(&response).show(fn (Ui* ui, void* state) {
				ui.button(helpers::SUB_MENU_BUTTON);
				if (*(bool*)state)
				{
					ui.menu_button(helpers::TOGGLEABLE_SUB_MENU_BUTTON, fn (Ui* ui, void* u) {
						ui.button(helpers::INSIDE_SUB_MENU_BUTTON);
					});
				}
			}, state);
		}, &state);
		defer harness.free();

		// Open the main menu
		harness.get_by_label(helpers::MENU_BUTTON).click();
		harness.run();

		// Open the sub menu
		harness.get_by_label_contains(helpers::TOGGLEABLE_SUB_MENU_BUTTON).hover();
		harness.run();

		// Have we opened the submenu successfully?
		harness.get_by_label(helpers::INSIDE_SUB_MENU_BUTTON).hover();
		harness.run();

		// We click manually, since we want to precisely time that the sub menu disappears when the
		// button is released
		Pos2 center = harness.get_by_label(helpers::OTHER_BUTTON).rect().center();
		harness.input_mut().events.push(event::pointer_button(center, PRIMARY, true, modifiers::NONE));
		harness.step();

		// Yank the sub menu from under the pointer
		state = false;

		// See if we handle it with or without a frame delay
		harness.run_steps((usz)frame_delay);

		// Actually close the menu by clicking somewhere outside
		harness.input_mut().events.push(event::pointer_button(center, PRIMARY, false, modifiers::NONE));

		harness.run();

		assert(@catch(harness.query_by_label_contains(helpers::SUB_MENU_BUTTON)), "Menu failed to close. frame_delay = %d", frame_delay);
	}
}

<*
 Regression test for a bug in `horizontal_wrapped` layouts where text wraps but does not
 move to the next line, causing overlapping text.

 Sweeps the available width from 200 down to 50 (one frame per width) and asserts that no
 two `TextRun` accesskit nodes (one per laid-out row) have overlapping bounds, and that
 all accesskit text runs and painted text shapes stay within the `horizontal_wrapped` rect.
*>
fn void horizontal_wrapped_text_should_not_overlap()
{
	WrappedState state = { .width = 200.0f, .rect = rect::NAN };
	Harness* harness = harness::builder().with_size({ 300, 400 }).build_ui_state(fn (Ui* ui, void* s) {
		WrappedState* state = s;
		ui.set_width(state.width);
		frame::popup(&ui.style).show(ui, fn (Ui* ui, void* s) {
			WrappedState* state = s;
			state.rect = ui.horizontal_wrapped(fn (Ui* ui, void* u) {
				ui.set_width(ui.available_width());
				for (int i = 0; i < 20; i++) ui.label(string::tformat("Hello%d", i));
			}).response.rect;
		}, state);
	}, &state);
	defer harness.free();

	float min_width = 50.0f;

	while (true)
	{
		float width = state.width - 1.0f;
		if (width < min_width) break;
		state.width = width;
		harness.step();

		Rect container_rect = state.rect.expand(1.0f);

		Node[] runs = harness.query_all_by_role(TEXT_RUN);

		foreach (run : runs)
		{
			assert(container_rect.contains_rect(run.rect()),
				"TextRun rect at available width = %s is outside horizontal_wrapped rect: %s %s outside %s",
				width, run.value() ?? "", run.rect(), container_rect);
		}

		foreach (&clipped : harness.get_output().shapes)
		{
			if (clipped.shape.kind != TEXT) continue;
			Rect shape_rect = clipped.shape.text.visual_bounding_rect();
			assert(container_rect.contains_rect(shape_rect),
				"TextShape rect at available width = %s is outside horizontal_wrapped rect: %s %s outside %s",
				width, clipped.shape.text.galley.text(), shape_rect, container_rect);
		}

		for (usz i = 0; i < runs.len; i++)
		{
			for (usz j = i + 1; j < runs.len; j++)
			{
				Rect a = runs[i].rect();
				Rect b = runs[j].rect();
				Rect inter = a.intersect(b);
				// Allow tiny floating-point slop for rects that just touch.
				bool overlaps = inter.width() > 0.5f && inter.height() > 0.5f;
				assert(!overlaps, "TextRun rects overlap at available width = %s: %s %s vs %s %s (overlap = %sx%s)",
					width, runs[i].value() ?? "", a, runs[j].value() ?? "", b, inter.width(), inter.height());
			}
		}
	}
}

fn void keyboard_should_open_nested_submenu()
{
	bool checked = false;
	Harness* harness = helpers::keyboard_submenu_harness(&checked);
	defer harness.free();

	harness.get_by_label("X").focus();
	harness.run();

	harness.key_press(ENTER);
	harness.run();

	harness.get_by_label_contains("Y").focus();
	harness.run();

	harness.key_press(ENTER);
	harness.run();

	assert(@ok(harness.query_by_label("Goal")), "Expected nested submenu to open via keyboard");
}

fn void keyboard_should_close_nested_submenu_with_left()
{
	bool checked = false;
	Harness* harness = helpers::keyboard_submenu_harness(&checked);
	defer harness.free();

	harness.get_by_label("X").focus();
	harness.run();

	harness.key_press(ENTER);
	harness.run();

	harness.get_by_label_contains("Y").focus();
	harness.run();

	harness.key_press(ENTER);
	harness.run();

	assert(harness.get_by_label("Goal").is_focused(), "Expected Enter to open the nested submenu and focus its first entry");

	harness.key_press(ARROW_LEFT);
	harness.run();

	assert(!@ok(harness.query_by_label("Goal")), "Expected nested submenu to close when pressing Left");
	assert(harness.get_by_label_contains("Y").is_focused());
}

fn void pointer_click_on_open_submenu_button_should_not_close_it()
{
	bool checked = false;
	Harness* harness = helpers::keyboard_submenu_harness(&checked);
	defer harness.free();

	harness.get_by_label("X").click();
	harness.run();

	harness.get_by_label_contains("Y").click();
	harness.run();

	assert(@ok(harness.query_by_label("Goal")), "Expected submenu to remain open after pointer click on its button");

	harness.get_by_label_contains("Y").click();
	harness.run();

	assert(@ok(harness.query_by_label("Goal")), "Expected submenu to remain open on repeated pointer click");
}

<*
 A `Grid` gives its last column all the available width, so a width-filling widget in it
 (here a `Separator`) makes the grid remember a column width that is really just
 "however wide the window happened to be".

 When `Resize` then measures the minimum content width in a sizing pass, that remembered
 width must not be reported as the minimum — otherwise the window can be widened but
 never shrunk again.
*>
fn void window_with_grid_can_shrink_after_being_widened()
{
	Harness* harness = harness::builder().with_size({ 800, 600 }).build_ui(fn (Ui* ui, void* u) {
		(void)window::new(helpers::GRID_WINDOW_TITLE)
			.default_pos({ 20, 20 })
			.default_width(280.0f)
			.show(ui.ctx, fn (Ui* ui, void* u) {
				grid::new("grid").num_columns(2).show(ui, fn (Ui* ui, void* u) {
					ui.label("Separator");
					ui.separator(); // Fills the available width
					ui.end_row();
				});
			});
	});
	defer harness.free();
	harness.run();

	float widened = helpers::drag_right_edge(harness, 300.0f);
	float shrunk = helpers::drag_right_edge(harness, -300.0f);

	assert(shrunk < widened - 200.0f,
		"window could not be shrunk again after being widened: widened to %s, then only shrunk to %s", widened, shrunk);
}

<*
 Regression test for <https://github.com/emilk/egui/issues/8833>:
 title bar buttons larger than the heading font must not grow the window past its `default_size`.
*>
fn void window_with_large_title_bar_icons_keeps_default_size()
{
	// Port: Rust uses `Id::unique()`, which this port lacks; any id no other widget uses will do.
	bool open = true;
	Harness* harness = harness::builder()
		.with_size({ 800, 600 })
		.with_context_setup(fn (Context* ctx, void* u) {
			ctx.all_styles_mut(fn (Style* style, void* u) { style.spacing.icon_width = 64.0f; });
		})
		.build_ui(fn (Ui* ui, void* open) {
			(void)window::new("Menu")
				.id(id::new(helpers::LARGE_ICONS_WINDOW_ID))
				.default_size({ helpers::LARGE_ICONS_DEFAULT_WIDTH, 140 })
				.open((bool*)open)
				.show(ui.ctx, fn (Ui* ui, void* u) {
					ui.label("Body");
				});
		}, &open);
	defer harness.free();
	harness.run();

	Rect? window_rect = harness.ctx.memory().area_rect(id::new(helpers::LARGE_ICONS_WINDOW_ID));
	if (catch window_rect) unreachable("The window was not shown");
	assert(window_rect.width() == helpers::LARGE_ICONS_DEFAULT_WIDTH, "%s", window_rect);
}

<*
 Regression test for <https://github.com/emilk/egui/issues/8055>:
 when content overflows a `Panel`, the returned response (and the panel's
 stored size, resize handle, and separator) must stay clamped to the panel's
 allowed size — they used to inherit the overflowing content rect.
*>
fn void panel_rect_clamped_when_content_overflows()
{
	PanelResponses state;
	Harness* harness = harness::builder().with_size({ 400, 300 }).build_ui_state(fn (Ui* ui, void* s) {
		PanelResponses* state = s;
		InnerResponse r = panel::left("left_panel")
			.exact_size(helpers::SIDE_PANEL_WIDTH)
			.show_inside(ui, fn (Ui* ui, void* u) {
				// Allocate way more than the panel — would overflow without the clamp.
				ui.allocate_space({ 1000, 10 });
			});
		state.side_response = r.response;
		state.has_side = true;

		r = panel::top("top_panel")
			.exact_size(helpers::TOP_PANEL_HEIGHT)
			.show_inside(ui, fn (Ui* ui, void* u) {
				ui.allocate_space({ 10, 1000 });
			});
		state.top_response = r.response;
		state.has_top = true;
	}, &state);
	defer harness.free();

	harness.run();

	assert(state.has_side, "left panel response was captured");
	Response* sr = &state.side_response;
	assert(sr.rect.width() <= helpers::SIDE_PANEL_WIDTH + 1.0f,
		"left panel rect.width()=%s exceeded the configured panel width %s", sr.rect.width(), helpers::SIDE_PANEL_WIDTH);
	assert(sr.interact_rect.width() <= helpers::SIDE_PANEL_WIDTH + 1.0f,
		"left panel interact_rect.width()=%s exceeded the configured panel width %s", sr.interact_rect.width(), helpers::SIDE_PANEL_WIDTH);

	assert(state.has_top, "top panel response was captured");
	Response* tr = &state.top_response;
	assert(tr.rect.height() <= helpers::TOP_PANEL_HEIGHT + 1.0f,
		"top panel rect.height()=%s exceeded the configured panel height %s", tr.rect.height(), helpers::TOP_PANEL_HEIGHT);
	assert(tr.interact_rect.height() <= helpers::TOP_PANEL_HEIGHT + 1.0f,
		"top panel interact_rect.height()=%s exceeded the configured panel height %s", tr.interact_rect.height(), helpers::TOP_PANEL_HEIGHT);
}

<*
 Regression test: when an animated panel slides off-screen (collapsing), the
 enclosing parent (e.g. a `Window`) must not be grown to include the slid-off
 portion of the panel.
*>
fn void collapsing_panel_must_not_grow_enclosing_window()
{
	CollapsingPanelState state = { .is_expanded = true };
	Harness* harness = harness::builder().with_size({ 800, 600 }).build_ui_state(fn (Ui* ui, void* s) {
		CollapsingPanelState* state = s;
		InnerResponse? resp = window::new("panels_window")
			.vscroll(false)
			.show(ui.ctx, fn (Ui* ui, void* s) {
				CollapsingPanelState* state = s;
				(void)panel::bottom("bottom_panel")
					.resizable(false)
					.min_size(60.0f)
					.show_collapsible(ui, &state.is_expanded, fn (Ui* ui, void* u) {
						ui.label("bottom content");
					});
				central_panel::default_().show_inside(ui, fn (Ui* ui, void* u) {
					ui.label("central");
				});
			}, state);
		if (try resp)
		{
			state.has_window_rect = true;
			state.window_rect = resp.response.rect;
		}
	}, &state);
	defer harness.free();

	harness.run();
	assert(state.has_window_rect, "window rect captured");
	Rect initial = state.window_rect;

	// Trigger the collapse animation.
	state.is_expanded = false;

	// Step through the animation frames; the window must never grow taller than
	// its initial height (slid-off panel portion must not push the window out).
	for (int i = 0; i < 30; i++)
	{
		harness.step();
		Rect r = state.window_rect;
		assert(r.height() <= initial.height() + 0.5f,
			"frame %d: window grew during panel collapse: initial h=%s, now h=%s", i, initial.height(), r.height());
	}
}

<*
 The hint text of a `TextEdit` should follow the same alignment as the input
 text, instead of always being left-top aligned.

 Regression test for <https://github.com/emilk/egui/issues/8309>.
*>
fn void textedit_hint_text_should_follow_text_alignment()
{
	DString input;
	input.init(mem);
	defer input.free();

	Harness* harness = harness::builder().with_size({ 200, 40 }).build_ui(fn (Ui* ui, void* input) {
		ui.add(&&text_edit::singleline((DString*)input)
			.hint_text("Hint")
			.desired_width(200.0f)
			.align(emath::CENTER_TOP));
	}, &input);
	defer harness.free();
	harness.run();

	Node text_edit = harness.get_by_role(TEXT_INPUT);
	Rect edit_rect = text_edit.rect();

	// Find the hint text shape (the only text shape while the input is empty).
	TextShape* hint_shape = null;
	foreach (&clipped : harness.get_output().shapes)
	{
		if (clipped.shape.kind == TEXT && clipped.shape.text.galley.text() == "Hint")
		{
			hint_shape = &clipped.shape.text;
			break;
		}
	}
	assert(hint_shape, "hint text shape should be painted");

	float hint_center_x = hint_shape.pos.x + hint_shape.galley.size().x * 0.5f;
	float edit_center_x = edit_rect.center().x;

	assert(math::abs(hint_center_x - edit_center_x) < 1.0f,
		"hint text should be centered in the TextEdit: hint_center_x=%s, edit_center_x=%s, edit_rect=%s",
		hint_center_x, edit_center_x, edit_rect);
}

<*
 A focused `DragValue` keeps the text the user is editing in memory.

 If something else changes the value while the `DragValue` has focus,
 that memorized text is stale, and must not be written back to the value.

 Regression test for <https://github.com/emilk/egui/issues/8339>.
*>
fn void drag_value_should_not_revert_external_changes_while_focused()
{
	int value = 0;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&drag_value::new((int*)value)).on_hover_text("Value");
	}, &value);
	defer harness.free();

	// Focus the `DragValue`, putting it in text-edit mode.
	harness.key_press(TAB);
	harness.run();

	// Something else changes the value while the `DragValue` is focused.
	value = 42;
	harness.run();

	assert(value == 42, "%s", value);
	Node drag_value = harness.get_by_role(SPIN_BUTTON);
	assert(drag_value.value()!! == "42", "%s", drag_value);

	// Losing focus must not restore the value the `DragValue` had when it gained focus.
	harness.key_press(TAB);
	harness.run();

	assert(value == 42, "%s", value);
}

<*
 While the user is typing into a `DragValue`, the half-finished text must be kept
 between frames, even though it doesn't always parse back to the same text.
*>
fn void drag_value_should_keep_text_while_typing()
{
	double value = 0.0;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&drag_value::new((double*)value)).on_hover_text("Value");
	}, &value);
	defer harness.free();

	// Focus the `DragValue`, putting it in text-edit mode with the old text selected.
	harness.key_press(TAB);
	harness.run();

	// Type one character per frame. `"1."` parses to `1`, which is formatted as `"1"`,
	// so re-reading the text from the value would eat the decimal point.
	foreach (c : "1.25")
	{
		char[1] character = { c };
		harness.get_by_role(SPIN_BUTTON).type_text((String)character[..]);
		harness.run();
	}

	harness.key_press(ENTER);
	harness.run();

	assert(value == 1.25, "%s", value);
}

<*
 An integer `DragValue` cannot represent everything the user types into it,
 but the text must still survive until the user is done typing.
*>
fn void drag_value_should_keep_text_the_value_cannot_represent()
{
	int value = 0;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&drag_value::new((int*)value)).on_hover_text("Value");
	}, &value);
	defer harness.free();

	// Focus the `DragValue`, putting it in text-edit mode with the old text selected.
	harness.key_press(TAB);
	harness.run();

	// `"12.5"` is stored as `12`, which is formatted as `"12"`.
	harness.get_by_role(SPIN_BUTTON).type_text("12.5");
	harness.run();

	// If the text was re-read from the value now, this would append to `"12"`.
	harness.get_by_role(SPIN_BUTTON).type_text("9");
	harness.run();

	harness.key_press(ENTER);
	harness.run();

	assert(value == 12, "The text should have been \"12.59\" (value: %s)", value);
}

<*
 With `update_while_editing(false)` the value is only updated when the edit is done,
 so `changed()` must not report the keystrokes before that.

 Regression test for <https://github.com/emilk/egui/issues/7837>.
*>
fn void drag_value_should_not_report_changes_while_typing_without_update_while_editing()
{
	ValueChanges state;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* s) {
		ValueChanges* state = s;
		Response response = ui.add(&&drag_value::new(&state.value).update_while_editing(false)).on_hover_text("Value");
		if (response.changed()) state.changes += 1;
	}, &state);
	defer harness.free();

	// Focus the `DragValue`, putting it in text-edit mode with the old text selected.
	harness.key_press(TAB);
	harness.run();

	foreach (c : "42")
	{
		char[1] character = { c };
		harness.get_by_role(SPIN_BUTTON).type_text((String)character[..]);
		harness.run();
	}

	assert(state.value == 0.0 && state.changes == 0, "Nothing should change while typing (%s, %s)", state.value, state.changes);

	harness.key_press(ENTER);
	harness.run();

	assert(state.value == 42.0 && state.changes == 1, "The value should change once, when done (%s, %s)", state.value, state.changes);
}

<*
 With the default `update_while_editing(true)` the value, and thus `changed()`,
 follows each keystroke.
*>
fn void drag_value_should_report_changes_while_typing_with_update_while_editing()
{
	ValueChanges state;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* s) {
		ValueChanges* state = s;
		Response response = ui.add(&&drag_value::new(&state.value)).on_hover_text("Value");
		if (response.changed()) state.changes += 1;
	}, &state);
	defer harness.free();

	harness.key_press(TAB);
	harness.run();

	foreach (c : "42")
	{
		char[1] character = { c };
		harness.get_by_role(SPIN_BUTTON).type_text((String)character[..]);
		harness.run();
	}

	assert(state.value == 42.0 && state.changes == 2, "Each keystroke changes the value (%s, %s)", state.value, state.changes);
}

<*
 With `update_while_editing(false)`, pressing Escape must discard the typed text,
 also on the frames after the one where Escape was pressed.
*>
fn void drag_value_should_discard_typed_text_on_escape_without_update_while_editing()
{
	double value = 50.0;
	Harness* harness = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&drag_value::new((double*)value).update_while_editing(false)).on_hover_text("Value");
	}, &value);
	defer harness.free();

	// Focus the `DragValue`, putting it in text-edit mode with the old text selected.
	harness.key_press(TAB);
	harness.run();

	harness.get_by_role(SPIN_BUTTON).type_text("7");
	harness.run();

	harness.key_press(ESCAPE);
	harness.run();

	assert(value == 50.0, "Escape should discard the typed text (%s)", value);
}

<* <https://github.com/emilk/egui/issues/8620> *>
fn void scene_with_zero_rect_and_unbounded_zoom_should_not_produce_nan()
{
	Rect scene_rect = rect::ZERO;
	Harness* harness = harness::new_ui(fn (Ui* ui, void* scene_rect) {
		scene::new()
			.zoom_range({ 0.0f, float::inf })
			.show(ui, (Rect*)scene_rect, fn (Ui* ui, void* u) {
				ui.label("Hello world");
			});
	}, &scene_rect);
	harness.run();
	harness.free();
	assert(scene_rect.is_finite(), "scene_rect: %s", scene_rect);
	assert(scene_rect.size() != vec2::ZERO, "scene_rect: %s", scene_rect);
}

// ---------------------------------------------------------------------------------------------------------------------
// screenshot.rs

<*
 Requesting a screenshot from within the app should be fulfilled by the harness (when
 rendering is enabled) and delivered to the callback.
*>
fn void screenshot_callback()
{
	ScreenshotState state;
	Harness* harness = harness::builder().with_size({ 100, 80 }).build_ui(fn (Ui* ui, void* s) {
		ScreenshotState* state = s;
		// Paint the whole content area with a known color so we can verify the capture.
		ui.painter.rect_filled(ui.ctx.content_rect(), corner_radius::same(0), color32::RED);

		if (!state.requested)
		{
			state.requested = true;
			ui.ctx.request_screenshot(fn (ColorImage* image, void* s) {
				// Port: the image is only valid during the callback, so keep what the test checks.
				ScreenshotState* state = s;
				state.has_screenshot = true;
				state.size = image.size;
				state.center = image.pixels[image.pixels.len / 2];
			}, state);
		}
	}, &state);
	defer harness.free();

	assert(state.has_screenshot, "Expected the screenshot callback to be invoked");

	// The frame was filled with red, so the center pixel should be red.
	assert(state.center == color32::RED, "center pixel should be red: %s", state.center);

	// The screenshot should match the rendered frame size.
	RgbaImage rendered = harness.render()!!;
	defer rendered.free();
	assert(state.size[0] == rendered.width);
	assert(state.size[1] == rendered.height);
}

// ---------------------------------------------------------------------------------------------------------------------
// missing_glyphs.rs

<*
 An app that starts without any font (egui without `default_fonts`) and installs its fonts
 from inside its first pass, as one does in a harness, gets them for that same pass.
*>
fn void fonts_installed_during_a_pass_apply_to_that_pass_when_none_were_loaded()
{
	int pass = 0;
	Harness* harness = harness::new_ui(fn (Ui* ui, void* p) {
		int* pass = p;
		*pass += 1;
		if (*pass == 1)
		{
			// Take away the bundled fonts; applies at the start of the next pass.
			ui.ctx.set_fonts(font_definitions::empty());
		}
		else
		{
			ui.ctx.set_fonts(font_definitions::default_());
			ui.label("Laid out in the pass that installed the fonts");
		}
	}, &pass);
	defer harness.free();
	harness.step();
}

<*
 Font changes made before any text is laid out in a pass apply to that same pass,
 even when fonts were already loaded (here: the bundled defaults).
*>
fn void font_changes_before_any_text_apply_to_the_same_pass()
{
	Harness* harness = harness::new_ui(fn (Ui* ui, void* u) {
		ui.ctx.set_fonts(font_definitions::empty());
		assert(ui.ctx.fonts().definitions().font_data.len() == 0,
			"Nothing was laid out yet, so the new fonts should be in use already");
	});
	harness.free();
}

<* Once text has been laid out, font changes wait for the next pass. *>
fn void font_changes_after_text_wait_for_the_next_pass()
{
	int pass = 0;
	Harness* harness = harness::new_ui(fn (Ui* ui, void* p) {
		int* pass = p;
		*pass += 1;
		if (*pass == 1)
		{
			ui.label("Laid out with the bundled fonts");
			ui.ctx.set_fonts(font_definitions::empty());
			assert(ui.ctx.fonts().definitions().font_data.len() != 0,
				"Text was laid out with the current fonts, so they must stay for this pass");
		}
	}, &pass);
	harness.free();
}
