import AppKit

/// How Chromium's DevTools window is dressed. CEF hands it over as a window of its own, 10 pt
/// square in a corner of the screen; Drift hangs it on the window whose page it inspects, over
/// that page's area (a pane of the browser window, a Little Window, a Peek).
@MainActor
enum DevToolsWindowChrome {
    /// Strips the window to its content, ready to be a child window over a page's area.
    /// Not resizable: the edge zone outside a resizable window would take drags meant for the
    /// frontend's splitter.
    static func dock(_ w: NSWindow) {
        w.styleMask.remove([.titled, .resizable])
        w.styleMask.insert(.fullSizeContentView)
        ChromiumWindowCorners.setSquare(true, for: w)
        ChromiumChildHover.setDocked(true, for: w)
        w.styleMask.remove([.closable, .miniaturizable])
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(type)?.isHidden = true }
        w.hasShadow = false
        w.isMovable = false
        w.isMovableByWindowBackground = false
        w.isOpaque = false
        w.backgroundColor = .clear
    }
}
