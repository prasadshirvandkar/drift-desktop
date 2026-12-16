import Foundation

/// What the refresh button (↻ in the sidebar's header and the toolbar) shows while its page loads, as Arc does (#1733):
/// ↻ stays for the first moments of a load and turns into ✕ only if the page is still loading `stopDelay` after the
/// load started. A quick load never shows ✕. A click while the page loads stops it whatever the button shows.
public enum RefreshButton {
    public enum Glyph: Equatable, Sendable {
        case reload
        case stop

        public var symbol: String { self == .stop ? "xmark" : "arrow.clockwise" }
    }

    /// How long a load runs before ↻ turns into ✕.
    public static let stopDelay: TimeInterval = 0.5

    /// The glyph for a page that has been loading for `loadingFor` seconds (nil when it isn't loading).
    public static func glyph(loadingFor: TimeInterval?) -> Glyph {
        guard let loadingFor else { return .reload }
        return loadingFor >= stopDelay ? .stop : .reload
    }

    /// How long after `loadingFor` the glyph changes on its own (↻ turning into ✕), or nil when it won't.
    public static func nextChange(loadingFor: TimeInterval?) -> TimeInterval? {
        guard let loadingFor, loadingFor < stopDelay else { return nil }
        return stopDelay - loadingFor
    }

    /// One button's state across updates: when its page's load started. `key` names the page shown. A page that is
    /// already loading when the button comes to it shows ✕ at once, as it would have by then.
    public struct Tracker: Equatable, Sendable {
        private var key: String?
        private var since: Date?

        public init() {}

        public struct Update: Equatable, Sendable {
            public let glyph: Glyph
            /// Update again after this many seconds: ↻ turns into ✕ then.
            public let recheck: TimeInterval?

            public init(glyph: Glyph, recheck: TimeInterval?) {
                self.glyph = glyph
                self.recheck = recheck
            }
        }

        public mutating func update(key: String, isLoading: Bool, now: Date) -> Update {
            if key != self.key {
                self.key = key
                since = isLoading ? now.addingTimeInterval(-RefreshButton.stopDelay) : nil
            } else if !isLoading {
                since = nil
            } else if since == nil {
                since = now
            }
            let loadingFor = since.map { now.timeIntervalSince($0) }
            return Update(glyph: RefreshButton.glyph(loadingFor: loadingFor), recheck: RefreshButton.nextChange(loadingFor: loadingFor))
        }
    }
}
