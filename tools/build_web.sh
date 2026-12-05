#!/usr/bin/env bash
# Exports the big screen as a web page into build/web (needs Godot 4.5 + export templates).
# The relay then serves it at http://localhost:8080/host
set -e
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
mkdir -p build/web && touch build/.gdignore
"$GODOT" --headless --import >/dev/null 2>&1 || true
"$GODOT" --headless --export-release "Web" build/web/index.html
rm -rf build/web/play && cp -r relay/public build/web/play
echo "Done: build/web. Start the relay (cd relay && npm start) and open http://localhost:8080/host"
