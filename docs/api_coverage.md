# egui.c3l public API coverage vs Rust egui (main, shallow clone 2026-12-21) and egui_plot (emilk/egui_plot main)

## Method

- Rust side: every `pub fn/struct/enum/trait/type/const/static` in each crate's `src/` (excluding `pub(crate)`, test modules, and methods inside `impl Trait for X` blocks), with the owning type taken from the enclosing inherent `impl` block. Struct `pub` fields, trait methods and enum variants of the most-used types were checked separately (section "Fields, trait methods and variants").
- C3 side: `fn/macro Type.method(`, free `fn/macro`, `struct/enum/alias/typedef/interface/faultdef/bitstruct`, `const`, and struct members, scoped to the C3 module(s) that port each crate (egui is also allowed to match epaint, epaint to match emath/ecolor; egui-winit is matched against the shared `egui_winit` module and the backends egui_win32/x11/cocoa/glfw/sdl3).
- Status: **present** = exact `Type.method` / type / sub-module constructor (`<snake_type>::name`) exists; **partial** = the name exists in C3 but as a struct field (builder `_` field or public member), on another type, or as a free function, so it needs a manual look; **missing** = nothing found. For `Vec2`/`Pos2`/`Color32`/`Rgba` methods that C3 native vectors already give (`length`, `dot`, `min`, `max`, `floor`, `.r/.g/.b/.a`, `.yx`, ...) the item counts as present.
- Coverage % = (present + 0.5 x partial) / items. Counts include many low-level `pub` items (font internals, slider_core, pass_state, winit glue), so the percentage understates coverage of the commonly used API; the "High" lists are the useful view.
- Priority is set by a heuristic: High = Ui/Context(common)/Response/Painter/widgets/containers/layouts/text/DnD/Atoms/Popup/Tooltip/Modal/Sides, the core emath/ecolor/epaint value types, Plot/PlotUi/items, Table/Strip, App/Frame/NativeOptions; Low = plugins, font rasterizer/provider internals, `_for(viewport)` variants, debug/inspection UIs, renderer/winit glue; Medium = the rest.
- AccessKit (crates `accesskit` 0.25.2 and `accesskit_consumer` 0.39.2) was scanned on 2026-12-22 (accesskit_consumer rescanned after the text-range, subtree and iterator ports) with the same rules against `src/accesskit` (modules `accesskit` and `accesskit_consumer`); the `Node` property getters and setters that Rust generates with macros are not seen by the scan (they are all ported, see the AccessKit section).
- egui was rescanned on 2026-12-23 with a visibility rule (methods of types that are not `pub` in Rust are not counted). egui_dock, egui_graph, egui_webview and egui_kittest are not in `cov.py`; their rows were updated by hand on 2026-12-23 from the partial items that were ported (see each section).
- egui_kittest (the test harness) was scanned on 2026-12-22 against `src/egui_kittest` (see the egui_kittest section); the methods of the external `kittest` crate's `Queryable` / `By` / `NodeT` that egui_kittest re-exports are listed there but not counted. egui_demo_lib was used only to choose priorities.

The raw data is in `cov.json` next to this file; the scripts are in `tools/` (cov.py, show.py, gen.py, fields.py). They are not checked into the repository: they live in an agent scratchpad with the reference clones (`egui-ref`, `plot-ref`), and run as `python tools/cov.py <dir with cov.json> <repo>/src`.

## Summary

| Rust crate | C3 module(s) | public items | present | partial | missing | coverage | missing High | notable gaps |
|---|---|---|---|---|---|---|---|---|
| emath | emath | 337 | 337 | 0 | 0 | 100% | 0 | none: the marker traits `One` and `Real` are the compile-time macro modules `emath::one` / `emath::real` (2026-12-22) |
| ecolor | ecolor | 117 | 117 | 0 | 0 | 100% | 0 | none (`r()/g()/b()/a()` are the native swizzles) |
| epaint | epaint | 524 | 524 | 0 | 0 | 100% | 0 | none (counts only items reachable from the crate root; see the epaint section) |
| egui | egui | 2093 | 2080 | 7 | 6 | 99.5% | 0 | none portable: only Rust-only language features (marker traits, serde, the `LoadError` enum vs faults) and `scroll_area::State`, which is `ScrollState` (an alias named `State` would clash with `egui_winit::State`). (2026-12-23) The 41 methods of crate-private Rust types (`pub(crate)` / private structs such as `PluginsOrdered`, `TouchState`, `Region`, `ResizeInteraction`) are no longer counted. AccessKit is ported (2026-12-22: `Context.enable_accesskit`, `PlatformOutput.accesskit_update`, action requests; see the AccessKit section). Multi-viewport (`ViewportState`, per-viewport passes, deferred/immediate viewports) is ported (re-scanned 2026-12-22, see the egui section) |
| egui_extras | egui_extras | 150 | 150 | 0 | 0 | 100% | 0 | none: SVG (pure C3 parser/rasterizer instead of resvg), WebP and JPEG (pure C3 decoders) and the syntect API (on the built-in tokenizer) are ported too. 8 items of the `pub(crate)` types `DatePickerPopup`/`DecodeCache` are not public and not counted |
| egui_plot | egui_plot | 401 | 401 | 0 | 0 | 100% | 0 | none (deviations listed in the egui_plot section) |
| eframe | eframe | 137 | 136 | 0 | 1 | 99% | 0 | (re-scanned 2026-12-22) only `Result<T>` (C3 cannot alias an optional type). The winit/Android/web-DOM items (`EventLoopBuilderHook`, `UserEvent`, `winit_window`, `as_any_mut`, `android_app`, web `glow_options`/`wgpu_options`, `EmbeddedViews::container`) are ported onto the C3 backends and egui.js; 58 items that are `pub` inside eframe's private modules are not public and not counted (see the eframe section) |
| egui_glow | egui_glow | 34 | 34 | 0 | 0 | 100% | 0 | none (`EguiGlow` is generic over the egui_glfw / egui_sdl3 window; `EguiGlow::new` is `EguiGlow.init`; see the egui_glow section) |
| egui-wgpu | egui_wgpu | 67 | 67 | 0 | 0 | 100% | 0 | `Painter` has a surface per viewport (multi-viewport, 2026-12-22); `TopmostVisual`/`TopmostVisualError` are ported (DirectComposition device/target/visual through COM vtables), but `create_surface` fails with `CREATE_SURFACE_ERROR` because wgpu-native 0.19 cannot make a surface from a composition visual, and `Painter` falls back to the window surface (see the egui-wgpu section) |
| (none: egui-ash style) | egui_vulkan | n/a | | | | n/a | 0 | no Rust crate in the egui repo; renderer API modelled on egui-wgpu's `Renderer` and egui-ash's `CallbackFn`. Meshes, `Primitive` CLEAR rects and paint callbacks (`CallbackFn` + `callback_fn::new`, `CallbackContext`, optional `prepare` step) are drawn (2026-12-22); see the egui_vulkan / egui_web section |
| (none: C3 std::gfx) | egui_gfx | n/a | | | | n/a | 0 | no Rust crate: a window/input backend over the C3 standard library's `std::gfx` (RGFW-based), in the role of winit + egui-winit like egui_glfw / egui_sdl3; `eframe::WindowBackend.GFX` (2026-12-22). One window per process; see the egui_gfx section |
| (none: eframe web painter) | egui_web + web/egui.js | n/a | | | | n/a | 0 | no Rust crate (egui_web is deprecated upstream; eframe's web painter is egui-wgpu / egui_glow). Meshes and paint callbacks (`CallbackFn`, run synchronously from egui.js with `paintCallbackContext()`) are drawn with WebGPU and WebGL2 (2026-12-22); `Primitive` CLEAR rects are still skipped |
| egui-winit | egui_winit + egui_win32/x11/cocoa/glfw/sdl3 | 62 | 62 | 0 | 0 | 100% | 0 | none. AccessKit (2026-12-22): `State.init_accesskit` takes an `AccessKitAdapter` (Windows: `egui_win32::AccessKitWin32` on accesskit_windows; Linux: `egui_x11::AccessKitX11` on accesskit_unix; made by `Window.init_accesskit`; macOS: `accesskit_macos::WinitAdapter`, installed by egui_cocoa's `Window.init`), `State.on_accesskit_action_request`. winit itself is replaced by the five backends, which implement the `egui_winit::WinitWindow` / `ClipboardBackend` interfaces. Win32, X11 and Cocoa now cover what winit does on each OS (IME, hovered and dropped files, LOCKED grab with raw motion, custom cursors, clipboard images, XRandR monitors); the remaining NOT_SUPPORTED entries are GLFW / SDL3 API limits or ones winit shares (see the egui-winit section) |
| egui_system_font_provider | egui_system_font_provider | 5 | 5 | 0 | 0 | 100% | 0 | none; font lookup uses static per-OS family tables instead of fontique's OS fallback APIs (see the egui_system_font_provider section) |
| egui_inspection | egui_inspection | 45 | 45 | 0 | 0 | 100% | 0 | none: `Plugin::setup` enables AccessKit and `Response::Tree` carries the frame's AccessKit `TreeUpdate` as rmp_serde MessagePack (2026-12-22; see the egui_inspection section) |
| egui_kittest | egui_kittest | 163 | 162 | 1 | 0 | 99.7% | 0 | the harness, queries, input simulation and snapshots are ported (a CPU renderer by default; queries run on egui's AccessKit tree through `accesskit_consumer::Tree`), plus `kittest.toml` (a TOML subset parser), the painted vertical-alignment and missing-glyph checks, video recording (2026-12-22: an animated PNG written by the port's own APNG encoder instead of an MP4 through ffmpeg; PNG frames optional), the headless wgpu renderer (feature `EGUI_WGPU`), `LazyRenderer` and eframe apps (feature `EGUI_KITTEST_EFRAME`). Partial: only `SnapshotResult` (C3 cannot alias an optional type). `RecordingError` is a struct with Rust's variant data (2026-12-23); see the egui_kittest section |
| accesskit | accesskit | 87 | 87 | 0 | 0 | 100% | 0 | none (`Rect::union` is `Rect.union_`, `union` being a C3 keyword); the full schema, `Node` with every property, `TreeUpdate`, `ActionRequest`, and rmp_serde-compatible MessagePack for `TreeUpdate`/`ActionRequest` (see the AccessKit section) |
| accesskit_consumer | accesskit_consumer | 220 | 220 | 0 | 0 | 100% | 0 | none: everything is ported, including the text ranges (`consumer_text.c3`: `Position`, `TextRange`, `WeakTextRange`, `RangePropertyValue`, the `NodeRef` text-selection methods and inherited text attributes), subtrees/grafts (`FullNodeId`, `TreeIndexMap`, `locate`, `node_by_tree_local_id`, `subtree_root`, `locate_node`) and (2026-12-22) the 6 iterator types (`consumer_iterators.c3`: `ChildIds`, `FollowingSiblings`, `PrecedingSiblings`, `FilteredChildren`, `FollowingFilteredSiblings`, `PrecedingFilteredSiblings`, allocation-free with `next()`/`next_back()`/`len()`; the `NodeRef` methods with the Rust names still collect into slices, the `*_iter` methods return the iterators). `NodeRef.id()`, `TreeState.root()`/`focus()`/`is_host_focused()` and `Tree.state()` are methods as in Rust (the fields are `id_`, `root_`, `focus_`, `is_host_focused_`, `state_`) |
| accesskit_windows | accesskit_windows (+ egui_win32 glue) | 10 | 10 | 0 | 0 | 100% | 0 | none (2026-12-22): the UI Automation adapter, `Adapter`, `QueuedEvents`, `SubclassingAdapter` and every provider of the crate (all the control patterns Rust implements, the text pattern on `consumer_text.c3`); `WindowHandle` lives in a private Rust module and is `Hwnd` here, not counted. Rust has no Scroll / Grid / Table patterns, so neither does the port. Wired into egui_win32 (`Window.init_accesskit`) and eframe (see the accesskit_windows section) |
| accesskit_unix | accesskit_unix (+ egui_x11 glue) | 17 | 17 | 0 | 0 | 100% | 0 | none (2026-12-22): the public API (`Adapter` with `new`/`set_root_window_bounds`/`update_if_active`/`update_window_focus_state`) and the 13 zbus interface objects of `atspi/interfaces` (the 12 with a `new`, plus `ApplicationInterface`) (`NodeAccessibleInterface`, `RootAccessibleInterface`, `ApplicationInterface`, `ActionInterface`, `CacheInterface`, `ComponentInterface`, `DocumentInterface`, `EditableTextInterface`, `HyperlinkInterface`, `ImageInterface`, `SelectionInterface`, `TextInterface`, `ValueInterface`, each with its `new` in its sub-module and the methods / properties of the Rust impl, atspi_interfaces.c3) are ported; bus.c3 routes each call to them as zbus's object server does. Bus discovery, `Socket.Embed`, the AT-SPI cache, events and the worker thread on libdbus-1 (loaded at run time). Wired into egui_x11 and eframe on Linux (see the accesskit_unix section) |
| accesskit_atspi_common | accesskit_atspi_common (src/accesskit_unix) | 230 | 229 | 0 | 1 | 99.6% | 0 | (re-scanned 2026-12-22) everything is ported except `Result<T>` (C3 cannot alias an optional type: fallible functions return `T?` and fail with the `Error` faults). `Error` is `alias Error = fault` over the excuses `DEFUNCT`, `UNSUPPORTED_INTERFACE`, ...; `Action` and `Rect` (+ `rect::INVALID`) keep their Rust names (qualify them as `accesskit_atspi_common::Rect` where `accesskit` is also imported); the event enums with data are tagged structs (`CacheEvent`, `Property`, inside `Event` / `ObjectEvent`), `WindowEvent` / `DocumentEvent` are enums; `ActionHandlerNoMut` / `ActionHandlerWrapper` and `adapter::with_wrapped_action_handler` are ported; the `map_*` closures (`PlatformNode.map_children`, `PlatformRoot.map_children` / `map_child_ids` / `map_descendants` / `map_descendant_cache_nodes`) take a callback + `void* user` (the list-returning `children` / `child_ids` / `descendant_cache_nodes` remain); `Adapter.id()`, `PlatformNode.id()` / `adapter_id()` are methods (fields `id_`, `adapter_id_`). `simplified` (`Accessible`, `Cache`, `EventData`, `Event` as `SimplifiedEvent`) is ported (atspi_simplified.c3). See the accesskit_unix section |
| accesskit_macos | accesskit_macos (+ egui_cocoa glue) | 15 | 15 | 0 | 0 | 100% | 0 | none (2026-12-22): the NSAccessibility adapter, `Adapter`, `QueuedEvents`, `SubclassingAdapter`, `add_focus_forwarder_to_window_class` and every method of the node elements, on the Objective-C runtime. **Type-checked only, never run on a Mac**; its platform-independent logic is tested on every OS. Wired into egui_cocoa and eframe (see the accesskit_macos section) |
| egui_dock | egui_dock | 245 | 244 | 0 | 1 | 99.6% | 0 | (2026-12-22, egui_dock 0.23.0) everything is ported: the data model (`DockState{Tab}`, `Surface`, `Tree`, `Node`, `LeafNode`, `SplitNode`, the index and path types, `WindowState`, `Translations`, `TabDestination` / `TabInsert`, `Style`, the `TabViewer{Tab}` interface, text persistence) and the UI (`DockArea` with all its builder options, `show_inside`, the tab bars, floating windows, separators, drag and drop, `AllowedSplits`, the `utils`). (2026-12-23) `Error` is `alias Error = fault` over its five data-less variants' faults, with `error_to_string` (Rust's messages), and the getters `LeafNode::rect` / `tabs`, `SplitNode::rect`, `WindowState::dragged` keep the Rust names (the fields are `rect_` / `tabs_` / `dragged_`). Missing: `Result` (C3 cannot alias an optional type). C3 extensions: `DockArea.show(ctx)`, `DockArea.pointer_pass_through` and a pass-through central node (`DockState.enable_central_node`, `DockArea.central_pass_through`) for overlays, and docking a floating window by dragging it, as in Dear ImGui (`DockArea.window_drag_docks`, `DockState.move_leaf`) (see the egui_dock section) |
| egui_graph | egui_graph | 209 | 207 | 2 | 0 | 99.5% | 0 | (2026-12-22, egui_graph 0.19.1) everything is ported: the `Graph` widget with all its builder options and defaults, `View`, `GraphTempMemory` and the graph memory helpers (`id`, `with_graph_memory`, `is_node_selected`), `Show` / `NodesCtx` / `EdgesCtx`, `EdgeInProgress`, `GraphResponse`, snapping (`snap_f32` / `snap_pos` / `snap_vec`) and alignment (`align_nodes`, `AlignTargets`, `Alignment`, `AlignBy`), `node` (`Node`, `NodeId`, `NodeCtx`, `NodeResponse`, `EdgeEvent`, `FramedResponse`, `StaticNodeResponse`, `default_frame`), `edge` (`Edge`, `EdgeShape`, `EdgeResponse`, `EdgePaintCtx`), `socket` (`SocketKind`, `SocketResponses`, `SocketLayout`, `SocketGrid`, `socket_padding`), `bezier`, `paint` and the `layout` feature (`layout`, `layout_routed`, `layout_from_sizes`, `route_edges`, `LayoutNode`, `LayoutParams`, `EdgeRoutes`). Partial: `Graph::DEFAULT_ALIGN_THRESHOLD` / `DEFAULT_ALIGN_GUIDE_STROKE` (Rust `Option<f32>` / `Option<Stroke>` consts that are `None`; C3 has no optional constants, so they are the default `false` of the `has_align_threshold` / `has_align_guide_stroke` flags that stand for the `Option`). `NodeResponse::inner_mut` is a method (2026-12-23: a `void**` to the inner value). Not ported: the `serde` derives (see the egui_graph section) |
| egui_webview | egui_webview | 107 | 104 | 3 | 0 | 99% | 0 | (2026-12-22, egui_webview 0.3.0) everything is ported: `WebView` (builder, `show`, `keep_alive`, the commands), `WebViews` (`new`, `with_factory`, `update`), `WebViewInstance` (all 22 methods), `Runtime`, `Url` (a WHATWG-style parser instead of the `url` crate), `WebViewSource`, `WebViewEvent`, `PageStatus`, `PageStyle` / `Css` / `JavaScript`, `PageTrust`, `PageLoadError` / `PageCrashError`, `WebError`, `WebBackend`, `CommandKind`, the `Backend` (19 methods) and `PageWidget` interfaces, `EmbeddedWidget`, `is_supported`, `platform::win32::apply_wgpu_configuration` (a no-op). Native backends: WebView2 on Windows (COM vtables; WebView2Loader.dll or the installed Evergreen runtime; tested with a real page), WKWebView on macOS (type-checked only), WebKitGTK on Linux (dlopen; Rust has only CEF there), and CEF on every native platform (`new_cef`, `new_cef_with_options`, `Runtime::with_cef_options`, `run_cef_subprocess`, `cef_status`, `cef_install_ui` with its download and install; libcef loaded at run time, off-screen rendering into an egui texture; tested on Windows with a real page). Partial: `Error`, `CefError`, `CefInstallError`: Rust's variants carry data (`CefNotInstalled { searched }`, `Backend(Arc<dyn Error>)`, `UnsupportedScheme { url }`, `CacheDir { dir, err }`, `Initialize { exit_code, cache_dir }`, `Io { action, path, err }`, `Download { url, err }`, `CutOff { url, downloaded, total }`, `WrongSha1 { url, sha1 }`, ...), and here they are faults, which carry none; porting the data needs a detail struct filled at about 70 raise sites over WebView2, WKWebView, WebKitGTK and CEF (two of them can't be run here), not done yet. See the egui_webview section |
| **total** | | 5275 | 5253 | 13 | 9 | 99.7% | | |
| epaint_default_fonts | (bundled in epaint fonts) | 0 fns | | | | n/a | | font bytes only; C3 ships its own default fonts via `font_definitions_default()` |

## Top high-priority gaps (expected C3 shape)

C3 shapes follow the port's conventions: constructors in a `snake_type::` sub-module, builders return `Self` by value with `_`-suffixed fields, closures become `fn(..., void* user)` lambdas plus a `user` argument, `Option<T>` becomes `T?`.

1-26. **egui** (Popup, Tooltip, Modal, Sides, Atoms, drag and drop, UiBuilder, RichText, Ui/Response methods, Context style/theme/zoom/input/drag/animation, image loading, IdTypeMap, Memory, Window/Resize, ScrollArea, TextEdit, Slider/DragValue formatting and RangeSlider, menus, ComboBox/CollapsingState, Layout/Frame/Area/Panel/Grid, InputState/PointerState, Key/CursorIcon/Event/ViewportCommand, ViewportBuilder): done (2026-12-22), see the egui section.
27. **egui_extras tables and strips**: done (2026-12-21): `TableBuilder`/`Table`/`TableBody`/`TableRow`/`Column`, `StripBuilder`/`Strip`/`Size`, see the egui_extras section.
28. **egui_plot items and plot options**: done (2026-12-21): every item, `Legend`, axis hints, formatters, grid spacers, linked axes/cursors, box zoom, `PlotBounds`, `PlotMemory`, see the egui_plot section.
29. **eframe**: done (2026-12-22): `CreationContext`/`AppCreator`, `NativeOptions.viewport: ViewportBuilder` and every other field, `run_native_ext`/`create_native`/`run_ui_native`, `App.logic/ui/raw_input_hook/output_hook`, `Frame.storage_mut/gl/wgpu_render_state`, all `WebOptions` fields but the renderer configs, `try_get_value`, `APP_KEY`, see the eframe section.
30. **Custom paint callbacks per renderer**: done (2026-12-22) for every renderer: glow (`egui_glow::CallbackFn`), wgpu (`egui_wgpu::Callback`/`CallbackTrait`/`CallbackResources`), Vulkan (`egui_vulkan::CallbackFn`: paint inside egui's render pass with the viewport/scissor set, optional `prepare` before it; `CallbackContext` gives the command buffer and renderer) and web (`egui_web::CallbackFn`: egui.js runs it synchronously with the viewport/scissor set; the app's own JS imports, passed with `run(url, { imports })`, draw through `paintCallbackContext()`). Remaining: the web painter skips `Primitive` CLEAR rects.

Also notable (Medium): `Scene`, `Theme`/`ThemePreference`, `gui_zoom`, `Undoer`, `CompletionPopup`, the debug UIs and `EmbeddedView` (`PlatformOutput.embedded_views`) are done (2026-12-22).

## Rule violations in the existing C3 code (fixed)

All the violations found in the review have been fixed; the old names were removed without aliases.

1. **Color-like types**: `ecolor::Hsva` and `HsvaGamma` are `typedef ... = float[<4>]` (x = h, y = s, z = v, w = a, with `h()`/`s()`/`v()` getters).
2. **Optionals instead of bool + out-parameter**: `TextureAtlas.take_delta` and `Fonts.font_image_delta` return `ImageDelta?` (`epaint::NO_DELTA`), `FontFile.glyph_box` returns `int[4]?` (`ttf::NO_OUTLINE`), and the renderer helpers `egui_glow::clip_rect_to_scissor`, `egui_vulkan::clip_rect_to_scissor` and `egui_wgpu::scissor_rect` return the rectangle or `NOTHING_VISIBLE`. `Frame.storage()` returns `Storage?` (`eframe::NO_STORAGE`).
3. **Constructors in `type::` sub-modules**: `stroke::new`, `corner_radius::same`, `margin::same`/`symmetric`, `font_id::*`, `text_format::simple`, `layout_job::*`, `ccursor_range::*`, `mesh::new`/`with_texture`, `color_image::*`, `font_definitions::default_`/`system`, `ui::new`, `layer_id::*`, `event::*`, `viewport_command::*`, `spacing::default_`, `interaction::default_`, `style::default_`, `visuals::dark`/`light`, `rich_text::new`, `id::new`/`from_int`, `rect::*`, `rangef::*`, `rect_transform::from_to`, `rgba::from_white_alpha`, `tessellator::new`, `date::new`/`from_days`/`today`, `plot::new`, `line::new`, `plot_points::*`. `default` is a C3 keyword, so Rust's `default()` is `default_()`.
4. **Methods instead of free functions**: tooltips are `Response.show_tooltip_text`/`show_tooltip_ui`; popups are `Popup` (`popup::from_response(...).show(...)`); menus are `MenuBar` (`menu_bar::new().ui(...)`), `MenuButton` and `Ui.menu_button`; `fade_shape` is `Shape.multiply_opacity`; `tessellate_shapes` is `Tessellator.tessellate_shapes`; `egui_plot::auto_color`, `paint_axis` and `paint_hover` are `@private`.
5. **Traits as interfaces**: `eframe::Storage` (implemented by `FileStorage` natively and `LocalStorage` on the web; `App.save(Storage)`, `get_value`/`set_value` take the interface; `remove` is `remove_string`), `egui::TextBuffer` (implemented by `DString`), `egui::BytesLoader`/`ImageLoader`/`TextureLoader` (`Context.add_*_loader`; egui_extras' `FileLoader`, `HttpLoader`, `ImageCrateLoader` and `GifLoader` implement them; `HttpFetcher` is the pluggable transport), and `egui_plot::PlotItem` (implemented by every plot item; `PlotUi.add`). `egui::Plugin` and `WidgetWithState` are still missing (see the gaps above).
6. **Shape**: `Context` state is read through `input()`, `memory()`, `output()`, `fonts()` and `tex_manager()` and changed with `input_mut`/`memory_mut`/`output_mut` (lambdas with `void* user`). `InnerResponse` and `ScrollAreaOutput` have `inner` (the `user` pointer the lambda filled in), and `ScrollAreaOutput` has `id`. `Response.union_with` is `Response.union_` (`union` is a keyword). Remaining deviations: `NativeOptions` flattens the `ViewportBuilder` fields, and `Painter`/`Response` expose some fields that are methods in Rust.

## Fields, trait methods and variants of key types

Note (2026-12-22): the egui rows below (Style, Visuals, Spacing, Interaction, Options, RawInput, PlatformOutput, ViewportInfo, InputState, Memory, ViewportBuilder, Response, TextEditOutput, ScrollAreaOutput, TextBuffer, Plugin, Event, ViewportCommand, CursorIcon, Key) predate the egui port and are stale: all of those fields, variants and trait methods are now ported (AccessKit's `accesskit_update` and `AccessKitActionRequest` too, 2026-12-22), except `PlatformOutput.embedded_views`.

Struct `pub` fields / trait methods / top-level enum variants checked against the C3 struct members, interface methods or enum values (a builder method of the same name counts).

- NativeOptions (eframe\eframe.c3): 16/18; missing: event_loop_builder, android_app (winit-only)
- WebOptions (eframe\web.c3): 9/9 (2026-12-22: `glow_options`, `wgpu_options` accepted for API parity, see the eframe section)
- Style (egui\style.c3): 8/17; missing: override_font_id, override_text_valign, drag_value_text_style, number_formatter, wrap_mode, hover_highlight, debug, url_in_tooltip, scroll_animation
- Visuals (egui\style.c3): 27/38; missing: text_options, weak_text_alpha, ime_composition, text_edit_bg_color, code, grid, table, handle_shape, interact_cursor, image_loading_spinners, numeric_color_space
- Spacing (egui\style.c3): 20/21; missing: extra_text_line_spacing
- Interaction (egui\style.c3): 7/8; missing: tooltip_grace_time
- Options: C3 type missing; rust 15: dark_style, light_style, theme_preference, fallback_theme, sync_window_theme, zoom_factor, zoom_with_keyboard, quit_shortcuts, tessellation_options, repaint_on_widget_change, max_passes, screen_reader, warn_on_id_clash, input_options, reduce_texture_memory
- RawInput (egui\data\input.c3): 7/12; missing: viewport_id, safe_area_insets, hovered_files, dropped_files, system_theme
- PlatformOutput (egui\data\output.c3): 3/10; missing: commands, cursor_image, events, accesskit_update, num_completed_passes, request_discard_reasons, embedded_views
- ViewportInfo (egui\data\input.c3): 5/13; missing: parent, events, native_pixels_per_point, monitor_size, monitor_refresh_rate, inner_rect, outer_rect, occluded
- FullOutput (egui\data\output.c3): 5/5; missing: 
- InputState (egui\input_state.c3): 12/13; missing: raw
- PointerState (egui\input_state.c3): 0/0; missing: 
- Memory (egui\memory.c3): 1/4; missing: options, caches, to_global
- ViewportBuilder: C3 type missing; rust 31: title, app_id, position, inner_size, min_inner_size, max_inner_size, clamp_size_to_monitor_size, fullscreen, maximized, resizable, transparent, decorations, icon, active, visible, fullsize_content_view, movable_by_window_background, title_shown, titlebar_buttons_shown, titlebar_shown, has_shadow, drag_and_drop, taskbar, close_button, minimize_button, maximize_button, window_level, mouse_passthrough, window_type, override_redirect, monitor
- Response (egui\response.c3): 6/9; missing: interact_pointer_pos_or_nan, intrinsic_size_or_nan, flags
- TextEditOutput: C3 type missing; rust 6: response, galley, galley_pos, text_clip_rect, state, cursor_range
- ScrollAreaOutput (egui\containers\scroll_area.c3): 3/5; missing: inner, id
- WidgetVisuals (egui\style.c3): 6/6; missing: 
- Selection (egui\style.c3): 2/2; missing: 
- TextFormat (epaint\text\text_types.c3): 14/14; missing: 
- LayoutJob (epaint\text\text_types.c3): 9/9; missing: 
- Galley (epaint\text\text_types.c3): 8/8; missing: 
- TessellationOptions (epaint\tessellator.c3): 14/14; missing: 
- FontDefinitions (epaint\text\font_definitions.c3): 2/2; missing: 
- App (eframe\eframe.c3): 10/11; missing: as_any_mut (`WebRunner.app_mut($Type)` checks the interface's typeid instead)
- Storage (eframe\storage.c3): 4/4
- Widget (egui\ui.c3): 1/2; missing: boxed
- TextBuffer: C3 type missing; rust 22: is_mutable, as_str, insert_text, delete_char_range, char_range, byte_index_from_char_index, char_index_from_byte_index, clear, replace_with, take, insert_text_at, decrease_indentation, delete_selected, delete_selected_ccursor_range, delete_previous_char, delete_next_char, delete_previous_word, delete_next_word, delete_surrounding_chars, delete_paragraph_before_cursor, delete_paragraph_after_cursor, type_id
- Plugin: C3 type missing; rust 8: debug_name, setup, on_exit, on_begin_pass, on_end_pass, input_hook, output_hook, on_widget_under_pointer
- PlotItem: C3 type missing; rust 14: shapes, initialize, name, color, highlight, highlighted, allow_hover, geometry, bounds, base, base_mut, id, find_closest, on_hover
- Event (C3 struct + EventKind enum: COPY CUT PASTE TEXT KEY POINTER_MOVED MOUSE_MOVED POINTER_BUTTON POINTER_GONE ZOOM MOUSE_WHEEL WINDOW_FOCUSED): 12/19 present; missing: PasteImage, MiddleClickPaste, ModifiersChanged, Rotate, Ime, Touch, AccessKitActionRequest
- ViewportCommand (C3 struct + ViewportCommandKind: CLOSE TITLE INNER_SIZE MINIMIZED MAXIMIZED FULLSCREEN START_DRAG BEGIN_RESIZE DECORATIONS FOCUS): 10/37; missing: CancelClose, Transparent, Visible, OuterPosition, MinInnerSize, MaxInnerSize, ResizeIncrements, Resizable, EnableButtons, SetMonitor, WindowLevel, Icon, IMERect, IMEAllowed, IMEPurpose, RequestUserAttention, SetTheme, ContentProtected, CursorPosition, CursorGrab, CursorVisible, MousePassthrough, Screenshot, RequestCut, RequestCopy, RequestPaste, RequestPaintWhileHidden
- Shape (epaint\shape.c3, ShapeKind enum): 14/14
- CursorIcon (C3 enum, egui/data/output.c3): 18/35 present; Rust variants: Default, None, ContextMenu, Help, PointingHand, Progress, Wait, Cell, Crosshair, Text, VerticalText, Alias, Copy, Move, NoDrop, NotAllowed, Grab, Grabbing, AllScroll, ResizeHorizontal, ResizeNeSw, ResizeNwSe, ResizeVertical, ResizeEast, ResizeSouthEast, ResizeSouth, ResizeSouthWest, ResizeWest, ResizeNorthWest, ResizeNorth, ResizeNorthEast, ResizeColumn, ResizeRow, ZoomIn, ZoomOut
- Key (C3 enum, egui/data/input.c3): present through F12 (~79/145); Rust variants: ArrowDown, ArrowLeft, ArrowRight, ArrowUp, Escape, Tab, Backspace, Enter, Space, Insert, Delete, Home, End, PageUp, PageDown, Copy, Cut, Paste, Colon, Comma, Backslash, Slash, Pipe, Questionmark, Exclamationmark, OpenBracket, CloseBracket, OpenCurlyBracket, CloseCurlyBracket, Backtick, Minus, Period, Plus, Equals, Semicolon, Quote, Num0, Num1, Num2, Num3, Num4, Num5, Num6, Num7, Num8, Num9, A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z, F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12, F13, F14, F15, F16, F17, F18, F19, F20, F21, F22, F23, F24, F25, F26, F27, F28, F29, F30, F31, F32, F33, F34, F35, BrowserBack, BrowserForward, BrowserRefresh, BrowserSearch, BrowserHome, BrowserFavorites, BrowserStop, MediaPlayPause, MediaTrackNext, MediaTrackPrevious, MediaStop, AudioVolumeMute, AudioVolumeDown, AudioVolumeUp, LaunchMail, LaunchApp1, LaunchApp2, ShiftLeft, ShiftRight, ControlLeft, ControlRight, AltLeft, AltRight, SuperLeft, SuperRight, IntlBackslash, CapsLock, NumLock, ScrollLock, PrintScreen, Pause, Menu, Fn, Eject, Help, Power, Sleep, Clear

# Per-crate detail

Rust items are listed by owning type; `::name` = associated function without `self` (constructor -> C3 sub-module function), `const`/`struct`/`enum`/`trait`/`type` = item kind.

## emath

Public items scanned: 337 (the `#[test]` helpers and the sealed `mod private` trait `FloatImpl` are not counted). Present: 337 (19 via native vector ops), partial: 0, missing: 0 (re-scanned 2026-12-22).
Re-scanned 2026-12-21. For emath and ecolor `tools/cov.py` also accepts the C3 mappings listed below (alias types, `type::` sub-modules, keyword `_` suffixes, field getters, native vector methods, traits as methods or macro modules).

How the C3 port maps what is not a plain `Type.method`:

- **Native vectors**: `Vec2`/`Pos2` are one alias of `float[<2>]`, so a method on one is a method on the other. The builtin vector methods are Rust's `length`, `length_sq`, `dot`, `distance`, `distance_sq`, `floor`, `round`, `ceil`, `clamp`, `lerp`, `.yx`. Rust's component-wise `Vec2::min/max(other)` is `math::min(a, b)` / `a.at_most(b)` (the builtin `v.min()` is the reduction, Rust `min_elem`); Rust's `Vec2::angle()` is `angle_rad()` (the builtin `angle(other)` takes the name).
- **Associated items** live in `type::` sub-modules: `vec2::ONE`, `vec2::new`, `pos2::NAN`, `rect::everything_right_of`, `rangef::NAN`, `rot2::from_angle`, `ts_transform::from_scaling`, `rect_transform::identity`, `align2::new`, `vec2b::TRUE`, `rect_align::TOP_START` / `MENU_ALIGNS` / `find_best_align`, `easing::ALL`, `history::new{T}`, `ordered_float::new{T}`. `Align`/`Align2` constants stay at the crate root (`emath::LEFT_TOP`).
- **Keywords**: `Rect::union` / `Rangef::union` are `union_` (also `|` for Rect), `Vec2b::any` is `any_`.
- **Getters that are fields**: `Align2::x()/y()`, `RectAlign::parent()/child()`, `RectTransform::from()/to()` (C3 does not allow a method named like a field).
- **Operators**: `Rot2 * Vec2`, `Rot2 * Rot2`, `Rot2 * f32`, `f32 * Rot2`, `Rot2 / f32`, `TSTransform * Pos2|Rect|TSTransform`, `RectTransform * Pos2`, `Rect * f32`, `Rect / f32`, `Rect | Rect`, `Rangef * f32`, `Align2[i]`, `Align2 == Align2`, `RectAlign == RectAlign`, `OrderedFloat == / <`.
- **Generics**: `History<T>` is the generic module `emath::history {Type}` (`History{float}`, `history::new{float}(min_len, max_len, max_age)`, `free()`), with `iter()` / `values()` as `foreach`-able views; `OrderedFloat<T>` is `emath::ordered_float {Type}`.
- **Traits**: `NumExt` = the `emath::at_least` / `at_most` macros and `Vec2.at_least/at_most`; `Numeric` = the macros in `emath::numeric` (`integral`, `min`, `max`, `to_f64`, `from_f64`); `Float` = `float.ord()` / `double.ord()`; `GuiRounding` = `round_ui`, `floor_ui`, `round_to_pixels`, `round_to_pixel_center` on `float`, `double`, `Vec2` and `Rect`.
- **Option/closures**: `Option` returns are Optionals with `emath::NOTHING_TO_LERP`, `NOT_ENOUGH_DATA` (History) or `NO_CANDIDATES` (`find_best_align`); `interpolation_factor` takes an `EasingFn` lambda `fn float(float t, void* user)` plus `user`.

### Marker traits `One` and `Real` (2026-12-22)

Rust uses them only as generic bounds (`lerp`, `remap`, `Rangef`...). C3 has no trait bounds: generic macros are
duck-typed, so a bound becomes a compile-time predicate that a `@require` contract can check. `emath::one` has
`implemented($Type)` (float and double, like Rust's impls) and `of($Type)` (Rust `One::ONE`); `emath::real` has
`implemented($Type)` and `@is_real(#x)`. Test: `test_one_and_real_traits` (`tests/emath_test.c3`).

## ecolor

Public items scanned: 117 (`test_srgba_conversion` is a `#[test]` and is not counted; it is ported as a test in `tests/ecolor_test.c3`). Present: 117 (8 via native vector swizzles), partial: 0, missing: 0.

- `Color32::r()/g()/b()/a()` and `Rgba::r()/g()/b()/a()` are the swizzles `.r .g .b .a` (C3 rejects a vector method named like a swizzle). `to_tuple` returns `char[<4>]` / `float[<4>]` (no tuples in C3).
- `Color32 + Color32` (saturating) and `Color32 * Color32` (gamma-space) are `Color32.add` / `Color32.mul`: operators cannot be overloaded on the builtin `char[<4>]`, whose own `+` wraps.
- `HexColor` is `struct { HexColorKind kind; Color32 value; }` (Rust's variants `Hex3/Hex4/Hex6/Hex8` are `hex_color::hex3(c)`...), parsed with `hex_color::from_str` (requires `#`) / `from_str_without_hash`, printed with `%s` or `to_string(allocator)`. `ParseHexColorError` is `alias ParseHexColorError = fault` with the faults `ecolor::MISSING_HASH`, `INVALID_HEX_LENGTH`, `INVALID_HEX_DIGIT`. `color32::from_hex` keeps accepting a missing `#`.
- `Color32::from_rgba_unmultiplied_const` is an ordinary function (C3 cannot run it at compile time).
- Behavioural difference, not an API gap: Rust's `Color32` now premultiplies alpha in gamma space (`from_rgba_unmultiplied`, `to_srgba_unmultiplied`, `From<Rgba>`); the C3 port keeps the earlier linear-space premultiplication that its renderers were written against.

## epaint

Public items scanned: 524. Present: 524, partial: 0, missing: 0.
Re-scanned 2026-12-21. Only items reachable from the crate root are counted: anything in a `pub mod` chain, or re-exported by `pub use` (by name or by `module::*`). Items in private modules that are not re-exported are not counted (`FontsImpl`, `FaceStore`, `Family`, `FontFace`, `GlyphAtlas`, `GalleyCache`, `StyledMetrics`, `Paragraph`, the private `precomputed_vertices`/`blob_serde` modules, ...). Macro-generated `impl $Type` blocks (`ByteIndex`/`CharIndex`) are counted once per type. epaint uses the emath/ecolor matching rules described above, plus fields of an `inline` member and the documented rename `TexturesDelta::free` -> `free_id`. Struct `pub` fields were checked separately: every public struct has all of Rust's fields.

How the C3 port maps what is not a plain `Type.method`:

- **Associated items** are in `type::` sub-modules: `shape::dashed_line`, `rect_shape::filled`, `path_stroke::NONE`, `corner_radius::same`, `margin_f32::symmetric`, `color_image::example`, `texture_options::NEAREST_REPEAT`, `layout_job::simple`, `ccursor::end_of_str`, `galley::concat`, `font_definitions::builtin_font_names`, `glyph_rasterizer::new`, `tessellator::new`, `path::rounded_rectangle`, and so on. The older crate-root constants (`STROKE_NONE`, `CORNER_RADIUS_ZERO`, `TEXTURE_LINEAR`, `TESSELLATION_OPTIONS_DEFAULT`, ...) are kept.
- **Enums with data** are tagged unions: `Shape` (`ShapeKind` NOOP, VEC, CIRCLE, ELLIPSE, LINE_SEGMENT, PATH, BAND, RECT, TEXT, MESH, QUADRATIC_BEZIER, CUBIC_BEZIER, CALLBACK, CLEAR), `Primitive` (MESH, CALLBACK, CLEAR), `ColorMode` (SOLID, or UV with `fn Color32(Rect, Pos2, void* user)`), `ImageData`, `FontFamily` (PROPORTIONAL, MONOSPACE, NAME), `HintingTarget`, `FontColorTransferFunction`.
- **Closures** are fn pointers plus `void* user`: `ColorMode` UV, `Path.fill_with_uv`, `for_each_flattened_with_t`, `shape_transform::adjust_colors`, `PaintCallback`, `GlyphRasterizer`, `color_image::from_gray_iter` (the lambda returns a fault to end the iterator).
- **Traits**: `FontProvider` is an `interface` (implemented by `FontDefinitions` and `FnFontProvider`); `ByteRangeExt`/`CharRangeExt` are methods on the `ByteRange`/`CharRange` structs plus `byte_range::full`/`char_range::full`; `IntoTag` is the macro `tag::into_tag`.
- **Generics**: `Mutex<T>`/`RwLock<T>` are `epaint::mutex {Type}` / `epaint::rw_lock {Type}` (`lock`/`unlock`, `read`/`write`, and `@lock`/`@read`/`@write` scoped macros). `util::hash` and `util::hash_with(value, Hasher)` return `ulong`; the hasher is FNV-1a, not ahash.
- **Arc/Rc**: `Arc<Galley>` is `Galley*`. `Arc<Mesh>` is a `Mesh` value. `TextureHandle` holds a `TextureManager*`, with `clone` (retain) and `free` (Rust `Drop`). `Blob` is a reference-counted byte buffer.
- **Options and panics** are optionals and faults: `TextureAtlas.take_delta` / `Fonts.font_image_delta` (`NO_DELTA`), `TextureManager.meta` (`TEXTURE_NOT_ALLOCATED`), `color_image::*` size checks (`IMAGE_SIZE_MISMATCH`), `GlyphRasterizer` (`NOT_RASTERIZED`), `FontProvider.font_for` (`NO_FONT`). `Option<f32>` fields use NaN or 0 for `None` (`TextFormat.line_height`, the cursor `h_pos`), and `Option<char>` uses 0 (`TextWrapping.overflow_character`).
- **Names C3 forbids** (a method named like a field): `TexturesDelta::free` is `free_id`, `FontData::tweak(self, ..)` is the `tweak` field, `Galley::intrinsic_size` is the method and `intrinsic_size_` the field, and `ImageData/ColorImage::size` (deprecated in Rust) is the `size` field.
- **Operators**: `CornerRadius`, `CornerRadiusF32`, `Margin`, `MarginF32` and `AllocInfo` arithmetic; `Rect ± Margin/MarginF32`; `ByteIndex`/`CharIndex`/`CCursor ± sz`; `ColorImage[[x, y]]`; `==` on the value types.

Behaviour differences from Rust (not API gaps):

- Text has no full shaper (harfrust), hinting, variable-font instancing, sub-pixel binning or color glyph tables. Text is split into grapheme clusters (simplified UAX #29) with GPOS `kern`-feature or legacy `kern`-table pair kerning, but there are no GSUB ligatures (emoji ZWJ sequences and flags draw as separate glyphs) and no mark attachment or Unicode composition (`e\u0301` draws without its accent). `font_hinting`, `subpixel_binning`, `hinting_target` and `coords` are stored and compared but have no effect. There is no platform font discovery: the `FontProvider` registry works, but nothing finds system fonts on demand. The galley cache splits paragraphs like Rust.
- `TessellationOptions.parallel_tessellation` has no effect (single thread).
- An all-zero `ClippedShape.transform_after_tessellation` means identity. Build `ClippedShape` with `clipped_shape::new`.
- The mutex deadlock detector (a 10 s timeout) is always on. In Rust it is on only in debug builds.
- `TextureManager` ids start at `Managed(1)`; the Context uploads the font atlas as `Managed(0)`.

## Test parity (emath / ecolor / epaint)

Every Rust `#[test]` in the emath, ecolor and epaint crates (2026-12-22, same Rust checkout) was ported to a C3 test
with the same name, or skipped for a reason C3 can't meet. 141 Rust tests: 130 ported, 11 skipped.

| Crate | Rust tests | ported | skipped | C3 file |
|---|---|---|---|---|
| emath | 21 | 21 | 0 | `tests/emath_test.c3` |
| ecolor | 14 | 14 | 0 | `tests/ecolor_test.c3` (`hex_color!` tests use the runtime `color32::from_hex`) |
| epaint (outside `text/`) | 46 | 39 | 7 | `tests/epaint_core_test.c3` |
| epaint `text/` | 60 | 56 | 4 | `tests/epaint_text_test.c3` |

Skipped:

- mutex.rs `rwlock_write_write_reentrancy`, `rwlock_write_read_reentrancy`, `rwlock_read_write_reentrancy`,
  `rwlock_read_foreign_read_write_reentrancy`: `#[should_panic]` deadlock-detection tests. The C3 lock aborts the
  process after its timeout, and the C3 test runner cannot expect a panic.
- text_layout.rs `missing_glyph_policy_panic_without_fonts`, `missing_glyph_policy_panic_without_fonts_includes_whitespace`,
  `missing_glyph_policy_panic_with_fonts`: `#[should_panic]`; `MissingGlyphPolicy.PANIC` aborts.
- rect_shape.rs `rect_shape_size`, shape.rs `shape_size`: they check Rust's memory layout (56 / 64 bytes). In C3,
  `RectShape.brush` is stored inline (`Maybe{Brush}`) instead of Rust's `Option<Arc<Brush>>`, so the sizes are 88 / 104.
- font_face.rs `default_location_with_and_without_coordinates_is_the_same`: tests skrifa's private `same_location`;
  C3 has no variable-font location type.

Adaptations: `test_split_paragraphs` compares every galley field with a 0.05 tolerance instead of Rust's `{:#.1?}`
debug string. `test_hsv_roundtrip` is `#[ignore]` in Rust but runs here (about 4 s). `test_round_to_decimals_with_large_precision`
uses `int::max` for `usize::MAX`.

Behaviour fixed to match Rust while porting:

- ecolor: `Color32` is premultiplied in gamma space (it was linear space): `from_rgba_unmultiplied`,
  `to_srgba_unmultiplied`, `to_rgba`, `Rgba.to_color32`, `from_white_alpha`, the `rgba::from_srgba_*` constructors,
  `Rgba.to_hsva` and the HSV hue wrapping.
- emath: `best_in_range_f64` (smart aim) is a faithful port; `round_to_decimals` formats and parses like Rust;
  `Rect.area` clamps negative sides to zero; `Rect.distance_to_pos`, `distance_sq_to_pos` and `signed_distance_to_pos`
  return infinity for negative rects.
- epaint text: font scale is `size / units_per_em` (text was about 11% too small); ascent, descent and line gap
  are rounded like Rust's `styled_metrics`, and families with no font use Rust's `without_font` metrics; the font-tweak
  y offset is rounded; the synthetic tofu glyph is cached; grapheme clusters, combining marks and letter spacing
  follow Rust's run segmentation; the galley cache splits paragraphs; GPOS kerning (Ubuntu-Light has no `kern` table).

## Test parity (egui / eframe / egui_extras)

Every inline Rust `#[test]` in `src/` of the egui, eframe and egui_extras crates (2026-12-22, same Rust checkout) was
ported to a C3 test with the same name, or skipped for a reason C3 can't meet. egui_extras' `tests/table_sizing.rs`
(no egui_kittest) is ported too. egui_plot has no Rust tests. The egui tests under `crates/egui/tests/` and the
egui_kittest snapshot tests of egui_extras (`tests/syntax_highlighting.rs` 1, `table_resize_line.rs` 2,
`table_style.rs` 10) belong to the egui_kittest port (see the egui_kittest section). Four `#[test]` matches in egui (context.rs, memory/mod.rs,
style/mod.rs, ui.rs) are `// Deliberately not a #[test]` compile-time `assert_send_sync` consts, not tests.

| Crate | Rust tests | ported | skipped | C3 file |
|---|---|---|---|---|
| egui: context, id, id_salt, id_type_map, memory, animation, callstack, hit_test, class, data, load, response, interaction | 55 | 50 | 5 | `tests/egui_rust_core_test.c3` |
| egui: embedded_view, text_cursor_state, label_text_selection, text_buffer, completion, widget_text, atoms | 27 | 25 | 2 | `tests/egui_rust_text_test.c3` |
| egui: scroll_physics, wheel_state, scroll_area, window, frame, aligned, range_slider, slider_core, drag_value, widgets, image | 29 | 29 | 0 | `tests/egui_rust_widgets_test.c3` |
| eframe | 10 | 6 | 4 | `tests/eframe_rust_test.c3` |
| egui_extras `src/` | 27 | 26 | 1 | `tests/egui_extras_rust_test.c3` |
| egui_extras `tests/table_sizing.rs` | 5 | 5 | 0 | `tests/egui_extras_rust_test.c3` |

Total: 153 Rust tests, 141 ported, 12 skipped. Names that clash between Rust files get the Rust module as prefix:
`image_loader_check_support`, `svg_loader_check_support`.

Skipped:

- context.rs `test_root_ui_while_borrowed_panics`: `#[should_panic]` on Rust's `RefCell` "already borrowed".
- id_salt.rs `debug_format_tuple_source`: C3 has no tuples or derived `Debug` to build `IdSalt::new(("foo", 7))` from.
- id_type_map.rs `test_mix_serialize`, `test_serialize_generations`, `test_serialize_gc`: serde/ron (`persistence`);
  the C3 `IdTypeMap` stores `any` values and has no generic serialization.
- label_text_selection.rs `viewport_passes_only_clean_up_their_own_label_selection`: not ported yet; child viewport
  passes exist now (see `tests/egui_viewport_test.c3`), but the label selection plugin state is not per viewport.
- widget_text.rs `ensure_small_widget_text`: asserts Rust's memory layout (`size_of::<WidgetText>() == size_of::<String>()`).
- epi.rs `try_get_value_stored_none`: round-trips `None::<u32>` through serde/RON; C3 `Storage` stores plain values.
- glow_integration.rs `context_attributes_end_with_compatibility_profile`, `create_first_context_stops_at_first_success`,
  `create_first_context_tries_every_fallback_and_returns_last_error`: glutin's context fallback list; the C3 OpenGL
  context comes from the GLFW / SDL3 backends.
- image_loader.rs `check_plugin_support`: `image::hooks::register_decoding_hook` of the `image` crate.

Adaptations: `test_zoom_factor_changed_after_the_first_pass` checks the C3 path (backends send the unzoomed size, so
it is never stale; with no size the previous rect is scaled); `test_response_size` checks `<= 128` bytes (C3 112,
Rust 88); the window restart tests round-trip `Memory` through `save_to_string` / `load` instead of ron;
`widgets_can_be_boxed` uses `boxed_widget::new`; `window_with_clipped_table_can_shrink` keeps one weaker check
(clip = false, truncate = true, remainder = true ends at 391 px, Rust < 200).

Behaviour fixed to match Rust while porting:

- egui `Context`: the viewport commands, repaint requests and platform output are reset before the plugins'
  `input_hook` (they were reset after it, losing what it sent); viewport commands sent outside a pass (from
  `output_hook`) are kept for the next pass; `Context.on_exit` notifies the plugins only once.
- egui `Area`: a non-movable interactable area senses clicks (Rust `Sense::CLICK`), so clicking brings it to the front.
- egui `Areas`: `set_state` marks the layer visible this pass, `layer_id_at` uses last-or-current visibility, and the
  per-pass flag is reset at the end of the pass.
- egui `Window`: every edge resizes (not only the corner grip); after a resize the window grows back to its content;
  the size methods (`default_size`, `min_size`, `max_size`, `fixed_size`, ...) set the outer size, as in Rust.
- egui `StyleArgs.has_class` also checks the parent Uis through `UiStack`.
- egui loaders: the newest bytes / image / texture loader is tried first.
- egui `Context.get_response` computes clicks, so `read_response(..).double_clicked()` works in the same pass.
- egui `ScrollArea`: allocates by Rust's `Prepared::end` rule (`auto_shrink`), no forced full width.
- egui style defaults: `resize_grab_radius_side` 3, `animation_time` 0.2, dark `CodeVisuals.bg_color` 48.
  (The tooltip gap stays 4.0: Rust's code uses 4.0, only its doc comment says 5.0.)
- egui `IdTypeMap.get_or_default` installs a drop function only for a `free()` without arguments.
- egui_extras `FileLoader`: Rust's `file://` uri to path rules (UNC hosts on Windows, percent-decoding fallback);
  `ImageCrateLoader` rejects `file://` uris with unsupported extensions.
- egui_extras `Table`: sizing-pass column widths, and same-pass double-click auto-size.
- eframe: a close request can be cancelled with `ViewportCommand::CancelClose`; the default egui window icon is set
  when the app sets none.
- epaint `FontFile.localized_name` returns a String owned by the caller (it returned a `DString` view that corrupted
  the heap when freed), and `FontData.variation_axes` no longer leaks or returns pool memory.

New API ported for the tests: `embedded_view` (`EmbeddedView`, `EmbeddedViewOutput`, `PlatformOutput.embedded_views`),
`id_source` (Id / IdSalt debug formatting in safe mode), `hit_test::hit_test` / `hit_test_on_close`, `callstack`,
`load::has_extension`, `warn_if_rect_changes_id`, egui_extras `file_loader` uri helpers.

## egui

Rescanned 2026-12-23: 2093 public items, 2080 present, 7 partial, 6 missing (99.5%). `tools/cov.py` now drops the
methods of types that are not `pub` in Rust (`pub(crate)` or private structs: `PluginsOrdered` 6, `TouchState` 5,
`Region` 4, `PluginHandle` 3, `Plugins` 3, `ResizeInteraction` 3, `PointerEvent` 3, `AnimationManager` 2, `Click` 2,
`FocusWidget` 2, `FixedCache` 2, `ViewportRepaintInfo`, `PossibleInteractions`, `SideResponse`, `InteractionState`,
`Focus`, `id_type_map::Element`: 41 items: 26 present, 12 partial and 3 missing); the egui partials before were 19
and the missing 9. What is left: `scroll_area::State` (6 partial + the type and `offset` missing, see below),
`LoadError` with `byte_size`, and the marker traits `AsId`, `AsIdSalt`, `SerializableAny`.

Before that: 2134 items scanned, 2086 present, 21 partial, 27 missing (coverage 98.2%; was 96.6% before that pass
with 2025 / 73 / 36, and 32% on 2026-12-21). With the scanner rules of before this pass the current code scores
2036 / 68 / 30 (97.0%): the rest of the gain comes from the egui scan rules below, which count names this port
already had. Every item that is not "present" is listed below with the reason.

Scan rules for egui (added to `tools/cov.py`, `status_egui`, 2026-12-22):

- A Rust `&self` getter `x()` whose name is also a field of the C3 struct is ported as `get_x()` with the same
  arguments and result (c3c rejects a method named like a field: "already has a field with the same name"). A
  Rust `&T` result is a `T*`, an `Option<T>` a `T?`. The field stays public. Rule documented in
  `src/egui/field_getters.c3`, which holds these getters (`Ui.get_id/get_style/get_ctx/get_painter`,
  `Painter.get_ctx/get_layer_id/get_clip_rect/get_opacity`, `Layout.get_main_dir/get_main_wrap/get_cross_align/
  get_cross_justify`, `Response.get_enabled`, `Area.get_id`, `PanelState.get_size`, `Memory.get_areas`,
  `RawInput.get_viewport`, `InputState.get_smooth_scroll_delta/get_pixels_per_point`, `PointerState.get_delta/
  get_velocity/get_press_origin`, `Style.get_text_styles`, `Visuals.get_window_fill/get_window_stroke/
  get_disabled_alpha`, `Image.get_source`, `ImageSource.get_uri`); `Popup.get_ctx` and `ScrollState.get_offset`
  already followed it.
- A Rust name that is a C3 keyword gets a trailing `_`: `Response.union_`, `Modifiers.any_`, `ScrollSource.any_`.
- A Rust static fn is looked up as a sub-module constructor before the field check (`Atom::grow` is `atom::grow`
  although `Atom` has a field `grow`; same for `AtomKind::text/image/paint/closure`, `TextEdit::multiline`,
  `ScrollStyle::floating`, `ScrollAnimation::duration`, `OpenUrl::new_tab`, `WidgetInfo::selected`,
  `DragAndDrop::payload`), and sub-module names are compared without underscores (`ccursor_range` for
  `CCursorRange`).
- Methods of an alias's target count for the alias (`frame::Prepared` = `FramePrepared`).

Ported 2026-12-22 (src/egui): Context style/theme/zoom/Options/OS, drag state, animation, repaint/multi-pass,
DragAndDrop, Plugin, caches, typed IdTypeMap, Memory focus/modal/areas, image loading (`try_load_*`, `SizeHint`);
the complete Key (145)/CursorIcon (35)/Event/ViewportCommand (37) sets, ViewportBuilder/ViewportId/IconData/WindowLevel,
KeyboardShortcut/ModifierNames, InputState/PointerState/touch/wheel state; Style/Visuals/Spacing/Interaction
fields and `*_ui` editors, widget styles and classes, RichText/WidgetText, Atoms/AtomLayout, Button/Checkbox/
RadioButton/Label/Image/Hyperlink/Separator/Spinner/ProgressBar; Slider/DragValue formatting (`ValueFormat`),
RangeSlider, color pickers, TextEdit + TextEditOutput/TextEditState/Undoer/CompletionPopup, text selection;
Ui (UiBuilder, UiStack, scope_builder, dnd, scrolling, close, widget shortcuts), Response, Painter, Layout, Grid,
Sides; Popup/Tooltip/Modal/menus (MenuBar, MenuButton, SubMenu, MenuConfig), Area, Window, Resize, Scene,
ScrollArea (show_rows/show_viewport, physics), panels, Frame, CollapsingHeader/CollapsingState, ComboBox, aligned.
Fixed: `Ui.next_auto_id` now hashes the auto-id salt (consecutive salts gave the same id).

Ported 2026-12-22 (second pass): the field-name getters above; `ImageSource.load`, `ClassName.as_str`, `TypeId`
(`alias` of `typeid`) with `type_id::of($Type)`, `scroll_target::new`, `frame_cache::new`, `frame_publisher::new`;
`TypedPluginHandle` / `TypedPluginGuard` with `lock` / `get` (module `egui::typed_plugin`, from
`Context.typed_plugin($Type)`; `lock` never blocks since the Context is single-threaded); `callstack::capture` (on
C3's `std::os::backtrace`, same filtering and format as Rust: user frames between `main` / `Context.run` and the
capture, egui and std frames removed); Rust's cross-widget `LabelSelectionState` (a `Plugin` registered by
`Context.init`); transformed-layer interaction; long touch; tooltips at the pointer; arrow-key focus; window
fade in/out by default; `Response.show_tooltip_ui` as Rust's popup below the widget. Tests:
`tests/egui_misc_api_test.c3` (12), `egui_interaction_api_test.c3` (8), `egui_selection_api_test.c3` (15),
`egui_focus_tooltip_api_test.c3` (7).

### Not ported (with reason)

- **Rust language features with no C3 counterpart**: the marker traits `AsId`, `AsIdSalt` (`Hash + Debug` bounds;
  C3 macros are duck-typed, as for emath's `One`/`Real`), `SerializableAny` (`Any + serde`; the C3 `IdTypeMap`
  stores plain values), and the `LoadError` enum with `byte_size` (AGENTS.md: errors are faults: `NO_IMAGE_LOADER`,
  `IMAGE_NOT_SUPPORTED`, `FORMAT_NOT_SUPPORTED`, `IMAGE_LOADING_FAILED`, declared with `excuse`).
- **`scroll_area::State`** (8 items: 6 partial, the type and `offset` missing): the type is `ScrollState`
  (constructors `scroll_state::load` / `default_`, methods `store`, `velocity`, `clamped_offset`, `unclamped_offset`,
  `overscroll`, `get_offset`). An `alias State = ScrollState` in `egui::scroll_area` was tried and removed: C3 imports
  sub-modules, so it made `State` ambiguous with `egui_winit::State` in every file that imports both. Re-checked
  2026-12-23: about 30 files (eframe, the five window backends, their AccessKit glue and tests) name
  `egui_winit::State` unqualified while importing egui, and so would apps that do the same, so the alias would be a
  breaking change for every backend user; not done.
- **Not public in Rust** (pub items of crate-private or private types): `PluginsOrdered` (6), `ResizeInteraction` (3),
  `PossibleInteractions`, `SideResponse`, `FocusWidget` (2), `Focus`, `id_type_map::Element`, and more; since
  2026-12-23 the scanner drops them (see the counts above).
- **`LoadError`** stays missing and `LoadError::byte_size` partial: the image and bytes loaders fail with faults, and
  none of them records the variant data (`detected_format`, the `Loading` message) that a `LoadError` struct would
  carry, so a struct with `byte_size` would be empty. Porting it means a detail out-parameter through the loaders
  and `Context.try_load_*`.

### Deviations

- Multi-viewport (ported 2026-12-22, `context.c3` / `context_api.c3` / `viewport.c3` / `memory.c3`): `ViewportState`
  (heap allocated) holds each viewport's class, builder, ids, deferred callback, `used`, `ViewportRepaintInfo`, queued
  commands and latest `ViewportInfo`. Rust reaches the current viewport through `viewport_stack`; this port keeps the
  current viewport's per-pass state in the existing `Context` fields (input, graphics, widgets, pass state, hits,
  output, root ui, ...) and swaps it with the `ViewportState` when another viewport's pass begins or a nested
  (immediate) pass ends; `Memory.swap_viewport` does the same for areas, interaction, focus and popups.
  `FullOutput.viewport_outputs` is Rust's `FullOutput::viewport_output` map; `FullOutput.viewport_output` stays as the
  ended viewport's output. `ViewportOutput.viewport_ui_cb` + `viewport_ui_user` is the deferred callback (Rust
  `Arc<DeferredViewportUiCallback>`). `Context.viewport()` returns `ViewportInfo*` here, so the Rust
  `Context::viewport`/`viewport_for` readers of `ViewportState` are `viewport_state`/`viewport_state_for`.
  Differences: immediate viewports report `ViewportClass.IMMEDIATE`; grand-children of a removed viewport are removed in
  the same pass (Rust: one pass later); non-root viewports get the root Ui id `"__root_ui"` + viewport id. Embedding
  (`set_embed_viewports(true)`, the default, or no immediate renderer) shows the viewport in a `Window` as in Rust.
- Hit testing is Rust's `hit_test::hit_test` (2026-12-22): `Context.compute_hits` tests all interactable layers in
  paint order through their transforms, and the closest widgets within `Style.interaction.interact_radius` get the
  click and the drag (`hit_test_on_close`). `Response.hovered` / `contains_pointer` come from the hover sets of
  Rust's `interaction::interact` (`HitInfo.hovered` / `contains_pointer`: the click and drag widgets plus the
  non-interactive widgets on top of them), and a press on a click-and-drag widget becomes a drag once the pointer
  leaves it. The rest of `interaction::interact` (potential click / drag ids, long touch) is the port's own code in
  `Context.begin_pass`; like Rust, the drag widget under a click widget (e.g. a scroll area under a button) is
  hovered too.
- `Image.get_source(ctx)` returns the source as given: the `Image` widget does not animate GIF/WebP frames, so
  there is no `uri#frame` selection.
- Image loading honours `SizeHint` (2026-12-22): `ImageSource.load`, `Context.try_load_texture` and
  `try_load_image` take one, `ImageLoader.load_sized` / `TextureLoader.load_sized` (`@optional`) receive it, the
  built-in texture loader keeps one texture per SVG uri and hint (Rust's `Bucket`), and `Image.load_for_size` asks
  for `ImageSize.hint(available_size, pixels_per_point)` and lays out at the source size
  (`ColorImage.source_size`). `Context.include_bytes` keeps the first bytes of a uri as in Rust
  (`forget_image` drops them). Test: `svg_texture_follows_size_hint` (`tests/egui_extras_test.c3`).
- `Context.run_logic` (Rust `Context::run_logic`) returns a `LogicOutput` (the platform output and viewport commands
  of a logic-only pass) and exposes the new input's viewport info (e.g. close requests) to the logic callback.
- `scroll_target::new` takes the axis: the C3 `ScrollTarget` holds both axes (Rust keeps one per axis).
- `TextEdit` prefix/suffix/hint are text, not atoms.
- Behaviour fixes (2026-12-22) that now match Rust: menu keyboard navigation (`menu_state::handle_keyboard`, `SubMenu.show`
  with `MenuState.open_item` instead of the Memory popup stack; a click outside closes nested menus), Space/Enter on a
  focused widget is a click (`Response.fake_primary_clicked_`), Ctrl-click is a secondary click on Mac
  (`Options.input_options`), widget visibility (`WidgetRect.visible()`, `Response.is_visible`; invisible widgets get no
  accessibility node), IME events in `TextEdit` (pre-edit painting, commit, `should_interrupt_composition`), the
  multipass PERF warning, font changes applied at the next pass, `InputState.wants_repaint_after` in `begin_pass`,
  integer `DragValue`s truncate, egui_extras tables read `Visuals.table`, `Layout::top_down`/`bottom_up` use
  `main_align = CENTER` (text centred in buttons), `Response.gained_focus` is `Memory.gained_focus`.
- Remaining differences from those fixes: the panel resize handle is resized through AccessKit
  Increment/Decrement/SetValue action requests, as in Rust, which has no arrow-key resizing;
  `add_font_provider`,
  `set_glyph_rasterizers` and `fonts_mut` still change the fonts at once (Rust queues them); the multipass warning only
  counts frames run through `Context.run`; `Ui.label_inputs_by`/`name_inputs` take a callback + `user` and return
  nothing, and `widget_count_in_layer`/`unnamed_inputs_added_since` are public (crate-private in Rust); middle-click
  paste (and its `interrupt_ime`) is not ported; `TextEdit` paints its cursor without checking viewport focus and does
  not pass its IME rects through the layer transform. (`ctx.input().options` being copied from
  `ctx.options().input_options` each pass is what Rust's `begin_pass` does too. The web runner honours
  `should_interrupt_composition` since 2026-12-22: `js_text_agent_interrupt` drops the text agent's composition.)
- Constructors that take Rust's `impl IntoAtoms` (`button::new`, `checkbox::new`, ...) are variadic macros.
- Port additions: `Response.on_disabled_hover_ui_at_pointer` / `on_disabled_hover_text_at_pointer`,
  `LabelSelectionState.any_hovered/is_dragging` (private in Rust).
- Styling framework (C3 extension, 2026-12-22, `src/egui/styling/`; not in Rust, so not counted above): CSS-like
  `StyleSheet`s with selectors by widget kind, class, id and state, cascading and inheritance through the Ui tree,
  gradients, multiple and inset shadows, per-side borders, nine-slice images, outlines and transitions; named themes
  and hot reload (`ThemeLibrary`). Widgets and containers call `Ui.style_widget` / `Ui.style_container`, which do
  nothing until a sheet is installed. See README "Styling framework".

## egui_extras

Public items scanned: 158, of which 8 belong to `pub(crate)` types (`DatePickerPopup::draw`, `DecodeCache::*`) and are not public API. Of the 150 public items, all 150 are present: 100%.

Ported (2026-12-21): `TableBuilder`/`Table`/`TableBody` (`row`, virtualized `rows`, `heterogeneous_rows` with a `float[]` and `heterogeneous_rows_iter` with a callback)/`TableRow`/`Column` (all sizing options, column resize by drag), `scroll_to_row`, `TableStyle` (lives in egui_extras because C3 `Visuals` has no table style); `StripBuilder`/`Strip`/`Size`/`Sizing`/`StripLayout`; `DatePickerButton` (all options, `format` through `Date.strftime`); syntax highlighting (`CodeTheme`, `highlight`, `code_view_ui`, the non-syntect tokenizer ported exactly); image decoding (PNG, BMP 1-32 bit incl. RLE, TGA incl. RLE/color-mapped, GIF incl. animation) in pure C3; loaders `FileLoader`, `HttpLoader` (`HttpFetcher` interface, `TcpHttpFetcher` for plain `http://`), `ImageCrateLoader`, `GifLoader` (`#n` frame URIs), `AnimatedImage`, `decode/encode_animated_image_uri`, `install_image_loaders`.

Ported (2026-12-22), the 18 items that needed Rust-only crates, in pure C3 (also on wasm32):
- **SVG**: `load_svg_bytes`, `load_svg_bytes_with_size` (with `SizeHint`, which this egui lacks, in `egui_extras::image`), `SvgLoader`, `SvgGlyph` and its 8 methods (`from_bytes`, `from_tree`, `with_height`, `with_baseline_offset`, `with_advance`, `with_color`, `rasterize`, `into_rasterizer`). `egui_extras::svg` replaces resvg/usvg/tiny-skia: an XML parser (comments, CDATA, DOCTYPE, entities, gzip `.svgz`), `svg`/`g`/`a`/`switch`/`use`/`symbol`/`path`/`rect`/`circle`/`ellipse`/`line`/`polyline`/`polygon`, all path commands incl. arcs, `viewBox`/`preserveAspectRatio`, transforms, units, fill/stroke (width, caps, joins, miter limit, dashes), fill rules, opacities (group opacity as a layer), linear/radial gradients (units, transform, spread, `href`), CSS colors, `style` attributes and simple `<style>` sheets; anti-aliased scanline fill with exact horizontal coverage on 16 sub-scanlines. Not supported: `text`, `image`, `pattern`, `clipPath`, `mask`, `marker`, `filter`, complex CSS selectors. On egui's own SVGs (ferris, logo, icon, heart) the output differs from resvg by under 1.1/255 on average (anti-aliasing; the logo's mask is ignored).
- **WebP**: `WebPLoader`, `WebP::byte_len`, `AnimatedImage::get_image_by_index` (the GIF and WebP `AnimatedImage`s are one C3 type). `egui_extras::webp` ports image-webp: lossy (VP8), lossless (VP8L), alpha (ALPH) and animation (ANIM/ANMF). `load_image_bytes` decodes WebP too (first frame).
- **JPEG** (not a Rust item, but `ImageCrateLoader` decodes it in Rust): `egui_extras::jpeg`, baseline and progressive Huffman JPEGs, grayscale/YCbCr (any sampling)/RGB/CMYK/YCCK, restart markers; output is byte-identical to libjpeg-turbo. Not supported: arithmetic coding, lossless, hierarchical, 12-bit; EXIF orientation is ignored.
- **syntect**: `SyntectSettings`, `highlight_with`, `SyntectTheme` (all 7 themes, `name`, `syntect_key_name`, `is_dark`, `syntect_theme::all`). There is no syntect: `SyntectSettings.ps` is a list of `Syntax` tokenizer rules (the built-in languages by default; add your own), the themes are the `.tmTheme` colors mapped onto the token types (`code_theme::from_syntect_theme`), and `.sublime-syntax`/`.tmTheme` files are not read.

### Not ported

- `https://` fails with `HTTPS_NOT_SUPPORTED` (no TLS in pure C3); `EhttpHttpFetcher` is replaced by `TcpHttpFetcher`; `RetainedImage` is no longer public in egui_extras.

### Deviations

- `TableRow.col` returns a `CellOutput` struct; `DragScroll.ON_TOUCH` behaves as "never" (no touch detection); `code_view_ui` is not selectable and highlighting is not memoized; `check_for_id_clash` is skipped.
- `SvgLoader.load_sized` rasterizes at the `SizeHint` egui asks for and caches one image per uri and hint (Rust's `(uri, SizeHint)` key); the hint-less `load` uses its `size_hint` field (default: the SVG's own size); `SvgGlyph.into_rasterizer` state is released by its `GlyphRasterizer.drop` callback (`free_svg_glyph_rasterizer`), which the owning `Fonts` calls (Rust: `Arc`); `SyntectTheme`/`CodeTheme` keep token formats, not a syntect theme.
- Tables needed additive egui changes in `src/egui/containers/scroll_area.c3`: `ScrollBarVisibility`, `DragScroll`, `ScrollSource`, `ScrollTarget`, `Ui.scroll_to_rect`, `Response.scroll_to_me`, `ScrollArea.scroll_bar_visibility/scroll_source/animated`.

## egui_plot

Public items scanned: 401. Present: 401. Missing: none.

Ported (2026-12-21): every item (`Line` with fill/gradient/styles, `HLine`/`VLine`, `Points`, `Polygon`, `Text`, `Arrows`, `Bars`/`Bar`/`BarChart` with `stack_on`, `BoxPlot`/`BoxElem`/`BoxSpread`, `PlotImage`, `Span`, `FilledArea`, `Heatmap`), each a `struct X (PlotItem)` added with `PlotUi.add` or the Rust-named `PlotUi` helpers; `Legend` (drawn, click to hide); every `Plot` builder option including `AxisHints`, axis/label/coordinates formatters, `log_grid_spacer`/`uniform_grid_spacer`, `link_axis`/`link_cursor`, box zoom (secondary drag); `PlotUi`, `PlotBounds`, `PlotTransform`, `PlotPoints`, `PlotResponse`, `PlotMemory`, `Cursor`, `ItemId`/`ItemIdSet`/`ItemIdMap`, `ColorConflictHandling`.

### Deviations

- `PlotResponse.inner` does not exist; results come back through the `user` pointer, as with every C3 closure.
- `PlotItem.color` is the dynamic method `item_color` (with a `color()` wrapper on the interface), and `RectElement` methods are prefixed `elem_`, because the plain names clash with builder methods of the same name.
- `PlotUi.add` copies the item into the frame allocator; `PlotUi.add_item` keeps a reference.
- Fixed-size tables: 256 hidden legend items, 64 link groups, 32 cursor groups, 8 axes per side.
- The ZoomIn cursor is CROSSHAIR; `zoom_delta_2d` is the uniform `zoom_delta` (egui has no 2D zoom delta); non-primary drags (box zoom, other pan buttons) are tracked from pointer state because egui only tracks primary drags.
- Not ported: legend accessibility (`widget_info`), `check_for_id_clash`.

## eframe

Public items: 137 (what `eframe`'s `lib.rs` exports: `epi::*`, `EmbeddedViews`, `web::*`, `WindowChromeMetrics`, `EframeWinitApplication`, `EframePumpStatus`, `storage_dir`, `icon_data`, `run_native`/`run_native_ext`/`create_native`/`run_ui_native`, `Error`, `Result`). Present: 136, missing: 1 (`Result`, below). Re-scanned 2026-12-22; `tools/cov.py` also lists 58 items that are `pub` inside eframe's private modules (`AppRunner`, `EpiIntegration`, `NeedRepaint`, `WebInput`, `TextAgent`, `WebEmbeddedViews`, `Glow/WgpuWinitApp`, `Stopwatch`, `AppTitleIconSetter`, `ResizeObserverContext`, `web/input.rs` and `winit_integration.rs` helpers, ...). Those are not reachable from outside the crate and not counted; their work is done by `eframe::runner` (native) and `WebRunner` + `web/egui.js` (web).

Ported (2026-12-22):

- `App`: `logic`, `ui`, `save`, `on_exit`, `auto_save_interval`, `clear_color` (`float[<4>]`), `persist_egui_memory`, `raw_input_hook`, `output_hook` (all `@optional`; the C3-only `update` and `on_start` stay). A pass runs `raw_input_hook`, `logic`, `update`, `ui` on a root `Ui` over the viewport, then `output_hook` (`eframe::run_app_pass`, Rust `EpiIntegration::update`).
- `AppCreator` = `fn App?(CreationContext*, void* user)` + `user`; `CreationContext` with `egui_ctx`, `integration_info`, `storage`, `gl`, `get_proc_address`, `wgpu_render_state`, `embedded_views`, window/display handle, `creation_context::new_kittest`.
- `NativeOptions`: `viewport` (egui's `ViewportBuilder`: size, min/max size, position, centered, clamp to the monitor, maximized, fullscreen, decorations, transparency, icon, window level, enabled buttons, ... applied as viewport commands), `multisampling`/`depth_buffer`/`stencil_buffer` (GL attributes on GLFW/SDL3, depth format on wgpu), `renderer`, `run_and_return`, `window_builder` (+ `user`), `centered`, `glow_options`, `wgpu_options`, `persist_window`, `persistence_path`, `dithering`, `clipboard_shortcuts`; `native_options::default_()`. `system_font_fallback` and `dispatch_timers_before_paint` are accepted and do nothing (no system font fallback; there are no timers to dispatch).
- `run_native(name, options, creator, user)`, `run_native_ext` (external `Context`), `create_native` + `EframeWinitApplication.pump_eframe_app` / `EframePumpStatus` (`CONTINUE`/`EXIT` + `ControlFlow`), `run_ui_native(name, options, fn(Ui*, Frame*, void*), user)`.
- Multi-viewport native runner (2026-12-22, `runner.c3`, Rust `wgpu_integration.rs`/`glow_integration.rs`): extra viewports are real OS windows on every native renderer x backend (Vulkan, wgpu: native/GLFW/SDL3; glow: GLFW/SDL3). Per viewport the runner keeps a heap `Viewport` (window, egui_winit `State`, renderer surface, info, close flag, repaint time, deferred callback); `handle_viewport_output` / `initialize_or_update_viewport` / `remove_viewports_not_in` create, patch (recreating when `ViewportBuilder.patch` says so) and destroy windows from `FullOutput.viewport_outputs`; immediate viewports are rendered by the registered immediate viewport renderer (nested `run_ui`), deferred ones run their callback when their window is due; a child's close button sends `ViewportEvent::Close` to that viewport and egui drops it. GL child windows share the root's context (GLFW `WindowOptions.share`, SDL3 `share_gl_context`). `set_embed_viewports(false)` when painter and backend support several windows; the web runner embeds. Example: `examples/multiple_viewports`.
- `Frame`: `info`, `is_web`, `storage`/`storage_mut`, `embedded_views`, window/display handle, `set_traffic_lights_position` (macOS), `request_activation_token` (no-op: no Wayland xdg-activation) / `take_activation_token`, `gl`, `register_native_glow_texture`, `wgpu_render_state`, `wgpu_surface_config`, `set_wgpu_surface_config`, `frame::new_kittest`.
- `WebOptions`: `renderer` (WGPU: WebGPU with WebGL2 fallback; GLOW: WebGL2), `depth_buffer`, `webgl_context_option`, `dithering`, `should_stop_propagation` / `should_prevent_default` (`fn bool(Event*, void*)` + user, asked for key events by `web/egui.js`), `max_fps` (repaint times rounded up to 1/max_fps like Rust's `NeedRepaint`); `web_options::default_()`.
- `WebRunner`: `web_runner::new` (installs the panic handler), `start(canvas_id, options, creator, user)`, `has_panicked`, `panic_summary`, `destroy`, `app_mut($Type)`.
- `web`: `WebLogger` (`std::core::log` `Logger`; `web_logger::init/new`), `PanicHandler` (hooks `builtin::panic`; `install`, `has_panicked`, `panic_summary`), `PanicSummary` (`new`, `message`, `callstack`), `user_agent`, `web_location`, `now_sec`, `native_pixels_per_point`, `system_theme`, `open_url`, `location_hash`, `percent_decode`, `is_safari_browser`, `screen_reader::speak`, `storage::local_storage_get/set/remove`. `WebInfo`, `Location` (with the decoded `query_map`), `IntegrationInfo`, `WebGlContextOption`.
- `Renderer` (`renderer::default_`, `to_format` = Display, `renderer::from_str`), `Error` (alias of `fault`: the underlying fault is passed through), `APP_KEY`, `Storage`, `get_value`/`set_value`/`try_get_value` (missing key vs. broken value), `storage_dir` (Rust's per-OS rules), `file_storage::from_app_id`, `EmbeddedViews` (`canvas` on the web, `window_handle`), `WindowChromeMetrics` (`window_chrome_metrics::from_window_handle`, macOS), `icon_data::from_png_bytes`, `IconData.to_image`, `IconData.to_png_bytes` (pure C3 PNG decode/encode).

Ported 2026-12-22 (the former "not portable" winit/Android/web-DOM items, `src/eframe/event_loop.c3`):

- `EventLoopBuilderHook` = `fn void(EventLoopBuilder*, void* user)`, `NativeOptions.event_loop_builder` (+ `event_loop_builder_user`). The runner calls it before the root window opens. The C3 `EventLoopBuilder` holds winit's platform extensions that the C3 backends have: `with_any_thread` (all), `with_dpi_aware` and `with_msg_hook` (Win32: `egui_win32::set_dpi_aware` / `set_msg_hook`; the hook sees each `MSG` and can drop it), `with_activation_policy`, `with_default_menu`, `with_activate_ignoring_other_apps` (Cocoa: `egui_cocoa::set_event_loop_options`). Other backends ignore it.
- `UserEvent` (`REQUEST_REPAINT` with `viewport_id`, `when`, `cumulative_pass_nr`; `user_event::request_repaint`) and `UserEventQueue` (mutex + `List{UserEvent}` + a wake callback). The runner installs `Context.set_request_repaint_callback`, so a repaint requested from another thread is sent as a `UserEvent` and wakes the window backend (`wake()` on each backend); it is accepted for the current or next pass, as in Rust.
- Root window hidden: like Rust's `update_logic_only`, a hidden root (with no visible child) runs only `Context.run_logic` + `App.logic` (at most every 100 ms, Rust's `INVISIBLE_WINDOW_REPAINT_INTERVAL`), keeping the raw input for the next painted pass; `ViewportCommand` `SCREENSHOT` and `REQUEST_PAINT_WHILE_HIDDEN` still paint it.
- `Frame.winit_window()` / `CreationContext.winit_window()`: the backend window as an `egui_winit::WinitWindow` (the interface the C3 backends implement in place of a winit `Window`); `NO_WINDOW_HANDLE` without a window.
- `NativeOptions.android_app` (`void*`, `@if(env::ANDROID)`): the `ANativeActivity`/`android_app` pointer, kept for an Android backend (none exists yet).
- `App.as_any_mut` (`fn any? as_any_mut() @optional`) + `eframe::app_as_any(app)`; `WebRunner.app_mut($Type)` uses it (falls back to the interface's own type).
- `WebOptions.glow_options` (web `GlowConfiguration`: `vsync`, `shader_version`) and `WebOptions.wgpu_options` (web `WgpuConfiguration`: `power_preference`, `desired_maximum_frame_latency`): accepted for API parity; egui.js' WebGL2 shaders are fixed and it requests the WebGPU adapter before the app starts.
- `EmbeddedViews.container(allocator)`: the id of a zero-size `pointer-events: none` `<div>` (`<canvas id>_egui_embedded_views`) that egui.js inserts before the canvas at startup and keeps on the canvas' top left corner (C3 code has no DOM handles, so like `canvas()` it gives an id).

Tests: `hidden_root_runs_logic_only`, `user_event_schedules_repaint`, `winit_window_and_as_any_mut` (`tests/eframe_viewport_test.c3`), `msg_hook_sees_and_drops_messages` (`tests/egui_win32_test.c3`).

### Not ported (1)

- `Result<T>`: C3 uses optionals (`T?`) with the faults listed under `Error`; C3 cannot alias an optional type (`alias Result = T?` is rejected).

## egui_glow

Public items scanned: 34. Present: 34, partial: 0, missing: 0. Re-scanned 2026-12-22 (`tools/cov.py` reports 33 + 1 partial:
`EguiGlow::new` is the in-place `EguiGlow.init`, see below).

How the C3 port maps the Rust items:

- **`Painter`**: `painter::new(loader, shader_prefix, Maybe{ShaderVersion}, dithering)` or in place `Painter.init(...)` (Rust
  `Painter::new`); `gl()` returns the `GetProcAddressFn` that loaded the global `opengl::gl` function pointers (there is no
  `glow::Context` object); `intermediate_fbo()` is `gl::GLuint?` and always `NO_INTERMEDIATE_FBO` (Rust `None`);
  `texture(id)` returns `GlTexture*?` and `gl_texture(id)` the GL name; `read_screen_rgba(allocator, size)` /
  `read_screen_rgb(allocator, size)`; `replace_native_texture` queues a replaced egui texture for `destroy`. Native
  textures (`register_native_texture`) are never deleted by the painter (Rust deletes them too).
- **`paint_primitives`** draws meshes, `Primitive` CLEAR rects and paint callbacks: a `CallbackFn` (`callback_fn::new(fn
  void(PaintCallbackInfo, Painter*, void* user), user)`, Rust `CallbackFn::new(closure)`) is put in an
  `epaint::PaintCallback` by pointer (`epaint::paint_callback(rect, &cb)`; it must live until the frame is painted).
  Other callback types are skipped with one warning. The fragment shader has Rust's `DITHERING` option; mipmapped
  textures (`TextureOptions.has_mipmap_mode`) get `glGenerateMipmap` and the mipmap min filters.
- **`PainterError`** (a message string in Rust) is the set of `excuse`s `GL_LOAD_FAILED` (no context / GL < 2.0 / missing
  entry points), `SHADER_COMPILE_FAILED`, `PROGRAM_LINK_FAILED`, `BUFFER_CREATION_FAILED`, `TEXTURE_NOT_FOUND`,
  `INVALID_TEXTURE_UPDATE`, `TEXTURE_TOO_LARGE` (`alias PainterError = fault`); the GL logs go to stderr.
- **`ShaderVersion`**: `version_declaration`, `is_new_shader_interface`, `is_embedded`, `shader_version::get()` (reads
  GL_SHADING_LANGUAGE_VERSION) and `shader_version::parse(String)` (Rust's test strings are in the tests). C3 adds `GL330`
  for GLSL 3.30+ desktop contexts (Rust uses Gl140).
- **Crate root**: `check_for_gl_error_impl(file, line, context)` returns the GL error code; the macros
  `@check_for_gl_error(context)` (safe builds only) and `@check_for_gl_error_even_in_release(context)`;
  `HardwareAcceleration`; `GlowConfiguration` + `glow_configuration::default_()`; free `clear(size, color)`.
- **`EguiGlow`** (Rust `egui_glow::winit`, built on winit + egui-winit) is the generic `EguiGlow{WindowType, StateType}`:
  `EguiGlow{egui_glfw::Window, egui_glfw::State}` or `EguiGlow{egui_sdl3::Window, egui_sdl3::State}`. Fields
  `egui_ctx`, `egui_winit` (the backend State) and `painter` as in Rust. `init(window, loader, shader_version,
  dithering)` replaces `new` (the struct must not move: the window keeps a pointer to its State);
  `on_window_event(timeout)` pumps the window's events (the backends route each event to the State themselves) and
  returns `EventResponse { consumed, repaint }`; `run(UiFn, user)` runs egui on the root Ui and applies the platform
  output and viewport commands; `paint()` uploads textures, tessellates and draws; `destroy()`. Frame output lives in
  an arena owned by `EguiGlow` until it is painted. C3 adds `time_until_repaint()`.

## egui-wgpu

Public items scanned: 67. Present: 67 (re-scanned 2026-12-22): 100%.

Ported (2026-12-22) onto the vendor `webgpu` binding and wgpu-native 0.19 (with the C API fixes in `egui_wgpu::native`):
- **lib.rs** (`config.c3`): `WgpuError` (`alias WgpuError = fault` with `REQUEST_ADAPTER_ERROR`, `CUSTOM_NATIVE_ADAPTER_SELECTION_ERROR`, `NO_SURFACE_FORMATS_AVAILABLE`, `REQUEST_DEVICE_ERROR`, `CREATE_SURFACE_ERROR`, `HANDLE_ERROR`), `SurfaceConfig` (`==`, `surface_config::LOW_LATENCY`/`HIGH_THROUGHPUT`), `SurfaceErrorAction`, `WgpuConfiguration` (`wgpu_configuration::default_()`, `with_surface_config`, `on_surface_status` as `fn SurfaceErrorAction(CurrentTextureStatus, void*)` + `void* user`), `RenderState` (`render_state::create`: enumerates adapters, native adapter selector or `request_adapter`, device descriptor callback, target format; `destroy`), `preferred_framebuffer_format` (a `TextureFormat?`), `depth_format_from_bits`, `adapter_info_summary`, `parse_vendor_id`.
- **setup.rs** (`setup.c3`): `EguiDisplayHandle` (interface, implemented on `NativeWindowHandle`), `WgpuSetup` (tagged `CREATE_NEW`/`EXISTING`; `wgpu_setup::from_display_handle`/`without_display_handle`/`create_new`/`existing`; `new_instance` with `WGPUInstanceExtras` backends and flags), `WgpuSetupCreateNew` (`WGPU_BACKEND` / `WGPU_POWER_PREF` / `WGPU_DEBUG`/`WGPU_VALIDATION` env vars as in Rust), `WgpuSetupExisting`, `NativeAdapterSelectorMethod`.
- **renderer.rs** (`renderer.c3`, `callback.c3`): Rust's `egui.wgsl` (texture flags, `predictable_texture_filtering`) and `clear.wgsl`; `RendererOptions` (+ `renderer_options::PREDICTABLE`), `Texture`, `Renderer` (`renderer::new`, `texture` -> `Texture*?`, `register_native_texture[_with_sampler_options]`, `update_egui_texture_from_wgpu_texture[_with_sampler_options]`, `update_buffers` returning the callbacks' command buffers, `render` with paint callbacks and `Primitive::Clear`), `CallbackTrait` (interface: `prepare`/`finish_prepare` `@optional`, `paint`), `Callback` + `callback::new_paint_callback`, `CallbackResources` (type-keyed map: `get`/`get_ptr`/`insert`/`remove`/`contains` macros).
- **capture.rs** (`capture.c3`): `CaptureState` (`capture_state::new`, `update`, `copy_textures`, `read_screen_rgba` with `ScreenshotCallback`s; `texture_copy.wgsl`).
- **winit.rs** (`painter.c3`): `Painter` on a `NativeWindowHandle` (Win32 / X11 / CAMetalLayer) instead of a winit window: `painter::new`, `render_state`, `surface_config`/`set_surface_config`, `set_transparent`, `set_present_with_transaction`, `set_window`/`set_window_unsafe`, `max_texture_side`, `on_window_resize_state_change`, `on_window_resized`, `paint_and_update_textures` (status callback, reconfigure/recreate, depth/MSAA targets, screenshots), `gc_viewports`, `destroy`; `surface_size`.

### TopmostVisual (2026-12-22, `topmost_visual.c3`)

- `TopmostVisual` (`topmost_visual::new(window)`: `DCompositionCreateDevice2` from `dcomp.dll`, `CreateTargetForHwnd(topmost = true)`, `CreateVisual`, `SetRoot`, through COM vtables; `commit`, `destroy`), `TopmostSurface` and `topmost_visual::create_surface(instance, adapter, window)`, `TopmostVisualError` (`alias = fault`: `HANDLE_ERROR`, `NOT_WIN32`, `DIRECT_COMPOSITION`, `CREATE_SURFACE_ERROR`, `UNSUPPORTED_ADAPTER`), `WgpuConfiguration.present_above_child_windows`.
- Limitation: the wgpu-native 0.19 C API can only create surfaces from window handles (no `SurfaceTargetUnsafe::CompositionVisual`), so `create_surface` builds and releases the composition visual and fails with `CREATE_SURFACE_ERROR`; `Painter` then warns once and presents through the window surface. Test: `topmost_visual_direct_composition` (`tests/egui_wgpu_test.c3`).

### Deviations

- Multiple viewports (2026-12-22): `Painter` keeps a surface with its own depth/MSAA targets per viewport (Rust's `surfaces`/`depth_texture_view`/`msaa_texture_view` maps). The viewport id is a `ulong` (egui_wgpu does not import egui): `add_viewport`/`remove_viewport` (Rust `set_window(id, Some/None)`), `has_viewport`, `gc_viewports(ulong[] active)`, `on_viewport_resized`, `on_viewport_resize_state_change`, `viewport_surface_size`, `paint_viewport` (Rust `paint_and_update_textures(viewport_id, ..)`); the old single-window methods are the ROOT (0) shorthands. Later windows must be presentable by the first window's adapter in its target format (`INCOMPATIBLE_SURFACE`), and `paint_viewport` applies the texture delta even for a viewport without a surface or with zero size (Rust drops it). `ScreenshotCallback` is egui_wgpu's own (`fn void(ColorImage*, void*)` + `void* user`), since egui has no viewport commands for it here.
- Releasing any handle from `wgpuDeviceGetQueue` drops the device's queue in wgpu-native 0.19, so `Renderer` never takes its own queue handle (its uniform buffers are filled while mapped at creation).
- On Linux, `XGetGeometry` is loaded from `libX11.so.6` at run time, so linking egui_wgpu does not need the X11 development files.

## egui_vulkan / egui_web

Neither has a Rust crate in the egui repository to count against, so there is no coverage number.

- **egui_vulkan** (`renderer.c3`, `painter.c3`, `device_fns.c3`): `Renderer` follows egui-wgpu's `Renderer` (`update_texture(s)`, `free_texture(s)`, `register_native_texture`, `update_buffers` + `render` with a `ScreenDescriptor`, or `paint` for both without the prepare step). Every Vulkan call of the `Renderer` goes through its `DeviceFns` table (2026-12-22): `init` fills it from the linked loader (`device_fns::from_loader`: device functions via the loader's vkGetDeviceProcAddr), `init_with_device(DeviceContext*)` / `device_fns::load(gipa, instance, gdpa, device)` + `init_with_fns` load it only through caller-given proc-addr functions, so a Vulkan layer can draw egui into its own command buffer and render pass without calling the loader (a test DLL built that way imports nothing from vulkan-1); `update_textures_now` uploads on a queue of its own (`set_upload_queue`, optional `pfnSetDeviceLoaderData` for the layer's command buffer); `Painter` owns instance, device, render pass(es) and the `Renderer`, plus a surface, swapchain and frame sync per window (multi-viewport 2026-12-22: `add_viewport`/`remove_viewport`/`has_viewport`/`paint_viewport` with a `ulong` viewport id; `paint_and_update_textures` is the root shorthand; texture/descriptor frees wait for every window's older submissions). Paint callbacks follow egui-ash: `CallbackFn { f, user, prepare }` (`callback_fn::new(paint, user, prepare)`), `CallbackFnFn = fn void(PaintCallbackInfo, CallbackContext*, void* user)`, `CallbackContext { command_buffer, renderer }`. `Renderer.prepare_callbacks` runs the optional `prepare` steps outside the render pass (like `CallbackTrait::prepare`; `Painter` calls it); `Renderer.paint` runs the paint step with the viewport = callback rect and scissor = clip rect, then binds egui's pipeline, viewport, push constants and buffers again. Foreign callback types are skipped with one warning (`NOT_A_VULKAN_CALLBACK`). `Primitive` CLEAR rects use `vkCmdClearAttachments`.
- **egui_web** (`paint.c3`, `web.c3`, `web/egui.js`): the command buffer gains `CALLBACK` (opcode 5: index, viewport px, clip px) in primitive order. `CallbackFn { f, user }` (`callback_fn::new`), `CallbackFnFn = fn void(PaintCallbackInfo, void* user)`; egui.js sets the viewport/scissor, calls the wasm export `egui_paint_callback(index)` (`PaintCommands.run_callback`) and restores egui's state. The browser objects are JS values, so callbacks draw through the app's own wasm imports (`run(url, { imports: { app: {...} } })`), which read `paintCallbackContext()`: `{ api: "webgpu", device, pass, format, viewport, clip }` or `{ api: "webgl2", gl, viewport, clip }`. Verified in the browser pane with WebGPU and WebGL2. Not done: `Primitive` CLEAR rects (WebGPU needs a clear pipeline like egui-wgpu's `clear.wgsl`).

## egui-winit

Public items scanned: 62. Present: 60, partial: 0, missing: 2. Re-scanned 2026-12-22.

`src/egui_winit` holds everything that is not OS specific, ported from Rust's `egui-winit` with its docs:
`State` (`egui_winit::state::new` / `State.init`, `on_window_event`, `take_egui_input`, `handle_platform_output`,
IME, touch, clipboard shortcuts, `ScrollMomentumMonitor`), `Clipboard` (text, primary selection and images; the
Windows DIB/BMP codec is shared), `WindowSettings` / `WindowGeometry` (persistence and monitor clamping),
`process_viewport_commands` / `ActionRequested`, `create_winit_window_attributes`,
`apply_monitor_to_window_attributes`, `apply_viewport_builder_to_window`, `update_viewport_info`,
`inner_rect_in_points` / `outer_rect_in_points`, `screen_size_in_pixels`, `pixels_per_point`, key / cursor / button
translations, and winit's `WindowEvent` / `KeyEvent` / `Ime` / `Touch` types (event.c3).

winit's `Window` is the `WinitWindow` interface (physical pixels, like winit). `egui_win32::Window`,
`egui_x11::Window`, `egui_cocoa::Window`, `egui_glfw::Window` and `egui_sdl3::Window` implement it and
`ClipboardBackend`; each turns its OS events into `WindowEvent`s for `egui_winit::State` (aliased as each
backend's `State`) and provides `create_window(window, ctx, builder)`. What an OS or library cannot do returns
`egui_winit::NOT_SUPPORTED` or is an omitted `@optional` method:

| feature | win32 | x11 | cocoa | glfw | sdl3 |
|---|---|---|---|---|---|
| clipboard images | yes (CF_DIBV5) | yes (image/png, INCR for big images) | yes (public.png; TIFF read and converted) | no (GLFW's clipboard is text only) | yes (image/bmp) |
| primary selection | n/a | yes (PRIMARY) | n/a | no (only through GLFW's X11-only native API, which a portable build cannot link) | yes |
| IME | yes (IMM32) | yes (XIM: preedit callbacks, commit) | yes (NSTextInputClient) | no (GLFW has no IME / preedit API) | yes (SDL text editing) |
| dropped files | yes | yes (XDND v5) | yes (NSDraggingDestination) | yes | yes |
| hovered files | yes (OLE IDropTarget; WM_DROPFILES fallback without OLE) | yes (XDND) | yes | no (GLFW reports files only on drop) | no (SDL gives no path before the drop) |
| cursor grab | CONFINED + LOCKED (ClipCursor + raw input) | CONFINED + LOCKED (XInput2 raw motion; warp-back fallback) | LOCKED (CoreGraphics); CONFINED NOT_SUPPORTED, as in winit | CONFINED + LOCKED | CONFINED + LOCKED |
| raw mouse motion (egui MouseMoved) | yes (WM_INPUT) | yes (XI_RawMotion) | yes (NSEvent deltas) | no (GLFW gives no deltas outside LOCKED) | yes (relative motion) |
| cursor position | yes | yes | yes (CGWarpMouseCursorPosition) | yes | yes |
| standard cursors | yes | yes (Xcursor theme names, font cursor fallback) | yes (incl. winit's private NSCursors) | yes | yes |
| custom cursor image | yes | yes (Xcursor) | yes (NSCursor from NSBitmapImageRep) | yes | yes |
| mouse passthrough | yes | yes (XShape input region) | yes | yes | no (SDL3 has no API for it) |
| resize increments | yes (WM_SIZING) | yes (WM_NORMAL_HINTS) | yes (setContentResizeIncrements:) | no (no GLFW API) | no (no SDL API) |
| enabled buttons | yes | no (as in winit) | yes | no | no |
| logical key | layout (VK codes) | layout (keysyms) | layout (charactersIgnoringModifiers) | GLFW key names | SDL keycodes |
| monitors | all (EnumDisplayMonitors) | all (XRandR monitors; the X screen without XRandR) | all (NSScreen) | all | all |

### AccessKit (added 2026-12-22)

- **State**: `init_accesskit(AccessKitAdapter)` borrows the adapter (the app owns and frees it);
  `on_accesskit_action_request` queues the request as an `Event` for the next frame. Each frame `on_window_event`
  first passes the event to `AccessKitAdapter.process_event`, and `handle_platform_output` gives the frame's
  `PlatformOutput.accesskit_update` to `AccessKitAdapter.update_if_active`. Rust's `accesskit_winit::Adapter` is the
  `AccessKitAdapter` interface (src/egui_winit/accesskit.c3), with `AccessKitWindowEvent` for what an adapter reports
  back. Win32 (2026-12-22): `egui_win32::AccessKitWin32` (src/egui_win32/accesskit.c3) wraps the UI Automation adapter
  of `accesskit_windows` (Rust: `accesskit_winit`'s Windows backend): `Window.init_accesskit(handler, user)` makes it,
  `Window.on_message` answers WM_GETOBJECT with it and feeds it the focus changes (WM_SETFOCUS / WM_KILLFOCUS, the
  size/move and menu loops), and the INITIAL_TREE_REQUESTED / ACTION_REQUESTED events (UIA asks for actions on its
  own threads) are posted to the window and handled on its thread, by the handler or, without one, as eframe does
  (`Context.enable_accesskit` + repaint, `State.on_accesskit_action_request`). eframe turns it on for every native
  window on Windows (`NativeWindowBackend.init_state`). See the accesskit_windows section. X11 (2026-12-22):
  `egui_x11::AccessKitX11` (src/egui_x11/accesskit.c3) wraps the AT-SPI adapter of `accesskit_unix` the same way:
  `process_event` passes MOVED / RESIZED / FOCUSED on as the window bounds and focus (Rust: `platform_impl/unix.rs`),
  and the INITIAL_TREE_REQUESTED / ACTION_REQUESTED / ACCESSIBILITY_DEACTIVATED events, which come from the adapter's
  worker thread, are queued, the window is woken (`Window.wake`), and `pump_events` delivers them on the window's
  thread. eframe turns it on for every native window on Linux too. See the accesskit_unix section.
  Cocoa (2026-12-22): `accesskit_macos::WinitAdapter` (src/accesskit_macos/winit.c3, Rust: `accesskit_winit`'s macOS
  backend) wraps the `SubclassingAdapter` of the content view; egui_cocoa's `Window.init` installs it before the
  window is shown (src/egui_cocoa/accesskit.c3), `process_event` passes FOCUSED on as the view focus, and
  VoiceOver's requests arrive on the main thread and go to the handler or eframe's handling directly. eframe turns it
  on for every native window on macOS. See the accesskit_macos section.

### Missing (0)

## egui_gfx

No Rust crate (added 2026-12-22). `src/egui_gfx` is a window and input backend over `std::gfx`, the window module of
the C3 standard library (MIT, based on RGFW 2.0; it ships with c3c, nothing is vendored). Enable it with the
`EGUI_GFX` feature; eframe uses it with `NativeOptions.window_backend = GFX` (Vulkan, GLOW and WGPU renderers).
`egui_gfx::Window` implements `WinitWindow` and `ClipboardBackend` like the other backends: `Window.handle_event`
turns every `GfxEvent` into egui_winit `WindowEvent`s for `egui_winit::State`, and `pump_events` drains std::gfx's
queue (`gfx::poll` / `gfx::wait`). Renderer glue: `create_vulkan_surface` + `required_instance_extensions` (std::gfx
loads the Vulkan loader), the std::gfx OpenGL context (3.3 core, falling back to 3.2 core, 3.0 and 2.1) with
`get_proc_address`, and `native_handle` for egui_wgpu (HWND; on X11 a Display connection of egui_gfx's own, since
std::gfx keeps its Display private; CAMetalLayer on macOS). Tested on Windows and on WSL X11; macOS and Wayland compile
paths are untested.

| feature | gfx |
|---|---|
| windows | one per process (std::gfx stores windows by value in a growing list, so a second window could move the first): eframe embeds viewports (`supports_viewports` false); a second `Window.init` fails with `TOO_MANY_WINDOWS` |
| renderers | Vulkan (`GfxWindow.create_vulkan_surface`), OpenGL (WGL / GLX; EGL on Wayland), WGPU (native handle) |
| pointer, buttons, wheel, keys, text, modifiers, focus | yes (wheel in lines; key = position on a US keyboard, logical key from `GfxKey.to_mapped`) |
| pixels_per_point | the monitor's scale (system DPI on Windows: std::gfx is only system DPI aware); SCALE_UPDATED -> scale_factor_changed |
| dropped files | yes (DATA_DROP, files and file URLs) |
| hovered files | yes, without paths (std::gfx says nothing about the dragged data before the drop) |
| clipboard | text (Windows through egui_win32's clipboard helpers, see the std::gfx notes); no images, no primary selection |
| IME | Windows: placed and toggled with IMM32, committed text arrives as characters; no preedit events. X11 / macOS: no |
| open URL | yes (ShellExecuteW; xdg-open / open) |
| cursor | 21 standard shapes (the other egui icons get the nearest), hide/show, custom image without hotspot (std::gfx has none) |
| cursor grab / position / passthrough | CONFINED (capture), LOCKED (capture + raw mouse), set position, mouse passthrough: yes |
| raw mouse motion (egui MouseMoved) | no (std::gfx reports it only in raw mouse mode) |
| title, size, min/max size, position, visible, focus | yes |
| minimize, maximize, fullscreen, decorations, resizable, always on top, icon, user attention | yes (fullscreen covers the window's monitor; the window is moved to a named monitor first) |
| START_DRAG / BEGIN_RESIZE | emulated from the global cursor position (std::gfx has no native window drag), as in egui_glfw |
| close button / CLOSE / CANCEL_CLOSE | yes |
| ALWAYS_ON_BOTTOM, enabled buttons, resize increments, content protection, theme, removing the icon, window frame extents (outer = inner position and size) | no (no std::gfx API) |
| live resize painting | Windows (repaint callback inside the size/move loop) and macOS; X11 needs none |

std::gfx issues found (c3c 0.8.7, the same files on Windows and in the WSL compiler):
- `std::gfx` keeps windows in a `List{GfxWindow}` by value: creating a window can reallocate it and leave earlier
  `GfxWindow*` pointers dangling, hence one window.
- Win32 `write_clipboard` allocates `text.len * 2` bytes but writes `text.len + 1` UTF-16 units (2 bytes past the
  block; for non-ASCII text it also copies past the converted string), so egui_gfx uses egui_win32's clipboard code.
- `GfxKey.to_mapped()` crashes in `XkbGetState` on X11 when std::gfx has no Display (not initialised); egui_gfx only
  calls it while a window exists.
- X11: `set_floating` is a window manager request, so `is_floating()` does not report it at once.
- Linux builds link X11, Xext, Xrandr, GL and xkbcommon (`@link` in std::gfx's X11 bindings): the unversioned `.so`
  development links must exist (in WSL: symlinks in `~/egui_libs`).

## egui_dock

egui_dock 0.23.0 (the release for egui 0.38; MIT, see `src/egui_dock/LICENSE-MIT`), scanned on 2026-12-22 with the same rules against `src/egui_dock` (module `egui_dock`, the generic `egui_dock::dock_state <Tab>` and its constructor sub-modules). 245 public items: 216 in the data model (`dock_state`, `style.rs`, `widgets/tab_viewer.rs`), 29 in the UI.

- **Tabs**: `DockState<Tab>` is the generic module `egui_dock::dock_state <Tab>`, so the types are `DockState{Tab}`, `Tree{Tab}`, `Node{Tab}`, `LeafNode{Tab}`, `Surface{Tab}`, `TabViewer{Tab}`, and the constructors `dock_state::new{Tab}(allocator, tabs)`, `tree::new{Tab}`, `node::leaf{Tab}`, `surface::window{Tab}`, ... Tabs are stored by value; a tab type with `free()` is freed when the dock drops it, and `remove_tab` hands the tab back to the caller.
- **Rust enums with data** (`Node`, `Surface`, `TabDestination`, `TabInsert`) are structs with a `kind` enum (`NodeKind`, `SurfaceKind`, `TabDestinationKind`, `TabInsertKind`); the variants' data are the fields `leaf_` / `split_` / `tree` / `window_state`. Their constructors stay Rust-like: `node::leaf`, `node::leaf_with`, `node::empty`, `surface::main` / `window` / `empty`, `tab_destination::window` / `node` / `empty_surface`, `tab_insert::split` / `insert` / `append`.
- **Indexes** are `typedef`s: `SurfaceIndex`, `NodeIndex`, `TabIndex` (`@constinit`, so literals convert). `SurfaceIndex::main()` is `surface_index::main_()` / `surface_index::MAIN`, because a function named `main` is taken as the entry point. Rust's `Index` impls are `@operator(&[])`: `dock[surface]` is a `Tree*`, `tree[node]` is a `Node*`, `leaf[tab]` is a `Tab*`. Inside a method, use `self.tree_at(s)` / `tree.node_at(n)`, because `self[x]` indexes the pointer.
- **Option / Result / panics**: `Option` returns become `T?` (`NOT_FOUND`, `INVALID_SURFACE`, `EMPTY_SURFACE`, `INVALID_NODE`, `NON_LEAF_NODE`, `INVALID_TAB`); Rust's `Error` enum, whose variants carry no data, is `alias Error = fault` over `INVALID_SURFACE`, `EMPTY_SURFACE`, `INVALID_NODE`, `NON_LEAF_NODE` and `INVALID_TAB`, and `egui_dock::error_to_string(err)` gives Rust's `Display` text; `Result` cannot be aliased. Panicking preconditions are `@require` contracts.
- **Iterators** are slices (`Tree.iter`, `DockState.iter_surfaces`, `Node.iter_tabs`) or trailing-body macros (`dock.@iter_all_tabs(; TabPath path, Tab* tab) { ... }`, `@iter_all_nodes`, `@iter_leaves`, `@iter_surfaces_indexed`, `surface.@iter_nodes_indexed`, `node.@iter_tabs_indexed`, and their `_mut` twins). `Tree.tabs()` returns a `TabIter` with `next()`. Each `_mut` variant is the same as its non-`_mut` one.
- **Closures**: `retain_tabs`, `filter_tabs`, `map_tabs`, `filter_map_tabs` and `find_tab_from` take a function plus `void* user`. `filter_map_tabs` cannot change the tab type (C3 generics are per module) and drops a tab when the function fails. `find_tab(Tab)` exists when `Tab` is equatable (`==` or `equals`). The copying variants take a required `Allocator` first; `filter_tabs` deep-copies tabs that have `copy(Allocator)` and `free()`.
- **Getters vs fields** (2026-12-23): the getters keep the Rust names (`LeafNode.rect()` / `tabs()`, `SplitNode.rect()`, `WindowState.dragged()`), so the private Rust fields they read are `rect_` / `tabs_` / `dragged_` (before: fields `rect` / `tabs` / `dragged` and getters `get_rect` / `get_tabs` / `get_dragged`). Fields of Rust variants or builder-style names take a trailing underscore (`next_position_`, `expanded_height_`). Rust `Option` fields are `has_x` + `x`.
- **Persistence** (Rust: the `serde` feature): `DockState.to_text(allocator, write_tab = null, user = null)` and `dock_state::from_text{Tab}(allocator, text, read_tab = null, user = null)` save and restore the whole layout as line-based text (format version 1, documented in `src/egui_dock/text.c3`; the central node is a `leaf` line with the extra field `central=1`, written only for it, so older text still loads and layouts without one are written as before). Enum, integer and `String` tabs need no callbacks. Malformed text fails with `INVALID_DOCK_TEXT`, and a newer version with `UNSUPPORTED_DOCK_TEXT_VERSION`.
- **Style**: `egui_dock::style::default_()` / `egui_dock::style::from_egui(&egui_style)`, and each sub-style has `default_()` / `from_egui` in its own sub-module. Qualify `egui_dock::Style`, `egui_dock::WindowState` and `egui_dock::SeparatorStyle` where `egui` is also imported.
- **TabViewer{Tab}** is an interface. `id`, `title` and `ui` are required, and the rest are `@optional`. The `TabViewer.call_*` wrappers apply Rust's default bodies (e.g. `call_is_closeable`, `call_on_close`, `call_scroll_bars`).
- **DockArea** (the UI): `dock_area::new{Tab}(&dock)` builds it, the builder methods (`id`, `style`, `allowed_splits`, `draggable_tabs`, `show_close_buttons`, `show_add_buttons`, `show_add_popup`, `tab_context_menus`, `window_bounds`, `show_window_close_buttons`, `show_window_collapse_buttons`, `show_leaf_close_all_buttons`, `show_leaf_collapse_buttons`, `hidable_tab_bars`, `draggable_separator_junctions`, `show_tab_name_on_hover`, `secondary_button_on_modifier`, `secondary_button_context_menu`, `secondary_button_modifiers`, `show_secondary_button_hint`) take and return it by value, and `show_inside(ui, viewer)` consumes it (`dock_area.c3`, `dock_area_show.c3`, `leaf.c3`, `separator.c3`, `drag_and_drop.c3`, `dock_area_state.c3`). Builder fields have a trailing underscore (`show_close_buttons_`). `AllowedSplits` is an enum with `&`; the `utils` helpers take `&egui_dock::floor_f32` / `ceil_f32` / `round_f32` where Rust passes `f32::floor` etc. C3 extensions: `show(ctx, viewer)` (Rust's pre-0.18 `DockArea::show`: a `CentralPanel` with the central-panel frame and no margin) and `pointer_pass_through(true)` for in-game overlays: `show` then uses a plain background `Ui` (no frame, not counted as panel space), the empty main surface (no tabs) paints and senses nothing, and docked tabs are shown in an `Area` of `Order.PANEL_RESIZE_LINE` (above the background, below windows), so `wants_pointer_input()` / `is_pointer_over_area()` / `egui_wants_pointer_input()` are false over empty space and true over tabs, tab bodies and floating windows. `central_pass_through(true)` (which implies `pointer_pass_through`) keeps the central node transparent once tabs are docked around it, see the next item. Window surfaces also record `WindowState.rect()` / `dragged()` (Rust declares these fields but never sets them).
- **Central node** (C3 extension, Dear ImGui's `DockSpaceOverViewport` with `ImGuiDockNodeFlags_PassthruCentralNode`): `DockState.enable_central_node(split = RIGHT, fraction = CENTRAL_SPLIT_FRACTION)` (or `dock_state::new_with_central{Tab}(allocator)`, or `Tree.enable_central_node`) gives the main surface one empty leaf marked `LeafNode.central`, the game view; `central_node()` / `is_central(path)` / `disable_central_node()` exist on `DockState` (`NodePath`) and `Tree` (`NodeIndex`), plus `Node.is_central()` and `node::central{Tab}(allocator)`. It never holds tabs and is never removed: `remove_leaf` ignores it, and `remove_tab`, `retain_tabs`, `filter_map_tabs`, moves that empty its siblings and tree simplification keep it (it becomes the root when the last other tab goes). `push_to_first_leaf` / `push_to_focused_leaf` skip it (with no other leaf, a new leaf is split off its left). A drop on its edges splits it, the new leaf taking `CENTRAL_SPLIT_FRACTION` (0.25) of it; its middle offers no centre drop target (`HoverData.central`), so the tab is refused there, or floats in a new window when the tab is allowed in windows (`move_tab` with `INSERT` / `APPEND` into it does nothing). `DockArea.central_pass_through(true)` shows every other main-surface leaf, separator and separator junction in its own `Area` of `Order.PANEL_RESIZE_LINE` covering just that part, while the central node adds no widget and paints nothing (its `rect` / `viewport` are the game view), so `wants_pointer_input()`, `is_pointer_over_area()`, `egui_wants_pointer_input()` and `is_pointer_over_egui()` stay false over it and the game gets its clicks. Without the flag the central node is drawn as an empty leaf (still taking no tabs).
- **Window-drag docking** (C3 extension, Dear ImGui's docking by moving a window): with `DockArea.window_drag_docks(true)` (off by default), moving a floating window (by the empty part of its tab bar, its frame, or anything else that moves the window) shows the drop targets of a tab drag over the main surface's leaves, the other windows' leaves and tab bars, and the central node's edge buttons, while the window keeps following the pointer. Dropping on a target docks the window's whole leaf with `DockState.move_leaf(src, dst)`: every tab in order, its active tab still active, as a new split on an edge or split button, or merged into the target's tab bar on a tab bar, tab title or centre button; the emptied window is removed. Dropping elsewhere only moves the window. The dragged window's own leaves are never targets (`State.has_window_drag` / `window_drag_leaf`), no drop makes a new window (`DragData.src` is a `NODE`), and the central node still refuses centre drops. A window split into several leaves docks only the grabbed leaf (under the pointer, else its focused leaf). `move_leaf` also takes `EMPTY_SURFACE` and `WINDOW` destinations.
- **Tests**: `tests/egui_dock_test.c3`, 42 tests (2026-12-23: the Rust-named getters and `Error`). They cover the Rust unit tests `retain_none_then_push`, `remove_and_retain`, `retain_trailing_empty` and `test_tabs_iter` under their names (4 of 4), the doc examples (`doc_*`), the dock operations, `Style` / `TabViewer` defaults, and the text round trips with malformed-text faults, and the central node (it survives removals, tree simplification and text round trips, takes no tabs, and old text still loads), and `move_leaf` (into a split, merged into a tab bar, out of a split window, to an empty surface and a window, beside the central node). `tests/egui_dock_dnd_test.c3` (40) covers the utils, `AllowedSplits`, the drop-destination math of both overlay types, the separators, `State`, dropping on the central node (an edge splits it, the middle is refused), and dragging floating windows with `window_drag_docks` (a whole-leaf split, a tab-bar merge, off by default, no target). `tests/egui_dock_ui_test.c3` (19, egui_kittest plus a plain `Context` loop) covers showing a split layout, clicking, closing tabs, floating windows (show, close, minimize / expand), undocking into a window and docking back by dragging, save / load / show, the overlay mode's pointer and painting behaviour, and the pass-through central node (with tabs docked beside it, the pointer over it is not egui's while tab bars, tab bodies and separators still take clicks and drags), window-drag docking with the overlay's setup (beside the central node, merged into another window, dropped on empty space, never onto itself, off by default), and a window's tab body following the window's size when resized.

## egui_graph

egui_graph 0.19.1 (nannou-org/egui_graph, MIT, see `src/egui_graph/LICENSE-MIT`), scanned on 2026-12-22 with the same rules against `src/egui_graph` (module `egui_graph` and its sub-modules). 209 public items: the crate root (`lib.rs`), `bezier`, `edge`, `layout` (the `layout` feature, with `route_edges` re-exported from the private `route` module), `node`, `paint`, `socket`, `socket::layout` and `socket::layout::grid`. The items that are `pub` inside the private layout modules (`acyclic`, `rank`, `order`, `place`, `route`) are not public and not counted; they are ported too, in `egui_graph::sugiyama` (`sugiyama.c3`).

- **Files**: `graph.c3` (lib.rs: `Graph`, `View`, the graph memory, `Show`, `NodesCtx`, `EdgesCtx`, `EdgeInProgress`, snapping, alignment, auto-pan, the dot grid), `node.c3`, `edge.c3`, `socket.c3`, `socket_layout.c3`, `bezier.c3`, `paint.c3` (`egui_graph::paint`), `layout.c3` and `sugiyama.c3` (the layout feature), `siphash.c3` (the SipHash-1-3 that `NodeId::new` hashes with, so ids match Rust's).
- **Constructors** live in sub-modules: `graph::new(name)` / `graph::from_id(id)`, `node::new(name)` / `node::from_id(id)`, `node_id::new(name)` / `node_id::from_u64(n)`, `edge::new(a, output, b, input, &selected)`, `edge_shape::bezier` / `flow` / `step` (and `*_with` for every parameter), `cubic::from_edge_points` / `line` / `corner`, `path::from_edge_points_via` / `curve_via` / `step_via`, `layout_node::new(size)`, `layout_params::new(flow)`, `socket_layout::evenly_spaced`. Defaults are `graph::DEFAULT_*`, `edge::DEFAULT_DISTANCE_PER_POINT`, `edge_shape::DEFAULT*`, `cubic::DEFAULT_CURVATURE`, `layout_params::DEFAULT_*`, `auto_pan::DEFAULT`, `align_targets::DEFAULT`.
- **Closures** are function pointers plus `void* user`: `Graph.show(view, ui, GraphFn, user)`, `Show.nodes(ui, NodesFn, user)` / `edges(ui, EdgesFn, user)`, `Node.show(nctx, ui, NodeContentFn, user)`, `NodeCtx.framed(FramedFn, user)`, `SocketLayout.row` / `col` / `grid`, `Edge.show_with(ectx, ui, EdgePaintFn, user)`, `with_graph_memory(ctx, id, GraphMemoryFn, user)` (plus `graph_memory(ctx, id)`, which returns the memory pointer). The `R` that Rust closures return is the `void*` of `InnerResponse.inner`.
- **Option fields and arguments** are `has_x` flags (`Graph.auto_pan` / `no_auto_pan`, `snap` / `no_snap`, `Node.max_width`, `Node.socket_color`, `Edge.stroke` / `hovered_stroke` / `selected_stroke`, `GraphResponse.has_selection_changed`, `NodeResponse.has_edge_event`); socket indices use `NO_SOCKET` for `None` (`SocketLayout.row(ui, input, output, ...)`); `Option` returns are optionals (`EdgesCtx.input` / `output` / `in_progress`, `NodeResponse.edge_event`, `EdgeRoutes.route`, `align_nodes`).
- **Rust enums with data** are structs with a kind: `EdgeShape` (`kind` is `BEZIER` / `FLOW` / `STEP`, with `curvature`, `max_handle`, `min_span`, `radius`) and `EdgeEvent` (`event` is `STARTED` / `ENDED` / `CANCELLED`, with `kind` and `index`).
- **Collections**: `Layout` is `HashMap{NodeId, Pos2}`; the layout functions take slices (`LayoutEntry[]` of node id + `LayoutNode`, `EdgeKey[]`) instead of iterators and an allocator for the result; `EdgeRoutes` owns its waypoints and has `free`; `View` and `GraphTempMemory` have `init` / `free`. Per-frame data (socket positions, paths, edge responses) comes from the frame allocator.
- **Name clashes**: `egui_graph::Layout` (vs `egui::Layout`) and `egui_graph::Path` (vs `epaint::Path`) must be qualified where both modules are imported.
- **Not ported**: the `serde` derives (`View`, `NodeId`, `Layout`, `EdgeRoutes`, ... are plain data, so an app saves them with its own storage).
- **C3 egui difference**: the selection rectangle is painted after the nodes in the graph's content layer instead of on a sublayer moved to the top, because the C3 egui keeps sublayers in creation order (`Areas.end_pass`); the result on screen is the same.
- **Tests**: `tests/egui_graph_test.c3` (54: `bezier`, `paint`, `NodeId`, `EdgeShape`, `NodeResponse.inner_mut`, socket spacing and the lib.rs view, dot-grid, snap, align and auto-pan tests), `tests/egui_graph_layout_test.c3` (53: the `layout` module tests and those of `acyclic`, `rank`, `order`, `place` and `route`; `route`'s `degenerate_edges_are_total` / `deterministic` are `route_degenerate_edges_are_total` / `route_deterministic` because `layout` has tests with the same names), `tests/egui_graph_widget_test.c3` (30: the `node.rs`, `socket.rs`, `edge.rs` and lib.rs `selection_area` / `auto_pan` / `nodes_moved` tests on a headless `Context`; `edge.rs`'s `on_edge()` point uses the socket padding instead of half the node height because a C3 egui label is 2 points shorter), and `tests/egui_graph_ui_test.c3` (11, egui_kittest: rendering, dragging a node, selecting by click and rectangle, connecting two sockets, cancelling an edge, deleting a node with its edges and a selected edge, panning by scrolling, zooming within the zoom range, the immutable graph). All Rust tests are ported (every one of the crate's tests runs under its Rust name, except the two renamed `route` tests). The example is `examples/graph_vulkan` (the crate's `demo`).

## egui_webview

egui_webview 0.3.0 (rerun-io/egui_crates, MIT OR Apache-2.0, see LICENSE Part C.5), scanned on 2026-12-22 against `src/egui_webview` (module `egui_webview` and its sub-modules). 107 public items: 36 top-level items (13 structs including the `Url` re-export, 16 enums, 2 traits, 4 functions, `platform::win32::apply_wgpu_configuration`) and 71 methods (`WebViewInstance` 22, `WebView` 16, `WebViews` 3, `Runtime` 2, `CefInstallStatus` 1, `EmbeddedWidget` 3, `WebBackend` 3, `Backend` 19, `PageWidget` 2).

- **Files**: `egui_webview.c3` (faults, `is_supported`, `Url` and `url::parse`), `types.c3` (sources, events, status, trust, errors, `WebBackend`), `backend.c3` (`Backend`, `PageWidget`, `EmbeddedWidget`, focus scripts), `style.c3` (`PageStyle`, the egui style sheet and its script), `runtime.c3`, `cef.c3`, `error_page.c3`, `instance.c3` (`WebViewInstance`), `webviews.c3` (`WebView`, `WebViews`, the mailbox in egui's context data), and per platform `win32.c3` + `win32_page_events.c3`, `macos.c3` + `wkwebview_page_events.c3`, `gtk.c3` + `webkitgtk_page_events.c3`, `platform.c3` (other targets: `UNSUPPORTED`). The `*_page_events.c3` files are plain logic, built and tested on every OS.
- **Backends**:
  - **Windows: WebView2**, through COM vtables with no SDK. It uses `WebView2Loader.dll` if the app ships one; otherwise it finds the installed Evergreen runtime through the EdgeUpdate registry keys and calls its `EmbeddedBrowserWebView.dll` directly, as the loader does. The page is a child window, and egui's surface may be composed below it (an opaque surface the window presents itself) or above it (a DirectComposition surface, such as a transparent Vulkan swapchain on NVIDIA, as with `eframe::custom_frame`). The page works either way: its widget is `BELOW`, so egui clears the page's rect to transparent, and its window region is `EmbeddedViewOutput.view_paint_areas`, so egui's popups stay visible when the page is above (Rust uses `ABOVE` unless `apply_wgpu_configuration` was called). It follows egui's theme (the profile's `PreferredColorScheme`) and zoom. Its profile is in `%LOCALAPPDATA%\egui_webview\<exe>.WebView2`. `apply_wgpu_configuration` does nothing: pages are already `BELOW`, and egui_wgpu's `present_above_child_windows` can't present that way with the linked wgpu-native.
  - **macOS: WKWebView**, on egui_cocoa's Objective-C runtime helpers. It is a subview of the CAMetalLayer's view. **Type-checked only, never run on a Mac.** egui's popups are not cut out of the page.
  - **Linux: WebKitGTK** (Rust has only CEF on Linux). It loads libwebkit2gtk-4.1/4.0, GTK 3 and Xlib with dlopen. The page is a GTK window reparented into egui's X11 window and shaped with XShape. GTK events are dispatched from `place` / `take_events`. Without WebKitGTK it fails with `UNSUPPORTED`; the WSL test machine has none, so this backend is only built, never run.
  - Tabbing out of the page moves egui's focus on only with WebView2 (`MoveFocusRequested`); the other engines don't report it.
- **CEF** (Chromium Embedded Framework 158.0.7, API version 15800) on Windows, Linux and macOS: `cef_capi.c3` (hand-written C API structs, checked against the C headers with clang on Windows and gcc on Linux, and `libcef` loaded at run time), `cef.c3` (options, faults, layers, menus, key codes, `OpenBrowsers`), `cef_install.c3` (finding CEF, the download with SHA-1 check and `tar` unpack, `cef_install_ui`, the temporary cache folder), `cef_runtime.c3` (`run_cef_subprocess`, start, status, shutdown, the app and render-process handlers with `window.ipc`), `cef_input.c3` (mouse, wheel, keys, IME, edit commands) and `cef_backend.c3` (`CefBackend`, the page and its 7 handlers).
  - CEF is looked for in `CefInitOptions.cef_dir`, `CEF_PATH`, next to the executable and in the per-user cache (`%LOCALAPPDATA%\egui_webview\cef\<version>`, `~/Library/Caches/...`, `$XDG_CACHE_HOME/...`); `cef_install_ui` downloads it there (from `CEF_DOWNLOAD_URL` if set). `EGUI_WEBVIEW_BACKEND=cef` makes `WebViewInstance::new` use CEF.
  - Deviations: CEF renders off screen and its message loop is pumped from egui's thread on every OS (Rust uses `multi_threaded_message_loop` on Windows and Linux), so CEF's handlers run on egui's thread; `runtime::new()` runs `run_cef_subprocess` first (the executable is its own helper); the temporary cache's lock file holds the process id instead of an OS file lock.
  - Windows is tested with a real page; Linux is built and its non-rendering tests run in WSL (no display there); macOS is type-checked only (the app bundle and helper layout Rust's `cef` crate builds are not set up).
  - Like Rust's `chromium` module (`cfg(cef_backend)`), the CEF files are `@feat(!WASM)`: on wasm32 the CEF API (`new_cef`, `new_cef_with_options`, `runtime::with_cef_options`, `run_cef_subprocess`, `cef_status`, `cef_install`, `cef_install_ui`, the `Cef*` types and faults) doesn't exist, and `runtime::new` only starts the runtime.
  - The web (`<iframe>`) backend is not ported: `webview_instance::new` fails with `UNSUPPORTED` on WASM.
- **C3 shape**:
  - Rust enums with data (`WebViewSource`, `WebViewEvent`, `PageStatus`, `PageStyle`, `CefInstallStatus`, `CefProcess`, `WebError`) are structs with a `kind`, built by sub-module constructors such as `web_view_source::url`, `web_view_event::loaded` and `page_style::egui`.
  - `Error`, `CefError` and `CefInstallError` are faults (`alias Error = fault`), with `error_to_string`. Still partial (2026-12-23): Rust's variants carry data (searched folders, URLs, paths, io errors, CEF's exit code, the download's sizes and SHA-1) that a fault can't hold; the C3 idiom for it is a detail struct filled through an optional out-parameter, as `egui_kittest::SnapshotError` / `RecordingError` do, which has not been done for the ~70 raise sites yet.
  - `Css` / `JavaScript` are `typedef ... = inline String`.
  - `WebViews::with_factory`'s closure is a `WebViewFactory` function plus `void* user`.
  - `WebViews.update(ctx, output)` is called from `eframe::App.output_hook`.
  - Events and status returned by `show` / `ui` are in the frame allocator.
  - Owned data is freed with `free(allocator)`, and `Backend.destroy()` releases a page.
- **Tests**: `tests/egui_webview_test.c3`. It ports all 40 Rust tests under their names: the 25 `webviews.rs` tests with a fake backend and an egui pass harness, plus the `page_error`, `web_error`, `style`, `trust`, `runtime` and `win32/page_events` tests. On top of those it adds C3 tests for URLs, sources, status, the instance, the embedded widget and the macOS / Linux error mappings. There is one Windows-only test with a real WebView2 page in a hidden window: it checks the load, the `window.ipc` message, the dark and light `prefers-color-scheme`, the egui style sheet, placement, and a failed load (`NAME_NOT_RESOLVED`). There is one Linux-only test for missing WebKitGTK. `tests/egui_webview_cef_test.c3` ports the CEF module's Rust tests (layers, dirty rects, clicks, key codes, menus, install paths, downloads, the temporary cache, closing browsers) and adds logic tests; with `CEF_PATH` set, a Windows-only test opens a real CEF page and checks its load and a `window.ipc` round trip, and with `EGUI_WEBVIEW_TEST_INSTALL=1` it tests the install. The example is `examples/webview_vulkan` (`--cef` or `EGUI_WEBVIEW_BACKEND=cef` for CEF).

## egui_system_font_provider

Public items scanned: 5 (`SystemFontProvider`, `::new`, `with_locale`, `Default`, `FontProvider::font_for`). Present: 5.
Added 2026-12-22. Rust's 7 tests are ported (`tests/egui_system_font_provider_test.c3`); the five that Rust marks
`#[ignore]` (they need CJK and Thai system fonts) run with `-D EGUI_SYSTEM_FONT_TESTS`.

How the C3 port maps the Rust items:

- **`SystemFontProvider`** (`struct SystemFontProvider (FontProvider)`): `system_font_provider::new()` /
  `system_font_provider::default_()`; `with_locale(String)` (Rust `Some(..)`) and `without_locale()` (Rust `None`); `free()`.
  Fonts are enumerated on a background thread, as in Rust (`FontsPromise`); the first `font_for` waits for it.
- **fontique** is not ported. Instead the module scans the system font folders itself (Windows `%WINDIR%\Fonts` and the
  per-user folder; macOS `/System/Library/Fonts`, `/Library/Fonts`, `~/Library/Fonts`; Linux the `<dir>` entries of
  `/etc/fonts/fonts.conf` and its includes, with the usual fallbacks), reads each face's family name, weight, italic bit
  and cmap, and picks families by script and locale from static per-OS tables (Noto families as a last resort). The
  Unicode script table is generated from the `unicode-script` crate (Unicode 18).
- **Port-specific public items**: `Script`, `Language` (BCP-47 tags, `language::parse`), `GenericFamily`, `get_locale()`,
  `SystemFonts`/`load_system_fonts()` (the enumerated faces).
- **Limits**: only TrueType-outline (`glyf`) faces are offered, since epaint draws neither CFF outlines nor bitmap or
  `COLR` glyphs (Rust's skrifa draws CFF, so e.g. `.otf` Noto CJK fonts are not used here); font files are read
  into memory, not memory-mapped; on macOS the locale comes from `LC_ALL`/`LC_MESSAGES`/`LANG` only.

## egui_inspection

Public items scanned: 45 (5 consts, 13 free functions, `InspectionPlugin` with `new`/`submit` and its 4 `Plugin`
hooks, `EncodedPng` with its 2 fields and 3 constructors, `Request` and its 6 variants, `Response` and its 6 variants).
Present: 43, partial: 2. Added 2026-12-22. Rust's 2 tests are ported (`tests/egui_inspection_test.c3`), plus 8
port-specific ones: request and response bodies are compared byte for byte with `rmp_serde::to_vec` output of the same
values, handshake and framing, PNG encoding and downscaling, the request state machine and a loopback TCP round trip.

How the C3 port maps the Rust items:

- **`Request` / `Response`**: structs with a `kind` enum (`RequestKind`, `ResponseKind`) and the variant fields, built with
  `request::...` / `response::...` constructors. Serde is hand-written (`msgpack.c3`, `event_serde.c3`) and produces the
  bytes `rmp_serde` does (structs as arrays, enum variants as maps keyed by name), so C3 apps talk to Rust inspectors
  and back. `ApplyEvents` carries every `egui::Event` except `PasteImage` (rejected as `INVALID_DATA`);
  `AccessKitActionRequest` is encoded with `accesskit::ActionRequest.to_msgpack`.
- **Generic functions**: `encode_frame`, `decode_frame_body`, `encode_body`, `decode_body`, `read_message` and
  `write_message` are macros taking the type (`decode_body(Request, bytes)`); readers and writers are `InStream` /
  `OutStream`.
- **`InspectionPlugin`**: `inspection_plugin::new(label)` / `new_unlabeled()`; `submit(request, ReplyFn, user)` replaces
  Rust's reply closure. Port-specific: `set_waker(fn, user)`, a thread-safe hook that `submit` calls to wake an idle
  UI loop (Rust sends `RequestPaintWhileHidden` from the connection thread instead).
- **AccessKit**: `Plugin::setup` enables AccessKit; `Response::Tree` carries the frame's `accesskit::TreeUpdate`
  encoded with `TreeUpdate.to_msgpack` (rmp_serde layout: structs as arrays, unit variants as camelCase names, uuid as
  bin16), and `Response.accesskit_tree()` decodes it again.
- **`EncodedPng`**: `encoded_png::from_color_image` / `from_color_image_scaled` / `from_rgba`, a pure C3 PNG encoder
  (adaptive filters, `std::compression::deflate`) and the `image` crate's Triangle filter for downscaling.
- **`serve` / `attach_from_env`** are not available on wasm32 (no sockets), as in Rust.

## AccessKit

Added 2026-12-22: `src/accesskit` ports the crates `accesskit` 0.25.2 (module `accesskit`) and `accesskit_consumer` 0.39.2
(module `accesskit_consumer`), and egui builds its AccessKit tree as Rust does.

- **accesskit**: every type of the schema (`Role`, `Action`, `Node` with all its properties, flags and their
  getters/setters/clearers, `NodeId`, `TreeId`, `TreeInfo`, `TreeUpdate`, `ActionRequest`/`ActionData`, `Rect`,
  `Point`, `Size`, `Vec2`, `Affine`, `TextPosition`/`TextSelection`, the enums). A `Node` owns its property storage
  (allocator given at `node::new`, freed by `Node.free` / `TreeUpdate.free`). `serde.c3` writes and reads
  `TreeUpdate` and `ActionRequest` as rmp_serde MessagePack (checked byte for byte against `rmp_serde::to_vec`).
- **accesskit_consumer**: `Tree` (`tree::new`, `update_and_process_changes`, `update_host_focus_state_and_process_changes`,
  the `ChangeHandler` interface), `TreeState`, `NodeRef` (parents, children, siblings, filtered traversal,
  transforms and bounds, hit testing, labels from `labelled_by` and descendants, values with password masking,
  placeholder, actions, focus with active descendants) and the filters. The iterators of `iterators.rs`
  (`ChildIds`, `FollowingSiblings`, `PrecedingSiblings`, `FilteredChildren`, `FollowingFilteredSiblings`,
  `PrecedingFilteredSiblings`, in `consumer_iterators.c3`) are allocation-free structs with `next()` / `next_back()`
  (`T?`, `NO_NODE` when exhausted) and `len()` for the exact-size ones, made by `NodeRef.child_ids_iter()`,
  `following_sibling_ids_iter()`, `preceding_sibling_ids_iter()`, `filtered_children_iter()`,
  `following_filtered_siblings_iter()`, `preceding_filtered_siblings_iter()` (or `child_ids::new`,
  `following_siblings::new`, ...); the `NodeRef` methods with the Rust names (`child_ids`, `children`,
  `following_siblings`, `filtered_children`, ...) collect them into slices (allocator given, `tmem` by default). Subtrees/grafts: a graft node (`Node.set_tree_id`) hosts the tree that a
  `TreeUpdate` with that `tree_id` pushes; nodes are keyed by `FullNodeId` (`(local_id << 64) | tree_index`, Rust's
  `u128` layout; `full_node_id::new`, `local_id`, `tree_index`, `with_same_tree`), with `TreeIndexMap`,
  `TreeState.node_by_tree_local_id`, `subtree_root`, `locate_node`, `focus_id`, `NodeRef.full_id`/`locate`/`is_graft`.
  `NodeRef.id()` is Rust's `FullNodeId` (`full_id()` is the same); the field `NodeRef.id_` is the tree-local `NodeId`
  (egui and kittest map it back to egui `Id`s). `TreeState.root()`, `focus()`, `is_host_focused()` and `Tree.state()`
  are methods as in Rust; their fields are `root_`, `focus_`, `is_host_focused_` and `state_` (`root_node()`,
  `focus_node()`, `host_focused()` and `get_state()` remain as synonyms).
  Text ranges (`consumer_text.c3`, Rust `text.rs`): `Position` (every boundary test and `forward_to_*` / `backward_to_*`
  move for characters, formats, words, lines, paragraphs, pages and the document; global USV / UTF-16 / line indices),
  `TextRange` (`text`, `write_text`, `traverse_text`, `bounding_boxes`, `set_start`/`set_end`, `to_text_selection`,
  `downgrade`, and the inherited text attributes as `RangePropertyValue{T}`), `WeakTextRange` (`upgrade`), and the
  `NodeRef` methods `supports_text_ranges`, `document_range`, `text_selection`, `text_selection_focus`,
  `text_position_at_point`, `line_range_from_index`, `text_position_from_global_usv_index` / `_utf16_index`.
  Differences: `TextRange.node()/start()/end()` are `get_node()`, `start_position()`, `end_position()` and
  `WeakTextRange.node_id()/start_comparable()/end_comparable()` are `get_*` (C3 forbids a method named like a field);
  `text_selection` returns `NO_NODE~` where Rust panics on a selection that names a node outside the text field.
- **egui**: `Context.enable_accesskit`, `accesskit_node_builder` (a `AccessKitNode*`, null when off or invisible),
  `has_accesskit_node`, `register_accesskit_parent`, `Id.accesskit_id`, the widget/ui/area/window/panel/menu/popup/
  tooltip nodes, text runs (`update_accesskit_for_text_widget`), the action requests (`InputState.*accesskit_action_request*`,
  `accesskit_set_value_request`, `declare_accesskit_slider`, panel resize handles, `TextEdit` SetValue /
  ReplaceSelectedText / SetTextSelection, ScrollIntoView), and `PlatformOutput.accesskit_update` (frame allocator,
  valid until the next run). The plugin pass hooks run in the root Ui as in Rust (no extra top-level Ui node).
- Tests: `tests/accesskit_test.c3`, `tests/accesskit_node_properties_test.c3`, `tests/accesskit_consumer_test.c3`,
  `tests/accesskit_consumer_text_test.c3` (560: every Rust unit test of both crates, including `text.rs` and the
  subtree / graft tests, except the 9 `#[should_panic]` tests of `tree.rs`, which the C3 test runner cannot express;
  the port aborts with the same messages there), plus the egui,
  egui_winit, egui_inspection and egui_kittest suites.

## accesskit_windows

Added 2026-12-22: `src/accesskit_windows` ports the crate `accesskit_windows` (AccessKit 0.25.2 workspace) to module
`accesskit_windows` (`@feat(WIN32)`; links UIAutomationCore, OleAut32, Ole32). Public items: 10 of 10 (`Adapter` with
`new`/`update_if_active`/`update_window_focus_state`/`handle_wm_getobject`, `QueuedEvents.raise`,
`SubclassingAdapter` with `new`/`update_if_active`; `WindowHandle` is in a private Rust module).

- **COM**: every provider is hand written (Rust: `#[implement]`). A `PlatformNode` (node.c3) is one object with a vtable
  slot per interface: IRawElementProviderSimple, IRawElementProviderFragment, IRawElementProviderFragmentRoot and the
  patterns IToggleProvider, IInvokeProvider, IValueProvider, IRangeValueProvider, IScrollItemProvider,
  ISelectionItemProvider, ISelectionProvider, IExpandCollapseProvider, IWindowProvider and ITextProvider;
  `PlatformRange` (text.c3) is the ITextRangeProvider. `GetPatternProvider` answers only the patterns the node
  supports (the Rust predicates). Rust implements no Scroll, Grid, GridItem, Table or TableItem pattern, so neither
  does the port. All the UIA ids are in ids.c3, the vtables and Win32/OLE externs in ffi.c3.
- **Properties and events** (node.c3, adapter.c3): the Rust property list (control type for all 182 roles, ARIA role,
  name, description, culture, help text, live setting, automation id, orientation, level / position / size of set, ARIA
  properties, ...), the root's window title and native handle, FrameworkId / ProviderDescription / ControllerFor, and
  the `AdapterChangeHandler` events: property changes, focus, live regions, dialogs opened/closed, text changed /
  text selection changed, and the selection bookkeeping with the invalidate limit of 20.
- **Memory**: Rust's `Arc<Context>` / `Weak<Context>` are an explicit atomic retain count on `Context` plus its
  `alive` flag; providers hold a reference and answer UIA_E_ELEMENTNOTAVAILABLE once the adapter is freed. Everything
  comes from the adapter's allocator (`adapter::new(..., allocator)`); `Adapter.free` also hands UIA a null provider
  for the window and disconnects the cached providers so that UIA drops its references (C3 addition).
- **Threads**: providers are free threaded, as in Rust (`ProviderOptions_ServerSideProvider`): the context's recursive
  mutex guards the tree, the action handler is called without it, and UIA threads (which have no temp allocator) get
  one per call (`@with_temp`).
- **API differences**: `update_if_active` takes the `TreeUpdate*` (borrowed) instead of a factory closure, and returns
  `QueuedEvents?` (fault `NOT_ACTIVE` for `None`); `handle_wm_getobject` returns `WmGetObjectResult?` (fault
  `NOT_HANDLED`; `into_lresult()` is Rust's `Into<LRESULT>`); `subclassing_adapter::new` fails with `WINDOW_VISIBLE`
  / `ALREADY_INSTANTIATED` / `WIN32_ERROR` where Rust panics; the activation and action handlers are borrowed
  interfaces.
- **egui glue**: `egui_win32::AccessKitWin32` and `Window.init_accesskit` (see the egui-winit AccessKit section); eframe
  enables it for every native window on Windows.
- **Tests**: `tests/accesskit_windows_test.c3` (13: Rust's `has_native_uia`, `navigation`, subclassed `has_native_uia`
  and `double_instantiate`; `focus` without showing the window; plus control types, Invoke / Toggle / RangeValue /
  Text patterns, updates and the placeholder tree, all through the UIA client `IUIAutomation`, no input) and
  `tests/egui_win32_accesskit_test.c3` (1: an egui_win32 window with egui widgets, read and invoked by a UIA client on
  another thread). Not ported: the `StringBuffer` / `WideString` tests of util.rs (the port uses `tmem`).

## accesskit_unix

Added 2026-12-22: `src/accesskit_unix` ports the crates `accesskit_unix` and `accesskit_atspi_common` (AccessKit 0.25.2
workspace) to the modules `accesskit_unix` (with `accesskit_unix::dbus`) and `accesskit_atspi_common`, all `@feat(LINUX)`
(nothing is compiled on Windows, macOS or wasm, so `src/**` builds everywhere).

- **D-Bus**: Rust uses zbus on an async executor; the port uses libdbus-1 through its own bindings (dbus.c3), loaded
  with `dlopen("libdbus-1.so.3")` at run time, so building needs no `-dev` package and an app without libdbus-1 simply
  never activates (`dbus::load` fails with `LIBDBUS_NOT_FOUND`). Object paths, signatures and error names are those of
  Rust (`/org/a11y/atspi/accessible/{adapter}/{node}`, `(so)` references, CacheItem `((so)(so)(so)iiassusau)`).
- **Interface objects** (2026-12-22, atspi_interfaces.c3; Rust: `atspi/interfaces/*.rs`): one struct per zbus
  interface, holding what Rust holds (the bus name, the `PlatformNode` or `PlatformRoot`, the desktop reference):
  `NodeAccessibleInterface` / `RootAccessibleInterface` (Accessible), `ApplicationInterface`, `ActionInterface`,
  `CacheInterface` (with `CacheItem`, `cache_item`, `cache_item_for_node`, `application_cache_item`, `object_ref`),
  `ComponentInterface`, `DocumentInterface`, `EditableTextInterface`, `HyperlinkInterface`, `ImageInterface`,
  `SelectionInterface`, `TextInterface`, `ValueInterface`; constructors `node_accessible_interface::new(bus_name, node)`,
  `action_interface::new(node)`, `cache_interface::new(bus_name, root, &desktop)`, ... Each has the Rust methods and
  property getters under their Rust names (typed C3 values, `T?` with the atspi_common faults or `NEGATIVE_INDEX` /
  `NOT_SUPPORTED`; allocated results take a defaulted `allocator = tmem`) plus the zbus glue as the `ObjectInterface`
  interface (`interface_name`, `handle_call`, `property_names`, `get_property`, `set_property`). `OwnedObjectAddress`
  (`owned_object_address::new` / `null_`, `null` being a C3 keyword), `ObjectId.to_address` and
  `optional_object_address` are object_address.rs / mod.rs. bus.c3 plays zbus's object server: one libdbus fallback
  handler under `/org/a11y/atspi/accessible` (and one on `/org/a11y/atspi/cache`) builds the objects registered at the
  path (`ObjectNode`: Application + root Accessible at the root, Cache at the cache path, one object per interface of a
  node, as `register_root_node` / `register_interfaces` do) and routes each call (and `org.freedesktop.DBus.Properties`,
  a small `Introspect`) to the object it names. Differences: the objects are built per call (libdbus has no per-interface
  registration), `GetRoleName` is no longer answered (Rust's interfaces have none; libatspi derives the role name from
  `GetRole`), and `GetAll` leaves out properties whose getter fails (ImageLocale, the Document page properties) instead
  of failing the whole call.
- **Bus discovery and activation** (adapter.c3): the session bus is watched for `org.a11y.Status.IsEnabled` /
  `ScreenReaderEnabled`; when enabled the AT-SPI bus address comes from `AT_SPI_BUS_ADDRESS` or `org.a11y.Bus.GetAddress`,
  the app registers with `org.a11y.atspi.Socket.Embed` on the registry, then calls each adapter's activation handler
  and announces its windows; when disabled it disconnects and calls the deactivation handlers.
- **Threads** (documented in adapter.c3): a worker thread owns both D-Bus connections and waits in `poll` on them and on
  a wake pipe, so the UI thread never blocks on D-Bus. `Adapter.update_if_active` and the other UI-thread calls apply
  the update under one recursive mutex and queue the resulting events; the worker sends them. The activation, action
  and deactivation handlers are called on the worker thread with that mutex held (as in Rust), so they must not wait
  for the UI thread: egui_x11's glue only queues and wakes. The worker stops with the last adapter.
- **Memory**: each adapter's record comes from the allocator given to `adapter::new` (default `mem`); the data both
  threads touch (the trees, the app context, queued events) is allocated with malloc (`LIBC_ALLOCATOR`), because `mem`
  is per thread (a test's tracking allocator would otherwise see the worker's frees as leaks).
- **accesskit_atspi_common**: `Adapter` (`adapter::new` / `with_id`, `update`, `update_window_focus_state`,
  `set_root_window_bounds`, the `emit_*` notifications), `AppContext`, `PlatformNode` / `PlatformRoot` with every method
  of the D-Bus interfaces, the full role map (131 AT-SPI roles), states (44), relations, attributes, the text
  interface on `consumer_text.c3` (text at offset by granularity, attribute runs, character / range extents, caret and
  selection), and `AdapterChangeHandler` (StateChanged, PropertyChange, ChildrenChanged, Focus, BoundsChanged, text
  inserted/removed, caret moved, selection changed, cache add/remove). The Rust types keep their names
  (2026-12-22): `Error` is `alias Error = fault` over the excuses `DEFUNCT`, `UNSUPPORTED_INTERFACE`, ... (Rust's
  `Result<T>` is `T?`: C3 cannot alias an optional type), `Action` and `Rect` (+ `rect::INVALID`; write
  `accesskit_atspi_common::Rect` / `Action` where `accesskit` is imported too), `WindowEvent` / `DocumentEvent` enums,
  and the enums with data are tagged structs: `Event` (kind + `target`, `object`, `window`, `document`, `cache`),
  `ObjectEvent`, `CacheEvent` (`kind` + `node`) and `Property` (`kind` + the value field of that variant).
  `ActionHandlerNoMut` (interface) and `ActionHandlerWrapper` (an `ActionHandler` behind a `Mutex`, allocated by
  `action_handler_wrapper::new`) back `adapter::with_wrapped_action_handler`; `adapter::new` / `with_id` wrap their
  handler and free the wrapper with the adapter. The `map_*` closures take a callback plus `void* user`
  (`PlatformNode.map_children`, `PlatformRoot.map_children` / `map_child_ids` / `map_descendants` /
  `map_descendant_cache_nodes`, whose cache nodes are borrowed for the call); `children`, `child_ids` and
  `descendant_cache_nodes` still return slices. `Adapter.id()`, `PlatformNode.id()` / `adapter_id()`,
  `platform_root::new` and `window_bounds::new` are as in Rust (the fields are `id_` / `adapter_id_`).
- **simplified** (2026-12-22, `src/accesskit_unix/atspi_simplified.c3`, module `accesskit_atspi_common::simplified`,
  Rust's `simplified-api` feature for non-D-Bus consumers): `Accessible` is a tagged struct (`kind` NODE / ROOT,
  `accessible::node` / `accessible::root`) with every method of Rust's enum forwarding to `PlatformNode` /
  `PlatformRoot` as Rust does (the root's `supports_*` are false, its `localized_role_name` / `accessible_id` are "",
  its attributes and relations empty, its `parent` NOT_FOUND, the rest UNSUPPORTED_INTERFACE); `Result<Option<_>>`
  is `Accessible?` with NOT_FOUND for `None`; `map_children` takes a callback + `void* user`; `relation_set` returns
  `AccessibleRelation[]` (free with `simplified::free_relations`); `application`, `==` and `hash`. `Cache`
  (`simplified::cache::new`, `items` on `PlatformRoot.map_descendants`), `EventData` (tagged struct) and Rust's
  `simplified::Event`, named `SimplifiedEvent` because C3 imports sub-modules with their parent and `Event` would clash
  with the crate's (`simplified::event::new(adapter, event, allocator)` copies the strings; free with `free`).
- **Not ported**: the Collection, Table and Hypertext interfaces (Rust has none either), and real text
  editing: `EditableText` methods answer NotSupported except `SetTextContents`, as in Rust.
- **egui glue**: `egui_x11::AccessKitX11` and `Window.init_accesskit` (see the egui-winit AccessKit section); eframe
  enables it for every native window on Linux.
- **Tests**: `tests/accesskit_atspi_common_test.c3` (18: Rust's 7 adapter tests (cache events on construction, node
  added / removed, subtrees, filter transitions) plus wire values against libatspi, role and state mapping, action
  routing, defunct objects after free, focus and name events, and (2026-12-22) `Rect::INVALID`, `Error` / `Action` /
  `WindowBounds::new`, the event shapes, `ActionHandlerWrapper` with `with_wrapped_action_handler`, the ids and
  `map_children`, and the `PlatformRoot` `map_*` walks over two windows), `tests/accesskit_atspi_simplified_test.c3` (7:
  Rust's 2 simplified tests (cache events as kind strings, `Cache.items` with the root first) plus navigation between
  the root and nodes, the root defaults, node interfaces through `Accessible`, defunct objects and the libatspi form of
  the adapter's events) and `tests/accesskit_unix_test.c3` (6: Rust's 5 cache.rs tests on `CacheInterface` (the root
  first, the top window's parent, filtered children, `object_ref`, two adapters' window indices) plus one run under
  `dbus-run-session`: a fake `org.a11y.Bus` / registry on the session bus, a real adapter, and a D-Bus client reading the
  application, window, names, roles, states, text and cache back, invoking an action, calling every interface object at
  least once (Accessible on nodes and the root, Action, Component, Value with `Set CurrentValue`, Selection, Text,
  EditableText `SetTextContents`, Document, Hyperlink, Image, Cache, with the InvalidArgs / NotSupported /
  PropertyReadOnly / UnknownInterface / UnknownMethod errors) and seeing a PropertyChange signal), and `tests/egui_x11_accesskit_test.c3` (1, with the previous file, under `dbus-run-session` and an X display:
  a hidden egui_x11 window with `init_accesskit` runs egui frames; the fake registry embeds it, finds egui's button and
  check box with their AT-SPI roles and clicks the button through `DoAction`, which egui sees). Also checked by hand
  against the real at-spi2-core 2.60 registry with libatspi (application, frame, button, check box and `do_action`).

## accesskit_macos

Added 2026-12-22: `src/accesskit_macos` ports the crate `accesskit_macos` (AccessKit 0.25.2 workspace) to module
`accesskit_macos`, plus the macOS part of `accesskit_winit` (`platform_impl/macos.rs`). Public items: 15 of 15
(`Adapter` with `new`/`update_if_active`/`update_view_focus_state`/`view_children`/`focus`/`hit_test`,
`QueuedEvents.raise`, `SubclassingAdapter` with `new`/`for_window`/`update_if_active`/`update_view_focus_state`,
`add_focus_forwarder_to_window_class`; scanned with tools/cov.py). **Type-checked only (aarch64 and x86_64 macOS),
never run on a Mac.**

- **Split**: the platform-independent logic is `@feat(MACOS | ACCESSKIT_MACOS_LOGIC)` (node_logic.c3: role / subrole
  mapping, `NodeWrapper`, what each node answers, `is_selector_allowed`, the action requests; event_logic.c3: the
  `EventGenerator` change handler and its event ordering; text_logic.c3: NSRange <-> `TextRange` and the text
  methods, attributed-string runs), so it builds and is tested on every OS with `-D ACCESSKIT_MACOS_LOGIC`. The
  Objective-C part is `@feat(MACOS)`; nothing of it is compiled on Windows, Linux or wasm.
- **Objective-C** (on egui_cocoa's `objc` runtime bindings, no objc2): `PlatformNode` is an `NSAccessibilityElement`
  subclass made at run time (`AccessKitNode`, node.c3) with every method Rust declares (~55 selectors: role,
  subrole, role description, title, value, frame, parent / children / window, focus, enabled, selection, rows,
  tabs, linked elements, actions (`accessibilityPerformPress` / `Increment` / `Decrement` / `Pick`,
  `accessibilityPerformAction:` with `AXScrollToVisible`), the text methods (selected text and range, line for
  index, range for line / position / index, string / attributed string / frame / style range for range, number of
  characters, insertion line), `accessibilityAttributeValue:` for the braille and DOM attributes, and
  `isAccessibilitySelectorAllowed:`). `SubclassingAdapter` (subclass.c3) dynamically subclasses the view
  (`AccessKitSubclassOf<Class>`) for `accessibilityChildren`, `accessibilityFocusedUIElement` and
  `accessibilityHitTest:`, keeps its state in an associated object and restores the class when freed, refusing views
  already observed with KVO, as Rust does. Notifications are posted with `NSAccessibilityPostNotification` (and
  announcements with the priority user info).
- **Memory**: Rust's `Rc<Context>` / `Weak<Context>` are explicit strong / weak counts on `Context`; the node objects
  hold weak references in an ivar record freed in their `dealloc`. Everything comes from the adapter's allocator.
- **API differences**: `update_if_active` takes the `TreeUpdate*` and returns `QueuedEvents?`; failures that Rust
  panics on are excuses (`ALREADY_INSTANTIATED`, `KEY_VALUE_OBSERVED`, `NO_CONTENT_VIEW`, `SUBCLASS_FAILED`,
  `ACCESSIBILITY_UNAVAILABLE`); handlers are borrowed interfaces.
- **egui glue**: `accesskit_macos::WinitAdapter` (winit.c3) is egui_winit's `AccessKitAdapter`; egui_cocoa's
  `Window.init` installs it on the content view before the window is shown (`WindowOptions.disable_accesskit` turns it
  off), `Window.init_accesskit(handler, user)` sets the event handler as on Windows and Linux, `attach_state` hands
  it to the `State`, `destroy` frees it. eframe enables it for every native window on macOS.
- **Tests**: `tests/accesskit_macos_test.c3`: 47 tests of the logic run on every OS (role and subrole mapping,
  NodeWrapper title / label / value, selectors, action requests, the events of tree updates including live-region
  announcements, subtree removal, selected rows and the text-before-selection ordering, and the NSRange conversions
  with surrogate pairs), plus the port of Rust's 8 `SubclassingAdapter` integration tests (macOS only, type-checked,
  never run). Rust has no unit tests in the crate. What only a Mac can verify: the runtime class creation and method
  type encodings, the dynamic subclassing and KVO interplay, coordinate conversion, notifications and VoiceOver itself.

## egui_kittest

Scanned 2026-12-22: 163 public items in `crates/egui_kittest/src` (inherent `impl` methods, types, consts), against
`src/egui_kittest` (module `egui_kittest`, behind the feature `EGUI_KITTEST`, never built for wasm32). 162 present,
1 partial, 0 missing (99.7%, 2026-12-23: `RecordingError` ported; before: 161 / 2; before the second 2026-12-22 pass: 147 present, 16 partial, 95%; before the first: 113
present, 10 partial, 40 missing, 72%).

- **AccessKit (2026-12-22)**: as in Rust, `HarnessBuilder` turns on `Context.enable_accesskit()` and each step
  applies `PlatformOutput.accesskit_update` to an `accesskit_consumer::Tree` (the `kittest` field; Rust's
  `kittest::State`). A `Node` is an `accesskit_consumer::NodeRef` plus the harness. The AccessKit actions
  (`click_accesskit`, `focus`, `scroll_to_me`, `scroll_down|up|left|right`, `increment/decrement_accesskit`,
  `set_value_accesskit`, `set_text_value_accesskit`, `replace_selected_text_accesskit`) queue real
  `Event::AccessKitActionRequest`s, and `query_all` filters label nodes through `labelled_by` like kittest.
- **Present**: `Harness` (`run`, `try_run`, `run_ok`, `try_run_realtime`, `step`, `run_steps`, `fit_contents`,
  `set_size`, `set_pixels_per_point`, `input`/`input_mut`, `ui_id`, `state`/`state_mut`, `event`,
  `event_modifiers`, `key_down/up/press/combination[_modifiers]`, `hover_at`, `drag_at`, `drop_at`,
  `remove_cursor`, `mask`, `set_render_every_step`, `set_render_cursor`, `render`, `root`,
  `unnamed_widgets`/`check_accessibility`, the snapshot methods, viewport `InnerSize` and screenshot commands),
  `harness::new_ui` / `new_ui_state` / `builder`, every `HarnessBuilder` option except those below, `Node` (all
  input methods, `rect`, `value`, `is_focused`, the `*_accesskit` actions), `ExceededMaxStepsError`,
  `TestRenderer`, `SnapshotOptions`, `OsThreshold` (as `OsThresholdF32`/`OsThresholdUsz`), `SnapshotError`,
  `SnapshotResults`, `try_image_snapshot[_options]`, `image_snapshot[_options]`. The kittest `Queryable` methods
  (`query_all`/`get_all`/`query`/`get` and their `_by_label`, `_by_label_contains`, `_by_role`,
  `_by_role_and_label`, `_by_value`, `_by` forms), `By` (`label`, `label_contains`, `include_labels`,
  `include_text_runs`, `predicate`, `role`, `value`, `recursive`) and the node accessors (`role`, `label`,
  `numeric_value`, `toggled`, `is_expanded`, `is_disabled`, `parent`, `children`, `children_recursive`) are on both
  `Harness` and `Node`.
- **Present (added 2026-12-22)**: `Config` / `OsConfig` / `config()` / `Config::global` and all their getters, loaded
  from the first `kittest.toml` found walking up from the working directory (config.c3: a TOML subset parser for
  the keys kittest knows: comments, `[windows]`/`[mac]`/`[linux]` tables, dotted keys, inline tables, basic and
  literal strings, integers with `_`/`0x`/`0o`/`0b`, floats, booleans; unknown keys and wrong types are errors like
  serde's `deny_unknown_fields`; the deprecated `failed_pixel_count_threshold` key is accepted), feeding
  `SnapshotOptions::new`, `OsThreshold` defaults, `diagnostic_max_steps`, `wait_for_loading` and the alignment check.
  `HarnessBuilder::allow_missing_glyphs` (the harness default is egui's `MissingGlyphPolicy.PANIC`),
  `with_painted_vertical_alignment_check` and `Harness::assert_painted_vertical_alignment` (alignment.c3; the check
  runs before every snapshot and saves `{name}.alignment-{n}.new.png` crops), `SnapshotOptions::failed_pixel_count_threshold`
  (+ `with_os_...`, deprecated like Rust), `Harness::debug_open_snapshot` (temp PNG opened with `start`/`open`/
  `xdg-open`), `RECORD_ENV_VAR`, `RecordingOptions`, `RecordingPlugin` (`new`, `is_active`, `finish`),
  `Harness::start_recording` / `finish_recording` / `is_recording` (and auto-recording with `KITTEST_RECORD=1`),
  `TestRenderer::setup_eframe`, `LazyRenderer::new`, `default_wgpu_setup`, `WgpuTestRenderer` (`new`, `from_setup`,
  `from_render_state`, `with_render_options`), `HarnessBuilder::with_render_options` / `wgpu` / `wgpu_setup` (wgpu.c3,
  feature `EGUI_WGPU`: headless egui_wgpu rendering into a texture, read back with 256-byte row padding removed),
  `HarnessBuilder::build_eframe`, `Harness::new_eframe`, `Harness::spawn_eframe_app` (eframe.c3, feature
  `EGUI_KITTEST_EFRAME`).
- **Present (second pass, 2026-12-22)**: `Harness::output` (the field is `output_`; `get_output` stays as an alias),
  `Harness::kittest_state` (the `kittest` field, an `accesskit_consumer::Tree*`), `Harness::into_state` (frees the
  harness and returns the state pointer, C3 having no moves), `SnapshotOptions::threshold` / `output_path` /
  `max_failed_pixels` (the fields are `threshold_` / `output_path_` / `max_failed_pixels_`, the port's builder
  convention; the `with_*` names stay, `with_os_threshold` / `with_os_max_failed_pixels` take the `OsThreshold`s),
  `EventQueue` (`alias EventQueue = List{Event}`: a harness is used from one thread, so no `Mutex`), `Node::new`
  (`node::new(accesskit_node, harness)`: the harness gives the queue and the pixels per point), `Config::output_path`
  (the field is `output_path_`), `create_render_state` (returns only the `RenderState`, which holds the only
  reference to its wgpu instance, as Rust's `Arc`), `AppKind::run` (crate-private in Rust: `AppKind` is `pub(crate)`;
  internal here too), `LazyRenderer` (a struct with an `initialized` flag for Rust's two enum variants; see the
  deviations), and video recording: `RecordingPlugin::finish` / `Harness::finish_recording` encode the frames
  themselves as an animated PNG (apng.c3: the first frame whole as the default image, then only the rectangle that
  changed, lossless, plays forever) at `RecordingOptions.path` with the extension `.png`, with Rust's timing (one frame
  time per captured frame, unchanged frames omitted, the last frame held `round(frame_rate)` more frame times) and
  Rust's pointer shape painted in each frame. `RecordingOptions.format = PNG_FRAMES` keeps the old output (numbered PNG
  frames plus an ffmpeg `frames.ffconcat` list in a folder named after the path); auto-recording (`KITTEST_RECORD`)
  writes `{output_path}/recordings/recording_{id}.png`.
- **Partial**: `SnapshotResult` is `void?` (C3 cannot alias an optional type).
- **`RecordingError`** (full since 2026-12-23): the struct `RecordingError` (`kind`, `path`, `err`, `free()`, `%s`
  prints Rust's `Display` text), filled in through the optional out-parameter of `Harness.finish_recording(error,
  allocator)` / `RecordingPlugin.finish(allocator, error)`, like `SnapshotError`; `kind` is one of the faults
  `RECORDING_NOT_RECORDING` / `RECORDING_NO_FRAMES` / `RECORDING_IO` that the functions also return. `Io { path, err }`
  keeps its path and io fault. `Ffmpeg { message }` has no counterpart since no ffmpeg is run.
- **Deviations**: `get_*` abort like Rust's panics; `query_*` return `Node?` (`NO_NODE`). `Harness.snapshot` aborts
  at once on failure (Rust collects and panics on drop). Snapshots are rendered by `SoftwareRenderer` (CPU,
  matching egui-wgpu's `PREDICTABLE` shading, byte-identical on Windows and Linux), so baselines in
  `tests/snapshots/` are our own, not Rust's PNGs. The harness is heap-allocated (`Harness*`, freed with `free`).
  Invisible widgets get no node (as in Rust). Recordings are animated PNGs, not H.264 MP4s (no external encoder; an
  H.264 encoder is out of scope). Without `EGUI_WGPU` `lazy_renderer::default_()` builds a `SoftwareRenderer` (Rust has
  no renderer then), and the harness default stays the `SoftwareRenderer` even with `EGUI_WGPU` (Rust's default is
  wgpu) so that baselines do not depend on the GPU.
- **Missing**: nothing. The painted vertical alignment check is on in every test, as in Rust.

### Test parity

| Rust tests | Rust | ported | skipped | C3 file |
|---|---|---|---|---|
| egui_kittest `tests/` tests.rs, regression_tests.rs, multipass.rs, context_setup.rs, screenshot.rs, wait_for_loading.rs, missing_glyphs.rs, and the `src/` unit tests | 63 | 60 (+ the README example) | 3 | `tests/egui_kittest_test.c3`, `tests/egui_kittest_features_test.c3` (missing_glyphs.rs, config.rs, recording.rs, texture_to_image.rs, alignment.rs: 13) |
| egui_kittest `tests/` accesskit.rs, accessibility_check.rs, discard_invisible_accessibility.rs, menu.rs, menu_focus.rs, popup.rs | 68 | 68 | 0 | `tests/egui_kittest_accesskit_test.c3` |
| egui `tests/` (drop_zone, ime, sizing_pass), `tests/egui_tests` test_click_or_drag.rs and regression_tests.rs `tooltip_should_hand_over_to_neighboring_widget` (the hit-test tests), and egui_extras `tests/` (syntax_highlighting, table_resize_line, table_style) | 26 | 26 | 0 | `tests/egui_kittest_egui_test.c3` |
| renderer, PNG, diff and snapshot files (C3 only) | | 16 | | `tests/egui_kittest_snapshot_test.c3` |
| config parser, `LazyRenderer`, `debug_open_snapshot`, APNG encoder, recording (animated PNG, PNG frames), alignment panic, Rust-named accessors (C3 only) | | 13 | | `tests/egui_kittest_features_test.c3` |
| wgpu test renderer (C3 only; feature `EGUI_WGPU`) | | 3 | | `tests/egui_kittest_wgpu_test.c3` |
| eframe apps (C3 only; feature `EGUI_KITTEST_EFRAME`) | | 4 | | `tests/egui_kittest_eframe_test.c3` |

Skip reasons are listed at each skipped test in the C3 files: no HTTPS image loading (`should_wait_for_images`) and two
Window sizing differences (`window_resize_wraps_to_content_min_width`: besides the wrap width, the C3 Context requests
an immediate repaint while anything is dragged, which Rust does not, so `run` never settles mid-drag;
`window_fixed_size_is_outer_size`: the fixed height is not honoured when the contents allocate `available_size()`).
Ported on 2026-12-22: `window_resize_handles_are_named` (the C3 Window now has Rust's eight named, non-focusable
`SPLITTER` resize handles: four edges and four corners), `unnamed_button_fails_the_harness` (the `#[should_panic]` is
caught with a panic handler and `setjmp`/`longjmp`, `@catch_panic`), `slider_named_by_tooltip_keeps_name_when_number_field_has_focus`
(passes as is) and `test_interactive_tooltip`, which needed two egui fixes: an immediate repaint request now causes two
repaints, as in Rust (`ViewportRepaintInfo.outstanding`, which starts at 0 instead of Rust's 1, so the first pass
of a viewport is not repeated unasked; this is what lets `Harness.run` reach the end of the tooltip
delay, and it replaces the harness's own "repaint after input" workaround), and the `TOOLTIP` and `DEBUG` orders allow
interaction like Rust's `Order::allow_interaction`, so an interactive tooltip gets the pointer. The tooltip now
appears during `run` (as in Rust) rather than during the next `fit_contents`, so `test_tooltip_shown.png` was
re-recorded: the tooltip is now clamped into the screen and overlaps the labels, like Rust's own snapshot.
