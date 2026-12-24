<*
 The gallery's "Node graph" page: a small egui_graph editor (modelled on examples/graph_vulkan): several node
 kinds with widgets, sockets, edges, selection, deletion and an automatic layout. Each node's frame matches
 `frame.graph-node` (with `:hover` and `:selected`) and its header `frame.node-header` plus a class per kind
 (`.k-source`, `.k-math`, `.k-color`, `.k-output`, `.k-note`), so the theme colours them.
*>
module widget_gallery::graph_page;
import egui, emath, epaint, ecolor, egui_graph, std::collections::list, std::math @norecurse;

<* The most nodes of the Node graph page. *>
const sz GRAPH_NODES = 6;
<* The corner radius of a node without a theme: its header's top corners follow it. *>
const char GRAPH_NODE_RADIUS = 8;
<* Where the automatic layout puts its top left corner, in graph units. *>
const Vec2 GRAPH_LAYOUT_OFFSET = { 40, 40 };
<* The least height of the graph region (it fills the rest of the page). *>
const float GRAPH_MIN_HEIGHT = 260.0f;

<* What a node of the page shows. *>
enum GraphNodeKind : char
{
	SOURCE,
	MATH,
	COLOR,
	OUTPUT,
	NOTE,
}

<* The style class of each kind's header. *>
const String[*] GRAPH_KIND_CLASSES = { "k-source", "k-math", "k-color", "k-output", "k-note" };
<* The name of each kind, shown in its header. *>
const String[*] GRAPH_KIND_NAMES = { "Source", "Math", "Color", "Output", "Note" };

<* A node of the page's graph. *>
struct GraphNode
{
	bool alive;
	String name;            // static
	GraphNodeKind kind;
	sz min_inputs;          // the fewest sockets a side, so that every node can be wired
	sz min_outputs;
	float value;
	int op;                 // MATH: 0 add, 1 multiply
	Color32 color;
}

<* An edge from output `output` of node `a` to input `input` of node `b`. *>
struct GraphEdge
{
	sz a;
	sz output;
	sz b;
	sz input;
	bool selected;
}

<* The state of the Node graph page. *>
struct GraphPage
{
	Allocator allocator;
	egui_graph::View view;
	GraphNode[GRAPH_NODES] nodes;
	List{GraphEdge} edges;
	DString note;
	bool[GRAPH_NODES] selected;
	// The edge being created: the node, socket kind and index it started from.
	bool has_pending;
	sz pending_node;
	SocketKind pending_kind;
	sz pending_ix;
	egui::Direction flow;
	EdgeShape edge_shape;
	int layout_frames;      // lay the graph out over this many more frames (the first frames measure the nodes)
	bool dot_grid;
	bool immutable;
	int edges_created;
	// The last frame's positions on screen (the graph's Scene transform applied), for tests: each node's rect and
	// a point just off its first input / output socket (where a drag starts an edge).
	Rect[GRAPH_NODES] node_rects;
	Pos2[GRAPH_NODES] input_pos;
	Pos2[GRAPH_NODES] output_pos;
}

<* The id of the page's graph widget. *>
fn Id gallery_graph_id() => egui_graph::id("Gallery Graph");

<* Set up the demo graph, allocated with `allocator`. *>
fn void GraphPage.init(&self, Allocator allocator)
{
	*self = {
		.allocator = allocator,
		.flow = LEFT_TO_RIGHT,
		.edge_shape = edge_shape::DEFAULT,
		.layout_frames = 3,
		.dot_grid = true,
	};
	self.view.init(allocator);
	self.edges.init(allocator);
	self.note.init(allocator);
	self.note.append("Drag from a socket to a socket of the other kind to wire them.");
	self.reset();
}

<* The demo nodes and edges (and a fresh layout). *>
fn void GraphPage.reset(&self)
{
	self.nodes = {
		{ .alive = true, .name = "Time", .kind = SOURCE, .min_outputs = 1, .value = 1.5f },
		{ .alive = true, .name = "Noise", .kind = SOURCE, .min_outputs = 1, .value = 0.4f },
		{ .alive = true, .name = "Mix", .kind = MATH, .min_inputs = 2, .min_outputs = 1, .value = 0.5f },
		{ .alive = true, .name = "Tint", .kind = COLOR, .min_inputs = 1, .min_outputs = 1, .color = color32::from_rgb(240, 120, 60) },
		{ .alive = true, .name = "Out", .kind = OUTPUT, .min_inputs = 2 },
		{ .alive = true, .name = "Note", .kind = NOTE, .min_inputs = 1 },
	};
	self.edges.clear();
	GraphEdge[*] edges = { { 0, 0, 2, 0, false }, { 1, 0, 2, 1, false }, { 2, 0, 3, 0, false }, { 3, 0, 4, 0, false }, { 2, 0, 4, 1, false } };
	foreach (e : edges) self.edges.push(e);
	self.selected = {};
	self.has_pending = false;
	self.layout_frames = 3;
}

<* Free the page's state. *>
fn void GraphPage.free(&self)
{
	self.view.free();
	self.edges.free();
	self.note.free();
}

<* The number of input / output sockets of node `n`: one per socket index used by its edges, and at least its minimum. *>
fn sz[2] GraphPage.socket_counts(&self, sz n)
{
	sz[2] counts = { self.nodes[n].min_inputs, self.nodes[n].min_outputs };
	foreach (e : self.edges)
	{
		if (e.b == n) counts[0] = max(counts[0], e.input + 1);
		if (e.a == n) counts[1] = max(counts[1], e.output + 1);
	}
	return counts;
}

<* The value flowing out of node `n` (sources and math), following the edges into it. *>
fn float GraphPage.eval(&self, sz n, int depth = 0)
{
	if (depth > (int)GRAPH_NODES || !self.nodes[n].alive) return 0;
	GraphNode* node = &self.nodes[n];
	float[2] in;
	foreach (e : self.edges)
	{
		if (e.b == n && e.input < 2) in[e.input] = self.eval(e.a, depth + 1);
	}
	switch (node.kind)
	{
		case SOURCE: return node.value;
		case MATH: return node.op == 0 ? (in[0] + in[1]) * node.value : in[0] * in[1] * node.value;
		default: return in[0] + in[1];
	}
}

<* Lay the graph out once, from the node sizes of the last frame. *>
fn void GraphPage.layout(&self, Context* ctx)
{
	@pool()
	{
		float padding = egui_graph::socket_padding(ctx.global_style());
		NodeSizes* sizes = egui_graph::graph_memory(ctx, gallery_graph_id()).node_sizes();
		List{LayoutEntry} nodes;
		nodes.init(tmem);
		for (sz n = 0; n < GRAPH_NODES; n++)
		{
			if (!self.nodes[n].alive) continue;
			NodeId id = node_id::from_u64((ulong)n);
			Vec2 size = sizes.get(id) ?? (Vec2){ 180, 60 };
			sz[2] counts = self.socket_counts(n);
			nodes.push({ id, layout_node::new(size).socket_padding(padding).inputs(counts[0]).outputs(counts[1]).flow(self.flow) });
		}
		List{EdgeKey} edges;
		edges.init(tmem);
		foreach (e : self.edges)
		{
			if (!self.nodes[e.a].alive || !self.nodes[e.b].alive) continue;
			edges.push(egui_graph::edge_key(node_id::from_u64((ulong)e.a), e.output, node_id::from_u64((ulong)e.b), e.input));
		}
		egui_graph::Layout layout = egui_graph::layout(tmem, nodes.array_view(), edges.array_view(), layout_params::new(self.flow));
		self.view.layout.clear();
		foreach (id : layout.keys(tmem)) self.view.layout.set(id, layout.get(id)!! + GRAPH_LAYOUT_OFFSET);
	};
}

<* The Node graph page. *>
fn void GraphPage.ui(&self, Ui* ui)
{
	if (self.layout_frames > 0)
	{
		self.layout(ui.ctx);
		self.layout_frames--;
	}
	ui.@with_class("hint"; Ui* h) {
		h.label("Drag a node by its frame; drag from a socket to a socket of the other kind to wire them. Click to select (ctrl+click to add), drag a rectangle over the background, Delete removes the selection. Scroll to pan, ctrl+scroll to zoom.");
	};
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		GraphPage* p = user;
		if (ui.button("Auto layout").clicked()) p.layout_frames = 1;
		if (ui.button("Reset").clicked()) p.reset();
		ui.separator();
		ui.label("Flow:");
		if (ui.radio_value(&p.flow, egui::Direction.LEFT_TO_RIGHT, "Right").changed()) p.layout_frames = 2;
		if (ui.radio_value(&p.flow, egui::Direction.TOP_DOWN, "Down").changed()) p.layout_frames = 2;
		ui.separator();
		bool bezier = p.edge_shape.kind == BEZIER;
		bool step = p.edge_shape.kind == STEP;
		if (ui.selectable_label(bezier, "Bezier").clicked()) p.edge_shape = edge_shape::DEFAULT;
		if (ui.selectable_label(step, "Step").clicked()) p.edge_shape = edge_shape::step();
		ui.separator();
		ui.checkbox(&p.dot_grid, "Dot grid");
		ui.checkbox(&p.immutable, "Immutable");
		ui.weak(ui.ctx.format("%d edges", p.edges.len()));
	}, self);
	float height = math::max(ui.available_height(), GRAPH_MIN_HEIGHT);
	ui.allocate_ui({ ui.available_width(), height }, fn (Ui* ui, void* user) {
		((GraphPage*)user).graph(ui);
	}, self);
}

<* The graph widget. *>
fn void GraphPage.graph(&self, Ui* ui)
{
	Graph graph = graph::from_id(gallery_graph_id()).dot_grid(self.dot_grid).immutable(self.immutable).snap(ROUND);
	GraphResponse response = graph.show(&self.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			((GraphPage*)user).show_nodes(nctx, ui);
		}, user).edges(ui, fn void(EdgesCtx* ectx, Ui* ui, void* user) {
			((GraphPage*)user).show_edges(ectx, ui);
		}, user);
	}, self);
	if (response.has_selection_changed)
	{
		self.selected = {};
		foreach (id : response.selection_changed)
		{
			if ((ulong)id < GRAPH_NODES) self.selected[(sz)id] = true;
		}
	}
}

<* What the content closure of a node needs. *>
struct GraphNodeCall @private
{
	GraphPage* page;
	sz n;
	SocketLayout* sockets;
	char radius;            // the node frame's top corner radius (the header follows it)
}

<*
 A node: a coloured header with its name across the top, then its widgets. The frame is the theme's
 `frame.graph-node` (egui_graph's default frame without a theme); it has no padding so the header can span it
 edge to edge, and the body gets the padding instead.
*>
fn FramedResponse graph_node_content(NodeCtx* nctx, void* user) @private
{
	GraphNodeCall* call = user;
	egui::Frame frame = egui_graph::default_frame(nctx.style(), nctx.interaction());
	frame.inner_margin_ = {};
	frame.corner_radius_ = corner_radius::same(GRAPH_NODE_RADIUS);
	// The styling framework (nothing without a stylesheet): the node frame as `frame.graph-node`.
	NodeInteraction interaction = nctx.interaction();
	WidgetVisuals wv = { .bg_fill = frame.fill_, .weak_bg_fill = frame.fill_, .bg_stroke = frame.stroke_, .corner_radius = frame.corner_radius_ };
	StyleStates states = { .hovered = interaction.hovered, .selected = interaction.selected || interaction.in_selection_rect };
	ClassName[1] classes = { "graph-node" };
	if (WidgetLook* look = nctx.ui.style_look(FRAME, nctx.ui.id.with("graph-node"), &wv, classes[..], states))
	{
		if (!look.props.is_empty())
		{
			frame.fill_ = wv.bg_fill;
			frame.stroke_ = wv.bg_stroke;
			frame.corner_radius_ = wv.corner_radius;
		}
	}
	call.radius = frame.corner_radius_.nw;
	return nctx.framed_with(frame, fn void(Ui* ui, SocketLayout* sockets, void* user) {
		GraphNodeCall* call = user;
		call.sockets = sockets;
		GraphNode* node = &call.page.nodes[call.n];
		// The header's background goes under its text, but its width is only known once the body is laid out:
		// reserve its place in the paint order now and fill it in at the end.
		sz header_bg = ui.painter.add_placeholder();
		InnerResponse header = frame::new().inner_margin(margin::symmetric(10, 5)).show(ui, fn void(Ui* ui, void* user) {
			GraphNode* node = user;
			ui.@with_class("node-header"; Ui* h) {
				h.style_mut().wrap_mode = EXTEND;
				h.style_mut().has_wrap_mode = true;
				h.label(h.ctx.format("%s  ·  %s", node.name, GRAPH_KIND_NAMES[node.kind.ordinal]));
			};
		}, node);
		frame::new().inner_margin(margin::same(8)).show(ui, &graph_node_body, call);
		graph_node_header(ui, header_bg, header.response, node.kind, call.radius);
	}, call);
}

<* Paint the header of a node into its reserved slot `bg`, across the node's full width. *>
fn void graph_node_header(Ui* ui, sz bg, Response header, GraphNodeKind kind, char radius) @private
{
	Rect node = ui.min_rect();
	// Inset by the node frame's stroke, so the selection outline stays visible over the header.
	float inset = ui.style.visuals.selection.stroke.width;
	Rect rect = { node.min + (Vec2){ inset, inset }, { node.max.x - inset, header.rect.max.y } };
	char r = radius > (char)inset ? radius - (char)inset : 0;
	WidgetVisuals visuals = { .bg_fill = ui.style.visuals.widgets.inactive.bg_fill, .corner_radius = { r, r, 0, 0 } };
	visuals.weak_bg_fill = visuals.bg_fill;
	ClassName[2] classes = { "node-header", GRAPH_KIND_CLASSES[kind.ordinal] };
	WidgetLook* look = ui.style_widget(FRAME, &header, &visuals, classes[..]);
	ui.painter.set(bg, look && look.is_rich()
		? look.to_shape(rect, ui.ctx, ui.frame_mem())
		: shape::rect_filled(rect, visuals.corner_radius, visuals.bg_fill));
}

<* The widgets of a node, below its header. *>
fn void graph_node_body(Ui* ui, void* user) @private
{
	GraphNodeCall* call = user;
	GraphPage* page = call.page;
	GraphNode* node = &page.nodes[call.n];
	switch (node.kind)
	{
		case SOURCE:
			ui.add(&&drag_value::new(&node.value).speed(0.01).range(0.0, 10.0).prefix("value: "));
		case MATH:
			ui.horizontal(fn (Ui* ui, void* user) {
				GraphNode* node = user;
				ui.radio_value(&node.op, 0, "a + b");
				ui.radio_value(&node.op, 1, "a × b");
			}, node);
			ui.add(&&slider::new(&node.value, 0.0f, 2.0f).text("gain"));
		case COLOR:
			ui.horizontal(fn (Ui* ui, void* user) {
				GraphNode* node = user;
				ui.label("tint");
				ui.color_edit_button_srgba(&node.color);
			}, node);
		case OUTPUT:
			float v = page.eval(call.n);
			ui.label(ui.ctx.format("result: %.3f", v));
			ui.add(&&progress_bar::new(v / 10.0f).desired_width(140));
		case NOTE:
			ui.add(&&text_edit::multiline(&page.note).desired_width(170.0f).desired_rows(3));
	}
}

<* The nodes. *>
fn void GraphPage.show_nodes(&self, NodesCtx* nctx, Ui* ui)
{
	// The nodes are laid out in the Scene's coordinates; tests click on screen.
	TSTransform to_screen = ui.ctx.layer_transform_to_global(ui.layer_id()) ?? emath::TS_IDENTITY;
	for (sz n = 0; n < GRAPH_NODES; n++)
	{
		if (!self.nodes[n].alive) continue;
		sz[2] counts = self.socket_counts(n);
		GraphNodeCall call = { self, n, null, GRAPH_NODE_RADIUS };
		NodeResponse response = egui_graph::node::from_id(node_id::from_u64((ulong)n))
			.inputs(counts[0])
			.outputs(counts[1])
			.flow(self.flow)
			.show_or_cull(nctx, ui, &graph_node_content, &call);
		self.node_rects[n] = to_screen.mul_rect(response.response().rect);
		foreach (r : response.sockets().inputs()) r.response.on_hover_text(string::tformat("Input %d", r.index));
		foreach (r : response.sockets().outputs()) r.response.on_hover_text(string::tformat("Output %d", r.index));

		if (try ev = response.edge_event())
		{
			switch (ev.event)
			{
				case STARTED:
					self.has_pending = true;
					self.pending_node = n;
					self.pending_kind = ev.kind;
					self.pending_ix = ev.index;
				case ENDED:
					// Create the edge, unless it already exists.
					if (self.has_pending && self.pending_kind != ev.kind)
					{
						GraphEdge edge = ev.kind == INPUT
							? { self.pending_node, self.pending_ix, n, ev.index, false }
							: { n, ev.index, self.pending_node, self.pending_ix, false };
						bool exists = false;
						foreach (e : self.edges)
						{
							if (e.a == edge.a && e.output == edge.output && e.b == edge.b && e.input == edge.input) exists = true;
						}
						if (!exists)
						{
							self.edges.push(edge);
							self.edges_created++;
						}
					}
					self.has_pending = false;
				case CANCELLED:
					self.has_pending = false;
			}
		}
		// Delete pressed while selected: remove the node and its edges.
		if (response.removed())
		{
			self.nodes[n].alive = false;
			self.selected[n] = false;
			for (sz i = self.edges.len(); i > 0; i--)
			{
				if (self.edges[i - 1].a == n || self.edges[i - 1].b == n) self.edges.remove_at(i - 1);
			}
		}
	}
}

<* The edges. *>
fn void GraphPage.show_edges(&self, EdgesCtx* ectx, Ui* ui)
{
	TSTransform to_screen = ui.ctx.layer_transform_to_global(ui.layer_id()) ?? emath::TS_IDENTITY;
	for (sz n = 0; n < GRAPH_NODES; n++)
	{
		NodeId id = node_id::from_u64((ulong)n);
		if (try pn = ectx.input(ui, id, 0)) self.input_pos[n] = to_screen.mul_pos(pn.pos + pn.normal * 2.0f);
		if (try pn = ectx.output(ui, id, 0)) self.output_pos[n] = to_screen.mul_pos(pn.pos + pn.normal * 2.0f);
	}
	for (sz i = self.edges.len(); i > 0; i--)
	{
		GraphEdge* e = &self.edges[i - 1];
		EdgeResponse response = edge::new(node_id::from_u64((ulong)e.a), e.output, node_id::from_u64((ulong)e.b), e.input, &e.selected)
			.shape(self.edge_shape)
			.show(ectx, ui);
		if (response.deleted()) self.edges.remove_at(i - 1);
	}
	// The edge being drawn, if any.
	if (try edge = ectx.in_progress(ui)) edge.show(ui, self.edge_shape);
}
