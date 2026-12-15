# Changelog

## [0.2.12] - 2026-12-15 14:20

### Fixed
- Restored `SessionTrayWindow` to a non-activating resizable `NSPanel` (`canBecomeKey = false`, `.nonactivatingPanel`, `hidesOnDeactivate = false`) and updated `AntigravityActivator` to activate Antigravity only when inactive without `.activateAllWindows`, eliminating focus-bounce window twitching when clicking a session.
- Made `SessionRowView` own all clicks inside its bounds via `hitTest(_:)`, added `FirstMouseButton` for tray buttons, deferred background `update(...)` refreshes during active `mouseDown`/`mouseUp` tracking, tightened `TrayRootView` edge hit zones (`6pt`/`14pt`), and preserved vertical scroll position plus diff-based row reuse across refreshes so sessions open reliably on the first click without jumping.

## [0.2.11] - 2026-12-15 10:00

### Changed
- Removed the `A-`, `A+`, `📌` (pin), and `✕` (close) buttons from the `SessionTrayWindow` header bar to save horizontal header space; font size, pinning, and collapsing remain available via the pet's right-click menu and left-click toggle.

## [0.2.10] - 2026-12-14 17:13

### Changed
- Removed the font-based minimum width from `SessionTrayWindow`; the tray can now shrink below the previous 328–416pt floor to a 1pt AppKit safety floor, while the 760pt maximum width and 78pt minimum height remain unchanged.

## [0.2.9] - 2026-12-11 09:06

### Fixed
- Wrapped `NSGlassEffectView` inside a plain `TrayRootView` container (`SessionTrayWindow.contentView`) with explicit inner-edge/rounded-corner (`10pt`/`20pt`) `resetCursorRects`, `cursorUpdate`, `mouseMoved` (`.activeAlways`), and drag-resizing alongside native outer-frame resizing for macOS 26/27 Tahoe compatibility.

### Added
- `scripts/install_app.sh` to install `AntigravityDuduPet.app` into `/Applications` (or `~/Applications`) and trigger `mdimport` so the app can be reopened anytime via Spotlight.

## [0.2.8] - 2026-12-11 09:01

### Fixed
- Converted `SessionTrayWindow` from `.nonactivatingPanel` (`canBecomeKey = false`, `backgroundColor = .clear`) to a floating `NSWindow` (`styleMask: [.titled, .fullSizeContentView, .resizable]`, `canBecomeKey = true`, `acceptsMouseMovedEvents = true`, minimal non-zero background alpha `0.005`, `invalidateShadow()`, plus `acceptsFirstMouse` on rows) so macOS WindowServer displays classic edge/corner resize cursors reliably even when Antigravity is the active frontmost app.

## [0.2.7] - 2026-12-11 08:49

### Fixed
- Switched `SessionTrayWindow` from `.borderless` to `[.titled, .fullSizeContentView, .resizable, .nonactivatingPanel]` (with transparent hidden titlebar and hidden window buttons) + `NSWindowDelegate` live-resize hooks so macOS WindowServer renders native resize cursors (`↔` / `↕` / `↖↘` / `↗↙`) reliably even while Antigravity is the active frontmost app.

## [0.2.6] - 2026-12-11 08:45

### Added
- Interactive edge and corner resizing (`left`, `right`, `bottom`, `bottomLeft`, `bottomRight`) on `SessionTrayWindow` with native `NSCursor.frameResize` cursors, subtle bottom-right grip indicator, `UserDefaults` persistence (`dudu.trayCustomWidth` / `dudu.trayCustomHeight`), double-click reset, and `重置浮窗大小` context menu action.

## [0.2.5] - 2026-12-09 15:27

### Changed
- Dimmed idle (`空闲`) session rows (`secondaryLabelColor` title, `tertiaryLabelColor` subtitle/badge, softened dot, faint card background, and clear badge fill) plus a hairline divider between active and idle sections.
- Fixed `SessionRowView` layer initialization order (`setupContent()` before `updateBackground()`) so status badge pill fills render consistently on first draw.
- Widened `TrayFontSize.trayWidth` by +20pt and tightened header icon spacing so the top-right close button (`✕`) never clips when `"全部最近"` is shown.

## [0.2.4] - 2026-12-09 13:36

### Changed
- Auto-hide the pet's bottom status pill (`PetView`) whenever all sessions are idle or the session tray is expanded, showing it only when the tray is collapsed and active/attention sessions exist; lifted the tray anchor to sit snugly beneath the sprite when the pill is hidden.

## [0.2.3] - 2026-12-09 13:32

### Changed
- Removed the 0.5pt border stroke from session status badges (`SessionRowView`), keeping a borderless translucent pill fill over Liquid Glass.

## [0.2.2] - 2026-12-09 13:26

### Added
- Inline source project subtitle (`projectName`) displayed in a smaller secondary font directly beneath each session title in `SessionRowView` (with compact single-line fallback when `projectName` is empty).

## [0.2.1] - 2026-12-08 17:37

### Added
- Native macOS **Liquid Glass** surfaces (`NSGlassEffectView` on macOS 26+ with interactive pill support on macOS 27+ and translucent specular fallback on macOS 14–15) via `LiquidGlassSurface` for both `SessionTrayWindow` and the `PetView` status pill.
- 4-tier **Font Size** adjustment (`TrayFontSize`: `11pt` / `12pt` default / `14pt` / `16pt`) persisted in `UserDefaults`, accessible from both the right-click `字体大小` submenu and quick `A-` / `A+` header buttons.

## [0.2.0] - 2026-12-08 16:47

### Added
- Dynamic `PetCatalog` discovery scanning bundled `Resources/pets/` plus user-local `~/.gemini/antigravity-dudu-pet/pets/` and `~/.codex/pets/`, keeping `dudu` as the default pet.
- Bundled 10 curated MIT / CC BY 4.0 community pets from `awesome-antigravity-pet` (`corgi-companion--cxian0928-afk`, `desk-otter--zihualiu1997`, `gudong--rank`, `minty--somnusochi`, `naiwa--sandytruant`, `panda--jason-bai`, `pixel-duck--flamurmaliqi`, `starcorn--alterhq`, `tuantuan--jbbom`, `xian-xiao-lu--qingyunagi`).
- Codex Pet v2 (`1536x2288`, 8x11 grid) spritesheet slicing support in `SpriteSheet` alongside v1 (`1536x1872`, 8x9 grid).
- Right-click `切换宠物` submenu with bundled pets, local custom pets section, and `打开自定义宠物目录…` Finder shortcut.
- Bilingual documentation (`README.md` in Simplified Chinese and `README_EN.md` in English) plus `THIRD_PARTY_LICENSES.md`.

### Changed
- Updated `scripts/build_app.sh` to package all `Resources/pets/*` directories into `AntigravityDuduPet.app`.
- Expanded `Tests/RunTests.swift` to verify dynamic catalog ordering, default `dudu` fallback, v1/v2 grid row detection for all 12 bundled pets, and custom local pet discovery (190 Swift checks).

## [0.1.0] - 2026-12-08

### Added
- Native macOS (`NSApplication.accessory`) floating desktop pet app using `dudu` and `dudu-window` spritesheets.
- Multi-source real-time Antigravity session monitor (`conversation_summaries.db` + zero-gating lifecycle hook + `transcript.jsonl` unfinished-tool accounting + `annotations/*.pbtxt`).
- Compact single-line session tray anchored below the pet, with unlimited session scrolling, high-contrast Light/Dark status badges, and hover tooltips.
- Official `dudu-bridge` Sidecar plugin for one-click direct conversation jumping (`window.sidecar.ui.toggleConversation`).
- Cross-monitor free dragging (`ScreenGeometry`) with L-shaped dead-corner snapping and display unplug recovery.
- Configurable pet sizes (`128pt` / `164pt` / `204pt` / `248pt`) and animation speeds (default `静止` / `极慢` / `舒缓` / `标准` / `轻快`).
