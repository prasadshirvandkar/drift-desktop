#!/bin/bash
# Downloads the pinned Drift engine (Chromium with Drift's patches, docs/chromium-engine.md) into
# vendor/engine-arm64/Drift.app, where scripts/build.sh takes it from when there's no Chromium
# checkout. CI and anyone without the checkout build Drift this way. Safe to re-run; skips what is
# already there.
#
# The engine is built on a Mac (scripts/build-chromium.sh) and published as a GitHub release asset
# by scripts/publish-engine.sh, which also records its SHA-256 here.
#   ENGINE_URL      another copy of the same archive
set -euo pipefail
cd "$(dirname "$0")/.."

ENGINE_VERSION="${ENGINE_VERSION:-160.0.8195.45}"
# Bump the suffix (drift2, …) when the engine changes but Chromium's version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-drift10}"
# Apple silicon only.
ARCH=arm64
# scripts/publish-engine.sh fills these in.
ENGINE_SHA256_arm64="dc4cfb487387c047e67d2f708d5a9ab721a2607c76c7bbc813313c63002665bc"
ASSET="drift-engine-${ARCH}.tar.gz"
ENGINE_ASSET_BASE="${ENGINE_ASSET_BASE:-https://github.com/prasadshirvandkar/drift-desktop/releases/download}"
URL="${ENGINE_URL:-${ENGINE_ASSET_BASE}/${ENGINE_RELEASE}/${ASSET}}"
DIR="vendor/engine-$ARCH"

if [ -d "$DIR/Drift.app" ] && [ "$(cat "$DIR/.drift-source" 2>/dev/null)" = "$URL" ]; then
  echo "$DIR/Drift.app is $ENGINE_RELEASE"
  exit 0
fi
want="$ENGINE_SHA256_arm64"
[ -n "$want" ] || [ -n "${ENGINE_URL:-}" ] || { echo "No $ARCH engine published for $ENGINE_RELEASE yet (scripts/publish-engine.sh)" >&2; exit 1; }

echo "Downloading $ASSET from $ENGINE_RELEASE..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
# The repository is private: gh downloads with its login (GH_TOKEN in CI), plain curl only works
# for a public copy or ENGINE_URL.
if [ -z "${ENGINE_URL:-}" ] && command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  gh release download "$ENGINE_RELEASE" --repo "${ENGINE_REPO:-prasadshirvandkar/drift-desktop}" \
    --pattern "$ASSET" --dir "$DIR-download" --clobber
else
  curl --fail --location --retry 2 --connect-timeout 15 --silent --show-error \
    --output "$DIR-download/$ASSET" "$URL"
fi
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
