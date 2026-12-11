#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build_app.sh"

SRC="$ROOT/build/AntigravityDuduPet.app"
if [ -w "/Applications" ]; then
  DEST="/Applications/AntigravityDuduPet.app"
else
  mkdir -p "$HOME/Applications"
  DEST="$HOME/Applications/AntigravityDuduPet.app"
fi

ditto "$SRC" "$DEST"
codesign --force --deep -s - "$DEST" >/dev/null 2>&1 || true
mdimport "$DEST" >/dev/null 2>&1 || true
echo "Installed: $DEST"
