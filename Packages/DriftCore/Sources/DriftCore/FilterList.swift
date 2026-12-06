import Foundation

/// The parts of Adblock Plus–style filter lists (EasyList, EasyPrivacy, uBlock's) that Drift's
/// blocker can use: whole-domain network rules (`||ads.example.com^`, with harmless options) for
/// the engine's domain blocker, and element hiding rules (`##.ad-banner`, `news.com##.promo`) for
/// the boxes a blocked ad leaves empty. Everything else (paths, regexes, scriptlets, procedural
/// cosmetics, `domain=` options) is skipped: the engine can't do them, and a half-applied rule
/// breaks pages.
public struct FilterList: Sendable, Equatable {
    public var domains: Set<String> = []
    /// Hiding rules for every site.
    public var genericHide: [String] = []
    /// Hiding rules for a site (and its subdomains), by domain.
    public var siteHide: [String: [String]] = [:]
    /// `site#@#selector`: a generic rule that site turns off.
    public var siteUnhide: [String: Set<String>] = [:]
    /// `@@||site^$generichide` / `$elemhide`: sites no generic rule applies to.
    public var noGenericHide: Set<String> = []

    public init() {}

    /// Network options a whole-domain rule may carry and still mean "block this domain".
    static let harmlessOptions: Set<String> = ["third-party", "3p", "script", "image", "subdocument", "xmlhttprequest",
                                                "xhr", "media", "object", "ping", "font", "stylesheet", "css", "other", "frame", "all", "important"]

    public mutating func add(_ text: String) {
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("!") || line.hasPrefix("[") { continue }
            if line.hasPrefix("@@") { exception(String(line.dropFirst(2))); continue }
            if let r = line.range(of: "#@#") { unhide(sites: String(line[..<r.lowerBound]), selector: String(line[r.upperBound...])); continue }
            if line.contains("#?#") || line.contains("#$#") || line.contains("#%#") || line.contains("##+") || line.contains("##^") { continue }
            if let r = line.range(of: "##") { hide(sites: String(line[..<r.lowerBound]), selector: String(line[r.upperBound...])); continue }
            if line.hasPrefix("||") { network(String(line.dropFirst(2))); continue }
            // A hosts-file line, or a bare domain (Peter Lowe's list).
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count == 2, ["0.0.0.0", "127.0.0.1"].contains(parts[0]), let d = Self.domain(String(parts[1])) { domains.insert(d) }
            else if parts.count == 1, let d = Self.domain(line), d.contains(".") { domains.insert(d) }
        }
    }

    private mutating func network(_ rule: String) {
        var body = Substring(rule), options: [Substring] = []
        if let dollar = body.firstIndex(of: "$") { options = body[body.index(after: dollar)...].split(separator: ","); body = body[..<dollar] }
        guard body.hasSuffix("^") else { return }
        body = body.dropLast()
        guard options.allSatisfy({ Self.harmlessOptions.contains(String($0)) }), let d = Self.domain(String(body)) else { return }
        domains.insert(d)
    }

    private mutating func exception(_ rule: String) {
        guard rule.hasPrefix("||"), let dollar = rule.firstIndex(of: "$") else { return }
        let opts = rule[rule.index(after: dollar)...].split(separator: ",")
        guard opts.contains("generichide") || opts.contains("ghide") || opts.contains("elemhide") || opts.contains("ehide") else { return }
        var host = rule[rule.index(rule.startIndex, offsetBy: 2)..<dollar]
        if host.hasSuffix("^") { host = host.dropLast() }
        if let d = Self.domain(String(host)) { noGenericHide.insert(d) }
    }

    private mutating func hide(sites: String, selector: String) {
        guard Self.usable(selector) else { return }
        if sites.isEmpty { genericHide.append(selector); return }
        for s in sites.split(separator: ",") where !s.hasPrefix("~") {
            if let d = Self.domain(String(s)) { siteHide[d, default: []].append(selector) }
        }
    }

    private mutating func unhide(sites: String, selector: String) {
        for s in sites.split(separator: ",") where !s.hasPrefix("~") {
            if let d = Self.domain(String(s)) { siteUnhide[d, default: []].insert(selector) }
        }
    }

    /// A selector CSS can take as is: no Adblock Plus or uBlock extensions.
    static func usable(_ s: String) -> Bool {
        !s.isEmpty && s.count < 500 && !s.contains(":-abp-") && !s.contains(":has-text(") && !s.contains(":contains(")
            && !s.contains(":upward(") && !s.contains(":xpath(") && !s.contains(":style(") && !s.contains(":remove(")
            && !s.contains(":matches-") && !s.contains(":min-text-length(") && !s.contains(":watch-attr(") && !s.hasPrefix("+js(")
            && !s.contains("{") && !s.contains("}")
    }

    /// A lowercase domain name, or nil for anything with a path, a wildcard or a port.
    static func domain(_ s: String) -> String? {
        let d = s.lowercased()
        guard !d.isEmpty, d.count < 254, !d.hasPrefix("."), !d.hasSuffix("."), d.contains("."),
              d.allSatisfy({ $0.isLetter && $0.isASCII || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return d
    }

    /// The hiding rules for a page on `host`: the generic ones (minus those it turns off, and none
    /// on a site that turns them all off) and its own, its parent domains' included.
    public func hidingSelectors(forHost host: String) -> [String] {
        let h = host.lowercased()
        var chain: [String] = []
        var parts = h.split(separator: ".")
        while parts.count >= 2 { chain.append(parts.joined(separator: ".")); parts.removeFirst() }
        var out: [String] = []
        for d in chain { out += siteHide[d] ?? [] }
        if !chain.contains(where: noGenericHide.contains) {
            let off = chain.reduce(into: Set<String>()) { $0.formUnion(siteUnhide[$1] ?? []) }
            out += off.isEmpty ? genericHide : genericHide.filter { !off.contains($0) }
        }
        return out
    }

    /// Selectors as a stylesheet that hides them, in groups of 40 so one selector the page's CSS
    /// engine rejects only drops its own group.
    public static func css(_ selectors: [String]) -> String {
        var out = ""
        var i = 0
        while i < selectors.count {
            out += selectors[i..<min(i + 40, selectors.count)].joined(separator: ",\n") + "{display:none!important}\n"
            i += 40
        }
        return out
    }

    /// The hiding stylesheet for a page on `host`, as `css(hidingSelectors(forHost:))` gives it,
    /// with `genericCSS` (`css(genericHide)`, made once) used as is wherever the generic rules
    /// apply unchanged: the usual case, and thousands of rules not rebuilt for every page.
    public func hidingCSS(forHost host: String, genericCSS: String) -> String {
        let h = host.lowercased()
        var chain: [String] = []
        var parts = h.split(separator: ".")
        while parts.count >= 2 { chain.append(parts.joined(separator: ".")); parts.removeFirst() }
        let own = Self.css(chain.flatMap { siteHide[$0] ?? [] })
        if chain.contains(where: noGenericHide.contains) { return own }
        if chain.contains(where: { siteUnhide[$0] != nil }) { return Self.css(hidingSelectors(forHost: host)) }
        return own + genericCSS
    }
}
