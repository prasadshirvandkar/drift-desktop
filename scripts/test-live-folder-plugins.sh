#!/bin/bash
# Live folder plugins: the real DriftPluginHost (JavaScriptCore, sandboxed) and the bundled GitHub,
# GitLab and Jira providers, driven through LiveFolderPluginProcess with made-up session responses.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-live-folder-plugins.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 Sources/DriftPluginHost/main.swift -framework JavaScriptCore -o "$TEST_DIR/DriftPluginHost"
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/LiveFolderPlugin.swift \
  Packages/DriftCore/Sources/DriftCore/LiveFolderPluginPackage.swift \
  Packages/DriftCore/Sources/DriftCore/LiveFolderPluginOutput.swift \
  Packages/DriftCore/Sources/DriftCore/LiveFolderPluginProcess.swift \
  Packages/DriftCore/Sources/DriftCore/LiveFolderPluginConfiguration.swift \
  Packages/DriftCore/Sources/DriftCore/LiveFolderModel.swift Packages/DriftCore/Sources/DriftCore/GitLabLiveClient.swift \
  Tests/LiveFolderPluginProcessTests.swift Tests/LiveFolderProviderTests.swift -o "$TEST_DIR/plugin-tests"
"$TEST_DIR/plugin-tests" "$TEST_DIR/DriftPluginHost"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/plugin-tests" "$DRIFT_TEST_KEEP/"
