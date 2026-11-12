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

    /// Whether dropping the tab at `index` changes anything for a tab already a pane at `from`:
    /// either side of its own slot leaves it where it is.
    public static func moves(from: Int, to index: Int) -> Bool {
        index != from && index != from + 1
    }
}
