#!/bin/zsh
set -euo pipefail

: "${TEAM_ID:?Set TEAM_ID to your Apple Developer team identifier}"
: "${SIGNING_IDENTITY:?Set SIGNING_IDENTITY to your Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARCHIVE_PATH="$ROOT_DIR/build/OneBattery.xcarchive"
APP_PATH="$ARCHIVE_PATH/Products/Applications/OneBattery.app"
ZIP_PATH="$ROOT_DIR/build/OneBattery.zip"

cd "$ROOT_DIR"
xcodegen generate

xcodebuild \
  -project OneBattery.xcodeproj \
  -scheme OneBattery \
  -configuration Release \
  -archivePath "$ARCHIVE_PATH" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" \
  archive

mkdir -p "$ROOT_DIR/build"
ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

xcrun notarytool submit "$ZIP_PATH" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait

xcrun stapler staple "$APP_PATH"
spctl -a -vv "$APP_PATH"
