#!/bin/bash
# Compile the real manager against a deterministic bridge; no Chromium or profile I/O.
set -euo pipefail
cd "$(dirname "$0")/.."
MANAGER_SOURCE="${1:-Sources/Drift/Services/BrowserManager.swift}"
TEST_DIR="$(mktemp -d /tmp/drift-lifecycle-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name DriftCEF \
  Tests/BrowserManagerSupport/DriftCEF.swift -o "$TEST_DIR/libDriftCEF.dylib" \
  -emit-module-path "$TEST_DIR/DriftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lDriftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  "$MANAGER_SOURCE" Sources/Drift/Services/NowPlaying.swift Sources/Drift/Services/PageScript.swift Sources/Drift/Services/Scheduler.swift Sources/Drift/Services/DevToolsToggle.swift Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/PageProbe.swift Sources/Drift/Services/Persistence.swift \
  Sources/Drift/Perf/Perf.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Packages/DriftCore/Sources/DriftCore/ExtensionPageRetry.swift Packages/DriftCore/Sources/DriftCore/PermissionPrompt.swift Packages/DriftCore/Sources/DriftCore/TabSleepPolicy.swift Tests/Support/ManualScheduler.swift Tests/BrowserManagerSupport/AppServices.swift \
  Tests/BrowserManagerLifecycleTests.swift -o "$TEST_DIR/lifecycle-tests"
"$TEST_DIR/lifecycle-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/lifecycle-tests" "$DRIFT_TEST_KEEP/"
