#!/bin/bash
# GitHub Actions: packs $CR (source, toolchains, build folder) for the next job, in parts under
# GitHub's artifact size limits. `unpack` reverses it.
set -euo pipefail
CR="${CR:-$HOME/cr}"
DIR="${1:-$RUNNER_TEMP/state}"
case "${2:-pack}" in
  pack)
    rm -rf "$DIR"; mkdir -p "$DIR"
    tar -C "$CR" -cf - . | zstd -T0 -6 | split -b 4000m - "$DIR/state.tar.zst."
    ls -la "$DIR"
    rm -rf "$CR"
    ;;
  unpack)
    mkdir -p "$CR"
    cat "$DIR"/state.tar.zst.* | zstd -d -T0 | tar -C "$CR" -xf -
    rm -rf "$DIR"
    df -h "$CR"
    ;;
esac
