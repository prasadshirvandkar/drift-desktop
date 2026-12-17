import AppKit

/// Arc 1.170's Site Control Center: the sliders button at the end of the toolbar and of the
/// sidebar's URL pill (SiteControlCenterView in ARC_SiteControlCenter). Geometry and colours
/// were read from Arc's accessibility tree and captures of the open popover (26 Oct 2026):
/// a 236 pt column, a row of four 48×32 action buttons, "Extensions" with a 4-column grid of
/// 48×32 tiles (pinned first, then by name, then "+"), "Settings" rows of 208×33 and a footer
/// with the connection state and a More menu. A tile's 14 pt badge pins it to the toolbar:
/// filled for pinned extensions, grey on hover for the others.
struct SiteControlCenterActions {
    /// Gets the Share button, to hang the share list from.
    var share: (NSView) -> Void = { _ in }
    var copyURL: () -> Void = {}
    var runExtension: (String) -> Void = { _ in }
    var addExtension: () -> Void = {}
    var manageExtensions: () -> Void = {}
    var clearCache: () -> Void = {}
    var clearCookies: () -> Void = {}
    var siteSettings: () -> Void = {}
    /// The lock: the page's certificate. nil without one (http, Chromium's pages).
    var showCertificate: (() -> Void)?
    /// A WebKit page's "Learn more" (docs/protected-media.md).
    var learnAboutProtectedMedia: () -> Void = {}
    /// The Safari's Engine switch: true plays the site in WebKit from now on, false in Chromium.
    var chooseSafariEngine: (Bool) -> Void = { _ in }
}

enum SiteControlCenterMetrics {
    static let width: CGFloat = 260
    static let inset: CGFloat = 12
    /// Four extension tiles fill a row.
    static let tile = CGSize(width: (width - 2 * inset - 3 * gap) / 4, height: 36)
    static let gap: CGFloat = 8
}

/// The popover's content: built in one pass from the store and the extension list, and built
/// again when either changes (pinning, a setting switch).
@MainActor
final class SiteControlCenterView: NSView {
    private typealias M = SiteControlCenterMetrics
    private let url: String
    /// The connection badge (ConnectionSecurity).
    private let secure: Bool
    private let colors: SiteControlCenterColors
    private let actions: SiteControlCenterActions
    private let store: SidebarStore
    /// The page's Chromium profile folder: only its extensions are offered.
    private let profile: String
    /// The page's tab, whose extension icons the tiles show.
    private let tab: UUID?
    /// A WebKit page's service ("Spotify"): the card that says why takes the extensions' place,
    /// and the ad blocker's switch goes (it is Chromium's).
    private let protectedMedia: String?
    /// The Safari's Engine switch's state, nil without the switch (a page that uses no DRM).
    private let safariEngine: Bool?
    private var extensions: ExtensionStore { .shared }
    /// The tiles by extension ID, whose icons follow the extensions' own changes in place.
    private var extensionTiles: [String: SiteExtensionTile] = [:]

    init(url: String, secure: Bool, dark: Bool, panel: NSColor? = nil, profile: String, tab: UUID?, protectedMedia: String? = nil,
         safariEngine: Bool? = nil, actions: SiteControlCenterActions, store: SidebarStore) {
        self.protectedMedia = protectedMedia
        self.safariEngine = safariEngine
        self.url = url
        self.secure = secure
        self.profile = profile
        self.tab = tab
        colors = SiteControlCenterColors(dark: dark, panel: panel)
        self.actions = actions
        self.store = store
        super.init(frame: NSRect(x: 0, y: 0, width: M.width, height: 100))
        wantsLayer = true
        // Clear: it sits on the popup's backdrop, the sidebar's (SiteControlCenterPopover).
        observe()
        // An extension changing its icon redraws only its tile, so the one under the pointer
        // keeps its hover. Ends with the view: then nothing observable is read.
        observeChanges(of: { [weak self] in self?.liveIcons() ?? [:] }) { [weak self] icons in
            for (id, icon) in icons { self?.extensionTiles[id]?.show(icon: icon) }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    var onResize: (NSSize) -> Void = { _ in }

    /// Arc: pinned extensions in toolbar order, then the rest by name.
    private var orderedExtensions: [ExtensionStore.Entry] {
        let entries = extensions.entries(inProfile: profile)
        let pinned = extensions.pinnedIDs(inProfile: profile).compactMap { id in entries.first { $0.extensionID == id } }
        let rest = entries.filter { !extensions.isPinned($0.extensionID, inProfile: profile) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return pinned + rest
    }

    private func observe() {
        withObservationTracking {
            _ = extensions.entries
            _ = extensions.pinned
            _ = store.settings
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        build()
    }

    /// The tiles' icons as the extensions set them now, badge included (chrome.action.setIcon,
    /// setBadgeText; Arc's tiles show both).
    private func liveIcons() -> [String: NSImage?] {
        Dictionary(uniqueKeysWithValues: orderedExtensions.map { ($0.extensionID, liveIcon($0)) })
    }

    private func liveIcon(_ e: ExtensionStore.Entry) -> NSImage? {
        extensions.badged(extensions.liveIcon(for: e, profile: profile, tab: tab), extensions.badge(for: e, profile: profile, tab: tab),
                          tint: colors.secondary)
    }

    private func build() {
        subviews.forEach { $0.removeFromSuperview() }
        let x = M.inset, w = M.width - 2 * M.inset
        var y: CGFloat = 9
        // The raised action buttons: Share and Copy URL, half the row each (Drift has no Capture).
        let share = actions.share
        let half = (w - M.gap) / 2
        for (i, (symbol, help, run)) in [("square.and.arrow.up", "Share", {}), ("link", "Copy Link", actions.copyURL)].enumerated() {
            let b = SiteActionButton(symbol: symbol, help: help, colors: colors, action: run)
            if i == 0 { b.onClick = { [weak b] in if let b { share(b) } } }
            b.frame = NSRect(x: x + CGFloat(i) * (half + M.gap), y: y, width: half, height: M.tile.height)
            addSubview(b)
        }
        y += M.tile.height + 16
        if let service = protectedMedia {
            // A WebKit page: no extensions run in it, so the card says why instead (Arc has none).
            let card = SiteProtectedMediaCard(service: service, width: w, colors: colors, learnMore: actions.learnAboutProtectedMedia)
            card.frame.origin = NSPoint(x: x, y: y)
            addSubview(card)
            y += card.frame.height + 15
        } else {
            // Extensions: a 4-column grid of tiles, then "+".
            let ext = SiteSectionView(title: "Extensions", hoverText: "Manage", colors: colors, onHeaderClick: actions.manageExtensions)
            extensionTiles = [:]
            var tiles: [NSView] = orderedExtensions.map { e in
                let tile = SiteExtensionTile(entry: e, pinned: extensions.isPinned(e.extensionID, inProfile: profile), colors: colors,
                                             run: { [actions] in actions.runExtension(e.extensionID) },
                                             togglePin: { [profile] in
                                                 ExtensionStore.shared.setPinned(e.extensionID, !ExtensionStore.shared.isPinned(e.extensionID, inProfile: profile), inProfile: profile)
                                             })
                tile.show(icon: liveIcon(e))
                extensionTiles[e.extensionID] = tile
                return tile
            }
            let add = SiteTile(colors: colors, help: "Add Extension", action: actions.addExtension)
            add.setGlyph(SidebarSymbols.image("plus", size: 14, weight: .medium), tint: colors.text)
            tiles.append(add)
            for (i, t) in tiles.enumerated() {
                t.frame = NSRect(x: CGFloat(i % 4) * (M.tile.width + M.gap), y: 24 + CGFloat(i / 4) * (M.tile.height + M.gap),
                                 width: M.tile.width, height: M.tile.height)
                ext.addSubview(t)
            }
            for case let t as SiteExtensionTile in tiles { ext.addSubview(t.badge) }
            let rows = (tiles.count + 3) / 4
            let extH = 24 + CGFloat(rows) * M.tile.height + CGFloat(rows - 1) * M.gap
            ext.frame = NSRect(x: x, y: y, width: w, height: extH)
            addSubview(ext)
            y += extH + 16
        }
        // Settings: three switch rows.
        let settings = SiteSectionView(title: "Settings", hoverText: nil, colors: colors, onHeaderClick: {})
        let developer = store.settings.isDeveloperMode(url: url)
        // Per site like Arc (#326); Settings ▸ Tabs keeps the default for the others.
        let autoPiP = store.settings.allowsAutoPictureInPicture(url: url)
        let store = store, url = url
        var rowsSpec: [(String, String, String, Bool, () -> Void)] = [
            ("hammer.fill", "Developer Mode", developer ? "On" : "Off", developer, { store.settings.toggleDeveloperMode(url: url) }),
            ("shield.fill", "Block Ads & Trackers", store.settings.blockAdsAndTrackers ? "On" : "Off",
             store.settings.blockAdsAndTrackers, { store.settings.blockAdsAndTrackers.toggle() }),
            ("pip.fill", "Picture in Picture", autoPiP ? "Allowed" : "Disabled",
             autoPiP, { store.settings.toggleAutoPictureInPicture(url: url) }),
        ]
        // The site's own appearance (SiteAppearance): a menu of its four choices.
        if let site = SiteAppearance.key(for: url) {
            let choice = store.settings.siteAppearances[site] ?? .automatic
            rowsSpec.append(("circle.lefthalf.filled", "Appearance", choice.title, choice != .automatic, {
                Self.showAppearanceMenu(site: site, current: choice, store: store)
            }))
        }
        // Chromium's blocker and its appearance don't reach a WebKit page: no rows that do nothing there.
        if protectedMedia != nil { rowsSpec.removeAll { $0.1 == "Block Ads & Trackers" || $0.1 == "Appearance" } }
        // A page that plays DRM, or one in WebKit: which engine plays this site (docs/protected-media.md).
        if let on = safariEngine {
            let choose = actions.chooseSafariEngine
            rowsSpec.append(("safari", "Safari’s Engine", on ? "On" : "Off", on, { choose(!on) }))
        }
        // One rounded card of rows, hairlines between them, as System Settings groups them.
        let rowH: CGFloat = 40
        let card = SiteFlippedView(frame: NSRect(x: 0, y: 24, width: w, height: CGFloat(rowsSpec.count) * rowH))
        card.wantsLayer = true
        card.layer?.backgroundColor = colors.tile.cgColor
        card.layer?.cornerRadius = 12
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        for (i, r) in rowsSpec.enumerated() {
            let row = SiteSettingRow(symbol: r.0, title: r.1, subtitle: r.2, active: r.3, colors: colors, action: r.4)
            row.frame = NSRect(x: 0, y: CGFloat(i) * rowH, width: w, height: rowH)
            card.addSubview(row)
            if i > 0 {
                let line = NSView(frame: NSRect(x: 44, y: CGFloat(i) * rowH, width: w - 44, height: 0.5))
                line.wantsLayer = true
                line.layer?.backgroundColor = colors.divider.cgColor
                card.addSubview(line)
            }
        }
        settings.addSubview(card)
        let setH = 24 + card.frame.height
        settings.frame = NSRect(x: x, y: y, width: w, height: setH)
        addSubview(settings)
        y += setH + 14
        // Footer: the connection state, the More menu.
        let secure = SiteSecurityPill(secure: secure, colors: colors, action: actions.showCertificate)
        secure.frame.origin = NSPoint(x: x, y: y)
        addSubview(secure)
        let more = SiteMoreButton(colors: colors, actions: actions)
        more.frame = NSRect(x: x + w - 30, y: y, width: 30, height: 30)
        addSubview(more)
        y += 30 + M.inset
        let size = NSSize(width: M.width, height: y)
        if frame.size != size {
            setFrameSize(size)
            onResize(size)
        }
    }
}

extension SiteControlCenterView {
    /// The Appearance row's menu, at the pointer: the site's choice ticked. Automatic forgets it.
    static func showAppearanceMenu(site: String, current: SiteAppearance, store: SidebarStore) {
        let menu = NSMenu()
        for choice in SiteAppearance.allCases {
            MenuItems.add(menu, choice.title, on: choice == current) {
                store.settings.siteAppearances[site] = choice == .automatic ? nil : choice
            }
            if choice == .automatic { menu.addItem(.separator()) }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// Arc's site control center palette (dark values sampled from Arc 1.170; light ones mirror them).
/// `dark` is the space's theme: the popup wears the sidebar's backdrop (SiteControlCenterPopover), and
/// these sit on it. `background` is the badges' ring, near the backdrop's own shade.
struct SiteControlCenterColors {
    let dark: Bool
    /// The space's colour at the popup's top, under its extensions: the pin badges' ring.
    var panel: NSColor? = nil
    var background: NSColor { panel ?? (dark ? NSColor(hex: "#272728") : NSColor(hex: "#F4F4F5")) }
    var tile: NSColor { dark ? .white.withAlphaComponent(0.07) : .black.withAlphaComponent(0.05) }
    var tileHover: NSColor { dark ? .white.withAlphaComponent(0.09) : .black.withAlphaComponent(0.08) }
    var text: NSColor { dark ? NSColor(hex: "#DCDCDC") : NSColor(hex: "#232325") }
    var header: NSColor { dark ? NSColor(hex: "#D4D4D5") : NSColor(hex: "#2A2A2C") }
    var secondary: NSColor { dark ? NSColor(hex: "#979798") : NSColor(hex: "#6E6E73") }
    var divider: NSColor { dark ? .white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.1) }
    // Translucent white on dark themes: the space's colour shows through, as on the sidebar's own rows.
    var footerFill: NSColor { dark ? .white.withAlphaComponent(0.08) : .black.withAlphaComponent(0.05) }
    var moreFill: NSColor { dark ? .white.withAlphaComponent(0.12) : .black.withAlphaComponent(0.08) }
    /// SwiftUI's .brightness(0.04) on hover; on a translucent white, a little more of it.
    func hovered(_ fill: NSColor) -> NSColor {
        let c = fill.usingColorSpace(.sRGB) ?? fill
        if dark { return c.withAlphaComponent(min(1, c.alphaComponent + 0.05)) }
        return NSColor(srgbRed: min(1, c.redComponent + 0.04), green: min(1, c.greenComponent + 0.04),
                       blue: min(1, c.blueComponent + 0.04), alpha: c.alphaComponent)
    }
    /// Pinned badge and active setting circles.
    /// Light themes invert Arc's dark-theme pair: a near-white badge vanishes on light tiles.
    var accent: NSColor { dark ? NSColor(hex: "#F0F1FE") : NSColor(hex: "#232325") }
    var inactive: NSColor { dark ? NSColor(hex: "#6A6A6F") : NSColor(hex: "#C7C7CC") }
    var pinHover: NSColor { dark ? NSColor(hex: "#7F7E85") : NSColor(hex: "#8E8E93") }
    var glyphOnAccent: NSColor { dark ? NSColor(hex: "#232325") : .white }
    var glyphOnInactive: NSColor { dark ? NSColor(hex: "#232325") : NSColor(hex: "#3A3A3C") }
    /// The pin glyph: cut out of the badge in the panel colour (dark), white on light themes.
    var pinGlyph: NSColor { dark ? background : .white }
    func actionFill(hovered: Bool) -> [NSColor] {
        dark ? [.white.withAlphaComponent(hovered ? 0.17 : 0.13), .white.withAlphaComponent(hovered ? 0.11 : 0.07)]
             : [NSColor(hex: hovered ? "#FFFFFF" : "#FDFDFD"), NSColor(hex: hovered ? "#F2F2F2" : "#EDEDED")]
    }
    var actionHighlight: NSColor { dark ? .white.withAlphaComponent(0.22) : .white }
    var actionOutline: NSColor { dark ? .black.withAlphaComponent(0.35) : .black.withAlphaComponent(0.14) }
}

/// A view that tracks the pointer and acts on release, the base of the popover's controls.
private class SiteHoverView: NSView {
    var hovered = false { didSet { if hovered != oldValue { refresh(); onHover() } } }
    var onClick: () -> Void = {}
    var onHover: () -> Void = {}

    override var isFlipped: Bool { true }

    func refresh() {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }

    /// VoiceOver's press is a click.
    override func accessibilityPerformPress() -> Bool {
        onClick()
        return true
    }
}

/// A titled section; hovering it shows `hoverText` at the header's right end (Arc: "Manage").
private final class SiteSectionView: SiteHoverView {
    private let manage: NSTextField?
    private let onHeaderClick: () -> Void

    init(title: String, hoverText: String?, colors: SiteControlCenterColors, onHeaderClick: @escaping () -> Void) {
        self.onHeaderClick = onHeaderClick
        manage = hoverText.map { t in
            let l = NSTextField.sidebarLabel(size: 12, weight: .medium)
            l.stringValue = t
            l.textColor = .controlAccentColor
            l.alignment = .right
            return l
        }
        super.init(frame: .zero)
        let label = NSTextField.sidebarLabel(size: 12, weight: .semibold)
        label.stringValue = title
        label.textColor = colors.secondary
        label.frame = NSRect(x: 4 - SidebarText.inset, y: 0, width: 200, height: 15)
        addSubview(label)
        if let manage {
            manage.isHidden = true
            addSubview(manage)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func refresh() { if let manage { PageChatAnimation.setShown(manage, hovered, duration: Motion.duration(Motion.quick)) } }

    override func layout() {
        super.layout()
        manage?.frame = NSRect(x: bounds.width - 84 + SidebarText.inset, y: 0, width: 80, height: 15)
    }

    override func mouseUp(with event: NSEvent) {
        guard let manage, !manage.isHidden, manage.alphaValue > 0, manage.frame.contains(convert(event.locationInWindow, from: nil)) else { return }
        onHeaderClick()
    }
}

private class SiteTile: SiteHoverView {
    let colors: SiteControlCenterColors
    private let glyph = NSImageView()

    init(colors: SiteControlCenterColors, help: String, action: @escaping () -> Void) {
        self.colors = colors
        super.init(frame: .zero)
        onClick = action
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        glyph.imageScaling = .scaleProportionallyDown
        addSubview(glyph)
        if !help.isEmpty { _ = ArcTooltipAnchorView.attach(to: self, help: help) }
        // A button to VoiceOver, like the popover's other controls.
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(help)
        glyph.setAccessibilityElement(false)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setGlyph(_ image: NSImage?, tint: NSColor?, size: CGFloat? = nil) {
        glyph.image = image
        glyph.contentTintColor = tint
        glyph.imageScaling = size == nil ? .scaleNone : .scaleProportionallyUpOrDown
        glyphSize = size
        needsLayout = true
    }

    private var glyphSize: CGFloat?

    override func refresh() { layer?.setFill(hovered ? colors.tileHover : colors.tile) }

    /// Tiles give under the pointer while held, like the sidebar's buttons.
    override func mouseDown(with event: NSEvent) { setPressed(true) }
    override func mouseUp(with event: NSEvent) {
        setPressed(false)
        super.mouseUp(with: event)
    }

    override func layout() {
        super.layout()
        if let s = glyphSize {
            glyph.frame = NSRect(x: (bounds.width - s) / 2, y: (bounds.height - s) / 2, width: s, height: s)
        } else {
            glyph.frame = bounds
        }
    }
}

/// An extension tile: click runs it, the badge pins or unpins it (Arc's
/// SiteControlCenterExtensionPinButton, "Pin" / "Unpin").
private final class SiteExtensionTile: SiteTile {
    private let pinned: Bool
    private var shownIcon: NSImage??
    /// The 14 pt pin badge hangs off the tile's bottom-right corner, 37 × 21 pt in. It sits
    /// next to the tile in the grid, above it, so nothing clips it (SwiftUI's .offset).
    let badge = SiteHoverView()
    private let pinGlyph = NSImageView()

    init(entry: ExtensionStore.Entry, pinned: Bool, colors: SiteControlCenterColors, run: @escaping () -> Void, togglePin: @escaping () -> Void) {
        self.pinned = pinned
        super.init(colors: colors, help: entry.name, action: run)
        show(icon: entry.icon)
        setAccessibilityLabel(entry.name)
        badge.onClick = togglePin
        badge.onHover = { [weak self] in self?.refresh() }
        pinGlyph.image = Self.badgeImage(fill: pinned ? colors.accent : colors.pinHover, ring: colors.background, glyph: colors.pinGlyph)
        pinGlyph.imageScaling = .scaleNone
        pinGlyph.frame = NSRect(x: 0, y: 0, width: 14, height: 14)
        badge.addSubview(pinGlyph)
        _ = ArcTooltipAnchorView.attach(to: badge, help: pinned ? "Unpin" : "Pin")
        badge.setAccessibilityElement(true)
        badge.setAccessibilityRole(.button)
        badge.setAccessibilityLabel(pinned ? "Unpin" : "Pin")
        pinGlyph.setAccessibilityElement(false)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The extension's icon as it is now, else the puzzle piece.
    func show(icon: NSImage?) {
        guard shownIcon.map({ $0 !== icon }) ?? true else { return }
        shownIcon = .some(icon)
        if let icon {
            setGlyph(icon, tint: nil, size: 18)
        } else {
            setGlyph(SidebarSymbols.image("puzzlepiece.extension.fill", size: 13), tint: colors.secondary)
        }
    }

    /// The badge as one image: the circle, a 1 pt ring in the panel colour inside its edge, and
    /// the pin turned 45° clockwise.
    private static func badgeImage(fill: NSColor, ring: NSColor, glyph: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
            fill.setFill()
            NSBezierPath(ovalIn: r).fill()
            ring.setStroke()
            let edge = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            edge.stroke()
            guard let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 8, weight: .bold).applying(.init(paletteColors: [glyph]))) else { return true }
            let t = NSAffineTransform()
            t.translateX(by: r.midX, yBy: r.midY)
            t.rotate(byDegrees: -45)
            t.concat()
            pin.draw(in: NSRect(x: -pin.size.width / 2, y: -pin.size.height / 2, width: pin.size.width, height: pin.size.height))
            return true
        }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        placeBadge()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeBadge()
    }

    /// Off the tile's bottom-right corner, half out.
    private func placeBadge() {
        badge.frame = NSRect(x: frame.maxX - 11, y: frame.maxY - 11, width: 14, height: 14)
    }

    override func refresh() {
        super.refresh()
        PageChatAnimation.setShown(badge, pinned || hovered || badge.hovered, duration: Motion.duration(Motion.quick))
    }
}

/// A flat, tinted button with its symbol and name, like Control Center's.
private final class SiteActionButton: SiteHoverView {
    private let colors: SiteControlCenterColors
    private let glyph = NSImageView()
    private let label = NSTextField.sidebarLabel(size: 12, weight: .medium)

    init(symbol: String, help: String, colors: SiteControlCenterColors, action: @escaping () -> Void) {
        self.colors = colors
        super.init(frame: .zero)
        onClick = action
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        glyph.image = SidebarSymbols.image(symbol, size: 13, weight: .medium)
        glyph.contentTintColor = colors.text
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        label.stringValue = help
        label.textColor = colors.text
        addSubview(label)
        // The label names it; the tooltip says what it acts on (the redesign had dropped it).
        _ = ArcTooltipAnchorView.attach(to: self, help: help == "Share" ? "Share this page" : "Copy this page’s link")
        setAccessibilityElement(true)
        setAccessibilityLabel(help)
        setAccessibilityRole(.button)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func refresh() { layer?.setFill(hovered ? colors.tileHover : colors.tile) }

    override func layout() {
        super.layout()
        let gw: CGFloat = 16, tw = ceil(label.attributedStringValue.size().width)
        let x = (bounds.width - gw - 6 - tw) / 2
        glyph.frame = NSRect(x: x, y: 0, width: gw, height: bounds.height)
        label.frame = NSRect(x: x + gw + 6 - SidebarText.inset, y: (bounds.height - 15) / 2, width: tw + 2 * SidebarText.inset, height: 15)
    }
}

/// Lays its subviews out from the top, as the popover does.
private final class SiteFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A row of the Settings card: a tinted rounded-square icon (the accent colour when on), the name,
/// and its state on the right.
private final class SiteSettingRow: SiteHoverView {
    private let colors: SiteControlCenterColors

    init(symbol: String, title: String, subtitle: String, active: Bool, colors: SiteControlCenterColors, action: @escaping () -> Void) {
        self.colors = colors
        super.init(frame: .zero)
        onClick = action
        wantsLayer = true
        let icon = NSView(frame: NSRect(x: 10, y: 7, width: 26, height: 26))
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 7
        icon.layer?.cornerCurve = .continuous
        icon.layer?.backgroundColor = (active ? NSColor.controlAccentColor : colors.tileHover).cgColor
        let glyph = NSImageView(frame: icon.bounds)
        glyph.image = SidebarSymbols.image(symbol, size: 12, weight: .semibold)
        glyph.contentTintColor = active ? .white : colors.text
        glyph.imageScaling = .scaleNone
        icon.addSubview(glyph)
        addSubview(icon)
        let s = NSTextField.sidebarLabel(size: 12)
        s.stringValue = subtitle
        s.textColor = colors.secondary
        s.alignment = .right
        let sw = ceil(s.attributedStringValue.size().width)
        s.frame = NSRect(x: 0, y: 12, width: 0, height: 16)
        s.identifier = NSUserInterfaceItemIdentifier("value")
        s.frame.size.width = sw + 2 * SidebarText.inset
        addSubview(s)
        let t = NSTextField.sidebarLabel(size: 13, weight: .medium)
        t.stringValue = title
        t.textColor = colors.text
        t.lineBreakMode = .byTruncatingTail
        t.frame = NSRect(x: 44 - SidebarText.inset, y: 11.5, width: 0, height: 17)
        t.identifier = NSUserInterfaceItemIdentifier("title")
        addSubview(t)
        setAccessibilityElement(true)
        setAccessibilityLabel("\(title), \(subtitle)")
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard let v = subviews.first(where: { $0.identifier?.rawValue == "value" }),
              let t = subviews.first(where: { $0.identifier?.rawValue == "title" }) else { return }
        v.frame.origin.x = bounds.width - 12 - v.frame.width + SidebarText.inset
        t.frame.size.width = v.frame.minX - 8 - t.frame.minX
    }

    override func refresh() { layer?.setFill(hovered ? colors.tile : .clear) }
}

/// A WebKit page's place for the extensions: which engine plays it, and what that means here
/// (docs/protected-media.md). Header like the other sections, a line of text, three facts with
/// their glyphs, then "Learn more".
private final class SiteProtectedMediaCard: NSView {
    init(service: String, width: CGFloat, colors: SiteControlCenterColors, learnMore: @escaping () -> Void) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        // Titled like the popover's other sections (Extensions, Settings).
        let header = NSTextField.sidebarLabel(size: 12, weight: .semibold)
        header.stringValue = "Protected Media"
        header.textColor = colors.secondary
        header.frame = NSRect(x: 4 - SidebarText.inset, y: 0, width: width + SidebarText.inset, height: 15)
        addSubview(header)
        var y: CGFloat = 25
        let body = NSTextField(wrappingLabelWithString: "\(service) plays with Safari’s engine, which has the DRM it needs. Here, that means:")
        body.font = .systemFont(ofSize: 12)
        body.textColor = colors.text
        body.isSelectable = false
        body.preferredMaxLayoutWidth = width
        let bodyH = ceil(body.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 400)).height ?? 34)
        body.frame = NSRect(x: 0, y: y, width: width, height: bodyH)
        addSubview(body)
        y += bodyH + 9
        for (symbol, text) in [("person.crop.circle", "You sign in here once"), ("puzzlepiece.extension", "Extensions don’t run here"),
                               ("hammer", "Web Inspector instead of DevTools")] {
            let glyph = NSImageView(frame: NSRect(x: 0, y: y, width: 18, height: 18))
            glyph.image = SidebarSymbols.image(symbol, size: 13, weight: .medium)
            glyph.contentTintColor = colors.secondary
            glyph.imageScaling = .scaleNone
            addSubview(glyph)
            // Wraps rather than truncates: the popover is narrow (236 pt) and the facts must read whole.
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = .systemFont(ofSize: 12)
            label.textColor = colors.text
            label.isSelectable = false
            let textW = width - 26
            let h = ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textW, height: 200)).height ?? 16)
            label.frame = NSRect(x: 26, y: y + 1, width: textW, height: h)
            addSubview(label)
            y += max(24, h + 8)
        }
        let link = SiteLinkLabel(text: "Learn more", colors: colors, action: learnMore)
        link.frame = NSRect(x: 0, y: y + 2, width: 90, height: 18)
        addSubview(link)
        y += 22
        setFrameSize(NSSize(width: width, height: y))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Protected Media. \(service) plays with Safari’s engine. You sign in here once, extensions don’t run here, Web Inspector instead of DevTools.")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
}

/// "Learn more": secondary text that turns the text colour under the pointer.
private final class SiteLinkLabel: SiteHoverView {
    private let label = NSTextField.sidebarLabel(size: 13, weight: .semibold)
    private let colors: SiteControlCenterColors

    init(text: String, colors: SiteControlCenterColors, action: @escaping () -> Void) {
        self.colors = colors
        super.init(frame: .zero)
        onClick = action
        label.stringValue = text
        label.textColor = colors.secondary
        addSubview(label)
        setAccessibilityLabel(text)
        setAccessibilityRole(.link)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: -SidebarText.inset, y: 0, width: bounds.width + 2 * SidebarText.inset, height: bounds.height)
    }

    override func refresh() { label.textColor = hovered ? colors.text : colors.secondary }
}

/// Pressed, it shows the page's certificate (Arc closes the control center and opens it).
private final class SiteSecurityPill: SiteHoverView {
    private let colors: SiteControlCenterColors
    private let clickable: Bool

    init(secure: Bool, colors: SiteControlCenterColors, action: (() -> Void)?) {
        self.colors = colors
        clickable = action != nil
        super.init(frame: .zero)
        if let action { onClick = action }
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = colors.footerFill.cgColor
        let lock = NSImageView()
        lock.image = SidebarSymbols.image(secure ? "lock.fill" : "lock.open.fill", size: 11, weight: .semibold)
        lock.contentTintColor = secure ? .systemGreen : .systemOrange
        lock.imageScaling = .scaleNone
        let label = NSTextField.sidebarLabel(size: 12, weight: .medium)
        label.stringValue = secure ? "Secure" : "Not Secure"
        label.textColor = colors.text
        let lw = lock.image?.size.width ?? 10
        let tw = ceil(label.attributedStringValue.size().width)
        setFrameSize(NSSize(width: 12 + lw + 6 + tw + 12, height: 30))
        lock.frame = NSRect(x: 12, y: 0, width: lw, height: 30)
        label.frame = NSRect(x: 12 + lw + 6 - SidebarText.inset, y: (30 - 15) / 2, width: tw + 2 * SidebarText.inset, height: 15)
        addSubview(lock)
        addSubview(label)
        _ = ArcTooltipAnchorView.attach(to: self, help: secure ? "Your connection to this site is secure" : "Your connection to this site is not secure")
        setAccessibilityElement(true)
        setAccessibilityLabel(secure ? "Secure" : "Not Secure")
        setAccessibilityRole(clickable ? .button : .staticText)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func refresh() {
        layer?.setFill(hovered && clickable ? colors.hovered(colors.footerFill) : colors.footerFill)
    }
}

/// Arc's footer "…": Clear Cache, Clear Cookies, Manage Extensions, Add Extension, All Site Settings.
private final class SiteMoreButton: SiteHoverView {
    private let colors: SiteControlCenterColors

    init(colors: SiteControlCenterColors, actions: SiteControlCenterActions) {
        self.colors = colors
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 15
        let glyph = NSImageView(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        glyph.image = SidebarSymbols.image("ellipsis", size: 12, weight: .semibold)
        glyph.contentTintColor = colors.text
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        _ = ArcTooltipAnchorView.attach(to: self, help: "More")
        setAccessibilityLabel("More")
        setAccessibilityRole(.button)
        onClick = {
            let menu = NSMenu()
            func add(_ title: String, _ action: @escaping () -> Void) { menu.addItem(BlockMenuItem(title: title, action: action)) }
            add("Clear Cache", actions.clearCache)
            add("Clear Cookies", actions.clearCookies)
            menu.addItem(.separator())
            add("Manage Extensions", actions.manageExtensions)
            add("Add Extension", actions.addExtension)
            menu.addItem(.separator())
            add("All Site Settings", actions.siteSettings)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func refresh() {
        layer?.setFill(hovered ? colors.hovered(colors.moreFill) : colors.moreFill)
    }
}

final class BlockMenuItem: NSMenuItem {
    private let block: () -> Void
    init(title: String, action: @escaping () -> Void) {
        block = action
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { block() }
}

/// Shows the Site Control Center under a toolbar or pill button: Drift's own popup window, not an
/// NSPopover. It wears the sidebar's backdrop and the space's colours (the + menu's, SidebarCreationMenu),
/// arrow included, and it shows on the click: an NSPopover took ~25-35 ms to show before its own
/// open animation, and it waited for the page's DRM answer (up to 0.3 s on a busy page) first.
@MainActor
final class SiteControlCenterPopover: NSObject {
    private static let arrowHeight: CGFloat = 8
    private static let cornerRadius: CGFloat = 16

    private var panel: SiteControlCenterWindow?
    private var container: SiteControlCenterContainer?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    /// The share list is up over it: only Drift closes it then.
    private var held = false
    /// When the mouse-down that closed it from outside happened (event time).
    private var closingClick: TimeInterval?
    /// The arrow's tip on screen: the popup hangs from it as its content grows or shrinks.
    private var tip = NSPoint.zero
    /// Builds the content again with the Safari's Engine switch the page's late answer asked for.
    private var rebuild: ((Bool?) -> SiteControlCenterView)?

    var isShown: Bool { panel != nil }

    /// The sliders button pressed while it is up, or by the click that just closed it: it closes
    /// (and stays closed) instead of opening again. Asked while the click is the current event.
    func closesInstead() -> Bool {
        // The outside-click monitor closes it on the mouse-down; the button fires on that click's
        // mouse-up. The same click on the sliders button closes it, as in Arc, however long the
        // press took (GitHub #42): the latest mouse-down is the closing one.
        let closedByThisClick = closingClick.map { t in
            NSApp.currentEvent?.type == .leftMouseUp
                && abs(ProcessInfo.processInfo.systemUptime - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) - t) < 0.05
        } ?? false
        closingClick = nil
        if isShown { close(); return true }
        return closedByThisClick
    }

    func show(relativeTo rect: NSRect, of view: NSView, url: String, secure: Bool, palette: SpacePalette, profile: String, tab: UUID?,
              protectedMedia: String? = nil, safariEngine: Bool? = nil, toggleChecked: Bool = false,
              store: SidebarStore, actions: SiteControlCenterActions) {
        if !toggleChecked, closesInstead() { return }
        close(animated: false)
        guard let parent = view.window else { return }
        var acts = actions
        // Every action ends it, as in Arc (pinning keeps it open, and the share list opens over it).
        func closing(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in self?.close(); f() } }
        acts.copyURL = closing(actions.copyURL)
        acts.runExtension = { [weak self] id in self?.close(); actions.runExtension(id) }
        acts.addExtension = closing(actions.addExtension)
        acts.manageExtensions = closing(actions.manageExtensions)
        acts.siteSettings = closing(actions.siteSettings)
        acts.clearCache = closing(actions.clearCache)
        acts.clearCookies = closing(actions.clearCookies)
        acts.showCertificate = actions.showCertificate.map(closing)
        acts.learnAboutProtectedMedia = closing(actions.learnAboutProtectedMedia)
        // The page opens again in the other engine: the content would be the old page's.
        acts.chooseSafariEngine = { [weak self] on in self?.close(); actions.chooseSafariEngine(on) }
        let make = { (engine: Bool?) in
            SiteControlCenterView(url: url, secure: secure, dark: palette.isDark, panel: palette.gradientColors.first.map { NSColor($0).withAlphaComponent(1) },
                                  profile: profile, tab: tab, protectedMedia: protectedMedia,
                                  safariEngine: engine, actions: acts, store: store)
        }
        rebuild = make
        let anchor = parent.convertToScreen(view.convert(rect, to: nil))
        tip = NSPoint(x: anchor.midX, y: anchor.minY)
        let backdrop = SidebarCreationMenuColors(sidebar: palette).backdrop?() ?? NSView()
        let box = SiteControlCenterContainer(backdrop: backdrop, arrowHeight: Self.arrowHeight, radius: Self.cornerRadius)
        container = box
        let w = SiteControlCenterWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = true
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        w.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        w.contentView = box
        w.onEscape = { [weak self] in self?.close() }
        panel = w
        setContent(make(safariEngine))
        parent.addChildWindow(w, ordered: .above)
        w.makeKeyAndOrderFront(nil)
        box.animate(opening: true)
        watchForClosing(parent: parent)
    }

    /// The page answered after the popup showed: its Safari's Engine switch, in place.
    func update(safariEngine: Bool?) {
        guard isShown, let rebuild else { return }
        setContent(rebuild(safariEngine))
    }

    private func setContent(_ content: SiteControlCenterView) {
        guard let panel, let container else { return }
        container.setContent(content)
        place(content.frame.size)
        content.onResize = { [weak self] size in self?.place(size) }
        _ = panel
    }

    /// Hangs the popup from the arrow's tip, its card `size` under the arrow, on screen.
    private func place(_ size: NSSize) {
        guard let panel, let container else { return }
        let h = size.height + Self.arrowHeight
        let screen = panel.parent?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .infinite
        let x = min(max(tip.x - size.width / 2, screen.minX + 4), screen.maxX - size.width - 4)
        panel.setFrame(NSRect(x: x, y: tip.y - h, width: size.width, height: h), display: true)
        container.arrowX = tip.x - x
    }

    func close() { close(animated: true) }

    private func close(animated: Bool) {
        guard let w = panel else { return }
        panel = nil
        rebuild = nil
        held = false
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        let parent = w.parent
        let finish = {
            parent?.removeChildWindow(w)
            w.orderOut(nil)
        }
        if animated, let box = w.contentView as? SiteControlCenterContainer {
            w.ignoresMouseEvents = true
            box.animate(opening: false) { finish() }
        } else {
            finish()
        }
        if NSApp.isActive, let parent, parent.isVisible { parent.makeKey() }
    }

    /// While the share list is up it only closes when Drift closes it: a click on the list is
    /// outside the popup.
    func holdOpen(_ hold: Bool) { held = hold }

    /// Closes on a click outside it, in Drift or in another app, and when Drift stops being the
    /// active app, as a transient popover does. A test copy behind other apps (DRIFT_TEST_BACKGROUND)
    /// would see those all the time: it closes only when Drift closes it.
    private func watchForClosing(parent: NSWindow) {
        guard !HitchMonitor.background else { return }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] e in
            guard let self, let panel = self.panel, !self.held, e.window !== panel else { return e }
            self.closingClick = e.timestamp
            self.close()
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { if self?.held == false { self?.close() } }
        }) { monitors.append(m) }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.held == false { self?.close(animated: false) } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: parent, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(animated: false) }
        })
    }
}

/// The popup's window: borderless, the keyboard's while it shows (Escape closes it).
private final class SiteControlCenterWindow: NSWindow {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape() } else { super.keyDown(with: event) }
    }
}

/// The sidebar's backdrop cut to the card and its arrow, with the content on it.
private final class SiteControlCenterContainer: NSView {
    private let backdrop: NSView
    private let arrowHeight: CGFloat
    private let radius: CGFloat
    private var content: NSView?
    var arrowX: CGFloat = 0 { didSet { if arrowX != oldValue { needsLayout = true } } }

    init(backdrop: NSView, arrowHeight: CGFloat, radius: CGFloat) {
        self.backdrop = backdrop
        self.arrowHeight = arrowHeight
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        backdrop.wantsLayer = true
        addSubview(backdrop)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setContent(_ view: NSView) {
        content?.removeFromSuperview()
        content = view
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        addSubview(view)
        needsLayout = true
    }

    /// The card with its arrow on top, in this view's coordinates (y up).
    private var shape: NSBezierPath {
        let card = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - arrowHeight))
        let path = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)
        let arrow = NSBezierPath()
        let x = min(max(arrowX, radius + arrowHeight + 2), bounds.width - radius - arrowHeight - 2)
        arrow.move(to: NSPoint(x: x - arrowHeight - 1, y: card.maxY - 1))
        arrow.line(to: NSPoint(x: x, y: bounds.height))
        arrow.line(to: NSPoint(x: x + arrowHeight + 1, y: card.maxY - 1))
        arrow.close()
        path.append(arrow)
        return path
    }

    override func layout() {
        super.layout()
        backdrop.frame = bounds
        for v in backdrop.subviews { v.frame = backdrop.bounds }
        content?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - arrowHeight))
        let path = shape
        let mask = CAShapeLayer()
        mask.frame = backdrop.bounds
        mask.path = path.cgPath
        backdrop.layer?.mask = mask
        // A behind-window blur is cut by its own mask image, not a layer mask.
        let image = NSImage(size: bounds.size, flipped: false) { _ in
            NSColor.black.setFill()
            path.fill()
            return true
        }
        for case let blur as NSVisualEffectView in backdrop.subviews { blur.maskImage = image }
    }

    /// The + menu's motion: from 95 % and transparent to whole in 0.1 s, around the arrow's tip;
    /// out in 0.07 s.
    func animate(opening: Bool, completion: (() -> Void)? = nil) {
        guard let layer else { completion?(); return }
        layoutSubtreeIfNeeded()
        let tipX = arrowX - bounds.width * layer.anchorPoint.x, tipY = bounds.height * (1 - layer.anchorPoint.y)
        var small = CATransform3DMakeTranslation(tipX, tipY, 0)
        small = CATransform3DScale(small, 0.95, 0.95, 1)
        small = CATransform3DTranslate(small, -tipX, -tipY, 0)
        let timing = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let scale = CABasicAnimation(keyPath: "transform")
        scale.fromValue = NSValue(caTransform3D: opening ? (reduce ? CATransform3DIdentity : small) : layer.presentation()?.transform ?? layer.transform)
        scale.toValue = NSValue(caTransform3D: opening || reduce ? CATransform3DIdentity : small)
        scale.duration = opening ? 0.1 : 0.07
        scale.timingFunction = timing
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opening ? 0 : (layer.presentation()?.opacity ?? 1)
        fade.toValue = opening ? 1 : 0
        fade.duration = opening ? 0.06 : 0.07
        fade.timingFunction = timing
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { completion?() }
        layer.transform = opening || reduce ? CATransform3DIdentity : small
        layer.opacity = opening ? 1 : 0
        layer.add(scale, forKey: "siteControlsTransform")
        layer.add(fade, forKey: "siteControlsOpacity")
        CATransaction.commit()
    }
}

/// The Site Control Center's share list (GitHub #90). macOS finds the share extensions the
/// first time a process asks, about 0.3 s on the main thread, so that happens once off it
/// soon after launch. The list keeps the system's own services, as Arc's shorter one does.
@MainActor
final class SharePicker: NSObject, @preconcurrency NSSharingServicePickerDelegate {
    static let shared = SharePicker()
    private static let kept: [NSSharingService.Name] = [
        .composeMessage, .composeEmail, .sendViaAirDrop, .init("com.apple.Notes.SharingExtension"),
        .init("com.apple.reminders.sharingextension"),
    ]
    private var picker: NSSharingServicePicker?
    private var done: (_ chose: Bool) -> Void = { _ in }

    nonisolated static func warmUp() {
        DispatchQueue.global(qos: .utility).async {
            // Deprecated, but the only call that finds them without showing a menu.
            _ = NSSharingService.sharingServices(forItems: [URL(string: "https://example.com")!])
        }
    }

    /// Arc's Share ▸ submenu on a sidebar tab: the same services, as menu items.
    static func addMenu(to menu: NSMenu, url: URL) {
        let sub = NSMenu()
        for name in kept {
            guard let service = NSSharingService(named: name), service.canPerform(withItems: [url]) else { continue }
            let item = MenuItems.add(sub, service.title, image: service.image) { service.perform(withItems: [url]) }
            item.image?.size = NSSize(width: 16, height: 16)
        }
        guard !sub.items.isEmpty else { return }
        let share = NSMenuItem(title: "Share", action: nil, keyEquivalent: "")
        share.submenu = sub
        menu.addItem(share)
    }

    /// `done` runs when the list goes, `chose` when a service was picked.
    func show(_ url: URL, relativeTo anchor: NSView, done: @escaping (_ chose: Bool) -> Void) {
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        self.picker = picker
        self.done = done
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any],
                              proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService] {
        // NSSharingService has no public name: match the titles of the named services.
        let titles = Set(Self.kept.compactMap { NSSharingService(named: $0)?.title })
        let kept = proposedServices.filter { titles.contains($0.title) }
        return kept.isEmpty ? proposedServices : kept
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        guard sharingServicePicker === picker else { return }
        picker = nil
        done(service != nil)
    }
}
