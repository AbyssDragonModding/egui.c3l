module egui_web_test @test;
import egui, emath, ecolor, epaint, egui_web, std::collections::list, std::io;

fn void translate_keys()
{
	assert(egui_web::translate_key("a")!! == Key.A);
	assert(egui_web::translate_key("Z")!! == Key.Z);
	assert(egui_web::translate_key("7")!! == Key.NUM7);
	assert(egui_web::translate_key(" ")!! == Key.SPACE);
	assert(egui_web::translate_key("ArrowLeft")!! == Key.ARROW_LEFT);
	assert(egui_web::translate_key("Escape")!! == Key.ESCAPE);
	assert(egui_web::translate_key("F12")!! == Key.F12);
	assert(egui_web::translate_key("PageDown")!! == Key.PAGE_DOWN);
	assert(@catch(egui_web::translate_key("F13")));
	assert(@catch(egui_web::translate_key("Shift")));
	assert(egui_web::translate_code("KeyQ")!! == Key.Q);
	assert(egui_web::translate_code("Digit0")!! == Key.NUM0);
	assert(egui_web::translate_code("BracketLeft")!! == Key.OPEN_BRACKET);
}

fn void modifier_bits()
{
	Modifiers m = egui_web::modifiers_from_bits(egui_web::MOD_CTRL | egui_web::MOD_SHIFT);
	assert(m.ctrl && m.shift && m.command && !m.alt && !m.mac_cmd);
	m = egui_web::modifiers_from_bits(egui_web::MOD_META);
	assert(m.mac_cmd && m.command && !m.ctrl);
}

fn void printable_and_prevent_default()
{
	assert(egui_web::is_printable_key("a"));
	assert(egui_web::is_printable_key("é"));
	assert(!egui_web::is_printable_key("Enter"));
	assert(!egui_web::is_printable_key(""));
	Modifiers ctrl = egui_web::modifiers_from_bits(egui_web::MOD_CTRL);
	assert(!egui_web::should_prevent_default("c", ctrl));   // must reach the browser's copy event
	assert(!egui_web::should_prevent_default("v", ctrl));
	assert(egui_web::should_prevent_default("a", ctrl));
	assert(egui_web::should_prevent_default("Tab", {}));
	assert(!egui_web::should_prevent_default("F5", {}));
}

fn void key_and_text_events()
{
	egui_web::State st;
	st.init();
	defer st.free();
	st.on_key("h", "KeyH", true, false);
	st.set_modifiers(egui_web::MOD_CTRL);
	st.on_key("s", "KeyS", true, false);    // ctrl+s: a key event, no text
	assert(st.input.events.len() == 3);
	assert(st.input.events[0].kind == KEY && st.input.events[0].key.key == Key.H && st.input.events[0].key.pressed);
	assert(st.input.events[1].kind == TEXT && st.input.events[1].text == "h");
	assert(st.input.events[2].kind == KEY && st.input.events[2].key.modifiers.command);
	st.on_text("ü");
	st.on_text("\n");                          // control characters are dropped
	st.on_paste("pasted");
	st.on_copy();
	assert(st.input.events.len() == 6);
	assert(st.input.events[3].text == "ü" && st.input.events[4].kind == PASTE && st.input.events[5].kind == COPY);
}

fn void pointer_wheel_resize()
{
	egui_web::State st;
	st.init(4096);
	defer st.free();
	st.on_resize(800, 600, 1.5f);
	assert(st.size_px[0] == 1200 && st.size_px[1] == 900);
	st.on_pointer_button(10, 20, 2, true);
	assert(st.input.events[1].kind == POINTER_BUTTON && st.input.events[1].button.button == SECONDARY);
	st.on_pointer_button(10, 20, 7, true);     // unknown button: ignored
	assert(st.input.events.len() == 2);
	st.on_wheel(egui_web::DOM_DELTA_LINE, 0, 3);
	assert(st.input.events[2].wheel.unit == LINE && st.input.events[2].wheel.delta.y == -3);
	st.set_modifiers(egui_web::MOD_CTRL);
	st.on_wheel(egui_web::DOM_DELTA_PIXEL, 0, -100);
	assert(st.input.events[3].kind == ZOOM && st.input.events[3].zoom > 1.0f);

	RawInput raw = st.take_egui_input(2.5);
	defer raw.free(mem);
	assert(raw.events.len() == 4 && st.input.events.len() == 0);
	assert(raw.pixels_per_point == 1.5f && raw.screen_rect.max.x == 800 && raw.time == 2.5);
	assert(raw.max_texture_side == 4096);
}

fn void cursor_names()
{
	assert(egui_web::cursor_css_name(POINTING_HAND) == "pointer");
	assert(egui_web::cursor_css_name(RESIZE_NW_SE) == "nwse-resize");
	assert(egui_web::cursor_css_name(DEFAULT) == "default");
}

fn void clip_rects()
{
	uint[<4>] r = egui_web::clip_rect_px({ { 10, 10 }, { 20.4f, 30 } }, 2.0f, { 100, 50 });
	assert(r[0] == 20 && r[1] == 20 && r[2] == 21 && r[3] == 30);   // clamped to the 50 px height
	r = egui_web::clip_rect_px({ { 200, 0 }, { 300, 10 } }, 1.0f, { 100, 50 });
	assert(r[2] == 0);
}

fn void paint_commands()
{
	ClippedPrimitive[2] prims;
	foreach (i, &p : prims)
	{
		p.clip_rect = { { 0, 0 }, { 100, 100 } };
		p.primitive.mesh = mesh::with_texture(mem, i == 0 ? epaint::TEXTURE_DEFAULT : (TextureId){ USER, 5 });
		p.primitive.mesh.vertices.push({ .pos = { 0, 0 } });
		p.primitive.mesh.vertices.push({ .pos = { 1, 0 } });
		p.primitive.mesh.vertices.push({ .pos = { 0, 1 } });
		p.primitive.mesh.indices.push(0);
		p.primitive.mesh.indices.push(1);
		p.primitive.mesh.indices.push(2);
	}
	defer foreach (&p : prims) { p.primitive.mesh.vertices.free(); p.primitive.mesh.indices.free(); }
	TexturesDelta delta;
	delta.init(mem);
	defer { delta.set.free(); delta.free.free(); }
	Color32[4] pixels;
	delta.push(epaint::TEXTURE_DEFAULT, image_delta::full(color_image::new({ 2, 2 }, &pixels), epaint::TEXTURE_LINEAR));
	delta.free.push({ MANAGED, 3 });

	egui_web::PaintCommands cmds;
	cmds.init();
	defer cmds.free();
	cmds.encode({ 200, 100 }, 1.0f, { 1, 2, 3, 255 }, &prims, &delta);
	uint[] w = cmds.words.array_view();
	assert(w[0] == egui_web::CMD_BEGIN && w[1] == 200 && w[2] == 100);
	assert(w[3] == 0xFF030201);
	assert(w[6] == 6 && w[8] == 6);                     // 6 vertices, 6 indices
	assert(cmds.indices[3] == 3 && cmds.indices[5] == 5); // second mesh is rebased
	usz i = 9;
	assert(w[i] == egui_web::CMD_SET_TEXTURE && w[i + 7] == 2 && w[i + 8] == 2 && w[i + 4] == 0);
	i += 13;
	assert(w[i] == egui_web::CMD_DRAW && w[i + 1] == 0 && w[i + 8] == 0 && w[i + 9] == 3);
	i += 10;
	assert(w[i] == egui_web::CMD_DRAW && w[i + 1] == (uint)TextureKind.USER.ordinal && w[i + 2] == 5 && w[i + 8] == 3);
	i += 10;
	assert(w[i] == egui_web::CMD_FREE_TEXTURE && w[i + 2] == 3);
	assert(w[i + 4] == egui_web::CMD_END && w.len == i + 5);
}

<* What the test paint callback saw. *>
struct CallbackRecord
{
	int calls;
	PaintCallbackInfo info;
}

<*
 A CallbackFn primitive becomes a CALLBACK command between the DRAWs (in primitive order) with its
 viewport and clip rect in physical pixels; run_callback reaches the user data with the
 PaintCallbackInfo. Foreign callback types and empty clip rects are skipped.
*>
fn void paint_callbacks()
{
	ClippedPrimitive[5] prims;
	Mesh m = mesh::with_texture(mem, epaint::TEXTURE_DEFAULT);
	defer { m.vertices.free(); m.indices.free(); }
	m.vertices.push({ .pos = { 0, 0 } });
	m.vertices.push({ .pos = { 1, 0 } });
	m.vertices.push({ .pos = { 0, 1 } });
	m.indices.push(0);
	m.indices.push(1);
	m.indices.push(2);

	CallbackRecord record;
	egui_web::CallbackFn cb = egui_web::callback_fn::new(fn void(PaintCallbackInfo info, void* user) {
		CallbackRecord* r = user;
		r.calls++;
		r.info = info;
	}, &record);
	int foreign;
	Rect cb_rect = { { -5, 10 }, { 45, 30 } };   // extends left of the canvas
	Rect cb_clip = { { 0, 0 }, { 20, 100 } };
	prims[0] = { { { 0, 0 }, { 100, 100 } }, primitive::mesh(m) };
	prims[1] = { cb_clip, primitive::callback({ cb_rect, any_make(&cb, egui_web::CallbackFn::typeid) }) };
	prims[2] = { { { 0, 0 }, { 100, 100 } }, primitive::callback({ cb_rect, any_make(&foreign, int::typeid) }) };
	prims[3] = { { { 0, 0 }, { 0, 0 } }, primitive::callback({ cb_rect, any_make(&cb, egui_web::CallbackFn::typeid) }) }; // nothing visible
	prims[4] = { { { 0, 0 }, { 100, 100 } }, primitive::mesh(m) };

	TexturesDelta delta;
	delta.init(mem);
	defer { delta.set.free(); delta.free.free(); }
	egui_web::PaintCommands cmds;
	cmds.init();
	defer cmds.free();
	cmds.encode({ 200, 100 }, 2.0f, { 0, 0, 0, 255 }, &prims, &delta);
	uint[] w = cmds.words.array_view();
	usz i = 9;
	assert(w[i] == egui_web::CMD_DRAW && w[i + 8] == 0);
	i += 10;
	assert(w[i] == egui_web::CMD_CALLBACK && w[i + 1] == 0);
	assert(w[i + 2] == 0 && w[i + 3] == 20 && w[i + 4] == 90 && w[i + 5] == 40);   // viewport, px (clamped like ViewportInPixels)
	assert(w[i + 6] == 0 && w[i + 7] == 0 && w[i + 8] == 40 && w[i + 9] == 100);                    // clip, px (clamped)
	i += 10;
	assert(w[i] == egui_web::CMD_DRAW && w[i + 8] == 3);   // the skipped callbacks emit nothing
	i += 10;
	assert(w[i] == egui_web::CMD_END && w.len == i + 1);
	assert(cmds.callbacks.len() == 1 && cmds.warned_unsupported_callback);

	assert(record.calls == 0);
	cmds.run_callback(0);
	cmds.run_callback(7);    // unknown index: ignored
	assert(record.calls == 1);
	assert(record.info.viewport.eq(cb_rect) && record.info.clip_rect.eq(cb_clip));
	assert(record.info.pixels_per_point == 2.0f && record.info.screen_size_px == { 200, 100 });
}

<*
 Regression: wasm-ld's default stack is 64 KiB (below the data), and one egui frame needs more (e.g. the light theme's
 moon button in a custom title bar, whose first frame rasterizes the glyph through make_glyph). Overflowing it traps
 with "memory access out of bounds" at a random stack store. The library manifest must give wasm targets a 1 MiB
 stack, like Rust's wasm32 targets.
*>
fn void wasm_targets_link_with_a_one_mib_stack()
{
	@pool()
	{
		String manifest = (String)file::load(tmem, "manifest.json")!!;
		foreach (String target : { "\"wasm32\"", "\"wasm64\"" })
		{
			sz start = manifest.index_of(target)!!;
			String rest = manifest[start..];
			sz end = rest.index_of("}")!!;
			assert(rest[:end].contains("\"stack-size=1048576\""), "%s has no 1 MiB stack in manifest.json", target);
		}
	};
}
