import AppKit
import DriftCore
import ObjectiveC

private var fadeTokenKey: UInt8 = 0

extension NSWindow {
    private var fadeToken: Int {
        get { (objc_getAssociatedObject(self, &fadeTokenKey) as? Int) ?? 0 }
        set { objc_setAssociatedObject(self, &fadeTokenKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// Shows the window by fading it in (instantly under Reduce Motion). Cancels a fade-out in flight.
    func fadeIn(duration: TimeInterval = Motion.fade) {
        fadeToken += 1
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { alphaValue = 1; return }
        if !isVisible || alphaValue >= 1 { alphaValue = 0 }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    /// Stops a fade-out in flight and shows the window fully (for windows with their own open animation).
    func cancelFade() {
        fadeToken += 1
        alphaValue = 1
    }

    /// Fades the window out, then runs `done` (which orders it out), unless it was shown again meanwhile.
    func fadeOut(duration: TimeInterval = Motion.quick, then done: @escaping () -> Void) {
        fadeToken += 1
        let token = fadeToken
        guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { done(); alphaValue = 1; return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self, self.fadeToken == token else { return }
            done()
            self.alphaValue = 1
        }
    }
}

extension Motion {
    /// Whether the person asked macOS to reduce motion.
    @MainActor static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// `duration`, or no animation at all under Reduce Motion.
    @MainActor static func duration(_ duration: TimeInterval) -> TimeInterval { reduced ? 0 : duration }
}
