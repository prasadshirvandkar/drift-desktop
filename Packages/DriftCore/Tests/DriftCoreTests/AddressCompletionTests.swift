import DriftCore
import Foundation
import Testing

/// The command bar's inline completion by site (AddressCompletion).
struct AddressCompletionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// One letter completes to the site used most that starts with it, once it's used enough.
    @Test func oneLetterCompletesAFrequentSite() {
        let scores = AddressCompletion.scores(history: [
            ("https://linear.app/team/issue/1", 3, now.addingTimeInterval(-3_600)),
            ("https://linear.app/team/issue/2", 2, now.addingTimeInterval(-7_200)),
            ("https://www.linkedin.com/feed/", 1, now.addingTimeInterval(-40 * 86_400)),
        ], openURLs: [], now: now)
        #expect(AddressCompletion.complete("l", scores: scores) == "linear.app")
        #expect(AddressCompletion.complete("lin", scores: scores) == "linear.app")
        // Two letters pick among the rest: a site visited once long ago still completes.
        #expect(AddressCompletion.complete("link", scores: scores) == "linkedin.com")
    }

    /// One letter and a site seen once: no guess.
    @Test func oneLetterNeedsASiteYouUse() {
        let scores = AddressCompletion.scores(history: [("https://example.com/", 1, now.addingTimeInterval(-40 * 86_400))],
                                              openURLs: [], now: now)
        #expect(AddressCompletion.complete("e", scores: scores) == nil)
        #expect(AddressCompletion.complete("ex", scores: scores) == "example.com")
    }

    /// An open tab counts: you're working there now.
    @Test func openTabsCount() {
        let scores = AddressCompletion.scores(history: [], openURLs: ["https://www.vercel.com/dashboard"], now: now)
        #expect(AddressCompletion.complete("v", scores: scores) == "vercel.com")
    }

    /// Spaces and paths are searches or addresses, not site prefixes; a whole site completes no further.
    @Test func onlySitePrefixes() {
        let scores = ["linear.app": 50.0]
        #expect(AddressCompletion.complete("linear app", scores: scores) == nil)
        #expect(AddressCompletion.complete("linear.app/x", scores: scores) == nil)
        #expect(AddressCompletion.complete("linear.app", scores: scores) == nil)
        #expect(AddressCompletion.site(of: "http://localhost:5050/games") == "localhost:5050")
    }
}
