#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DIR="$ROOT_DIR/build/GitHubReleaseDerived"
DIST_DIR="$ROOT_DIR/build/releases"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  "$ROOT_DIR/Resources/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
  "$ROOT_DIR/Resources/Info.plist")"
APP_PATH="$DERIVED_DIR/Build/Products/LocalRelease/OneBattery.app"
ZIP_NAME="OneBattery-${VERSION}-macOS-universal.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"

cd "$ROOT_DIR"
xcodegen generate
rm -rf "$DERIVED_DIR" "$DIST_DIR"
mkdir -p "$DIST_DIR"

xcodebuild \
  -project OneBattery.xcodeproj \
  -scheme OneBattery \
  -configuration LocalRelease \
  -derivedDataPath "$DERIVED_DIR" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  build

test -d "$APP_PATH"
test -f "$APP_PATH/Contents/Resources/Assets.car"
codesign --verify --deep --strict "$APP_PATH"

ARCHS="$(lipo -archs "$APP_PATH/Contents/MacOS/OneBattery")"
if [[ "$ARCHS" != *arm64* || "$ARCHS" != *x86_64* ]]; then
  echo "Expected a universal app, got: $ARCHS" >&2
  exit 1
fi

ditto -c -k --norsrc --keepParent "$APP_PATH" "$ZIP_PATH"
(cd "$DIST_DIR" && shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256")

echo "Version: $VERSION ($BUILD)"
echo "Architectures: $ARCHS"
echo "Archive: $ZIP_PATH"
echo "Checksum: $ZIP_PATH.sha256"
