#!/bin/bash
# KeyBindingRegistry's command list: built-in actions, live folder plugin commands and the user's
# shortcuts, on a keybindings.json of its own (DRIFT_DATA_DIR). No window or CEF.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-key-bindings.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/*.swift Packages/DriftCore/Sources/DriftCore/Perf/*.swift Sources/Drift/Perf/Perf.swift \
  Sources/Drift/App/KeyBindings.swift Sources/Drift/Services/KeyboardLayoutCharacters.swift \
  Sources/Drift/Services/Persistence.swift Sources/Drift/Services/DriftLog.swift \
  Tests/KeyBindingsTests.swift -o "$TEST_DIR/key-binding-tests"
mkdir -p "$TEST_DIR/data"
DRIFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/key-binding-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/key-binding-tests" "$DRIFT_TEST_KEEP/"
