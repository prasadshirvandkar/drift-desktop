import AppKit
import DriftCore

/// A tab the chat reads, over the field: its icon, title and site, and a ✕ on hover that takes
/// it away.
final class PageChatContextChip: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let host = NSTextField(labelWithString: "")
    private let removeButton = NSButton()
    var onRemove: () -> Void = {}
    /// Just added: it pops in once it has its frame.
    var needsPopIn = false
    /// What it shows; `key` names its place in the context list.
    private(set) var shown = PageChatAttachment()

    static let height: CGFloat = 40
    /// The composer's corner (16) less the chip's inset from it, so the corners run concentric.
    static let inset: CGFloat = 8
    private static let iconSize: CGFloat = 18
    private static let leading: CGFloat = 10
    private static let trailing: CGFloat = 12
    private static let removeSize: CGFloat = 16

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 16 - Self.inset
        layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 12, weight: .medium)
        host.font = .systemFont(ofSize: 10.5)
        host.textColor = .secondaryLabelColor
        for l in [title, host] { l.lineBreakMode = .byTruncatingTail; l.cell?.usesSingleLineMode = true }
        removeButton.isBordered = false
        removeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Remove")?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        removeButton.contentTintColor = .tertiaryLabelColor
        removeButton.toolTip = "Don't read this tab"
        removeButton.target = self
        removeButton.action = #selector(removePressed)
        removeButton.wantsLayer = true
        removeButton.alphaValue = 0
        removeButton.setAccessibilityIdentifier("pageChat.context.remove")
        addSubview(icon); addSubview(title); addSubview(host); addSubview(removeButton)
        setAccessibilityIdentifier("pageChat.context")
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ a: PageChatAttachment) {
        shown = a
        title.stringValue = a.title?.isEmpty == false ? a.title! : "This page"
        host.stringValue = a.host ?? ""
        icon.image = a.icon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        needsLayout = true
    }

    var fittingWidth: CGFloat {
        // The text's own width: the ✕ takes room only while it shows, on hover.
        Self.leading + Self.iconSize + 8 + ceil(max(title.intrinsicContentSize.width, host.intrinsicContentSize.width)) + 2 + Self.trailing
    }

    @objc private func removePressed() { onRemove() }

    // MARK: Hover: the ✕ fades in

    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private var hovering = false

    private func setHover(_ on: Bool) {
        hovering = on
        needsLayout = true
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.setFill(fill(dark: dark, hover: on))
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Motion.duration(Motion.quick)
            removeButton.animator().alphaValue = on ? 1 : 0
        }
    }

    private func fill(dark: Bool, hover: Bool) -> NSColor {
        NSColor(white: dark ? 1 : 0, alpha: (dark ? 0.07 : 0.04) + (hover ? 0.03 : 0))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.setFill(fill(dark: dark, hover: false), animated: false)
    }

    override func layout() {
        super.layout()
        let b = bounds
        icon.frame = NSRect(x: Self.leading, y: (b.height - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize)
        removeButton.frame = NSRect(x: b.width - Self.trailing + 4 - Self.removeSize, y: (b.height - Self.removeSize) / 2,
                                    width: Self.removeSize, height: Self.removeSize)
        let x = icon.frame.maxX + 8
        let w = max(0, (hovering ? removeButton.frame.minX - 6 : b.width - Self.trailing) - x)
        title.frame = NSRect(x: x, y: b.height / 2 - 1, width: w, height: 16)
        host.frame = NSRect(x: x, y: b.height / 2 - 15, width: w, height: 14)
    }
}

/// A row of the tab picker.
struct PageChatPickerRow {
    var id: UUID
    var title: String
    var icon: NSImage?
    var current = false
}

/// The window's tabs to add to the chat, over the composer: opened by the + button or by typing
/// "@" in the field, which filters it. ↑↓ move, Return picks, Escape closes; the field keeps focus.
final class PageChatTabPicker: NSView {
    var onPick: (UUID) -> Void = { _ in }
    private(set) var rows: [PageChatPickerRow] = []
    private var rowViews: [NSView] = []
    private var highlighted = 0
    private let emptyLabel = NSTextField(labelWithString: "No other tabs")
    static let rowHeight: CGFloat = 28
    static let maxRows = 7

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 12
            s.shadowOffset = NSSize(width: 0, height: -3)
            s.shadowColor = NSColor.black.withAlphaComponent(0.14)
            return s
        }()
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        addSubview(emptyLabel)
        setAccessibilityIdentifier("pageChat.tabPicker")
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    private var dark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    func set(rows new: [PageChatPickerRow]) {
        rows = new
        highlighted = min(highlighted, max(0, new.count - 1))
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = new.map { row in
            let v = NSView()
            v.wantsLayer = true
            v.layer?.cornerRadius = 7
            v.layer?.cornerCurve = .continuous
            let icon = NSImageView(image: row.icon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil) ?? NSImage())
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.frame = NSRect(x: 8, y: (Self.rowHeight - 16) / 2, width: 16, height: 16)
            let title = NSTextField(labelWithString: row.title.isEmpty ? "Untitled" : row.title)
            title.font = .systemFont(ofSize: 12.5)
            title.lineBreakMode = .byTruncatingTail
            title.cell?.usesSingleLineMode = true
            title.tag = 1
            v.addSubview(icon)
            v.addSubview(title)
            if row.current {
                let note = NSTextField(labelWithString: "This tab")
                note.font = .systemFont(ofSize: 10.5)
                note.textColor = .tertiaryLabelColor
                note.tag = 2
                v.addSubview(note)
            }
            addSubview(v)
            return v
        }
        emptyLabel.isHidden = !new.isEmpty
        syncHighlight(animated: false)
        needsLayout = true
    }

    var preferredHeight: CGFloat { CGFloat(max(1, min(rows.count, Self.maxRows))) * Self.rowHeight + 8 }

    func move(_ by: Int) {
        guard !rows.isEmpty else { return }
        highlighted = (highlighted + by + rows.count) % rows.count
        syncHighlight(animated: true)
    }

    func pickHighlighted() {
        guard rows.indices.contains(highlighted) else { return }
        onPick(rows[highlighted].id)
    }

    private func syncHighlight(animated: Bool) {
        let hi = NSColor.controlAccentColor.withAlphaComponent(dark ? 0.35 : 0.18)
        for (i, v) in rowViews.enumerated() { v.layer?.setFill(i == highlighted ? hi : .clear, animated: animated) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = (dark ? NSColor(white: 0.2, alpha: 1) : NSColor.white).cgColor
        layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: 0.1).cgColor
        syncHighlight(animated: false)
    }

    override func layout() {
        super.layout()
        viewDidChangeEffectiveAppearance()
        let w = bounds.width
        for (i, v) in rowViews.enumerated() {
            v.isHidden = i >= Self.maxRows
            v.frame = NSRect(x: 4, y: 4 + CGFloat(i) * Self.rowHeight, width: w - 8, height: Self.rowHeight)
            let note = v.viewWithTag(2) as? NSTextField
            let nw = note.map { ceil($0.intrinsicContentSize.width) } ?? 0
            note?.frame = NSRect(x: v.bounds.width - 8 - nw, y: (Self.rowHeight - 14) / 2, width: nw, height: 14)
            (v.viewWithTag(1) as? NSTextField)?.frame = NSRect(x: 32, y: (Self.rowHeight - 16) / 2,
                                                                width: max(0, v.bounds.width - 32 - 8 - (nw > 0 ? nw + 8 : 0)), height: 16)
        }
        emptyLabel.sizeToFit()
        emptyLabel.frame.origin = NSPoint(x: 12, y: (bounds.height - emptyLabel.frame.height) / 2)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = rowViews.firstIndex(where: { !$0.isHidden && $0.frame.contains(p) }), i != highlighted {
            highlighted = i
            syncHighlight(animated: true)
        }
    }

    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = rowViews.firstIndex(where: { !$0.isHidden && $0.frame.contains(p) }) { onPick(rows[i].id) }
    }
}

/// Page Chat's playful motion: chips spring in and tuck away. Under Reduce Motion they only fade.
@MainActor
enum PageChatSpring {
    /// A transform scaling by `scale` about the layer's centre (an NSView's layer anchors at its corner).
    private static func scaled(_ layer: CALayer, _ scale: CGFloat) -> CATransform3D {
        let b = layer.bounds
        let dx = (0.5 - layer.anchorPoint.x) * b.width, dy = (0.5 - layer.anchorPoint.y) * b.height
        return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), scale, scale, 1), -dx, -dy, 0)
    }

    /// Springs in from 60% with a slight overshoot as it fades in; `delay` staggers several.
    static func springIn(_ view: NSView, delay: TimeInterval = 0) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: "tuck")
        layer.removeAnimation(forKey: "tuckFade")
        let begin = delay > 0 ? layer.convertTime(CACurrentMediaTime(), from: nil) + delay : 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Motion.duration(Motion.fade)
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        var anims: [(CAAnimation, String)] = [(fade, "springFade")]
        if !Motion.reduced {
            let spring = CASpringAnimation(keyPath: "transform")
            spring.mass = 1
            spring.stiffness = 320
            spring.damping = 18
            spring.fromValue = scaled(layer, 0.6)
            spring.toValue = CATransform3DIdentity
            spring.duration = min(0.4, spring.settlingDuration)
            anims.append((spring, "spring"))
        }
        for (a, key) in anims {
            if begin > 0 { a.beginTime = begin; a.fillMode = .backwards }
            layer.add(a, forKey: key)
        }
    }

    /// Shrinks and fades away, then `done` (at once under Reduce Motion's plain fade).
    static func tuck(_ view: NSView, done: @escaping () -> Void = {}) {
        view.wantsLayer = true
        guard let layer = view.layer else { return done() }
        layer.removeAnimation(forKey: "spring")
        layer.removeAnimation(forKey: "springFade")
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = Motion.duration(Motion.fade)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "tuckFade")
        if !Motion.reduced {
            let shrink = CABasicAnimation(keyPath: "transform")
            shrink.fromValue = CATransform3DIdentity
            shrink.toValue = scaled(layer, 0.6)
            shrink.duration = Motion.fade
            shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            layer.add(shrink, forKey: "tuck")
        }
        CATransaction.commit()
    }

    /// Ends a tuck: the view shows at full size again.
    static func untuck(_ view: NSView) {
        view.layer?.removeAnimation(forKey: "tuck")
        view.layer?.removeAnimation(forKey: "tuckFade")
    }
}
