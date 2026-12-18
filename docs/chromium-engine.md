# Drift on Chromium, without CEF

Status: plan, on the `chromium-engine` branch. Nothing here ships yet: Drift keeps running on CEF
until the new engine passes every scenario.

## Why

Drift embeds Chromium through CEF 156 in Chrome style: every tab's page is a `CefBrowserView` in a
top-level `CefWindow` that CEF makes for it (`DriftBrowser createNow`, `g_chromeHosting`). Drift
hides that window, moves its views into the pane card (`EmbeddedPages.swift`) and keeps the window
laid over the card so Chromium's menus and popups land in the right place. That window is the
price of CEF's Chrome style: it is how CEF gives a page a `Browser`, so that extensions,
DevTools, Translate and the rest of `//chrome` work.

What it costs, measured with `./scripts/scenario.sh` (20 tabs of the fixture page, no spare page,
12 s to settle, `perf.json` footprints):

| | Chrome window per tab (today) | No window (Alloy style, no extensions) |
|---|---|---|
| Browser process | 222 MB | 147 MB |
| GPU process | 386 MB | 235 MB |
| Renderers (21) | 682 MB | 679 MB |
| Total | 1,340 MB | 1,111 MB |

About 3.7 MB of browser memory and 7.5 MB of GPU memory per tab, 17% of the total at 20 tabs,
before a page draws anything. Each window also has its own compositor, so every slide and resize
moves a window per visible page, and it is where this week's bugs came from: the page that kept a
size from partway through a slide (f07eed2), the 22 pt title bar Chromium lays out in a frameless
window (`fillContentView`), the window that has to be kept from becoming key (`EmbeddedPages.patch`).

Alloy style has no window but no `Browser` either, so no extensions: not an option.

The second reason is versions. CEF trails Chrome: it skipped 157, and Drift is on 156 while
Chrome stable is 159.0.8154.34. Security fixes reach Drift only when CEF cuts a branch, and then
through `scripts/build-cef.sh` and 28 patches against CEF.

## What CEF gives Drift, and what replaces it

CEF is three things for Drift: a C++ API over `//content` and `//chrome` (`CefBrowserHost`,
`CefClient` handlers), the code that makes a `Browser` for each page in Chrome style
(`cef/libcef/browser/chrome/`), and a binary distribution (one framework, helper apps,
`CefRunMessageLoop`). On Chromium directly:

- **Pages** are `content::WebContents`, made by Drift and hosted as plain NSViews
  (`WebContents::GetNativeView()`) in the pane card. No window per page.
- **Tabs and windows**: one `Browser` per Drift window, made with `Browser::CreateParams::window`
  set to Drift's own `BrowserWindow` implementation instead of Chrome's `BrowserView`. Each tab's
  WebContents is in that Browser's `TabStripModel`, which is what `chrome.tabs`, `chrome.windows`
  and extension actions read. A tab's page moves between Drift windows with
  `TabStripModel::DetachWebContentsAtForInsertion` / `InsertWebContentsAt`: no reload, no window.
- **The app** stays Drift's Swift app. Chromium's browser process starts through a
  `ChromeMainDelegate` subclass and a `ChromeBrowserMainExtraParts` that hands control to Drift
  once the profile is ready, much as `DriftCEFRuntime initialize` and `runMessageLoop` do now.
- **The API** Swift sees stays `DriftCEF.h`'s shape, renamed `DriftEngine.h`, so `BrowserManager`,
  `PageEngines` and the rest change little. `PageEngines` already switches between CEF and WebKit
  per page, which is where the new engine comes in during the move.

### The bridge, by area

`Sources/DriftCEF/DriftCEF.mm` (3,938 lines) and its header, mapped to Chromium:

| Area | Today (CEF) | On Chromium |
|---|---|---|
| Page creation, hosting | `CefBrowserView` + `CefWindow` per tab, views moved into the card | `WebContents::Create`, native view in the card; Browser per Drift window |
| Navigation, title, URL, loading, favicon, theme colour, status | `CefLoadHandler`, `CefDisplayHandler` | `WebContentsObserver`, `WebContentsDelegate`, `favicon::FaviconDriver` |
| New tabs, popups, Peek, split, handoff | `OnBeforePopup`, `OnOpenURLFromTab`, CEF chrome delegate patches | `WebContentsDelegate::AddNewContents` / `OpenURLFromTab` on Drift's Browser delegate |
| CDP (`sendDevToolsMethod`, isolated worlds, the `Drift` domain) | `CefBrowserHost::SendDevToolsMessage` | `content::DevToolsAgentHost::GetOrCreateFor(contents)->AttachClient`; `Drift` domain as a `//chrome` protocol handler |
| DevTools, docked and undocked | Chrome's `DevToolsWindow` inside the CEF window | docked: Drift's frontend on `DevToolsUIBindings` in a window over the card's dock; undocked: `DevToolsWindow` |
| Downloads | CEF download handler + patch for pages without a CEF browser | `DownloadManagerDelegate` from `//chrome` with Drift's destination callback |
| Permissions, media capture | `CefPermissionHandler` | `permissions::PermissionRequestManager` with Drift's prompt (`PermissionPrompt::Delegate`) |
| Find, zoom, print, mute, fullscreen | `CefBrowserHost` calls | `find_in_page::FindTabHelper`, `HostZoomMap`, `printing::PrintViewManager`, `WebContents::SetAudioMuted`, `ExclusiveAccessManager` |
| Picture in Picture | CEF + `auto-pip-tab-hidden.patch` | `PictureInPictureWindowManager`, auto PiP tab helper without the patch's CEF parts |
| Context menus | CEF menu model, Drift's items | `RenderViewContextMenu` subclass |
| Extensions, side panels, action popups | CEF Chrome style + 13 patches | Native: `TabStripModel`, `ExtensionsToolbar` replaced by Drift's own UI over `ExtensionActionManager`; popups as `ExtensionViewHost` NSViews |
| Profiles, incognito | `CefRequestContext` per profile path | `ProfileManager`, `Profile::GetPrimaryOTRProfile` |
| Content blocking, HTTPS-only, secure DNS, prefs | Request handlers, prefs through CEF | `URLLoaderThrottle` / declarative rules, Chrome prefs directly |
| Process events, memory | CEF process callbacks | `RenderProcessHostObserver`, `performance_manager` |
| Message loop, quit | `CefRunMessageLoop`, `DriftQuitMessageLoop` hanging up the CDP pipe | Chrome's own loop and `chrome::AttemptExit` |

### The 28 CEF patches

- **Go away (12)**, being CEF's own gaps: `downloads-without-cef-browser`, `extension-popup-browser-info`,
  `extension-tab-activate`, `extension-tabs-create`, `page-activate`, `translate-ui` (its CEF
  delegate half), `cors-origin-header`, `audible-state`, `extension-install-ui-null-tab`,
  `extensions-normal-windows`, `extension-popup-no-popout-wait`, `context-menu-embedded-view`.
- **Move into Drift's own code (5)**, now that Drift is in Chromium's tree and can implement the
  interfaces instead of patching around CEF: `blocked-popups` (popup blocker observer),
  `freezing-vote` (the `Drift` CDP domain, a protocol handler), `extensions-action-updates`
  (Drift's extension UI reads `ExtensionActionManager` directly, no CDP), `extension-side-panels`,
  `speech-on-device`. Translate's bar, the Chrome half of `translate-ui`, goes the same way.
- **Stay as patches to Chromium (11)**: `fingerprinting-protection`, `extensions-manifest-v2`,
  `extension-profiles`, `extension-reload-location`, `extension-trigger-action-null-checks`,
  `auto-pip-tab-hidden`, `gcm-enabled`, `keychain-service-name`, `safe-browsing-update-interval`,
  `settings-no-on-startup`, `webauthn-keychain-access-group`. Each is checked again on 158 when
  ported; some may have landed upstream.

## Build

`scripts/fetch-chromium.sh` checks out Chromium at the pinned Chrome stable tag
(`CHROMIUM_VERSION`, default `chromium/VERSION`) into `~/chromium.noindex` with depot_tools, about 60 GB without
history. `scripts/build-chromium.sh` links `//drift` (this repo's `chromium/` folder) into the
checkout, applies `chromium/patches/`, and builds with:

```
is_official_build = true
is_debug = false
proprietary_codecs = true
ffmpeg_branding = "Chrome"
enable_nacl = false
symbol_level = 1
```

A clean build takes several hours on an M-series Mac and about 80 GB more; ninja then rebuilds
only what changed. The output is `Drift Engine.framework` and helper apps, laid out where
`build.sh` puts CEF's today, so packaging, signing and Sparkle change little. CI can't build
Chromium on hosted runners in reasonable time: releases build on a Mac and publish the framework,
as `publish-cef.sh` does for CEF.

Following Chrome: each stable update is a new tag, `fetch-chromium.sh` again, patches rebased,
`build-chromium.sh`. No waiting for a CEF branch.

Following Chrome automatically: `.github/workflows/engine-watch.yml` runs daily and compares Chrome
stable for Mac (versionhistory.googleapis.com) with `chromium/VERSION`, the release the engine
builds. A newer build of the same milestone (a security update) is committed to `chromium/VERSION`
("Engine: follow Chromium stable <ver>") and the Engine workflow is started with
`engine-<ver>-drift<N+1>`, unless an Engine run is already running or queued or that release
exists. When the engine publishes, its last step commits `scripts/fetch-engine.sh` pointing at the
new release and SHA-256 ("Engine: use <release>"); cutting a Drift release stays manual. A new
milestone isn't built: the watch opens one issue, "Chromium <major> stable is out: patches need
porting", and the patches are ported by hand.

## Phase 1 results (15 Nov 2026)

Chromium 159.0.8154.34 builds with `scripts/build-chromium.sh` and Drift's start-up part
(`chromium/browser/`, `chromium/patches/0001`). With `--no-startup-window --drift-test-page=<url>`
it shows the page as the WebContents' own NSView in a plain window: DevTools lists it as a page
that is no Chrome tab, it lays out at the window's size (1200×800 at 2×), scrolls and draws.

Memory, 20 pages of `Tests/Fixtures/Pages/page.html`, each shown once (`--drift-test-pages=20
--drift-test-cycle`), then 12 s to settle, `footprint` per process, two runs:

| | CEF, Chrome window per tab | CEF, Alloy | Chromium, no window |
|---|---|---|---|
| Browser process | 222 MB | 147 MB | ~70 MB |
| GPU process | 386 MB | 235 MB | ~183 MB |
| Renderers | 682 MB | 679 MB | ~438 MB |
| Total | 1,340 MB | 1,111 MB | ~717 MB |

Not like for like in one way: the test app has none of Drift's own UI, which the CEF numbers'
browser process includes (the Alloy browser process, 147 MB, is Drift plus a thinner CEF). Even
with that counted, the GPU and renderer numbers, where Drift's UI isn't, are about half.

Notes for later phases: a fully covered window gets no frames on macOS (no display-link callbacks),
so tests that need pages to draw run with `--disable-gpu-vsync --disable-frame-rate-limit`, or
with the window on screen.

## Phase 2a: Drift's page class on Chromium (19 Nov 2026)

`chromium/engine/DriftEngine.h` is DriftCEF.h's `DriftBrowser` for plain pages, with the same class,
method and delegate names; `chromium/browser/drift_browser.mm` implements it on a WebContents whose
NSView sits in `containerView`, the hosting Drift already uses without the Chrome engine
(`hostWindow` is nil). `chromium/patches/0002` exports the class from the framework, so the Swift
app can link to it (`nm` lists `_OBJC_CLASS_$_DriftBrowser`).

`--drift-test-browser=<url>,<url>` drives it as BrowserManager would: load, load another, Back. Its
log has every event Drift needs for a plain page, in order: loading and Back/Forward, the commit,
the address, the title, and the finished load with its HTTP status.

## Phase 2b: Drift starts Chromium

The app inverts: Chromium's `ChromeMain` owns the run loop, the NSApplication and its delegate,
and Drift runs inside it. The plan, from what the 158 source does:

1. **Entry.** `main.swift` stays. On this engine `DriftCEFRuntime initialize…` records the paths
   and switches, and `runMessageLoop` calls `ChromeMain` with `--user-data-dir` (Drift's Chromium
   folder), `--no-startup-window` and the locale. It returns when Chrome quits.
2. **NSApplication.** Chrome makes a `BrowserCrApplication` unless one exists
   (`chrome_browser_application_mac.mm`). `DriftApplication` becomes its subclass, exported from
   the framework and made by `main.swift` before `ChromeMain`, as today.
3. **App delegate.** Chrome's `AppController` makes itself `NSApp.delegate` on first use
   (`app_controller_mac.mm`), and Chrome finds it there. A patch lets it hand the calls Drift
   handles (finished launching, should terminate, open URLs, reopen, dock menu, became active) to
   Drift's AppDelegate, registered through the engine API, and leaves Drift's main menu in place.
4. **Start-up hook.** Drift's `bootstrapIfNeeded` runs from `DriftBrowserMainExtraParts`
   `PostBrowserStart`, once the profile exists, instead of from the first run-loop turn.
5. **Bundle.** Drift.app carries Chromium's framework and helper apps (renamed for Drift) in
   place of CEF's and DriftHelper. A `DRIFT_ENGINE=chromium` build of `Package.swift` links them.
6. **The rest of DriftCEF.h.** Until phase 3 fills them in, its other methods are stubs that log
   once, so Drift runs with plain pages.

Done when Drift itself starts on Chromium with its sidebar and tabs, and the 20-tab measurement
runs again with Drift's own UI counted.

## Phase 2b results (19 Nov 2026)

Drift itself runs on Chromium's engine: `scripts/build-drift-chromium.sh` builds
`build/Drift-Chromium.app` (Chromium's bundle, Drift's executable and resources), which opens
Drift's own window, sidebar and tabs; pages load in its tabs with their titles, and it quits
cleanly. `DRIFT_APP=build/Drift-Chromium.app scripts/scenario.sh chromium-engine-smoke` checks it.

How it starts, as planned above:
- `DriftApplication.shared` makes `DriftCrApplication`, Chrome's `BrowserCrApplication` with Drift's
  part: it keeps Drift's AppDelegate beside Chrome's AppController (`patches/0003` hands it reopen,
  links from other apps, the dock menu and finished launching), and asks it before quitting.
- `+[DriftCEFRuntime runMessageLoop]` calls `ChromeMain` with Drift's data folder and switches.
  Drift's pages close before Chrome tears its profiles down.
- All of DriftCEF.h exists on the engine (`patches/0002` exports its five classes): what isn't
  ported yet is a stub from `engine/generate_stubs.py` that logs once ("not ported yet") and
  returns an empty value. 94 of them at this point, phase 3's list.
- Swift finds the app through `AppDelegate.current`, not `NSApp.delegate`.

Memory, `scripts/scenario.sh mem-20-tabs` (20 tabs of the fixture page, each shown once, 12 s to
settle, footprints from the scenario's perf.json), Drift's own UI included in both:

| | CEF, Chrome window per tab | Chromium engine |
|---|---|---|
| Browser process | 229 MB | 137 MB |
| GPU process | 387 MB | 213 MB |
| Renderers | 680 MB (21) | 487 MB (24) |
| Utility | 50 MB | 25 MB |
| Total | 1,346 MB | 862 MB |

36% less. One caveat: content blocking, extensions and the other stubbed features add nothing yet
on the Chromium side; with no extensions installed and a fixture page with nothing to block,
they should add little here.

## Phase 3 progress

Ported (1 stub left, `+spikeChromeWindowWithURL:handler:`, an old experiment; `engine/generate_stubs.py` lists them):
- **DevTools messages** (`-sendDevToolsMethod:`): each page's own DevTools session, trusted as
  CEF's client is; replies to their callers, events to `devToolsEventHandler`. Drift's own
  `Drift.*` methods are answered by the engine (`browser/drift_page_methods.cc`, from
  `scripts/cef-patches/freezing-vote.patch`): `getHistory`, `restoreHistory`, `load`, `discard`.
  Freezing waits for Chrome's tab helpers on Drift's pages.
- **Tab history across a relaunch**: a page made with a saved back and forward list restores it
  before it loads, scroll positions included, and tells the delegate how many entries.
- **New tabs and popups**: Cmd-click and the like ask the delegate for a new tab; window.open and
  target=_blank go to the popup host Drift gives, which adopts Chromium's page so window.opener
  holds. A DriftBrowser made without an address makes its page on its first load.

- **Chrome's page helpers**: Chrome 158 attaches tab helpers through a tab's TabFeatures, which
  Drift's pages don't have; the engine attaches the ones it needs itself. Every page already has
  Chrome's "universal" observers (a performance manager page node, extensions' observer).
- **Find in page** on Chrome's FindTabHelper, results to `didFindMatches:activeMatch:`.
- **Favicons** from Chrome's favicon driver to `didLoadFavicon:forURL:`.
- **Tab freezing**: Drift's freezing vote and the page's freezing state, as the CEF patch had them.

- **Downloads**: Chrome's download manager saves them to its download folder; each one's progress
  goes to the page that started it, and `+controlDownload:action:` pauses, resumes or cancels.
  Drift's handler (`+setDownloadDestinationHandler:`, its save panel and Tidy Downloads' names)
  picks the path: `patches/0004` asks it once Chrome has settled its own, before reserving it.
- **Permission prompts**: Chrome's PermissionRequestManager on each page, with Drift's sheet as its
  prompt; camera and microphone go through Chrome's capture dispatcher. Chrome holds a request
  while its page is hidden, so Drift hears of it when the tab comes back rather than at once (its
  "waits for its tab" state shows late): to align.
- **Chromium's log** goes to Drift's `chromium.log` as CEF's did, or to stderr with
  `DRIFT_ENGINE_LOG_STDERR=1` (once ChromeMain starts, Chrome would otherwise write it to
  `chrome_debug.log` in the profile).
- **A tab for each page** (`browser/drift_tab.cc`): Chrome 158 makes most tab helpers for a
  `tabs::TabInterface` rather than a WebContents. `DriftTab` is one for each of Drift's pages,
  registered on its WebContents as Chrome's own tabs are, with no browser window, tab collection
  or TabFeatures (Drift's tabs are in Drift's sidebar). It carries Chrome's pop-up blocker now;
  more of Chrome's per-tab helpers can hang off it the same way.
- **Page state**: sound playing (`isAudible`, `didChangeAudible:`), camera and microphone in use
  (Chrome's capture indicator), element fullscreen (`didChangeFullscreen:`, `-exitFullscreen`).
- **Settings in Chromium** (`browser/drift_settings.mm`): HTTPS-Only Mode and the website
  appearance in each profile, secure DNS in Local State with its change handler, and Chromium's
  strings for Drift's menus.
- **Isolated-world scripts** (`-evaluateInIsolatedWorld:params:completion:`), as CEF's bridge
  does them over the page's DevTools session: Drift's tab sleep check, among others.
- **Tab sleep**: each DriftTab marks its page a tab to Chrome's performance manager, as Chrome's
  TabFeatures do; discarding a page CHECKed without it.
- **Drift's page scripts** (`+setDocumentStartScript:isolatedScript:world:`): installed on every
  page as it's made, over its DevTools session, as CEF's bridge does.
- **Keys**: Drift's reserved shortcuts before the page sees them (`handleKeyEvent:`), the rest
  once the page leaves them (`handleUnhandledKeyEvent:`), from Chrome's keyboard hooks.
- **Smaller page signals**: the address a navigation is heading to and how many started
  (`navigatingURL`, `navigationStarts`), theme colour, the link under the pointer, page focus.
- **Ad and tracker blocking**: `patches/0006` puts Drift's URLLoaderFactory
  (`browser/drift_content_blocker.cc`) in front of each document's subresource requests, from
  ChromeContentBrowserClient::WillCreateURLLoaderFactory, where Chrome's extensions hook in too.
  It cancels third-party requests to listed domains with ERR_BLOCKED_BY_CLIENT, deciding by the
  tab's top-level page at request time, with the same rules and list code as CEF's bridge
  (`engine/DriftContentBlocker.h`, shared). The runtime's list and switch methods are CEF's.
- **Picture in Picture**: a page gets it only through its WebContentsDelegate, which hands the
  video to Chrome's window manager; entering and leaving reach Drift, and so does playback.
  Drift's own Picture in Picture chrome (PictureInPictureChrome) adopts Chromium's video window as
  before, and `+floatOverFullScreenSpaces:` keeps it on every Space, other apps' full-screen ones
  included, as CEF's bridge did. Request, toggle, skip and close run CEF's scripts over DevTools.
- **Chromium's switches**: the engine starts Chromium with CEF's (profile Default, no crash
  bubbles, autoplay policy, no local IP over mDNS, in-place discarding, the trusted Picture in
  Picture strip, the webRequest proxy, Kerberos hosts from policy), less what only Chrome-style
  windows, extensions and the DevTools pipe need. WebRTC's IP policy is set on each profile.
- **Smaller**: the page's connection (`sslStatus`), profile preferences, the live page count,
  `isPageWindow:` and `isExtensionWindow:` (none on this engine yet).
- **App links**: a new tab or window at another app's address (spotify:) goes to Drift's
  handler before any tab (#207). An app address a page navigates to in place is still to come.
- **Renderer events** for Drift's performance recorder: terminated (with how), unresponsive,
  responsive, a failed main-frame load (its net error), with the site's host but never a URL.
- **Browser fetches** (`+fetchURL:`, `+fetchPluginURL:`, which stops at a redirect) with the
  profile's cookies, on Chrome's SimpleURLLoader; `+endIncognitoSession` drops the
  off-the-record profile; `closedByPage`.
- Picture in Picture's request lends the page a user gesture only once it found a video:
  a gesture lets a page open pop-ups for a few seconds (blocked-popups caught it).
- **Notes** (https://notes.drift/): Drift's factory from `patches/0006`, now also on each
  navigation, answers Notes' page and requests itself (`browser/drift_notes.mm`, CEF's handler:
  the page with the saved text, `/text`, `/save`, `/settings`, the per-launch token). On a
  navigation the factory blocks listed subframes, never a page's own load.
- DevTools replies keep "/" as Chromium writes it (NSJSONSerialization escaped it as "\/").
- **DevTools** (`browser/drift_devtools.mm`, `browser/drift_devtools_frontend.mm`): a tab's
  inspector is docked in Drift's card, as CEF's Alloy pages had it: Drift's own frontend page
  (Chrome's DevTools app on Chrome's DevToolsUIBindings, attached to the tab) in a borderless
  window that Drift hangs over the dock beside the page (`devToolsHostViewForBrowser:`,
  `browser:didCreateDevToolsView:`). CEF's frontend hooks run in it: the close button (the dock
  has no title bar) and the panel shown (`devToolsShowsPanel:`, read once Chromium 158's tab bar
  settles). Pages Drift gives no dock get Chrome's DevToolsWindow. Inspect at a point, close, `devToolsWindow`, Drift's panel actions (console,
  network, elements, the element picker) and scripts in the frontend work as CEF's did. The
  **browser-level channel** (`+sendBrowserDevToolsMethod:`, the `sessionID` variant, the event
  handler) is a trusted client on Chrome's browser target, where CEF had a pipe on fds 3/4;
  Extensions.triggerAction is allowed there. **Chrome's commands**: Cast… (its dialog over the
  page) and the Task Manager. Chrome's first window on this engine is a DevTools one, so: Drift
  holds Chrome's keep-alive and its profile's (`kAppWindow`) until it quits, or closing that window
  quit Chromium or destroyed the profile under Drift's pages; and `patches/0007` skips
  AppController's Bookmarks menu, which Drift's menu bar doesn't have (it CHECKed).
  To look into: after DevTools close, two renderer processes stay until quit, with no page or
  target in them (devtools-close-tab counts them).
- **Extensions, the bridge's part** (`browser/drift_extensions.mm`): Drift's unpacked extension
  folders go on Chromium's command line, each loading only in the profiles Drift lists for it
  (`patches/0008`, CEF's extension-profiles patch, as `--drift-load-extension-profiles`).
  `extensions.settings` is read live and watched for Drift's extension list. Manifest V2
  extensions stay installable and on (`patches/0009`, CEF's patch). An extension's side panel
  page has Chrome's side panel view type and no tab. Still to come with phase 4: showing side
  panels in Drift's UI, `chrome.tabs.create` (`+setExtensionTabHandler:`) and the other pieces
  that need Chrome's tab model (extension-side-panel, extension-tabs-create,
  site-controls-no-extensions).
  The browser-level channel's replies are written as CEF's pipe gave them ("/" as "\/").
  Drift-Chromium.app carries Chromium's bundle identifier for now, so any running Chromium makes
  Drift think another Drift has its data folder (unpacked-extension-copy then skips its check):
  Drift's own identifier comes with packaging.
- **Agent pages** (an MCP client's windowless tabs): never in a window, kept drawing at 1280×800
  while hidden (a capturer on the page), so screenshots work. Their alert(), confirm() and prompt()
  return at once, file dialogs cancel, camera and microphone are refused and other permissions
  turned down without asking (no permission manager), no right-click menu, no ad blocking.
  Downloads: only the one the MCP client asks for, to its path, stopped past 64 MB; a download the
  page starts itself is cancelled (Drift's destination hook, `patches/0004`). Drags an MCP client
  starts are held from `Input.dragIntercepted`. `currentURL` is the address on its way before the
  first commit, as CEF gave it. Tests/mcp_agent.py, mcp_integration.py and mcp_extended.py pass
  on Drift-Chromium.app (mcp_agent's "refusing an agent closes its connection" timed out once in
  four runs: Drift's prompt, not the engine).
- **Right-click menus** (`browser/drift_menu.mm`): Chrome's own menu with Drift's changes (CEF's
  MakeArcMenu): Drift's Open Link in New Tab (title and background from Drift), Split View and
  Little Window, Capture Image…, the image search item, no QR code; New Window, Incognito Window,
  View Source and Inspect go to Drift's. `patches/0010` hooks Chrome's RenderViewContextMenu
  (Drift's item ids 44500–44599). `suppressesContextMenu` and `+runNextPageMenuCommand:` (a short
  list of IDC names) work; view-source-page-menu passes.
- **JavaScript dialogs** (`browser/drift_dialogs.mm`): alert(), confirm(), prompt() and "Leave
  site?" show as a sheet on the page's window (Chrome's own are tab-modal views hung from a Chrome
  window). They stay answerable over DevTools (Page.handleJavaScriptDialog, MCP's page_dialog).
  Before this, with DevTools' Page domain on for Drift's start scripts, a page's alert() waited for
  good. page-dialogs passes.
- **File pickers**: Chrome's FileSelectHelper on the page's window. Not checked on screen yet:
  Chrome turns the picker down while the window is covered (WebContents occluded), which is how
  scenarios run Drift, so page-dialogs can't open one.
- **Fingerprinting protection** (`patches/0011`, CEF's patch, renamed to Drift): canvas, WebGL and
  offline audio noise and 8 cores, live in open pages through Chrome's PrefsTabHelper, which each
  page now has. Chrome 158 renders offline audio in chunks: the noise goes in per chunk.
  fingerprinting-protection and fingerprinting-switch pass.
- **A second launch** (`patches/0012`): its http, https, drift and file addresses go to Drift's
  relaunch handler instead of a Chrome window. Not exercised by a scenario.
- **Chrome's own windows** (`browser/drift_windows.mm`): Chromium still makes normal windows for
  an extension's chrome.tabs.create or windows.create and pages extensions open after loading.
  Each one is kept transparent, its tabs go to Drift (the extension tab handler adopts the page;
  otherwise the stray page handler gets its address; Chrome's empty new tab page just closes) and
  it closes. Popup windows stay Chrome's. DevTools windows start where Drift's start handler says,
  with no macOS animation (#354), and `pageWindowsReadout` counts them (page windows don't exist
  on this engine, so page-windows-open-on-drift's page counts stay 0).
  **Phase 4**: Extensions.triggerAction (an extension's toolbar button) needs a Chrome browser
  window holding the tab, so Drift falls back to the extension's page; extension-tabs-create fails
  there. Drift's pages on Chrome's tab model fix that and chrome.tabs together.
- **Pop-up blocking**: Chrome's blocker on each page; `patches/0005` (from CEF's blocked-popups
  patch) tells Drift when a page's list changes, and Drift's toolbar and sidebar show it.
- **Page background colour** (CEF's probe script, after each load), **printing** (the macOS print
  dialog), the **pop-up setting** per site. Chrome's pop-up blocker on Drift's pages is to come.

Scenarios passing on `DRIFT_APP=build/Drift-Chromium.app`: chromium-engine-smoke, page-chat,
page-history-relaunch, find-selection, same-host-favicons, battery-freeze, download-actions,
blocked-popups, silent-media-sleeps, secure-dns-default, website-appearance, switch-appearance.
app-shortcuts, auto-theme, tab-sleep-probe, copy-picked-links,
horizontal-tabs, content-blocking, pip-drop-corner, pip-leave-tab, pip-never-key, pip-shortcut,
pip-title-strip, external-app-links, notes-page, chromium-devtools,
manifest-v2-extensions, extension-lifecycle, extension-dialogs, unpacked-extension-copy,
view-source-page-menu, page-dialogs, fingerprinting-protection, fingerprinting-switch. fullscreen needs the whole screen (DRIFT_SCENARIO_SCREEN=1) and hasn't run.
tidy-downloads fails on the CEF build too (not the engine's: Drift's handler is asked and answers). ask-on-page works but
its snapshot differs by its native Ask button: AppKit draws it a little narrower in the Chromium
bundle, to look into with the bundle's Info.plist.

## Phase 4 progress

- **Each Drift window's tabs in a Chrome Browser** (`browser/drift_window_tabs.mm`,
  `browser/drift_browser_window.h`): one Browser per Drift window and profile, made with Drift's
  own BrowserWindow (from Chrome's TestBrowserWindow; `patches/0013` lets a real build pass one)
  and kept out of session restore. A page's WebContents goes into its window's tab strip once its
  view is in that window, and moves strips with the page, without a reload. While a page is in a
  strip, the strip owns its WebContents (Chrome's TabModel replaces Drift's DriftTab), and Drift's
  WebContentsDelegate stays the page's. The page showing is the strip's active tab. Agent pages
  and side panels never join a strip. Browsers live in their profile's BrowserManagerService, as
  Chrome's do; Drift drops them (pages back to their DriftBrowsers) when Drift quits, since
  Chrome's own close would wait on beforeunload answers that go to Drift's delegate.
- **chrome.tabs**: an extension's chrome.tabs.query lists Drift's tabs, the one showing active;
  chrome.tabs.create makes a Drift tab (the extension tab handler's host adopts the page where
  Chrome put it, in the strip), and the tab id it returned still finds it (#292). New scenario
  chromium-extension-tabs.
- Chrome code that assumes a BrowserView turns up as Drift's Browsers meet it: `patches/0014`
  (Reading Mode's side panel controller, on a tab leaving a strip), `patches/0015` (the New Tab
  Page's footer and promos), `patches/0022` (toasts, which have no anchor without one). Chrome's
  own empty tabs it adds to a Drift window close at once.
- **SidePanelUI** (`browser/drift_side_panel_ui.mm`): each Drift Browser has its own, registered
  where Chrome looks it up (the Browser's unowned user data), so Chrome code that asks for one
  unchecked no longer crashes: its commands for Bookmarks, History, Tabs from Other Devices,
  Comments and Reading List, and the Reading List toast. An extension's entry goes to Drift's
  panel as `patches/0016`'s requests do (that patch stays: it also covers a panel opened for a
  tab in the background); Chrome's own panels aren't Drift's and stay shut. New scenario
  chromium-side-panel-commands.
- **Infobars** (`browser/drift_infobars.mm`): Chrome adds infobars to a tab's infobar manager and
  draws them in its BrowserView, which Drift's Browsers don't have, so none showed: an extension
  could debug the browser (chrome.debugger, the Playwright MCP bridge) without the user hearing.
  The engine draws each confirm bar (icon, message, link, buttons, ✕) at the top of the page's
  container and the page's view below them; a press does what Chrome's ConfirmInfoBar does.
  Drift's `pageInsets` readout measures the page in its container and lists the bars, and
  `pressInfoBar=<title>` presses a bar's button in place. New scenario chromium-infobars.
- **Toolbar actions** (`browser/drift_actions.mm`): Drift's toolbar sends Extensions.triggerAction
  as with CEF, and the engine answers it (Chrome's own needs its toolbar): Chrome's
  ExtensionActionRunner on the tab (activeTab granted, chrome.action.onClicked), and the action's
  popup in a borderless window of Drift's with Chrome's bubble margin, sized by the page
  (auto-resize), which ExtensionPopupWindow finds by its identifier and frames under the button.
  A popup's downloads are its tab's. `isExtensionWindow:` answers for an extension's popup window
  (windows.create type popup). extension-lifecycle, extension-tabs-create,
  extension-popup-download and extension-popup-space pass; the popup fullscreen ones need the
  whole screen and haven't run.
- **Side panels and live actions** (`browser/drift_extension_events.mm`): Drift turns on
  Extensions.setActionUpdatesEnabled as with CEF, and the engine answers it: Extensions.actionUpdated
  carries an extension's own icon, title and badge for every tab or one (#106, from CEF's
  extensions-action-updates patch), and Extensions.sidePanelRequested each side panel open, toggle
  or close (`patches/0016`, CEF's extension-side-panels patch, hooks Chrome's side panel
  utilities), with the panel's page for that tab. A side panel action toggles its panel, as
  Chrome's toolbar does. extension-side-panel passes.
- **chrome.action.openPopup()** (an extension opening its own popup, 1Password's inline menu):
  `patches/0017` gives Drift's handler the request first, and the engine shows the popup over the
  window's active tab in its popup window. Drift's windows tell their Browsers when they come to
  the front and leave it (BrowserActiveStateManager), which "the current window" goes by. Chrome
  only opens it for the window in front, so chromium-extension-open-popup needs the screen and
  hasn't run; posting Drift's window's key and main notifications from lldb showed Chrome's
  AppController copes with a Drift Browser becoming main.
- toolbar-pinned-extensions differs only by its snapshot widths.

## Phase 5 progress

- **Drift's identity** (`patches/0023`, `scripts/build-drift-chromium.sh`): Chromium builds under
  Drift's branding, so the engine is Drift.app with Drift Framework.framework and the
  Drift Helper (…).app helpers (Chrome finds them by those names, compiled in), identified as
  dev.drift.native and dev.drift.native.helper… as the CEF build's are. The bundle carries
  Drift's own Info.plist (name, version, usage strings, link and file types, its principal
  class) with the keys Chrome's adds for the engine (the allocator's `LSEnvironment`, the GPU's
  eject policy, download quarantine, App Transport Security, web authentication sessions,
  Bonjour); the Alerts helpers show as Drift in Notifications. `DRIFT_BUNDLE_ID` moves the app
  and its helpers to one's own App ID.
- **Signing and passkeys**: ad-hoc by default; with `DRIFT_SIGN_IDENTITY` the hardened runtime,
  timestamps and Chromium's process entitlements on the helpers, and with
  `DRIFT_PROVISIONING_PROFILE` the profile embedded and its grants claimed: the Touch ID keychain
  group `<app id>.webauthn` (which `patches/0018` reads), iCloud Keychain passkeys once Apple
  approves the entitlement, iCloud sync. Both builds take that from `scripts/drift-entitlements.sh`.
- **Releases** (`scripts/release.sh`): each CPU's Drift.app comes from `scripts/build.sh`, which
  builds it around the engine with `scripts/build-drift-chromium.sh`, then signs, notarizes and
  packages it. Drift is Apple silicon only (22 Nov 2026): no Intel engine or release. Drift has had no
  updater since 24b8c61, so the plan's Sparkle step is gone and releases write no appcast. An
  ad-hoc release-shaped build verifies (also from its zip) and passes chromium-engine-smoke; the
  DMG step wasn't run (dmgbuild isn't installed here).
- Drift's executable carries the SDK it was built with, as `scripts/build.sh` stamps it, so AppKit
  draws today's controls (ask-on-page's Ask button differed by that alone). The toolbar
  snapshots that are 4 pt wider than their references (developer-bar, localhost-developer-mode,
  toolbar-pinned-extensions) are the same on CEF: Drift's layout moved since they were recorded
  on 11 Nov, not the engine.

- **The whole suite on this engine** (22 Nov 2026): 151 scenarios, each failure rerun on CEF to
  tell the engine's from Drift's own. Fixed on the engine's side:
  - chrome://settings crashed at every load: SettingsUI reads Chrome's autofill client, which
    Chrome's tabs get from TabFeatures; every Drift page now gets one (accept-languages,
    page-history-webui, settings-on-startup). `patches/0024` hides On startup, as on CEF.
  - Chromium's own builds apply `fieldtrial_testing_config.json`, Chrome's experiments under
    test. Its TransientKeepAlivePolicy kept every renderer for reuse, so slept tabs' renderers
    and closed tabs' stayed (sleep-tabs, fifty-tabs). The engine is built with
    `disable_fieldtrial_testing_config` (scripts/build-chromium.sh), and runs Chromium's
    defaults as Chrome's branded builds do. That also brought back Chromium's dangling pointer
    check, which caught docked DevTools closing after their page (devtools-close-tab).
  - A page put in a window already covered stayed "visible" without drawing: Chromium works
    out occlusion only when a window moves or reorders. Drift asks its occlusion checker for a
    pass when a page joins a window, so the page goes hidden, as Chrome's tabs and CEF's pages
    do (strip-page-size). Until its first frame such a page takes no input (paint holding, 4 s):
    scenarios run behind other apps, so link-option-click-split waits for it. After a burst of
    resizes a hidden page keeps its last size until it shows (strip-toggle-burst, behind other
    apps only).
  - New tabs take the spare page again (`-prepareSpare`: its WebContents with nothing loaded).
  - `requires cef` skips the scenarios about CEF's page windows (page-windows-open-on-drift,
    debugger-infobar); permission-waits-for-its-tab checks what both engines do, as Chromium's
    PermissionRequestManager holds a background tab's request itself.
  - With occlusion working, a covered window's page is OCCLUDED, and WebAuthn wants a visible
    page (Chrome's IsFocused), so passkeys runs with Chromium's test switch
    `--disable-backgrounding-occluded-windows`. Someone signing in sees the page, so it is visible.
  - The rerun: 101 pass, 10 need the whole screen or are CEF's, 40 fail, every one also on CEF
    (removed features' scenarios, stale snapshots, Drift-side timing) except strip-toggle-burst.
    Their triage is below (Drift's own UI).

- **CEF removed** (22 Nov 2026): `Package.swift` builds Drift against the engine's Drift Framework
  only; the CEF bridge (`Sources/DriftCEF`, 3,938 lines), its helper, CEF's scripts, its 28 patches
  and the CEF update workflow are gone. `scripts/build.sh` and `scripts/dev.sh` build around the
  engine: the Chromium checkout's, or without one the published engine (`scripts/fetch-engine.sh`
  into `vendor/engine-arm64`, its SHA-256 checked), which `scripts/publish-engine.sh` uploads as an
  `engine-*` pre-release; CI caches it. Of the 11 CEF patches meant to stay, three hadn't come
  along: Drift's own keychain item for the profile's encryption key (`patches/0025`; stock
  Chromium's is every Chromium-based app's, and a profile from the CEF build would have lost its
  cookies and passwords), Safe Browsing's daily list updates (`patches/0026`, with
  `GOOGLE_API_KEY` set from Info.plist) and a command-line extension's reload (`patches/0027`);
  `gcm-enabled` only undid CEF's own stub, and the DevTools null checks are upstream in 158.
- **No page windows**: `hostWindow`, `-browser:didCreateHostWindow:` and Chrome-style hosting left
  the engine's interface, and with them Drift's code for CEF's page windows (placement, corners,
  embedding, focus rules, the hidden-frame release of #195/#261). Two features had silently
  depended on them: an extension's side panel drew nothing (its page is now put in the panel), and
  ⌥⌘I in a Peek only opened DevTools. A layout pass also took the keys from a focused page.
- **Seen on screen** (22 Nov 2026): the CEF-free build, a test copy on a scratch profile, captured
  from its window: the sidebar, toolbar and window draw as designed, a page draws in front, and an
  extension's side panel shows its page (it drew nothing before 4366cea). A page in a window covered
  by other apps draws nothing until shown, as Chrome's do. Not checked: Picture in Picture over a
  full-screen app by eye (its scenarios pass), and a profile from the CEF build (cookies and
  passwords under DriftSafeStorage, patches/0025), left unverified at the owner's choice.
- **The screen scenarios** (22 Nov 2026, the Mac idle): all seven pass. An extension's popup window
  opened over a full-screen Drift joins its Space (`browser/drift_windows.mm`); scenarios that take
  over the screen now run Drift in front. The engine with it is engine-159.0.8154.34-drift2.
- **The suite without CEF** (22 Nov 2026, build/Drift.app from scripts/build.sh): 110 pass, 7 need
  the whole screen, 6 fail. command-bar-notice and extension-popup-space pass alone (they failed while
  test builds ran beside them); settings-close-shortcut and start-on-new-tab need Drift's window to be
  key, and fail the same way on the 21 Nov build while the Mac is in use; sidebar-parity's dark icons
  and toolbar-chrome's sidebar button are known flaky snapshots. `scripts/test.sh` passes.
- **Hiding and showing tabs quickly** (sidebar-toggle-burst, strip-toggle-burst): each burst leaves
  Chromium at a width from partway through the slide; Drift's stale-size check, which never ran on
  this engine until it found the page's view in the card, makes the page draw at its size again.

## Drift's features on the new engine

The move swaps the web engine under Drift; Drift's own features are its Swift code and come along
unchanged, but every one has to be seen working on Chromium before CEF goes. Each group below is
covered by the scenarios named (Tests/Scenarios), run on `DRIFT_APP=build/Drift-Chromium.app`.
✓ passes, ✗ fails, ○ not run yet, ◐ needs the whole screen, – not for this engine.

**Engine-level: Drift asks the engine for these, so each needs porting as well as checking.**

| Feature | Scenarios | Status |
|---|---|---|
| Pages, tabs, history across relaunch, popups, new tabs | chromium-engine-smoke ✓, page-history-relaunch ✓, blocked-popups ✓, new-tab-spare ✓, back-to-referrer ✓, page-history-webkit ✓, page-history-webui ✓, slow-first-response ✓, strip-page-size ✓ | ported |
| Tab sleep and freezing, memory | tab-sleep-probe ✓, battery-freeze ✓, silent-media-sleeps ✓, sleep-tabs ✓, memory-stages ✓, fifty-tabs ✓, mem-20-tabs (measured) | ported |
| Find in page, view source, right-click menus | find-selection ✓, view-source-page-menu ✓, view-source ✓, page-console ✓ | ported |
| Downloads (the save panel) | download-actions ✓ | ported |
| JavaScript dialogs, file pickers, permissions | page-dialogs ✓, permission-waits-for-its-tab ✓ | ported; file pickers not seen on screen |
| Picture in Picture: the shortcut, Drift's own PiP window over full-screen apps, automatic PiP | pip-shortcut ✓, pip-drop-corner ✓, pip-leave-tab ✓, pip-never-key ✓, pip-title-strip ✓, background-player-scroll ✓, split-pinned-video ✓ | ported (automatic PiP: `patches/0019`) |
| The media session (now playing, media keys) | background-player-scroll ✓ | ported (`Drift.mediaSession`) |
| Ad and tracker blocking, cookie banners, fingerprinting protection, secure DNS, HTTPS-Only | content-blocking ✓, fingerprinting-protection ✓, fingerprinting-switch ✓, secure-dns-default ✓, cookie-banners ✓ | ported |
| Passkeys: security keys and phones, Touch ID passkeys, iCloud Keychain passkeys | passkeys ✓ (a passkey made and used, through DevTools' virtual authenticator), passkey-dialog ✓ | ported: Chrome's passkey dialog hangs from the page (`browser/drift_modal_dialogs.mm`), Touch ID passkeys in Drift's keychain group (`patches/0018`); the entitlements are phase 5 |
| Appearance for websites, theme data | website-appearance ✓, switch-appearance ✓, auto-theme ✓, arc-theme-data ✓, colourless-theme ✓ | ported |
| Notes, Boosts, Easels' web parts, Page Chat, Ask on Page, Gmail and Calendar previews | notes-page ✓, page-chat ✓, page-chat-side-panel ✓, ask-on-page ✓, favorite-previews ✓ | ported |
| App links, MCP agents | external-app-links ✓, Tests/mcp_agent., mcp_integration., mcp_extended. | ported |
| DevTools, developer mode | chromium-devtools ✓ (docked, panel, close button), page-console ✓, dev-mode ✓, devtools-close-tab ✓, developer-bar ✓ and localhost-developer-mode ✓, chromium-infobars ✓ | ported (infobars: `browser/drift_infobars.mm`) |
| Extensions: toolbar, popups, side panels, chrome.tabs, Web Store | quit-during-web-store-install ✓, extension-lifecycle ✓, extension-tabs-create ✓, extension-popup-download ✓, extension-popup-space ✓ (passes alone; failed once under load), extension-side-panel ✓, extension-dialogs ✓, manifest-v2-extensions ✓, unpacked-extension-copy ✓, site-controls-no-extensions ✓, chromium-extension-tabs ✓, toolbar-pinned-extensions ✓, chromium-extension-open-popup ✓, extension-popup-fullscreen ✓, extension-popup-own-fullscreen ✓ | ported (Web Store installs: `browser/drift_web_store.mm`) |
| Profiles and Spaces' own Chromium profiles | space-profiles ✓, tear-off-profile ✓, open-in-space ✓ | ported: a space's profile loads when its first page needs it (pages wait), held and set up as the start-up one |
| Protected media (DRM services in WebKit tabs) | webkit-drm-tabs ✓, page-history-webkit ✓ | ported: Drift's navigation throttle (`browser/drift_navigation.mm`, `patches/0021`) hands the page to WebKit before its request goes out |
| Peek, Split View from links, Option-click (#298), activation requests | link-option-click-split ✓, expand-current-split ✓, peek-origin ✓ | ported: a clicked link, Shift-click or target=_blank asks Drift for a Peek; Chrome's split view and an Option-clicked link's download (Chrome's CanDownload, the page's last click) open a pane; window.focus() and an extension's chrome.tabs.update ask Drift to bring the tab forward |

**Removed from Drift itself** (the slim-down of 11 Nov: 785daff, 24b8c61, 97c0cff, 2f72748):
Easels, Capture, Boosts, Little Window, Peek's card, menu bar mode, the updater, usage stats and
share links, the Dock tile picker, Translate's button, music notes, Tidy Downloads and AppleScript.
Their 27 scenarios went with them (0c404c2, 6a504d3); arc-file-menu no longer lists their rows.
The engine still answers `Drift.translatePage` and the rest (`patches/0020`) for Drift's translate
service, which has no button now.

**Drift's own UI: no engine calls of its own beyond the page; these only need the run.** The
design (Liquid Glass, Drift's toolbar, sidebar and cards) is drawn by AppKit in Drift's windows and
is checked by the snapshot scenarios. The toolbar references are recorded again at the 6 pt
margin and with page names in the address (the same drawing otherwise); command-bar-look keeps
its reference's port. A covered window's display links don't tick, so the space pager, the
Library's slide and a dropped Picture in Picture window now land at once there, as the sidebar's
slide already did: scenarios caught them part-way (component-snapshots, sidebar-parity,
library-keeps-page, pip-drop-corner). The snapshots follow the Mac's appearance, so they are
judged in light mode.

| Feature | Scenarios |
|---|---|
| The design: Liquid Glass, toolbar, command bar, components | component-snapshots ✓, command-bar-look ✓, toolbar-chrome ✗ (flaky: the sidebar button 1 px off one run in three), solid-spaces ✓, sidebar-parity ✗ (flaky: the dark space's icons, about 0.5 %) |
| Sidebar, Spaces, pinned tabs, folders, tab groups | horizontal-tabs ✓, copy-picked-links ✓, app-shortcuts ✓, auto-group ✓, space-dots ✓, space-dots-hover ✓, space-search-engine ✓, pinned-icons ✓, pinned-icon-double-click ✓, favorite-double-click ✓, picked-tabs-menu ✓, sidebar-slide ✓, sidebar-address-edit-in-place ✓, sidebar-address-opens-command-bar ✓, mouse-buttons-switch-spaces ✓, long-auto-archive ✓, expand-current-split ✓, link-option-click-split ✓ |
| Command bar | command-bar-notice ✓ (passes alone; failed once under load), command-bar-space-scope ✓ |
| Little Windows and Peek | peek-origin ✓ |
| Library, media, sharing | library-covers-sidebar ✓, library-keeps-page ✓, library-narrow-window ✓, library-width ✓ |
| Windows, full screen, menu bar mode | fullscreen ✓, fullscreen-hidden-sidebar ✓, fullscreen-window-chrome ✓, blank-window ✓, stays-in-background ✓, restore-windows-off ✓, swipe-back ✓, page-top-click ✓, strip-toggle-burst ✓, sidebar-toggle-burst ✓ |
| Settings, onboarding, menus, updates | settings-close-shortcut ✗ (flaky: needs the key window, fails while the Mac is in use; the 21 Nov build too), settings-on-startup ✓, start-on-new-tab ✗ (flaky: needs the key window, fails while the Mac is in use; the 21 Nov build too), onboarding-import ✓, arc-file-menu ✓, arc-parity-actions ✓, accept-languages ✓ |

## Phases

1. **Checkout and a first page** (about 1 week). Fetch and build stock Chromium at the pinned tag.
   `//drift` with a `ChromeMainDelegate`, and a framework entry point that starts Chrome and shows one
   WebContents in an NSView a test app makes. Done when the fixture page draws and scrolls.
2. **Measure** (days). The same engine behind `PageEngines` in Drift, for plain pages only, with the
   Browser-per-window model. Run the 20-tab measurement above. Done when the browser and GPU numbers
   are below CEF's Alloy numbers, which would show the window cost gone, or the plan is revisited.
3. **The bridge** (2–3 weeks). Every `DriftBrowserDelegate` callback and `DriftBrowser` method on
   the new engine, in the table's order, each covered by the scenarios that cover it today.
4. **Extensions** (2 weeks). TabStripModel-backed `chrome.tabs`, action popups and side panels in
   Drift's UI, the extension scenarios (`scripts/test-extension-*.sh`) passing.
   **4b. The engine-level features** (from the table above), all ported: DevTools docked in the
   card, a SidePanelUI for Drift's Browsers, and Chrome's infobars (chrome.debugger's "started
   debugging this browser" with its Cancel, and Chrome's other confirm bars), which the engine
   draws at the top of the page's container, the page below them, as Chrome drew them in CEF's
   page windows (`browser/drift_infobars.mm`, chromium-infobars); of the delegate calls only `devToolsPageBounds:` and `devToolsDocked:` stay unmade,
   which only Chrome-style frontends in CEF's page windows sent, with `didCreateHostWindow:`. Drift's Swift code reads a page's own window (`hostWindow`) in 94 places,
   written for CEF's page windows: on this engine and in WebKit tabs the page is a view in the
   card. Peek's geometry now falls back to that view (BrowserManager.Runtime.pageScreenFrame);
   the rest (captures, tooltips, media previews, Little Windows, page probes) are checked as
   phase 5 runs their scenarios. Passkeys, Web Store installs, automatic Picture in
   Picture and the media session are done; Chrome's tab-modal dialogs hang from the page.
5. **Patches and release** (1–2 weeks). The patches that stay, rebased on 158; packaging, signing,
   helpers, Sparkle, Drift's own bundle identifier and Info.plist; passkeys' entitlements (the
   Touch ID keychain group, and iCloud Keychain once Apple approves it, docs/release.md); every
   scenario in the table above passing, the ones that need the screen included, and Drift looked
   at on screen (the Liquid Glass design, Picture in Picture over a full-screen app); CEF removed.

Risks: Chrome's `//chrome` code assumes `BrowserView` in places (bubbles anchored to the toolbar,
the download bubble, permission chips), each needing a Drift-side anchor or a no-op; extension
popups and side panels need hosting outside views; the build cost and machine time.
