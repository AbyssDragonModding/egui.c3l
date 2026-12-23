<*
 Win32 side of an egui-drawn window frame (eframe::custom_frame): START_DRAG and BEGIN_RESIZE
 on an undecorated window post WM_NCLBUTTONDOWN with the hit-test code that makes Windows move
 or resize it. The test takes the message off the queue before it is dispatched, so no modal
 move/size loop starts and the real mouse is never involved.
*>
module egui_win32_drag_test @test @feat(WIN32);
import egui, emath, egui_win32, egui_win32::ffi;

const uint PM_REMOVE = 1;

<* Take the posted WM_NCLBUTTONDOWN off `window`'s queue; returns its hit-test code (0: none). *>
macro uint take_nc_button_down(egui_win32::Window* window)
{
	ffi::Msg msg;
	if (!ffi::peek_message_w(&msg, window.hwnd(), ffi::WM_NCLBUTTONDOWN, ffi::WM_NCLBUTTONDOWN, PM_REMOVE)) return 0;
	return (uint)msg.wparam;
}

fn void start_drag_and_begin_resize_post_hit_tests()
{
	egui_win32::Window window;
	window.init({ .title = "drag", .inner_size = { 300, 200 }, .resizable = true, .visible = false, .decorations = false })!!;
	defer window.destroy();

	window.apply_viewport_command(&&(ViewportCommand){ .kind = START_DRAG });
	assert(window.native_drag, "a native drag is pending");
	assert(take_nc_button_down(&window) == ffi::HTCAPTION, "START_DRAG moves the window (HTCAPTION)");

	window.apply_viewport_command(&&viewport_command::begin_resize(SOUTH_EAST));
	assert(take_nc_button_down(&window) == ffi::HTBOTTOMRIGHT, "BEGIN_RESIZE SOUTH_EAST: lower right corner");
	window.apply_viewport_command(&&viewport_command::begin_resize(WEST));
	assert(take_nc_button_down(&window) == ffi::HTLEFT, "BEGIN_RESIZE WEST: left edge");
	window.native_drag = false;
}
