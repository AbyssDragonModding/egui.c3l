<*
 Tests of the overflow `Toolbar` (src/egui/containers/toolbar.c3, a C3 extension): the pure overflow decision, then
 headless frames (measuring, overflowing into the menu, clicking in the menu, resizing back, no jitter).
*>
module egui_toolbar_test;
import egui, emath, std::math @norecurse;

// ---------------------------------------------------------------------------
// The overflow decision

fn ToolbarRecord rec(float w, int priority = 0) => { BUTTON, priority, { w, 20 } };
fn ToolbarRecord sep() => { SEPARATOR, 0, { 6, 20 } };

<* Places as a string: `r` inline, `m` in the menu, `b` both (separators), `-` nowhere. *>
fn String places_str(ToolbarPlace[] p)
{
	DString s;
	s.init(tmem);
	foreach (x : p) s.append(x.in_row ? (x.in_menu ? "b" : "r") : (x.in_menu ? "m" : "-"));
	return s.str_view();
}

fn String decide(ToolbarRecord[] items, float avail, sz* overflowed = null, float gap = 4, float overflow_w = 20)
{
	ToolbarPlace[] out = alloc::new_array(tmem, ToolbarPlace, items.len);
	sz n = toolbar::new().compute_overflow(items, avail, gap, overflow_w, out);
	if (overflowed) *overflowed = n;
	return places_str(out);
}

fn void overflow_everything_fits() @test
{
	ToolbarRecord[3] items = { rec(50), rec(50), rec(50) };
	sz n;
	// 3 * 50 + 2 * 4 = 158
	assert(decide(&items, 158, &n) == "rrr" && n == 0);
	assert(decide(&items, float::inf, &n) == "rrr" && n == 0);
}

fn void overflow_trailing_items_go_first() @test
{
	ToolbarRecord[4] items = { rec(50), rec(50), rec(50), rec(50) };
	sz n;
	// 4 items need 212; with 150: room for row + 4 + 20 <= 150 -> row <= 126 -> 2 items (104)
	String s = decide(&items, 150, &n);
	assert(s == "rrmm", "%s", s);
	assert(n == 2);
	// with 100: row <= 76 -> 1 item
	s = decide(&items, 100, &n);
	assert(s == "rmmm" && n == 3, "%s", s);
	// nothing fits next to the overflow button
	s = decide(&items, 10, &n);
	assert(s == "mmmm" && n == 4, "%s", s);
}

fn void overflow_by_priority_then_order() @test
{
	ToolbarRecord[4] items = { rec(50), rec(50, 2), rec(50), rec(50, 1) };
	sz n;
	// room for 2 items: the two with the highest priorities stay
	String s = decide(&items, 150, &n);
	assert(s == "mrmr" && n == 2, "%s", s);
	// room for 3: the last of the priority 0 items goes first
	s = decide(&items, 190, &n);
	assert(s == "rrmr" && n == 1, "%s", s);
}

fn void overflow_separators_never_lead_trail_or_double() @test
{
	ToolbarRecord[7] items = { sep(), rec(50), sep(), sep(), rec(50), rec(50), sep() };
	sz n;
	String s = decide(&items, 1000, &n);
	assert(s == "-rr-rr-", "%s", s);
	// the last item overflows: the menu has just it, the row keeps its middle separator
	// row: 50 + 6 + 50 + 2 gaps = 114; + 4 + 20 = 138
	s = decide(&items, 140, &n);
	assert(s == "-rr-rm-" && n == 1, "%s", s);
	// both items after the separators overflow: no trailing separator inline, none leading in the menu
	s = decide(&items, 80, &n);
	assert(s == "-r--mm-" && n == 2, "%s", s);
}

fn void overflow_separator_shows_in_both_places() @test
{
	// A B | C D with B and D overflowing (C has a higher priority): the separator separates both groups
	ToolbarRecord[5] items = { rec(50, 1), rec(50), sep(), rec(50, 1), rec(50) };
	String s = decide(&items, 140);
	assert(s == "rmbrm", "%s", s);
}

// ---------------------------------------------------------------------------
// Headless frames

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

const int N = 6;

fn bool same(Rect a, Rect b) => a.eq(b);

<* A toolbar of N buttons with a separator after the third, in a `width` wide area. *>
struct Scene
{
	float width;
	int[N] priority;
	Rect[N] rects;          // the rect of each button's response
	LayerId[N] layers;      // the layer of each button's response
	bool[N] clicked;        // clicked this pass
	int[N] clicks;          // clicked so far
	Rect toolbar;
	sz overflowed;
	int passes;
}

fn void Scene.show(&self, Ui* ui)
{
	Ui area = ui.new_child(ui_builder::new().max_rect(rect::from_min_size({ 0, 0 }, { self.width, 100 })));
	self.toolbar = toolbar::new().id_salt("tb").show(&area, fn (ToolbarUi* t, void* user) {
		Scene* s = user;
		for (int i = 0; i < N; i++)
		{
			if (i == 3) t.separator();
			Response r = t.priority(s.priority[i]).button(string::tformat("Item %d", i));
			s.rects[i] = r.rect;
			s.layers[i] = r.layer_id;
			s.clicked[i] = r.clicked();
			if (r.clicked()) s.clicks[i]++;
		}
		s.overflowed = t.overflow_count();
	}, self).response.rect;
}

fn void Scene.frame(&self, Harness* h)
{
	self.passes = 0;
	h.time += 1.0 / 60.0;
	h.raw.time = h.time;
	h.ctx.run(&h.raw, fn (Context* ctx, void* user) {
		Scene* s = user;
		s.passes++;
		panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) { ((Scene*)user).show(ui); }, s);
	}, self);
	h.raw.clear_events(mem);
}

fn void Scene.click(&self, Harness* h, Pos2 p)
{
	h.raw.events.push(event::pointer_moved(p));
	self.frame(h);
	h.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
	self.frame(h);
	h.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
	self.frame(h);
}

fn void toolbar_wide_keeps_everything_inline() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .width = 800 };
		s.frame(&h);
		assert(s.passes >= 2, "the first pass measures the new items (%d passes)", s.passes);
		s.frame(&h);
		assert(s.passes == 1, "stable sizes need no new pass (%d)", s.passes);
		assert(s.overflowed == 0);
		assert(s.toolbar.width() == 800, "%s", s.toolbar);
		for (int i = 1; i < N; i++) assert(s.rects[i].min.x > s.rects[i - 1].max.x, "item %d after item %d", i, i - 1);
		for (int i = 0; i < N; i++) assert(s.toolbar.contains_rect(s.rects[i]), "item %d inline: %s", i, s.rects[i]);
	};
}

<* The width of the inline toolbar needed for the first `k` items (and the separator, if k > 3), from a wide frame. *>
fn float row_width_for(Scene* wide, int k) => wide.rects[k - 1].max.x - wide.rects[0].min.x;

fn void toolbar_narrow_moves_trailing_items_to_the_menu_and_back() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .width = 800 };
		s.frame(&h);
		s.frame(&h);
		Scene wide = s;
		float gap = h.ctx.style.spacing.item_spacing.x;
		float overflow_w = h.ctx.style.spacing.interact_size.y + 8; // generous: the button is about this wide
		// Room for the first two items next to the overflow button.
		s.width = row_width_for(&wide, 2) + gap + overflow_w + 10;
		s.frame(&h);
		assert(s.passes == 1, "a resize needs no new pass (%d)", s.passes);
		assert(s.overflowed == N - 2, "%d", s.overflowed);
		assert(s.toolbar.width() == s.width, "%s", s.toolbar);
		for (int i = 0; i < 2; i++) assert(same(s.rects[i], wide.rects[i]), "item %d stays where it was", i);
		// the inline items and the overflow button fit in the toolbar
		assert(s.rects[1].max.x + gap + h.ctx.style.spacing.interact_size.y <= s.toolbar.max.x + 0.5f, "%s %s", s.rects[1], s.toolbar);
		// no jitter: the same layout, frame after frame, without new passes
		Rect[N] before = s.rects;
		for (int f = 0; f < 5; f++)
		{
			s.frame(&h);
			assert(s.passes == 1, "frame %d: %d passes", f, s.passes);
			assert(s.overflowed == N - 2);
			for (int i = 0; i < 2; i++) assert(same(s.rects[i], before[i]), "frame %d item %d moved", f, i);
		}
		// Back to wide: everything inline again, at its old place, in the same pass.
		s.width = 800;
		s.frame(&h);
		assert(s.passes == 1, "%d", s.passes);
		assert(s.overflowed == 0);
		for (int i = 0; i < N; i++) assert(same(s.rects[i], wide.rects[i]), "item %d restored: %s vs %s", i, s.rects[i], wide.rects[i]);
	};
}

fn void toolbar_priorities_keep_items_inline() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .width = 800 };
		s.priority[4] = 1;
		s.frame(&h);
		s.frame(&h);
		Scene wide = s;
		float gap = h.ctx.style.spacing.item_spacing.x;
		float overflow_w = h.ctx.style.spacing.interact_size.y + 8;
		// Room for two items: item 4 (priority 1) and item 0.
		s.width = row_width_for(&wide, 2) + gap + overflow_w + 10;
		s.frame(&h);
		assert(s.overflowed == N - 2, "%d", s.overflowed);
		assert(s.toolbar.contains_rect(s.rects[0]), "item 0 inline");
		assert(s.toolbar.contains_rect(s.rects[4]), "item 4 inline: %s", s.rects[4]);
		assert(s.rects[4].min.x > s.rects[0].max.x, "item 4 after item 0");
		// the separator (before item 3) stays inline between item 0 and item 4: more than one gap between them
		float between = s.rects[4].min.x - s.rects[0].max.x;
		assert(between > 2 * gap, "a separator between items 0 and 4: %s", between);
	};
}

fn void toolbar_menu_shows_overflowed_items_and_reports_clicks() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .width = 800 };
		s.frame(&h);
		s.frame(&h);
		Scene wide = s;
		float gap = h.ctx.style.spacing.item_spacing.x;
		float overflow_w = h.ctx.style.spacing.interact_size.y + 8;
		s.width = row_width_for(&wide, 2) + gap + overflow_w + 10;
		s.frame(&h);
		s.frame(&h);
		assert(s.overflowed == N - 2);
		// Open the menu with the overflow button at the right end of the toolbar.
		Pos2 button = { s.toolbar.max.x - 6, s.toolbar.center().y };
		s.click(&h, button);
		s.frame(&h); // the menu's sizing pass is over
		s.frame(&h);
		for (int i = 2; i < N; i++)
		{
			assert(s.layers[i].order == FOREGROUND, "item %d is in the menu popup (order %s)", i, s.layers[i].order);
			assert(s.rects[i].min.y >= s.toolbar.max.y - 1, "item %d below the toolbar: %s", i, s.rects[i]);
		}
		for (int i = 0; i < 2; i++) assert(s.layers[i].order != FOREGROUND, "item %d stays inline", i);
		// menu entries are top to bottom, in order
		for (int i = 3; i < N; i++) assert(s.rects[i].min.y > s.rects[i - 1].min.y, "item %d below item %d", i, i - 1);
		// the separator between items 2 and 3 is in the menu too (a bigger step there than between 3 and 4)
		float with_sep = s.rects[3].min.y - s.rects[2].max.y;
		float without = s.rects[4].min.y - s.rects[3].max.y;
		assert(with_sep > without + 2, "a separator between menu items 2 and 3: %s vs %s", with_sep, without);
		// Clicking an entry reports it clicked from the same `t.button` call, and closes the menu.
		Pos2 entry = s.rects[4].center();
		assert(s.clicks[4] == 0);
		s.click(&h, entry);
		assert(s.clicks[4] == 1, "item 4 clicked in the menu (%d)", s.clicks[4]);
		s.frame(&h);
		for (int i = 2; i < N; i++) assert(s.layers[i].order != FOREGROUND, "menu closed: item %d not in a popup", i);
		assert(s.clicks[4] == 1);
		// inline items still click as usual
		s.click(&h, s.rects[0].center());
		assert(s.clicks[0] == 1);
	};
}

fn void toolbar_closes_its_menu_when_nothing_overflows() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		Scene s = { .width = 800 };
		s.frame(&h);
		s.frame(&h);
		Scene wide = s;
		float gap = h.ctx.style.spacing.item_spacing.x;
		float overflow_w = h.ctx.style.spacing.interact_size.y + 8;
		s.width = row_width_for(&wide, 2) + gap + overflow_w + 10;
		s.frame(&h);
		s.click(&h, { s.toolbar.max.x - 6, s.toolbar.center().y });
		s.frame(&h);
		assert(egui::popup::is_any_open(&h.ctx), "menu open");
		s.width = 800;
		s.frame(&h);
		assert(s.overflowed == 0);
		assert(!egui::popup::is_any_open(&h.ctx), "menu closed with nothing to show");
		s.frame(&h);
		for (int i = 0; i < N; i++) assert(same(s.rects[i], wide.rects[i]));
	};
}

<* A scene with separators everywhere: | A | | B C | *>
struct SepScene
{
	float width;
	Rect toolbar;
	Rect[3] rects;
	sz overflowed;
	sz menu_children;
}

fn void toolbar_separators_are_trimmed_in_the_row() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		SepScene s = { .width = 800 };
		ContextFn run = fn (Context* ctx, void* user) {
			panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
				SepScene* s = user;
				Ui area = ui.new_child(ui_builder::new().max_rect(rect::from_min_size({ 0, 0 }, { s.width, 100 })));
				s.toolbar = toolbar::new().show(&area, fn (ToolbarUi* t, void* user) {
					SepScene* s = user;
					t.separator();
					s.rects[0] = t.button("A").rect;
					t.separator();
					t.separator();
					s.rects[1] = t.button("B").rect;
					s.rects[2] = t.button("C").rect;
					t.separator();
					s.overflowed = t.overflow_count();
				}, s).response.rect;
			}, user);
		};
		for (int f = 0; f < 3; f++)
		{
			h.time += 1.0 / 60.0;
			h.raw.time = h.time;
			h.ctx.run(&h.raw, run, &s);
		}
		float gap = h.ctx.style.spacing.item_spacing.x;
		// No leading separator: A starts the row. One separator between A and B: their distance is one separator
		// (plus two gaps), smaller than two would take.
		assert(s.rects[0].min.x == s.toolbar.min.x, "A first: %s %s", s.rects[0], s.toolbar);
		float between = s.rects[1].min.x - s.rects[0].max.x;
		assert(between > 2 * gap && between < 2 * gap + 20, "one separator between A and B: %s", between);
		assert(math::abs(s.rects[2].min.x - s.rects[1].max.x - gap) < 0.5f, "B and C adjacent");
		assert(s.overflowed == 0);
	};
}

fn void toolbar_overflow_button_is_a_menu_button_for_accesskit() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		h.ctx.enable_accesskit();
		Scene s = { .width = 800 };
		s.frame(&h);
		s.frame(&h);
		s.width = 120;
		s.frame(&h);
		assert(s.overflowed > 0);
		FullOutput out;
		h.time += 1.0 / 60.0;
		h.raw.time = h.time;
		out = h.ctx.run(&h.raw, fn (Context* ctx, void* user) {
			panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) { ((Scene*)user).show(ui); }, user);
		}, &s);
		assert(out.platform_output.has_accesskit_update);
		bool found_button;
		bool found_toolbar;
		foreach (&entry : out.platform_output.accesskit_update.nodes)
		{
			if (entry.node.role() == TOOLBAR) found_toolbar = true;
			if (@ok(entry.node.has_popup()))
			{
				assert(entry.node.has_popup()!!.rust_name() == "Menu");
				assert((entry.node.label() ?? "") == "More", "%s", entry.node.label() ?? "");
				assert(@ok(entry.node.is_expanded()) && !entry.node.is_expanded()!!, "closed menu: not expanded");
				found_button = true;
			}
		}
		assert(found_toolbar, "the row has the role TOOLBAR");
		assert(found_button, "the overflow button announces its menu");
	};
}

<* A toolbar of five wide buttons and a custom item last, which overflows first. *>
struct CustomScene
{
	float width;
	bool saw_inline;     // the custom item was drawn with in_menu false this pass
	bool saw_menu;       // ... with in_menu true
	Rect toolbar;
	Rect custom;
}

fn void CustomScene.frame(&self, Harness* h)
{
	h.time += 1.0 / 60.0;
	h.raw.time = h.time;
	self.saw_inline = self.saw_menu = false;
	h.ctx.run(&h.raw, fn (Context* ctx, void* user) {
		panel::central().frame(frame::none()).show(ctx, fn (Ui* ui, void* user) {
			CustomScene* s = user;
			Ui area = ui.new_child(ui_builder::new().max_rect(rect::from_min_size({ 0, 0 }, { s.width, 100 })));
			s.toolbar = toolbar::new().overflow_icon("...").show(&area, fn (ToolbarUi* t, void* user) {
				CustomScene* s = user;
				for (int i = 0; i < 3; i++) t.button("A wide button");
				s.custom = t.add_ui(fn (Ui* ui, bool in_menu, void* user) {
					CustomScene* s = user;
					if (in_menu) { s.saw_menu = true; } else { s.saw_inline = true; }
					ui.label(in_menu ? "Zoom: 100% (menu)" : "100%");
				}, s).rect;
			}, s).response.rect;
		}, user);
	}, self);
	h.raw.clear_events(mem);
}

fn void toolbar_custom_item_draws_itself_inline_or_in_the_menu() @test
{
	@pool()
	{
		Harness h;
		h.init();
		defer h.free();
		CustomScene s = { .width = 800 };
		s.frame(&h);
		s.frame(&h);
		assert(s.saw_inline && !s.saw_menu);
		assert(s.toolbar.contains_rect(s.custom), "inline: %s", s.custom);
		s.width = 250;
		s.frame(&h);
		assert(s.saw_inline && !s.saw_menu, "measured invisibly while the menu is closed");
		// open the menu ("..." at the right end)
		Pos2 p = { s.toolbar.max.x - 6, s.toolbar.center().y };
		h.raw.events.push(event::pointer_moved(p));
		s.frame(&h);
		h.raw.events.push(event::pointer_button(p, PRIMARY, true, {}));
		s.frame(&h);
		h.raw.events.push(event::pointer_button(p, PRIMARY, false, {}));
		s.frame(&h);
		s.frame(&h);
		assert(s.saw_menu, "drawn in the menu with in_menu true");
		assert(s.custom.min.y >= s.toolbar.max.y - 1, "below the toolbar: %s", s.custom);
	};
}
