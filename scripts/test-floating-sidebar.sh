#!/bin/bash
# Production sidebar lifecycle and shared hit geometry; no CEF/profile/input events.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-sidebar-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} Packages/DriftCore/Sources/DriftCore/FloatingSidebarGeometry.swift \
  Sources/Drift/UI/Windows/FloatingSidebar.swift Packages/DriftCore/Sources/DriftCore/SidebarBackdrop.swift \
  Tests/FloatingSidebarTests.swift \
  -o "$TEST_DIR/sidebar-tests"
"$TEST_DIR/sidebar-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/sidebar-tests" "$DRIFT_TEST_KEEP/"
