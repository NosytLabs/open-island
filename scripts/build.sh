#!/bin/bash
# Build OpenIsland and (optionally) package it as a DMG.
#
# Usage:
#   ./scripts/build.sh                       # just the .app
#   ./scripts/build.sh --icons               # regenerate icons then build
#   ./scripts/build.sh --dmg                 # .app + .dmg in ./dist/
#   ./scripts/build.sh --dmg --sign          # .app + signed .dmg
#   ./scripts/build.sh --dmg --sign --icons  # full pipeline
#
# Output:
#   dist/OpenIsland.app          # always
#   dist/OpenIsland.dmg          # only with --dmg
#
# Env:
#   OPENISLAND_INSTALL_DIR       override install location for install.sh
#   OPENISLAND_VERSION           override version string (default: VERSION file)

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
DIST="$ROOT/dist"
APP_NAME="OpenIsland.app"
BINARY_NAME="OpenIsland"
BUNDLE_ID="com.nosytlabs.openisland"
BUNDLE_DISPLAY_NAME="OpenIsland"

# ---- flag parsing ------------------------------------------------------

DO_DMG=false
DO_SIGN=false
DO_ICONS=false

for arg in "$@"; do
	case "$arg" in
		--dmg)   DO_DMG=true  ;;
		--sign)  DO_SIGN=true ;;
		--icons) DO_ICONS=true ;;
		-h | --help)
			echo "Usage: $0 [--dmg] [--sign] [--icons]"
			echo "  --icons  regenerate dist/AppIcon.icns from docs/icon.svg"
			echo "  --dmg    also produce dist/OpenIsland.dmg"
			echo "  --sign   ad-hoc codesign the .app and .dmg"
			exit 0
			;;
		*) echo "⚠ Unknown flag: $arg (valid: --dmg --sign --icons)" >&2 ;;
	esac
done

# ---- version -----------------------------------------------------------

VERSION="${OPENISLAND_VERSION:-$(cat "$ROOT/VERSION" 2>/dev/null || echo "0.0.0")}"
echo ""
echo "▶ OpenIsland v$VERSION build"

# ---- pre-flight --------------------------------------------------------

if ! command -v swift >/dev/null 2>&1; then
	echo "❌ swift not found. Install Xcode Command Line Tools: xcode-select --install" >&2
	exit 1
fi
if [[ "$(uname)" != "Darwin" ]]; then
	echo "❌ OpenIsland is macOS-only (uses AppKit / NSPanel)." >&2
	exit 1
fi

# ---- icons (optional) --------------------------------------------------

if [ "$DO_ICONS" = true ]; then
	if [ -f "$ROOT/scripts/make-icon.sh" ]; then
		echo "▶ Regenerating icons…"
		# best-effort: if no SVG converter is available the script skips
		# gracefully and the build proceeds with the default app icon.
		bash "$ROOT/scripts/make-icon.sh" || echo "⚠  icon generation skipped (continuing build)"
	else
		echo "⚠  make-icon.sh not found, skipping icon regeneration" >&2
	fi
fi

# ---- build -------------------------------------------------------------

echo "▶ swift build -c release"
if ! swift build -c release; then
	echo "❌ swift build failed. Try: swift build -c release -v" >&2
	exit 1
fi

# --show-bin-path is stable across Swift versions (6.x changes output layout).
BIN_DIR="$(swift build -c release --show-bin-path 2>/dev/null)"
BINARY="$BIN_DIR/$BINARY_NAME"
if [ ! -f "$BINARY" ]; then
	echo "❌ Binary not found at $BINARY" >&2
	exit 1
fi

# ---- assemble .app bundle ---------------------------------------------

echo "▶ Assembling ${APP_NAME}..."
rm -rf "$DIST/$APP_NAME"
mkdir -p "$DIST/$APP_NAME/Contents/MacOS"
mkdir -p "$DIST/$APP_NAME/Contents/Resources"
cp "$BINARY" "$DIST/$APP_NAME/Contents/MacOS/$BINARY_NAME"
chmod +x "$DIST/$APP_NAME/Contents/MacOS/$BINARY_NAME"

# ---- icon -------------------------------------------------------------

ICON_KEY=""
if [ -f "$DIST/AppIcon.icns" ]; then
	cp "$DIST/AppIcon.icns" "$DIST/$APP_NAME/Contents/Resources/AppIcon.icns"
	ICON_KEY="    <key>CFBundleIconFile</key><string>AppIcon</string>"
elif [ ! -d "$DIST/AppIcon.iconset" ]; then
	echo "⚠ No AppIcon.icns and no iconset — run with --icons to generate" >&2
fi

# ---- Info.plist -------------------------------------------------------

cat > "$DIST/$APP_NAME/Contents/Info.plist" <<EOF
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

# ---- code sign (optional) ---------------------------------------------

if [ "$DO_SIGN" = true ]; then
	echo "▶ Ad-hoc signing ${APP_NAME}..."
	codesign --force --deep --sign - "$DIST/$APP_NAME"
	echo "  ✅ Signed (ad-hoc)"
fi

echo "✅ $DIST/$APP_NAME"
echo "   Version: v$VERSION"
echo "   Binary:  $(file "$DIST/$APP_NAME/Contents/MacOS/$BINARY_NAME" | sed 's/^[^:]*: //')"
if [ -f "$DIST/$APP_NAME/Contents/Resources/AppIcon.icns" ]; then
	echo "   Icon:    $(du -h "$DIST/$APP_NAME/Contents/Resources/AppIcon.icns" | cut -f1)"
fi

# ---- DMG (optional) ----------------------------------------------------

if [ "$DO_DMG" = true ]; then
	echo "▶ Building DMG…"
	STAGING="$DIST/dmg-staging"
	rm -rf "$STAGING"
	mkdir -p "$STAGING"
	cp -R "$DIST/$APP_NAME" "$STAGING/"
	# /Applications symlink so users can drag-install in one move.
	ln -s /Applications "$STAGING/Applications"

	# hdiutil warns about deprecation but is the documented portable form;
	# `diskutil image create` requires interactive attach/detach and is more
	# fragile in CI. Suppress the warning explicitly.
	hdiutil create \
		-volname "OpenIsland $VERSION" \
		-srcfolder "$STAGING" \
		-ov -format UDZO \
		"$DIST/OpenIsland-$VERSION.dmg" 2>/dev/null
	rm -rf "$STAGING"

	if [ "$DO_SIGN" = true ]; then
		echo "▶ Signing DMG…"
		codesign --force --sign - "$DIST/OpenIsland-$VERSION.dmg"
	fi

	echo "✅ $DIST/OpenIsland-$VERSION.dmg"
	echo "   Size: $(du -h "$DIST/OpenIsland-$VERSION.dmg" | cut -f1)"
fi