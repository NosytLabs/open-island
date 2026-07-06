#!/bin/bash
# Generate AppIcon.icns and AppIcon.iconset from docs/icon.svg.
#
# Converter resolution (first available wins):
#   rsvg-convert  (brew install librsvg)        — preferred, fast
#   cairosvg      (pip install cairosvg)        — pure-python fallback
#   python PIL    (pip install pillow cairosvg) — last resort
#
# If NO SVG->PNG converter is available, we print a warning and exit 0
# (skip). The .app still builds — it just ships with the system default
# icon. This keeps CI green on runners that lack librsvg.
#
# Usage:
#   ./scripts/make-icon.sh          # produce dist/AppIcon.icns + iconset
#   ./scripts/make-icon.sh --clean  # remove generated icon files

set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
ICONSET="$DIST/AppIcon.iconset"
ICNS="$DIST/AppIcon.icns"
SVG="$ROOT/docs/icon.svg"

if [[ "${1:-}" == "--clean" ]]; then
    rm -rf "$ICONSET" "$ICNS"
    echo "🗑  Removed $ICONSET $ICNS"
    exit 0
fi

if [ ! -f "$SVG" ]; then
    echo "❌ Source icon not found at $SVG" >&2
    exit 1
fi

# --- pick a converter ---------------------------------------------------
CONVERT=""
if command -v rsvg-convert >/dev/null 2>&1; then
    CONVERT="rsvg"
elif command -v cairosvg >/dev/null 2>&1; then
    CONVERT="cairosvg"
elif command -v python3 >/dev/null 2>&1 && python3 -c "import cairosvg" 2>/dev/null; then
    CONVERT="cairosvg-py"
elif command -v python3 >/dev/null 2>&1 && python3 -c "import PIL" 2>/dev/null; then
    CONVERT="pil"
fi

if [ -z "$CONVERT" ]; then
    echo "⚠ No SVG→PNG converter found (rsvg-convert/cairosvg/PIL)."
    echo "  Install one for a custom icon: brew install librsvg"
    echo "  Skipping icon generation — build will use the default app icon."
    exit 0
fi

echo "▶ Generating .iconset from $SVG (converter: $CONVERT)"
mkdir -p "$ICONSET"

gen() {
    local size="$1" scale="$2" label="$3"
    local out="$ICONSET/icon_${label}.png"
    local px=$(( size * scale ))
    case "$CONVERT" in
        rsvg)
            rsvg-convert -w "$px" -h "$px" "$SVG" -o "$out" ;;
        cairosvg|cairosvg-py)
            cairosvg "$SVG" -o "$out" -W "$px" -H "$px" ;;
        pil)
            python3 - "$SVG" "$out" "$px" <<'PY'
import sys
from PIL import Image
from cairosvg import svg2png
svg, out, px = sys.argv[1], sys.argv[2], int(sys.argv[3])
svg2png(url=svg, write_to=out, output_width=px, output_height=px)
PY
            ;;
    esac
    printf "  %sx%s → %s (%s px)\n" "$size" "$scale" "$out" "$px"
}

# Apple App Icon spec (down-sampled from the 1024 master)
gen 16  1  "16x16"
gen 16  2  "16x16@2x"
gen 32  1  "32x32"
gen 32  2  "32x32@2x"
gen 128 1  "128x128"
gen 128 2  "128x128@2x"
gen 256 1  "256x256"
gen 256 2  "256x256@2x"
gen 512 1  "512x512"
gen 512 2  "512x512@2x"

echo "▶ Generating .icns"
if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET" -o "$ICNS"
    echo "  ✅ $ICNS ($(du -h "$ICNS" | cut -f1))"
else
    echo "⚠ iconutil not available — leaving .iconset only" >&2
fi
