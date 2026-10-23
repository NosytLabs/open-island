#!/bin/bash
# Install OpenIsland: build the macOS app, install the opencode plugin,
# and (optionally) register the plugin in ~/.config/opencode/opencode.json.
#
# Tested with Xcode Command Line Tools only (no full Xcode required).
#
# The replacement is built and located before existing installs are stopped
# or removed. A compilation or binary-discovery failure preserves the current
# app and configuration; later installation steps are not an atomic rollback.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# ---- constants ---------------------------------------------------------

APP_NAME="OpenIsland.app"
BINARY_NAME="OpenIsland"
BUNDLE_ID="com.nosytlabs.openisland"
BUNDLE_DISPLAY_NAME="OpenIsland"

STATE_DIR="${ISLAND_STATE_DIR:-$HOME/.config/openisland}"
# IMPORTANT: must match IslandPaths.pidFile in Sources/IslandCore/IslandCore.swift
PID_FILE="$STATE_DIR/app.pid"
CONFIG_FILE="$STATE_DIR/config.json"

INSTALL_DIR="${OPENISLAND_INSTALL_DIR:-$HOME/Applications}"

# Every place an old install could be hiding. We sweep them all before
# dropping the new build so we never end up with two copies fighting
# over the PID file.
POSSIBLE_LOCATIONS=(
    "$INSTALL_DIR/$APP_NAME"
    "/Applications/$APP_NAME"
    "$HOME/Applications/$APP_NAME"
    "$ROOT/dist/$APP_NAME"
    "$ROOT/.build/install/out/Products/Release/$APP_NAME"
)

# ---- version ------------------------------------------------------------

VERSION="$(cat "$ROOT/VERSION" 2>/dev/null || echo "0.0.0")"
echo ""
echo "▶ OpenIsland v$VERSION installer"

# ---- pre-flight: fail fast with a clear message -----------------------

if ! command -v swift >/dev/null 2>&1; then
    echo "❌ swift not found. Install Xcode Command Line Tools:" >&2
    echo "   xcode-select --install" >&2
    exit 1
fi

if [[ "$(uname)" != "Darwin" ]]; then
    echo "❌ OpenIsland is macOS-only (uses AppKit / NSPanel)." >&2
    exit 1
fi

SWIFT_VERSION="$(swift --version 2>&1 | head -1)"
echo "▶ $SWIFT_VERSION"

# Build and locate the replacement before stopping a running app or
# removing any installed bundle, plugin, PID file or configuration.
# ---- build -------------------------------------------------------------

echo ""
echo "▶ Building OpenIsland v$VERSION (release)…"
BUILD_DIR="$ROOT/.build/install"
if ! swift build --scratch-path "$BUILD_DIR" -c release; then
    echo "❌ swift build failed. Try:" >&2
    echo "   swift build --scratch-path \"$BUILD_DIR\" -c release -v" >&2
    exit 1
fi

# --show-bin-path is stable across Swift versions (6.x changes output layout).
BIN_DIR="$(swift build --scratch-path "$BUILD_DIR" -c release --show-bin-path 2>/dev/null)"
BINARY="$BIN_DIR/$BINARY_NAME"
if [ ! -f "$BINARY" ]; then
    echo "❌ Binary not found at $BINARY after build — check Xcode CLT installation." >&2
    exit 1
fi

mkdir -p "$STATE_DIR"

# ---- sweep old installs -------------------------------------------------

echo ""
echo "▶ Scanning for existing OpenIsland installations…"
found_old=false
for loc in "${POSSIBLE_LOCATIONS[@]}"; do
    if [ -d "$loc" ]; then
        echo "  Found:  $loc"
        found_old=true
    fi
done
[ "$found_old" = false ] && echo "  None found."

# ---- kill any running OpenIsland (PID file + process name) -------------

echo ""
echo "▶ Stopping any running OpenIsland…"

# 1) PID file first — most reliable.
if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "  Killing instance from PID file (PID $OLD_PID)…"
        kill "$OLD_PID" 2>/dev/null || true
        # Give it a moment to clean up; SIGKILL if it ignores SIGTERM.
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$OLD_PID" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$OLD_PID" 2>/dev/null; then
            echo "  PID $OLD_PID ignored SIGTERM — sending SIGKILL"
            kill -9 "$OLD_PID" 2>/dev/null || true
        fi
    fi
    # Always remove the PID file; if the process is gone we don't want it.
    rm -f "$PID_FILE"
fi

# 2) Fall back to a process-name match. -x = exact executable name.
#    We don't want to match this very script or anything else that
#    merely contains the word "OpenIsland".
for bin in OpenIsland; do
    pids="$(pgrep -x "$bin" 2>/dev/null || true)"
    for pid in $pids; do
        # Skip our own PID (defensive — should never match anyway).
        if [ "$pid" = "$$" ]; then continue; fi
        echo "  Killing running process '$bin' (PID $pid)…"
        kill "$pid" 2>/dev/null || true
        sleep 0.3
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
    done
done

# 3) Catch the .app bundle by its full binary path. This catches
#    anything the binary-name search missed (e.g. an executable with
#    a different basename but located inside OpenIsland.app/Contents/MacOS/).
APP_BIN_PATHS=(
    "$INSTALL_DIR/$APP_NAME/Contents/MacOS/$BINARY_NAME"
    "/Applications/$APP_NAME/Contents/MacOS/$BINARY_NAME"
    "$HOME/Applications/$APP_NAME/Contents/MacOS/$BINARY_NAME"
)
for bin in "${APP_BIN_PATHS[@]}"; do
    [ -x "$bin" ] || continue
    # lsof reports the PIDs that have the binary open.
    pids="$(lsof -t "$bin" 2>/dev/null || true)"
    for pid in $pids; do
        [ "$pid" = "$$" ] && continue
        echo "  Killing $bin (PID $pid)…"
        kill "$pid" 2>/dev/null || true
        sleep 0.3
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
    done
done

# ---- remove old bundles -------------------------------------------------

echo ""
echo "▶ Removing old bundles…"
for loc in "${POSSIBLE_LOCATIONS[@]}"; do
    if [ -d "$loc" ]; then
        rm -rf "$loc"
        echo "  🗑  Removed: $loc"
    fi
done

# Also clear Launch Services registration for the old bundle ID so
# macOS doesn't keep a dangling icon in Launchpad.
if command -v /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister >/dev/null 2>&1; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
        -kill -r -domain local -domain user -domain system 2>/dev/null || true
fi

# ---- assemble app bundle -----------------------------------------------

echo ""
echo "▶ Installing $APP_NAME → $INSTALL_DIR"
mkdir -p "$INSTALL_DIR/$APP_NAME/Contents/MacOS"
mkdir -p "$INSTALL_DIR/$APP_NAME/Contents/Resources"

cp "$BINARY" "$INSTALL_DIR/$APP_NAME/Contents/MacOS/$BINARY_NAME"
chmod +x "$INSTALL_DIR/$APP_NAME/Contents/MacOS/$BINARY_NAME"

# Copy AppIcon.icns into the bundle if we have one.
ICNS_SRC="$ROOT/dist/AppIcon.icns"
ICON_KEY=""
if [ -f "$ICNS_SRC" ]; then
    cp "$ICNS_SRC" "$INSTALL_DIR/$APP_NAME/Contents/Resources/AppIcon.icns"
    ICON_KEY="    <key>CFBundleIconFile</key><string>AppIcon</string>"
fi

# Minimal but correct Info.plist. LSUIElement=true means no Dock icon
# and no menu-bar window — pure menu-bar / floating-panel app.
cat > "$INSTALL_DIR/$APP_NAME/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$BINARY_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$BUNDLE_DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key><string>$BUNDLE_DISPLAY_NAME</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleSignature</key><string>????</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticTermination</key><true/>
    <key>NSSupportsSuddenTermination</key><true/>
    <key>NSHumanReadableCopyright</key><string>MIT — NosytLabs</string>
$ICON_KEY
</dict>
</plist>
EOF

# Ad-hoc codesign so macOS lets the binary run without quarantine issues.
# (A real Apple Developer ID would be better, but ad-hoc + first-launch
#  right-click → Open is enough for personal use.)
codesign --force --deep --sign - "$INSTALL_DIR/$APP_NAME" 2>/dev/null || true

echo "  ✅ $INSTALL_DIR/$APP_NAME"

# ---- opencode plugin ----------------------------------------------------

PLUGIN_SRC="$ROOT/plugin/index.js"
PLUGIN_DEST_DIR="$HOME/.config/opencode/plugins/open-island"
PLUGIN_DEST="$PLUGIN_DEST_DIR/index.js"

# Drop any prior plugin install so we never leave stale files behind.
if [ -d "$PLUGIN_DEST_DIR" ]; then
    rm -rf "$PLUGIN_DEST_DIR"
fi

if [ -f "$PLUGIN_SRC" ]; then
    echo ""
    echo "▶ Installing opencode plugin → $PLUGIN_DEST_DIR"
    mkdir -p "$PLUGIN_DEST_DIR"
    cp "$PLUGIN_SRC" "$PLUGIN_DEST"
    [ -f "$ROOT/plugin/package.json" ] && cp "$ROOT/plugin/package.json" "$PLUGIN_DEST_DIR/"
    echo "  ✅ $PLUGIN_DEST"
fi

# ---- register plugin in opencode.json (idempotent) -----------------------

OPENCODE_JSON="$HOME/.config/opencode/opencode.json"
if [ -f "$PLUGIN_SRC" ] && [ -f "$OPENCODE_JSON" ]; then
    if command -v jq >/dev/null 2>&1; then
        # Add only if not already present (idempotent across re-installs).
        tmp="$(mktemp)"
        jq --arg p "$PLUGIN_DEST" \
           '.plugin = ((.plugin // []) | if index($p) then . else . + [$p] end)' \
           "$OPENCODE_JSON" > "$tmp" 2>/dev/null \
            && mv "$tmp" "$OPENCODE_JSON" \
            || rm -f "$tmp"
        if jq --arg p "$PLUGIN_DEST" -e '.plugin // [] | index($p) != null' "$OPENCODE_JSON" >/dev/null 2>&1; then
            echo "  ✓ opencode.json references open-island"
        fi
    else
        echo "  ⚠  jq not installed — add this to ~/.config/opencode/opencode.json yourself:"
        echo "     \"plugin\": [ ..., \"$PLUGIN_DEST\" ]"
    fi
fi

# ---- info ---------------------------------------------------------------

cat <<EOF

✅ OpenIsland v$VERSION installed.

   App:        $INSTALL_DIR/$APP_NAME
   Launch:     open "$INSTALL_DIR/$APP_NAME"
   Plugin:     $PLUGIN_DEST
   State:      $STATE_DIR/state.json
   PID file:   $PID_FILE

   Verify:     ./scripts/inspect.sh
   Uninstall:  ./scripts/uninstall.sh

If macOS Gatekeeper blocks the first launch:
   xattr -d com.apple.quarantine "$INSTALL_DIR/$APP_NAME"
or right-click OpenIsland.app → Open → Open.
EOF