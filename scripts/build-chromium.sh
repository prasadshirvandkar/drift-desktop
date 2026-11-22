#!/bin/bash
# Builds Drift's Chromium engine (docs/chromium-engine.md) in the checkout fetch-chromium.sh made:
# links this repo's chromium/ folder in as //drift, applies chromium/patches/ (a git am series),
# and builds with the arguments below. Re-running only rebuilds what changed.
#
#   CHROMIUM_DIR   the checkout (default ~/chromium.noindex)
#   TARGET         what to build (default: //drift's targets once they exist, stock chrome before)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
CHROMIUM_DIR="${CHROMIUM_DIR:-$HOME/chromium.noindex}"
DEPOT_TOOLS="${DEPOT_TOOLS:-$HOME/depot_tools}"
export PATH="$DEPOT_TOOLS:$PATH"
export DEPOT_TOOLS_UPDATE=0
SRC="$CHROMIUM_DIR/src"
[ -d "$SRC" ] || { echo "No checkout in $CHROMIUM_DIR: run scripts/fetch-chromium.sh first." >&2; exit 1; }
cd "$SRC"

ln -sfn "$ROOT/chromium" drift
# DriftCEF.h's methods the engine doesn't implement yet get logging stubs (docs/chromium-engine.md).
python3 "$ROOT/chromium/engine/generate_stubs.py" "$ROOT/Sources/DriftEngineChromium/include/DriftCEF.h" "$ROOT/chromium/engine/gen" \
  "$ROOT"/chromium/browser/*.mm

# Patches go on a branch of their own over the release tag, so a re-run starts from the tag again.
if compgen -G "$ROOT/chromium/patches/*.patch" > /dev/null; then
  git checkout -q -B drift-patches HEAD
  git reset -q --hard "tags/${CHROMIUM_VERSION:-158.0.8127.37}"
  git -c user.name=Drift -c user.email=drift@localhost am -q --3way "$ROOT"/chromium/patches/*.patch
fi

OUT="out/Drift"
mkdir -p "$OUT"
cat > "$OUT/args.gn" <<ARGS
is_official_build = true
is_debug = false
proprietary_codecs = true
ffmpeg_branding = "Chrome"
enable_nacl = false
symbol_level = 1
chrome_pgo_phase = 0
# No strip or dSYM steps: the link of libEGL.dylib failed in them (Xcode 27); a test build needs neither.
enable_stripping = false
enable_dsyms = false
# Chromium's own builds apply testing/variations/fieldtrial_testing_config.json, Chrome's experiments
# under test, at every launch (Chrome's branded builds never do): Drift runs Chromium's defaults.
disable_fieldtrial_testing_config = true
target_cpu = "$([ "$(uname -m)" = arm64 ] && echo arm64 || echo x64)"
ARGS
gn gen "$OUT"
if [ -z "${TARGET:-}" ]; then
  TARGET=$([ -f "$ROOT/chromium/BUILD.gn" ] && echo "//drift" || echo "chrome")
fi
autoninja -C "$OUT" "$TARGET"
