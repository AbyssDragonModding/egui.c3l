module egui_radial_menu_test;
import egui, emath, epaint, ecolor, std::math @norecurse;

// RadialMenu (a C3 extension, not in egui): opening, picking by angle, the dead zone, hold / click modes,
// cancelling, disabled items, fitting on screen, nested sections (outer rings), arrow keys and AccessKit.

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

<* The point at the middle of item `i` of the ring that the sections `path` open (full size, centred on `CENTER`). *>
fn Pos2 at_ring_item(MenuTest* t, usz[] path, usz i, Pos2 c = CENTER)
{
	RadialMenuRing ring = t.menu.ring(t.items, path)!!;
	float a = ring.mid_angle(i);
	return c + (Vec2){ math::cos(a), math::sin(a) } * (0.5f * (ring.r_in + ring.r_out));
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
		assert(t.picks == 0 && t.r.is_open && t.r.depth == 1, "the outer ring is open");
		assert(t.r.open_path().len == 1 && t.r.open_path()[0] == 1);
		// A click in the dead zone goes back down a ring.
		h.click(&t, CENTER);
		assert(t.r.is_open && t.r.depth == 0 && t.cancels == 0);
		h.click(&t, at_item(1, 4));
		assert(t.r.depth == 1);
		h.move_to(at_ring_item(&t, { 1 }, 1));
		h.frame(&t);
		assert(t.r.hovered()!! == 1 && t.r.hovered_depth == 1 && t.r.depth == 1);
		h.click(&t, at_ring_item(&t, { 1 }, 1));
		assert(t.picks == 1 && t.last_path_len == 2 && t.last_path[0] == 1 && t.last_path[1] == 1,
		       "path len %d", t.last_path_len);
		assert(!t.r.is_open);

		// Releasing a hold over a section keeps its ring open, in click mode.
		t.menu = t.menu.open_on_secondary_press();
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(1, 4));
		h.frame(&t);
		assert(t.r.depth == 1, "hovering a section opens its ring");
		h.release(at_item(1, 4), SECONDARY);
		h.frame(&t);
		assert(t.r.is_open && t.r.depth == 1 && t.picks == 1);
		h.click(&t, at_ring_item(&t, { 1 }, 0));
		assert(t.picks == 2 && t.last_path[0] == 1 && t.last_path[1] == 0);
	};
}

// ---------------------------------------------------------------------------
// Nested sections (outer rings)

RadialMenuItem[3] polygon_items = { { .label = "Triangle" }, { .label = "Pentagon" }, { .label = "Hexagon" } };
RadialMenuItem[2] too_deep_items = { { .label = "Deeper" }, { .label = "Deepest" } };
RadialMenuItem[3] level2_items;
RadialMenuItem[5] level1_items;

<* Root: Cut, Shapes (a section), Copy. Shapes: Rect, Ellipse, Polygon (a section), Star, Line. Polygon: Triangle,
   Pentagon (with sub-items past the depth limit), Hexagon. *>
fn RadialMenuItem[3] nested_items()
{
	level2_items = {
		radial_menu_item::new("Triangle"),
		radial_menu_item::new("Pentagon").sub_items(&too_deep_items),
		radial_menu_item::new("Hexagon"),
	};
	level1_items = {
		radial_menu_item::new("Rect"),
		radial_menu_item::new("Ellipse"),
		radial_menu_item::section("Polygon", &level2_items),
		radial_menu_item::new("Star"),
		radial_menu_item::new("Line"),
	};
	return { radial_menu_item::new("Cut"), radial_menu_item::section("Shapes", &level1_items), radial_menu_item::new("Copy") };
}

<* An outer ring has one slice per sub-item; many sub-items spread round a full circle. *>
fn void radial_menu_sub_ring_slice_count() @test
{
	RadialMenuItem[3] items = nested_items();
	RadialMenu m = radial_menu::new(id::new("rm"));
	RadialMenuRing root = m.ring(&items, {})!!;
	assert(root.items.len == 3 && root.is_full());
	RadialMenuRing r1 = m.ring(&items, { 1 })!!;
	assert(r1.items.len == 5, "one slice per sub-item: %d", r1.items.len);
	assert(!r1.is_full());
	assert(math::abs(r1.r_in - (110.0f + egui::RADIAL_MENU_RING_GAP)) < 1e-4f && math::abs(r1.r_out - r1.r_in - 76.0f) < 1e-4f,
	       "just outside the root ring: %f..%f", r1.r_in, r1.r_out);
	RadialMenuRing r2 = m.ring(&items, { 1, 2 })!!;
	assert(r2.items.len == 3);
	assert(math::abs(r2.r_in - (r1.r_out + egui::RADIAL_MENU_RING_GAP)) < 1e-4f, "just outside ring 1");
	assert(!@ok(m.ring(&items, { 0 })), "a plain item opens no ring");
	assert(!@ok(m.ring(&items, { 7 })), "out of range");

	// The slice arc: the parent's, clamped to 30°..60°, at most 2π / n.
	float pi = (float)math::PI;
	assert(math::abs(radial_menu::sub_step(2.0f * pi / 3.0f, 5) - pi / 3.0f) < 1e-5f, "a wide parent: 60°");
	assert(math::abs(radial_menu::sub_step(pi / 12.0f, 3) - pi / 6.0f) < 1e-5f, "a narrow parent: 30°");
	assert(math::abs(radial_menu::sub_step(pi / 4.0f, 3) - pi / 4.0f) < 1e-5f, "in between: the parent's");
	assert(math::abs(radial_menu::sub_step(pi / 6.0f, 20) - 2.0f * pi / 20.0f) < 1e-5f, "20 items: a full circle");
	assert(radial_menu::sub_step(1.0f, 0) == 0.0f);

	RadialMenuItem[20] many;
	foreach (&it : many) *it = radial_menu_item::new("x");
	RadialMenuItem[1] root_many = { radial_menu_item::section("Many", &many) };
	RadialMenuRing full = m.ring(&root_many, { 0 })!!;
	assert(full.items.len == 20 && full.is_full(), "20 slices go all the way round");
	// Every direction picks one of them.
	for (int k = 0; k < 40; k++)
	{
		float a = (float)k * 2.0f * pi / 40.0f + 0.01f;
		assert(@ok(full.item_at({ math::cos(a), math::sin(a) })));
	}
}

<* The slices of an outer ring are centred on their section's angle, at every depth and for every parent. *>
fn void radial_menu_sub_ring_centred_on_parent() @test
{
	RadialMenuItem[3] items = nested_items();
	RadialMenu m = radial_menu::new(id::new("rm"));
	RadialMenuItem[3] kids = { { .label = "a" }, { .label = "b" }, { .label = "c" } };
	for (usz n = 1; n <= 8; n++)
	{
		RadialMenuItem[8] root;
		for (usz i = 0; i < n; i++) root[i] = radial_menu_item::section("s", &kids);
		for (usz i = 0; i < n; i++)
		{
			RadialMenuRing r = m.ring(root[:n], { i })!!;
			float parent = radial_menu::mid_angle(i, n);
			assert(math::abs(radial_menu::angle_difference(r.mid_angle(1), parent)) < 1e-4f, "n=%d i=%d: the middle slice", n, i);
			assert(math::abs(radial_menu::angle_difference(0.5f * (r.mid_angle(0) + r.mid_angle(2)), parent)) < 1e-4f);
			// The direction of the parent picks the middle slice; the next slice clockwise is item 2.
			Vec2 dir = { math::cos(parent), math::sin(parent) };
			assert(r.item_at(dir)!! == 1);
			float b = parent + r.step;
			assert(r.item_at({ math::cos(b), math::sin(b) })!! == 2);
			// Outside the arc: nothing.
			float out = parent + 2.0f * r.step;
			assert(!@ok(r.item_at({ math::cos(out), math::sin(out) })), "n=%d i=%d: outside the arc", n, i);
		}
	}
	// An even count straddles the parent: the two middle slices sit either side of it.
	RadialMenuRing r1 = m.ring(&items, { 1 })!!;
	assert(math::abs(radial_menu::angle_difference(r1.mid_angle(2), radial_menu::mid_angle(1, 3))) < 1e-4f);
	RadialMenuRing r2 = m.ring(&items, { 1, 2 })!!;
	assert(math::abs(radial_menu::angle_difference(r2.mid_angle(1), r1.mid_angle(2))) < 1e-4f, "level 2 centred on Polygon");
	RadialMenuItem[2] two = { { .label = "a" }, { .label = "b" } };
	RadialMenuItem[1] one_root = { radial_menu_item::section("s", &two) };
	RadialMenuRing re = m.ring(&one_root, { 0 })!!;
	assert(math::abs(radial_menu::angle_difference(0.5f * (re.mid_angle(0) + re.mid_angle(1)), radial_menu::START_ANGLE)) < 1e-4f);
}

<* Sections nest two levels below the root; sub-items further out are ignored, so the item there is a plain leaf. *>
fn void radial_menu_depth_limit() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[3] items = nested_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		assert(egui::RADIAL_MENU_MAX_DEPTH == 2);
		assert(@ok(t.menu.ring(&items, { 1, 2 })));
		assert(!@ok(t.menu.ring(&items, { 1, 2, 1 })), "no third outer ring");
		open_click_menu(&h, &t);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.move_to(at_ring_item(&t, { 1 }, 2));
		h.frame(&t);
		assert(t.r.depth == 2, "two rings open: %d", t.r.depth);
		h.move_to(at_ring_item(&t, { 1, 2 }, 1));  // "Pentagon", which has sub-items past the limit
		h.frame(&t);
		assert(t.r.depth == 2 && t.r.hovered_depth == 2 && t.r.hovered()!! == 1, "no third ring opens");
		h.click(&t, at_ring_item(&t, { 1, 2 }, 1));
		assert(t.picks == 1 && t.last_path_len == 3, "picked as a leaf: path len %d", t.last_path_len);
		assert(t.last_path[0] == 1 && t.last_path[1] == 2 && t.last_path[2] == 1);
		assert(radial_menu::item_at_path(&items, t.last_path[:t.last_path_len])!!.label == "Pentagon");
		assert(!t.r.is_open);
	};
}

<* Hovering a section opens its ring, hovering a plain item closes the rings outside its own. *>
fn void radial_menu_hover_opens_rings() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[3] items = nested_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		assert(t.r.depth == 0);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		assert(t.r.depth == 1 && t.r.hovered_depth == 0 && t.r.hovered()!! == 1);
		h.move_to(at_ring_item(&t, { 1 }, 4));
		h.frame(&t);
		assert(t.r.depth == 1 && t.r.hovered_depth == 1 && t.r.hovered()!! == 4, "a leaf of ring 1");
		h.move_to(at_ring_item(&t, { 1 }, 2));
		h.frame(&t);
		assert(t.r.depth == 2 && t.r.open_path()[1] == 2, "Polygon opens ring 2");
		// Past ring 1 but outside ring 2's arc: ring 1 by angle (Rect), which closes ring 2.
		h.move_to(at_ring_item(&t, { 1 }, 0) + (at_ring_item(&t, { 1 }, 0) - CENTER) * 0.6f);
		h.frame(&t);
		assert(t.r.hovered_depth == 1 && t.r.hovered()!! == 0 && t.r.depth == 1, "depth %d", t.r.depth);
		// Back onto a plain root item: only the root ring stays.
		h.move_to(at_item(0, 3));
		h.frame(&t);
		assert(t.r.depth == 0 && t.r.hovered_depth == 0 && t.r.hovered()!! == 0);
		// The dead zone changes nothing.
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.move_to(CENTER + (Vec2){ 3, 4 });
		h.frame(&t);
		assert(t.r.depth == 1 && !@ok(t.r.hovered()));
	};
}

<* Hold, move through two sections and release over a leaf of ring 2: one gesture picks it; also by clicks. *>
fn void radial_menu_pick_nested_leaf() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[3] items = nested_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).open_on_secondary_press(), .items = &items };
		h.frame(&t);
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.move_to(at_ring_item(&t, { 1 }, 2));
		h.frame(&t);
		h.move_to(at_ring_item(&t, { 1, 2 }, 2));
		h.frame(&t);
		assert(t.r.is_open && t.picks == 0);
		h.release(at_ring_item(&t, { 1, 2 }, 2), SECONDARY);
		h.frame(&t);
		assert(t.picks == 1 && t.last_path_len == 3 && t.last_path[0] == 1 && t.last_path[1] == 2 && t.last_path[2] == 2,
		       "path len %d", t.last_path_len);
		assert(radial_menu::item_at_path(&items, t.last_path[:3])!!.label == "Hexagon");
		assert(!t.r.is_open);

		// A level-1 leaf by clicks.
		open_click_menu(&h, &t);
		h.click(&t, at_item(1, 3));
		h.click(&t, at_ring_item(&t, { 1 }, 3));
		assert(t.picks == 2 && t.last_path_len == 2 && t.last_path[1] == 3);
		assert(radial_menu::item_at_path(&items, t.last_path[:2])!!.label == "Star");

		// By AccessKit: a click request on an item of an open outer ring picks it.
		h.ctx.enable_accesskit();
		open_click_menu(&h, &t);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.raw.events.push(event::accesskit_action_request({ .action = CLICK, .target_node = radial_menu::item_id(id::new("rm"), 1, 1).accesskit_id() }, mem));
		h.frame(&t);
		assert(t.picks == 3 && t.last_path_len == 2 && t.last_path[0] == 1 && t.last_path[1] == 1, "accesskit pick");

		// By the arrow keys: Enter on a section opens its ring, the arrows then move in it.
		h.move_to(CENTER);
		open_click_menu(&h, &t);
		assert(t.r.depth == 0);
		h.key(ARROW_RIGHT, true);  // item 1 (Shapes) is at the lower right of three, 30° below the right
		h.frame(&t);
		h.key(ARROW_RIGHT, false);
		assert(t.r.hovered_depth == 0 && t.r.hovered()!! == 1, "keys select Shapes");
		h.key(ENTER, true);
		h.frame(&t);
		h.key(ENTER, false);
		assert(t.r.depth == 1 && t.r.is_open);
		h.key(ARROW_DOWN, true);
		h.frame(&t);
		h.key(ARROW_DOWN, false);
		assert(t.r.hovered_depth == 1, "the arrows move in the outer ring");
	};
}

<* A click in the dead zone closes the outermost ring, one ring at a time, then the menu; Escape closes at once. *>
fn void radial_menu_back_out() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[3] items = nested_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		open_click_menu(&h, &t);
		h.click(&t, at_item(1, 3));
		h.click(&t, at_ring_item(&t, { 1 }, 2));
		assert(t.r.depth == 2);
		h.click(&t, CENTER);
		assert(t.r.is_open && t.r.depth == 1 && t.cancels == 0, "back to ring 1");
		h.click(&t, CENTER);
		assert(t.r.is_open && t.r.depth == 0 && t.cancels == 0, "back to the root ring");
		h.click(&t, CENTER);
		assert(!t.r.is_open && t.cancels == 1 && t.picks == 0, "closed");

		open_click_menu(&h, &t);
		h.click(&t, at_item(1, 3));
		h.click(&t, at_ring_item(&t, { 1 }, 2));
		assert(t.r.depth == 2);
		h.key(ESCAPE, true);
		h.frame(&t);
		assert(!t.r.is_open && t.cancels == 2 && t.picks == 0, "Escape closes the menu");

		// Releasing a hold in the dead zone with rings open cancels too.
		t.menu = t.menu.open_on_secondary_press();
		h.press(CENTER, SECONDARY);
		h.frame(&t);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.move_to(CENTER + (Vec2){ 2, 2 });
		h.frame(&t);
		h.release(CENTER + (Vec2){ 2, 2 }, SECONDARY);
		h.frame(&t);
		assert(!t.r.is_open && t.cancels == 3 && t.picks == 0);
	};
}

<* With rings open, the menu tessellates to valid meshes, the outer rings keep the thin rim and every item has an AccessKit node. *>
fn void radial_menu_nested_paints() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		RadialMenuItem[3] items = nested_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")), .items = &items };
		h.frame(&t);
		FullOutput closed = open_fully(&h, &t);
		h.move_to(at_item(1, 3));
		h.frame(&t);
		h.move_to(at_ring_item(&t, { 1 }, 2));
		FullOutput out;
		for (int f = 0; f < 30; f++) out = h.frame(&t);
		assert(t.r.depth == 2);
		assert(out.shapes.len() > closed.shapes.len() + 8, "the outer rings: %d vs %d shapes", out.shapes.len(), closed.shapes.len());
		ClippedPrimitiveList prims = h.ctx.tessellate(out.shapes.array_view(), out.pixels_per_point);
		foreach (&p : prims) assert(p.primitive.kind != MESH || p.primitive.mesh.is_valid());
		int menu_items;
		foreach (&entry : out.platform_output.accesskit_update.nodes)
		{
			if (entry.node.role() == MENU_ITEM) menu_items++;
		}
		assert(menu_items == 3 + 5 + 3, "menu items of the three rings: %d", menu_items);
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

// ---------------------------------------------------------------------------
// Rotation (start_angle)

RadialMenuItem[2] equipment_items = { { .label = "Sword" }, { .label = "Shield" } };
RadialMenuItem[3] items_items = { { .label = "Potion" }, { .label = "Bomb" }, { .label = "Key" } };

<* A 2-item root split left / right, both sections (as the Longshot overlay uses it). *>
fn RadialMenuItem[2] left_right_items()
{
	return { radial_menu_item::section("Equipment", &equipment_items), radial_menu_item::section("Items", &items_items) };
}

<* The centre x of the AccessKit node labelled `label` in `out`, or NaN. *>
fn double node_center_x(FullOutput* out, String label)
{
	foreach (&entry : out.platform_output.accesskit_update.nodes)
	{
		if ((entry.node.label() ?? "") != label) continue;
		if (try b = entry.node.bounds()) return 0.5 * (b.x0 + b.x1);
	}
	return double::nan;
}

<* The default start angle keeps item 0 at the top; `start_angle(PI)` with 2 items puts item 0 left, item 1 right. *>
fn void radial_menu_start_angle_left_right() @test
{
	float pi = (float)math::PI;
	assert(radial_menu::new(id::new("rm")).start_angle_ == radial_menu::START_ANGLE, "the default is straight up");
	// The caller-facing hit-tests.
	assert(radial_menu::item_at({ -50, 0 }, 2, 28.0f, pi)!! == 0);
	assert(radial_menu::item_at({ 50, 0 }, 2, 28.0f, pi)!! == 1);
	assert(radial_menu::item_at({ -50, -40 }, 2, 28.0f, pi)!! == 0, "the left half");
	assert(radial_menu::item_at({ 50, 40 }, 2, 28.0f, pi)!! == 1, "the right half");
	assert(!@ok(radial_menu::item_at({ -10, 0 }, 2, 28.0f, pi)), "the dead zone");
	assert(radial_menu::item_at({ 0, -50 }, 2, 28.0f)!! == 0, "without the angle: item 0 at the top, as before");
	assert(math::abs(radial_menu::angle_difference(radial_menu::mid_angle(0, 2, pi), pi)) < 1e-5f);
	assert(math::abs(radial_menu::angle_difference(radial_menu::mid_angle(1, 2, pi), 0)) < 1e-5f);

	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		RadialMenuItem[2] items = left_right_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).start_angle(pi), .items = &items };
		h.move_to(CENTER);
		h.frame(&t);
		FullOutput out = open_fully(&h, &t);
		double eq = node_center_x(&out, "Equipment");
		double it = node_center_x(&out, "Items");
		assert(eq < CENTER.x - 20 && it > CENTER.x + 20, "drawn left / right: %f, %f", eq, it);
		RadialMenuRing root = t.menu.ring(&items, {})!!;
		assert(math::abs(radial_menu::angle_difference(root.mid_angle(0), pi)) < 1e-5f, "ring 0 starts at the menu's angle");

		// The pointer: left hovers item 0, right item 1.
		h.move_to(CENTER + (Vec2){ -60, 10 });
		h.frame(&t);
		assert(t.r.hovered_depth == 0 && t.r.hovered()!! == 0, "left: item 0");
		h.move_to(CENTER + (Vec2){ 60, -10 });
		h.frame(&t);
		assert(t.r.hovered_depth == 0 && t.r.hovered()!! == 1, "right: item 1");
	};
}

<* `RadialMenu.item_at` and `radial_menu::item_at` with the angle agree with the menu's own hit-test, all round. *>
fn void radial_menu_item_at_matches_rotated_menu() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[5] items;
		foreach (&it : items) *it = radial_menu_item::new("x");
		foreach (float start : (float[]){ (float)math::PI, 0.3f, -2.0f })
		{
			MenuTest t = { .menu = radial_menu::new(id::new("rm")).start_angle(start), .items = &items };
			h.move_to(CENTER);
			open_click_menu(&h, &t);
			for (int k = 0; k < 24; k++)
			{
				float a = (float)k * (float)math::PI * 2.0f / 24.0f + 0.05f;
				Vec2 off = (Vec2){ math::cos(a), math::sin(a) } * 70.0f;
				h.move_to(CENTER + off);
				h.frame(&t);
				usz menu_hit = t.r.hovered()!!;
				assert(t.menu.item_at(off, 5)!! == menu_hit, "start %f, angle %f: method", start, a);
				assert(radial_menu::item_at(off, 5, 28.0f, start)!! == menu_hit, "start %f, angle %f: function", start, a);
			}
			assert(!@ok(t.menu.item_at({ 5, 5 }, 5)), "the menu's dead zone");
			t.menu.close(&h.ctx);
			h.frame(&t);
		}
	};
}

<* The arrow keys pick by direction on a rotated menu: left is item 0, right item 1. *>
fn void radial_menu_rotated_arrow_keys() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		RadialMenuItem[2] items = { radial_menu_item::new("Left"), radial_menu_item::new("Right") };
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).start_angle((float)math::PI), .items = &items };
		h.move_to(CENTER);
		open_click_menu(&h, &t);
		h.key(ARROW_RIGHT, true);
		h.frame(&t);
		h.key(ARROW_RIGHT, false);
		assert(t.r.hovered()!! == 1, "right arrow: item 1");
		h.key(ARROW_LEFT, true);
		h.frame(&t);
		h.key(ARROW_LEFT, false);
		assert(t.r.hovered()!! == 0, "left arrow: item 0");
		h.key(ENTER, true);
		h.frame(&t);
		assert(t.picks == 1 && t.last_path_len == 1 && t.last_path[0] == 0);
	};
}

<* The outer ring of the left section is centred on the left, and its items are picked there. *>
fn void radial_menu_rotated_nested_ring() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		float pi = (float)math::PI;
		RadialMenuItem[2] items = left_right_items();
		MenuTest t = { .menu = radial_menu::new(id::new("rm")).start_angle(pi), .items = &items };
		RadialMenuRing left = t.menu.ring(&items, { 0 })!!;
		assert(left.items.len == 2);
		assert(math::abs(radial_menu::angle_difference(0.5f * (left.mid_angle(0) + left.mid_angle(1)), pi)) < 1e-4f,
		       "Equipment's ring centred on the left");
		RadialMenuRing right = t.menu.ring(&items, { 1 })!!;
		assert(math::abs(radial_menu::angle_difference(right.mid_angle(1), 0)) < 1e-4f, "Items' ring centred on the right");

		h.move_to(CENTER);
		open_click_menu(&h, &t);
		h.move_to(CENTER + (Vec2){ -60, 0 });
		h.frame(&t);
		assert(t.r.depth == 1 && t.r.open_path()[0] == 0, "hovering Equipment opens its ring");
		Pos2 shield = at_ring_item(&t, { 0 }, 1);
		assert(shield.x < CENTER.x - 100, "Shield is on the left: %s", shield);
		h.move_to(shield);
		h.frame(&t);
		assert(t.r.hovered_depth == 1 && t.r.hovered()!! == 1);
		h.click(&t, shield);
		assert(t.picks == 1 && t.last_path_len == 2 && t.last_path[0] == 0 && t.last_path[1] == 1);
		assert(radial_menu::item_at_path(&items, t.last_path[:2])!!.label == "Shield");
	};
}
