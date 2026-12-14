#!/bin/bash
# Drift on Chromium's own engine (docs/chromium-engine.md): build/Drift-Chromium.app.
# Needs the engine built first (scripts/build-chromium.sh), with Drift's branding
# (chromium/patches/0023), or without a checkout the published one (scripts/fetch-engine.sh): Chromium builds Drift.app, Drift Framework.framework and the
# Drift Helper (…).app helpers, dev.drift.native and dev.drift.native.helper…. The bundle is
# that app with Drift's executable and resources, and Drift's Info.plist with the keys Chrome
# reads added.
#
#   CHROMIUM_DIR          the checkout (default ~/chromium.noindex; without one, vendor/engine-<arch>)
#   CHROMIUM_OUT          the engine's build folder in the checkout (default out/Drift)
#   DRIFT_CHROMIUM_APP    where the app goes (default build/Drift-Chromium.app; a release names
#                         it Drift.app, which its packages are named after)
#   DRIFT_VERSION, DRIFT_BUILD, DRIFT_BUNDLE_ID, DRIFT_SIGN_IDENTITY, DRIFT_PROVISIONING_PROFILE
#                         as for scripts/build.sh (which reads .signing.env; this script doesn't)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# .signing.env is scripts/build.sh's alone: a test or dev copy built here directly keeps Drift's
# own bundle id (dev.drift.native), so it never shares your Drift's preferences (Page Chat's
# width and text settings live in its UserDefaults) or its keychain items.
CHROMIUM_DIR="${CHROMIUM_DIR:-$HOME/chromium.noindex}"
[ "$(uname -m)" = arm64 ] || { echo "Drift is built on and for Apple silicon only (this Mac is $(uname -m))." >&2; exit 1; }
ARCH=arm64
ENGINE_APP="$CHROMIUM_DIR/src/${CHROMIUM_OUT:-out/Drift}/Drift.app"
# Without a checkout, the published engine (scripts/fetch-engine.sh), as CI builds.
if [ ! -d "$ENGINE_APP" ] && [ -z "${CHROMIUM_OUT:-}" ]; then
  "$ROOT/scripts/fetch-engine.sh"
  ENGINE_APP="$ROOT/vendor/engine-$ARCH/Drift.app"
fi
[ -d "$ENGINE_APP" ] || { echo "No $ENGINE_APP: run scripts/build-chromium.sh first (with Drift's branding)." >&2; exit 1; }
VERSION="${DRIFT_VERSION:-0.0.0-dev}"
BUILD_NUMBER="${DRIFT_BUILD:-$(date +%Y%m%d%H%M)}"

export DRIFT_CHROMIUM_FRAMEWORKS="$ENGINE_APP/Contents/Frameworks"
SWIFT_ARGS=(-c "${CONFIGURATION:-release}" --product Drift --scratch-path "$ROOT/.build-chromium")
swift build "${SWIFT_ARGS[@]}"
BIN="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"

STAGE="$(mktemp -d /tmp/drift-chromium-stage.XXXXXX)"
APP="${DRIFT_CHROMIUM_APP:-$ROOT/build/Drift-Chromium.app}"
mkdir -p "$(dirname "$APP")"
rm -rf "$APP"
ditto "$ENGINE_APP" "$APP"
rm "$APP/Contents/MacOS/"*
cp "$BIN/Drift" "$APP/Contents/MacOS/Drift"
# As scripts/build.sh: SwiftPM records the deployment target as the SDK, and AppKit keeps that
# macOS's look (older buttons, traffic lights); stamp the SDK actually used.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
MIN_VERSION="$(vtool -show-build "$APP/Contents/MacOS/Drift" | awk '/minos/ {print $2; exit}')"
vtool -set-build-version macos "$MIN_VERSION" "$SDK_VERSION" -replace \
  -output "$APP/Contents/MacOS/Drift" "$APP/Contents/MacOS/Drift"

# Drift's Info.plist (its name, identifier, version, usage strings, link and file types), with
# the keys Chrome's own carries for the engine: its allocator's environment, the GPU's eject
# policy, quarantine for downloads, App Transport Security, web authentication sessions, Bonjour.
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/Info.plist > "$STAGE/Info.plist"
python3 -I - "$ENGINE_APP/Contents/Info.plist" "$STAGE/Info.plist" "$APP/Contents/Info.plist" <<'EOF'
import plistlib, sys
engine = plistlib.load(open(sys.argv[1], 'rb'))
drift = plistlib.load(open(sys.argv[2], 'rb'))
for key in ['LSEnvironment', 'GPUEjectPolicy', 'LSFileQuarantineEnabled', 'NSAppTransportSecurity',
            'ASWebAuthenticationSessionWebBrowserSupportCapabilities', 'NSBonjourServices',
            'LSRequiresNativeExecution', 'NSCameraReactionEffectGesturesEnabledDefault',
            'CFBundleSignature', 'SCMRevision', 'DTSDKName', 'DTSDKBuild', 'DTXcode', 'DTXcodeBuild',
            'DTCompiler']:
    if key in engine and key not in drift:
        drift[key] = engine[key]
plistlib.dump(drift, open(sys.argv[3], 'wb'))
EOF
[ -n "${DRIFT_BUNDLE_ID:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $DRIFT_BUNDLE_ID" "$APP/Contents/Info.plist"
[ -n "${DRIFT_GOOGLE_API_KEY:-}" ] && /usr/libexec/PlistBuddy -c "Add :DriftGoogleAPIKey string $DRIFT_GOOGLE_API_KEY" "$APP/Contents/Info.plist"
rm -f "$APP/Contents/Resources/app.icns"
for dir in web brand blocklist browsers licenses fonts; do
  [ -d "resources/$dir" ] && cp -R "resources/$dir" "$APP/Contents/Resources/$dir"
done
[ -f resources/AppIcon.icns ] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# uBlock Origin Lite, SponsorBlock, Return YouTube Dislike, Clean Links (BundledExtensions).
"$(dirname "$0")/bundled-extensions.sh" "$APP"

FW="$APP/Contents/Frameworks/Drift Framework.framework"
HELPERS="$FW/Versions/Current/Helpers"
# Under one's own App ID the helpers follow it (<id>.helper…), as scripts/build.sh does.
for h in "$HELPERS"/*.app; do
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD_NUMBER" "$h/Contents/Info.plist"
  if [ -n "${DRIFT_BUNDLE_ID:-}" ]; then
    id="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$h/Contents/Info.plist")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${DRIFT_BUNDLE_ID}${id#dev.drift.native}" "$h/Contents/Info.plist"
  fi
done
# Chrome posts page notifications from the Alerts helpers, so macOS lists them under System
# Settings ▸ Notifications: Drift's name and icon there. The helper's asset catalog holds only
# Chromium's icon, and macOS prefers it (CFBundleIconName) over the .icns: both go.
for h in "$HELPERS"/*Alerts*.app; do
  mkdir -p "$h/Contents/Resources"
  cp resources/AppIcon.icns "$h/Contents/Resources/AppIcon.icns"
  rm -f "$h/Contents/Resources/Assets.car"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$h/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$h/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$h/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Drift" -c "Add :CFBundleIconFile string AppIcon" "$h/Contents/Info.plist"
done

# Every executable must run on the CPU this build is for.
while IFS= read -r -d '' exe; do
  lipo "$exe" -verify_arch "$ARCH" || { echo "$exe has no $ARCH code: $(lipo -archs "$exe")" >&2; exit 1; }
done < <(find "$APP/Contents/MacOS" "$HELPERS" -type f -perm -u+x -print0; printf '%s\0' "$FW/Versions/Current/Drift Framework")

# Signing, innermost first: ad-hoc by default; with DRIFT_SIGN_IDENTITY, the hardened runtime,
# timestamps and the entitlements Chromium's processes need (resources/DriftHelper.entitlements),
# and the app's own with what a provisioning profile grants (passkeys: scripts/drift-entitlements.sh).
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
find "$FW/Versions/Current/Libraries" -name '*.dylib' -print0 2>/dev/null | while IFS= read -r -d '' lib; do sign "$lib"; done
for exe in chrome_crashpad_handler app_mode_loader web_app_shortcut_copier; do
  [ -f "$HELPERS/$exe" ] && sign "$HELPERS/$exe"
done
for h in "$HELPERS"/*.app; do sign "$h" "$ROOT/resources/DriftHelper.entitlements"; done
# Widevine's Verified Media Path (Netflix, Disney+ and other DRM streaming): castLabs EVS signs the
# framework's binary into Resources/<name>.sig, which the engine (enable_cdm_host_verification)
# hands Widevine. The hash skips Apple's code signature, so this goes before the framework's seal.
# Runs when an EVS account is set up on this Mac (python3 -m castlabs_evs.account signup);
# DRIFT_VMP=0 skips it, DRIFT_VMP=1 makes a missing account an error.
if [ "${DRIFT_VMP:-auto}" != 0 ] && python3 -c "import castlabs_evs" 2>/dev/null && [ -f "$HOME/.config/evs/config.json" ]; then
  FWV="$(cd "$FW/Versions/Current" && pwd -P)"
  python3 -m castlabs_evs.vmp -n sign "$FWV/Drift Framework" "$FWV/Resources/Drift Framework.sig"
elif [ "${DRIFT_VMP:-auto}" = 1 ]; then
  echo "DRIFT_VMP=1 but no castLabs EVS account (python3 -m castlabs_evs.account signup)" >&2
  exit 1
fi
sign "$FW"
source "$ROOT/scripts/drift-entitlements.sh"
drift_app_entitlements "$APP" "$STAGE"
sign "$APP" "$APP_ENTITLEMENTS"
if [ "$IDENTITY" != "-" ]; then
  codesign --verify --deep --strict --verbose=2 "$APP"
fi
rm -rf "$STAGE"
echo "Built $APP"
