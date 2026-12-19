#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp/}drift-dialog-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/*.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift \
  Sources/Drift/UI/Colors.swift Sources/Drift/UI/BrandMark.swift Sources/Drift/UI/PanelFade.swift \
  Sources/Drift/UI/Windows/DialogComponents.swift Sources/Drift/UI/Windows/AppDialog.swift \
  Tests/DialogTests.swift -o "$TEST_DIR/dialog-tests"
"$TEST_DIR/dialog-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/dialog-tests" "$DRIFT_TEST_KEEP/"
