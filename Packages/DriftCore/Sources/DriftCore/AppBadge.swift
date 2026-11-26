import Foundation

/// A pinned tab's unread count, as a web app puts it in its title ("(3) Inbox", "Inbox (12) – Mail",
/// "Slack | 4 new", "[2] Chat"): shown as a badge on its icon, as a Dock app shows one, and taken
/// out of the title it shows.
public enum AppBadge {
    public struct Read: Equatable, Sendable {
        /// "3", "99+"; nil without a count.
        public var badge: String?
        /// The title without the count.
        public var title: String

        public init(badge: String?, title: String) { self.badge = badge; self.title = title }
    }

    public static func read(_ title: String) -> Read {
        let t = title.trimmingCharacters(in: .whitespaces)
        // Leading "(3) " or "[3] ", Gmail's, Slack's, X's, Facebook's.
        if let m = t.firstMatch(of: leading), let d = m.output[1].substring {
            return Read(badge: label(d), title: String(t[m.range.upperBound...]))
        }
        // Trailing or inner "(12)", Gmail's "Inbox (12) - name@…"; three digits at most, so a
        // year ("Report (2026)") isn't a count.
        if let m = t.firstMatch(of: inner), let d = m.output[1].substring {
            var rest = t
            rest.removeSubrange(m.range)
            return Read(badge: label(d), title: rest.trimmingCharacters(in: .whitespaces))
        }
        return Read(badge: nil, title: title)
    }

    nonisolated(unsafe) private static let leading = try! Regex(#"^[(\[](\d{1,5})\+?[)\]]\s*[-–—|·]?\s*"#)
    nonisolated(unsafe) private static let inner = try! Regex(#"\s\((\d{1,3})\+?\)(?=\s|$)"#)

    static func label(_ digits: Substring) -> String? {
        guard let n = Int(digits), n > 0 else { return nil }
        return n > 99 ? "99+" : String(n)
    }
}
