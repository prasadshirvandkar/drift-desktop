import DriftCore
import Foundation
import Testing

/// Settings ▸ Tabs ▸ "Group new tabs" (TabAutoGroup): off by default; links opened from a page
/// group with it, named for what they're about, never for their website alone.
struct TabAutoGroupTests {
    /// "topic" and "site", the modes before, grouped by website: they read as Off now.
    @Test func earlierModesReadAsOff() throws {
        for raw in ["topic", "site", "off"] {
            let mode = try JSONDecoder().decode(TabAutoGroup.Mode.self, from: Data("\"\(raw)\"".utf8))
            #expect(mode == .off)
        }
        #expect(try JSONDecoder().decode(TabAutoGroup.Mode.self, from: Data("\"links\"".utf8)) == .links)
    }

    /// Until a model names a group: the topic its tabs share, else the first tab's title without
    /// its site, never the site's name.
    @Test func fallbackNames() {
        #expect(TabAutoGroup.fallbackName(titles: ["", ""], urls: ["https://www.amazon.com/a", "https://www.walmart.com/b"]) == "Shopping")
        #expect(TabAutoGroup.fallbackName(titles: ["Kerning – Wikipedia", "Tracking"],
                                          urls: ["https://en.wikipedia.org/wiki/Kerning", "https://example.com/t"]) == "Kerning")
        #expect(TabAutoGroup.fallbackName(titles: ["The Long History of Type | Example"], urls: ["https://example.com/"]) == "The Long History")
        #expect(TabAutoGroup.fallbackName(titles: [""], urls: ["https://example.com/"]) == "Related")
        // A page still loading shows its address as its title: that names a site, so it's skipped.
        #expect(TabAutoGroup.fallbackName(titles: ["127.0.0.1", "techcrunch.com"],
                                          urls: ["http://127.0.0.1/", "https://techcrunch.com/b"]) == "Dev")
    }

    /// Topics still come from the sites Drift knows, for the fallback name and Tidy without a model.
    @Test func topicsComeFromTheSite() {
        #expect(TabAutoGroup.topic(host: "www.theverge.com", url: "https://www.theverge.com/tech/123") == "Tech")
        #expect(TabAutoGroup.topic(host: "finance.yahoo.com", url: "https://finance.yahoo.com/quote/AAPL") == "Finance")
        #expect(TabAutoGroup.topic(host: "example.com", url: "https://example.com/cart") == "Shopping")
        #expect(TabAutoGroup.topic(host: "blog.example.com", url: "https://blog.example.com/post") == nil)
        #expect(TabAutoGroup.site(host: "news.bbc.co.uk") == "bbc.co.uk")
    }

    /// Tidy without a model groups by topic only: two pages of one unknown site stay loose.
    @Test func tidyWithoutAModelNeverGroupsBySite() {
        let urls = ["https://www.theverge.com/a", "https://www.etsy.com/1", "https://techcrunch.com/b",
                    "https://nytimes.com/c", "https://example.com/1", "https://example.com/2"]
        let proposals = TabAutoGroup.tidyProposals(urls: urls, existingGroups: ["news"])
        #expect(proposals == [.init(name: "Tech", tabs: [0, 2]), .init(name: "News", tabs: [3])])
        let plan = TidyTabs.plan(proposals, tabCount: urls.count, existingGroups: ["news"])
        #expect(plan.newGroups.map(\.name) == ["Tech"] && plan.joins == [0: [3]])
    }
}
