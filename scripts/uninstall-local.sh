#!/bin/zsh
set -euo pipefail

APP="/Applications/OneBattery.app"
PURGE=false
if [[ "${1:-}" == "--purge" ]]; then
  PURGE=true
fi

pkill -x OneBattery 2>/dev/null || true
pkill -x OneBatteryWidget 2>/dev/null || true
for _ in {1..20}; do
  if ! pgrep -x OneBattery >/dev/null && ! pgrep -x OneBatteryWidget >/dev/null; then
    break
  fi
  sleep 0.25
done

if [[ -d "$APP" ]]; then
  rm -rf "$APP"
fi

if [[ "$PURGE" == true ]]; then
  rm -rf "$HOME/Library/Application Support/OneBattery"
  defaults delete com.liu.onebattery 2>/dev/null || true
fi

echo "OneBattery uninstalled. Settings preserved: $([[ "$PURGE" == true ]] && echo no || echo yes)"
