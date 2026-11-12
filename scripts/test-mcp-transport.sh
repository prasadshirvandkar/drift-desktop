#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/drift-mcp-transport.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library $DRIFT_TEST_SWIFTC_FLAGS \
  Packages/DriftCore/Sources/DriftCore/MCPInputPlan.swift \
  Packages/DriftCore/Sources/DriftCore/MCPProtocol.swift \
  Sources/Drift/Services/MCPListener.swift Sources/Drift/Services/MCPConnection.swift Tests/MCPTransportTests.swift -o "$TEST_DIR/mcp-tests"
"$TEST_DIR/mcp-tests"
python3 Tests/mcp_bridge_test.py "$TEST_DIR/mcp-tests"
[ -z "$DRIFT_TEST_KEEP" ] || cp "$TEST_DIR/mcp-tests" "$DRIFT_TEST_KEEP/"
