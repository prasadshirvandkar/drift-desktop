#!/bin/bash
# A notarized Drift.dmg on this Mac in one command, optionally published as a GitHub release.
#
#   scripts/release-local.sh 1.0.1            build, sign, notarize, staple, package
#   scripts/release-local.sh 1.0.1 --publish  …and upload build/dist/Drift.dmg as release v1.0.1
#
# Reads from .signing.env (git ignores it), next to the everyday DRIFT_* development settings:
#   DRIFT_RELEASE_SIGN_IDENTITY=Developer ID Application: Your Name (TEAMID)
#   DRIFT_RELEASE_PROVISIONING_PROFILE=/path/to/DeveloperID.provisionprofile
#   NOTARY_KEYCHAIN_PROFILE=drift      (xcrun notarytool store-credentials drift …)
# The development identity and profile stay for scripts/build.sh; this overrides them for the
# release only. See docs/release.md.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-}"
PUBLISH=0
[ "${2:-}" = "--publish" ] && PUBLISH=1
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: scripts/release-local.sh <x.y.z> [--publish]" >&2; exit 2; }

setting() { sed -n "s/^$1=//p" "$ROOT/.signing.env" 2>/dev/null | tail -1; }
IDENTITY="${DRIFT_RELEASE_SIGN_IDENTITY:-$(setting DRIFT_RELEASE_SIGN_IDENTITY)}"
PROFILE="${DRIFT_RELEASE_PROVISIONING_PROFILE:-$(setting DRIFT_RELEASE_PROVISIONING_PROFILE)}"
NOTARY="${NOTARY_KEYCHAIN_PROFILE:-$(setting NOTARY_KEYCHAIN_PROFILE)}"
NOTARY="${NOTARY:-drift}"

# Everything checked before a 15-minute build, not after it.
[ -n "$IDENTITY" ] || { echo "Set DRIFT_RELEASE_SIGN_IDENTITY in .signing.env" >&2; exit 1; }
security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\"" \
  || { echo "No signing identity \"$IDENTITY\" in the keychain (security find-identity -v -p codesigning)" >&2; exit 1; }
[ -n "$PROFILE" ] && [ -f "$PROFILE" ] || { echo "Set DRIFT_RELEASE_PROVISIONING_PROFILE in .signing.env to the Developer ID profile" >&2; exit 1; }
[ "$(security cms -D -i "$PROFILE" 2>/dev/null | plutil -extract ProvisionsAllDevices raw -o - - 2>/dev/null)" = true ] \
  || { echo "$PROFILE is not a Developer ID profile (a development one can't ship in a notarized app)" >&2; exit 1; }
xcrun notarytool history --keychain-profile "$NOTARY" >/dev/null 2>&1 \
  || { echo "Notarization credentials \"$NOTARY\" don't work: xcrun notarytool store-credentials $NOTARY …" >&2; exit 1; }
if [ "$PUBLISH" = 1 ]; then
  command -v gh >/dev/null && gh auth status >/dev/null 2>&1 || { echo "--publish needs the GitHub CLI, signed in (gh auth login)" >&2; exit 1; }
  ! gh release view "v$VERSION" >/dev/null 2>&1 || { echo "Release v$VERSION already exists" >&2; exit 1; }
fi

DRIFT_VERSION="$VERSION" DRIFT_SIGN_IDENTITY="$IDENTITY" DRIFT_PROVISIONING_PROFILE="$PROFILE" \
  NOTARY_KEYCHAIN_PROFILE="$NOTARY" "$ROOT/scripts/release.sh"

DMG="$ROOT/build/dist/Drift.dmg"
spctl -a -t open --context context:primary-signature -v "$DMG"
xcrun stapler validate "$DMG"
echo "Notarized: $DMG"

if [ "$PUBLISH" = 1 ]; then
  gh release create "v$VERSION" "$DMG" --title "Drift $VERSION" --notes "Notarized build of Drift $VERSION for Apple silicon Macs."
fi
