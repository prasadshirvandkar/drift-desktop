import AppKit

/// Settings ▸ Tabs ▸ "Horizontal tabs": the space's tabs in a strip across the top of the window,
/// in place of the sidebar, on the row of the window's buttons (Dia's look, 13 Nov 2026):
/// - The space pill first: the space's name and its favorites' icons in one soft capsule. The
///   name lists the spaces.
/// - Then pinned and Today tabs in sidebar order: icon and title on nothing, the title fading
///   out rather than cut with "…". A hovered tab shows a soft pill and its close button.
/// - The open tab is filled with its toolbar's colour and runs down into the page's card, its
///   top corners rounded and its foot curving out into the card's edge, so tab and toolbar read
///   as one piece.
/// - A Today group is a capsule round its name and its tabs; the name folds it, as the sidebar's
///   header does, the open tab staying in sight.
/// - + after the last tab. Tabs share the width between `minTab` and `maxTab` and scroll sideways
///   when even the narrowest don't fit.
/// - With Settings ▸ "Pinned tabs as icons", pinned tabs are icon-only, as in the sidebar.
/// - A tab dragged sideways follows the pointer while the others slide apart for it; let go, it
///   moves next to its new neighbour (into a group when dropped inside the group's capsule).
/// Views are kept by id between updates, so a tab opening, closing or moving slides into place.
@MainActor
final class TabStripView: NSView {
    static let height: CGFloat = 42
    /// The row's middle, on the window buttons' (DriftMetrics.titleRowCenter).
    private static let center: CGFloat = DriftMetrics.titleRowCenter
    private static let pill: CGFloat = 30
    private static let minTab: CGFloat = 96
    private static let maxTab: CGFloat = 196
    private static let gap: CGFloat = 2
    /// An icon-only (pinned) tab's width.
    private static let iconTab: CGFloat = 40

    struct Item: Equatable {
        let id: UUID
        let iconKey: String?
        let title: String
        let selected: Bool
        /// Shown as its icon only (a pinned tab under "Pinned tabs as icons").
        var iconOnly = false
    }

    struct Group: Equatable {
        let id: UUID
        let title: String
        let collapsed: Bool
        let tabs: [Item]
    }

    enum Entry: Equatable {
        case tab(Item)
        case group(Group)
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
    var onToggleGroup: (UUID) -> Void = { _ in }
    /// The right-click menu of a tab (a favorite's too) or a group's name.
    var tabMenu: (UUID) -> NSMenu? = { _ in nil }
    var groupMenu: (UUID) -> NSMenu? = { _ in nil }
    /// A tab dropped next to another: (tab, neighbour, after the neighbour rather than before).
    var onMove: (UUID, UUID, Bool) -> Void = { _, _, _ in }
    /// The tab's icon for a favicon key; nil draws a globe.
    var icon: (String?) -> NSImage? = { _ in nil }
    /// Room left of the tabs for the window's buttons (0 in full screen, where they hide).
    var leading: CGFloat = 78 { didSet { if leading != oldValue { needsLayout = true } } }

    private var favorites: [Item] = []
    private var entries: [Entry] = []
    private var spaces: [SpaceEntry] = []
    private var dark = true
    private var openFill: NSColor = .white
    private let spacePill = StripSpacePill()
    private let scroll = TabStripScrollView()
    private let row = FlippedView()
    private let newTab = StripGlyphButton(symbol: "plus", help: "New Tab")
    private var tabViews: [UUID: StripTabView] = [:]
    private var chips: [UUID: StripGroupChip] = [:]
    private var frames: [UUID: CALayer] = [:]
    private var laidOut = false
    /// The tab being dragged, its width, where its view's left edge is in the row, where the
    /// pointer holds it, and the slot it would drop into among the other tabs.
    private var dragID: UUID?
    private var dragW: CGFloat = 0
    private var dragX: CGFloat = 0
    private var grab: CGFloat = 0
    private var slot = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        // Under the transparent title bar a scroll view pads its top by the bar's height by itself,
        // which pushed the tabs down behind the page's card.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.documentView = row
        row.wantsLayer = true
        addSubview(scroll)
        addSubview(spacePill)
        spacePill.onSpaceMenu = { [weak self] in self?.showSpaceMenu() }
        spacePill.onSelect = { [weak self] in self?.onSelect($0) }
        spacePill.onMenu = { [weak self] in self?.tabMenu($0) }
        newTab.onPress = { [weak self] in self?.onNewTab() }
        addSubview(newTab)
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

    private func showSpaceMenu() {
        let menu = NSMenu()
        for s in spaces {
            let item = NSMenuItem(title: s.title, action: #selector(spacePicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = s.id
            item.state = s.current ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: spacePill.bounds.maxY + 4), in: spacePill)
    }

    @objc private func spacePicked(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { onSpace(id) }
    }

    /// Shows these tabs; a no-op when nothing changed (the window refreshes on every store change).
    /// `openFill` is the open tab's toolbar colour, which the open tab takes.
    func update(favorites: [Item], entries: [Entry], spaces: [SpaceEntry], dark: Bool, openFill: NSColor) {
        guard favorites != self.favorites || entries != self.entries || spaces != self.spaces || dark != self.dark
                || openFill != self.openFill else { return }
        let animate = laidOut && !entries.isEmpty && window != nil
        self.favorites = favorites
        self.entries = entries
        self.spaces = spaces
        self.dark = dark
        self.openFill = openFill
        newTab.dark = dark
        spacePill.apply(title: spaces.first { $0.current }?.title ?? "", favorites: favorites, icon: icon, dark: dark)

        var liveTabs = Set<UUID>(), liveGroups = Set<UUID>()
        func tabView(_ item: Item) {
            liveTabs.insert(item.id)
            let v = tabViews[item.id] ?? {
                let v = StripTabView()
                v.alphaValue = animate ? 0 : 1
                row.addSubview(v)
                tabViews[item.id] = v
                return v
            }()
            v.onPress = { [weak self] in self?.onSelect(item.id) }
            v.onClose = { [weak self] in self?.onClose(item.id) }
            v.onDrag = { [weak self] phase, event in self?.drag(item.id, phase, event) }
            v.onMenu = { [weak self] in self?.tabMenu(item.id) }
            v.apply(item, image: icon(item.iconKey), dark: dark, openFill: openFill)
        }
        for e in entries {
            switch e {
            case .tab(let item): tabView(item)
            case .group(let g):
                liveGroups.insert(g.id)
                if frames[g.id] == nil {
                    let l = CALayer()
                    l.cornerRadius = 10
                    l.cornerCurve = .continuous
                    row.layer?.insertSublayer(l, at: 0)
                    frames[g.id] = l
                }
                frames[g.id]?.backgroundColor = stripInk(dark, dark ? 0.06 : 0.045).cgColor
                let chip = chips[g.id] ?? {
                    let c = StripGroupChip()
                    row.addSubview(c)
                    chips[g.id] = c
                    return c
                }()
                chip.onPress = { [weak self] in self?.onToggleGroup(g.id) }
                chip.onMenu = { [weak self] in self?.groupMenu(g.id) }
                chip.apply(title: g.title, collapsed: g.collapsed, dark: dark)
                for t in g.tabs { tabView(t) }
            }
        }
        for (id, v) in tabViews where !liveTabs.contains(id) {
            tabViews[id] = nil
            // A closed tab fades where it was while its neighbours close the gap.
            guard animate, !Motion.reduced else { v.removeFromSuperview(); continue }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Motion.quick
                v.animator().alphaValue = 0
            } completionHandler: { v.removeFromSuperview() }
        }
        for (id, c) in chips where !liveGroups.contains(id) { c.removeFromSuperview(); chips[id] = nil }
        for (id, l) in frames where !liveGroups.contains(id) { l.removeFromSuperlayer(); frames[id] = nil }
        // The open tab draws over its neighbours' pills and the group capsules.
        if let open = tabViews.values.first(where: \.isOpen) { row.addSubview(open, positioned: .above, relativeTo: nil) }

        if animate {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Motion.duration(Motion.standard)
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
                ctx.allowsImplicitAnimation = true
                layoutRow(animated: true)
                for v in tabViews.values where v.alphaValue < 1 { v.animator().alphaValue = 1 }
            }
        } else {
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        layoutRow(animated: false)
    }

    private func layoutRow(animated: Bool) {
        let b = bounds
        let top = Self.center - Self.pill / 2
        spacePill.frame = NSRect(x: leading, y: top, width: spacePill.fittingWidth, height: Self.pill)
        let left = spacePill.frame.maxX + 8
        let available = max(0, b.width - 10 - left)

        // Tab width: shared out of what is left after icon tabs, group names and the + button.
        let all = allItems
        let icons = all.filter(\.iconOnly).count
        let shown = all.count - icons
        let chipRoom = entries.reduce(CGFloat(0)) { w, e in
            if case .group(let g) = e { return w + (chips[g.id]?.fittingWidth ?? 0) + 10 }
            return w
        }
        let room = available - chipRoom - Self.pill - 8 - CGFloat(icons) * (Self.iconTab + Self.gap)
            - CGFloat(max(0, shown - 1)) * Self.gap
        let tabW = shown == 0 ? 0 : min(Self.maxTab, max(Self.minTab, floor(room / CGFloat(shown))))

        // The row starts a foot's width in: the open tab's foot curves out past its left edge, and
        // the scroll view would cut it off on the first tab.
        let f = StripTabView.foot
        var x: CGFloat = f
        // A tab's view runs from just above the pills to the strip's foot, where the open one meets
        // the card; its content keeps to the pill's band.
        let tabTop = top - 2, tabH = b.height - tabTop
        func place(_ v: NSView, _ r: NSRect) {
            // A view that has never been placed (a tab just opened) starts at its slot and fades
            // in there, instead of sliding over from the row's corner.
            if animated, v.frame != .zero { v.animator().frame = r } else { v.frame = r }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        // While a tab is dragged it is left out, and a gap its width opens at the slot it would
        // drop into.
        var k = 0
        func placeTab(_ item: Item) {
            guard let v = tabViews[item.id], item.id != dragID else { return }
            if dragID != nil, k == slot { x += dragW + Self.gap }
            k += 1
            let w = item.iconOnly ? Self.iconTab : tabW
            place(v, NSRect(x: x, y: tabTop, width: w, height: tabH))
            x += w + Self.gap
        }
        for e in entries {
            switch e {
            case .tab(let item):
                placeTab(item)
            case .group(let g):
                let start = x
                if let chip = chips[g.id] {
                    place(chip, NSRect(x: x, y: top, width: chip.fittingWidth, height: Self.pill))
                    x += chip.fittingWidth
                }
                for t in g.tabs { placeTab(t) }
                let end = g.tabs.isEmpty ? x : x - Self.gap
                frames[g.id]?.frame = NSRect(x: start, y: top, width: end - start, height: Self.pill)
                x = end + 10
            }
        }
        if dragID != nil, k == slot { x += dragW + Self.gap }
        if let id = dragID, let v = tabViews[id] {
            v.frame = NSRect(x: dragX, y: tabTop, width: dragW, height: tabH)
        }
        CATransaction.commit()
        // + follows the last tab; when the tabs overflow it stays at the strip's end, in sight, and
        // the tabs scroll beside it.
        let overflow = x - f > available - Self.pill - 6
        scroll.frame = NSRect(x: left - f, y: 0, width: (overflow ? available - Self.pill - 6 : available) + f, height: b.height)
        place(newTab, NSRect(x: overflow ? scroll.frame.maxX + 6 : left - f + x, y: top, width: Self.pill, height: Self.pill))
        row.frame = NSRect(x: 0, y: 0, width: max(x + f, scroll.contentSize.width), height: b.height)
        // Keep the open tab in view when the tabs scroll (the dragged one while dragging).
        if let id = dragID, let v = tabViews[id] {
            row.scrollToVisible(v.frame)
        } else if let open = tabViews.values.first(where: \.isOpen) {
            row.scrollToVisible(open.frame)
        }
        laidOut = true
    }

    // MARK: Dragging

    /// The tabs in strip order, groups' tabs in place.
    private var allItems: [Item] {
        entries.flatMap { e -> [Item] in
            switch e {
            case .tab(let t): return [t]
            case .group(let g): return g.tabs
            }
        }
    }

    fileprivate enum DragPhase { case began, moved, ended }

    private func drag(_ id: UUID, _ phase: DragPhase, _ event: NSEvent) {
        let px = row.convert(event.locationInWindow, from: nil).x
        let others = allItems.map(\.id).filter { $0 != id }
        func animate(_ duration: TimeInterval) {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
                ctx.allowsImplicitAnimation = true
                layoutRow(animated: true)
            }
        }
        switch phase {
        case .began:
            guard let v = tabViews[id] else { return }
            dragID = id
            dragW = v.frame.width
            grab = px - v.frame.minX
            dragX = v.frame.minX
            slot = others.filter { tabViews[$0].map { $0.frame.midX < v.frame.midX } ?? false }.count
            row.addSubview(v, positioned: .above, relativeTo: nil)
            v.setDragging(true)
        case .moved:
            guard dragID == id else { return }
            dragX = min(max(StripTabView.foot, px - grab), max(StripTabView.foot, row.frame.width - StripTabView.foot - dragW))
            // The slot: how many of the other tabs sit left of the dragged one's middle. A tab the
            // drag passes slides the other way, so its middle stays on the same side: no flicker.
            let mid = dragX + dragW / 2
            let next = others.filter { tabViews[$0].map { $0.frame.midX < mid } ?? false }.count
            if next != slot {
                slot = next
                animate(0.18)
            } else {
                layoutRow(animated: false)
            }
        case .ended:
            guard dragID == id else { return }
            dragID = nil
            tabViews[id]?.setDragging(false)
            let target: (UUID, Bool)? = slot < others.count ? (others[slot], false) : others.last.map { ($0, true) }
            // Move it here at once, so it doesn't slide back before the store's update arrives.
            if let (t, after) = target { reorder(id, next: t, after: after) }
            if let open = tabViews.values.first(where: \.isOpen) { row.addSubview(open, positioned: .above, relativeTo: nil) }
            animate(0.2)
            if let (t, after) = target { onMove(id, t, after) }
        }
    }

    /// Moves tab `id` next to `next` in the shown entries, into `next`'s group if it's in one.
    private func reorder(_ id: UUID, next: UUID, after: Bool) {
        var moved: Item?
        var list: [Entry] = entries.compactMap { e in
            switch e {
            case .tab(let t):
                if t.id == id { moved = t; return nil }
                return e
            case .group(let g):
                if let t = g.tabs.first(where: { $0.id == id }) { moved = t }
                return .group(Group(id: g.id, title: g.title, collapsed: g.collapsed, tabs: g.tabs.filter { $0.id != id }))
            }
        }
        guard let moved else { return }
        for (i, e) in list.enumerated() {
            switch e {
            case .tab(let t) where t.id == next:
                list.insert(.tab(moved), at: after ? i + 1 : i)
                entries = list
                return
            case .group(let g):
                if let j = g.tabs.firstIndex(where: { $0.id == next }) {
                    var tabs = g.tabs
                    tabs.insert(moved, at: after ? j + 1 : j)
                    list[i] = .group(Group(id: g.id, title: g.title, collapsed: g.collapsed, tabs: tabs))
                    entries = list
                    return
                }
            default: continue
            }
        }
    }

    // MARK: Test hooks

    private var shownTabs: [StripTabView] { tabViews.values.filter { $0.superview != nil }.sorted { $0.frame.minX < $1.frame.minX } }

    /// The tabs left to right, as their titles ("◻ " before an icon-only one).
    func testTabs() -> [String] { shownTabs.map { ($0.isIconOnly ? "◻ " : "") + $0.title } }

    /// The right-click menu of the tab at `index`.
    func testMenu(_ index: Int) -> NSMenu? {
        let tabs = shownTabs
        return tabs.indices.contains(index) ? tabs[index].onMenu() : nil
    }

    /// The tab at index `from` pressed, dragged in steps till its middle passes the middle of the
    /// tab at `to`, and let go: what a pointer does.
    func testDrag(from: Int, to: Int) {
        let tabs = shownTabs
        guard tabs.indices.contains(from), tabs.indices.contains(to), let window else { return }
        let v = tabs[from]
        let y = v.convert(NSPoint(x: 0, y: 16), to: nil).y
        let startX = row.convert(NSPoint(x: v.frame.midX, y: 0), to: nil).x
        let target = tabs[to].frame
        let endX = row.convert(NSPoint(x: to > from ? target.maxX - 4 : target.minX + 4, y: 0), to: nil).x
        func event(_ type: NSEvent.EventType, _ x: CGFloat) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        if let e = event(.leftMouseDown, startX) { v.mouseDown(with: e) }
        for i in 1...12 {
            if let e = event(.leftMouseDragged, startX + (endX - startX) * CGFloat(i) / 12) { v.mouseDragged(with: e) }
        }
        if let e = event(.leftMouseUp, endX) { v.mouseUp(with: e) }
    }

    fileprivate final class FlippedView: NSView {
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

/// Ink on the strip: white on a dark space, black on a light one.
private func stripInk(_ dark: Bool, _ alpha: CGFloat) -> NSColor {
    (dark ? NSColor.white : NSColor.black).withAlphaComponent(alpha)
}

/// Whether text on `fill` should be light.
private func isDarkFill(_ fill: NSColor) -> Bool {
    guard let c = fill.usingColorSpace(.sRGB) else { return false }
    return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent < 0.55
}

/// One tab. At rest only its icon and title; hovered, a soft pill and a close button; open, the
/// toolbar's colour from the pill's top down to the strip's foot, curving out into the card.
@MainActor
private final class StripTabView: NSView {
    /// The foot's curve: the top corners' radius, so the tab is rounded alike top and bottom (Dia's).
    static let foot: CGFloat = 10
    var onPress: () -> Void = {}
    var onClose: () -> Void = {}
    fileprivate var onDrag: (TabStripView.DragPhase, NSEvent) -> Void = { _, _ in }
    var onMenu: () -> NSMenu? = { nil }
    private var downAt: NSPoint?
    private var dragging = false
    private var iconOnly = false
    var isIconOnly: Bool { iconOnly }
    var title: String { label.stringValue }
    private(set) var isOpen = false
    private var dark = true
    private var openFill = NSColor.white
    private var styled = false
    private let shape = CAShapeLayer()
    private let imageView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let fade = CAGradientLayer()
    private let close = StripGlyphButton(symbol: "xmark", help: "Close Tab", size: 18, pointSize: 8.5)
    private var hovered = false { didSet { if hovered != oldValue { refresh(animated: true) } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        shape.fillColor = NSColor.clear.cgColor
        layer?.addSublayer(shape)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.lineBreakMode = .byClipping
        label.wantsLayer = true
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        label.layer?.mask = fade
        addSubview(label)
        close.onPress = { [weak self] in self?.onClose() }
        addSubview(close)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(_ item: TabStripView.Item, image: NSImage?, dark: Bool, openFill: NSColor) {
        // Opened or left, or its site's colour changing: the fill fades rather than snaps.
        let fades = styled && (item.selected != isOpen || (isOpen && openFill != self.openFill)) && window != nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let changed = !styled || item.selected != isOpen || dark != self.dark || openFill != self.openFill
            || item.iconOnly != iconOnly
        styled = true
        iconOnly = item.iconOnly
        isOpen = item.selected
        self.dark = dark
        self.openFill = openFill
        imageView.image = image ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        if label.stringValue != item.title { label.stringValue = item.title }
        toolTip = item.title
        setAccessibilityLabel(item.title)
        setAccessibilityValue(item.selected ? 1 : 0)
        if changed { refresh(animated: fades) }
        needsLayout = true
    }

    override var isFlipped: Bool { true }

    /// The band the content keeps to: the pill's, near the top of the view.
    private var band: NSRect { NSRect(x: 0, y: 2, width: bounds.width, height: 30) }

    override func layout() {
        super.layout()
        let band = self.band, s: CGFloat = 16
        imageView.frame = NSRect(x: iconOnly ? floor((bounds.width - s) / 2) : 11, y: band.midY - s / 2, width: s, height: s)
        close.frame = NSRect(x: bounds.width - 7 - close.size, y: band.midY - close.size / 2, width: close.size, height: close.size)
        let right = (close.isHidden || close.alphaValue == 0) ? bounds.width - 10 : close.frame.minX - 2
        let x = imageView.frame.maxX + 8
        let lw = max(0, right - x)
        label.frame = NSRect(x: x, y: band.midY - 8, width: lw, height: 16)
        label.isHidden = iconOnly || lw < 14
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = label.bounds
        // The title fades over its last 18 pt only when it doesn't fit.
        let overflow = label.attributedStringValue.size().width > lw
        let start = overflow && lw > 0 ? max(0, (lw - 18) / lw) : 1
        fade.locations = [0, NSNumber(value: Double(start)), 1]
        CATransaction.commit()
        refreshShape()
    }

    private func refreshShape() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        let band = self.band
        shape.path = isOpen
            ? Self.openPath(width: bounds.width, top: band.minY - 1, bottom: bounds.height)
            : CGPath(roundedRect: band.insetBy(dx: 1, dy: 0), cornerWidth: 9, cornerHeight: 9, transform: nil)
        CATransaction.commit()
    }

    /// The open tab: rounded top corners, straight sides, and at the foot a quarter curve out each
    /// side into the card's top edge (Dia's, Chrome's).
    private static func openPath(width w: CGFloat, top: CGFloat, bottom: CGFloat) -> CGPath {
        let r: CGFloat = 10, f = min(foot, w / 2)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -f, y: bottom))
        p.addArc(tangent1End: CGPoint(x: 0, y: bottom), tangent2End: CGPoint(x: 0, y: bottom - f), radius: f)
        p.addLine(to: CGPoint(x: 0, y: top + r))
        p.addArc(tangent1End: CGPoint(x: 0, y: top), tangent2End: CGPoint(x: r, y: top), radius: r)
        p.addLine(to: CGPoint(x: w - r, y: top))
        p.addArc(tangent1End: CGPoint(x: w, y: top), tangent2End: CGPoint(x: w, y: top + r), radius: r)
        p.addLine(to: CGPoint(x: w, y: bottom - f))
        p.addArc(tangent1End: CGPoint(x: w, y: bottom), tangent2End: CGPoint(x: w + f, y: bottom), radius: f)
        p.closeSubpath()
        return p
    }

    private func refresh(animated: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? Motion.quick : 0)
        CATransaction.setDisableActions(!animated)
        if isOpen {
            shape.fillColor = openFill.cgColor
            shape.strokeColor = nil
        } else if hovered {
            shape.fillColor = stripInk(dark, dark ? 0.08 : 0.06).cgColor
            shape.strokeColor = stripInk(dark, dark ? 0.07 : 0.05).cgColor
            shape.lineWidth = 0.5
        } else {
            shape.fillColor = NSColor.clear.cgColor
            shape.strokeColor = nil
        }
        CATransaction.commit()
        let onFill = isOpen ? isDarkFill(openFill) : dark
        label.textColor = stripInk(onFill, isOpen ? 0.95 : 0.78)
        imageView.contentTintColor = stripInk(onFill, 0.8)
        close.dark = onFill
        PageChatAnimation.setShown(close, !(iconOnly || !(hovered || isOpen)), duration: Motion.duration(Motion.quick))
        refreshShape()
        needsLayout = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: band, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    /// Only the pill's band takes clicks; below it is the window's title bar (and the open tab's
    /// foot, which belongs to the card's edge).
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard band.insetBy(dx: 0, dy: -4).contains(p) else { return nil }
        return super.hitTest(point)
    }
    /// A press on a tab picks it or drags it, never the window.
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
        // ⌃-click is a right-click.
        if event.modifierFlags.contains(.control), let menu = onMenu() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        downAt = event.locationInWindow
        dragging = false
    }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu() }
    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt else { return }
        if !dragging {
            guard abs(event.locationInWindow.x - start.x) > 4 else { return }
            dragging = true
            onDrag(.began, event)
        }
        onDrag(.moved, event)
    }
    override func mouseUp(with event: NSEvent) {
        defer { downAt = nil; dragging = false }
        if dragging { onDrag(.ended, event); return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }

    /// Lifted while dragged: a soft shadow, and its pill shown.
    func setDragging(_ on: Bool) {
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = on ? 0.22 : 0
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        if on, !isOpen { hovered = true }
    }
    /// A middle click closes the tab, as in other browsers.
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2, bounds.contains(convert(event.locationInWindow, from: nil)) { onClose() }
    }
    override func accessibilityPerformPress() -> Bool { onPress(); return true }
}

/// The space's name and its favorites in one capsule at the strip's start.
@MainActor
private final class StripSpacePill: NSView {
    var onSpaceMenu: () -> Void = {}
    var onSelect: (UUID) -> Void = { _ in }
    var onMenu: (UUID) -> NSMenu? = { _ in nil }
    private let name = NSTextField(labelWithString: "")
    private var icons: [StripIconButton] = []
    private var nameHovered = false { didSet { if nameHovered != oldValue { refreshName() } } }
    private var dark = true
    private let nameFill = CALayer()

    var fittingWidth: CGFloat {
        nameRectWidth + 6 + CGFloat(icons.count) * 28 + (icons.isEmpty ? 0 : 2)
    }
    private var nameRectWidth: CGFloat { ceil(name.attributedStringValue.size().width) + 20 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        nameFill.cornerRadius = 8
        nameFill.cornerCurve = .continuous
        layer?.addSublayer(nameFill)
        name.font = .systemFont(ofSize: 12.5, weight: .semibold)
        addSubview(name)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func apply(title: String, favorites: [TabStripView.Item], icon: (String?) -> NSImage?, dark: Bool) {
        self.dark = dark
        name.stringValue = title.isEmpty ? "Space" : title
        name.textColor = stripInk(dark, 0.85)
        setAccessibilityLabel(name.stringValue)
        layer?.backgroundColor = stripInk(dark, dark ? 0.07 : 0.05).cgColor
        while icons.count > favorites.count { icons.removeLast().removeFromSuperview() }
        while icons.count < favorites.count {
            let b = StripIconButton()
            addSubview(b)
            icons.append(b)
        }
        for (b, f) in zip(icons, favorites) {
            b.apply(image: icon(f.iconKey), selected: f.selected, dark: dark, help: f.title)
            let id = f.id
            b.onPress = { [weak self] in self?.onSelect(id) }
            b.onMenu = { [weak self] in self?.onMenu(id) }
        }
        refreshName()
        needsLayout = true
    }

    private func refreshName() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        nameFill.backgroundColor = nameHovered ? stripInk(dark, 0.08).cgColor : NSColor.clear.cgColor
        CATransaction.commit()
    }

    private var nameRect: NSRect { NSRect(x: 3, y: 3, width: nameRectWidth, height: bounds.height - 6) }

    override func layout() {
        super.layout()
        let n = nameRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        nameFill.frame = n
        CATransaction.commit()
        let th = name.intrinsicContentSize.height
        name.frame = NSRect(x: n.minX + 8, y: (bounds.height - th) / 2, width: n.width - 12, height: th)
        var x = n.maxX + 2
        for b in icons {
            b.frame = NSRect(x: x, y: (bounds.height - 26) / 2, width: 26, height: 26)
            x += 28
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { nameHovered = nameRect.contains(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { nameHovered = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if nameRect.contains(convert(event.locationInWindow, from: nil)) { onSpaceMenu() }
    }
}

/// A favorite's icon in the space pill; the open one sits on a soft square.
@MainActor
private final class StripIconButton: NSView {
    var onPress: () -> Void = {}
    var onMenu: () -> NSMenu? = { nil }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu() }
    private let imageView = NSImageView()
    private var selected = false
    private var dark = true
    private var hovered = false { didSet { if hovered != oldValue { refresh() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(image: NSImage?, selected: Bool, dark: Bool, help: String) {
        imageView.image = image ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        imageView.contentTintColor = stripInk(dark, 0.8)
        self.selected = selected
        self.dark = dark
        toolTip = help
        setAccessibilityLabel(help)
        refresh()
    }

    private func refresh() {
        layer?.setFill((selected ? stripInk(dark, 0.14) : hovered ? stripInk(dark, 0.08) : .clear))
    }

    override func layout() {
        super.layout()
        imageView.frame = bounds.insetBy(dx: 5, dy: 5)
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
}

/// A group's name at the start of its capsule. A click folds or opens the group.
@MainActor
private final class StripGroupChip: NSView {
    var onPress: () -> Void = {}
    var onMenu: () -> NSMenu? = { nil }
    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private var dark = true
    private var hovered = false { didSet { if hovered != oldValue { refresh() } } }

    var fittingWidth: CGFloat { ceil(label.attributedStringValue.size().width) + 34 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        label.font = .systemFont(ofSize: 12.5, weight: .semibold)
        addSubview(label)
        chevron.imageScaling = .scaleProportionallyDown
        addSubview(chevron)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func apply(title: String, collapsed: Bool, dark: Bool) {
        self.dark = dark
        label.stringValue = title
        label.textColor = stripInk(dark, 0.85)
        chevron.image = NSImage(systemSymbolName: collapsed ? "chevron.right" : "chevron.left", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold))
        chevron.contentTintColor = stripInk(dark, 0.45)
        toolTip = collapsed ? "Show \(title)" : "Fold \(title)"
        setAccessibilityLabel(collapsed ? "\(title), collapsed" : title)
        refresh()
        needsLayout = true
    }

    private func refresh() {
        layer?.setFill((hovered ? stripInk(dark, 0.08) : .clear))
    }

    override func layout() {
        super.layout()
        let th = label.intrinsicContentSize.height
        label.frame = NSRect(x: 11, y: (bounds.height - th) / 2, width: ceil(label.attributedStringValue.size().width) + 4, height: th)
        chevron.frame = NSRect(x: label.frame.maxX + 3, y: (bounds.height - 10) / 2, width: 10, height: 10)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let menu = onMenu() { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func mouseUp(with event: NSEvent) {
        if !event.modifierFlags.contains(.control), bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }
    override func menu(for event: NSEvent) -> NSMenu? { onMenu() }
    override func accessibilityPerformPress() -> Bool { onPress(); return true }
}

/// A round glyph button (+, a tab's ×): the glyph alone, a soft circle under the pointer.
@MainActor
private final class StripGlyphButton: NSView {
    var onPress: () -> Void = {}
    let size: CGFloat
    var dark = true { didSet { if dark != oldValue { refresh() } } }
    private let imageView = NSImageView()
    private var hovered = false { didSet { if hovered != oldValue { refresh() } } }

    init(symbol: String, help: String, size: CGFloat = 30, pointSize: CGFloat = 13) {
        self.size = size
        super.init(frame: .zero)
        wantsLayer = true
        imageView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .semibold))
        imageView.imageScaling = .scaleNone
        addSubview(imageView)
        toolTip = help
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(help)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func refresh() {
        imageView.contentTintColor = stripInk(dark, 0.7)
        layer?.setFill((hovered ? stripInk(dark, 0.1) : .clear))
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
        imageView.frame = bounds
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
}
