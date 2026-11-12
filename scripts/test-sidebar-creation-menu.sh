#!/bin/bash
# The sidebar + menu (Arc's ArcMenu from the + button): rows, keys, clicks, the open/close animation
# and the + turning into an ×.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-creation-menu-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Drift/UI/Sidebar/SidebarCreationMenu.swift \
  Tests/SidebarCreationMenuTests.swift \
  -o "$TEST_DIR/creation-menu-tests"
"$TEST_DIR/creation-menu-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/creation-menu-tests" "$DRIFT_TEST_KEEP/"
