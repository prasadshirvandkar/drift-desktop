import AppKit

/// A borderless button that runs a closure: SwiftUI's `Button { } label: { Image(…) }` with
/// `.buttonStyle(.plain)`, or a small push button with a title.
final class ClosureButton: NSButton {
    var onPress: () -> Void
    /// A plain glyph's ink; nil for a push button, which AppKit dims itself.
    private var tint: NSColor?

    /// A tinted glyph stays at full ink when disabled: it dims to 35 % instead.
    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue, let tint else { return }
            setTint(isEnabled ? tint : tint.withAlphaComponent(tint.alphaComponent * 0.35))
        }
    }

    /// A plain glyph: no bezel, no hover, the symbol in `tint`.
    init(symbol: String, size: CGFloat, weight: NSFont.Weight = .regular, tint: NSColor = .labelColor, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        image = SidebarSymbols.image(symbol, size: size, weight: weight)
        self.tint = tint
        contentTintColor = tint
        setButtonType(.momentaryChange)
        target = self
        action = #selector(fire)
        sizeToFit()
    }

    /// A push button with a title.
    init(title: String, controlSize: NSControl.ControlSize = .regular, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .push
        self.controlSize = controlSize
        font = .systemFont(ofSize: NSFont.systemFontSize(for: controlSize))
        target = self
        action = #selector(fire)
        sizeToFit()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func fire() { onPress() }

    /// A plain glyph gives under the pointer while held (the push button has its own bezel).
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        if !isBordered { setPressed(flag) }
    }
}

/// SwiftUI's `.background(.regularMaterial, in: RoundedRectangle(cornerRadius:))` with the
/// hairline `.strokeBorder(Color.primary.opacity(0.1))` most of Drift's floating bits wear.
final class MaterialCardView: NSVisualEffectView {
    init(radius: CGFloat, material: NSVisualEffectView.Material = .popover, border: Bool = true) {
        super.init(frame: .zero)
        self.material = material
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = border ? 1 : 0
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        super.updateLayer()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
        }
    }
}

extension NSView {
    /// DevTools (and a page) are Chromium child windows of the main window. After a click in one,
    /// AppKit treated the next click on the main window as the one that activates it, and a toolbar
    /// button needed a second click (GitHub #42), even once AppKit itself already had the main window
    /// key. Chrome draws all of it in one window, so buttons take that click while focus is in this
    /// window or its children; a click into an inactive Drift still only activates it, and one that
    /// takes focus from an extension's popup only closes the popup (GitHub #87). See FirstClick.
    var takesClickFromChildWindow: Bool {
        guard let window, let key = NSApp.keyWindow else { return false }
        return FirstClick.takes(appActive: NSApp.isActive, focusInWindow: key === window || key.parent === window,
                                closedPopup: ExtensionPopupWindow.closed(by: NSApp.currentEvent))
    }

    /// The part of the view that can be on screen: its visible rect cut to every view it sits in.
    /// Since macOS 14 a view doesn't clip what it holds unless it says so (`clipsToBounds`), and
    /// AppKit's `visibleRect`, which a tracking area `.inVisibleRect` covers, isn't cut by such a
    /// view. The sidebar's spaces sit side by side on a strip, so the next space's list and tiles lay
    /// under the page with tracking areas there, and a pointer resting on the page hovered one of
    /// its tabs and showed the tab's name (#527).
    var shownRect: NSRect {
        var r = visibleRect
        var next = superview
        while let s = next, !r.isEmpty {
            r = r.intersection(convert(s.bounds, from: s))
            next = s.superview
        }
        return r
    }

    /// Whether a pointer event's spot is on the shown part of the view (`shownRect`).
    func shows(_ event: NSEvent) -> Bool {
        event.window === window && shownRect.contains(convert(event.locationInWindow, from: nil))
    }
}

extension NSButton {
    /// Changes a tinted button's ink with a Motion.quick cross-fade (none off screen or under
    /// Reduce Motion): a disabled glyph or chip dims rather than snapping.
    func setTint(_ color: NSColor) {
        guard contentTintColor != color else { return }
        let d = window == nil ? 0 : Motion.duration(Motion.quick)
        if d > 0, let layer {
            let t = CATransition()
            t.type = .fade
            t.duration = d
            t.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(t, forKey: "tint")
        }
        contentTintColor = color
    }
}

extension NSImageView {
    /// Changes a template glyph's ink with a Motion.quick cross-fade (none off screen or under
    /// Reduce Motion), like `NSButton.setTint`.
    func setTint(_ color: NSColor) {
        guard contentTintColor != color else { return }
        let d = window == nil ? 0 : Motion.duration(Motion.quick)
        if d > 0, let layer {
            let t = CATransition()
            t.type = .fade
            t.duration = d
            t.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(t, forKey: "tint")
        }
        contentTintColor = color
    }
}
