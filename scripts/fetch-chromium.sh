#!/bin/bash
# Checks out Chromium at the Chrome stable release Drift's own engine builds on (docs/chromium-engine.md),
# without history: about 60 GB. Re-running moves an existing checkout to CHROMIUM_VERSION and syncs.
#
#   CHROMIUM_VERSION   the Chrome release tag (default below: Chrome stable for Mac, 14 Nov 2026)
#   CHROMIUM_DIR       where the checkout goes (default ~/chromium.noindex; .noindex keeps Spotlight out)
#   DEPOT_TOOLS        depot_tools (default ~/depot_tools, cloned when missing)
set -euo pipefail
CHROMIUM_VERSION="${CHROMIUM_VERSION:-158.0.8127.37}"
CHROMIUM_DIR="${CHROMIUM_DIR:-$HOME/chromium.noindex}"
DEPOT_TOOLS="${DEPOT_TOOLS:-$HOME/depot_tools}"

if [ ! -d "$DEPOT_TOOLS" ]; then
  git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT_TOOLS"
fi
export PATH="$DEPOT_TOOLS:$PATH"
# A fresh depot_tools sets up its own Python and CIPD tools once; after that, no self-updates.
[ -f "$DEPOT_TOOLS/python3_bin_reldir.txt" ] || "$DEPOT_TOOLS/ensure_bootstrap"
export DEPOT_TOOLS_UPDATE=0

free_gb=$(df -g "$(dirname "$CHROMIUM_DIR")" | awk 'NR==2 {print $4}')
if [ ! -d "$CHROMIUM_DIR/src" ] && [ "$free_gb" -lt 150 ]; then
  echo "Only ${free_gb} GB free: the checkout and a build need about 150 GB." >&2
  exit 1
fi

mkdir -p "$CHROMIUM_DIR"
cd "$CHROMIUM_DIR"
if [ ! -d src ]; then
  echo "Fetching Chromium (no history) into $CHROMIUM_DIR"
  fetch --nohooks --no-history chromium
fi
cd src
echo "Checking out $CHROMIUM_VERSION"
git fetch --depth 1 origin "refs/tags/$CHROMIUM_VERSION:refs/tags/$CHROMIUM_VERSION"
git checkout -f "tags/$CHROMIUM_VERSION"
gclient sync -D --force --reset --with_branch_heads --no-history --jobs 16
gclient runhooks
echo "Chromium $CHROMIUM_VERSION is in $CHROMIUM_DIR/src"
