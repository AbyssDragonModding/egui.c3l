# Build widget_gallery_web for the browser and assemble dist/ (app.wasm + egui.js + index.html).
# Serve it with any static server, e.g.:  python -m http.server 8765 --bind 127.0.0.1 --directory dist
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
c3c build
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
New-Item -ItemType Directory -Force dist | Out-Null
Copy-Item build/widget_gallery_web.wasm dist/app.wasm
Copy-Item ../../web/egui.js, ../../web/index.html dist/
Write-Host "Built dist/. Serve it, e.g.: python -m http.server 8765 --bind 127.0.0.1 --directory dist (or run ./serve.ps1)"
