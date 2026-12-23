<*
 Kittest UI tests of the widget styling framework (a C3 extension): styled sizes and colors as rendered by the
 software renderer, hover and press transitions over several steps, and default rendering left unchanged by an
 installed stylesheet without rules.
*>
module egui_kittest_styling_test;
import egui, emath, ecolor, epaint, egui_kittest, std::math @norecurse;

<* The rendered RGBA of the pixel under the point `p`. *>
fn char[<4>] pixel_at(Harness* h, RgbaImage* img, Pos2 p)
{
	float ppp = h.ctx.pixels_per_point();
	uint x = (uint)(p.x * ppp);
	uint y = (uint)(p.y * ppp);
	usz i = ((usz)y * img.width + x) * 4;
	return { img.pixels[i], img.pixels[i + 1], img.pixels[i + 2], img.pixels[i + 3] };
}

<* A sample of most styled widgets. *>
fn void sample_ui(Ui* ui, void* user)
{
	bool* b = user;
	ui.heading("Styling");
	ui.label("A label");
	ui.button("A button");
	ui.checkbox(&b[0], "A checkbox");
	ui.radio(b[1], "A radio");
	ui.toggle(&b[2]);
	ui.hyperlink("https://example.com");
	ui.separator();
	ui.add(&&progress_bar::new(0.4f).show_percentage());
	frame::group(&ui.style).show(ui, fn (Ui* ui, void* u) { ui.label("In a frame"); });
	ui.collapsing("Collapsing", fn (Ui* ui, void* u) { ui.label("Body"); });
}

fn void default_rendering_is_unchanged_by_an_empty_sheet() @test
{
	@pool()
	{
		bool[3] state = { true, false, true };
		Harness* plain = harness::builder().with_size({ 320, 360 }).with_accessibility_check(false).build_ui_state(&sample_ui, &state);
		defer plain.free();
		Harness* styled = harness::builder().with_size({ 320, 360 }).with_accessibility_check(false).build_ui_state(&sample_ui, &state);
		defer styled.free();
		StyleSheet empty = style_sheet::parse(mem, "@theme \"Empty\";")!!;
		defer { styled.ctx.set_style_sheet(null); empty.free(); }
		styled.ctx.set_style_sheet(&empty);
		plain.run();
		styled.run();
		assert(styled.ctx.has_style_sheet());
		RgbaImage a = plain.render()!!;
		defer a.free();
		RgbaImage b = styled.render()!!;
		defer b.free();
		assert(a.width == b.width && a.height == b.height);
		usz diff = 0;
		for (usz i = 0; i < a.pixels.len; i++) if (a.pixels[i] != b.pixels[i]) diff++;
		assert(diff == 0, "%d bytes differ", diff);
		// The widgets were styled (and resolved through the cache).
		assert(styled.ctx.style_engine().cache_misses > 0);
	};
}

fn void styled_button_size_and_colors() @test
{
	@pool()
	{
		Harness* plain = harness::builder().with_size({ 300, 120 }).build_ui(fn (Ui* ui, void* u) { ui.button("Go"); });
		defer plain.free();
		Rect plain_rect = plain.get_by_label("Go").rect();

		StyleSheet sheet = style_sheet::parse(mem, `
			button { padding: 10 20; min-width: 120; background: #ff0000; color: #00ff00; border: 0 transparent; border-radius: 0; }
		`)!!;
		defer sheet.free();
		Harness* h = harness::builder().with_size({ 300, 120 }).build_ui(fn (Ui* ui, void* u) { ui.button("Go"); });
		defer { h.ctx.set_style_sheet(null); h.free(); }
		h.ctx.set_style_sheet(&sheet);
		h.run();
		Rect r = h.get_by_label("Go").rect();
		assert(math::abs(r.width() - 120) < 0.01f, "min-width: %f", r.width());
		// 10 points of padding above and below the text (egui's own button is 18 high: its min interact height).
		float text_h = r.height() - 20;
		assert(text_h > 10 && text_h < 18 && r.height() > plain_rect.height() + 10, "padding: %f vs %f", r.height(), plain_rect.height());
		RgbaImage img = h.render()!!;
		defer img.free();
		assert(pixel_at(h, &img, r.min + (Vec2){ 3, 3 }) == (char[<4>]){ 255, 0, 0, 255 }, "background %s", pixel_at(h, &img, r.min + (Vec2){ 3, 3 }));
		// Some text pixel is green (the text is left aligned, as egui's own button in a left-aligned layout).
		bool green = false;
		for (float x = r.min.x + 5; x < r.max.x - 5; x += 1)
		{
			char[<4>] p = pixel_at(h, &img, { x, r.center().y });
			if (p.g > p.r + 60) green = true;

		}
		assert(green, "the text is green");
	};
}

fn void classed_buttons_and_class_scopes() @test
{
	@pool()
	{
		StyleSheet sheet = style_sheet::parse(mem, `
			button { background: #000000; border: 0 transparent; border-radius: 0; }
			button.primary { background: #0000ff; }
			.danger button { background: #ff0000; }
		`)!!;
		defer sheet.free();
		Harness* h = harness::builder().with_size({ 300, 160 }).build_ui(fn (Ui* ui, void* u) {
			ui.add(&&button::new("Plain"));
			ui.add(&&button::new("Primary").class("primary"));
			ui.@with_class("danger"; Ui* d) { d.button("Danger"); };
		});
		defer { h.ctx.set_style_sheet(null); h.free(); }
		h.ctx.set_style_sheet(&sheet);
		h.run();
		RgbaImage img = h.render()!!;
		defer img.free();
		assert(pixel_at(h, &img, h.get_by_label("Plain").rect().min + (Vec2){ 2, 2 }) == (char[<4>]){ 0, 0, 0, 255 });
		assert(pixel_at(h, &img, h.get_by_label("Primary").rect().min + (Vec2){ 2, 2 }) == (char[<4>]){ 0, 0, 255, 255 });
		assert(pixel_at(h, &img, h.get_by_label("Danger").rect().min + (Vec2){ 2, 2 }) == (char[<4>]){ 255, 0, 0, 255 });
	};
}

fn void hover_transition_animates() @test
{
	@pool()
	{
		StyleSheet sheet = style_sheet::parse(mem, `
			button { background: #000000; border: 0 transparent; border-radius: 0; transition: 1s linear; }
			button:hover { background: #ffffff; }
		`)!!;
		defer sheet.free();
		Harness* h = harness::builder().with_size({ 200, 80 }).build_ui(fn (Ui* ui, void* u) { ui.button("Hover me"); });
		defer { h.ctx.set_style_sheet(null); h.free(); }
		h.ctx.set_style_sheet(&sheet);
		h.run();
		Rect r = h.get_by_label("Hover me").rect();
		Pos2 probe = r.min + (Vec2){ 2, 2 };
		RgbaImage img = h.render()!!;
		assert(pixel_at(h, &img, probe).r == 0);
		img.free();
		h.get_by_label("Hover me").hover();
		h.step(); // the hover starts the transition
		h.step();
		img = h.render()!!;
		char mid = pixel_at(h, &img, probe).r;
		img.free();
		assert(mid > 0 && mid < 255, "half way: %d", mid);
		h.run(); // the transition keeps requesting repaints until it is done
		img = h.render()!!;
		assert(pixel_at(h, &img, probe) == (char[<4>]){ 255, 255, 255, 255 }, "%s", pixel_at(h, &img, probe));
		img.free();
	};
}

fn void pressed_state_and_gradient() @test
{
	@pool()
	{
		StyleSheet sheet = style_sheet::parse(mem, `
			button { background: linear-gradient(to right, #000000, #ffffff); border: 0 transparent; border-radius: 0; min-width: 100; }
			button:active { background: #00ff00; }
		`)!!;
		defer sheet.free();
		Harness* h = harness::builder().with_size({ 200, 80 }).build_ui(fn (Ui* ui, void* u) { ui.button("Press"); });
		defer { h.ctx.set_style_sheet(null); h.free(); }
		h.ctx.set_style_sheet(&sheet);
		h.run();
		Rect r = h.get_by_label("Press").rect();
		RgbaImage img = h.render()!!;
		char left = pixel_at(h, &img, { r.min.x + 3, r.min.y + 2 }).r;
		char right = pixel_at(h, &img, { r.max.x - 3, r.min.y + 2 }).r;
		img.free();
		assert(left < 30 && right > 225 && left < right, "gradient %d .. %d", left, right);
		h.hover_at(r.center());
		h.drag_at(r.center()); // press without releasing
		h.step();
		h.step();
		img = h.render()!!;
		assert(pixel_at(h, &img, { r.min.x + 3, r.min.y + 2 }) == (char[<4>]){ 0, 255, 0, 255 }, "%s", pixel_at(h, &img, { r.min.x + 3, r.min.y + 2 }));
		img.free();
	};
}

fn void themes_switch_at_run_time() @test
{
	@pool()
	{
		ThemeLibrary lib;
		lib.init(mem);
		lib.add_builtin();
		bool[3] state;
		Harness* h = harness::builder().with_size({ 320, 360 }).with_accessibility_check(false).build_ui_state(&sample_ui, &state);
		defer { h.ctx.set_style_sheet(null); lib.free(); h.free(); }
		ulong[4] hashes;
		for (sz i = 0; i < lib.len(); i++)
		{
			lib.select(&h.ctx, i);
			h.run();
			RgbaImage img = h.render()!!;
			ulong hash = 1469598103934665603;
			foreach (c : img.pixels) hash = (hash ^ c) * 1099511628211;
			hashes[i] = hash;
			// Light and Dark are egui's own visuals: the button has egui's fill.
			if (i < 2)
			{
				Rect r = h.get_by_label("A button").rect();
				char[<4>] p = pixel_at(h, &img, r.min + (Vec2){ 3, r.height() * 0.5f });
				Color32 expected = h.ctx.style.visuals.widgets.inactive.weak_bg_fill;
				assert(p.rgb == expected.rgb, "theme %s: %s vs %s", lib.name(i), p, expected);
			}
			img.free();
		}
		for (int i = 0; i < 4; i++) for (int j = i + 1; j < 4; j++) assert(hashes[i] != hashes[j], "themes %d and %d render the same", i, j);
	};
}
