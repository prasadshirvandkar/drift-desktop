# Sourced by scripts/build.sh and scripts/build-drift-chromium.sh: Drift's app entitlements.
#   drift_app_entitlements <app> <stage dir>
# sets APP_ENTITLEMENTS to resources/Drift.entitlements, or, with DRIFT_PROVISIONING_PROFILE and a
# DRIFT_SIGN_IDENTITY, to a copy in <stage dir> claiming what the profile grants, the profile
# embedded in <app> (and iCloud's container named in its Info.plist).
drift_app_entitlements() {
  local APP="$1" STAGE="$2"
  # Passkeys need entitlements only a provisioning profile can grant: the Touch ID
  # keychain group ("<app id>.webauthn", chromium/patches/0018) and, once Apple approves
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
    # A wildcard profile (TEAM.*, what Xcode makes for a team) covers any bundle ID of the team.
    [ "${APP_ID#*.}" = "*" ] && APP_ID="${APP_ID%%.*}.$BUNDLE_ID"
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
}
