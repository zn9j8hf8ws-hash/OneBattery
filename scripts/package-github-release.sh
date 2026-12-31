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
resolve_signing() {
  IDENTITY="${ONEBATTERY_SIGNING_IDENTITY:-}"
  if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
      sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "Apple Development:.*/\1/p' |
      head -n 1)"
  fi
  if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
      sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' |
      head -n 1)"
  fi
  TEAM_ID="${ONEBATTERY_TEAM_ID:-}"
  if [[ -z "$TEAM_ID" ]]; then
    TEAM_ID="$(plutil -p "$HOME/Library/Preferences/com.apple.dt.Xcode.plist" 2>/dev/null |
      sed -n 's/.*"teamID" => "\([A-Z0-9][A-Z0-9]*\)".*/\1/p' |
      head -n 1)"
  fi
  if [[ -z "$TEAM_ID" && -n "$IDENTITY" ]]; then
    TEAM_ID="$(printf '%s' "$IDENTITY" | sed -n 's/.*(\([A-Z0-9][A-Z0-9]*\))$/\1/p')"
  fi
  if [[ -z "$IDENTITY" || -z "$TEAM_ID" ]]; then
    echo "没有找到 Apple Development 签名身份。请先在 Xcode 登录 Apple ID，或设置 ONEBATTERY_SIGNING_IDENTITY / ONEBATTERY_TEAM_ID。" >&2
    exit 1
  fi
  echo "Signing identity: $IDENTITY (team $TEAM_ID)"
}

resolve_signing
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
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$IDENTITY" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  build

test -d "$APP_PATH"
test -f "$APP_PATH/Contents/Resources/Assets.car"
codesign --verify --deep --strict "$APP_PATH"
SIGN_INFO="$(codesign -dvv "$APP_PATH" 2>&1 || true)"
if [[ "$SIGN_INFO" != *"Authority=Apple Development"* ]]; then
  echo "Expected Apple Development signature on $APP_PATH" >&2
  exit 1
fi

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
