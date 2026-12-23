<*
 Tests for egui_glow (OpenGL painter) and egui_glfw (GLFW backend).
 The pure tests always run. `render_meshes` needs a display and an OpenGL driver: it is
 skipped (with a message) when no window can be created. Needs the vendor libraries glfw and
 opengl (`c3c vendor-fetch glfw opengl`) and the EGUI_GLFW / EGUI_GLOW features:

   c3c compile-test -D EGUI_GLFW -D EGUI_GLOW --libdir vendor --lib glfw --lib opengl 'src/emath/**' 'src/ecolor/**' \
     'src/epaint/**' 'src/egui/**' 'src/raw_window_handle/**' 'src/egui_glow/**' 'src/egui_glfw/**' tests/egui_glow_test.c3
*>
module egui_glow_test @test @feat(EGUI_GLOW & EGUI_GLFW);
import egui_glow, opengl::gl, egui_glfw, emath, ecolor, epaint, std::io, std::math @norecurse;
import std::collections::maybe, egui;

fn void shader_version_detection()
{
	assert(egui_glow::shader_version_from_gl_version("4.6.0 NVIDIA 555.85") == GL330);
	assert(egui_glow::shader_version_from_gl_version("3.3 (Core Profile) Mesa 24.0.5") == GL330);
	assert(egui_glow::shader_version_from_gl_version("4.1 Metal - 88") == GL330);
	assert(egui_glow::shader_version_from_gl_version("3.2.0") == GL140);
	assert(egui_glow::shader_version_from_gl_version("3.1 Mesa 20.0") == GL140);
	assert(egui_glow::shader_version_from_gl_version("3.0 Mesa") == GL120);
	assert(egui_glow::shader_version_from_gl_version("2.1 INTEL-14.7") == GL120);
	assert(egui_glow::shader_version_from_gl_version("OpenGL ES 3.2 Mesa 23") == ES300);
	assert(egui_glow::shader_version_from_gl_version("OpenGL ES 2.0 (ANGLE)") == ES100);
	assert(egui_glow::shader_version_from_gl_version("WebGL 2.0") == ES300);
	assert(egui_glow::shader_version_from_gl_version("WebGL 1.0") == ES100);
	assert(egui_glow::shader_version_from_gl_version("") == GL120);
}

fn void shader_version_properties()
{
	assert(ShaderVersion.GL330.version_declaration() == "#version 330 core\n");
	assert(ShaderVersion.ES300.version_declaration() == "#version 300 es\n");
	assert(ShaderVersion.GL120.version_declaration() == "#version 120\n");
	assert(ShaderVersion.GL330.is_new_shader_interface());
	assert(ShaderVersion.GL140.is_new_shader_interface());
	assert(ShaderVersion.ES300.is_new_shader_interface());
	assert(!ShaderVersion.GL120.is_new_shader_interface());
	assert(!ShaderVersion.ES100.is_new_shader_interface());
	assert(ShaderVersion.ES100.is_embedded() && ShaderVersion.ES300.is_embedded() && !ShaderVersion.GL330.is_embedded());
}

fn void texture_formats()
{
	TexFormat f = egui_glow::texture_format(GL330);
	assert(f.internal_format == (int)GL_RGBA8 && f.format == GL_RGBA && f.type == GL_UNSIGNED_BYTE);
	assert(egui_glow::texture_format(GL120).internal_format == (int)GL_RGBA8);
	assert(egui_glow::texture_format(ES300).internal_format == (int)GL_RGBA8);
	f = egui_glow::texture_format(ES100);
	assert(f.internal_format == (int)GL_RGBA && f.format == (int)GL_RGBA);
	assert(egui_glow::gl_filter(NEAREST) == (int)GL_NEAREST);
	assert(egui_glow::gl_filter(LINEAR) == (int)GL_LINEAR);
	assert(egui_glow::gl_wrap(CLAMP_TO_EDGE) == (int)GL_CLAMP_TO_EDGE);
	assert(egui_glow::gl_wrap(REPEAT) == (int)GL_REPEAT);
	assert(egui_glow::gl_wrap(MIRRORED_REPEAT) == (int)GL_MIRRORED_REPEAT);
}

fn void scissor_rect_flips_y()
{
	ScissorRect s;
	// 10..30 x 20..40 points at 2x on a 100x100 px target.
	s = egui_glow::clip_rect_to_scissor({ { 10, 20 }, { 30, 40 } }, 2.0f, { 100, 100 })!!;
	assert(s.x == 20 && s.width == 40);
	assert(s.y == 100 - 80 && s.height == 40, "%s", s);
	// Rounded outward.
	s = egui_glow::clip_rect_to_scissor({ { 0.3f, 0.3f }, { 1.2f, 1.2f } }, 1.0f, { 10, 10 })!!;
	assert(s.x == 0 && s.width == 2 && s.height == 2 && s.y == 8);
	// Clamped to the framebuffer.
	s = egui_glow::clip_rect_to_scissor({ { -50, -50 }, { 500, 500 } }, 1.0f, { 64, 32 })!!;
	assert(s.x == 0 && s.y == 0 && s.width == 64 && s.height == 32);
	// Bottom strip: GL y = 0.
	s = egui_glow::clip_rect_to_scissor({ { 0, 24 }, { 64, 32 } }, 1.0f, { 64, 32 })!!;
	assert(s.y == 0 && s.height == 8);
	// Invisible.
	assert(!@ok(egui_glow::clip_rect_to_scissor({ { 70, 0 }, { 80, 10 } }, 1.0f, { 64, 32 })));
	assert(!@ok(egui_glow::clip_rect_to_scissor({ { 5, 5 }, { 5, 9 } }, 1.0f, { 64, 32 })));
}

fn void vertex_layout_and_ndc()
{
	assert(Vertex::size == 20);
	Vertex v;
	assert((usz)((char*)&v.pos - (char*)&v) == egui_glow::VERTEX_POS_OFFSET);
	assert((usz)((char*)&v.uv - (char*)&v) == egui_glow::VERTEX_UV_OFFSET);
	assert((usz)((char*)&v.color - (char*)&v) == egui_glow::VERTEX_COLOR_OFFSET);
	assert(egui_glow::point_to_ndc({ 0, 0 }, { 200, 100 }) == (Vec2){ -1, 1 });
	assert(egui_glow::point_to_ndc({ 200, 100 }, { 200, 100 }) == (Vec2){ 1, -1 });
	assert(egui_glow::point_to_ndc({ 100, 25 }, { 200, 100 }) == (Vec2){ 0, 0.5f });
	Rgba c = egui_glow::color32_to_gamma_rgba({ 255, 0, 51, 255 });
	assert(c[0] == 1.0f && c[1] == 0.0f && math::abs(c[2] - 0.2f) < 1e-6f && c[3] == 1.0f);
}

fn void shader_version_parse()
{
	// Rust's test_shader_version cases.
	assert(egui_glow::shader_version::parse("1.2 OpenGL foo bar") == GL120);
	assert(egui_glow::shader_version::parse("3.0") == GL140);
	assert(egui_glow::shader_version::parse("0.0") == GL120);
	assert(egui_glow::shader_version::parse("OpenGL ES GLSL 3.00 (WebGL2)") == ES300);
	assert(egui_glow::shader_version::parse("OpenGL ES GLSL 1.00 (WebGL)") == ES100);
	assert(egui_glow::shader_version::parse("OpenGL ES GLSL ES 1.00 foo bar") == ES100);
	assert(egui_glow::shader_version::parse("WebGL GLSL ES 3.00 foo bar") == ES300);
	assert(egui_glow::shader_version::parse("WebGL GLSL ES 3.00") == ES300);
	assert(egui_glow::shader_version::parse("WebGL GLSL ES 1.0 foo bar") == ES100);
	// C3's GL330 dialect and GLSL 1.40.
	assert(egui_glow::shader_version::parse("4.60 NVIDIA") == GL330);
	assert(egui_glow::shader_version::parse("3.30") == GL330);
	assert(egui_glow::shader_version::parse("1.40") == GL140);
	assert(egui_glow::shader_version::parse("1.30") == GL120);
}

fn void config_errors_and_callbacks()
{
	GlowConfiguration c = egui_glow::glow_configuration::default_();
	assert(c.vsync && c.hardware_acceleration == PREFERRED && !c.shader_version.has_value);
	assert(egui_glow::gl_error_name(GL_INVALID_ENUM) == "GL_INVALID_ENUM");
	assert(egui_glow::gl_error_name(GL_OUT_OF_MEMORY) == "GL_OUT_OF_MEMORY");
	assert(egui_glow::gl_error_name(0x9242) == "CONTEXT_LOST_WEBGL");
	assert(egui_glow::gl_error_name(1) == "<unknown>");
	TextureOptions o = epaint::TEXTURE_LINEAR;
	assert(egui_glow::gl_min_filter(o) == (int)GL_LINEAR);
	o.has_mipmap_mode = true;
	o.mipmap_mode = LINEAR;
	assert(egui_glow::gl_min_filter(o) == (int)GL_LINEAR_MIPMAP_LINEAR);
	o.minification = NEAREST;
	o.mipmap_mode = NEAREST;
	assert(egui_glow::gl_min_filter(o) == (int)GL_NEAREST_MIPMAP_NEAREST);
	int calls;
	CallbackFn cb = egui_glow::callback_fn::new(fn void(PaintCallbackInfo info, egui_glow::Painter* p, void* user) { (*(int*)user)++; }, &calls);
	cb.f({}, null, cb.user);
	assert(calls == 1);
	egui_glow::Painter p;
	assert(@catch(p.intermediate_fbo()) == egui_glow::NO_INTERMEDIATE_FBO);
	PainterError err = egui_glow::SHADER_COMPILE_FAILED;
	assert(err != egui_glow::GL_LOAD_FAILED);
}

// ---- rendering through a real GL context (skipped without GLFW)

macro bool near(Color32 got, char r, char g, char b)
{
	return math::abs((int)got[0] - r) <= 3 && math::abs((int)got[1] - g) <= 3 && math::abs((int)got[2] - b) <= 3;
}

macro Color32 at(ColorImage* img, float x, float y, float ppp) => img.get((sz)(x * ppp), (sz)(y * ppp));

macro ImageDelta image_delta(Color32[] pixels, sz w, sz h, TextureOptions options = epaint::TEXTURE_LINEAR)
{
	return image_delta::full(color_image::new({ w, h }, pixels), options);
}

fn void render_meshes()
{
	egui_glfw::Window window;
	if (catch err = window.init({ .title = "egui_glow test", .inner_size = { 64, 64 }, .resizable = false, .visible = false, .decorations = false }))
	{
		io::printfn("render_meshes skipped: no display/OpenGL (%s)", err);
		return;
	}
	defer window.destroy();
	window.make_current();
	egui_glow::Painter painter;
	painter.init(&egui_glfw::get_proc_address)!!;
	defer painter.destroy();
	io::printfn("  GL_VERSION %s -> %s, renderer %s", painter.gl_version, painter.shader_version, egui_glow::gl_string(GL_RENDERER));
	assert(painter.max_texture_side() >= 1024);

	float ppp = window.pixels_per_point();
	sz[2] size = window.inner_size_px();
	assert(size[0] >= (sz)(64 * ppp) && size[1] >= (sz)(64 * ppp), "framebuffer %s at ppp %s", size, ppp);

	Color32[4] white = { { 255, 255, 255, 255 }, { 255, 255, 255, 255 }, { 255, 255, 255, 255 }, { 255, 255, 255, 255 } };
	Color32[4] quad = { { 255, 0, 0, 255 }, { 0, 255, 0, 255 }, { 0, 0, 255, 255 }, { 255, 255, 255, 255 } };
	Color32[1] yellow = { { 255, 255, 0, 255 } };
	TextureId user_tex = { USER, 7 };

	TexturesDelta delta;
	delta.init(mem);
	defer
	{
		delta.set.free();
		delta.free.free();
	}
	delta.set.push({ epaint::TEXTURE_DEFAULT, image_delta(&white, 2, 2) });
	delta.set.push({ user_tex, image_delta(&quad, 2, 2, epaint::TEXTURE_NEAREST) });
	ImageDelta patch = image_delta(&yellow, 1, 1, epaint::TEXTURE_NEAREST);
	patch.has_pos = true;
	patch.pos = { 1, 1 };
	delta.set.push({ user_tex, patch });

	Rect full = { { 0, 0 }, { 64, 64 } };
	ClippedPrimitive[5] prims;
	foreach (&p : prims) p.clip_rect = full;
	prims[0].primitive.mesh = mesh::new(mem);
	prims[0].primitive.mesh.add_colored_rect({ { 0, 0 }, { 32, 64 } }, { 255, 0, 0, 255 });         // red left half
	prims[1].primitive.mesh = mesh::new(mem);
	prims[1].primitive.mesh.add_colored_rect({ { 0, 0 }, { 64, 32 } }, { 0, 0, 128, 128 });         // 50% blue (premultiplied) top half
	prims[2].primitive.mesh = mesh::new(mem);
	prims[2].primitive.mesh.add_colored_rect(full, { 0, 255, 0, 255 });                             // green, clipped to the bottom-right corner
	prims[2].clip_rect = { { 48, 48 }, { 64, 64 } };
	prims[3].primitive.mesh = mesh::with_texture(mem, user_tex);
	prims[3].primitive.mesh.add_rect_with_uv({ { 0, 40 }, { 16, 56 } }, { { 0, 0 }, { 1, 1 } }, { 255, 255, 255, 255 });
	prims[4].primitive.mesh = mesh::with_texture(mem, { USER, 999 });                                  // unknown texture: skipped
	prims[4].primitive.mesh.add_colored_rect(full, { 255, 255, 255, 255 });
	defer { foreach (&p : prims) p.primitive.mesh.free(); }

	painter.clear(size, { 0, 0, 0, 1 });
	painter.paint_and_update_textures(size, ppp, &prims, &delta)!!;
	assert(gl::getError() == GL_NO_ERROR);

	ColorImage img = painter.read_screen_rgba(mem, size);
	defer img.free(mem);

	Color32 c = at(&img, 8, 8, ppp);
	assert(near(c, 127, 0, 128), "red under 50%% blue: %s", c);
	c = at(&img, 40, 8, ppp);
	assert(near(c, 0, 0, 128), "50%% blue over black: %s", c);
	c = at(&img, 8, 36, ppp);
	assert(near(c, 255, 0, 0), "red: %s", c);
	c = at(&img, 40, 40, ppp);
	assert(near(c, 0, 0, 0), "outside the scissor: %s", c);
	c = at(&img, 56, 56, ppp);
	assert(near(c, 0, 255, 0), "inside the scissor: %s", c);
	c = at(&img, 47, 56, ppp);
	assert(near(c, 0, 0, 0), "left of the scissor: %s", c);
	c = at(&img, 56, 47, ppp);
	assert(near(c, 0, 0, 0), "above the scissor (y flip): %s", c);
	// The textured quad: texel (0,0) red at the top-left, the patched texel (1,1) yellow at the bottom-right.
	c = at(&img, 4, 44, ppp);
	assert(near(c, 255, 0, 0), "texel 0,0: %s", c);
	c = at(&img, 12, 44, ppp);
	assert(near(c, 0, 255, 0), "texel 1,0: %s", c);
	c = at(&img, 4, 52, ppp);
	assert(near(c, 0, 0, 255), "texel 0,1: %s", c);
	c = at(&img, 12, 52, ppp);
	assert(near(c, 255, 255, 0), "patched texel 1,1: %s", c);

	// Freeing: the texture is gone and painting it is a no-op.
	TexturesDelta free_delta;
	free_delta.init(mem);
	defer
	{
		free_delta.set.free();
		free_delta.free.free();
	}
	free_delta.free.push(user_tex);
	painter.paint_and_update_textures(size, ppp, {}, &free_delta)!!;
	assert(@catch(painter.texture(user_tex)) == egui_glow::TEXTURE_NOT_FOUND);
	assert(@ok(painter.texture(epaint::TEXTURE_DEFAULT)));
	assert(@catch(painter.gl_texture(user_tex)) == egui_glow::TEXTURE_NOT_FOUND);

	// Patching a texture that does not exist fails cleanly.
	assert(@catch(painter.set_texture({ USER, 1234 }, &patch)) == egui_glow::TEXTURE_NOT_FOUND);
}

struct CallbackLog
{
	int calls;
	PaintCallbackInfo info;
	bool had_fbo;
}

fn void render_callbacks_and_clear()
{
	egui_glfw::Window window;
	if (catch err = window.init({ .title = "egui_glow test", .inner_size = { 64, 64 }, .resizable = false, .visible = false, .decorations = false }))
	{
		io::printfn("render_callbacks_and_clear skipped: no display/OpenGL (%s)", err);
		return;
	}
	defer window.destroy();
	window.make_current();
	// Forced dialect, no dithering: painter::new.
	egui_glow::Painter painter = egui_glow::painter::new(&egui_glfw::get_proc_address, "", maybe::value{ShaderVersion}(GL120), false)!!;
	defer painter.destroy();
	assert(painter.shader_version == GL120 && painter.gl() == &egui_glfw::get_proc_address);
	float ppp = window.pixels_per_point();
	sz[<2>] size = window.inner_size_px();

	CallbackLog log;
	CallbackFn cb = egui_glow::callback_fn::new(fn void(PaintCallbackInfo info, egui_glow::Painter* p, void* user) {
		CallbackLog* l = user;
		l.calls++;
		l.info = info;
		l.had_fbo = @ok(p.intermediate_fbo());
		gl::clearColor(1, 0, 0, 1);   // the scissor is the callback's clip rect
		gl::clear(GL_COLOR_BUFFER_BIT);
	}, &log);
	int not_a_callback = 5;

	ClippedPrimitive[4] prims;
	prims[0] = { { { 0, 0 }, { 64, 64 } }, primitive::callback({ { { 8, 8 }, { 40, 40 } }, &cb }) };
	prims[0].clip_rect = { { 0, 0 }, { 24, 64 } };          // only the left part of the callback is visible
	prims[1] = { { { 0, 0 }, { 64, 64 } }, primitive::callback({ { { 40, 40 }, { 60, 60 } }, &not_a_callback }) }; // skipped
	prims[2] = { { { 0, 0 }, { 64, 64 } }, primitive::callback({ { { 0, 0 }, { 0, 10 } }, &cb }) };  // empty rect: not called
	prims[3] = { { { 0, 0 }, { 64, 64 } }, primitive::clear({ { 0, 48 }, { 64, 64 } }) }; // transparent bottom strip

	painter.clear(size, { 0, 0, 1, 1 });
	painter.paint_primitives(size, ppp, &prims);
	assert(gl::getError() == GL_NO_ERROR);
	assert(log.calls == 1 && !log.had_fbo);
	assert(log.info.viewport.eq({ { 8, 8 }, { 40, 40 } }) && log.info.pixels_per_point == ppp);
	assert(log.info.screen_size_px == (uint[<2>])size);

	ColorImage img = painter.read_screen_rgba(mem, size);
	defer img.free(mem);
	Color32 c = at(&img, 12, 12, ppp);
	assert(near(c, 255, 0, 0), "callback: %s", c);
	c = at(&img, 30, 12, ppp);
	assert(near(c, 0, 0, 255), "callback outside its clip rect: %s", c);
	c = at(&img, 50, 50, ppp);
	assert(c[3] == 0 && near(c, 0, 0, 0), "clear primitive: %s", c);
	c = at(&img, 50, 30, ppp);
	assert(near(c, 0, 0, 255), "background: %s", c);

	// read_screen_rgb: bottom row first, 3 bytes per pixel.
	char[] rgb = painter.read_screen_rgb(mem, size);
	defer free(rgb);
	assert(rgb.len == size[0] * size[1] * 3);
	assert(rgb[0] == 0 && rgb[1] == 0 && rgb[2] == 0);       // bottom-left: cleared (alpha dropped)
	sz top_right = ((size[1] - 1) * size[0] + size[0] - 1) * 3;
	assert(rgb[top_right] == 0 && rgb[top_right + 2] == 255, "top-right %s %s %s", rgb[top_right], rgb[top_right + 1], rgb[top_right + 2]); // blue
	sz top_left = (size[1] - 1) * size[0] * 3;
	assert(rgb[top_left] == 255 && rgb[top_left + 2] == 0);  // red: the callback's glClear fills its whole clip rect

	// replace_native_texture: an egui texture's old name is kept for destroy; unknown ids become native.
	gl::GLuint[2] names;
	gl::genTextures(2, &names);
	TextureId native = painter.register_native_texture(names[0], { 1, 1 });
	assert(painter.gl_texture(native)!! == names[0]);
	painter.replace_native_texture(native, names[1]);
	assert(painter.gl_texture(native)!! == names[1] && painter.textures_to_destroy.len() == 0);
	painter.replace_native_texture({ USER, 4242 }, names[0]);
	assert(painter.gl_texture({ USER, 4242 })!! == names[0]);
	Color32[4] white = { { 255, 255, 255, 255 }, { 255, 255, 255, 255 }, { 255, 255, 255, 255 }, { 255, 255, 255, 255 } };
	TextureOptions mip = epaint::TEXTURE_LINEAR;
	mip.has_mipmap_mode = true;
	mip.mipmap_mode = LINEAR;
	ImageDelta d = image_delta(&white, 2, 2, mip);
	painter.set_texture({ MANAGED, 77 }, &d)!!;
	assert(gl::getError() == GL_NO_ERROR);
	gl::GLuint managed_name = painter.gl_texture({ MANAGED, 77 })!!;
	painter.replace_native_texture({ MANAGED, 77 }, names[1]);
	assert(painter.textures_to_destroy.len() == 1 && painter.textures_to_destroy[0] == managed_name);
	painter.free_texture(native);
	painter.free_texture({ USER, 4242 });
	painter.free_texture({ MANAGED, 77 });
	gl::deleteTextures(2, &names);
	assert(egui_glow::check_for_gl_error_impl("test", 1, "") == GL_NO_ERROR);
}

struct GlowFrame
{
	int frames;
	bool clicked;
}

fn void egui_glow_frames()
{
	egui_glfw::Window window;
	if (catch err = window.init({ .title = "EguiGlow test", .inner_size = { 200, 120 }, .resizable = false, .visible = false, .decorations = false }))
	{
		io::printfn("egui_glow_frames skipped: no display/OpenGL (%s)", err);
		return;
	}
	defer window.destroy();
	EguiGlow{egui_glfw::Window, egui_glfw::State} eg;
	eg.init(&window, &egui_glfw::get_proc_address)!!;
	defer eg.destroy();
	assert(eg.egui_winit.input.max_texture_side == eg.painter.max_texture_side());
	EventResponse r = eg.on_window_event(0);
	assert(r.repaint, "the first frame is always painted");

	GlowFrame state;
	for (int i = 0; i < 3; i++)
	{
		eg.run(fn void(egui::Ui* ui, void* user) {
			GlowFrame* s = user;
			s.frames++;
			ui.label("Hello EguiGlow");
			if (ui.button("Click").clicked()) s.clicked = true;
		}, &state);
		if (i == 1) continue;           // run twice without painting: the texture deltas accumulate
		eg.painter.clear(window.inner_size_px(), { 0, 0, 0, 1 });
		eg.paint()!!;
		assert(gl::getError() == GL_NO_ERROR);
	}
	assert(state.frames == 3 && !state.clicked);
	assert(@ok(eg.painter.texture(epaint::TEXTURE_DEFAULT)), "the font atlas was uploaded");
	assert(eg.textures_delta.is_empty() && eg.shapes.len() == 0);

	// The label's text was painted: some pixel of the top-left area is bright.
	ColorImage img = eg.painter.read_screen_rgba(mem, window.inner_size_px());
	defer img.free(mem);
	bool bright;
	for (sz y = 0; y < img.size[1] / 3; y++)
	{
		for (sz x = 0; x < img.size[0] / 2; x++)
		{
			if (img.get(x, y)[0] > 120) bright = true;
		}
	}
	assert(bright, "no text was painted");
	assert(eg.time_until_repaint() >= 0.0);
	eg.destroy();
	eg.destroy();   // idempotent
}

// ---- multiple viewports: a root window + a child window whose GL context shares objects with the root's

<* A mesh filling `rect` with the whole texture `tex` (white vertex colour). *>
macro ClippedPrimitive textured_rect(TextureId tex, Rect rect)
{
	ClippedPrimitive p = { .clip_rect = { { 0, 0 }, { 1000, 1000 } } };
	p.primitive.mesh = mesh::with_texture(mem, tex);
	p.primitive.mesh.add_rect_with_uv(rect, { { 0, 0 }, { 1, 1 } }, { 255, 255, 255, 255 });
	return p;
}

<* Clear `window`'s framebuffer, paint `prims` as `viewport_id` and read the result back. *>
macro ColorImage paint_and_read(egui_glow::Painter* painter, egui_glfw::Window* window, ulong viewport_id, ClippedPrimitive[] prims, TexturesDelta* delta)
{
	window.make_current();
	sz[2] size = window.inner_size_px();
	painter.clear(size, { 0, 0, 0, 1 });
	painter.paint_viewport(viewport_id, size, window.pixels_per_point(), prims, delta)!!;
	assert(gl::getError() == GL_NO_ERROR);
	return painter.read_screen_rgba(mem, size);
}

fn void multi_viewport_shared_contexts()
{
	egui_glfw::Window root;
	if (catch err = root.init({ .title = "egui_glow root", .inner_size = { 64, 64 }, .resizable = false, .visible = false, .decorations = false }))
	{
		io::printfn("multi_viewport_shared_contexts skipped: no display/OpenGL (%s)", err);
		return;
	}
	defer root.destroy();
	root.make_current();
	egui_glow::Painter painter;
	painter.init(&egui_glfw::get_proc_address)!!;
	defer
	{
		root.make_current();
		painter.destroy();
	}
	assert(painter.has_viewport(egui_glow::ROOT_VIEWPORT));

	egui_glfw::Window child;
	if (catch err = child.init({ .title = "egui_glow child", .inner_size = { 48, 48 }, .resizable = false, .visible = false, .decorations = false, .share = &root }))
	{
		io::printfn("multi_viewport_shared_contexts skipped: no shared context (%s)", err);
		return;
	}
	bool child_alive = true;
	defer if (child_alive) child.destroy();
	const ulong CHILD = 0xC41D;
	float ppp_root = root.pixels_per_point();
	float ppp_child = child.pixels_per_point();

	Color32[1] red = { { 255, 0, 0, 255 } };
	Color32[1] green = { { 0, 255, 0, 255 } };
	TextureId tex_a = { USER, 1 };   // uploaded while the root context is current
	TextureId tex_b = { USER, 2 };   // uploaded while the child context is current

	TexturesDelta root_delta;
	root_delta.init(mem);
	TexturesDelta child_delta;
	child_delta.init(mem);
	TexturesDelta none;
	none.init(mem);
	defer
	{
		root_delta.set.free(); root_delta.free.free();
		child_delta.set.free(); child_delta.free.free();
		none.set.free(); none.free.free();
	}
	root_delta.set.push({ tex_a, image_delta(&red, 1, 1, epaint::TEXTURE_NEAREST) });
	child_delta.set.push({ tex_b, image_delta(&green, 1, 1, epaint::TEXTURE_NEAREST) });

	ClippedPrimitive[2] prims = { textured_rect(tex_a, { { 0, 0 }, { 24, 48 } }), textured_rect(tex_b, { { 24, 0 }, { 48, 48 } }) };
	defer { foreach (&p : prims) p.primitive.mesh.free(); }

	for (int frame = 0; frame < 4; frame++)
	{
		// Root: frame 0 uploads tex_a; tex_b only exists from the child's first frame on.
		ColorImage img = paint_and_read(&painter, &root, egui_glow::ROOT_VIEWPORT, &prims, frame == 0 ? &root_delta : &none);
		Color32 c = at(&img, 12, 24, ppp_root);
		assert(near(c, 255, 0, 0), "frame %s: root, tex_a: %s", frame, c);
		c = at(&img, 36, 24, ppp_root);
		if (frame == 0)
		{
			assert(near(c, 0, 0, 0), "frame 0: root, tex_b not uploaded yet: %s", c);
		}
		else
		{
			assert(near(c, 0, 255, 0), "frame %s: root, tex_b (uploaded in the child context): %s", frame, c);
		}
		c = at(&img, 56, 24, ppp_root);
		assert(near(c, 0, 0, 0), "frame %s: root background: %s", frame, c);
		img.free(mem);
		root.swap_buffers();

		// Child: its VAO is created lazily on its first paint; tex_a was uploaded in the root context.
		img = paint_and_read(&painter, &child, CHILD, &prims, frame == 0 ? &child_delta : &none);
		assert(painter.has_viewport(CHILD));
		c = at(&img, 12, 24, ppp_child);
		assert(near(c, 255, 0, 0), "frame %s: child, tex_a (uploaded in the root context): %s", frame, c);
		c = at(&img, 36, 24, ppp_child);
		assert(near(c, 0, 255, 0), "frame %s: child, tex_b: %s", frame, c);
		img.free(mem);
		child.swap_buffers();
	}
	assert(painter.viewports.len() == 2);

	// Free tex_a from the child's delta; the root then skips the mesh that uses it.
	TexturesDelta free_a;
	free_a.init(mem);
	defer { free_a.set.free(); free_a.free.free(); }
	free_a.free.push(tex_a);
	ColorImage img = paint_and_read(&painter, &child, CHILD, &prims, &free_a);
	img.free(mem);
	assert(@catch(painter.texture(tex_a)) == egui_glow::TEXTURE_NOT_FOUND);
	img = paint_and_read(&painter, &root, egui_glow::ROOT_VIEWPORT, &prims, &none);
	Color32 c = at(&img, 12, 24, ppp_root);
	assert(near(c, 0, 0, 0), "root after freeing tex_a: %s", c);
	c = at(&img, 36, 24, ppp_root);
	assert(near(c, 0, 255, 0), "root tex_b: %s", c);
	img.free(mem);

	// Close the child: its VAO is deleted in its own context, then the window goes away.
	child.make_current();
	painter.remove_viewport(CHILD);
	assert(!painter.has_viewport(CHILD) && painter.viewports.len() == 1);
	assert(gl::getError() == GL_NO_ERROR);
	painter.remove_viewport(CHILD);   // unknown ids are ignored
	child.destroy();
	child_alive = false;

	// The root keeps painting.
	img = paint_and_read(&painter, &root, egui_glow::ROOT_VIEWPORT, &prims, &none);
	c = at(&img, 36, 24, ppp_root);
	assert(near(c, 0, 255, 0), "root after closing the child: %s", c);
	img.free(mem);
	// A zero size only updates textures: no per-context objects are created.
	painter.paint_viewport(0x77, { 0, 0 }, 1.0f, {}, &none)!!;
	assert(!painter.has_viewport(0x77));
}

module egui_glfw_test @test @feat(EGUI_GLFW);
import egui, emath, egui_glfw, glfw;

fn void glfw_keys()
{
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_A)!! == Key.A);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_Z)!! == Key.Z);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_0 + 5)!! == Key.NUM5);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_KP_0 + 7)!! == Key.NUM7);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_F1)!! == Key.F1);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_F12)!! == Key.F12);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_ESCAPE)!! == Key.ESCAPE);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_KP_ENTER)!! == Key.ENTER);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_LEFT)!! == Key.ARROW_LEFT);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_PAGE_DOWN)!! == Key.PAGE_DOWN);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_APOSTROPHE)!! == Key.QUOTE);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_GRAVE_ACCENT)!! == Key.BACKTICK);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_KP_ADD)!! == Key.PLUS);
	assert(egui_glfw::glfw_key_to_key(glfw::KEY_EQUAL)!! == Key.EQUALS);
	assert(@catch(egui_glfw::glfw_key_to_key(glfw::KEY_LEFT_SHIFT)) == NOT_FOUND);
	assert(@catch(egui_glfw::glfw_key_to_key(-1)) == NOT_FOUND);
}

fn void glfw_modifiers_and_buttons()
{
	Modifiers m = egui_glfw::modifiers_from_glfw(glfw::MOD_SHIFT | glfw::MOD_ALT);
	assert(m.shift && m.alt && !m.ctrl);
	m = egui_glfw::modifiers_from_glfw(glfw::MOD_CONTROL);
	assert(m.ctrl);
	$if env::DARWIN:
		assert(!m.command);
		assert(egui_glfw::modifiers_from_glfw(glfw::MOD_SUPER).command);
	$else
		assert(m.command);
	$endif
	// A modifier key's own press is applied even if GLFW reported the old state.
	m = egui_glfw::modifiers_after_key({}, glfw::KEY_LEFT_SHIFT, true);
	assert(m.shift);
	m = egui_glfw::modifiers_after_key(m, glfw::KEY_RIGHT_SHIFT, false);
	assert(!m.shift);
	assert(egui_glfw::glfw_button_to_pointer(glfw::MOUSE_BUTTON_LEFT)!! == PointerButton.PRIMARY);
	assert(egui_glfw::glfw_button_to_pointer(glfw::MOUSE_BUTTON_RIGHT)!! == PointerButton.SECONDARY);
	assert(egui_glfw::glfw_button_to_pointer(glfw::MOUSE_BUTTON_MIDDLE)!! == PointerButton.MIDDLE);
	assert(egui_glfw::glfw_button_to_pointer(glfw::MOUSE_BUTTON_4)!! == PointerButton.EXTRA1);
	assert(@catch(egui_glfw::glfw_button_to_pointer(7)) == NOT_FOUND);
}

fn void glfw_cursors_and_text()
{
	assert(egui_glfw::cursor_icon_to_shape(NONE) == 0);
	assert(egui_glfw::cursor_icon_to_shape(DEFAULT) == glfw::ARROW_CURSOR);
	assert(egui_glfw::cursor_icon_to_shape(TEXT) == glfw::IBEAM_CURSOR);
	assert(egui_glfw::cursor_icon_to_shape(POINTING_HAND) == glfw::POINTING_HAND_CURSOR);
	assert(egui_glfw::cursor_icon_to_shape(RESIZE_HORIZONTAL) == glfw::RESIZE_EW_CURSOR);
	assert(egui_glfw::cursor_icon_to_shape(RESIZE_NW_SE) == glfw::RESIZE_NWSE_CURSOR);
	foreach (icon : CursorIcon::values)
	{
		if (icon != NONE) assert(egui_glfw::cursor_icon_to_shape(icon) != 0, "%s", icon);
	}
	assert(egui_glfw::should_emit_text('a', {}));
	assert(!egui_glfw::should_emit_text('a', { .ctrl = true }));
	assert(egui_glfw::should_emit_text('a', { .ctrl = true, .alt = true })); // AltGr
	assert(!egui_glfw::should_emit_text(8, {}));
	assert(!egui_glfw::should_emit_text(0xE000, {}));
	String s = egui_glfw::char32_to_string(mem, 0x1F600)!!;
	defer free(s);
	assert(s == "😀");
}

fn void glfw_coordinates()
{
	// Windows/X11 at 150%: screen coordinates are pixels.
	assert(egui_glfw::screen_to_points(150, 300, 1.0f, 1.5f) == (Pos2){ 100, 200 });
	// Retina Mac: screen coordinates are points, framebuffer is 2x.
	assert(egui_glfw::screen_to_points(100, 200, 2.0f, 2.0f) == (Pos2){ 100, 200 });
	assert(egui_glfw::screen_to_points(10, 20, 1.0f, 1.0f) == (Pos2){ 10, 20 });
}

fn void glfw_drag_emulation()
{
	int[<4>] start = { 100, 100, 400, 300 };
	assert(egui_glfw::drag_result(MOVE, NORTH, start, 10, -5) == (int[<4>]){ 110, 95, 400, 300 });
	assert(egui_glfw::drag_result(RESIZE, EAST, start, 20, 7) == (int[<4>]){ 100, 100, 420, 300 });
	assert(egui_glfw::drag_result(RESIZE, SOUTH_EAST, start, 20, 7) == (int[<4>]){ 100, 100, 420, 307 });
	assert(egui_glfw::drag_result(RESIZE, WEST, start, 20, 7) == (int[<4>]){ 120, 100, 380, 300 });
	assert(egui_glfw::drag_result(RESIZE, NORTH_WEST, start, -10, -10) == (int[<4>]){ 90, 90, 410, 310 });
	// The minimum size holds; the opposite edge stays put.
	assert(egui_glfw::drag_result(RESIZE, NORTH, start, 0, 500, 1, 50) == (int[<4>]){ 100, 350, 400, 50 });
	assert(egui_glfw::drag_result(NONE, NORTH, start, 9, 9) == start);
}
