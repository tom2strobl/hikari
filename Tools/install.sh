#!/bin/zsh
# Builds Hikari (Release) and installs it to /Applications, replacing an older copy.
# Pass --background to start the installed app without activating it.
set -euo pipefail
cd "$(dirname "$0")/.."

destination="${HIKARI_INSTALL_DIR:-/Applications}"
derived=build/Release
app="$derived/Build/Products/Release/Hikari.app"
log=build/install.log
mkdir -p build

echo "Baue Hikari (Release) …"
# A build number per installation, so icon caches keyed by bundle and version never mix up builds.
build_number=$(date +%Y%m%d%H%M%S)
if ! xcodebuild -project Hikari.xcodeproj -scheme Hikari -configuration Release \
  -derivedDataPath "$derived" CURRENT_PROJECT_VERSION="$build_number" build >"$log" 2>&1; then
  grep -E "error:" "$log" || tail -30 "$log"
  echo "Build fehlgeschlagen, Protokoll: $log" >&2
  exit 1
fi

# Quit through AppKit so pending collection notes are written before the app goes away.
if pgrep -x Hikari >/dev/null; then
  osascript -e 'tell application id "dev.hikari.Hikari" to quit' >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -x Hikari >/dev/null || break; sleep 0.25; done
  pkill -x Hikari 2>/dev/null || true
fi

target="$destination/Hikari.app"
icon_digest() { [[ -f "$1/Contents/Resources/Assets.car" ]] && shasum "$1/Contents/Resources/Assets.car" | cut -d' ' -f1 || true; }
old_icon=$(icon_digest "$target")
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [[ -e "$target" ]]; then
  "$lsregister" -u "$target" 2>/dev/null || true
  /usr/bin/trash "$target"
fi

ditto "$app" "$target"
# ditto keeps the build's dates; a fresh date makes Finder drop a cached icon.
touch "$target"
codesign --verify --strict "$target"

# Builds under build/ register themselves too; keep links and `open -a Hikari` on the
# installed copy.
for built in build/**/Hikari.app(N/); do
  "$lsregister" -u "$built" 2>/dev/null || true
done
# Old copies in the Trash stay registered under the same bundle identifier, and the Dock may
# take its icon from one of them. The Trash itself cannot be listed, so read the paths from
# the LaunchServices database.
sleep 1
"$lsregister" -dump 2>/dev/null \
  | sed -n 's|^path: *\(.*/\.Trash/Hikari.*\.app\) (0x[0-9a-f]*)$|\1|p' \
  | while IFS= read -r trashed; do "$lsregister" -u "$trashed" 2>/dev/null || true; done
"$lsregister" -f "$target"

# The Dock, which also draws the ⌘-Tab switcher, keeps its own icon cache; restart it only
# when the compiled assets (icon included) changed.
if [[ -n "$old_icon" && "$old_icon" != "$(icon_digest "$target")" ]]; then
  killall Dock
fi

version=$(defaults read "$target/Contents/Info.plist" CFBundleShortVersionString)
echo "Installiert: $target ($version, Build $build_number)"

if [[ "${1:-}" == "--background" ]]; then
  open -g "$target"
else
  open "$target"
fi
