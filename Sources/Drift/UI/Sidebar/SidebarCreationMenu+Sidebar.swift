import AppKit

extension SidebarCreationMenuColors {
    /// The sidebar's look: its backdrop (the blurred desktop, the lift and the space's gradient, as the
    /// floating sidebar draws it), its text inks, its selected row's fill and its separators. The menu
    /// then looks like the sidebar it opens from, on a light space and a dark one.
    @MainActor
    init(sidebar palette: SpacePalette) {
        let c = SidebarColors(palette)
        self.init()
        title = c.textPrimary
        shortcut = c.textSecondary
        disabled = c.textTertiary
        hover = c.selectedFill
        separator = c.separator
        backdrop = {
            let host = NSView()
            let t = DriftTuning.shared
            let blur = NSVisualEffectView()
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.material = palette.isDark ? .underWindowBackground : t.material
            blur.appearance = NSAppearance(named: t.darkBlur ? .darkAqua : .aqua)
            blur.isHidden = !palette.vibrant
            let lift = NSView()
            lift.wantsLayer = true
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            lift.layer?.backgroundColor = NSColor(white: 1, alpha: SidebarBackdrop.floatingLift(dark: palette.isDark, reduceTransparency: reduce,
                                                                                               lift: t.liftActive)).cgColor
            lift.isHidden = !palette.vibrant
            for v in [blur, lift, PaletteBackgroundView(palette: palette)] {
                v.autoresizingMask = [.width, .height]
                host.addSubview(v)
            }
            return host
        }
    }
}
