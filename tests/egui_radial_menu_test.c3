module egui_radial_menu_test;
import egui, emath, epaint, ecolor, std::math @norecurse;

// RadialMenu (a C3 extension, not in egui): opening, picking by angle, the dead zone, hold / click modes,
// cancelling, disabled items, fitting on screen, nested pies, arrow keys and AccessKit.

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

fn FullOutput Harness.frame(&self, MenuTest* t)
{
	self.time += 1.0 / 60.0;
	self.raw.time = self.time;
	FullOutput out = self.ctx.run(&self.raw, &menu_frame, t);
	self.raw.clear_events(mem);
	return out;
}

fn void Harness.move_to(&self, Pos2 p) => self.raw.events.push(event::pointer_moved(p));
fn void Harness.press(&self, Pos2 p, PointerButton b = PRIMARY)
{
	self.raw.events.push(event::pointer_moved(p));
	self.raw.events.push(event::pointer_button(p, b, true, {}));
}
fn void Harness.release(&self, Pos2 p, PointerButton b = PRIMARY) => self.raw.events.push(event::pointer_button(p, b, false, {}));
fn void Harness.key(&self, Key k, bool pressed) => self.raw.events.push(event::key(k, pressed, false, {}));

<* Click at `p`: press in one frame, release in the next. *>
fn void Harness.click(&self, MenuTest* t, Pos2 p)
{
	self.press(p);
	self.frame(t);
	self.release(p);
	self.frame(t);
}

// ---------------------------------------------------------------------------
// The menu under test

const Pos2 CENTER = { 400, 300 };
const float DIST = 60; // between the inner (28) and the outer (110) radius

<* The point `DIST` from `CENTER` at the mid-angle of item `i` of `n`. *>
fn Pos2 at_item(usz i, usz n, float dist = DIST, Pos2 c = CENTER)
{
	float a = radial_menu::mid_angle(i, n);
	return c + (Vec2){ math::cos(a), math::sin(a) } * dist;
}

struct MenuTest
{
	RadialMenu menu;
	RadialMenuItem[] items;
	bool open_now;   // call `open_at(open_pos)` before `show` this frame
	Pos2 open_pos;
	RadialMenuResponse r;
	int picks;
	usz[egui::RADIAL_MENU_MAX_DEPTH + 1] last_path;
	usz last_path_len;
	int cancels;
	bool with_widget;  // a clickable rect under the menu, around `CENTER`
	int widget_clicks;
}

fn void menu_frame(Context* ctx, void* user)
{
	MenuTest* t = user;
	if (t.with_widget)
	{
		panel::central().show(ctx, fn (Ui* ui, void* user) {
			MenuTest* t = user;
			Rect r = rect::from_center_size(CENTER, { 400, 400 });
			if (ui.allocate_rect(r, egui::SENSE_CLICK).clicked()) t.widget_clicks++;
		}, t);
	}
	if (t.open_now)
	{
		t.menu.open_at(ctx, t.open_pos);
		t.open_now = false;
	}
	t.r = t.menu.show(ctx, t.items);
	if (t.r.has_picked)
	{
		t.picks++;
		usz[] path = t.r.picked_path();
		t.last_path[:path.len] = path[..];
		t.last_path_len = path.len;
	}
	if (t.r.cancelled) t.cancels++;
}

RadialMenuItem[2] sub_items = { { .label = "Circle" }, { .label = "Square" } };

fn RadialMenuItem[4] four_items()
{
	return {
		radial_menu_item::new("Cut").icon("C"),
		radial_menu_item::new("Shapes").sub_items(&sub_items),
		radial_menu_item::new("Paste").enabled(false),
		radial_menu_item::new("Undo"),
	};
}

fn void open_click_menu(Harness* h, MenuTest* t, Pos2 at = CENTER)
{
	t.open_now = true;
	t.open_pos = at;
	h.frame(t);
}

// ---------------------------------------------------------------------------
// Geometry

<* Every item owns the wedge around its mid-angle, for 1 to 12 items, up to both of its edges. *>
fn void radial_menu_item_at_follows_angle() @test
{
	for (usz n = 1; n <= 12; n++)
	{
		float step = (float)math::PI * 2.0f / (float)n;
		for (usz i = 0; i < n; i++)
		{
			foreach (da : (float[]){ 0.0f, -0.49f * step, 0.49f * step })
			{
				float a = radial_menu::mid_angle(i, n) + da;
				Vec2 off = (Vec2){ math::cos(a), math::sin(a) } * 50.0f;
				usz got = radial_menu::item_at(off, n, 28.0f)!!;
				assert(got == i, "n=%d i=%d da=%f: got %d", n, i, da, got);
			}
		}
	}
	// Item 0 is at the top, the next one clockwise (to the right).
	assert(radial_menu::item_at({ 0, -50 }, 4, 28.0f)!! == 0);
	assert(radial_menu::item_at({ 50, 0 }, 4, 28.0f)!! == 1);
	assert(radial_menu::item_at({ 0, 50 }, 4, 28.0f)!! == 2);
	assert(radial_menu::item_at({ -50, 0 }, 4, 28.0f)!! == 3);
}

<* Across angle 0 / 2π (from the centre of item 0 at the top) and across ±π (atan2's seam, on the left). *>
fn void radial_menu_wraps_around() @test
{
	// Just left and just right of straight up: both item 0 (the wedge spans the start angle).
	assert(radial_menu::item_at({ -1, -50 }, 4, 28.0f)!! == 0);
	assert(radial_menu::item_at({ 1, -50 }, 4, 28.0f)!! == 0);
	// Just above and below straight left: both item 3 (atan2 jumps from π to -π there).
	assert(radial_menu::item_at({ -50, -0.01f }, 4, 28.0f)!! == 3);
	assert(radial_menu::item_at({ -50, 0.01f }, 4, 28.0f)!! == 3);
	// With 8 items, the last one sits just left of the top.
	assert(radial_menu::item_at({ -30, -50 }, 8, 28.0f)!! == 7);
	assert(radial_menu::item_at({ 30, -50 }, 8, 28.0f)!! == 1);
	assert(radial_menu::angle_difference(0.1f, (float)math::PI * 2.0f) < 0.11f);
}

fn void radial_menu_dead_zone_selects_nothing() @test
{
	assert(!@ok(radial_menu::item_at({ 0, 0 }, 4, 28.0f)));
	assert(!@ok(radial_menu::item_at({ 20, -10 }, 4, 28.0f)));
	assert(@ok(radial_menu::item_at({ 0, -29 }, 4, 28.0f)));
	assert(!@ok(radial_menu::item_at({ 0, -50 }, 0, 28.0f)), "no items, no wedge");
}

fn void radial_menu_fit_center() @test
{
	Rect screen = rect::from_min_size({ 0, 0 }, { 800, 600 });
	assert(radial_menu::fit_center({ 400, 300 }, 114, screen) == (Pos2){ 400, 300 });
	assert(radial_menu::fit_center({ 10, 10 }, 114, screen) == (Pos2){ 114, 114 });
	assert(radial_menu::fit_center({ 795, 590 }, 114, screen) == (Pos2){ 686, 486 });
	// Too small on an axis: centred on it.
	assert(radial_menu::fit_center({ 10, 10 }, 400, screen) == (Pos2){ 400, 300 });
}

// ---------------------------------------------------------------------------
// Behaviour

fn void radial_menu_open_at_point() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		h.frame(&t);
		assert(!t.r.is_open && !t.menu.is_open(&h.ctx));
		open_click_menu(&h, &t);
		assert(t.r.is_open && t.menu.is_open(&h.ctx) && radial_menu::is_open(&h.ctx, id::new("rm")));
		assert(t.r.center == CENTER, "center %s", t.r.center);
		assert(t.picks == 0 && t.cancels == 0);
		// It stays open.
		h.frame(&t);
		h.frame(&t);
		assert(t.r.is_open);
		t.menu.close(&h.ctx);
		h.frame(&t);
		assert(!t.r.is_open);
	};
}

<* The hovered item follows the pointer's angle, for each of N items. *>
fn void radial_menu_hover_follows_pointer() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[6] items;
		foreach (&it : items) *it = radial_menu_item::new("Item");
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		for (usz i = 0; i < 6; i++)
		{
			h.move_to(at_item(i, 6));
			h.frame(&t);
			assert(t.r.hovered()!! == i, "item %d: hovered %d", i, t.r.hovered() ?? 99);
		}
		// Beyond the outer radius the angle still selects.
		h.move_to(at_item(2, 6, 250));
		h.frame(&t);
		assert(t.r.hovered()!! == 2);
		// The dead zone selects nothing.
		h.move_to(CENTER + (Vec2){ 10, 5 });
		h.frame(&t);
		assert(!@ok(t.r.hovered()));
		assert(t.r.is_open);
	};
}

fn void radial_menu_pick_by_click() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		// The click that opens the menu (press and release in the opening frame) is not a pick.
		h.press(CENTER);
		h.release(CENTER);
		open_click_menu(&h, &t);
		assert(t.r.is_open && t.picks == 0 && t.cancels == 0);

		h.click(&t, at_item(3, 4));
		assert(t.picks == 1, "picks %d", t.picks);
		assert(t.last_path_len == 1 && t.last_path[0] == 3);
		assert(!t.r.is_open && !t.menu.is_open(&h.ctx));
	};
}

fn void radial_menu_pick_by_release_in_hold_mode() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).open_on_secondary_press(), .items = &items };
		h.frame(&t);
		// A primary press does not open it.
		h.press(CENTER);
		h.frame(&t);
		h.release(CENTER);
		h.frame(&t);
		assert(!t.r.is_open);

		h.press(CENTER, SECONDARY);
		h.frame(&t);
		assert(t.r.is_open && t.r.center == CENTER);
		h.move_to(at_item(0, 4));
		h.frame(&t);
		assert(t.r.hovered()!! == 0 && t.r.is_open, "still held: not picked");
		h.release(at_item(0, 4), SECONDARY);
		h.frame(&t);
		assert(t.picks == 1 && t.last_path[0] == 0 && t.last_path_len == 1);
		assert(!t.r.is_open);
	};
}

fn void radial_menu_hold_key() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).hold_key(Q), .items = &items };
		h.move_to({ 200, 200 });
		h.frame(&t);
		h.key(Q, true);
		h.frame(&t);
		assert(t.r.is_open && t.r.center == (Pos2){ 200, 200 }, "opens at the pointer");
		h.move_to(at_item(3, 4, DIST, { 200, 200 }));
		h.frame(&t);
		h.key(Q, false);
		h.frame(&t);
		assert(t.picks == 1 && t.last_path[0] == 3);
	};
}

fn void radial_menu_cancel_with_escape() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		h.move_to(at_item(0, 4));
		h.frame(&t);
		h.key(ESCAPE, true);
		h.frame(&t);
		assert(!t.r.is_open && t.cancels == 1 && t.picks == 0);
	};
}

fn void radial_menu_cancel_by_release_in_dead_zone() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).open_on_secondary_press(), .items = &items };
		h.frame(&t);
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(1, 4));
		h.frame(&t);
		h.move_to(CENTER + (Vec2){ 5, 5 });
		h.frame(&t);
		h.release(CENTER + (Vec2){ 5, 5 }, SECONDARY);
		h.frame(&t);
		assert(!t.r.is_open && t.cancels == 1 && t.picks == 0);

		// In click mode, a click in the dead zone cancels too (at the top level).
		open_click_menu(&h, &t);
		h.click(&t, CENTER);
		assert(!t.r.is_open && t.cancels == 2 && t.picks == 0);
	};
}

fn void radial_menu_disabled_items_not_pickable() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items(); // item 2 ("Paste") is disabled
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).open_on_secondary_press(), .items = &items };
		open_click_menu(&h, &t);
		h.click(&t, at_item(2, 4));
		assert(t.picks == 0 && t.r.is_open, "a click on a disabled item does nothing");
		assert(t.r.hovered()!! == 2, "it is still hovered");

		// Releasing a hold over it closes without a pick.
		t.menu.close(&h.ctx);
		h.frame(&t);
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(2, 4));
		h.frame(&t);
		h.release(at_item(2, 4), SECONDARY);
		h.frame(&t);
		assert(t.picks == 0 && !t.r.is_open && t.cancels == 1);

		// The arrow keys skip it: down (item 2's direction) selects a neighbour.
		open_click_menu(&h, &t);
		h.key(ARROW_DOWN, true);
		h.frame(&t);
		usz sel = t.r.hovered()!!;
		assert(sel == 1 || sel == 3, "selected %d", sel);
	};
}

fn void radial_menu_center_shifted_near_edge() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t, { 10, 590 });
		assert(t.r.center == (Pos2){ 114, 486 }, "center %s", t.r.center); // radius 110 + margin 4
		// Angles are measured from the shifted centre.
		h.move_to(at_item(1, 4, DIST, t.r.center));
		h.frame(&t);
		assert(t.r.hovered()!! == 1);
		t.menu = t.menu.radius(50).margin(0);
		h.frame(&t);
		assert(t.r.center == (Pos2){ 50, 550 }, "center %s", t.r.center);
	};
}

fn void radial_menu_nested_pie() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items(); // item 1 ("Shapes") opens { "Circle", "Square" }
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		h.click(&t, at_item(1, 4));
		assert(t.picks == 0 && t.r.is_open && t.r.depth == 1, "the sub-pie is open");
		// A click in the dead zone goes back up.
		h.click(&t, CENTER);
		assert(t.r.is_open && t.r.depth == 0 && t.cancels == 0);
		h.click(&t, at_item(1, 4));
		assert(t.r.depth == 1);
		h.move_to(at_item(1, 2));
		h.frame(&t);
		assert(t.r.hovered()!! == 1);
		h.click(&t, at_item(1, 2));
		assert(t.picks == 1 && t.last_path_len == 2 && t.last_path[0] == 1 && t.last_path[1] == 1,
		       "path len %d", t.last_path_len);
		assert(!t.r.is_open);

		// Releasing a hold over a parent opens its pie in click mode.
		t.menu = t.menu.open_on_secondary_press();
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(1, 4));
		h.frame(&t);
		h.release(at_item(1, 4), SECONDARY);
		h.frame(&t);
		assert(t.r.is_open && t.r.depth == 1 && t.picks == 1);
		h.click(&t, at_item(0, 2));
		assert(t.picks == 2 && t.last_path[0] == 1 && t.last_path[1] == 0);
	};
}

fn void radial_menu_arrow_keys() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		h.key(ARROW_LEFT, true);
		h.frame(&t);
		assert(t.r.hovered()!! == 3);
		h.key(ARROW_LEFT, false);
		h.key(ARROW_UP, true);
		h.frame(&t);
		assert(t.r.hovered()!! == 0);
		h.key(ENTER, true);
		h.frame(&t);
		assert(t.picks == 1 && t.last_path[0] == 0 && !t.r.is_open);
	};
}

fn void radial_menu_accesskit_menu_items() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).accessible_name("Tools"), .items = &items };
		open_click_menu(&h, &t);
		FullOutput out;
		for (int i = 0; i < 3; i++) out = h.frame(&t);
		assert(out.platform_output.has_accesskit_update);
		bool menu_found;
		int menu_items;
		bool paste_disabled;
		foreach (&entry : out.platform_output.accesskit_update.nodes)
		{
			if (entry.node.role() == MENU && (entry.node.label() ?? "") == "Tools") menu_found = true;
			if (entry.node.role() == MENU_ITEM)
			{
				menu_items++;
				if ((entry.node.label() ?? "") == "Paste") paste_disabled = entry.node.is_disabled();
			}
		}
		assert(menu_found, "a MENU node named Tools");
		assert(menu_items == 4, "menu items: %d", menu_items);
		assert(paste_disabled, "the disabled item is disabled");
	};
}

<* The menu paints on a foreground layer, tessellates to valid meshes, and keeps clicks from the UI below. *>
fn void radial_menu_paints_and_blocks_ui_below() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items, .with_widget = true };
		h.frame(&t);
		h.click(&t, CENTER + (Vec2){ 150, 100 });
		assert(t.widget_clicks == 1, "the widget is clickable while the menu is closed");

		sz closed_shapes = h.frame(&t).shapes.len();
		open_click_menu(&h, &t);
		h.move_to(at_item(0, 4));
		FullOutput out = h.frame(&t);
		assert(out.shapes.len() > closed_shapes + 8, "the ring, wedges and labels: %d vs %d shapes", out.shapes.len(), closed_shapes);
		assert(h.ctx.memory().areas.visible_last_frame({ FOREGROUND, id::new("rm") }), "on the menu's foreground layer");
		ClippedPrimitiveList prims = h.ctx.tessellate(out.shapes.array_view(), out.pixels_per_point);
		assert(prims.len() >= 1);
		foreach (&p : prims) assert(p.primitive.kind != MESH || p.primitive.mesh.is_valid());

		// A click beside the ring (and over the widget) is a pick by angle, not a click on the widget.
		h.click(&t, CENTER + (Vec2){ -150, 20 });
		assert(t.widget_clicks == 1, "widget clicks %d", t.widget_clicks);
		assert(t.picks == 1 && t.last_path[0] == 3, "picks %d", t.picks);  // left: item 3 ("Undo")
	};
}

<* Open the menu and let the open animation finish, so the ring is at full size. *>
fn FullOutput open_fully(Harness* h, MenuTest* t)
{
	open_click_menu(h, t);
	FullOutput out;
	for (int f = 0; f < 30; f++) out = h.frame(t);
	return out;
}

<*
 The ring band covers exactly `inner_radius` to `radius`: circle strokes are painted outside their radius (as in
 egui), so the band is a stroke of the inner circle, and its triangles stay within the ring.
*>
fn void radial_menu_ring_band_within_radii() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		h.frame(&t);
		FullOutput out = open_fully(&h, &t);
		float r_in = 28.0f;
		float r_out = 110.0f;

		ClippedShape* band = null;
		foreach (&cs : out.shapes.array_view())
		{
			if (cs.shape.kind == CIRCLE && math::abs(cs.shape.circle.stroke.width - (r_out - r_in)) < 0.01f) band = cs;
		}
		assert(band != null, "the band is one wide circle stroke");
		assert(math::abs(band.shape.circle.radius - r_in) < 0.01f, "stroke of the inner circle, radius %f", band.shape.circle.radius);

		ClippedShape[1] one = { *band };
		ClippedPrimitiveList prims = h.ctx.tessellate(&one, out.pixels_per_point);
		float lo = 1e9f;
		float hi = 0;
		foreach (&p : prims)
		{
			if (p.primitive.kind != MESH) continue;
			foreach (v : p.primitive.mesh.vertices.array_view())
			{
				float r = (v.pos - CENTER).length();
				lo = math::min(lo, r);
				hi = math::max(hi, r);
			}
		}
		// Allow for the feathering (about a pixel) on both edges.
		assert(lo > r_in - 1.5f && lo < r_in + 0.5f, "band starts at the inner radius: %f", lo);
		assert(hi < r_out + 1.5f && hi > r_out - 0.5f, "band ends at the outer radius: %f", hi);
	};
}

<* An item with an image paints the texture above its label, scaled with the open animation, dimmed when disabled. *>
fn void radial_menu_image_items() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		TextureId tex = texture_id::user(7);
		RadialMenuItem[3] items = {
			radial_menu_item::new("Sword").image(tex, { 32, 24 }),
			radial_menu_item::new("Shield").image(tex, { 32, 24 }).enabled(false),
			radial_menu_item::new("Bow").icon("B"),
		};
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		h.frame(&t);

		// While opening, the image is smaller than its full size.
		open_click_menu(&h, &t);
		FullOutput first = h.frame(&t);
		int found = 0;
		foreach (&cs : first.shapes.array_view())
		{
			if (cs.shape.kind != MESH || !cs.shape.mesh.texture_id.eq(tex)) continue;
			Rect r = cs.shape.mesh.calc_bounds();
			assert(r.width() < 32.0f && r.width() > 0.0f, "scaled while opening: %f", r.width());
			found++;
		}
		assert(found == 2, "both image items paint their image: %d", found);

		FullOutput out;
		for (int f = 0; f < 30; f++) out = h.frame(&t);
		Rect[2] rects;
		Color32[2] tints;
		found = 0;
		foreach (&cs : out.shapes.array_view())
		{
			if (cs.shape.kind != MESH || !cs.shape.mesh.texture_id.eq(tex)) continue;
			assert(found < 2);
			rects[found] = cs.shape.mesh.calc_bounds();
			tints[found] = cs.shape.mesh.vertices[0].color;
			found++;
		}
		assert(found == 2, "two images: %d", found);
		for (int k = 0; k < 2; k++)
		{
			assert(math::abs(rects[k].width() - 32.0f) < 0.01f && math::abs(rects[k].height() - 24.0f) < 0.01f,
			       "full size once open: %s", rects[k].size());
			Pos2 label_pos = at_item((usz)k, 3, 0.5f * (28.0f + 110.0f));
			assert(math::abs(rects[k].center().x - label_pos.x) < 0.01f, "centred on the wedge's mid-angle");
			assert(rects[k].center().y < label_pos.y, "above the label");
		}
		assert(tints[0].same_as(color32::WHITE), "an enabled item's image is untinted");
		assert(tints[1].a < 255, "a disabled item's image is dimmed");
	};
}

<* The rim round the ring is a thin circle of `RADIAL_MENU_RIM_WIDTH`, whatever the theme's border width. *>
fn void radial_menu_rim_is_thin() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.all_styles_mut(fn (Style* style, void* user) { style.visuals.window_stroke = stroke::new(6.0f, color32::RED); });
		RadialMenuItem[4] items = four_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		h.frame(&t);
		FullOutput out = open_fully(&h, &t);
		bool found = false;
		foreach (&cs : out.shapes.array_view())
		{
			if (cs.shape.kind != CIRCLE || math::abs(cs.shape.circle.radius - 110.0f) > 0.01f) continue;
			assert(cs.shape.circle.stroke.width == egui::RADIAL_MENU_RIM_WIDTH, "rim width %f", cs.shape.circle.stroke.width);
			assert(cs.shape.circle.stroke.color.same_as(color32::RED), "in the border colour");
			found = true;
		}
		assert(found, "the rim is painted");
	};
}
