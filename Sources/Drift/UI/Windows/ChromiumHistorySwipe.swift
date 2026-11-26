import AppKit
import ObjectiveC

/// Chromium's two-finger history swipe over a page, and a Magic Mouse's (HistorySwiper, through
/// ChromeRenderWidgetHostViewMacDelegate). It starts only when the page's own history can move
/// (`canNavigateInDirection:onWindow:`) and then moves the page itself
/// (`navigateInDirection:onWindow:`); Drift's Back never hears of it. So on a tab a link opened,
/// where Back closes the tab and shows the one it came from (#273), the swipe did nothing
/// (GitHub #370). Arc's Chromium asks the app when the page can't go back
/// (WebContentsUIDelegate::CanExternallyNavigate, then WillExternallyNavigate); here the same two
/// methods ask the tab's window then, and BackToReferrer.swipeBack decides. Forward stays
/// Chromium's. Chromium only commits once the fingers lift past its back x-axis threshold; Drift
/// then ticks `.alignment` once (`HistorySwipeHaptic`), like a space-page detent.
@MainActor
enum ChromiumHistorySwipe {
    private typealias CanIMP = @convention(c) (AnyObject, Selector, Int32, NSWindow?) -> Bool
    private typealias GoIMP = @convention(c) (AnyObject, Selector, Int32, NSWindow?) -> Void
    private typealias ViewIMP = @convention(c) (AnyObject, Selector) -> NSView?

    /// history_swiper::NavigationDirection's kBackwards (kForwards is 1).
    private static let backwards: Int32 = 0
    private static let canSel = NSSelectorFromString("canNavigateInDirection:onWindow:")
    private static let goSel = NSSelectorFromString("navigateInDirection:onWindow:")
    private static let viewSel = NSSelectorFromString("viewThatWantsHistoryOverlay")

    /// After Chromium is loaded (the delegate class is in its framework).
    static func install() {
        guard let cls = NSClassFromString("ChromeRenderWidgetHostViewMacDelegate"),
              let can = class_getInstanceMethod(cls, canSel), let go = class_getInstanceMethod(cls, goSel),
              class_getInstanceMethod(cls, viewSel) != nil else {
            DriftLog.note("history swipe: Chromium's swipe delegate not found, a swipe back can't close a link's tab")
            return
        }
        let canSel = canSel, goSel = goSel, backwards = backwards
        let originalCan = unsafeBitCast(method_getImplementation(can), to: CanIMP.self)
        let originalGo = unsafeBitCast(method_getImplementation(go), to: GoIMP.self)
        let canBlock: @convention(block) (AnyObject, Int32, NSWindow?) -> Bool = { delegate, direction, window in
            if originalCan(delegate, canSel, direction, window) { return true }
            guard direction == backwards else { return false }
            return MainActor.assumeIsolated { closeToReferrer(delegate) != nil }
        }
        let goBlock: @convention(block) (AnyObject, Int32, NSWindow?) -> Void = { delegate, direction, window in
            // Fingers up past the threshold: one tick, either way, then the navigation.
            MainActor.assumeIsolated { tickCommit(backwards: direction == backwards) }
            guard direction == backwards else {
                return originalGo(delegate, goSel, direction, window)
            }
            guard !originalCan(delegate, canSel, direction, window),
                  let close = MainActor.assumeIsolated({ closeToReferrer(delegate) }) else {
                return originalGo(delegate, goSel, direction, window)
            }
            // After the swipe's own handling of this event: the tab's page goes with it.
            DispatchQueue.main.async { close() }
        }
        method_setImplementation(can, imp_implementationWithBlock(canBlock))
        method_setImplementation(go, imp_implementationWithBlock(goBlock))
        installProgressHaptic()
        SwipeArrowView.install()
    }

    private typealias ProgressIMP = @convention(c) (AnyObject, Selector, CGFloat, Bool) -> Void
    private static let progressSel = NSSelectorFromString("setProgress:finished:")
    /// The swipe's overlay last heard from: a new one is a new swipe.
    private static var overlay: ObjectIdentifier?
    private static var swipe = SwipeHapticProgress()

    /// Chromium's swiper tells its overlay how far the swipe has gone (0 to 1, 1 where letting go
    /// navigates) as the fingers move: one firm tick the moment it reaches 1, while they're still
    /// down (SwipeHapticProgress), where the commit comes only as they lift and can't be felt.
    private static func installProgressHaptic() {
        guard let cls = NSClassFromString("HistoryOverlayController"), let m = class_getInstanceMethod(cls, progressSel) else {
            DriftLog.note("history swipe: Chromium's overlay not found, a swipe won't tick")
            return
        }
        let sel = progressSel
        let original = unsafeBitCast(method_getImplementation(m), to: ProgressIMP.self)
        let block: @convention(block) (AnyObject, CGFloat, Bool) -> Void = { controller, progress, finished in
            original(controller, sel, progress, finished)
            MainActor.assumeIsolated {
                SwipeArrowView.progress(controller, progress, finished: finished)
                let id = ObjectIdentifier(controller)
                if id != overlay { overlay = id; swipe = SwipeHapticProgress() }
                if let cue = swipe.update(finished ? 1 : Double(progress)) { Haptics.play(cue) }
            }
        }
        method_setImplementation(m, imp_implementationWithBlock(block))
    }

    /// One tick at a commit (`HistorySwipeHaptic`, Haptics), matching space-page detents.
    private static func tickCommit(backwards: Bool) {
        guard HistorySwipeHaptic.shouldTickOnCommit(backwards: backwards) else { return }
        Haptics.play(.historySwipe)
    }

    /// The swipe back's close on the tab whose page `delegate` serves, when that page has nothing
    /// behind it; nil for a page that isn't a tab on screen (DevTools, an extension's popup) or a
    /// tab Back doesn't close.
    private static func closeToReferrer(_ delegate: AnyObject) -> (() -> Void)? {
        guard let method = class_getInstanceMethod(type(of: delegate), viewSel),
              let view = unsafeBitCast(method_getImplementation(method), to: ViewIMP.self)(delegate, viewSel),
              let app = AppDelegate.current else { return nil }
        for main in app.mainWindows {
            if let id = main.browsers.visibleTabID(ofPageView: view) { return main.swipeBackClose(id) }
        }
        return nil
    }

    /// `drift://debug?swipeBack=`: asks the page's swipe delegate what Chromium's swipe asks before
    /// it starts (`can`), and with `perform` calls what it calls at the end, as a real swipe back
    /// over the page in `root` would. "no page" or "no delegate" when there's nothing to ask.
    static func debugSwipeBack(in root: NSView, perform: Bool) -> String {
        guard let page = EmbeddedPages.renderView(in: root) else { return "no page" }
        guard let ivar = class_getInstanceVariable(type(of: page), "_responderDelegate"),
              let raw = object_getIvar(page, ivar) else { return "no delegate" }
        let delegate = raw as AnyObject
        guard let can = class_getInstanceMethod(type(of: delegate), canSel),
              let go = class_getInstanceMethod(type(of: delegate), goSel) else { return "no delegate" }
        let answer = unsafeBitCast(method_getImplementation(can), to: CanIMP.self)(delegate, canSel, backwards, page.window)
        if perform, answer { unsafeBitCast(method_getImplementation(go), to: GoIMP.self)(delegate, goSel, backwards, page.window) }
        return "can=\(answer ? 1 : 0)"
    }
}
