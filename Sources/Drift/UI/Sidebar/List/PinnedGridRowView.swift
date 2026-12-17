import AppKit

/// Settings ▸ Tabs & Spaces ▸ "Pinned tabs as icons": the space's pinned tabs as a grid of icon
/// tiles, like Favorites, in one row of the list where their rows would be. Each tile is the tab's
/// row in all but looks: the same model (TabRowModel), the same click (including a pinned tab's
/// way back to its page), right-click menu and drag. A hover names the tab. Pinned folders and
/// splits keep their rows under the grid.
@MainActor
final class PinnedGridRowView: SidebarRowView, ArcTooltipTarget {
    static let tileHeight: CGFloat = 40
    static let minTileWidth: CGFloat = 40
    static let gap: CGFloat = 6
    static let padding: CGFloat = 4

    static func columns(width: CGFloat) -> Int {
        max(1, Int((width + gap) / (minTileWidth + gap)))
    }

    /// The row's height for `count` tiles at `width`.
    static func height(count: Int, width: CGFloat) -> CGFloat {
        let rows = max(1, Int(ceil(Double(count) / Double(columns(width: width)))))
        return CGFloat(rows) * tileHeight + CGFloat(rows - 1) * gap + 2 * padding
    }

    private(set) var models: [TabRowModel] = []
    private var tiles: [CALayer] = []
    private var icons: [CALayer] = []
    private var hoveredIndex: Int? { didSet { if hoveredIndex != oldValue { refreshTiles() } } }
    private var tipIndex = 0

    override var isFlipped: Bool { true }

    func apply(_ models: [TabRowModel]) {
        guard models != self.models else { return }
        self.models = models
        while tiles.count < models.count {
            let tile = CALayer()
            tile.cornerRadius = 10
            tile.cornerCurve = .continuous
            let icon = CALayer()
            icon.contentsGravity = .resizeAspect
            tile.addSublayer(icon)
            layer?.addSublayer(tile)
            // A tab pinned while the grid is on screen fades in rather than appearing in one frame.
            if window != nil, !Motion.reduced {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 0
                a.duration = Motion.fade
                a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                tile.add(a, forKey: "appear")
            }
            tiles.append(tile)
            icons.append(icon)
        }
        while tiles.count > models.count {
            tiles.removeLast().removeFromSuperlayer()
            icons.removeLast()
        }
        let scale = window?.backingScaleFactor ?? 2
        // A favicon arriving or changing dissolves (Motion.fade, as the rows' do); none under Reduce
        // Motion, and the flip never animates.
        CATransaction.begin()
        CATransaction.setAnimationDuration(Motion.fade)
        CATransaction.setDisableActions(Motion.reduced || window == nil)
        defer { CATransaction.commit() }
        for (i, m) in models.enumerated() {
            let image = m.icon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
            icons[i].contents = image
            icons[i].contentsScale = scale
            // A favicon drawn upside down in the flipped row is turned back, as the rows do.
            let flip = m.flipIcon ? CGAffineTransform(scaleX: 1, y: -1) : .identity
            if icons[i].affineTransform() != flip {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                icons[i].setAffineTransform(flip)
                CATransaction.commit()
            }
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Pinned tabs")
        refreshTiles()
        needsLayout = true
    }

    override func setColors(_ c: SidebarColors) {
        super.setColors(c)
        refreshTiles()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, tile) in tiles.enumerated() {
            tile.frame = frame(ofTile: i)
            let s: CGFloat = 18
            icons[i].frame = CGRect(x: (tile.bounds.width - s) / 2, y: (tile.bounds.height - s) / 2, width: s, height: s)
        }
        CATransaction.commit()
    }

    private func frame(ofTile i: Int) -> CGRect {
        let cols = Self.columns(width: bounds.width)
        let w = (bounds.width - CGFloat(cols - 1) * Self.gap) / CGFloat(cols)
        let col = i % cols, row = i / cols
        return CGRect(x: CGFloat(col) * (w + Self.gap), y: Self.padding + CGFloat(row) * (Self.tileHeight + Self.gap),
                      width: w, height: Self.tileHeight)
    }

    /// The tile under `point`. Each tile reaches halfway into the gaps around it, so the hover
    /// doesn't drop out between two tiles as the pointer crosses the grid.
    private func index(at point: NSPoint) -> Int? {
        let half = Self.gap / 2
        return tiles.indices.first { frame(ofTile: $0).insetBy(dx: -half, dy: -half).contains(point) }
    }

    /// Tiles rest on a faint fill, as Favorites do, a clearer one under the pointer, and the open
    /// tab's is the brightest. The sidebar's own hover fill (white 7 % on a dark space) is what a
    /// tile rests on, so the grid has its own three steps.
    private func refreshTiles() {
        let dark = colors.isDark
        let rest = dark ? NSColor.white.withAlphaComponent(0.035) : NSColor.black.withAlphaComponent(0.03)
        let hover = dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)
        let open = dark ? NSColor.white.withAlphaComponent(0.16) : colors.selectedFill
        CATransaction.begin()
        CATransaction.setAnimationDuration(Motion.duration(0.12))
        for (i, tile) in tiles.enumerated() where i < models.count {
            let m = models[i]
            let fill = m.highlighted || m.selected ? open : hoveredIndex == i ? hover : rest
            tile.backgroundColor = fill.cgColor
            tile.opacity = m.navigatedAway ? 0.85 : 1
        }
        CATransaction.commit()
    }

    // MARK: Pointer: each tile acts as its tab's row

    override func hoverChanged() {
        super.hoverChanged()
        if !isHovered { hoveredIndex = nil }
    }

    override func hoverMoved(to point: NSPoint) { hoveredIndex = index(at: point) }

    override func dragItemID(at point: NSPoint) -> UUID? { index(at: point).map { models[$0].id } }

    override func click(_ event: NSEvent, at point: NSPoint) {
        guard let i = index(at: point), let list else { return }
        list.clickTab(models[i].id, event: event)
    }

    override func contextMenu(at point: NSPoint) -> NSMenu? {
        guard let i = index(at: point), let list else { return nil }
        return SidebarMenus.tab(models[i], list: list)
    }

    override func tooltipTarget(at point: NSPoint) -> (any ArcTooltipTarget)? {
        guard let i = index(at: point) else { return nil }
        tipIndex = i
        return self
    }

    // ArcTooltipTarget: the hovered tile's tab title.
    var text: String { tipIndex < models.count ? models[tipIndex].title : "" }
    var keys: [String] { [] }
    var followsCursor: Bool { false }
    var subtitle: String? { nil }
    var optionText: String? { nil }
    var onShow: (() -> Void)? { nil }
    var screenFrame: NSRect {
        guard let window, tipIndex < tiles.count else { return .zero }
        return window.convertToScreen(convert(frame(ofTile: tipIndex), to: nil))
    }
    var hostWindow: NSWindow? { window }
}
