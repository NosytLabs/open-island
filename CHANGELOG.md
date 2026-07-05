# Changelog

All notable changes to OpenIsland are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.0.0] — 2026-07-05

First stable release.

### Highlights

- Real Dynamic Island at your MacBook notch — sized to the hardware,
  rendered as a SwiftUI `NotchShape`, click-through outside the pill via
  `hitTest` override.
- Permission bubbles: when [opencode](https://opencode.ai) asks, the pill
  pops a real **Deny / Allow / Always** row. Click, or use ⌘⇧A / ⌘⇧D
  from anywhere.
- Scroll over the upper half of the screen expands the pill for a quick
  peek; hover on the pill keeps it visible; ESC / click-outside collapse.
- Todo progress strip and tool-call history in the expanded card.
- Adaptive menu-bar icon on iMacs, Mac Minis, and external monitors.
- Single-instance lock, auto-quit when idle, pure filesystem IPC.
- ~750 KB native binary, zero runtime dependencies.
- Native plugin (~250 LOC) with atomic state writes.

### Architecture

The bin is a Swift Package Manager project: `IslandCore` (pure-Foundation
models) plus `OpenIsland` (the executable target). The macOS app is a
single SwiftUI `NSHostingView` living inside a borderless, `screenSaver`
level `NSPanel` that sits on the **upper half** of the main screen. The
visible pill silhouette is rendered via a `clipShape(NotchShape(...))`
and hit-test is overridden to return `nil` for points outside the pill
rect, so click-through to the menu bar and desktop is preserved.

The half-screen canvas is the DynamicNotchKit pattern — it lets scroll
events fire anywhere in the upper half of the display (not just over the
32pt pill silhouette) and lets SwiftUI morph the pill ↔ card shape
inside the canvas without ever resizing the window.

### Credits

UI architecture inspired by
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) and
[DynamicNotch](https://github.com/jackson-storm/DynamicNotch).
