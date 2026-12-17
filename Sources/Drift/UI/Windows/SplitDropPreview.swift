import AppKit
import DriftCore

/// Dia's split drop, as its 60 fps recording shows it (12 Nov 2026). While a sidebar tab is dragged
/// over the page, two tall cards spring in from the page's sides, "Add left split" and "Add right
/// split": dark, with a faint dashed outline, an icon and a label. The card the tab is over grows a
/// little and takes the accent colour, its outline solid-dashed and bright. Let go there and the
/// split appears at once while the cards fade out over it. Pages are windows of their own above the
/// main window, so the cards live in a click-through panel above them, there only while the drag is
/// over a page (a page-sized panel left up made screenshots of the page blank, #346).
@MainActor
final class SplitDropPreview {
    private var panel: NSPanel?
    private var cards: [SplitDropZone.Side: DropCardLayer] = [:]
    /// Every pane together (screen) the panel was laid out for.
    private var area: NSRect = .zero
    private(set) var isShown = false
    /// The card the tab is over, nil while it is over neither.
    private(set) var hovered: SplitDropZone.Side?

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Shows the cards over `area` (screen), `hovered` lifted and lit. The first call springs them in.
    func show(in area: NSRect, hovered: SplitDropZone.Side?, dark: Bool, over window: NSWindow) {
        let panel = ensurePanel(over: window)
        let first = !isShown
        if self.area != area || panel.frame != area {
            panel.setFrame(area, display: false)
            self.area = area
        }
        let local = NSRect(origin: .zero, size: area.size)
        let rects = SplitDropZone.cards(in: local)
        for side in [SplitDropZone.Side.left, .right] {
            let card = cards[side] ?? makeCard(side, scale: window.backingScaleFactor)
            let rest = side == .left ? rects.left : rects.right
            let lit = hovered == side
            let frame = lit ? SplitDropZone.lifted(rest) : rest
            if first {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                card.frame = frame
                card.style(lit: lit, dark: dark)
                card.opacity = 1
                CATransaction.commit()
                if !Self.reduceMotion { card.springIn() }
            } else if card.frame != frame || card.lit != lit {
                // Dia's lift: a quick spring on the size, the colours eased alongside.
                CATransaction.begin()
                CATransaction.setAnimationDuration(Self.reduceMotion ? 0 : 0.18)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.25, 1.1, 0.4, 1))
                card.frame = frame
                card.style(lit: lit, dark: dark)
                CATransaction.commit()
            }
        }
        if first {
            if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
            panel.orderFront(nil)
        }
        isShown = true
        self.hovered = hovered
    }

    /// Fades the cards out (quicker after a drop, as the split shows under them) and takes the panel down.
    func hide(dropped: Bool = false) {
        guard let panel, isShown else { return }
        isShown = false
        hovered = nil
        CATransaction.begin()
        CATransaction.setAnimationDuration(dropped ? Motion.quick : Motion.fade)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            guard let self, !self.isShown, let panel else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        for card in cards.values {
            card.opacity = 0
            if !dropped, !Self.reduceMotion { card.transform = CATransform3DMakeScale(0.92, 0.92, 1) }
        }
        CATransaction.commit()
    }

    private func makeCard(_ side: SplitDropZone.Side, scale: CGFloat) -> DropCardLayer {
        let card = DropCardLayer(side: side, scale: scale)
        panel?.contentView?.layer?.addSublayer(card)
        cards[side] = card
        return card
    }

    private func ensurePanel(over window: NSWindow) -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let view = NSView()
        view.wantsLayer = true
        p.contentView = view
        panel = p
        return p
    }
}

/// One of the two cards: rounded, a dashed outline, the split icon and its label in the middle.
@MainActor
private final class DropCardLayer: CALayer {
    let side: SplitDropZone.Side
    private(set) var lit = false
    private let outline = CAShapeLayer()
    private let icon = CALayer()
    private let label = CATextLayer()

    init(side: SplitDropZone.Side, scale: CGFloat) {
        self.side = side
        super.init()
        cornerRadius = 18
        cornerCurve = .continuous
        masksToBounds = false
        shadowColor = NSColor.black.cgColor
        shadowOpacity = 0.25
        shadowRadius = 18
        shadowOffset = CGSize(width: 0, height: -4)
        outline.fillColor = nil
        outline.lineWidth = 1.5
        outline.lineDashPattern = [6, 5]
        addSublayer(outline)
        icon.contentsGravity = .resizeAspect
        icon.contentsScale = scale
        addSublayer(icon)
        label.string = side == .left ? "Add left split" : "Add right split"
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.fontSize = 13
        label.alignmentMode = .center
        label.contentsScale = scale
        addSublayer(label)
    }

    override init(layer: Any) {
        let other = layer as? DropCardLayer
        side = other?.side ?? .left
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Idle: a dark card, the outline faint, grey text. Lit: the accent over it, outline and text bright.
    func style(lit: Bool, dark: Bool) {
        self.lit = lit
        let accent = NSColor.controlAccentColor
        let base = dark ? NSColor(white: 0.13, alpha: 0.94) : NSColor(white: 0.97, alpha: 0.95)
        backgroundColor = (lit ? (base.blended(withFraction: 0.22, of: accent) ?? base) : base).cgColor
        outline.strokeColor = (lit ? accent : (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.15))).cgColor
        outline.lineWidth = lit ? 2 : 1.5
        let ink = lit ? accent : (dark ? NSColor.white.withAlphaComponent(0.55) : NSColor.black.withAlphaComponent(0.5))
        label.foregroundColor = ink.cgColor
        let name = side == .left ? "rectangle.lefthalf.inset.filled" : "rectangle.righthalf.inset.filled"
        icon.contents = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium).applying(.init(paletteColors: [ink])))
        shadowOpacity = lit ? 0.35 : 0.25
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let b = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.frame = b
        outline.path = CGPath(roundedRect: b.insetBy(dx: 8, dy: 8), cornerWidth: 12, cornerHeight: 12, transform: nil)
        icon.frame = CGRect(x: b.midX - 11, y: b.midY + 2, width: 22, height: 22)
        label.frame = CGRect(x: 8, y: b.midY - 22, width: b.width - 16, height: 18)
        CATransaction.commit()
    }

    /// Dia's entrance: from about half size and clear to full, a spring with a touch of overshoot.
    func springIn() {
        let grow = CASpringAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.55
        grow.toValue = 1
        grow.mass = 1
        grow.stiffness = 320
        grow.damping = 24
        grow.duration = grow.settlingDuration
        add(grow, forKey: "springIn")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.14
        add(fade, forKey: "fadeIn")
    }
}

extension MainWindowController {
    /// What a sidebar tab dragged to `screenPoint` could do here: nil when it isn't over a page that
    /// can take it. Splits hold at most four panes; an empty page and the tab's own lone page take
    /// nothing, and incognito tabs only go to incognito windows. `side` is the card it is over.
    func splitDropPlan(_ dragged: UUID, at screenPoint: NSPoint) -> (side: SplitDropZone.Side?, index: Int?, panes: [UUID], area: NSRect)? {
        guard window != nil, !isBlank, let item = store.item(dragged), item.isTab, !item.isSplit,
              store.isIncognito(item: dragged) == isIncognito,
              let current = selectedTabID, store.item(current)?.isEmptyTab == false else { return nil }
        let panes = store.paneTabIDs(for: current)
        let frames = panes.compactMap { lastPaneFramesOnScreen[$0] }
        guard frames.count == panes.count, let first = frames.first else { return nil }
        let area = frames.dropFirst().reduce(first) { $0.union($1) }
        guard area.contains(screenPoint) else { return nil }
        let from = panes.firstIndex(of: dragged)
        if from == nil, panes.count >= 4 { return nil }
        if from != nil, panes.count < 2 { return nil }
        let side = SplitDropZone.side(at: screenPoint, in: area)
        var index = side.map { $0 == .left ? 0 : panes.count }
        // A pane already at that end stays where it is: no card lights for it.
        if let i = index, let from, !SplitDropZone.moves(from: from, to: i) { index = nil }
        return (index == nil ? nil : side, index, panes, area)
    }

    /// The drag moved: the cards show over the page, the one under it lit. True while letting go
    /// would split.
    func splitDragMoved(_ dragged: UUID, to screenPoint: NSPoint) -> Bool {
        guard let window, let plan = splitDropPlan(dragged, at: screenPoint) else {
            splitDropPreview.hide()
            return false
        }
        splitDropPreview.show(in: plan.area, hovered: plan.side, dark: focusedSpace.theme.palette.isDark, over: window)
        return plan.side != nil
    }

    /// The drag ended at `screenPoint`: over a card, the tab joins the page in a split on that side.
    /// True when it did.
    @discardableResult
    func splitDragEnded(_ dragged: UUID, at screenPoint: NSPoint) -> Bool {
        let plan = splitDropPreview.isShown ? splitDropPlan(dragged, at: screenPoint) : nil
        guard let plan, plan.side != nil, let index = plan.index, let current = selectedTabID else {
            splitDropPreview.hide()
            return false
        }
        let split: SidebarItem?
        if plan.panes.contains(dragged), let sp = store.splitContaining(current) {
            store.moveWithinSplit(sp.id, tabID: dragged, to: index)
            split = store.item(sp.id)
        } else if plan.panes.count == 1 {
            split = store.createSplit(with: index == 0 ? [dragged, current] : [current, dragged], at: current)
        } else if let sp = store.splitContaining(current) {
            store.addToSplit(sp.id, tabID: dragged, at: index)
            split = store.item(sp.id)
        } else {
            split = nil
        }
        splitDropPreview.hide(dropped: split != nil)
        guard let split else { return false }
        store.selectTab(store.paneID(for: dragged, in: split) ?? dragged, window: windowID)
        DriftLog.note("split drop: pane \(index) of \(store.paneTabIDs(for: store.paneID(for: dragged, in: split) ?? dragged).count)")
        return true
    }

    /// The panes' page areas on screen, from the frames the page windows were last laid out to.
    var lastPaneFramesOnScreen: [UUID: NSRect] {
        guard let window else { return [:] }
        return lastPaneFrames.mapValues { window.convertToScreen($0) }
    }
}
