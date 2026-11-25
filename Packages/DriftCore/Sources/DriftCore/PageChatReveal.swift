import Foundation

/// An answer arriving: a model sends its text in bursts; the chat shows it at an even pace that
/// keeps up, characters fading in at the end, instead of in jumps.
public struct PageChatReveal: Equatable, Sendable {
    /// The slowest it reveals, in characters a second.
    public static let minimumRate = 90.0
    /// The shown text keeps within this many seconds of what has come.
    public static let maximumLag = 0.35
    /// Once the answer is all in, the rest shows within this.
    public static let finishLag = 0.2
    /// How long a character takes to fade in: about a line fades at the end as it arrives (Dia's).
    public static let fadeDuration = 0.45
    /// The caret at the end of an answer arriving blinks once in this.
    public static let caretBlink: TimeInterval = 1.0

    public private(set) var target = 0
    public private(set) var shown = 0.0
    public private(set) var finished = false
    /// Characters a second, set by what's left when text comes.
    public private(set) var rate = minimumRate
    /// Seconds since the shown text last grew.
    public private(set) var idle = 0.0

    public init() {}

    /// The answer is now `count` characters long; `finished` once it's all in.
    public mutating func receive(_ count: Int, finished: Bool = false) {
        target = count
        if shown > Double(count) { shown = Double(count) }
        self.finished = finished
        // The pace for what's left: all of it shown within the lag, at an even speed.
        rate = max(Self.minimumRate, (Double(target) - shown) / (finished ? Self.finishLag : Self.maximumLag))
    }

    /// Shows everything that has come, at once (Reduce Motion, or a finished answer redrawn).
    public mutating func catchUp() {
        shown = Double(target)
        idle = Self.fadeDuration
    }

    /// `dt` seconds later.
    public mutating func step(_ dt: Double) {
        let backlog = Double(target) - shown
        guard backlog > 0 else { idle += dt; return }
        shown = min(Double(target), shown + rate * dt)
        idle = 0
    }

    /// Characters to show.
    public var count: Int { Int(shown) }
    public var caughtUp: Bool { count >= target }
    /// All in and all shown: nothing left to animate.
    public var done: Bool { finished && caughtUp && fading == 0 }

    /// How many characters at the end are still fading in.
    public var fading: Int {
        let left = Self.fadeDuration - idle
        guard left > 0 else { return 0 }
        return min(count, max(1, Int((rate * left).rounded())))
    }
}
