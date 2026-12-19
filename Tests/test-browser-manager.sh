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
  Packages/DriftCore/Sources/DriftCore/FaviconKey.swift Packages/DriftCore/Sources/DriftCore/PageCaptureReadiness.swift Packages/DriftCore/Sources/DriftCore/PinnedNavigation.swift Packages/DriftCore/Sources/DriftCore/SidebarMotion.swift Packages/DriftCore/Sources/DriftCore/Motion.swift Packages/DriftCore/Sources/DriftCore/FaviconStoreCheck.swift Packages/DriftCore/Sources/DriftCore/FavoriteSelectionTint.swift Sources/Drift/Services/FaviconCache.swift \
  "$MANAGER_SOURCE" Sources/Drift/Services/NowPlaying.swift Sources/Drift/Services/PageScript.swift Sources/Drift/Services/Scheduler.swift Sources/Drift/Services/DevToolsToggle.swift Sources/Drift/Services/DriftLog.swift Sources/Drift/Services/PageProbe.swift Sources/Drift/Services/Persistence.swift \
  Sources/Drift/Perf/Perf.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Packages/DriftCore/Sources/DriftCore/ExtensionPageRetry.swift Packages/DriftCore/Sources/DriftCore/PermissionPrompt.swift Packages/DriftCore/Sources/DriftCore/PermissionAsk.swift Sources/Drift/Services/CaptureAccess.swift Packages/DriftCore/Sources/DriftCore/TabSleepPolicy.swift Packages/DriftCore/Sources/DriftCore/ProtectedMedia.swift Packages/DriftCore/Sources/DriftCore/PageHistory.swift Sources/Drift/Services/PageHistoryStore.swift Sources/Drift/Services/WebKit/PageEngines.swift Tests/Support/ManualScheduler.swift Tests/BrowserManagerSupport/AppServices.swift \
  Packages/DriftCore/Sources/DriftCore/DialogActions.swift Packages/DriftCore/Sources/DriftCore/SiteAppearance.swift Packages/DriftCore/Sources/DriftCore/SiteKey.swift Packages/DriftCore/Sources/DriftCore/SiteColor.swift Packages/DriftCore/Sources/DriftCore/PictureInPictureLayout.swift Packages/DriftCore/Sources/DriftCore/PictureInPictureThrow.swift Packages/DriftCore/Sources/DriftCore/LinkSplitClick.swift Packages/DriftCore/Sources/DriftCore/KeyChord.swift Packages/DriftCore/Sources/DriftCore/BlockedPopups.swift Sources/Drift/Services/BrowserManager+BlockedPopups.swift Sources/Drift/Services/SparePage.swift Packages/DriftCore/Sources/DriftCore/TabFreezePolicy.swift Tests/BrowserManagerLifecycleTests.swift -o "$TEST_DIR/lifecycle-tests"
# A data folder of its own: PageEngines keeps protected-media.json there, not in the real Drift's.
DRIFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/lifecycle-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/lifecycle-tests" "$DRIFT_TEST_KEEP/"
