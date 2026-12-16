import Foundation

/// Drift's shared animation timings, so things move the same way everywhere. Arc's originals
/// (50–100 ms) read as snaps; these are long enough to follow and short enough not to wait on.
public enum Motion {
    /// Hover, press and small state changes.
    public static let quick: TimeInterval = 0.12
    /// Fades in and out: tooltips, toasts, rows appearing.
    public static let fade: TimeInterval = 0.16
    /// Panels and pages that move: the Library, popovers, the sidebar (SidebarMotion.duration).
    public static let standard: TimeInterval = SidebarMotion.duration
    /// Large surfaces crossing the window.
    public static let gentle: TimeInterval = 0.28
}
