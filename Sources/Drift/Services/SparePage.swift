import AppKit
import DriftCEF

/// Chrome's spare: one empty page made ahead of the next new tab, in the profile the last new tab
/// used. Chromium builds a page's window and view on the main thread (about 45 ms on an M-series
/// Mac); a new tab that takes the spare only loads its address. The spare never navigates (made
/// with no address), so the tab's Back list starts at its own page, and its window stays hidden.
@MainActor
final class SparePage: NSObject, @preconcurrency DriftBrowserDelegate {
    let browser: DriftBrowser
    let profilePath: String?
    /// Chromium's own engine: the page has no window of its own to wait for.
    private let windowless: Bool

    init(frame: NSRect, profilePath: String?) {
        self.profilePath = profilePath
        browser = DriftBrowser(frame: frame, url: "", delegate: nil, incognito: false, profilePath: profilePath)
        windowless = browser.prepareSpare()
        super.init()
        browser.delegate = self
        if let w = browser.hostWindow { hide(w) }
    }

    /// Ready to take: Chromium made the page.
    var isReady: Bool { browser.isCreated && (windowless || browser.hostWindow != nil) }

    func close() {
        browser.hostWindow?.orderOut(nil)
        browser.close()
    }

    /// Hidden like a background tab: Chromium sees a hidden view, and the window is off screen.
    private func hide(_ w: NSWindow) {
        w.contentView?.isHidden = true
        w.orderOut(nil)
    }

    func browser(_ browser: DriftBrowser, didChangeTitle title: String) {}
    func browser(_ browser: DriftBrowser, didChangeURL url: String) {}
    func browser(_ browser: DriftBrowser, didChangeLoading loading: Bool, canGoBack: Bool, canGoForward: Bool) {}
    func browser(_ browser: DriftBrowser, didChangeProgress progress: Double) {}
    func browser(_ browser: DriftBrowser, didFinishLoadingURL url: String, title: String, statusCode: Int) {}
    func browser(_ browser: DriftBrowser, didLoadFavicon image: NSImage, forURL iconURL: String) {}
    func browser(_ browser: DriftBrowser, didChangeStatusMessage message: String) {}
    func browser(_ browser: DriftBrowser, didReportThemeColor hex: String) {}
    func browser(_ browser: DriftBrowser, didChangeFullscreen fullscreen: Bool) {}
    func browser(_ browser: DriftBrowser, requestsNewTabWithURL url: String, inBackground background: Bool) {}
    func browser(_ browser: DriftBrowser, popupHostForURL url: String, inBackground background: Bool) -> DriftBrowser? { nil }
    func devToolsHostView(for browser: DriftBrowser) -> NSView? { nil }
    func browser(_ browser: DriftBrowser, didCreateDevToolsView view: NSView) {}
    func browserDidCloseDevTools(_ browser: DriftBrowser) {}
    func browser(_ browser: DriftBrowser, didCreateHostWindow window: NSWindow) { hide(window) }
    func browser(_ browser: DriftBrowser, devToolsPageBounds bounds: NSRect) {}
    func browser(_ browser: DriftBrowser, devToolsDocked docked: Bool) {}
    func browser(_ browser: DriftBrowser, handleKeyEvent event: NSEvent) -> Bool { false }
    func browser(_ browser: DriftBrowser, handleUnhandledKeyEvent event: NSEvent) -> Bool { false }
    func browser(_ browser: DriftBrowser, didUpdateDownload download: DriftDownloadInfo) {}
    func browser(_ browser: DriftBrowser, requestsPermissionForOrigin origin: String, kinds: UInt, completion: @escaping (Bool) -> Void) { completion(false) }
    func browserDidReceiveFocus(_ browser: DriftBrowser) {}
    func browserDidClose(_ browser: DriftBrowser) {}
}
