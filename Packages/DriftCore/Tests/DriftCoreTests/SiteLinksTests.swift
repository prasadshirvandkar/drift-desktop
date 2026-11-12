import DriftCore
import Testing

/// Visits from the app's buttons showed up as "Direct / None" on the site's analytics.
struct SiteLinksTests {
    @Test func tagsSiteLinksWithTheButton() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .whatsNew)
            == "https://github.com/prasadshirvandkar/drift-desktop")
        #expect(SiteLinks.tagged("https://www.github.com/prasadshirvandkar/drift-desktop/help", from: .helpMenu)
            == "https://www.github.com/prasadshirvandkar/drift-desktop/help?utm_source=drift-app&utm_campaign=help-menu")
    }

    @Test func keepsOtherParametersAndTheFragment() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .protectedMedia)
            == "https://github.com/prasadshirvandkar/drift-desktop")
    }

    @Test func replacesATagAlreadyThere() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .helpMenu)
            == "https://github.com/prasadshirvandkar/drift-desktop")
    }

    @Test(arguments: ["https://github.com/VictorKildahl/cra/issues", "https://github.com/prasadshirvandkar/drift-desktop",
                      "https://github.com/prasadshirvandkar/drift-desktop", "https://evilgithub.com/prasadshirvandkar/drift-desktop/", "not a url"])
    func leavesEverythingElseAlone(url: String) {
        #expect(SiteLinks.tagged(url, from: .helpMenu) == url)
    }
}
