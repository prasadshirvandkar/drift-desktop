import Foundation

/// The command bar's inline completion by site, as the reference browsers do it: typing "l"
/// completes to the site you go to most that starts with it (linear.app), from the first letter
/// once you clearly use it. A site's score adds up its pages' visits, recent ones counting more,
/// and a tab open on it.
public enum AddressCompletion {
    /// A site is a host without "www.".
    public static func site(of url: String) -> String? {
        guard let u = URL(string: url), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = u.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if let port = u.port { host += ":\(port)" }
        return host
    }

    /// A visit's weight by its age: today counts most, a month ago a little.
    static func weight(age: TimeInterval) -> Double {
        switch age {
        case ..<86_400: return 4
        case ..<(7 * 86_400): return 2
        case ..<(30 * 86_400): return 1
        default: return 0.5
        }
    }

    /// What an open tab on a site adds: you're working there now.
    public static let openTabBonus = 20.0
    /// From one letter, a site completes only past this: a site you visited a few times this
    /// week, or have open. Longer prefixes complete any site you visited.
    public static let oneLetterMinimum = 8.0

    /// Each site's score from history pages (url, visits, last visit) and the open tabs' URLs.
    public static func scores(history: [(url: String, visits: Int, last: Date)], openURLs: [String], now: Date) -> [String: Double] {
        var out: [String: Double] = [:]
        for h in history {
            guard let s = site(of: h.url) else { continue }
            out[s, default: 0] += Double(min(h.visits, 50)) * weight(age: now.timeIntervalSince(h.last))
        }
        for url in openURLs {
            guard let s = site(of: url) else { continue }
            out[s, default: 0] += openTabBonus
        }
        return out
    }

    /// The site `typed` completes to: the best-scoring one that starts with it and is longer,
    /// nil when none qualifies. Ties go to the shorter site (github.com over github.blog).
    public static func complete(_ typed: String, scores: [String: Double]) -> String? {
        let q = typed.lowercased()
        guard !q.isEmpty, !q.contains(" "), !q.contains("/") else { return nil }
        let minimum = q.count == 1 ? oneLetterMinimum : 0
        return scores.filter { $0.key.hasPrefix(q) && $0.key != q && $0.value > minimum }
            .max { a, b in a.value != b.value ? a.value < b.value : a.key.count > b.key.count }?.key
    }
}
