#!/bin/bash
# GitHub Actions, first job of .github/workflows/engine.yml: Chromium's source tarball (no git
# checkout: a free runner hasn't the disk for one), Drift's patches and the toolchains that
# `gclient runhooks` would download, then `gn gen`. Everything lands in $CR (the same path in every
# job, so the build folder carries over).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CR="${CR:-$HOME/cr}"
# chromium/VERSION is the Chrome stable release to build (.github/workflows/engine-watch.yml bumps it).
VERSION="${CHROMIUM_VERSION:-$(tr -d '[:space:]' < "$ROOT/chromium/VERSION")}"

mkdir -p "$CR"
cd "$CR"
if [ ! -d src ]; then
  echo "::group::Chromium $VERSION source tarball"
  curl --fail --location --retry 3 --silent --show-error \
    "https://commondatastorage.googleapis.com/chromium-browser-official/chromium-${VERSION}-lite.tar.xz" | tar -xJf -
  mv "chromium-${VERSION}" src
  echo "::endgroup::"
fi
cd src

ln -sfn "$ROOT/chromium" drift
python3 "$ROOT/chromium/engine/generate_stubs.py" "$ROOT/Sources/DriftEngineChromium/include/DriftCEF.h" \
  "$ROOT/chromium/engine/gen" "$ROOT"/chromium/browser/*.mm

echo "::group::Drift's patches"
for p in "$ROOT"/chromium/patches/*.patch; do
  echo "$(basename "$p")"
  git apply -p1 --whitespace=nowarn "$p"
done
echo "::endgroup::"

echo "::group::Toolchains"
python3 tools/clang/scripts/update.py
python3 tools/clang/scripts/update.py --package=objdump   # llvm-otool/llvm-nm for the linker driver
python3 tools/rust/update_rust.py
# The host tools gclient would fetch from CIPD (Python, ninja, tsgo...), as DEPS pins them.
curl --fail --location --retry 3 --silent --show-error -o "$CR/cipd" \
  "https://chrome-infra-packages.appspot.com/client?platform=mac-arm64&version=latest"
chmod +x "$CR/cipd"
python3 "$ROOT/scripts/ci-engine/cipd_ensure.py" . > "$CR/ensure.txt"
cat "$CR/ensure.txt"
"$CR/cipd" ensure -root . -ensure-file "$CR/ensure.txt"
# Node: the path Chromium's build runs it from (third_party/node/node.py).
# The exact version Chromium pins (its build checks), from nodejs.org.
NODE_VERSION="$(sed -n 's/^NODE_VERSION="\(.*\)"$/\1/p' third_party/node/update_node_binaries)"
rm -rf third_party/node/mac_arm64/node-darwin-arm64
mkdir -p third_party/node/mac_arm64/node-darwin-arm64
curl --fail --location --retry 3 --silent --show-error \
  "https://nodejs.org/dist/${NODE_VERSION}/node-${NODE_VERSION}-darwin-arm64.tar.gz" |
  tar -xzf - -C third_party/node/mac_arm64/node-darwin-arm64 --strip-components 1
third_party/node/mac_arm64/node-darwin-arm64/bin/node --version
# DevTools bundles with esbuild, which the tarball leaves out (a CIPD package).
ESB_VERSION="$(esbuild --version)"
npm install --prefix "$CR/esbuild-node" --no-save --package-lock=false --no-bin-links --ignore-scripts \
  --omit=optional --no-audit --no-fund "esbuild@$ESB_VERSION"
rm -rf third_party/devtools-frontend/src/node_modules/esbuild
mkdir -p third_party/devtools-frontend/src/node_modules
cp -R "$CR/esbuild-node/node_modules/esbuild" third_party/devtools-frontend/src/node_modules/esbuild
# DevTools' build sets ESBUILD_BINARY_PATH to its own third_party/esbuild/esbuild, which in the
# tarball is the Linux binary: Homebrew's, the same version as the package above.
mkdir -p third_party/devtools-frontend/src/third_party/esbuild
cp -f "$(command -v esbuild)" third_party/devtools-frontend/src/third_party/esbuild/esbuild
mkdir -p out/Drift
# Xcode's clang for gn itself: Chromium's finds the macOS SDK only inside Chromium's own build.
CC=clang CXX=clang++ AR=ar python3 tools/gn/bootstrap/bootstrap.py -o out/Drift/gn --skip-generate-buildfiles
# Widevine's in-build signing (enable_cdm_host_verification) runs Google's own
# signature_generator.py, which isn't public. Without Google's certificate it would sign nothing
# anyway (ignore_missing_widevine_signing_cert): this writes the empty placeholder, which
# scripts/build-drift-chromium.sh replaces with castLabs' VMP signature.
SIGGEN=third_party/widevine/scripts/signature_generator.py
if [ ! -f "$SIGGEN" ]; then
  mkdir -p "$(dirname "$SIGGEN")"
  cat > "$SIGGEN" <<'PY'
#!/usr/bin/env python3
"""Drift's stand-in for Google's Widevine signature_generator.py: an empty placeholder signature."""
import argparse
p = argparse.ArgumentParser()
p.add_argument("--input_file")
p.add_argument("--output_file", required=True)
p.add_argument("--flags")
p.add_argument("--ignore_missing_cert", action="store_true")
a, _ = p.parse_known_args()
open(a.output_file, "wb").close()
PY
fi
echo "::endgroup::"

{ cat "$ROOT/chromium/args.gn"; echo 'target_cpu = "arm64"'; } > out/Drift/args.gn
# Dawn generates sources with Go from a CIPD package we skip; use Homebrew's.
GO_DIR=third_party/dawn/tools/golang/mac-arm64/bin
if [ ! -x "$GO_DIR/go" ]; then mkdir -p "$GO_DIR"; ln -sf "$(command -v go)" "$GO_DIR/go"; fi
out/Drift/gn gen out/Drift
echo "Prepared Chromium $VERSION in $CR/src"
df -h "$CR"
