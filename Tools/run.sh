#!/bin/zsh
# Builds Hikari (Debug) and restarts it. Pass --background to launch without activating it.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project Hikari.xcodeproj -scheme Hikari -configuration Debug -derivedDataPath build/DerivedData build \
  | grep -E "error:|warning:|BUILD (SUCCEEDED|FAILED)" | grep -v appintentsmetadataprocessor || true
pkill -x Hikari 2>/dev/null && sleep 0.5 || true
if [[ "${1:-}" == "--background" ]]; then
  open -g build/DerivedData/Build/Products/Debug/Hikari.app
else
  open build/DerivedData/Build/Products/Debug/Hikari.app
fi
