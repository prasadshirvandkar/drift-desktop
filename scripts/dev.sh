#!/bin/bash
# Dev loop: debug build into build/DriftDev.app, launch it, and rebuild + relaunch on
# every save under Sources/ or resources/.
#   scripts/dev.sh           watch and relaunch (Ctrl-C quits the app too)
#   scripts/dev.sh --once    build and launch once, logs in this terminal
#   DRIFT_DATA_DIR=<dir> scripts/dev.sh    use another profile (default build/dev-data)
# DriftDev is its own app (executable name, bundle id, profile), so it runs next to the
# installed Drift, `killall Drift` elsewhere leaves it alone, and it never claims drift:// or
# http links. The engine is put in (scripts/build-drift-chromium.sh, a debug build) when it changes;
# ordinary rebuilds swap the Drift binary, in a separate SwiftPM scratch dir so parallel
# `scripts/build.sh` runs don't collide.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
NAME=DriftDev
APP="$ROOT/build/$NAME.app"
SCRATCH="$ROOT/.build/dev"
STAMP="$SCRATCH/.dev-stamp"
export DRIFT_DATA_DIR="${DRIFT_DATA_DIR:-$ROOT/build/dev-data}"
PB=/usr/libexec/PlistBuddy
PID=""

# The engine the app was made with: a new build of it (or a new published one) makes the app again.
engine_stamp() {
  local fw
  fw="$(ls -d "$HOME/chromium.noindex/src/out/Drift/Drift.app/Contents/Frameworks/Drift Framework.framework" \
              "$ROOT/vendor/engine-$(uname -m)/Drift.app/Contents/Frameworks/Drift Framework.framework" 2>/dev/null | head -1)"
  [ -n "$fw" ] && stat -f '%m' "$fw/Versions/Current/Drift Framework" || echo none
}

bootstrap() {
  echo "Creating $APP with the current engine..."
  rm -rf "$APP" || return 1
  DRIFT_CHROMIUM_APP="$APP" CONFIGURATION=debug DRIFT_BUNDLE_ID=dev.drift.native.dev \
    scripts/build-drift-chromium.sh >/dev/null || return 1
  mv "$APP/Contents/MacOS/Drift" "$APP/Contents/MacOS/$NAME" || return 1
  $PB -c "Set :CFBundleExecutable $NAME" -c "Set :CFBundleName $NAME" -c "Set :CFBundleDisplayName $NAME" \
      -c "Delete :CFBundleURLTypes" -c "Delete :CFBundleDocumentTypes" \
      -c "Delete :UTExportedTypeDeclarations" "$APP/Contents/Info.plist" 2>/dev/null
  engine_stamp > "$APP/Contents/Resources/engine-stamp"
}

# A separately launched DriftDev (or a second watch process) must be quit before its
# bundle is changed. Match helper names too: they may briefly outlive the main app.
dev_app_running() {
  ps -axo comm= | awk -F/ -v name="$NAME" \
    '$NF == name || index($NF, name " Helper") == 1 { found = 1 } END { exit !found }'
}

# Compile while the current app is usable, then stop it before changing its bundle.
build() {
  mkdir -p "$SCRATCH"
  touch "$STAMP"
  swift build -c debug --scratch-path "$SCRATCH" --product Drift || return 1
  local bin
  bin="$(swift build -c debug --scratch-path "$SCRATCH" --product Drift --show-bin-path)" || return 1
  stop
  for _ in $(seq 20); do dev_app_running || break; sleep 0.1; done
  if dev_app_running; then
    echo "Quit the separately running DriftDev before rebuilding its app bundle." >&2
    return 1
  fi
  if [ ! -f "$APP/Contents/MacOS/$NAME" ] || \
     [ "$(engine_stamp)" != "$(cat "$APP/Contents/Resources/engine-stamp" 2>/dev/null)" ]; then
    bootstrap || return 1
  fi
  cp "$bin/Drift" "$APP/Contents/MacOS/$NAME" || return 1
  for d in web brand blocklist browsers licenses fonts; do
    if [ -d "resources/$d" ]; then
      rsync -a --delete "resources/$d/" "$APP/Contents/Resources/$d/" || return 1
    fi
  done
  codesign --force --sign - --entitlements resources/Drift.entitlements "$APP"
}

stop() {
  [ -n "$PID" ] || return 0
  if kill -0 "$PID" 2>/dev/null; then
    kill -TERM "$PID" 2>/dev/null || true
    for _ in $(seq 50); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
    kill -KILL "$PID" 2>/dev/null || true
  fi
  wait "$PID" 2>/dev/null || true
  PID=""
}

launch() {
  "$APP/Contents/MacOS/$NAME" &
  PID=$!
  echo "▶ $NAME running (pid $PID, profile $DRIFT_DATA_DIR)"
}

changed() {
  [ scripts/fetch-engine.sh -nt "$STAMP" ] || \
  [ -n "$(find Sources resources Package.swift -newer "$STAMP" -type f \
          \( -name '*.swift' -o -name '*.m' -o -name '*.mm' -o -name '*.h' -o -path 'resources/*' \) \
          -print -quit 2>/dev/null)" ]
}

trap 'stop; exit 0' INT TERM
trap stop EXIT

if dev_app_running; then
  echo "Quit the separately running DriftDev before rebuilding its app bundle." >&2
  exit 1
fi
if build; then
  launch
else
  [ "${1:-}" = "--once" ] && exit 1
  echo "✗ Build failed; fix it and save to retry."
fi
if [ "${1:-}" = "--once" ]; then wait "$PID"; exit 0; fi

echo "Watching Sources/ and resources/ (Ctrl-C to quit)"
while true; do
  sleep 0.4
  changed || continue
  sleep 0.2  # let editors finish multi-file saves
  echo "↻ Change detected, rebuilding..."
  start=$(date +%s)
  if build; then
    launch
    echo "✓ Relaunched in $(( $(date +%s) - start ))s"
  else
    echo "✗ Rebuild failed; fix the error and save to retry."
  fi
done
