import DriftCore
import Testing

/// Arc 1.172.1's ⌘T bar, measured live 9 Nov 2026 (offline Arc, sRGB window captures, Mac in Dark mode)
/// on a gold space (shadedDark #6F5600, midTone #E9B300, tintedLight #FCEDBC) and on Arc's default theme
/// (shadedDark #212AFB, shaded #3139FB, midTone #8489FB, tintedLight #ECEDFE). The panel under the
/// selected row reads ≈ 28 grey where it sits on the page.
struct CommandBarTonesTests {
    static func rgb(_ hex: Int) -> RGB { RGB(Double(hex >> 16 & 0xff) / 255, Double(hex >> 8 & 0xff) / 255, Double(hex & 0xff) / 255) }
    static let panel = RGB(28 / 255, 28 / 255, 28 / 255)
    static func gap(_ a: RGB, _ b: (Int, Int, Int)) -> Int {
        [abs(Int((a.r * 255).rounded()) - b.0), abs(Int((a.g * 255).rounded()) - b.1), abs(Int((a.b * 255).rounded()) - b.2)].max()!
    }
    static func onPanel(_ c: ArcThemeData.Color) -> RGB { panel.mixed(with: c.rgb, c.alpha) }

    static let gold = CommandBarTones(shadedDark: rgb(0x6F5600), shaded: rgb(0xE9B300), midTone: rgb(0xE9B300), tintedLight: rgb(0xFCEDBC), dark: true)
    static let arcDefault = CommandBarTones(shadedDark: rgb(0x212AFB), shaded: rgb(0x3139FB), midTone: rgb(0x8489FB), tintedLight: rgb(0xECEDFE), dark: true)

    @Test func theSelectedRowIsTheSpacesFocusColour() {
        #expect(Self.gap(Self.onPanel(Self.gold.selection), (121, 104, 33)) <= 8, "gold: \(Self.onPanel(Self.gold.selection))")
        #expect(Self.gap(Self.onPanel(Self.arcDefault.selection), (70, 77, 219)) <= 8, "default: \(Self.onPanel(Self.arcDefault.selection))")
        #expect(Self.gold.selection != Self.arcDefault.selection, "a themed space doesn't get the default theme's indigo")
    }

    @Test func theInfoBadgeIsTheSpacesBackgroundExtra() {
        #expect(Self.gap(Self.gold.badge, (17, 13, 0)) <= 1)
        #expect(Self.gap(Self.arcDefault.badge, (5, 6, 39)) <= 1)
    }

    static func theme(_ colors: [String], accent: String? = nil, appearance: String = "dark") -> SpaceTheme {
        var t = SpaceTheme(colors: colors, intensity: 0.8, noise: 0, appearance: appearance)
        t.accent = accent
        return t
    }

    @Test func theHighlightIsTheSpacesOwnColour() {
        let ember = CommandBarTones.highlight(for: Self.theme(["#2A1A14", "#A2481D"]))!
        let moss = CommandBarTones.highlight(for: Self.theme(["#0F2420", "#2F6F5E"]))!
        #expect(ember.r > ember.g && ember.r > ember.b, "ember stays orange-red: \(ember)")
        #expect(moss.g > moss.r, "moss stays green: \(moss)")
        #expect(ember != moss, "two themes, two highlights")
    }

    @Test func theAccentWinsWhenItIsColourful() {
        let h = CommandBarTones.highlight(for: Self.theme(["#2B2734", "#2B2734"], accent: "#8389FF"))!
        #expect(h.b > h.r && h.b > h.g, "the blue accent: \(h)")
    }

    @Test func whiteTextReadsOnEveryHighlight() {
        for colors in [["#F8D558", "#F2C46B"], ["#8389FF"], ["#010220"], ["#A2481D"], ["#FFFF00"], ["#00FFFF"]] {
            let h = CommandBarTones.highlight(for: Self.theme(colors))!
            #expect(CommandBarTones.contrastWithWhite(h) >= 4.5, "\(colors): \(h)")
            #expect(SpaceTheme.hsb(h.r, h.g, h.b).v >= 0.3, "\(colors) shows on a dark bar: \(h)")
        }
    }

    @Test func aNeutralSpaceKeepsTheFocusColour() {
        #expect(CommandBarTones.highlight(for: Self.theme(["#181818", "#262626"])) == nil)
        #expect(CommandBarTones.highlight(for: Self.theme(["#F4F4F4"], appearance: "light")) == nil)
        #expect(CommandBarTones(theme: Self.theme(["#181818"]), dark: true).highlight == nil)
    }
}
