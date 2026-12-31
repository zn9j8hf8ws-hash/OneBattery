#!/bin/zsh
set -euo pipefail

: "${DEVICE_PACK_PRIVATE_KEY_FILE:?Set DEVICE_PACK_PRIVATE_KEY_FILE}"
: "${GITHUB_REPOSITORY:?Set GITHUB_REPOSITORY}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${DEVICE_PACK_RELEASE_TAG:-device-pack}"
BASE_URL="https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG"
PACK_PATH="${DEVICE_PACK_PATH:-$ROOT_DIR/Resources/device-pack.json}"
MANIFEST_PATH="${DEVICE_PACK_MANIFEST_PATH:-$ROOT_DIR/build/device-pack-manifest.json}"

cd "$ROOT_DIR"
if [[ "$(uname -s)" == "Darwin" && -x /usr/bin/xcrun ]]; then
  "$ROOT_DIR/scripts/device-pack-tool.sh" sign \
    "$DEVICE_PACK_PRIVATE_KEY_FILE" \
    "$PACK_PATH" \
    "$BASE_URL/device-pack.json" \
    "$MANIFEST_PATH"
else
  python3 "$ROOT_DIR/scripts/sign-device-pack.py" \
    "$DEVICE_PACK_PRIVATE_KEY_FILE" \
    "$PACK_PATH" \
    "$BASE_URL/device-pack.json" \
    "$MANIFEST_PATH"
fi

if ! gh release view "$TAG" >/dev/null 2>&1; then
  gh release create "$TAG" \
    --prerelease \
    --title "OneBattery 协议数据更新" \
    --notes "每月更新协议数据"
else
  gh release edit "$TAG" \
    --title "OneBattery 协议数据更新" \
    --notes "每月更新协议数据"
fi

gh release upload "$TAG" \
  "$PACK_PATH" \
  "$MANIFEST_PATH" \
  --clobber
