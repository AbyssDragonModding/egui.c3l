<*
 Tests of the egui_graph automatic layout: the Rust tests of `layout/mod.rs`, `acyclic.rs`, `rank.rs`, `order.rs`,
 `place.rs` and `route.rs`, under their Rust names (the `sugiyama::` internals are public in the port for these
 tests). Headless:

   c3c compile-test 'src/emath/**' 'src/ecolor/**' 'src/epaint/**' 'src/accesskit/**' 'src/egui/**' 'src/egui_graph/**' tests/egui_graph_layout_test.c3
*>
module egui_graph_layout_test;
import egui_graph, egui_graph::sugiyama, egui, emath, std::math @norecurse;

alias GLayout = egui_graph::Layout;

fn NodeId nid(ulong v) => node_id::from_u64(v);
fn EdgeKey e(ulong a, sz out, ulong b, sz in) => { nid(a), out, nid(b), in };
fn LayoutParams lp(egui::Direction flow) => layout_params::new(flow);
fn Pos2 at(GLayout* l, ulong id) => l.get(nid(id))!!;

<* The centre of the node's rect within `l`. *>
fn Pos2 center(GLayout* l, ulong id, Vec2 size) => at(l, id) + size * 0.5f;

fn LayoutEntry[] simple_nodes(ulong count, Vec2 size)
{
	LayoutEntry[] out = mem::temp_array(LayoutEntry, (sz)count);
	foreach (v, &n : out) *n = { nid((ulong)v), layout_node::new(size).inputs(1).outputs(1) };
	return out;
}

fn bool all_finite(GLayout* l)
{
	bool ok = true;
	foreach (id : l.keys(tmem))
	{
		Pos2 p = l.get(id)!!;
		if (!math::is_finite(p.x) || !math::is_finite(p.y)) ok = false;
	}
	return ok;
}

fn bool no_overlap(Rect[] rects)
{
	foreach (i, a : rects)
	{
		foreach (b : rects[i + 1..])
		{
			if (a.intersects(b.shrink(1.0f))) return false;
		}
	}
	return true;
}

// ----------------------------------------------------------------------------
// layout/mod.rs

fn void empty_graph() @test
{
	GLayout l = egui_graph::layout(tmem, {}, {}, lp(LEFT_TO_RIGHT));
	assert(l.is_empty());
}

fn void single_node_centred_at_origin() @test
{
	LayoutEntry[1] nodes = { { nid(0), layout_node::new({ 100, 50 }) } };
	GLayout l = egui_graph::layout(tmem, &nodes, {}, lp(LEFT_TO_RIGHT));
	assert(at(&l, 0) == (Pos2){ -50, -25 });
}

fn void degenerate_edges_are_total() @test
{
	EdgeKey[5] edges = { e(0, 0, 1, 0), e(0, 0, 1, 0), e(0, 0, 0, 0), e(7, 0, 1, 0), e(0, 9, 1, 9) };
	GLayout l = egui_graph::layout(tmem, simple_nodes(2, { 100, 50 }), &edges, lp(LEFT_TO_RIGHT));
	assert(l.len() == 2);
	assert(all_finite(&l));
}

fn void unknown_node_edges_are_ignored() @test
{
	EdgeKey[3] with_edges = { e(0, 0, 1, 0), e(9, 0, 1, 0), e(0, 0, 9, 0) };
	EdgeKey[1] without_edges = { e(0, 0, 1, 0) };
	GLayout with_unknown = egui_graph::layout(tmem, simple_nodes(2, { 100, 50 }), &with_edges, lp(LEFT_TO_RIGHT));
	GLayout without = egui_graph::layout(tmem, simple_nodes(2, { 100, 50 }), &without_edges, lp(LEFT_TO_RIGHT));
	assert(egui_graph::layout_eq(&with_unknown, &without));
}

fn void deterministic() @test
{
	EdgeKey[5] edges = { e(0, 0, 1, 0), e(0, 0, 2, 0), e(1, 0, 3, 0), e(2, 0, 3, 0), e(3, 0, 4, 0) };
	GLayout a = egui_graph::layout(tmem, simple_nodes(5, { 100, 50 }), &edges, lp(LEFT_TO_RIGHT));
	GLayout b = egui_graph::layout(tmem, simple_nodes(5, { 100, 50 }), &edges, lp(LEFT_TO_RIGHT));
	assert(egui_graph::layout_eq(&a, &b));
	// Nor should the caller's edge order matter.
	EdgeKey[5] rev = { edges[4], edges[3], edges[2], edges[1], edges[0] };
	GLayout c = egui_graph::layout(tmem, simple_nodes(5, { 100, 50 }), &rev, lp(LEFT_TO_RIGHT));
	assert(egui_graph::layout_eq(&a, &c));
}

fn void flow_directions_mirror_and_transpose() @test
{
	Vec2 size = { 80, 80 };
	EdgeKey[4] edges = { e(0, 0, 1, 0), e(0, 0, 2, 0), e(1, 0, 3, 0), e(2, 0, 3, 0) };
	GLayout ltr = egui_graph::layout(tmem, simple_nodes(4, size), &edges, lp(LEFT_TO_RIGHT));
	GLayout rtl = egui_graph::layout(tmem, simple_nodes(4, size), &edges, lp(RIGHT_TO_LEFT));
	GLayout td = egui_graph::layout(tmem, simple_nodes(4, size), &edges, lp(TOP_DOWN));
	for (ulong v = 0; v < 4; v++)
	{
		Pos2 c_ltr = center(&ltr, v, size);
		Pos2 c_rtl = center(&rtl, v, size);
		assert(math::abs(c_rtl.x + c_ltr.x) < 1e-3f);
		assert(math::abs(c_rtl.y - c_ltr.y) < 1e-3f);
		Pos2 c_td = center(&td, v, size);
		assert(math::abs(c_td.x - c_ltr.y) < 1e-3f);
		assert(math::abs(c_td.y - c_ltr.x) < 1e-3f);
	}
}

fn void bounding_box_centred_on_origin() @test
{
	Vec2 size = { 100, 50 };
	EdgeKey[2] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0) };
	GLayout l = egui_graph::layout(tmem, simple_nodes(4, size), &edges, lp(LEFT_TO_RIGHT));
	Pos2 min = { float::inf, float::inf };
	Pos2 max = { -float::inf, -float::inf };
	foreach (id : l.keys(tmem))
	{
		Pos2 tl = l.get(id)!!;
		min = math::min(min, tl);
		max = math::max(max, tl + size);
	}
	assert(math::abs(min.x + max.x) < 1e-3f);
	assert(math::abs(min.y + max.y) < 1e-3f);
}

fn void nodes_never_overlap() @test
{
	Vec2 size = { 100, 50 };
	EdgeKey[7] edges = { e(0, 0, 1, 0), e(0, 0, 2, 0), e(1, 0, 3, 0), e(2, 0, 3, 0), e(3, 0, 0, 0), e(0, 0, 3, 0), e(4, 0, 5, 0) };
	GLayout l = egui_graph::layout(tmem, simple_nodes(7, size), &edges, lp(LEFT_TO_RIGHT));
	Rect[] rects = mem::temp_array(Rect, 7);
	for (ulong v = 0; v < 7; v++) rects[v] = rect::from_min_size(at(&l, v), size);
	assert(no_overlap(rects));
}

fn void straight_chain_has_aligned_sockets() @test
{
	Vec2[3] sizes = { { 100, 40 }, { 100, 80 }, { 100, 120 } };
	float padding = 10.0f;
	LayoutEntry[3] nodes;
	foreach (v, size : sizes) nodes[v] = { nid((ulong)v), layout_node::new(size).socket_padding(padding).inputs(1).outputs(1) };
	EdgeKey[2] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0) };
	GLayout l = egui_graph::layout(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	// A lone socket sits `padding` below the node's top edge.
	assert(math::abs(at(&l, 0).y - at(&l, 1).y) < 1e-3f);
	assert(math::abs(at(&l, 1).y - at(&l, 2).y) < 1e-3f);
}

fn void duplicate_ids_last_wins() @test
{
	LayoutEntry[2] nodes = { { nid(0), layout_node::new({ 10, 10 }) }, { nid(0), layout_node::new({ 100, 50 }) } };
	GLayout l = egui_graph::layout(tmem, &nodes, {}, lp(LEFT_TO_RIGHT));
	assert(at(&l, 0) == (Pos2){ -50, -25 });
}

fn void short_edges_have_no_routes() @test
{
	EdgeKey[2] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0) };
	RoutedLayout r = egui_graph::layout_routed(tmem, simple_nodes(3, { 100, 50 }), &edges, lp(LEFT_TO_RIGHT));
	assert(r.routes.is_empty());
}

fn LayoutEntry[3] tall_middle_nodes()
{
	return {
		{ nid(0), layout_node::new({ 100, 100 }).inputs(1).outputs(2) },
		{ nid(1), layout_node::new({ 100, 300 }).inputs(1).outputs(1) },
		{ nid(2), layout_node::new({ 100, 100 }).inputs(2).outputs(1) },
	};
}

fn void long_edge_threads_reserved_corridor() @test
{
	Vec2[3] sizes = { { 100, 100 }, { 100, 300 }, { 100, 100 } };
	LayoutEntry[3] nodes = tall_middle_nodes();
	EdgeKey[3] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1) };
	RoutedLayout r = egui_graph::layout_routed(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(r.routes.len() == 1);
	Pos2[] route = r.routes.route(e(0, 1, 2, 1), 0)!!;
	assert(route.len == 1);
	foreach (v, size : sizes)
	{
		Rect rect = rect::from_min_size(at(&r.layout, (ulong)v), size);
		assert(!rect.contains(route[0]), "waypoint inside node");
	}
	assert(route[0].x > at(&r.layout, 0).x + sizes[0].x);
	assert(route[0].x < at(&r.layout, 2).x);
}

fn void clear_long_edge_keeps_direct_curve() @test
{
	float[2] offsets = { 10, 390 };
	LayoutEntry[3] nodes = {
		{ nid(0), layout_node::new({ 100, 400 }).inputs(0).output_offsets(&offsets) },
		{ nid(1), layout_node::new({ 100, 20 }).inputs(1).outputs(1) },
		{ nid(2), layout_node::new({ 100, 400 }).input_offsets(&offsets).outputs(0) },
	};
	EdgeKey[3] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1) };
	RoutedLayout r = egui_graph::layout_routed(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(r.routes.is_empty());
}

fn void feedback_route_runs_output_to_input() @test
{
	EdgeKey[4] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(2, 0, 3, 0), e(3, 0, 0, 0) };
	RoutedLayout r = egui_graph::layout_routed(tmem, simple_nodes(4, { 100, 50 }), &edges, lp(LEFT_TO_RIGHT));
	Pos2[] route = r.routes.route(e(3, 0, 0, 0), 0)!!;
	assert(route.len == 2);
	assert(route[0].x > route[1].x);
}

fn void multi_edges_route_per_occurrence() @test
{
	LayoutEntry[3] nodes = tall_middle_nodes();
	EdgeKey[8] edges = {
		e(0, 0, 1, 0), e(0, 0, 1, 0), e(0, 0, 1, 0),
		e(1, 0, 2, 0), e(1, 0, 2, 0), e(1, 0, 2, 0),
		e(0, 1, 2, 1), e(0, 1, 2, 1),
	};
	RoutedLayout r = egui_graph::layout_routed(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(r.routes.len() == 2);
	assert(@ok(r.routes.route(e(0, 1, 2, 1), 0)));
	assert(@ok(r.routes.route(e(0, 1, 2, 1), 1)));
	assert(!@ok(r.routes.route(e(0, 1, 2, 1), 2)));
}

fn void routes_are_deterministic() @test
{
	LayoutEntry[3] nodes = tall_middle_nodes();
	EdgeKey[3] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1) };
	RoutedLayout a = egui_graph::layout_routed(tmem, &nodes, &edges, lp(TOP_DOWN));
	RoutedLayout b = egui_graph::layout_routed(tmem, &nodes, &edges, lp(TOP_DOWN));
	assert(a.equals(&b));
}

fn void socket_blind_matches_collapsed_input() @test
{
	LayoutEntry[3] socketed = {
		{ nid(0), layout_node::new({ 100, 100 }).socket_padding(10).inputs(1).outputs(3) },
		{ nid(1), layout_node::new({ 100, 300 }).inputs(1).outputs(1) },
		{ nid(2), layout_node::new({ 100, 100 }).inputs(2).outputs(1) },
	};
	EdgeKey[3] edges = { e(0, 2, 1, 0), e(1, 0, 2, 1), e(0, 0, 2, 0) };
	GLayout blind = egui_graph::layout(tmem, &socketed, &edges, lp(TOP_DOWN).socket_aware(false));
	LayoutEntry[3] stripped;
	foreach (i, n : socketed) stripped[i] = { n.id, layout_node::new(n.node.size) };
	EdgeKey[3] collapsed;
	foreach (i, k : edges) collapsed[i] = { k.a, 0, k.b, 0 };
	GLayout plain = egui_graph::layout(tmem, &stripped, &collapsed, lp(TOP_DOWN));
	assert(egui_graph::layout_eq(&blind, &plain));
}

fn void socket_blind_routes_keep_real_socket_keys() @test
{
	LayoutEntry[3] nodes = tall_middle_nodes();
	EdgeKey[3] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1) };
	RoutedLayout r = egui_graph::layout_routed(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT).socket_aware(false));
	assert(@ok(r.routes.route(e(0, 1, 2, 1), 0)));
}

<* A 1-in/1-out node with an explicit flow. *>
fn LayoutEntry flow_node(ulong v, egui::Direction flow) => { nid(v), layout_node::new({ 100, 50 }).inputs(1).outputs(1).flow(flow) };

<* Two perpendicular chains joined by one cross-flow edge. *>
fn void perpendicular_chains(LayoutEntry[6]* nodes, EdgeKey[5]* edges)
{
	*nodes = {
		flow_node(0, TOP_DOWN), flow_node(1, TOP_DOWN), flow_node(2, TOP_DOWN),
		flow_node(3, LEFT_TO_RIGHT), flow_node(4, LEFT_TO_RIGHT), flow_node(5, LEFT_TO_RIGHT),
	};
	*edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(3, 0, 4, 0), e(4, 0, 5, 0), e(2, 0, 3, 0) };
}

fn void per_node_flow_none_matches_global() @test
{
	EdgeKey[5] edges = { e(0, 0, 1, 0), e(0, 0, 2, 0), e(1, 0, 3, 0), e(2, 0, 3, 0), e(3, 0, 4, 0) };
	GLayout implicit = egui_graph::layout(tmem, simple_nodes(5, { 100, 50 }), &edges, lp(TOP_DOWN));
	LayoutEntry[5] explicit_nodes;
	foreach (v, &n : explicit_nodes) *n = flow_node((ulong)v, TOP_DOWN);
	GLayout explicit = egui_graph::layout(tmem, &explicit_nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(egui_graph::layout_eq(&implicit, &explicit));
}

fn void mixed_flow_lays_each_chain_in_its_own_flow() @test
{
	Vec2 size = { 100, 50 };
	LayoutEntry[6] nodes;
	EdgeKey[5] edges;
	perpendicular_chains(&nodes, &edges);
	GLayout l = egui_graph::layout(tmem, &nodes, &edges, lp(TOP_DOWN));
	Pos2 c0 = center(&l, 0, size);
	Pos2 c1 = center(&l, 1, size);
	Pos2 c2 = center(&l, 2, size);
	assert(math::abs(c0.x - c1.x) < 1e-3f);
	assert(math::abs(c1.x - c2.x) < 1e-3f);
	assert(c0.y < c1.y && c1.y < c2.y);
	Pos2 c3 = center(&l, 3, size);
	Pos2 c4 = center(&l, 4, size);
	Pos2 c5 = center(&l, 5, size);
	assert(math::abs(c3.y - c4.y) < 1e-3f);
	assert(math::abs(c4.y - c5.y) < 1e-3f);
	assert(c3.x < c4.x && c4.x < c5.x);
}

fn void mixed_flow_no_overlap() @test
{
	Vec2 size = { 100, 50 };
	LayoutEntry[6] nodes;
	EdgeKey[5] edges;
	perpendicular_chains(&nodes, &edges);
	GLayout l = egui_graph::layout(tmem, &nodes, &edges, lp(TOP_DOWN));
	Rect[6] rects;
	foreach (v, &r : rects) *r = rect::from_min_size(at(&l, (ulong)v), size);
	assert(no_overlap(&rects));
}

fn void mixed_flow_clusters_follow_outer_flow() @test
{
	Vec2 size = { 100, 50 };
	LayoutEntry[6] nodes;
	EdgeKey[5] edges;
	perpendicular_chains(&nodes, &edges);
	GLayout l = egui_graph::layout(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	float a_max_x = -float::inf;
	for (ulong v = 0; v < 3; v++) a_max_x = math::max(a_max_x, at(&l, v).x + size.x);
	float b_min_x = float::inf;
	for (ulong v = 3; v < 6; v++) b_min_x = math::min(b_min_x, at(&l, v).x);
	assert(a_max_x <= b_min_x + 1e-3f);
}

fn void mixed_flow_deterministic() @test
{
	LayoutEntry[6] nodes;
	EdgeKey[5] edges;
	perpendicular_chains(&nodes, &edges);
	RoutedLayout a = egui_graph::layout_routed(tmem, &nodes, &edges, lp(TOP_DOWN));
	RoutedLayout b = egui_graph::layout_routed(tmem, &nodes, &edges, lp(TOP_DOWN));
	assert(a.equals(&b));
	EdgeKey[5] rev = { edges[4], edges[3], edges[2], edges[1], edges[0] };
	RoutedLayout c = egui_graph::layout_routed(tmem, &nodes, &rev, lp(TOP_DOWN));
	assert(a.equals(&c));
}

fn void cut_edges_are_unrouted() @test
{
	LayoutEntry[4] nodes = {
		{ nid(0), layout_node::new({ 100, 100 }).inputs(1).outputs(2).flow(TOP_DOWN) },
		{ nid(1), layout_node::new({ 300, 100 }).inputs(1).outputs(1).flow(TOP_DOWN) },
		{ nid(2), layout_node::new({ 100, 100 }).inputs(2).outputs(1).flow(TOP_DOWN) },
		flow_node(3, LEFT_TO_RIGHT),
	};
	EdgeKey[4] edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1), e(2, 0, 3, 0) };
	RoutedLayout r = egui_graph::layout_routed(tmem, &nodes, &edges, lp(TOP_DOWN));
	assert(@ok(r.routes.route(e(0, 1, 2, 1), 0)));
	assert(!@ok(r.routes.route(e(2, 0, 3, 0), 0)));
}

<* Minimal xorshift PRNG (Rust: the test's `XorShift`). *>
struct XorShift
{
	ulong state;
}

fn sz XorShift.range(&self, sz n)
{
	self.state ^= self.state << 13;
	self.state ^= self.state >> 7;
	self.state ^= self.state << 17;
	return (sz)(self.state % (ulong)n);
}

struct RandomGraph
{
	NodeSize[] nodes;
	EdgeKey[] edges;
}

<* A random graph of up to 40 nodes, including self-loops, multi-edges and cycles (tmem). *>
fn RandomGraph random_graph(ulong seed)
{
	XorShift rng = { seed * 0x9E3779B97F4A7C15 | 1 };
	sz num_nodes = 1 + rng.range(40);
	NodeSize[] nodes = mem::temp_array(NodeSize, num_nodes);
	foreach (v, &n : nodes)
	{
		float w = 40.0f + (float)rng.range(160);
		float h = 30.0f + (float)rng.range(120);
		*n = { nid((ulong)v), { w, h } };
	}
	sz num_edges = rng.range(2 * num_nodes + 1);
	EdgeKey[] edges = mem::temp_array(EdgeKey, num_edges);
	foreach (&k : edges)
	{
		NodeId a = nid((ulong)rng.range(num_nodes));
		NodeId b = nid((ulong)rng.range(num_nodes));
		sz out = rng.range(4);
		sz in = rng.range(4);
		*k = { a, out, b, in };
	}
	return { nodes, edges };
}

fn LayoutEntry[] random_entries(RandomGraph* g)
{
	LayoutEntry[] out = mem::temp_array(LayoutEntry, g.nodes.len);
	foreach (i, n : g.nodes) out[i] = { n.id, layout_node::new(n.size).socket_padding(8).inputs(4).outputs(4) };
	return out;
}

fn GLayout layout_random(ulong seed, egui::Direction flow)
{
	RandomGraph g = random_graph(seed);
	return egui_graph::layout(tmem, random_entries(&g), g.edges, lp(flow));
}

fn bool random_never_overlaps(RandomGraph* g, GLayout* l)
{
	Rect[] rects = mem::temp_array(Rect, g.nodes.len);
	foreach (i, n : g.nodes) rects[i] = rect::from_min_size(l.get(n.id)!!, n.size);
	return no_overlap(rects);
}

fn void random_graphs_are_total_and_deterministic() @test
{
	for (ulong seed = 0; seed < 50; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout l = layout_random(seed, LEFT_TO_RIGHT);
			assert(l.len() == g.nodes.len);
			assert(all_finite(&l));
			GLayout again = layout_random(seed, LEFT_TO_RIGHT);
			assert(egui_graph::layout_eq(&l, &again));
		};
	}
}

fn void random_graphs_never_overlap_nodes() @test
{
	for (ulong seed = 0; seed < 50; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout l = layout_random(seed, TOP_DOWN);
			assert(random_never_overlaps(&g, &l), "seed %d overlaps", seed);
		};
	}
}

fn void random_graphs_mirror_between_opposite_flows() @test
{
	for (ulong seed = 0; seed < 20; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout ltr = layout_random(seed, LEFT_TO_RIGHT);
			GLayout rtl = layout_random(seed, RIGHT_TO_LEFT);
			foreach (n : g.nodes)
			{
				Pos2 c_ltr = ltr.get(n.id)!! + n.size * 0.5f;
				Pos2 c_rtl = rtl.get(n.id)!! + n.size * 0.5f;
				assert(math::abs(c_rtl.x + c_ltr.x) < 1e-2f, "seed %d", seed);
				assert(math::abs(c_rtl.y - c_ltr.y) < 1e-2f, "seed %d", seed);
			}
		};
	}
}

<* As `layout_random`, but gives every node one of the four flow directions. *>
fn GLayout layout_random_mixed(ulong seed)
{
	RandomGraph g = random_graph(seed);
	XorShift rng = { seed * 0xD1B54A32D192ED03 | 1 };
	egui::Direction[4] flows = { LEFT_TO_RIGHT, RIGHT_TO_LEFT, TOP_DOWN, BOTTOM_UP };
	LayoutEntry[] nodes = random_entries(&g);
	foreach (&n : nodes) n.node = n.node.flow(flows[rng.range(4)]);
	return egui_graph::layout(tmem, nodes, g.edges, lp(TOP_DOWN));
}

fn void mixed_random_graphs_are_total_and_deterministic() @test
{
	for (ulong seed = 0; seed < 50; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout l = layout_random_mixed(seed);
			assert(l.len() == g.nodes.len);
			assert(all_finite(&l));
			GLayout again = layout_random_mixed(seed);
			assert(egui_graph::layout_eq(&l, &again));
		};
	}
}

fn void mixed_random_graphs_never_overlap_nodes() @test
{
	for (ulong seed = 0; seed < 50; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout l = layout_random_mixed(seed);
			assert(random_never_overlaps(&g, &l), "seed %d overlaps", seed);
		};
	}
}

<* The number of edges whose sockets line up across the flow, in a top-down layout of nodes with `sockets` evenly spaced sockets a side. *>
fn sz straight_edges(RandomGraph* g, sz sockets, float padding, GLayout* l)
{
	sz count = 0;
	foreach (k : g.edges)
	{
		if (k.a == k.b) continue;
		if (math::abs(socket_x(g, l, k.a, k.output, sockets, padding) - socket_x(g, l, k.b, k.input, sockets, padding)) < 0.5f) count++;
	}
	return count;
}

fn float socket_x(RandomGraph* g, GLayout* l, NodeId id, sz ix, sz sockets, float padding)
{
	Vec2 size;
	foreach (n : g.nodes)
	{
		if (n.id == id) size = n.size;
	}
	float[] offsets = egui_graph::evenly_spaced_cross_offsets(sockets, size.x, padding);
	return l.get(id)!!.x + (ix < offsets.len ? offsets[ix] : size.x * 0.5f);
}

fn void diamond_runs_straight_through_one_side() @test
{
	Vec2 size = { 100, 30 };
	LayoutEntry[4] nodes;
	foreach (v, &n : nodes) *n = { nid((ulong)v), layout_node::new(size).socket_padding(10).inputs(v == 3 ? 2 : 1).outputs(1) };
	EdgeKey[4] edges = { e(0, 0, 1, 0), e(0, 0, 2, 0), e(1, 0, 3, 0), e(2, 0, 3, 1) };
	GLayout l = egui_graph::layout(tmem, &nodes, &edges, lp(TOP_DOWN).straighten_edges(true));
	float column = at(&l, 1).x;
	assert(math::abs(at(&l, 0).x - column) < 1e-3f);
	assert(math::abs(at(&l, 3).x - column) < 1e-3f);
}

fn sz count_straight(bool straighten)
{
	sz total = 0;
	for (ulong seed = 0; seed < 50; seed++)
	{
		@pool()
		{
			RandomGraph g = random_graph(seed);
			GLayout l = egui_graph::layout(tmem, random_entries(&g), g.edges, lp(TOP_DOWN).straighten_edges(straighten));
			total += straight_edges(&g, 4, 8.0f, &l);
		};
	}
	return total;
}

fn void straightening_lines_up_more_sockets() @test
{
	sz before = count_straight(false);
	sz after = count_straight(true);
	assert(after > before, "%d straight edges, %d without", after, before);
}

// ----------------------------------------------------------------------------
// layout/acyclic.rs

<* Whether applying the reversals yields a graph admitting a topological order. *>
fn bool acyclic_after_reversal(sz num_nodes, IxPair[] edges)
{
	bool[] reversed = sugiyama::break_cycles(num_nodes, edges);
	sz[] indeg = mem::temp_array(sz, num_nodes);
	foreach (i, k : edges)
	{
		sz dst = reversed[i] ? k.src : k.dst;
		indeg[dst]++;
	}
	bool[] done = mem::temp_array(bool, num_nodes);
	sz visited = 0;
	bool progress = true;
	while (progress)
	{
		progress = false;
		for (sz v = 0; v < num_nodes; v++)
		{
			if (done[v] || indeg[v] != 0) continue;
			done[v] = true;
			visited++;
			progress = true;
			foreach (i, k : edges)
			{
				sz src = reversed[i] ? k.dst : k.src;
				sz dst = reversed[i] ? k.src : k.dst;
				if (src == v) indeg[dst]--;
			}
		}
	}
	return visited == num_nodes;
}

fn sz count_true(bool[] v)
{
	sz n = 0;
	foreach (b : v) if (b) n++;
	return n;
}

fn void dag_is_untouched() @test
{
	IxPair[4] edges = { { 0, 1 }, { 0, 2 }, { 1, 3 }, { 2, 3 } };
	assert(count_true(sugiyama::break_cycles(4, &edges)) == 0);
}

fn void two_cycle_reverses_one_edge() @test
{
	IxPair[2] edges = { { 0, 1 }, { 1, 0 } };
	assert(count_true(sugiyama::break_cycles(2, &edges)) == 1);
	assert(acyclic_after_reversal(2, &edges));
}

fn void three_cycle_reverses_one_edge() @test
{
	IxPair[3] edges = { { 0, 1 }, { 1, 2 }, { 2, 0 } };
	assert(count_true(sugiyama::break_cycles(3, &edges)) == 1);
	assert(acyclic_after_reversal(3, &edges));
}

fn void overlapping_cycles_become_acyclic() @test
{
	IxPair[7] edges = { { 0, 1 }, { 1, 2 }, { 2, 0 }, { 0, 3 }, { 3, 4 }, { 4, 0 }, { 2, 4 } };
	assert(acyclic_after_reversal(5, &edges));
}

fn void multi_edges_become_acyclic() @test
{
	IxPair[3] edges = { { 0, 1 }, { 0, 1 }, { 1, 0 } };
	assert(acyclic_after_reversal(2, &edges));
}

// ----------------------------------------------------------------------------
// layout/rank.rs

fn bool layers_are(sz[] got, sz[] want)
{
	if (got.len != want.len) return false;
	foreach (i, v : got) if (v != want[i]) return false;
	return true;
}

fn void chain() @test
{
	IxPair[3] edges = { { 0, 1 }, { 1, 2 }, { 2, 3 } };
	assert(layers_are(sugiyama::assign_layers(4, &edges), (sz[]){ 0, 1, 2, 3 }));
}

fn void diamond() @test
{
	IxPair[4] edges = { { 0, 1 }, { 0, 2 }, { 1, 3 }, { 2, 3 } };
	assert(layers_are(sugiyama::assign_layers(4, &edges), (sz[]){ 0, 1, 1, 2 }));
}

fn void source_pulled_toward_successors() @test
{
	IxPair[3] edges = { { 0, 1 }, { 1, 2 }, { 3, 2 } };
	assert(layers_are(sugiyama::assign_layers(4, &edges), (sz[]){ 0, 1, 2, 1 }));
}

fn void edges_always_point_to_deeper_layers() @test
{
	IxPair[6] edges = { { 0, 2 }, { 1, 2 }, { 2, 3 }, { 1, 3 }, { 3, 4 }, { 0, 4 } };
	sz[] layer = sugiyama::assign_layers(5, &edges);
	foreach (k : edges) assert(layer[k.src] < layer[k.dst]);
}

// ----------------------------------------------------------------------------
// layout/order.rs

<* A graph of `num` nodes with sockets anchored at node centres (tmem). *>
fn CGraph cgraph(sz num, CEdge[] edges)
{
	float[] size_main = mem::temp_array(float, num);
	float[] size_cross = mem::temp_array(float, num);
	foreach (&v : size_main) *v = 10.0f;
	foreach (&v : size_cross) *v = 10.0f;
	CEdge[] es = mem::temp_array(CEdge, edges.len);
	es[..] = edges[..];
	return {
		.size_main = size_main,
		.size_cross = size_cross,
		.in_anchors = mem::temp_array(float[], num),
		.out_anchors = mem::temp_array(float[], num),
		.edges = es,
	};
}

fn ProperGraph proper(CGraph* cg)
{
	IxPair[] pairs = mem::temp_array(IxPair, cg.edges.len);
	foreach (i, k : cg.edges) pairs[i] = { k.src, k.dst };
	bool[] reversed = mem::temp_array(bool, pairs.len);
	sz[] layer = sugiyama::assign_layers(cg.size_main.len, pairs);
	return sugiyama::build_proper(cg, reversed, layer);
}

fn void long_edges_split_with_dummies() @test
{
	CGraph cg = cgraph(3, { { 0, 0, 1, 0 }, { 1, 0, 2, 0 }, { 0, 0, 2, 0 } });
	ProperGraph g = proper(&cg);
	assert(g.num_real == 3);
	assert(g.pos.len == 4);
	assert(g.segments.len == 4);
	assert(g.edge_dummies.len == 3);
	assert(g.edge_dummies[0].len == 0 && g.edge_dummies[1].len == 0);
	assert(g.edge_dummies[2].len == 1 && g.edge_dummies[2][0] == 3);
}

fn void barycenter_uncrosses_node_order() @test
{
	CGraph cg = cgraph(4, { { 0, 0, 3, 0 }, { 0, 0, 2, 0 }, { 1, 0, 2, 0 } });
	ProperGraph g = proper(&cg);
	sugiyama::minimize_crossings(&g);
	assert(sugiyama::count_crossings(&g) == 0);
}

fn void port_ranks_disambiguate_socket_order() @test
{
	CGraph cg = cgraph(3, { { 0, 1, 1, 0 }, { 0, 0, 2, 0 } });
	float[2] anchors = { -10, 10 };
	cg.out_anchors[0] = &anchors;
	ProperGraph g = proper(&cg);
	assert(sugiyama::count_crossings(&g) == 1);
	sugiyama::minimize_crossings(&g);
	assert(sugiyama::count_crossings(&g) == 0);
	assert(layers_are(g.layers[1], (sz[]){ 2, 1 }));
}

fn void crossed_parallel_sockets_counted() @test
{
	float[2] anchors = { -5, 5 };
	CGraph crossed = cgraph(2, { { 0, 0, 1, 1 }, { 0, 1, 1, 0 } });
	crossed.out_anchors[0] = &anchors;
	crossed.in_anchors[1] = &anchors;
	ProperGraph g = proper(&crossed);
	assert(sugiyama::count_crossings(&g) == 1);
	CGraph straight = cgraph(2, { { 0, 0, 1, 0 }, { 0, 1, 1, 1 } });
	straight.out_anchors[0] = &anchors;
	straight.in_anchors[1] = &anchors;
	g = proper(&straight);
	assert(sugiyama::count_crossings(&g) == 0);
}

fn void sweeps_never_worsen_crossings() @test
{
	CGraph cg = cgraph(6, { { 0, 0, 3, 0 }, { 0, 0, 4, 0 }, { 1, 0, 5, 0 }, { 1, 0, 3, 0 }, { 2, 0, 4, 0 }, { 2, 0, 5, 0 } });
	ProperGraph g = proper(&cg);
	sz before = sugiyama::count_crossings(&g);
	sugiyama::minimize_crossings(&g);
	assert(sugiyama::count_crossings(&g) <= before);
}

// ----------------------------------------------------------------------------
// layout/place.rs

fn ProperGraph proper_minimized(CGraph* cg)
{
	ProperGraph g = proper(cg);
	sugiyama::minimize_crossings(&g);
	return g;
}

fn float[] padded_sizes(ProperGraph* g, float[] sizes)
{
	float[] all = mem::temp_array(float, g.pos.len);
	all[:sizes.len] = sizes[..];
	return all;
}

fn void chain_with_offset_sockets_aligns_anchors() @test
{
	CGraph cg = cgraph(3, { { 0, 0, 1, 0 }, { 1, 0, 2, 0 } });
	float[1] in_a = { -10 };
	float[1] out_a = { 10 };
	foreach (i, &v : cg.size_cross)
	{
		*v = 30.0f;
		cg.in_anchors[i] = &in_a;
		cg.out_anchors[i] = &out_a;
	}
	ProperGraph g = proper_minimized(&cg);
	float[] size_cross = padded_sizes(&g, cg.size_cross);
	float[] x = sugiyama::assign_cross(&g, size_cross, 25.0f, true);
	assert(math::abs(x[1] - x[0] - 20.0f) < 1e-3f);
	assert(math::abs(x[2] - x[1] - 20.0f) < 1e-3f);
}

fn void layers_respect_minimum_separation() @test
{
	CGraph cg = cgraph(6, { { 0, 0, 3, 0 }, { 0, 0, 4, 0 }, { 1, 0, 3, 0 }, { 1, 0, 5, 0 }, { 2, 0, 4, 0 }, { 2, 0, 5, 0 } });
	foreach (&v : cg.size_cross) *v = 40.0f;
	ProperGraph g = proper_minimized(&cg);
	float[] size_cross = padded_sizes(&g, cg.size_cross);
	float node_gap = 25.0f;
	float[] x = sugiyama::assign_cross(&g, size_cross, node_gap, true);
	foreach (layer : g.layers)
	{
		for (sz i = 0; i + 1 < layer.len; i++)
		{
			float min_sep = sugiyama::separation(g.num_real, size_cross, node_gap, layer[i], layer[i + 1]);
			assert(x[layer[i + 1]] - x[layer[i]] >= min_sep - 1e-3f);
		}
	}
	foreach (v : x) assert(math::is_finite(v));
}

fn void main_axis_bands_separated_by_layer_gap() @test
{
	CGraph cg = cgraph(3, { { 0, 0, 1, 0 }, { 1, 0, 2, 0 } });
	cg.size_main[0] = 10.0f;
	cg.size_main[1] = 30.0f;
	cg.size_main[2] = 20.0f;
	ProperGraph g = proper_minimized(&cg);
	float[] size_main = padded_sizes(&g, cg.size_main);
	float[] main = sugiyama::assign_main(&g, size_main, 50.0f);
	assert(main[0] == 5.0f);
	assert(main[1] == 10.0f + 50.0f + 15.0f);
	assert(main[2] == 10.0f + 50.0f + 30.0f + 50.0f + 10.0f);
}

// ----------------------------------------------------------------------------
// layout/route.rs

fn void route_graph(float[<2>] blocker_pos, PlacedNode[3]* nodes, EdgeKey[1]* edges, float[1]* offset)
{
	(*offset)[0] = 25.0f;
	*nodes = {
		{ nid(0), { 0, 0 }, layout_node::new({ 100, 50 }).output_offsets(offset) },
		{ nid(1), blocker_pos, layout_node::new({ 100, 100 }) },
		{ nid(2), { 300, 0 }, layout_node::new({ 100, 50 }).input_offsets(offset) },
	};
	*edges = { e(0, 0, 2, 0) };
}

fn void blocked_edge_dodges_around_node() @test
{
	PlacedNode[3] nodes;
	EdgeKey[1] edges;
	float[1] offset;
	route_graph({ 150, -25 }, &nodes, &edges, &offset);
	EdgeRoutes routes = egui_graph::route_edges(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	Pos2[] route = routes.route(e(0, 0, 2, 0), 0)!!;
	Rect blocker = rect::from_min_size({ 150, -25 }, { 100, 100 });
	assert(route.len > 0);
	foreach (wp : route) assert(!blocker.contains(wp), "waypoint inside the blocker");
}

fn void clear_edge_has_no_route() @test
{
	PlacedNode[3] nodes;
	EdgeKey[1] edges;
	float[1] offset;
	route_graph({ 150, 200 }, &nodes, &edges, &offset);
	EdgeRoutes routes = egui_graph::route_edges(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(routes.is_empty());
}

fn void route_degenerate_edges_are_total() @test
{
	PlacedNode[3] nodes;
	EdgeKey[1] unused;
	float[1] offset;
	route_graph({ 150, -25 }, &nodes, &unused, &offset);
	EdgeKey[2] edges = { e(0, 0, 0, 0), e(9, 0, 2, 0) };
	EdgeRoutes routes = egui_graph::route_edges(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(routes.is_empty());
}

fn void route_deterministic() @test
{
	PlacedNode[3] nodes;
	EdgeKey[1] edges;
	float[1] offset;
	route_graph({ 150, -25 }, &nodes, &edges, &offset);
	EdgeRoutes a = egui_graph::route_edges(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	EdgeRoutes b = egui_graph::route_edges(tmem, &nodes, &edges, lp(LEFT_TO_RIGHT));
	assert(a.equals(&b));
}

// ----------------------------------------------------------------------------
// layout_from_sizes and the owning results

fn void layout_from_sizes_and_free() @test
{
	NodeSize[3] nodes = { { nid(0), { 100, 50 } }, { nid(1), { 100, 50 } }, { nid(2), { 100, 50 } } };
	NodePair[2] edges = { { nid(0), nid(1) }, { nid(1), nid(2) } };
	GLayout l = egui_graph::layout_from_sizes(mem, &nodes, &edges, LEFT_TO_RIGHT);
	defer l.free();
	assert(l.len() == 3);
	assert(at(&l, 0).x < at(&l, 1).x && at(&l, 1).x < at(&l, 2).x);
	LayoutEntry[3] tall = tall_middle_nodes();
	EdgeKey[3] tall_edges = { e(0, 0, 1, 0), e(1, 0, 2, 0), e(0, 1, 2, 1) };
	RoutedLayout r = egui_graph::layout_routed(mem, &tall, &tall_edges, lp(LEFT_TO_RIGHT));
	defer r.free();
	assert(r.routes.len() == 1);
}
