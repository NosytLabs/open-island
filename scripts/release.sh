#!/bin/bash
# Build and upload a verified draft release. Pass --publish to publish it only
# after downloading the uploaded asset and confirming it matches the build.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PUBLISH=false
VERSION="$(cat "$ROOT/VERSION")"
for arg in "$@"; do
    case "$arg" in
        --publish) PUBLISH=true ;;
        --draft) PUBLISH=false ;;
        -h|--help) echo "Usage: $0 [--draft|--publish] [vVERSION]"; exit 0 ;;
        v*) VERSION="${arg#v}" ;;
        *) echo "Unknown argument: $arg" >&2; exit 1 ;;
    esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version: $VERSION" >&2; exit 1; }
command -v gh >/dev/null || { echo "GitHub CLI is required" >&2; exit 1; }
[[ "$(uname)" == Darwin ]] || { echo "macOS is required" >&2; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=all)" ]] || { echo "Commit or remove working-tree changes first" >&2; exit 1; }
COMMIT="$(git rev-parse HEAD)"
REPO="$(git remote get-url origin | sed -E 's#.*[:/]([^/]+/[^/]+)(\.git)?$#\1#; s#\.git$##')"
[[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "Cannot determine GitHub repository" >&2; exit 1; }
TAG="v$VERSION"
ZIP="$ROOT/dist/OpenIsland-$VERSION-macos.zip"
REMOTE_TAG="refs/tags/$TAG"
EXISTING_TAG="$(git ls-remote --refs origin "$REMOTE_TAG")"
[[ -z "$EXISTING_TAG" ]] || { echo "Remote tag $TAG already exists" >&2; exit 1; }

rm -f "$ROOT/dist/AppIcon.icns"
rm -rf "$ROOT/dist/AppIcon.iconset"
OPENISLAND_VERSION="$VERSION" bash "$ROOT/scripts/build.sh" --sign --icons
bash "$ROOT/scripts/package-release.sh" "$ROOT/dist/OpenIsland.app" "$ZIP"

git tag "$TAG" "$COMMIT"
git push origin "$REMOTE_TAG"
verify_tag() {
    [[ "$(git ls-remote --refs origin "$REMOTE_TAG")" == "$COMMIT"$'\t'"$REMOTE_TAG" ]] || {
        echo "Remote tag does not match $COMMIT" >&2; return 1;
    }
}
verify_tag
gh release create "$TAG" "$ZIP" --repo "$REPO" --verify-tag --draft \
    --title "OpenIsland $TAG" \
    --notes "Ad-hoc signed, not notarized. See the included README for installation and compatibility."
gh release view "$TAG" --repo "$REPO" --json isDraft,assets | \
    python3 -c 'import json,sys; d=json.load(sys.stdin); name=sys.argv[1]; sys.exit(0 if d.get("isDraft") and any(a.get("name")==name for a in d.get("assets",[])) else 1)' "$(basename "$ZIP")"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
gh release download "$TAG" --repo "$REPO" --pattern "$(basename "$ZIP")" --dir "$TEMP_DIR"
cmp "$ZIP" "$TEMP_DIR/$(basename "$ZIP")"
if [ "$PUBLISH" = true ]; then
    verify_tag
    gh release edit "$TAG" --repo "$REPO" --draft=false
    echo "Published $REPO $TAG with a verified asset."
else
    echo "Draft $REPO $TAG has a verified asset."
fi
