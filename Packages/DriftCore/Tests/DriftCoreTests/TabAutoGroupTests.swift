import DriftCore
import Foundation
import Testing

/// New tabs join a Today group by topic or by site (TabAutoGroup).
struct TabAutoGroupTests {
    @Test func topicsComeFromTheSite() {
        #expect(TabAutoGroup.groupName(for: "https://www.theverge.com/tech/123", mode: .topic) == "Tech")
        #expect(TabAutoGroup.groupName(for: "https://www.amazon.com/dp/B0", mode: .topic) == "Shopping")
        #expect(TabAutoGroup.groupName(for: "https://finance.yahoo.com/quote/AAPL", mode: .topic) == "Finance")
        #expect(TabAutoGroup.groupName(for: "https://github.com/apple/swift", mode: .topic) == "Dev")
        #expect(TabAutoGroup.groupName(for: "https://m.youtube.com/watch?v=1", mode: .topic) == "Video")
        #expect(TabAutoGroup.groupName(for: "https://news.bbc.co.uk/world", mode: .topic) == "News")
    }

    @Test func anUnknownSiteFallsBackToItsSiteOrItsAddressWords() {
        #expect(TabAutoGroup.groupName(for: "https://blog.example.com/post", mode: .topic) == "Example")
        #expect(TabAutoGroup.groupName(for: "https://example.com/cart", mode: .topic) == "Shopping")
    }

    @Test func siteModeGroupsBySiteWithItsUsualName() {
        #expect(TabAutoGroup.groupName(for: "https://www.theverge.com/a", mode: .site) == "The Verge")
        #expect(TabAutoGroup.groupName(for: "https://shop.example.co.uk/a", mode: .site) == "Example")
        #expect(TabAutoGroup.site(host: "news.bbc.co.uk") == "bbc.co.uk")
    }

    @Test func drift_sOwnPagesAndOtherSchemesJoinNothing() {
        #expect(TabAutoGroup.groupName(for: "https://notes.drift/", mode: .topic) == nil)
        #expect(TabAutoGroup.groupName(for: "chrome://settings", mode: .topic) == nil)
        #expect(TabAutoGroup.groupName(for: "", mode: .topic) == nil)
        #expect(TabAutoGroup.groupName(for: "https://www.theverge.com", mode: .off) == nil)
    }

    @Test func aTabJoinsTheGroupNamedForIt() {
        let group = UUID(), tab = TabAutoGroup.Tab(id: UUID(), url: "https://techcrunch.com/x")
        let placement = TabAutoGroup.placement(of: tab, groups: [.init(id: group, name: "tech")], loose: [], mode: .topic)
        #expect(placement == .join(group))
    }

    @Test func twoLooseTabsOfOneTopicMakeAGroupButALoneTabStaysLoose() {
        let verge = TabAutoGroup.Tab(id: UUID(), url: "https://www.theverge.com/a")
        let shop = TabAutoGroup.Tab(id: UUID(), url: "https://www.etsy.com/a")
        let tab = TabAutoGroup.Tab(id: UUID(), url: "https://arstechnica.com/b")
        #expect(TabAutoGroup.placement(of: tab, groups: [], loose: [verge, shop, tab], mode: .topic)
                == .create(name: "Tech", with: [verge.id]))
        #expect(TabAutoGroup.placement(of: tab, groups: [], loose: [shop, tab], mode: .topic) == nil)
    }

    @Test func tidyGroupsTabsThatShareATopicAndJoinsExistingGroups() {
        let urls = ["https://www.theverge.com/a", "https://www.etsy.com/1", "https://techcrunch.com/b",
                    "https://nytimes.com/c", "https://example.com/"]
        let proposals = TabAutoGroup.tidyProposals(urls: urls, existingGroups: ["news"], mode: .topic)
        #expect(proposals == [.init(name: "Tech", tabs: [0, 2]), .init(name: "News", tabs: [3])])
        let plan = TidyTabs.plan(proposals, tabCount: urls.count, existingGroups: ["news"])
        #expect(plan.newGroups.map(\.name) == ["Tech"] && plan.joins == [0: [3]])
    }
}
