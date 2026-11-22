#!/bin/bash
# Downloads the pinned Drift engine (Chromium with Drift's patches, docs/chromium-engine.md) into
# vendor/engine-<arch>/Drift.app, where scripts/build.sh takes it from when there's no Chromium
# checkout. CI and anyone without the checkout build Drift this way. Safe to re-run; skips what is
# already there.
#
# The engine is built on a Mac (scripts/build-chromium.sh) and published as a GitHub release asset
# by scripts/publish-engine.sh, which also records its SHA-256 here.
#   DRIFT_ARCH      arm64 or x86_64 (default this Mac's)
#   ENGINE_URL      another copy of the same archive
set -euo pipefail
cd "$(dirname "$0")/.."

ENGINE_VERSION="${ENGINE_VERSION:-158.0.8127.37}"
# Bump the suffix (drift2, …) when the engine changes but Chromium's version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-drift1}"
ARCH="${DRIFT_ARCH:-$(uname -m)}"
case "$ARCH" in arm64|x86_64) ;; *) echo "DRIFT_ARCH must be arm64 or x86_64, not $ARCH" >&2; exit 1 ;; esac
# scripts/publish-engine.sh fills these in.
ENGINE_SHA256_arm64=""
ENGINE_SHA256_x86_64=""
ASSET="drift-engine-${ARCH}.tar.gz"
ENGINE_ASSET_BASE="${ENGINE_ASSET_BASE:-https://github.com/prasadshirvandkar/drift-desktop/releases/download}"
URL="${ENGINE_URL:-${ENGINE_ASSET_BASE}/${ENGINE_RELEASE}/${ASSET}}"
DIR="vendor/engine-$ARCH"

if [ -d "$DIR/Drift.app" ] && [ "$(cat "$DIR/.drift-source" 2>/dev/null)" = "$URL" ]; then
  echo "$DIR/Drift.app is $ENGINE_RELEASE"
  exit 0
fi
want_var="ENGINE_SHA256_$ARCH"
want="${!want_var}"
[ -n "$want" ] || [ -n "${ENGINE_URL:-}" ] || { echo "No $ARCH engine published for $ENGINE_RELEASE yet (scripts/publish-engine.sh)" >&2; exit 1; }

echo "Downloading $ASSET from $ENGINE_RELEASE..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
curl --fail --location --retry 2 --connect-timeout 15 --silent --show-error \
  --output "$DIR-download/$ASSET" "$URL"
if [ -n "$want" ]; then
  have="$(shasum -a 256 "$DIR-download/$ASSET" | awk '{print $1}')"
  [ "$have" = "$want" ] || { echo "$ASSET: SHA-256 $have, expected $want" >&2; rm -rf "$DIR-download"; exit 1; }
fi
tar -xzf "$DIR-download/$ASSET" -C "$DIR-download"
rm -rf "$DIR"
mkdir -p "$DIR"
mv "$DIR-download/Drift.app" "$DIR/Drift.app"
rm -rf "$DIR-download"
echo "$URL" > "$DIR/.drift-source"
echo "Fetched $DIR/Drift.app"
