#!/bin/zsh
# Builds Hikari (Debug) and restarts it.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project Hikari.xcodeproj -scheme Hikari -configuration Debug -derivedDataPath build/DerivedData build \
  | grep -E "error:|warning:|BUILD (SUCCEEDED|FAILED)" | grep -v appintentsmetadataprocessor || true
pkill -x Hikari 2>/dev/null && sleep 0.5 || true
open build/DerivedData/Build/Products/Debug/Hikari.app
