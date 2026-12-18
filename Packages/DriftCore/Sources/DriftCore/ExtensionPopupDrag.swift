import CoreGraphics

/// Whether a move of the extension popup's frame is the user dragging its title bar.
///
/// AppKit can drag a title bar in the window server, so the event the app last saw isn't always
/// the drag's. Without this the frame read the drag as a move of its own and put the popup back
/// under its button on every step, so it flickered between there and the pointer.
public enum ExtensionPopupDrag {
    /// `frame` and `mouse` are in screen points (y up); `mouseDown` is the left button held.
    public static func isUserDrag(mouseDown: Bool, mouse: CGPoint, frame: CGRect, titleBarHeight: CGFloat) -> Bool {
        guard mouseDown else { return false }
        // A little slack: the pointer can lead the frame by a step during a fast drag.
        let bar = CGRect(x: frame.minX, y: frame.maxY - titleBarHeight, width: frame.width, height: titleBarHeight)
        return bar.insetBy(dx: -24, dy: -24).contains(mouse)
    }
}
