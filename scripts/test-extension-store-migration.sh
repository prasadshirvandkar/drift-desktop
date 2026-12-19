#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/drift-extension-migration.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name DriftCEF \
  Tests/ExtensionStoreSupport/DriftCEF.swift -o "$TEST_DIR/libDriftCEF.dylib" \
  -emit-module-path "$TEST_DIR/DriftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${DRIFT_TEST_SWIFTC_FLAGS:-} \
  -I "$TEST_DIR" -L "$TEST_DIR" -lDriftCEF -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Packages/DriftCore/Sources/DriftCore/ExtensionProfiles.swift \
  Packages/DriftCore/Sources/DriftCore/WebStoreInstalls.swift \
  Packages/DriftCore/Sources/DriftCore/UnpackedCopies.swift \
  Packages/DriftCore/Sources/DriftCore/PinnedExtensions.swift \
  Packages/DriftCore/Sources/DriftCore/ExtensionActionState.swift \
  Packages/DriftCore/Sources/DriftCore/ExtensionBadge.swift \
  Packages/DriftCore/Sources/DriftCore/ExtensionIcons.swift \
  Packages/DriftCore/Sources/DriftCore/ExtensionProxyControl.swift \
  Packages/DriftCore/Sources/DriftCore/BundledExtensions.swift \
  Sources/Drift/Services/Import/ExtensionImporter.swift Sources/Drift/Services/ExtensionStore.swift \
  Tests/ExtensionStoreSupport/AppServices.swift Tests/ExtensionStoreMigrationTests.swift \
  -o "$TEST_DIR/extension-migration-tests"
DRIFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/extension-migration-tests"
[ -z "${DRIFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/extension-migration-tests" "$DRIFT_TEST_KEEP/"
