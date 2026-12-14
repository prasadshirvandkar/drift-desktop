#!/bin/bash
# GitHub Actions: builds the engine for as long as this job has left (GitHub stops a job at 6 h),
# keeping time to pack the build folder for the next job. Writes finished=true|false to
# $GITHUB_OUTPUT; a job that runs out of time is not a failure.
set -uo pipefail
CR="${CR:-$HOME/cr}"
START="${JOB_START:-$(date +%s)}"
# 6 h minus 75 min for setup, unpacking and packing.
BUDGET=$(( 360*60 - 75*60 - ( $(date +%s) - START ) ))
[ "$BUDGET" -gt 600 ] || { echo "finished=false" >> "$GITHUB_OUTPUT"; exit 0; }
cd "$CR/src"
# DevTools' esbuild package has no native binary of its own (scripts/ci-engine/prepare.sh).
export ESBUILD_BINARY_PATH="$(command -v esbuild)"
echo "Building for up to $((BUDGET / 60)) min"
timeout -k 5m -s TERM "${BUDGET}s" ninja -C out/Drift chrome
rc=$?
if [ "$rc" = 0 ]; then
  echo "finished=true" >> "$GITHUB_OUTPUT"
elif [ "$rc" = 124 ]; then
  echo "Out of time for this job; the next one carries on."
  echo "finished=false" >> "$GITHUB_OUTPUT"
else
  exit "$rc"
fi
