[简体中文](README.md) | **English**

# Antigravity Dudu Pet

A native macOS (Swift + AppKit) floating desktop companion for **Google Antigravity**, featuring **Dudu** as the default pet, real-time multi-source session monitoring, a compact single-line session tray, and one-click Sidecar conversation switching.

## Highlights

- **Default Dudu + 12 Built-in Pets**: Starts with **Dudu (Sitting)** by default and bundles 10 additional open-license community pets (**MIT** / **CC BY 4.0** only, free of third-party IP conflicts). Supports both Codex Pet **v1 (`1536×1872`, 8×9)** and **v2 (`1536×2288`, 8×11)** spritesheets.
- **Hot-Loadable Custom Local Pets**: Drop any Codex Pet folder (`pet.json` + `spritesheet.webp`) into `~/.gemini/antigravity-dudu-pet/pets/` or `~/.codex/pets/` and switch to it from the right-click menu without rebuilding.
- **Real-Time Multi-Source Session Fusion**: Combines read-only `conversation_summaries.db`, a zero-gating Antigravity lifecycle hook (**no `PreToolUse` blocking**), and a 64 KB `transcript.jsonl` unfinished-tool ledger to accurately detect:
  - **Waiting Approval**: `ask_question`, plan/artifact review, file-access permission prompts (`Allow write/read access`), command approval
  - **Running**: Active reasoning and live tool execution details
  - **Background** / **Failed** / **Review** / **Idle**
- **Compact Unlimited Session Tray (Liquid Glass)**: Native `NSGlassEffectView` Liquid Glass panels on macOS 26+ (with smooth translucent fallback on macOS 14–15), displaying all active or recent sessions (no 3-row cap) with the source project name shown in a smaller secondary subtitle beneath each title, automatic Light/Dark high-contrast badges, and hover tooltips with full tool and project context.
- **Adjustable Font Size**: 4 typography tiers — **Small (`11pt`)**, **Medium (`12pt`, default)**, **Large (`14pt`)**, and **Extra Large (`16pt`)** — switchable via the right-click menu or the `A-` / `A+` buttons in the tray header, proportionally scaling row height, tray width, and status pill.
- **Freely Resizable Tray**: Drag the left, right, or bottom edge (or bottom corners) of the session tray to customize its width and height with persistent memory; double-click any resize handle or choose **Reset Tray Size** from the right-click menu to restore automatic sizing.
- **One-Click Conversation Jump**: Paired with the `dudu-bridge` Sidecar plugin — click any session row to focus Antigravity and switch directly to that conversation.
- **Free Cross-Monitor Dragging**: Smooth dragging across multi-display seams, L-shaped dead-corner snapping, and display-unplug recovery. The session tray always anchors cleanly below the pet.
- **Customizable Size & Speed**: 4 size presets (`128pt`, `164pt` default, `204pt`, `248pt`) and 5 animation speeds (defaults to **Paused / Static** for zero idle frame wakeups).

## Built-in Pets

Alongside the default **Dudu (Sitting)** and **Dudu (Window)** spritesheets, 10 curated **MIT / CC BY 4.0** community pets are bundled (full attribution and SHA-256 hashes in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)):

| Display Name | ID | Format | License | Author |
| :--- | :--- | :---: | :--- | :--- |
| **Dudu (Sitting)** *(Default)* | `dudu` | v1 (8×9) | Bundled | — |
| **Dudu (Window)** | `dudu-window` | v1 (8×9) | Bundled | — |
| **Corgi Companion** | `corgi-companion--cxian0928-afk` | v1 (8×9) | MIT | cxian0928-afk |
| **Desk Otter** | `desk-otter--zihualiu1997` | v1 (8×9) | MIT | zihualiu1997 |
| **Gudong (咕咚)** | `gudong--rank` | v2 (8×11) | CC BY 4.0 | Rank |
| **Minty** | `minty--somnusochi` | v2 (8×11) | MIT | Somnusochi |
| **Naiwa (奶蛙)** | `naiwa--sandytruant` | v2 (8×11) | MIT | Yitian Sun |
| **Panda** | `panda--jason-bai` | v1 (8×9) | MIT | Jason Bai |
| **Pixel Duck** | `pixel-duck--flamurmaliqi` | v1 (8×9) | CC BY 4.0 | Flamur Maliqi |
| **Starcorn** | `starcorn--alterhq` | v1 (8×9) | MIT | Alter |
| **Tuantuan (团团)** | `tuantuan--jbbom` | v1 (8×9) | MIT | JbBom |
| **Xian Xiao Lu** | `xian-xiao-lu--qingyunagi` | v1 (8×9) | MIT | qingyunAGI |

> Want more characters for personal non-commercial use? Download any compatible character folder from [awesome-antigravity-pet](https://github.com/wangshuaifbj-collab/awesome-antigravity-pet) or [awesome-codex-pet](https://github.com/legeling/awesome-codex-pet) and place it inside `~/.gemini/antigravity-dudu-pet/pets/`.

## Quick Start

### Requirements
- macOS 14.0+ (with `swiftc` from Xcode Command Line Tools)
- Google Antigravity

### Install & Run

```bash
# 1. Install the Antigravity plugin (zero PreToolUse gating + dudu-bridge Sidecar)
./scripts/install_plugin.sh

# 2. Run all unit tests (Swift + Python)
./scripts/test.sh

# 3. Build the macOS app bundle (build/AntigravityDuduPet.app)
./scripts/build_app.sh

# 4. Install to /Applications for Spotlight launch and start the app
./scripts/install_app.sh
open /Applications/AntigravityDuduPet.app
```

> Inspect fused session states from the CLI:
> ```bash
> .build/antigravity-dudu-pet --dump-sessions
> ```

## Mouse Controls & Context Menu

- **Left Click**: Toggle the session tray
- **Double Click**: Activate / focus Antigravity
- **Left Drag**: Move freely across displays (position is persisted)
- **Right Click**:
  - **Switch Pet**: Switch between Dudu, the 10 bundled community pets, or custom local pets; includes a shortcut to open the custom pets folder
  - **Pet Size**: `128pt` / `164pt` / `204pt` / `248pt`
  - **Font Size**: `11pt` / `12pt` (default) / `14pt` / `16pt` (also via `A-` / `A+` in the tray header)
  - **Animation Speed**: Paused (default) / Very Slow / Relaxed / Normal / Lively
  - **Tray Options**: Pin tray, auto-expand on active sessions, show recent idle sessions, always on top

## Repository Layout

- `Sources/AntigravityDudu/`: Core Swift + AppKit implementation (session fusion, pet catalog, v1/v2 spritesheet slicer, floating UI)
- `Sources/antigravity-dudu-pet/`: Executable entry point (`--dump-sessions`)
- `Resources/pets/`: 12 bundled pet spritesheets and `pet.json` manifests
- `plugin/`: Zero-gating Antigravity hook and `dudu-bridge` Sidecar plugin
- `Tests/`: Swift and Python unit tests
- `scripts/`: Plugin installer, compiler, `.app` packager, and test runner

## Credits & Licenses

- Spritesheet format and community pet assets are adapted from [awesome-codex-pet](https://github.com/legeling/awesome-codex-pet) and [awesome-antigravity-pet](https://github.com/wangshuaifbj-collab/awesome-antigravity-pet).
- Full third-party asset attributions, licenses, and SHA-256 checksums are documented in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
