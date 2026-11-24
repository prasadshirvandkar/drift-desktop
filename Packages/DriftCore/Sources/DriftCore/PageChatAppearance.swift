import Foundation

/// How Page Chat's conversation reads: its text size, font and line spacing, picked from the
/// chat's Aa menu and kept between launches. The chat's own controls (its bar, the quick actions,
/// the model) stay as they are; the questions, answers and the field follow it.
public struct PageChatAppearance: Codable, Equatable, Sendable {
    public enum Font: String, Codable, CaseIterable, Sendable {
        case system, rounded, serif

        public var title: String {
            switch self {
            case .system: "System"
            case .rounded: "Rounded"
            case .serif: "Serif"
            }
        }
    }

    public enum Spacing: String, Codable, CaseIterable, Sendable {
        case compact, standard, relaxed

        public var title: String {
            switch self {
            case .compact: "Compact"
            case .standard: "Standard"
            case .relaxed: "Relaxed"
            }
        }
    }

    /// The sizes the menu steps through, in points; 13 is the chat's own.
    public static let sizes: [Double] = [11, 12, 13, 14, 15, 16, 18, 20]
    public static let defaultSize: Double = 13

    /// The body text's size, one of `sizes`.
    public var textSize: Double
    public var font: Font
    public var spacing: Spacing

    public init(textSize: Double = defaultSize, font: Font = .system, spacing: Spacing = .standard) {
        self.textSize = Self.nearest(textSize)
        self.font = font
        self.spacing = spacing
    }

    /// Any saved size reads as the nearest of `sizes`; anything missing or unknown, as the default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        textSize = Self.nearest((try? c.decodeIfPresent(Double.self, forKey: .textSize)) ?? nil ?? Self.defaultSize)
        font = (try? c.decodeIfPresent(Font.self, forKey: .font)) ?? nil ?? .system
        spacing = (try? c.decodeIfPresent(Spacing.self, forKey: .spacing)) ?? nil ?? .standard
    }

    /// What was saved, or the chat's own look when nothing (or nothing readable) was.
    public static func load(_ data: Data?) -> PageChatAppearance {
        data.flatMap { try? JSONDecoder().decode(PageChatAppearance.self, from: $0) } ?? PageChatAppearance()
    }

    public var isDefault: Bool { self == PageChatAppearance() }

    private static func nearest(_ size: Double) -> Double {
        guard size.isFinite else { return defaultSize }
        return sizes.min { abs($0 - size) < abs($1 - size) } ?? defaultSize
    }

    // MARK: Steps

    public var canGrow: Bool { textSize < Self.sizes.last! }
    public var canShrink: Bool { textSize > Self.sizes.first! }

    /// One size bigger, or the same at the biggest.
    public func bigger() -> PageChatAppearance {
        var a = self
        a.textSize = Self.sizes.first { $0 > textSize } ?? textSize
        return a
    }

    /// One size smaller, or the same at the smallest.
    public func smaller() -> PageChatAppearance {
        var a = self
        a.textSize = Self.sizes.last { $0 < textSize } ?? textSize
        return a
    }

    // MARK: Measures

    /// A size the chat was drawn at for 13 pt text, at this text size, to the half point.
    public func size(_ base: Double) -> Double {
        ((base * textSize / Self.defaultSize) * 2).rounded() / 2
    }

    /// Space between a paragraph's lines.
    public var lineSpacing: Double {
        let base: Double
        switch spacing {
        case .compact: base = 0.5
        case .standard: base = 2
        case .relaxed: base = 5
        }
        return size(base)
    }

    /// Space after a paragraph.
    public var paragraphSpacing: Double {
        switch spacing {
        case .compact: size(5)
        case .standard: size(8)
        case .relaxed: size(12)
        }
    }

    /// Space between messages.
    public var messageSpacing: Double {
        switch spacing {
        case .compact: 8
        case .standard: 12
        case .relaxed: 18
        }
    }
}
