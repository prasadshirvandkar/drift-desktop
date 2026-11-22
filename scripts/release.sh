#!/bin/bash
# Full distributable build: build, sign, notarize, package and notarize the DMG.
#   DRIFT_VERSION=0.1.0 DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/release.sh
# A release is Apple silicon only: Drift.dmg and Drift.zip. (Drift has no updater since 24b8c61:
# no appcast.)
# Drift runs on Chromium's own engine (docs/chromium-engine.md): the one built in
# ~/chromium.noindex (out/Drift), or without
# a checkout the published one (scripts/fetch-engine.sh).
# Without DRIFT_SIGN_IDENTITY it still produces an ad-hoc build and packages, so
# the pipeline can be exercised before certificates exist.
set -euo pipefail
cd "$(dirname "$0")/.."
export DRIFT_VERSION="${DRIFT_VERSION:-0.1.0}"
export DRIFT_BUILD="${DRIFT_BUILD:-$(date +%Y%m%d%H%M)}"
IDENTITY="${DRIFT_SIGN_IDENTITY:--}"

rm -rf build/dist
for ARCH in arm64; do
  scripts/build.sh release
  APP="build/Drift.app"
  SUFFIX="$(scripts/asset-suffix.sh "$APP")"

  if [ "$IDENTITY" != "-" ]; then
    # Notarize the app first (as a zip), staple it, then package the stapled app.
    TMPZIP="$(mktemp -d /tmp/drift-notarize.XXXXXX)/Drift.zip"
    ditto -c -k --keepParent "$APP" "$TMPZIP"
    scripts/notarize.sh "$TMPZIP" "$APP"
    rm -rf "$(dirname "$TMPZIP")"
  fi

  scripts/package.sh "$APP"

  if [ "$IDENTITY" != "-" ]; then
    scripts/notarize.sh "build/dist/Drift$SUFFIX.dmg"
    # Re-zip the stapled app so the zip download carries the ticket too.
    ditto -c -k --keepParent "$APP" "build/dist/Drift$SUFFIX.zip"
    # On its own line so set -e fails the release when Gatekeeper rejects the app.
    spctl --assess --type execute --verbose=2 "$APP"
    echo "Gatekeeper accepts $APP"
  else
    echo "Ad-hoc build: not notarized. Set DRIFT_SIGN_IDENTITY and notary credentials for a distributable build." >&2
  fi
done
(cd build/dist && shasum -a 256 Drift*.zip Drift*.dmg > SHA256SUMS.txt)
echo "Release artifacts in build/dist:"
ls -la build/dist
