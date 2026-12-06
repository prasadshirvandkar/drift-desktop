import AppKit
import CoreVideo

/// A display link that ticks at the screen's full rate, with the part of CADisplayLink's API Drift
/// uses. AppKit's display link (NSView.displayLink) delivers 60 frames a second on a 100 or 120 Hz
/// screen even when asked for more, so Drift's own animations (the sidebar's slide, the space
/// pager, side panels, Picture in Picture) ran at 60 while pages ran at the screen's rate. Core
/// Video's link follows the screen; its ticks hop to the main thread, one at a time, and run in
/// every run loop mode (a drag's tracking mode too). high-refresh-rate checks the slide keeps up.
@MainActor
final class FrameLink: NSObject {
    /// When the frame being drawn began, and when it will be shown (CACurrentMediaTime's clock).
    private(set) var timestamp: CFTimeInterval = 0
    private(set) var targetTimestamp: CFTimeInterval = 0

    private weak var target: AnyObject?
    private let selector: Selector
    private weak var view: NSView?
    private var link: CVDisplayLink?
    /// A tick waiting on the main thread: the next is dropped rather than queued behind it.
    private let pending = Pending()

    private final class Pending: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting = false
        func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if waiting { return false }; waiting = true; return true }
        func release() { lock.lock(); waiting = false; lock.unlock() }
    }

    fileprivate init(view: NSView, target: AnyObject, selector: Selector) {
        self.view = view
        self.target = target
        self.selector = selector
        super.init()
    }

    /// Starts the ticks (the run loop and mode are CADisplayLink's; ticks run in every mode).
    func add(to runLoop: RunLoop, forMode mode: RunLoop.Mode) {
        guard link == nil else { return }
        var made: CVDisplayLink?
        guard CVDisplayLinkCreateWithActiveCGDisplays(&made) == kCVReturnSuccess, let made else { return }
        if let number = view?.window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
            CVDisplayLinkSetCurrentCGDisplay(made, number)
        }
        let pending = self.pending
        CVDisplayLinkSetOutputHandler(made) { [weak self] _, now, output, _, _ in
            guard pending.claim() else { return kCVReturnSuccess }
            let began = Self.seconds(now.pointee.hostTime), shown = Self.seconds(output.pointee.hostTime)
            DispatchQueue.main.async {
                pending.release()
                MainActor.assumeIsolated { self?.fire(began: began, shown: shown) }
            }
            return kCVReturnSuccess
        }
        link = made
        CVDisplayLinkStart(made)
    }

    func invalidate() {
        if let link { CVDisplayLinkStop(link) }
        link = nil
    }

    private func fire(began: CFTimeInterval, shown: CFTimeInterval) {
        guard link != nil else { return }
        guard let target else { return invalidate() }
        timestamp = began
        targetTimestamp = shown
        _ = target.perform(selector, with: self)
    }

    private nonisolated static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()

    /// A host time (mach_absolute_time's units) on CACurrentMediaTime's clock.
    private nonisolated static func seconds(_ host: UInt64) -> CFTimeInterval { Double(host) * timebase }

    deinit { if let link { CVDisplayLinkStop(link) } }
}

extension NSView {
    /// A FrameLink for this view's screen: Drift's animations tick with the display, at its full rate.
    func fastDisplayLink(target: AnyObject, selector: Selector) -> FrameLink {
        FrameLink(view: self, target: target, selector: selector)
    }
}
