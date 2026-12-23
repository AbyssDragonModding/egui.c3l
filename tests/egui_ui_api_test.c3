module egui_ui_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// ---------------------------------------------------------------------------
// Harness

struct Harness
{
	Context ctx;
	RawInput raw;
	double time;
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

fn FullOutput Harness.frame(&self, ContextFn run_ui = null, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui ? run_ui : fn (Context* ctx, void* user) {}, user);
	self.raw.clear_events(mem);
	return out;
}

fn void layout_horizontal_placement() @test
{
	assert(layout::left_to_right(CENTER).horizontal_placement() == MIN);
	assert(layout::right_to_left(CENTER).horizontal_placement() == MAX);
	assert(layout::top_down(CENTER).horizontal_placement() == CENTER);
}

// ---------------------------------------------------------------------------
// UiBuilder / new_child / scope_builder

struct ScopeTest
{
	Id parent_scope;
	Id parent_unique;
	Id child_scope;
	Id child_unique;
	Id explicit_scope;
	Id explicit_unique;
	Id widget_parent;
	bool child_parent_is_parent;
	bool sizing;
	bool disabled_enabled;
	Rect scope_rect;
	Rect label_rect;
	Response scope_response;
}

fn void scope_builder_ids_and_stack() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ScopeTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ScopeTest* t = user;
				t.parent_scope = ui.scope_id();
				t.parent_unique = ui.unique_id();
				t.scope_response = ui.scope_builder(ui_builder::new().id_salt("abc").sense(egui::SENSE_CLICK), fn (Ui* ui, void* user) {
					ScopeTest* t = user;
					t.child_scope = ui.scope_id();
					t.child_unique = ui.unique_id();
					t.child_parent_is_parent = ui.stack().parent.unique_id == t.parent_unique;
					t.widget_parent = ui.label("hi").parent_id();
					t.label_rect = ui.min_rect();
				}, t).response;
				Ui child = ui.new_child(ui_builder::new().scope_id(id::new("explicit")).sizing_pass().disabled());
				t.explicit_scope = child.scope_id();
				t.explicit_unique = child.unique_id();
				t.sizing = child.is_sizing_pass();
				t.disabled_enabled = child.is_enabled();
			}, user);
		}, &t);
		assert(t.child_scope == t.parent_scope.with_salt(id_salt::new("abc")), "scope id from the salt");
		assert(t.child_unique != t.child_scope, "unique id also depends on the auto id");
		assert(t.child_parent_is_parent, "stack parent");
		assert(t.widget_parent == t.child_unique, "widget parent id is the Ui's unique id");
		assert(t.scope_response.id == t.child_unique, "scope response is the child Ui's");
		assert(t.scope_response.sense.click, "scope senses what the builder asked");
		assert(t.scope_response.rect.contains_rect(t.label_rect), "scope rect covers its contents");
		assert(t.explicit_scope == id::new("explicit") && t.explicit_unique == t.explicit_scope);
		assert(t.sizing && !t.disabled_enabled);
	};
}

fn void scope_increments_auto_id_once() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ulong[2] salts;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ulong[2]* s = user;
				(*s)[0] = ui.next_auto_id_salt;
				ui.scope(fn (Ui* ui, void* user) { ui.label("a"); ui.label("b"); });
				(*s)[1] = ui.next_auto_id_salt;
			}, user);
		}, &salts);
		assert(salts[1] == salts[0] + 1, "scope is like one allocate_space");
	};
}

// ---------------------------------------------------------------------------
// UiStack, UiTags, closable

fn void ui_tags_and_stack_info() @test
{
	int value = 42;
	UiStackInfo info = ui_stack_info::new(WINDOW).with_tag("plain").with_tag_value("v", &value);
	assert(info.tags.contains("plain") && info.tags.contains("v") && !info.tags.contains("x"));
	assert(!@ok(info.tags.get_any("plain")), "tag without value");
	int* v = info.tags.get_downcast("v", int)!!;
	assert(*v == 42);
	assert(!@ok(info.tags.get_downcast("v", float)), "wrong type");
	assert(UiKind.WINDOW.is_area() && !UiKind.WINDOW.is_panel());
	assert(UiKind.LEFT_PANEL.is_panel() && !UiKind.FRAME.is_area());

	UiStack root = { .info = ui_stack_info::new(CENTRAL_PANEL) };
	root.info.frame.fill_ = color32::from_rgb(10, 20, 30);
	UiStack mid = { .parent = &root, .info = ui_stack_info::new(SCROLL_AREA) };
	UiStack leaf = { .parent = &mid };
	assert(!@ok(leaf.kind()) && mid.kind()!! == SCROLL_AREA);
	assert(leaf.contained_in(CENTRAL_PANEL) && !leaf.contained_in(WINDOW));
	assert(root.is_root_ui() && !leaf.is_root_ui() && root.is_panel_ui());
	assert(leaf.bg_color() == color32::from_rgb(10, 20, 30), "bg color from an ancestor");
	UiStackIterator it = leaf.iter();
	usz n = 0;
	while (try node = it.next()) n++;
	assert(n == 3);
}

struct CloseTest
{
	bool should_close;
	bool will_parent_close;
	bool response_close;
}

fn void ui_close_reaches_closable_parent() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CloseTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				CloseTest* t = user;
				Ui closable = ui.new_child(ui_builder::new().closable());
				closable.scope(fn (Ui* ui, void* user) {
					CloseTest* t = user;
					ui.close();
					t.will_parent_close = ui.will_parent_close();
				}, t);
				t.should_close = closable.should_close();
				t.response_close = closable.remember_min_rect().should_close();
			}, user);
		}, &t);
		assert(t.should_close && t.will_parent_close && t.response_close);
	};
}

// ---------------------------------------------------------------------------
// Enabled / visible

struct EnabledTest
{
	Response disabled;
	Response invisible;
	Response normal;
	bool visible_inside;
	sz shapes_before;
	sz shapes_after;
}

fn void add_enabled_and_visible_ui() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		EnabledTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				EnabledTest* t = user;
				ui.add_enabled_ui(false, fn (Ui* ui, void* user) {
					EnabledTest* t = user;
					t.disabled = ui.button("x");
				}, t);
				t.shapes_before = ui.ctx.layer_shapes(ui.layer_id()).len();
				ui.add_visible_ui(false, fn (Ui* ui, void* user) {
					EnabledTest* t = user;
					t.invisible = ui.button("y");
					t.visible_inside = ui.is_visible();
				}, t);
				t.shapes_after = ui.ctx.layer_shapes(ui.layer_id()).len();
				t.normal = ui.button("z");
			}, user);
		}, &t);
		assert(!t.disabled.enabled && t.disabled.visible());
		assert(!t.invisible.enabled && !t.invisible.visible() && !t.visible_inside);
		assert(t.shapes_after == t.shapes_before, "invisible widgets paint nothing");
		assert(t.normal.enabled && t.normal.visible());
		assert(t.normal.rect.min.y > t.invisible.rect.max.y, "invisible widgets still take space");
	};
}

struct VisibilityTest
{
	Response hidden;      // a button in an invisible Ui
	Response hidden_ui;   // the invisible Ui itself
	Response add_visible; // a button added with `add_visible(false, ..)`
	Response shown;
	Response union_;      // shown.union_(hidden)
	Response reread;      // `Response.interact` on the hidden button
}

<*
 Rust: `WidgetRect::visible` / `Flags::VISIBLE` (`visible: !invisible && ui.is_visible()` in `Ui::new`, and
 `ui.is_visible()` in `Ui::interact`): widgets of an invisible Ui are recorded as invisible, and are not exposed to
 accessibility (no widget info, no AccessKit node data).
*>
fn void invisible_widgets_are_recorded_and_hidden_from_accessibility() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		VisibilityTest t;
		FullOutput out = h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				VisibilityTest* t = user;
				t.hidden_ui = ui.scope_builder(ui_builder::new().invisible(), fn (Ui* ui, void* user) {
					VisibilityTest* t = user;
					t.hidden = ui.button("hidden");
					t.reread = t.hidden.interact(egui::SENSE_CLICK);
				}, t).response;
				t.add_visible = ui.add_visible(false, &&button::new("add_visible"));
				t.shown = ui.button("shown");
				t.union_ = t.shown.union_(t.hidden);
			}, user);
		}, &t);
		assert(!t.hidden.visible() && !t.hidden.flags().visible);
		assert(!t.hidden_ui.visible(), "the invisible Ui itself is invisible");
		assert(!t.add_visible.visible());
		assert(!t.reread.visible(), "Response.interact keeps the visibility");
		assert(t.shown.visible() && t.shown.flags().visible);
		assert(t.union_.visible(), "a union is visible if any part is (VISIBLE | VISIBLE)");

		// The widget rects of the pass.
		WidgetRect* hidden = h.ctx.widgets_cur.get(t.hidden.id)!!;
		WidgetRect* shown = h.ctx.widgets_cur.get(t.shown.id)!!;
		assert(!hidden.visible() && shown.visible());
		assert(!h.ctx.is_accesskit_visible(t.hidden.id) && h.ctx.is_accesskit_visible(t.shown.id));
		Response? read = h.ctx.read_response(t.hidden.id);
		assert(@ok(read) && !(read!!).visible(), "read_response knows the visibility");

		// Only visible widgets are exposed to accessibility.
		assert(@ok(h.ctx.widgets_cur.info(t.shown.id)));
		assert(!@ok(h.ctx.widgets_cur.info(t.hidden.id)), "an invisible widget has no widget info");
		assert(!@ok(h.ctx.widgets_cur.info(t.add_visible.id)));
		assert(node_of(&out, t.hidden.id) == null);
		assert(node_of(&out, t.shown.id) != null);
	};
}

// ---------------------------------------------------------------------------
// Columns, Sides, Grid

struct ColumnsTest
{
	Rect[3] rects;
	Rect after;
}

fn void columns_side_by_side() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		ColumnsTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				ColumnsTest* t = user;
				ui.columns(3, fn (Ui[] cols, void* user) {
					ColumnsTest* t = user;
					foreach (i, &c : cols) t.rects[i] = c.label("col").rect;
				}, t);
				ui.columns_const(2, fn (Ui[] cols, void* user) {
					cols[0].label("a");
					cols[1].label("b");
				});
				t.after = ui.label("after").rect;
			}, user);
		}, &t);
		assert(t.rects[0].max.x < t.rects[1].min.x && t.rects[1].max.x < t.rects[2].min.x);
		assert(t.rects[0].min.y == t.rects[1].min.y);
		assert(t.after.min.y > t.rects[0].max.y, "cursor advanced past the columns");
	};
}

struct SidesTest
{
	Rect left;
	Rect right;
	Rect avail;
}

fn void sides_left_and_right() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SidesTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				SidesTest* t = user;
				t.avail = ui.available_rect_before_wrap();
				sides::new().show(ui, fn (Ui* ui, void* user) { ((SidesTest*)user).left = ui.label("Left").rect; }, t,
					fn (Ui* ui, void* user) { ((SidesTest*)user).right = ui.button("Right").rect; }, t);
			}, user);
		}, &t);
		assert(math::abs(t.left.min.x - t.avail.min.x) < 1.0f, "left side at the left edge");
		assert(math::abs(t.right.max.x - t.avail.max.x) < 1.0f, "right side at the right edge");
	};
}

struct GridApiTest
{
	Rect[4] cells;
	bool wraps;
}

fn void grid_builder_options() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		GridApiTest t;
		ContextFn f = fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				grid::new(7).num_columns(2).max_col_width(300).spacing({ 20, 10 }).start_row(1).striped(true).show(ui, fn (Ui* ui, void* user) {
					GridApiTest* t = user;
					t.wraps = ui.wrap_mode() == WRAP;
					t.cells[0] = ui.label("a").rect;
					t.cells[1] = ui.label("b").rect;
					ui.end_row();
					t.cells[2] = ui.label("ccccccccc").rect;
					t.cells[3] = ui.label("d").rect;
					ui.end_row();
				}, user);
			}, user);
		};
		h.frame(f, &t);
		h.frame(f, &t);
		assert(t.wraps, "max_col_width makes text wrap");
		assert(t.cells[1].min.x == t.cells[3].min.x, "columns aligned");
		assert(t.cells[1].min.x - t.cells[2].max.x >= 19.0f, "spacing between columns");
		assert(t.cells[2].min.y - t.cells[0].max.y >= 9.0f, "spacing between rows");
	};
}

// ---------------------------------------------------------------------------
// Response

fn void response_flags_and_rect() @test
{
	Response r = { .rect = rect::from_min_size({ 1, 2 }, { 3, 4 }), .enabled = true, .hovered_ = true };
	assert(r.flags().enabled && r.flags().hovered && r.flags().visible && !r.flags().dragged);
	assert(!@ok(r.intrinsic_size()));
	r.set_intrinsic_size({ 5, 6 });
	assert(r.intrinsic_size()!! == (Vec2){ 5, 6 });
	assert(!r.should_close());
	r.set_close();
	assert(r.should_close() && r.flags().close);
	Response moved = r.with_new_rect(rect::from_min_size({ 0, 0 }, { 1, 1 }));
	assert(moved.rect.max.x == 1 && moved.id == r.id);
	InnerResponse ir = inner_response::new(&r, moved);
	assert(ir.inner == &r);
}

struct DndTest
{
	bool dropped;
	int payload;
	Response zone;
}

fn void dnd_drop_zone_runs() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		DndTest t;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				DndTest* t = user;
				ui.dnd_drag_source(id::new("item"), 5, fn (Ui* ui, void* user) { ui.label("drag me"); });
				t.zone = ui.dnd_drop_zone(int, frame::new(), fn (Ui* ui, void* user) { ui.label("drop here"); }, null, &t.payload, &t.dropped).response;
			}, user);
		}, &t);
		assert(!t.dropped && t.zone.rect.width() > 0);
	};
}

// ---------------------------------------------------------------------------
// Painter

fn void painter_invisible_and_layer() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.frame(fn (Context* ctx, void* user) {
			Painter p = painter::new(ctx, layer_id::background(), ctx.screen_rect());
			sz before = ctx.layer_shapes(p.layer_id).len();
			p.circle_filled({ 10, 10 }, 5, color32::RED);
			assert(ctx.layer_shapes(p.layer_id).len() == before + 1);
			p.shrink_clip_rect(rect::from_min_size({ 0, 0 }, { 50, 50 }));
			assert(p.clip_rect.max.x == 50);
			Painter q = p.with_layer_id(layer_id::debug());
			assert(q.layer_id.order == DEBUG);
			p.set_invisible();
			assert(!p.is_visible());
			p.circle_filled({ 10, 10 }, 5, color32::RED);
			assert(ctx.layer_shapes(p.layer_id).len() == before + 1, "invisible painter paints nothing");
			Rect r = q.debug_text({ 100, 100 }, emath::LEFT_TOP, color32::WHITE, "debug");
			assert(r.width() > 0);
			usz count;
			q.for_each_shape(fn (ClippedShape* s, void* user) { (*(usz*)user)++; }, &count);
			assert(count >= 2, "text background and text");
		});
	};
}

fn void delayed_highlight_strength() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		float[3] s;
		h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				float[3]* s = user;
				Id id = id::new("line");
				(*s)[0] = ui.delayed_highlight(id, ACTIVE, INSTANT);
				(*s)[1] = ui.delayed_highlight(id, IDLE, INSTANT);
				Stroke idle = { 1.0f, color32::GRAY };
				(*s)[2] = ui.resize_line_stroke(id, ACTIVE, idle).width;
			}, user);
		}, &s);
		assert(s[0] == 1.0f && s[1] == 0.0f && s[2] > 0.0f);
	};
}

// ---------------------------------------------------------------------------
// Accessibility: name_inputs / label_inputs_by / UiBuilder accessibility options

struct NameInputsTest
{
	Id unnamed;
	Id named;
	Id label;
	Id drag;
	usz first;
	usz count;
	Id[] unnamed_ids;
}

<* The AccessKit node of a widget in the tree update of a pass (null if none). *>
fn AccessKitNode* node_of(FullOutput* out, Id id)
	=> out.platform_output.has_accesskit_update ? out.platform_output.accesskit_update.node(id.accesskit_id()) : null;

fn void ui_name_inputs_names_only_unnamed_inputs() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		NameInputsTest t;
		FullOutput out = h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				NameInputsTest* t = user;
				ui.label("Not an input");
				ui.name_inputs("Mystery", fn (Ui* ui, void* user) {
					NameInputsTest* t = user;
					t.unnamed = ui.button("").id;
					t.named = ui.button("Named").id;
					ui.label("A label is not an input");
				}, t);
			}, user);
		}, &t);
		AccessKitNode* e = node_of(&out, t.unnamed);
		assert(e && (e.label() ?? "") == "Mystery");
		AccessKitNode* n = node_of(&out, t.named);
		assert(n && (n.label() ?? "") == "Named", "a named button keeps its own name");
	};
}

fn void ui_label_inputs_by_labels_unnamed_inputs() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		NameInputsTest t;
		FullOutput out = h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				NameInputsTest* t = user;
				ui.horizontal(fn (Ui* ui, void* user) {
					NameInputsTest* t = user;
					t.label = ui.label("Opacity").id;
					ui.label_inputs_by(t.label, fn (Ui* ui, void* user) {
						NameInputsTest* t = user;
						float v;
						t.drag = drag_value::new(&v).ui(ui).id;
					}, t);
				}, t);
			}, user);
		}, &t);
		AccessKitNode* e = node_of(&out, t.drag);
		assert(e && e.labelled_by().len == 1 && e.labelled_by()[0] == t.label.accesskit_id() && !@ok(e.label()));
	};
}

fn void ui_unnamed_inputs_added_since_counts_the_layer() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		NameInputsTest t;
		// Without AccessKit there are no nodes, so nothing is unnamed.
		for (int pass = 0; pass < 2; pass++)
		{
			if (pass == 1) h.ctx.enable_accesskit();
			h.frame(fn (Context* ctx, void* user) {
				panel::central().show(ctx, fn (Ui* ui, void* user) {
					NameInputsTest* t = user;
					ui.button("Before");
					t.first = ui.widget_count_in_layer();
					t.unnamed = ui.button("").id;
					ui.button("Named");
					bool b;
					ui.checkbox(&b, "");
					t.count = ui.widget_count_in_layer();
					t.unnamed_ids = ui.unnamed_inputs_added_since(t.first);
				}, user);
			}, &t);
			assert(t.count == t.first + 3, "%s %s", t.first, t.count);
			if (pass == 0) assert(t.unnamed_ids.len == 0);
		}
		assert(t.unnamed_ids.len == 2, "the empty button and the empty checkbox: %s", t.unnamed_ids.len);
		assert(t.unnamed_ids[0] == t.unnamed);
	};
}

fn void ui_builder_accessibility_label_and_role() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		Id[2] ids;
		FullOutput out = h.frame(fn (Context* ctx, void* user) {
			panel::central().show(ctx, fn (Ui* ui, void* user) {
				Id[2]* ids = user;
				(*ids)[0] = ui.scope_builder(ui_builder::new().accessibility_label("Toolbox"), fn (Ui* ui, void* u) {
					ui.button("Hammer");
				}).response.id;
				(*ids)[1] = ui.scope_builder(ui_builder::new().accessibility_role(ALERT), fn (Ui* ui, void* u) {}).response.id;
			}, user);
		}, &ids);
		AccessKitNode* e = node_of(&out, ids[0]);
		assert(e && (e.label() ?? "") == "Toolbox");
		AccessKitNode* r = node_of(&out, ids[1]);
		assert(r && r.role() == ALERT);
	};
}

// ---------------------------------------------------------------------------
// Context.begin_pass: the input asks for a repaint (Rust: `viewport.input.wants_repaint_after()`)

fn void input_events_request_a_repaint() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		// Settle: nothing asks for a repaint once there is no input.
		h.frame();
		h.frame();
		FullOutput idle = h.frame();
		assert(idle.viewport_output.repaint_delay == double::inf, "%s", idle.viewport_output.repaint_delay);

		// An event (here: text typed with nothing focused) wants an immediate repaint, as in Rust.
		h.raw.events.push(event::text("x".copy(mem)));
		FullOutput busy = h.frame();
		assert(busy.viewport_output.repaint_delay == 0.0, "%s", busy.viewport_output.repaint_delay);
	};
}
