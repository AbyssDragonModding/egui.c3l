module egui_ui_macros_test;
import egui, emath, std::io;

// The trailing-block macros (`ui.@scope`, `@push_id`, `@horizontal_wrapped`) must lay out and id their contents
// exactly like the lambda forms (`scope`, `push_id`, `horizontal_wrapped`).

struct Result
{
	Rect[2] rects;      // [0]: lambda form, [1]: macro form
	Id[2] ids;          // id of a button inside
	ulong[2] salt_step; // how much the parent's auto id advanced
}

fn void run(UiFn body)
{
	Context ctx;
	ctx.init();
	defer ctx.free();
	RawInput raw;
	raw.init(mem);
	defer raw.free(mem);
	raw.screen_rect = rect::from_min_size({ 0, 0 }, { 300, 400 });
	raw.pixels_per_point = 1.0f;
	ctx.run(&raw, fn (Context* ctx, void* user) {
		panel::central().show(ctx, (UiFn)user);
	}, body);
}

Result g_result;

fn void scope_macro_matches_scope() @test
{
	@pool()
	{
		run(fn (Ui* ui, void* user) {
			ulong s0 = ui.next_auto_id_salt;
			Response a = ui.scope(fn (Ui* ui, void* user) { g_result.ids[0] = ui.button("x").id; ui.label("a"); }).response;
			ulong s1 = ui.next_auto_id_salt;
			Response b = ui.@scope(; Ui* s) { g_result.ids[1] = s.button("x").id; s.label("a"); };
			g_result.salt_step = { s1 - s0, ui.next_auto_id_salt - s1 };
			g_result.rects = { a.rect, b.rect };
		});
		assert(g_result.salt_step[0] == 1 && g_result.salt_step[1] == 1, "both advance the auto id once");
		assert(g_result.rects[0].size() == g_result.rects[1].size(), "same size");
		assert(g_result.rects[1].min.y > g_result.rects[0].min.y, "macro form placed after the first");
		assert(g_result.ids[0] != g_result.ids[1], "distinct auto ids");
	};
}

fn void push_id_macro_matches_push_id() @test
{
	@pool()
	{
		run(fn (Ui* ui, void* user) {
			ui.push_id("row", fn (Ui* ui, void* user) { g_result.ids[0] = ui.make_persistent_id("w"); });
			ui.@push_id("row"; Ui* r) { g_result.ids[1] = r.make_persistent_id("w"); };
		});
		assert(g_result.ids[0] == g_result.ids[1], "same salt gives the same id scope");
		run(fn (Ui* ui, void* user) {
			ui.@push_id("a"; Ui* r) { g_result.ids[0] = r.make_persistent_id("w"); };
			ui.@push_id("b"; Ui* r) { g_result.ids[1] = r.make_persistent_id("w"); };
		});
		assert(g_result.ids[0] != g_result.ids[1], "different salts give different ids");
	};
}

fn void horizontal_wrapped_macro_matches_horizontal_wrapped() @test
{
	@pool()
	{
		run(fn (Ui* ui, void* user) {
			Response a = ui.horizontal_wrapped(fn (Ui* ui, void* user) {
				for (int i = 0; i < 20; i++) ui.label("word");
			}).response;
			Response b = ui.@horizontal_wrapped(; Ui* h) {
				for (int i = 0; i < 20; i++) h.label("word");
			};
			g_result.rects = { a.rect, b.rect };
		});
		assert(g_result.rects[0].size() == g_result.rects[1].size(), "same size as the lambda form");
		assert(g_result.rects[1].height() > 2 * egui::style::default_().spacing.interact_size.y, "wrapped onto more rows");
	};
}
