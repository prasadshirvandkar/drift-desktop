#!/bin/bash
# The click catcher behind a Peek (PeekDimPanel) and the focus rule for page windows hung on Drift windows (ChromiumChildFocus).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-peek-panel.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/PeekLayout.swift Sources/Drift/UI/Windows/PeekDimPanel.swift \
  Sources/Drift/UI/Windows/ChromiumChildFocus.swift Tests/PeekDimPanelTests.swift \
  -o "$TEST_DIR/peek-panel-tests"
"$TEST_DIR/peek-panel-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/peek-panel-tests" "$DRIFT_TEST_KEEP/"
