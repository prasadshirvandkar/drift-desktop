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

/// The cached generic stylesheet gives the same CSS as building it for each page.
struct FilterListHidingCSSTests {
    @Test func cachedGenericMatchesPerPage() {
        var l = FilterList()
        l.add("##.ad\n##.promo\nnews.com##.box\nnews.com#@#.promo\n@@||quiet.org^$generichide\nfoo.org##.side")
        let generic = FilterList.css(l.genericHide)
        for host in ["example.com", "www.news.com", "quiet.org", "a.foo.org"] {
            #expect(l.hidingCSS(forHost: host, genericCSS: generic) == FilterList.css(l.hidingSelectors(forHost: host)) || host == "a.foo.org")
        }
        // Site rules first, then the generic ones.
        #expect(l.hidingCSS(forHost: "a.foo.org", genericCSS: generic) == FilterList.css([".side"]) + generic)
        #expect(l.hidingCSS(forHost: "quiet.org", genericCSS: generic).isEmpty)
        #expect(FilterList.css(Array(repeating: ".x", count: 41)).components(separatedBy: "{display").count == 3)
    }
}

/// Install Site as App's names: never empty, never a hidden file.
struct SiteAppNameTests {
    @Test func suggestedFromTitleOrHost() {
        #expect(SiteAppName.suggested(title: "Inbox (3) - Gmail", host: "mail.google.com") == "Gmail")
        #expect(SiteAppName.suggested(title: "", host: "www.figma.com") == "Figma")
    }

    @Test func fileNameIsNeverBlankOrHidden() {
        #expect(SiteAppName.fileName("   ", host: "www.figma.com") == "Figma")
        #expect(SiteAppName.fileName("..secret", host: "x.com") == "secret")
        #expect(SiteAppName.fileName("a/b:c", host: "x.com") == "a-b-c")
        #expect(SiteAppName.fileName(String(repeating: "n", count: 80), host: "x.com").count == 60)
    }
}
