import AppKit

/// Settings ▸ Tabs & Spaces ▸ "Horizontal tabs": the space's tabs in a strip across the top of
/// the window, in place of the sidebar, beside the window's buttons. Favorites come first as
/// icons, then a rule, then pinned and Today tabs in sidebar order, each with its icon, title and
/// a close button. + after the last tab opens a new one; the space button at the right end lists
/// the spaces. The tabs share the width, between `minTab` and `maxTab` each, and scroll sideways
/// when even the narrowest don't fit.
@MainActor
final class TabStripView: NSView {
    static let height: CGFloat = 42
    private static let tile: CGFloat = 30
    private static let minTab: CGFloat = 44
    private static let maxTab: CGFloat = 220
    private static let gap: CGFloat = 4

    struct Item: Equatable {
        let id: UUID
        let iconKey: String?
        let title: String
        let selected: Bool
    }

    struct SpaceEntry: Equatable {
        let id: UUID
        let title: String
        let current: Bool
    }

    var onSelect: (UUID) -> Void = { _ in }
    var onClose: (UUID) -> Void = { _ in }
    var onNewTab: () -> Void = {}
    var onSpace: (UUID) -> Void = { _ in }
    /// The tab's icon for a favicon key; nil draws a globe.
    var icon: (String?) -> NSImage? = { _ in nil }
    /// Room left of the tabs for the window's buttons (0 in full screen, where they hide).
    var leading: CGFloat = 78 { didSet { if leading != oldValue { needsLayout = true } } }

    private var favorites: [Item] = []
    private var tabs: [Item] = []
    private var spaces: [SpaceEntry] = []
    private var dark = true
    private let scroll = TabStripScrollView()
    private let row = FlippedView()
    private let rule = NSView()
    private let newTab = NSButton()
    private let spaceButton = NSButton()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        scroll.documentView = row
        addSubview(scroll)
        rule.wantsLayer = true
        row.addSubview(rule)
        for b in [newTab, spaceButton] {
            b.isBordered = false
            b.bezelStyle = .regularSquare
            b.target = self
        }
        newTab.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Tab")?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        newTab.imagePosition = .imageOnly
        newTab.toolTip = "New Tab"
        newTab.action = #selector(newTabPressed)
        row.addSubview(newTab)
        spaceButton.imagePosition = .imageLeading
        spaceButton.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        spaceButton.toolTip = "Spaces"
        spaceButton.action = #selector(spacePressed)
        addSubview(spaceButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Tabs")
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The window sets the frame (ShellView.layout): lay out again at the new size.
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsLayout = true }
    }

    override var isFlipped: Bool { true }
    /// The strip's empty space moves the window, as a title bar does.
    override var mouseDownCanMoveWindow: Bool { true }

    @objc private func newTabPressed() { onNewTab() }

    @objc private func spacePressed() {
        let menu = NSMenu()
        for s in spaces {
            let item = NSMenuItem(title: s.title, action: #selector(spacePicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = s.id
            item.state = s.current ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: spaceButton.bounds.maxY + 4), in: spaceButton)
    }

    @objc private func spacePicked(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { onSpace(id) }
    }

    /// Shows these tabs; a no-op when nothing changed (the window refreshes on every store change).
    func update(favorites: [Item], tabs: [Item], spaces: [SpaceEntry], dark: Bool) {
        guard favorites != self.favorites || tabs != self.tabs || spaces != self.spaces || dark != self.dark
                || row.subviews.count == 2 else { return }
        self.favorites = favorites
        self.tabs = tabs
        self.spaces = spaces
        self.dark = dark
        let ink = dark ? NSColor.white.withAlphaComponent(0.75) : NSColor.black.withAlphaComponent(0.65)
        newTab.contentTintColor = ink
        spaceButton.contentTintColor = ink
        let current = spaces.first { $0.current }?.title ?? ""
        spaceButton.attributedTitle = NSAttributedString(string: " " + current, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: ink])
        rule.layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.15) : NSColor.black.withAlphaComponent(0.12)).cgColor
        row.subviews.filter { $0 is StripTabView }.forEach { $0.removeFromSuperview() }
        for item in favorites {
            let v = StripTabView(item: item, image: icon(item.iconKey), dark: dark, iconOnly: true)
            v.onPress = { [weak self] in self?.onSelect(item.id) }
            row.addSubview(v)
        }
        for item in tabs {
            let v = StripTabView(item: item, image: icon(item.iconKey), dark: dark, iconOnly: false)
            v.onPress = { [weak self] in self?.onSelect(item.id) }
            v.onClose = { [weak self] in self?.onClose(item.id) }
            row.addSubview(v)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds
        let y = (b.height - Self.tile) / 2 + 3
        spaceButton.sizeToFit()
        let spaceW = min(max(spaceButton.frame.width + 12, 40), 160)
        spaceButton.frame = NSRect(x: b.width - spaceW - 8, y: y, width: spaceW, height: Self.tile)
        let left = leading
        scroll.frame = NSRect(x: left, y: 0, width: max(0, spaceButton.frame.minX - 8 - left), height: b.height)
        let views = row.subviews.compactMap { $0 as? StripTabView }
        let icons = views.filter(\.iconOnly), full = views.filter { !$0.iconOnly }
        let fixed = CGFloat(icons.count) * (Self.tile + Self.gap) + (icons.isEmpty || full.isEmpty ? 0 : 9) + Self.tile + Self.gap
        let room = scroll.frame.width - fixed - CGFloat(full.count) * Self.gap
        let tabW = full.isEmpty ? 0 : min(Self.maxTab, max(Self.minTab, floor(room / CGFloat(full.count))))
        var x: CGFloat = 0
        for v in icons {
            v.frame = NSRect(x: x, y: y, width: Self.tile, height: Self.tile)
            x += Self.tile + Self.gap
        }
        rule.isHidden = icons.isEmpty || full.isEmpty
        if !rule.isHidden {
            rule.frame = NSRect(x: x + 2, y: y + 7, width: 1, height: Self.tile - 14)
            x += 9
        }
        for v in full {
            v.frame = NSRect(x: x, y: y, width: tabW, height: Self.tile)
            x += tabW + Self.gap
        }
        newTab.frame = NSRect(x: x, y: y, width: Self.tile, height: Self.tile)
        x += Self.tile
        row.frame = NSRect(x: 0, y: 0, width: max(x, scroll.contentSize.width), height: b.height)
        // Keep the open tab in view when the tabs scroll.
        if let open = full.first(where: \.isSelectedTab) { row.scrollToVisible(open.frame) }
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

/// The strip's scroller. Like SidebarListScrollView it opts out of responsive scrolling (a
/// gesture begun over it reaches the window's swipe monitor); unlike it, it keeps sideways
/// scrolls, its only direction, and turns a mouse wheel's up and down into them.
private final class TabStripScrollView: NSScrollView {
    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), let doc = documentView else {
            super.scrollWheel(with: event)
            return
        }
        let room = max(0, doc.frame.width - contentView.bounds.width)
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
        let x = min(room, max(0, contentView.bounds.origin.x - step))
        contentView.scroll(to: NSPoint(x: x, y: 0))
        reflectScrolledClipView(contentView)
    }
}

/// One tab in the strip: icon and title on a rounded tile (only the icon for a favorite), filled
/// while it is the open tab or hovered, with a close button while hovered or open.
@MainActor
private final class StripTabView: NSView {
    var onPress: () -> Void = {}
    var onClose: () -> Void = {}
    let iconOnly: Bool
    var isSelectedTab: Bool { item.selected }
    private let item: TabStripView.Item
    private let dark: Bool
    private let imageView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let close = NSButton()
    private var hovered = false { didSet { refresh() } }

    init(item: TabStripView.Item, image: NSImage?, dark: Bool, iconOnly: Bool) {
        self.item = item
        self.dark = dark
        self.iconOnly = iconOnly
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        let ink = dark ? NSColor.white : NSColor.black
        imageView.image = image ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        imageView.contentTintColor = ink.withAlphaComponent(0.75)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        if !iconOnly {
            label.stringValue = item.title
            label.font = .systemFont(ofSize: 12, weight: item.selected ? .medium : .regular)
            label.textColor = ink.withAlphaComponent(item.selected ? 0.9 : 0.72)
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
            addSubview(label)
            close.isBordered = false
            close.bezelStyle = .regularSquare
            close.imagePosition = .imageOnly
            close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Tab")?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
            close.contentTintColor = ink.withAlphaComponent(0.6)
            close.toolTip = "Close Tab"
            close.target = self
            close.action = #selector(closePressed)
            addSubview(close)
        }
        toolTip = item.title
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(item.title)
        setAccessibilityValue(item.selected ? 1 : 0)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func closePressed() { onClose() }

    override func layout() {
        super.layout()
        let b = bounds, s: CGFloat = 16
        if iconOnly {
            imageView.frame = NSRect(x: (b.width - s) / 2, y: (b.height - s) / 2, width: s, height: s)
            return
        }
        // Narrow tabs keep only the icon, centred, and the close button on the open one.
        let narrow = b.width < 80
        let showClose = !close.isHidden
        imageView.frame = narrow && !showClose
            ? NSRect(x: (b.width - s) / 2, y: (b.height - s) / 2, width: s, height: s)
            : NSRect(x: 10, y: (b.height - s) / 2, width: s, height: s)
        close.frame = NSRect(x: b.width - 24, y: (b.height - 18) / 2, width: 18, height: 18)
        label.isHidden = narrow
        let right = showClose ? close.frame.minX - 4 : b.width - 10
        label.frame = NSRect(x: imageView.frame.maxX + 7, y: (b.height - 16) / 2, width: max(0, right - imageView.frame.maxX - 7), height: 16)
    }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }
    /// A middle click closes the tab, as in other browsers.
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2, !iconOnly, bounds.contains(convert(event.locationInWindow, from: nil)) { onClose() }
    }
    override func accessibilityPerformPress() -> Bool { onPress(); return true }

    private func refresh() {
        let base: NSColor = dark ? .white : .black
        let alpha: CGFloat = item.selected ? (dark ? 0.18 : 0.6) : hovered ? (dark ? 0.09 : 0.25) : 0
        layer?.backgroundColor = (item.selected && !dark ? NSColor.white.withAlphaComponent(0.75) : base.withAlphaComponent(alpha)).cgColor
        if !iconOnly {
            close.isHidden = !(hovered || item.selected)
            needsLayout = true
        }
    }
}
