import Foundation

/// The moments Drift plays a trackpad haptic for, and what keeps them quiet. A Force Touch
/// trackpad plays them only with a finger on it; other trackpads and mice don't at all, and a
/// cue carries no direction. So they confirm a state change the hand caused and can feel now,
/// never anything routine (scrolling, hovering, typing, switching tabs) or anything that happens
/// on its own (a tab grouped as it opens), and never a refusal: macOS has no distinct "no", and a
/// tick there would read as success.
public enum HapticCue: String, CaseIterable, Sendable {
    /// A two-finger swipe back or forward committed (fingers up past Chromium's threshold).
    case historySwipe
    /// The sidebar's swipe between spaces crossed to another page.
    case pageDetent
    /// The sidebar's edge snapped to its standard width.
    case sidebarSnap
    /// The sidebar's edge crossed the threshold where it hides, or back.
    case sidebarCollapse
    /// A split's divider snapped to equal widths.
    case splitSnap
    /// A dragged tab moved over a different place to drop: a group, Pinned, Favorites, a folder,
    /// or onto a tab to make a split.
    case dropTarget
    /// A dragged tab landed.
    case drop
    /// Tidy finished and moved tabs into groups.
    case tidied

    /// What it feels like, in NSHapticFeedbackManager's terms: `alignment` for snapping into
    /// place, `levelChange` for a change of state, `generic` for anything else.
    public enum Pattern: Sendable { case alignment, levelChange, generic }

    public var pattern: Pattern {
        switch self {
        case .historySwipe, .pageDetent, .sidebarSnap, .splitSnap, .drop: return .alignment
        case .sidebarCollapse, .tidied: return .levelChange
        case .dropTarget: return .generic
        }
    }

    /// Whether it plays once the frame showing the change is on screen, rather than at once: the
    /// cues that confirm a result the screen is about to show.
    public var waitsForDraw: Bool { self == .drop || self == .tidied }

    /// The shortest time between two of the same cue. Detents may come quickly as a drag or
    /// swipe passes several; results not.
    public var minimumInterval: TimeInterval {
        switch self {
        case .pageDetent, .dropTarget: return 0.06
        case .sidebarSnap, .sidebarCollapse, .splitSnap: return 0.15
        case .historySwipe, .drop: return 0.3
        case .tidied: return 1
        }
    }

    /// Settings ▸ Tabs ▸ "Haptic feedback when reordering" also governs these.
    public var isReordering: Bool { self == .dropTarget || self == .drop }
}

/// Whether a cue may play now: haptics on (and reordering's on for a drag's cues), and not the same
/// cue again too soon (a gesture that reports one change twice ticks once).
public struct HapticGate: Sendable {
    private var last: [HapticCue: TimeInterval] = [:]

    public init() {}

    public mutating func allow(_ cue: HapticCue, at now: TimeInterval, enabled: Bool, reordering: Bool) -> Bool {
        guard enabled, !cue.isReordering || reordering else { return false }
        if let t = last[cue], now - t < cue.minimumInterval { return false }
        last[cue] = now
        return true
    }
}

/// A state a gesture enters and leaves (a divider snapped to equal widths, the sidebar dragged
/// past where it hides): one cue each time it changes, none while it holds.
public struct HapticEdge: Sendable, Equatable {
    public private(set) var on: Bool

    public init(_ on: Bool = false) { self.on = on }

    /// The state now; true when it changed and should play.
    public mutating func update(_ now: Bool) -> Bool {
        defer { on = now }
        return now != on
    }
}
