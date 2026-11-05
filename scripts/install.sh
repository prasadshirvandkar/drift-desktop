#!/bin/bash
# Installs or updates Drift from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/prasadshirvandkar/drift-desktop/main/scripts/install.sh | bash
# Files downloaded with curl carry no quarantine flag, so macOS opens the
# unnotarized build without the Gatekeeper prompt a browser download triggers.
# Overrides: DRIFT_DOWNLOAD_URL (zip to install), DRIFT_INSTALL_DIR, DRIFT_NO_OPEN=1.
set -euo pipefail

say() { printf '\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

# Everything runs from main so a partially downloaded script never executes.
main() {
  local url="${DRIFT_DOWNLOAD_URL:-https://github.com/prasadshirvandkar/drift-desktop/releases/latest/download/Drift.zip}"
  local dir="${DRIFT_INSTALL_DIR:-}"

  [ "$(uname -s)" = Darwin ] || fail "Drift runs on macOS only."
  [ "$(uname -m)" = arm64 ] || fail "Drift needs a Mac with Apple silicon (M1 or later)."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Drift needs macOS 14 Sonoma or later."

  if [ -z "$dir" ]; then
    if [ -w /Applications ]; then dir=/Applications; else dir="$HOME/Applications"; fi
  fi
  mkdir -p "$dir"

  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT

  say "Downloading Drift…"
  curl -fL --progress-bar -o "$TMP/Drift.zip" "$url" || fail "The download failed. Check your connection and run the command again."
  ditto -x -k "$TMP/Drift.zip" "$TMP" || fail "The download was damaged. Run the command again."
  [ -d "$TMP/Drift.app" ] || fail "The download did not contain Drift.app."

  if pgrep -xq Drift; then
    say "Quitting Drift to update it…"
    osascript -e 'quit app "Drift"' >/dev/null 2>&1 || true
    for _ in $(seq 20); do pgrep -xq Drift || break; sleep 0.5; done
    pgrep -xq Drift && fail "Drift is still running. Quit it and run the command again."
  fi

  rm -rf "$dir/Drift.app"
  mv "$TMP/Drift.app" "$dir/"
  xattr -dr com.apple.quarantine "$dir/Drift.app" 2>/dev/null || true

  say "Drift is installed in $dir. Run this command again any time to update."
  [ -n "${DRIFT_NO_OPEN:-}" ] || open "$dir/Drift.app"
}

main "$@"
