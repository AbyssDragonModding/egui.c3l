// Needs the vendor `vulkan` library and the EGUI_VULKAN feature:
//   c3c compile-test -D EGUI_VULKAN --libdir vendor --lib vulkan ...
// Helpers live in a plain module: functions in a @test module are run as tests.
module egui_vulkan_test_support @feat(EGUI_VULKAN);
import vulkan::vk, emath, ecolor, epaint, egui_vulkan, std::io, std::collections::list;

// ---------------------------------------------------------------- headless GPU test

const uint SIZE = 64;

struct Headless
{
	ExtFns fns;
	VkInstance instance;
	VkDebugUtilsMessengerEXT messenger;
	VkPhysicalDevice gpu;
	VkDevice device;
	uint family;
	VkQueue queue;
	VkRenderPass render_pass;
	VkImage target;
	VkDeviceMemory target_memory;
	VkImageView target_view;
	VkFramebuffer framebuffer;
	VkCommandPool pool;
	VkCommandBuffer cmd;
	VkFence fence;
	egui_vulkan::Renderer renderer;
	egui_vulkan::GpuBuffer readback;
}

fn void? Headless.init(&self)
{
	bool validation = egui_vulkan::validation_layer_available();
	VkDebugUtilsMessengerCreateInfoEXT messenger_info = egui_vulkan::debug_messenger_create_info();
	ZString[1] layers = { egui_vulkan::KHRONOS_VALIDATION_LAYER_NAME };
	ZString[1] exts = { egui_vulkan::EXT_DEBUG_UTILS_EXTENSION_NAME };
	VkApplicationInfo app = { .sType = APPLICATION_INFO, .apiVersion = vk::VK_API_VERSION_1_0 };
	VkInstanceCreateInfo info = { .sType = INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
	if (validation)
	{
		info.pNext = &messenger_info;
		info.enabledLayerCount = 1;
		info.ppEnabledLayerNames = egui_vulkan::zstring_array(&layers);
		info.enabledExtensionCount = 1;
		info.ppEnabledExtensionNames = egui_vulkan::zstring_array(&exts);
	}
	egui_vulkan::check(vk::createInstance(&info, null, &self.instance))!;
	self.fns.load_instance(self.instance);
	if (validation) egui_vulkan::check(self.fns.create_debug_utils_messenger(self.instance, &messenger_info, null, &self.messenger))!;

	@pool()
	{
		bool found;
		foreach (gpu : egui_vulkan::enumerate_physical_devices(tmem, self.instance)!)
		{
			foreach (i, fam : egui_vulkan::queue_families(tmem, gpu))
			{
				if (fam.queueFlags & egui_vulkan::QUEUE_GRAPHICS)
				{
					self.gpu = gpu;
					self.family = (uint)i;
					found = true;
					break;
				}
			}
			if (found) break;
		}
		if (!found) return egui_vulkan::NO_VULKAN_DEVICE~;
	};
	float priority = 1;
	VkDeviceQueueCreateInfo qi = { .sType = DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = self.family, .queueCount = 1, .pQueuePriorities = &priority };
	VkDeviceCreateInfo di = { .sType = DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &qi };
	egui_vulkan::check(vk::createDevice(self.gpu, &di, null, &self.device))!;
	vk::getDeviceQueue(self.device, self.family, 0, &self.queue);

	// Offscreen render pass: R8G8B8A8_UNORM, cleared, then copied out.
	VkAttachmentDescription color = {
		.format = R8G8B8A8_UNORM, .samples = COUNT_1_BIT, .loadOp = CLEAR, .storeOp = STORE,
		.stencilLoadOp = DONT_CARE, .stencilStoreOp = DONT_CARE,
		.initialLayout = UNDEFINED, .finalLayout = TRANSFER_SRC_OPTIMAL,
	};
	VkAttachmentReference ref = { 0, COLOR_ATTACHMENT_OPTIMAL };
	VkSubpassDescription sub = { .pipelineBindPoint = GRAPHICS, .colorAttachmentCount = 1, .pColorAttachments = &ref };
	VkSubpassDependency dep = {
		.srcSubpass = 0, .dstSubpass = vk::VK_SUBPASS_EXTERNAL,
		.srcStageMask = egui_vulkan::STAGE_COLOR_ATTACHMENT_OUTPUT, .dstStageMask = egui_vulkan::STAGE_TRANSFER,
		.srcAccessMask = egui_vulkan::ACCESS_COLOR_ATTACHMENT_WRITE, .dstAccessMask = egui_vulkan::ACCESS_TRANSFER_READ,
	};
	VkRenderPassCreateInfo rpi = {
		.sType = RENDER_PASS_CREATE_INFO, .attachmentCount = 1, .pAttachments = &color,
		.subpassCount = 1, .pSubpasses = &sub, .dependencyCount = 1, .pDependencies = &dep,
	};
	egui_vulkan::check(vk::createRenderPass(self.device, &rpi, null, &self.render_pass))!;

	self.renderer.init(self.gpu, self.device, self.render_pass, 0, 1)!;

	VkImageCreateInfo ii = {
		.sType = IMAGE_CREATE_INFO, .imageType = TYPE_2D, .format = R8G8B8A8_UNORM, .extent = { SIZE, SIZE, 1 },
		.mipLevels = 1, .arrayLayers = 1, .samples = COUNT_1_BIT, .tiling = OPTIMAL,
		.usage = egui_vulkan::IMAGE_USAGE_COLOR_ATTACHMENT | egui_vulkan::IMAGE_USAGE_TRANSFER_SRC,
		.sharingMode = EXCLUSIVE, .initialLayout = UNDEFINED,
	};
	egui_vulkan::check(vk::createImage(self.device, &ii, null, &self.target))!;
	VkMemoryRequirements req;
	vk::getImageMemoryRequirements(self.device, self.target, &req);
	self.target_memory = self.renderer.allocate(&req, egui_vulkan::MEMORY_DEVICE_LOCAL)!;
	egui_vulkan::check(vk::bindImageMemory(self.device, self.target, self.target_memory, 0))!;
	VkImageViewCreateInfo vi = {
		.sType = IMAGE_VIEW_CREATE_INFO, .image = self.target, .viewType = TYPE_2D, .format = R8G8B8A8_UNORM,
		.subresourceRange = { .aspectMask = egui_vulkan::ASPECT_COLOR, .levelCount = 1, .layerCount = 1 },
	};
	egui_vulkan::check(vk::createImageView(self.device, &vi, null, &self.target_view))!;
	VkFramebufferCreateInfo fi = {
		.sType = FRAMEBUFFER_CREATE_INFO, .renderPass = self.render_pass, .attachmentCount = 1,
		.pAttachments = &self.target_view, .width = SIZE, .height = SIZE, .layers = 1,
	};
	egui_vulkan::check(vk::createFramebuffer(self.device, &fi, null, &self.framebuffer))!;

	VkCommandPoolCreateInfo pi = {
		.sType = COMMAND_POOL_CREATE_INFO, .flags = (VkFlags)VkCommandPoolCreateFlagBits.RESET_COMMAND_BUFFER_BIT,
		.queueFamilyIndex = self.family,
	};
	egui_vulkan::check(vk::createCommandPool(self.device, &pi, null, &self.pool))!;
	VkCommandBufferAllocateInfo ci = { .sType = COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = self.pool, .level = PRIMARY, .commandBufferCount = 1 };
	egui_vulkan::check(vk::allocateCommandBuffers(self.device, &ci, &self.cmd))!;
	VkFenceCreateInfo fci = { .sType = FENCE_CREATE_INFO };
	egui_vulkan::check(vk::createFence(self.device, &fci, null, &self.fence))!;
	self.readback = self.renderer.create_host_buffer(SIZE * SIZE * 4, egui_vulkan::BUFFER_USAGE_TRANSFER_DST)!;
}

<* Render one frame (texture updates, then primitives) and read the pixels back. *>
fn char[<4>]*? Headless.render(&self, TexturesDelta* delta, ClippedPrimitive[] prims, float ppp)
{
	self.renderer.begin_frame(0);
	VkCommandBuffer cmd = self.cmd;
	egui_vulkan::check(vk::resetCommandBuffer(cmd, 0))!;
	VkCommandBufferBeginInfo bi = { .sType = COMMAND_BUFFER_BEGIN_INFO, .flags = (VkFlags)VkCommandBufferUsageFlagBits.ONE_TIME_SUBMIT_BIT };
	egui_vulkan::check(vk::beginCommandBuffer(cmd, &bi))!;
	self.renderer.update_textures(cmd, delta)!;
	VkClearValue clear = { .color = { .float32 = { 0, 0, 0, 1 } } };
	VkRenderPassBeginInfo rp = {
		.sType = RENDER_PASS_BEGIN_INFO, .renderPass = self.render_pass, .framebuffer = self.framebuffer,
		.renderArea = { .extent = { SIZE, SIZE } }, .clearValueCount = 1, .pClearValues = &clear,
	};
	self.renderer.prepare_callbacks(cmd, { SIZE, SIZE }, ppp, prims);
	vk::cmdBeginRenderPass(cmd, &rp, INLINE);
	self.renderer.paint(cmd, { SIZE, SIZE }, ppp, prims)!;
	vk::cmdEndRenderPass(cmd);
	VkBufferImageCopy region = {
		.imageSubresource = { .aspectMask = egui_vulkan::ASPECT_COLOR, .layerCount = 1 },
		.imageExtent = { SIZE, SIZE, 1 },
	};
	vk::cmdCopyImageToBuffer(cmd, self.target, TRANSFER_SRC_OPTIMAL, self.readback.buffer, 1, &region);
	egui_vulkan::check(vk::endCommandBuffer(cmd))!;
	VkSubmitInfo submit = { .sType = SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cmd };
	egui_vulkan::check(vk::queueSubmit(self.queue, 1, &submit, self.fence))!;
	egui_vulkan::check(vk::waitForFences(self.device, 1, &self.fence, vk::VK_TRUE, ulong::max))!;
	egui_vulkan::check(vk::resetFences(self.device, 1, &self.fence))!;
	self.renderer.free_textures(delta);
	return (char[<4>]*)self.readback.mapped;
}

fn void Headless.destroy(&self)
{
	if (!self.device) return;
	vk::deviceWaitIdle(self.device);
	self.renderer.destroy_buffer(&self.readback);
	self.renderer.destroy();
	vk::destroyFence(self.device, self.fence, null);
	vk::destroyCommandPool(self.device, self.pool, null);
	vk::destroyFramebuffer(self.device, self.framebuffer, null);
	vk::destroyImageView(self.device, self.target_view, null);
	vk::destroyImage(self.device, self.target, null);
	vk::freeMemory(self.device, self.target_memory, null);
	vk::destroyRenderPass(self.device, self.render_pass, null);
	vk::destroyDevice(self.device, null);
	if (self.messenger) self.fns.destroy_debug_utils_messenger(self.instance, self.messenger, null);
	vk::destroyInstance(self.instance, null);
}

fn void expect(char[<4>]* px, uint x, uint y, Color32 want, int tolerance = 2)
{
	char[<4>] got = px[y * SIZE + x];
	for (int i = 0; i < 4; i++)
	{
		int d = (int)got[i] - (int)want[i];
		assert(d >= -tolerance && d <= tolerance, "pixel (%d, %d): got %s, want %s", x, y, got, want);
	}
}

<* What the test paint callback saw. *>
struct CallbackRecord
{
	int prepares;
	int paints;
	PaintCallbackInfo info;
	VkCommandBuffer prepare_cmd;
	VkCommandBuffer paint_cmd;
	egui_vulkan::Renderer* renderer;
	Color32 fill;
}

<* Test callback: clears its clip rect (in pixels) to `fill` with vkCmdClearAttachments. *>
fn void paint_fill(PaintCallbackInfo info, egui_vulkan::CallbackContext* context, void* user)
{
	CallbackRecord* r = user;
	r.paints++;
	r.info = info;
	r.paint_cmd = context.command_buffer;
	r.renderer = context.renderer;
	ViewportInPixels clip = info.clip_rect_in_pixels();
	VkClearAttachment attachment = { .aspectMask = egui_vulkan::ASPECT_COLOR, .colorAttachment = 0 };
	attachment.clearValue.color.float32 = { r.fill[0] / 255.0f, r.fill[1] / 255.0f, r.fill[2] / 255.0f, r.fill[3] / 255.0f };
	VkClearRect rect = { .rect = { .offset = { clip.left_px, clip.top_px }, .extent = { (uint)clip.width_px, (uint)clip.height_px } }, .layerCount = 1 };
	vk::cmdClearAttachments(context.command_buffer, 1, &attachment, 1, &rect);
}

fn ClippedPrimitive rect_prim(Rect r, Color32 color, TextureId tex = epaint::TEXTURE_DEFAULT, Rect clip = rect::EVERYTHING, bool full_uv = false)
{
	Mesh m = mesh::with_texture(tmem, tex);
	m.add_rect_with_uv(r, full_uv ? rect::from_min_max({ 0, 0 }, { 1, 1 }) : (Rect){ epaint::WHITE_UV, epaint::WHITE_UV }, color);
	return { clip, primitive::mesh(m) };
}


module egui_vulkan_test @test @feat(EGUI_VULKAN);
import vulkan::vk, emath, ecolor, epaint, egui_vulkan, egui_vulkan_test_support, std::io, std::collections::list;

fn void vertex_layout_matches_pipeline()
{
	assert(Vertex::size == 20);
	assert($reflect(Vertex.pos).offset == 0);
	assert($reflect(Vertex.uv).offset == 8);
	assert($reflect(Vertex.color).offset == 16);
	assert(egui_vulkan::PushConstants::size == 8);
}

fn void embedded_spirv_is_valid()
{
	foreach (char[] spv : { egui_vulkan::VERT_SPV[..], egui_vulkan::FRAG_SPV[..] })
	{
		assert(spv.len > 20 && spv.len % 4 == 0);
		assert(spv[0] == 0x03 && spv[1] == 0x02 && spv[2] == 0x23 && spv[3] == 0x07, "SPIR-V magic (little endian)");
	}
}

fn void scissor_rounds_outward_and_clamps()
{
	VkRect2D s;
	// ppp 1.5: [10.2, 20.6] * 1.5 = [15.3, 30.9] -> floor 15, ceil 31
	s = egui_vulkan::clip_rect_to_scissor(rect::from_min_max({ 10.2, 0 }, { 20.6, 10 }), 1.5f, { 100, 100 })!!;
	assert(s.offset.x == 15 && s.extent.width == 16, "%s", s);
	assert(s.offset.y == 0 && s.extent.height == 15);
	// clamped to the framebuffer
	s = egui_vulkan::clip_rect_to_scissor(rect::EVERYTHING, 1.0f, { 64, 48 })!!;
	assert(s.offset.x == 0 && s.offset.y == 0 && s.extent.width == 64 && s.extent.height == 48);
	s = egui_vulkan::clip_rect_to_scissor(rect::from_min_max({ -50, -50 }, { 10, 10 }), 2.0f, { 64, 48 })!!;
	assert(s.offset.x == 0 && s.extent.width == 20 && s.extent.height == 20);
	// empty / outside
	assert(!@ok(egui_vulkan::clip_rect_to_scissor(rect::from_min_max({ 70, 0 }, { 90, 10 }), 1.0f, { 64, 48 })));
	assert(!@ok(egui_vulkan::clip_rect_to_scissor(rect::NOTHING, 1.0f, { 64, 48 })));
	assert(!@ok(egui_vulkan::clip_rect_to_scissor(rect::from_min_max({ 5, 5 }, { 5, 9 }), 1.0f, { 64, 48 })));
}

fn void sampler_index_is_unique()
{
	bool[12] seen;
	foreach (mag : TextureFilter::values)
	{
		foreach (min : TextureFilter::values)
		{
			foreach (wrap : TextureWrapMode::values)
			{
				usz i = egui_vulkan::sampler_index({ .magnification = mag, .minification = min, .wrap_mode = wrap });
				assert(i < 12 && !seen[i]);
				seen[i] = true;
			}
		}
	}
	assert(egui_vulkan::options_eq(epaint::TEXTURE_LINEAR, epaint::TEXTURE_LINEAR));
	assert(!egui_vulkan::options_eq(epaint::TEXTURE_LINEAR, epaint::TEXTURE_NEAREST));
}

fn void surface_format_and_present_mode_choice()
{
	VkSurfaceFormatKHR[3] formats = { { VkFormat.B8G8R8A8_SRGB, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR }, { VkFormat.R8G8B8A8_SRGB, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR }, { VkFormat.B8G8R8A8_UNORM, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR } };
	assert(egui_vulkan::choose_surface_format(&formats).format == B8G8R8A8_UNORM);
	VkSurfaceFormatKHR[2] rgba = { { VkFormat.R8G8B8A8_SRGB, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR }, { VkFormat.R8G8B8A8_UNORM, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR } };
	assert(egui_vulkan::choose_surface_format(&rgba).format == R8G8B8A8_UNORM);
	// A further window prefers a format that already has a render pass.
	VkFormat[1] existing = { VkFormat.R8G8B8A8_UNORM };
	assert(egui_vulkan::choose_viewport_surface_format(&formats, &existing).format == B8G8R8A8_UNORM);
	assert(egui_vulkan::choose_viewport_surface_format(&rgba, &existing).format == R8G8B8A8_UNORM);
	VkSurfaceFormatKHR[1] undefined_only = { { VkFormat.UNDEFINED, egui_vulkan::COLOR_SPACE_SRGB_NONLINEAR_KHR } };
	assert(egui_vulkan::choose_viewport_surface_format(&undefined_only, &existing).format == R8G8B8A8_UNORM);
	int[3] modes = { egui_vulkan::PRESENT_MODE_FIFO_KHR, egui_vulkan::PRESENT_MODE_IMMEDIATE_KHR, egui_vulkan::PRESENT_MODE_MAILBOX_KHR };
	assert(egui_vulkan::choose_present_mode(&modes, true) == egui_vulkan::PRESENT_MODE_FIFO_KHR);
	assert(egui_vulkan::choose_present_mode(&modes, false) == egui_vulkan::PRESENT_MODE_MAILBOX_KHR);
	assert(egui_vulkan::choose_present_mode(modes[:2], false) == egui_vulkan::PRESENT_MODE_IMMEDIATE_KHR);
}

<*
 Renders into an offscreen 64x64 image at pixels_per_point = 2 (so the scene is 32x32 points)
 and checks: solid fill, premultiplied blending over white and black, nearest texture sampling
 of a 2x2 texture, clip rects, partial texture updates, freeing, and zero validation errors.
*>
fn void headless_render_and_readback()
{
	egui_vulkan_test_support::Headless h;
	if (catch err = h.init())
	{
		io::printfn("(skipped: no Vulkan: %s)", err);
		h.destroy();
		return;
	}
	defer h.destroy();
	uint errors_before = egui_vulkan::validation_error_count();

	@pool()
	{
		// Texture MANAGED 0, 2x2 NEAREST: white red / green blue (texel 0,0 white like the font atlas).
		ColorImage img = color_image::filled(tmem, { 2, 2 });
		img.set(0, 0, color32::WHITE);
		img.set(1, 0, color32::RED);
		img.set(0, 1, color32::GREEN);
		img.set(1, 1, color32::BLUE);
		TexturesDelta delta;
		delta.init(tmem);
		delta.push(epaint::TEXTURE_DEFAULT, image_delta::full(img, epaint::TEXTURE_NEAREST));

		List{ClippedPrimitive} prims;
		prims.init(tmem);
		// top-left 16x16 points: solid white
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 0 }, { 16, 16 }), color32::WHITE));
		// 50% red premultiplied over x 8..24 (half over white, half over black)
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 8, 0 }, { 16, 16 }), { 128, 0, 0, 128 }));
		// bottom-left 16x16: the 2x2 texture
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 16 }, { 16, 16 }), color32::WHITE, epaint::TEXTURE_DEFAULT, rect::EVERYTHING, true));
		// bottom-right: yellow, clipped to its left half
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 16, 16 }, { 16, 16 }), color32::YELLOW, epaint::TEXTURE_DEFAULT,
		                     rect::from_min_size({ 16, 16 }, { 8, 16 })));
		// a primitive with an unknown texture is skipped
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 24, 0 }, { 8, 8 }), color32::GREEN, { USER, 999 }));

		char[<4>]* px = h.render(&delta, prims.array_view(), 2.0f)!!;
		egui_vulkan_test_support::expect(px, 4, 4, { 255, 255, 255, 255 });     // white
		egui_vulkan_test_support::expect(px, 24, 8, { 255, 127, 127, 255 });    // red 50% over white
		egui_vulkan_test_support::expect(px, 40, 8, { 128, 0, 0, 255 });        // red 50% over black (alpha: 0.5*(1-1)+1)
		egui_vulkan_test_support::expect(px, 60, 4, { 0, 0, 0, 255 });          // unknown texture skipped -> clear color
		egui_vulkan_test_support::expect(px, 8, 40, { 255, 255, 255, 255 });    // texel (0,0)
		egui_vulkan_test_support::expect(px, 24, 40, { 255, 0, 0, 255 });       // texel (1,0)
		egui_vulkan_test_support::expect(px, 8, 56, { 0, 255, 0, 255 });        // texel (0,1)
		egui_vulkan_test_support::expect(px, 24, 56, { 0, 0, 255, 255 });       // texel (1,1)
		egui_vulkan_test_support::expect(px, 40, 48, { 255, 255, 0, 255 });     // yellow inside the clip rect
		egui_vulkan_test_support::expect(px, 56, 48, { 0, 0, 0, 255 });         // clipped away

		// Partial update: texel (1,0) red -> magenta; also a second texture is created then freed.
		TexturesDelta delta2;
		delta2.init(tmem);
		ColorImage patch = color_image::filled(tmem, { 1, 1 }, color32::MAGENTA);
		delta2.push(epaint::TEXTURE_DEFAULT, image_delta::partial({ 1, 0 }, patch, epaint::TEXTURE_NEAREST));
		TextureId other = { MANAGED, 7 };
		delta2.push(other, image_delta::full(color_image::filled(tmem, { 4, 4 }, color32::BLUE), epaint::TEXTURE_LINEAR));
		List{ClippedPrimitive} prims2;
		prims2.init(tmem);
		prims2.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 16 }, { 16, 16 }), color32::WHITE, epaint::TEXTURE_DEFAULT, rect::EVERYTHING, true));
		prims2.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 16, 0 }, { 16, 16 }), color32::WHITE, other, rect::EVERYTHING, true));
		delta2.free.push(other);   // freed after this frame
		px = h.render(&delta2, prims2.array_view(), 2.0f)!!;
		egui_vulkan_test_support::expect(px, 24, 40, { 255, 0, 255, 255 });     // patched texel
		egui_vulkan_test_support::expect(px, 8, 40, { 255, 255, 255, 255 });    // untouched texel
		egui_vulkan_test_support::expect(px, 48, 16, { 0, 0, 255, 255 });       // second texture
		assert(@catch(h.renderer.texture(other)) == egui_vulkan::TEXTURE_NOT_FOUND);
		assert(@ok(h.renderer.texture(epaint::TEXTURE_DEFAULT)));

		// The same scene through a pipeline made with create_pipeline_for (as the Painter does for a
		// window whose surface needs another render pass).
		VkPipeline other_pipeline = h.renderer.create_pipeline_for(h.render_pass)!!;
		h.renderer.use_pipeline(other_pipeline);
		px = h.render(&delta2, prims2.array_view()[:1], 2.0f)!!;
		egui_vulkan_test_support::expect(px, 24, 40, { 255, 0, 255, 255 });
		h.renderer.use_pipeline((VkPipeline)0);
		vk::deviceWaitIdle(h.device);
		vk::destroyPipeline(h.device, other_pipeline, null);

		// Partial update of an unknown texture is an error.
		TexturesDelta bad;
		bad.init(tmem);
		bad.push({ MANAGED, 42 }, image_delta::partial({ 0, 0 }, patch, {}));
		assert(@catch(h.render(&bad, {}, 1.0f)) == egui_vulkan::TEXTURE_NOT_FOUND);
	};
	vk::deviceWaitIdle(h.device);
	// The failed frame above left the command buffer recording; reset it before teardown.
	vk::resetCommandBuffer(h.cmd, 0);
	assert(egui_vulkan::validation_error_count() == errors_before, "validation errors: %d", egui_vulkan::validation_error_count() - errors_before);
}

<*
 Paint callbacks and clear rects (64x64 target at pixels_per_point 2): the CallbackFn runs with
 its rect, clip rect, pixels_per_point and target size, reaches its user data and command buffer,
 its prepare step runs before the pass, egui's state is restored for the following mesh, foreign
 callback types are skipped, and a CLEAR primitive sets its pixels to transparent black.
*>
fn void headless_paint_callbacks_and_clear()
{
	egui_vulkan_test_support::Headless h;
	if (catch err = h.init())
	{
		io::printfn("(skipped: no Vulkan: %s)", err);
		h.destroy();
		return;
	}
	defer h.destroy();
	uint errors_before = egui_vulkan::validation_error_count();

	@pool()
	{
		TexturesDelta delta;
		delta.init(tmem);
		delta.push(epaint::TEXTURE_DEFAULT, image_delta::full(color_image::filled(tmem, { 1, 1 }, color32::WHITE), epaint::TEXTURE_NEAREST));

		egui_vulkan_test_support::CallbackRecord record = { .fill = color32::GREEN };
		egui_vulkan::CallbackFn cb = callback_fn::new(&egui_vulkan_test_support::paint_fill, &record,
			fn void(PaintCallbackInfo info, egui_vulkan::CallbackContext* context, void* user) {
				egui_vulkan_test_support::CallbackRecord* r = user;
				r.prepares++;
				r.prepare_cmd = context.command_buffer;
			});
		int foreign = 42;

		Rect cb_rect = rect::from_min_size({ 0, 0 }, { 16, 16 });
		Rect cb_clip = rect::from_min_size({ 0, 0 }, { 8, 16 });
		List{ClippedPrimitive} prims;
		prims.init(tmem);
		prims.push({ cb_clip, primitive::callback({ cb_rect, any_make(&cb, egui_vulkan::CallbackFn::typeid) }) });
		// a callback of another type is skipped
		prims.push({ rect::EVERYTHING, primitive::callback({ rect::from_min_size({ 24, 0 }, { 8, 8 }), any_make(&foreign, int::typeid) }) });
		// after the callback egui's pipeline, viewport and buffers are bound again
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 16, 0 }, { 8, 16 }), color32::WHITE));
		// bottom half white, then its left half cleared to transparent black
		prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 16 }, { 32, 16 }), color32::WHITE));
		prims.push({ rect::EVERYTHING, primitive::clear(rect::from_min_size({ 0, 16 }, { 16, 16 })) });

		char[<4>]* px = h.render(&delta, prims.array_view(), 2.0f)!!;
		assert(record.prepares == 1 && record.paints == 1);
		assert(h.renderer.warned_unsupported_callback);   // the foreign callback was reported
		assert(record.prepare_cmd == h.cmd && record.paint_cmd == h.cmd && record.renderer == &h.renderer);
		assert(record.info.viewport.eq(cb_rect) && record.info.clip_rect.eq(cb_clip));
		assert(record.info.pixels_per_point == 2.0f && record.info.screen_size_px == { 64, 64 });
		ViewportInPixels vp = record.info.viewport_in_pixels();
		assert(vp.left_px == 0 && vp.top_px == 0 && vp.width_px == 32 && vp.height_px == 32);
		egui_vulkan_test_support::expect(px, 4, 8, { 0, 255, 0, 255 });       // filled by the callback (inside its clip rect)
		egui_vulkan_test_support::expect(px, 24, 8, { 0, 0, 0, 255 });        // callback rect, outside the clip: clear color
		egui_vulkan_test_support::expect(px, 40, 8, { 255, 255, 255, 255 }); // mesh drawn after the callback
		egui_vulkan_test_support::expect(px, 56, 4, { 0, 0, 0, 255 });        // foreign callback skipped
		egui_vulkan_test_support::expect(px, 8, 48, { 0, 0, 0, 0 });          // CLEAR rect
		egui_vulkan_test_support::expect(px, 48, 48, { 255, 255, 255, 255 }); // outside the CLEAR rect
	};
	vk::deviceWaitIdle(h.device);
	assert(egui_vulkan::validation_error_count() == errors_before, "validation errors: %d", egui_vulkan::validation_error_count() - errors_before);
}

// ---------------------------------------------------------------- several windows (Painter viewports)

module egui_vulkan_test_multi @feat(EGUI_VULKAN);
import vulkan::vk, emath, ecolor, epaint, egui_vulkan, egui_vulkan_test_support, std::io, std::collections::list;

<* The client size of a platform window in physical pixels. *>
alias SizeFn = fn sz[<2>](void* window);
<* Process a platform window's pending events. *>
alias PumpFn = fn void(void* window);

fn sz[2] to_size(sz[<2>] v) => { v[0], v[1] };

<*
 One Painter, two windows: viewport 0 from init, viewport 1 added. Both are painted for several
 frames with texture deltas applied by either window (a texture created by the root's frame is
 drawn and partially updated by the child), a paint callback runs in the child's frames, the
 child frees the shared texture while the root's frames may be in flight (destroyed only later),
 a minimized child still applies its texture delta, the child is removed and the root keeps
 painting, the same window is added again, and no validation error is reported.
*>
fn void run(NativeWindowHandle root_handle, void* root, NativeWindowHandle child_handle, void* child, SizeFn size, PumpFn pump)
{
	egui_vulkan::Painter painter;
	if (catch err = painter.init(root_handle, { .vsync = false, .validation = egui_vulkan::validation_layer_available() }))
	{
		io::printfn("(skipped: no Vulkan presenter: %s)", err);
		return;
	}
	defer painter.destroy();
	uint errors_before = egui_vulkan::validation_error_count();
	assert(painter.has_viewport(0) && !painter.has_viewport(1) && painter.viewport_count() == 1);

	@pool()
	{
		TextureId shared = { MANAGED, 7 };
		egui_vulkan_test_support::CallbackRecord record = { .fill = color32::GREEN };
		egui_vulkan::CallbackFn cb = callback_fn::new(&egui_vulkan_test_support::paint_fill, &record);

		assert(@catch(painter.paint_viewport(1, { 16, 16 }, 1.0f, color32::BLACK, {}, null)) == egui_vulkan::VIEWPORT_NOT_FOUND);
		painter.add_viewport(1, child_handle)!!;
		assert(painter.has_viewport(1) && painter.viewport_count() == 2);
		assert(@ok(painter.viewport_render_pass(1)));

		List{ClippedPrimitive} root_prims;
		root_prims.init(tmem);
		root_prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 0 }, { 16, 16 }), color32::WHITE));
		root_prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 16, 0 }, { 16, 16 }), color32::WHITE, shared, rect::EVERYTHING, true));
		List{ClippedPrimitive} child_prims;
		child_prims.init(tmem);
		child_prims.push(egui_vulkan_test_support::rect_prim(rect::from_min_size({ 0, 0 }, { 32, 32 }), color32::WHITE, shared, rect::EVERYTHING, true));
		child_prims.push({ rect::from_min_size({ 32, 0 }, { 8, 8 }), primitive::callback({ rect::from_min_size({ 32, 0 }, { 16, 16 }), any_make(&cb, egui_vulkan::CallbackFn::typeid) }) });

		int child_frames_drawn = 0;
		for (int frame = 0; frame < 6; frame++)
		{
			pump(root);
			pump(child);
			TexturesDelta root_delta;
			root_delta.init(tmem);
			TexturesDelta child_delta;
			child_delta.init(tmem);
			if (frame == 0)
			{
				root_delta.push(epaint::TEXTURE_DEFAULT, image_delta::full(color_image::filled(tmem, { 1, 1 }, color32::WHITE), epaint::TEXTURE_NEAREST));
				root_delta.push(shared, image_delta::full(color_image::filled(tmem, { 4, 4 }, color32::BLUE), epaint::TEXTURE_LINEAR));
			}
			// A partial update of the root's texture, uploaded by the child's frame.
			if (frame == 2) child_delta.push(shared, image_delta::partial({ 1, 1 }, color_image::filled(tmem, { 1, 1 }, color32::RED), epaint::TEXTURE_LINEAR));
			painter.paint_viewport(0, to_size(size(root)), 1.0f, color32::BLACK, root_prims.array_view(), &root_delta)!!;
			sz[2] child_size = to_size(size(child));
			painter.paint_viewport(1, child_size, 1.0f, { 20, 20, 20, 255 }, child_prims.array_view(), &child_delta)!!;
			if (child_size[0] > 0 && child_size[1] > 0) child_frames_drawn++;
		}
		assert(@ok(painter.renderer.texture(shared)));
		egui_vulkan::ViewportSurface* vp = painter.viewport(1)!!;
		if (vp.swapchain)
		{
			// The paint callback ran in every drawn child frame, with the child's swapchain size.
			assert(record.paints > 0 && record.paints <= child_frames_drawn, "paints %d of %d", record.paints, child_frames_drawn);
			assert(record.info.screen_size_px == { vp.extent.width, vp.extent.height });
		}

		// The child frees the shared texture while frames of both windows may be in flight:
		// it is gone for egui at once, its GPU objects are destroyed later.
		TexturesDelta free_delta;
		free_delta.init(tmem);
		free_delta.free.push(shared);
		painter.paint_viewport(1, to_size(size(child)), 1.0f, color32::BLACK, child_prims.array_view(), &free_delta)!!;
		assert(@catch(painter.renderer.texture(shared)) == egui_vulkan::TEXTURE_NOT_FOUND);
		assert(painter.renderer.pending_count() > 0);
		// Primitives still naming it are skipped.
		painter.paint_viewport(0, to_size(size(root)), 1.0f, color32::BLACK, root_prims.array_view(), null)!!;

		// A minimized window only applies its texture delta.
		TexturesDelta min_delta;
		min_delta.init(tmem);
		TextureId later = { MANAGED, 9 };
		min_delta.push(later, image_delta::full(color_image::filled(tmem, { 2, 2 }, color32::YELLOW), epaint::TEXTURE_NEAREST));
		int paints_before = record.paints;
		painter.paint_viewport(1, { 0, 0 }, 1.0f, color32::BLACK, child_prims.array_view(), &min_delta)!!;
		assert(@ok(painter.renderer.texture(later)));
		assert(record.paints == paints_before);

		io::printfn("(two windows: %d child frames drawn, paint callback ran %d times, child format %s)",
			child_frames_drawn, record.paints, vp.surface_format.format);
		painter.remove_viewport(1);
		assert(!painter.has_viewport(1) && painter.viewport_count() == 1);
		painter.remove_viewport(1);   // unknown ids are ignored
		for (int frame = 0; frame < 3; frame++)
		{
			pump(root);
			painter.paint_viewport(0, to_size(size(root)), 1.0f, color32::BLACK, root_prims.array_view(), null)!!;
		}
		vk::deviceWaitIdle(painter.device);
		painter.paint_and_update_textures(size(root), 1.0f, color32::BLACK, root_prims.array_view())!!;
		assert(painter.renderer.pending_count() == 0, "retired resources left: %d", painter.renderer.pending_count());

		// The same window gets a new surface.
		painter.add_viewport(1, child_handle)!!;
		painter.paint_viewport(1, to_size(size(child)), 1.0f, color32::BLACK, child_prims.array_view(), null)!!;
		painter.paint_viewport(0, to_size(size(root)), 1.0f, color32::BLACK, root_prims.array_view(), null)!!;
		painter.remove_viewport(1);
		assert(painter.viewport_count() == 1);
	};
	vk::deviceWaitIdle(painter.device);
	assert(egui_vulkan::validation_error_count() == errors_before, "validation errors: %d", egui_vulkan::validation_error_count() - errors_before);
}


module egui_vulkan_test_win32 @test @feat(EGUI_VULKAN & WIN32);
import egui_win32, egui_vulkan_test_multi, std::io;

<* Two Win32 windows painted by one egui_vulkan::Painter (see egui_vulkan_test_multi::run). *>
fn void painter_two_win32_windows()
{
	egui_win32::Window root;
	if (catch err = root.init({ .title = "egui_vulkan root", .inner_size = { 160, 120 }, .visible = false, .decorations = true }))
	{
		io::printfn("(skipped: no window: %s)", err);
		return;
	}
	defer root.destroy();
	egui_win32::Window child;
	child.init({ .title = "egui_vulkan child", .inner_size = { 120, 90 }, .visible = false, .decorations = true })!!;
	defer child.destroy();
	egui_vulkan_test_multi::run(root.native_handle(), &root, child.native_handle(), &child,
		fn sz[<2>](void* w) => ((egui_win32::Window*)w).inner_size_px(),
		fn void(void* w) => (void)((egui_win32::Window*)w).pump_events(0));
}


module egui_vulkan_test_x11 @test @feat(EGUI_VULKAN & LINUX);
import egui_x11, egui_vulkan_test_multi, std::io;

<* Two X11 windows (sharing the Display) painted by one egui_vulkan::Painter (see egui_vulkan_test_multi::run). *>
fn void painter_two_x11_windows()
{
	egui_x11::Window root;
	if (catch err = root.init({ .title = "egui_vulkan root", .inner_size = { 160, 120 }, .visible = true, .decorations = true }))
	{
		io::printfn("(skipped: no X display: %s)", err);
		return;
	}
	defer root.destroy();
	egui_x11::Window child;
	child.init({ .title = "egui_vulkan child", .inner_size = { 120, 90 }, .visible = true, .decorations = true })!!;
	defer child.destroy();
	egui_vulkan_test_multi::run(root.native_handle(), &root, child.native_handle(), &child,
		fn sz[<2>](void* w) => ((egui_x11::Window*)w).inner_size_px(),
		fn void(void* w) => (void)((egui_x11::Window*)w).pump_events(0.01));
}
