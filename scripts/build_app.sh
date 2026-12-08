#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/AntigravityDuduPet.app"

"$ROOT/scripts/build.sh"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/pets/dudu" "$APP/Contents/Resources/pets/dudu-window"
cp -f "$ROOT/.build/antigravity-dudu-pet" "$APP/Contents/MacOS/antigravity-dudu-pet"
cp -f "$ROOT/Resources/pets/dudu/pet.json" "$APP/Contents/Resources/pets/dudu/pet.json"
cp -f "$ROOT/Resources/pets/dudu/spritesheet.webp" "$APP/Contents/Resources/pets/dudu/spritesheet.webp"
cp -f "$ROOT/Resources/pets/dudu-window/pet.json" "$APP/Contents/Resources/pets/dudu-window/pet.json"
cp -f "$ROOT/Resources/pets/dudu-window/spritesheet.webp" "$APP/Contents/Resources/pets/dudu-window/spritesheet.webp"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AntigravityDuduPet</string>
  <key>CFBundleDisplayName</key><string>Antigravity 嘟嘟</string>
  <key>CFBundleIdentifier</key><string>com.local.antigravity-dudu-pet</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleExecutable</key><string>antigravity-dudu-pet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep -s - "$APP" >/dev/null 2>&1 || echo "warn: codesign skipped"
echo "Built: $APP"
