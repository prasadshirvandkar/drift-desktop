import AppKit

/// Settings ▸ Tabs & Spaces ▸ "Show tab icons when the sidebar is hidden": with the sidebar
/// hidden, a narrow strip at the window's left edge keeps the space's tabs in reach as icons.
/// Favorites come first, then a rule, then pinned and Today tabs in sidebar order. The open tab
/// has a highlight, a hover names the tab, and a click opens it. The button at the top brings
/// the sidebar back; + at the bottom opens a new tab.
@MainActor
final class TabIconRailView: NSView {
    static let width: CGFloat = 52
    private static let tile: CGFloat = 36
    private static let icon: CGFloat = 18
    private static let gap: CGFloat = 4

    struct Item: Equatable {
        let id: UUID
        let iconKey: String?
        let title: String
        let selected: Bool
    }

    var onSelect: (UUID) -> Void = { _ in }
    var onShowSidebar: () -> Void = {}
    var onNewTab: () -> Void = {}
    /// The tab's icon for a favicon key; nil draws a globe.
    var icon: (String?) -> NSImage? = { _ in nil }

    private var favorites: [Item] = []
    private var tabs: [Item] = []
    private var dark = true
    private let scroll = SidebarListScrollView()
    private let list = FlippedView()
    private let rule = NSView()
    private let showSidebar = NSButton()
    private let newTab = NSButton()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .allowed
        scroll.documentView = list
        addSubview(scroll)
        rule.wantsLayer = true
        for (b, symbol, help) in [(showSidebar, "sidebar.left", "Show Sidebar"), (newTab, "plus", "New Tab")] {
            b.isBordered = false
            b.bezelStyle = .regularSquare
            b.imagePosition = .imageOnly
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
            b.toolTip = help
            b.setAccessibilityLabel(help)
            b.target = self
            addSubview(b)
        }
        showSidebar.action = #selector(showSidebarPressed)
        newTab.action = #selector(newTabPressed)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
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
    /// The strip's empty space moves the window, as the sidebar's does.
    override var mouseDownCanMoveWindow: Bool { true }

    @objc private func showSidebarPressed() { onShowSidebar() }
    @objc private func newTabPressed() { onNewTab() }

    /// Shows these tabs; a no-op when nothing changed (the window refreshes on every store change).
    func update(favorites: [Item], tabs: [Item], dark: Bool) {
        guard favorites != self.favorites || tabs != self.tabs || dark != self.dark || list.subviews.isEmpty else { return }
        self.favorites = favorites
        self.tabs = tabs
        self.dark = dark
        let tint = dark ? NSColor.white.withAlphaComponent(0.75) : NSColor.black.withAlphaComponent(0.65)
        showSidebar.contentTintColor = tint
        newTab.contentTintColor = tint
        rule.layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.15) : NSColor.black.withAlphaComponent(0.12)).cgColor
        list.subviews.forEach { $0.removeFromSuperview() }
        for item in favorites + tabs {
            let b = TabIconButton(item: item, image: icon(item.iconKey), dark: dark)
            b.onPress = { [weak self] in self?.onSelect(item.id) }
            list.addSubview(b)
        }
        list.addSubview(rule)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds, w = b.width
        showSidebar.frame = NSRect(x: (w - 30) / 2, y: 12, width: 30, height: 28)
        newTab.frame = NSRect(x: (w - 30) / 2, y: b.height - 40, width: 30, height: 28)
        scroll.frame = NSRect(x: 0, y: 48, width: w, height: max(0, b.height - 48 - 48))
        let x = (w - Self.tile) / 2
        var y: CGFloat = 0
        let buttons = list.subviews.compactMap { $0 as? TabIconButton }
        for (i, button) in buttons.enumerated() {
            if i == favorites.count, !favorites.isEmpty, !tabs.isEmpty {
                rule.isHidden = false
                rule.frame = NSRect(x: x + 6, y: y + 3, width: Self.tile - 12, height: 1)
                y += 8
            }
            button.frame = NSRect(x: x, y: y, width: Self.tile, height: Self.tile)
            y += Self.tile + Self.gap
        }
        if favorites.isEmpty || tabs.isEmpty { rule.isHidden = true }
        list.frame = NSRect(x: 0, y: 0, width: w, height: max(y, scroll.contentSize.height))
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

/// One tab in the strip: its icon on a rounded tile, filled while it is the open tab or hovered.
@MainActor
private final class TabIconButton: NSView {
    var onPress: () -> Void = {}
    private let item: TabIconRailView.Item
    private let dark: Bool
    private let imageView = NSImageView()
    private var hovered = false { didSet { refreshFill() } }

    init(item: TabIconRailView.Item, image: NSImage?, dark: Bool) {
        self.item = item
        self.dark = dark
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        imageView.image = image ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        imageView.contentTintColor = dark ? NSColor.white.withAlphaComponent(0.8) : NSColor.black.withAlphaComponent(0.7)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        toolTip = item.title
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.title)
        setAccessibilitySelected(item.selected)
        refreshFill()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let s: CGFloat = 18
        imageView.frame = NSRect(x: (bounds.width - s) / 2, y: (bounds.height - s) / 2, width: s, height: s)
    }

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
    override func accessibilityPerformPress() -> Bool { onPress(); return true }

    private func refreshFill() {
        let base: NSColor = dark ? .white : .black
        let alpha: CGFloat = item.selected ? (dark ? 0.18 : 0.12) : hovered ? (dark ? 0.09 : 0.06) : 0
        layer?.backgroundColor = base.withAlphaComponent(alpha).cgColor
    }
}
