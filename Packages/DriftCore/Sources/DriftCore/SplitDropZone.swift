import CoreGraphics

/// Where a sidebar tab dragged over the page would join a split. Each pane is cut in two along
/// the split's direction: over a pane's first half the tab goes in before that pane, over its
/// second half after it. One page alone is cut left and right, as a new split opens side by side.
public enum SplitDropZone {
    public struct Target: Equatable, Sendable {
        /// The slot the tab takes among the panes (0 = before the first).
        public let index: Int
        /// The pane under the pointer.
        public let pane: Int
        /// Where the placeholder goes: the half of that pane the tab will take.
        public let rect: CGRect

        public init(index: Int, pane: Int, rect: CGRect) {
            self.index = index
            self.pane = pane
            self.rect = rect
        }
    }

    /// The target under `point`, or nil when it is over no pane. `panes` are the pane frames in
    /// pane order, all in one coordinate space; `vertical` is a split stacked top to bottom.
    /// `gap` is the room between the placeholder and the rest of the pane.
    public static func target(at point: CGPoint, panes: [CGRect], vertical: Bool, gap: CGFloat = 6) -> Target? {
        guard let i = panes.firstIndex(where: { $0.contains(point) }) else { return nil }
        let f = panes[i]
        let stacked = vertical && panes.count > 1
        // Which way pane order runs: a stacked split's first pane is on top, which is the larger y
        // in AppKit's coordinates and the smaller one in flipped ones; the frames say which.
        let ascending: Bool
        if panes.count > 1 {
            ascending = stacked ? panes[1].midY > panes[0].midY : panes[1].midX > panes[0].midX
        } else {
            ascending = true
        }
        let lowHalf = stacked ? point.y < f.midY : point.x < f.midX
        let before = lowHalf == ascending
        let half: CGRect
        if stacked {
            let h = max(0, f.height / 2 - gap / 2)
            half = lowHalf ? CGRect(x: f.minX, y: f.minY, width: f.width, height: h)
                           : CGRect(x: f.minX, y: f.maxY - h, width: f.width, height: h)
        } else {
            let w = max(0, f.width / 2 - gap / 2)
            half = lowHalf ? CGRect(x: f.minX, y: f.minY, width: w, height: f.height)
                           : CGRect(x: f.maxX - w, y: f.minY, width: w, height: f.height)
        }
        return Target(index: before ? i : i + 1, pane: i, rect: half)
    }

    // MARK: Dia's two cards

    /// Which card a dragged tab is over: "Add left split" or "Add right split".
    public enum Side: Equatable, Sendable { case left, right }

    /// Dia 1.55's drop cards, measured off a 60 fps recording (12 Nov 2026): two tall cards a
    /// quarter of the page wide (between 170 and 300 pt), about 55 % of its height, centred
    /// vertically and set in from the page's sides. `area` is every pane together.
    public static func cards(in area: CGRect) -> (left: CGRect, right: CGRect) {
        let w = min(300, max(170, area.width * 0.24))
        let h = max(0, min(area.height - 80, max(240, area.height * 0.55)))
        let inset = min(70, max(24, area.width * 0.05))
        let y = area.midY - h / 2
        return (CGRect(x: area.minX + inset, y: y, width: w, height: h),
                CGRect(x: area.maxX - inset - w, y: y, width: w, height: h))
    }

    /// The card under `point`: over it or within 32 pt of it, or anywhere in the outer fifth of
    /// the page on its side (so the drop is easy to reach). Nil in the middle of the page or
    /// outside it, where letting go does nothing.
    public static func side(at point: CGPoint, in area: CGRect) -> Side? {
        guard area.contains(point) else { return nil }
        let (l, r) = cards(in: area)
        let edge = area.width * 0.18
        if l.insetBy(dx: -32, dy: -32).contains(point) || point.x < area.minX + edge { return .left }
        if r.insetBy(dx: -32, dy: -32).contains(point) || point.x > area.maxX - edge { return .right }
        return nil
    }

    /// The card's frame while the tab is over it: 6 % bigger each way, as Dia's grows.
    public static func lifted(_ card: CGRect) -> CGRect {
        card.insetBy(dx: -card.width * 0.06, dy: -card.height * 0.06)
    }

    /// Whether dropping the tab at `index` changes anything for a tab already a pane at `from`:
    /// either side of its own slot leaves it where it is.
    public static func moves(from: Int, to index: Int) -> Bool {
        index != from && index != from + 1
    }
}
