import Foundation

/// How Page Chat moves: short, calm ease-outs. With Reduce Motion nothing slides or grows; what
/// changes fades, or just shows.
public enum PageChatMotion {
    /// The chat's place opening beside the page, and closing: the page makes room as it grows.
    public static let panelDuration: TimeInterval = 0.26
    /// An ease-out that settles like a spring with no overshoot.
    public static let panelCurve: (Double, Double, Double, Double) = (0.2, 0.9, 0.3, 1)
    /// A message coming in: it fades up from a little below.
    public static let messageDuration: TimeInterval = 0.22
    public static let messageRise: Double = 8
    /// The composer folding to one line once the conversation starts, and back (Dia's).
    public static let composerDuration: TimeInterval = 0.3
    /// The composer folding to one line or springing open, and its chips gliding into place:
    /// a little longer than a fade, for the spring's settle.
    public static let foldDuration: TimeInterval = 0.38
    /// One state giving way to the next (reading, thinking, the answer, an error).
    public static let stateDuration: TimeInterval = 0.18
    /// The shimmer across "Reading the page…" and "Thinking…".
    public static let shimmerPeriod: TimeInterval = 1.6

    /// `duration`, or none when the Mac asks for less motion.
    public static func duration(_ duration: TimeInterval, reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : duration
    }

    /// The share of the panel's change done `t` seconds in.
    public static func panelProgress(at t: TimeInterval, reduceMotion: Bool) -> Double {
        guard !reduceMotion, panelDuration > 0 else { return 1 }
        return SidebarMotion.progress(at: t, curve: panelCurve, duration: panelDuration)
    }

    /// The panel's width `t` seconds into going from `from` to `to`.
    public static func panelWidth(from: Double, to: Double, at t: TimeInterval, reduceMotion: Bool) -> Double {
        from + (to - from) * panelProgress(at: t, reduceMotion: reduceMotion)
    }
}

extension PageChat {
    /// Where an answer is: the page being read, the model thinking (nothing yet), the answer
    /// arriving, then done, failed or stopped.
    public enum Phase: String, Equatable, Sendable {
        case reading, thinking, answering, done, failed, stopped

        /// What shows in place of the answer before it starts.
        public var status: String? {
            switch self {
            case .reading: "Reading the page…"
            case .thinking: "Thinking…"
            default: nil
            }
        }

        /// Whether an answer here can be asked for again (Regenerate, Try Again): it has ended.
        public var canAnswerAgain: Bool { self == .done || self == .stopped || self == .failed }

        /// Whether the answer is still on its way.
        public var inProgress: Bool { self == .reading || self == .thinking || self == .answering }
    }

    /// The step over an answer that read several tabs: their titles, the first two by name.
    public static func readingStep(_ pages: [Page]) -> String {
        guard pages.count > 1 else { return pages.first.map(readingStep) ?? "Read the page" }
        let names = pages.map { page -> String in
            let t = page.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? "a page" : "\u{201C}\(t.count > 32 ? String(t.prefix(31)) + "…" : t)\u{201D}"
        }
        if names.count == 2 { return "Read \(names[0]) and \(names[1])" }
        return "Read \(names[0]), \(names[1]) and \(names.count - 2) more"
    }

    /// The line under the page's title over the field when other tabs are asked about too.
    public static func otherTabsNote(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "and 1 other tab" : "and \(count) other tabs"
    }

    /// The step over an answer that says what of the page it read.
    public static func readingStep(_ page: Page) -> String {
        let title = page.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = title.flatMap { $0.isEmpty ? nil : "\u{201C}\($0.count > 48 ? String($0.prefix(47)) + "…" : $0)\u{201D}" } ?? "the page"
        let fraction = page.excerpt.fraction
        var step = fraction < 0.995 ? "Read \(max(1, Int((fraction * 100).rounded())))% of \(name)" : "Read \(name)"
        if let s = page.selection?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { step += " and your selection" }
        return step
    }
}
