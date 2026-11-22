#!/bin/bash
# Prints the release-asset suffix for a built Drift.app: nothing (Drift.dmg, Drift.zip), after
# checking it is Apple silicon only, as every Drift is. Asset names carry no version, so
# releases/latest/download links work.
#   scripts/asset-suffix.sh path/to/Drift.app
set -euo pipefail
EXE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$1/Contents/Info.plist")"
ARCHS="$(lipo -archs "$1/Contents/MacOS/$EXE")"
case "$ARCHS" in
  arm64)  echo "" ;;
  *) echo "Drift.app at $1 is $ARCHS; Drift is Apple silicon only" >&2; exit 1 ;;
esac
