import Foundation

/// What the address bar shows at rest: the site, then a contextual page name (Chrome/Dia style
/// `cursor.com / Page Title`), with the real URL kept for the hover tip.
public enum ContextualAddress {
    public struct Display: Equatable, Sendable {
        /// Bright part: the host (or a short human URL when there is no host).
        public var primary: String
        /// Dim part: either ` / Page Title` or the path when Show Full URL is on.
        public var secondary: String

        public init(primary: String, secondary: String) {
            self.primary = primary
            self.secondary = secondary
        }

        public var label: String { primary + secondary }
    }

    /// Resting address-bar text for `url` with page `title`.
    /// - When `showFullURL` is on: host + path (Arc's Show Full URL).
    /// - Otherwise: host + ` / ` + title when the title adds context; host alone otherwise.
    public static func display(url: String, title: String, showFullURL: Bool = false) -> Display {
        let primary = hostLabel(for: url)
        let human = humanize(url)

        if showFullURL {
            let path = human.hasPrefix(primary) ? String(human.dropFirst(primary.count)) : ""
            return Display(primary: primary, secondary: path)
        }

        guard let detail = contextualTitle(title, host: primary, url: url, human: human) else {
            return Display(primary: primary, secondary: "")
        }
        return Display(primary: primary, secondary: " / " + detail)
    }

    /// A title worth showing after the host (not empty, not the host/URL itself, not "New Tab").
    public static func contextualTitle(_ title: String, host: String, url: String, human: String? = nil) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "New Tab" || trimmed == "Split View" || trimmed == "Untitled" { return nil }
        if trimmed.caseInsensitiveCompare(host) == .orderedSame { return nil }
        if trimmed.caseInsensitiveCompare("www." + host) == .orderedSame { return nil }
        if trimmed == url { return nil }
        let humanized = human ?? humanize(url)
        if trimmed.caseInsensitiveCompare(humanized) == .orderedSame { return nil }
        return trimmed
    }

    /// Host without a leading `www.`, matching the main window's URL pill; falls back to a short
    /// human URL when the page has no host.
    public static func hostLabel(for url: String) -> String {
        if let host = LittleAddress.host(of: url) { return host }
        let human = humanize(url)
        return human.isEmpty ? url : human
    }

    /// Scheme/`www.` stripped, trailing `/` dropped — the same shape SuggestionEngine.humanURL uses
    /// for the toolbar, without an ellipsis (the field truncates itself).
    public static func humanize(_ url: String) -> String {
        var s = url
        for p in ["https://www.", "http://www.", "https://", "http://"] where s.hasPrefix(p) {
            s = String(s.dropFirst(p.count))
            break
        }
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
