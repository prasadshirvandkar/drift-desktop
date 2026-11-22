#!/bin/bash
# Publishes the engine built by scripts/build-chromium.sh (out/Drift/Drift.app, or out/Drift-<arch>)
# as a GitHub release asset, where scripts/fetch-engine.sh (and CI) download it from, and records
# its SHA-256 in fetch-engine.sh. The release is a pre-release so releases/latest keeps pointing at
# the newest Drift.
#   scripts/publish-engine.sh                     this Mac's CPU
#   DRIFT_ARCH=x86_64 scripts/publish-engine.sh   the Intel build, into the same release
set -euo pipefail
cd "$(dirname "$0")/.."

CHROMIUM_DIR="${CHROMIUM_DIR:-$HOME/chromium.noindex}"
eval "$(grep -E '^(ENGINE_VERSION|ENGINE_RELEASE)=' scripts/fetch-engine.sh)"
# The repository fetch-engine.sh downloads from, never gh's guess (this checkout has an upstream remote).
REPO="${ENGINE_REPO:-prasadshirvandkar/drift-desktop}"
ARCH="${DRIFT_ARCH:-$(uname -m)}"
if [ "$ARCH" = "$(uname -m)" ]; then OUT=out/Drift; else OUT="out/Drift-$ARCH"; fi
ENGINE_APP="$CHROMIUM_DIR/src/$OUT/Drift.app"
[ -d "$ENGINE_APP" ] || { echo "No engine at $ENGINE_APP; run scripts/build-chromium.sh" >&2; exit 1; }
built="$(sed -n 's/^MAJOR=//p;s/^MINOR=//p;s/^BUILD=//p;s/^PATCH=//p' "$CHROMIUM_DIR/src/chrome/VERSION" | paste -sd. -)"
[ "$built" = "$ENGINE_VERSION" ] || { echo "The checkout is Chromium $built; fetch-engine.sh pins $ENGINE_VERSION" >&2; exit 1; }

STAGE="$(mktemp -d)"
ASSET="$STAGE/drift-engine-${ARCH}.tar.gz"
tar -C "$(dirname "$ENGINE_APP")" -czf "$ASSET" Drift.app
SHA="$(shasum -a 256 "$ASSET" | awk '{print $1}')"
NOTES="Chromium ${ENGINE_VERSION} with Drift's patches (chromium/patches), one asset per CPU (arm64, x86_64), built by scripts/build-chromium.sh. Downloaded by scripts/fetch-engine.sh; not a Drift release."
if gh release view "$ENGINE_RELEASE" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$ENGINE_RELEASE" --repo "$REPO" "$ASSET" --clobber
else
  gh release create "$ENGINE_RELEASE" "$ASSET" --repo "$REPO" --target chromium-engine --prerelease --latest=false --title "Drift engine ${ENGINE_VERSION}" --notes "$NOTES"
fi
sed -i '' "s/^ENGINE_SHA256_${ARCH}=.*/ENGINE_SHA256_${ARCH}=\"$SHA\"/" scripts/fetch-engine.sh
rm -rf "$STAGE"
echo "Published $ENGINE_RELEASE ($ARCH, $SHA); commit scripts/fetch-engine.sh"
