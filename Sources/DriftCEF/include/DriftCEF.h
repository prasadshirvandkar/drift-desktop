// DriftCEF: the Objective-C surface Swift uses to drive Chromium (CEF).
// Everything here runs on the main thread.
#import <Cocoa/Cocoa.h>

/// Visible from the framework that implements these classes: CEF's bridge here, or Chromium's own
/// framework (chromium/, docs/chromium-engine.md), which hides every symbol it doesn't export.
#define DRIFT_ENGINE_EXPORT __attribute__((visibility("default")))

NS_ASSUME_NONNULL_BEGIN

@class DriftBrowser;

typedef NS_ENUM(NSInteger, DriftDownloadState) {
    DriftDownloadStateInProgress = 0,
    DriftDownloadStateComplete = 1,
    DriftDownloadStateCancelled = 2,
    DriftDownloadStateInterrupted = 3,
};

/// What a download's menu asks of it (GitHub #272).
typedef NS_ENUM(NSInteger, DriftDownloadControl) {
    DriftDownloadControlPause = 0,
    DriftDownloadControlResume = 1,
    DriftDownloadControlCancel = 2,
};

/// Where a page's context menu opens a link that isn't for a tab.
typedef NS_ENUM(NSInteger, DriftLinkWindow) {
    DriftLinkWindowNew = 0,
    DriftLinkWindowIncognito = 1,
    DriftLinkWindowLittle = 2,
};

/// Chromium's own strings that Drift's page menus use (GitHub #276).
typedef NS_ENUM(NSInteger, DriftChromiumString) {
    /// "Open Link in New &Tab"
    DriftChromiumStringOpenLinkInNewTab = 0,
    /// Google Lens's "Search Image with $1"
    DriftChromiumStringSearchLensForImage = 1,
    /// Chrome's own "&Search $1 for Image"
    DriftChromiumStringSearchWebForImage = 2,
};

DRIFT_ENGINE_EXPORT
@interface DriftDownloadInfo : NSObject
@property (nonatomic) uint32_t identifier;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *fullPath;
@property (nonatomic, copy) NSString *suggestedName;
@property (nonatomic) int64_t receivedBytes;
@property (nonatomic) int64_t totalBytes;
@property (nonatomic) NSInteger percent;
@property (nonatomic) DriftDownloadState state;
/// In progress but paused (Chromium's IsPaused); `state` stays in progress.
@property (nonatomic) BOOL paused;
@end

/// The connection of the page on screen (Chromium's SSL status of the visible navigation entry).
DRIFT_ENGINE_EXPORT
@interface DriftSSLStatus : NSObject
/// The page came over a connection with a certificate (https, whatever the certificate's errors).
@property (nonatomic) BOOL secureConnection;
/// net::CertStatus bits: the certificate's errors and notes.
@property (nonatomic) NSUInteger certStatus;
/// net::SSLStatus::ContentStatus bits: http content the page showed or ran.
@property (nonatomic) NSUInteger contentStatus;
/// The server's certificate, then its issuers, DER encoded; empty without a certificate.
@property (nonatomic, copy) NSArray<NSData *> *certificates;
@end

@protocol DriftBrowserDelegate <NSObject>
- (void)browser:(DriftBrowser *)browser didChangeTitle:(NSString *)title;
- (void)browser:(DriftBrowser *)browser didChangeURL:(NSString *)url;
- (void)browser:(DriftBrowser *)browser didChangeLoading:(BOOL)loading canGoBack:(BOOL)canGoBack canGoForward:(BOOL)canGoForward;
- (void)browser:(DriftBrowser *)browser didChangeProgress:(double)progress;
- (void)browser:(DriftBrowser *)browser didFinishLoadingURL:(NSString *)url title:(NSString *)title statusCode:(NSInteger)statusCode;
- (void)browser:(DriftBrowser *)browser didLoadFavicon:(NSImage *)image forURL:(NSString *)iconURL;
- (void)browser:(DriftBrowser *)browser didChangeStatusMessage:(NSString *)message;
/// The page's theme colour (meta theme-color or body background) as "#RRGGBB", or "" when unknown.
- (void)browser:(DriftBrowser *)browser didReportThemeColor:(NSString *)hex;
- (void)browser:(DriftBrowser *)browser didChangeFullscreen:(BOOL)fullscreen;
/// Cmd-click, middle-click and similar: open a plain new tab.
- (void)browser:(DriftBrowser *)browser requestsNewTabWithURL:(NSString *)url inBackground:(BOOL)background;
/// window.open / target=_blank: return a popup host (a DriftBrowser created with
/// a nil URL) so the popup keeps its opener relationship, or nil to block it.
- (nullable DriftBrowser *)browser:(DriftBrowser *)browser popupHostForURL:(NSString *)url inBackground:(BOOL)background;
/// Return a view to host DevTools in (Drift docks it inside the content card);
/// nil makes CEF open its own DevTools window.
- (nullable NSView *)devToolsHostViewForBrowser:(DriftBrowser *)browser;
/// DevTools was created for docking (a host view was returned): `view.window`
/// is CEF's hidden Alloy window, to be attached as a child window.
- (void)browser:(DriftBrowser *)browser didCreateDevToolsView:(NSView *)view;
/// The DevTools browser closed (either mode).
- (void)browserDidCloseDevTools:(DriftBrowser *)browser;
/// Chrome-style hosting: the page's window exists (also for popups).
- (void)browser:(DriftBrowser *)browser didCreateHostWindow:(NSWindow *)window;
/// Chrome's docked DevTools frontend placed the page: `bounds` are points with a
/// top-left origin inside the DevTools window's content view (setInspectedPageBounds).
- (void)browser:(DriftBrowser *)browser devToolsPageBounds:(NSRect)bounds;
/// Chrome's DevTools frontend docked (YES) or undocked into its own window (NO).
- (void)browser:(DriftBrowser *)browser devToolsDocked:(BOOL)docked;
/// Reserved shortcuts, before the page sees the key. Return YES to consume.
- (BOOL)browser:(DriftBrowser *)browser handleKeyEvent:(NSEvent *)event;
/// Keys the page did not handle (Chrome gives the page first chance at
/// unreserved shortcuts like ⌘F). Return YES to consume.
- (BOOL)browser:(DriftBrowser *)browser handleUnhandledKeyEvent:(NSEvent *)event;
- (void)browser:(DriftBrowser *)browser didUpdateDownload:(DriftDownloadInfo *)download;
/// Ask the user. `kinds` is a bitmask: 1 = camera, 2 = microphone,
/// 4 = location, 8 = notifications, 16 = a type DriftCEF has no bit for, and from
/// 1 << 5 Chrome's other types (kPermissionKinds in DriftCEF.mm, worded by DriftCore's
/// PermissionPrompt).
- (void)browser:(DriftBrowser *)browser requestsPermissionForOrigin:(NSString *)origin kinds:(NSUInteger)kinds completion:(void (^)(BOOL allowed))completion;
- (void)browserDidReceiveFocus:(DriftBrowser *)browser;
- (void)browserDidClose:(DriftBrowser *)browser;
@optional
/// The page's context menu: Open Link in New Window, Little Window or Incognito Window.
- (void)browser:(DriftBrowser *)browser requestsWindowWithURL:(NSString *)url kind:(DriftLinkWindow)kind;
/// The page's context menu: Open Link in Split View, a pane beside this page (#257). Without it
/// the menu has no such item (a Little Window's page).
- (void)browser:(DriftBrowser *)browser requestsSplitPaneWithURL:(NSString *)url;
/// Chromium wants to download `url` for this page. `clickModifiers` (AppKit's flags) and
/// `clickAge` (seconds since) are the page's last click, or Return in it; `clickAge` is negative
/// when there was none. Return YES when that was an Option-click on a link, which Chromium makes
/// a download and Arc opens in Split View (#298): the download doesn't start, and the delegate
/// opens the pane once Chromium's call has returned.
- (BOOL)browser:(DriftBrowser *)browser opensSplitForDownloadURL:(NSString *)url
  clickModifiers:(NSUInteger)clickModifiers clickAge:(NSTimeInterval)clickAge;
/// The page's context menu on an image: Capture Image… at `point` (page points from the top
/// left). Without it the menu has no such item.
- (void)browser:(DriftBrowser *)browser requestsCaptureOfImageAt:(NSPoint)point;
/// A video of this page entered or left Chromium's Picture in Picture window
/// (whether the page, the user or Drift asked for it).
- (void)browser:(DriftBrowser *)browser didChangePictureInPicture:(BOOL)active;
/// The video in the Picture in Picture window started or stopped playing.
- (void)browser:(DriftBrowser *)browser didChangePictureInPicturePlayback:(BOOL)playing;
/// The colour the page paints behind its content (root/body background, else the
/// canvas colour of its color scheme), as "#RRGGBB"; "" when a new page starts loading
/// and has not reported one yet (show +[DriftBrowser pageCanvasColor] then). The shell fills
/// the area under the page window with it, so a page lagging behind a resize shows no white edge.
- (void)browser:(DriftBrowser *)browser didReportBackgroundColor:(NSString *)hex;
/// Find in page progress: `count` matches, `activeMatch` is the highlighted one
/// (1-based). Either is -1 while Chromium has no new value for it.
- (void)browser:(DriftBrowser *)browser didFindMatches:(NSInteger)count activeMatch:(NSInteger)activeMatch;
/// The page started or stopped using the camera or microphone.
- (void)browser:(DriftBrowser *)browser didChangeMediaCapture:(BOOL)capturing;
/// Chromium dropped the page's permission request before Drift answered it (the page navigated or
/// closed, or a newer request replaced it): its sheet should go, and its completion does nothing.
- (void)browserWithdrewPermissionRequest:(DriftBrowser *)browser;
/// A page made with a saved history (-initWithFrame:…history:): `count` entries went in, or
/// `error` says why none did and the page loaded its address instead.
- (void)browser:(DriftBrowser *)browser didRestoreHistoryEntries:(NSInteger)count error:(nullable NSString *)error;
/// The page started or stopped playing sound (see `isAudible`).
- (void)browser:(DriftBrowser *)browser didChangeAudible:(BOOL)audible;
/// The page's sound started or stopped as it happened, before the 2 s that `isAudible` and
/// `browser:didChangeAudible:` hold a quiet page audible.
- (void)browser:(DriftBrowser *)browser didChangeSoundPlaying:(BOOL)playing;
/// `hasCommittedLoad` changed: the main frame committed, or a new navigation started.
- (void)browser:(DriftBrowser *)browser didChangeCommittedLoad:(BOOL)committed;
/// The page's main-frame load failed with a net error (ERR_ABORTED, a navigation cut off,
/// is left out): `url` is the address that failed.
- (void)browser:(DriftBrowser *)browser didFailLoadingURL:(NSString *)url errorCode:(NSInteger)errorCode;
/// An extension asked to bring this page's tab to the front (chrome.tabs.update with
/// active: true; scripts/cef-patches/extension-tab-activate.patch), or with byPage the page
/// did (window.focus(), or clients.focus() from a notification click; page-activate.patch).
- (void)browserRequestsActivation:(DriftBrowser *)browser byPage:(BOOL)byPage;
/// The page's translate state changed, as JSON (DriftCore's PageTranslation; GitHub #310,
/// scripts/cef-patches/translate-ui.patch). Chromium shows no translate bubble of its own for
/// Drift's pages: Drift draws Arc's button, popover and toasts from this.
- (void)browser:(DriftBrowser *)browser didChangeTranslateState:(NSString *)state;
/// The pop-ups Chromium's pop-up blocker holds back on the page changed: one was blocked, or the
/// list was cleared by a navigation (scripts/cef-patches/blocked-popups.patch). `ids` and `urls`
/// pair up, oldest first; both are empty when nothing is blocked (DriftCore's BlockedPopups).
- (void)browser:(DriftBrowser *)browser didChangeBlockedPopups:(NSArray<NSNumber *> *)ids urls:(NSArray<NSString *> *)urls;
/// Arc's Peek: a link the user clicked (`shiftClick` NO: before it navigates the page or
/// opens as a target=_blank tab) or Shift-clicked (YES, instead of a new window). Return
/// YES to show it in a Peek; the page then stays where it is.
- (BOOL)browser:(DriftBrowser *)browser opensPeekForURL:(NSString *)url shiftClick:(BOOL)shiftClick newTab:(BOOL)newTab;
/// A main-frame navigation (a link, a redirect, history, an address Drift loaded) before its request
/// goes out; `method` is its HTTP method. Return YES to cancel it here because Drift shows `url` in
/// another engine (ProtectedMediaSites: WebKit for DRM services). Called on the main thread from
/// inside Chromium: don't close the browser before returning.
- (BOOL)browser:(DriftBrowser *)browser handsOffNavigationToURL:(NSString *)url method:(NSString *)method;
/// The DevTools frontend shows `panel` ("elements", "console", "network", …): on load, and
/// on every switch, from Drift or the frontend's own tab bar.
- (void)browser:(DriftBrowser *)browser devToolsShowsPanel:(NSString *)panel;
@end

DRIFT_ENGINE_EXPORT
@interface DriftBrowser : NSObject
@property (nonatomic, weak, nullable) id<DriftBrowserDelegate> delegate;
/// Embedded (Alloy) hosting: a plain NSView that owns the Chromium view. Put
/// it in your hierarchy and size it; Chromium follows.
@property (nonatomic, readonly) NSView *containerView;
/// Chrome-style hosting (see +[DriftCEFRuntime setChromeHosting:]): the page
/// lives in its own frameless Chrome window, delivered through
/// -browser:didCreateHostWindow:. Attach it as a child window and size it.
@property (nonatomic, readonly, nullable) NSWindow *hostWindow;
@property (nonatomic, readonly, copy) NSString *currentURL;
@property (nonatomic, readonly, copy) NSString *currentTitle;
@property (nonatomic, readonly) BOOL isLoading;
/// NO from the start of a main-frame navigation until it commits (the server answered and the
/// new page began to load), YES after.
@property (nonatomic, readonly) BOOL hasCommittedLoad;
/// The address the main frame is navigating to, redirects followed (OnBeforeBrowse); what a
/// page still waiting for its answer is waiting for (GitHub #256). nil before the first.
@property (nonatomic, readonly, copy, nullable) NSString *navigatingURL;
/// Main-frame navigations started (not redirects): another one restarts a wait.
@property (nonatomic, readonly) NSInteger navigationStarts;
@property (nonatomic, readonly) BOOL canGoBack;
@property (nonatomic, readonly) BOOL canGoForward;
@property (nonatomic, readonly) BOOL isCreated;
/// A spare page (SparePage): makes the page with nothing loaded. YES when it needs no window of its
/// own (Chromium's engine, once the profile is loaded: isCreated then says it's ready); NO on CEF,
/// which makes its page and window by itself.
- (BOOL)prepareSpare;
@property (nonatomic, readonly) BOOL isClosed;
/// YES once the page closed itself (window.close()) rather than through -close.
@property (nonatomic, readonly) BOOL closedByPage;
@property (nonatomic, readonly) BOOL hasDevTools;
/// Chromium's window for this page's DevTools frontend while they are open, wherever Drift put it
/// (docked over the page area, or a window of its own); nil when closed.
@property (nonatomic, readonly, nullable) NSWindow *devToolsWindow;
/// Anything you want to hang on the browser (Swift stores the tab id).
@property (nonatomic, strong, nullable) id userInfo;
/// Runs in the shared off-the-record profile (+[DriftCEFRuntime endIncognitoSession]).
@property (nonatomic, readonly) BOOL isIncognito;
/// Windowless agent page. Shares a normal profile, never creates an AppKit window.
@property (nonatomic, readonly) BOOL isAgent;
- (instancetype)initAgentWithURL:(NSString *)url profilePath:(nullable NSString *)profilePath NS_SWIFT_NAME(init(agentURL:profilePath:));
/// Last native HTML drag payload from DevTools interception. Cleared by each MCP drag.
@property (nonatomic, copy, nullable) NSString *interceptedDragData;
/// DevTools protocol events of this browser's own session (method, params JSON), on the main
/// thread. Set while an MCP client works in the page; nil otherwise, so nothing is encoded.
@property (nonatomic, copy, nullable) void (^devToolsEventHandler)(NSString *method, NSString *params);
/// While set, a context menu the page asks for is cancelled instead of shown: an MCP client's
/// right-click reaches the page (contextmenu event) without a native menu over the user's screen.
@property (nonatomic) BOOL suppressesContextMenu;
/// Explicit download in an agent tab. Site-initiated downloads are blocked in agent tabs.
- (BOOL)startAgentDownload:(NSString *)url path:(NSString *)path update:(void (^)(DriftDownloadInfo *))update;
- (void)cancelAgentDownload;
@property (nonatomic, readonly) BOOL agentDownloadReady;
/// The profile folder this page's cookies, logins and storage live in (a space's own
/// profile, under the cache root), or nil for the Default profile.
@property (nonatomic, readonly, copy, nullable) NSString *profilePath;

/// Pass a URL to create a browser now. Pass nil to create a popup host that
/// adopts the next popup CEF gives it (see -browser:popupHostForURL:...).
- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate;
- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito;
- (instancetype)initWithFrame:(NSRect)frame url:(nullable NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito profilePath:(nullable NSString *)profilePath;
/// An extension's side panel page (`url`). Chromium counts every page Drift hosts as a tab; this
/// one is marked as a side panel (Drift.extensionSidePanel, scripts/cef-patches) before it loads,
/// so that, as in Chrome, it has no tab: no `sender.tab` on its messages, `tabs.getCurrent()`
/// gives undefined, and `runtime.getContexts()` lists it as SIDE_PANEL (GitHub #265).
- (instancetype)initWithFrame:(NSRect)frame extensionSidePanelURL:(NSString *)url
                     delegate:(nullable id<DriftBrowserDelegate>)delegate profilePath:(nullable NSString *)profilePath;
/// A page that opens with a saved back and forward list (GitHub #273): `history` is what
/// Drift.getHistory returned ({"history": base64, "index": n}). The page is made without an
/// address, the list goes in before anything loads, and the current entry loads; if the list
/// can't go in (an older engine, a damaged file) `url` loads instead.
- (instancetype)initWithFrame:(NSRect)frame url:(NSString *)url delegate:(nullable id<DriftBrowserDelegate>)delegate
                    incognito:(BOOL)incognito profilePath:(nullable NSString *)profilePath
                      history:(nullable NSDictionary<NSString *, id> *)history;

- (void)loadURL:(NSString *)url;
- (void)goBack;
- (void)goForward;
- (void)reload;
/// Chrome's pop-up setting for the page's site: YES once pop-ups are always allowed there.
@property (nonatomic, readonly) BOOL popupsAllowed;
/// Always allows pop-ups on the page's site (Chrome's site setting), or goes back to blocking.
- (void)setPopupsAllowed:(BOOL)allowed;
- (void)reloadIgnoringCache;
- (void)stopLoading;
/// Leaves element fullscreen (a video), as Esc does.
- (void)exitFullscreen;
- (void)setFocused:(BOOL)focused;
- (void)showDevToolsInspectingPoint:(NSPoint)point;
- (void)showDevTools;
/// What the next -showDevTools asks of the frontend, as Chrome's DevToolsToggleAction does: a
/// panel to select ("console", "network", "elements"), or "inspect" for the element picker. Done
/// once the frontend is up (at once when DevTools are already open), then cleared.
@property (nonatomic, copy, nullable) NSString *devToolsAction;
/// Does devToolsAction in DevTools already open, without showing them again; a frontend
/// still loading does it once up.
- (void)applyDevToolsAction;
- (void)closeDevTools;
- (double)zoomLevel;
- (void)setZoomLevel:(double)level;
- (void)findText:(NSString *)text forward:(BOOL)forward matchCase:(BOOL)matchCase findNext:(BOOL)findNext;
- (void)stopFinding:(BOOL)clearSelection;
- (void)setAudioMuted:(BOOL)muted;
/// Pops the page's video out into Chromium's floating Picture in Picture
/// window. Manual requests toggle (a second call brings the video back).
/// `automatic` is the "leaving a video tab" case: only a playing video of some
/// size qualifies, and nothing happens when there is none.
- (void)requestPictureInPictureAutomatic:(BOOL)automatic NS_SWIFT_NAME(requestPictureInPicture(automatic:));
- (void)exitPictureInPicture;
/// Picture in Picture's close button: the video pauses and goes back to the page, as in Arc
/// and Chrome (back to tab and returning to the tab keep it playing).
- (void)closePictureInPicture;
/// YES while a video of this page is in the Picture in Picture window.
@property (nonatomic, readonly) BOOL isInPictureInPicture;
/// YES while that video is playing.
@property (nonatomic, readonly) BOOL isPictureInPicturePlaying;
/// The page is using the camera or microphone, as Chrome's tab recording indicator counts it.
@property (nonatomic, readonly) BOOL isCapturingMedia;
/// The page is playing sound, in any frame (Chromium's audible state). Like Chrome's tab
/// speaker it stays YES for 2 s after the page goes quiet. Muting the tab doesn't change it.
@property (nonatomic, readonly) BOOL isAudible;
/// Play/pause the video in the Picture in Picture window.
- (void)togglePictureInPicturePlayback;
/// Seek the video in the Picture in Picture window by `seconds` (negative = back).
- (void)skipPictureInPictureBy:(double)seconds NS_SWIFT_NAME(skipPictureInPicture(by:));
- (void)print;
/// One of Chrome's own commands by its IDC name ("IDC_ROUTE_MEDIA" for Cast…, "IDC_TASK_MANAGER"),
/// where Chromium can run it for this page. NO when it can't.
- (BOOL)runChromeCommand:(NSString *)name NS_SWIFT_NAME(runChromeCommand(_:));
- (void)executeJavaScript:(NSString *)script;
/// Asks the page for its background colour again (-browser:didReportBackgroundColor:);
/// pages can switch themes without a load.
- (void)probeBackgroundColor;
/// What the page area shows before a page reports its background: Arc's black while
/// websites are dark, white while they are light.
@property (class, nonatomic, readonly) NSColor *pageCanvasColor;
/// Runs script in this browser's DevTools frontend, if open (debug aid behind drift://debug?devtoolsjs=).
- (void)executeJavaScript:(NSString *)script inDevTools:(BOOL)inDevTools;
/// Runtime.evaluate (`params` without a context) in the main frame's isolated world `world`,
/// where the isolated document start script runs.
- (void)evaluateInIsolatedWorld:(NSString *)world params:(NSString *)params
                     completion:(void (^)(NSString * _Nullable result, NSString * _Nullable error))completion;
/// Chrome DevTools Protocol call on this browser's own session (no DevTools window).
/// `params` is a JSON object string; the completion gets the result JSON or an error.
- (void)sendDevToolsMethod:(NSString *)method params:(NSString *)params
                completion:(void (^)(NSString * _Nullable result, NSString * _Nullable error))completion;
/// The page on screen's connection; nil before anything has committed.
- (nullable DriftSSLStatus *)sslStatus;
- (void)notifyMoveOrResizeStarted;
/// Asynchronous. -browserDidClose: fires when Chromium is done.
- (void)close;
@end

DRIFT_ENGINE_EXPORT
@interface DriftCEFRuntime : NSObject
/// Call once, after NSApplication exists, before creating browsers.
/// Experiment: a Chrome-style (extension-capable) Views window; the handler gets its NSWindow.
+ (void)spikeChromeWindowWithURL:(NSString *)url handler:(void (^)(NSWindow *))handler;
/// Host pages as Chrome-style windows (Chrome extensions, Chrome's docked
/// DevTools) instead of embedded Alloy views. Set before any browser exists.
+ (void)setChromeHosting:(BOOL)enabled;
+ (BOOL)chromeHosting;
/// The "Open Link in New Tab" item at the top of a page's context menu: its title and whether it
/// opens its tab in the background. Read when a menu opens.
+ (void)setLinkMenuTitle:(NSString *)title opensInBackground:(BOOL)background;
/// One of Chromium's strings in the language Chromium runs in, as its resource bundle has it
/// (`$1` where a name goes, `&` before a mnemonic); nil before CEF is up.
+ (nullable NSString *)chromiumString:(DriftChromiumString)string;
/// Gets the Google Lens item's title when an image's menu opens (main thread) and gives the title
/// of the image search item that replaces it, or nil to keep Chromium's item.
+ (void)setImageSearchTitle:(NSString *_Nullable (^)(NSString *lensTitle))block;
/// Run in every frame of every page browser before the page's own scripts (and once in the
/// document already loaded): `script` in the page's world, `isolatedScript` in the isolated
/// world named `world` (invisible to the page). Set before browsers are created.
+ (void)setDocumentStartScript:(NSString *)script isolatedScript:(NSString *)isolatedScript world:(NSString *)world;
/// Notes (https://notes.drift/): Drift serves `html` there itself, nothing goes to the network.
/// In it "{{TEXT}}" becomes the saved text (escaped), "{{SETTINGS}}" the page's look as a JSON
/// object (notes-settings.json beside `path`) and "{{TOKEN}}" the token its requests send as
/// X-Drift-Notes; GET /text reads `path`, POST /save writes it, POST /settings the look.
/// Set before browsers are created.
+ (void)setNotesPage:(NSString *)html file:(NSString *)path;
@property (class, nonatomic, readonly) NSString *notesURL;
/// Third-party ad and tracker blocking: subresource and subframe requests whose host
/// (or a parent domain) is on the blocked list are cancelled when they are third-party
/// to the tab's top-level page. Main-frame navigations always load. Takes effect for
/// the next request, any time, from any thread. Off until enabled.
+ (void)setContentBlockingEnabled:(BOOL)enabled;
+ (BOOL)contentBlockingEnabled;
/// Chrome's HTTPS-Only Mode ("Always use secure connections") in every profile:
/// http:// navigations are upgraded, and a site without HTTPS shows Chrome's warning
/// page before it loads. Profiles that load later get it too. Off until enabled.
+ (void)setHttpsOnlyModeEnabled:(BOOL)enabled;
/// Settings ▸ Privacy ▸ Fingerprinting protection in every profile, live in open pages: Drift's
/// Chromium noises canvas, WebGL and offline-audio readback and reports 8 cores, with a seed per
/// site, profile and launch. Profiles that load later get it too. Off until enabled.
+ (void)setFingerprintingProtectionEnabled:(BOOL)enabled;
/// Arc's View ▸ Appearance ("Websites, Easels, and Notes will use:"): 0 Automatic (the Mac's),
/// 1 Light, 2 Dark. Chrome's colour mode in every profile, which pages' prefers-color-scheme and
/// Chrome's own pages follow; profiles that load later get it too.
+ (void)setWebsiteAppearance:(NSInteger)mode;
@property (class, nonatomic, readonly) NSInteger websiteAppearance;
/// Chromium's secure DNS setting (chrome://settings/security), app-wide in Local State:
/// `dns_over_https.mode` and `dns_over_https.templates` as Chromium holds them now. nil
/// before Chromium is ready and once quitting starts.
+ (nullable NSString *)secureDNSMode;
+ (nullable NSString *)secureDNSTemplates;
/// Writes both, as chrome://settings/security does; Chromium's network service picks the
/// change up at once. NO when Chromium isn't ready, a policy sets them, or a write fails.
+ (BOOL)setSecureDNSMode:(NSString *)mode templates:(NSString *)templates;
/// A policy (DnsOverHttpsMode, DnsOverHttpsTemplates) sets secure DNS, so Settings can't.
+ (BOOL)secureDNSIsManaged;
/// Called on the main queue once Chromium is ready (at once if it already is) and after the
/// secure DNS setting changes.
+ (void)setSecureDNSChangeHandler:(nullable void (^)(void))handler;
/// Replaces the blocked list (bare domains; a domain also covers its subdomains).
+ (void)setBlockedDomains:(NSArray<NSString *> *)domains;
/// Reads and installs a list file off the main thread: one domain per line or
/// hosts-file lines ("0.0.0.0 example.com"), # comments. The completion gets the
/// domain count (0 when the file can't be read) on the main queue.
+ (void)loadBlockedDomainsFromFile:(NSString *)path completion:(nullable void (^)(NSInteger count))completion;
+ (NSInteger)blockedDomainCount;
/// The blocking decision for a request made by a page, for diagnostics and tests.
+ (BOOL)shouldBlockRequestURL:(NSString *)requestURL onPageURL:(NSString *)pageURL;
/// Unpacked extension folders to load with --load-extension, set before initializing, and
/// for each in the same order the profile folders that load it ("Default|Profile <id>", "*"
/// for every profile), comma-separated; nil when every one loads in every profile.
+ (void)setExtensionPaths:(NSArray<NSString *> *)paths profiles:(nullable NSString *)profiles;
/// `locale` is Chromium's application locale ("zh-CN"); nil leaves CEF's en-US.
+ (BOOL)initializeWithCachePath:(NSString *)cachePath
                 userAgentProduct:(NSString *)product
                          logPath:(NSString *)logPath
                           locale:(nullable NSString *)locale
                   useChromeStyle:(BOOL)useChromeStyle
                  useMockKeychain:(BOOL)useMockKeychain;
/// Runs the Chromium-integrated AppKit run loop. Returns after -quitMessageLoop.
+ (void)runMessageLoop;
+ (void)quitMessageLoop;
+ (void)shutdown;
/// Closes every browser, then quits the message loop once they are gone.
+ (void)closeAllBrowsersAndQuit;
+ (NSInteger)liveBrowserCount;
/// The last incognito window closed: the next incognito page starts a fresh
/// off-the-record profile (no cookies or storage carried over).
+ (void)endIncognitoSession;
/// YES when initialize failed because another Drift is running and was told
/// about this launch (exit quietly).
+ (BOOL)anotherInstanceWasNotified;
/// Called in the running instance when another launch is handed over.
+ (void)setRelaunchHandler:(void (^)(NSArray<NSString *> *urls))handler;
/// An extension's chrome.tabs.create (scripts/cef-patches/extension-tabs-create.patch): the
/// handler gets the URL, the Chromium profile folder the extension runs in, whether the tab
/// opens behind, and the page Chromium offers it through (the extension's current window).
/// It returns the popup host (a DriftBrowser made with a nil url) of the tab it opened, whose
/// page is then the tab Chromium made and the extension holds (GitHub #292), or nil to leave
/// the page to Chrome's own window and so to the stray page handler.
+ (void)setExtensionTabHandler:(DriftBrowser * _Nullable (^)(NSString *url, NSString * _Nullable profile, BOOL background,
                                                          DriftBrowser * _Nullable opener))handler;
/// Pages Chromium opens on its own (an extension's chrome.tabs.create when the extension tab
/// handler declines, windows.create, welcome pages after an extension loads). The handler gets
/// the URL to open as a Drift tab and the Chromium profile folder it came from
/// ("Default", "Profile <id>"; nil off the record); Chrome's own window for it is closed.
/// Popup-type windows (windows.create({type: "popup"})) stay Chrome's windows.
+ (void)setStrayPageHandler:(void (^)(NSString *url, NSString * _Nullable profile))handler;
/// Where a new page's (or DevTools') Chromium window is first shown, in screen coordinates, given
/// its size; an empty rect leaves it where Chromium made it, the top left corner of the primary
/// display (GitHub #354). Asked on the main thread, before the window shows.
+ (void)setPageWindowStartHandler:(NSRect (^)(NSSize size))handler;
/// A new tab or window a page asks for (target=_blank, window.open) at another app's address
/// (spotify:): the handler gets the page's browser, the address and whether a click asked, and
/// returns YES when it took it (Drift's "Open <app>?"); then no tab opens (GitHub #207). On the
/// main thread, before Peek and the delegate's popupHostForURL.
+ (void)setAppLinkHandler:(BOOL (^)(DriftBrowser *browser, NSString *url, BOOL userGesture))handler;
/// The page's right-click View Page Source and View Frame Source: the handler gets the page's browser
/// and the address whose source to show, and opens it as Drift's View Source does (GitHub #348).
+ (void)setViewSourceHandler:(void (^)(DriftBrowser *browser, NSString *url))handler;
/// Test hook: the next page context menu runs Chromium's command `name` (an IDC name, such as
/// "IDC_VIEW_SOURCE") as if it had been picked, instead of showing. NO for an unknown name.
+ (BOOL)runNextPageMenuCommand:(NSString *)name;
/// Where a page's download is saved (GitHub #190): the handler gets the browser's profile folder
/// (nil for Default and off the record) and the file name Chromium suggests, and calls `completion`
/// on the main thread with the full path to save to, or nil to cancel the download (a save panel
/// the user closed). Without a handler downloads go to ~/Downloads.
+ (void)setDownloadDestinationHandler:(void (^)(NSString * _Nullable profilePath, NSString *suggestedName,
                                                void (^completion)(NSString * _Nullable path)))handler;
/// Pauses, resumes or cancels a download still in progress, from its row's menu (GitHub #272); NO
/// when Chromium has no download in progress by that id. Its next update reports the change.
+ (BOOL)controlDownload:(uint32_t)identifier action:(DriftDownloadControl)action;
/// Renderer trouble and failed loads, for Drift's performance recorder (GitHub #91): `kind` is
/// terminated, unresponsive, responsive or loadError; `detail` how it ended or the net error
/// code; `site` the host (nil for incognito, Drift's own pages or a closed tab). Never a URL.
/// On the main thread. Chrome's "Page Unresponsive" dialog still shows.
+ (void)setProcessEventHandler:(void (^)(NSString *kind, NSString *detail, NSString *_Nullable site))handler;
/// YES for a popup window an extension opened (kept by the stray page handling).
+ (BOOL)isExtensionWindow:(NSWindow *)window;
/// YES for the Chrome-style window hosting one of Drift's own browsers.
+ (BOOL)isPageWindow:(NSWindow *)window;
/// Lets one of Chromium's Picture in Picture windows show over another app's full-screen Space,
/// as Arc's non-activating PiP panel does (GitHub #206). Chromium only makes it join every desktop Space.
+ (void)floatOverFullScreenSpaces:(NSWindow *)window;
/// "shown=<n> away=<n> animated=<n>": the page and DevTools windows Chromium has shown, how many of
/// them it showed off every Drift window that was on screen, and how many macOS animates in and out
/// (GitHub #354), for drift://debug?pageWindows=.
@property (class, nonatomic, readonly) NSString *pageWindowsReadout;
+ (NSString *)chromiumVersion;
+ (NSString *)cefVersion;
/// YES when the browser-level DevTools pipe is up (it needs fds 3/4 free at start-up).
+ (BOOL)hasBrowserDevTools;
/// Browser-level DevTools protocol call (Target.*, Extensions.*) over the private pipe.
+ (void)sendBrowserDevToolsMethod:(NSString *)method params:(NSString *)params
                       completion:(void (^)(NSString * _Nullable result, NSString * _Nullable error))completion;
/// A GET made by the browser itself with a profile's cookies (nil is Default), as a
/// page of that profile would make it: how Arc's and Dia's live folders read github.com
/// with the user's own session. The completion gets the HTTP status (0 when the request
/// failed), the URL after redirects, the MIME type and the body as UTF-8, on the main queue.
+ (void)fetchURL:(NSString *)url headers:(nullable NSDictionary<NSString *, NSString *> *)headers
     profilePath:(nullable NSString *)profilePath
      completion:(void (^)(NSInteger status, NSString *finalURL, NSString *mimeType, NSString *body))completion;
+ (void)fetchPluginURL:(NSString *)url headers:(nullable NSDictionary<NSString *, NSString *> *)headers
          profilePath:(nullable NSString *)profilePath
           completion:(void (^)(NSInteger status, NSString *finalURL, NSString *mimeType, NSString *body))completion;
/// Same, inside an attached target's session (Target.attachToTarget with flatten).
+ (void)sendBrowserDevToolsMethod:(NSString *)method params:(NSString *)params sessionID:(nullable NSString *)sessionID
                       completion:(void (^)(NSString * _Nullable result, NSString * _Nullable error))completion;
/// Protocol events from the pipe: method, params JSON, and the session they belong to.
+ (void)setBrowserDevToolsEventHandler:(nullable void (^)(NSString *method, NSString *params, NSString * _Nullable sessionID))handler;
/// A profile's `extensions.settings` pref as Chromium holds it now (nil profilePath is
/// Default), as JSON. Chromium writes it to Preferences ~10 s after a change. nil until
/// that profile has loaded.
+ (nullable NSString *)extensionSettingsForProfile:(nullable NSString *)profilePath;
/// A profile's pref as Chromium holds it now (nil profilePath is Default), as JSON: how Drift reads
/// `default_search_provider_data.template_url_data`, the engine chrome://settings/searchEngines
/// made the default. nil until that profile has loaded.
+ (nullable NSString *)preference:(NSString *)name forProfile:(nullable NSString *)profilePath;
/// Sets a profile's pref to a JSON value, as chrome://settings would. NO when the profile hasn't
/// loaded, a policy holds the pref, or the value isn't one it takes.
+ (BOOL)setPreference:(NSString *)name json:(NSString *)json forProfile:(nullable NSString *)profilePath;
/// Called on the main queue after a loaded profile's `extensions.settings` changed: an
/// extension installed, enabled, disabled or removed.
+ (void)setExtensionSettingsChangeHandler:(nullable void (^)(void))handler;
@end

/// NSApplication subclass CEF requires (CefAppProtocol). Set as
/// NSPrincipalClass and created with +sharedApplication before anything else.
DRIFT_ENGINE_EXPORT
@interface DriftApplication : NSApplication
/// How many requests to bring Drift to the front, made while it was in the background, went
/// through (a background test copy counts them, then refuses them all).
@property (class, readonly) NSInteger backgroundActivations;
@end

NS_ASSUME_NONNULL_END
