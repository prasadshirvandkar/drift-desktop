#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-extension-state.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} Sources/Drift/Services/Import/ExtensionImporter.swift \
  Packages/DriftCore/Sources/DriftCore/ExtensionIcons.swift \
  Tests/ExtensionStateTests.swift -o "$TEST_DIR/extension-state-tests"
"$TEST_DIR/extension-state-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/extension-state-tests" "$DRIFT_TEST_KEEP/"
