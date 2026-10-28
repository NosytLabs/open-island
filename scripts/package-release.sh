#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$#" -ne 2 ] || [ ! -d "$1" ]; then
    echo "Usage: $0 path/to/OpenIsland.app path/to/release.zip" >&2
    exit 1
fi
APP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
OUTPUT="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/OpenIsland.app"
cp -R "$ROOT/plugin" "$ROOT/plugin-v2" "$STAGE/"
cp "$ROOT/README.md" "$ROOT/LICENSE" "$STAGE/"
(cd "$STAGE" && zip -q -r -X "$STAGE/archive.zip" OpenIsland.app plugin plugin-v2 README.md LICENSE)
mv "$STAGE/archive.zip" "$OUTPUT"
