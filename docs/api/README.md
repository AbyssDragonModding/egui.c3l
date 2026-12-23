# egui.c3l API reference

`index.html` is the generated API reference of every module in `src/`: emath, ecolor, epaint, accesskit (and its
consumer / Windows / Unix / macOS adapters), egui, egui_extras, egui_plot, egui_dock, egui_graph, egui_webview,
egui_kittest, egui_inspection, eframe, egui_winit, the window backends (win32, x11, cocoa, web, glfw, sdl3) and the
renderers (vulkan, glow, wgpu, gfx). The `<* *>` doc comments are rendered from the sources.

Open it in a browser (it is one self-contained page, about 24 MB; it takes a few seconds to load). Some browsers limit
`file://` pages; if it stays empty, serve the repository instead, for example `python -m http.server` in the repo
root and open `http://localhost:8000/docs/api/`. "Defined in" links point at `../../src/...`, the sources in this
repository.

## How it is generated

`c3c docgen` (c3c 0.8.7) refuses to run on a library (`.c3l`) project, so `scripts/gen_api_docs.sh`:

1. creates a temporary binary project with `c3c init egui_docs` in a temp folder outside the repo,
2. copies `src/` (with the files it `$embed`s) and `fonts/` into it and removes the generated `main.c3`,
3. writes a `project.json` with every feature on (`EGUI_VULKAN`, `EGUI_WGPU`, `EGUI_GLOW`, `EGUI_GLFW`,
   `EGUI_SDL3`, `EGUI_GFX`, `EGUI_KITTEST`, `EGUI_KITTEST_EFRAME`) and the vendor libraries from `vendor/`,
4. runs `c3c docgen --emit-stdlib=no --target <t>` for `windows-x64`, `linux-x64`, `macos-aarch64` and `wasm32`
   (the last with only `EGUI_WGPU` / `EGUI_GLOW` and the webgpu / opengl libraries, as glfw, sdl3 and vulkan can't
   target wasm32), each with `--append` into one `docs.html`. The viewer merges the targets: a declaration that
   differs between platforms is shown once per variant, with the targets it applies to as a badge, so the
   platform-only modules (accesskit_windows / unix / macos, egui_win32 / x11 / cocoa, egui_web, eframe's web runner)
   are all there,
5. post-processes the embedded JSON with python: drops the vendor bindings (`vulkan`, `webgpu`, `glfw`, `sdl3`,
   `opengl`: third-party libraries with their own docs, about half the size) and rewrites the source paths to
   `../../src/...`,
6. copies the result here as `index.html` and deletes the temporary project.

## Regenerating

From the repository root, in Git Bash (or any POSIX shell), with `c3c` and python 3 on `PATH`:

```sh
bash scripts/gen_api_docs.sh
```

It documents the working tree as it is (uncommitted changes included) and takes a few seconds.

## Notes

- Only the `src/` modules are documented: not the C3 standard library, the vendor libraries, the tests or the examples.
- Every module declared in `src/` is included (556 modules from the four targets; about 17,400 declarations).
- docgen also lists `@private` and `@local` items; the "Private" / "Local" toggles in the sidebar show or hide them.
- Don't pass source paths to `c3c docgen` (`c3c docgen src`): with explicit paths it ignores the project's
  `features` and `dependencies`, and every feature-gated module comes out empty.
