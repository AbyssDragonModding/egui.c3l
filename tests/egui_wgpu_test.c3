// Tests of egui_wgpu. Build with the feature and the vendor webgpu library, e.g. (Windows):
//   c3c compile-test -D EGUI_WGPU --libdir vendor --lib webgpu 'src/emath/**' 'src/ecolor/**' 'src/epaint/**'
//       'src/raw_window_handle/**' 'src/egui_wgpu/**' tests/egui_wgpu_test.c3

// Helpers live in a plain module: functions in a @test module are run as tests.
module egui_wgpu_test_support @feat(EGUI_WGPU);
import webgpu, emath, ecolor, epaint, egui_wgpu, egui_wgpu::native, egui_wgpu::render_state, egui_wgpu::wgpu_configuration, std::io;

const uint SIZE = 64;           // render target side in pixels (64 * 4 bytes = 256: a valid copy row pitch)

<* A RenderState without a window, rendering into a SIZE x SIZE Rgba8Unorm texture. *>
struct Headless
{
	egui_wgpu::RenderState rs;
	webgpu::Instance instance;
	webgpu::Texture target;
	webgpu::TextureView target_view;
	webgpu::Buffer readback;
}

fn void? Headless.init(&self, egui_wgpu::RendererOptions options = { .msaa_samples = 1, .dithering = false })
{
	egui_wgpu::WgpuConfiguration config = wgpu_configuration::default_();
	self.instance = config.wgpu_setup.new_instance();
	if (!self.instance) return egui_wgpu::REQUEST_ADAPTER_ERROR~;
	defer catch self.instance.release();
	self.rs = render_state::create(&config, self.instance, (webgpu::Surface)null, options)!;
	webgpu::Device device = self.rs.device;
	self.target = device.createTexture(&&(webgpu::TextureDescriptor){
		.label = "target", .usage = { .renderAttachment, .copySource, .textureBinding }, .dimension = DIMENSION_2D,
		.size = { SIZE, SIZE, 1 }, .format = RGBA8_UNORM, .mipLevelCount = 1, .sampleCount = 1 });
	self.target_view = self.target.createView();
	self.readback = native::device_create_buffer(device, &&(native::BufferDescriptor){
		.label = "readback", .usage = { .mapRead, .copyDestination }, .size = SIZE * SIZE * 4 });
}

fn void Headless.destroy(&self)
{
	self.readback.release();
	self.target_view.release();
	self.target.release();
	self.rs.destroy();
	self.instance.release();
}

fn egui_wgpu::Renderer* Headless.renderer(&self) @inline => self.rs.renderer;

<* Wait until `buffer` is mapped for reading. *>
fn void map_and_wait(webgpu::Device device, webgpu::Buffer buffer, usz size)
{
	bool done;
	buffer.mapAsync(READ, 0, size, fn (webgpu::BufferMapAsyncStatus status, void* data) {
		*(bool*)data = true;
		assert(status == SUCCESS, "map failed: %s", status);
	}, &done);
	while (!done) native::device_poll(device, 1);
}

<*
 Clear to white, render `prims` at 2 pixels per point, copy the target into `out`. Returns how
 many command buffers update_buffers gave back (submitted before egui's).
*>
fn usz Headless.render(&self, ClippedPrimitive[] prims, char[<4>][] out)
{
	webgpu::Device device = self.rs.device;
	egui_wgpu::ScreenDescriptor screen = { { SIZE, SIZE }, 2.0f };
	webgpu::CommandEncoder encoder = device.createCommandEncoder();
	webgpu::CommandBuffer[] user = self.renderer().update_buffers(device, self.rs.queue, encoder, prims, &screen, tmem);
	native::RenderPassColorAttachment color = {
		.view = self.target_view, .load_op = CLEAR, .store_op = STORE, .clear_value = { 1, 1, 1, 1 } };
	webgpu::RenderPassEncoder pass = native::begin_render_pass(encoder, &&(native::RenderPassDescriptor){
		.color_attachment_count = 1, .color_attachments = &color });
	self.renderer().render(pass, prims, &screen);
	native::render_pass_end(pass);
	pass.release();
	native::command_encoder_copy_texture_to_buffer(encoder,
		&&(webgpu::ImageCopyTexture){ .texture = self.target, .aspect = ALL },
		&&(native::ImageCopyBuffer){ .layout = { .bytes_per_row = SIZE * 4, .rows_per_image = SIZE }, .buffer = self.readback },
		&&(webgpu::Extent3D){ SIZE, SIZE, 1 });
	webgpu::CommandBuffer commands = encoder.finish();
	encoder.release();
	foreach (b : user)
	{
		self.rs.queue.submit(1, &b);
		b.release();
	}
	self.rs.queue.submit(1, &commands);
	commands.release();

	map_and_wait(device, self.readback, SIZE * SIZE * 4);
	char[<4>]* px = native::buffer_get_const_mapped_range(self.readback, 0, SIZE * SIZE * 4);
	out[..] = px[:SIZE * SIZE];
	self.readback.unmap();
	return user.len;
}

fn void expect(char[<4>][] px, uint x, uint y, Color32 want, int tolerance = 2)
{
	char[<4>] got = px[y * SIZE + x];
	for (int i = 0; i < 4; i++)
	{
		int d = (int)got[i] - (int)want[i];
		assert(d >= -tolerance && d <= tolerance, "pixel (%d, %d): got %s, want %s", x, y, got, want);
	}
}

fn ClippedPrimitive rect_prim(Rect r, Color32 color, TextureId tex = epaint::TEXTURE_DEFAULT, Rect clip = rect::EVERYTHING, bool full_uv = false)
{
	Mesh m = mesh::with_texture(tmem, tex);
	m.add_rect_with_uv(r, full_uv ? rect::from_min_max({ 0, 0 }, { 1, 1 }) : (Rect){ epaint::WHITE_UV, epaint::WHITE_UV }, color);
	return { clip, primitive::mesh(m) };
}

fn ImageDelta image_delta(sz[<2>] size, Color32 fill, TextureOptions options = epaint::TEXTURE_NEAREST)
{
	return image_delta::full(color_image::filled(tmem, size, fill), options);
}

<* Upload the white font texture and a 2x2 user texture (red, green / blue, yellow) with id `user`. *>
fn void upload_test_textures(Headless* h, TextureId user, TextureOptions options = epaint::TEXTURE_NEAREST)
{
	ImageDelta font = image_delta({ 4, 4 }, { 255, 255, 255, 255 });
	h.renderer().update_texture(h.rs.device, h.rs.queue, epaint::TEXTURE_DEFAULT, &font)!!;
	ImageDelta quad = image_delta({ 2, 2 }, { 0, 0, 0, 0 }, options);
	quad.image.pixels[0] = { 255, 0, 0, 255 };
	quad.image.pixels[1] = { 0, 255, 0, 255 };
	quad.image.pixels[2] = { 0, 0, 255, 255 };
	quad.image.pixels[3] = { 255, 255, 0, 255 };
	h.renderer().update_texture(h.rs.device, h.rs.queue, user, &quad)!!;
}

<* Pipeline stored in the CallbackResources by ClearCallback.prepare. *>
struct ClearPipeline
{
	webgpu::RenderPipeline pipeline;
	int prepared;
	int finished;
}

<* A paint callback that overwrites its viewport with transparent black using the renderer's clear pipeline. *>
struct ClearCallback (egui_wgpu::CallbackTrait)
{
	webgpu::RenderPipeline pipeline;
	Rect expected_viewport;
	int painted;
	bool extra_command_buffer;
}

fn void ClearCallback.prepare(&self, webgpu::Device device, webgpu::Queue queue, egui_wgpu::ScreenDescriptor* screen_descriptor,
                              webgpu::CommandEncoder egui_encoder, egui_wgpu::CallbackResources* resources, egui_wgpu::CommandBufferList* out) @dynamic
{
	ClearPipeline* p = resources.get(ClearPipeline) ?? resources.insert((ClearPipeline){ .pipeline = self.pipeline });
	p.prepared++;
	if (self.extra_command_buffer)
	{
		webgpu::CommandEncoder e = device.createCommandEncoder();
		out.push(e.finish());
		e.release();
	}
}

fn void ClearCallback.finish_prepare(&self, webgpu::Device device, webgpu::Queue queue, webgpu::CommandEncoder egui_encoder,
                                     egui_wgpu::CallbackResources* resources, egui_wgpu::CommandBufferList* out) @dynamic
{
	ClearPipeline* p = resources.get(ClearPipeline)!!;
	assert(p.prepared > p.finished, "finish_prepare runs after prepare");
	p.finished++;
}

fn void ClearCallback.paint(&self, PaintCallbackInfo info, webgpu::RenderPassEncoder render_pass, egui_wgpu::CallbackResources* resources) @dynamic
{
	assert(info.viewport.eq(self.expected_viewport), "viewport %s", info.viewport);
	assert(info.pixels_per_point == 2.0f && info.screen_size_px == { SIZE, SIZE });
	ClearPipeline* p = resources.get(ClearPipeline)!!;
	render_pass.setPipeline(p.pipeline);
	render_pass.draw(3, 1, 0, 0);
	self.painted++;
}

<* A callback with only `paint`: prepare and finish_prepare are optional. *>
struct NopCallback (egui_wgpu::CallbackTrait)
{
	int painted;
}

fn void NopCallback.paint(&self, PaintCallbackInfo info, webgpu::RenderPassEncoder render_pass, egui_wgpu::CallbackResources* resources) @dynamic
{
	self.painted++;
}

struct Shot
{
	int calls;
	Color32 top_left;
	Color32 bottom_right;
	sz[<2>] size;
}

fn void on_shot(ColorImage* image, void* user)
{
	Shot* s = user;
	s.calls++;
	s.size = image.size;
	s.top_left = image.pixels[0];
	s.bottom_right = image.pixels[^1];
}

fn webgpu::Adapter? pick_first_adapter(webgpu::Adapter[] adapters, webgpu::Surface surface, void* user)
{
	*(int*)user += 1;
	if (!adapters.len) return egui_wgpu::CUSTOM_NATIVE_ADAPTER_SELECTION_ERROR~;
	return adapters[0];
}

fn webgpu::Adapter? pick_none(webgpu::Adapter[] adapters, webgpu::Surface surface, void* user)
	=> egui_wgpu::CUSTOM_NATIVE_ADAPTER_SELECTION_ERROR~;


module egui_wgpu_test @test @feat(EGUI_WGPU);
import webgpu, emath, ecolor, epaint, raw_window_handle, egui_wgpu, egui_wgpu::native, egui_wgpu_test_support, std::io;
import egui_wgpu::callback, egui_wgpu::capture_state, egui_wgpu::painter, egui_wgpu::render_state, egui_wgpu::renderer;
import egui_wgpu::renderer_options, egui_wgpu::surface_config, egui_wgpu::wgpu_configuration, egui_wgpu::wgpu_setup;
import egui_wgpu::wgpu_setup_create_new;

fn void linked_wgpu_native_version()
{
	assert(native::get_version() >= 0x00130000, "wgpu-native 0.19+ expected, got %x", native::get_version());
	assert(webgpu::TextureFormat::size == 4, "C enums are 4 bytes");
	assert(native::RenderPassColorAttachment::size == 64);
	assert(native::SurfaceCapabilities::size == 56);
	assert(native::InstanceExtras::size == 48);
	assert(native::RenderPassDepthStencilAttachment::size == 40);
	assert(native::DeviceDescriptor::size == 72);
}

fn void vertex_layout_matches_epaint()
{
	assert(Vertex::size == egui_wgpu::VERTEX_STRIDE);
	assert(egui_wgpu::VERTEX_ATTRIBUTES[0].offset == $reflect(Vertex.pos).offset);
	assert(egui_wgpu::VERTEX_ATTRIBUTES[1].offset == $reflect(Vertex.uv).offset);
	assert(egui_wgpu::VERTEX_ATTRIBUTES[2].offset == $reflect(Vertex.color).offset);
	assert(egui_wgpu::VERTEX_ATTRIBUTES[2].format == UNORM_8X4);
	for (uint i = 0; i < 3; i++) assert(egui_wgpu::VERTEX_ATTRIBUTES[i].shader_location == i);
	assert(egui_wgpu::UniformBuffer::size == 16);
}

fn void scissor_rounds_and_clamps()
{
	egui_wgpu::ScissorRect s;
	// ppp 1.5: [10.2, 20.6] * 1.5 = [15.3, 30.9] -> 15, 31
	s = egui_wgpu::scissor_rect(rect::from_min_max({ 10.2, 0 }, { 20.6, 10 }), 1.5f, { 100, 100 })!!;
	assert(s.x == 15 && s.width == 16, "%s", s);
	assert(s.y == 0 && s.height == 15);
	s = egui_wgpu::scissor_rect(rect::EVERYTHING, 1.0f, { 64, 48 })!!;
	assert(s.x == 0 && s.y == 0 && s.width == 64 && s.height == 48);
	s = egui_wgpu::scissor_rect(rect::from_min_max({ -50, -50 }, { 10, 10 }), 2.0f, { 64, 48 })!!;
	assert(s.x == 0 && s.width == 20 && s.height == 20);
	assert(!@ok(egui_wgpu::scissor_rect(rect::from_min_max({ 70, 0 }, { 90, 10 }), 1.0f, { 64, 48 })));
	assert(!@ok(egui_wgpu::scissor_rect(rect::NOTHING, 1.0f, { 64, 48 })));
	assert(!@ok(egui_wgpu::scissor_rect(rect::from_min_max({ 5, 5 }, { 5, 9 }), 1.0f, { 64, 48 })));
}

fn void texture_format_choice()
{
	webgpu::TextureFormat[3] formats = { BGRA8_UNORM_SRGB, RGBA8_UNORM_SRGB, BGRA8_UNORM };
	assert(egui_wgpu::preferred_framebuffer_format(&formats)!! == BGRA8_UNORM);
	webgpu::TextureFormat[2] srgb_only = { BGRA8_UNORM_SRGB, RGBA8_UNORM_SRGB };
	assert(egui_wgpu::preferred_framebuffer_format(&srgb_only)!! == BGRA8_UNORM_SRGB);
	assert(@catch(egui_wgpu::preferred_framebuffer_format({})) == egui_wgpu::NO_SURFACE_FORMATS_AVAILABLE);
	assert(egui_wgpu::fragment_entry_point(BGRA8_UNORM_SRGB) == "fs_main_linear_framebuffer");
	assert(egui_wgpu::fragment_entry_point(BGRA8_UNORM) == "fs_main_gamma_framebuffer");

	assert(egui_wgpu::depth_format_from_bits(0, 8)!! == STENCIL8);
	assert(egui_wgpu::depth_format_from_bits(16, 0)!! == DEPTH16_UNORM);
	assert(egui_wgpu::depth_format_from_bits(24, 0)!! == DEPTH24_PLUS);
	assert(egui_wgpu::depth_format_from_bits(24, 8)!! == DEPTH24_PLUS_STENCIL8);
	assert(egui_wgpu::depth_format_from_bits(32, 0)!! == DEPTH32_FLOAT);
	assert(egui_wgpu::depth_format_from_bits(32, 8)!! == DEPTH32_FLOAT_STENCIL8);
	assert(@catch(egui_wgpu::depth_format_from_bits(0, 0)) == egui_wgpu::NO_DEPTH_FORMAT);
	assert(@catch(egui_wgpu::depth_format_from_bits(24, 4)) == egui_wgpu::NO_DEPTH_FORMAT);
}

fn void present_and_alpha_mode_choice()
{
	webgpu::PresentMode[3] modes = { FIFO, IMMEDIATE, MAILBOX };
	assert(egui_wgpu::supported_present_mode(&modes, FIFO) == FIFO);
	assert(egui_wgpu::supported_present_mode(&modes, MAILBOX) == MAILBOX);
	assert(egui_wgpu::supported_present_mode(modes[:2], MAILBOX) == IMMEDIATE);
	assert(egui_wgpu::supported_present_mode(modes[:1], IMMEDIATE) == FIFO);
	assert(egui_wgpu::supported_present_mode(modes[:1], FIFO_RELAXED) == FIFO);
	webgpu::CompositeAlphaMode[3] alpha = { OPAQUE, UNPREMULTIPLIED, PREMULTIPLIED };
	assert(egui_wgpu::transparent_alpha_mode(&alpha, true) == PREMULTIPLIED);
	assert(egui_wgpu::transparent_alpha_mode(alpha[:2], true) == UNPREMULTIPLIED);
	assert(egui_wgpu::transparent_alpha_mode(&alpha, false) == AUTO);
	assert(egui_wgpu::transparent_alpha_mode(alpha[:1], true) == AUTO);
}

fn void samplers_and_buffers()
{
	bool[12] seen;
	foreach (mag : TextureFilter::values)
	{
		foreach (min : TextureFilter::values)
		{
			foreach (wrap : TextureWrapMode::values)
			{
				usz i = egui_wgpu::sampler_index({ .magnification = mag, .minification = min, .wrap_mode = wrap });
				assert(i < 12 && !seen[i]);
				seen[i] = true;
			}
		}
	}
	assert(egui_wgpu::grow_buffer_size(1, 1024) == 1024);
	assert(egui_wgpu::grow_buffer_size(1025, 1024) == 2048);
	assert(egui_wgpu::grow_buffer_size(5000, 1024) == 8192);
	egui_wgpu::ScreenDescriptor screen = { { 200, 100 }, 2.0f };
	assert(screen.screen_size_in_points() == { 100.0f, 50.0f });
	// Texture flags: bit 0 nearest, bits 1+ wrap mode; every value has a buffer.
	assert(egui_wgpu::texture_flags(false, egui_wgpu::wrap_mode_flag(CLAMP_TO_EDGE)) == 0);
	assert(egui_wgpu::texture_flags(true, egui_wgpu::wrap_mode_flag(REPEAT)) == 3);
	assert(egui_wgpu::texture_flags(true, egui_wgpu::wrap_mode_flag(MIRRORED_REPEAT)) == egui_wgpu::NUM_TEXTURE_FLAGS - 1);
	assert(egui_wgpu::address_mode_wrap_flag(MIRROR_REPEAT) == egui_wgpu::WRAP_MODE_MIRRORED_REPEAT);
	assert(egui_wgpu::address_mode_wrap_flag(CLAMP_TO_EDGE) == egui_wgpu::WRAP_MODE_CLAMP_TO_EDGE);
	assert(renderer_options::PREDICTABLE.predictable_texture_filtering && !renderer_options::PREDICTABLE.dithering);
	assert(egui_wgpu::DEFAULT_RENDERER_OPTIONS.dithering && egui_wgpu::DEFAULT_RENDERER_OPTIONS.depth_stencil_format == UNDEFINED);
}

fn void configuration_and_setup()
{
	assert(surface_config::LOW_LATENCY.desired_maximum_frame_latency == 1);
	assert(surface_config::HIGH_THROUGHPUT.desired_maximum_frame_latency == 2);
	assert(surface_config::HIGH_THROUGHPUT.present_mode == FIFO);
	assert(surface_config::LOW_LATENCY != surface_config::HIGH_THROUGHPUT);

	egui_wgpu::WgpuConfiguration config = wgpu_configuration::default_();
	assert(config.surface == surface_config::HIGH_THROUGHPUT);
	assert(config.wgpu_setup.kind == CREATE_NEW && config.wgpu_setup.create_new.display_handle == null);
	assert(config.with_surface_config(surface_config::LOW_LATENCY).surface == surface_config::LOW_LATENCY);
	assert(config.on_surface_status(OUTDATED, null) == RECONFIGURE);
	assert(config.on_surface_status(LOST, null) == RECREATE_SURFACE);
	assert(config.on_surface_status(TIMEOUT, null) == SKIP_FRAME);

	native::InstanceBackend b = egui_wgpu::parse_backends("Vulkan, dx12,gl ,bogus");
	assert(b.vulkan && b.dx12 && b.gl && !b.metal && !b.dx11 && !b.browser_webgpu);
	assert((uint)egui_wgpu::parse_backends("metal,webgpu,dx11") == (1 << 2 | 1 << 5 | 1 << 4));
	assert((uint)native::BACKENDS_PRIMARY == 0b101101 && (uint)native::BACKENDS_SECONDARY == 0b010010);

	assert(egui_wgpu::parse_vendor_id(0x10DE) == "NVIDIA");
	assert(egui_wgpu::parse_vendor_id(0x8086) == "Intel");
	assert(egui_wgpu::parse_vendor_id(0x1002) == "AMD");
	assert(egui_wgpu::parse_vendor_id(0x10005) == "Mesa");
	assert(egui_wgpu::parse_vendor_id(42) == "Unknown");
	webgpu::AdapterProperties info = { .vendorID = 0x10DE, .deviceID = 0x2484, .name = "GPU", .adapterType = DISCRETE_GPU, .backendType = VULKAN };
	String s = egui_wgpu::adapter_info_summary(tmem, &info);
	assert(s == `backend: VULKAN, device_type: DISCRETE_GPU, name: "GPU", vendor: NVIDIA (0x10DE), device: 0x2484`, "%s", s);

	NativeWindowHandle handle = raw_window_handle::xlib_window_handle((void*)(uptr)0x1234, 7);
	egui_wgpu::WgpuSetup setup = wgpu_setup::from_display_handle((egui_wgpu::EguiDisplayHandle)&handle);
	assert(setup.kind == CREATE_NEW && setup.create_new.display_handle.clone_for_wgpu() == (void*)(uptr)0x1234);
	egui_wgpu::EguiDisplayHandle copy = setup.create_new.display_handle.clone_display_handle(tmem);
	assert(copy.clone_for_wgpu() == (void*)(uptr)0x1234 && copy.ptr != &handle);
	egui_wgpu::WgpuSetupCreateNew c = wgpu_setup_create_new::without_display_handle();
	assert(c.device_descriptor != null && c.native_adapter_selector == null);
	assert(wgpu_setup::create_new(c).kind == CREATE_NEW);
	assert(wgpu_setup::existing({}).kind == EXISTING);
}

fn void callback_resources_type_map()
{
	egui_wgpu::CallbackResources res;
	defer res.free();
	assert(res.len() == 0 && !res.contains(int));
	assert(@catch(res.get(int)) == NOT_FOUND);
	int* i = res.insert(41);
	*i += 1;
	res.insert((double)2.5);
	assert(*res.get(int)!! == 42 && *res.get(double)!! == 2.5 && res.len() == 2);
	res.insert(7);                // replaces the int
	assert(*res.get(int)!! == 7 && res.len() == 2);
	assert(res.remove(int) && !res.remove(int) && !res.contains(int) && res.len() == 1);
	res.clear();
	assert(res.len() == 0);
}

fn void painter_without_window()
{
	Painter p = painter::new(wgpu_configuration::default_(), false, egui_wgpu::DEFAULT_RENDERER_OPTIONS);
	defer p.destroy();
	if (!p.instance) return;
	assert(@catch(p.render_state()) == egui_wgpu::NO_RENDER_STATE);
	assert(@catch(p.max_texture_side()) == egui_wgpu::NO_RENDER_STATE);
	assert(@catch(p.set_window({})) == egui_wgpu::HANDLE_ERROR || @ok(p.set_window({})));   // an empty handle clears the surface
	p.set_surface_config(surface_config::LOW_LATENCY);
	assert(p.surface_config() == surface_config::LOW_LATENCY);
	p.set_transparent(true);                     // no surface: nothing happens
	p.on_window_resize_state_change(true);
	p.on_window_resized(10, 10);
	assert(p.paint_and_update_textures(1.0f, { 0, 0, 0, 1 }, {})!! == 0.0f);
	assert(egui_wgpu::surface_size({}) == { 0, 0 });
}

<*
 Renders into an offscreen 64x64 texture at pixels_per_point = 2 (a 32x32 point scene) on
 whatever adapter wgpu finds, and checks solid fills, premultiplied blending, nearest sampling
 of a 2x2 texture, partial texture updates, clip rects, freeing, and zero WebGPU errors.
*>
fn void headless_render_and_readback()
{
	egui_wgpu_test_support::Headless h;
	if (catch err = h.init())
	{
		io::printfn("  (skipped: no WebGPU adapter: %s)", err);
		return;
	}
	defer h.destroy();
	uint errors = egui_wgpu::error_count();
	assert(h.rs.target_format == RGBA8_UNORM && h.rs.available_adapters.len > 0);

	TextureId user = { USER, 7 };
	egui_wgpu_test_support::upload_test_textures(&h, user);
	// Partial update: the bottom-right texel becomes magenta.
	ImageDelta patch = egui_wgpu_test_support::image_delta({ 1, 1 }, { 255, 0, 255, 255 });
	patch.has_pos = true;
	patch.pos = { 1, 1 };
	h.renderer().update_texture(h.rs.device, h.rs.queue, user, &patch)!!;
	// A partial update of an unknown texture fails.
	assert(@catch(h.renderer().update_texture(h.rs.device, h.rs.queue, { USER, 99 }, &patch)) == egui_wgpu::TEXTURE_NOT_FOUND);
	egui_wgpu::Texture* t = h.renderer().texture(user)!!;
	assert(t.texture && t.size == { 2, 2 } && t.options.get()!!.magnification == NEAREST);

	ClippedPrimitive[5] prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 16, 16 }), { 255, 0, 0, 255 }),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 16, 0 }, { 32, 16 }), { 0, 0, 0, 128 }),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 16 }, { 16, 32 }), { 255, 255, 255, 255 }, user, full_uv: true),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 16, 16 }, { 32, 32 }), { 0, 255, 0, 255 },
		                                  clip: rect::from_min_max({ 16, 16 }, { 24, 32 })),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 24, 16 }, { 32, 32 }), { 0, 0, 255, 255 }, { USER, 1234 }),
	};
	char[<4>][egui_wgpu_test_support::SIZE * egui_wgpu_test_support::SIZE] px;
	assert(h.render(&prims, &px) == 0);

	egui_wgpu_test_support::expect(&px, 4, 4, { 255, 0, 0, 255 });       // solid red
	egui_wgpu_test_support::expect(&px, 40, 8, { 127, 127, 127, 255 });   // 50% black over white
	egui_wgpu_test_support::expect(&px, 8, 40, { 255, 0, 0, 255 });       // texel (0, 0)
	egui_wgpu_test_support::expect(&px, 24, 40, { 0, 255, 0, 255 });     // texel (1, 0)
	egui_wgpu_test_support::expect(&px, 8, 56, { 0, 0, 255, 255 });       // texel (0, 1)
	egui_wgpu_test_support::expect(&px, 24, 56, { 255, 0, 255, 255 });   // texel (1, 1), patched
	egui_wgpu_test_support::expect(&px, 40, 40, { 0, 255, 0, 255 });      // inside the clip rect
	egui_wgpu_test_support::expect(&px, 52, 40, { 255, 255, 255, 255 }); // clipped away
	egui_wgpu_test_support::expect(&px, 60, 60, { 255, 255, 255, 255 }); // unknown texture: skipped

	// Free the user texture: its rect is skipped from now on.
	h.renderer().free_texture(user);
	assert(@catch(h.renderer().texture(user)) == egui_wgpu::TEXTURE_NOT_FOUND);
	h.render(&prims, &px);
	egui_wgpu_test_support::expect(&px, 8, 40, { 255, 255, 255, 255 });
	egui_wgpu_test_support::expect(&px, 4, 4, { 255, 0, 0, 255 });
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

<*
 Paint callbacks (prepare -> finish_prepare -> paint, with resources and extra command buffers),
 a callback with only `paint`, Primitive CLEAR, and that egui drawing continues after both.
*>
fn void headless_callbacks_and_clear()
{
	egui_wgpu_test_support::Headless h;
	if (catch h.init()) return;
	defer h.destroy();
	uint errors = egui_wgpu::error_count();
	egui_wgpu_test_support::upload_test_textures(&h, { USER, 1 });

	Rect cb_rect = rect::from_min_max({ 0, 0 }, { 8, 8 });
	egui_wgpu_test_support::ClearCallback cb = { .pipeline = h.renderer().clear_pipeline, .expected_viewport = cb_rect, .extra_command_buffer = true };
	egui_wgpu_test_support::NopCallback nop;
	ClippedPrimitive[6] prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 32, 32 }), { 255, 0, 0, 255 }),
		// A callback over the top-left 8x8 points, clipped to its left half.
		{ rect::from_min_max({ 0, 0 }, { 4, 32 }), primitive::callback(callback::new_paint_callback(cb_rect, &cb)) },
		{ rect::EVERYTHING, primitive::callback(callback::new_paint_callback(cb_rect, &nop)) },
		// A callback of another backend is ignored.
		{ rect::EVERYTHING, primitive::callback({ cb_rect, &cb_rect }) },
		// Clear the bottom-right 8x8 points, inside the clip rect only.
		{ rect::from_min_max({ 24, 24 }, { 28, 32 }), primitive::clear(rect::from_min_max({ 24, 24 }, { 32, 32 })) },
		// Drawn after the callback and the clear: the pipeline is restored.
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 12, 12 }, { 16, 16 }), { 0, 0, 255, 255 }),
	};
	char[<4>][egui_wgpu_test_support::SIZE * egui_wgpu_test_support::SIZE] px;
	assert(h.render(&prims, &px) == 1, "the extra command buffer of prepare");

	assert(cb.painted == 1 && nop.painted == 1);
	egui_wgpu_test_support::ClearPipeline* res = h.renderer().callback_resources.get(egui_wgpu_test_support::ClearPipeline)!!;
	assert(res.prepared == 1 && res.finished == 1);
	egui_wgpu_test_support::expect(&px, 2, 2, { 0, 0, 0, 0 });         // callback: cleared
	egui_wgpu_test_support::expect(&px, 12, 2, { 255, 0, 0, 255 });    // outside the callback's clip rect
	egui_wgpu_test_support::expect(&px, 20, 20, { 255, 0, 0, 255 });   // outside the callback's rect
	egui_wgpu_test_support::expect(&px, 50, 50, { 0, 0, 0, 0 });       // cleared
	egui_wgpu_test_support::expect(&px, 60, 60, { 255, 0, 0, 255 });   // outside the clear's clip rect
	egui_wgpu_test_support::expect(&px, 26, 26, { 0, 0, 255, 255 });   // drawn after both
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

<*
 A WebGPU texture registered with register_native_texture and re-pointed with
 update_egui_texture_from_wgpu_texture; then the predictable-filtering renderer.
*>
fn void headless_native_textures_and_predictable_filtering()
{
	egui_wgpu_test_support::Headless h;
	if (catch h.init()) return;
	defer h.destroy();
	uint errors = egui_wgpu::error_count();
	webgpu::Device device = h.rs.device;
	egui_wgpu_test_support::upload_test_textures(&h, { USER, 1000 });

	// Our own 2x1 texture: green, blue.
	webgpu::Texture own = device.createTexture(&&(webgpu::TextureDescriptor){
		.usage = { .textureBinding, .copyDestination }, .dimension = DIMENSION_2D,
		.size = { 2, 1, 1 }, .format = RGBA8_UNORM, .mipLevelCount = 1, .sampleCount = 1 });
	defer own.release();
	Color32[2] texels = { { 0, 255, 0, 255 }, { 0, 0, 255, 255 } };
	native::queue_write_texture(h.rs.queue, &&(webgpu::ImageCopyTexture){ .texture = own, .aspect = ALL }, &texels, 8,
		&&(native::TextureDataLayout){ .bytes_per_row = 8, .rows_per_image = 1 }, &&(webgpu::Extent3D){ 2, 1, 1 });
	webgpu::TextureView view = own.createView();
	TextureId id = h.renderer().register_native_texture(device, view, NEAREST);
	view.release();     // the renderer holds a reference
	egui_wgpu::Texture* t = h.renderer().texture(id)!!;
	assert(!t.texture && !@ok(t.options.get()) && t.user_sampler);

	ClippedPrimitive[1] prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 32, 32 }), { 255, 255, 255, 255 }, id, full_uv: true),
	};
	char[<4>][egui_wgpu_test_support::SIZE * egui_wgpu_test_support::SIZE] px;
	h.render(&prims, &px);
	egui_wgpu_test_support::expect(&px, 8, 30, { 0, 255, 0, 255 });
	egui_wgpu_test_support::expect(&px, 56, 30, { 0, 0, 255, 255 });

	// Point the id at the renderer's white font texture instead.
	webgpu::TextureView font_view = h.renderer().texture(epaint::TEXTURE_DEFAULT)!!.view;
	h.renderer().update_egui_texture_from_wgpu_texture(device, font_view, LINEAR, id)!!;
	assert(@catch(h.renderer().update_egui_texture_from_wgpu_texture(device, font_view, LINEAR, { USER, 555 })) == egui_wgpu::TEXTURE_NOT_FOUND);
	h.render(&prims, &px);
	egui_wgpu_test_support::expect(&px, 8, 30, { 255, 255, 255, 255 });
	h.renderer().free_texture(id);

	// With sampler options: repeat wrapping, so uv 0..2 shows the 2x2 texture twice per axis.
	webgpu::SamplerDescriptor desc = egui_wgpu::user_sampler_descriptor(NEAREST);
	desc.addressModeU = REPEAT;
	desc.addressModeV = REPEAT;
	TextureId tiled = h.renderer().register_native_texture_with_sampler_options(device, h.renderer().texture({ USER, 1000 })!!.view, desc);
	Mesh m = mesh::with_texture(tmem, tiled);
	m.add_rect_with_uv(rect::from_min_max({ 0, 0 }, { 32, 32 }), rect::from_min_max({ 0, 0 }, { 2, 2 }), { 255, 255, 255, 255 });
	prims[0] = { rect::EVERYTHING, primitive::mesh(m) };
	h.render(&prims, &px);
	egui_wgpu_test_support::expect(&px, 4, 4, { 255, 0, 0, 255 });      // (0, 0) of the first tile
	egui_wgpu_test_support::expect(&px, 36, 4, { 255, 0, 0, 255 });     // (0, 0) of the second tile
	egui_wgpu_test_support::expect(&px, 52, 52, { 255, 255, 0, 255 });   // (1, 1) of the last tile
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

<* The predictable (shader) texture filtering gives the same nearest and repeat results. *>
fn void headless_predictable_texture_filtering()
{
	egui_wgpu_test_support::Headless h;
	if (catch h.init(renderer_options::PREDICTABLE)) return;
	defer h.destroy();
	uint errors = egui_wgpu::error_count();
	TextureId user = { USER, 3 };
	egui_wgpu_test_support::upload_test_textures(&h, user, { .magnification = NEAREST, .minification = NEAREST, .wrap_mode = REPEAT });
	Mesh m = mesh::with_texture(tmem, user);
	m.add_rect_with_uv(rect::from_min_max({ 0, 0 }, { 32, 32 }), rect::from_min_max({ 0, 0 }, { 2, 2 }), { 255, 255, 255, 255 });
	ClippedPrimitive[1] prims = { { rect::EVERYTHING, primitive::mesh(m) } };
	char[<4>][egui_wgpu_test_support::SIZE * egui_wgpu_test_support::SIZE] px;
	h.render(&prims, &px);
	egui_wgpu_test_support::expect(&px, 4, 4, { 255, 0, 0, 255 });
	egui_wgpu_test_support::expect(&px, 20, 4, { 0, 255, 0, 255 });
	egui_wgpu_test_support::expect(&px, 36, 4, { 255, 0, 0, 255 });
	egui_wgpu_test_support::expect(&px, 52, 52, { 255, 255, 0, 255 });
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

<* CaptureState: render into its texture, copy it to a buffer and read it back into a ColorImage. *>
fn void headless_capture_state()
{
	egui_wgpu_test_support::Headless h;
	if (catch h.init()) return;
	defer h.destroy();
	uint errors = egui_wgpu::error_count();
	webgpu::Device device = h.rs.device;
	egui_wgpu_test_support::upload_test_textures(&h, { USER, 1 });

	egui_wgpu::CaptureState capture = capture_state::new(device, { 8, 8, 1 }, RGBA8_UNORM);
	defer capture.destroy();
	capture.update(device, { 40, 30, 1 });   // a resize recreates the texture (40 px: padded rows)
	assert(capture.texture.getWidth() == 40 && capture.padding.padded_bytes_per_row == 256);
	assert(egui_wgpu::buffer_padding(64).padded_bytes_per_row == 256 && egui_wgpu::buffer_padding(65).padded_bytes_per_row == 512);

	ClippedPrimitive[2] prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 20, 15 }), { 0, 0, 255, 255 }),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 10, 7.5 }, { 20, 15 }), { 0, 255, 0, 255 }),
	};
	egui_wgpu::ScreenDescriptor screen = { { 40, 30 }, 2.0f };
	webgpu::CommandEncoder encoder = device.createCommandEncoder();
	h.renderer().update_buffers(device, h.rs.queue, encoder, &prims, &screen);
	webgpu::TextureView view = capture.texture.createView();
	native::RenderPassColorAttachment color = { .view = view, .load_op = CLEAR, .store_op = STORE, .clear_value = { 1, 1, 1, 1 } };
	webgpu::RenderPassEncoder pass = native::begin_render_pass(encoder, &&(native::RenderPassDescriptor){
		.color_attachment_count = 1, .color_attachments = &color });
	h.renderer().render(pass, &prims, &screen);
	native::render_pass_end(pass);
	pass.release();
	view.release();
	webgpu::Buffer buffer = capture.copy_textures(device, null, encoder);
	webgpu::CommandBuffer commands = encoder.finish();
	encoder.release();
	h.rs.queue.submit(1, &commands);
	commands.release();

	egui_wgpu_test_support::Shot shot;
	egui_wgpu::ScreenshotCallback[2] callbacks = { { &egui_wgpu_test_support::on_shot, &shot }, { &egui_wgpu_test_support::on_shot, &shot } };
	capture.read_screen_rgba(buffer, &callbacks);
	native::device_poll(device, 1);
	assert(shot.calls == 2, "both callbacks ran");
	assert(shot.size == { 40, 30 });
	assert(shot.top_left == { 0, 0, 255, 255 } && shot.bottom_right == { 0, 255, 0, 255 }, "%s %s", shot.top_left, shot.bottom_right);
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

<* RenderState::create with a custom adapter selector, and with an existing setup. *>
fn void render_state_setups()
{
	egui_wgpu::WgpuConfiguration config = wgpu_configuration::default_();
	webgpu::Instance instance = config.wgpu_setup.new_instance();
	if (!instance) return;
	defer instance.release();
	int calls;
	config.wgpu_setup.create_new.native_adapter_selector = &egui_wgpu_test_support::pick_first_adapter;
	config.wgpu_setup.create_new.native_adapter_selector_user = &calls;
	egui_wgpu::RenderState? rs = render_state::create(&config, instance, (webgpu::Surface)null, egui_wgpu::DEFAULT_RENDERER_OPTIONS);
	if (catch err = rs)
	{
		assert(err == egui_wgpu::CUSTOM_NATIVE_ADAPTER_SELECTION_ERROR, "%s", err);   // no adapter at all
		return;
	}
	defer rs.destroy();
	assert(calls == 1 && rs.adapter == rs.available_adapters[0]);
	assert(rs.renderer.max_texture_side() >= 2048);

	config.wgpu_setup.create_new.native_adapter_selector = &egui_wgpu_test_support::pick_none;
	assert(@catch(render_state::create(&config, instance, (webgpu::Surface)null, egui_wgpu::DEFAULT_RENDERER_OPTIONS))
	       == egui_wgpu::CUSTOM_NATIVE_ADAPTER_SELECTION_ERROR);

	egui_wgpu::WgpuConfiguration existing = { .wgpu_setup = wgpu_setup::existing({ instance, rs.adapter, rs.device, rs.queue }) };
	webgpu::Instance same = existing.wgpu_setup.new_instance();
	assert(same == instance);
	same.release();
	egui_wgpu::RenderState rs2 = render_state::create(&existing, instance, (webgpu::Surface)null, egui_wgpu::DEFAULT_RENDERER_OPTIONS)!!;
	defer rs2.destroy();
	assert(rs2.device == rs.device && rs2.queue == rs.queue && rs2.target_format == RGBA8_UNORM);
}

<*
 The RenderState, its Renderer, the renderer's lists and callback resources, and the CaptureState read-back all
 allocate with the allocator they were given, and give everything back on destroy.
*>
fn void render_state_and_capture_use_the_given_allocator()
{
	egui_wgpu::WgpuConfiguration config = wgpu_configuration::default_();
	webgpu::Instance instance = config.wgpu_setup.new_instance();
	if (!instance) return;
	defer instance.release();
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Allocator a = &tracker;
	egui_wgpu::RenderState? rs = render_state::create(&config, instance, (webgpu::Surface)null, egui_wgpu::DEFAULT_RENDERER_OPTIONS, a);
	if (catch rs) return;   // no adapter
	assert(rs.allocator == a && rs.renderer.allocator == a && rs.renderer.callback_resources.allocator == a);
	assert(tracker.allocation_count() > 0, "the renderer and its lists come from the tracker");
	rs.renderer.callback_resources.insert(42);
	egui_wgpu::CaptureState capture = capture_state::new(rs.device, { 4, 4, 1 }, RGBA8_UNORM, a);
	assert(capture.allocator == a);
	capture.destroy();
	rs.destroy();
	assert(tracker.allocation_count() == 0, "%d allocations left", tracker.allocation_count());
}

// Raw Win32 windows for the multi-viewport test (the wgpu suite has no window backend).
module egui_wgpu_test_support @feat(EGUI_WGPU) @feat(WIN32);
import raw_window_handle, egui_wgpu;

extern fn void* create_window_ex_a(uint ex_style, ZString class_name, ZString title, uint style, int x, int y, int w, int h,
                                   void* parent, void* menu, void* instance, void* param) @cname("CreateWindowExA");
extern fn int destroy_window(void* hwnd) @cname("DestroyWindow");
extern fn void* get_module_handle_a(ZString name) @cname("GetModuleHandleA");
extern fn int set_window_pos(void* hwnd, void* insert_after, int x, int y, int cx, int cy, uint flags) @cname("SetWindowPos");
extern fn int peek_message_a(void* msg, void* hwnd, uint filter_min, uint filter_max, uint remove) @cname("PeekMessageA");
extern fn long dispatch_message_a(void* msg) @cname("DispatchMessageA");

<*
 A visible, non-activating popup window (system STATIC class) with a `w` x `h` client area.
 @return? egui_wgpu::HANDLE_ERROR : "the window could not be created"
*>
fn NativeWindowHandle? open_test_window(int x, int w, int h)
{
	// WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, WS_POPUP | WS_VISIBLE
	void* hwnd = create_window_ex_a(0x80 | 0x08000000, "STATIC", "egui_wgpu test", 0x80000000 | 0x10000000, x, 40, w, h,
	                                null, null, get_module_handle_a(null), null);
	if (!hwnd) return egui_wgpu::HANDLE_ERROR~;
	return raw_window_handle::win32_window_handle(get_module_handle_a(null), hwnd);
}

fn void close_test_window(NativeWindowHandle window) => (void)destroy_window((void*)(uptr)window.window);

<* Resize the window (its client area: popups have no frame). *>
fn void resize_test_window(NativeWindowHandle window, int w, int h)
{
	// SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
	set_window_pos((void*)(uptr)window.window, null, 0, 0, w, h, 0x2 | 0x4 | 0x10);
}

<* Dispatch the pending messages of this thread's windows. *>
fn void pump_test_windows()
{
	char[64] msg;
	while (peek_message_a(&msg, null, 0, 0, 1)) dispatch_message_a(&msg);
}

module egui_wgpu_test_support @feat(EGUI_WGPU) @feat(!WIN32);
import raw_window_handle, egui_wgpu;
<* No raw windows outside Windows: the multi-viewport test is skipped. *>
fn NativeWindowHandle? open_test_window(int x, int w, int h) => egui_wgpu::HANDLE_ERROR~;
fn void close_test_window(NativeWindowHandle window) {}
fn void resize_test_window(NativeWindowHandle window, int w, int h) {}
fn void pump_test_windows() {}

module egui_wgpu_test_support @feat(EGUI_WGPU);
import emath, ecolor, epaint, egui_wgpu;

<* Paint `viewport_id` with a capture and return what was captured. *>
fn Shot paint_and_capture(egui_wgpu::Painter* p, ulong viewport_id, float[<4>] clear, ClippedPrimitive[] prims, TexturesDelta* delta)
{
	Shot shot;
	egui_wgpu::ScreenshotCallback[1] callbacks = { { &on_shot, &shot } };
	p.paint_viewport(viewport_id, 1.0f, clear, prims, delta, &callbacks)!!;
	return shot;
}

module egui_wgpu_test @test @feat(EGUI_WGPU);
import webgpu, emath, ecolor, epaint, raw_window_handle, egui_wgpu, egui_wgpu_test_support, std::io;
import egui_wgpu::painter, egui_wgpu::wgpu_configuration;

<*
 Two native windows painted by one Painter (Rust egui_wgpu::winit::Painter with two viewports): the ROOT
 window via set_window, a child via add_viewport. Both share the device and the textures (a texture delta
 applied while painting one viewport is used by the other), have their own size, MSAA and depth targets;
 the child is resized, then dropped by gc_viewports while the root keeps painting.
*>
fn void multi_viewport_windows()
{
	const ulong CHILD = 0x1234_5678_9abc;
	NativeWindowHandle? root_win = egui_wgpu_test_support::open_test_window(40, 96, 64);
	if (catch root_win) return;
	defer egui_wgpu_test_support::close_test_window(root_win);
	NativeWindowHandle child_win = egui_wgpu_test_support::open_test_window(160, 64, 48)!!;
	defer egui_wgpu_test_support::close_test_window(child_win);
	egui_wgpu_test_support::pump_test_windows();

	egui_wgpu::RendererOptions options = { .msaa_samples = 4, .depth_stencil_format = DEPTH24_PLUS, .dithering = false };
	Painter p = painter::new(wgpu_configuration::default_(), false, options);
	defer p.destroy();
	if (!p.instance) return;
	assert(!p.has_viewport(egui_wgpu::ROOT_VIEWPORT_ID));
	if (catch err = p.set_window(root_win))
	{
		io::eprintfn("multi_viewport_windows skipped: %s", err);   // no adapter for a window surface
		return;
	}
	uint errors = egui_wgpu::error_count();
	p.add_viewport(CHILD, child_win)!!;
	p.add_viewport(CHILD, child_win)!!;    // already there: nothing happens
	assert(@catch(p.add_viewport(99, {})) == egui_wgpu::HANDLE_ERROR);
	assert(p.viewport_count() == 2 && p.has_viewport(egui_wgpu::ROOT_VIEWPORT_ID) && p.has_viewport(CHILD) && !p.has_viewport(99));
	assert(p.surface_size() == { 96, 64 } && p.viewport_surface_size(egui_wgpu::ROOT_VIEWPORT_ID) == { 96, 64 });
	assert(p.viewport_surface_size(CHILD) == { 64, 48 } && p.viewport_surface_size(99) == { 0, 0 });
	ViewportSurface* child_vs = p.viewport_surface(CHILD)!!;
	assert(child_vs.msaa_texture_view && child_vs.depth_texture_view, "per-viewport MSAA and depth targets");
	assert(@catch(p.viewport_surface(99)) == egui_wgpu::NO_SURFACE);
	webgpu::TextureFormat format = p.surface_format();
	bool readable = format == BGRA8_UNORM || format == RGBA8_UNORM;

	TextureId user = { USER, 1 };
	Color32 blue = { 0, 0, 255, 255 };
	Color32 red = { 255, 0, 0, 255 };
	Color32 green = { 0, 255, 0, 255 };
	ClippedPrimitive[2] root_prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 48, 64 }), blue),
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 48, 0 }, { 96, 64 }), { 255, 255, 255, 255 }, user, full_uv: true),
	};
	ClippedPrimitive[1] child_prims = {
		egui_wgpu_test_support::rect_prim(rect::from_min_max({ 0, 0 }, { 32, 24 }), { 255, 255, 255, 255 }, user, full_uv: true),
	};
	for (int frame = 0; frame < 6; frame++)
	{
		egui_wgpu_test_support::pump_test_windows();
		// The root's output carries the textures in frame 0, the child's output replaces the user texture in frame 3.
		TexturesDelta root_delta;
		root_delta.init(tmem);
		TexturesDelta child_delta;
		child_delta.init(tmem);
		if (frame == 0)
		{
			root_delta.push(epaint::TEXTURE_DEFAULT, egui_wgpu_test_support::image_delta({ 4, 4 }, { 255, 255, 255, 255 }));
			root_delta.push(user, egui_wgpu_test_support::image_delta({ 2, 2 }, red));
		}
		if (frame == 3) child_delta.push(user, egui_wgpu_test_support::image_delta({ 2, 2 }, green));
		Color32 tex_before_child = frame < 3 ? red : green;
		Color32 tex_after_child = frame < 3 ? red : green;
		egui_wgpu_test_support::Shot root_shot = egui_wgpu_test_support::paint_and_capture(&p, egui_wgpu::ROOT_VIEWPORT_ID, { 0, 0, 0, 1 }, &root_prims, &root_delta);
		egui_wgpu_test_support::Shot child_shot = egui_wgpu_test_support::paint_and_capture(&p, CHILD, { 1, 0, 0, 1 }, &child_prims, &child_delta);
		if (!readable) continue;
		assert(root_shot.calls == 1 && root_shot.size == { 96, 64 }, "frame %d: %s", frame, root_shot.size);
		assert(child_shot.calls == 1 && child_shot.size == { 64, 48 }, "frame %d: %s", frame, child_shot.size);
		Color32 root_tex = frame == 3 ? red : tex_before_child;   // frame 3: the child's delta comes after the root's paint
		assert(root_shot.top_left == blue && root_shot.bottom_right == root_tex, "frame %d: %s %s", frame, root_shot.top_left, root_shot.bottom_right);
		assert(child_shot.top_left == tex_after_child && child_shot.bottom_right == red, "frame %d: %s %s", frame, child_shot.top_left, child_shot.bottom_right);
	}

	// Resize the child window.
	egui_wgpu_test_support::resize_test_window(child_win, 80, 40);
	egui_wgpu_test_support::pump_test_windows();
	uint[<2>] size = egui_wgpu::surface_size(child_win);
	assert(size == { 80, 40 }, "%s", size);
	p.on_viewport_resize_state_change(CHILD, true);
	p.on_viewport_resized(CHILD, size.x, size.y);
	p.on_viewport_resize_state_change(CHILD, false);
	assert(p.viewport_surface_size(CHILD) == { 80, 40 } && p.surface_size() == { 96, 64 });
	for (int frame = 0; frame < 3; frame++)
	{
		egui_wgpu_test_support::Shot root_shot = egui_wgpu_test_support::paint_and_capture(&p, egui_wgpu::ROOT_VIEWPORT_ID, { 0, 0, 0, 1 }, &root_prims, null);
		egui_wgpu_test_support::Shot child_shot = egui_wgpu_test_support::paint_and_capture(&p, CHILD, { 1, 0, 0, 1 }, &child_prims, null);
		if (!readable) continue;
		assert(root_shot.size == { 96, 64 } && child_shot.size == { 80, 40 });
		assert(child_shot.top_left == green && child_shot.bottom_right == red);
	}

	// Only ROOT is active: the child's surface and targets are dropped, the textures and the root are kept.
	ulong[1] active = { egui_wgpu::ROOT_VIEWPORT_ID };
	p.gc_viewports(&active);
	assert(p.viewport_count() == 1 && !p.has_viewport(CHILD) && p.has_viewport(egui_wgpu::ROOT_VIEWPORT_ID));
	assert(p.viewport_surface_size(CHILD) == { 0, 0 });
	assert(p.paint_viewport(CHILD, 1.0f, { 1, 0, 0, 1 }, &child_prims)!! == 0.0f, "painting a removed viewport does nothing");
	for (int frame = 0; frame < 3; frame++)
	{
		egui_wgpu_test_support::pump_test_windows();
		TexturesDelta delta;
		delta.init(tmem);
		if (frame == 2) delta.free_id(user);   // freed after this frame was submitted
		egui_wgpu_test_support::Shot root_shot = egui_wgpu_test_support::paint_and_capture(&p, egui_wgpu::ROOT_VIEWPORT_ID, { 0, 0, 0, 1 }, &root_prims, &delta);
		if (!readable) continue;
		assert(root_shot.top_left == blue && root_shot.bottom_right == green, "%s %s", root_shot.top_left, root_shot.bottom_right);
	}
	p.paint_and_update_textures(1.0f, { 0, 0, 0, 1 }, root_prims[:1])!!;   // without capture, no user texture

	// The child window comes back as a new viewport (same window), then is removed explicitly.
	p.add_viewport(CHILD, child_win)!!;
	assert(p.viewport_count() == 2 && p.viewport_surface_size(CHILD) == { 80, 40 });
	p.paint_viewport(CHILD, 1.0f, { 1, 0, 0, 1 }, {})!!;
	p.remove_viewport(CHILD);
	p.remove_viewport(CHILD);   // unknown: nothing happens
	assert(p.viewport_count() == 1);
	p.paint_and_update_textures(1.0f, { 0, 0, 0, 1 }, root_prims[:1])!!;
	assert(egui_wgpu::error_count() == errors, "WebGPU reported errors");
}

module egui_wgpu_topmost_test @test @feat(EGUI_WGPU);
import webgpu, raw_window_handle, egui_wgpu, egui_wgpu_test_support, std::io;
import egui_wgpu::painter, egui_wgpu::wgpu_configuration, egui_wgpu::topmost_visual;

<*
 `TopmostVisual` (Rust winit/topmost_visual.rs, no Rust test): the DirectComposition device, topmost target and root
 visual are made with COM calls and `commit` succeeds; `create_surface` checks the handle like Rust, then fails with
 CREATE_SURFACE_ERROR since wgpu-native 0.19 can't make a surface from a visual; a Painter with
 `present_above_child_windows` falls back to a normal surface.
*>
fn void topmost_visual_direct_composition()
{
	assert(@catch(topmost_visual::new({})) == egui_wgpu::HANDLE_ERROR);
	NativeWindowHandle xlib = raw_window_handle::xlib_window_handle((void*)(uptr)1, 2);
	assert(@catch(topmost_visual::new(xlib)) == egui_wgpu::NOT_WIN32);
	assert(@catch(topmost_visual::create_surface((webgpu::Instance)null, (webgpu::Adapter)null, xlib)) == egui_wgpu::NOT_WIN32);

	NativeWindowHandle? win = egui_wgpu_test_support::open_test_window(300, 64, 48);
	if (catch win) return;   // no raw windows outside Windows
	defer egui_wgpu_test_support::close_test_window(win);
	egui_wgpu_test_support::pump_test_windows();

	TopmostVisual? v = topmost_visual::new(win);
	if (catch err = v)
	{
		io::eprintfn("topmost_visual_direct_composition skipped: %s (HRESULT %x)", err, topmost_visual::last_hresult());
		return;
	}
	assert(v.is_valid() && v.target && v.visual);
	v.commit()!!;
	v.destroy();
	assert(!v.is_valid());
	assert(@catch(v.commit()) == egui_wgpu::DIRECT_COMPOSITION);

	// The surface half: not in wgpu-native's C API.
	egui_wgpu::WgpuConfiguration config = wgpu_configuration::default_();
	assert(!config.present_above_child_windows);
	webgpu::Instance instance = config.wgpu_setup.new_instance();
	if (!instance) return;
	defer instance.release();
	assert(@catch(topmost_visual::create_surface(instance, (webgpu::Adapter)null, win)) == egui_wgpu::CREATE_SURFACE_ERROR);

	// A Painter asked to present above the child windows warns and presents as usual.
	config.present_above_child_windows = true;
	Painter p = painter::new(config, false, egui_wgpu::DEFAULT_RENDERER_OPTIONS);
	defer p.destroy();
	if (catch err = p.set_window(win))
	{
		io::eprintfn("topmost_visual_direct_composition: no adapter for a window surface: %s", err);
		return;
	}
	egui_wgpu::ViewportSurface* vs = p.viewport_surface(egui_wgpu::ROOT_VIEWPORT_ID)!!;
	assert(vs.state.surface && !vs.state.topmost_visual.is_valid());
}
