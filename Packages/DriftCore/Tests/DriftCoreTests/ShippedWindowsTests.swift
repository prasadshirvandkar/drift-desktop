import DriftCore
import Testing

/// Shipped issues about Peek, the Little Window, Picture in Picture, split view, windows and
/// Capture whose decisions have no test of their own type to sit beside. The rest of the area's
/// promises are marked where they live: PeekTriggerTests (#202), PeekLayoutTests (#204),
/// GlobalShortcutTests, ActionSearchScopeTests and HiddenFrameReleaseTests (#195),
/// PictureInPictureGestureTests (#134), ToolbarCompositionTests and ToolbarRoomTests (#178),
/// ConnectionSecurityTests (#90).
struct ShippedWindowsTests {
    /// Drift has no Little Window, so ⌥⌘N from any app stays off whatever a settings file says.
    @Test(arguments: ["settings.json", "settings-legacy.json", "settings-empty.json", "settings-bad-routes.json"])
    func noLittleWindowShortcutFromOtherApps(name: String) throws {
        #expect(!AppSettings().littleWindowShortcutEverywhere)
        #expect(try !ModelFixtureTests.loadSettings(name).loaded.littleWindowShortcutEverywhere)
    }

    /// The ring round the focused split pane is the space's shadedDark (#178). An Auto space's
    /// ring is the same in both halves: it comes from the light half's colour, whatever macOS
    /// shows and whatever colour the dark half has.
    @Test(.bug("https://github.com/prasadshirvandkar/drift-desktop/issues/178"), arguments: ["#F8D558", "#2861B3", "#F25E6B"])
    func anAutoSpaceRingsTheFocusedPaneInOneColour(hex: String) {
        let dark = SpaceTheme.Variant(colors: ["#2C273B", "#32263A"], intensity: 1, noise: 0, accent: "#010220")
        let auto = SpaceTheme(colors: [hex], intensity: 0.5, noise: 0, appearance: "auto", accent: hex, dark: dark)
        let oneHalf = SpaceTheme(colors: [hex], intensity: 0.5, noise: 0, appearance: "auto", accent: hex)
        #expect(auto.shadedDark == SpaceTheme.shadedDark(hex))
        #expect(auto.shadedDark == oneHalf.shadedDark)
        #expect(auto.resolved(systemDark: false).shadedDark == auto.shadedDark)
    }
}
