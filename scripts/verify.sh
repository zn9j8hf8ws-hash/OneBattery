#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DIR="${DERIVED_DIR:-$ROOT_DIR/build/DerivedData}"

cd "$ROOT_DIR"
xcodegen generate

xcodebuild \
  -project OneBattery.xcodeproj \
  -scheme OneBattery \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DIR" \
  test

xcodebuild \
  -project OneBattery.xcodeproj \
  -scheme OneBattery \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DIR" \
  analyze

"$DERIVED_DIR/Build/Products/Debug/OneBattery.app/Contents/MacOS/OneBattery" --replay
