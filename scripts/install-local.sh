#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DIR="$ROOT_DIR/build/InstallDerived"
SOURCE_APP="${ONEBATTERY_SOURCE_APP:-$DERIVED_DIR/Build/Products/LocalRelease/OneBattery.app}"
TARGET_APP="/Applications/OneBattery.app"

cd "$ROOT_DIR"
if [[ -z "${ONEBATTERY_SOURCE_APP:-}" ]]; then
  rm -rf "$DERIVED_DIR"
  xcodegen generate
  xcodebuild \
    -project OneBattery.xcodeproj \
    -scheme OneBattery \
    -configuration LocalRelease \
    -derivedDataPath "$DERIVED_DIR" \
    build
fi

test -d "$SOURCE_APP"

"$SOURCE_APP/Contents/MacOS/OneBattery" --once
codesign --verify --deep --strict --verbose=2 "$SOURCE_APP"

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
