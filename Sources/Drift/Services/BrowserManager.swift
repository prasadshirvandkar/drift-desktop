import AppKit
import DriftCore
import DriftCEF

/// One live Chromium browser for a tab. Tabs that have not been opened since
/// launch have no runtime; archiving a tab destroys its runtime.
@MainActor
final class TabRuntime {
    let tabID: UUID
    let browser: DriftBrowser
    var progress: Double = 0
    /// The colour scheme and auto-dark sent to the page (SiteAppearance), nil until the first.
    var appliedLook: SiteAppearance.PageLook?
    /// The colour the tab and its toolbar wear (SiteColor.pick of the two below), "" for none.
    var themeColor: String = ""
    /// The page's own `<meta name="theme-color">`, and the colour along its top edge (SiteColor's
    /// probe), "" until known. `pageColorKnown` is false from a navigation's start until the new
    /// page's top has been read: till then the tab keeps the colour it had, rather than flashing.
    var declaredThemeColor: String = ""
    var pageColor: String = ""
    var pageColorKnown = false
    var colorProbes: [DispatchWorkItem] = []
    /// What the page paints behind its content ("#RRGGBB", "" until reported).
    var backgroundColor: String = ""
    /// Drift popped this tab's video out because the user left the tab (Arc's
    /// auto Picture in Picture); coming back brings the video home.
    var autoPictureInPicture = false
    var pendingAutoPictureInPicture = false
    /// When Drift last ran the page's own `enterpictureinpicture` handler on leaving the tab (a
    /// Google Meet call opens its Document Picture in Picture window); coming back closes it.
    var sessionPictureInPictureAt: Date?
    /// The tab switcher's thumbnail, taken while the page was last on screen.
    var snapshot: NSImage?
    var snapshotWork: DispatchWorkItem?
    /// The page's back and forward list saved after it settles (PageHistory, #273).
    var historyWork: ScheduledWork?
    /// The page probe for this time on screen, until it has run (BrowserManager.scheduleProbe).
    var probeWork: DispatchWorkItem?
    /// Drift votes to freeze the page (BrowserManager.freezeIdleTabs); Chromium decides.
    var freezeVoted = false
    /// When the page last went off screen (nil while shown); tab sleeping counts from here.
    var hiddenAt: Date?
    /// When the page last started or stopped playing sound; tab sleeping waits as long after it.
    var audibleAt: Date?
    /// Immediate sound state; the speaker's audible state has a 2 s hold.
    var soundPlaying = false
    /// Tab sleeping discarded the page in place: Chromium keeps its history and
    /// scroll position and loads it again when the tab is shown.
    var discarded = false
    /// Invalidates a pending sleep probe even when navigation returns to the same URL.
    var navigationRevision: UInt = 0
    /// A page that refused to sleep isn't asked again before this (nil: ask on the next pass).
    var sleepProbeAfter: Date?
    /// Why the page last refused to sleep ("" when it didn't), so the log says it once.
    var sleepRefusal: String?
    /// Why tab sleeping last passed the page over without asking it (nil: it didn't), so the log
    /// and the recorder say it once (#214).
    var sleepHold: TabSleepPolicy.Hold?
    /// Whether this page's DevTools are open, closing or asked for (DevToolsToggle).
    var devTools = DevToolsToggle()
    /// Loads of an extension's page Chromium blocked because the extension wasn't up yet
    /// (ExtensionPageRetry); back to 0 once a page loads.
    var extensionPageRetries = 0
    /// The next of those loads (LiveScheduler runs work only while its handle is kept).
    var extensionPageRetry: ScheduledWork?
    /// Pop-ups Chromium's blocker held back on the page (#357), for the blocked pop-ups button.
    var blockedPopups = BlockedPopups()
    /// The page on screen: its view in the card; nil while it isn't showing.
    var pageScreenFrame: NSRect? {
        let view = browser.containerView
        guard let window = view.window, window.isVisible, !view.isHiddenOrHasHiddenAncestor else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
    /// The page's own view in the card (Chromium's WebContentsView).
    var pageViews: [NSView] {
        EmbeddedPages.webContentsView(in: browser.containerView).map { [$0] } ?? []
    }
    /// The Drift window the page shows in.
    var pageParentWindow: NSWindow? { browser.containerView.window }
    init(tabID: UUID, browser: DriftBrowser) {
        self.tabID = tabID
        self.browser = browser
    }
}

@MainActor
protocol BrowserManagerDelegate: AnyObject {
    func browserManagerDidUpdate(_ tabID: UUID)
    /// The status bubble's text (a hovered link's URL, "" when the pointer leaves it) and the tab whose page shows it.
    func browserManager(statusMessage: String, tabID: UUID?)
    /// Find in page results for the visible tab; -1 = no new value.
    func browserManager(findMatches count: Int, activeMatch: Int)
    func browserManager(download: DriftDownloadInfo)
    func browserManager(fullscreen: Bool, tabID: UUID)
    func browserManagerDevToolsHost(for tabID: UUID) -> NSView?
    /// A DevTools pane appeared or closed; the shell decides whether to show the dock.
    func browserManagerDevToolsChanged()
    /// Chrome's docked frontend moved its page placeholder (streamed while its splitter is dragged).
    /// Chrome-style hosting: page windows appeared/changed; the shell re-attaches and orders them.
    func browserManagerPageWindowsChanged(focus: Bool)
    func browserManagerHandleKey(_ event: NSEvent) -> Bool
    func browserManagerHandleUnhandledKey(_ event: NSEvent) -> Bool
    func browserManagerFocusedBrowser(_ tabID: UUID)
    /// The page closed itself (window.close()).
    func browserManagerPageClosedTab(_ tabID: UUID)
    /// An extension asked for this tab to be in front (chrome.tabs.update with active: true),
    /// or with byPage the page did (window.focus(), clients.focus() from a notification click).
    func browserManagerActivationRequested(_ tabID: UUID, byPage: Bool)

    /// A slept tab is on screen again and had to load. The window says why.
    func browserManagerReloadedSleptTab(_ tabID: UUID, reason: TabSleepPolicy.Reason)
    /// The page's context menu: Open Link in New Window, Little Window or Incognito Window.
    func browserManagerOpenLink(_ url: String, in kind: DriftLinkWindow, space: UUID?, fromIncognito: Bool)
    /// The page's context menu: Open Link in Split View, a pane beside `tabID`'s (#257).
    func browserManagerOpenLinkInSplit(_ url: String, fromTab tabID: UUID)
    /// The page's context menu on an image: Capture Image… (page points from the top left).
    func browserManagerCaptureImage(at point: NSPoint, tabID: UUID)
}

/// A page's permission request on its way to Drift's sheet; `completion` answers it in Chromium.
private struct PermissionRequest {
    let tabID: UUID
    let browser: DriftBrowser
    let origin: String
    /// What drift.log calls the site: its host, or "(incognito)".
    let logName: String
    let kinds: UInt
    let completion: (Bool) -> Void
}

/// Creates, shows, hides and tears down CEF browsers inside a container view.
@MainActor
final class BrowserManager: NSObject, @preconcurrency DriftBrowserDelegate {
    let store: SidebarStore
    let favicons: FaviconCache
    let container: NSView
    weak var delegate: BrowserManagerDelegate?
    private(set) var runtimes: [UUID: TabRuntime] = [:]
    /// The focused pane's tab (the one toolbar actions and DevTools apply to).
    private(set) var visibleTabID: UUID?
    /// Every tab on screen, in pane order (one entry outside split view).
    private(set) var visibleTabIDs: [UUID] = []
    /// Tabs whose page tab sleeping closed and that haven't been shown since.
    private(set) var sleptTabs: Set<UUID> = []
    /// Split view: the view a tab's Alloy-hosted Chromium view should live in.
    var paneHost: ((UUID) -> NSView?)?
    /// The browser window this manager shows pages in (tabs it opens are selected there).
    var windowID: UUID?
    /// A tab's live page held by another window's manager, handed over (see `release`).
    var takeRuntimeFromOtherWindow: ((UUID) -> TabRuntime?)?
    /// The window's sidebar player (Arc's "now playing"), fed with this manager's pages.
    var nowPlaying: NowPlaying?
    /// A tab's page closed (the tab closed or went to sleep), with what Chromium kept for it.
    var pageClosed: (UUID) -> Void = { _ in }
    private var byBrowser: [ObjectIdentifier: UUID] = [:]
    /// Pages' permission requests that haven't asked yet: their tab is behind, or another
    /// request's sheet is up (PermissionAsk, #286).
    private var waitingPermissions: [PermissionRequest] = []
    /// The request whose sheet is up.
    private var permissionSheet: (request: PermissionRequest, dialog: AppDialog)?
    /// CEF's client holds its owner weakly; keep retired browsers alive until teardown finishes.
    private var closingBrowsers: [ObjectIdentifier: DriftBrowser] = [:]

    /// Tab sleeping's clock: a test advances it instead of waiting out the idle threshold.
    let clock: Scheduler

    init(store: SidebarStore, favicons: FaviconCache, container: NSView, clock: Scheduler? = nil) {
        self.store = store
        self.favicons = favicons
        self.container = container
        self.clock = clock ?? LiveScheduler.shared
    }

    func runtime(for tabID: UUID) -> TabRuntime? { runtimes[tabID] }
    /// The tab whose page the download being reported came from (set only during that report).
    private(set) var downloadSourceTab: UUID?
    var visibleRuntime: TabRuntime? { visibleTabID.flatMap { runtimes[$0] } }

    @discardableResult
    func ensureRuntime(for tabID: UUID) -> TabRuntime? {
        if let r = runtimes[tabID] { return r }
        // An empty split pane has no page yet (Arc shows the tinted card and the command bar).
        guard let item = store.item(tabID), let tab = item.tab, !item.isEmptyTab else { return nil }
        // The page moves between windows with its history and state, never loads twice.
        if let rt = takeRuntimeFromOtherWindow?(tabID) {
            rt.browser.delegate = self
            add(rt)
            if inRightProfile(rt) { log(tabID, "moves its page in from another window"); return rt }
            release(tabID)?.browser.close()
        }
        log(tabID, "opens a page for \(site(tab.url, tabID))")
        if sleptTabs.remove(tabID) != nil { Perf.begin(.tabWake, tabID.uuidString) }
        explainReload(tabID)
        // Chromium, or WebKit for a DRM service (ProtectedMediaSites), with the back and forward
        // list the tab had (PageHistory, #273): after a relaunch or a close, Back goes where it went.
        let incognito = store.isIncognito(item: tabID)
        let history = incognito ? nil : PageHistoryStore.shared.load(tabID)
        let profilePath = store.profilePath(item: tabID)
        // A new tab (no history) in a plain Chromium page takes the spare and only loads its address.
        if !incognito, history == nil, let browser = takeSpare(for: tab.url, profilePath: profilePath) {
            log(tabID, "takes the spare page")
            browser.loadURL(tab.url)
            return register(browser: browser, tabID: tabID)
        }
        let browser = Perf.time(.pageCreate) {
            PageEngines.makeBrowser(frame: container.bounds, url: tab.url, delegate: self, incognito: incognito,
                                    profilePath: profilePath, history: history)
        }
        // The next new tab in this profile gets a spare.
        if !incognito, history == nil { scheduleSpare(profilePath: profilePath) }
        return register(browser: browser, tabID: tabID)
    }

    // MARK: Spare page

    private var spare: SparePage?
    private var spareWork: ScheduledWork?
    /// DRIFT_SPARE_PAGE=0 turns it off (memory budgets of scenarios that count helpers).
    private static let sparesEnabled = ProcessInfo.processInfo.environment["DRIFT_SPARE_PAGE"] != "0"
        && UserDefaults.standard.object(forKey: "sparePage") as? Bool ?? true

    /// The spare, when it's ready, in `profilePath`, and `url` opens in a plain Chromium page.
    private func takeSpare(for url: String, profilePath: String?) -> DriftBrowser? {
        guard let s = spare, s.isReady, s.profilePath == profilePath,
              PageEngines.isPlainChromium(url) else { return nil }
        spare = nil
        s.browser.delegate = self
        s.browser.containerView.frame = container.bounds
        scheduleSpare(profilePath: profilePath)
        return s.browser
    }

    /// A spare made a moment after a new tab, once the page it opened is under way; one at a time.
    private func scheduleSpare(profilePath: String?) {
        guard Self.sparesEnabled else { return }
        spareWork?.cancel()
        spareWork = clock.after(1.5) { [weak self] in
            guard let self else { return }
            self.spareWork = nil
            // Not in the middle of a drag or a click: making it holds the main thread.
            guard NSEvent.pressedMouseButtons == 0 else { self.scheduleSpare(profilePath: profilePath); return }
            if let s = self.spare {
                if s.profilePath == profilePath { return }
                s.close()
            }
            self.spare = SparePage(frame: self.container.bounds, profilePath: profilePath)
        }
    }

    /// Gives the spare's memory back (memory pressure, the window closing).
    func dropSpare() {
        spareWork?.cancel()
        spareWork = nil
        spare?.close()
        spare = nil
    }

    /// Take over a live browser from elsewhere (a Little Window being promoted
    /// to a tab): it keeps its history, scroll position and page state.
    @discardableResult
    func adopt(_ browser: DriftBrowser, for tabID: UUID, from origin: String = "a Little Window's") -> TabRuntime {
        browser.containerView.removeFromSuperview()
        browser.delegate = self
        let rt = register(browser: browser, tabID: tabID)
        log(tabID, "takes over \(origin) page")
        store.updateTab(tabID, url: browser.currentURL, title: browser.currentTitle)
        return rt
    }

    /// Popup host: a browser shell its opener's engine will fill with window.open content, or
    /// Chromium with an extension's chrome.tabs.create (no opener of this window's).
    func makePopupHost(for tabID: UUID, opener: DriftBrowser?) -> DriftBrowser {
        let browser = PageEngines.makeBrowser(frame: container.bounds, url: nil, delegate: self, incognito: store.isIncognito(item: tabID),
                                              profilePath: store.profilePath(item: tabID), opener: opener)
        register(browser: browser, tabID: tabID)
        return browser
    }

    @discardableResult
    private func register(browser: DriftBrowser, tabID: UUID) -> TabRuntime {
        browser.userInfo = tabID.uuidString
        let rt = TabRuntime(tabID: tabID, browser: browser)
        rt.hiddenAt = clock.now
        if let t = store.item(tabID)?.tab {
            if t.muted { browser.setAudioMuted(true) }
            // A slept or restored page's toolbar keeps its colour while it loads (Arc).
            rt.themeColor = t.themeColor ?? ""
        }
        add(rt)
        return rt
    }

    private func add(_ rt: TabRuntime) {
        let v = rt.browser.containerView
        v.frame = container.bounds
        v.autoresizingMask = [.width, .height]
        v.isHidden = true
        container.addSubview(v)
        runtimes[rt.tabID] = rt
        byBrowser[ObjectIdentifier(rt.browser)] = rt.tabID
    }

    /// Gives up a tab's live page so another window can show it. Its DevTools close:
    /// their window belongs to this one.
    func release(_ tabID: UUID) -> TabRuntime? {
        guard let rt = runtimes.removeValue(forKey: tabID) else { return nil }
        nowPlaying?.remove(tabID)
        nowPlaying?.pictureInPicture.remove(tabID)
        byBrowser[ObjectIdentifier(rt.browser)] = nil
        rt.snapshotWork?.cancel()
        rt.snapshotWork = nil
        rt.probeWork?.cancel()
        rt.probeWork = nil
        rt.historyWork?.cancel()
        rt.historyWork = nil
        if rt.browser.hasDevTools { rt.browser.closeDevTools() }
        devToolsViews[tabID] = nil
        if visibleTabID == tabID { visibleTabID = nil }
        visibleTabIDs.removeAll { $0 == tabID }
        handOffPermissions(of: tabID, browser: rt.browser)
        rt.browser.containerView.removeFromSuperview()
        delegate?.browserManagerDevToolsChanged()
        return rt
    }

    func show(_ tabID: UUID?, focus: Bool) {
        show(tabID.map { [$0] } ?? [], focused: tabID, focus: focus)
    }

    /// Show several tabs at once (split view); `focused` gets keyboard focus.
    func show(_ tabIDs: [UUID], focused: UUID?, focus: Bool) {
        let started = Perf.now()
        let newSet = Set(tabIDs)
        for previous in visibleTabIDs where !newSet.contains(previous) {
            runtimes[previous]?.hiddenAt = clock.now
            // Where the page was scrolled to goes with its history.
            saveHistory(previous)
            if tabIDs.contains(where: { !visibleTabIDs.contains($0) && isSplitCopy($0, of: previous) }) {
                hibernate(previous)
            } else {
                leaveTab(previous)
            }
        }
        let wasVisible = Set(visibleTabIDs)
        var shown: [UUID] = []
        // A tab without a page gets one here, timed as pageCreate: tabSwitch leaves it out (#136).
        var creating = 0.0
        for id in tabIDs {
            let made = runtimes[id] == nil ? Perf.now() : nil
            guard let rt = ensureRuntime(for: id) else { shown.append(id); continue }
            if let made { creating += Perf.ms(since: made) }
            if !wasVisible.contains(id) {
                wake(id, rt)
                returnToTab(rt)
                // A page can change its colours while hidden. One still loading reports them as it
                // paints; asked now, before its styles arrive, it would answer white.
                if !rt.browser.isLoading { rt.browser.probeBackgroundColor(); probePageColor(id, after: 0.05) }
            }
            rt.hiddenAt = nil
            rt.sleepProbeAfter = nil
            if rt.freezeVoted { setFreezingVote(rt, false) }
            let v = rt.browser.containerView
            // The page's view moves into its pane.
            if let host = paneHost?(id), v.superview !== host {
                v.removeFromSuperview()
                host.addSubview(v)
            }
            v.frame = v.superview?.bounds ?? container.bounds
            v.isHidden = false
            // Switching tabs: the page comes up softly instead of cutting in (not on the first show,
            // in split view, or with Reduce Motion).
            if !wasVisible.contains(id), !wasVisible.isEmpty, tabIDs.count == 1,
               !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                v.alphaValue = 0.55
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = Motion.quick
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    v.animator().alphaValue = 1
                }
            } else {
                v.alphaValue = 1
            }
            shown.append(id)
        }
        for (id, other) in runtimes where !newSet.contains(id) {
            other.browser.containerView.isHidden = true
            if other.browser.containerView.superview !== container {
                other.browser.containerView.removeFromSuperview()
                container.addSubview(other.browser.containerView)
            }
        }
        visibleTabIDs = shown
        if let np = nowPlaying, np.onScreen != Set(shown) { np.onScreen = Set(shown) }
        visibleTabID = focused.flatMap { newSet.contains($0) ? $0 : nil } ?? shown.first
        if wasVisible != Set(shown) {
            HitchMonitor.mark("page-shown")
            if let rt = visibleRuntime {
                Perf.visibleSite(rt.browser.isIncognito ? nil : SiteNames.siteHost(of: rt.browser.currentURL))
                Perf.phase("firstPageShown")
            }
        }
        if focus, let f = visibleTabID, let rt = runtimes[f] { rt.browser.setFocused(true) }
        for id in shown where !wasVisible.contains(id) {
            if let rt = runtimes[id] {
                // A loading or uncommitted page (an initial download, a 204) isn't captured: a capture of an uncommitted
                // page never answers and keeps macOS from sleeping the display (#136, #1554).
                if PageCaptureReadiness.automaticProblem(isCreated: rt.browser.isCreated, isClosed: rt.browser.isClosed,
                                                         isLoading: rt.browser.isLoading, hasCommittedLoad: rt.browser.hasCommittedLoad) == nil {
                    scheduleSnapshot(id)
                }
                log(id, "shown: \(site(rt.browser.currentURL, id, rt.browser))\(rt.browser.isLoading ? ", loading" : "")\(rt.browser.isCreated ? "" : ", page not created yet")")
                // A loading page is probed once it has loaded (didChangeLoading), or says it never did.
                scheduleProbe(id, rt, after: rt.browser.isLoading ? 12 : 3)
            }
        }
        syncDevToolsVisibility()
        delegate?.browserManagerPageWindowsChanged(focus: focus)
        if wasVisible != Set(shown) { Perf.time(.tabSwitch, ms: Perf.ms(since: started) - creating) }
        askNextPermission()
    }

    // MARK: Diagnostics

    /// Tab ids are cut to 8 characters, enough to follow one tab through the log.
    private func log(_ id: UUID, _ message: String) { DriftLog.note("tab \(id.uuidString.prefix(8)) \(message)") }

    /// The page's own profile when there is one: an incognito tab can leave the store before a late line.
    private func site(_ url: String, _ id: UUID, _ browser: DriftBrowser? = nil) -> String {
        browser?.isIncognito ?? store.isIncognito(item: id) ? "(incognito)" : DriftLog.host(url)
    }

    /// A moment after a tab comes on screen and its page has loaded, the log gets what the page
    /// holds and where Drift put it: for the tab that "shows a white page until reloaded", the line
    /// that says why. Not sooner: the probe runs in the page, which is busiest while it loads (#136).
    private func scheduleProbe(_ id: UUID, _ rt: TabRuntime, after delay: TimeInterval) {
        rt.probeWork?.cancel()
        let work = DispatchWorkItem { [weak self, weak rt] in
            guard let self, let rt, self.runtimes[id] === rt else { return }
            rt.probeWork = nil
            guard self.visibleTabIDs.contains(id) else { return }
            PageProbe.run(rt.browser) { [weak self] probe in
                guard let self, self.runtimes[id] === rt else { return }
                self.log(id, "page \(self.site(rt.browser.currentURL, id, rt.browser))\(rt.browser.isLoading ? " still loading" : ""): \(probe) \(PageProbe.viewState(rt))")
            }
        }
        rt.probeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Tab switcher thumbnails

    /// Chromium renders nothing for a hidden page, so thumbnails are taken while a tab is
    /// on screen: a moment after it appears or finishes loading, and when the switcher opens.
    // MARK: Page history

    /// The tab's back and forward list goes to its file a second after the page settles, so a
    /// burst of loads (redirects, pushState) writes once.
    private func scheduleHistorySave(_ id: UUID) {
        guard let rt = runtimes[id], !rt.browser.isIncognito else { return }
        rt.historyWork?.cancel()
        rt.historyWork = clock.after(1) { [weak self] in self?.saveHistory(id) }
    }

    /// Asks the page for its back and forward list and saves it as the tab's (PageHistory, #273),
    /// as Chrome's session service and Arc keep it: Chromium's serialized entries, or WKWebView's
    /// interactionState. Incognito pages and easels keep none; a page with nothing committed
    /// leaves the last saved list. `now` writes before `completion` (quit).
    func saveHistory(_ id: UUID, now: Bool = false, completion: (() -> Void)? = nil) {
        guard let rt = runtimes[id], !rt.browser.isIncognito, rt.browser.isCreated,
              !rt.browser.isClosed, store.item(id)?.isTab == true else { completion?(); return }
        rt.historyWork?.cancel()
        rt.historyWork = nil
        if let page = rt.browser as? WebKitBrowser {
            if let state = page.savedInteractionState {
                PageHistoryStore.shared.save(PageHistory(engine: .webKit, url: page.currentURL, state: state, savedAt: clock.now), for: id, now: now)
            }
            completion?()
            return
        }
        rt.browser.sendDevToolsMethod("Drift.getHistory", params: "{}") { [weak self, weak rt] result, _ in
            MainActor.assumeIsolated {
                defer { completion?() }
                guard let self, let rt, self.runtimes[id] === rt, let result,
                      let reply = try? JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
                      let encoded = reply["history"] as? String, let state = Data(base64Encoded: encoded), !state.isEmpty,
                      let url = reply["url"] as? String else { return }
                PageHistoryStore.shared.save(PageHistory(engine: .chromium, url: url, state: state, index: reply["index"] as? Int ?? 0,
                                                         savedAt: self.clock.now), for: id, now: now)
            }
        }
    }

    /// Every page's list, written before `completion` (quit).
    func saveAllHistory(completion: @escaping () -> Void) {
        let group = DispatchGroup()
        for id in runtimes.keys {
            group.enter()
            saveHistory(id, now: true) { group.leave() }
        }
        group.notify(queue: .main, execute: completion)
    }

    func browser(_ browser: DriftBrowser, didRestoreHistoryEntries count: Int, error: String?) {
        guard let id = tabID(of: browser) else { return }
        if let error { log(id, "opens without its history: \(error)") } else { log(id, "opens with \(count) \(count == 1 ? "page" : "pages") of history") }
    }

    private func scheduleSnapshot(_ id: UUID, after delay: TimeInterval = 1) {
        guard let rt = runtimes[id] else { return }
        rt.snapshotWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.captureSnapshot(id) }
        rt.snapshotWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The visible viewport, cropped to the switcher's thumbnail shape from the top.
    /// No `clip`: a clipped screenshot makes Chromium emulate the clip's size and scale on
    /// the live page, which drew the page shrunk into its corner for a few frames, a
    /// second after every tab switch and page load. Without one it copies the frame
    /// already on screen, and the crop and downscale happen here instead.
    func captureSnapshot(_ id: UUID, completion: (() -> Void)? = nil) {
        guard let rt = runtimes[id], visibleTabIDs.contains(id),
              PageCaptureReadiness.automaticProblem(isCreated: rt.browser.isCreated, isClosed: rt.browser.isClosed,
                                                    isLoading: rt.browser.isLoading, hasCommittedLoad: rt.browser.hasCommittedLoad) == nil else {
            completion?()
            return
        }
        rt.browser.sendDevToolsMethod("Page.captureScreenshot", params: #"{"format":"jpeg","quality":80,"optimizeForSpeed":true}"#) { [weak self, weak rt] shot, _ in
            DispatchQueue.global(qos: .utility).async {
                let image = shot.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                    .flatMap { $0["data"] as? String }.flatMap { Data(base64Encoded: $0) }.flatMap(Self.thumbnail(fromViewport:))
                DispatchQueue.main.async {
                    if let image, let rt, self?.runtimes[id] === rt { rt.snapshot = image }
                    completion?()
                }
            }
        }
    }

    /// The top of the viewport at the thumbnail's aspect ratio, centred horizontally,
    /// at most twice the thumbnail's width in pixels.
    nonisolated private static func thumbnail(fromViewport data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(source, 0, nil), full.width > 0, full.height > 0 else { return nil }
        let thumb = TabSwitcherMetrics.thumbnail
        let aspect = thumb.width / thumb.height
        let w = CGFloat(full.width), h = CGFloat(full.height)
        let cw = min(w, h * aspect), ch = cw / aspect
        guard let crop = full.cropping(to: CGRect(x: ((w - cw) / 2).rounded(), y: 0, width: cw.rounded(), height: ch.rounded())) else { return nil }
        let outW = Int(min(cw, thumb.width * 2).rounded()), outH = Int((CGFloat(outW) / aspect).rounded())
        guard outW > 0, outH > 0,
              let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        return ctx.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: outW, height: outH)) }
    }

    func unload(_ tabID: UUID) {
        // CEF closes asynchronously. Retire ownership first so reopening the tab
        // creates a new browser, and late callbacks cannot mutate its replacement.
        guard let rt = release(tabID) else { return }
        log(tabID, "closes its page")
        Perf.cancel(.pageLoad, tabID.uuidString)
        Perf.cancel(.tabWake, tabID.uuidString)
        pageClosed(tabID)
        rt.browser.containerView.isHidden = true
        closingBrowsers[ObjectIdentifier(rt.browser)] = rt.browser
        rt.browser.close()
        delegate?.browserManagerDidUpdate(tabID)
        delegate?.browserManagerPageWindowsChanged(focus: false)
    }

    // MARK: Tab sleeping

    /// The pages `policy` picks (by default Arc's: out of sight 4 hours, not one of the 10 tabs
    /// used last) are discarded like Arc's: Chromium ends the page and keeps its back/forward list
    /// and scroll position, and loads it again when the tab is shown. Pages that are loading,
    /// playing sound, recording, in Picture in Picture or DevTools, holding text the user typed,
    /// asking before they close (their own onbeforeunload), in a call (even with the camera and
    /// microphone off) or using a device stay awake, and are asked again only after
    /// `refusalBackoff`; those don't count toward the policy's limit. The log says once why a page
    /// stays awake.
    func sleepIdleTabs(_ policy: TabSleepPolicy) {
        let now = clock.now
        let cutoff = now.addingTimeInterval(-policy.hiddenFor)
        var asked = 0, waiting = 0
        var held: [TabSleepPolicy.Hold: Int] = [:]
        let pass = SleepPass(reason: policy.reason, done: sleepPassLogged)
        for id in policy.candidates(sleepPages, visible: visibleTabIDs, protectedRecent: protectedRecentTabs, now: now) {
            guard let rt = runtimes[id] else { continue }
            if let hold = sleepHold(rt, before: cutoff) {
                held[hold, default: 0] += 1
                passOver(rt, hold)
                continue
            }
            rt.sleepHold = nil
            guard rt.sleepProbeAfter.map({ $0 <= now }) ?? true else {
                waiting += 1
                continue
            }
            if let limit = policy.limit, asked >= limit { break }
            asked += 1
            let b = rt.browser
            let url = b.currentURL
            let navigationRevision = rt.navigationRevision
            // Drift's isolated world sees typed text and media; the page's own onbeforeunload is only
            // visible from the page's world, so that's asked second.
            b.evaluate(inIsolatedWorld: PageScript.world, params: Self.sleepProbe) { [weak self, weak rt] result, _ in
                DispatchQueue.main.async {
                    guard let self, let rt, self.stillSleepable(id, rt, url, navigationRevision, cutoff) else { return }
                    let refusal = Self.sleepRefusal(result)
                    guard refusal.isEmpty else { return self.keepAwake(rt, url, refusal, pass) }
                    rt.browser.sendDevToolsMethod("Runtime.evaluate", params: Self.beforeUnloadProbe) { [weak self, weak rt] result, _ in
                        DispatchQueue.main.async {
                            guard let self, let rt, self.stillSleepable(id, rt, url, navigationRevision, cutoff) else { return }
                            let refusal = Self.sleepRefusal(result)
                            guard refusal.isEmpty else { return self.keepAwake(rt, url, refusal, pass) }
                            // Chromium knows about calls, devices and capture that the page's own
                            // world can't show; an older CEF without Drift's methods doesn't say.
                            rt.browser.sendDevToolsMethod("Drift.getFreezingState", params: "{}") { [weak self, weak rt] result, _ in
                                DispatchQueue.main.async {
                                    guard let self, let rt, self.stillSleepable(id, rt, url, navigationRevision, cutoff) else { return }
                                    let refusal = TabSleepPolicy.refusal(freezingReasons: Self.freezingReasons(result))
                                    guard refusal.isEmpty else { return self.keepAwake(rt, url, refusal, pass) }
                                    self.discard(id, rt, url, policy, pass)
                                }
                            }
                        }
                    }
                }
            }
        }
        // A pressure sweep that asks nothing says why (#237); the minute's timer pass, with
        // nothing old enough most of the time, stays quiet.
        if asked == 0, policy.reason == .memoryPressure {
            let why = policy.nothingToClose(sleepPages, visible: visibleTabIDs, held: held, waiting: waiting, now: now)
            DriftLog.note("tab sleep for memory pressure closes nothing: \(why)")
        }
    }

    /// One pass's closed pages, logged as one line once the last of its pages has answered and
    /// its callbacks let it go (#237: a sweep of twelve pages wrote twelve identical lines).
    private final class SleepPass {
        var log: TabSleepPolicy.PassLog
        let done: (TabSleepPolicy.PassLog) -> Void
        init(reason: TabSleepPolicy.Reason, done: @escaping (TabSleepPolicy.PassLog) -> Void) {
            log = TabSleepPolicy.PassLog(reason: reason)
            self.done = done
        }
        deinit { done(log) }
    }

    /// Where a finished pass's lines go: drift.log (a test reads them here).
    var sleepPassLogged: (TabSleepPolicy.PassLog) -> Void = { for line in $0.lines { DriftLog.note(line) } }

    /// Why a slept tab will reload, kept across an unload so the next open can say so.
    private var reloadWhy: [UUID: TabSleepPolicy.Reason] = [:]

    private func explainReload(_ id: UUID) {
        guard let why = reloadWhy.removeValue(forKey: id) else { return }
        delegate?.browserManagerReloadedSleptTab(id, reason: why)
    }

    /// Chrome's in-place discard (needs WebContentsDiscard). A CEF without it
    /// answers an error: the page closes instead, and its tab loads the URL again when shown.
    private func discard(_ id: UUID, _ rt: TabRuntime, _ url: String, _ policy: TabSleepPolicy, _ pass: SleepPass) {
        rt.browser.sendDevToolsMethod("Drift.discard", params: "{}") { [weak self, weak rt] result, error in
            DispatchQueue.main.async {
                guard let self, let rt, self.runtimes[id] === rt, !self.visibleTabIDs.contains(id) else { return }
                let reply = error == nil ? Self.jsonObject(result) : nil
                let discarded = reply?["discarded"] as? Bool == true
                // Chromium keeps a page whose navigation was about to commit; ask again later.
                // A split's copy can't wait: the hidden page would play on. It closes instead.
                if error == nil, !discarded, policy.reason != .splitCopy { return self.keepAwake(rt, url, "navigating", pass) }
                self.sleptTabs.insert(id)
                self.reloadWhy[id] = policy.reason
                Perf.count(.tabSlept, policy.reason.rawValue)
                if !rt.browser.isIncognito {
                    pass.log.closed(host: DriftLog.host(url), hiddenFor: self.clock.now.timeIntervalSince(rt.hiddenAt ?? self.clock.now),
                                    discarded: discarded, processEnded: reply?["processEnded"] as? Bool == true)
                }
                guard discarded else { return self.unload(id) }
                rt.discarded = true
                rt.soundPlaying = false
                rt.sleepRefusal = nil
                // Its page is gone, as a closed one's is: the card would play nothing (#275).
                self.nowPlaying?.remove(id)
                if rt.freezeVoted { self.setFreezingVote(rt, false) }
                self.delegate?.browserManagerDidUpdate(id)
            }
        }
    }

    /// An MCP client works in the page (MCPServer): that counts as use, so sleeping and freezing
    /// wait as they do after the user looks at a tab, and a discarded page loads again.
    func touchedByAgent(_ id: UUID) {
        guard let rt = runtimes[id] else { return }
        if rt.hiddenAt != nil { rt.hiddenAt = clock.now }
        if rt.freezeVoted { setFreezingVote(rt, false) }
        wake(id, rt)
    }

    /// Shown again: Chromium loads a discarded page when it becomes visible; load starts it
    /// now, as Chrome does on selecting the tab, so a covered window doesn't wait.
    private func wake(_ id: UUID, _ rt: TabRuntime) {
        guard rt.discarded else { return }
        rt.discarded = false
        if sleptTabs.remove(id) != nil { Perf.begin(.tabWake, id.uuidString) }
        explainReload(id)
        log(id, "loads its discarded page again")
        rt.browser.sendDevToolsMethod("Drift.load", params: "{}") { _, _ in }
    }

    private static func jsonObject(_ s: String?) -> [String: Any]? {
        s?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// getFreezingState's reasons for the page and the pages connected to it.
    private static func freezingReasons(_ result: String?) -> [String] {
        guard let json = jsonObject(result) else { return [] }
        return (json["reasons"] as? [String] ?? []) + (json["connectedReasons"] as? [String] ?? [])
    }

    private func stillSleepable(_ id: UUID, _ rt: TabRuntime, _ url: String, _ revision: UInt, _ cutoff: Date) -> Bool {
        runtimes[id] === rt && rt.navigationRevision == revision && rt.browser.currentURL == url && canSleep(rt, before: cutoff)
    }

    /// Asked again after the back-off; the log names the site once per reason (never an incognito
    /// one), and the recorder counts the page once per reason and its later refusals as retries (#214).
    private func keepAwake(_ rt: TabRuntime, _ url: String, _ refusal: String, _ pass: SleepPass) {
        rt.sleepProbeAfter = clock.now.addingTimeInterval(Self.refusalBackoff)
        pass.log.refused(refusal)
        guard rt.sleepRefusal != refusal else { return Perf.count(.sleepRetry, refusal) }
        Perf.count(.sleepRefusal, refusal)
        if !rt.browser.isIncognito { DriftLog.note("tab sleep keeps \(DriftLog.host(url)) awake: \(refusal)") }
        rt.sleepRefusal = refusal
    }

    /// A candidate held awake before its page is asked (loading, DevTools…): said once per reason,
    /// so a sweep that comes late can be explained from drift.log and the recorder (#214).
    private func passOver(_ rt: TabRuntime, _ hold: TabSleepPolicy.Hold) {
        guard rt.sleepHold != hold else { return }
        rt.sleepHold = hold
        Perf.count(.sleepSkip, hold.rawValue)
        if !rt.browser.isIncognito { DriftLog.note("tab sleep passes over \(DriftLog.host(rt.browser.currentURL)): \(hold.rawValue)") }
    }

    static let refusalBackoff: TimeInterval = 10 * 60

    /// Arc's WebContentLifecycleOptimization freezes a page out of sight for `timeToFreezeTab`
    /// (30 minutes), unless it is one of the 10 tabs used last or has a media player open, by
    /// voting for it in Chromium's freezing policy (its freeze token). The policy freezes it only
    /// while nothing it knows forbids that: sound now or lately, capture, a Web Lock or IndexedDB
    /// lock, a device, a WebRTC connection, notification permission. Showing the tab drops the
    /// vote. Drift.setFreezingVote is the engine's (chromium/browser/drift_page_methods.cc);
    /// an older CEF answers that the method doesn't exist and nothing freezes (GitHub #136).
    /// On battery (TabFreezePolicy) pages rest sooner and fewer recent tabs are kept, and chat, mail
    /// and calendar pages never get a vote, so they stay connected.
    func freezeIdleTabs(hiddenLongerThan seconds: TimeInterval, keepingRecent: Int = TabSleepPolicy.protectedRecentTabs) {
        let cutoff = clock.now.addingTimeInterval(-seconds)
        let recent = TabSleepPolicy.recentlyShown(sleepPages, visible: visibleTabIDs, count: keepingRecent)
        for (id, rt) in runtimes {
            let b = rt.browser
            let vote = !recent.contains(id) && !rt.discarded && rt.hiddenAt.map { $0 < cutoff } == true && b.isCreated && !b.isClosed
                && !(nowPlaying?.entries.contains { $0.id == id } ?? false) && !TabFreezePolicy.staysConnected(b.currentURL)
            if vote != rt.freezeVoted { setFreezingVote(rt, vote) }
        }
    }

    private func setFreezingVote(_ rt: TabRuntime, _ vote: Bool) {
        rt.freezeVoted = vote
        log(rt.tabID, vote ? "votes to freeze its page" : "drops its freezing vote")
        rt.browser.sendDevToolsMethod("Drift.setFreezingVote", params: vote ? #"{"vote":true}"# : #"{"vote":false}"#) { _, error in
            guard let error, vote, !Self.loggedFreezingError else { return }
            Self.loggedFreezingError = true
            DispatchQueue.main.async { DriftLog.note("tab freezing unavailable: \(error)") }
        }
    }

    private static var loggedFreezingError = false

    /// Arc never freezes or discards the pages of the 10 tabs used last, however long ago that
    /// was (TabSleepPolicy.protectedRecentTabs, GitHub #136).
    var protectedRecentTabs = TabSleepPolicy.protectedRecentTabs

    private var sleepPages: [TabSleepPolicy.Page] {
        // A discarded page has given its memory back, like a closed one: it holds none of the 10 places.
        runtimes.values.filter { !$0.discarded }.map { TabSleepPolicy.Page(id: $0.tabID, hiddenAt: $0.hiddenAt, audibleAt: $0.audibleAt) }
    }

    /// The tabs on screen now, then the ones hidden most recently, up to `protectedRecentTabs`.
    private var recentlyShown: Set<UUID> {
        TabSleepPolicy.recentlyShown(sleepPages, visible: visibleTabIDs, count: protectedRecentTabs)
    }

    private func canSleep(_ rt: TabRuntime, before cutoff: Date) -> Bool { sleepHold(rt, before: cutoff) == nil }

    private func sleepHold(_ rt: TabRuntime, before cutoff: Date) -> TabSleepPolicy.Hold? {
        let b = rt.browser
        var state = TabSleepPolicy.PageState(discarded: rt.discarded, hiddenAt: rt.hiddenAt, audibleAt: rt.audibleAt,
                                         visible: visibleTabIDs.contains(rt.tabID), created: b.isCreated, closed: b.isClosed,
                                         loading: b.isLoading, pictureInPicture: b.isInPictureInPicture,
                                         capturing: b.isCapturingMedia, audible: b.isAudible, devTools: b.hasDevTools)
        state.pinnedApp = store.settings.pinnedTabsAsApps && (store.isPinned(rt.tabID) || store.isFavorite(rt.tabID))
        return TabSleepPolicy.hold(state, before: cutoff)
    }

    /// In Drift's isolated world: "" when the page has nothing to lose, else why it must stay: text
    /// the user typed that is still there on the same URL (PageScript records trusted input;
    /// values a framework set, or text submitted by a navigation, don't count). Whether it plays
    /// is Chromium's to say, as in Chrome and Arc (`audible`, `audibleAt`): a video Chromium
    /// suspends in a hidden tab still reads `paused == false` here, and kept every YouTube tab
    /// awake all night (#275).
    private static let sleepProbe: String = {
        let js = """
        (() => {
          const edited = e => e.isContentEditable ? e.textContent.trim() !== ''
            : e.type === 'checkbox' || e.type === 'radio' ? e.checked !== e.defaultChecked
            : e.tagName === 'SELECT' ? [...e.options].some(o => o.selected !== o.defaultSelected)
            : (e.value ?? '') !== '';
          for (const [e, href] of window.__drift?.typed ?? []) {
            if (!e.isConnected || href !== location.href) { window.__drift.typed.delete(e); continue; }
            if (edited(e)) return 'typed';
          }
          return '';
        })()
        """
        return evaluateParams(js, userGesture: false)
    }()

    /// In the page's world (leaves nothing behind): the page's own onbeforeunload. Listeners a
    /// framework adds with addEventListener don't count: nearly every app registers one, and the
    /// user never sees most of them fire.
    private static let beforeUnloadProbe = evaluateParams("typeof window.onbeforeunload === 'function' ? 'beforeunload' : ''", userGesture: false)

    /// The probe's answer; anything but a clean "" (an exception, no reply) refuses.
    private static func sleepRefusal(_ result: String?) -> String {
        guard let data = result?.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "no reply" }
        guard json["exceptionDetails"] == nil else { return "probe failed" }
        guard let value = (json["result"] as? [String: Any])?["value"] as? String else { return "no reply" }
        return value
    }

    /// Drop runtimes whose tabs no longer exist (archived, deleted). A page can't change
    /// its Chromium profile: one whose tab moved to a space with another profile, or whose
    /// space switched profiles, closes and loads its URL again there when shown.
    func pruneMissingTabs() {
        for id in runtimes.keys where store.item(id)?.isTab != true { unload(id) }
        sleptTabs = sleptTabs.filter { store.item($0)?.isTab == true }
        for (id, rt) in runtimes where store.item(id)?.isTab == true && !inRightProfile(rt) {
            release(id)?.browser.close()
        }
    }

    private func inRightProfile(_ rt: TabRuntime) -> Bool {
        rt.browser.isIncognito || rt.browser.profilePath == store.profilePath(item: rt.tabID)
    }

    func closeAll() {
        dropSpare()
        for id in Array(runtimes.keys) { unload(id) }
    }

    func layoutVisible() {
        for id in visibleTabIDs {
            guard let v = runtimes[id]?.browser.containerView else { continue }
            v.frame = v.superview?.bounds ?? container.bounds
        }
    }

    func tabID(of browser: DriftBrowser) -> UUID? {
        guard let id = byBrowser[ObjectIdentifier(browser)], runtimes[id]?.browser === browser else { return nil }
        return id
    }

    /// The tab on screen whose page `view` (Chromium's page view or one inside it) belongs to.
    func visibleTabID(ofPageView view: NSView) -> UUID? {
        visibleTabIDs.first { id in runtimes[id].map { view.isDescendant(of: $0.browser.containerView) } ?? false }
    }

    // MARK: Delete browsing data

    /// Chrome's Settings page (its Delete browsing data dialog) runs in Chromium; the command
    /// bar's history is Drift's. Hear the dialog's "Delete data" and clear the same history here.
    /// One wait per page (a second load finds the first); the page answers once, then it waits
    /// again.
    private func watchClearBrowsingData(_ browser: DriftBrowser) {
        let js = """
        (() => {
          if (typeof chrome === 'undefined' || typeof chrome.send !== 'function') return null;
          return window.__driftClearBrowsingData ??= new Promise(resolve => {
            const send = chrome.send;
            chrome.send = function (name, args) {
              if (name === 'clearBrowsingData') {
                chrome.send = send;
                window.__driftClearBrowsingData = null;
                resolve(JSON.stringify((args ?? []).slice(1)));
              }
              return send.apply(this, arguments);
            };
          });
        })()
        """
        let params: [String: Any] = ["expression": js, "returnByValue": true, "awaitPromise": true]
        let json = String(data: try! JSONSerialization.data(withJSONObject: params), encoding: .utf8)!
        browser.sendDevToolsMethod("Runtime.evaluate", params: json) { [weak self, weak browser] result, _ in
            DispatchQueue.main.async {
                guard let self, let browser, let message = Self.stringResult(result) else { return }
                if let range = BrowsingDataClear.historyRange(messageJSON: message, now: self.clock.now) { self.store.clearHistory(range) }
                if browser.currentURL.hasPrefix("chrome://settings") { self.watchClearBrowsingData(browser) }
            }
        }
    }

    // MARK: Picture in Picture

    /// Arc: "Enable Picture in Picture when you leave a video tab". The request
    /// goes out as the page is hidden, so the video keeps playing in the
    /// floating window; the page answers through didChangePictureInPicture.
    /// It goes through the protocol's user gesture like the player's button:
    /// the key press that lends the page activation raced the page going
    /// hidden, and PiP sometimes never opened.
    ///
    /// A call goes first through Chrome's own automatic Picture in Picture
    /// (AutoPictureInPictureTabHelper, which Arc uses for Google Meet), driven by Drift's tab switch
    /// since CEF has no tab strip for it to watch (`Drift.autoPictureInPicture`). A page that uses
    /// the camera or microphone and registered an `enterpictureinpicture` media session handler
    /// has it run, and Chromium lets it open its Picture in Picture window without a gesture:
    /// Meet's "Automatic picture-in-picture" opens a Document Picture in Picture window of the
    /// call, which no `<video>` request can (GitHub #198). Chrome's per-site permission for
    /// automatic picture-in-picture applies. Any other page gets the video request; `video: false`
    /// skips that (a silent page when the window goes out of sight). The Site Control Center turns
    /// it off or on for one site (#326).
    private func leaveTab(_ tabID: UUID, video: Bool = true) {
        guard let rt = runtimes[tabID], store.settings.allowsAutoPictureInPicture(url: rt.browser.currentURL),
              !rt.browser.isInPictureInPicture else { return }
        rt.pendingAutoPictureInPicture = true
        guard rt.browser.isCapturingMedia, !(rt.browser is WebKitBrowser) else {
            if video { requestPictureInPicture(tabID, automatic: true) }
            return
        }
        let asked = clock.now
        rt.browser.sendDevToolsMethod("Drift.autoPictureInPicture", params: #"{"tab":"hidden"}"#) { [weak self, weak rt] result, _ in
            DispatchQueue.main.async {
                guard let self, let rt, self.runtimes[tabID] === rt else { return }
                let answer = Self.jsonObject(result) ?? [:]
                if answer["asked"] as? Bool == true {
                    self.log(tabID, "asks the page for Picture in Picture")
                    rt.sessionPictureInPictureAt = asked
                    // Back on the tab before Chromium answered.
                    if !rt.pendingAutoPictureInPicture { self.returnToTab(rt) }
                    rt.pendingAutoPictureInPicture = false
                } else if answer["pictureInPicture"] as? Bool == true {
                    rt.pendingAutoPictureInPicture = false
                } else if video, rt.pendingAutoPictureInPicture {
                    self.requestPictureInPicture(tabID, automatic: true)
                } else {
                    rt.pendingAutoPictureInPicture = false
                }
            }
        }
    }

    /// A split pane that stands in for a pinned tab: the Today copy `createSplit` and
    /// `addToSplit` make of a pinned or favorite tab, which loads the page anew.
    private func isSplitCopy(_ paneID: UUID, of tabID: UUID) -> Bool {
        guard let split = store.splitContaining(paneID), !split.children.contains(tabID) else { return false }
        return store.paneID(for: tabID, in: split) == paneID
    }

    /// A pinned tab whose page the split's copy now shows (⌥Return in the command bar on a pinned
    /// YouTube tab): Arc puts the pinned tab to sleep rather than opening its video in Picture in
    /// Picture, so one video plays, in the split (reported on X, 4 Nov). The page is discarded in
    /// place like any sleeping tab, and loads again when the pinned tab is selected.
    private func hibernate(_ tabID: UUID) {
        guard let rt = runtimes[tabID], !rt.browser.isInPictureInPicture else { return }
        log(tabID, "sleeps: its split copy shows the page")
        discard(tabID, rt, rt.browser.currentURL, .splitCopy, SleepPass(reason: .splitCopy, done: sleepPassLogged))
    }

    /// The window is out of sight: covered by another app, on another desktop or in the Dock.
    private(set) var windowCovered = false

    /// Arc's presentPipForOccludedWindow: a window out of sight and not key leaves its video tabs
    /// the way a tab switch does (a four-finger swipe to another desktop, another app on top), and
    /// the video comes back when the window is key again. Only pages playing sound get the video
    /// request: it wants an unmuted video playing, and a page without one in its main frame gets
    /// the activation nudge, which an app switch shouldn't send to every page. A call (camera or
    /// microphone in use) has its own `enterpictureinpicture` handler run (Meet, #198).
    func windowVisibilityChanged(covered: Bool) {
        guard covered != windowCovered else { return }
        windowCovered = covered
        for id in visibleTabIDs {
            guard let rt = runtimes[id] else { continue }
            if covered {
                // A WebKit page's own fullscreen window covers this one: that is the video on
                // screen, not out of sight. Asked then, WebKit's Picture in Picture got stuck in its
                // transition and never opened for that video again.
                if rt.browser.isAudible || rt.browser.isCapturingMedia, !PageEngines.isInOwnFullscreen(rt.browser) {
                    leaveTab(id, video: rt.browser.isAudible)
                }
            } else if rt.autoPictureInPicture || rt.pendingAutoPictureInPicture || rt.sessionPictureInPictureAt != nil {
                returnToTab(rt)
            }
        }
    }

    func browser(_ browser: DriftBrowser, didChangePictureInPicturePlayback playing: Bool) {
        PictureInPictureChrome.shared.isPlaying = playing
    }

    /// Picture in Picture's "back to tab": select the tab, bring its window up
    /// and put the video back in the page (also when the tab was already selected).
    private func bringToFront(_ tabID: UUID) {
        store.selectTab(tabID, window: windowID)
        container.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        runtimes[tabID]?.browser.exitPictureInPicture()
    }

    /// Back on the tab: the video comes home. Arc closes its Picture in Picture
    /// window whenever the tab it came from is in front again, however it was
    /// opened (observed on 1.168: the window went away the moment its source
    /// window became key).
    private func returnToTab(_ rt: TabRuntime) {
        rt.pendingAutoPictureInPicture = false
        if rt.browser.isInPictureInPicture { rt.browser.exitPictureInPicture() }
        if let asked = rt.sessionPictureInPictureAt {
            rt.sessionPictureInPictureAt = nil
            closeAutomaticPictureInPicture(rt, again: clock.now.timeIntervalSince(asked) < 2)
        }
    }

    /// Chrome closes the window automatic Picture in Picture opened when its tab is in front
    /// again, and the page takes its content back as the window goes (Meet's call returns to the
    /// tab). A window the page was still opening (the user came straight back) is closed once it
    /// is up, a second later, if the tab is still in front.
    private func closeAutomaticPictureInPicture(_ rt: TabRuntime, again: Bool) {
        rt.browser.sendDevToolsMethod("Drift.autoPictureInPicture", params: #"{"tab":"shown"}"#) { _, _ in }
        guard again else { return }
        clock.after(1) { [weak self, weak rt] in
            guard let self, let rt, self.visibleTabIDs.contains(rt.tabID), !self.windowCovered else { return }
            rt.browser.sendDevToolsMethod("Drift.autoPictureInPicture", params: #"{"tab":"shown"}"#) { _, _ in }
        }
    }

    func browser(_ browser: DriftBrowser, didChangePictureInPicture active: Bool) {
        guard let id = tabID(of: browser), let rt = runtimes[id] else { return }
        if let np = nowPlaying, np.pictureInPicture.contains(id) != active {
            if active { np.pictureInPicture.insert(id) } else { np.pictureInPicture.remove(id) }
        }
        log(id, active ? "enters Picture in Picture" : "leaves Picture in Picture")
        // WebKit's video goes to the system's own Picture in Picture window, with its own controls.
        if browser is WebKitBrowser {
        } else if active {
            // The floating window's hover controls act on this tab.
            PictureInPictureChrome.shared.actions = PictureInPictureActions(
                backToTab: { [weak self] in self?.bringToFront(id) },
                togglePlayback: { [weak browser] in browser?.togglePictureInPicturePlayback() },
                skip: { [weak browser] s in browser?.skipPictureInPicture(by: s) },
                close: { [weak browser] in browser?.closePictureInPicture() })
            PictureInPictureChrome.shared.isPlaying = browser.isPictureInPicturePlaying
            PictureInPictureChrome.shared.address = PictureInPictureLayout.address(of: browser.currentURL)
            PictureInPictureChrome.shared.videoEntered()
        } else {
            PictureInPictureChrome.shared.videoLeft()
        }
        if active {
            rt.autoPictureInPicture = rt.pendingAutoPictureInPicture
            rt.pendingAutoPictureInPicture = false
            // The request from leaving the tab landed after the user came back.
            if rt.autoPictureInPicture, id == visibleTabID, !windowCovered { browser.exitPictureInPicture() }
        } else {
            rt.autoPictureInPicture = false
        }
        delegate?.browserManagerDidUpdate(id)
    }

    // MARK: DriftBrowserDelegate

    func browser(_ browser: DriftBrowser, didChangeTitle title: String) {
        guard let id = tabID(of: browser) else { return }
        store.updateTab(id, title: title)
        delegate?.browserManagerDidUpdate(id)
    }

    func browser(_ browser: DriftBrowser, didChangeMediaCapture capturing: Bool) {
        guard let id = tabID(of: browser) else { return }
        log(id, capturing ? "uses the camera or microphone" : "stopped using the camera and microphone")
        delegate?.browserManagerDidUpdate(id)
    }

    func browser(_ browser: DriftBrowser, didChangeAudible audible: Bool) {
        guard let id = tabID(of: browser) else { return }
        runtimes[id]?.audibleAt = clock.now
        if let np = nowPlaying {
            if np.entries.contains(where: { $0.id == id }) {
                np.update(id) { $0.playing = audible }
            } else if audible {
                np.entries.append(.init(id: id, playing: true))
            }
            if audible { refreshMediaControls(id) }
        }
        delegate?.browserManagerDidUpdate(id)
    }

    /// Sound starting or stopping at once (the speaker and player cards keep the audible hold): a
    /// card paused then resumed within that hold needs the immediate start event.
    func browser(_ browser: DriftBrowser, didChangeSoundPlaying playing: Bool) {
        guard let id = tabID(of: browser), let rt = runtimes[id] else { return }
        let changed = rt.soundPlaying != playing
        rt.soundPlaying = playing
        let resumesCard = playing && nowPlaying?.entries.contains(where: { $0.id == id && !$0.playing }) == true
        if resumesCard { nowPlaying?.update(id) { $0.playing = true } }
        guard changed || resumesCard else { return }
        delegate?.browserManagerDidUpdate(id)
    }

    // MARK: Now playing

    /// Play/pause, previous and next for the sidebar player. The page's own media session
    /// handlers go first (YouTube, Spotify and SoundCloud skip tracks that way), else the page's
    /// media elements.
    func performNowPlaying(_ id: UUID, _ action: NowPlaying.Action) {
        let op: String
        switch action {
        case .togglePlayback: op = "toggle"
        case .previous: op = "previoustrack"
        case .next: op = "nexttrack"
        case .dismiss: op = "pause"; nowPlaying?.remove(id)
        case .pictureInPicture:
            requestPictureInPicture(id, automatic: false)
            return
        case .setVolume(let v):
            nowPlaying?.update(id) { $0.volume = v }
            let js = "(v => { if (window.__drift) window.__drift.volume = v; document.querySelectorAll('video,audio').forEach(m => m.volume = v); })(\(max(0, min(1, v))))"
            runtimes[id]?.browser.evaluate(inIsolatedWorld: PageScript.world, params: Self.evaluateParams(js, userGesture: false)) { _, _ in }
            return
        case .toggleMute, .show: return
        }
        guard let rt = runtimes[id] else { nowPlaying?.remove(id); return }
        if rt.browser is WebKitBrowser { return performWebKitNowPlaying(id, rt, op) }
        // Chromium routes the page's own media session handlers (YouTube, Spotify and SoundCloud
        // skip tracks that way), as Arc does: `Drift.mediaSession` runs the handler the way
        // Chrome's media keys do, and a page without one has its media elements played or paused.
        let run = { [weak self, weak rt] (op: String) in
            guard let rt else { return }
            rt.browser.sendDevToolsMethod("Drift.mediaSession", params: Self.jsonObjectString(["action": op])) { result, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if Self.jsonObject(result)?["handled"] as? Bool == true {
                        if op == "play" || op == "pause" { self.nowPlaying?.update(id) { $0.playing = op == "play" } }
                    } else if op == "play" || op == "pause" {
                        self.mediaElements(id, rt, op)
                    }
                }
            }
        }
        guard op == "toggle" else { return run(op) }
        mediaElements(id, rt, "state") { playing in run(playing ? "pause" : "play") }
    }

    /// The page's media elements: "state" reads whether any plays, "play" plays the one that
    /// played last (or the first), "pause" pauses them all. No user gesture: the page has been
    /// playing, so it already has its activation.
    private func mediaElements(_ id: UUID, _ rt: TabRuntime, _ op: String, then: ((Bool) -> Void)? = nil) {
        let js = """
        ((op) => {
          const media = [...document.querySelectorAll('video,audio')];
          const playing = media.some(m => !m.paused && !m.ended);
          if (op === 'pause') media.forEach(m => m.pause());
          else if (op === 'play') (media.find(m => m.currentTime > 0 && !m.ended) ?? media[0])?.play();
          return op === 'pause' ? 'paused' : op === 'play' || playing ? 'playing' : 'paused';
        })(\(Self.jsonString(op)))
        """
        rt.browser.evaluate(inIsolatedWorld: PageScript.world, params: Self.evaluateParams(js, userGesture: false)) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let state = Self.stringResult(result) else { return }
                if let then { return then(state == "playing") }
                self?.nowPlaying?.update(id) { $0.playing = state == "playing" }
            }
        }
    }

    /// A WebKit page: its media session handlers through PageScript's wrapper.
    private func performWebKitNowPlaying(_ id: UUID, _ rt: TabRuntime, _ op: String) {
        let js = """
        ((op) => {
          const drift = window.__drift, has = drift ? drift.query() : [];
          const media = [...document.querySelectorAll('video,audio')];
          const playing = media.some(m => !m.paused && !m.ended);
          if (op === 'toggle') op = playing ? 'pause' : 'play';
          if (has.includes(op)) drift.send(op);
          else if (op === 'pause') media.forEach(m => m.pause());
          else if (op === 'play') (media.find(m => m.currentTime > 0 && !m.ended) ?? media[0])?.play();
          return op === 'pause' ? 'paused' : op === 'play' ? 'playing' : playing ? 'playing' : 'paused';
        })(\(Self.jsonString(op)))
        """
        // No user gesture: the page has been playing, so it already has its activation, and the
        // page's own handlers shouldn't get a fresh one from Drift (PageScript).
        rt.browser.evaluate(inIsolatedWorld: PageScript.world, params: Self.evaluateParams(js, userGesture: false)) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let state = Self.stringResult(result) else { return }
                self?.nowPlaying?.update(id) { $0.playing = state == "playing" }
            }
        }
    }

    /// The player's Picture in Picture button, and leaving a video tab. The tab is (about to be) off
    /// screen, so the key press that lends a page user activation for the context menu's Picture in
    /// Picture doesn't reliably reach it; the protocol's user gesture does. Only a player in an
    /// iframe falls back to the page path. Leaving a tab takes only an audible, playing video of
    /// some size, as the page path does (muted ones are hover previews or GIF-like loops).
    ///
    /// The gesture goes only to a page that has such a video: a first look runs without one. A
    /// user gesture is a page's licence to open pop-ups for the next few seconds, and leaving any
    /// tab handed one out, so a page could open a window as it was left (#357).
    private func requestPictureInPicture(_ id: UUID, automatic: Bool) {
        guard let browser = runtimes[id]?.browser else { return }
        let script = { (request: Bool) in """
        ((auto, request) => {
          if (document.pictureInPictureElement) return 'ok';
          const area = v => { const r = v.getBoundingClientRect(); return r.width * r.height; };
          const v = [...document.querySelectorAll('video')].filter(v => !v.disablePictureInPicture && v.readyState >= 1)
            .filter(v => !auto || (!v.paused && !v.ended && !v.muted && v.volume > 0 && v.videoWidth > 0 && area(v) >= 20000))
            .sort((a, b) => ((b.paused ? 0 : 1) - (a.paused ? 0 : 1)) || (area(b) - area(a)))[0];
          if (!v) return 'none';
          return request ? v.requestPictureInPicture().then(() => 'ok', e => e.name + ': ' + e.message) : 'video';
        })(\(automatic), \(request))
        """ }
        func evaluate(_ request: Bool, then: @escaping (String?) -> Void) {
            let params: [String: Any] = ["expression": script(request), "returnByValue": true, "awaitPromise": true, "userGesture": request]
            let json = String(data: try! JSONSerialization.data(withJSONObject: params), encoding: .utf8)!
            browser.sendDevToolsMethod("Runtime.evaluate", params: json) { result, _ in
                DispatchQueue.main.async { then(Self.stringResult(result)) }
            }
        }
        evaluate(false) { [weak browser] look in
            guard look == "video" else {
                if look == nil || look == "none" { browser?.requestPictureInPicture(automatic: automatic) }
                return
            }
            evaluate(true) { [weak browser] answer in
                if answer == nil || answer == "none" { browser?.requestPictureInPicture(automatic: automatic) }
                else if let answer, answer != "ok" { NSLog("Drift: Picture in Picture request failed: %@", answer) }
            }
        }
    }

    /// The Mac woke (#275): Chromium's audio service can end in the night without telling a tab
    /// it went quiet, so every card reads its tab's sound again, and a playing one its buttons.
    func systemDidWake() {
        guard let np = nowPlaying else { return }
        for entry in np.entries {
            guard let rt = runtimes[entry.id], !rt.discarded else { np.remove(entry.id); continue }
            let audible = rt.browser.isAudible
            np.update(entry.id) { $0.playing = audible }
            if audible { refreshMediaControls(entry.id) }
        }
    }

    /// Which track buttons the page answers (media session handlers), and whether it has a video.
    private func refreshMediaControls(_ id: UUID) {
        guard let browser = runtimes[id]?.browser else { return }
        let webKit = browser is WebKitBrowser
        let js = """
        (() => { const has = \(webKit ? "window.__drift?.query() ?? []" : "[]");
          return (has.includes('previoustrack') ? 'p' : '') + (has.includes('nexttrack') ? 'n' : '') + (document.querySelector('video') ? 'v' : ''); })()
        """
        browser.evaluate(inIsolatedWorld: PageScript.world, params: Self.evaluateParams(js, userGesture: false)) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let has = Self.stringResult(result) else { return }
                self?.nowPlaying?.update(id) {
                    $0.hasVideo = has.contains("v")
                    if webKit { $0.hasPrevious = has.contains("p"); $0.hasNext = has.contains("n") }
                }
            }
        }
        guard !webKit else { return }
        browser.sendDevToolsMethod("Drift.mediaSession", params: "{}") { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let actions = Self.jsonObject(result)?["actions"] as? [String] else { return }
                self?.nowPlaying?.update(id) { $0.hasPrevious = actions.contains("previoustrack"); $0.hasNext = actions.contains("nexttrack") }
            }
        }
    }

    private static func jsonObjectString(_ object: [String: Any]) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
    }

    private static func evaluateParams(_ js: String, userGesture: Bool) -> String {
        let params: [String: Any] = ["expression": js, "returnByValue": true, "userGesture": userGesture]
        return String(data: try! JSONSerialization.data(withJSONObject: params), encoding: .utf8)!
    }

    private static func jsonString(_ s: String) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: [s]), encoding: .utf8)!.dropFirst().dropLast().description
    }

    /// Chromium can keep a page at a size from partway through a slide (⌘S pressed quickly, again
    /// and again): its window and views end at the card's size, but the page goes on laying out at
    /// the old one, its top under the toolbar, through reloads, until it draws a frame. A page with
    /// nothing moving on it, or in a covered window, draws none; a tab switch fixed it only because
    /// it takes the tab's thumbnail. So once a slide has settled, each page is asked its size in
    /// pixels, and one that kept an old size gets its size sent again (its view one point narrower,
    /// then back) and is made to draw by a screenshot, as the thumbnail does. A screenshot alone
    /// sometimes left the page at its old size for good: it tries a few times, the size read again
    /// from the view each time, as another slide may have changed it.
    static let staleSizeAttempts = 4

    func redrawIfSizeIsStale(_ id: UUID, pixels want: CGSize, attempt: Int = 1) {
        guard let rt = runtimes[id], rt.browser.isCreated, !rt.browser.isClosed, !(rt.browser is WebKitBrowser),
              want.width > 0, want.height > 0 else { return }
        let size = #"{"expression":"Math.round(innerWidth*devicePixelRatio)+'x'+Math.round(innerHeight*devicePixelRatio)","returnByValue":true}"#
        rt.browser.sendDevToolsMethod("Runtime.evaluate", params: size) { [weak self, weak rt] result, _ in
            DispatchQueue.main.async {
                guard let self, let rt, self.runtimes[id] === rt, self.visibleTabIDs.contains(id),
                      let have = Self.stringResult(result).map({ $0.split(separator: "x").compactMap { Double($0) } }),
                      have.count == 2, abs(have[0] - want.width) > 3 || abs(have[1] - want.height) > 3 else { return }
                let last = attempt >= Self.staleSizeAttempts
                self.log(id, "page kept \(Int(have[0]))x\(Int(have[1])) px in a \(Int(want.width))x\(Int(want.height)) px card"
                         + (attempt == 1 ? "; drawing it again" : last ? " after drawing it again \(attempt - 1) times" : "; drawing it again (\(attempt))"))
                guard !last else { return }
                let view = EmbeddedPages.webContentsView(in: rt.browser.containerView)
                if let view, view.frame.width > 1 {
                    let frame = view.frame
                    view.setFrameSize(NSSize(width: frame.width - 1, height: frame.height))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak view] in
                        if let view, view.frame.size.width == frame.width - 1 { view.setFrameSize(frame.size) }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak rt] in
                    rt?.browser.sendDevToolsMethod("Page.captureScreenshot", params: #"{"format":"jpeg","quality":1,"optimizeForSpeed":true}"#) { [weak self] _, _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            guard let self else { return }
                            self.redrawIfSizeIsStale(id, pixels: self.viewPixels(id) ?? want, attempt: attempt + 1)
                        }
                    }
                }
            }
        }
    }

    /// The page's render view in pixels, as the window controller measures it.
    private func viewPixels(_ id: UUID) -> CGSize? {
        guard let rt = runtimes[id], let view = EmbeddedPages.webContentsView(in: rt.browser.containerView),
              let render = EmbeddedPages.renderView(in: view), let scale = render.window?.backingScaleFactor else { return nil }
        return CGSize(width: render.bounds.width * scale, height: render.bounds.height * scale)
    }

    private static func stringResult(_ result: String?) -> String? {
        guard let data = result?.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["exceptionDetails"] == nil else { return nil }
        return (json["result"] as? [String: Any])?["value"] as? String
    }

    func browser(_ browser: DriftBrowser, didChangeURL url: String) {
        guard let id = tabID(of: browser) else { return }
        runtimes[id]?.navigationRevision &+= 1
        // A quiet page that navigates leaves the player; a playlist moving on keeps its card.
        if !browser.isAudible { nowPlaying?.remove(id) }
        // Our own error page is a data: URL; keep the real address in the model.
        if url.hasPrefix("data:text/html;base64,") { return }
        // A restored page has no address yet when it is shown.
        if id == visibleTabID { Perf.visibleSite(browser.isIncognito ? nil : SiteNames.siteHost(of: url)) }
        store.updateTab(id, url: url)
        // A page's own address change (pushState) adds an entry without a load.
        scheduleHistorySave(id)
        delegate?.browserManagerDidUpdate(id)
    }

    func browser(_ browser: DriftBrowser, didChangeLoading loading: Bool, canGoBack: Bool, canGoForward: Bool) {
        guard let id = tabID(of: browser) else { return }
        if loading { runtimes[id]?.navigationRevision &+= 1 }
        // A new page: its top edge is read again; the tab keeps its colour until then.
        if loading, let rt = runtimes[id] {
            rt.colorProbes.forEach { $0.cancel() }
            rt.colorProbes = []
            rt.pageColorKnown = false
        } else {
            probePageColor(id, after: 0.05)
            probePageColor(id, after: 1.5)
        }
        HitchMonitor.mark(loading ? "load-start" : "load-end")
        if loading { Perf.begin(.pageLoad, id.uuidString) } else {
            Perf.end(.pageLoad, id.uuidString)
            Perf.end(.tabWake, id.uuidString)
        }
        if !loading { runtimes[id]?.progress = 0 }
        if !loading { scheduleHistorySave(id) }
        // Two seconds on, the page (a video player especially) has settled before it is captured; an uncommitted
        // load (a download, a 204) isn't (#1554).
        if !loading, browser.hasCommittedLoad { scheduleSnapshot(id, after: 2) }
        if !loading, let rt = runtimes[id], rt.probeWork != nil { scheduleProbe(id, rt, after: 3) }
        if !loading, id == visibleTabID { Perf.phase("firstPageLoaded") }
        delegate?.browserManagerDidUpdate(id)
    }

    /// The window's loading bar pulses until the page commits, then sweeps (LoadingIndicator).
    func browser(_ browser: DriftBrowser, didChangeCommittedLoad committed: Bool) {
        guard let id = tabID(of: browser) else { return }
        // Start-up phases: firstPageShown, then the page's navigation committed, then loaded.
        if committed, id == visibleTabID { Perf.phase("firstPageCommitted") }
        if committed {
            applySiteAppearance(id)
            probePageColor(id, after: 0.5)
            shareTheme(id, with: browser)
            if let css = store.cookieBannerCSS(item: id) { adopt(css, as: "__driftCookieBanners", in: browser) }
        }
        delegate?.browserManagerDidUpdate(id)
    }

    /// The page's appearance (SiteAppearance): its site's own choice, or View ▸ Appearance with
    /// Force Dark Websites. Sent over the page's DevTools session, which keeps it for the page's
    /// life; only when it changes (a site with another choice, a setting, the Mac's appearance).
    /// WebKit pages keep their own.
    func applySiteAppearance(_ id: UUID) {
        guard let rt = runtimes[id], rt.browser.isCreated, !rt.browser.isClosed, !(rt.browser is WebKitBrowser) else { return }
        let url = rt.browser.currentURL
        let systemDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let choice = SiteAppearance.key(for: url).flatMap { store.settings.siteAppearances[$0] }
        let look = SiteAppearance.look(choice: choice, websites: store.settings.websiteAppearance,
                                       forceDark: store.settings.forceDarkWebsites, systemDark: systemDark)
        // A fresh page has no emulation: nothing to send for the native look.
        guard look != (rt.appliedLook ?? .native) else { rt.appliedLook = look; return }
        rt.appliedLook = look
        let media = #"{"media":"","features":[{"name":"prefers-color-scheme","value":"\#(look.scheme)"}]}"#
        rt.browser.sendDevToolsMethod("Emulation.setEmulatedMedia", params: media) { _, _ in }
        // Without `enabled` the override is cleared and Chromium's own setting applies.
        rt.browser.sendDevToolsMethod("Emulation.setAutoDarkModeOverride", params: look.autoDark ? #"{"enabled":true}"# : "{}") { [weak self] _, error in
            if let error { DispatchQueue.main.async { self?.log(id, "auto-dark not applied: \(error)") } }
        }
        log(id, "appearance: scheme=\(look.scheme.isEmpty ? "native" : look.scheme) autoDark=\(look.autoDark ? 1 : 0)")
    }

    /// Every open page again, after View ▸ Appearance, Force Dark Websites, a site's choice or the
    /// Mac's appearance changed.
    func applySiteAppearanceEverywhere() {
        for id in runtimes.keys { applySiteAppearance(id) }
    }

    /// Arc's "Allow websites to get your theme data": the space's palette as `--arc-palette-*` and
    /// `--arc-background-*` variables on the page's root (ArcThemeData), in the scheme its pages see.
    /// A stylesheet adopted from Drift's world, so the page's markup shows no trace of it, as in Arc.
    private func shareTheme(_ id: UUID, with browser: DriftBrowser) {
        let systemDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        guard let css = store.themeDataCSS(item: id, systemDark: systemDark) else { return }
        adopt(css, as: "__driftArcTheme", in: browser)
    }

    /// A stylesheet adopted by the page's document from Drift's world, kept under `name` there so a
    /// later commit of the same document replaces it.
    private func adopt(_ css: String, as name: String, in browser: DriftBrowser) {
        guard let literal = String(data: (try? JSONSerialization.data(withJSONObject: [css], options: [])) ?? Data(), encoding: .utf8) else { return }
        let script = "(()=>{let s=window.\(name);if(!s){s=window.\(name)=new CSSStyleSheet();"
            + "document.adoptedStyleSheets=[...document.adoptedStyleSheets,s];}s.replaceSync(\(literal)[0]);})()"
        guard let params = try? JSONSerialization.data(withJSONObject: ["expression": script]),
              let json = String(data: params, encoding: .utf8) else { return }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: json) { _, _ in }
    }

    func browser(_ browser: DriftBrowser, didChangeProgress progress: Double) {
        guard let id = tabID(of: browser) else { return }
        runtimes[id]?.progress = progress
        delegate?.browserManagerDidUpdate(id)
    }

    func browser(_ browser: DriftBrowser, didFinishLoadingURL url: String, title: String, statusCode: Int) {
        // CEF ends the load of the page a discard just closed: nothing loaded, and nothing was visited (#214).
        guard let id = tabID(of: browser), runtimes[id]?.discarded != true else { return }
        log(id, "loaded \(site(url, id, browser)) (HTTP \(statusCode))")
        HideAnything.apply(browser, url: url)
        FilterLists.shared.apply(browser, url: url, enabled: store.settings.blockAdsAndTrackers)
        if statusCode != 0 { runtimes[id]?.extensionPageRetries = 0 }
        guard !browser.isIncognito else { return }
        // The profile's extensions are up: imported Web Store copies become store installs (#203).
        ExtensionStore.shared.installFromWebStore(using: browser, profile: store.profileDirectoryName(item: id))
        if url.hasPrefix("chrome://settings") { watchClearBrowsingData(browser) }
        store.recordVisit(url: url, title: title.isEmpty ? (store.item(id)?.tab?.savedTitle ?? "") : title)
    }

    /// A restored tab's extension page, asked for before --load-extension loaded the extension,
    /// loads again once it is up (ExtensionPageRetry).
    func browser(_ browser: DriftBrowser, didFailLoadingURL url: String, errorCode: Int) {
        guard let id = tabID(of: browser), let rt = runtimes[id] else { return }
        let profile = store.profileDirectoryName(item: id)
        // Which extension the request went through, if any: a slow or failed first page is then a
        // network wait or a proxy that is down, told apart from a render (#136).
        log(id, "\(site(url, id, browser)) failed to load: net error \(errorCode), proxy \(ExtensionStore.shared.proxyLine(inProfile: profile))")
        guard !browser.isIncognito else { return }
        guard let wait = ExtensionPageRetry.delay(url: url, errorCode: errorCode, attempt: rt.extensionPageRetries, isOn: { ext in
            ExtensionStore.shared.entries(inProfile: profile).contains { $0.extensionID == ext }
        }) else { return }
        rt.extensionPageRetries += 1
        log(id, "loads \(site(url, id, browser)) again in \(wait) s: the extension wasn't loaded yet")
        rt.extensionPageRetry = clock.after(wait) { [weak self, weak browser] in
            // Still this tab's page, and nobody has gone elsewhere meanwhile.
            guard let self, let browser, self.runtimes[id]?.browser === browser, browser.currentURL == url else { return }
            browser.loadURL(url)
        }
    }

    func browser(_ browser: DriftBrowser, didLoadFavicon image: NSImage, forURL iconURL: String) {
        guard let id = tabID(of: browser), let tab = store.item(id)?.tab else { return }
        guard let site = FaviconKey.key(for: tab.url) ?? tab.faviconKey.map(FaviconKey.siteKey(of:)) else { return }
        let key = FaviconKey.key(site: site, tabID: id)
        let persist = !browser.isIncognito
        favicons.store(image, forKey: site, persist: persist)
        favicons.store(image, forKey: key, persist: persist)
        store.setFaviconKey(id, key)
    }

    func browser(_ browser: DriftBrowser, didReportThemeColor hex: String) {
        // The blank document a discard leaves answers the load end's probe with white (#237).
        guard let id = tabID(of: browser), let rt = runtimes[id], !rt.discarded else { return }
        rt.declaredThemeColor = hex
        applySiteColor(id)
    }

    /// The tab's colour from Settings ▸ Tabs ▸ "Tab colour" (SiteColor), saved with the tab so a
    /// slept or restored page keeps its bar while it loads.
    func applySiteColor(_ id: UUID) {
        guard let rt = runtimes[id], !rt.discarded else { return }
        let source = store.settings.siteColorSource
        // Matching the page, a new page's colour waits for its top edge to be read.
        if source == .page, !rt.pageColorKnown { return }
        let hex = SiteColor.pick(source, themeColor: rt.declaredThemeColor, pageColor: rt.pageColor)
        guard hex != rt.themeColor || store.item(id)?.tab?.themeColor != hex else { return }
        rt.themeColor = hex
        store.setThemeColor(id, hex)
        log(id, "tab colour: \(hex.isEmpty ? "none" : hex) (\(source.rawValue))")
        delegate?.browserManagerDidUpdate(id)
    }

    /// Every open page again, and no saved colour for the rest when "Tab colour" is Off.
    func applySiteColorEverywhere() {
        if store.settings.siteColorSource == .off { store.clearThemeColors() }
        for (id, rt) in runtimes {
            // Pages read before only if Match the page was on: the rest are read now.
            if store.settings.siteColorSource == .page, !rt.pageColorKnown, !rt.browser.isLoading { probePageColor(id, after: 0) }
            applySiteColor(id)
        }
    }

    /// Reads the colour along the page's top edge (SiteColor.topEdgeProbe) after `delay` seconds,
    /// only while "Tab colour" matches the page.
    private func probePageColor(_ id: UUID, after delay: TimeInterval) {
        guard let rt = runtimes[id], store.settings.siteColorSource == .page else { return }
        let revision = rt.navigationRevision
        let work = DispatchWorkItem { [weak self] in
            guard let self, let rt = self.runtimes[id], rt.navigationRevision == revision, !rt.discarded,
                  !rt.browser.isClosed, rt.browser.isCreated else { return }
            let params = (try? JSONSerialization.data(withJSONObject: ["expression": SiteColor.topEdgeProbe, "returnByValue": true]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? ""
            rt.browser.evaluate(inIsolatedWorld: PageScript.world, params: params) { [weak self] result, _ in
                let value = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                    .flatMap { $0["result"] as? [String: Any] }?["value"] as? String
                DispatchQueue.main.async {
                    // A page that couldn't be read gives its theme-color.
                    guard let self, let rt = self.runtimes[id], rt.navigationRevision == revision else { return }
                    rt.pageColor = value ?? ""
                    rt.pageColorKnown = true
                    self.applySiteColor(id)
                }
            }
        }
        rt.colorProbes.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func browser(_ browser: DriftBrowser, didReportBackgroundColor hex: String) {
        guard let id = tabID(of: browser), let rt = runtimes[id], !rt.discarded, rt.backgroundColor != hex else { return }
        rt.backgroundColor = hex
        delegate?.browserManagerDidUpdate(id)
    }

    func browser(_ browser: DriftBrowser, didChangeStatusMessage message: String) {
        delegate?.browserManager(statusMessage: message, tabID: tabID(of: browser))
    }

    func browser(_ browser: DriftBrowser, didFindMatches count: Int, activeMatch: Int) {
        guard let id = tabID(of: browser), id == visibleTabID else { return }
        delegate?.browserManager(findMatches: count, activeMatch: activeMatch)
    }

    func browser(_ browser: DriftBrowser, didChangeFullscreen fullscreen: Bool) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManager(fullscreen: fullscreen, tabID: id)
    }

    func browser(_ browser: DriftBrowser, requestsNewTabWithURL url: String, inBackground background: Bool) {
        openLinkTab(url, from: tabID(of: browser), inBackground: background)
    }

    func browser(_ browser: DriftBrowser, requestsCaptureOfImageAt point: NSPoint) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManagerCaptureImage(at: point, tabID: id)
    }

    func browser(_ browser: DriftBrowser, requestsWindowWithURL url: String, kind: DriftLinkWindow) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManagerOpenLink(url, in: kind, space: store.spaceID(ofItem: id), fromIncognito: browser.isIncognito)
    }

    func browser(_ browser: DriftBrowser, requestsSplitPaneWithURL url: String) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManagerOpenLinkInSplit(url, fromTab: id)
    }

    /// An Option-clicked link, which Chromium downloads, opens in Split View as in Arc (#298).
    func browser(_ browser: DriftBrowser, opensSplitForDownloadURL url: String, clickModifiers: UInt, clickAge: TimeInterval) -> Bool {
        guard let id = tabID(of: browser),
              LinkSplitClick.opensSplit(downloadOf: url, clickModifiers: clickModifiers, clickAge: clickAge) else { return false }
        // After Chromium's call returns: the pane makes a page of its own.
        DispatchQueue.main.async { [weak self] in self?.delegate?.browserManagerOpenLinkInSplit(url, fromTab: id) }
        return true
    }

    /// A link that asks for a new tab, from `source`'s page or from a Peek over it (#202): a
    /// Today tab in `source`'s space, else the window's.
    func openLinkTab(_ url: String, from source: UUID?, inBackground background: Bool) {
        // drift:// is Drift's scripting scheme (DevTools Protocol, key presses); a page must not drive it.
        if url.lowercased().hasPrefix("drift:") { return }
        let sourceSpace = source.flatMap { store.spaceID(ofItem: $0) }
        let parentIndex = source.flatMap { id -> Int? in
            guard let it = store.item(id), let p = it.parentID, store.rootContainer(of: id) != nil,
                  case .today = store.rootContainer(of: id)! else { return nil }
            return (store.item(p)?.children.firstIndex(of: id) ?? -1) + 1
        }
        // Links from a today tab open right below it (Arc); otherwise at the top. Back on the new
        // tab, with no page behind, closes it and shows `source` again (#273).
        let tab = store.createTab(url: url, in: sourceSpace, select: !background,
                                  parent: parentIndex != nil ? source.flatMap { store.item($0)?.parentID } : nil,
                                  index: parentIndex, window: windowID, referrer: source)
        // Settings ▸ Tabs ▸ "Group new tabs": a link opened from a page groups with its tab.
        store.autoGroup(tab.id, url: url, openedFrom: source)
        if background {
            store.markUnread(tab.id, true)
            ensureRuntime(for: tab.id)  // load it so the title and favicon fill in
        }
    }

    func browser(_ browser: DriftBrowser, popupHostForURL url: String, inBackground background: Bool) -> DriftBrowser? {
        if url.lowercased().hasPrefix("drift:") { return nil }
        let source = tabID(of: browser)
        // The page opened a pop-up Chromium blocked before (a shared folder's next click): the
        // blocked pop-ups button no longer offers it (#357).
        if let source, runtimes[source]?.blockedPopups.markOpened(url: url) == true { delegate?.browserManagerDidUpdate(source) }
        let sourceSpace = source.flatMap { store.spaceID(ofItem: $0) }
        let tab = store.createTab(url: url, in: sourceSpace, select: !background, window: windowID, referrer: source)
        if background { store.markUnread(tab.id, true) }
        let host = makePopupHost(for: tab.id, opener: browser)
        if !background { show(tab.id, focus: true) }
        return host
    }

    /// Settings ▸ Tabs ▸ "Pinned tabs work like apps": a plain click on a link to another site in a
    /// pinned tab or favorite opens it in a new tab beside it, so the app stays on its own page.
    /// Shift-click, ⌘-click and links that already open a new tab go their own way.
    func browser(_ browser: DriftBrowser, opensPeekForURL url: String, shiftClick: Bool, newTab: Bool) -> Bool {
        guard !shiftClick, !newTab, store.settings.pinnedTabsAsApps, let id = tabID(of: browser),
              store.isPinned(id) || store.isFavorite(id),
              PinnedNavigation.linkLeavesSite(url, from: browser.currentURL) else { return false }
        log(id, "a link to \(site(url, id, browser)) opens in a new tab: the pinned tab stays on its site")
        DispatchQueue.main.async { [weak self] in self?.openLinkTab(url, from: id, inBackground: false) }
        return true
    }

    /// A page about to navigate where the other engine has to show it (ProtectedMediaSites): the
    /// navigation stops here and the tab's page opens again in that engine, at that address.
    func browser(_ browser: DriftBrowser, handsOffNavigationToURL url: String, method: String) -> Bool {
        guard let id = tabID(of: browser), let engine = PageEngines.handoffTarget(from: browser, to: url, method: method) else { return false }
        log(id, "moves to \(engine == .webKit ? "WebKit" : "Chromium") for \(site(url, id, browser))")
        // Not from inside Chromium's navigation callback: the page closes a turn later.
        DispatchQueue.main.async { [weak self, weak browser] in
            guard let self, let browser else { return }
            self.reopen(id, at: url, replacing: browser)
        }
        return true
    }

    /// The Site Control Center's Safari's Engine switch: the tab's page opens again at its address
    /// in the engine it now gets (PageEngines.choose first), in its place on screen.
    func reopenInItsEngine(_ id: UUID) {
        guard let rt = runtimes[id] else { return }
        let url = rt.browser.currentURL
        guard PageEngines.engine(of: rt.browser) != PageEngines.sites.engine(for: url) else { return }
        log(id, "moves to \(PageEngines.engine(of: rt.browser) == .webKit ? "Chromium" : "WebKit") for \(site(url, id, rt.browser)), as chosen")
        reopen(id, at: url, replacing: rt.browser)
    }

    /// The tab's page closes and opens again at `url`, in the engine the address gets, on screen
    /// where it was (its split pane, the focus).
    private func reopen(_ id: UUID, at url: String, replacing old: DriftBrowser) {
        guard runtimes[id]?.browser === old, store.item(id)?.isTab == true else { return }
        let visible = visibleTabIDs
        let focused = visibleTabID
        let hadFocus = old.containerView.window?.firstResponder.map { r in (r as? NSView)?.isDescendant(of: old.containerView) ?? false } ?? false
        store.updateTab(id, url: url)
        unload(id)
        ensureRuntime(for: id)
        if visible.contains(id) { show(visible, focused: focused, focus: hadFocus || focused == id) }
    }

    func devToolsHostView(for browser: DriftBrowser) -> NSView? {
        guard let id = tabID(of: browser) else { return nil }
        return delegate?.browserManagerDevToolsHost(for: id)
    }

    private(set) var devToolsViews: [UUID: NSView] = [:]
    var visibleTabHasDevTools: Bool { visibleTabID.flatMap { devToolsViews[$0] } != nil }

    func browser(_ browser: DriftBrowser, didCreateDevToolsView view: NSView) {
        guard let id = tabID(of: browser) else { return }
        devToolsViews[id] = view
        runtimes[id]?.devTools.didOpen()
        delegate?.browserManagerDevToolsChanged()
    }

    func browserDidCloseDevTools(_ browser: DriftBrowser) {
        guard let id = tabID(of: browser) else { return }
        devToolsViews[id] = nil
        delegate?.browserManagerDevToolsChanged()
        if let rt = runtimes[id] { perform(rt.devTools.didClose(), on: rt) }
    }

    /// ⌥⌘I, ⌥⌘J, ⌥⌘C and the developer bar's Console, Network and Inspect on the focused page
    /// (DevToolsToggle.Command).
    func runDevTools(_ command: DevToolsToggle.Command) {
        guard let rt = visibleRuntime else { return }
        let (effect, frontend) = rt.devTools.run(command)
        // A press made while DevTools close is done when they reopen (DevToolsToggle.didClose),
        // one made while they open once the frontend is up.
        rt.browser.devToolsAction = frontend
        perform(effect, on: rt)
    }

    private func perform(_ effect: DevToolsToggle.Effect, on rt: TabRuntime) {
        switch effect {
        case .show: rt.browser.showDevTools()
        case .close: rt.browser.closeDevTools()
        case .frontend: rt.browser.applyDevToolsAction()
        case .none: break
        }
    }


    func browser(_ browser: DriftBrowser, devToolsShowsPanel panel: String) {
        guard let id = tabID(of: browser) else { return }
        runtimes[id]?.devTools.didShowPanel(panel)
    }

    /// CEF's window for the visible tab's DevTools, if any.
    var visibleDevToolsWindow: NSWindow? { visibleTabID.flatMap { devToolsViews[$0]?.window } }

    /// The focused tab's DevTools window on screen (the shell has one dock).
    var visibleDevToolsWindows: [UUID: NSWindow] {
        guard let id = visibleTabID, let w = devToolsViews[id]?.window else { return [:] }
        return [id: w]
    }

    private func syncDevToolsVisibility() {
        delegate?.browserManagerDevToolsChanged()
    }

    func browser(_ browser: DriftBrowser, handleKeyEvent event: NSEvent) -> Bool {
        delegate?.browserManagerHandleKey(event) ?? false
    }

    func browser(_ browser: DriftBrowser, handleUnhandledKeyEvent event: NSEvent) -> Bool {
        delegate?.browserManagerHandleUnhandledKey(event) ?? false
    }

    func browser(_ browser: DriftBrowser, didUpdateDownload download: DriftDownloadInfo) {
        // The delegate reads it during the call: Tidy Downloads names the file from that tab.
        downloadSourceTab = tabID(of: browser)
        delegate?.browserManager(download: download)
        downloadSourceTab = nil
    }

    /// A page asks for the camera, microphone, notifications… Chrome asks in the tab that wants
    /// it while that tab is in front; Drift's sheet covers the window, so a request from a tab
    /// behind waits until its tab is shown, and sheets come one at a time (PermissionAsk, #286).
    func browser(_ browser: DriftBrowser, requestsPermissionForOrigin origin: String, kinds: UInt, completion: @escaping (Bool) -> Void) {
        guard let id = tabID(of: browser) else {
            // A page Drift already closed: Chromium drops the request with it.
            DriftLog.note(PermissionAsk.outcomeLine(origin: browser.isIncognito ? "(incognito)" : origin, kinds: kinds, outcome: .tabGone))
            return
        }
        let logName = site(origin, id, browser)
        let shown = visibleTabIDs.contains(id)
        let waits = PermissionAsk.waits(tabShown: shown, sheetUp: permissionSheet != nil)
        DriftLog.note(PermissionAsk.requestLine(origin: logName, kinds: kinds, tab: String(id.uuidString.prefix(8)), shown: shown, waits: waits,
                                              camera: CaptureAccess.camera, microphone: CaptureAccess.microphone))
        let request = PermissionRequest(tabID: id, browser: browser, origin: origin, logName: logName, kinds: kinds, completion: completion)
        if waits { waitingPermissions.append(request) } else { askPermission(request) }
    }

    /// Chromium dropped the page's request (it navigated, or a newer request replaced it): its
    /// sheet goes, or it no longer waits. Nothing is answered.
    func browserWithdrewPermissionRequest(_ browser: DriftBrowser) {
        dropPermissions(.withdrawn) { $0.browser === browser }
    }

    private func askPermission(_ request: PermissionRequest) {
        let alert = AppDialog(title: PermissionPrompt.message(origin: request.origin, kinds: request.kinds),
                              actions: [DialogAction("Allow"), DialogAction("Block", role: .cancel)])
        guard let window = container.window else { request.completion(false); return }
        permissionSheet = (request, alert)
        alert.present(over: window) { [weak self] resp in
            // A sheet Drift took down (the request was withdrawn) answers nothing.
            guard let self, self.permissionSheet?.dialog === alert else { return }
            self.permissionSheet = nil
            let allowed = resp == .alertFirstButtonReturn
            DriftLog.note(PermissionAsk.outcomeLine(origin: request.logName, kinds: request.kinds, outcome: allowed ? .allowed : .blocked))
            request.completion(allowed)
            self.askNextPermission()
        }
    }

    /// The oldest waiting request whose tab is on screen asks, once no sheet is up.
    private func askNextPermission() {
        guard permissionSheet == nil,
              let i = waitingPermissions.firstIndex(where: { visibleTabIDs.contains($0.tabID) }) else { return }
        let request = waitingPermissions.remove(at: i)
        DriftLog.note(PermissionAsk.shownLine(origin: request.logName, kinds: request.kinds))
        askPermission(request)
    }

    /// The tab's page left this manager: it closed or slept, or it moved to another window or a
    /// Little Window. Its requests go with the page to its new owner, once the move is done; a
    /// page that is closing drops them unanswered, as Chromium does.
    private func handOffPermissions(of tabID: UUID, browser: DriftBrowser) {
        var moving = waitingPermissions.filter { $0.tabID == tabID }
        waitingPermissions.removeAll { $0.tabID == tabID }
        if let sheet = permissionSheet, sheet.request.tabID == tabID {
            permissionSheet = nil
            sheet.dialog.close()
            moving.insert(sheet.request, at: 0)
        }
        guard !moving.isEmpty else { return }
        askNextPermission()
        DispatchQueue.main.async { [weak self, weak browser] in
            for r in moving {
                guard let browser, let owner = browser.delegate, owner !== self || self?.tabID(of: browser) != nil else {
                    DriftLog.note(PermissionAsk.outcomeLine(origin: r.logName, kinds: r.kinds, outcome: .tabGone))
                    continue
                }
                owner.browser(browser, requestsPermissionForOrigin: r.origin, kinds: r.kinds, completion: r.completion)
            }
        }
    }

    /// Requests that will never be answered: they leave the queue, and a sheet up for one goes.
    private func dropPermissions(_ outcome: PermissionAsk.Outcome, where matches: (PermissionRequest) -> Bool) {
        var dropped = waitingPermissions.filter(matches)
        waitingPermissions.removeAll(where: matches)
        if let sheet = permissionSheet, matches(sheet.request) {
            permissionSheet = nil
            sheet.dialog.close()
            dropped.append(sheet.request)
        }
        guard !dropped.isEmpty else { return }
        for r in dropped { DriftLog.note(PermissionAsk.outcomeLine(origin: r.logName, kinds: r.kinds, outcome: outcome)) }
        askNextPermission()
    }

    func browserDidReceiveFocus(_ browser: DriftBrowser) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManagerFocusedBrowser(id)
    }

    func browserRequestsActivation(_ browser: DriftBrowser, byPage: Bool) {
        guard let id = tabID(of: browser) else { return }
        delegate?.browserManagerActivationRequested(id, byPage: byPage)
    }

    func browserDidClose(_ browser: DriftBrowser) {
        closingBrowsers[ObjectIdentifier(browser)] = nil
        guard let id = tabID(of: browser) else { return }
        _ = release(id)
        delegate?.browserManagerDidUpdate(id)
        delegate?.browserManagerPageWindowsChanged(focus: false)
        // window.close() (a sign-in or payment popup finishing): the tab goes, like Chrome.
        if browser.closedByPage { log(id, "closed by its page"); delegate?.browserManagerPageClosedTab(id) }
    }
}
