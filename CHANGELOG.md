# Changelog

All notable changes to OpenIsland are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.1.3] — 2026-07-06

### Fixed
- Correct release zip structure (`OpenIsland.app/` not `Contents/`) so users
  can drag the .app straight to `~/Applications/` without renaming.
- CI icon generation made resilient on runners without librsvg (falls back
  to ASCII placeholder).

## [1.1.2] — 2026-07-05

### Fixed
- Matched `DynamicNotchKit` panel config exactly; fixed compact + expanded
  state transitions on hardware-notch MacBooks.
- Anchored SwiftUI content to top of half-screen canvas (was drifting
  below the notch on some macOS 14 releases).

## [1.1.0] — 2026-07-05

### Added
- One-shot `scripts/install.sh` (build + install + plugin register).
- `scripts/uninstall.sh` (removes app, config dir, plugin).
- CI workflow on `macos-latest` + `ubuntu-latest` (Swift build + tests +
  Node plugin tests).
- Auto-release workflow on tag push — bundles `OpenIsland.app` + the Node
  plugin into a `.zip` attached to the GitHub Release.
- Repository polish: `CONTRIBUTING.md`, `CHANGELOG.md`, `.gitignore`,
  `LICENSE`, `docs/icon.svg`.
- Fixed install docs with the absolute-path requirement for the opencode
  plugin (root cause of "plugin doesn't load" reports).

## [1.0.0] — 2026-07-05

First stable release.

### Highlights

- Dynamic Island at your MacBook notch — sized to the hardware notch,
  rendered via `.mask(NotchShape(...))` which clips both visuals and
  hit-testing. Clicks outside the pill pass through automatically.
- Permission bubbles: when [opencode](https://opencode.ai) asks, the pill
  pops a real **Deny / Allow / Always** row. Click, or use ⌘⇧A / ⌘⇧D
  from anywhere.
- Scroll near the top of the screen briefly expands the pill for a quick
  peek; hover on the pill keeps it visible; ESC / click-outside collapse.
- Todo progress strip and tool-call history in the expanded card.
- Adaptive menu-bar icon on iMacs, Mac Minis, and external monitors.
- Single-instance lock, auto-quit when idle, pure filesystem IPC.
- ~750 KB native binary, zero runtime dependencies.
- Native plugin (~250 LOC) with atomic state writes.

### Architecture

The app is a Swift Package Manager project: `IslandCore` (pure-Foundation
models) plus `OpenIsland` (the executable target). The macOS app is a
single SwiftUI `NSHostingView` living inside a borderless,
`.screenSaver`-level `NSPanel` that sits on the **upper half** of the
main screen. The visible pill silhouette is rendered via
`.mask(NotchShape(...))` — this clips both the visual rendering and the
hit-test region, so clicks outside the pill shape automatically pass
through to the menu bar and desktop.

The half-screen canvas is the [DynamicNotchKit](https://github.com/mrkai77/DynamicNotchKit)
pattern — it lets scroll events fire anywhere in the upper half of the
display (not just over the 32pt pill silhouette) and lets SwiftUI morph
the pill ↔ card shape inside the canvas without resizing the window.

### Credits

UI architecture inspired by
[DynamicNotchKit](https://github.com/mrkai77/DynamicNotchKit) and
[DynamicNotch](https://github.com/jackson-storm/DynamicNotch).
