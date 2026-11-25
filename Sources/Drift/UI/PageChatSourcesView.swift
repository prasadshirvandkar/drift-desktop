import AppKit

/// Under a finished answer, the passages it cited: "Sources", then a row each, its number's pill
/// and the passage's first lines. A click finds the passage on the page and highlights it, as the
/// pill in the answer does. Four show; more fold under "Show all N".
@MainActor
final class PageChatSourcesView: NSView {
    struct Item: Equatable {
        let number: Int
        let passage: String
    }

    var onPick: (Int) -> Void = { _ in }
    var onResize: () -> Void = {}
    var look = PageChatAppearance() { didSet { if look != oldValue { rebuild() } } }

    private static let folded = 4
    private let header = NSTextField(labelWithString: "Sources")
    private let more = NSButton(title: "", target: nil, action: nil)
    private var rows: [PageChatSourceRow] = []
    private var items: [Item] = []
    private var expanded = false

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        header.textColor = .secondaryLabelColor
        addSubview(header)
        more.isBordered = false
        more.target = self
        more.action = #selector(toggle)
        more.setAccessibilityIdentifier("pageChat.sources.more")
        addSubview(more)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Sources")
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ new: [Item]) {
        guard new != items else { return }
        items = new
        rebuild()
    }

    private var shown: [Item] { expanded ? items : Array(items.prefix(Self.folded)) }

    private func rebuild() {
        header.font = look.font(11.5, weight: .semibold)
        rows.forEach { $0.removeFromSuperview() }
        rows = shown.map { item in
            let r = PageChatSourceRow(item: item, look: look)
            r.onPick = { [weak self] in self?.onPick(item.number) }
            addSubview(r)
            return r
        }
        let hidden = items.count - Self.folded
        more.isHidden = hidden <= 0
        more.attributedTitle = NSAttributedString(string: expanded ? "Show fewer" : "Show all \(items.count)", attributes: [
            .font: look.font(11.5, weight: .medium), .foregroundColor: NSColor.controlAccentColor])
        needsLayout = true
    }

    /// Once the answer is done: "Sources" and its rows come in one after another.
    func playEntrance() {
        PageChatAnimation.enter(header)
        for (i, r) in rows.enumerated() { PageChatAnimation.enter(r, delay: 0.05 * Double(i + 1)) }
        if !more.isHidden { PageChatAnimation.enter(more, delay: 0.05 * Double(rows.count + 1)) }
    }

    @objc private func toggle() {
        expanded.toggle()
        rebuild()
        onResize()
    }

    func height(width: CGFloat) -> CGFloat { frames(width: width).height }

    private func frames(width w: CGFloat) -> (header: NSRect, rows: [NSRect], more: NSRect, height: CGFloat) {
        var y: CGFloat = 0
        let hh = ceil(header.intrinsicContentSize.height)
        let headerFrame = NSRect(x: 0, y: y, width: w, height: hh)
        y += hh + 4
        var rowFrames: [NSRect] = []
        for r in rows {
            let h = r.height(width: w)
            rowFrames.append(NSRect(x: -6, y: y, width: w + 12, height: h))
            y += h + 2
        }
        var moreFrame = NSRect.zero
        if !more.isHidden {
            let s = more.fittingSize
            moreFrame = NSRect(x: 0, y: y + 2, width: ceil(s.width), height: ceil(s.height))
            y += ceil(s.height) + 4
        }
        return (headerFrame, rowFrames, moreFrame, y)
    }

    override func layout() {
        super.layout()
        let f = frames(width: bounds.width)
        header.frame = f.header
        for (r, frame) in zip(rows, f.rows) { r.frame = frame }
        more.frame = f.more
    }
}

/// One source: its number's pill and the passage, two lines at most. Hovered, a soft fill.
@MainActor
private final class PageChatSourceRow: NSView {
    var onPick: () -> Void = {}
    private let pill = NSImageView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private var hovered = false { didSet { refresh() } }

    override var isFlipped: Bool { true }

    init(item: PageChatSourcesView.Item, look: PageChatAppearance) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        pill.image = PageChatMarkdownRenderer.citationPill(item.number, size: look.scaled(13))
        addSubview(pill)
        let passage = item.passage.trimmingCharacters(in: .whitespacesAndNewlines)
        text.stringValue = passage
        text.font = look.font(12)
        text.textColor = .secondaryLabelColor
        // Two lines, the second ending in "…" when there's more (a truncating mode measures one).
        text.maximumNumberOfLines = 2
        text.lineBreakMode = .byWordWrapping
        text.cell?.truncatesLastVisibleLine = true
        text.isSelectable = false
        addSubview(text)
        toolTip = String(passage.prefix(280))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Source \(item.number): \(passage.prefix(120))")
    }

    required init?(coder: NSCoder) { fatalError() }

    private var textX: CGFloat { 6 + (pill.image?.size.width ?? 16) + 8 }

    func height(width: CGFloat) -> CGFloat {
        let tw = max(0, width - textX - 6)
        let h = ceil(text.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: tw, height: 200)).height)
        return max(24, h + 10)
    }

    override func layout() {
        super.layout()
        let b = bounds
        let ps = pill.image?.size ?? .zero
        let tw = max(0, b.width - textX - 6)
        let th = ceil(text.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: tw, height: 200)).height)
        text.frame = NSRect(x: textX, y: 5, width: tw, height: th)
        // The pill sits on the first line.
        pill.frame = NSRect(x: 6, y: 5 + max(0, (min(th, ceil(text.font!.boundingRectForFont.height)) - ps.height) / 2), width: ps.width, height: ps.height)
    }

    private func refresh() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = hovered ? NSColor(white: dark ? 1 : 0, alpha: dark ? 0.07 : 0.05).cgColor : NSColor.clear.cgColor
        text.textColor = hovered ? .labelColor : .secondaryLabelColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPick() }
    }
    override func mouseDown(with event: NSEvent) {}
}
