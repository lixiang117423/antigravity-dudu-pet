#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/.build/test_scratch"

swiftc \
  -swift-version 5 \
  "$ROOT"/Sources/AntigravityDudu/*.swift \
  "$ROOT"/Tests/RunTests.swift \
  -framework AppKit \
  -framework Foundation \
  -framework CoreGraphics \
  -framework ImageIO \
  -lsqlite3 \
  -o "$ROOT/.build/test_runner"

"$ROOT/.build/test_runner" "$ROOT"
/usr/bin/python3 "$ROOT/Tests/test_dudu_hook.py" "$ROOT/.build/test_scratch"
