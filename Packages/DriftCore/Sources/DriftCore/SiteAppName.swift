import Foundation

/// The name File ▸ Install Site as App… suggests for a site, and the file name it installs under.
public enum SiteAppName {
    /// The site's name from its page title ("Inbox (3) - Gmail" → "Gmail"), else the title,
    /// else the host's first label ("www.figma.com" → "Figma").
    public static func suggested(title: String, host: String) -> String {
        let t = AppBadge.read(title).title
        // "Inbox - Gmail" → "Gmail": the site's name is usually the last part.
        let parts = t.components(separatedBy: CharacterSet(charactersIn: "-–—|·")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let last = parts.last, parts.count > 1, last.count <= 30 { return last }
        if !t.isEmpty, t.count <= 30 { return t }
        return fromHost(host)
    }

    /// What's typed, made a safe app file name: no slashes or colons, no leading dots (a hidden
    /// app), 60 characters at most; the host's name when nothing usable is left.
    public static func fileName(_ typed: String, host: String) -> String {
        var s = typed.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        s = String(s.prefix(60)).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? fromHost(host) : s
    }

    static func fromHost(_ host: String) -> String {
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let name = (h.split(separator: ".").first.map(String.init) ?? h).capitalized
        return name.isEmpty ? "Site" : name
    }
}
