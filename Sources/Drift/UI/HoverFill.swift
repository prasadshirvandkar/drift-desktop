import AppKit
import SwiftUI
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

extension CALayer {
    /// Sets a border colour with the same Motion.quick cross-fade as `setFill`; a hairline that
    /// comes and goes keeps its width and fades its colour to and from clear.
    func setStroke(_ color: NSColor, animated: Bool = true) {
        let new = color.cgColor
        if let old = borderColor, old == new { return }
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let a = CABasicAnimation(keyPath: "borderColor")
            a.fromValue = presentation()?.borderColor ?? borderColor ?? NSColor.clear.cgColor
            a.toValue = new
            a.duration = Motion.quick
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            add(a, forKey: "stroke")
        }
        borderColor = new
    }
}

extension NSView {
    /// Pressed feedback: shrinks to 97% about the centre while held and springs back on release.
    /// Under Reduce Motion it dims instead of moving.
    func setPressed(_ pressed: Bool) {
        wantsLayer = true
        guard let layer else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            alphaValue = pressed ? 0.7 : 1
            return
        }
        let b = layer.bounds
        let dx = (0.5 - layer.anchorPoint.x) * b.width, dy = (0.5 - layer.anchorPoint.y) * b.height
        let to = pressed
            ? CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), 0.97, 0.97, 1), -dx, -dy, 0)
            : CATransform3DIdentity
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = layer.presentation()?.transform ?? layer.transform
        a.toValue = to
        a.duration = pressed ? Motion.quick : Motion.fade
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = to
        CATransaction.commit()
        layer.add(a, forKey: "pressed")
    }
}

extension NSView {
    /// An empty state: fades in when it appears, goes at once when content arrives (so it never
    /// overlaps the rows that replace it).
    func setEmptyStateShown(_ shown: Bool) {
        if shown {
            PageChatAnimation.setShown(self, true, duration: Motion.duration(Motion.fade))
        } else {
            isHidden = true
            alphaValue = 1
        }
    }
}

extension NSView {
    /// Grows from `from` to full size about the centre as it appears (nothing under Reduce Motion).
    func popIn(from scale: CGFloat = 0.96, duration: TimeInterval = Motion.fade) {
        guard !Motion.reduced else { return }
        wantsLayer = true
        guard let layer else { return }
        let b = layer.bounds
        let dx = (0.5 - layer.anchorPoint.x) * b.width, dy = (0.5 - layer.anchorPoint.y) * b.height
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), scale, scale, 1), -dx, -dy, 0)
        a.toValue = CATransform3DIdentity
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(a, forKey: "popIn")
    }
}

extension NSTextField {
    /// Changes a label's text colour with a Motion.quick cross-fade (none off screen or under
    /// Reduce Motion), so a hover's ink eases like its fill.
    func setInk(_ color: NSColor) {
        guard textColor != color else { return }
        let d = window == nil ? 0 : Motion.duration(Motion.quick)
        if d > 0, let layer {
            let t = CATransition()
            t.type = .fade
            t.duration = d
            t.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(t, forKey: "ink")
        }
        textColor = color
    }
}

/// A SwiftUI hover's fill and ink ease over Motion.quick, as the AppKit `setFill` does (none
/// under Reduce Motion).
private struct HoverEase: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let hover: Bool
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .easeOut(duration: Motion.quick), value: hover)
    }
}

extension View {
    func hoverEase(_ hover: Bool) -> some View { modifier(HoverEase(hover: hover)) }
}

extension NSView {
    /// Cross-fades whatever the view shows next (text, image) over `duration`: none off screen or
    /// under Reduce Motion. Call it just before a state change, not on every tick.
    func crossFade(_ key: String = "crossFade", duration: TimeInterval = Motion.fade) {
        let d = window == nil ? 0 : Motion.duration(duration)
        guard d > 0, let layer else { return }
        let t = CATransition()
        t.type = .fade
        t.duration = d
        t.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(t, forKey: key)
    }
}
