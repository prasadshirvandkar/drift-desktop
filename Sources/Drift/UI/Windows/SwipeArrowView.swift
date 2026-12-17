import AppKit
import ObjectiveC

/// The arrow a two-finger swipe back or forward shows, in place of Chromium's black half-circle
/// (HistoryOverlayController): a grey disc with a chevron that slides in from the page's edge and
/// grows as the swipe goes, then darkens and pops to full size where letting go navigates, and
/// shrinks away when the swipe ends either way. Chromium still drives it (`setProgress:finished:`,
/// `dismiss`); this only draws.
@MainActor
final class SwipeArrowView: NSView {
    static let diameter: CGFloat = 48
    /// How far in from the edge the disc rests once the swipe is ready.
    static let inset: CGFloat = 18

    let back: Bool
    private let disc = CALayer()
    private let chevron = CALayer()
    private var ready = false

    init(back: Bool) {
        self.back = back
        super.init(frame: NSRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter))
        wantsLayer = true
        layer?.masksToBounds = false
        disc.frame = bounds
        disc.cornerRadius = Self.diameter / 2
        disc.backgroundColor = NSColor(white: 0.32, alpha: 0.72).cgColor
        disc.shadowOpacity = 0.18
        disc.shadowRadius = 6
        disc.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(disc)
        let config = NSImage.SymbolConfiguration(pointSize: 19, weight: .bold)
            .applying(.init(paletteColors: [.white]))
        if let img = NSImage(systemSymbolName: back ? "chevron.left" : "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            let s = img.size
            chevron.frame = CGRect(x: (Self.diameter - s.width) / 2, y: (Self.diameter - s.height) / 2, width: s.width, height: s.height)
            chevron.contents = img
            chevron.contentsGravity = .resizeAspect
            chevron.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        }
        disc.addSublayer(chevron)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Places it for the swipe's progress (0 to 1; 1, or `finished`, where letting go navigates).
    func update(progress raw: CGFloat, finished: Bool) {
        guard let parent = superview?.bounds else { return }
        let p = min(max(raw, 0), 1)
        let isReady = finished || raw >= 1
        let d = Self.diameter
        // Slides from fully off the edge to resting `inset` in.
        let travel = d + Self.inset
        let x = back ? -d + travel * p : parent.width - travel * p
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = NSRect(x: x, y: parent.midY - d / 2, width: d, height: d)
        CATransaction.commit()

        let scale = isReady ? 1.0 : 0.62 + 0.3 * p
        let alpha: Float = isReady ? 1 : Float(0.35 + 0.55 * p)
        if isReady != ready {
            ready = isReady
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.damping = 12
            spring.stiffness = 320
            spring.fromValue = disc.presentation()?.value(forKeyPath: "transform.scale") ?? scale
            spring.toValue = scale
            spring.duration = spring.settlingDuration
            disc.add(spring, forKey: "pop")
            disc.backgroundColor = NSColor(white: isReady ? 0.24 : 0.32, alpha: isReady ? 0.85 : 0.72).cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        disc.transform = CATransform3DMakeScale(scale, scale, 1)
        disc.opacity = alpha
        CATransaction.commit()
    }

    /// Shrinks and fades out, then leaves the page.
    func dismiss() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Motion.duration(Motion.standard)
            ctx.allowsImplicitAnimation = true
            disc.transform = CATransform3DMakeScale(0.4, 0.4, 1)
            disc.opacity = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.removeFromSuperview() }
        })
    }

    // MARK: Chromium's overlay

    private typealias VoidIMP = @convention(c) (AnyObject, Selector) -> Void
    private typealias ProgressIMP = @convention(c) (AnyObject, Selector, CGFloat, Bool) -> Void

    /// Makes HistoryOverlayController show this instead of its own view. `progress` runs after
    /// the original's, with what it was given (ChromiumHistorySwipe's haptic sits there too).
    static func install() {
        guard let cls = NSClassFromString("HistoryOverlayController"),
              let load = class_getInstanceMethod(cls, NSSelectorFromString("loadView")),
              let dismiss = class_getInstanceMethod(cls, NSSelectorFromString("dismiss")),
              let modeIvar = class_getInstanceVariable(cls, "_mode") else {
            DriftLog.note("history swipe: Chromium's overlay not found, its own arrow shows")
            return
        }
        let offset = ivar_getOffset(modeIvar)
        let originalDismiss = unsafeBitCast(method_getImplementation(dismiss), to: VoidIMP.self)
        let loadBlock: @convention(block) (NSViewController) -> Void = { controller in
            let raw = Unmanaged.passUnretained(controller).toOpaque().advanced(by: offset)
            // HistoryOverlayMode: kHistoryOverlayModeBack is 0.
            let back = raw.load(as: Int32.self) == 0
            controller.view = MainActor.assumeIsolated { SwipeArrowView(back: back) }
        }
        let dismissBlock: @convention(block) (NSViewController) -> Void = { controller in
            if let arrow = controller.view as? SwipeArrowView {
                MainActor.assumeIsolated { arrow.dismiss() }
            } else {
                originalDismiss(controller, NSSelectorFromString("dismiss"))
            }
        }
        method_setImplementation(load, imp_implementationWithBlock(loadBlock))
        method_setImplementation(dismiss, imp_implementationWithBlock(dismissBlock))
    }

    /// From ChromiumHistorySwipe's progress hook, after Chromium placed its (now our) view.
    static func progress(_ controller: AnyObject, _ amount: CGFloat, finished: Bool) {
        ((controller as? NSViewController)?.view as? SwipeArrowView)?.update(progress: amount, finished: finished)
    }
}
