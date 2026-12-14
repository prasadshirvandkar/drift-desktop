#!/bin/bash
# GitHub Actions, first job of .github/workflows/engine.yml: Chromium's source tarball (no git
# checkout: a free runner hasn't the disk for one), Drift's patches and the toolchains that
# `gclient runhooks` would download, then `gn gen`. Everything lands in $CR (the same path in every
# job, so the build folder carries over).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CR="${CR:-$HOME/cr}"
eval "$(grep -E '^ENGINE_VERSION=' "$ROOT/scripts/fetch-engine.sh")"
VERSION="${CHROMIUM_VERSION:-$ENGINE_VERSION}"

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
python3 tools/rust/update_rust.py
# Chromium's own Python (.gn's script_executable), a CIPD package the tarball leaves out.
mkdir -p third_party/cpython3/host/bin
ln -sfn "$(command -v python3)" third_party/cpython3/host/bin/python3
# Node: the path Chromium's build runs it from (third_party/node/node.py).
mkdir -p third_party/node/mac_arm64/node-darwin-arm64/bin
ln -sfn "$(command -v node)" third_party/node/mac_arm64/node-darwin-arm64/bin/node
# DevTools bundles with esbuild, which the tarball leaves out (a CIPD package).
ESB_VERSION="$(esbuild --version)"
npm install --prefix "$CR/esbuild-node" --no-save --package-lock=false --no-bin-links --ignore-scripts \
  --omit=optional --no-audit --no-fund "esbuild@$ESB_VERSION"
rm -rf third_party/devtools-frontend/src/node_modules/esbuild
mkdir -p third_party/devtools-frontend/src/node_modules
cp -R "$CR/esbuild-node/node_modules/esbuild" third_party/devtools-frontend/src/node_modules/esbuild
mkdir -p out/Drift
# Xcode's clang for gn itself: Chromium's finds the macOS SDK only inside Chromium's own build.
CC=clang CXX=clang++ AR=ar python3 tools/gn/bootstrap/bootstrap.py -o out/Drift/gn --skip-generate-buildfiles
echo "::endgroup::"

{ cat "$ROOT/chromium/args.gn"; echo 'target_cpu = "arm64"'; } > out/Drift/args.gn
out/Drift/gn gen out/Drift
echo "Prepared Chromium $VERSION in $CR/src"
df -h "$CR"
