<div align="center">
  <img src="docs/icon.svg" alt="OpenIsland" width="96" height="96">

# OpenIsland

**Turn your MacBook notch into a Dynamic Island–style status display for [opencode](https://opencode.ai) — with permission bubbles.**

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-brightgreen.svg" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5-orange.svg" alt="Swift 5">
  <img src="https://img.shields.io/badge/node-18%2B-339933.svg" alt="Node 18+">
  <a href="releases"><img src="https://img.shields.io/github/v/release/NosytLabs/open-island" alt="Release"></a>
  <img src="https://img.shields.io/badge/tests-71%20passing-2EA44F.svg" alt="71 tests">
  <img src="https://img.shields.io/badge/binary-~750KB-2EA44F.svg" alt="binary size">
  <img src="https://img.shields.io/badge/dependencies-zero-2EA44F.svg" alt="Zero deps">
</p>

**Pure Swift, zero dependencies, ~750 KB binary.** A tiny Node plugin
watches your agent's events and renders a real Dynamic Island in your
MacBook notch — with click-to-expand and **Allow / Always / Deny**
buttons when opencode asks for permission.

</div>

---

## What is OpenIsland?

OpenIsland turns your MacBook's notch into a living indicator for what
[opencode](https://opencode.ai) is doing right now. No more alt-tabbing
back to the terminal — glance up and see exactly what your agent is
doing:

- 💭 **Thinking** — agent is reasoning between tools
- ⚒️ **Working** — tool is executing (shows tool name + elapsed time)
- ✋ **Awaiting permission** — pill pops a real **Allow / Always / Deny**
  bubble so you can decide without finding the terminal
- ✅ **Done** — task completed
- ⚠️ **Error / retry** — provider error, rate limit, crash
- ◯ **Idle** — quiet, hidden

Works on **any Mac with macOS 14+**. MacBook Pros with a hardware notch
get the full Dynamic-Island-style pill; other Macs fall back to the
menu-bar indicator.

---

## Features

- **Notch-aligned Dynamic Island pill** — sized to the hardware notch
  silhouette; rendered via `clipShape(NotchShape(...))` on a SwiftUI
  host view.
- **Click-through passthrough** — `NSPanel` covers the upper half of
  the screen, but the hosting view's `hitTest` override returns `nil`
  for points outside the pill, so menu-bar / desktop clicks fall
  through.
- **Scroll-wheel peek** — scrolling anywhere in the upper half of the
  screen briefly expands the pill; it auto-collapses 1.6 s after the
  last event.
- **Hover to keep visible** — hover the pill and it stays expanded
  until you move away.
- **Permission bubbles** — when opencode asks, the card auto-expands
  with real **Allow / Always / Deny** buttons. Click, or use ⌘⇧A /
  ⌘⇧D from anywhere.
- **Todo progress** — `n / m done` bar inside the card.
- **Recent tool history** — the last three tool calls.
- **Six live states** — `idle`, `thinking`, `working`, `waiting`,
  `done`, `error`.
- **Adaptive menu-bar icon** — symbol changes per state.
- **Global hotkeys** — ⌘⇧E toggle card · ⌘⇧A approve · ⌘⇧D deny ·
  ⌘⇧T test bubble · ESC dismiss.
- **Menu-bar fallback** — automatically used on iMacs, Mac Minis, and
  older MacBooks.
- **Auto-quit when idle** — quits itself 60 s after the last activity.
- **Single-instance lock** — second launches defer to the live process.
- **User config** — `~/.config/openisland/config.json` for sizes,
  sounds, timeouts, hot-reloaded every 4 s.

---

## How it works

```
┌──────────────────────────────────────────────────────────────┐
│  opencode (running anywhere on your Mac)                      │
│  ─────────────────────────────────────────────                │
│  Plugin: plugin/index.js  (zero-dep, ~250 LOC)                │
│    session.status, session.error, session.idle,                │
│    session.compacted, tool.execute.{before,after},             │
│    permission.ask, permission.replied,                         │
│    todo.updated, message.updated, file.edited                 │
│                                                                  │
│             Writes (atomic tmp + rename)                       │
│                          ▼                                      │
│  ~/.config/openisland/state.json                                │
│                          │                                      │
│                          │  Polls every 500 ms                  │
│                          ▼                                      │
│  OpenIsland.app                                                  │
│  ┌────────────────────────────────────────────┐                │
│  │ NSPanel  (.screenSaver level)                │                │
│  │   half-screen × half-screen, top-anchored  │                │
│  │  ┌────────────────────────────────────────┐ │                │
│  │  │ SwiftUI  IslandRootView                  │ │                │
│  │  │ ┌──────────────────────────────────────┐ │                │
│  │  │ │ NotchShape-masked pill + card         │ │                │
│  │  │ │   · compact pill  (always visible)    │ │                │
│  │  │ │   · header row, permission buttons,   │ │                │
│  │  │ │     progress strip, history           │ │                │
│  │  │ │   · hitTest: pass-through outside pill │ │                │
│  │  │ └──────────────────────────────────────┘ │                │
│  │  └────────────────────────────────────────┘ │                │
│  └────────────────────────────────────────────┘                │
│                                                                  │
│  ⌘⇧E toggle · ⌘⇧A approve · ⌘⇧D deny · ⌘⇧T test                │
└──────────────────────────────────────────────────────────────┘
```

UI architecture inspired by
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) and
[DynamicNotch](https://github.com/jackson-storm/DynamicNotch).

---

## Installation

### One-shot (build + install everything)

```bash
git clone https://github.com/NosytLabs/open-island.git
cd open-island
./scripts/install.sh
```

This will:

1. Build the release binary with `swift build -c release`.
2. Bundle it as `OpenIsland.app` and copy to `~/Applications/`.
3. Install the opencode plugin to
   `~/.config/opencode/plugins/open-island/`.
4. Register the plugin in `~/.config/opencode/opencode.json`
   (idempotent, using `jq` if available).

### Prerequisites

| Tool         | Version | Install                                          |
|--------------|---------|--------------------------------------------------|
| macOS        | 14.0+   | Sonoma or later                                  |
| Xcode CLT    | latest  | `xcode-select --install`                         |
| opencode     | ≥ 1.17  | [opencode.ai](https://opencode.ai)               |
| Node.js      | 18+     | only needed if you're hacking on the plugin      |
| `jq`         | latest  | for auto-registering plugin in `opencode.json` (optional) |

### Manual alternative

If you'd rather not run the installer:

1. Download the latest release from [Releases](../../releases).
2. Drag `OpenIsland.app` into `~/Applications/`.
3. Open it once (right-click → Open the first time, to grant the
   unsigned-app bypass).
4. Copy `plugin/index.js` somewhere opencode can reach (e.g.
   `~/.config/opencode/plugins/open-island/`).
5. Add to `~/.config/opencode/opencode.json`:
   ```json
   { "plugin": [ "~/.config/opencode/plugins/open-island/index.js" ] }
   ```

### Updating

```bash
cd open-island
./scripts/install.sh
```

Re-running is safe — the installer overwrites the old binary + plugin
and dedupes the plugin entry in `opencode.json`.

### Uninstalling

```bash
./scripts/uninstall.sh
```

Removes the app bundle, the plugin directory, and the plugin entry
from `opencode.json`. Your `state.json` is preserved.

---

## Usage

After install:

```bash
open ~/Applications/OpenIsland.app
```

You'll see a Dynamic Island pill appear at the top centre of the screen
(or, on non-notched Macs, a menu-bar icon). Run opencode anywhere on
your Mac — the pill reflects the agent's activity immediately.

### Interactions

| Action                        | Effect                                                |
|-------------------------------|-------------------------------------------------------|
| **Scroll** over the upper half | Briefly expands the card. Auto-collapses 1.6 s later.  |
| **Click** the pill             | Toggles the card open / pinned.                        |
| **Hover** the pill             | Keeps it expanded while you're over it.                |
| **ESC** while expanded         | Dismisses the card.                                   |
| **⌘⇧E**                       | Toggle expanded card globally.                         |
| **⌘⇧A**                       | Approve the pending permission.                        |
| **⌘⇧D**                       | Deny the pending permission.                           |
| **⌘⇧T**                       | Inject a synthetic permission (demo).                  |
| Right-click menu-bar icon      | Test indicator, reveal state/config, quit.            |

### Permission flow

1. opencode raises a permission request.
2. The opencode plugin writes `state.json` with
   `pendingPermission: { id, tool, label, … }`.
3. The pill pops a real **Allow / Always / Deny** card.
4. You click a button (or hit ⌘⇧A / ⌘⇧D).
5. The app writes `permission.replied.json`.
6. The plugin reads it, calls opencode's reply API, deletes the file,
   and emits `permission.replied`. The pill collapses.

---

## Configuration

OpenIsland ships with sensible defaults. Create
`~/.config/openisland/config.json` to tweak behaviour without
rebuilding:

```json
{
  "pollIntervalMs": 500,
  "sounds": {
    "enabled":      true,
    "attention":    "Pop",
    "done":         "Glass",
    "error":        "Basso",
    "permission":   "Submarine",
    "minDurationSec": 0
  },
  "autoQuitSeconds":       60,
  "launchGraceSeconds":    5,
  "expandedCardWidth":     340,
  "yOffset":               0,
  "showPermissionButtons": true,
  "soundOnPermission":     true
}
```

| Setting                   | Default        | Notes                                                       |
|---------------------------|----------------|-------------------------------------------------------------|
| `pollIntervalMs`          | `500`          | How often the app polls `state.json`. Min 100 ms in practice. |
| `sounds.enabled`          | `true`         | Master switch.                                              |
| `sounds.attention`        | `"Pop"`        | Played when state goes to `waiting`.                         |
| `sounds.done`             | `"Glass"`      | Played when state goes to `done`.                            |
| `sounds.error`            | `"Basso"`      | Played when state goes to `error`.                           |
| `sounds.permission`       | `"Submarine"`  | Played when a new `pendingPermission` arrives.               |
| `sounds.minDurationSec`   | `0`            | Skip the `done` sound when the task ran for less than this. |
| `autoQuitSeconds`         | `60`           | Quit N seconds after last activity.                          |
| `launchGraceSeconds`      | `5`            | Don't quit for N seconds after launch, regardless.          |
| `expandedCardWidth`       | `340`          | Expanded card width in points (max).                         |
| `yOffset`                 | `0`            | Pixels to shift the pill away from the screen top.           |
| `showPermissionButtons`   | `true`         | Show Allow / Always / Deny in the expanded card.             |
| `soundOnPermission`       | `true`         | Play `sounds.permission` on each new pending permission.     |

Any missing field → built-in default. Any unknown field → ignored. So
a one-field `{"pollIntervalMs": 1000}` works. The app reloads the
file every ~4 s, so edits apply without restarting.

---

## Building from source

```bash
swift build -c release        # .build/release/OpenIsland  (~750 KB)
./scripts/install.sh          # bundles as OpenIsland.app, copies to ~/Applications
./scripts/test.sh             # 36 Swift tests
node Tests/plugin.test.js     # 35 plugin tests (Node 18+)
```

Regenerate the app icon:

```bash
./scripts/make-icon.sh         # produces dist/AppIcon.icns + iconset
```

The package is plain Swift Package Manager — opens in Xcode
(`open Package.swift`) or any text editor. No `.xcodeproj` to maintain.

---

## Project layout

```
open-island/
├── Package.swift
├── README.md
├── CHANGELOG.md
├── LICENSE                       (MIT)
├── VERSION                       (semver — single source of truth)
├── Sources/
│   ├── IslandCore/               (pure-Foundation models)
│   │   ├── IslandCore.swift      — StateFile, HistoryEntry, IslandPaths,
│   │   │                          PendingPermission, AppConfig, …
│   │   └── Identity.swift        — single-instance PID lock
│   └── OpenIsland/               (the executable target)
│       ├── AppMain.swift         — @main + NSApplicationDelegate setup
│       ├── AppController.swift   — coordinator: poll loop, hotkeys,
│       │                          click-away, permission flow
│       ├── IslandModel.swift     — @ObservableObject view-model
│       ├── IslandRootView.swift  — compact pill + expanded card UI
│       ├── MenuBarView.swift     — NSStatusItem + menu
│       ├── NotchPanel.swift      — borderless NSPanel
│       ├── NotchWindowController.swift
│       │                          — half-screen canvas + pill rect
│       ├── NotchScrollView.swift — NSHostingView subclass with hitTest
│       │                          click-through + scroll/hover debounce
│       ├── NotchShape.swift      — animatable pill silhouette (Shape)
│       ├── NSScreen+Notch.swift  — notch detection, half-screen canvas
│       ├── Elapsed.swift         — M:SS formatter (capped at 99:59+)
│       ├── Sound.swift           — NSSound wrapper
│       └── Theme.swift           — design tokens, corner radii, tints
├── plugin/
│   ├── index.js                  — opencode plugin (zero-dep, ~250 LOC)
│   └── package.json
├── scripts/
│   ├── build.sh                  — build the .app
│   ├── install.sh                — build + install + register
│   ├── uninstall.sh              — remove everything
│   ├── make-icon.sh              — render docs/icon.svg → AppIcon.icns
│   ├── inspect.sh                — show live state + app health
│   └── test.sh                   — run Swift tests
├── Tests/
│   ├── TestRunner.swift          — 36 IslandCore tests
│   └── plugin.test.js            — 35 plugin tests
└── docs/
    └── icon.svg                  — app icon source (rendered at all sizes)
```

---

## Compatibility

### opencode

- Verified on opencode ≥ 1.17 (`@opencode-ai/plugin` SDK).
- Events consumed: `session.status`, `session.error`, `session.idle`,
  `session.compacted`, `tool.execute.before`, `tool.execute.after`,
  `permission.ask`, `permission.replied`, `todo.updated`,
  `message.updated`, `file.edited`.

### Other agents

Any process that writes the JSON shape documented above works. Example:
a shell script that watches a CI job and writes
`{"state":"working","tool":"ci"}`.

### macOS

- Requires 14.0 (Sonoma) or later.
- Built on Apple Silicon; runs on Intel Macs as well.

---

## Troubleshooting

**macOS says "OpenIsland.app is damaged and can't be opened."** The app
isn't signed with an Apple Developer ID. Bypass it once with
`xattr -d com.apple.quarantine ~/Applications/OpenIsland.app`, or open
from Finder via right-click → Open → Open. macOS remembers.

**Pill never appears.** Check Console.app for OpenIsland errors. Most
common cause is a stale PID file — delete
`~/.config/openisland/app.pid` and relaunch.

**Pill stays on `idle` even while opencode is busy.** Make sure:

1. opencode is actually running a session.
2. The plugin is registered in `~/.config/opencode/opencode.json` under
   the `plugin` key:
   ```bash
   jq '.plugin' ~/.config/opencode/opencode.json
   ```
3. Look at `~/.config/openisland/state.json` directly — if it's empty
   or stale, opencode isn't loading the plugin.
4. Restart opencode after editing `opencode.json` so it picks up the
   new plugin list.

**Pill doesn't fit the notch.** Some virtualised macOS environments
(QEMU/UTM, nested VMs) report incorrect `safeAreaInsets`. The app falls
back to the menu-bar height as the notch height in that case. Also
check `~/.config/openisland/config.json` — set
`"expandedCardWidth": 220` to force a narrower card.

**Permission buttons don't appear.** Ensure `config.json` has
`"showPermissionButtons": true` (the default). Also check that the
opencode plugin is emitting the `pendingPermission` block in
`state.json`.

**Two OpenIsland instances fight each other.** The single-instance
lock stops the second one. If for some reason both are running,
`kill` the older one — its PID file will be reclaimed.

**Want to see logs.** Open Console.app and filter by `OpenIsland`.

**Click the pill does nothing.** Make sure the pill itself is visible
(compile errors break the SwiftUI hierarchy). Click on the visible
pill shape — the rest of the half-screen panel is transparent and
click-through.

**Nothing happens after install.** Run `./scripts/inspect.sh`. It will
tell you whether the app is running, whether the plugin is registered,
and show you the live `state.json` (if any).

---

## Contributing

Issues and PRs are welcome. The codebase is intentionally tiny — well
under 2,000 lines of Swift + 250 lines of JS — so onboarding is fast.
See [CONTRIBUTING.md](CONTRIBUTING.md) for workflow + commit style.

---

## License

MIT — see [LICENSE](LICENSE).

Copyright © 2026 NosytLabs.
