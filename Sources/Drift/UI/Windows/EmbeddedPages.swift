import AppKit

/// Chromium's page views in Drift's cards: the engine's page is a WebContentsView in the card's
/// web area (Arc and Dia host pages the same way), so it moves, resizes and animates with its card.
enum EmbeddedPages {
    /// Lays page views out to fill `bounds` of their superview.
    static func place(_ views: [NSView], in bounds: NSRect) {
        for v in views where v.frame != bounds { v.frame = bounds }
    }

    static func webContentsView(in root: NSView) -> NSView? { find("WebContentsViewCocoa", in: root) }
    static func renderView(in root: NSView) -> NSView? { find("RenderWidgetHostViewCocoa", in: root) }

    private static func find(_ className: String, in root: NSView) -> NSView? {
        if NSStringFromClass(type(of: root)) == className { return root }
        for v in root.subviews { if let found = find(className, in: v) { return found } }
        return nil
    }
}
