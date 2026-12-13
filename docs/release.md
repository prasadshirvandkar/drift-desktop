# Releasing Drift

Goal: a build that installs like any other Mac app. Download the DMG, drag Drift to
Applications, open it. No right-click, no warnings. That needs three things on top of
the plain build: a Developer ID signature with the hardened runtime, Apple's
notarization ticket stapled to the app and the DMG, and a packaged download.
Everything is scripted; the only manual part is obtaining the certificate once.

## One-time setup

1. **Apple Developer Program** membership for the account that will sign.
2. **Developer ID Application certificate.** In Xcode → Settings → Accounts → Manage
   Certificates, add "Developer ID Application". Export it from Keychain Access as a
   `.p12` with a password. Note the identity string, for example
   `Developer ID Application: Prasad Shirvandkar (TEAMID)`:
   `security find-identity -v -p codesigning`.
3. **Notarization credentials.** Create an app-specific password at appleid.apple.com.
   Locally you can store it once: `xcrun notarytool store-credentials drift --apple-id
   you@example.com --team-id ABCDE12345` and then set `NOTARY_KEYCHAIN_PROFILE=drift`.
4. **GitHub secrets** on `prasadshirvandkar/drift-desktop` (Settings → Secrets and variables → Actions):

   | Secret | Value |
   |---|---|
   | `MACOS_CERTIFICATE_P12` | `base64 -i DeveloperID.p12 \| pbcopy` |
   | `MACOS_CERTIFICATE_PASSWORD` | the `.p12` password |
   | `MACOS_SIGN_IDENTITY` | the identity string from step 2 |
   | `APPLE_ID` | the Apple ID email |
   | `APPLE_TEAM_ID` | the 10-character team id |
   | `APPLE_APP_PASSWORD` | the app-specific password |
   | `MACOS_PROVISIONING_PROFILE` | optional, for passkeys (see [Passkeys](#passkeys)) |
   | `DRIFT_GOOGLE_API_KEY` | optional, for Safe Browsing (see [Safe Browsing](#safe-browsing)) |

Until these exist the Release workflow still runs: it publishes an ad-hoc build as a
regular release (pre-releases are invisible to `releases/latest`) with the install
steps in `.github/release-notes-unsigned.md`.

## Installing unsigned builds

Gatekeeper only checks files carrying the quarantine flag, which browsers set and curl
does not. So the friction-free path for an ad-hoc build is `scripts/install.sh`, run as

```sh
curl -fsSL https://raw.githubusercontent.com/prasadshirvandkar/drift-desktop/main/scripts/install.sh | bash
```

It downloads `releases/latest/download/Drift.zip`, replaces the app in `/Applications`
(or `~/Applications`), quitting a running Drift first, and opens it. Rerunning it updates.

The DMG path needs one manual approval: open Drift, click Done on the "could not verify"
dialog, then System Settings → Privacy & Security → Open Anyway. Right-click → Open no
longer bypasses Gatekeeper since macOS 15. The README, release notes and the website's
download page all carry both paths; keep them in step.

## Cutting a release

Run the manual checks in [release-checklist.md](release-checklist.md) for every area the
release touched first.

```sh
# 1. Add the release to the website's src/content/releases.ts and bump DRIFT_VERSION defaults if needed.
# 2. Tag and push. The Release workflow builds, signs, notarizes, packages and publishes.
git tag v0.1.0
git push origin v0.1.0
```

### Sponsors in the release notes

Before writing the notes, run `scripts/sponsors.py`. It reads the GitHub Sponsors tiers and
lists who the tiers promise a name in these notes (one-time $50 and up since the last tag,
monthly $5 and up once a year), which Backers to ask first about the next big feature, and
which companies need their logo on /support. Thank monthly sponsors with their `@login` in
the sentence, so next year's run sees they were thanked. Private sponsors are counted, never
named. It needs the Drift maintainer `gh` login with the `user` scope. Also list the public
sponsors you thank in the release's `sponsors` field (`login` and `name`), which puts their
GitHub avatars under the summary on the release's page.

A run of fixes or small changes goes in a highlight's `items`, one fix per item with its
issue and who reported it, never as a paragraph of sentences. A contributor thanked for the
first time also goes in the website's `src/content/people.ts` (credited name → GitHub login),
so the release page shows their avatar next to the thank-you.

### Clips in the release notes

When a release changes something you can see (UI, animations, dragging), give its
highlight a short clip. `scripts/clips/` records one from a test copy of Drift (DriftClip, own
data folder, the website's demo profile) at 120 fps with a pointer that glides like a hand;
the `release-clips` skill in `.claude/skills/` has the steps. Then encode it from the
website repo:

```sh
FPS=120 scripts/release-clip.sh 0.1.14 reorder-spaces ../drift/build/clips/rec/dock.mov 0.9 5.9
```

It writes `public/releases/<version>/<name>.mp4` (H.264, silent, ≤1520 px) and a poster
`.jpg`, and prints a `media: {…}` entry to paste into that highlight in `releases.ts` (fill
in `alt`). A `.png` works too, for still changes. The release notes page loops clips muted
while they're on screen. Keep them under ~8 s and ~2 MB.

Every clip is the whole clip window (1100 x 700 pt, encoded 1520 x 967): the release page
shows clips on an 11:7 stage of that shape, and a sidebar crop or a strip shrinks to a sliver
on it. The encoder refuses other shapes (landscape 1.5-1.65:1, at least 1400 px wide,
density 2), the website build fails on them for releases after 0.1.37
(`src/content/release-media-rules.ts`), and the hook below blocks the tag.

A Claude Code hook (`.claude/settings.json` → `scripts/clips/check-release-media.sh`) blocks
pushing a `v*` tag when `Sources/Drift/UI` changed since the previous tag and the release's
entry has no `media`. If there is nothing to film, add `// no clip: <reason>` to the entry.

Drift runs on Apple silicon only. The workflow builds it in one job and a second publishes
`Drift.dmg` and `Drift.zip`, plus a `SHA256SUMS.txt` for both. The names carry no version so
`releases/latest/download/Drift.dmg` always resolves; the website's download buttons and
`scripts/install.sh` rely on that.

## Locally

```sh
DRIFT_VERSION=0.1.0 \
DRIFT_SIGN_IDENTITY="Developer ID Application: Prasad Shirvandkar (TEAMID)" \
NOTARY_KEYCHAIN_PROFILE=drift \
scripts/release.sh
```

`scripts/release.sh` runs
`build.sh` (sign, innermost first, with the engine's entitlements), notarizes and staples the
app, runs `package.sh` (zip, DMG with an Applications link, checksums), then notarizes and
staples the DMG and checks it with `spctl`. Without `DRIFT_SIGN_IDENTITY` it produces an ad-hoc build and skips notarization.

With the release settings in `.signing.env` (`DRIFT_RELEASE_SIGN_IDENTITY`,
`DRIFT_RELEASE_PROVISIONING_PROFILE` for the Developer ID profile, `NOTARY_KEYCHAIN_PROFILE`),
`scripts/release-local.sh 1.0.1` does the same in one command after checking every setting first,
and `scripts/release-local.sh 1.0.1 --publish` also uploads the DMG as GitHub release `v1.0.1`.

Drift is built on and for Apple silicon: `build.sh` stops on an Intel Mac, and if any
executable in the bundle lacks arm64 code.

## The DMG window

Opening `Drift.dmg` shows a drag-to-install window modelled on Dia's installer (decoded from
its `.DS_Store`): 800×400 pt, no toolbar or sidebar, 212 pt icons with Drift at (190, 180)
and Applications at (610, 180), and a background with the install line and a chevron
between them. `scripts/package.sh` builds it with [dmgbuild](https://github.com/dmgbuild/dmgbuild),
which writes the Finder layout directly, so it needs no Finder scripting and runs on CI.
It installs a pinned dmgbuild into `build/dmgbuild-venv` on first use.

- `resources/dmg/settings.py`: window, icon size and positions, volume icon.
- `resources/dmg/background.png`: 1600×800 px at 144 dpi. Regenerate it with
  `swift scripts/make-dmg-background.swift` after changing the brand colours or the layout.

## What the signing covers

Order matters because each signature seals what is inside it:

1. every `.dylib` in `Chromium Embedded Framework.framework/Libraries`
2. the framework itself
3. Sparkle's `Autoupdate` and `Updater.app`, then `Sparkle.framework` (its XPC services are
   removed: they are only for sandboxed apps)
4. the five helper apps, each with `resources/DriftHelper.entitlements`
5. `Drift.app` with `resources/Drift.entitlements`

The entitlements are the hardened-runtime exceptions Chromium needs (JIT, unsigned
executable memory, library validation off, dyld environment variables), plus camera,
microphone and location so sites can ask for them.

The helpers run in Chromium's own macOS sandbox (seatbelt), as Chrome's do: renderer, GPU,
network, storage and audio processes are sandboxed, video capture is not (Chrome's choice too).

## Passkeys

Security keys and phones (the QR code in Chrome's "Passkeys & Security Keys" dialog)
work in every build. Passkeys kept on the Mac need entitlements macOS only honours
with a provisioning profile, the way Chrome, Arc and Dia ship:

| Entitlement | Turns on |
|---|---|
| `keychain-access-groups` = `<team>.dev.drift.native.webauthn` | Chromium's Touch ID passkeys, stored in Drift's keychain group. `chromium/patches/0018` derives the group from the app's `application-identifier` (Chromium's branding has no team ID). |
| `com.apple.developer.web-browser.public-key-credential` | iCloud Keychain passkeys (Passwords app), through Chromium's own iCloud Keychain code. Managed: Apple must approve it. |

One-time setup, as the Account Holder:

1. Request the entitlement for `dev.drift.native` at
   https://developer.apple.com/contact/request/macos-browsers-passkeys/ (Account Holder
   only). Apple reviews it and adds it as a managed capability, which then shows under
   the App ID's Additional Capabilities. The Touch ID group needs no approval.
2. Create a **Developer ID** provisioning profile for the explicit App ID
   `dev.drift.native` and download it. Once the entitlement is approved, regenerate it and
   check that it is included: `security cms -D -i Drift.provisionprofile | grep -A1 public-key`.
3. Locally: `DRIFT_PROVISIONING_PROFILE=Drift.provisionprofile` next to `DRIFT_SIGN_IDENTITY`.
   In CI: the `MACOS_PROVISIONING_PROFILE` secret, `base64 -i Drift.provisionprofile | pbcopy`.

### A local build with your own team

Touch ID passkeys work in a build for your own Mac without Developer ID or Apple's approval:

1. Sign in to Xcode ▸ Settings ▸ Accounts with your Apple ID.
2. Have Xcode make a **Mac App Development** profile for an App ID of your own (say
   `com.example.drift`) with the keychain group `<team>.com.example.drift.webauthn`: a throwaway
   app target with that bundle ID, automatic signing and that group under Keychain Sharing,
   built once with `xcodebuild -allowProvisioningUpdates`. The profile lands in
   `~/Library/Developer/Xcode/UserData/Provisioning Profiles`.
3. Put the three settings in `.signing.env` (git ignores it) and build as usual:

   ```
   DRIFT_SIGN_IDENTITY=Apple Development: you@example.com (TEAMID)
   DRIFT_PROVISIONING_PROFILE=/Users/you/Library/Developer/Xcode/UserData/Provisioning Profiles/<uuid>.provisionprofile
   DRIFT_BUNDLE_ID=com.example.drift
   ```

`scripts/renew-signing-profile.sh` does steps 2 and 3's profile line for you, and renews it when it
expires: it builds `tools/signing-profile` (xcodegen) with your team and bundle ID from
`.signing.env`, and points `DRIFT_PROVISIONING_PROFILE` at the profile Xcode issues (the team's
wildcard one does too).

The build keeps Drift's data folder, so it opens your spaces and tabs. Quit and install it by
its new ID (`osascript -e 'tell application id "com.example.drift" to quit'`). A development
profile names the Macs it runs on: it runs only on this one.

`build.sh` embeds the profile as `Contents/embedded.provisionprofile` and adds to
`Drift.entitlements` only what the profile grants (application and team identifier,
the keychain group, iCloud Keychain once approved), because macOS refuses to launch an
app that claims an entitlement its profile lacks. Ad-hoc builds never get them.

## iCloud sync

Settings ▸ General ▸ Sync keeps the sidebar, the settings and the shortcuts the same on the
user's Macs through Drift's iCloud Documents container (no server of Drift's own; a folder in
Dropbox or a similar service is the other option and needs nothing here). Apple grants iCloud
Documents to Developer ID apps through the provisioning profile (Supported capabilities,
macOS). One-time setup, as the Account Holder:

1. Identifiers → `dev.drift.native` → Capabilities → tick **iCloud**, keep **Include CloudKit
   support** (the portal's default; Drift still claims only CloudDocuments), Configure → tick
   container `iCloud.dev.drift.native` (register it under Identifiers → iCloud Containers first if
   the list is empty). Save. Done 9 Nov 2026.
2. Profiles → the Developer ID profile for `dev.drift.native` → Edit → Save, so it carries the
   iCloud entitlements, then download it. Check:
   `security cms -D -i Drift.provisionprofile | grep -A3 ubiquity`.
3. Replace the `MACOS_PROVISIONING_PROFILE` secret (`base64 -i Drift.provisionprofile | pbcopy`).

`build.sh` copies the container identifiers the profile grants into `Drift.entitlements`
(`ubiquity-container-identifiers`, `icloud-container-identifiers`, `icloud-services` =
CloudDocuments, `icloud-container-environment` = Production as Xcode's Developer ID export
claims it) and names the first in Info.plist (`NSUbiquitousContainers`), so the bundle
shows in iCloud Drive as a "Drift" folder. Without them the switch in Settings is off with a note.

To try it before the release profile has the entitlement, with an Apple Developer account of
your own: register an App ID in your namespace (say `io.example.drift.sync`) with iCloud
Documents and a container, make a Development profile for your Mac, and build with
`DRIFT_BUNDLE_ID=io.example.drift.sync DRIFT_SIGN_IDENTITY="Apple Development: …"
DRIFT_PROVISIONING_PROFILE=<path> scripts/build.sh`. Run it with `DRIFT_DATA_DIR`, since another
bundle identifier still uses Drift's data folder. Two such instances on one Mac share the
account's iCloud and sync within seconds; two Macs on one Apple ID is the full test.
`DRIFT_SYNC_ICLOUD_DIR=<folder>` makes any build treat a folder as the container, for the
store test and a check without an entitlement.

## Safe Browsing

Chromium's phishing and malware lists come from Google's Safe Browsing API, which
needs an API key. Without one the lists never download and dangerous pages load
without a warning.

1. In the Google Cloud console, create a project, enable the **Safe Browsing API** and
   create an API key. Restrict it to that API: it ships inside the app, so anyone can
   read it.
2. Locally: `DRIFT_GOOGLE_API_KEY=<key>` next to `DRIFT_SIGN_IDENTITY`. In CI: the
   `DRIFT_GOOGLE_API_KEY` secret. Never commit it.

`build.sh` writes it to Info.plist as `DriftGoogleAPIKey`, and the engine sets
`GOOGLE_API_KEY` from it before Chromium starts (`chromium/browser/drift_runtime.mm`).

The key lives in the Google Cloud project `drift-browser`, restricted to the Safe Browsing
API. Every install shares its quota: 10,000 list updates and 10,000 lookups a day. A
running Drift fetches list updates 1–5 minutes after launch and then once a day
(`chromium/patches/0026`; Chrome uses Google's ~30
minutes), plus a full-hash lookup when a URL matches a list: about 1–3 updates per
install per day. An alert policy in the project emails at 7,000 a day; ask for more on
the API's Quotas page in the Cloud console (the Cloud Quotas API can't). Once the quota
allows it, shorten the interval in the patch. A client over quota backs off (up to 24
hours) and its lists go stale until an update succeeds.

The Safe Browsing API is for non-commercial use. Google's commercial service, Web Risk,
is not a drop-in: it has its own endpoints and request format, so Chromium would need
a patch to its update and full-hash protocol.

## Updates

Drift updates itself the way Arc does, with [Sparkle 2](https://sparkle-project.org)
(`scripts/fetch-sparkle.sh` puts a pinned, checksummed release in `vendor/sparkle`). Every
8 hours it reads `releases/latest/download/appcast.xml`, downloads a newer `Drift.zip` in
the background, installs it when Drift quits, or restarts into it by itself once the user
is away. Drift menu ▸ Check for Updates… and Settings ▸ Advanced ▸ "Automatically update Drift"
are the controls. Details and Arc's original are in `docs/arc-reverse-engineering.md`
("Software updates").

- **Signing key.** Updates are accepted only when `Drift.zip` carries an EdDSA signature
  matching `SUPublicEDKey` in `resources/Info.plist`. The private key is in the login
  keychain of the Mac that made it (`vendor/sparkle/bin/generate_keys --account drift`,
  made 26 Oct 2026) and in the `SPARKLE_PRIVATE_KEY` secret. Back it up
  (`generate_keys --account drift -x <file>`): without it, installed copies can never be
  updated again.
- **Appcast.** `scripts/release.sh` ends with `scripts/appcast.sh`, which signs the final
  `Drift.zip` and writes `build/dist/appcast.xml`; the workflow uploads it with the other
  assets. `DRIFT_RELEASE_NOTES=<file.html>` adds release notes to the update window.
- **Version numbers.** Sparkle compares `CFBundleVersion`, the build number `build.sh`
  takes from the clock, so every release is newer than the last.
- **Dev builds** have no feed (`build.sh` drops `SUFeedURL` unless `DRIFT_RELEASE=1`), so they
  never replace themselves with a release. To test, run a copy with
  `DRIFT_UPDATE_FEED=http://127.0.0.1:8889/appcast.xml` (and `DRIFT_UPDATE_IDLE_SECONDS=0` for
  the automatic restart) against a local appcast made with `DRIFT_UPDATE_URL=… scripts/appcast.sh`.
- Copies from before the updater (0.1.0, 0.1.1) update once by hand: rerun the install line.

## The engine

Drift runs on Chromium's own engine with Drift's code in its tree (`chromium/`,
[chromium-engine.md](chromium-engine.md)). It is built on a Mac, not in CI: hosted runners can't
build Chromium in reasonable time.

    scripts/build-chromium.sh     # ~80 GB free, several hours the first time; ninja then rebuilds what changed
    scripts/publish-engine.sh     # uploads it as pre-release engine-<version>-driftN, pins its SHA-256

`build-chromium.sh` applies `chromium/patches` to the checkout in `~/chromium.noindex` (H.264/AAC
included) and builds `out/Drift`. `scripts/fetch-engine.sh` (and CI, keyed on its hash)
downloads the published engine into `vendor/engine-arm64` and checks its SHA-256; `build.sh` uses
it when there's no checkout. To change the engine without a Chromium version bump, bump the
`driftN` suffix of `ENGINE_RELEASE` and publish again; commit `fetch-engine.sh` with the new
checksums.

**A release ships the newest stable Chromium**: Chromium fixes security bugs only in its newest
version. Each stable update is a new tag: fetch it, rebase `chromium/patches`, build, test
`build/Drift.app` (the scenarios), publish the engine and release.

## Homebrew

```sh
brew install --cask prasadshirvandkar/tap/drift
```

Drift's cask is `packaging/homebrew/drift.rb` in this repository: Apple silicon only
(`depends_on arch: :arm64`), macOS 14 or later, installing `Drift.dmg` from the tagged release.
It goes in a tap of Drift's own, [prasadshirvandkar/homebrew-tap](https://github.com/prasadshirvandkar/homebrew-tap)
as `Casks/drift.rb`; naming the tap in full makes Homebrew trust it, so there's no `brew trust`
step. Two things come first:

- **The tap repository** doesn't exist yet: create it (public) and copy the cask in.
- **Public release downloads.** This repository is private, and Homebrew downloads without
  credentials, so the cask's URL answers 404 until releases are published somewhere public (the
  repository made public, or a public repository the release workflow uploads to).

Each release then needs the cask's `version` and `sha256` set from the release's
`SHA256SUMS.txt` (by hand, or a workflow in the tap that reads `releases/latest`). Drift has
no updater, so the cask doesn't say `auto_updates`: `brew upgrade` updates it. Check an edit
with `brew style` and `brew audit --cask --strict --online prasadshirvandkar/tap/drift`.

Someone who installed from the DMG first gets "there is already an App at
'/Applications/Drift.app'"; `--adopt` takes that copy over when it's the same version.

**Homebrew's own list.** `brew install --cask drift` needs the cask in
[Homebrew/homebrew-cask](https://github.com/Homebrew/homebrew-cask). Its audit
(`brew audit --cask --new --online`) wants the repository to be 30 days old, which
the cask's repository has to meet first, along with the star bar for a cask its own author
sends (225). Once that's merged, Homebrew's autobump follows the `livecheck` block, the
tap's workflow can go, and the docs switch to `brew install --cask drift`.
