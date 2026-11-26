import Foundation

/// Arc 1.171 keeps a pinned tab on its site (PinnedTabNavigationProfile, recorded live, GitHub #139):
/// an address typed into it (⌘L) on another host opens as a new Today tab; the same host loads in place.
/// pin.lvh.me → away.lvh.me opened a new tab, so it compares hosts, not sites.
public enum PinnedNavigation {
    public static func typedURLOpensNewTab(_ typed: String, from current: String) -> Bool {
        guard let to = URL(string: typed)?.host?.lowercased() else { return false }
        return to != URL(string: current)?.host?.lowercased()
    }

    /// A link that opens Peek (Settings ▸ Tabs ▸ Links) leads to another host: pin.lvh.me →
    /// away.lvh.me peeked in Arc, though both are one site.
    public static func linkLeavesHost(_ link: String, from page: String) -> Bool {
        guard let to = URL(string: link)?.host?.lowercased(), !to.isEmpty else { return false }
        return to != URL(string: page)?.host?.lowercased()
    }
}

extension PinnedNavigation {
    /// A link from a pinned tab leads to another site (Settings ▸ Tabs ▸ "Pinned tabs work like
    /// apps"): it opens in a new tab and the pinned one stays put. Hosts of one site don't count
    /// (mail.google.com → accounts.google.com signs in in place), nor do non-web links.
    public static func linkLeavesSite(_ link: String, from page: String) -> Bool {
        guard let to = URL(string: link), ["http", "https"].contains(to.scheme?.lowercased() ?? ""),
              let a = to.host?.lowercased(), let b = URL(string: page)?.host?.lowercased() else { return false }
        return site(a) != site(b)
    }

    /// The registrable part of a host, roughly: its last two labels, or three under a short
    /// second-level label of a country (bbc.co.uk, abc.com.au).
    public static func site(_ host: String) -> String {
        let parts = host.split(separator: ".")
        guard parts.count > 2 else { return host }
        let n = parts[parts.count - 2].count <= 3 && parts.last!.count == 2 ? 3 : 2
        return parts.suffix(n).joined(separator: ".")
    }
}
