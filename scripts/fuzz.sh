#!/bin/bash
# Mutated copies of the importer fixtures through their parsers, under AddressSanitizer
# (Tests/FuzzTests.swift). DRIFT_FUZZ_ITERATIONS (default 20000) and DRIFT_FUZZ_SEED; a crash
# leaves its input in build/fuzz/crash-input.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-fuzz.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p build/fuzz
xcrun swiftc -swift-version 5 -parse-as-library -sanitize=address -g \
  Packages/DriftCore/Sources/DriftCore/*.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Sources/Drift/Perf/Perf.swift \
  Sources/Drift/Services/Import/*.swift \
  Sources/Drift/Services/SidebarStore.swift Sources/Drift/Services/SidebarIntegrity.swift Sources/Drift/Services/Persistence.swift \
  Sources/Drift/Services/GitHubLiveClient.swift Sources/Drift/Services/FaviconCache.swift \
  Sources/Drift/Services/SafeStorage.swift Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/Scheduler.swift \
  Tests/FuzzTests.swift -o "$TEST_DIR/fuzz"
DRIFT_FUZZ_OUT="$PWD/build/fuzz" "$TEST_DIR/fuzz"
