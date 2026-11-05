#!/bin/bash
# Full distributable build: build, sign, notarize, package and notarize the DMG.
#   DRIFT_VERSION=0.1.0 DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/release.sh
# Without DRIFT_SIGN_IDENTITY it still produces an ad-hoc build and packages, so
# the pipeline can be exercised before certificates exist.
set -euo pipefail
cd "$(dirname "$0")/.."
export DRIFT_VERSION="${DRIFT_VERSION:-0.1.0}"
# Release builds carry the update feed (scripts/build.sh drops it otherwise).
export DRIFT_RELEASE=1
IDENTITY="${DRIFT_SIGN_IDENTITY:--}"

scripts/build.sh release
APP="build/Drift.app"

if [ "$IDENTITY" != "-" ]; then
  # Notarize the app first (as a zip), staple it, then package the stapled app.
  TMPZIP="$(mktemp -d /tmp/drift-notarize.XXXXXX)/Drift.zip"
  ditto -c -k --keepParent "$APP" "$TMPZIP"
  scripts/notarize.sh "$TMPZIP" "$APP"
  rm -rf "$(dirname "$TMPZIP")"
fi

scripts/package.sh "$APP"

if [ "$IDENTITY" != "-" ]; then
  scripts/notarize.sh "build/dist/Drift.dmg"
  # Re-zip the stapled app so the zip download carries the ticket too.
  ditto -c -k --keepParent "$APP" "build/dist/Drift.zip"
  (cd build/dist && shasum -a 256 Drift.zip Drift.dmg > SHA256SUMS.txt)
  # On its own line so set -e fails the release when Gatekeeper rejects the app.
  spctl --assess --type execute --verbose=2 "$APP"
  echo "Gatekeeper accepts $APP"
else
  echo "Ad-hoc build: not notarized. Set DRIFT_SIGN_IDENTITY and notary credentials for a distributable build." >&2
fi
echo "Release artifacts in build/dist"
