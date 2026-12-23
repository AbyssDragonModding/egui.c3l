<*
 graph_vulkan: egui_graph in a minimal eframe app, rendered with Vulkan (egui_vulkan) on the native window
 (egui_win32 / egui_x11 / egui_cocoa), in eframe's egui-drawn window frame. Modelled on the crate's `demo` example.

 Drag a node by its frame to move it; drag from a socket to a socket of the other kind to wire them. Click a node
 or an edge to select it (ctrl+click to add to the selection, or drag a rectangle over the background); press
 Delete or Backspace to remove the selection. Scroll to pan and ctrl+scroll to zoom. The panel at the top left
 lays the graph out automatically, changes its flow and edge shape, snaps, aligns and makes it read-only.

   c3c run    (from this folder; needs VULKAN_SDK set)
*>
module graph_vulkan;
import egui, emath, epaint, eframe, egui_graph, std::collections::list, std::io;

<* The title drawn in the window's title bar. *>
const String TITLE = "egui_graph demo (Vulkan)";
<* Where the automatic layout puts its top left corner, in graph units. *>
const Vec2 LAYOUT_OFFSET = { 420, 160 };
<* The most nodes the demo holds. *>
const sz MAX_NODES = 6;
<* The corner radius of a node: its header's top corners follow it. *>
const char NODE_RADIUS = 8;

<*
 The demo's theme, written with the styling framework (a C3 extension): a dark slate look with rounded controls,
 and a colored header per node kind. The headers are painted by `node_header` from the `frame.node-header` rules,
 each kind adding its class (`.k-label`, `.k-button`, ...).
*>
const String STYLE = `
@theme "Graph";
@base dark;
@visuals { panel-fill: #0f121b; window-fill: #1a1f2e; extreme-bg: #0b0e15; selection-bg: #2b5fd9; selection-stroke: 2 #6ea8ff; }
window { border-radius: 10; border: 1 #2b3450; box-shadow: 0 8 24 0 rgba(0, 0, 0, 0.45); }
button { border-radius: 6; padding: 3 10; background: #273048; border: 1 rgba(255, 255, 255, 0.06); transition: 120ms ease-out; }
button:hover { background: #33405f; }
button:active { background: #1f2638; }
selectable { border-radius: 6; padding: 2 8; transition: 120ms ease-out; }
selectable:selected { background: #2b5fd9; color: #ffffff; }
checkbox { accent-color: #6ea8ff; }
radio { accent-color: #6ea8ff; }
slider { accent-color: #6ea8ff; }
drag_value { border-radius: 6; background: #10141f; border: 1 #2b3450; }
text_edit { border-radius: 6; background: #10141f; border: 1 #2b3450; }
text_edit:focus { outline: 2 #3b82f6; outline-offset: 1; }
.section label { font-size: 11; font-weight: bold; color: #7d89ad; letter-spacing: 1; }

frame.node-header { background: linear-gradient(90deg, #3d4a6b, #4b5a82); border-radius: 7 7 0 0; }
frame.k-label { background: linear-gradient(90deg, #364fc7, #5c7cfa); }
frame.k-button { background: linear-gradient(90deg, #2b8a3e, #40c057); }
frame.k-slider { background: linear-gradient(90deg, #d9480f, #fd7e14); }
frame.k-drag-value { background: linear-gradient(90deg, #0b7285, #15aabf); }
frame.k-comment { background: linear-gradient(90deg, #495057, #6c757d); }
frame.k-mixer { background: linear-gradient(90deg, #862e9c, #cc5de8); }
.node-header label { font-size: 13; font-weight: bold; color: #ffffff; }
`;

<* What a node shows (Rust demo: `NodeKind`). *>
enum NodeKind : char
{
	LABEL,
	BUTTON,
	SLIDER,
	DRAG_VALUE,
	COMMENT,
	<* A mixer-style node with content-aligned sockets. *>
	MIXER,
}

<* A node of the demo graph (Rust demo: `Node`). *>
struct DemoNode
{
	bool alive;
	String name;
	NodeKind kind;
	<* The fewest sockets a side, so that every node can be wired. *>
	sz min_inputs;
	sz min_outputs;
	float value;
	float alpha;
	DString text;
	<* Per-node flow override; `has_flow` false follows the graph-wide flow. *>
	bool has_flow;
	egui::Direction flow;
}

<* An edge from output `output` of node `a` to input `input` of node `b` (Rust demo: the petgraph edge weight). *>
struct DemoEdge
{
	sz a;
	sz output;
	sz b;
	sz input;
	bool selected;
}

<* How the demo snaps node positions (Rust demo: `SnapMode`). *>
enum SnapMode : char
{
	OFF,
	POINT,
	GRID,
}

<* The app (Rust demo: `App` and `State`). *>
struct MyEguiApp (eframe::App)
{
	Allocator allocator;   // the app and its memory come from here; `on_exit` frees them
	StyleSheet sheet;      // the parsed STYLE, installed in the context while the app runs
	View view;
	DemoNode[MAX_NODES] nodes;
	List{DemoEdge} edges;
	bool[MAX_NODES] selected;
	// The edge being created: the node, socket kind and index it started from.
	bool has_pending;
	sz pending_node;
	SocketKind pending_kind;
	sz pending_ix;
	egui::Direction flow;
	EdgeShape edge_shape;
	bool auto_layout;
	<* Lay the graph out over this many more frames: the first frames measure the nodes. *>
	int layout_frames;
	bool center_view;
	bool auto_pan;
	bool immutable;
	bool dot_grid;
	SnapMode snap_mode;
	float grid_step;
	bool align;
	AlignBy align_by;
}

<* Get the egui::Id for the demo graph widget. *>
fn Id graph_id() => egui_graph::id("Demo Graph");

<* The number of input / output sockets of node `n`: one per socket index used by its edges, and at least its minimum. *>
fn sz[2] MyEguiApp.socket_counts(&self, sz n)
{
	sz[2] counts = { self.nodes[n].min_inputs, self.nodes[n].min_outputs };
	foreach (e : self.edges)
	{
		if (e.b == n) counts[0] = max(counts[0], e.input + 1);
		if (e.a == n) counts[1] = max(counts[1], e.output + 1);
	}
	return counts;
}

fn egui::Direction MyEguiApp.node_flow(&self, sz n) => self.nodes[n].has_flow ? self.nodes[n].flow : self.flow;

<* Lay the graph out once, from the node sizes of the last frame (Rust demo: `layout`). *>
fn void MyEguiApp.layout(&self, Context* ctx)
{
	@pool()
	{
		Style* style = ctx.global_style();
		float padding = egui_graph::socket_padding(style);
		NodeSizes* sizes = egui_graph::graph_memory(ctx, graph_id()).node_sizes();
		List{LayoutEntry} nodes;
		nodes.init(tmem);
		for (sz n = 0; n < MAX_NODES; n++)
		{
			if (!self.nodes[n].alive) continue;
			NodeId id = node_id::from_u64((ulong)n);
			Vec2 size = sizes.get(id) ?? (Vec2){ 200, 50 };
			sz[2] counts = self.socket_counts(n);
			LayoutNode node = layout_node::new(size).socket_padding(padding).inputs(counts[0]).outputs(counts[1]).flow(self.node_flow(n));
			nodes.push({ id, node });
		}
		List{EdgeKey} edges;
		edges.init(tmem);
		foreach (e : self.edges) edges.push(egui_graph::edge_key(node_id::from_u64((ulong)e.a), e.output, node_id::from_u64((ulong)e.b), e.input));
		egui_graph::Layout layout = egui_graph::layout(tmem, nodes.array_view(), edges.array_view(), layout_params::new(self.flow));
		self.view.layout.clear();
		// Clear of the configuration panel at the top left.
		foreach (id : layout.keys(tmem)) self.view.layout.set(id, layout.get(id)!! + LAYOUT_OFFSET);
	};
}

<* Show the graph inside eframe's egui-drawn window frame (Rust: `App::ui`). *>
fn void MyEguiApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	if (self.auto_layout || self.layout_frames > 0) self.layout(ui.ctx);
	if (self.layout_frames > 0) self.layout_frames--;
	eframe::custom_frame::new(TITLE).show(ui.ctx, fn (Ui* ui, void* user) {
		MyEguiApp* app = user;
		app.graph_config(ui);
		app.graph(ui);
	}, self);
}

<* The graph widget (Rust demo: `graph`). *>
fn void MyEguiApp.graph(&self, Ui* ui)
{
	Graph graph = graph::from_id(graph_id())
		.center_view(self.center_view)
		.dot_grid(self.dot_grid)
		.immutable(self.immutable)
		.snap_step(self.snap_mode == GRID ? self.grid_step : 1.0f)
		.dot_grid_step(self.grid_step)
		.align(self.align);
	graph = self.snap_mode == OFF ? graph.no_snap() : graph.snap(ROUND);
	if (!self.auto_pan) graph = graph.no_auto_pan();
	GraphResponse response = graph.show(&self.view, ui, fn void(Ui* ui, Show* show, void* user) {
		show.nodes(ui, fn void(NodesCtx* nctx, Ui* ui, void* user) {
			((MyEguiApp*)user).show_nodes(nctx, ui);
		}, user).edges(ui, fn void(EdgesCtx* ectx, Ui* ui, void* user) {
			((MyEguiApp*)user).show_edges(ectx, ui);
		}, user);
	}, self);
	// Sync the demo's selection state when it changes.
	if (response.has_selection_changed)
	{
		self.selected = {};
		foreach (id : response.selection_changed)
		{
			if ((ulong)id < MAX_NODES) self.selected[(sz)id] = true;
		}
	}
}

<* What the content closure of a node needs. *>
struct NodeCall
{
	DemoNode* node;
	egui::Direction flow;
	SocketLayout* sockets;
}

<* The stylesheet class of a node kind's header. *>
fn String kind_class(NodeKind kind)
{
	switch (kind)
	{
		case LABEL: return "k-label";
		case BUTTON: return "k-button";
		case SLIDER: return "k-slider";
		case DRAG_VALUE: return "k-drag-value";
		case COMMENT: return "k-comment";
		case MIXER: return "k-mixer";
	}
}

<* The name of a node kind, shown in its header. *>
fn String kind_name(NodeKind kind)
{
	switch (kind)
	{
		case LABEL: return "Label";
		case BUTTON: return "Button";
		case SLIDER: return "Slider";
		case DRAG_VALUE: return "Drag Value";
		case COMMENT: return "Comment";
		case MIXER: return "Mixer";
	}
}

<*
 A node: a colored header with its name across the top, then its widgets. The node frame has no padding so the
 header can span it edge to edge; the body gets the padding instead.
*>
fn FramedResponse node_content(NodeCtx* nctx, void* user)
{
	egui::Frame frame = egui_graph::default_frame(nctx.style(), nctx.interaction());
	frame.inner_margin_ = {};
	frame.corner_radius_ = corner_radius::same(NODE_RADIUS);
	return nctx.framed_with(frame, fn void(Ui* ui, SocketLayout* sockets, void* user) {
		NodeCall* call = user;
		call.sockets = sockets;
		// The header's background goes under its text, but its width is only known once the body is laid out:
		// reserve its place in the paint order now and fill it in at the end.
		sz header_bg = ui.painter.add_placeholder();
		InnerResponse header = frame::new().inner_margin(margin::symmetric(10, 5)).show(ui, fn void(Ui* ui, void* user) {
			NodeCall* call = user;
			ui.@with_class("node-header"; Ui* h) {
				h.style_mut().wrap_mode = EXTEND;
				h.style_mut().has_wrap_mode = true;
				h.label(h.ctx.format("%s  ·  %s", call.node.name, kind_name(call.node.kind)));
			};
		}, call);
		frame::new().inner_margin(margin::same(8)).show(ui, &node_body, call);
		node_header(ui, header_bg, header.response, call.node.kind);
	}, user);
}

<* Paint the header of a node into its reserved slot `bg`, across the node's full width. *>
fn void node_header(Ui* ui, sz bg, Response header, NodeKind kind)
{
	Rect node = ui.min_rect();
	// Inset by the node frame's stroke, so the selection outline stays visible over the header.
	float inset = ui.style.visuals.selection.stroke.width;
	Rect rect = { node.min + (Vec2){ inset, inset }, { node.max.x - inset, header.rect.max.y } };
	char r = NODE_RADIUS - (char)inset;
	WidgetVisuals visuals = { .bg_fill = ui.style.visuals.widgets.inactive.bg_fill, .corner_radius = { r, r, 0, 0 } };
	visuals.weak_bg_fill = visuals.bg_fill;
	ClassName[2] classes = { "node-header", kind_class(kind) };
	WidgetLook* look = ui.style_widget(FRAME, &header, &visuals, classes[..]);
	ui.painter.set(bg, look && look.is_rich()
		? look.to_shape(rect, ui.ctx, ui.frame_mem())
		: shape::rect_filled(rect, visuals.corner_radius, visuals.bg_fill));
}

<* The widgets of a node, below its header. *>
fn void node_body(Ui* ui, void* user)
{
	NodeCall* call = user;
	SocketLayout* sockets = call.sockets;
	DemoNode* node = call.node;
	{
		switch (node.kind)
		{
			case LABEL:
				ui.label("Hello from a label node!");
			case BUTTON:
				if (ui.button(node.name).clicked()) io::printfn("%s", node.name);
			case SLIDER:
				ui.add(&&slider::new(&node.value, 0.0f, 1.0f));
			case DRAG_VALUE:
				ui.add(&&drag_value::new(&node.value).range(0.0, 255.0));
			case COMMENT:
				ui.add(&&text_edit::multiline(&node.text).desired_width(160.0f));
			case MIXER:
				if (call.flow.is_horizontal())
				{
					sockets.grid(grid::new("mixer"), ui, fn void(SocketGrid* grid, Ui* ui, void* user) {
						grid.row(ui, 0, egui_graph::NO_SOCKET, fn void(Ui* ui, void* user) {
							DemoNode* node = user;
							ui.label("Color");
							ui.add(&&slider::new(&node.value, 0.0f, 1.0f));
						}, user);
						grid.row(ui, 1, 0, fn void(Ui* ui, void* user) {
							DemoNode* node = user;
							ui.label("Alpha");
							ui.add(&&slider::new(&node.alpha, 0.0f, 1.0f));
						}, user);
					}, node);
				}
				else
				{
					ui.horizontal(fn void(Ui* ui, void* user) {
						void*[2] args = *(void*[2]*)user;
						SocketLayout* sockets = args[0];
						sockets.col(ui, 0, egui_graph::NO_SOCKET, fn void(Ui* ui, void* user) {
							DemoNode* node = user;
							ui.add(&&slider::new(&node.value, 0.0f, 1.0f).vertical().show_value(false));
						}, args[1]);
						sockets.col(ui, 1, 0, fn void(Ui* ui, void* user) {
							DemoNode* node = user;
							ui.add(&&slider::new(&node.alpha, 0.0f, 1.0f).vertical().show_value(false));
						}, args[1]);
					}, &&(void*[2]){ sockets, node });
				}
		}
	}
}

<* The nodes (Rust demo: `nodes`). *>
fn void MyEguiApp.show_nodes(&self, NodesCtx* nctx, Ui* ui)
{
	for (sz n = 0; n < MAX_NODES; n++)
	{
		if (!self.nodes[n].alive) continue;
		sz[2] counts = self.socket_counts(n);
		NodeCall call = { &self.nodes[n], self.node_flow(n), null };
		NodeResponse response = node::from_id(node_id::from_u64((ulong)n))
			.inputs(counts[0])
			.outputs(counts[1])
			.flow(call.flow)
			.show_or_cull(nctx, ui, &node_content, &call);

		// Demonstrate socket tooltips.
		foreach (r : response.sockets().inputs()) r.response.on_hover_text(string::tformat("Input %d", r.index));
		foreach (r : response.sockets().outputs()) r.response.on_hover_text(string::tformat("Output %d", r.index));

		if (!response.response().changed()) continue;
		// Check for an edge event.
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
						DemoEdge edge = ev.kind == INPUT
							? { self.pending_node, self.pending_ix, n, ev.index, false }
							: { n, ev.index, self.pending_node, self.pending_ix, false };
						bool exists = false;
						foreach (e : self.edges)
						{
							if (e.a == edge.a && e.output == edge.output && e.b == edge.b && e.input == edge.input) exists = true;
						}
						if (!exists) self.edges.push(edge);
					}
					self.has_pending = false;
				case CANCELLED:
					self.has_pending = false;
			}
		}
		// If the delete key was pressed while selected, remove it and its edges.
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

<* The edges (Rust demo: `edges`). *>
fn void MyEguiApp.show_edges(&self, EdgesCtx* ectx, Ui* ui)
{
	for (sz i = self.edges.len(); i > 0; i--)
	{
		DemoEdge* e = &self.edges[i - 1];
		EdgeResponse response = edge::new(node_id::from_u64((ulong)e.a), e.output, node_id::from_u64((ulong)e.b), e.input, &e.selected)
			.shape(self.edge_shape)
			.show(ectx, ui);
		if (response.deleted()) self.edges.remove_at(i - 1);
	}
	// Draw the in-progress edge if there is one.
	if (try edge = ectx.in_progress(ui)) edge.show(ui, self.edge_shape);
}

<* The configuration panel (Rust demo: `graph_config`). *>
fn void MyEguiApp.graph_config(&self, Ui* ui)
{
	egui::Frame frame = frame::window(&ui.style);
	frame.shadow_.spread = 0;
	frame.shadow_.offset = { 0, 0 };
	window::new("Graph Config")
		.frame(frame)
		.anchor(emath::LEFT_TOP, { 8, 8 })
		.collapsible(false)
		.title_bar(false)
		.auto_sized()
		.show(ui.ctx, fn void(Ui* ui, void* user) {
			MyEguiApp* app = user;
			ui.@with_class("section"; Ui* s) { s.label("GRAPH CONFIG"); };
			ui.horizontal(fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				ui.checkbox(&app.auto_layout, "Automatic Layout");
				ui.separator();
				ui.add_enabled_ui(!app.auto_layout, fn void(Ui* ui, void* user) {
					MyEguiApp* app = user;
					if (ui.button("Layout Once").clicked()) app.layout_frames = 1;
				}, app);
			}, app);
			ui.checkbox(&app.center_view, "Center View");
			ui.checkbox(&app.auto_pan, "Auto-Pan");
			ui.checkbox(&app.immutable, "Immutable");
			ui.horizontal(fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				ui.label("Flow:");
				ui.radio_value(&app.flow, egui::Direction.LEFT_TO_RIGHT, "Right");
				ui.radio_value(&app.flow, egui::Direction.TOP_DOWN, "Down");
			}, app);
			ui.horizontal(fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				ui.label("Edge shape:");
				bool bezier = app.edge_shape.kind == BEZIER;
				bool flow = app.edge_shape.kind == FLOW;
				bool step = app.edge_shape.kind == STEP;
				if (ui.selectable_label(bezier, "Bezier").clicked() && !bezier) app.edge_shape = edge_shape::DEFAULT;
				if (ui.selectable_label(flow, "Flow").clicked() && !flow) app.edge_shape = edge_shape::flow(cubic::DEFAULT_CURVATURE);
				if (ui.selectable_label(step, "Step").clicked() && !step) app.edge_shape = edge_shape::step();
			}, app);
			ui.add_space(8.0f);
			ui.@with_class("section"; Ui* s) { s.label("SNAP CONFIG"); };
			ui.horizontal(fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				ui.radio_value(&app.snap_mode, SnapMode.OFF, "Off");
				ui.radio_value(&app.snap_mode, SnapMode.POINT, "Snap to Point");
				ui.radio_value(&app.snap_mode, SnapMode.GRID, "Snap to Grid");
			}, app);
			ui.checkbox(&app.dot_grid, "Show Dot Grid");
			ui.add_space(8.0f);
			ui.@with_class("section"; Ui* s) { s.label("ALIGN CONFIG"); };
			ui.checkbox(&app.align, "Snap-align (hold Alt to disable)");
			ui.horizontal(fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				ui.label("Align by:");
				ui.radio_value(&app.align_by, AlignBy.MIN, "Min");
				ui.radio_value(&app.align_by, AlignBy.CENTER, "Center");
				ui.radio_value(&app.align_by, AlignBy.MAX, "Max");
			}, app);
			sz count = 0;
			foreach (s : app.selected) if (s) count++;
			ui.add_enabled_ui(count >= 2, fn void(Ui* ui, void* user) {
				MyEguiApp* app = user;
				if (!ui.button("Align Selection").clicked()) return;
				List{NodeId} ids;
				ids.init(tmem);
				foreach (n, s : app.selected) if (s) ids.push(node_id::from_u64((ulong)n));
				NodeSizes* sizes = egui_graph::graph_memory(ui.ctx, graph_id()).node_sizes();
				(void)egui_graph::align_nodes(&app.view.layout, ids.array_view(), sizes, app.align_by);
			}, app);
		}, self);
}

<* Transparent, so the window's rounded corners show what is behind them (Rust: `custom_window_frame`'s `clear_color`). *>
fn float[<4>] MyEguiApp.clear_color(&self, Visuals* visuals) @dynamic => { 0, 0, 0, 0 };

<* The app's last call (Rust: dropping the boxed app): free its memory, then the app. *>
fn void MyEguiApp.on_exit(&self, Context* ctx) @dynamic
{
	ctx.set_style_sheet(null);   // the context borrows the sheet: uninstall it before freeing it
	self.sheet.free();
	foreach (&n : self.nodes) n.text.free();
	self.edges.free();
	self.view.free();
	alloc::free(self.allocator, self);
}

module graph_vulkan::my_egui_app;
import graph_vulkan, eframe, egui, egui_graph, std::io;

<* Create the app with the demo graph (Rust demo: `App::new` and `new_graph`). *>
fn MyEguiApp* new(Allocator allocator, eframe::CreationContext* cc)
{
	MyEguiApp* app = alloc::new(allocator, MyEguiApp, {
		.allocator = allocator,
		.flow = LEFT_TO_RIGHT,
		.edge_shape = edge_shape::DEFAULT,
		.layout_frames = 3,
		.auto_pan = true,
		.dot_grid = true,
		.snap_mode = POINT,
		.grid_step = 18.0f,
		.align = true,
		.align_by = MIN,
	});
	app.view.init(allocator);
	app.edges.init(allocator);
	app.nodes = {
		{ .alive = true, .name = "Foo", .kind = LABEL, .min_outputs = 2 },
		{ .alive = true, .name = "Bar", .kind = BUTTON, .min_outputs = 1 },
		{ .alive = true, .name = "Baz", .kind = SLIDER, .min_inputs = 1, .min_outputs = 1, .value = 0.5f },
		{ .alive = true, .name = "Qux", .kind = DRAG_VALUE, .min_inputs = 3, .min_outputs = 2, .value = 20.0f },
		{ .alive = true, .name = "Fiz", .kind = COMMENT, .min_inputs = 1 },
		{ .alive = true, .name = "Mix", .kind = MIXER, .min_inputs = 2, .min_outputs = 1, .value = 0.5f, .alpha = 1.0f },
	};
	app.nodes[4].text.init(allocator);
	app.nodes[4].text.append("Nodes are a thin wrapper around a framed `Ui`, allowing you to set arbitrary widgets.");
	// Foo -> Baz, Foo -> Qux, Bar -> Qux, Baz -> Qux, Qux -> Fiz, Qux -> Mix.
	DemoEdge[6] edges = { { 0, 0, 2, 0, false }, { 0, 1, 3, 1, false }, { 1, 0, 3, 2, false }, { 2, 0, 3, 0, false }, { 3, 0, 4, 0, false }, { 3, 0, 5, 0, false } };
	foreach (e : edges) app.edges.push(e);
	StyleParseError err;
	if (try sheet = style_sheet::parse(allocator, graph_vulkan::STYLE, &err))
	{
		app.sheet = sheet;
		cc.egui_ctx.use_theme(&app.sheet);   // its dark visuals plus the rules above
	}
	else
	{
		io::eprintfn("STYLE: %s", err);   // keep egui's default look
	}
	return app;
}

module graph_vulkan;
import std::io, eframe, eframe::native_options;

fn int main() @winmain
{
	eframe::NativeOptions native_options = native_options::default_();
	native_options.viewport = native_options.viewport
		.with_inner_size({ 960, 640 })
		.with_min_inner_size({ 320, eframe::TITLE_BAR_HEIGHT + 2 })
		.with_decorations(false)   // egui draws the frame and title bar (eframe::custom_frame)
		.with_transparent(true);   // to have rounded corners we need transparency
	native_options.renderer = VULKAN;
	native_options.renderer_fallback = false;   // Vulkan only
	if (catch err = eframe::run_native(TITLE, native_options,
		fn eframe::App?(eframe::CreationContext* cc, void* user) => my_egui_app::new(mem, cc)))
	{
		io::eprintfn("Could not run the app: %s", err);
		return 1;
	}
	return 0;
}
