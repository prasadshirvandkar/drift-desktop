import Foundation

/// A Today tab group's pastel, stable for a name and brighter when every tab is one site.
public enum GroupTone {
    public static let palette = [
        "#E4D4F5", "#D4E4F8", "#F8E0C4", "#D4F0E0",
        "#F8D4D4", "#E0DCF5", "#F5E6C0", "#D0EDE8",
    ]

    private static let hosts: [String: String] = [
        "github.com": "#24292f", "google.com": "#4285f4", "youtube.com": "#ff0000",
        "docs.google.com": "#4285f4", "mail.google.com": "#ea4335", "notion.so": "#111111",
        "figma.com": "#a259ff", "slack.com": "#4a154b", "linear.app": "#5e6ad2",
        "x.com": "#111111", "twitter.com": "#1d9bf0", "reddit.com": "#ff4500",
    ]

    public static func color(name: String, hosts siteHosts: [String] = []) -> String {
        let unique = Set(siteHosts.map { $0.lowercased() }.filter { !$0.isEmpty })
        if unique.count == 1, let host = unique.first {
            if let known = hosts[host] { return known }
            for (key, value) in hosts where host == key || host.hasSuffix("." + key) { return value }
        }
        var hash = 0
        for byte in name.utf8 { hash = (hash &* 31 &+ Int(byte)) & 0x7fffffff }
        return palette[hash % palette.count]
    }
}
