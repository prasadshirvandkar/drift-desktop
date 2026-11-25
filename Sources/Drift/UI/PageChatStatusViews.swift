import AppKit

/// Motion helpers for Page Chat's views: short fades and rises (DriftCore PageChatMotion), and
/// fades only when the Mac asks for less motion.
@MainActor
enum PageChatAnimation {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Shows `view` fading in, or hides it fading out; a change back before it ends wins.
    static func setShown(_ view: NSView, _ shown: Bool, duration: TimeInterval = PageChatMotion.stateDuration) {
        if shown {
            guard view.isHidden || view.alphaValue < 1 else { return }
            if view.isHidden { view.alphaValue = 0 }
            view.isHidden = false
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                view.animator().alphaValue = 1
            }
        } else {
            guard !view.isHidden else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                view.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated { if view.alphaValue == 0 { view.isHidden = true } }
            }
        }
    }

    /// A message coming in: it fades up from a little below (Reduce Motion: it only fades).
    /// `delay`: it waits, unseen, so several come in one after another.
    static func enter(_ view: NSView, delay: TimeInterval = 0) {
        guard let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        var animations: [CAAnimation] = [fade]
        if !reduceMotion {
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            // In a flipped list (the messages' is) down is +y for its layers too.
            let flipped = view.superview?.layer?.contentsAreFlipped() ?? false
            rise.fromValue = flipped ? PageChatMotion.messageRise : -PageChatMotion.messageRise
            rise.toValue = 0
            animations.append(rise)
        }
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = PageChatMotion.messageDuration
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        if delay > 0 {
            group.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            group.fillMode = .backwards
        }
        layer.add(group, forKey: "enter")
    }

    /// The text in a label changing: the old fades into the new.
    static func crossfade(_ view: NSView) {
        let t = CATransition()
        t.type = .fade
        t.duration = PageChatMotion.stateDuration
        view.layer?.add(t, forKey: "crossfade")
    }
}

/// "Reading the page…" or "Thinking…" in place of an answer that hasn't started, with a soft
/// light passing over it (still with Reduce Motion).
final class PageChatStatusView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let shimmer = CAGradientLayer()
    private(set) var phase: PageChat.Phase?
    /// The conversation's look: the words follow its size and font.
    var look = PageChatAppearance() {
        didSet {
            label.font = look.font(13)
            icon.image = icon.image?.withSymbolConfiguration(.init(pointSize: look.scaled(12), weight: .medium))
            needsLayout = true
        }
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        icon.contentTintColor = .secondaryLabelColor
        icon.wantsLayer = true
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        label.wantsLayer = true
        addSubview(icon)
        addSubview(label)
        shimmer.startPoint = CGPoint(x: 0, y: 0.5)
        shimmer.endPoint = CGPoint(x: 1, y: 0.5)
        shimmer.colors = [NSColor(white: 0, alpha: 0.45).cgColor, NSColor.black.cgColor, NSColor(white: 0, alpha: 0.45).cgColor]
        shimmer.locations = [0, 0.15, 0.3]
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityIdentifier("pageChat.status")
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ phase: PageChat.Phase) {
        guard phase != self.phase, let text = phase.status else { return }
        let changing = self.phase != nil
        self.phase = phase
        if changing {
            PageChatAnimation.crossfade(label)
            PageChatAnimation.crossfade(icon)
        }
        label.stringValue = text
        icon.image = NSImage(systemSymbolName: phase == .reading ? "doc.text.magnifyingglass" : "sparkles", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: look.scaled(12), weight: .medium))
        setAccessibilityLabel(text)
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncShimmer()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        syncShimmer()
    }

    private func syncShimmer() {
        guard let layer = label.layer else { return }
        guard window != nil, !PageChatAnimation.reduceMotion else {
            layer.mask = nil
            shimmer.removeAllAnimations()
            return
        }
        layer.mask = shimmer
        guard shimmer.animation(forKey: "shimmer") == nil else { return }
        let move = CABasicAnimation(keyPath: "locations")
        move.fromValue = [-0.3, -0.15, 0]
        move.toValue = [1, 1.15, 1.3]
        move.duration = PageChatMotion.shimmerPeriod
        move.repeatCount = .infinity
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shimmer.add(move, forKey: "shimmer")
    }

    var fittingHeight: CGFloat { max(20, ceil(label.intrinsicContentSize.height) + 4) }

    override func layout() {
        super.layout()
        let h = fittingHeight, i = look.scaled(16)
        icon.frame = NSRect(x: 0, y: (h - i) / 2, width: i, height: i)
        let s = label.intrinsicContentSize
        let x = i + 6
        label.frame = NSRect(x: x, y: (h - s.height) / 2, width: min(s.width + 2, max(0, bounds.width - x)), height: s.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shimmer.frame = label.bounds
        CATransaction.commit()
    }
}

/// What an answer did before it started: "Read “Title”", each with a check.
final class PageChatStepsView: NSTextField {
    private(set) var steps: [String] = []
    /// The conversation's look: the steps follow its size and font.
    var look = PageChatAppearance() { didSet { if look != oldValue { let s = steps; steps = []; set(s) } } }

    convenience init() {
        self.init(labelWithString: "")
        lineBreakMode = .byTruncatingTail
        maximumNumberOfLines = 3
        setAccessibilityIdentifier("pageChat.steps")
    }

    func set(_ steps: [String]) {
        guard steps != self.steps else { return }
        self.steps = steps
        let out = NSMutableAttributedString()
        for (i, step) in steps.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "\n")) }
            let check = NSTextAttachment()
            check.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: look.scaled(10), weight: .medium))
            out.append(NSAttributedString(attachment: check))
            out.append(NSAttributedString(string: "  " + step))
        }
        out.addAttributes([.font: look.font(11.5), .foregroundColor: NSColor.tertiaryLabelColor],
                          range: NSRange(location: 0, length: out.length))
        attributedStringValue = out
    }

    func height(width: CGFloat) -> CGFloat {
        steps.isEmpty ? 0 : ceil(cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 200)).height)
    }
}

/// An answer that failed: what went wrong, and Try Again.
final class PageChatErrorView: NSView {
    var onRetry: () -> Void = {}
    /// The conversation's look: the message follows its size and font.
    var look = PageChatAppearance() { didSet { message.font = look.font(12.5); needsLayout = true } }
    private let icon = NSImageView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let retry = NSButton(title: "Try Again", target: nil, action: nil)

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Error")?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        icon.contentTintColor = .systemOrange
        message.font = .systemFont(ofSize: 12.5)
        message.textColor = .labelColor
        message.isSelectable = true
        retry.bezelStyle = .push
        retry.controlSize = .small
        retry.font = .systemFont(ofSize: 11.5, weight: .medium)
        retry.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        retry.imagePosition = .imageLeading
        retry.target = self
        retry.action = #selector(retryPressed)
        retry.setAccessibilityIdentifier("pageChat.retry")
        for v in [icon, message, retry] { addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func retryPressed() { onRetry() }

    func set(message text: String) { message.stringValue = text }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(dark ? 0.12 : 0.08).cgColor
        layer?.borderColor = NSColor.systemOrange.withAlphaComponent(dark ? 0.3 : 0.25).cgColor
    }

    private func messageHeight(_ width: CGFloat) -> CGFloat {
        ceil(message.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: max(10, width - 44), height: 1_000)).height)
    }

    func height(width: CGFloat) -> CGFloat { 10 + messageHeight(width) + 8 + retry.fittingSize.height + 10 }

    override func layout() {
        super.layout()
        viewDidChangeEffectiveAppearance()
        let w = bounds.width
        icon.frame = NSRect(x: 12, y: 11, width: 16, height: 16)
        let mh = messageHeight(w)
        message.frame = NSRect(x: 34, y: 10, width: max(10, w - 44), height: mh)
        let rs = retry.fittingSize
        retry.frame = NSRect(x: 34 - 6, y: 10 + mh + 8, width: rs.width, height: rs.height)
    }
}
