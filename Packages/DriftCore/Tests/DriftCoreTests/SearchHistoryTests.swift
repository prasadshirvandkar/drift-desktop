import DriftCore
import Foundation
import Testing

/// Past searches in the command bar, and which engine suggestions still fit (SearchHistory).
struct SearchHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func queriesComeFromResultsPages() {
        #expect(SearchHistory.query(from: "https://www.google.com/search?q=lenny%27s+product+pass&ie=UTF-8") == "lenny's product pass")
        #expect(SearchHistory.query(from: "https://duckduckgo.com/?q=swift+concurrency") == "swift concurrency")
        #expect(SearchHistory.query(from: "https://www.youtube.com/results?search_query=lofi") == "lofi")
        #expect(SearchHistory.query(from: "https://www.google.com/maps?q=sf") == nil)
        #expect(SearchHistory.query(from: "https://example.com/search?q=x") == nil)
    }

    /// One search typed twice two ways is one, scored by both; the best leads.
    @Test func searchesAddUpAndRank() {
        let s = SearchHistory.searches(history: [
            ("https://www.google.com/search?q=lenny%27s+product+pass", 2, now.addingTimeInterval(-600)),
            ("https://www.google.com/search?q=Lennys+product+pass", 1, now.addingTimeInterval(-60)),
            ("https://www.google.com/search?q=lenny%27s+protein+cookies", 1, now.addingTimeInterval(-20 * 86_400)),
        ], now: now)
        #expect(s.count == 2)
        #expect(s.first?.text == "Lennys product pass" && s.first?.score == 12)
        #expect(SearchHistory.matches("lenny", in: s) == ["Lennys product pass", "lenny's protein cookies"])
        #expect(SearchHistory.matches("lennys product pass", in: s).isEmpty)
    }

    /// Inline, a past search completes letter for letter from two letters.
    @Test func completesAPastSearch() {
        let s = [(text: "lenny's product pass", score: 12.0)]
        #expect(SearchHistory.complete("lenny's prod", in: s) == "lenny's product pass")
        #expect(SearchHistory.complete("LENNY'S", in: s) == "lenny's product pass")
        #expect(SearchHistory.complete("l", in: s) == nil)
        #expect(SearchHistory.complete("lennys", in: s) == nil)
    }

    /// An answer for an earlier query no longer fits; a correction of the same words does.
    @Test func staleSuggestionsDontFit() {
        #expect(!SearchHistory.fits("lenny's protein cookies", typed: "lenny's product pass"))
        #expect(SearchHistory.fits("lenny's product pass review", typed: "lennys product pass"))
        #expect(SearchHistory.fits("product pass lenny", typed: "lenny pro"))
        #expect(!SearchHistory.fits("lenny's product", typed: "lenny's product pass"))
    }
}
