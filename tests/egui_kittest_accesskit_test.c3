<*
 Ports of egui_kittest's accessibility, menu and popup tests (crates/egui_kittest/tests/accesskit.rs,
 accessibility_check.rs, discard_invisible_accessibility.rs, menu.rs, menu_focus.rs, popup.rs).

 The single-frame tests read the `AccessKitTreeUpdate` of `PlatformOutput.accesskit_update` (as Rust); the harness
 tests query the AccessKit tree of egui_kittest. A left out test says why.

 Snapshots are written to / compared with tests/snapshots (baselines made by this port's CPU renderer).
*>
module egui_kittest_accesskit_test @test;
import egui, egui_kittest, emath, ecolor, epaint, std::io, std::math @norecurse;
import egui_kittest_accesskit_test::helpers;
import egui_kittest_accesskit_test::menu_focus;
import egui_kittest_features_test::helpers;

// =====================================================================================================================
// accesskit.rs: Tests the accesskit accessibility output of egui.

<*
 Baseline test that asserts there are no spurious nodes in the
 accesskit output when the ui is empty.

 This gives reasonable certainty that any nodes appearing in the other accesskit outputs
 are put there because of the widgets rendered.
*>
fn void empty_ui_should_return_tree_with_only_root_window()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		// Nothing here beyond the default empty UI
	});
	defer f.free();
	AccessKitTreeUpdate* output = f.update();
	assert(output.nodes.len() == 2, "Expected the root node and the top level Ui; found: %d nodes", output.nodes.len());
	assert(f.count_role(GENERIC_CONTAINER) == 1, "Expected a single Ui as a GenericContainer node.");
	assert(output.has_tree && output.nodes[0].id == output.tree.root);
	assert(output.nodes[0].node.role() == WINDOW);
}

fn void button_node()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* u) { ui.button("This is a test button!"); });
	});
	defer f.free();
	AccessKitNode* button = f.find_role(BUTTON) ?? null;
	assert(button, "Button should exist in the accesskit output");
	assert(button.label()!! == "This is a test button!");
	assert(!button.is_disabled());
}

fn void disabled_button_node()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* u) {
			ui.add_enabled(false, &&button::new("This is a test button!"));
		});
	});
	defer f.free();
	AccessKitNode* button = f.find_role(BUTTON) ?? null;
	assert(button, "Button should exist in the accesskit output");
	assert(button.label()!! == "This is a test button!");
	assert(button.is_disabled());
}

fn void toggle_button_node()
{
	bool selected = false;
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* selected) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* selected) {
			ui.toggle_value((bool*)selected, "A toggle button");
		}, selected);
	}, &selected);
	defer f.free();
	AccessKitNode* toggle = f.find_role(BUTTON) ?? null;
	assert(toggle, "Toggle button should exist in the accesskit output");
	assert(toggle.label()!! == "A toggle button");
	assert(!toggle.is_disabled());
}

<*
 Selectable text used to overwrite the role reported by the widget with
 `Role.LABEL`, so a link was indistinguishable from static text.
*>
fn void selectable_text_keeps_the_role_of_the_widget()
{
	DString text;
	text.init(mem);
	defer text.free();
	text.append("Some text");
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* text) {
		assert(ui.style.interaction.selectable_labels, "This test is about the selectable-label code path");
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* text) {
			ui.label("A label");
			ui.add(&&link::new("A link"));
			ui.add(&&text_edit::multiline((DString*)text));
		}, text);
	}, &text);
	defer f.free();

	AccessKitNode* link = f.find_label("A link") ?? null;
	assert(link && link.role() == LINK);
	// A label has no `label`, only a value, so look it up by role instead:
	assert(f.count_role(LABEL) == 1, "Only the label itself should be a `Label`");
	assert(f.count_role(MULTILINE_TEXT_INPUT) == 1, "The multiline `TextEdit` should keep its refined role");
}

fn void multiple_disabled_widgets()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* u) {
			ui.add_enabled_ui(false, fn (Ui* ui, void* u) {
				ui.button("Button 1");
				ui.button("Button 2");
				ui.button("Button 3");
			});
		});
	});
	defer f.free();
	usz disabled = 0;
	foreach (&e : f.update().nodes) if (e.node.is_disabled()) disabled++;
	assert(disabled == 3, "All widgets should be disabled (found %d disabled nodes).", disabled);
}

fn void window_children()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	UiFn run_ui = fn (Ui* ui, void* u) {
		bool open = true;
		window::new("test window").open(&open).resizable(false).show(ui.ctx, fn (Ui* ui, void* u) {
			ui.button("A button");
		});
	};

	// The first frame is an invisible sizing pass, which is not exposed to accessibility.
	f.run(run_ui);
	assert(!@ok(f.find_label("A button")), "Button should not be exposed during the sizing pass");

	f.run(run_ui);
	AccessKitNodeId root = f.update().tree.root;
	AccessKitNodeId window = f.assert_window_exists("test window", root);
	f.assert_button_exists("A button", window);
	f.assert_button_exists("Close window", window);
	f.assert_button_exists("Hide", window);
}

fn void central_panel_is_a_pane()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* u) { ui.label("Hello"); });
	});
	defer f.free();
	assert(f.count_role(PANE) > 0, "The panel should be a Pane, not an anonymous container");
}

<* A menu hangs under the button that opened it. *>
fn void menu_hangs_under_its_button()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		menu_button::new("File").ui(ui, fn (Ui* ui, void* u) { ui.button("Open"); });
	});
	defer h.free();
	h.get_by_label("File").click();
	h.run();
	Node button = h.get_by_role_and_label(BUTTON, "File");
	button.get_by_role(MENU).get_by_label("Open");
}

fn void combo_box_popup_is_a_list_box()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		combo_box::from_label("Fruit").selected_text("Apple").show_ui(ui, fn (Ui* ui, void* u) {
			ui.selectable_label(false, "Apple");
		});
	});
	defer h.free();
	h.get_by_role(COMBO_BOX).click();
	h.run();
	h.get_by_role(LIST_BOX).get_by_label("Apple");
}

<* The tooltip text describes the widget, and the tooltip itself hangs under it. *>
fn void tooltip_hangs_under_its_widget()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		ui.ctx.global_style_mut(fn (Style* style, void* u) { style.interaction.tooltip_delay = 0.0f; });
		ui.button("Hover me").on_hover_text("Some help");
	});
	defer h.free();
	h.get_by_label("Hover me").hover();
	h.run();
	Node button = h.get_by_role_and_label(BUTTON, "Hover me");
	assert(button.accesskit_node().description()!! == "Some help");
	button.get_by_role(TOOLTIP).get_by_label("Some help");
}

<* An icon-only button has no text of its own, so the tooltip text becomes its name. *>
fn void tooltip_text_names_an_unnamed_widget()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		ui.add(&&button::new("")).on_hover_text("Play");
	});
	defer h.free();
	h.run();
	h.get_by_role_and_label(BUTTON, "Play");
}

<* https://github.com/emilk/egui/issues/8557 *>
fn void resizable_side_panel_exposes_resize_handle()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		panel::left("test_panel").resizable(true).show_inside(ui, fn (Ui* ui, void* u) { ui.label("Panel content"); });
	});
	defer f.free();
	AccessKitNode* handle = f.find_role(SPLITTER) ?? null;
	assert(handle, "Panel resize handle should be exposed as a splitter node");
	assert(handle.label()!! == "Resize panel");
	// The divider of a left/right panel is a vertical splitter:
	assert(handle.orientation()!! == AccessKitOrientation.VERTICAL);
	// The value is the panel size as a fraction of the available space,
	// and the bounds are the reachable sizes (`min_size`/`max_size`) on the same scale:
	double min = handle.min_numeric_value() ?? double::nan;
	double max = handle.max_numeric_value() ?? double::nan;
	double value = handle.numeric_value() ?? double::nan;
	assert(0.0 <= min && min < value && value < max && max <= 1.0,
		"Expected 0 <= min < value < max <= 1, got min=%s value=%s max=%s", min, value, max);
	foreach (action : (AccessKitAction[]){ INCREMENT, DECREMENT, SET_VALUE })
	{
		assert(handle.supports_action(action), "Splitter should support %s", action.rust_name());
	}
}

<*
 `Increment`/`Decrement` are only offered when the panel can actually move that way.

 https://github.com/emilk/egui/issues/8557
*>
fn void fixed_size_panel_resize_handle_offers_no_increment_or_decrement()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		panel::left("test_panel").resizable(true).exact_size(200.0f).show_inside(ui, fn (Ui* ui, void* u) {
			ui.label("Panel content");
		});
	});
	defer f.free();
	AccessKitNode* handle = f.find_role(SPLITTER) ?? null;
	assert(handle, "Panel resize handle should be exposed as a splitter node");
	assert(handle.supports_action(SET_VALUE));
	assert(!handle.supports_action(INCREMENT), "A panel at its max size cannot grow");
	assert(!handle.supports_action(DECREMENT), "A panel at its min size cannot shrink");
}

<* https://github.com/emilk/egui/issues/8557 *>
fn void resizable_top_bottom_panel_exposes_horizontal_resize_handle()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		panel::top("test_panel").resizable(true).show_inside(ui, fn (Ui* ui, void* u) { ui.label("Panel content"); });
	});
	defer f.free();
	AccessKitNode* handle = f.find_role(SPLITTER) ?? null;
	assert(handle, "Panel resize handle should be exposed as a splitter node");
	assert(handle.label()!! == "Resize panel");
	// The divider of a top/bottom panel is a horizontal splitter:
	assert(handle.orientation()!! == AccessKitOrientation.HORIZONTAL);
}

<* https://github.com/emilk/egui/issues/8557 *>
fn void resizable_panel_can_be_resized_via_accesskit_actions()
{
	Harness* h = harness::builder().with_size({ 800, 600 }).build_ui(fn (Ui* ui, void* u) {
		panel::left("test_panel").resizable(true).show_inside(ui, fn (Ui* ui, void* u) {
			// Panels only grow if the contents use the available space:
			ui.take_available_space();
			ui.label("Panel content");
		});
	});
	defer h.free();
	h.run();

	float initial_split = helpers::left_panel_split_pos(h);

	h.get_by_role_and_label(SPLITTER, "Resize panel").increment_accesskit();
	h.run();

	float grown_split = helpers::left_panel_split_pos(h);
	assert(initial_split < grown_split,
		"Increment should move the split outward, got %s -> %s", initial_split, grown_split);

	h.get_by_role_and_label(SPLITTER, "Resize panel").set_value_accesskit(0.5);
	h.run();

	float half_split = helpers::left_panel_split_pos(h);
	float expected_split = 800.0f * 0.5f;
	assert(math::abs(half_split - expected_split) < 1.0f,
		"SetValue should move the split to half the available space, got %s", half_split);

	h.get_by_role_and_label(SPLITTER, "Resize panel").decrement_accesskit();
	h.run();

	float shrunk_split = helpers::left_panel_split_pos(h);
	assert(shrunk_split < half_split,
		"Decrement should move the split inward, got %s -> %s", half_split, shrunk_split);
}

<*
 The grab handle of a fully collapsed panel lets assistive technologies
 pull the panel open, mirroring the drag-to-expand gesture.

 https://github.com/emilk/egui/issues/8557
*>
fn void collapsed_panel_can_be_expanded_via_accesskit_action()
{
	bool expanded = true;
	Harness* h = harness::builder().with_size({ 800, 600 }).build_ui_state(fn (Ui* ui, void* expanded) {
		(void)panel::left("test_panel").resizable(true).show_collapsible(ui, (bool*)expanded, fn (Ui* ui, void* u) {
			ui.take_available_space();
			ui.label("Panel content");
		});
	}, &expanded);
	defer h.free();
	h.run();

	expanded = false;
	h.run();

	// Fully collapsed: only the grab handle remains.
	h.get_by_role_and_label(SPLITTER, "Resize panel").increment_accesskit();
	h.run();

	assert(expanded, "Increment on the collapsed panel's resize handle should expand the panel");
}

<*
 `Decrement` past the minimum size collapses the panel,
 mirroring the drag-to-collapse gesture.

 https://github.com/emilk/egui/issues/8557
*>
fn void collapsible_panel_can_be_collapsed_via_accesskit_action()
{
	bool expanded = true;
	Harness* h = harness::builder().with_size({ 800, 600 }).build_ui_state(fn (Ui* ui, void* expanded) {
		(void)panel::left("test_panel").resizable(true).min_size(100.0f).default_size(100.0f)
			.show_collapsible(ui, (bool*)expanded, fn (Ui* ui, void* u) {
				ui.take_available_space();
				ui.label("Panel content");
			});
	}, &expanded);
	defer h.free();
	h.run();

	Node handle = h.get_by_role_and_label(SPLITTER, "Resize panel");
	assert(handle.accesskit_node().data().supports_action(DECREMENT),
		"An expanded collapsible panel at its min size can still be collapsed");
	handle.decrement_accesskit();
	h.run();

	assert(!expanded, "Decrement past the min size should collapse the panel");
}

<*
 In `show_switched`, the collapsed panel shares the resize handle with the
 expanded one. `Increment` on it must open the expanded panel even when the
 collapsed panel has a fixed size, just like dragging past its `max_size` does.

 https://github.com/emilk/egui/issues/8557
*>
fn void switched_panel_can_be_expanded_via_accesskit_action()
{
	bool expanded = false;
	Harness* h = harness::builder().with_size({ 800, 600 }).build_ui_state(fn (Ui* ui, void* expanded) {
		panel::show_switched(ui, (bool*)expanded,
			panel::left("collapsed").resizable(true).exact_size(24.0f),
			panel::left("expanded").resizable(true),
			fn (Ui* ui, bool is_expanded, void* u) {
				ui.take_available_space();
				ui.label("Panel content");
			});
	}, &expanded);
	defer h.free();
	h.run();

	Node handle = h.get_by_role_and_label(SPLITTER, "Resize panel");
	assert(handle.accesskit_node().data().supports_action(INCREMENT), "The collapsed panel's handle should offer to expand it");
	handle.increment_accesskit();
	h.run();

	assert(expanded, "Increment on the collapsed panel's resize handle should expand the panel");
}

<* A `Ui`, an area and a popup can be named, and then found by that name. *>
fn void named_ui_area_and_popup()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		ui.scope_builder(ui_builder::new().accessibility_label("Toolbox"), fn (Ui* ui, void* u) {
			ui.button("Hammer");
		});

		area::new(id::new("area")).accessible_name("Floating notes").show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("A note");
		});
		Response response = ui.button("Open");
		popup::from_response(&response).open(true).accessible_name("Options").show(fn (Ui* ui, void* u) {
			ui.button("Option A");
		});
	});
	defer h.free();
	h.run();
	h.get_by_label("Toolbox").get_by_label("Hammer");
	h.get_by_label("Floating notes").get_by_label("A note");
	h.get_by_role_and_label(DIALOG, "Options").get_by_label("Option A");
}

<* An area can take a role of its own, e.g. a toast is an alert. *>
fn void area_with_a_role()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		// Port: Rust's `Id::unique("toast")`; this port has no `Id::unique`, any id that is unique in the test does.
		area::new(id::new("toast")).role(ALERT).accessible_name("Saved").show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("The file was saved");
		});
	});
	defer h.free();
	h.run();
	h.get_by_role_and_label(ALERT, "Saved").get_by_label("The file was saved");
}

struct RectState
{
	Rect rect;
}

<* `ScrollIntoView` on a sensed `Ui` uses its final rect, not the `Rect::NOTHING` it first registers with. *>
fn void sensed_ui_can_be_scrolled_into_view()
{
	RectState state = { rect::NOTHING };
	Harness* h = harness::builder().with_size({ 400, 300 }).build_ui_state(fn (Ui* ui, void* state) {
		scroll_area::vertical().show(ui, fn (Ui* ui, void* state) {
			ui.allocate_space({ ui.available_width(), 1500 });
			Response response = ui.scope_builder(ui_builder::new().sense(sense::click()), fn (Ui* ui, void* u) {
				ui.label("Section");
			}).response;
			response.widget_info_of(widget_info::labeled(BUTTON, true, "Header"));
			((RectState*)state).rect = response.rect;
		}, state);
	}, &state);
	defer h.free();
	h.run();

	h.get_by_label("Header").scroll_to_me();
	h.run();

	Rect rect = state.rect;
	assert(0.0f <= rect.min.y && rect.max.y <= 300.0f, "not scrolled into view: %s", rect);
}

<* https://github.com/emilk/egui/issues/8699 *>
fn void text_edit_value_can_be_set_via_accesskit_without_focus()
{
	DString text;
	text.init(mem);
	defer text.free();
	text.append("old");
	Harness* h = harness::builder().build_ui_state(fn (Ui* ui, void* text) {
		ui.name_inputs("Filter", fn (Ui* ui, void* text) { ui.text_edit_singleline((DString*)text); }, text);
	}, &text);
	defer h.free();
	h.run();
	assert(!h.get_by_role(TEXT_INPUT).is_focused());

	h.get_by_role(TEXT_INPUT).set_text_value_accesskit("new\nvalue");
	h.run();

	assert(text.str_view() == "new value",
		"SetValue should replace the text, turning newlines into spaces in a single-line field; got \"%s\"", text);
	assert(h.get_by_role(TEXT_INPUT).value()!! == "new value");
}

fn void text_edit_set_value_respects_char_limit()
{
	DString text;
	text.init(mem);
	defer text.free();
	Harness* h = harness::builder().build_ui_state(fn (Ui* ui, void* text) {
		ui.name_inputs("Filter", fn (Ui* ui, void* text) {
			ui.add(&&text_edit::singleline((DString*)text).char_limit(3));
		}, text);
	}, &text);
	defer h.free();
	h.run();

	h.get_by_role(TEXT_INPUT).set_text_value_accesskit("abcdef");
	h.run();

	assert(text.str_view() == "abc", "got \"%s\"", text);
}

fn void text_edit_selected_text_can_be_replaced_via_accesskit()
{
	DString text;
	text.init(mem);
	defer text.free();
	text.append("ab");
	Harness* h = harness::builder().build_ui_state(fn (Ui* ui, void* text) {
		ui.name_inputs("Filter", fn (Ui* ui, void* text) { ui.text_edit_singleline((DString*)text); }, text);
	}, &text);
	defer h.free();
	h.run();
	h.get_by_role(TEXT_INPUT).focus();
	h.run();

	// Focusing puts the cursor at the end, so this inserts there:
	h.get_by_role(TEXT_INPUT).replace_selected_text_accesskit("c");
	h.run();

	assert(text.str_view() == "abc", "got \"%s\"", text);
}

fn void only_editable_text_edits_offer_text_actions()
{
	DString editable;
	editable.init(mem);
	defer editable.free();
	editable.append("editable");
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* editable) {
		central_panel::default_().show_inside(ui, fn (Ui* ui, void* editable) {
			ui.text_edit_singleline((DString*)editable);
			StrBuffer read_only = { "read only" };
			ui.add(&&text_edit::singleline(&read_only));
		}, editable);
	}, &editable);
	defer f.free();

	AccessKitNode* editable_node = f.find_text_input("editable") ?? null;
	assert(editable_node, "No text input with value \"editable\"");
	assert(!editable_node.is_read_only());
	assert(editable_node.supports_action(SET_VALUE));
	assert(editable_node.supports_action(REPLACE_SELECTED_TEXT));
	AccessKitNode* read_only = f.find_text_input("read only") ?? null;
	assert(read_only, "No text input with value \"read only\"");
	assert(read_only.is_read_only());
	assert(!read_only.supports_action(SET_VALUE));
	assert(!read_only.supports_action(REPLACE_SELECTED_TEXT));
}

<* Every resize handle of a window is named, so the harness' accessibility check is satisfied. *>
fn void window_resize_handles_are_named()
{
	Harness* h = harness::builder().with_size({ 400, 300 }).build_ui(fn (Ui* ui, void* u) {
		window::new("My window").resizable(true).show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("Contents");
		});
	});
	defer h.free();
	h.run();

	foreach (name : (String[]){
		"Resize window left edge",
		"Resize window right edge",
		"Resize window top edge",
		"Resize window bottom edge",
		"Resize window top-left corner",
		"Resize window top-right corner",
		"Resize window bottom-left corner",
		"Resize window bottom-right corner",
	})
	{
		h.get_by_role_and_label(SPLITTER, name);
	}
}

// =====================================================================================================================
// accessibility_check.rs: The harness refuses input widgets that have no accessible name.

fn void check_can_be_turned_off()
{
	Harness* h = harness::builder().with_accessibility_check(false).build_ui(fn (Ui* ui, void* u) {
		ui.add(&&button::new(""));
	});
	defer h.free();
	assert(h.unnamed_widgets().len == 1);
}

struct NamedInputs
{
	DString text;
	double value;
}

fn void named_inputs_pass()
{
	NamedInputs state;
	state.text.init(mem);
	defer state.text.free();
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* s) {
		NamedInputs* state = s;
		ui.button("Named");
		ui.add(&&button::new("")).on_hover_text("Named by tooltip");
		ui.add(&&text_edit::singleline(&state.text).hint_text("Named by hint"));
		Response label = ui.label("Name:");
		ui.text_edit_singleline(&state.text).labelled_by(label.id);
		ui.add(&&drag_value::new(&state.value).prefix("R "));
		ui.add(&&slider::new(&state.value, 0.0, 1.0).text("Amount"));
	}, &state);
	defer h.free();
}

<* A `Slider` without text is named by the caller, and its number field shares that name. *>
fn void slider_labelled_by_names_its_number_field()
{
	double value = 0.5;
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* value) {
		Response label = ui.label("Amount");
		ui.add(&&slider::new((double*)value, 0.0, 1.0)).labelled_by(label.id);
	}, &value);
	defer h.free();
	helpers::assert_names(h, SLIDER, { "Amount" });
	helpers::assert_names(h, SPIN_BUTTON, { "Amount" });
}

<* An explicit label wins over the name a `DragValue` gives itself from its suffix. *>
fn void labelled_by_wins_over_drag_value_suffix()
{
	double value = 3.0;
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* value) {
		Response label = ui.label("Width");
		ui.add(&&drag_value::new((double*)value).suffix(" px")).labelled_by(label.id);
		ui.add(&&drag_value::new((double*)value).prefix("x: ").suffix(" px"));
	}, &value);
	defer h.free();
	helpers::assert_names(h, SPIN_BUTTON, { "Width", "x: px" });
}

fn void accessible_name_names_a_widget_without_a_label()
{
	DString text;
	text.init(mem);
	defer text.free();
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* text) {
		ui.text_edit_singleline((DString*)text).accessible_name("Search");
	}, &text);
	defer h.free();
	h.run();
	h.get_by_label("Search");
}

<* A row label can name every unnamed input next to it. *>
fn void inputs_can_be_labelled_by_a_row_label()
{
	double value = 0.5;
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.horizontal(fn (Ui* ui, void* value) {
			Response label = ui.label("Opacity");
			ui.label_inputs_by(label.id, fn (Ui* ui, void* value) {
				ui.add(&&drag_value::new((double*)value));
			}, value);
		}, value);
	}, &value);
	defer h.free();
	h.run();
	h.get_by_role_and_label(SPIN_BUTTON, "Opacity");
}

fn void inputs_can_be_named()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		ui.name_inputs("Mystery", fn (Ui* ui, void* u) {
			ui.add(&&button::new(""));
		});
	});
	defer h.free();
	h.run();
	h.get_by_role_and_label(BUTTON, "Mystery");
}

<*
 Selectable text is a read-only `TextEdit`: nothing to type into, so no name needed.
 Both ways of asking for it count: `interactive(false)`, or an immutable `&str` buffer.
*>
fn void read_only_text_needs_no_name()
{
	DString text;
	text.init(mem);
	defer text.free();
	text.append("let x = 1;");
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* text) {
		ui.add(&&text_edit::multiline((DString*)text).interactive(false));
		StrBuffer immutable = { "let y = 2;" };
		ui.add(&&text_edit::multiline(&immutable));
	}, &text);
	defer h.free();
	h.run();
}

<*
 A `CollapsingHeader` is clickable and toggleable, so it counts as an input:
 one without a heading cannot be reached by name.
*>
fn void unnamed_collapsing_header_is_an_unnamed_input()
{
	Harness* h = harness::builder().with_accessibility_check(false).build_ui(fn (Ui* ui, void* u) {
		collapsing_header::new("").show(ui, fn (Ui* ui, void* u) { ui.button("Inside"); });
	});
	defer h.free();
	assert(h.unnamed_widgets().len == 1, "%d", h.unnamed_widgets().len);
}

<* ...and it can be named like any other input. *>
fn void collapsing_header_can_be_named()
{
	Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
		ui.name_inputs("Details", fn (Ui* ui, void* u) {
			collapsing_header::new("").show(ui, fn (Ui* ui, void* u) { ui.button("Inside"); });
		});
	});
	defer h.free();
	h.run();

	h.get_by_role_and_label(DISCLOSURE_TRIANGLE, "Details");
}

<* A text field with a hint already has a name (the placeholder), so it is left alone. *>
fn void hinted_text_field_keeps_its_placeholder_name()
{
	DString text;
	text.init(mem);
	defer text.free();
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* text) {
		ui.name_inputs("Field", fn (Ui* ui, void* text) {
			ui.add(&&text_edit::singleline((DString*)text).hint_text("Search"));
		}, text);
	}, &text);
	defer h.free();
	h.run();
	Node field = h.get_by_role(TEXT_INPUT);
	assert(!@ok(field.label()), "The placeholder is the name; nothing to add");
	assert(field.placeholder()!! == "Search");
}

<*
 Rust: `#[should_panic(expected = "1 widget(s) lack accessible name")]`. C3: the harness panics (`abort`) in the
 accessibility check; the panic is caught with the panic handler of `@catch_panic` (tests/egui_kittest_features_test.c3).
*>
fn void unnamed_button_fails_the_harness()
{
	String message = egui_kittest_features_test::helpers::@catch_panic()
	{
		Harness* h = harness::new_ui(fn (Ui* ui, void* u) {
			ui.add(&&button::new(""));
		});
		h.free();
	};
	assert(message.contains("1 widget(s) lack accessible name"), "expected an accessibility panic, got: '%s'", message);
}

<*
 The slider keeps its name while its number field has focus,
 even though the returned `Response` then belongs to the number field.
*>
fn void slider_named_by_tooltip_keeps_name_when_number_field_has_focus()
{
	double value = 0.5;
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&slider::new((double*)value, 0.0, 1.0)).on_hover_text("Amount");
	}, &value);
	defer h.free();

	h.key_press(TAB); // Focus the slider
	h.run();
	h.key_press(TAB); // Focus the number field
	h.run();

	assert(h.get_by_role(SPIN_BUTTON).accesskit_node().is_focused(), "The number field should have focus");
	helpers::assert_names(h, SLIDER, { "Amount" });
	helpers::assert_names(h, SPIN_BUTTON, { "Amount" });
}

// =====================================================================================================================
// discard_invisible_accessibility.rs

<* When calling `request_discard`, no nodes from the discarded pass should show up in the widget tree. *>
fn void discarded_pass_discards_nodes()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.set_max_passes(2);
	usz num_passes = 0;
	f.run(fn (Ui* ui, void* num_passes) {
		(*(usz*)num_passes)++;
		ui.label("always visible");
		if (ui.ctx.current_pass_index() == 0)
		{
			ui.label("only visible in discarded pass");
			ui.ctx.request_discard("test");
		}
		else
		{
			ui.label("only visible in final pass");
		}
	}, &num_passes);
	assert(num_passes == 2);
	f.check_node_counts({ { "always visible", 1 }, { "only visible in final pass", 1 } });
}

<* Forget nodes from previous frames *>
fn void forget_nodes_from_previous_frames()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.run(fn (Ui* ui, void* u) {
		ui.label("always visible");
		ui.label("only visible in first frame");
	});
	f.check_node_counts({ { "always visible", 1 }, { "only visible in first frame", 1 } });
	f.run(fn (Ui* ui, void* u) { ui.label("always visible"); });
	f.check_node_counts({ { "always visible", 1 } });
}

fn void forget_nodes_from_sizing_frame()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.set_max_passes(1);
	f.run(fn (Ui* ui, void* u) {
		area::new(ui.make_persistent_id("area")).accessible_name("My area").show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("always visible");
			ui.label("only visible in first frame");
		});
	});
	// The first time an Area shows up, it is doing a sizing pass, and should not show up in accessibility tree.
	f.check_node_counts({});

	f.run(fn (Ui* ui, void* u) {
		area::new(ui.make_persistent_id("area")).accessible_name("My area").show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("always visible");
			ui.label("only visible in second frame");
		});
	});
	f.check_node_counts({ { "My area", 1 }, { "always visible", 1 }, { "only visible in second frame", 1 } });
}

<* Forget nodes from sizing pass of Area *>
fn void forget_nodes_from_sizing_passes()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.set_max_passes(2);
	usz num_passes = 0;
	f.run(fn (Ui* ui, void* num_passes) {
		(*(usz*)num_passes)++;
		area::new(ui.make_persistent_id("area")).accessible_name("My area").show(ui.ctx, fn (Ui* ui, void* u) {
			ui.label("always visible");
			if (ui.ctx.current_pass_index() == 0)
			{
				ui.label("only visible in discarded pass");
				ui.ctx.request_discard("test");
			}
			else
			{
				ui.label("only visible in second pass");
			}
		});
	}, &num_passes);
	assert(num_passes == 2);
	f.check_node_counts({ { "My area", 1 }, { "always visible", 1 }, { "only visible in second pass", 1 } });
}

struct FocusState
{
	DString text;
	bool request_focus;
}

<*
 Calling `request_focus` on a widget that is invisible (here: during the sizing pass of a new `Area`)
 must not report that widget as focused to accessibility, since it has no node in the tree.
 The focus should still take effect once the widget is visible.
*>
fn void request_focus_during_sizing_pass()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.set_max_passes(1);
	FocusState state;
	state.text.init(mem);
	defer state.text.free();
	state.text.append("my text");
	UiFn run_ui = fn (Ui* ui, void* s) {
		area::new(ui.make_persistent_id("area")).accessible_name("My area").show(ui.ctx, fn (Ui* ui, void* s) {
			FocusState* state = s;
			Response response = ui.text_edit_singleline(&state.text);
			if (state.request_focus) response.request_focus();
		}, s);
	};

	// First frame: the new Area does an invisible sizing pass, so nothing is in the tree,
	// and the text edit that requested focus must not be reported as focused.
	state.request_focus = true;
	f.run(run_ui, &state);
	f.check_node_counts({});
	// AccessKit requires a focused node. When no visible widget has focus, egui reports the root.
	assert(f.update().focus == f.update().tree.root, "An invisible widget should not have accessibility focus");

	// Second frame: the Area and text edit are visible, and the focus request from the first frame applies:
	state.request_focus = false;
	f.run(run_ui, &state);
	f.check_node_counts({ { "My area", 1 }, { "my text", 1 } });
	AccessKitNode* focused = f.find_id(f.update().focus) ?? null;
	assert(focused && focused.role() == TEXT_INPUT && (focused.value() ?? "") == "my text",
		"The focus request should apply once the widget is visible");
}

<*
 Widgets are invisible in a pass that will be discarded (see `Context::will_discard`),
 but that must not make them lose keyboard focus.
*>
fn void keep_focus_in_discarded_pass()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	f.set_max_passes(2);
	Id button_id;
	f.run(fn (Ui* ui, void* button_id) {
		Response response = ui.button("button");
		response.request_focus();
		*(Id*)button_id = response.id;
	}, &button_id);

	usz num_passes = 0;
	f.run(fn (Ui* ui, void* num_passes) {
		(*(usz*)num_passes)++;
		if (ui.ctx.current_pass_index() == 0) ui.ctx.request_discard("test");
		ui.button("button");
	}, &num_passes);
	assert(num_passes == 2);

	assert(f.ctx.memory().has_focus(button_id));
	assert(f.update().focus == button_id.accesskit_id());
}

<* Don't expose invisible widgets to accessibility. *>
fn void hide_invisible_nodes()
{
	SingleFrame* f = helpers::single_frame(fn (Ui* ui, void* u) {
		ui.add_visible(true, &&label::new("always visible"));
		ui.add_visible(false, &&label::new("never visible"));
	});
	defer f.free();
	f.check_node_counts({ { "always visible", 1 } });
}

<* A popup is visible even if the widget it is anchored to is invisible. *>
fn void popup_of_invisible_widget_is_visible()
{
	SingleFrame* f = helpers::new_frame();
	defer f.free();
	UiFn run_ui = fn (Ui* ui, void* u) {
		Response response = ui.add_visible(false, &&button::new("invisible anchor"));
		popup::from_response(&response).open(true).show(fn (Ui* ui, void* u) { ui.label("popup content"); });
	};

	// The first time the popup shows up it does an invisible sizing pass:
	f.run(run_ui);
	f.check_node_counts({});
	f.run(run_ui);
	f.check_node_counts({ { "popup content", 1 } });
}

// =====================================================================================================================
// menu.rs

fn void menu_close_on_click_outside()
{
	// We're intentionally setting CloseOnClick here so we can test if a submenu can override the
	// close behavior. (Note how Submenu C has CloseOnClickOutside set)
	TestMenu menu = test_menu::new(menu_config::new().close_behavior(CLOSE_ON_CLICK));
	Harness* h = menu.into_harness();
	defer h.free();

	h.get_by_label("Menu A").click();
	h.run();

	h.get_by_label_contains("Submenu C (CloseOnClickOutside)").hover();
	h.run();

	// We should be able to check the checkbox without closing the menu
	// Click a couple of times, just in case
	foreach (expect_checked : (bool[]){ true, false, true, false })
	{
		h.get_by_label("Checkbox in Submenu C").click();
		h.run();
		assert(expect_checked == menu.checked);
	}

	// Hovering outside should not close the menu
	h.get_by_label("Some other label").hover();
	h.run();
	assert(@ok(h.query_by_label("Checkbox in Submenu C")));

	// Clicking outside should close the menu
	h.get_by_label("Some other label").click();
	h.run();
	assert(!@ok(h.query_by_label("Checkbox in Submenu C")));
}

fn void menu_close_on_click()
{
	TestMenu menu = test_menu::new(menu_config::new().close_behavior(CLOSE_ON_CLICK));
	Harness* h = menu.into_harness();
	defer h.free();

	h.get_by_label("Menu A").click();
	h.run();

	h.get_by_label_contains("Submenu B with icon").hover();
	h.run();

	// Clicking the button should close the menu (even if ui.close() is not called by the button)
	h.get_by_label("Button in Submenu B").click();
	h.run();
	assert(!@ok(h.query_by_label("Button in Submenu B")));
}

fn void clicking_submenu_button_should_never_close_menu()
{
	// We test for this since otherwise the menu wouldn't work on touch devices
	// The other tests use .hover to open submenus, but this test explicitly uses .click
	TestMenu menu = test_menu::new(menu_config::new().close_behavior(CLOSE_ON_CLICK));
	Harness* h = menu.into_harness();
	defer h.free();

	h.get_by_label("Menu A").click();
	h.run();

	// Clicking the submenu button should not close the menu
	h.get_by_label_contains("Submenu B with icon").click();
	h.run();

	h.get_by_label("Button in Submenu B").click();
	h.run();
	assert(!@ok(h.query_by_label("Button in Submenu B")));
}

fn void hovering_menu_bar_button_switches_open_menu()
{
	TestMenu menu = test_menu::new(menu_config::new());
	Harness* h = menu.into_harness();
	defer h.free();

	// Just hovering should not open a menu if no menu is open:
	h.get_by_label("Menu C").hover();
	h.run();
	assert(!@ok(h.query_by_label("Button in Menu C")));

	h.get_by_label("Menu A").click();
	h.run();
	assert(@ok(h.query_by_label("Button in Menu A")));

	// Once a menu in the bar is open, hovering another menu button in the same bar opens it:
	h.get_by_label("Menu C").hover();
	h.run();
	assert(@ok(h.query_by_label("Button in Menu C")));
	assert(!@ok(h.query_by_label("Button in Menu A")));

	// …and back again:
	h.get_by_label("Menu A").hover();
	h.run();
	assert(@ok(h.query_by_label("Button in Menu A")));
	assert(!@ok(h.query_by_label("Button in Menu C")));

	// Hovering a non-menu button in the bar keeps the current menu open:
	h.get_by_label("Menu Button").hover();
	h.run();
	assert(@ok(h.query_by_label("Button in Menu A")));
}

fn void hovering_menu_bar_button_ignores_unrelated_popups()
{
	Harness* h = harness::builder().with_size({ 500, 300 }).build_ui(fn (Ui* ui, void* u) {
		menu_bar::new().ui(ui, fn (Ui* ui, void* u) {
			ui.menu_button("File", fn (Ui* ui, void* u) { ui.button("Button in File"); });
			ui.menu_button("Edit", fn (Ui* ui, void* u) { ui.button("Button in Edit"); });
		});
		menu_bar::new().ui(ui, fn (Ui* ui, void* u) {
			ui.menu_button("Other bar", fn (Ui* ui, void* u) { ui.button("Button in Other bar"); });
		});
		ui.menu_button("Standalone", fn (Ui* ui, void* u) { ui.button("Button in Standalone"); });
	});
	defer h.free();

	// A popup that is not part of the menu bar should not make the bar open on hover:
	h.get_by_label("Standalone").click();
	h.run();
	assert(@ok(h.query_by_label("Button in Standalone")));

	h.get_by_label("File").hover();
	h.run();
	assert(!@ok(h.query_by_label("Button in File")));
	assert(@ok(h.query_by_label("Button in Standalone")));

	// Neither should a menu from another menu bar:
	h.get_by_label("Standalone").click(); // close it again
	h.run();
	h.get_by_label("Other bar").click();
	h.run();
	assert(@ok(h.query_by_label("Button in Other bar")));

	h.get_by_label("Edit").hover();
	h.run();
	assert(!@ok(h.query_by_label("Button in Edit")));
	assert(@ok(h.query_by_label("Button in Other bar")));

	// Hovering a standalone menu button should not open it either:
	h.get_by_label("Standalone").hover();
	h.run();
	assert(!@ok(h.query_by_label("Button in Standalone")));
}

fn void menu_snapshots()
{
	TestMenu menu = test_menu::new(menu_config::new());
	Harness* h = menu.into_harness();
	defer h.free();

	SnapshotResults results = snapshot_results::new();
	defer results.unwrap();

	h.get_by_label("Menu A").hover();
	h.run();
	results.add_result(h, "menu/closed_hovered");

	h.get_by_label("Menu A").click();
	h.run();
	results.add_result(h, "menu/opened");

	h.get_by_label_contains("Submenu C (CloseOnClickOutside)").hover();
	h.run();
	results.add_result(h, "menu/submenu");

	h.get_by_label_contains("Submenu D").hover();
	h.run();
	results.add_result(h, "menu/subsubmenu");
}

const Color32 SUBMENU_FILL = { 123, 45, 67, 255 };

fn void submenu_respects_custom_style()
{
	Harness* h = harness::builder().with_size({ 500, 300 }).build_ui(fn (Ui* ui, void* u) {
		menu_bar::new().ui(ui, fn (Ui* ui, void* u) {
			ui.menu_button("Menu", fn (Ui* ui, void* u) {
				sub_menu_button::new("Styled submenu")
					.config(menu_config::new().style(style_modifier::new(fn (Style* style, void* u) {
						style.visuals.window_fill = SUBMENU_FILL;
						style.visuals.window_stroke = { 3.0f, color32::GREEN };
						style.visuals.menu_corner_radius = corner_radius::same(13);
					})))
					.ui(ui, fn (Ui* ui, void* u) {
						assert(ui.visuals().window_fill == SUBMENU_FILL);
						ui.label("I should have a thick green outline and red fill");
						ui.menu_button("Sub-submenu", fn (Ui* ui, void* u) {
							assert(ui.visuals().window_fill == SUBMENU_FILL);
							ui.label("I should inherit the style");
						});
					});
			});
		});
	});
	defer h.free();

	h.get_by_label("Menu").click();
	h.run();
	h.get_by_label_contains("Styled submenu").hover();
	h.run();
	assert(@ok(h.query_by_label("I should have a thick green outline and red fill")));
	h.get_by_label_contains("Sub-submenu").hover();
	h.run();
	assert(@ok(h.query_by_label("I should inherit the style")));

	h.fit_contents();

	h.snapshot("submenu_style");
}

// =====================================================================================================================
// menu_focus.rs

<* A step of `menu_linear_navigation`: focus `from`, press `key`, expect `to` to be focused. *>
struct NavStep @private
{
	String from;
	Key key;
	String to;
}

fn void menu_linear_navigation()
{
	NavStep[*] steps = {
		{ "Menu", ARROW_DOWN, "First item" },
		{ "Menu", ARROW_UP, "Last item" },
		// Skips the disabled entry.
		{ "First item", ARROW_DOWN, "Second item" },
		{ "Second item", ARROW_UP, "First item" },
		{ "First item", ARROW_UP, "Last item" },
		{ "Last item", ARROW_DOWN, "First item" },
		{ "First item", ARROW_LEFT, "Menu" },
		{ "First item", ARROW_RIGHT, "First item" },
	};
	foreach (context_menu : (bool[2]){ false, true })
	{
		NavState state = { .context_menu = context_menu };
		Harness* h = menu_focus::navigation_menu(&state);
		defer h.free();
		if (context_menu)
		{
			h.get_by_label("Menu").click_secondary();
			h.run();
		}
		else
		{
			menu_focus::open_navigation_menu(h);
		}
		foreach (step : steps)
		{
			menu_focus::focus(h, step.from);
			state.gained_len = 0;
			menu_focus::press(h, step.key);
			assert(menu_focus::is_focused(h, step.to), "%s, %s, context_menu=%s", step.from, step.key, context_menu);
			if (step.to.ends_with("item") && step.to != step.from)
			{
				assert(state.gained_len == 1 && state.gained[0] == step.to,
					"gained_focus: %s, %s, context_menu=%s", step.from, step.key, context_menu);
			}
		}
	}
}

fn void submenu_navigation()
{
	NavState state;
	Harness* h = menu_focus::navigation_menu(&state);
	defer h.free();
	menu_focus::open_navigation_menu(h);

	// Arrowing onto a submenu button opens the submenu but keeps focus on the button.
	menu_focus::focus(h, "Second item");
	menu_focus::press(h, ARROW_DOWN);
	assert(menu_focus::is_focused(h, "Submenu"));
	assert(menu_focus::is_shown(h, "First child"));
	menu_focus::press(h, ARROW_DOWN);
	assert(menu_focus::is_focused(h, "Last item"));
	assert(!menu_focus::is_shown(h, "First child"));
	menu_focus::press(h, ARROW_UP);
	assert(menu_focus::is_shown(h, "First child"));

	menu_focus::press(h, ARROW_RIGHT);
	assert(menu_focus::is_focused(h, "First child"));
	menu_focus::press(h, ARROW_DOWN);
	assert(menu_focus::is_focused(h, "Nested submenu"));
	assert(menu_focus::is_shown(h, "Nested item"));
	menu_focus::press(h, ARROW_RIGHT);
	assert(menu_focus::is_focused(h, "Nested item"));

	// Left returns to the submenu button and closes the submenu.
	menu_focus::press(h, ARROW_LEFT);
	assert(menu_focus::is_focused(h, "Nested submenu"));
	assert(!menu_focus::is_shown(h, "Nested item"));
	menu_focus::press(h, ARROW_LEFT);
	assert(menu_focus::is_focused(h, "Submenu"));
	assert(!menu_focus::is_shown(h, "First child"));

	menu_focus::press(h, ENTER);
	assert(menu_focus::is_focused(h, "First child"));
	menu_focus::press(h, ARROW_LEFT);
	assert(menu_focus::is_focused(h, "Submenu"));

	// Tab moves focus without opening the submenu.
	menu_focus::focus(h, "Second item");
	menu_focus::press(h, TAB);
	assert(menu_focus::is_focused(h, "Submenu"));
	assert(!menu_focus::is_shown(h, "First child"));

	// A stationary pointer does not close a submenu opened with the keyboard, but moving it does.
	h.get_by_label("First item").hover();
	h.run();
	menu_focus::focus(h, "Second item");
	menu_focus::press(h, ARROW_DOWN);
	assert(menu_focus::is_shown(h, "First child"));
	h.get_by_label("Second item").hover();
	h.run();
	assert(!menu_focus::is_shown(h, "First child"));
}

<* The state of `menu_controls_keep_their_arrow_keys`. *>
struct MenuControlsState @private
{
	DString text;
	double value;
}

fn void menu_controls_keep_their_arrow_keys()
{
	MenuControlsState state = { .value = 5.0 };
	state.text.init(mem);
	defer state.text.free();
	state.text.append("first\nsecond");
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* s) {
		ui.menu_button("Menu", fn (Ui* ui, void* s) {
			MenuControlsState* state = s;
			Response label = ui.label("Text");
			ui.add(&&text_edit::multiline(&state.text)).labelled_by(label.id);
			ui.add(&&slider::new(&state.value, 0.0, 10.0).text("Value"));
			ui.button("Last item");
		}, s);
	}, &state);
	defer h.free();
	menu_focus::open_navigation_menu(h);
	h.get_by_role(MULTILINE_TEXT_INPUT).focus();
	h.run();
	foreach (key : (Key[4]){ ARROW_LEFT, ARROW_RIGHT, ARROW_UP, ARROW_DOWN })
	{
		menu_focus::press(h, key);
		assert(h.get_by_role(MULTILINE_TEXT_INPUT).is_focused(), "%s", key);
	}
	h.get_by_role(SLIDER).focus();
	h.run();
	menu_focus::press(h, ARROW_RIGHT);
	assert(h.get_by_role(SLIDER).is_focused());
	assert(state.value > 5.0);
}

fn void arrow_navigation_outside_menus()
{
	// The background keeps spatial navigation while a menu is open and after it closes.
	NavState state;
	Harness* h = menu_focus::navigation_menu(&state);
	defer h.free();
	menu_focus::open_navigation_menu(h);
	for (int i = 0; i < 2; i++)
	{
		menu_focus::focus(h, "Behind 10 0");
		menu_focus::press(h, ARROW_RIGHT);
		assert(menu_focus::is_focused(h, "Behind 10 1"));
		menu_focus::press(h, ESCAPE);
		assert(!menu_focus::is_shown(h, "First item"));
	}

	// A generic popup keeps spatial navigation.
	Harness* h2 = harness::new_ui(fn (Ui* ui, void* u) {
		ui.put(rect::from_min_size({ 400, 50 }, { 90, 20 }), &&button::new("Background"));
		Response response = ui.button("Popup");
		popup::from_response(&response).show(fn (Ui* ui, void* u) {
			ui.button("Popup item");
		});
	});
	defer h2.free();
	menu_focus::focus(h2, "Popup item");
	menu_focus::press(h2, ARROW_RIGHT);
	assert(menu_focus::is_focused(h2, "Background"));

	// A menu in a modal navigates its entries, and the modal navigates once the menu closes.
	Harness* h3 = harness::new_ui(fn (Ui* ui, void* u) {
		ui.button("Background");
		modal::new(id::new("modal")).show(ui.ctx, fn (Ui* ui, void* u) {
			ui.menu_button("Menu", fn (Ui* ui, void* u) {
				ui.button("First item");
				ui.button("Last item");
			});
			ui.button("Other modal item");
		});
	});
	defer h3.free();
	menu_focus::open_navigation_menu(h3);
	foreach (to : (String[3]){ "First item", "Last item", "First item" })
	{
		menu_focus::press(h3, ARROW_DOWN);
		assert(menu_focus::is_focused(h3, to), "%s", to);
	}
	menu_focus::press(h3, ESCAPE);
	menu_focus::focus(h3, "Menu");
	menu_focus::press(h3, ARROW_DOWN);
	assert(menu_focus::is_focused(h3, "Other modal item"));

	// A menu below a modal does not take the modal's arrow keys.
	bool show_modal = false;
	Harness* h4 = harness::new_ui_state(fn (Ui* ui, void* s) {
		Response response = ui.button("Underlying menu");
		popup::menu(&response).open(true).show(fn (Ui* ui, void* u) {
			ui.button("Underlying item");
		});
		if (*(bool*)s)
		{
			modal::new(id::new("modal")).show(ui.ctx, fn (Ui* ui, void* u) {
				ui.button("First modal item");
				ui.button("Last modal item");
			});
		}
	}, &show_modal);
	defer h4.free();
	show_modal = true;
	h4.run();
	menu_focus::focus(h4, "First modal item");
	menu_focus::press(h4, ARROW_DOWN);
	assert(menu_focus::is_focused(h4, "Last modal item"));
}

fn void submenu_in_other_containers()
{
	// A submenu in a generic popup returns to its button.
	Harness* h = harness::builder().with_size({ 800, 400 }).build_ui(fn (Ui* ui, void* u) {
		ui.put(rect::from_min_size({ 700, 50 }, { 90, 20 }), &&button::new("Background"));
		Response response = ui.button("Host popup");
		popup::from_response(&response).show(fn (Ui* ui, void* u) {
			Response response = ui.button("Host first");
			// A sibling popup must not change which parent Left returns to.
			popup::from_response(&response)
				.id(response.id.with("earlier popup"))
				.align(rect_align::RIGHT_START)
				.show(fn (Ui* ui, void* u) {
					ui.button("Earlier popup child");
				});
			ui.menu_button("Hosted submenu", fn (Ui* ui, void* u) {
				ui.button("Hosted child");
			});
		});
	});
	defer h.free();
	menu_focus::focus(h, "Hosted submenu");
	menu_focus::press(h, ENTER);
	assert(menu_focus::is_focused(h, "Hosted child"));
	menu_focus::press(h, ARROW_LEFT);
	assert(menu_focus::is_focused(h, "Hosted submenu"));
	assert(!menu_focus::is_shown(h, "Hosted child"));

	menu_focus::focus(h, "Earlier popup child");
	LayerId earlier_layer = menu_focus::focused_layer(h);
	menu_focus::focus(h, "Host first");
	menu_focus::press(h, ARROW_RIGHT);
	assert(menu_focus::focused_layer(h).eq(earlier_layer));

	// A submenu directly in a menu bar keeps navigation inside the submenu.
	Harness* h2 = harness::new_ui(fn (Ui* ui, void* u) {
		menu_bar::new().ui(ui, fn (Ui* ui, void* u) {
			SubMenuButton button = sub_menu_button::new("Standalone submenu");
			button.ui(ui, fn (Ui* ui, void* u) {
				ui.button("Standalone item");
			});
		});
		ui.put(rect::from_min_size({ 500, 10 }, { 90, 20 }), &&button::new("Background"));
	});
	defer h2.free();
	menu_focus::focus(h2, "Standalone submenu");
	menu_focus::press(h2, ARROW_RIGHT);
	assert(menu_focus::is_focused(h2, "Standalone item"));
	menu_focus::press(h2, ARROW_RIGHT);
	assert(menu_focus::is_focused(h2, "Standalone item"));
	menu_focus::press(h2, ARROW_LEFT);
	assert(menu_focus::is_focused(h2, "Standalone submenu"));
}

// =====================================================================================================================
// popup.rs

const String POPUP_BUTTON = "Dynamic popup";
const String SHORT_ITEM = "Short item";
const String WIDE_ITEM = "Newly added item with a much wider label";

struct ReopenState
{
	bool open;
	bool show_wide_item;
}

fn void reopened_popup_resizes_for_wider_items()
{
	ReopenState state;
	Harness* h = harness::builder().with_size({ 500, 300 }).build_ui_state(fn (Ui* ui, void* s) {
		ReopenState* state = s;
		Response response = ui.button(POPUP_BUTTON);
		if (response.clicked()) state.open = !state.open;
		popup::from_response(&response)
			.open(state.open)
			.layout(layout::top_down_justified(MIN))
			.show(fn (Ui* ui, void* s) {
				ReopenState* state = s;
				ui.selectable_label(false, SHORT_ITEM);
				ui.selectable_label(false, "Another short item");
				if (state.show_wide_item) ui.selectable_label(false, WIDE_ITEM);
			}, s);
	}, &state);
	defer h.free();

	h.get_by_label(POPUP_BUTTON).click();
	h.run();
	Vec2 initial_row_size = h.get_by_label(SHORT_ITEM).rect().size();

	h.get_by_label(POPUP_BUTTON).click();
	h.run();
	assert(!@ok(h.query_by_label(SHORT_ITEM)));

	state.show_wide_item = true;
	h.run();
	h.get_by_label(POPUP_BUTTON).click();
	h.run();

	Vec2 reopened_row_size = h.get_by_label(SHORT_ITEM).rect().size();
	Vec2 wide_row_size = h.get_by_label(WIDE_ITEM).rect().size();

	assert(reopened_row_size.x > initial_row_size.x,
		"reopened row width (%s) did not grow beyond its initial width (%s)", reopened_row_size.x, initial_row_size.x);
	assert(wide_row_size.y <= initial_row_size.y + 0.5f,
		"new row height (%s) exceeds the single-line row height (%s)", wide_row_size.y, initial_row_size.y);
}

const float MAX_HEIGHT = 100.0f;

struct GrowingState
{
	usz item_count;
	bool needs_sizing_pass;
	float popup_height;
	float viewport_height;
	float content_height;
}

fn void open_popup_resizes_after_explicit_sizing_pass()
{
	GrowingState state = { .item_count = 2 };
	Harness* h = harness::builder().with_size({ 500, 300 }).build_ui_state(fn (Ui* ui, void* s) {
		GrowingState* state = s;
		Response response = ui.button("Growing popup");
		bool needs_sizing_pass = state.needs_sizing_pass;
		state.needs_sizing_pass = false;
		InnerResponse? popup = popup::from_response(&response).sizing_pass(needs_sizing_pass).show(fn (Ui* ui, void* s) {
			GrowingState* state = s;
			ScrollAreaOutput out = scroll_area::vertical().max_height(MAX_HEIGHT).show(ui, fn (Ui* ui, void* s) {
				GrowingState* state = s;
				for (usz index = 0; index < state.item_count; index++) ui.label(string::tformat("Item %d", index));
			}, s);
			state.viewport_height = out.inner_rect.height();
			state.content_height = out.content_size.y;
		}, s);
		if (try popup) state.popup_height = popup.response.rect.height();
	}, &state);
	defer h.free();

	h.run();
	float initial_popup_height = state.popup_height;

	state.item_count = 20;
	h.run();
	float stale_viewport_height = state.viewport_height;
	assert(stale_viewport_height < MAX_HEIGHT, "viewport unexpectedly reached its maximum without a sizing pass");

	state.needs_sizing_pass = true;
	h.run();

	assert(state.popup_height > initial_popup_height, "popup did not grow after an explicit sizing pass");
	assert(state.viewport_height > stale_viewport_height, "scroll viewport did not grow after an explicit sizing pass");
	assert(math::abs(state.viewport_height - MAX_HEIGHT) <= 0.5f, "scroll viewport did not stop at its maximum height");
	assert(state.content_height > state.viewport_height, "popup contents did not remain scrollable at the maximum height");
}

fn void test_interactive_tooltip()
{
	bool link_clicked = false;
	Harness* h = harness::new_ui_state(fn (Ui* ui, void* state) {
		ui.label("I have a tooltip").on_hover_ui(fn (Ui* ui, void* state) {
			if (ui.link("link").clicked()) *(bool*)state = true;
		}, state);
	}, &link_clicked);
	defer h.free();

	h.get_by_label_contains("tooltip").hover();
	h.run();
	h.get_by_label("link").hover();
	h.run();
	h.get_by_label("link").click();

	h.run();

	assert(link_clicked);
}

const String TARGET = "Right-press me";
const String POPUP_CONTENT = "Popup content";
const Pos2 OUTSIDE = { 450, 250 };

<*
 A popup opened on a pointer *press* should not close on the following *release*.

 See https://github.com/emilk/egui/pull/7624
*>
fn void popup_opened_on_press_stays_open_after_release()
{
	foreach (close_behavior : (PopupCloseBehavior[]){ CLOSE_ON_CLICK, CLOSE_ON_CLICK_OUTSIDE })
	{
		PopupCloseBehavior behavior = close_behavior;
		Harness* h = helpers::harness_builder().build_ui(fn (Ui* ui, void* behavior) {
			Response response = ui.add(&&label::new(CTRL_CLICK_TARGET).sense(sense::click()));
			bool pressed = response.hovered() && ui.ctx.input().pointer.button_pressed(SECONDARY);
			popup::from_response(&response)
				.open_memory(pressed, OPEN)
				.close_behavior(*(PopupCloseBehavior*)behavior)
				.show(fn (Ui* ui, void* u) { ui.label(POPUP_CONTENT); });
		}, &behavior);
		defer h.free();
		h.run();

		Pos2 target = h.get_by_label(CTRL_CLICK_TARGET).rect().center();

		helpers::pointer_button(h, target, SECONDARY, true);
		h.run_steps(3);
		assert(@ok(h.query_by_label(POPUP_CONTENT)), "%s: popup should open on press", close_behavior);

		helpers::pointer_button(h, target, SECONDARY, false);
		h.run();
		assert(@ok(h.query_by_label(POPUP_CONTENT)), "%s: popup should stay open after the release that opened it", close_behavior);

		helpers::slow_click(h, OUTSIDE, PRIMARY);
		assert(!@ok(h.query_by_label(POPUP_CONTENT)), "%s: clicking outside should close the popup", close_behavior);
	}
}

<*
 Clicking an item inside a `PopupCloseBehavior.CLOSE_ON_CLICK` popup should register the click
 *and* close the popup, also when press and release happen in different frames.
*>
fn void popup_item_click_registers_and_closes()
{
	bool item_clicked = false;
	Harness* h = helpers::harness_builder().build_ui_state(fn (Ui* ui, void* item_clicked) {
		Response response = ui.button("Open menu");
		popup::menu(&response).show(fn (Ui* ui, void* item_clicked) {
			if (ui.button("Item").clicked()) *(bool*)item_clicked = true;
		}, item_clicked);
	}, &item_clicked);
	defer h.free();
	h.run();

	Pos2 button = h.get_by_label("Open menu").rect().center();
	helpers::slow_click(h, button, PRIMARY);
	assert(@ok(h.query_by_label("Item")), "menu should open");

	Pos2 item = h.get_by_label("Item").rect().center();
	helpers::slow_click(h, item, PRIMARY);
	assert(item_clicked, "item click should register");
	assert(!@ok(h.query_by_label("Item")), "menu should close after clicking an item");

	// Clicking the menu button should toggle the menu open, then closed:
	helpers::slow_click(h, button, PRIMARY);
	assert(@ok(h.query_by_label("Item")), "menu should reopen");
	helpers::slow_click(h, button, PRIMARY);
	assert(!@ok(h.query_by_label("Item")), "clicking the menu button should close the menu");
}

<*
 Secondary-clicking the same widget again while its context menu is open
 should move the menu, not close it.
*>
fn void context_menu_moves_on_second_secondary_click()
{
	Harness* h = helpers::harness_builder().build_ui(fn (Ui* ui, void* u) {
		Response response = ui.allocate_response({ 400, 200 }, sense::click());
		popup::context_menu(&response).show(fn (Ui* ui, void* u) { ui.label("Menu content"); });
	});
	defer h.free();
	h.run();

	helpers::slow_click(h, { 50, 50 }, SECONDARY);
	Rect first = h.get_by_label("Menu content").rect();

	helpers::slow_click(h, { 300, 50 }, SECONDARY);
	Node? second = h.query_by_label("Menu content");
	assert(@ok(second) && (second!!).rect().left() > first.left(), "context menu should stay open and move to the second click");
}

<*
 Starting a drag outside a popup (e.g. on a slider) should not close it,
 since that is not a click.
*>
fn void popup_stays_open_when_dragging_outside()
{
	float value = 0.0f;
	Harness* h = helpers::harness_builder().build_ui_state(fn (Ui* ui, void* value) {
		ui.add(&&slider::new((float*)value, 0.0f, 100.0f).text("Value"));
		Response response = ui.button("Open popup");
		popup::menu(&response).show(fn (Ui* ui, void* u) { ui.label(POPUP_CONTENT); });
	}, &value);
	defer h.free();
	h.run();

	Pos2 button = h.get_by_label("Open popup").rect().center();
	helpers::slow_click(h, button, PRIMARY);
	assert(@ok(h.query_by_label(POPUP_CONTENT)));

	Rect slider = h.get_by_role(SLIDER).rect();
	h.drag_at(slider.left_center());
	h.run_steps(3);
	h.hover_at(slider.center());
	h.run_steps(3);
	h.drop_at(slider.center());
	h.run();

	assert(value > 0.0f, "slider should have been dragged");
	assert(@ok(h.query_by_label(POPUP_CONTENT)), "dragging outside the popup should not close it");
}

struct CtrlClickCase
{
	OperatingSystem os;
	bool enabled;
	Modifiers modifiers;
	bool opens;
}

const String CTRL_CLICK_TARGET = "Control-click me";
const String CTRL_CLICK_MENU_ITEM = "Menu item";

<*
 On Mac, Control-click is a secondary click (unless turned off in `InputOptions`),
 so it opens context menus.
*>
fn void ctrl_click_opens_context_menu_on_mac()
{
	CtrlClickCase[*] cases = {
		{ MAC, true, modifiers::CTRL, true },
		{ MAC, true, modifiers::NONE, false },
		{ MAC, false, modifiers::CTRL, false }, // switched off in `InputOptions`
		{ WINDOWS, true, modifiers::CTRL, false },
	};
	foreach (c : cases)
	{
		Harness* harness = helpers::harness_builder().with_os(c.os).build_ui(fn (Ui* ui, void* u) {
			ui.add(&&label::new(CTRL_CLICK_TARGET).sense(egui::SENSE_CLICK))
				.context_menu(fn (Ui* ui, void* u) { ui.label(CTRL_CLICK_MENU_ITEM); });
		});
		defer harness.free();
		harness.ctx.options().input_options.ctrl_click_is_secondary_on_mac = c.enabled;
		harness.run();
		Pos2 pos = harness.get_by_label(CTRL_CLICK_TARGET).rect().center();

		// Press with Control held, then let go of Control before releasing, like a real user.
		harness.event(event::pointer_moved(pos));
		harness.event(event::modifiers_changed(c.modifiers));
		harness.event(event::pointer_button(pos, PRIMARY, true, c.modifiers));
		harness.run_steps(3);
		harness.event(event::modifiers_changed(modifiers::NONE));
		harness.event(event::pointer_button(pos, PRIMARY, false, modifiers::NONE));
		harness.run();

		assert(@ok(harness.query_by_label(CTRL_CLICK_MENU_ITEM)) == c.opens, "%s with ctrl %s, switch enabled: %s",
			c.os, c.modifiers.ctrl, c.enabled);
	}
}

// =====================================================================================================================
// Helpers (not tests)

module egui_kittest_accesskit_test::helpers;
import egui, egui_kittest, emath, ecolor, epaint, std::io, std::collections::map, std::collections::list, egui_extras;

<*
 The handle rect is the split position expanded by the grab radius,
 so track the center of the strip.
*>
fn float left_panel_split_pos(Harness* h)
{
	Rect rect = h.get_by_role_and_label(SPLITTER, "Resize panel").rect();
	return (rect.min.x + rect.max.x) * 0.5f;
}

<*
 A bare `Context` with AccessKit enabled and the output of its last frame (its AccessKit update is `update()`).
 Rust: `ctx.run_ui(RawInput::default(), ..)` followed by reading `output.platform_output.accesskit_update`.
*>
struct SingleFrame
{
	Context ctx;
	RawInput raw;
	FullOutput output; // the output of the last frame (valid until the next `run`)
}

<* A new frame runner (free with `free`); animations are off, as in Rust's `accesskit_output_single_egui_frame`. *>
fn SingleFrame* new_frame()
{
	SingleFrame* f = alloc::new(mem, SingleFrame);
	f.ctx.init();
	// Disable animations, so we do not need to wait for animations to end to see the result.
	f.ctx.all_styles_mut(fn (Style* style, void* u) { style.animation_time = 0.0f; });
	f.ctx.enable_accesskit();
	f.raw.init(mem);
	return f;
}

<* Run a single frame of `run_ui` on a new context. Rust: `accesskit_output_single_egui_frame`. *>
fn SingleFrame* single_frame(UiFn run_ui, void* user = null)
{
	SingleFrame* f = new_frame();
	f.run(run_ui, user);
	return f;
}

<* Run one frame. Rust: `ctx.run_ui(..)` (and `validated_tree`: the tree structure is checked). *>
fn void SingleFrame.run(&self, UiFn run_ui, void* user = null)
{
	self.output = self.ctx.run_ui(&self.raw, run_ui, user);
	self.raw.clear_events(mem);
	assert(self.output.platform_output.has_accesskit_update, "Missing accesskit update");
	assert_valid_tree_structure(self.update());
}

<* The AccessKit update of the last frame. *>
fn AccessKitTreeUpdate* SingleFrame.update(&self) => &self.output.platform_output.accesskit_update;

<* Rust: `ctx.options_mut(|options| options.max_passes = n)`. *>
fn void SingleFrame.set_max_passes(&self, usz n)
{
	self.ctx.options_mut(fn (egui::Options* o, void* n) { o.max_passes = *(usz*)n; }, &n);
}

fn void SingleFrame.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
	alloc::free(mem, self);
}

fn usz SingleFrame.count_role(&self, Role role)
{
	usz n = 0;
	foreach (&e : self.update().nodes) if (e.node.role() == role) n++;
	return n;
}

<* The first node with this role. *>
fn AccessKitNode*? SingleFrame.find_role(&self, Role role)
{
	foreach (&e : self.update().nodes) if (e.node.role() == role) return &e.node;
	return egui_kittest::NO_NODE~;
}

<* The first node with this label (Rust: `node.label() == Some(label)`). *>
fn AccessKitNode*? SingleFrame.find_label(&self, String label)
{
	foreach (&e : self.update().nodes) if (@ok(e.node.label()) && e.node.label()!! == label) return &e.node;
	return egui_kittest::NO_NODE~;
}

<* The node with this id. *>
fn AccessKitNode*? SingleFrame.find_id(&self, AccessKitNodeId id)
{
	foreach (&e : self.update().nodes) if (e.id == id) return &e.node;
	return egui_kittest::NO_NODE~;
}

<* The first TEXT_INPUT with this value. *>
fn AccessKitNode*? SingleFrame.find_text_input(&self, String value)
{
	foreach (&e : self.update().nodes)
	{
		if (e.node.role() == TEXT_INPUT && @ok(e.node.value()) && e.node.value()!! == value) return &e.node;
	}
	return egui_kittest::NO_NODE~;
}

<* Rust: `has_child_recursively`. *>
fn bool SingleFrame.has_child_recursively(&self, AccessKitNodeId parent, AccessKitNodeId child)
{
	AccessKitNode* p = self.find_id(parent) ?? null;
	assert(p, "Parent does not exist.");
	foreach (c : p.children())
	{
		if (c == child || self.has_child_recursively(c, child)) return true;
	}
	return false;
}

<* Rust: `assert_button_exists`. *>
fn void SingleFrame.assert_button_exists(&self, String label, AccessKitNodeId parent)
{
	foreach (&e : self.update().nodes)
	{
		if (e.node.is_hidden() || e.node.role() != BUTTON || (e.node.label() ?? "") != label) continue;
		assert(self.has_child_recursively(parent, e.id), "Node is not a child of the given parent.");
		return;
	}
	unreachable("No visible button with that label exists.");
}

<* Rust: `assert_window_exists`. *>
fn AccessKitNodeId SingleFrame.assert_window_exists(&self, String title, AccessKitNodeId parent)
{
	foreach (&e : self.update().nodes)
	{
		if (e.node.is_hidden() || e.node.role() != WINDOW || (e.node.label() ?? "") != title) continue;
		assert(self.has_child_recursively(parent, e.id), "Node is not a child of the given parent.");
		return e.id;
	}
	unreachable("No visible window with that title exists.");
}

<* Check unique IDs, valid focus, and that every node has exactly one path from the root. Rust: `assert_valid_tree_structure`. *>
fn void assert_valid_tree_structure(AccessKitTreeUpdate* tree)
{
	HashMap{ulong, AccessKitNode*} nodes;
	nodes.init(tmem);
	foreach (&e : tree.nodes) nodes.set((ulong)e.id, &e.node);
	assert(nodes.len() == tree.nodes.len(), "duplicate IDs");
	assert(nodes.has_key((ulong)tree.focus), "dangling focus");
	assert(tree.has_tree, "tree metadata");
	HashMap{ulong, bool} visited;
	visited.init(tmem);
	List{AccessKitNodeId} pending;
	pending.init(tmem);
	pending.push(tree.tree.root);
	while (pending.len())
	{
		AccessKitNodeId id = pending.pop()!!;
		assert(!visited.has_key((ulong)id), "cycle or multiple parents");
		visited.set((ulong)id, true);
		AccessKitNode* node = nodes.get((ulong)id) ?? null;
		assert(node, "dangling child");
		foreach (c : node.children()) pending.push(c);
	}
	assert(visited.len() == nodes.len(), "unreachable nodes");
}

struct LabelCount
{
	String label;
	usz count;
}

<* Rust: `check_node_counts` (with `count_labels`). *>
fn void SingleFrame.check_node_counts(&self, LabelCount[] expected)
{
	HashMap{String, usz} counts;
	counts.init(tmem);
	foreach (&e : self.update().nodes)
	{
		if (e.node.role() == TEXT_RUN) continue; // Text runs repeat the text of their parent
		String? text = e.node.label() ?? e.node.value();
		if (catch text) continue;
		counts.set(text, (counts.get(text) ?? 0) + 1);
	}
	DString found;
	found.init(tmem);
	counts.@each(; String k, usz v) { found.appendf("(\"%s\", %d) ", k, v); };
	assert(counts.len() == expected.len, "Unexpected accessibility node labels: %s", found);
	foreach (e : expected)
	{
		usz n = counts.get(e.label) ?? 0;
		assert(n == e.count, "Unexpected accessibility node labels: %s", found);
	}
}

<* Assert the accessible name of every node with the given role. Rust: `names_of(harness, role) == [...]`. *>
fn void assert_names(Harness* h, Role role, String[] expected)
{
	egui_kittest::Node[] nodes = h.get_all_by_role(role);
	assert(nodes.len == expected.len, "expected %d %s nodes, found %d", expected.len, role, nodes.len);
	foreach (i, n : nodes)
	{
		String? label = n.label();
		assert(@ok(label) && label!! == expected[i], "node %d: expected name \"%s\", got \"%s\"", i, expected[i], label ?? "<none>");
	}
}

<* Rust (popup.rs): `pointer_button`. *>
fn void pointer_button(Harness* h, Pos2 pos, PointerButton button, bool pressed)
{
	h.event(event::pointer_moved(pos));
	h.event(event::pointer_button(pos, button, pressed, modifiers::NONE));
}

<*
 Press, hold for a few frames, then release, like a real user would.

 `Node.click` sends press and release in the same frame,
 which hides bugs where press and release are handled differently.
*>
fn void slow_click(Harness* h, Pos2 pos, PointerButton button)
{
	pointer_button(h, pos, button, true);
	h.run_steps(3);
	pointer_button(h, pos, button, false);
	h.run();
}

<* Short frames, so that press-hold-release is still a click. Rust (popup.rs): `harness_builder`. *>
fn HarnessBuilder harness_builder() => harness::builder().with_size({ 500, 300 }).with_step_dt(1.0f / 60.0f);

<* Add the result of a snapshot to `results`. Rust: `results.add(harness.try_snapshot(name))`. *>
fn void SnapshotResults.add_result(&self, Harness* h, String name)
{
	SnapshotError error;
	(void)h.try_snapshot(name, &error);
	self.add(&error);
}

<*
 A menu button with an image and a text. Inside a menu it is a submenu button. Rust: `Ui::menu_image_text_button`
 (the C3 `Ui.menu_image_text_button` always shows a popup toggled by clicking, also inside a menu, so the menu
 tests use this faithful port of the Rust function instead).
*>
fn InnerResponse menu_image_text_button(Ui* ui, ImageSource image, String title, UiFn add_contents, void* user = null)
{
	if (egui::is_in_menu(ui))
	{
		return sub_menu_button::from_button(button::image_and_text(image, title).right_text(sub_menu_button::arrow_atom()))
			.ui(ui, add_contents, user);
	}
	return menu_button::from_button(button::image_and_text(image, title)).ui(ui, add_contents, user);
}

<* The menu of menu.rs. *>
struct TestMenu
{
	MenuConfig config;
	bool checked;
}

fn void TestMenu.ui(&self, Ui* ui)
{
	ui.vertical(fn (Ui* ui, void* m) {
		TestMenu* menu = m;
		menu_bar::new().config(menu.config).ui(ui, fn (Ui* ui, void* m) {
			sides::new().show(ui, fn (Ui* ui, void* m) {
				ui.menu_button("Menu A", fn (Ui* ui, void* m) {
					TestMenu* menu = m;
					ui.button("Button in Menu A");
					ui.menu_button("Submenu A", fn (Ui* ui, void* m) {
						for (int i = 0; i < 4; i++) ui.button(string::tformat("Button %d in Submenu A", i));
					});
					menu_image_text_button(ui, egui::@include_image("../src/eframe/data/icon.png"), "Submenu B with icon", fn (Ui* ui, void* m) {
						ui.button("Button in Submenu B");
					});
					sub_menu_button::new("Submenu C (CloseOnClickOutside)")
						.config(menu_config::new().close_behavior(CLOSE_ON_CLICK_OUTSIDE))
						.ui(ui, fn (Ui* ui, void* m) {
							TestMenu* menu = m;
							ui.button("Button in Submenu C");
							ui.checkbox(&menu.checked, "Checkbox in Submenu C");
							ui.menu_button("Submenu D", fn (Ui* ui, void* m) {
								if (ui.button("Button in Submenu D (close on click)").clicked()) ui.close();
							});
						}, menu);
				}, m);
				menu_image_text_button(ui, egui::@include_image("../src/eframe/data/icon.png"), "Menu B with icon", fn (Ui* ui, void* m) {
					ui.button("Button in Menu B");
				});
				ui.button("Menu Button");
				ui.menu_button("Menu C", fn (Ui* ui, void* m) { ui.button("Button in Menu C"); });
			}, m, fn (Ui* ui, void* m) {
				ui.label("Some other label");
			}, m);
		}, m);
	}, self);
}

<* Rust: `TestMenu::into_harness` (the harness borrows the menu as its state). *>
fn Harness* TestMenu.into_harness(&self)
{
	return harness::builder().with_size({ 500, 300 }).build_ui_state(fn (Ui* ui, void* menu) {
		egui_extras::install_image_loaders(ui.ctx);
		((TestMenu*)menu).ui(ui);
	}, self);
}

module egui_kittest_accesskit_test::helpers::test_menu;
import egui, egui_kittest_accesskit_test::helpers;

fn TestMenu new(MenuConfig config) => { .config = config };

<* Helpers of the menu_focus.rs tests. *>
module egui_kittest_accesskit_test::menu_focus;
import egui, egui_kittest, emath;

<* The state of `navigation_menu`: whether the menu is a context menu, and the entries that gained focus. *>
struct NavState
{
	bool context_menu;
	String[8] gained;
	usz gained_len;
}

<* An entry of the navigation menu that records when it gains focus. *>
fn void nav_item(Ui* ui, NavState* state, String label) @private
{
	if (ui.button(label).gained_focus() && state.gained_len < state.gained.len) state.gained[state.gained_len++] = label;
}

<* The contents of the navigation menu. *>
fn void nav_menu_contents(Ui* ui, void* data) @private
{
	NavState* state = data;
	nav_item(ui, state, "First item");
	ui.add_enabled(false, &&button::new("Disabled item"));
	nav_item(ui, state, "Second item");
	ui.menu_button("Submenu", fn (Ui* ui, void* u) {
		ui.button("First child");
		ui.menu_button("Nested submenu", fn (Ui* ui, void* u) {
			ui.button("Nested item");
		});
		ui.button("Last child");
	});
	nav_item(ui, state, "Last item");
}

<* A menu over a grid of background buttons. The state collects entries that gained focus. *>
fn Harness* navigation_menu(NavState* state)
{
	return harness::builder().with_size({ 500, 400 }).build_ui_state(fn (Ui* ui, void* data) {
		for (int row = 0; row < 12; row++)
		{
			for (int col = 0; col < 5; col++)
			{
				Rect rect = rect::from_min_size({ col * 100.0f, row * 30.0f }, { 90, 20 });
				ui.put(rect, &&button::new(string::tformat("Behind %d %d", row, col)));
			}
		}
		ui.scope_builder(ui_builder::new().max_rect(rect::from_min_size({ 150, 90 }, { 100, 20 })), fn (Ui* ui, void* data) {
			NavState* state = data;
			if (state.context_menu)
			{
				Response menu = ui.button("Menu");
				menu.context_menu(&nav_menu_contents, state);
			}
			else
			{
				ui.menu_button("Menu", &nav_menu_contents, state);
			}
		}, data);
	}, state);
}

fn void focus(Harness* h, String label)
{
	h.get_by_label_contains(label).focus();
	h.run();
}

fn void press(Harness* h, Key key)
{
	h.key_press(key);
	h.run();
}

fn bool is_focused(Harness* h, String label) => h.get_by_label_contains(label).is_focused();

fn bool is_shown(Harness* h, String label) => @ok(h.query_by_label(label));

fn void open_navigation_menu(Harness* h)
{
	focus(h, "Menu");
	press(h, ENTER);
}

<* The layer of the focused widget. *>
fn LayerId focused_layer(Harness* h)
{
	Id id = h.ctx.memory().focused()!!;
	return h.ctx.read_response(id)!!.layer_id;
}
