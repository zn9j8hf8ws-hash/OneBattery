#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT_DIR/scripts/device-pack-tool.swift"
BINARY="$ROOT_DIR/build/tools/onebattery-device-pack-tool"

if [[ ! -x "$BINARY" || "$SOURCE" -nt "$BINARY" ]]; then
  mkdir -p "$(dirname "$BINARY")"
  xcrun swiftc -O "$SOURCE" -o "$BINARY"
fi

exec "$BINARY" "$@"
