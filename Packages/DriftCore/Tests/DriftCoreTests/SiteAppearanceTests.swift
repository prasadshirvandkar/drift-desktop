import DriftCore
import Foundation
import Testing

/// A site's own appearance over View ▸ Appearance, and Force Dark Websites.
struct SiteAppearanceTests {
    typealias A = SiteAppearance

    @Test func aSitesChoiceWins() {
        for websites in WebsiteAppearance.allCases {
            for force in [false, true] {
                #expect(A.look(choice: .light, websites: websites, forceDark: force, systemDark: true) == .init(scheme: "light", autoDark: false))
                #expect(A.look(choice: .dark, websites: websites, forceDark: force, systemDark: false) == .init(scheme: "dark", autoDark: false))
                #expect(A.look(choice: .forceDark, websites: websites, forceDark: force, systemDark: false) == .init(scheme: "dark", autoDark: true))
            }
        }
    }

    @Test func withoutAChoiceThePageFollowsViewAppearance() {
        // No emulation at all unless Force Dark Websites darkens it.
        #expect(A.look(choice: nil, websites: .dark, forceDark: false, systemDark: false) == .native)
        #expect(A.look(choice: .automatic, websites: .light, forceDark: false, systemDark: true) == .native)
    }

    @Test func forceDarkWebsitesOnlyWhileWebsitesAreDark() {
        #expect(A.look(choice: nil, websites: .dark, forceDark: true, systemDark: false).autoDark)
        #expect(A.look(choice: nil, websites: .automatic, forceDark: true, systemDark: true).autoDark)
        #expect(!A.look(choice: nil, websites: .automatic, forceDark: true, systemDark: false).autoDark)
        #expect(!A.look(choice: nil, websites: .light, forceDark: true, systemDark: true).autoDark)
        #expect(A.look(choice: nil, websites: .dark, forceDark: true, systemDark: false).scheme == "", "the colour scheme stays Chromium's")
    }

    @Test func aSiteIsItsRegistrableDomain() {
        #expect(A.key(for: "https://mail.example.com/inbox") == A.key(for: "https://example.com/"))
        #expect(A.key(for: "not a url") == nil)
    }

    @Test func settingsKeepTheChoices() throws {
        var s = AppSettings()
        #expect(!s.forceDarkWebsites && s.siteAppearances.isEmpty)
        s.forceDarkWebsites = true
        s.siteAppearances["example.com"] = .forceDark
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back.forceDarkWebsites && back.siteAppearances == ["example.com": .forceDark])
        // Older settings files have neither.
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"httpsOnly": true}"#.utf8))
        #expect(!old.forceDarkWebsites && old.siteAppearances.isEmpty)
    }
}
