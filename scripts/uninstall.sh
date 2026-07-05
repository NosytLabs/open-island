#!/bin/bash
# Uninstall OpenIsland. Idempotent — re-running is safe.
#
# Removes:
#   1. The app bundle from every known install location
#   2. The running app process (PID file + process-name match)
#   3. The opencode plugin directory
#   4. The opencode plugin entry in opencode.json (if jq is available)
#   5. The PID file (so next launch starts clean)
#
# Leaves untouched:
#   ~/.config/openisland/state.json (it's harmless; rerun the app and it
#   resumes from wherever it last was).
#   ~/.config/openisland/config.json (user's preferences — preserved).

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OpenIsland.app"
BINARY_NAME="OpenIsland"
BUNDLE_ID="com.nosytlabs.openisland"

STATE_DIR="${ISLAND_STATE_DIR:-$HOME/.config/openisland}"
# Must match IslandPaths.pidFile in Sources/IslandCore/IslandCore.swift.
PID_FILE="$STATE_DIR/app.pid"

PLUGIN_DIR="$HOME/.config/opencode/plugins/open-island"
PLUGIN_PATH="$PLUGIN_DIR/index.js"
OPENCODE_JSON="$HOME/.config/opencode/opencode.json"

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
cyan()  { printf '\033[36m%s\033[0m\n' "$*"; }

# ---- kill any running instance -------------------------------------------

echo ""
echo "▶ Stopping any running OpenIsland…"

# 1) PID file first — most reliable.
if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "  Killing instance from PID file (PID $OLD_PID)…"
        kill "$OLD_PID" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$OLD_PID" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$OLD_PID" 2>/dev/null; then
            echo "  PID $OLD_PID ignored SIGTERM — sending SIGKILL"
            kill -9 "$OLD_PID" 2>/dev/null || true
        fi
    fi
    rm -f "$PID_FILE"
fi

# 2) Process-name fallback. -x = exact executable name.
for bin in OpenIsland; do
    pids="$(pgrep -x "$bin" 2>/dev/null || true)"
    for pid in $pids; do
        [ "$pid" = "$$" ] && continue
        echo "  Killing running process '$bin' (PID $pid)…"
        kill "$pid" 2>/dev/null || true
        sleep 0.3
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
    done
done

# 3) .app bundle binary path. Catches anything the name-based search missed.
APP_BIN_PATHS=(
    "$HOME/Applications/$APP_NAME/Contents/MacOS/$BINARY_NAME"
    "/Applications/$APP_NAME/Contents/MacOS/$BINARY_NAME"
    "${OPENISLAND_INSTALL_DIR:+$OPENISLAND_INSTALL_DIR/$APP_NAME/Contents/MacOS/$BINARY_NAME}"
    "$ROOT/dist/$APP_NAME/Contents/MacOS/$BINARY_NAME"
)
for bin in "${APP_BIN_PATHS[@]}"; do
    [ -x "$bin" ] || continue
    pids="$(lsof -t "$bin" 2>/dev/null || true)"
    for pid in $pids; do
        [ "$pid" = "$$" ] && continue
        echo "  Killing $bin (PID $pid)…"
        kill "$pid" 2>/dev/null || true
        sleep 0.3
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
    done
done

# ---- sweep all known install locations -----------------------------------

POSSIBLE_LOCATIONS=(
    "${OPENISLAND_INSTALL_DIR:-$HOME/Applications}/$APP_NAME"
    "/Applications/$APP_NAME"
    "$HOME/Applications/$APP_NAME"
    "$ROOT/dist/$APP_NAME"
    "$ROOT/.build/install/out/Products/Release/$APP_NAME"
)

echo ""
echo "▶ Scanning for app bundles…"
found_any=false
for loc in "${POSSIBLE_LOCATIONS[@]}"; do
    if [ -d "$loc" ]; then
        rm -rf "$loc"
        echo "  🗑  Removed: $loc"
        found_any=true
    fi
done
if [ "$found_any" = false ]; then
    echo "  • No app bundles found."
fi

# Refresh Launch Services so the icon doesn't linger in Launchpad.
if command -v /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister >/dev/null 2>&1; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
        -kill -r -domain local -domain user -domain system 2>/dev/null || true
fi

# ---- remove plugin -------------------------------------------------------

echo ""
echo "▶ Removing opencode plugin…"
if [ -d "$PLUGIN_DIR" ]; then
    rm -rf "$PLUGIN_DIR"
    echo "  🗑  Removed: $PLUGIN_DIR"
else
    echo "  • No plugin at $PLUGIN_DIR"
fi

# ---- remove PID file (idempotent — already removed if it existed) -------

[ -f "$PID_FILE" ] && rm -f "$PID_FILE" && echo "  🗑  Removed: $PID_FILE"

# ---- unregister from opencode.json ---------------------------------------

if [ -f "$OPENCODE_JSON" ] && command -v jq >/dev/null 2>&1; then
    tmp="$(mktemp)"
    if jq --arg p "$PLUGIN_PATH" 'del(.plugin[] | select(. == $p))' \
        "$OPENCODE_JSON" > "$tmp" 2>/dev/null; then
        mv "$tmp" "$OPENCODE_JSON"
        if jq --arg p "$PLUGIN_PATH" -e '.plugin // [] | index($p) == null' "$OPENCODE_JSON" >/dev/null 2>&1; then
            echo "  ✓ Removed open-island entry from opencode.json"
        fi
    else
        rm -f "$tmp"
    fi
fi

cat <<EOF

✅ OpenIsland fully uninstalled.

  State file preserved at:   $STATE_DIR/state.json
  Config file preserved at:  $STATE_DIR/config.json

To reinstall:
  ./scripts/install.sh

To nuke all state too (optional, irreversible):
  rm -rf "$STATE_DIR"
EOF