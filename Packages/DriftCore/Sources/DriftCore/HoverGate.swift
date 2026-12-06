import CoreGraphics

/// Whether a row under the pointer may take a list's selection: only when the pointer moved.
/// Rows that appear under a resting pointer (a list growing as you type) report the pointer
/// entering them, and taking the selection then moved it away from the first row while the
/// field still showed the first row's completion, so Return went somewhere else.
public struct HoverGate: Sendable, Equatable {
    private var last: CGPoint?

    public init() {}

    /// The list opened with the pointer here: resting here selects nothing.
    public mutating func reset(at point: CGPoint) { last = point }

    /// The pointer is over a row at `point` (screen coordinates); true when it moved there.
    public mutating func accept(_ point: CGPoint) -> Bool {
        defer { last = point }
        guard let last else { return true }
        return abs(point.x - last.x) >= 0.5 || abs(point.y - last.y) >= 0.5
    }
}
