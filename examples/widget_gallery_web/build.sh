#!/bin/sh
# Build widget_gallery_web for the browser and assemble dist/ (app.wasm + egui.js + index.html).
# Serve it with any static server, e.g.:  python3 -m http.server 8765 --bind 127.0.0.1 --directory dist
set -e
cd "$(dirname "$0")"
c3c build
mkdir -p dist
cp build/widget_gallery_web.wasm dist/app.wasm
cp ../../web/egui.js ../../web/index.html dist/
echo "Built dist/. Serve it, e.g.: python3 -m http.server 8765 --bind 127.0.0.1 --directory dist (or run ./serve.sh)"
