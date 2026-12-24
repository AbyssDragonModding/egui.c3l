#!/bin/sh
# Build widget_gallery_web, serve dist/ on http://127.0.0.1:$PORT and open it in the default browser.
# Press Ctrl+C to stop the server.
#
#   ./serve.sh                 build, serve on port 8765 and open the Menus page (the radial menus)
#   PAGE=flex-grid ./serve.sh  open another page: a side-panel name, case and punctuation ignored, or its number
#   PAGE= ./serve.sh           open the first page
#   NO_BUILD=1 ./serve.sh      serve the dist/ built last time (it still builds when there is none)
#   NO_BROWSER=1 ./serve.sh    only serve; open the printed address yourself
#   PORT=9000 ./serve.sh       another port
set -e
cd "$(dirname "$0")"
PORT="${PORT:-8765}"
PAGE="${PAGE-menus}"

if [ -z "$NO_BUILD" ] || [ ! -f dist/app.wasm ]; then
	./build.sh
fi

PY=""
for p in python3 python; do
	if command -v "$p" >/dev/null 2>&1 && "$p" -c "import http.server" >/dev/null 2>&1; then PY="$p"; break; fi
done
[ -n "$PY" ] || { echo "python 3 not found on PATH (needed to serve dist/)" >&2; exit 1; }

URL="http://127.0.0.1:$PORT/"
[ -n "$PAGE" ] && URL="$URL#$PAGE"

"$PY" -m http.server "$PORT" --bind 127.0.0.1 --directory dist &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT INT TERM
sleep 1
kill -0 $SERVER 2>/dev/null || { echo "the server stopped (is port $PORT in use? try PORT=...)" >&2; exit 1; }
echo "Serving the widget gallery at $URL  (Ctrl+C to stop)"
if [ -z "$NO_BROWSER" ]; then
	if command -v xdg-open >/dev/null 2>&1; then xdg-open "$URL" >/dev/null 2>&1 || true
	elif command -v open >/dev/null 2>&1; then open "$URL" || true
	fi
fi
wait $SERVER
