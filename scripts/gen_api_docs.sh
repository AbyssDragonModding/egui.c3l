#!/usr/bin/env bash
# Regenerate the HTML API docs in docs/api/index.html with `c3c docgen`.
#
# `c3c docgen` refuses to run on a library (.c3l) project, so this script:
#   1. creates a temporary binary project with `c3c init` outside the repo,
#   2. copies the library's src/ (all modules, plus the files they `$embed`) and fonts/ into it,
#   3. writes a project.json that enables every renderer/backend feature and the vendor libraries in vendor/,
#   4. runs `c3c docgen` once per target (windows-x64, linux-x64, macos-aarch64, wasm32), appending each to one
#      docs.html, so the platform-gated modules (win32 / x11 / cocoa / web / accesskit_*) are all included and
#      the viewer badges declarations that differ between targets,
#   5. post-processes the embedded JSON (python): drops the vendor bindings (vulkan, webgpu, glfw, sdl3, opengl),
#      which are third-party libraries and not egui's API, and rewrites the absolute source paths of the temporary
#      project to `../../src/...`, so "Defined in" links open the repo's sources,
#   6. copies the result to docs/api/index.html and deletes the temporary project.
#
# Usage (Git Bash on Windows, or any POSIX shell), from anywhere:
#   bash scripts/gen_api_docs.sh
# Requires c3c 0.8.7 and python 3 on PATH.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO/docs/api"
FEATURES='"EGUI_VULKAN", "EGUI_WGPU", "EGUI_GLOW", "EGUI_GLFW", "EGUI_SDL3", "EGUI_GFX", "EGUI_KITTEST", "EGUI_KITTEST_EFRAME"'
LIBS='"vulkan", "webgpu", "glfw", "sdl3", "opengl"'
# wasm32: only the features/libraries that support the web (glfw/sdl3/vulkan can't target wasm32).
WASM_FEATURES='"EGUI_WGPU", "EGUI_GLOW"'
WASM_LIBS='"webgpu", "opengl"'
NATIVE_TARGETS=(windows-x64 linux-x64 macos-aarch64)

command -v c3c >/dev/null || { echo "c3c not found on PATH" >&2; exit 1; }
# The first python that really runs (on Windows `python3` may be the Microsoft Store stub).
PY=""
for p in python3 python py; do
	if command -v "$p" >/dev/null && "$p" -c "import json" >/dev/null 2>&1; then PY="$p"; break; fi
done
[ -n "$PY" ] || { echo "python 3 not found on PATH (needed to post-process the docs)" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PROJ="$TMP/egui_docs"

# 1. Temporary binary project.
(cd "$TMP" && c3c init egui_docs >/dev/null)
rm -f "$PROJ/src/main.c3"

# 2. Library sources (with the shaders / icon they `$embed`) and the fonts epaint embeds from ../../../fonts.
cp -r "$REPO/src/." "$PROJ/src/"
cp -r "$REPO/fonts" "$PROJ/fonts"

# 3. project.json; c3c wants a Windows path for the vendor folder on Windows.
VENDOR="$REPO/vendor"
command -v cygpath >/dev/null && VENDOR="$(cygpath -m "$VENDOR")"
write_project() # features, libs
{
	cat > "$PROJ/project.json" <<EOF
{
  "langrev": "1",
  "warnings": [ "no-unused" ],
  "dependency-search-paths": [ "$VENDOR" ],
  "dependencies": [ $2 ],
  "features": [ $1 ],
  "version": "0.1.0",
  "sources": [ "src/**" ],
  "build-dir": "build",
  "output": "build",
  "targets": { "egui_docs": { "type": "executable" } }
}
EOF
}

# 4. docgen, one target at a time, appended into one docs.html.
LOG="$TMP/docgen.log"
run_docgen() # target, [--append]
{
	echo "docgen: $1"
	if ! (cd "$PROJ" && c3c docgen --emit-stdlib=no --target "$1" ${2:-} >>"$LOG" 2>&1); then
		grep -E ': error:|cannot be used' "$LOG" >&2 || tail -20 "$LOG" >&2
		exit 1
	fi
}
write_project "$FEATURES" "$LIBS"
APPEND=""
for t in "${NATIVE_TARGETS[@]}"; do run_docgen "$t" $APPEND; APPEND="--append"; done
write_project "$WASM_FEATURES" "$WASM_LIBS"
run_docgen wasm32 --append

# 5. Post-process the embedded data.
"$PY" - "$PROJ/docs.html" <<'EOF'
import json, re, sys
path = sys.argv[1]
html = open(path, encoding="utf-8").read()
VENDOR = {"vulkan", "webgpu", "glfw", "sdl3", "opengl"}
PUSH = re.compile(r'EMBEDDED_JSON_LIST\.push\(\{ target: "([^"]*)", data: ')
# Project-relative (`src/...`) or absolute (`.../egui_docs/src/...`) paths of the temporary project.
SRC = re.compile(r'^(?:.*?/egui_docs/)?src/')
def fix_files(node):
	if isinstance(node, dict):
		for k, v in node.items():
			if k == "file" and isinstance(v, str): node[k] = SRC.sub("../../src/", v.replace("\\", "/"))
			else: fix_files(v)
	elif isinstance(node, list):
		for v in node: fix_files(v)
out, pos, dec = [], 0, json.JSONDecoder()
for m in PUSH.finditer(html):
	if m.start() < pos: continue
	data, end = dec.raw_decode(html, m.end())
	mods = data["modules"]
	for name in [n for n in mods if n.split("::")[0] in VENDOR]: del mods[name]
	fix_files(data)
	print(f"  {m.group(1)}: {len(mods)} modules")
	out += [html[pos:m.end()], json.dumps(data, ensure_ascii=False, separators=(",", ":"))]
	pos = end
out.append(html[pos:])
html = "".join(out).replace("<title>C3 Docgen Viewer</title>", "<title>egui.c3l API</title>")
open(path, "w", encoding="utf-8", newline="\n").write(html)
EOF

# 6. Install.
mkdir -p "$OUT_DIR"
cp "$PROJ/docs.html" "$OUT_DIR/index.html"
echo "Wrote $OUT_DIR/index.html ($(du -h "$OUT_DIR/index.html" | cut -f1))"
