#!/bin/bash
# The performance recorder (#91) on a real main run loop: stalls, hang files with a stack, the
# session marker, ownership and the recording switch. Its files go to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-perf-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/Perf/*.swift Sources/Drift/Perf/Perf.swift Sources/Drift/Perf/MainLoopObserver.swift \
  Sources/Drift/Perf/PerfSamplers.swift Sources/Drift/Perf/PerfFiles.swift Sources/Drift/Perf/PerfRecorder.swift \
  Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/Persistence.swift \
  Tests/PerfTests.swift -o "$TEST_DIR/perf-tests"
"$TEST_DIR/perf-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/perf-tests" "$DRIFT_TEST_KEEP/"
