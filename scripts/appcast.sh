#!/bin/bash
# Writes build/dist/appcast.xml, the Sparkle feed installed copies of Drift check every
# 8 hours (SUFeedURL: releases/latest/download/appcast.xml). Intel copies read
# appcast-intel.xml (scripts/build.sh), written when the app is the Intel one. The update archive is
# signed with the EdDSA key: SPARKLE_PRIVATE_KEY (CI secret), or the "drift" key in the
# login keychain (made once with vendor/sparkle/bin/generate_keys --account drift).
#   scripts/appcast.sh [Drift.zip] [Drift.app] [release-notes.html]
# DRIFT_UPDATE_URL overrides the download URL (tests point it at a local server).
set -euo pipefail
cd "$(dirname "$0")/.."
ZIP="${1:-build/dist/Drift.zip}"
APP="${2:-build/Drift.app}"
NOTES="${3:-}"
SUFFIX="$(scripts/asset-suffix.sh "$APP")"
OUT="$(dirname "$ZIP")/appcast$(echo "$SUFFIX" | tr '[:upper:]' '[:lower:]').xml"

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
VERSION="$(plist CFBundleShortVersionString)"
BUILD="$(plist CFBundleVersion)"
MIN_OS="$(plist LSMinimumSystemVersion)"
URL="${DRIFT_UPDATE_URL:-https://github.com/VictorKildahl/cra/releases/download/v$VERSION/$(basename "$ZIP")}"

SIGN=vendor/sparkle/bin/sign_update
if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
  ENCLOSURE="$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN" --ed-key-file - "$ZIP")"
else
  ENCLOSURE="$("$SIGN" --account drift "$ZIP")"
fi

DESCRIPTION=""
if [ -n "$NOTES" ] && [ -f "$NOTES" ]; then
  DESCRIPTION="
      <description><![CDATA[$(cat "$NOTES")]]></description>"
fi

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Drift</title>
    <link>https://github.com/prasadshirvandkar/drift-desktop>
    <item>
      <title>Drift $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/prasadshirvandkar/drift-desktop>$DESCRIPTION
      <enclosure url="$URL" type="application/octet-stream" $ENCLOSURE/>
    </item>
  </channel>
</rss>
XML
echo "Wrote $OUT (Drift $VERSION, build $BUILD)"
