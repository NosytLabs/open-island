#!/bin/bash
# Show the current state of OpenIsland at a glance:
#   - state.json contents (what the plugin most recently wrote)
#   - whether the app is running (PID file + process check)
#   - whether opencode.json references the plugin
#   - whether the plugin file exists
#
# Use this when the pill is "stuck" or wrong — it answers 90% of
# "why isn't this working?" questions in one screen.

set -euo pipefail

STATE_DIR="${ISLAND_STATE_DIR:-$HOME/.config/openisland}"
STATE_FILE="$STATE_DIR/state.json"
PID_FILE="$STATE_DIR/app.pid"
CONFIG_FILE="$STATE_DIR/config.json"
INSTALL_DIR="${OPENISLAND_INSTALL_DIR:-$HOME/Applications}"
APP_DIR="$INSTALL_DIR/OpenIsland.app"
PLUGIN_DEST="$HOME/.config/opencode/plugins/open-island/index.js"
OPENCODE_JSON="$HOME/.config/opencode/opencode.json"

ok()   { printf "  \033[32m✓\033[0m %s\n" "$*"; }
warn() { printf "  \033[33m⚠\033[0m %s\n" "$*"; }
fail() { printf "  \033[31m✗\033[0m %s\n" "$*"; }

echo "OpenIsland status"
echo "=================="
echo

# 1. state.json
echo "▶ State file ($STATE_FILE)"
if [ -f "$STATE_FILE" ]; then
    if jq -e . "$STATE_FILE" >/dev/null 2>&1; then
        ok "valid JSON"
        printf "\n"; jq . "$STATE_FILE" | sed 's/^/    /'; printf "\n"
    else
        fail "invalid JSON — plugin may have crashed mid-write"
    fi
else
    warn "missing — no opencode session running, or plugin not loaded"
fi

# 1b. config
echo "▶ Config file ($CONFIG_FILE)"
if [ -f "$CONFIG_FILE" ]; then
    if jq -e . "$CONFIG_FILE" >/dev/null 2>&1; then
        ok "valid JSON"
        printf "\n"; jq . "$CONFIG_FILE" | sed 's/^/    /'; printf "\n"
    else
        fail "invalid JSON — defaults will be used"
    fi
else
    warn "missing — using built-in defaults"
fi

# 2. running app
echo "▶ App process"
if [ -d "$APP_DIR" ]; then
    ok "app bundle found at $APP_DIR"
    # Compare version with git tag
    if [ -f "$APP_DIR/Contents/Info.plist" ]; then
        ver=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP_DIR/Contents/Info.plist" 2>/dev/null || echo "?")
        ok "app version $ver"
    fi
else
    warn "no app bundle at $APP_DIR"
fi

if [ -f "$PID_FILE" ]; then
    pid=$(cat "$PID_FILE" 2>/dev/null || true)
    if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then
        ok "running (pid=$pid)"
    else
        warn "PID file exists but process $pid is gone — stale. Delete it:"
        echo "    rm \"$PID_FILE\""
    fi
else
    warn "no PID file — app is not running"
fi

# 3. plugin registration
echo "▶ Plugin registration"
if [ -f "$PLUGIN_DEST" ]; then
    ok "plugin file installed at $PLUGIN_DEST"
else
    fail "plugin file missing at $PLUGIN_DEST — re-run ./scripts/install.sh"
fi

if [ -f "$OPENCODE_JSON" ] && command -v jq >/dev/null 2>&1; then
    if jq -e --arg p "$PLUGIN_DEST" '.plugin // [] | index($p) != null' "$OPENCODE_JSON" >/dev/null; then
        ok "opencode.json references open-island plugin"
    else
        warn "opencode.json does NOT reference open-island — add it:"
        echo "    \"plugin\": [ ..., \"$PLUGIN_DEST\" ]"
    fi
else
    warn "opencode.json not found or jq missing — can't verify registration"
fi

echo
echo "For live troubleshooting:"
echo "  - Menu bar icon → 'Reveal state file in Finder' (live state.json)"
echo "  - Menu bar icon → 'Test indicator' (forces a fake state.json)"
echo "  - Console.app → filter 'OpenIsland' (process logs)"
echo "  - kill \$(cat \"$PID_FILE\")   # force-quit if stuck"
echo "  - Edit $CONFIG_FILE to change poll interval, sound, auto-quit, etc."