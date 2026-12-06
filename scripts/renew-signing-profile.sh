#!/bin/bash
# Has Xcode issue (or renew) the Mac development provisioning profile a local build signs with
# (docs/release.md, "A local build with your own team"), then points .signing.env at it.
# Needs Xcode signed in to your Apple ID (Xcode ▸ Settings ▸ Accounts) and xcodegen.
#   DRIFT_TEAM       your team ID (default: the one in .signing.env's DRIFT_SIGN_IDENTITY)
#   DRIFT_BUNDLE_ID  your bundle ID (default: .signing.env's)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# .signing.env's values aren't quoted (the identity has parentheses), so read it line by line.
env_value() { [ -f "$ROOT/.signing.env" ] && sed -n "s/^$1=//p" "$ROOT/.signing.env" | tail -1; }
DRIFT_BUNDLE_ID="${DRIFT_BUNDLE_ID:-$(env_value DRIFT_BUNDLE_ID)}"
DRIFT_SIGN_IDENTITY="${DRIFT_SIGN_IDENTITY:-$(env_value DRIFT_SIGN_IDENTITY)}"
: "${DRIFT_BUNDLE_ID:?set DRIFT_BUNDLE_ID or put it in .signing.env}"
# The team is the signing certificate's OU (the ID in the identity's brackets is the certificate's own).
DRIFT_TEAM="${DRIFT_TEAM:-$(security find-certificate -c "${DRIFT_SIGN_IDENTITY:-}" -p 2>/dev/null \
  | openssl x509 -noout -subject -nameopt multiline 2>/dev/null | sed -nE 's/^ *organizationalUnitName *= *//p')}"
: "${DRIFT_TEAM:?set DRIFT_TEAM}"
export DRIFT_TEAM DRIFT_BUNDLE_ID
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cp -R "$ROOT/tools/signing-profile/." "$WORK/"
(cd "$WORK" && xcodegen -q && xcodebuild -project DriftProfile.xcodeproj -scheme DriftProfile \
  -allowProvisioningUpdates -derivedDataPath dd build 2>&1 | grep -E "error|BUILD" || true)
DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
# The newest Mac profile that covers the bundle ID (its own or the team's wildcard).
PROFILE=""
while IFS= read -r f; do
  id="$(security cms -D -i "$f" 2>/dev/null | plutil -extract Entitlements.com\\.apple\\.application-identifier raw - 2>/dev/null || true)"
  if [ "$id" = "$DRIFT_TEAM.$DRIFT_BUNDLE_ID" ] || [ "$id" = "$DRIFT_TEAM.*" ]; then PROFILE="$f"; break; fi
done < <(ls -t "$DIR"/*.provisionprofile 2>/dev/null)
[ -n "$PROFILE" ] || { echo "No Mac profile for $DRIFT_BUNDLE_ID was issued" >&2; exit 1; }
touch "$ROOT/.signing.env"
grep -v '^DRIFT_PROVISIONING_PROFILE=' "$ROOT/.signing.env" > "$WORK/env" || true
echo "DRIFT_PROVISIONING_PROFILE=$PROFILE" >> "$WORK/env"
cp "$WORK/env" "$ROOT/.signing.env"
echo "Profile: $PROFILE (expires $(security cms -D -i "$PROFILE" | plutil -extract ExpirationDate raw -))"
