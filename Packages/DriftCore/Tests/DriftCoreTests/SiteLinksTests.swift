import DriftCore
import Testing

/// Drift tags no link: what the app opens is the address it shows.
struct SiteLinksTests {
    @Test func linksStayAsTheyAre() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .whatsNew)
            == "https://github.com/prasadshirvandkar/drift-desktop")
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop/issues?q=1#top", from: .helpMenu)
            == "https://github.com/prasadshirvandkar/drift-desktop/issues?q=1#top")
    }

    @Test func keepsOtherParametersAndTheFragment() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .protectedMedia)
            == "https://github.com/prasadshirvandkar/drift-desktop")
    }

    @Test func replacesATagAlreadyThere() {
        #expect(SiteLinks.tagged("https://github.com/prasadshirvandkar/drift-desktop", from: .helpMenu)
            == "https://github.com/prasadshirvandkar/drift-desktop")
    }

    @Test(arguments: ["https://github.com/prasadshirvandkar/drift-desktop/issues", "https://github.com/prasadshirvandkar/drift-desktop",
                      "https://github.com/prasadshirvandkar/drift-desktop", "https://evilgithub.com/prasadshirvandkar/drift-desktop/", "not a url"])
    func leavesEverythingElseAlone(url: String) {
        #expect(SiteLinks.tagged(url, from: .helpMenu) == url)
    }
}
