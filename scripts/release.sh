#!/bin/bash
# Full distributable build: build, sign, notarize, package and notarize the DMG, once per CPU.
#   DRIFT_VERSION=0.1.0 DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/release.sh
# Every release ships Apple silicon (Drift.dmg, Drift.zip) and Intel (Drift-Intel.dmg,
# Drift-Intel.zip). DRIFT_ARCHS="arm64" (or "x86_64") builds one; the Release workflow runs one
# per job and merges them. (Drift has no updater since 24b8c61: no appcast.)
# Drift runs on Chromium's own engine (docs/chromium-engine.md): the one built in
# ~/chromium.noindex (out/Drift for this Mac's CPU, out/Drift-<arch> for the other), or without
# a checkout the published one (scripts/fetch-engine.sh).
# Without DRIFT_SIGN_IDENTITY it still produces an ad-hoc build and packages, so
# the pipeline can be exercised before certificates exist.
set -euo pipefail
cd "$(dirname "$0")/.."
export DRIFT_VERSION="${DRIFT_VERSION:-0.1.0}"
# One build number for both CPUs.
export DRIFT_BUILD="${DRIFT_BUILD:-$(date +%Y%m%d%H%M)}"
IDENTITY="${DRIFT_SIGN_IDENTITY:--}"
ARCHS="${DRIFT_ARCHS:-arm64 x86_64}"

rm -rf build/dist
for ARCH in $ARCHS; do
  DRIFT_ARCH="$ARCH" scripts/build.sh release
  # build.sh's rule: the host CPU builds build/Drift.app, the other one build/<arch>/Drift.app.
  if [ "$ARCH" = "$(uname -m)" ]; then APP="build/Drift.app"; else APP="build/$ARCH/Drift.app"; fi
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
