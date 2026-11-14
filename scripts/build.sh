#!/bin/bash
# Builds Drift.app into build/Drift.app.
#   scripts/build.sh            release build, ad-hoc signed
#   scripts/build.sh debug      debug build
#   DRIFT_SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh
#                               distributable build (see docs/release.md)
#   DRIFT_PROVISIONING_PROFILE=<path> (with DRIFT_SIGN_IDENTITY)
#                               adds the passkey entitlements the profile grants
#   DRIFT_BUNDLE_ID=<id>        builds under one's own App ID (the profile's)
#   .signing.env                those three as KEY=value lines, for every local build
#   DRIFT_INSTALL_DIR=<dir> scripts/build.sh
#                               also copies the app to <dir>/Drift.app
#   DRIFT_ARCH=x86_64 scripts/build.sh
#                               builds for the other CPU (arm64 or x86_64) into
#                               build/<arch>/Drift.app, with that CPU's CEF in
#                               vendor/cef-<arch> and SwiftPM's files in build/swiftpm-<arch>
# Dev builds are version 0.0.0-dev and stay unregistered with LaunchServices, so
# opening Drift (or a drift:// link) always picks the installed release.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# One's own signing for local builds (DRIFT_SIGN_IDENTITY, DRIFT_PROVISIONING_PROFILE,
# DRIFT_BUNDLE_ID), kept out of git: .signing.env at the top of the checkout. The environment wins.
if [ -f "$ROOT/.signing.env" ]; then
  while IFS='=' read -r key value; do
    case "$key" in DRIFT_SIGN_IDENTITY|DRIFT_PROVISIONING_PROFILE|DRIFT_BUNDLE_ID)
      [ -z "${!key:-}" ] && export "$key=$value" ;;
    esac
  done < <(grep -E '^[A-Z_]+=' "$ROOT/.signing.env")
fi
CONFIG="${1:-release}"
VERSION="${DRIFT_VERSION:-0.0.0-dev}"
BUILD_NUMBER="${DRIFT_BUILD:-$(date +%Y%m%d%H%M)}"

# The host CPU keeps the usual paths; the other one gets its own CEF, SwiftPM folder and
# app, so building it never replaces vendor/cef (worktrees share it) or build/Drift.app.
# scripts/release.sh finds the app with the same rule.
ARCH="${DRIFT_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64)  CEF_PLATFORM=macosarm64 ;;
  x86_64) CEF_PLATFORM=macosx64 ;;
  *) echo "DRIFT_ARCH must be arm64 or x86_64, not $ARCH" >&2; exit 1 ;;
esac
if [ "$ARCH" = "$(uname -m)" ]; then
  CEF_DIR=vendor/cef
  FINAL_APP="$ROOT/build/Drift.app"
  SWIFT_ARGS=(-c "$CONFIG")
else
  CEF_DIR="vendor/cef-$ARCH"
  FINAL_APP="$ROOT/build/$ARCH/Drift.app"
  SWIFT_ARGS=(-c "$CONFIG" --arch "$ARCH" --scratch-path "$ROOT/build/swiftpm-$ARCH")
  export DRIFT_CEF_DIR="$ROOT/$CEF_DIR"  # read by Package.swift
fi

CEF_DIR="$CEF_DIR" CEF_ARCH="$CEF_PLATFORM" scripts/fetch-cef.sh

swift build "${SWIFT_ARGS[@]}"
BIN="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"

# Stage the bundle, then sync it into place so the existing Drift.app directory
# keeps its identity (LaunchServices otherwise launches duplicate instances).
STAGE="$(mktemp -d /tmp/drift-stage.XXXXXX)"
APP="$STAGE/Drift.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$BIN/Drift" "$APP/Contents/MacOS/Drift"
# SwiftPM records the deployment target (14.0) as the SDK Drift was built with, so AppKit kept
# that macOS's look: on macOS 26 the old, smaller traffic lights. Stamp the SDK actually used,
# keeping the deployment target as the oldest macOS Drift runs on.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
MIN_VERSION="$(vtool -show-build "$APP/Contents/MacOS/Drift" | awk '/minos/ {print $2; exit}')"
vtool -set-build-version macos "$MIN_VERSION" "$SDK_VERSION" -replace \
  -output "$APP/Contents/MacOS/Drift" "$APP/Contents/MacOS/Drift"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/Info.plist > "$APP/Contents/Info.plist"
# DRIFT_BUNDLE_ID builds under another identifier: a build signed with one's own team and a
# provisioning profile for that ID (passkeys, docs/release.md). The helpers follow it
# (<id>.helper…). The data folder stays Drift's ("Drift Native"), so such a build opens the same
# spaces and tabs; DRIFT_DATA_DIR keeps a test build apart.
[ -n "${DRIFT_BUNDLE_ID:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $DRIFT_BUNDLE_ID" "$APP/Contents/Info.plist"
# Google API key for Safe Browsing (docs/release.md); DriftCEF hands it to Chromium.
[ -n "${DRIFT_GOOGLE_API_KEY:-}" ] && /usr/libexec/PlistBuddy -c "Add :DriftGoogleAPIKey string $DRIFT_GOOGLE_API_KEY" "$APP/Contents/Info.plist"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
[ -f resources/AppIcon.icns ] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
[ -d resources/web ] && cp -R resources/web "$APP/Contents/Resources/web"
[ -d resources/brand ] && cp -R resources/brand "$APP/Contents/Resources/brand"
[ -d resources/blocklist ] && cp -R resources/blocklist "$APP/Contents/Resources/blocklist"
[ -d resources/browsers ] && cp -R resources/browsers "$APP/Contents/Resources/browsers"
[ -d resources/licenses ] && cp -R resources/licenses "$APP/Contents/Resources/licenses"
[ -d resources/fonts ] && cp -R resources/fonts "$APP/Contents/Resources/fonts"

FRAMEWORK_SRC="$ROOT/$CEF_DIR/Release/Chromium Embedded Framework.framework"
cp -R "$FRAMEWORK_SRC" "$APP/Contents/Frameworks/"

# CEF needs one helper app per process type (see cef_variables.cmake,
# CEF_HELPER_APP_SUFFIXES). Format: "<name suffix>|<plist suffix>".
for entry in "|" " (Alerts)|.alerts" " (GPU)|.gpu" " (Plugin)|.plugin" " (Renderer)|.renderer"; do
  NAME_SUFFIX="${entry%%|*}"
  PLIST_SUFFIX="${entry#*|}"
  HELPER="$APP/Contents/Frameworks/Drift Helper${NAME_SUFFIX}.app"
  mkdir -p "$HELPER/Contents/MacOS"
  cp "$BIN/DriftHelper" "$HELPER/Contents/MacOS/Drift Helper${NAME_SUFFIX}"
  sed -e "s/__NAME_SUFFIX__/${NAME_SUFFIX}/g" -e "s/__PLIST_SUFFIX__/${PLIST_SUFFIX}/g" \
      -e "s/dev\.drift\.native\.helper/${DRIFT_BUNDLE_ID:-dev.drift.native}.helper/" \
      -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" \
      resources/Helper-Info.plist > "$HELPER/Contents/Info.plist"
  echo -n "APPL????" > "$HELPER/Contents/PkgInfo"
  # Chromium posts page notifications from the Alerts helper too, so macOS asks for it and lists
  # it under System Settings ▸ Notifications: Drift's name and icon there, like Arc's helper.
  if [ "$NAME_SUFFIX" = " (Alerts)" ]; then
    mkdir -p "$HELPER/Contents/Resources"
    cp resources/AppIcon.icns "$HELPER/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Drift" -c "Add :CFBundleIconFile string AppIcon" \
      -c "Add :NSUserNotificationAlertStyle string alert" "$HELPER/Contents/Info.plist"
  fi
done

# Every executable must run on the CPU this build is for.
for exe in "$APP/Contents/MacOS/Drift" "$APP"/Contents/Frameworks/*.app/Contents/MacOS/* \
           "$APP/Contents/Frameworks/Chromium Embedded Framework.framework/Chromium Embedded Framework"; do
  lipo "$exe" -verify_arch "$ARCH" || { echo "$exe has no $ARCH code: $(lipo -archs "$exe")" >&2; exit 1; }
done

# Code signing, innermost first. Ad-hoc by default; set DRIFT_SIGN_IDENTITY to a
# "Developer ID Application: …" identity for a distributable build with the
# hardened runtime, timestamps and the CEF entitlements. scripts/release.sh
# then notarizes the result.
IDENTITY="${DRIFT_SIGN_IDENTITY:--}"
sign() {  # sign <path> [entitlements]
  local target="$1" ent="${2:-}"
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$target"
  else
    local args=(--force --sign "$IDENTITY" --options runtime --timestamp)
    [ -n "$ent" ] && args+=(--entitlements "$ent")
    codesign "${args[@]}" "$target"
  fi
}
FW="$APP/Contents/Frameworks/Chromium Embedded Framework.framework"
find "$FW/Libraries" -name '*.dylib' -print0 2>/dev/null | while IFS= read -r -d '' lib; do sign "$lib"; done
sign "$FW"
for h in "$APP"/Contents/Frameworks/*.app; do sign "$h" "$ROOT/resources/DriftHelper.entitlements"; done
# Passkeys need entitlements only a provisioning profile can grant: the Touch ID
# keychain group ("<app id>.webauthn", scripts/cef-patches) and, once Apple approves
# it, iCloud Keychain (web-browser.public-key-credential). With
# DRIFT_PROVISIONING_PROFILE=<Developer ID profile> the app embeds it and claims what
# it allows; macOS refuses to launch an app that claims more. See docs/release.md.
APP_ENTITLEMENTS="$ROOT/resources/Drift.entitlements"
if [ -n "${DRIFT_PROVISIONING_PROFILE:-}" ] && [ "$IDENTITY" != "-" ]; then
  PB=/usr/libexec/PlistBuddy
  PROFILE="$STAGE/profile.plist"
  security cms -D -i "$DRIFT_PROVISIONING_PROFILE" -o "$PROFILE"
  APP_ID="$($PB -c "Print :Entitlements:com.apple.application-identifier" "$PROFILE")"
  BUNDLE_ID="$($PB -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")"
  [ "${APP_ID#*.}" = "$BUNDLE_ID" ] || { echo "Provisioning profile is for $APP_ID, not $BUNDLE_ID" >&2; exit 1; }
  cp "$DRIFT_PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
  APP_ENTITLEMENTS="$STAGE/Drift.entitlements"
  cp "$ROOT/resources/Drift.entitlements" "$APP_ENTITLEMENTS"
  $PB -c "Add :com.apple.application-identifier string $APP_ID" \
      -c "Add :com.apple.developer.team-identifier string ${APP_ID%%.*}" "$APP_ENTITLEMENTS"
  if $PB -c "Print :Entitlements:keychain-access-groups" "$PROFILE" >/dev/null 2>&1; then
    $PB -c "Add :keychain-access-groups array" -c "Add :keychain-access-groups:0 string $APP_ID.webauthn" "$APP_ENTITLEMENTS"
  fi
  if [ "$($PB -c "Print :Entitlements:com.apple.developer.web-browser.public-key-credential" "$PROFILE" 2>/dev/null)" = true ]; then
    $PB -c "Add :com.apple.developer.web-browser.public-key-credential bool true" "$APP_ENTITLEMENTS"
  else
    echo "Note: the provisioning profile has no web-browser.public-key-credential; iCloud Keychain passkeys stay off" >&2
  fi
  # iCloud sync (Settings ▸ General ▸ Sync) needs the container entitlements the profile grants
  # once iCloud Documents is on for the App ID. The first container is also named in Info.plist,
  # so the folder shows in iCloud Drive as "Drift".
  if CONTAINER="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:0" "$PROFILE" 2>/dev/null)"; then
    for key in com.apple.developer.ubiquity-container-identifiers com.apple.developer.icloud-container-identifiers; do
      $PB -c "Add :$key array" "$APP_ENTITLEMENTS"
      i=0
      while id="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:$i" "$PROFILE" 2>/dev/null)"; do
        $PB -c "Add :$key:$i string $id" "$APP_ENTITLEMENTS"
        i=$((i + 1))
      done
    done
    $PB -c "Add :com.apple.developer.icloud-services array" -c "Add :com.apple.developer.icloud-services:0 string CloudDocuments" "$APP_ENTITLEMENTS"
    # A Developer ID profile grants Development and Production; a distributed build uses
    # Production, as Xcode's Developer ID export claims it.
    if $PB -c "Print :Entitlements:com.apple.developer.icloud-container-environment" "$PROFILE" >/dev/null 2>&1; then
      $PB -c "Add :com.apple.developer.icloud-container-environment string Production" "$APP_ENTITLEMENTS"
    fi
    $PB -c "Add :NSUbiquitousContainers dict" -c "Add :NSUbiquitousContainers:$CONTAINER dict" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerIsDocumentScopePublic bool true" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerName string Drift" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerSupportedFolderLevels string Any" "$APP/Contents/Info.plist"
  else
    echo "Note: the provisioning profile grants no iCloud container; iCloud sync stays off" >&2
  fi
fi
sign "$APP" "$APP_ENTITLEMENTS"
if [ "$IDENTITY" != "-" ]; then
  codesign --verify --deep --strict --verbose=2 "$APP"
fi

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$FINAL_APP"
rsync -a --delete "$APP/" "$FINAL_APP/"
"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
rm -rf "$STAGE"
"$LSREGISTER" -u "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP"

# Optional copy outside ~/Documents (an app that runs from Documents makes macOS ask
# for folder access and blocks the main thread until answered).
if [ -n "${DRIFT_INSTALL_DIR:-}" ]; then
  INSTALL_APP="$DRIFT_INSTALL_DIR/Drift.app"
  mkdir -p "$DRIFT_INSTALL_DIR"
  rsync -a --delete "$FINAL_APP/" "$INSTALL_APP/"
  "$LSREGISTER" -u "$INSTALL_APP" >/dev/null 2>&1 || true
  echo "Installed $INSTALL_APP"
fi
