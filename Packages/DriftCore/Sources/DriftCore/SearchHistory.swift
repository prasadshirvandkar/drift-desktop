import Foundation

/// The searches a person made, read back from history (a results page's address holds its query),
/// for the command bar: past searches that match what's typed list as their own rows, and the one
/// searched most completes inline ("lenny's prod" → lenny's product pass), as sites do. Also
/// which of a search engine's suggestions still fit what's typed while its next answer loads.
public enum SearchHistory {
    /// The query a search results page was for; nil for any other page. Web engines and YouTube.
    public static func query(from url: String) -> String? {
        guard let c = URLComponents(string: url), let host = c.host?.lowercased() else { return nil }
        let path = c.path.lowercased()
        let key: String?
        switch true {
        case host.hasSuffix("youtube.com") && path == "/results": key = "search_query"
        case host.contains("google.") && path == "/search": key = "q"
        case host.hasSuffix("bing.com") && path == "/search": key = "q"
        case host.hasSuffix("duckduckgo.com"): key = "q"
        case host.hasSuffix("kagi.com") && path == "/search": key = "q"
        case host == "search.brave.com" && path == "/search": key = "q"
        case host.hasSuffix("ecosia.org") && path == "/search": key = "q"
        case host == "search.yahoo.com": key = "p"
        default: key = nil
        }
        // "+" is a space in a query (form encoding); "%2B" stays a plus.
        guard let key, let raw = c.percentEncodedQueryItems?.first(where: { $0.name == key })?.value,
              let q = raw.replacingOccurrences(of: "+", with: "%20").removingPercentEncoding?
                .trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty, q.count <= 200 else { return nil }
        return q
    }

    /// Each past search (as last typed) with a score: its visits, recent ones counting more.
    /// Searches differing only in case, apostrophes or spacing are one.
    public static func searches(history: [(url: String, visits: Int, last: Date)], now: Date) -> [(text: String, score: Double)] {
        var best: [String: (text: String, score: Double, last: Date)] = [:]
        for h in history {
            guard let q = query(from: h.url) else { continue }
            let key = normalized(q)
            let add = Double(min(h.visits, 50)) * AddressCompletion.weight(age: now.timeIntervalSince(h.last))
            if var e = best[key] {
                e.score += add
                if h.last > e.last { e.text = q; e.last = h.last }
                best[key] = e
            } else {
                best[key] = (q, add, h.last)
            }
        }
        return best.values.map { ($0.text, $0.score) }.sorted { $0.score > $1.score }
    }

    /// The past searches that `typed` starts, best first, without the one already typed.
    public static func matches(_ typed: String, in searches: [(text: String, score: Double)], limit: Int = 4) -> [String] {
        let t = normalized(typed)
        guard !t.isEmpty else { return [] }
        return searches.filter { let n = normalized($0.text); return n.hasPrefix(t) && n != t }.prefix(limit).map(\.text)
    }

    /// The search `typed` completes to inline: the best past one that extends it letter for
    /// letter (case aside), from two letters; nil when none does.
    public static func complete(_ typed: String, in searches: [(text: String, score: Double)]) -> String? {
        guard typed.count >= 2 else { return nil }
        let t = typed.lowercased()
        return searches.first { $0.text.lowercased().hasPrefix(t) && $0.text.count > typed.count }?.text
    }

    /// Whether a suggestion still fits what's typed: it starts with it, or holds every whole word
    /// typed and a word starting with the last (case, apostrophes and spacing aside). A suggestion
    /// for an earlier, shorter query ("lenny's protein cookies" after "lenny's pro") doesn't fit
    /// "lenny's product pass".
    public static func fits(_ suggestion: String, typed: String) -> Bool {
        let s = normalized(suggestion), t = normalized(typed)
        guard !t.isEmpty else { return true }
        if s.hasPrefix(t) { return true }
        var words = t.split(separator: " ").map(String.init)
        let last = words.removeLast()
        let have = s.split(separator: " ").map(String.init)
        return words.allSatisfy(have.contains) && have.contains { $0.hasPrefix(last) }
    }

    /// Lowercased, apostrophes and quotes gone, runs of spaces one.
    public static func normalized(_ s: String) -> String {
        s.lowercased().filter { !"'’‘\"“”".contains($0) }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
