#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="$HOME/.gemini/config/plugins/antigravity-dudu-pet"

mkdir -p "$TARGET/scripts" "$TARGET/sidecars/dudu-bridge/web"
cp -f "$ROOT/plugin/plugin.json" "$TARGET/plugin.json"
cp -f "$ROOT/plugin/hooks.json" "$TARGET/hooks.json"
cp -f "$ROOT/plugin/scripts/dudu_hook.py" "$TARGET/scripts/dudu_hook.py"
cp -f "$ROOT/plugin/sidecars/dudu-bridge/package.json" "$TARGET/sidecars/dudu-bridge/package.json"
cp -f "$ROOT/plugin/sidecars/dudu-bridge/sidecar.json" "$TARGET/sidecars/dudu-bridge/sidecar.json"
cp -f "$ROOT/plugin/sidecars/dudu-bridge/main.mjs" "$TARGET/sidecars/dudu-bridge/main.mjs"
cp -f "$ROOT/plugin/sidecars/dudu-bridge/web/index.html" "$TARGET/sidecars/dudu-bridge/web/index.html"
chmod +x "$TARGET/scripts/dudu_hook.py"

echo "Installed Antigravity plugin to: $TARGET"
