import Foundation

/// The space's colours in Arc's command bar (`CommandBar.SuggestionsView` takes its row theme from the
/// window's palette). Measured live on Arc 1.172.1 (9 Nov 2026, offline Arc, sRGB, Mac in Dark mode): the
/// bar uses the semantic palette of its own appearance, dark over a light space too. The selected row is
/// the palette's `focus` colour: (121,104,33) on a gold space, (70,77,219) on Arc's default theme, which
/// both fit `focus` at 0.86 over the panel where it sits on the page (≈ 28 grey) within 8/255.
/// The info badge right of the empty field is filled with `backgroundExtra` ((17,13,0), (5,6,39)).
public struct CommandBarTones: Equatable, Sendable {
    public var selection: ArcThemeData.Color
    public var badge: RGB

    public static let selectionAlpha = 0.86

    public init(selection: ArcThemeData.Color, badge: RGB, highlight: RGB? = nil) {
        (self.selection, self.badge, self.highlight) = (selection, badge, highlight)
    }

    public init(shadedDark: RGB, shaded: RGB, midTone: RGB, tintedLight: RGB, dark: Bool) {
        let slots = Dictionary(ArcThemeData.palette(shadedDark: shadedDark, shaded: shaded, midTone: midTone,
                                                    tintedLight: tintedLight, dark: dark),
                               uniquingKeysWith: { a, _ in a })
        self.init(selection: ArcThemeData.Color(slots["focus"]?.rgb ?? shadedDark, Self.selectionAlpha),
                  badge: slots["backgroundExtra"]?.rgb ?? (dark ? .black : .white))
    }

    public init(theme: SpaceTheme, dark: Bool) {
        self.init(shadedDark: theme.shadedDark, shaded: theme.shaded, midTone: theme.midTone, tintedLight: theme.tintedLight, dark: dark)
        highlight = Self.highlight(for: theme)
    }

    /// Drift's selected row: the space's own colour (its accent, else its most colourful one), where
    /// Arc's `focus` (a pale tint of the theme, darkened) read as one grey-blue on every space. Dark
    /// enough for the row's white text at 4.5:1 and light enough to show on a dark bar. nil for a
    /// neutral space (greys, black, near-white), which keeps `selection`.
    public var highlight: RGB?

    static let minimumSaturation = 0.2
    static let minimumBrightness = 0.45

    public static func highlight(for theme: SpaceTheme) -> RGB? {
        let candidates = ([theme.accent].compactMap { $0 } + theme.colors).compactMap(HexColor.components).map { RGB($0.0, $0.1, $0.2) }
        let colourful = candidates.map { (rgb: $0, hsb: SpaceTheme.hsb($0.r, $0.g, $0.b)) }.filter { $0.hsb.s >= minimumSaturation }
        // The accent when it's colourful; otherwise the most colourful of the theme's colours.
        guard let pick = theme.accent != nil && colourful.first?.rgb == candidates.first
                ? colourful.first : colourful.max(by: { $0.hsb.s * $0.hsb.v < $1.hsb.s * $1.hsb.v }) else { return nil }
        var (h, sat, v) = pick.hsb
        v = max(v, minimumBrightness)
        var c = RGB(SpaceTheme.rgb(h: h, s: sat, v: v).0, SpaceTheme.rgb(h: h, s: sat, v: v).1, SpaceTheme.rgb(h: h, s: sat, v: v).2)
        // Darker until white text reads at 4.5:1 (WCAG AA).
        while contrastWithWhite(c) < 4.5, v > 0.05 {
            v -= 0.02
            sat = min(1, sat * 1.01)
            let t = SpaceTheme.rgb(h: h, s: sat, v: v)
            c = RGB(t.0, t.1, t.2)
        }
        return c
    }

    public static func contrastWithWhite(_ c: RGB) -> Double {
        func lin(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
        return 1.05 / (l + 0.05)
    }
}
