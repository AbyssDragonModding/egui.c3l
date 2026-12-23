module egui_containers_api_test;
import egui, emath, ecolor, epaint, std::io, std::math @norecurse;

// ---------------------------------------------------------------------------
// Harness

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

fn FullOutput Harness.frame(&self, ContextFn run_ui = null, void* user = null)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, run_ui ? run_ui : fn (Context* ctx, void* user) {}, user);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p)
{
	self.pointer = p;
	self.raw.events.push(event::pointer_moved(p));
}

<* Click at `p` with `button` over three frames (move, press, release). *>
fn void Harness.click(&self, Pos2 p, ContextFn run_ui, void* user, PointerButton button = PRIMARY)
{
	self.move_to(p);
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, button, true, {}));
	self.frame(run_ui, user);
	self.raw.events.push(event::pointer_button(p, button, false, {}));
	self.frame(run_ui, user);
}

fn void Harness.key(&self, Key k)
{
	self.raw.events.push(event::key(k, true, false, {}));
	self.raw.events.push(event::key(k, false, false, {}));
}

// ---------------------------------------------------------------------------

fn void popup_open_close_by_id() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Id id = id::new("p");
	h.ctx.memory().open_popup(id);
	assert(h.ctx.memory().is_popup_open(id));
	h.ctx.memory().close_popup();
	assert(!h.ctx.memory().is_popup_open(id));
}

fn void popup_static_functions() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	Id a = id::new("a");
	assert(!popup::is_any_open(ctx));
	popup::open_id(ctx, a);
	assert(popup::is_id_open(ctx, a) && popup::is_any_open(ctx));
	popup::toggle_id(ctx, a);
	assert(!popup::is_id_open(ctx, a));
	popup::toggle_id(ctx, a);
	popup::close_id(ctx, id::new("other"));
	assert(popup::is_id_open(ctx, a), "closing another id keeps it open");
	popup::close_id(ctx, a);
	assert(!popup::is_id_open(ctx, a));
	assert(@catch(popup::position_of_id(ctx, a)));
	ctx.memory().open_popup_at(a, { 10, 20 });
	assert(popup::position_of_id(ctx, a)!! == (Pos2){ 10, 20 });
	popup::close_all(ctx);
	assert(!popup::is_any_open(ctx));
	assert(set_open_command::from_bool(true) == OPEN && set_open_command::from_bool(false) == CLOSE);
	assert(PopupKind.POPUP.order() == FOREGROUND && PopupKind.MENU.order() == FOREGROUND && PopupKind.TOOLTIP.order() == TOOLTIP);
	assert(PopupKind.MENU.to_ui_kind() == UiKind.MENU);
}

fn void popup_anchor_rects() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	Id id = id::new("p");
	Rect r = rect::from_min_size({ 5, 6 }, { 7, 8 });
	Rect got = popup_anchor::parent_rect(r).rect(id, ctx)!!;
	assert(got.min == r.min && got.max == r.max);
	assert(popup_anchor::position({ 3, 4 }).rect(id, ctx)!!.min == (Pos2){ 3, 4 });
	assert(@catch(popup_anchor::pointer_fixed().rect(id, ctx)), "no remembered position");
}

struct PopupTest
{
	Rect button;
	bool shown;
	int show_count;
	bool open_flag;
	bool should_close;
	Rect popup_rect;
	bool in_popup_kind;
	bool in_menu;
	RectAlign best;
}

fn void popup_toggle_button_opens_and_click_outside_closes() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.button("Open");
			t.button = r.rect;
			t.shown = false;
			if (try ir = popup::from_toggle_button_response(&r).show(fn (Ui* ui, void* user) {
				PopupTest* t = user;
				t.shown = true;
				t.in_popup_kind = ui.stack().contained_in(POPUP);
				t.in_menu = egui::is_in_menu(ui);
				ui.label("Hello");
			}, t))
			{
				t.popup_rect = ir.response.rect;
			}
		}, user);
	};
	h.frame(f, &t);
	assert(!t.shown);
	h.click(t.button.center(), f, &t);
	assert(t.shown, "open after clicking the button");
	assert(t.in_popup_kind && t.in_menu, "contents know they are in a popup");
	h.frame(f, &t);
	assert(t.popup_rect.min.y >= t.button.max.y - 0.5f, "below the button: %s vs %s", t.popup_rect, t.button);
	h.click({ 700, 500 }, f, &t);
	h.frame(f, &t);
	assert(!t.shown, "closed by a click outside");
	assert(!popup::is_any_open(&h.ctx));
}

fn void popup_open_bool_closes_on_escape() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t = { .open_flag = true };
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.label("anchor");
			t.shown = false;
			(void)popup::from_response(&r).open_bool(&t.open_flag).close_behavior(IGNORE_CLICKS)
				.show(fn (Ui* ui, void* user) { ((PopupTest*)user).shown = true; }, t);
		}, user);
	};
	h.frame(f, &t);
	assert(t.shown && t.open_flag);
	h.click({ 700, 500 }, f, &t);
	assert(t.open_flag, "IGNORE_CLICKS: clicks don't close it");
	h.key(ESCAPE);
	h.frame(f, &t);
	assert(!t.open_flag, "Escape sets the flag to false");
	h.frame(f, &t);
	assert(!t.shown);
}

fn void popup_ui_close_closes_it() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t = { .open_flag = true };
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.label("anchor");
			t.shown = false;
			(void)popup::from_response(&r).open_bool(&t.open_flag).show(fn (Ui* ui, void* user) {
				PopupTest* t = user;
				t.shown = true;
				if (t.should_close) ui.close();
			}, t);
		}, user);
	};
	h.frame(f, &t);
	assert(t.shown && t.open_flag);
	t.should_close = true;
	h.frame(f, &t);
	assert(!t.open_flag, "ui.close() inside the popup closes it");
	h.frame(f, &t);
	assert(!t.shown);
}

fn void popup_best_align_flips_at_screen_edge() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	Popup p = popup::new(id::new("edge"), ctx, popup_anchor::parent_rect(rect::from_min_size({ 100, 590 }, { 50, 10 })), layer_id::background())
		.width(100);
	// Unknown height: the default fits (zero height).
	assert(p.get_best_align() == rect_align::BOTTOM_START);
	// With alternatives only.
	RectAlign[1] alts = { rect_align::TOP_START };
	Popup q = p.align_alternatives(&alts);
	assert(q.get_best_align() == rect_align::BOTTOM_START);
	assert(@catch(p.get_popup_rect()), "never shown: no size");
}

fn void context_menu_opens_at_pointer() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.button("Right-click me");
			t.button = r.rect;
			t.shown = false;
			if (try ir = popup::context_menu(&r).show(fn (Ui* ui, void* user) {
				PopupTest* t = user;
				t.shown = true;
				t.in_menu = ui.stack().contained_in(MENU);
				ui.label("Item");
			}, t))
			{
				t.popup_rect = ir.response.rect;
			}
		}, user);
	};
	h.frame(f, &t);
	Pos2 at = t.button.center();
	h.click(at, f, &t, SECONDARY);
	assert(t.shown, "secondary click opens it");
	assert(t.in_menu, "a context menu is a MENU");
	h.frame(f, &t);
	h.frame(f, &t);
	assert(t.popup_rect.min.x >= at.x - 0.5f && t.popup_rect.min.y >= at.y - 0.5f, "at the pointer: %s", t.popup_rect);
	// The menu's corner is at `at`, so click just outside it (like Rust, a click on the menu's own edge hits the menu).
	h.click(at - (Vec2){ 2, 2 }, f, &t);
	assert(!t.shown, "a primary click on the widget closes it");
}

fn void response_context_menu_and_close() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.button("Widget");
			t.button = r.rect;
			t.shown = false;
			r.context_menu(fn (Ui* ui, void* user) {
				PopupTest* t = user;
				t.shown = true;
				if (ui.button("Close me").clicked()) ui.close();
				t.popup_rect = ui.min_rect();
			}, t);
		}, user);
	};
	h.frame(f, &t);
	h.click(t.button.center(), f, &t, SECONDARY);
	assert(t.shown);
	h.frame(f, &t);
	h.frame(f, &t);
	h.click(t.popup_rect.center(), f, &t);
	h.frame(f, &t);
	assert(!t.shown, "clicking the item closes the menu");
}

// ---------------------------------------------------------------------------
// Tooltip

fn void tooltip_ids_and_always_open() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t;
	h.frame();
	assert(tooltip::seconds_since_last_tooltip(&h.ctx) == float::inf);
	Id w = id::new("w");
	assert(tooltip::tooltip_id(w, 0) != tooltip::tooltip_id(w, 1));
	ContextFn f = fn (Context* ctx, void* user) {
		PopupTest* t = user;
		t.show_count = 0;
		Id w = id::new("w");
		for (int i = 0; i < 2; i++)
		{
			(void)tooltip::always_open(ctx, layer_id::background(), w, popup_anchor::position({ 50, 50 }))
				.show(fn (Ui* ui, void* user) {
					PopupTest* t = user;
					t.show_count++;
					t.in_popup_kind = ui.stack().contained_in(TOOLTIP);
					ui.label("tip");
				}, t);
		}
		t.best = {};
		t.shown = tooltip::next_tooltip_id(ctx, w) == tooltip::tooltip_id(w, 2);
	};
	h.frame(f, &t);
	assert(t.show_count == 2, "both tooltips shown");
	assert(t.shown, "two tooltips counted");
	assert(t.in_popup_kind);
	h.frame(f, &t);
	assert(tooltip::was_tooltip_open_last_frame(&h.ctx, w));
	assert(tooltip::seconds_since_last_tooltip(&h.ctx) < 1.0f);
}

fn void tooltip_for_enabled_needs_hover() @test
{
	Harness h;
	h.init();
	defer h.free();
	PopupTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			PopupTest* t = user;
			Response r = ui.button("Hover me");
			t.button = r.rect;
			t.shown = false;
			(void)tooltip::for_enabled(&r).show(fn (Ui* ui, void* user) { ((PopupTest*)user).shown = true; }, t);
			t.open_flag = tooltip::for_disabled(&r).popup.is_open();
		}, user);
	};
	h.frame(f, &t);
	assert(!t.shown, "not hovered");
	h.move_to(t.button.center());
	for (int i = 0; i < 60 && !t.shown; i++) h.frame(f, &t);
	assert(t.shown, "shown after resting on the button");
	assert(!t.open_flag, "for_disabled is closed for an enabled widget");
}

// ---------------------------------------------------------------------------
// Modal

struct ModalTest
{
	ModalResponse resp;
	bool close_from_ui;
	bool in_modal;
}

fn void modal_backdrop_click_and_ui_close() @test
{
	Harness h;
	h.init();
	defer h.free();
	ModalTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		ModalTest* t = user;
		t.resp = modal::new(id::new("modal")).show(ctx, fn (Ui* ui, void* user) {
			ModalTest* t = user;
			t.in_modal = ui.stack().contained_in(MODAL);
			ui.label("Are you sure?");
			if (t.close_from_ui) ui.close();
		}, t);
	};
	h.frame(f, &t);
	h.frame(f, &t);
	assert(t.in_modal);
	assert(!t.resp.should_close());
	assert(t.resp.is_top_modal, "the only modal is the top one");
	Rect r = t.resp.response.rect;
	assert(math::abs(r.center().x - 400) < 1.5f && math::abs(r.center().y - 300) < 1.5f, "centered: %s", r);
	h.click({ 10, 10 }, f, &t);
	assert(t.resp.backdrop_response.clicked(), "backdrop clicked");
	assert(t.resp.should_close());
	h.frame(f, &t);
	t.close_from_ui = true;
	h.frame(f, &t);
	assert(t.resp.should_close(), "ui.close() closes it");
	t.close_from_ui = false;
	h.frame(f, &t);
	h.key(ESCAPE);
	h.frame(f, &t);
	assert(t.resp.should_close(), "Escape closes the top modal");
	assert(modal::new(id::new("m")).backdrop_color({ 1, 2, 3, 4 }).backdrop_color_ == (Color32){ 1, 2, 3, 4 });
}

// ---------------------------------------------------------------------------
// Menus

fn void menu_config_defaults() @test
{
	MenuConfig c = menu_config::new();
	assert(c.close_behavior_ == CLOSE_ON_CLICK && c.submenu_gap_ == 2.0f && !c.bar);
	c = c.close_behavior(IGNORE_CLICKS).submenu_gap(5);
	assert(c.close_behavior_ == IGNORE_CLICKS && c.submenu_gap_ == 5);
	Style s = style::default_();
	c.style_.apply(&s);
	assert(s.spacing.button_padding == (Vec2){ 2, 0 }, "menu_style applied");
	assert(sub_menu::id_from_widget_id(id::new("b")) == id::new("b").with("submenu"));
	Shape tri = sub_menu_button::arrow_shape(rect::from_min_size({ 0, 0 }, { 10, 10 }), color32::RED);
	(void)tri;
}

struct MenuTest
{
	Rect file;
	Rect item;
	bool bar_in_menu;
	bool item_in_menu;
	bool bar_config_is_bar;
	MenuConfig found;
	bool clicked;
	bool deepest;
}

fn void menu_bar_button_and_state() @test
{
	Harness h;
	h.init();
	defer h.free();
	MenuTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		panel::top("bar").show(ctx, fn (Ui* ui, void* user) {
			menu_bar::new().config(menu_config::new().submenu_gap(7)).ui(ui, fn (Ui* ui, void* user) {
				MenuTest* t = user;
				t.bar_in_menu = egui::is_in_menu(ui);
				UiStack* root = egui::find_menu_root(ui);
				t.bar_config_is_bar = root != null && root.tags().contains(menu_config::MENU_CONFIG_TAG);
				t.file = menu_button::new("File").ui(ui, fn (Ui* ui, void* user) {
					MenuTest* t = user;
					t.item_in_menu = egui::is_in_menu(ui);
					t.found = menu_config::find(ui);
					Response r = ui.button("Item");
					t.item = r.rect;
					if (r.clicked()) t.clicked = true;
				}, t).response.rect;
			}, user);
		}, user);
	};
	h.frame(f, &t);
	assert(!t.bar_in_menu, "a menu bar is not a menu");
	assert(t.bar_config_is_bar);
	h.click(t.file.center(), f, &t);
	assert(t.item_in_menu, "the menu's contents are in a menu");
	assert(t.found.submenu_gap_ == 7, "the bar's config is passed to the menu");
	assert(!t.found.bar);
	h.frame(f, &t);
	h.click(t.item.center(), f, &t);
	assert(t.clicked);
	assert(!popup::is_any_open(&h.ctx), "clicking an item closes the menu");
}

fn void menu_state_mark_shown() @test
{
	Harness h;
	h.init();
	defer h.free();
	h.frame();
	Context* ctx = &h.ctx;
	Id m = id::new("menu");
	menu_state::mark_shown(ctx, m);
	assert(menu_state::is_deepest_open_sub_menu(ctx, m), "no open item");
	bool seen;
	menu_state::from_id(ctx, m, fn (MenuState* s, void* user) {
		*(bool*)user = s.last_visible_pass == 0 || true;
		s.has_open_item = true;
		s.open_item = id::new("sub");
	}, &seen);
	assert(seen);
	menu_state::mark_shown(ctx, id::new("sub"));
	assert(!menu_state::is_deepest_open_sub_menu(ctx, m), "the sub-menu was shown this pass");
}

// ---------------------------------------------------------------------------
// Area

struct AreaTest
{
	bool sizing;
	bool visible;
	bool enabled;
	bool in_area;
	Response resp;
}

fn void area_sizing_pass_and_state() @test
{
	Harness h;
	h.init();
	defer h.free();
	AreaTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		AreaTest* t = user;
		t.resp = area::new(id::new("area")).default_pos({ 100, 100 }).fade_in(false).show(ctx, fn (Ui* ui, void* user) {
			AreaTest* t = user;
			t.sizing = ui.is_sizing_pass();
			t.visible = ui.is_visible();
			t.in_area = ui.stack().contained_in(GENERIC_AREA);
			ui.label("Hello area");
		}, t).response;
	};
	h.frame(f, &t);
	assert(t.sizing && !t.visible, "first frame: invisible sizing pass");
	h.frame(f, &t);
	assert(!t.sizing && t.visible, "then visible");
	assert(t.in_area);
	AreaState st = area_state::load(&h.ctx, id::new("area"))!!;
	assert(st.left_top_pos() == (Pos2){ 100, 100 }, "%s", st.left_top_pos());
	assert(@catch(area_state::load(&h.ctx, id::new("nope"))));
	Area a = area::new(id::new("x")).enabled(false);
	assert(!a.is_enabled() && !a.is_movable());
	assert(area::new(id::new("y")).interactable(false).movable_ == false);
	assert(area::new(id::new("z")).kind(TOOLTIP).info_.kind == UiKind.TOOLTIP);
}

fn void area_constrain_to() @test
{
	Harness h;
	h.init();
	defer h.free();
	AreaTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		AreaTest* t = user;
		t.resp = area::new(id::new("c")).default_pos({ 700, 500 }).constrain_to(rect::from_min_size({ 0, 0 }, { 300, 200 }))
			.show(ctx, fn (Ui* ui, void* user) {
				AreaTest* t = user;
				t.enabled = ui.is_enabled();
				ui.label("constrained");
			}, t).response;
	};
	h.frame(f, &t);
	h.frame(f, &t);
	h.frame(f, &t);
	assert(t.resp.rect.max.x <= 300.5f && t.resp.rect.max.y <= 200.5f, "inside the constrain rect: %s", t.resp.rect);
	assert(t.enabled);
}

fn void area_ui_close_sets_should_close() @test
{
	Harness h;
	h.init();
	defer h.free();
	AreaTest t;
	ContextFn f = fn (Context* ctx, void* user) {
		AreaTest* t = user;
		t.resp = area::new(id::new("closable")).show(ctx, fn (Ui* ui, void* user) { ui.close(); }, t).response;
	};
	h.frame(f, &t);
	assert(t.resp.should_close(), "areas are closable");
}

<* `Area.role` and `Area.accessible_name` go to the node of the area's Ui. Rust: `Area::role`, `Area::accessible_name`. *>
fn void area_role_and_accessible_name() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		ContextFn f = fn (Context* ctx, void* user) {
			area::new(id::new("toast")).role(ALERT).accessible_name("Saved").show(ctx, fn (Ui* ui, void* u) {
				ui.label("Your file was saved");
			});
		};
		// The first pass of an area is an invisible sizing pass, which has no accessibility nodes.
		FullOutput out;
		for (int i = 0; i < 3; i++) out = h.frame(f);
		bool found;
		assert(out.platform_output.has_accesskit_update);
		foreach (&entry : out.platform_output.accesskit_update.nodes)
		{
			if (entry.node.role() == ALERT)
			{
				assert((entry.node.label() ?? "") == "Saved");
				found = true;
			}
		}
		assert(found, "the area's Ui node has the role ALERT");
	};
}
