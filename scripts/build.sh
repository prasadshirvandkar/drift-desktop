#!/bin/bash
# Builds Drift.app into build/Drift.app.
#   scripts/build.sh            release build, ad-hoc signed
#   scripts/build.sh debug      debug build
#   DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh
#                               distributable build (see docs/release.md)
#   DRIFT_PROVISIONING_PROFILE=<path> (with DRIFT_SIGN_IDENTITY)
#                               adds the passkey entitlements the profile grants
#   DRIFT_BUNDLE_ID=<id>        builds under one's own App ID (the profile's)
#   .signing.env                those three as KEY=value lines, for every local build
#   DRIFT_INSTALL_DIR=<dir> scripts/build.sh
#                               also copies the app to <dir>/Drift.app
#   DRIFT_ARCH=x86_64 scripts/build.sh
#                               builds for the other CPU (arm64 or x86_64) into
#                               build/<arch>/Drift.app, with that CPU's engine (out/Drift-<arch>
#                               in the Chromium checkout, or vendor/engine-<arch>)
# Drift runs on Chromium's own engine (docs/chromium-engine.md): scripts/build-drift-chromium.sh
# puts the app together around the engine built by scripts/build-chromium.sh, or without a
# checkout the published one (scripts/fetch-engine.sh).
# Dev builds are version 0.0.0-dev and stay unregistered with LaunchServices, so
# opening Drift (or a drift:// link) always picks the installed release.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# One's own signing for local builds (DRIFT_SIGN_IDENTITY, DRIFT_PROVISIONING_PROFILE,
# DRIFT_BUNDLE_ID), kept out of git: .signing.env at the top of the checkout. The environment wins.
if [ -f "$ROOT/.signing.env" ]; then
  while IFS='=' read -r key value; do
    case "$key" in DRIFT_SIGN_IDENTITY|DRIFT_PROVISIONING_PROFILE|DRIFT_BUNDLE_ID)
      [ -z "${!key:-}" ] && export "$key=$value" ;;
    esac
  done < <(grep -E '^[A-Z_]+=' "$ROOT/.signing.env")
fi
CONFIG="${1:-release}"
ARCH="${DRIFT_ARCH:-$(uname -m)}"
case "$ARCH" in arm64|x86_64) ;; *) echo "DRIFT_ARCH must be arm64 or x86_64, not $ARCH" >&2; exit 1 ;; esac
# scripts/release.sh finds the app with the same rule.
if [ "$ARCH" = "$(uname -m)" ]; then FINAL_APP="$ROOT/build/Drift.app"; else FINAL_APP="$ROOT/build/$ARCH/Drift.app"; fi

# Stage the bundle, then sync it into place so the existing Drift.app directory
# keeps its identity (LaunchServices otherwise launches duplicate instances).
STAGE="$(mktemp -d /tmp/drift-stage.XXXXXX)"
APP="$STAGE/Drift.app"
DRIFT_ARCH="$ARCH" CONFIGURATION="$CONFIG" DRIFT_CHROMIUM_APP="$APP" "$ROOT/scripts/build-drift-chromium.sh"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$FINAL_APP"
rsync -a --delete "$APP/" "$FINAL_APP/"
"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
rm -rf "$STAGE"
"$LSREGISTER" -u "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP"
# Optional copy outside ~/Documents (an app that runs from Documents makes macOS ask
# for folder access and blocks the main thread until answered).
if [ -n "${DRIFT_INSTALL_DIR:-}" ]; then
  INSTALL_APP="$DRIFT_INSTALL_DIR/Drift.app"
  mkdir -p "$DRIFT_INSTALL_DIR"
  rsync -a --delete "$FINAL_APP/" "$INSTALL_APP/"
  "$LSREGISTER" -u "$INSTALL_APP" >/dev/null 2>&1 || true
  echo "Installed $INSTALL_APP"
fi
