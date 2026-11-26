import DriftCore
import Testing

struct FilterListTests {
    @Test func networkRulesBecomeDomains() {
        var f = FilterList()
        f.add("""
        ! comment
        ||ads.example.com^
        ||track.io^$third-party
        ||cdn.site.com/ads/*
        ||x.com^$domain=a.com
        @@||good.com^
        0.0.0.0 hosts.example.net
        bare.example.org
        """)
        #expect(f.domains == ["ads.example.com", "track.io", "hosts.example.net", "bare.example.org"])
    }

    @Test func hidingRules() {
        var f = FilterList()
        f.add("""
        ##.ad-banner
        ##div:has-text(Sponsored)
        news.com,~sub.news.com##.promo
        news.com#@#.ad-banner
        @@||quiet.org^$generichide
        example.com#?#.x:-abp-has(.y)
        """)
        #expect(f.genericHide == [".ad-banner"])
        #expect(f.hidingSelectors(forHost: "www.news.com") == [".promo"])
        #expect(f.hidingSelectors(forHost: "other.com") == [".ad-banner"])
        #expect(f.hidingSelectors(forHost: "quiet.org").isEmpty)
    }
}

struct AppBadgeTests {
    @Test func counts() {
        #expect(AppBadge.read("(3) Inbox") == .init(badge: "3", title: "Inbox"))
        #expect(AppBadge.read("Inbox (12) - me@mail.com") == .init(badge: "12", title: "Inbox - me@mail.com"))
        #expect(AppBadge.read("[250] Chat").badge == "99+")
        #expect(AppBadge.read("Release notes (2026)").badge == nil)
        #expect(AppBadge.read("Calendar").badge == nil)
        #expect(AppBadge.read("(0) Inbox").badge == nil)
    }

    @Test func pinnedLinksLeavingSite() {
        #expect(!PinnedNavigation.linkLeavesSite("https://accounts.google.com/x", from: "https://mail.google.com/"))
        #expect(PinnedNavigation.linkLeavesSite("https://nytimes.com/a", from: "https://mail.google.com/"))
        #expect(!PinnedNavigation.linkLeavesSite("mailto:a@b.com", from: "https://mail.google.com/"))
        #expect(PinnedNavigation.site("news.bbc.co.uk") == "bbc.co.uk")
    }
}
