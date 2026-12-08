#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/.build"

swiftc \
  -swift-version 5 \
  "$ROOT"/Sources/AntigravityDudu/*.swift \
  "$ROOT"/Sources/antigravity-dudu-pet/*.swift \
  -framework AppKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework ImageIO \
  -lsqlite3 \
  -O \
  -o "$ROOT/.build/antigravity-dudu-pet"

echo "Built: $ROOT/.build/antigravity-dudu-pet"
