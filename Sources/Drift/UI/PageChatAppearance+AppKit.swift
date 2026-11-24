import AppKit

extension PageChatAppearance {
    private static let key = "pageChatAppearance"

    /// What the reader picked in the Aa menu (UserDefaults, like the chat's width).
    static var saved: PageChatAppearance {
        get { load(UserDefaults.standard.data(forKey: key)) }
        set {
            if newValue.isDefault { UserDefaults.standard.removeObject(forKey: key) }
            else { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
        }
    }

    /// The chat's font at `size` points, in the picked family.
    func face(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        let design: NSFontDescriptor.SystemDesign
        switch font {
        case .system: return plain
        case .rounded: design = .rounded
        case .serif: design = .serif
        }
        return plain.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
    }

    /// The font the chat drew at `base` points for 13 pt text, at this text size.
    func font(_ base: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        face(CGFloat(size(Double(base))), weight: weight)
    }

    /// `base` scaled to this text size.
    func scaled(_ base: CGFloat) -> CGFloat { CGFloat(size(Double(base))) }
}
