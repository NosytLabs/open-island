#!/bin/bash
# Generate AppIcon.icns and AppIcon.iconset from docs/icon.svg.
#
# Prerequisites (one of):
#   brew install librsvg   (rsvg-convert, fastest)
#   Python 3 with cairosvg
#
# Usage:
#   ./scripts/make-icon.sh          # produce dist/AppIcon.icns + iconset
#   ./scripts/make-icon.sh --clean  # remove generated icon files

set -euo pipefail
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

echo "▶ Generating .iconset from $SVG"
mkdir -p "$ICONSET"

# macOS Big Sur+ icon grid sizes (Apple's spec).
# Each entry: <logical_size> <scale> → <actual_px>
gen_rsvg() {
    local size="$1" scale="$2" label="$3"
    local out="$ICONSET/icon_${label}.png"
    local px=$(( size * scale ))
    rsvg-convert -w "$px" -h "$px" "$SVG" -o "$out"
    printf "  %sx%s → %s (%s px)\n" "$size" "$scale" "$out" "$px"
}

# Apple App Icon spec (1024×1024 master, down-sampled to all required sizes)
gen_rsvg  16  1  "16x16"
gen_rsvg  16  2  "16x16@2x"
gen_rsvg  32  1  "32x32"
gen_rsvg  32  2  "32x32@2x"
gen_rsvg 128  1  "128x128"
gen_rsvg 128  2  "128x128@2x"
gen_rsvg 256  1  "256x256"
gen_rsvg 256  2  "256x256@2x"
gen_rsvg 512  1  "512x512"
gen_rsvg 512  2  "512x512@2x"

echo "▶ Generating .icns"
iconutil -c icns "$ICONSET" -o "$ICNS"
echo "  ✅ $ICNS ($(du -h "$ICNS" | cut -f1))"