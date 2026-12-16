import Foundation

/// Overlays drawn over a space's theme (the grain).
public enum ThemeOverlay {
    /// Whether a grain layer at `opacity` (noise × the texture's strength) changes a pixel: under one 8-bit
    /// step it doesn't, and a window-sized blend layer still costs WindowServer a pass every frame (#1068).
    public static func isVisible(opacity: Double) -> Bool { opacity >= 1.0 / 255 }
}
