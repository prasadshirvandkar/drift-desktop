#!/bin/bash
# Fills <app>/Contents/Resources/extensions with Drift's built-in extensions (BundledExtensions):
# uBlock Origin Lite, SponsorBlock and Return YouTube Dislike, from their own GitHub releases at the
# versions pinned below (checked against the SHA-256 recorded here), plus Clean Links from
# resources/extensions. Downloads are cached in build/extensions-cache, so only the first build after
# a version bump needs the network. To update one: change its version, URL and hash, then rebuild.
# All three are GPL-3.0; their notices are in resources/licenses/bundled-extensions.txt.
set -euo pipefail
APP="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE="$ROOT/build/extensions-cache"
DEST="$APP/Contents/Resources/extensions"
mkdir -p "$CACHE" "$DEST"

fetch() { # folder url sha256
  local folder="$1" url="$2" sha="$3" zip="$CACHE/$1-${3:0:12}.zip"
  if [ ! -f "$zip" ] || [ "$(shasum -a 256 "$zip" | cut -d' ' -f1)" != "$sha" ]; then
    curl -fsSL "$url" -o "$zip.part"
    [ "$(shasum -a 256 "$zip.part" | cut -d' ' -f1)" = "$sha" ] || { echo "bundled-extensions: $folder download doesn't match its pinned hash" >&2; rm -f "$zip.part"; exit 1; }
    mv "$zip.part" "$zip"
  fi
  rm -rf "$DEST/$folder"
  mkdir -p "$DEST/$folder"
  unzip -qo "$zip" -d "$DEST/$folder"
  [ -f "$DEST/$folder/manifest.json" ] || { echo "bundled-extensions: $folder has no manifest.json at its top" >&2; exit 1; }
}

fetch ublock-origin-lite \
  https://github.com/uBlockOrigin/uBOL-home/releases/download/2026.1204.2038/uBOLite_2026.1204.2038.chromium.zip \
  d50802f5ebbcd4b3a7d346f1e062e000db2bcf0557d9a314594383419d6038d4
# Only uBOL's default lists: Chromium indexes every list at each launch (scripts/trim-ublock.py).
python3 -I "$ROOT/scripts/trim-ublock.py" "$DEST/ublock-origin-lite"
fetch sponsorblock \
  https://github.com/ajayyy/SponsorBlock/releases/download/6.1.7/ChromeExtension.zip \
  7c8e3dc8b5e560b480ae8efdf28f4f1101fce0cc32434562a336a89e4962eda3
fetch return-youtube-dislike \
  https://github.com/Anarios/return-youtube-dislike/releases/download/v4.1.7/return-youtube-dislike-chrome-4.1.7.zip \
  c63456be2c4c543b8ba85189aca95aeeedb56ef32326ec2eaf483374022d86db

rm -rf "$DEST/clean-links"
cp -R "$ROOT/resources/extensions/clean-links" "$DEST/clean-links"
