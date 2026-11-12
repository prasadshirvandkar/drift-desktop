#!/bin/bash
# 5-Second Previews' Copy as Image (LinkSummaryShareImage) against Arc's own copy.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-link-summary-share.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  Packages/DriftCore/Sources/DriftCore/LinkSummaryCard.swift Sources/Drift/UI/LinkSummaryShareImage.swift \
  Tests/LinkSummaryShareImageTests.swift -o "$TEST_DIR/link-summary-share-tests"
"$TEST_DIR/link-summary-share-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/link-summary-share-tests" "$DRIFT_TEST_KEEP/"
