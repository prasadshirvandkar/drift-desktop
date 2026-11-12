#!/bin/bash
# The production store, AppComposition and importers on a manual clock; no CEF or AppKit windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-store-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/*.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Sources/Drift/Perf/Perf.swift \
  Sources/Drift/Services/Import/*.swift \
  Sources/Drift/Services/SidebarStore.swift Sources/Drift/Services/SidebarIntegrity.swift Sources/Drift/Services/Persistence.swift \
  Sources/Drift/Services/SettingsSyncService.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Drift/Services/FaviconCache.swift Sources/Drift/Services/SafeStorage.swift \
  Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/Scheduler.swift \
  Sources/Drift/App/AppComposition.swift Sources/Drift/App/FeatureFlags.swift \
  Tests/Support/ManualScheduler.swift Tests/StoreTests.swift -o "$TEST_DIR/store-tests"
"$TEST_DIR/store-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/store-tests" "$DRIFT_TEST_KEEP/"
