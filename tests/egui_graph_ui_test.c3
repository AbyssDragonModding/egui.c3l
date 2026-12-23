<*
 UI tests of the egui_graph `Graph` widget through egui_kittest, driven as a user would: dragging a node, selecting
 nodes by click and by rectangle, connecting two sockets, deleting a node and an edge, cancelling an edge, panning
 (scrolling) and zooming the view, and an immutable graph refusing structural changes. Headless:

   c3c compile-test -D EGUI_KITTEST 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_extras/**' 'src/egui_kittest/**' 'src/egui_graph/**' tests/egui_graph_ui_test.c3
*>
module egui_graph_ui_test;
import egui_graph, egui, egui_kittest, emath, epaint, ecolor, std::collections::list, std::math @norecurse;

const NodeId A = 0;
const NodeId B = 1;
const NodeId C = 2;
const sz NODE_COUNT = 3;

struct EdgeRec
{
	NodeId a;
	sz output;
	NodeId b;
	sz input;
	bool selected;
}

<* A socket as seen on screen this frame. *>
struct ScreenSocket
{
	bool has;
	PosNormal at;
}

<* A small graph app, as in the crate's demo: `A` (one output) feeds `B` (one input, one output); `C` has one input. *>
struct TestApp
{
	View view;
	bool immutable;
	bool[NODE_COUNT] alive;
	sz[NODE_COUNT] inputs;
	sz[NODE_COUNT] outputs;
	List{EdgeRec} edges;
	// The edge being created (Rust demo: `EdgeEvent::Started`).
	bool has_pending;
	NodeId pending_node;
	SocketKind pending_kind;
	sz pending_ix;
	// Observed in the last frame, in screen space.
	Rect[NODE_COUNT] node_rects;
	ScreenSocket[NODE_COUNT] in0;
	ScreenSocket[NODE_COUNT] out0;
	bool[NODE_COUNT] selected;
	bool nodes_moved_seen;
	sz edge_in_progress_frames;
}

fn void TestApp.init(&self, bool immutable = false)
{
	*self = {};
	self.view.init(mem);
	self.view.scene_rect = { { 0, 0 }, { 800, 600 } };
	self.view.layout.set(A, { 100, 100 });
	self.view.layout.set(B, { 400, 100 });
	self.view.layout.set(C, { 400, 300 });
	self.immutable = immutable;
	self.alive = { true, true, true };
	self.inputs = { 0, 1, 1 };
	self.outputs = { 1, 1, 0 };
	self.edges.init(mem);
	self.edges.push({ A, 0, B, 0, false });
}

fn void TestApp.free(&self)
{
	self.edges.free();
	self.view.free();
}

fn TSTransform to_screen(Ui* ui) => ui.ctx.layer_transform_to_global(ui.layer_id()) ?? ts_transform::IDENTITY;

<* A label naming the node: "node 0", "node 1", ... *>
fn FramedResponse node_content(NodeCtx* c, void* user)
	=> c.framed(fn void(Ui* ui, SocketLayout* s, void* u) { ui.label(string::tformat("node %d", (ulong)((NodeCtx*)u).node_id())); }, c);

fn void graph_nodes(NodesCtx* nctx, Ui* ui, void* user)
{
	TestApp* app = user;
	TSTransform ts = to_screen(ui);
	for (sz i = 0; i < NODE_COUNT; i++)
	{
		if (!app.alive[i]) continue;
		NodeId id = (NodeId)i;
		NodeResponse r = node::from_id(id).inputs(app.inputs[i]).outputs(app.outputs[i]).show(nctx, ui, &node_content);
		app.node_rects[i] = ts.mul_rect(r.response().rect);
		app.selected[i] = r.selected();
		if (r.removed())
		{
			app.alive[i] = false;
			for (sz e = app.edges.len(); e > 0; e--)
			{
				EdgeRec rec = app.edges[e - 1];
				if (rec.a == id || rec.b == id) app.edges.remove_at(e - 1);
			}
		}
		if (try ev = r.edge_event())
		{
			switch (ev.event)
			{
				case STARTED:
					app.has_pending = true;
					app.pending_node = id;
					app.pending_kind = ev.kind;
					app.pending_ix = ev.index;
				case ENDED:
					if (app.has_pending && app.pending_kind != ev.kind)
					{
						EdgeRec rec = app.pending_kind == OUTPUT
							? { app.pending_node, app.pending_ix, id, ev.index, false }
							: { id, ev.index, app.pending_node, app.pending_ix, false };
						app.edges.push(rec);
					}
					app.has_pending = false;
				case CANCELLED:
					app.has_pending = false;
			}
		}
	}
}

fn void graph_edges(EdgesCtx* ectx, Ui* ui, void* user)
{
	TestApp* app = user;
	TSTransform ts = to_screen(ui);
	for (sz i = 0; i < NODE_COUNT; i++)
	{
		app.in0[i] = {};
		app.out0[i] = {};
		if (try pn = ectx.input(ui, (NodeId)i, 0)) app.in0[i] = { true, { ts * pn.pos, pn.normal } };
		if (try pn = ectx.output(ui, (NodeId)i, 0)) app.out0[i] = { true, { ts * pn.pos, pn.normal } };
	}
	for (sz e = app.edges.len(); e > 0; e--)
	{
		EdgeRec* rec = &app.edges[e - 1];
		EdgeResponse r = edge::new(rec.a, rec.output, rec.b, rec.input, &rec.selected).show(ectx, ui);
		if (r.deleted()) app.edges.remove_at(e - 1);
	}
	if (try in_progress = ectx.in_progress(ui))
	{
		app.edge_in_progress_frames++;
		in_progress.show(ui, edge_shape::DEFAULT);
	}
}

fn void app_ui(Ui* ui, void* user)
{
	TestApp* app = user;
	GraphResponse resp = graph::new("ui test graph").immutable(app.immutable).show(&app.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, &graph_nodes, user).edges(ui, &graph_edges, user);
	}, app);
	if (resp.nodes_moved) app.nodes_moved_seen = true;
}

fn Harness* new_harness(TestApp* app)
{
	Harness* h = egui_kittest::harness::builder().with_size({ 800, 600 }).with_accessibility_check(false).build_ui(&app_ui, app);
	h.run_steps(3);
	return h;
}

<* A screen point on the frame of node `i`, clear of its label and sockets. *>
fn Pos2 grip(TestApp* app, sz i) => app.node_rects[i].min + (Vec2){ 3, 3 };

<* A point on the background, well clear of the nodes. *>
const Pos2 BACKGROUND = { 650, 520 };

fn Pos2 node_pos(TestApp* app, NodeId id) => app.view.layout.get(id)!!;

<* The scene scale (screen points per graph unit), from the screen positions of `A` and `B`. *>
fn float scale(TestApp* app) => (app.node_rects[1].min.x - app.node_rects[0].min.x) / (node_pos(app, B).x - node_pos(app, A).x);

fn bool has_edge(TestApp* app, NodeId a, sz output, NodeId b, sz input)
{
	foreach (rec : app.edges)
	{
		if (rec.a == a && rec.output == output && rec.b == b && rec.input == input) return true;
	}
	return false;
}

<* Press at `from`, move to `to` in a few steps and release. *>
fn void drag(Harness* h, Pos2 from, Pos2 to)
{
	h.hover_at(from);
	h.step();
	h.drag_at(from);
	h.step();
	for (int i = 1; i <= 4; i++)
	{
		h.hover_at(from + (to - from) * ((float)i / 4.0f));
		h.step();
	}
	h.drop_at(to);
	h.run_steps(3);
}

fn void click(Harness* h, Pos2 at)
{
	h.hover_at(at);
	h.step();
	h.drag_at(at);
	h.step();
	h.event(event::pointer_button(at, PRIMARY, false, egui::MODIFIERS_NONE));
	h.run_steps(2);
}

// ----------------------------------------------------------------------------

fn void renders_every_node_and_its_sockets() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	for (sz i = 0; i < NODE_COUNT; i++) assert(h.get_by_label(string::tformat("node %d", i)).rect().width() > 0.0f);
	for (sz i = 0; i < NODE_COUNT; i++) assert(app.node_rects[i].width() > 0.0f, "node %d has no area", i);
	assert(app.out0[0].has && app.in0[1].has && app.out0[1].has && app.in0[2].has);
	assert(!app.in0[0].has && !app.out0[2].has);
	// Outputs sit on the right edge and inputs on the left edge of a left-to-right node.
	assert(math::abs(app.out0[0].at.pos.x - app.node_rects[0].max.x) < 1e-3f);
	assert(math::abs(app.in0[1].at.pos.x - app.node_rects[1].min.x) < 1e-3f);
}

fn void dragging_a_node_moves_it() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	Pos2 before = node_pos(&app, A);
	Pos2 from = grip(&app, 0);
	drag(h, from, from + (Vec2){ 60, 40 });
	// The scene fits the 800 x 600 scene rect into the panel, a little smaller: a screen point is 1 / scale graph
	// units. Snapping rounds the position to whole units.
	Vec2 moved = egui_graph::snap_vec(ROUND, 1.0f, (Vec2){ 60, 40 } / scale(&app));
	assert(node_pos(&app, A) == before + moved, "A at %s", node_pos(&app, A));
	assert(app.nodes_moved_seen);
	// The other nodes stay put.
	assert(node_pos(&app, B) == (Pos2){ 400, 100 });
	// The node follows the pointer.
	assert((app.node_rects[0].min - (from + (Vec2){ 57, 37 })).length() < 1.0f);
}

fn void clicking_a_node_selects_it() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	click(h, grip(&app, 1));
	assert(app.selected[1] && !app.selected[0] && !app.selected[2]);
	assert(egui_graph::graph_memory(&h.ctx, egui_graph::id("ui test graph")).selection.nodes.contains(B));
	// A click on the background clears the selection.
	click(h, BACKGROUND);
	assert(!app.selected[1]);
}

fn void selection_rectangle_selects_covered_nodes() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	// A rectangle around `B` and `C`, starting on the background.
	Rect around = app.node_rects[1].union_(app.node_rects[2]).expand(20.0f);
	drag(h, around.max, around.min);
	assert(app.selected[1] && app.selected[2] && !app.selected[0]);
}

fn void connecting_two_sockets_adds_an_edge() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	assert(!has_edge(&app, B, 0, C, 0));
	// From just off the frame at the output of `B`, to just off the frame at the input of `C`.
	Pos2 start = app.out0[1].at.pos + app.out0[1].at.normal * 2.0f;
	Pos2 end = app.in0[2].at.pos + app.in0[2].at.normal * 2.0f;
	drag(h, start, end);
	assert(app.edge_in_progress_frames > 0);
	assert(has_edge(&app, B, 0, C, 0));
	assert(app.edges.len() == 2);
	// Neither node moved.
	assert(node_pos(&app, B) == (Pos2){ 400, 100 } && node_pos(&app, C) == (Pos2){ 400, 300 });
}

fn void releasing_an_edge_on_the_background_cancels_it() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	Pos2 start = app.out0[1].at.pos + app.out0[1].at.normal * 2.0f;
	drag(h, start, BACKGROUND);
	assert(app.edge_in_progress_frames > 0);
	assert(!app.has_pending);
	assert(app.edges.len() == 1);
}

fn void deleting_a_selected_node_removes_it_and_its_edges() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	click(h, grip(&app, 0));
	assert(app.selected[0]);
	h.key_press(DELETE);
	h.run_steps(2);
	assert(!app.alive[0]);
	assert(app.edges.len() == 0);
	assert(app.alive[1] && app.alive[2]);
	// The graph forgets the removed node.
	h.run_steps(2);
	assert(!egui_graph::graph_memory(&h.ctx, egui_graph::id("ui test graph")).node_sizes().has_key(A));
}

fn void deleting_a_selected_edge_removes_it() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	// The edge from `A` to `B` runs straight between their sockets.
	Pos2 mid = (app.out0[0].at.pos + app.in0[1].at.pos) * 0.5f;
	click(h, mid);
	assert(app.edges[0].selected);
	h.key_press(BACKSPACE);
	h.run_steps(2);
	assert(app.edges.len() == 0);
	assert(app.alive[0] && app.alive[1]);
}

<*
 Scrolling over the background pans the view, keeping the zoom and the graph positions of the nodes.

 (Rust's graph also pans with a middle-button drag. The C3 egui only starts drags with the primary button, so the
 `Scene` of the C3 egui does not pan on a middle-button drag yet.)
*>
fn void scrolling_pans_the_view() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	Rect before = app.view.scene_rect;
	Rect a_before = app.node_rects[0];
	float scale_before = scale(&app);
	h.hover_at(BACKGROUND);
	h.step();
	h.event(event::mouse_wheel(POINT, { -20, -30 }, egui::MODIFIERS_NONE));
	h.run_steps(3);
	assert(app.view.scene_rect.center().y > before.center().y, "a scroll down pans down");
	assert(app.view.scene_rect.center().x > before.center().x, "a scroll right pans right");
	assert(math::abs(scale(&app) - scale_before) < 1e-3f, "a scroll keeps the zoom");
	// The nodes move up and left on screen, and keep their graph positions.
	assert(app.node_rects[0].min.y < a_before.min.y && app.node_rects[0].min.x < a_before.min.x);
	assert(node_pos(&app, A) == (Pos2){ 100, 100 });
}

<* Zooming out over the background shows more of the scene; zooming in stops at the default level, the top of the zoom range. *>
fn void zooming_scales_the_view_within_the_zoom_range() @test
{
	TestApp app;
	app.init();
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	Rect before = app.view.scene_rect;
	float scale_before = scale(&app);
	h.hover_at(BACKGROUND);
	h.step();
	h.event(event::zoom(0.5f));
	h.run_steps(3);
	assert(app.view.scene_rect.width() > before.width() * 1.5f, "zoomed to %s", app.view.scene_rect);
	assert(math::abs(scale(&app) - scale_before * 0.5f) < 1e-2f, "scale %f", scale(&app));
	// Zooming out stops at the bottom of the zoom range, a quarter.
	for (int i = 0; i < 4; i++)
	{
		h.event(event::zoom(0.5f));
		h.run_steps(2);
	}
	assert(scale(&app) >= graph::DEFAULT_ZOOM_RANGE.min - 1e-3f, "scale %f", scale(&app));
	// Zooming in stops at the top of the zoom range, 1.
	for (int i = 0; i < 6; i++)
	{
		h.event(event::zoom(2.0f));
		h.run_steps(2);
	}
	assert(scale(&app) <= graph::DEFAULT_ZOOM_RANGE.max + 1e-3f, "scale %f", scale(&app));
	assert(scale(&app) > 0.9f, "scale %f", scale(&app));
}

fn void immutable_graph_refuses_structural_changes() @test
{
	TestApp app;
	app.init(true);
	defer app.free();
	Harness* h = new_harness(&app);
	defer h.free();
	Pos2 before = node_pos(&app, A);
	Pos2 from = grip(&app, 0);
	drag(h, from, from + (Vec2){ 60, 40 });
	assert(node_pos(&app, A) == before, "an immutable node does not move");
	// A click still selects, but delete does nothing.
	click(h, grip(&app, 0));
	assert(app.selected[0]);
	h.key_press(DELETE);
	h.run_steps(2);
	assert(app.alive[0]);
	// No edge can start from a socket.
	Pos2 start = app.out0[1].at.pos + app.out0[1].at.normal * 2.0f;
	Pos2 end = app.in0[2].at.pos + app.in0[2].at.normal * 2.0f;
	drag(h, start, end);
	assert(app.edge_in_progress_frames == 0);
	assert(app.edges.len() == 1);
}
