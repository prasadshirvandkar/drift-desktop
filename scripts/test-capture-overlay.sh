#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-capture-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name DriftCEF \
  Tests/BrowserManagerSupport/DriftCEF.swift -o "$TEST_DIR/libDriftCEF.dylib" \
  -emit-module-path "$TEST_DIR/DriftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lDriftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Packages/DriftCore/Sources/DriftCore/*.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Sources/Drift/Perf/Perf.swift \
  Sources/Drift/App/KeyBindings.swift Sources/Drift/Services/KeyboardLayoutCharacters.swift \
  Sources/Drift/Services/Persistence.swift Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/PageScript.swift \
  Sources/Drift/UI/Windows/CaptureOverlay.swift Sources/Drift/UI/Windows/MainWindowController+Capture.swift \
  Sources/Drift/UI/Windows/LittleWindowController+Capture.swift \
  Tests/CaptureOverlaySupport/AppServices.swift Tests/CaptureOverlayTests.swift -o "$TEST_DIR/capture-tests"
DRIFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/capture-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/capture-tests" "$DRIFT_TEST_KEEP/"
