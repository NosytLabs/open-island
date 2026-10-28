#!/bin/bash
# Install OpenIsland: build the macOS app, install the opencode plugin,
# and (optionally) register the plugin in ~/.config/opencode/opencode.json.
#
# Tested with Xcode Command Line Tools only (no full Xcode required).
#
# The replacement is built and located before the selected install is removed. A compilation or binary-discovery failure preserves the current
# app and configuration; later installation steps are not an atomic rollback.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# ---- constants ---------------------------------------------------------

APP_NAME="OpenIsland.app"
BINARY_NAME="OpenIsland"
BUNDLE_ID="com.nosytlabs.openisland"
BUNDLE_DISPLAY_NAME="OpenIsland"

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_DIR="${ISLAND_STATE_DIR:-$CONFIG_HOME/openisland}"
# IMPORTANT: must match IslandPaths.pidFile in Sources/IslandCore/IslandCore.swift
PID_FILE="$STATE_DIR/app.pid"
CONFIG_FILE="$STATE_DIR/config.json"

INSTALL_DIR="${OPENISLAND_INSTALL_DIR:-$HOME/Applications}"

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

# Only replace the selected bundle. Never trust a PID file or kill by name:
# an unrelated process may have reused that PID.
TARGET="$INSTALL_DIR/$APP_NAME"
if [ -x "$TARGET/Contents/MacOS/$BINARY_NAME" ]; then
    if lsof -t "$TARGET/Contents/MacOS/$BINARY_NAME" >/dev/null 2>&1; then
        echo "❌ $APP_NAME is in use at $INSTALL_DIR. Quit it and retry." >&2
        exit 1
    fi
fi
if [ -d "$TARGET" ]; then
    rm -rf "$TARGET"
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

OPENCODE_VERSION="$(opencode --version 2>/dev/null || true)"
OPENCODE_MAJOR="$(printf '%s' "$OPENCODE_VERSION" | sed -E 's/^[^0-9]*([0-9]+).*/\1/')"
PLUGIN_ROOT="$ROOT/plugin"
if [[ "$OPENCODE_MAJOR" =~ ^[0-9]+$ ]] && [ "$OPENCODE_MAJOR" -ge 2 ]; then
    PLUGIN_ROOT="$ROOT/plugin-v2"
fi
PLUGIN_SRC="$PLUGIN_ROOT/index.js"
PLUGIN_DEST_DIR="$CONFIG_HOME/opencode/plugins/open-island"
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
    [ -f "$PLUGIN_ROOT/package.json" ] && cp "$PLUGIN_ROOT/package.json" "$PLUGIN_DEST_DIR/"
    echo "  ✅ $PLUGIN_DEST"
fi

# ---- register plugin in opencode.json (idempotent) -----------------------

OPENCODE_JSON="$CONFIG_HOME/opencode/opencode.json"
if [ -f "$PLUGIN_SRC" ] && [ -f "$OPENCODE_JSON" ]; then
    if command -v jq >/dev/null 2>&1; then
        # Add only if not already present (idempotent across re-installs).
        tmp="$(mktemp)"
        if [ "$PLUGIN_ROOT" = "$ROOT/plugin-v2" ]; then
            FILTER='if (.plugin | type) == "array" then .plugin |= map(select(. != $file)) else . end | .plugins = ((.plugins // []) | if index($dir) then . else . + [$dir] end)'
            ENTRY="$PLUGIN_DEST_DIR"
        else
            FILTER='.plugin = ((.plugin // []) | if index($file) then . else . + [$file] end)'
            ENTRY="$PLUGIN_DEST"
        fi
        jq --arg file "$PLUGIN_DEST" --arg dir "$PLUGIN_DEST_DIR" "$FILTER" \
           "$OPENCODE_JSON" > "$tmp" 2>/dev/null \
            && mv "$tmp" "$OPENCODE_JSON" \
            || { rm -f "$tmp"; echo "  ⚠ Could not update opencode.json; register $ENTRY manually." >&2; }
    else
        echo "  ⚠  jq not installed — add this to ~/.config/opencode/opencode.json yourself:"
        echo "     For OpenCode $OPENCODE_VERSION, use $PLUGIN_DEST_DIR (v2) or $PLUGIN_DEST (v1)."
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
