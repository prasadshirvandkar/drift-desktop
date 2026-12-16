import AppKit
import DriftCore

extension CALayer {
    /// Sets a hover/press fill with a short cross-fade instead of a hard switch. A view's backing
    /// layer has no implicit animations, so the fade is added explicitly; unchanged fills do nothing.
    func setFill(_ color: NSColor, animated: Bool = true) {
        let new = color.cgColor
        if let old = backgroundColor, old == new { return }
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let a = CABasicAnimation(keyPath: "backgroundColor")
            a.fromValue = presentation()?.backgroundColor ?? backgroundColor ?? NSColor.clear.cgColor
            a.toValue = new
            a.duration = Motion.quick
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            add(a, forKey: "fill")
        }
        backgroundColor = new
    }
}
