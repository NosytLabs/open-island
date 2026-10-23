<div align="center">
  <img src="docs/icon.svg" alt="OpenIsland — Dynamic Island for opencode on MacBook" width="96" height="96">

# OpenIsland

**Dynamic Island for your MacBook notch — live status for [opencode](https://opencode.ai)**

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-brightgreen.svg" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.9-orange.svg" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/node-18%2B-339933.svg" alt="Node 18+">
  <a href="https://github.com/NosytLabs/open-island/releases"><img src="https://img.shields.io/github/v/release/NosytLabs/open-island" alt="Release"></a>
  <img src="https://img.shields.io/badge/binary-~750KB-2EA44F.svg" alt="~750KB binary">
  <img src="https://img.shields.io/badge/dependencies-zero-2EA44F.svg" alt="Zero deps">
</p>

> **MIT-licensed; repository access required.** This repository is currently private, so its source and release downloads are available only to authorized collaborators.
> No telemetry, no accounts, no cloud. Pure local Swift + a zero-dep Node plugin.

OpenIsland turns your MacBook's notch into a **live Dynamic Island** that
shows what your [opencode](https://opencode.ai) agent is doing in real
time — thinking, working, waiting for permission, or done. Glance up at
the notch instead of alt-tabbing to a terminal. Approve a permission
prompt with one click on the pill, or hit `⌘⇧A` from anywhere.

**Why it exists:** opencode is a fantastic terminal agent, but you still
need to know when it pauses for permission or finishes a task. OpenIsland
makes that state visible at a hardware-level surface — the notch — so
you never lose flow.

**Made for:** opencode users on a MacBook (macOS 14+). Pure local, no
accounts, no telemetry, ~750 KB binary, zero runtime dependencies.

</div>

## Quick install (no build)

1. Grab the latest `OpenIsland-<ver>-macos.zip` from [Releases](https://github.com/NosytLabs/open-island/releases).
2. Unzip → drag `OpenIsland.app` to `~/Applications/`.
3. `xattr -dr com.apple.quarantine ~/Applications/OpenIsland.app`
4. Drop `plugin/index.js` into `~/.config/opencode/plugins/open-island/` and
   register the **absolute path** in `~/.config/opencode/opencode.json`.
5. `open ~/Applications/OpenIsland.app`, then run opencode — the notch lights up.

Prefer building from source? See [Installation](#installation).

Pure Swift. Zero dependencies. ~750 KB binary. A tiny Node plugin watches
your agent's events and renders a real Dynamic Island in your MacBook
notch — with click-to-expand and **Allow / Always / Deny** permission
buttons.

</div>

---

## What it does

OpenIsland turns your MacBook's notch into a live indicator for what
[opencode](https://opencode.ai) is doing. No more alt-tabbing — glance
up and see:

- 💭 **Thinking** — agent is reasoning between tools
- ⚒️ **Working** — tool running (shows name + elapsed time)
- ✋ **Awaiting permission** — pill pops **Allow / Always / Deny** so you can decide without finding the terminal
- ✅ **Done** — task completed
- ⚠️ **Error** — provider error, rate limit, crash
- ◯ **Idle** — hidden

Works on **any Mac with macOS 14+**. MacBooks with a hardware notch get
the full Dynamic Island pill; other Macs get the menu-bar indicator.

---

## Features

- **Notch-hugging Dynamic Island pill** — sized to the hardware notch,
  rendered via `.mask(NotchShape(...))` for both visual and hit-test
  clipping. Clicks outside the pill pass through automatically.
- **Permission bubbles** — when opencode asks, the card auto-expands
  with real **Allow / Always / Deny** buttons. Click, or use ⌘⇧A /
  ⌘⇧D from anywhere.
- **Scroll-wheel peek** — scrolling near the top of the screen briefly
  expands the pill; auto-collapses 1.6 s after the last event.
- **Hover to keep visible** — hover the pill and it stays expanded.
- **Todo progress** — `n / m done` bar inside the card.
- **Recent tool history** — last three tool calls.
- **Six live states** — `idle`, `thinking`, `working`, `waiting`,
  `done`, `error`.
- **Adaptive menu-bar icon** — symbol changes per state.
- **Global hotkeys** — ⌘⇧E toggle · ⌘⇧A approve · ⌘⇧D deny ·
  ⌘⇧T test · ESC dismiss.
- **Menu-bar fallback** — automatically used on iMacs, Mac Minis, and
  older MacBooks.
- **Auto-quit when idle** — exits 60 s after last activity.
- **Single-instance lock** — second launches defer to the live process.
- **User config** — `~/.config/openisland/config.json`, hot-reloaded.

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
│  │   half-screen canvas, top-anchored          │                │
│  │  ┌────────────────────────────────────────┐ │                │
│  │  │ SwiftUI  IslandRootView                  │ │                │
│  │  │ ┌──────────────────────────────────────┐ │                │
│  │  │ │ NotchShape .mask — pill + card        │ │                │
│  │  │ │   · compact pill  (always visible)    │ │                │
│  │  │ │   · header row, permission buttons,   │ │                │
│  │  │ │     progress strip, history           │ │                │
│  │  │ │   · .mask clips hit-test too:         │ │                │
│  │  │ │     clicks outside pill pass through  │ │                │
│  │  │ └──────────────────────────────────────┘ │                │
│  │  └────────────────────────────────────────┘ │                │
│  └────────────────────────────────────────────┘                │
│                                                                  │
│  ⌘⇧E toggle · ⌘⇧A approve · ⌘⇧D deny · ⌘⇧T test                │
└──────────────────────────────────────────────────────────────┘
```

UI architecture inspired by
[DynamicNotchKit](https://github.com/mrkai77/DynamicNotchKit) and
[DynamicNotch](https://github.com/jackson-storm/DynamicNotch).

---

## Installation

### One-shot (build + install)

```bash
git clone https://github.com/NosytLabs/open-island.git
cd open-island
./scripts/install.sh
```

This builds and locates the release binary **before** stopping or removing an
existing installation. A compiler failure, failed binary-path query or missing
output leaves the installed app, plugin, PID file and configuration untouched.
After verification it replaces the app bundle, installs the opencode plugin,
and registers it in `~/.config/opencode/opencode.json` when that file and `jq`
are available. Later copy, signing or configuration failures are not an atomic
rollback; keep a backup of a working app before an update.

### Prerequisites

| Tool | Version | Install |
|---|---|---|
| macOS | 14.0+ | Sonoma or later |
| Xcode CLT | latest | `xcode-select --install` |
| opencode | ≥ 1.17 | [opencode.ai](https://opencode.ai) |
| Node.js | 18+ | only for plugin development |
| `jq` | latest | optional, for auto-registering plugin |

### Manual install

1. Download the latest [Release](https://github.com/NosytLabs/open-island/releases) (`OpenIsland-<ver>-macos.zip`).
2. Unzip and drag `OpenIsland.app` into `~/Applications/`.
3. Clear Gatekeeper quarantine (unsigned build):
   ```bash
   xattr -dr com.apple.quarantine ~/Applications/OpenIsland.app
   ```
   or right-click → Open the first time.
4. Copy `plugin/index.js` to
   `~/.config/opencode/plugins/open-island/`.
5. Register in `~/.config/opencode/opencode.json` (use the **bare absolute
   path** — `file://` and `~` are NOT accepted by opencode 1.17):
   ```json
   {
     "plugin": [
       "/Users/<you>/.config/opencode/plugins/open-island/index.js"
     ]
   }
   ```
   Replace `<you>` with your username. Restart opencode after editing.

> Or just run `./scripts/install.sh` from a clone — it builds, installs, and
> registers the plugin for you (Xcode CLT required for the build step).

### Updating

```bash
cd open-island
git pull
./scripts/install.sh
```

### Uninstalling

```bash
./scripts/uninstall.sh
```

Removes the app bundle, plugin directory, and plugin entry.
`state.json` is preserved.

---

## Usage

```bash
open ~/Applications/OpenIsland.app
```

A Dynamic Island pill appears at the top centre of the screen (or a
menu-bar icon on non-notched Macs). Run opencode anywhere — the pill
reflects activity immediately.

### Interactions

| Action | Effect |
|---|---|
| **Scroll** near top | Briefly expands card. Auto-collapses 1.6 s later. |
| **Click** the pill | Toggles card open / pinned. |
| **Hover** the pill | Keeps expanded while you're over it. |
| **ESC** while expanded | Dismisses the card. |
| **⌘⇧E** | Toggle expanded card globally. |
| **⌘⇧A** | Approve the pending permission. |
| **⌘⇧D** | Deny the pending permission. |
| **⌘⇧T** | Inject a synthetic permission (demo). |
| Right-click menu icon | Test indicator, reveal state/config, quit. |

### Permission flow

1. opencode raises a permission request.
2. The plugin writes `state.json` with `pendingPermission: { id, tool, … }`.
3. The pill pops an **Allow / Always / Deny** card.
4. You click a button (or hit ⌘⇧A / ⌘⇧D).
5. The app writes `permission.replied.json`.
6. The plugin reads it, calls opencode's reply API, and the pill
   collapses.

---

## Configuration

Create `~/.config/openisland/config.json` to customise behaviour.
Missing fields use defaults; unknown fields are ignored. The app
reloads every ~4 s — no restart needed.

```json
{
  "pollIntervalMs": 500,
  "sounds": {
    "enabled": true,
    "attention": "Pop",
    "done": "Glass",
    "error": "Basso",
    "permission": "Submarine",
    "minDurationSec": 0
  },
  "autoQuitSeconds": 60,
  "launchGraceSeconds": 5,
  "expandedCardWidth": 340,
  "yOffset": 0,
  "showPermissionButtons": true,
  "soundOnPermission": true
}
```

| Setting | Default | Notes |
|---|---|---|
| `pollIntervalMs` | `500` | State file poll interval. Min 100 ms. |
| `sounds.enabled` | `true` | Master switch. |
| `sounds.attention` | `"Pop"` | Played on `waiting` state. |
| `sounds.done` | `"Glass"` | Played on `done` state. |
| `sounds.error` | `"Basso"` | Played on `error` state. |
| `sounds.permission` | `"Submarine"` | Played on new `pendingPermission`. |
| `sounds.minDurationSec` | `0` | Skip `done` sound for short tasks. |
| `autoQuitSeconds` | `60` | Quit after N seconds of inactivity. |
| `launchGraceSeconds` | `5` | Don't quit for N seconds after launch. |
| `expandedCardWidth` | `340` | Max expanded card width in points. |
| `yOffset` | `0` | Shift pill away from screen top. |
| `showPermissionButtons` | `true` | Show Allow / Always / Deny. |
| `soundOnPermission` | `true` | Play sound on new permission. |

---

## Building from source

```bash
swift build -c release        # ~750 KB binary
./scripts/install.sh          # bundles as .app, installs to ~/Applications
./scripts/test.sh             # real Swift core and Node plugin tests
```

The plugin checks can also run separately with `node Tests/plugin.test.js`.
Linux-only installer fixtures run the actual Bash script against a temporary
home and simulated macOS tools:

```bash
python3 -m unittest discover -s Tests -p 'test_install_safety.py' -v
```

These cases verify failure ordering and preservation, not a native macOS
installation, signing, or live permission delivery. They skip on non-Linux
hosts. Use revision-specific test output instead of fixed passing-count badges.

Regenerate the app icon:

```bash
./scripts/make-icon.sh        # produces AppIcon.icns + iconset
```

Plain Swift Package Manager — opens in Xcode (`open Package.swift`) or
any editor. No `.xcodeproj` needed.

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
│       ├── NotchPanel.swift      — borderless NSPanel (.screenSaver)
│       ├── NotchWindowController.swift
│       │                          — half-screen canvas + lifecycle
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
│   ├── make-icon.sh              — render icon.svg → AppIcon.icns
│   ├── inspect.sh                — show live state + app health
│   └── test.sh                   — run Swift tests
├── Tests/
│   ├── TestRunner.swift          — 36 IslandCore tests
│   └── plugin.test.js            — 35 plugin tests
└── docs/
    └── icon.svg                  — app icon source
```

---

## Compatibility

**opencode** — Verified on ≥ 1.17 (`@opencode-ai/plugin` SDK). Events
consumed: `session.status`, `session.error`, `session.idle`,
`session.compacted`, `tool.execute.before`, `tool.execute.after`,
`permission.ask`, `permission.replied`, `todo.updated`,
`message.updated`, `file.edited`.

**Other agents** — Any process that writes the JSON shape works. Example:
a shell script that writes `{"state":"working","tool":"ci"}`.

**macOS** — Requires 14.0 (Sonoma) or later. Apple Silicon native;
Intel Macs supported.

---

## Troubleshooting

**"OpenIsland.app is damaged and can't be opened"** — Unsigned binary.
Bypass with `xattr -d com.apple.quarantine ~/Applications/OpenIsland.app`,
or right-click → Open → Open from Finder.

**Pill never appears** — Check Console.app for OpenIsland errors. Most
common cause: stale PID file. Delete `~/.config/openisland/app.pid` and
relaunch.

**Pill stays idle while opencode is busy** — Verify:
1. opencode is running a session.
2. Plugin is registered: `jq '.plugin' ~/.config/opencode/opencode.json`
3. `~/.config/openisland/state.json` has content.
4. Restart opencode after editing `opencode.json`.

**Pill doesn't fit the notch** — Virtualised macOS (QEMU/UTM) may
report incorrect `safeAreaInsets`. The app falls back to menu-bar
height. Set `"expandedCardWidth": 220` in config to force narrower.

**Permission buttons don't appear** — Check `config.json` has
`"showPermissionButtons": true` and the plugin emits the
`pendingPermission` block.

**Two instances fighting** — The single-instance lock prevents this.
If both are running, `kill` the older one.

**Want logs** — Open Console.app, filter by `OpenIsland`.

---

## Contributing

Issues and PRs are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for
workflow and commit style.

---

## License

MIT — see [LICENSE](LICENSE).

Copyright © 2026 NosytLabs.
