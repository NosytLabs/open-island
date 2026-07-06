#!/bin/bash
# OpenIsland release builder — builds the .app, zips it, and uploads to a
# GitHub release. Unsigned / ad-hoc distribution (no Apple Developer ID).
# Users bypass Gatekeeper with `xattr -dr com.apple.quarantine` or right-click→Open.
#
# Usage:
#   ./scripts/release.sh                 # builds v<VERSION>, makes a draft release
#   ./scripts/release.sh --publish       # publishes immediately (no draft)
#   ./scripts/release.sh v1.2.0          # override version + tag
#   OPENISLAND_GH_TOKEN=ghp_xxx ./scripts/release.sh --publish
#
# Requirements: swift (Xcode CLT), gh OR curl+token, and a GitHub repo remote.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="OpenIsland.app"
BINARY_NAME="OpenIsland"
BUNDLE_ID="com.nosytlabs.openisland"

# ---- args --------------------------------------------------------------
PUBLISH=false
OVERRIDE_VER=""
for a in "$@"; do
  case "$a" in
    --publish) PUBLISH=true ;;
    --draft)   PUBLISH=false ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    v*) OVERRIDE_VER="$a" ;;
    *) echo "⚠ unknown arg: $a" >&2 ;;
  esac
done

VERSION="${OVERRIDE_VER:-$(cat "$ROOT/VERSION" 2>/dev/null || echo "0.0.0")}"
TAG="v$VERSION"
REPO="$(git remote get-url origin 2>/dev/null | sed -E 's#.*[:/]([^/]+/[^/]+)\.git#\1#; s#.*github.com/##')"
[ -z "$REPO" ] && REPO="NosytLabs/open-island"

echo ""
echo "▶ OpenIsland release — $TAG  (repo: $REPO)"

# ---- token -------------------------------------------------------------
TOK="${OPENISLAND_GH_TOKEN:-${GITHUB_MCP_TOKEN:-${GITHUB_TOKEN:-}}}"
if [ -z "$TOK" ]; then
  if command -v gh >/dev/null 2>&1; then
    TOK="$(gh auth token 2>/dev/null || true)"
  fi
fi
[ -z "$TOK" ] && { echo "❌ no GitHub token (set OPENISLAND_GH_TOKEN or run gh auth login)" >&2; exit 1; }

API="https://api.github.com/repos/$REPO"
AUTH=("-H" "Authorization: Bearer $TOK")

# ---- pre-flight --------------------------------------------------------
command -v swift >/dev/null 2>&1 || { echo "❌ swift not found (xcode-select --install)" >&2; exit 1; }
[[ "$(uname)" == "Darwin" ]] || { echo "❌ macOS only" >&2; exit 1; }

# ---- build -------------------------------------------------------------
echo "▶ swift build -c release"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path 2>/dev/null)"
BINARY="$BIN_DIR/$BINARY_NAME"
[ -f "$BINARY" ] || { echo "❌ binary missing at $BINARY" >&2; exit 1; }

# ---- assemble .app (reuse install.sh logic) ----------------------------
DIST="$ROOT/dist"
rm -rf "$DIST/$APP_NAME"
mkdir -p "$DIST/$APP_NAME/Contents/MacOS" "$DIST/$APP_NAME/Contents/Resources"
cp "$BINARY" "$DIST/$APP_NAME/Contents/MacOS/$BINARY_NAME"
chmod +x "$DIST/$APP_NAME/Contents/MacOS/$BINARY_NAME"
[ -f "$ROOT/dist/AppIcon.icns" ] && cp "$ROOT/dist/AppIcon.icns" "$DIST/$APP_NAME/Contents/Resources/AppIcon.icns"
ICON_KEY=""
[ -f "$DIST/$APP_NAME/Contents/Resources/AppIcon.icns" ] && ICON_KEY="    <key>CFBundleIconFile</key><string>AppIcon</string>"
cat > "$DIST/$APP_NAME/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$BINARY_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>OpenIsland</string>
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
# Ad-hoc sign (no Developer ID available). Gatekeeper bypass documented in README.
codesign --force --deep --sign - "$DIST/$APP_NAME" 2>/dev/null || echo "⚠ codesign skipped (not fatal for zip)"

# ---- zip ---------------------------------------------------------------
ZIP="$DIST/OpenIsland-$VERSION-macos.zip"
rm -f "$ZIP"
# Zip the .app AS A UNIT so the archive contains OpenIsland.app/... not Contents/...
# -X strips xattr so the quarantine xattr isn't carried inside the archive.
cd "$DIST"
zip -q -r -X "$ZIP" "$APP_NAME"
cd "$ROOT"
echo "✅ $ZIP ($(du -h "$ZIP" | cut -f1))"

# ---- create release (or reuse) -----------------------------------------
echo "▶ creating release $TAG"
REL_BODY=$(cat <<JSON
{
  "tag_name": "$TAG",
  "name": "OpenIsland $TAG",
  "body": "OpenIsland $VERSION — Dynamic Island for your MacBook notch.\\n\\nUnsigned / ad-hoc distribution (no Apple Developer ID).\\nAfter unzipping, clear Gatekeeper quarantine:\\n\\n  xattr -dr com.apple.quarantine OpenIsland.app\\n\\nor right-click → Open the first time.\\n\\nRequires macOS 14+, opencode, and the open-island plugin.",
  "draft": $([ "$PUBLISH" = true ] && echo false || echo true),
  "prerelease": false
}
JSON
)
REL_RESP="$(curl -s "${AUTH[@]}" -H "Content-Type: application/json" \
  -d "$REL_BODY" "$API/releases")"
REL_ID="$(printf '%s' "$REL_RESP" | python3 -c "import json,sys; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)"
if [ -z "$REL_ID" ]; then
  # Release may already exist — fetch it.
  REL_ID="$(curl -s "${AUTH[@]}" "$API/releases/tags/$TAG" | python3 -c "import json,sys; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)"
fi
[ -z "$REL_ID" ] && { echo "❌ could not create/find release: $REL_RESP" >&2; exit 1; }
echo "  release id: $REL_ID"

# ---- upload asset ------------------------------------------------------
echo "▶ uploading asset"
UP_RESP="$(curl -s "${AUTH[@]}" \
  -H "Content-Type: application/octet-stream" \
  --data-binary "@$ZIP" \
  "https://uploads.github.com/repos/$REPO/releases/$REL_ID/assets?name=$(basename "$ZIP")")"
UP_OK="$(printf '%s' "$UP_RESP" | python3 -c "import json,sys; d=json.load(sys.stdin); print('OK' if 'browser_download_url' in d else 'ERR: '+str(d)[:200])" 2>/dev/null)"
echo "  upload: $UP_OK"

if [ "$PUBLISH" = true ]; then
  echo "✅ published: https://github.com/$REPO/releases/tag/$TAG"
else
  echo "✅ draft created: https://github.com/$REPO/releases/tag/$TAG  (publish in GH UI)"
fi
