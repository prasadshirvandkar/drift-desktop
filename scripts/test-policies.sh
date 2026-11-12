#!/bin/bash
# Decisions pulled out of the window controllers (extension clicks, DevTools toggle, feature flags).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-policy-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Drift/UI/Windows/ExtensionLaunch.swift Sources/Drift/Services/DevToolsToggle.swift Sources/Drift/App/FeatureFlags.swift \
  Sources/Drift/App/AppDelegate+Handoff.swift Sources/Drift/Services/Scheduler.swift \
  Tests/PolicyTests.swift -o "$TEST_DIR/policy-tests"
"$TEST_DIR/policy-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/policy-tests" "$DRIFT_TEST_KEEP/"
