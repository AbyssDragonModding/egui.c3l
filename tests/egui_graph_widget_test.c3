<*
 Widget tests of egui_graph, driving a plain `Context` one pass at a time as the Rust tests do: the Rust tests of
 `node.rs` (static nodes, content enabling, animation, culling), `socket.rs` (socket detection and edge events),
 `edge.rs` (edge painting, hovering and shapes) and `lib.rs` (selection area order, auto-pan, `nodes_moved`), under
 their Rust names. Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_graph/**' tests/egui_graph_widget_test.c3
*>
module egui_graph_widget_test;
import egui_graph, egui, emath, epaint, ecolor, std::math @norecurse;

alias GLayout = egui_graph::Layout;

const Rect SCREEN = { { 0, 0 }, { 800, 600 } };
const String GRAPH = "graph";
<* The time between passes, in seconds. *>
const float DT = 1.0f / 60.0f;

fn NodeId nid(ulong v) => node_id::from_u64(v);
const NodeId A = 0;
const NodeId B = 1;

<* A context driven one pass at a time. *>
struct TestCtx
{
	Context ctx;
	RawInput raw;
	double time;
}

<* With `screen`, every pass sets the screen rect to `SCREEN` (Rust: `screen_rect: Some(SCREEN)`). *>
fn void TestCtx.init(&self, bool screen = true)
{
	*self = {};
	self.ctx.init();
	self.raw.init(mem);
	if (screen) self.raw.screen_rect = SCREEN;
	self.raw.pixels_per_point = 1.0f;
}

fn void TestCtx.free(&self)
{
	self.raw.free(mem);
	self.ctx.free();
}

<* Run one pass with the given input events. *>
fn FullOutput TestCtx.pass(&self, Event[] events, UiFn f, void* user)
{
	self.time += DT;
	self.raw.time = self.time;
	self.raw.predicted_dt = DT;
	foreach (ev : events) self.raw.events.push(ev);
	FullOutput out = self.ctx.run_ui(&self.raw, f, user);
	self.raw.clear_events(mem);
	return out;
}

fn View new_view(Rect scene_rect)
{
	View view;
	view.init(mem);
	view.scene_rect = scene_rect;
	return view;
}

<* A node content of a single label "x". *>
fn FramedResponse label_x(NodeCtx* c, void* user)
	=> c.framed(fn void(Ui* ui, SocketLayout* s, void* u) { ui.label("x"); });

<* A press or release of the primary button at `pos`. *>
fn Event primary(Pos2 pos, bool pressed) => event::pointer_button(pos, PRIMARY, pressed, egui::MODIFIERS_NONE);
fn Event moved(Pos2 pos) => event::pointer_moved(pos);

fn TSTransform to_screen(Ui* ui) => ui.ctx.layer_transform_to_global(ui.layer_id()) ?? ts_transform::IDENTITY;

// ----------------------------------------------------------------------------
// node.rs

struct StaticOut
{
	Rect rect;
	sz n_in;
	Pos2[4] inputs;
	sz n_out;
	Pos2[4] outputs;
}

fn void static_node_ui(Ui* ui, void* user)
{
	StaticOut* o = user;
	StaticNodeResponse res = node::from_id(A).inputs(2).outputs(1).flow(TOP_DOWN).show_static(ui, &label_x);
	o.rect = res.inner.response.rect;
	o.n_in = res.sockets.inputs().len;
	foreach (i, r : res.sockets.inputs()) o.inputs[i] = r.response.rect.center();
	o.n_out = res.sockets.outputs().len;
	foreach (i, r : res.sockets.outputs()) o.outputs[i] = r.response.rect.center();
}

<* A static node paints outside any graph and yields a hover response per socket. Inputs sit on the frame's top edge in index order and outputs on its bottom edge. *>
fn void static_node_paints_sockets_on_the_frame() @test
{
	TestCtx t;
	t.init(false);
	defer t.free();
	StaticOut out;
	// Two passes, since fonts and sizes settle after the first.
	for (int i = 0; i < 2; i++) t.pass({}, &static_node_ui, &out);
	assert(out.n_in == 2);
	assert(out.n_out == 1);
	for (sz i = 0; i < 2; i++) assert(math::abs(out.inputs[i].y - out.rect.min.y) < 1e-3f);
	assert(math::abs(out.outputs[0].y - out.rect.max.y) < 1e-3f);
	assert(out.inputs[0].x < out.inputs[1].x);
}

struct EnabledCase
{
	bool immutable;
	bool content_enabled;
	bool ran;
	bool enabled;
	View* view;
}

fn void enabled_graph_ui(Ui* ui, void* user)
{
	EnabledCase* c = user;
	graph::from_id(egui::id::new("graph")).immutable(c.immutable).show(c.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			EnabledCase* c = user;
			node::from_id(A).content_enabled(c.content_enabled).show(nctx, ui, fn FramedResponse(NodeCtx* nc, void* user) {
				return nc.framed(fn void(Ui* ui, SocketLayout* s, void* user) {
					EnabledCase* c = user;
					c.ran = true;
					c.enabled = ui.is_enabled();
				}, user);
			}, c);
		}, user);
	}, c);
}

<* Whether the content ui is enabled for a node in a graph, given the graph's immutability and the node's content flag. *>
fn bool graph_content_enabled(bool immutable, bool content_enabled)
{
	TestCtx t;
	t.init(false);
	defer t.free();
	View view = new_view(rect::ZERO);
	defer view.free();
	EnabledCase c = { immutable, content_enabled, false, false, &view };
	t.pass({}, &enabled_graph_ui, &c);
	assert(c.ran, "the node content ran");
	return c.enabled;
}

fn void content_enabled_disables_only_the_node_content() @test
{
	assert(graph_content_enabled(false, true) == true);
	assert(graph_content_enabled(false, false) == false);
	assert(graph_content_enabled(true, true) == false);
	assert(graph_content_enabled(true, false) == false);

	// A static node follows the flag too.
	TestCtx t;
	t.init(false);
	defer t.free();
	EnabledCase c;
	t.pass({}, fn void(Ui* ui, void* user) {
		node::from_id(A).content_enabled(false).show_static(ui, fn FramedResponse(NodeCtx* nc, void* user) {
			return nc.framed(fn void(Ui* ui, SocketLayout* s, void* user) {
				EnabledCase* c = user;
				c.ran = true;
				c.enabled = ui.is_enabled();
			}, user);
		}, user);
	}, &c);
	assert(c.ran && !c.enabled);
}

struct AnimCase
{
	View* view;
	Pos2 min;
}

<* A node with no animation time takes a new position on the pass it moves to it, not on the pass after. *>
fn void zero_animation_time_places_the_node_at_once() @test
{
	TestCtx t;
	t.init(false);
	defer t.free();
	View view = new_view(rect::ZERO);
	defer view.free();
	AnimCase c = { &view, {} };
	foreach (x : (float[]){ 0, 0, 100 })
	{
		view.layout.set(A, { x, 0 });
		t.pass({}, fn void(Ui* ui, void* user) {
			AnimCase* c = user;
			graph::from_id(egui::id::new("graph")).show(c.view, ui, fn void(Ui* ui, Show* show, void* user) {
				show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
					AnimCase* c = user;
					NodeResponse res = node::from_id(A).animation_time(0.0f).show(nctx, ui, &label_x);
					c.min = res.response().rect.min;
				}, user);
			}, user);
		}, &c);
	}
	assert(c.min == (Pos2){ 100, 0 });
}

// node.rs `mod cull`

<* A graph of nodes `A` and `B`, driven one pass at a time. *>
struct CullGraph
{
	TestCtx t;
	View view;
	<* Whether `A` shows with `Node.show_or_cull`, else with `Node.show`. *>
	bool cull;
	bool select_a;
	// The state of the graph observed at the end of a pass.
	bool a_ran;
	Rect a_rect;
	bool has_a_out;
	PosNormal a_out;
	bool a_out_response;
	bool a_removed;
	Id b_content_id;
}

fn void CullGraph.free(&self)
{
	self.view.free();
	self.t.free();
}

fn FramedResponse cull_a_content(NodeCtx* c, void* user)
{
	CullGraph* g = user;
	g.a_ran = true;
	return c.framed(fn void(Ui* ui, SocketLayout* s, void* u) { ui.label("a"); });
}

fn void cull_ui(Ui* ui, void* user)
{
	CullGraph* g = user;
	NodeId[1] selected = { A };
	Graph graph = graph::new(GRAPH).selected_nodes(g.select_a ? selected[..] : (NodeId[]){});
	graph.show(&g.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			CullGraph* g = user;
			g.a_ran = false;
			Node a = node::from_id(A).outputs(1).animation_time(0.0f);
			NodeResponse r = g.cull ? a.show_or_cull(nctx, ui, &cull_a_content, g) : a.show(nctx, ui, &cull_a_content, g);
			g.a_rect = r.response().rect;
			g.a_out_response = @ok(r.sockets().output(0));
			g.a_removed = r.removed();
			node::from_id(B).inputs(1).show(nctx, ui, fn FramedResponse(NodeCtx* c, void* user) {
				return c.framed(fn void(Ui* ui, SocketLayout* s, void* user) {
					CullGraph* g = user;
					g.b_content_id = ui.id;
				}, user);
			}, g);
		}, user).edges(ui, fn void(EdgesCtx* ectx, Ui* ui, void* user) {
			CullGraph* g = user;
			PosNormal? out = ectx.output(ui, A, 0);
			g.has_a_out = @ok(out);
			g.a_out = out ?? (PosNormal){};
		}, user);
	}, g);
}

fn void CullGraph.pass(&self, Event[] events = {}) => (void)self.t.pass(events, &cull_ui, self);

<* Lay out a new graph in view over two passes, since sizes settle after the first. *>
fn void CullGraph.init(&self, bool cull)
{
	*self = {};
	self.t.init();
	self.view = new_view(SCREEN);
	self.view.layout.set(A, { 100, 100 });
	self.view.layout.set(B, { 400, 100 });
	self.cull = cull;
	self.pass();
	self.pass();
}

<* A view in which `A` is out of view and `B` is in view. *>
fn Rect panned() => SCREEN.translate({ 300, 0 });

<* Out of view, `A` skips its content and keeps its recorded size and its sockets. Back in view, its content runs again. *>
fn void out_of_view_node_skips_content() @test
{
	CullGraph g;
	g.init(true);
	defer g.free();
	assert(g.a_ran);
	assert(g.a_out_response);
	Rect in_view_rect = g.a_rect;
	PosNormal in_view_out = g.a_out;
	g.view.scene_rect = panned();
	g.pass();
	assert(!g.a_ran);
	Vec2 size = egui_graph::graph_memory(&g.t.ctx, egui_graph::id(GRAPH)).node_sizes().get(A)!!;
	assert(g.a_rect.min == in_view_rect.min && g.a_rect.max == in_view_rect.min + size);
	assert(g.has_a_out && g.a_out.pos == in_view_out.pos && g.a_out.normal == in_view_out.normal);
	assert(!g.a_out_response);
	g.view.scene_rect = SCREEN;
	g.pass();
	assert(g.a_ran);
	assert(g.a_out_response);
}

<* Out of view, `A` moves its sockets with it. *>
fn void out_of_view_node_moves_its_sockets() @test
{
	CullGraph g;
	g.init(true);
	defer g.free();
	PosNormal in_view_out = g.a_out;
	g.view.scene_rect = panned();
	g.pass();
	Vec2 delta = { 0, 50 };
	*g.view.layout.get_ref(A)!! += delta;
	// The node position follows the layout one pass later.
	g.pass();
	g.pass();
	assert(!g.a_ran);
	assert(g.has_a_out && g.a_out.pos == in_view_out.pos + delta && g.a_out.normal == in_view_out.normal);
}

<* Out of view, a selected `A` is still removed on delete. *>
fn void out_of_view_node_is_removed() @test
{
	CullGraph g;
	g.init(true);
	defer g.free();
	g.view.scene_rect = panned();
	g.select_a = true;
	g.pass();
	g.pass({ event::key(DELETE, true, false, egui::MODIFIERS_NONE) });
	assert(!g.a_ran);
	assert(g.a_removed);
}

<* Culling `A` does not change the egui ids of the nodes after it. *>
fn void culled_node_keeps_later_ids() @test
{
	CullGraph g;
	g.init(true);
	defer g.free();
	Id in_view_b = g.b_content_id;
	g.view.scene_rect = panned();
	g.pass();
	assert(!g.a_ran);
	assert(g.b_content_id == in_view_b);
}

<* With `Node.show`, `A` out of view runs its content and keeps its sockets, but has no socket responses. *>
fn void out_of_view_node_without_cull_runs_content() @test
{
	CullGraph g;
	g.init(false);
	defer g.free();
	PosNormal in_view_out = g.a_out;
	g.view.scene_rect = panned();
	g.pass();
	assert(g.a_ran);
	assert(g.has_a_out && g.a_out.pos == in_view_out.pos);
	assert(!g.a_out_response);
}

// ----------------------------------------------------------------------------
// socket.rs

<* A graph of nodes `A` and `B`, driven one pass at a time. *>
struct SocketGraph
{
	TestCtx t;
	View view;
	bool immutable;
	<* The number of inputs of `B`, or -1 to not show `B`. *>
	sz b_inputs;
	// The graph state observed at the end of a pass (screen positions).
	PosNormal a_out;
	bool has_b_in;
	PosNormal b_in;
	bool has_closest_socket;
	Socket closest_socket;
	bool b_in_hovered;
	bool has_a_edge_event;
	EdgeEvent a_edge_event;
	bool has_b_edge_event;
	EdgeEvent b_edge_event;
	// Scratch of the pass.
	NodeResponse a_res;
	bool has_b_res;
	NodeResponse b_res;
}

const Socket B_IN = { 1, INPUT, 0 };
<* The distance of a point from a socket along its normal, within the drawn socket. *>
const float NEAR = 2.0f;

fn NodeResponse show_node(NodesCtx* nctx, Ui* ui, NodeId id, sz inputs, sz outputs)
	=> node::from_id(id).inputs(inputs).outputs(outputs).show(nctx, ui, &label_x);

fn void socket_ui(Ui* ui, void* user)
{
	SocketGraph* g = user;
	graph::new(GRAPH).immutable(g.immutable).show(&g.view, ui, fn void(Ui* ui, Show* show, void* user) {
		SocketGraph* g = user;
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			SocketGraph* g = user;
			g.a_res = show_node(nctx, ui, A, 0, 1);
			g.has_b_res = g.b_inputs >= 0;
			if (g.has_b_res) g.b_res = show_node(nctx, ui, B, g.b_inputs, 0);
		}, g).edges(ui, fn void(EdgesCtx* ectx, Ui* ui, void* user) {
			SocketGraph* g = user;
			TSTransform ts = to_screen(ui);
			PosNormal a_out = ectx.output(ui, A, 0)!!;
			g.a_out = { ts * a_out.pos, a_out.normal };
			PosNormal? b_in = ectx.input(ui, B, 0);
			g.has_b_in = @ok(b_in);
			if (try b_in) g.b_in = { ts * b_in.pos, b_in.normal };
		}, g);
		GraphTempMemory* gmem = egui_graph::graph_memory(ui.ctx, egui_graph::id(GRAPH));
		g.has_closest_socket = gmem.has_closest_socket;
		g.closest_socket = gmem.closest_socket;
		g.b_in_hovered = false;
		if (g.has_b_res)
		{
			if (try r = g.b_res.sockets().input(0)) g.b_in_hovered = r.hovered();
		}
		g.has_a_edge_event = g.a_res.has_edge_event;
		g.a_edge_event = g.a_res.edge_event_;
		g.has_b_edge_event = g.has_b_res && g.b_res.has_edge_event;
		g.b_edge_event = g.b_res.edge_event_;
	}, g);
}

fn void SocketGraph.pass(&self, Event[] events = {}) => (void)self.t.pass(events, &socket_ui, self);

<* Move the pointer to `pos`, then run a second pass, since pointer coverage of node frames takes effect on the next pass. *>
fn void SocketGraph.hover(&self, Pos2 pos)
{
	self.pass({ moved(pos) });
	self.pass();
}

<* Lay out a new graph over two passes, since sizes settle after the first. *>
fn void SocketGraph.init(&self, bool immutable)
{
	*self = {};
	self.t.init();
	self.view = new_view(SCREEN);
	self.view.layout.set(A, { 100, 100 });
	self.view.layout.set(B, { 400, 100 });
	self.immutable = immutable;
	self.b_inputs = 1;
	self.pass();
	self.pass();
}

fn void SocketGraph.free(&self)
{
	self.view.free();
	self.t.free();
}

<* A point just outside the node frame, on the socket. *>
fn Pos2 off_frame(PosNormal s) => s.pos + s.normal * NEAR;
<* A point just inside the node frame, near the socket. *>
fn Pos2 on_frame(PosNormal s) => s.pos - s.normal * NEAR;

<* Off the frame, a press starts an edge, so the socket is detected. Its response is hovered, for tooltips. *>
fn void hover_off_frame_detects_socket() @test
{
	SocketGraph g;
	g.init(false);
	defer g.free();
	assert(g.has_b_in);
	g.hover(off_frame(g.b_in));
	assert(g.has_closest_socket && g.closest_socket == B_IN);
	assert(g.b_in_hovered);
}

<* On the frame, a press drags the node, so the socket is not detected. Its response is not hovered. *>
fn void hover_on_frame_skips_socket() @test
{
	SocketGraph g;
	g.init(false);
	defer g.free();
	g.hover(on_frame(g.b_in));
	assert(!g.has_closest_socket);
	assert(!g.b_in_hovered);
}

<* An immutable graph cannot start an edge, so no socket is detected. *>
fn void immutable_hover_skips_socket() @test
{
	SocketGraph g;
	g.init(true);
	defer g.free();
	g.hover(off_frame(g.b_in));
	assert(!g.has_closest_socket);
}

<* A press on a socket starts an edge. While the edge is in progress, a socket is detected from inside its node frame, and a release there ends the edge on it. *>
fn void edge_drag_detects_socket_on_frame() @test
{
	SocketGraph g;
	g.init(false);
	defer g.free();
	Pos2 start = off_frame(g.a_out);
	Pos2 end = on_frame(g.b_in);
	g.hover(start);
	g.pass({ primary(start, true) });
	assert(g.has_a_edge_event && g.a_edge_event == (EdgeEvent){ STARTED, OUTPUT, 0 });
	g.hover(end);
	assert(g.has_closest_socket && g.closest_socket == B_IN);
	g.pass({ primary(end, false) });
	assert(g.has_b_edge_event && g.b_edge_event == (EdgeEvent){ ENDED, INPUT, 0 });
}

<* A node that no longer has sockets keeps none for edges or detection. *>
fn void socketless_node_keeps_no_sockets() @test
{
	SocketGraph g;
	g.init(false);
	defer g.free();
	PosNormal old_b_in = g.b_in;
	g.b_inputs = 0;
	g.hover(off_frame(old_b_in));
	assert(!g.has_b_in);
	assert(!g.has_closest_socket);
}

<* A node that is no longer shown keeps no sockets in graph memory. *>
fn void removed_node_keeps_no_sockets() @test
{
	SocketGraph g;
	g.init(false);
	defer g.free();
	g.b_inputs = -1;
	g.pass();
	bool has_b = egui_graph::graph_memory(&g.t.ctx, egui_graph::id(GRAPH)).node_sockets().has_key(B);
	assert(!has_b);
}

// ----------------------------------------------------------------------------
// edge.rs

struct EdgeCase
{
	View view;
	bool selected;
	bool painted;
	bool hovered;
	Pos2 closest_point;
}

fn void edge_ui(Ui* ui, void* user)
{
	EdgeCase* c = user;
	graph::new(GRAPH).show(&c.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			show_node(nctx, ui, A, 0, 1);
			show_node(nctx, ui, B, 1, 0);
		}).edges(ui, fn void(EdgesCtx* ectx, Ui* ui, void* user) {
			EdgeCase* c = user;
			c.painted = false;
			// Points 1 apart, so the closest point is within 1 of the true one whatever the edge's shape.
			Edge edge = edge::new(A, 0, B, 0, &c.selected).distance_per_point(1.0f);
			EdgeResponse response = edge.show_with(ectx, ui, fn void(Ui* ui, EdgePaintCtx* cx, void* user) {
				EdgeCase* c = user;
				c.painted = true;
			}, c);
			c.hovered = response.response.hovered();
			c.closest_point = response.closest_point();
		}, user);
	}, c);
}

<* Show `A`, `B` and an edge from `A` to `B` over a few passes, with the view at `scene_rect` and the pointer at `pointer`. *>
fn EdgeCase show_edge(Rect scene_rect, Pos2 pointer)
{
	TestCtx t;
	t.init();
	defer t.free();
	EdgeCase c = { .view = new_view(scene_rect) };
	c.view.layout.set(A, { 100, 100 });
	c.view.layout.set(B, { 400, 100 });
	for (int i = 0; i < 3; i++) t.pass({ moved(pointer) }, &edge_ui, &c);
	c.view.free();
	return c;
}

<*
 The cross offset of a lone socket from the top of its node: the socket padding.

 Rust's test takes half the height of a one-label node (`node_height() / 2`), which equals the padding with Rust's
 font metrics; the label of the C3 egui is 2 points shorter, so the port uses the padding the socket really sits at.
*>
fn float lone_socket_offset()
{
	Style style = egui::style::default_();
	return egui_graph::socket_padding(&style);
}

<* A point on the straight edge between the output of `A` and the input of `B`, clear of both nodes. *>
fn Pos2 on_edge() => { 300, 100 + lone_socket_offset() };

<* An edge in view paints, and the pointer on it hovers it. *>
fn void edge_in_view_paints_and_hovers() @test
{
	EdgeCase p = show_edge(SCREEN, on_edge());
	assert(p.painted);
	assert(p.hovered);
	assert(p.closest_point.distance(on_edge()) < 1.0f);
}

<* An edge in view with the pointer away from it paints, but is not hovered. *>
fn void edge_away_from_pointer_is_not_hovered() @test
{
	EdgeCase p = show_edge(SCREEN, { 300, 400 });
	assert(p.painted);
	assert(!p.hovered);
}

<* An edge out of view does not paint. Its closest point to the pointer is still found on demand: the input of `B`, as the pointer is beyond it. *>
fn void edge_out_of_view_does_not_paint() @test
{
	Rect away = SCREEN.translate({ 2000, 2000 });
	EdgeCase p = show_edge(away, SCREEN.center());
	assert(!p.painted);
	assert(!p.hovered);
	Pos2 b_in = { 400, on_edge().y };
	assert(p.closest_point.distance(b_in) < 1.0f);
}

<* An output socket at `from` facing down and an input socket at `to` facing up, as in a top-down graph. *>
fn PosNormal[2] edge_sockets(Pos2 from, Pos2 to) => { { from, { 0, 1 } }, { to, { 0, -1 } } };

fn EdgeShape[4] shapes() => { edge_shape::DEFAULT, edge_shape::bezier_with(0.5f, 30.0f), edge_shape::flow(0.5f), edge_shape::step() };

fn void every_shape_is_straight_between_aligned_sockets() @test
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, { 0, 120 });
	foreach (shape : shapes())
	{
		egui_graph::Path path = shape.path(s[0], {}, s[1]);
		foreach (p : path.flatten(2.0f)) assert(math::abs(p.x) < 1e-3f, "%s", shape.kind);
	}
}

fn void zero_curvature_is_straight() @test
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, { 100, 50 });
	foreach (shape : (EdgeShape[]){ edge_shape::bezier(0.0f), edge_shape::flow(0.0f) })
	{
		egui_graph::Path path = shape.path(s[0], {}, s[1]);
		foreach (p : path.flatten(2.0f)) assert(math::abs(p.y - p.x / 2.0f) < 1e-3f);
	}
}

fn void bezier_max_handle_limits_the_handles() @test
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, { 400, 20 });
	Cubic open = edge_shape::bezier_with(0.5f, float::inf).path(s[0], {}, s[1]).segments()[0];
	Cubic def = edge_shape::DEFAULT.path(s[0], {}, s[1]).segments()[0];
	Cubic capped = edge_shape::bezier_with(0.5f, 30.0f).path(s[0], {}, s[1]).segments()[0];
	// A quarter of the distance between the sockets.
	assert(math::abs(open.ctrl1.y - math::sqrt(400.0f * 400.0f + 20.0f * 20.0f) * 0.25f) < 1e-3f);
	assert(def.ctrl1 == (Pos2){ 0, edge_shape::DEFAULT_MAX_HANDLE });
	assert(capped.ctrl1 == (Pos2){ 0, 30 });
	assert(capped.ctrl2 == (Pos2){ 400, -10 });
}

fn float flow_handle(Pos2 to)
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, to);
	return edge_shape::flow(0.5f).path(s[0], {}, s[1]).segments()[0].ctrl1.y;
}

fn void flow_handles_follow_the_run_along_the_flow() @test
{
	// Half the run down, however far the run across.
	assert(flow_handle({ 0, 100 }) == 50.0f);
	assert(flow_handle({ 600, 100 }) == 50.0f);
	// A near-level edge bends as if it ran `min_span` down.
	assert(flow_handle({ 400, 10 }) == 12.0f);
	// An edge that runs back loops out by `min_span` plus its run back.
	assert(flow_handle({ 40, -60 }) == 42.0f);
}

fn void step_turns_across_at_the_midpoint() @test
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, { 100, 100 });
	egui_graph::Path path = edge_shape::step().path(s[0], {}, s[1]);
	Cubic[] segments = path.segments();
	assert(segments[0].from == s[0].pos);
	assert(segments[^1].to == s[1].pos);
	foreach (p : path.flatten(1.0f))
	{
		assert(p.x >= -1e-3f && p.x <= 100.0f + 1e-3f);
		assert(p.y >= -1e-3f && p.y <= 100.0f + 1e-3f);
	}
	Pos2 mid = { 50, 50 };
	assert(path.closest_point(1.0f, mid).distance(mid) < 0.5f);
}

fn void step_goes_around_an_input_behind_its_output() @test
{
	PosNormal[2] s = edge_sockets({ 0, 0 }, { 20, -80 });
	egui_graph::Path path = edge_shape::step().path(s[0], {}, s[1]);
	Pos2[] pts = path.flatten(1.0f);
	// It leaves down, comes in from above, and ends on the input.
	bool down = false;
	bool up = false;
	foreach (p : pts)
	{
		if (p.y >= 19.0f) down = true;
		if (p.y <= -99.0f) up = true;
	}
	assert(down && up);
	assert(pts[^1] == s[1].pos);
}

// ----------------------------------------------------------------------------
// lib.rs `mod selection_area`

struct SelectionCase
{
	View view;
	bool window;
}

fn void selection_ui(Ui* ui, void* user)
{
	SelectionCase* c = user;
	graph::new("graph").show(&c.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			show_node(nctx, ui, A, 1, 1);
			show_node(nctx, ui, B, 1, 1);
		});
	});
	if (c.window)
	{
		window::new("window").fixed_pos({ 200, 150 }).show(ui.ctx, fn void(Ui* ui, void* user) { ui.label("window"); });
	}
}

<* Drag a selection area over two nodes, and return the shapes of the last pass (tmem). With `window`, a window floats above the graph. *>
fn ClippedShape[] drag_selection(bool window, Color32* fill)
{
	TestCtx t;
	t.init();
	defer t.free();
	SelectionCase c = { new_view(SCREEN), window };
	defer c.view.free();
	c.view.layout.set(A, { 100, 100 });
	c.view.layout.set(B, { 300, 100 });
	Pos2 start = { 50, 50 };
	Pos2 end = { 500, 300 };
	t.pass({ moved(start) }, &selection_ui, &c);
	t.pass({}, &selection_ui, &c);
	t.pass({ primary(start, true) }, &selection_ui, &c);
	FullOutput out = t.pass({ moved(end) }, &selection_ui, &c);
	*fill = t.ctx.global_style().visuals.weak_text_color().linear_multiply(0.125f);
	ClippedShape[] shapes = mem::temp_array(ClippedShape, out.shapes.len());
	foreach (i, s : out.shapes) shapes[i] = s;
	return shapes;
}

<* The index of the selection area among the shapes, or -1. *>
fn sz selection_ix(ClippedShape[] shapes, Color32 fill)
{
	foreach (i, s : shapes)
	{
		if (s.shape.kind == RECT && s.shape.rect.fill == fill) return i;
	}
	return -1;
}

<* The selection area paints after the node frames, content and sockets. *>
fn void paints_above_nodes() @test
{
	Color32 fill;
	ClippedShape[] shapes = drag_selection(false, &fill);
	assert(selection_ix(shapes, fill) == shapes.len - 1);
}

<* A window above the graph paints after the selection area. *>
fn void paints_below_windows() @test
{
	Color32 fill;
	ClippedShape[] shapes = drag_selection(true, &fill);
	sz ix = selection_ix(shapes, fill);
	assert(ix >= 0, "the selection area is painted");
	bool found = false;
	foreach (s : shapes[ix + 1..])
	{
		if (s.shape.kind == TEXT && s.shape.text.galley.text() == "window") found = true;
	}
	assert(found);
}

// ----------------------------------------------------------------------------
// lib.rs `mod auto_pan` and `mod nodes_moved`

<* A graph of the node `A`, driven one pass at a time. *>
struct PanGraph
{
	TestCtx t;
	View view;
	// The graph state observed at the end of a pass.
	Rect scene_rect;
	<* The graph-space position of `A`. *>
	Pos2 a_pos;
	<* A screen-space point on the frame of `A`, clear of its content. *>
	Pos2 a_grip;
	<* The graph-space pointer position. *>
	bool has_ptr;
	Pos2 ptr;
	bool nodes_moved;
}

fn void pan_ui(Ui* ui, void* user)
{
	PanGraph* g = user;
	GraphResponse resp = graph::new(GRAPH).no_snap().show(&g.view, ui, fn void(Ui* ui, Show* show, void* user) {
		PanGraph* g = user;
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			PanGraph* g = user;
			NodeResponse a = node::from_id(A).show(nctx, ui, &label_x);
			TSTransform ts = to_screen(ui);
			Pos2? ptr = ui.input().pointer.latest_pos();
			g.has_ptr = @ok(ptr);
			if (try ptr) g.ptr = ts.inverse() * ptr;
			Pos2 grip = a.response().rect.min + vec2::splat(2.0f);
			g.a_grip = ts * grip;
		}, g);
	}, g);
	g.nodes_moved = resp.nodes_moved;
}

fn void PanGraph.pass(&self, Event[] events = {})
{
	self.t.pass(events, &pan_ui, self);
	self.scene_rect = self.view.scene_rect;
	self.a_pos = self.view.layout.get(A)!!;
}

<* Lay out a new graph with `A` at `a_pos`, over two passes, since sizes settle after the first. *>
fn void PanGraph.init(&self, Pos2 a_pos)
{
	*self = {};
	self.t.init();
	self.view = new_view(SCREEN);
	self.view.layout.set(A, a_pos);
	self.pass();
	self.pass();
}

fn void PanGraph.free(&self)
{
	self.view.free();
	self.t.free();
}

fn Vec2 velocity(Pos2 ptr) => egui_graph::auto_pan_velocity(auto_pan::DEFAULT, SCREEN, ptr);

<* A node dragged to the right edge pans the view right, and the node stays under the pointer in graph space. *>
fn void node_drag_near_edge_pans_view() @test
{
	PanGraph g;
	g.init({ 400, 300 });
	defer g.free();
	Pos2 start = g.a_grip;
	g.pass({ moved(start) });
	g.pass({ primary(start, true) });
	// Hold the pointer 4 pixels inside the right edge.
	Pos2 near_edge = { SCREEN.max.x - 4, start.y };
	g.pass({ moved(near_edge) });
	assert(g.has_ptr, "the pointer is over the graph");
	Vec2 offset = g.a_pos - g.ptr;
	float step = velocity(near_edge).x * DT;
	assert(step > 0.0f);
	Rect prev = g.scene_rect;
	for (int i = 0; i < 5; i++)
	{
		g.pass();
		Vec2 pan = g.scene_rect.min - prev.min;
		assert((pan - (Vec2){ step, 0 }).length() < 1e-2f, "pan %s", pan);
		assert(((g.a_pos - g.ptr) - offset).length() < 1e-2f);
		prev = g.scene_rect;
	}
}

<* A press on a node near the edge that does not move is a possible click, so the view does not pan. *>
fn void press_without_drag_does_not_pan() @test
{
	PanGraph g;
	g.init({ 780, 300 });
	defer g.free();
	Pos2 start = g.a_grip;
	assert(velocity(start).x > 0.0f, "the node is within the margin");
	g.pass({ moved(start) });
	g.pass({ primary(start, true) });
	Rect pressed = g.scene_rect;
	for (int i = 0; i < 5; i++)
	{
		g.pass();
		assert(g.scene_rect.min == pressed.min && g.scene_rect.max == pressed.max);
	}
}

<* A nudge smaller than egui's drag threshold still moves the node, so it counts as a move, on the release frame only. *>
fn void a_small_nudge_is_a_move() @test
{
	PanGraph g;
	g.init({ 400, 300 });
	defer g.free();
	Pos2 start = g.a_grip;
	Pos2 a_start = g.a_pos;
	g.pass({ moved(start) });
	g.pass({ primary(start, true) });
	assert(!g.nodes_moved);
	Pos2 nudged = start + (Vec2){ 3, 0 };
	g.pass({ moved(nudged) });
	assert(!g.nodes_moved);
	assert(g.a_pos == a_start + (Vec2){ 3, 0 });
	g.pass({ primary(nudged, false) });
	assert(g.nodes_moved);
	g.pass();
	assert(!g.nodes_moved);
}

fn void a_press_in_place_is_not_a_move() @test
{
	PanGraph g;
	g.init({ 400, 300 });
	defer g.free();
	Pos2 start = g.a_grip;
	g.pass({ moved(start) });
	g.pass({ primary(start, true) });
	g.pass({ primary(start, false) });
	assert(!g.nodes_moved);
}

fn void a_drag_back_to_the_start_is_not_a_move() @test
{
	PanGraph g;
	g.init({ 400, 300 });
	defer g.free();
	Pos2 start = g.a_grip;
	Pos2 a_start = g.a_pos;
	g.pass({ moved(start) });
	g.pass({ primary(start, true) });
	g.pass({ moved(start + (Vec2){ 40, 20 }) });
	g.pass({ moved(start) });
	g.pass({ primary(start, false) });
	assert(g.a_pos == a_start);
	assert(!g.nodes_moved);
}
