// egui_vulkan without the loader (the Vulkan-layer mode): Renderer.init_with_device loads its
// DeviceFns only through vkGetInstanceProcAddr / vkGetDeviceProcAddr and draws into a render pass
// and command buffer the test (the "layer") owns. Needs the vendor `vulkan` library:
//   c3c compile-test -D EGUI_VULKAN --libdir vendor --lib vulkan ... tests/egui_vulkan_layer_test.c3
// Helpers live in a plain module: functions in a @test module are run as tests.
module layer_support @feat(EGUI_VULKAN);
import vulkan::vk, emath, ecolor, epaint, egui, egui_vulkan, std::io, std::collections::list;

const uint WIDTH = 320;
const uint HEIGHT = 240;
const uint USER_TEX = 4;

// ---------------------------------------------------------------- proc-addr shims

<* The real lookups behind the shims (as a layer gets them from its next link). *>
PfnGetInstanceProcAddr g_next_gipa;
PfnGetDeviceProcAddr g_next_gdpa;
int g_gipa_calls;
int g_gdpa_calls;
<* Names the renderer looked up, to check nothing else was asked for. *>
ZString g_failing_name;

PfnCmdDrawIndexed g_real_draw_indexed;
PfnQueueSubmit g_real_queue_submit;
int g_draw_calls;
int g_submit_calls;
int g_loader_data_calls;

fn void counting_draw_indexed(VkCommandBuffer cmd, uint index_count, uint instance_count, uint first_index, int vertex_offset, uint first_instance)
{
	g_draw_calls++;
	g_real_draw_indexed(cmd, index_count, instance_count, first_index, vertex_offset, first_instance);
}

fn VkResult counting_queue_submit(VkQueue queue, uint count, VkSubmitInfo* submits, VkFence fence)
{
	g_submit_calls++;
	return g_real_queue_submit(queue, count, submits, fence);
}

<* The "next link" vkGetInstanceProcAddr the renderer is given. *>
fn PFN_vkVoidFunction layer_gipa(VkInstance instance, ZString name)
{
	g_gipa_calls++;
	return g_next_gipa(instance, name);
}

<* The "next link" vkGetDeviceProcAddr: counts lookups and wraps vkCmdDrawIndexed / vkQueueSubmit. *>
fn PFN_vkVoidFunction layer_gdpa(VkDevice device, ZString name)
{
	g_gdpa_calls++;
	String n = name.str_view();
	if (g_failing_name && n == g_failing_name.str_view()) return null;
	if (n == "vkCmdDrawIndexed")
	{
		g_real_draw_indexed = (PfnCmdDrawIndexed)g_next_gdpa(device, name);
		return (PFN_vkVoidFunction)&counting_draw_indexed;
	}
	if (n == "vkQueueSubmit")
	{
		g_real_queue_submit = (PfnQueueSubmit)g_next_gdpa(device, name);
		return (PFN_vkVoidFunction)&counting_queue_submit;
	}
	return g_next_gdpa(device, name);
}

<* What the loader's vkSetDeviceLoaderData does: give a new dispatchable object the device's dispatch pointer. *>
fn VkResult set_loader_data(VkDevice device, void* object)
{
	g_loader_data_calls++;
	*(void**)object = *(void**)(uptr)device;
	return VkResult.SUCCESS;
}

// ---------------------------------------------------------------- the offscreen "layer"

<* Instance, device, an offscreen R8G8B8A8_UNORM target with its render pass, and a user texture. *>
struct Offscreen
{
	ExtFns ext;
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
	<* The user texture: USER_TEX x USER_TEX, red / blue checker. *>
	VkImage user_image;
	VkDeviceMemory user_memory;
	VkImageView user_view;
	<* Only used for its memory helpers (readback buffer, image memory). *>
	egui_vulkan::Renderer helper;
	egui_vulkan::GpuBuffer readback;
}

fn void? Offscreen.init(&self)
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
	self.ext.load_instance(self.instance);
	if (validation) egui_vulkan::check(self.ext.create_debug_utils_messenger(self.instance, &messenger_info, null, &self.messenger))!;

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

	// The layer's own render pass: cleared to opaque black, then copied out.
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
	self.helper.init(self.gpu, self.device, self.render_pass, 0, 1)!;

	self.target = self.create_image({ WIDTH, HEIGHT }, egui_vulkan::IMAGE_USAGE_COLOR_ATTACHMENT | egui_vulkan::IMAGE_USAGE_TRANSFER_SRC, &self.target_memory, &self.target_view)!;
	VkFramebufferCreateInfo fi = {
		.sType = FRAMEBUFFER_CREATE_INFO, .renderPass = self.render_pass, .attachmentCount = 1,
		.pAttachments = &self.target_view, .width = WIDTH, .height = HEIGHT, .layers = 1,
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
	self.readback = self.helper.create_host_buffer(WIDTH * HEIGHT * 4, egui_vulkan::BUFFER_USAGE_TRANSFER_DST)!;

	// The user texture: a red / blue checker, uploaded by the "layer" itself and left in SHADER_READ_ONLY_OPTIMAL.
	self.user_image = self.create_image({ USER_TEX, USER_TEX }, egui_vulkan::IMAGE_USAGE_SAMPLED | egui_vulkan::IMAGE_USAGE_TRANSFER_DST, &self.user_memory, &self.user_view)!;
	egui_vulkan::GpuBuffer staging = self.helper.create_host_buffer(USER_TEX * USER_TEX * 4, egui_vulkan::BUFFER_USAGE_TRANSFER_SRC)!;
	defer self.helper.destroy_buffer(&staging);
	char[<4>]* texels = staging.mapped;
	for (uint y = 0; y < USER_TEX; y++)
	{
		for (uint x = 0; x < USER_TEX; x++) texels[y * USER_TEX + x] = (x + y) % 2 ? (char[<4>]){ 0, 0, 255, 255 } : (char[<4>]){ 255, 0, 0, 255 };
	}
	self.begin()!;
	VkImageMemoryBarrier barrier = {
		.sType = IMAGE_MEMORY_BARRIER, .dstAccessMask = egui_vulkan::ACCESS_TRANSFER_WRITE,
		.oldLayout = UNDEFINED, .newLayout = TRANSFER_DST_OPTIMAL,
		.srcQueueFamilyIndex = vk::VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = vk::VK_QUEUE_FAMILY_IGNORED,
		.image = self.user_image, .subresourceRange = { .aspectMask = egui_vulkan::ASPECT_COLOR, .levelCount = 1, .layerCount = 1 },
	};
	vk::cmdPipelineBarrier(self.cmd, egui_vulkan::STAGE_TOP_OF_PIPE, egui_vulkan::STAGE_TRANSFER, 0, 0, null, 0, null, 1, &barrier);
	VkBufferImageCopy region = { .imageSubresource = { .aspectMask = egui_vulkan::ASPECT_COLOR, .layerCount = 1 }, .imageExtent = { USER_TEX, USER_TEX, 1 } };
	vk::cmdCopyBufferToImage(self.cmd, staging.buffer, self.user_image, TRANSFER_DST_OPTIMAL, 1, &region);
	barrier.srcAccessMask = egui_vulkan::ACCESS_TRANSFER_WRITE;
	barrier.dstAccessMask = egui_vulkan::ACCESS_SHADER_READ;
	barrier.oldLayout = TRANSFER_DST_OPTIMAL;
	barrier.newLayout = SHADER_READ_ONLY_OPTIMAL;
	vk::cmdPipelineBarrier(self.cmd, egui_vulkan::STAGE_TRANSFER, egui_vulkan::STAGE_FRAGMENT_SHADER, 0, 0, null, 0, null, 1, &barrier);
	self.submit()!;
}

<* A device-local R8G8B8A8_UNORM image with memory and view. *>
fn VkImage? Offscreen.create_image(&self, uint[<2>] size, VkFlags usage, VkDeviceMemory* memory, VkImageView* view)
{
	VkImage image;
	VkImageCreateInfo ii = {
		.sType = IMAGE_CREATE_INFO, .imageType = TYPE_2D, .format = R8G8B8A8_UNORM, .extent = { size[0], size[1], 1 },
		.mipLevels = 1, .arrayLayers = 1, .samples = COUNT_1_BIT, .tiling = OPTIMAL,
		.usage = usage, .sharingMode = EXCLUSIVE, .initialLayout = UNDEFINED,
	};
	egui_vulkan::check(vk::createImage(self.device, &ii, null, &image))!;
	VkMemoryRequirements req;
	vk::getImageMemoryRequirements(self.device, image, &req);
	*memory = self.helper.allocate(&req, egui_vulkan::MEMORY_DEVICE_LOCAL)!;
	egui_vulkan::check(vk::bindImageMemory(self.device, image, *memory, 0))!;
	VkImageViewCreateInfo vi = {
		.sType = IMAGE_VIEW_CREATE_INFO, .image = image, .viewType = TYPE_2D, .format = R8G8B8A8_UNORM,
		.subresourceRange = { .aspectMask = egui_vulkan::ASPECT_COLOR, .levelCount = 1, .layerCount = 1 },
	};
	egui_vulkan::check(vk::createImageView(self.device, &vi, null, view))!;
	return image;
}

fn void? Offscreen.begin(&self)
{
	egui_vulkan::check(vk::resetCommandBuffer(self.cmd, 0))!;
	VkCommandBufferBeginInfo bi = { .sType = COMMAND_BUFFER_BEGIN_INFO, .flags = (VkFlags)VkCommandBufferUsageFlagBits.ONE_TIME_SUBMIT_BIT };
	egui_vulkan::check(vk::beginCommandBuffer(self.cmd, &bi))!;
}

fn void? Offscreen.submit(&self)
{
	egui_vulkan::check(vk::endCommandBuffer(self.cmd))!;
	VkSubmitInfo submit = { .sType = SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &self.cmd };
	egui_vulkan::check(vk::queueSubmit(self.queue, 1, &submit, self.fence))!;
	egui_vulkan::check(vk::waitForFences(self.device, 1, &self.fence, vk::VK_TRUE, ulong::max))!;
	egui_vulkan::check(vk::resetFences(self.device, 1, &self.fence))!;
}

fn void Offscreen.begin_render_pass(&self)
{
	VkClearValue clear = { .color = { .float32 = { 0, 0, 0, 1 } } };
	VkRenderPassBeginInfo rp = {
		.sType = RENDER_PASS_BEGIN_INFO, .renderPass = self.render_pass, .framebuffer = self.framebuffer,
		.renderArea = { .extent = { WIDTH, HEIGHT } }, .clearValueCount = 1, .pClearValues = &clear,
	};
	vk::cmdBeginRenderPass(self.cmd, &rp, INLINE);
}

<* Copy the target into the readback buffer, submit, and return a copy of the pixels (in `allocator`). *>
fn char[<4>][]? Offscreen.end_and_read(&self, Allocator allocator)
{
	VkBufferImageCopy region = {
		.imageSubresource = { .aspectMask = egui_vulkan::ASPECT_COLOR, .layerCount = 1 },
		.imageExtent = { WIDTH, HEIGHT, 1 },
	};
	vk::cmdCopyImageToBuffer(self.cmd, self.target, TRANSFER_SRC_OPTIMAL, self.readback.buffer, 1, &region);
	self.submit()!;
	char[<4>][] px = alloc::new_array(allocator, char[<4>], WIDTH * HEIGHT);
	mem::copy(px.ptr, self.readback.mapped, WIDTH * HEIGHT * 4);
	return px;
}

<*
 One frame with the layer-mode renderer, the way a layer drives it: textures uploaded on the
 renderer's own queue submission, then update_buffers + render into the layer's command buffer
 and render pass.
*>
fn char[<4>][]? Offscreen.render_layer(&self, egui_vulkan::Renderer* renderer, TexturesDelta* delta, ClippedPrimitive[] prims, float ppp)
{
	renderer.begin_frame(0);
	renderer.update_textures_now(delta)!;
	ScreenDescriptor screen = { { WIDTH, HEIGHT }, ppp };
	self.begin()!;
	renderer.update_buffers(self.cmd, prims, &screen)!;
	self.begin_render_pass();
	renderer.render(self.cmd, prims, &screen);
	vk::cmdEndRenderPass(self.cmd);
	char[<4>][] px = self.end_and_read(tmem)!;
	renderer.free_textures(delta);
	return px;
}

<* The same frame with the loader-linked renderer and its classic recording API (the reference). *>
fn char[<4>][]? Offscreen.render_reference(&self, egui_vulkan::Renderer* renderer, TexturesDelta* delta, ClippedPrimitive[] prims, float ppp)
{
	renderer.begin_frame(0);
	self.begin()!;
	renderer.update_textures(self.cmd, delta)!;
	renderer.prepare_callbacks(self.cmd, { WIDTH, HEIGHT }, ppp, prims);
	self.begin_render_pass();
	renderer.paint(self.cmd, { WIDTH, HEIGHT }, ppp, prims)!;
	vk::cmdEndRenderPass(self.cmd);
	char[<4>][] px = self.end_and_read(tmem)!;
	renderer.free_textures(delta);
	return px;
}

fn void Offscreen.destroy(&self)
{
	if (!self.device) return;
	vk::deviceWaitIdle(self.device);
	self.helper.destroy_buffer(&self.readback);
	self.helper.destroy();
	vk::destroyImageView(self.device, self.user_view, null);
	vk::destroyImage(self.device, self.user_image, null);
	vk::freeMemory(self.device, self.user_memory, null);
	vk::destroyFence(self.device, self.fence, null);
	vk::destroyCommandPool(self.device, self.pool, null);
	vk::destroyFramebuffer(self.device, self.framebuffer, null);
	vk::destroyImageView(self.device, self.target_view, null);
	vk::destroyImage(self.device, self.target, null);
	vk::freeMemory(self.device, self.target_memory, null);
	vk::destroyRenderPass(self.device, self.render_pass, null);
	vk::destroyDevice(self.device, null);
	if (self.messenger) self.ext.destroy_debug_utils_messenger(self.instance, self.messenger, null);
	vk::destroyInstance(self.instance, null);
}

<* A DeviceContext for `o` that only knows the shims (and so only the proc-addr functions). *>
fn DeviceContext layer_context(Offscreen* o)
{
	g_next_gipa = &vk::getInstanceProcAddr;
	g_next_gdpa = (PfnGetDeviceProcAddr)vk::getInstanceProcAddr(o.instance, "vkGetDeviceProcAddr");
	return {
		.get_instance_proc_addr = &layer_gipa,
		.get_device_proc_addr = &layer_gdpa,
		.instance = o.instance,
		.physical_device = o.gpu,
		.device = o.device,
		.queue = o.queue,
		.queue_family = o.family,
		.set_device_loader_data = &set_loader_data,
	};
}

// ---------------------------------------------------------------- the egui frame

struct Demo
{
	TextureId user_texture;
	bool checked;
	float value;
	Rect image_rect;
	Rect button_rect;
}

fn void demo_ui(Context* ctx, void* user)
{
	panel::central().show(ctx, fn (Ui* ui, void* user) {
		Demo* d = user;
		ui.heading("egui from a layer");
		ui.label("Hello Vulkan layer");
		d.button_rect = ui.button("Button").rect;
		ui.checkbox(&d.checked, "Checkbox");
		slider::new(&d.value, 0.0f, 10.0f).ui(ui);
		d.image_rect = ui.image(d.user_texture, { 64, 64 }).rect;
	}, user);
}

<* Number of pixels that differ by more than `tolerance` in any channel. *>
fn usz count_differences(char[<4>][] a, char[<4>][] b, int tolerance = 0)
{
	usz n;
	foreach (i, p : a)
	{
		for (int c = 0; c < 4; c++)
		{
			int d = (int)p[c] - (int)b[i][c];
			if (d > tolerance || d < -tolerance)
			{
				n++;
				break;
			}
		}
	}
	return n;
}

<* Number of distinct colours (up to `limit`). *>
fn usz count_colors(char[<4>][] px, usz limit = 64)
{
	char[<4>][64] seen;
	usz n;
	foreach (p : px)
	{
		bool known;
		for (usz i = 0; i < n; i++) if (seen[i] == p) known = true;
		if (known) continue;
		seen[n++] = p;
		if (n == limit) break;
	}
	return n;
}

fn char[<4>] pixel_at(char[<4>][] px, Pos2 p, float ppp) => px[(uint)(p.y * ppp) * WIDTH + (uint)(p.x * ppp)];


module egui_vulkan_layer_test @test @feat(EGUI_VULKAN);
import vulkan::vk, emath, ecolor, epaint, egui, egui_vulkan, layer_support, std::io, std::collections::list;

<* device_fns::load reports the first entry point the given lookup cannot find. *>
fn void device_fns_report_missing_function()
{
	Offscreen o;
	if (catch err = o.init())
	{
		io::printfn("(skipped: no Vulkan: %s)", err);
		o.destroy();
		return;
	}
	defer o.destroy();
	DeviceContext dc = layer_support::layer_context(&o);
	layer_support::g_failing_name = "vkCmdClearAttachments";
	defer layer_support::g_failing_name = null;
	assert(@catch(device_fns::load(dc.get_instance_proc_addr, dc.instance, dc.get_device_proc_addr, dc.device)) == egui_vulkan::MISSING_FUNCTION);
	assert(egui_vulkan::missing_device_function().str_view() == "vkCmdClearAttachments");
	egui_vulkan::Renderer r;
	assert(@catch(r.init_with_device(&dc, o.render_pass)) == egui_vulkan::MISSING_FUNCTION);
	r.destroy();   // nothing was created: a no-op

	layer_support::g_failing_name = null;
	DeviceFns fns = device_fns::load(dc.get_instance_proc_addr, dc.instance, dc.get_device_proc_addr, dc.device)!!;
	DeviceFns linked = device_fns::from_loader(o.device)!!;
	// Every entry point is set (the struct is all function pointers).
	void*[] all = ((void**)&fns)[:DeviceFns::size / usz::size];
	foreach (p : all) assert(p != null);
	foreach (p : ((void**)&linked)[:DeviceFns::size / usz::size]) assert(p != null);
}

<*
 A frame of real egui widgets plus a user texture (a VkImageView of the "layer", registered with
 register_native_texture), drawn by a Renderer whose functions were loaded only through
 vkGetInstanceProcAddr / vkGetDeviceProcAddr, into the test's own render pass and command
 buffer; uploads go through the renderer's own queue submission. The pixels must be
 non-trivial and identical to the loader-linked Renderer's output for the same frame.
*>
fn void layer_renderer_matches_linked_renderer()
{
	Offscreen o;
	if (catch err = o.init())
	{
		io::printfn("(skipped: no Vulkan: %s)", err);
		o.destroy();
		return;
	}
	defer o.destroy();
	uint errors_before = egui_vulkan::validation_error_count();

	layer_support::g_gipa_calls = layer_support::g_gdpa_calls = layer_support::g_draw_calls = layer_support::g_submit_calls = layer_support::g_loader_data_calls = 0;
	DeviceContext dc = layer_support::layer_context(&o);
	egui_vulkan::Renderer layer;
	layer.init_with_device(&dc, o.render_pass, 0, 1)!!;
	defer layer.destroy();
	assert(layer_support::g_gipa_calls == 2, "the two physical-device queries: %d", layer_support::g_gipa_calls);
	assert(layer_support::g_gdpa_calls >= 50, "%d device lookups", layer_support::g_gdpa_calls);
	assert(layer.max_texture_side() == o.helper.max_texture_side());

	egui_vulkan::Renderer reference;
	reference.init(o.gpu, o.device, o.render_pass, 0, 1)!!;
	defer reference.destroy();

	TextureId user_tex = layer.register_native_texture(o.user_view, { layer_support::USER_TEX, layer_support::USER_TEX }, epaint::TEXTURE_NEAREST)!!;
	TextureId ref_tex = reference.register_native_texture(o.user_view, { layer_support::USER_TEX, layer_support::USER_TEX }, epaint::TEXTURE_NEAREST)!!;
	assert(user_tex.eq(ref_tex));

	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	float ppp = 1.0f;
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { layer_support::WIDTH / ppp, layer_support::HEIGHT / ppp });
	raw.pixels_per_point = ppp;
	Demo demo = { .user_texture = user_tex, .checked = true, .value = 4.0f };

	for (int frame = 0; frame < 2; frame++)
	{
		@pool()
		{
			raw.time = frame / 60.0;
			FullOutput out = ctx.run(&raw, &layer_support::demo_ui, &demo);
			ClippedPrimitiveList prims = ctx.tessellate(out.shapes.array_view(), out.pixels_per_point);
			assert(prims.len() >= 2, "%d primitives (widgets + the user texture)", prims.len());
			if (frame == 0) assert(out.textures_delta.set.len() >= 1, "the font atlas is uploaded on the first frame");

			int submits_before = layer_support::g_submit_calls;
			int draws_before = layer_support::g_draw_calls;
			char[<4>][] got = o.render_layer(&layer, &out.textures_delta, prims.array_view(), out.pixels_per_point)!!;
			char[<4>][] want = o.render_reference(&reference, &out.textures_delta, prims.array_view(), out.pixels_per_point)!!;

			// Draws were recorded and texture uploads submitted through the loaded table.
			assert(layer_support::g_draw_calls > draws_before, "no vkCmdDrawIndexed through the table");
			if (out.textures_delta.set.len()) assert(layer_support::g_submit_calls == submits_before + 1, "one upload submission");
			assert(layer_support::g_loader_data_calls == 1, "the upload command buffer got the loader's dispatch once");

			usz diff = layer_support::count_differences(got, want);
			assert(diff == 0, "frame %d: %d pixels differ from the loader-linked renderer", frame, diff);
			assert(layer_support::count_colors(got) >= 8, "frame %d: only %d colours", frame, layer_support::count_colors(got));
			// The user texture: a 4x4 red / blue checker stretched over 64x64 points (NEAREST).
			Rect r = demo.image_rect;
			assert(r.width() == 64 && r.height() == 64, "image rect %s", r);
			char[<4>] top_left = layer_support::pixel_at(got, r.min + (Vec2){ 8, 8 }, ppp);
			char[<4>] next = layer_support::pixel_at(got, r.min + (Vec2){ 24, 8 }, ppp);
			assert(top_left == (char[<4>]){ 255, 0, 0, 255 }, "user texel (0,0): %s", top_left);
			assert(next == (char[<4>]){ 0, 0, 255, 255 }, "user texel (1,0): %s", next);
			// The widgets drew something other than the panel background inside the button.
			char[<4>] background = layer_support::pixel_at(got, { layer_support::WIDTH / ppp - 4, layer_support::HEIGHT / ppp - 4 }, ppp);
			assert(background != (char[<4>]){ 0, 0, 0, 255 }, "the central panel covers the clear colour");
		};
		raw.clear_events(mem);
	}
	vk::deviceWaitIdle(o.device);
	assert(egui_vulkan::validation_error_count() == errors_before, "validation errors: %d", egui_vulkan::validation_error_count() - errors_before);
}

<*
 update_buffers + render without update_textures_now: textures recorded into the layer's own
 command buffer before its render pass (the other way to drive the layer mode), and render
 without update_buffers draws no meshes instead of reading stale buffers.
*>
fn void layer_renderer_records_uploads_in_callers_command_buffer()
{
	Offscreen o;
	if (catch err = o.init())
	{
		io::printfn("(skipped: no Vulkan: %s)", err);
		o.destroy();
		return;
	}
	defer o.destroy();
	uint errors_before = egui_vulkan::validation_error_count();
	DeviceContext dc = layer_support::layer_context(&o);
	dc.queue = (VkQueue)0;   // no upload queue
	egui_vulkan::Renderer layer;
	layer.init_with_device(&dc, o.render_pass)!!;
	defer layer.destroy();
	assert(!layer.upload_queue);

	@pool()
	{
		TexturesDelta delta;
		delta.init(tmem);
		delta.push(epaint::TEXTURE_DEFAULT, image_delta::full(color_image::filled(tmem, { 1, 1 }, color32::WHITE), epaint::TEXTURE_NEAREST));
		Mesh m = mesh::with_texture(tmem, epaint::TEXTURE_DEFAULT);
		m.add_rect_with_uv(rect::from_min_size({ 0, 0 }, { 32, 32 }), (Rect){ epaint::WHITE_UV, epaint::WHITE_UV }, color32::GREEN);
		ClippedPrimitive[1] prims = { { rect::EVERYTHING, primitive::mesh(m) } };
		ScreenDescriptor screen = { { layer_support::WIDTH, layer_support::HEIGHT }, 1.0f };
		assert(screen.screen_size_in_points() == { layer_support::WIDTH, layer_support::HEIGHT });

		layer.begin_frame(0);
		o.begin()!!;
		layer.update_textures(o.cmd, &delta)!!;
		layer.update_buffers(o.cmd, &prims, &screen)!!;
		o.begin_render_pass();
		layer.render(o.cmd, &prims, &screen);
		vk::cmdEndRenderPass(o.cmd);
		char[<4>][] px = o.end_and_read(tmem)!!;
		assert(px[16 * layer_support::WIDTH + 16] == (char[<4>]){ 0, 255, 0, 255 }, "%s", px[16 * layer_support::WIDTH + 16]);
		assert(px[16 * layer_support::WIDTH + 48] == (char[<4>]){ 0, 0, 0, 255 });

		// A bigger mesh than the buffers hold, rendered without update_buffers: skipped.
		Mesh big = mesh::with_texture(tmem, epaint::TEXTURE_DEFAULT);
		for (int i = 0; i < 4000; i++) big.add_rect_with_uv(rect::from_min_size({ 40, 0 }, { 32, 32 }), (Rect){ epaint::WHITE_UV, epaint::WHITE_UV }, color32::RED);
		ClippedPrimitive[1] big_prims = { { rect::EVERYTHING, primitive::mesh(big) } };
		layer.begin_frame(0);
		o.begin()!!;
		o.begin_render_pass();
		layer.render(o.cmd, &big_prims, &screen);
		vk::cmdEndRenderPass(o.cmd);
		px = o.end_and_read(tmem)!!;
		assert(px[16 * layer_support::WIDTH + 48] == (char[<4>]){ 0, 0, 0, 255 }, "not uploaded: not drawn");
	};
	vk::deviceWaitIdle(o.device);
	assert(egui_vulkan::validation_error_count() == errors_before, "validation errors: %d", egui_vulkan::validation_error_count() - errors_before);
}
