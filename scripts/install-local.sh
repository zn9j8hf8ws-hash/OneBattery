#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DIR="$ROOT_DIR/build/InstallDerived"
SOURCE_APP="${ONEBATTERY_SOURCE_APP:-$DERIVED_DIR/Build/Products/LocalRelease/OneBattery.app}"
TARGET_APP="/Applications/OneBattery.app"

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

if [[ -z "${ONEBATTERY_SOURCE_APP:-}" ]]; then
  resolve_signing
  rm -rf "$DERIVED_DIR"
  xcodegen generate
  xcodebuild \
    -project OneBattery.xcodeproj \
    -scheme OneBattery \
    -configuration LocalRelease \
    -derivedDataPath "$DERIVED_DIR" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$IDENTITY" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    build
fi

test -d "$SOURCE_APP"

"$SOURCE_APP/Contents/MacOS/OneBattery" --once
codesign --verify --deep --strict --verbose=2 "$SOURCE_APP"
SIGN_INFO="$(codesign -dvv "$SOURCE_APP" 2>&1 || true)"
if [[ "$SIGN_INFO" != *"Authority=Apple Development"* ]]; then
  echo "Expected Apple Development signature on $SOURCE_APP" >&2
  exit 1
fi

pkill -x OneBattery 2>/dev/null || true
pkill -x OneBatteryWidget 2>/dev/null || true
for _ in {1..20}; do
  if ! pgrep -x OneBattery >/dev/null && ! pgrep -x OneBatteryWidget >/dev/null; then
    break
  fi
  sleep 0.25
done

rm -rf "$TARGET_APP"
ditto "$SOURCE_APP" "$TARGET_APP"
xattr -cr "$TARGET_APP"
codesign --verify --deep --strict --verbose=2 "$TARGET_APP"

/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister \
  -f -R -trusted "$TARGET_APP"
open "$TARGET_APP"
