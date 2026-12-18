import AppKit
import DriftCore

/// What shows before the first question: a fanned deck of frosted cards, one for each tab the
/// chat reads (the front three), over a title and a line on what to do. The deck re-fans as tabs
/// come and go; it never moves on its own.
final class PageChatDeckView: NSView {
    private let deck = NSView()
    private var cards: [PageChatDeckCard] = []
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private(set) var items: [PageChatAttachment] = []

    static let cardSize = NSSize(width: 150, height: 90)
    /// The back cards' turn (degrees) and offset from the front one's place, in the deck's order.
    private static let fan: [(angle: CGFloat, dx: CGFloat, dy: CGFloat)] = [(0, 0, 0), (-8, -30, 30), (7, 30, 24)]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        deck.wantsLayer = true
        addSubview(deck)
        title.alignment = .center
        title.lineBreakMode = .byTruncatingTail
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .center
        detail.maximumNumberOfLines = 2
        addSubview(title)
        addSubview(detail)
        set(items: [], animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The tabs attached, in the chips' order (the first is the front card).
    func set(items new: [PageChatAttachment], animated: Bool) {
        items = new
        syncText()
        // No tab: one blank card for a general question.
        let shown = new.isEmpty ? [PageChatAttachment(key: "general")] : Array(new.prefix(3))
        let animate = animated && window != nil
        var next: [PageChatDeckCard] = [], added: [PageChatDeckCard] = []
        for item in shown {
            if let c = cards.first(where: { $0.item.key == item.key }) {
                c.set(item)
                next.append(c)
            } else {
                let c = PageChatDeckCard()
                c.set(item)
                next.append(c)
                added.append(c)
            }
        }
        for c in cards where !next.contains(where: { $0 === c }) {
            if animate { PageChatDeckCard.drop(c) { c.removeFromSuperview() } } else { c.removeFromSuperview() }
        }
        cards = next
        // Back cards under the front one.
        for c in cards.reversed() { deck.addSubview(c, positioned: .above, relativeTo: nil) }
        placeCards(animated: animate, except: added)
        for c in added where animate { PageChatDeckCard.rise(c) }
    }

    private func syncText() {
        let n = items.count
        let (lead, word) = n == 0 ? ("Ask ", "anything") : n == 1 ? ("Ask about ", "this page") : ("Ask across ", "\(n) tabs")
        let sans = NSFont.systemFont(ofSize: 22, weight: .semibold)
        let serif: NSFont = {
            let d = NSFont.systemFont(ofSize: 23, weight: .regular).fontDescriptor
            let s = (d.withDesign(.serif) ?? d).withSymbolicTraits(.italic)
            return NSFont(descriptor: s, size: 23) ?? sans
        }()
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.lineBreakMode = .byTruncatingTail
        let t = NSMutableAttributedString(string: lead, attributes: [.font: sans, .foregroundColor: NSColor.labelColor, .paragraphStyle: centred])
        t.append(NSAttributedString(string: word, attributes: [.font: serif, .foregroundColor: NSColor.labelColor, .paragraphStyle: centred]))
        title.attributedStringValue = t
        detail.stringValue = n == 0 ? "Type @ to bring a tab in."
            : "Compare, combine or summarise the pages you have open. Type @ to add another tab."
        needsLayout = true
    }

    /// Scaled down in a narrow panel.
    private var scale: CGFloat { max(0.6, min(1, (bounds.width - 40) / 230)) }

    override func layout() {
        super.layout()
        let b = bounds, s = scale
        let deckH = (Self.cardSize.height + 44) * s
        let w = min(300, b.width - 40)
        let dh = min(34, ceil(detail.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 100)).height))
        let total = deckH + 22 + 28 + 8 + dh
        var y = b.midY + total / 2
        y -= deckH
        deck.frame = NSRect(x: 0, y: y, width: b.width, height: deckH)
        y -= 22 + 28
        title.frame = NSRect(x: b.midX - w / 2, y: y, width: w, height: 28)
        y -= 8 + dh
        detail.frame = NSRect(x: b.midX - w / 2, y: y, width: w, height: dh)
        placeCards(animated: false, except: [])
    }

    /// Each card at its place in the fan: back ones turned and nudged up and aside.
    private func placeCards(animated: Bool, except fresh: [PageChatDeckCard]) {
        let s = scale
        let size = NSSize(width: Self.cardSize.width * s, height: Self.cardSize.height * s)
        let cx = deck.bounds.midX, cy = deck.bounds.minY + 6 * s + size.height / 2
        func target(_ i: Int) -> (NSRect, CGFloat) {
            let f = Self.fan[min(i, Self.fan.count - 1)]
            let center = NSPoint(x: cx + f.dx * s, y: cy + f.dy * s)
            return (NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height), f.angle)
        }
        let moving = cards.enumerated().filter { _, c in animated && !fresh.contains { $0 === c } && c.frame.width > 0 }
        for (i, c) in cards.enumerated() where !moving.contains(where: { $0.element === c }) {
            let (f, a) = target(i)
            c.frameCenterRotation = 0
            c.frame = f
            c.frameCenterRotation = a
        }
        guard !moving.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Motion.duration(PageChatMotion.foldDuration)
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.3, 0.64, 1)
            for (i, c) in moving {
                let (f, a) = target(i)
                c.animator().frameCenterRotation = 0
                c.animator().frame = f
                c.animator().frameCenterRotation = a
            }
        }
    }
}

/// One card of the deck: frosted glass with the tab's icon, title and site, and bars standing
/// in for its text.
final class PageChatDeckCard: NSView {
    private let iconBox = NSView()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let host = NSTextField(labelWithString: "")
    private var bars: [NSView] = []
    private(set) var item = PageChatAttachment()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75
        shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 14
            s.shadowOffset = NSSize(width: 0, height: -4)
            s.shadowColor = NSColor.black.withAlphaComponent(0.22)
            return s
        }()
        iconBox.wantsLayer = true
        iconBox.layer?.cornerRadius = 6
        iconBox.layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        iconBox.addSubview(icon)
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        host.font = .systemFont(ofSize: 10)
        host.textColor = .secondaryLabelColor
        for l in [title, host] { l.lineBreakMode = .byTruncatingTail; l.cell?.usesSingleLineMode = true }
        addSubview(iconBox); addSubview(title); addSubview(host)
        for _ in 0..<3 {
            let bar = NSView()
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 2.5
            addSubview(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ a: PageChatAttachment) {
        item = a
        let general = a.key == "general"
        title.stringValue = general ? "Anything" : (a.title?.isEmpty == false ? a.title! : "This page")
        let site = a.host ?? ""
        host.stringValue = general ? "A general question" : a.key == "current" ? (site.isEmpty ? "this tab" : "\(site) · this tab") : site
        icon.image = general ? NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)
            : a.icon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        icon.contentTintColor = general ? .tertiaryLabelColor : nil
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // Opaque enough that a card behind never shows through as ghost text.
        layer?.backgroundColor = (dark ? NSColor(calibratedRed: 0.19, green: 0.2, blue: 0.23, alpha: 0.98) : NSColor(white: 0.995, alpha: 0.98)).cgColor
        layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.14 : 0.08).cgColor
        iconBox.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.1 : 0.05).cgColor
        for b in bars { b.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.1 : 0.07).cgColor }
    }

    override func layout() {
        super.layout()
        viewDidChangeEffectiveAppearance()
        let b = bounds, s = b.width / PageChatDeckView.cardSize.width
        let pad = 10 * s, box = 22 * s
        iconBox.frame = NSRect(x: pad, y: b.height - pad - box, width: box, height: box)
        icon.frame = iconBox.bounds.insetBy(dx: 4 * s, dy: 4 * s)
        let tx = iconBox.frame.maxX + 7 * s, tw = max(0, b.width - tx - pad)
        title.font = .systemFont(ofSize: 11 * s, weight: .semibold)
        host.font = .systemFont(ofSize: 10 * s)
        title.frame = NSRect(x: tx, y: iconBox.frame.midY - 1 * s, width: tw, height: 14 * s)
        host.frame = NSRect(x: tx, y: iconBox.frame.midY - 13 * s, width: tw, height: 13 * s)
        let widths: [CGFloat] = [1, 0.82, 0.55]
        var y = iconBox.frame.minY - 14 * s
        for (bar, f) in zip(bars, widths) {
            bar.frame = NSRect(x: pad, y: y, width: (b.width - pad * 2) * f, height: 5 * s)
            y -= 10 * s
        }
    }

    /// A new card springs up from below as it fades in.
    static func rise(_ card: NSView) {
        guard let layer = card.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Motion.duration(Motion.fade)
        layer.add(fade, forKey: "riseFade")
        guard !Motion.reduced else { return }
        let spring = CASpringAnimation(keyPath: "position")
        spring.isAdditive = true
        spring.mass = 1
        spring.stiffness = 320
        spring.damping = 18
        spring.fromValue = NSValue(point: NSPoint(x: 0, y: -36))
        spring.toValue = NSValue(point: .zero)
        spring.duration = min(0.4, spring.settlingDuration)
        layer.add(spring, forKey: "rise")
    }

    /// A card leaving drops away and fades, then `done`.
    static func drop(_ card: NSView, done: @escaping () -> Void) {
        guard let layer = card.layer else { return done() }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.toValue = 0
        fade.duration = Motion.duration(Motion.fade)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "dropFade")
        if !Motion.reduced {
            let fall = CABasicAnimation(keyPath: "position")
            fall.isAdditive = true
            fall.fromValue = NSValue(point: .zero)
            fall.toValue = NSValue(point: NSPoint(x: 0, y: -40))
            fall.duration = Motion.fade
            fall.timingFunction = CAMediaTimingFunction(name: .easeIn)
            fall.fillMode = .forwards
            fall.isRemovedOnCompletion = false
            layer.add(fall, forKey: "drop")
        }
        CATransaction.commit()
    }
}
