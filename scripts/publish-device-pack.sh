#!/bin/zsh
set -euo pipefail

: "${DEVICE_PACK_PRIVATE_KEY_FILE:?Set DEVICE_PACK_PRIVATE_KEY_FILE}"
: "${GITHUB_REPOSITORY:?Set GITHUB_REPOSITORY}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${DEVICE_PACK_RELEASE_TAG:-device-pack}"
BASE_URL="https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG"
PACK_PATH="$ROOT_DIR/Resources/device-pack.json"
MANIFEST_PATH="$ROOT_DIR/build/device-pack-manifest.json"

cd "$ROOT_DIR"
"$ROOT_DIR/scripts/device-pack-tool.sh" sign \
  "$DEVICE_PACK_PRIVATE_KEY_FILE" \
  "$PACK_PATH" \
  "$BASE_URL/device-pack.json" \
  "$MANIFEST_PATH"

if ! gh release view "$TAG" >/dev/null 2>&1; then
  gh release create "$TAG" \
    --prerelease \
    --title "OneBattery device protocol pack" \
    --notes "Signed read-only device protocol metadata. This is not an application release."
fi

gh release upload "$TAG" \
  "$PACK_PATH" \
  "$MANIFEST_PATH" \
  --clobber
