import Foundation

/// Drift's own: a tab opened from a link or the command bar joins a Today tab group with the tabs
/// like it, by topic (Shopping, Tech, Finance…) or by site. A group appears once two loose tabs
/// share one, never around a lone tab, and a tab already in a group (a link opened from a grouped
/// tab) stays where it is. The groups are ordinary tab groups: they fold, rename and ungroup.
public enum TabAutoGroup {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case off
        /// The page's topic when Drift knows it, else its site.
        case topic
        /// The page's site only (theverge.com, github.com…).
        case site
    }

    /// The group a page belongs in under `mode`, by name; nil for pages that join none (Drift's
    /// own pages, a blank tab, a search results page in topic mode with no topic).
    public static func groupName(for url: String, mode: Mode) -> String? {
        guard mode != .off, let host = host(of: url) else { return nil }
        if mode == .topic, let topic = topic(host: host, url: url) { return topic }
        return siteName(host: host)
    }

    // MARK: Where the new tab goes

    public struct Tab: Equatable, Sendable {
        public let id: UUID
        public let url: String
        public init(id: UUID, url: String) {
            self.id = id
            self.url = url
        }
    }

    public struct Group: Equatable, Sendable {
        public let id: UUID
        public let name: String
        public init(id: UUID, name: String) {
            self.id = id
            self.name = name
        }
    }

    public enum Placement: Equatable, Sendable {
        /// Into this existing group.
        case join(UUID)
        /// A new group of this name holding these loose tabs (in Today order) and the new one.
        case create(name: String, with: [UUID])
    }

    /// Where `tab`, just opened loose in Today, goes: into the group named for it, else into a new
    /// one with the loose tabs that share its name. Nil leaves it alone.
    public static func placement(of tab: Tab, groups: [Group], loose: [Tab], mode: Mode) -> Placement? {
        guard let name = groupName(for: tab.url, mode: mode) else { return nil }
        if let g = groups.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return .join(g.id) }
        let mates = loose.filter { $0.id != tab.id && groupName(for: $0.url, mode: mode) == name }.map(\.id)
        return mates.isEmpty ? nil : .create(name: name, with: mates)
    }

    /// Tidy without Apple Intelligence, or when it has no answer: the loose tabs (`urls`, in
    /// prompt order) by topic or site, as Tidy's proposals. A name shared by two tabs, or already
    /// a group's, makes a proposal (TidyTabs.plan joins those to the group); lone tabs stay loose.
    public static func tidyProposals(urls: [String], existingGroups: [String], mode: Mode) -> [TidyTabs.Proposal] {
        let mode: Mode = mode == .off ? .topic : mode
        let existing = Set(existingGroups.map { $0.lowercased() })
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, url) in urls.enumerated() {
            guard let name = groupName(for: url, mode: mode) else { continue }
            if members[name] == nil { order.append(name) }
            members[name, default: []].append(i)
        }
        return order.compactMap { name in
            let tabs = members[name] ?? []
            return tabs.count >= 2 || existing.contains(name.lowercased()) ? TidyTabs.Proposal(name: name, tabs: tabs) : nil
        }
    }

    // MARK: Sites

    /// The site part of the host: "www.theverge.com" → "theverge.com", "news.bbc.co.uk" → "bbc.co.uk".
    public static func site(host: String) -> String {
        var labels = host.lowercased().split(separator: ".").map(String.init)
        if labels.count > 2, ["www", "m", "mobile", "amp"].contains(labels[0]) { labels.removeFirst() }
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        // A two-part public suffix (co.uk, com.au…) keeps one more label.
        let lastTwo = labels.suffix(2).joined(separator: ".")
        let keep = twoPartSuffixes.contains(lastTwo) ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }

    /// The group's name for a site: its usual name when Drift knows it ("The Verge"), else the
    /// site's main label capitalised ("Example").
    public static func siteName(host: String) -> String? {
        let s = site(host: host)
        if let known = siteNames[s] { return known }
        guard let label = s.split(separator: ".").first, !label.isEmpty, !label.allSatisfy(\.isNumber) else { return nil }
        return label.prefix(1).uppercased() + label.dropFirst()
    }

    private static let twoPartSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.jp", "ne.jp", "or.jp",
        "co.in", "co.nz", "com.br", "com.mx", "co.za", "com.sg", "com.hk", "com.tr", "co.kr",
    ]

    private static let siteNames: [String: String] = [
        "theverge.com": "The Verge", "nytimes.com": "The New York Times", "wsj.com": "WSJ",
        "github.com": "GitHub", "gitlab.com": "GitLab", "stackoverflow.com": "Stack Overflow",
        "youtube.com": "YouTube", "youtu.be": "YouTube", "linkedin.com": "LinkedIn", "x.com": "X", "twitter.com": "X",
        "reddit.com": "Reddit", "amazon.com": "Amazon", "ebay.com": "eBay", "techcrunch.com": "TechCrunch",
        "arstechnica.com": "Ars Technica", "macrumors.com": "MacRumors", "9to5mac.com": "9to5Mac",
        "theguardian.com": "The Guardian", "bbc.co.uk": "BBC", "bbc.com": "BBC", "cnn.com": "CNN",
        "news.ycombinator.com": "Hacker News", "ycombinator.com": "Y Combinator", "wikipedia.org": "Wikipedia",
        "openai.com": "OpenAI", "chatgpt.com": "ChatGPT", "claude.ai": "Claude", "anthropic.com": "Anthropic",
        "notion.so": "Notion", "figma.com": "Figma", "airbnb.com": "Airbnb", "booking.com": "Booking.com",
        "bloomberg.com": "Bloomberg", "cnbc.com": "CNBC", "paypal.com": "PayPal", "imdb.com": "IMDb",
    ]

    // MARK: Topics

    /// The topic of a page by its site, else by words in its address; nil when it has none.
    public static func topic(host: String, url: String) -> String? {
        let s = site(host: host)
        let full = host.lowercased().hasPrefix("www.") ? String(host.lowercased().dropFirst(4)) : host.lowercased()
        for (topic, sites) in topicSites where sites.contains(full) || sites.contains(s) { return topic }
        let lower = url.lowercased()
        for (topic, words) in topicWords where words.contains(where: { lower.contains($0) }) { return topic }
        return nil
    }

    /// Checked in this order: a site in two lists takes the first.
    private static let topicSites: [(String, Set<String>)] = [
        ("AI", ["chatgpt.com", "openai.com", "claude.ai", "anthropic.com", "gemini.google.com", "perplexity.ai",
                "huggingface.co", "midjourney.com", "mistral.ai", "copilot.microsoft.com", "poe.com"]),
        ("Shopping", ["amazon.com", "amazon.co.uk", "amazon.in", "ebay.com", "etsy.com", "walmart.com", "target.com",
                      "bestbuy.com", "aliexpress.com", "temu.com", "shein.com", "ikea.com", "costco.com", "wayfair.com",
                      "flipkart.com", "zara.com", "nike.com", "homedepot.com", "newegg.com", "asos.com"]),
        ("Finance", ["bloomberg.com", "cnbc.com", "marketwatch.com", "finance.yahoo.com", "robinhood.com",
                     "fidelity.com", "schwab.com", "vanguard.com", "coinbase.com", "binance.com", "paypal.com",
                     "chase.com", "bankofamerica.com", "wellsfargo.com", "mint.com", "investopedia.com", "stripe.com",
                     "tradingview.com", "morningstar.com", "nerdwallet.com", "ft.com", "wise.com", "revolut.com"]),
        ("Dev", ["github.com", "gitlab.com", "stackoverflow.com", "developer.apple.com", "developer.mozilla.org",
                 "npmjs.com", "pypi.org", "docs.python.org", "vercel.com", "netlify.com", "bitbucket.org",
                 "swift.org", "rust-lang.org", "go.dev", "localhost", "127.0.0.1", "docker.com", "aws.amazon.com",
                 "console.cloud.google.com", "portal.azure.com", "codepen.io", "replit.com", "leetcode.com"]),
        ("Tech", ["theverge.com", "techcrunch.com", "arstechnica.com", "wired.com", "engadget.com", "macrumors.com",
                  "9to5mac.com", "9to5google.com", "gizmodo.com", "cnet.com", "zdnet.com", "tomshardware.com",
                  "anandtech.com", "news.ycombinator.com", "slashdot.org", "theinformation.com", "androidpolice.com",
                  "appleinsider.com", "techradar.com", "mashable.com", "theregister.com", "sixcolors.com", "daringfireball.net"]),
        ("News", ["nytimes.com", "washingtonpost.com", "theguardian.com", "bbc.co.uk", "bbc.com", "cnn.com",
                  "reuters.com", "apnews.com", "wsj.com", "economist.com", "npr.org", "aljazeera.com", "axios.com",
                  "politico.com", "foxnews.com", "nbcnews.com", "abcnews.go.com", "news.google.com", "theatlantic.com",
                  "usatoday.com", "latimes.com", "independent.co.uk", "time.com", "newyorker.com", "vox.com"]),
        ("Social", ["x.com", "twitter.com", "facebook.com", "instagram.com", "reddit.com", "linkedin.com",
                    "threads.net", "bsky.app", "mastodon.social", "tiktok.com", "pinterest.com", "tumblr.com",
                    "discord.com", "snapchat.com", "quora.com"]),
        ("Video", ["youtube.com", "youtu.be", "netflix.com", "twitch.tv", "vimeo.com", "hulu.com", "disneyplus.com",
                   "primevideo.com", "max.com", "tv.apple.com", "crunchyroll.com", "dailymotion.com"]),
        ("Music", ["spotify.com", "open.spotify.com", "music.apple.com", "soundcloud.com", "bandcamp.com",
                   "music.youtube.com", "tidal.com", "pandora.com", "genius.com", "last.fm"]),
        ("Travel", ["airbnb.com", "booking.com", "expedia.com", "kayak.com", "tripadvisor.com", "skyscanner.com",
                    "hotels.com", "vrbo.com", "united.com", "delta.com", "aa.com", "southwest.com",
                    "uber.com", "lyft.com", "maps.google.com", "maps.apple.com"]),
        ("Work", ["docs.google.com", "sheets.google.com", "slides.google.com", "drive.google.com", "mail.google.com",
                  "calendar.google.com", "notion.so", "figma.com", "slack.com", "app.slack.com", "linear.app",
                  "atlassian.net", "trello.com", "asana.com", "monday.com", "zoom.us", "meet.google.com",
                  "outlook.office.com", "outlook.live.com", "teams.microsoft.com", "office.com", "dropbox.com",
                  "airtable.com", "miro.com", "canva.com", "icloud.com"]),
        ("Learning", ["wikipedia.org", "coursera.org", "udemy.com", "khanacademy.org", "edx.org", "duolingo.com",
                      "medium.com", "substack.com", "arxiv.org", "scholar.google.com", "britannica.com", "quizlet.com"]),
        ("Food", ["allrecipes.com", "seriouseats.com", "nytcooking.com", "cooking.nytimes.com", "bonappetit.com",
                  "doordash.com", "ubereats.com", "grubhub.com", "instacart.com", "yelp.com", "opentable.com"]),
        ("Sports", ["espn.com", "nba.com", "nfl.com", "mlb.com", "nhl.com", "fifa.com", "skysports.com",
                    "theathletic.com", "bleacherreport.com", "cricbuzz.com", "espncricinfo.com", "formula1.com"]),
    ]

    /// Words in an address that name a topic, for sites not in the lists.
    private static let topicWords: [(String, [String])] = [
        ("Shopping", ["/cart", "/checkout", "/shop/", "/product/", "/products/", "shop.", "store."]),
        ("Finance", ["/stocks", "/quote/", "invest", "banking", "/crypto"]),
        ("Travel", ["/flights", "/hotels", "/travel"]),
        ("Food", ["/recipe", "recipes"]),
    ]

    // MARK: Addresses

    /// The host of a web page; nil for Drift's own pages, blank tabs and other schemes.
    public static func host(of url: String) -> String? {
        guard let u = URL(string: url), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = u.host?.lowercased(), !host.isEmpty, host != "notes.drift" else { return nil }
        return host
    }
}
