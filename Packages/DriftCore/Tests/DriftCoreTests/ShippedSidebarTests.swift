import DriftCore
import Foundation
import Testing

/// What closed sidebar issues shipped, where no test of the same type held it already. The
/// settings files are the made-up ones in Fixtures/Model/input.
struct ShippedSidebarTests {
    static func settings(_ name: String) throws -> AppSettings {
        try ModelFixtureTests.decoder.decode(AppSettings.self, from: ModelFixtureTests.data("input", name))
    }

    static func reloaded(_ settings: AppSettings) throws -> AppSettings {
        try ModelFixtureTests.decoder.decode(AppSettings.self, from: ModelFixtureTests.encoder.encode(settings))
    }

    /// The New Tab row leads Today, where Arc has it (#47): on a new Mac, and once for settings
    /// 0.1.15–0.1.23 saved with the row below Today. Moved back below after that, it stays there.
    @Test(.bug("https://github.com/prasadshirvandkar/drift-desktop/issues/47"))
    func newTabRowLeadsToday() throws {
        #expect(AppSettings().newTabButtonAtTop, "a first launch has the row above Today")
        let legacy = try Self.settings("settings-legacy.json")
        #expect(legacy.newTabButtonAtTop && legacy.newTabButtonDefaultMigrated,
                "settings saved before the move, with the row below Today, get it above once")
        let chosen = try Self.settings("settings.json")
        #expect(!chosen.newTabButtonAtTop, "settings saved since keep the row where the user put it")
        #expect(try !Self.reloaded(chosen).newTabButtonAtTop && Self.reloaded(legacy).newTabButtonAtTop,
                "and a save and a relaunch keep it there")
    }

    /// A page's "Open Link in New Tab" opens behind the page as in Arc for everyone (#276), those
    /// who had #183's "Open links in new tabs in the background" off (the default) included;
    /// "switches to the new tab" is off unless turned on, and survives a restart once on.
    @Test(.bug("https://github.com/prasadshirvandkar/drift-desktop/issues/276"))
    func linkTabsOpenBehindThePageUnlessAsked() throws {
        let decoder = ModelFixtureTests.decoder
        for json in ["{}", #"{"openLinksInBackground": false}"#, #"{"openLinksInBackground": true}"#] {
            #expect(try !decoder.decode(AppSettings.self, from: Data(json.utf8)).openLinksInForeground, "\(json)")
        }
        #expect(!AppSettings().openLinksInForeground)
        var on = AppSettings()
        on.openLinksInForeground = true
        #expect(try Self.reloaded(on).openLinksInForeground)
    }

    /// Drift has no Peek: it stays off, whatever a settings file saved before says.
    @Test func peekStaysOff() throws {
        for s in [AppSettings(), try ModelFixtureTests.decoder.decode(AppSettings.self, from: Data("{}".utf8)),
                  try Self.reloaded(Self.settings("settings.json"))] {
            #expect(!s.peekLinksToOtherSites && !s.peekOnShiftClick && !s.peekInEveryTab)
        }
    }
}
