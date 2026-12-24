# AGENTS.md — C3 Language Conventions & Rust Porting Guide

This document defines the coding conventions, design patterns, and Rust-to-C3 porting rules used in this repository
(a native C3 port of [egui](https://github.com/emilk/egui)), based on the official
[C3 documentation](https://c3-lang.org/all/). The target compiler is **c3c 0.8.7**.

AI agents working in this repository MUST follow these rules strictly. When the code and this file disagree, match
the existing code and update this file.

---

## 1. Core Rules

* **Native vectors for math and colour.** Every Rust math/colour wrapper (`Vec2`, `Pos2`, `Rgba`, `Color32`, …) is an
  `alias` of a C3 native vector (`float[<2>]`, `float[<4>]`, `char[<4>]`), never a struct of loose fields.
* **C3 error handling.** Fallible functions return optionals (`T?`) and fail with faults declared with `excuse`.
  No sentinel error codes, no `bool ok` out-parameters.
* **Struct methods.** Behaviour lives on `fn Ret Type.method(...)`. Free functions are only for constructors and
  genuinely free Rust functions.
* **Lambdas, not closures.** Rust closures become C3 function pointers / lambdas plus an explicit `void* user`
  context argument.
* **One module per crate.** Each Rust crate is its own C3 module (`emath`, `ecolor`, `epaint`, `egui`, `egui_extras`,
  `egui_plot`, `eframe`, `egui_winit`, `egui_vulkan`, `egui_glow`, `egui_wgpu`, …). Sub-modules group constructors.
* **Examples are one file, one module.** Each example under `examples/` (and the README example) is a single
  `src/main.c3` with exactly one `module` declaration and no sub-modules; its constructors are plain functions in
  that module (`fn MyEguiApp* new_app(Allocator allocator, eframe::CreationContext* cc)` for Rust's
  `MyEguiApp::new(cc)`). Only `widget_gallery_vulkan` is split, one file per module, because it is so large;
  `widget_gallery_web` shares those page files (its project compiles `../widget_gallery_vulkan/src/gallery/**`)
  behind its own one-module web host, instead of keeping a second copy.
* **Stay close to the Rust API.** Keep Rust names, argument order and semantics; deviate only where C3 forces it, and
  document the deviation.
* **Port the docs.** Where Rust has `///` / `//!` doc comments, the C3 item gets a `<* ... *>` doc comment carrying
  the same text, plus a `(Rust: ...)` reference when the name or shape differs.

---

## 2. Naming & Formatting

* **Types** (structs, unions, enums, interfaces, typedefs, aliases): `PascalCase` (`Pos2`, `ViewportBuilder`).
* **Functions, methods, variables:** `snake_case` (`request_repaint`, `self.is_open`).
* **Constants, enum values, faults:** `UPPER_SNAKE_CASE` (`POS2_ZERO`, `Align.CENTER`, `NO_STORAGE`).
* **Modules:** `lowercase_with_underscores`, nested with `::` (`module emath::pos2;`).
* **Rust names that are C3 keywords** get a trailing underscore: `union_`, `any_`, `default_`.
* **Builder fields vs. builder methods:** when a Rust builder method has the same name as the field it sets, the field
  gets a trailing underscore and the method keeps the Rust name:
  `PopupAnchor anchor_;` + `fn Popup Popup.anchor(self, PopupAnchor a)`.
* **Getters that would clash with a field** keep the Rust name, and the field gets the trailing underscore instead
  (c3c rejects a method named like a field): `Rect rect_;` + `fn Rect LeafNode.rect(&self)`, as in
  `LeafNode.rect()` / `tabs()`, `SplitNode.rect()`, `WindowState.dragged()` (egui_dock) and the accesskit_consumer
  getters (`NodeRef.id()`). Do this for new code and when touching such a getter. Older egui code still has
  `get_x()` getters next to a public field of the Rust name (`Ui.get_ctx()`, `Popup.get_ctx()`, the getters in
  `src/egui/field_getters.c3`); they stay until they are migrated, so don't add new `get_x()` getters.
* Indent with tabs; opening braces of top-level declarations go on their own line, matching the existing sources.

---

## 3. Idiomatic C3 Basics

### Modules & Imports
Every file starts with a `module` declaration. Platform/renderer-specific modules are gated with `@feat`.
```c3
module egui_glow @feat(EGUI_GLOW);

import std::io;
import emath, epaint, egui;
```

### Type Aliases (not `def`)
Use `alias` for type and function-pointer aliases, and `typedef` for a distinct type.
```c3
alias Pos2 = float[<2>];
alias UiFn = fn void(Ui* ui, void* user);
typedef TextureId = ulong;
```

### Slices & Arrays
Prefer slices (`Type[]`) over pointer + length pairs.
```c3
fn void process_buffer(char[] data)
{
	foreach (i, b : data)
	{
		// ...
	}
}
```

### Defer & Resource Cleanup
Use `defer` (and `defer catch` / `defer try`) instead of RAII / `Drop`.
```c3
File file = file::open("config.json", "r")!;
defer (void)file.close();
```

### Memory Management & Allocators
C3 has no `Box`, `Rc`, `Arc` or `Drop`. Memory is managed through **allocators** and explicit ownership:

* **Anything that allocates takes an allocator.** The parameter is always named `allocator` and typed `Allocator`.
  Never allocate behind the caller's back with a hard-coded allocator. Default it to `tmem` for results that are only
  needed briefly, or `mem` (the heap) for results the caller keeps; leave it without a default when the caller must
  decide (constructors and `init` of owning types, copies that outlive the call).
* **Allocator parameter order:**
  1. **Required allocator (no default): first parameter**, right after `self`, as in the C3 standard library
     (`List.init(&self, Allocator allocator, ...)`, `string::format(allocator, fmt, ...)`, `s.copy(allocator)`):
     `fn String unescape(Allocator allocator, String s)`, `fn void Foo.init(&self, Allocator allocator, usz capacity = 16)`.
  2. **Defaulted allocator (`= tmem` / `= mem`): last parameter**, after every other parameter, including the other
     optional ones. The Rust arguments then keep their Rust order and positions, and callers that don't care about
     memory leave it out: `fn NodeRef[] NodeRef.filtered_children(&self, Filter filter, void* user = null, Allocator allocator = tmem)`.
     Callers that need a different allocator pass it by name, without filling in the optionals before it:
     `node.filtered_children(filter, allocator: mem)`.
  3. **Never in the middle**: a required allocator comes before every other parameter, a defaulted one after every
     other parameter.
  4. **Variadics and macros**: put the allocator first (`fn String fmt(Allocator allocator, String format, args...)`),
     since nothing can follow a variadic list.
* **Every owning type has `free` / `destroy`.** A struct that owns memory remembers the allocator it was built with
  and releases it in `fn void Foo.free(&self)` (or `destroy` for things that also own OS/GPU resources). Callers pair
  creation with `defer x.free();`.
* **Per-frame data uses the frame allocator.** Data that only lives for one egui pass (shapes, layout scratch, widget
  text) is allocated from `ctx.frame_allocator()`, the allocator passed to `Context.begin_pass` (normally `tmem` inside
  an `@pool()` scope). It is freed all at once when the pool ends; never keep a pointer to it across frames.
* **Grouped lifetimes use an arena.** Data that lives and dies together (e.g. a cached galley and its buffers) goes in
  its own `DynamicArenaAllocator`, freed in one call.

| Rust | C3 |
| :--- | :--- |
| `Box<T>` | `T* x = alloc::new(allocator, T);` — one owner, freed in its owner's `free` / `destroy` |
| `Vec<T>`, `String`, `HashMap` | `List{T}`, `String` / `DString`, `HashMap{K, V}` initialised with an allocator; freed by the owner |
| `Rc<T>` / `Arc<T>` (shared, read-mostly) | One owner (usually `Context`, `Fonts` or `TextureManager`) holds the data; everyone else borrows a plain `T*` that must not outlive the owner |
| `Arc<T>` where Rust really shares ownership | An explicit retain count on the owner, as with `TextureManager.retain` / `free` (`TextureHandle`) |
| `Arc<Mutex<T>>` | Owner-held data guarded by a `Mutex` from `std::thread` |
| `Drop` | `free` / `destroy` method, called via `defer` |
| `Cow<'a, str>` | `String` plus a note in the doc comment saying who owns it; copy with `.copy(allocator)` when it must outlive the source |
| Lifetimes `'a` | Documented in the doc comment ("valid until the end of the pass") |

```c3
<* Format a greeting into memory from `allocator`. *>
fn String format_greeting(String name, Allocator allocator = tmem)
{
	return string::format(allocator, "Hello, %s!", name);
}

fn void example()
{
	String kept = format_greeting("egui", mem); // heap: the caller owns it
	defer kept.free(mem);

	@pool()
	{
		String temp = format_greeting("frame"); // tmem: freed when the pool ends
	};
}
```

### Contracts & Doc Comments
Doc comments use `<* ... *>`. Use `@param`, `@return`, `@require` and `@ensure` instead of manual asserts.
```c3
<*
 Get the atom at index `i`.

 @require i < self.len : "Index out of bounds"
*>
fn Atom Atoms.get_value(&self, usz i) @operator([]) => self.items[i];
```

---

## 4. Rust-to-C3 Mapping

| Rust | C3 | Notes |
| :--- | :--- | :--- |
| `trait Foo` | `interface Foo` | Optional trait methods (with default bodies) are `@optional`. |
| `impl Foo for Bar` | `struct Bar (Foo) { ... }` | Interface methods are implemented with `@dynamic`. |
| `impl Bar { fn m(&self) }` | `fn Ret Bar.m(&self)` | `&self` for `&self` / `&mut self`; `self` for by-value (builders). |
| `Bar::new(..)` / `Bar::from_x(..)` | `bar::new(..)` / `bar::from_x(..)` | Constructors and associated consts live in a lowercase sub-module named after the type. |
| `Result<T, E>` | `T?` + `excuse` | Propagate with `!`, handle with `catch` / `??`, assert with `!!`. |
| `Option<T>` (return value) | `T?` | Fail with a fault (e.g. `NOT_FOUND`) for `None`. |
| `Option<T>` (field / argument) | `bool has_x;` + `T x;`, or a nullable pointer | Optionals can't be stored in fields. |
| Math / colour structs | `alias X = float[<N>]` | Element-wise ops and swizzles (`.xy`, `.rgb`) are built in. |
| Closures `\|x\| ...` | `fn` lambda + `void* user` | Callback aliases always end in `void* user`; the method takes `void* user = null`. |
| `#[derive(Debug, PartialEq)]` | `to_format` (`@dynamic`), `@operator(==)` | Implement only what is used. |
| Generics `<T>` | Generic modules `module foo {Type};` | Parameterized at module level. |
| `match` | `switch` | No implicit fall-through; use `nextcase`. |
| `Drop` | `defer` / `.free()` / `.destroy()` | Explicit lifecycle management. |
| `Box` / `Rc` / `Arc` | Allocator + single owner | See "Memory Management & Allocators". |
| `#[cfg(feature = "x")]` | `@feat(X)` / `$if` | Features are set via `-D EGUI_VULKAN` etc. |
| `#[cfg(target_arch = "wasm32")]` | `@feat(WASM)` / `env::WASM` | |

---

## 5. Porting Examples

### Traits → Interfaces
Declare an `interface`; a struct implements it by listing it in parentheses, and each implemented method is marked
`@dynamic`. Rust trait methods with a default body become `@optional`.

```c3
module eframe;

<* Your application (Rust: the `eframe::App` trait). *>
interface App
{
	<* Show the UI of this frame (Rust: `App::ui`). *>
	fn void ui(Ui* ui, Frame* frame);
	<* Called once on shutdown (Rust: `App::on_exit`). *>
	fn void on_exit(Context* ctx) @optional;
}
```

```c3
module my_app;
import egui, eframe;

struct MyApp (eframe::App)
{
	String name;
	int age;
}

fn void MyApp.ui(&self, Ui* ui, eframe::Frame* frame) @dynamic
{
	ui.heading("My egui Application");
}
```

### `impl` Blocks → Struct Methods & Constructor Sub-modules
Methods are declared one by one with `Type.method`. Constructors are **not** methods: they are free functions in a
sub-module named after the type, so the call reads like Rust (`Pos2::new` → `pos2::new`).

```c3
module emath;

<* A position on screen (Rust: `emath::Pos2`). *>
alias Pos2 = float[<2>];

<* The distance to another point (Rust: `Pos2::distance`). *>
fn float Pos2.distance(self, Pos2 other) => (self - other).length();

module emath::pos2;
import emath;

<* The zero position, the origin (Rust: `Pos2::ZERO`). *>
const Pos2 ZERO = { 0, 0 };

<* `{ x, y }` (Rust: `Pos2::new`). *>
fn Pos2 new(float x, float y) => { x, y };
```

Builders take and return `self` by value so they chain like Rust:
```c3
fn Popup Popup.anchor(self, PopupAnchor anchor) { self.anchor_ = anchor; return self; }
```

### `Result<T, E>` → Optionals & Faults
Declare faults with `excuse`. Return a fault with `return FAULT~;`, propagate with `!`, handle with `catch` or `??`.

```c3
excuse PARSE_ERROR, OUT_OF_RANGE;

fn int? parse_port(String s)
{
	int val = (s.to_int() ?? PARSE_ERROR~)!;
	if (val < 1 || val > 65535) return OUT_OF_RANGE~;
	return val;
}

fn void? start_server(String port_str)
{
	// Propagate the fault, like Rust's `?`
	int port = parse_port(port_str)!;

	// Or handle it explicitly
	int? maybe_port = parse_port(port_str);
	if (catch err = maybe_port)
	{
		io::eprintfn("Failed to parse port: %s", err);
		return err~;
	}
}
```

### Math & Colour Structs → Native Vectors
```c3
alias Vec2 = float[<2>];
alias Rgba = float[<4>];      // linear RGBA
alias Color32 = char[<4>];    // premultiplied sRGBA

fn void example_vectors()
{
	Vec2 pos = { 10.0, 20.0 };
	Vec2 vel = { 1.5, -0.5 };
	pos += vel;                 // element-wise

	Rgba c = { 1.0, 0.5, 0.25, 1.0 };
	float[<3>] rgb = c.rgb;    // swizzle
	float alpha = c.a;
}
```

### Closures → Lambdas + `void* user`
C3 has no capturing closures. Callback aliases take an explicit `void* user` as their last parameter, and the API
method takes the callback followed by `void* user = null`. Pass captured state through `user`.

```c3
alias UiFn = fn void(Ui* ui, void* user);

fn InnerResponse Area.show(&self, Context* ctx, UiFn add_contents, void* user = null);

fn void example(Context* ctx, MyApp* app)
{
	area::new(id::new("my_area")).show(ctx, fn (ui, user) {
		MyApp* app = user;
		ui.label(app.name);
	}, app);
}
```

---

## 6. Agent Checklist Before Completing a Task

1. **No macros for constants/functions:** `const` and `fn`, never C-style `#define`.
2. **Aliases:** `alias` / `typedef`, never the old `def`.
3. **Errors:** fallible operations return `T?`; faults are declared with `excuse`, raised with `FAULT~`, and handled
   with `!`, `catch`, `??` or `!!`. No old `Type!` / `faultdef` syntax.
4. **Vectors:** math and colour types are native `T[<N>]` aliases.
5. **Interfaces & methods:** `struct Foo (Iface)`, implemented methods marked `@dynamic`, defaulted trait methods
   `@optional`; behaviour as `fn Ret Foo.method(&self, ...)`; constructors in a `foo::` sub-module.
6. **Lambdas:** closures ported as `fn` lambdas with a `void* user` context.
7. **Docs:** every item that has Rust docs has a `<* *>` comment with the Rust text.
8. **Memory:** allocating functions take `Allocator allocator` (first when required, last when defaulted, pass it by
   name to skip optionals); per-frame data uses the frame allocator / `tmem`;
   every owning type has `free` / `destroy`; no pointer outlives its owner or its `@pool()`.
9. **Tests:** run the relevant suite from the README (`c3c compile-test ...`) and keep Rust-ported tests under their
   Rust names; `c3c` must build with no errors.
