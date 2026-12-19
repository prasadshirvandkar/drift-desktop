#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-popup-window.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name DriftCEF \
  Tests/BrowserManagerSupport/DriftCEF.swift -o "$TEST_DIR/libDriftCEF.dylib" \
  -emit-module-path "$TEST_DIR/DriftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lDriftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Packages/DriftCore/Sources/DriftCore/ExtensionPopupDrag.swift \
  Sources/Drift/UI/Windows/ExtensionPopupWindow.swift Tests/ExtensionPopupWindowTests.swift \
  -o "$TEST_DIR/popup-window-tests"
"$TEST_DIR/popup-window-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/popup-window-tests" "$DRIFT_TEST_KEEP/"
