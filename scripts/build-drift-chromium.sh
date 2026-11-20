#!/bin/bash
# Drift on Chromium's own engine (docs/chromium-engine.md, phase 2b): build/Drift-Chromium.app.
# Needs the engine built first (scripts/build-chromium.sh). The bundle starts as Chromium's own
# (its framework, its helper apps and the Info.plist keys Chrome reads), with Drift's executable
# in place of Chromium's and Drift's resources added.
#
#   CHROMIUM_DIR   the checkout (default ~/chromium.noindex)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
CHROMIUM_DIR="${CHROMIUM_DIR:-$HOME/chromium.noindex}"
ENGINE_APP="$CHROMIUM_DIR/src/out/Drift/Chromium.app"
[ -d "$ENGINE_APP" ] || { echo "No $ENGINE_APP: run scripts/build-chromium.sh first." >&2; exit 1; }

export DRIFT_ENGINE=chromium DRIFT_CHROMIUM_FRAMEWORKS="$ENGINE_APP/Contents/Frameworks"
SWIFT_ARGS=(-c "${CONFIGURATION:-release}" --product Drift --scratch-path "$ROOT/.build-chromium")
swift build "${SWIFT_ARGS[@]}"
BIN="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"

APP="$ROOT/build/Drift-Chromium.app"
rm -rf "$APP"
ditto "$ENGINE_APP" "$APP"
# Drift's executable, under Drift's name (scripts/scenario.sh starts Contents/MacOS/Drift).
EXE=Drift
rm "$APP/Contents/MacOS/"*
cp "$BIN/Drift" "$APP/Contents/MacOS/$EXE"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXE" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Drift" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Drift" "$APP/Contents/Info.plist"
for dir in web brand blocklist browsers licenses fonts; do
  [ -d "resources/$dir" ] && cp -R "resources/$dir" "$APP/Contents/Resources/$dir"
done
[ -f resources/AppIcon.icns ] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP/Contents/MacOS/$EXE"
codesign --force --sign - "$APP"
echo "Built $APP"
