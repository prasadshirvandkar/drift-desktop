#!/bin/bash
# Full distributable build: build, sign, notarize, package and notarize the DMG, once per CPU.
#   DRIFT_VERSION=0.1.0 DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/release.sh
# Every release ships Apple silicon (Drift.dmg, Drift.zip) and Intel (Drift-Intel.dmg,
# Drift-Intel.zip). DRIFT_ARCHS="arm64" (or "x86_64") builds one; the Release workflow runs one
# per job and merges them. (Drift has no updater since 24b8c61: no appcast.)
# DRIFT_ENGINE=chromium releases Drift on Chromium's own engine (docs/chromium-engine.md,
# scripts/build-drift-chromium.sh), from the engine built in ~/chromium.noindex: out/Drift for
# this Mac's CPU, out/Drift-<arch> for the other.
# Without DRIFT_SIGN_IDENTITY it still produces an ad-hoc build and packages, so
# the pipeline can be exercised before certificates exist.
set -euo pipefail
cd "$(dirname "$0")/.."
export DRIFT_VERSION="${DRIFT_VERSION:-0.1.0}"
# One build number for both CPUs.
export DRIFT_BUILD="${DRIFT_BUILD:-$(date +%Y%m%d%H%M)}"
IDENTITY="${DRIFT_SIGN_IDENTITY:--}"
ARCHS="${DRIFT_ARCHS:-arm64 x86_64}"

# A release ships the newest stable CEF: Chromium fixes security bugs only in its newest
# version. DRIFT_ALLOW_OLD_CEF=1 ships the pinned one anyway (an urgent fix while the new CEF
# is still building); say so in the release notes.
if [ "${DRIFT_ENGINE:-}" != chromium ] && [ "${DRIFT_ALLOW_OLD_CEF:-}" != 1 ]; then
  scripts/check-cef-update.sh --check ||
    { echo "Release stopped: CEF is behind (DRIFT_ALLOW_OLD_CEF=1 to ship it anyway)" >&2; exit 1; }
fi

rm -rf build/dist
for ARCH in $ARCHS; do
  if [ "${DRIFT_ENGINE:-}" = chromium ]; then
    APP="build/release-chromium/$ARCH/Drift.app"
    DRIFT_ARCH="$ARCH" DRIFT_CHROMIUM_APP="$PWD/$APP" scripts/build-drift-chromium.sh
  else
    DRIFT_ARCH="$ARCH" scripts/build.sh release
    # build.sh's rule: the host CPU builds build/Drift.app, the other one build/<arch>/Drift.app.
    if [ "$ARCH" = "$(uname -m)" ]; then APP="build/Drift.app"; else APP="build/$ARCH/Drift.app"; fi
  fi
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
