#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-popup-candidate.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} Sources/Drift/UI/Windows/ExtensionPopupCandidate.swift \
  Tests/ExtensionPopupCandidateTests.swift -o "$TEST_DIR/candidate-tests"
"$TEST_DIR/candidate-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/candidate-tests" "$DRIFT_TEST_KEEP/"
