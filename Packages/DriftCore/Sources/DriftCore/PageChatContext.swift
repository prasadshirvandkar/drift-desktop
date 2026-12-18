import Foundation

/// The tabs a Page Chat question reads, as chips over the field, in order. It starts with the
/// tab in front; the reader can take any chip away (none left: a general question, no page text)
/// and add tabs back from the picker or by typing "@". A tab shows once.
public struct PageChatContextList<ID: Hashable>: Equatable {
    public enum Item: Hashable {
        /// Whichever tab is in front when the question is asked.
        case current
        case tab(ID)
    }

    public private(set) var items: [Item]

    /// The default: the tab in front.
    public init() { items = [.current] }
    public init(items: [Item]) {
        self.items = []
        for i in items { add(i, front: nil) }
    }

    public var isEmpty: Bool { items.isEmpty }
    public var isFull: Bool { items.count >= PageChat.maximumPages }

    /// Whether `id` is attached, as itself or as the tab in front.
    public func contains(_ id: ID, front: ID?) -> Bool {
        items.contains(.tab(id)) || (id == front && items.contains(.current))
    }

    /// Adds a chip at the end; picking the tab in front adds `.current`. False when it's there
    /// already or the list is full.
    @discardableResult
    public mutating func add(_ item: Item, front: ID?) -> Bool {
        var item = item
        if case .tab(let id) = item, id == front { item = .current }
        guard !isFull, !items.contains(item) else { return false }
        if case .tab(let id) = item, contains(id, front: front) { return false }
        if item == .current, let front, items.contains(.tab(front)) { return false }
        items.append(item)
        return true
    }

    public mutating func remove(_ item: Item) { items.removeAll { $0 == item } }

    /// The tabs to read, in the chips' order, `.current` as `front` (left out when nothing is in
    /// front), each once.
    public func resolved(front: ID?) -> [ID] {
        var out: [ID] = []
        for item in items {
            let id: ID?
            switch item {
            case .current: id = front
            case .tab(let t): id = t
            }
            if let id, !out.contains(id) { out.append(id) }
        }
        return out
    }
}

extension PageChat {
    /// The picker's rows: the tab in front first, then the others in their order, those whose
    /// title or URL contains `query` (any case; empty: all), the ones already attached left out.
    public static func pickerTabs<ID: Hashable>(_ tabs: [(id: ID, title: String, url: String)], front: ID?,
                                                query: String, attached: PageChatContextList<ID>) -> [ID] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let ordered = tabs.filter { $0.id == front } + tabs.filter { $0.id != front }
        return ordered.filter { t in
            !attached.contains(t.id, front: front)
                && (q.isEmpty || t.title.lowercased().contains(q) || t.url.lowercased().contains(q))
        }.map(\.id)
    }

    /// The "@query" the caret is just after in `text` (UTF-16 offsets, as a text view counts):
    /// an @ at the start or after a space or newline, then no space. Nil when there's none.
    public static func mention(in text: String, caret: Int) -> (range: NSRange, query: String)? {
        let ns = text as NSString
        guard caret >= 1, caret <= ns.length else { return nil }
        var i = caret - 1
        while i >= 0 {
            let c = ns.character(at: i)
            if c == 0x40 { // @
                if i > 0, let prev = UnicodeScalar(ns.character(at: i - 1)),
                   !CharacterSet.whitespacesAndNewlines.contains(prev) { return nil }
                let range = NSRange(location: i, length: caret - i)
                return (range, ns.substring(with: NSRange(location: i + 1, length: caret - i - 1)))
            }
            if let s = UnicodeScalar(c), CharacterSet.whitespacesAndNewlines.contains(s) { return nil }
            i -= 1
        }
        return nil
    }

    /// The instructions for a question with no page attached.
    public static let generalInstructions = """
    You are a helpful assistant inside a web browser. Answer the user's question from general \
    knowledge. Be concise: short paragraphs or a few bullet points. Use Markdown for emphasis and \
    lists, no headings, no tables. After your answer, write <followups> on a line of its own, then \
    up to three short questions the user might ask next, one per line, then </followups>.
    """

    /// The instructions for a question about `pages` (none: a general question).
    public static func instructions(pages: [Page]) -> String { pages.isEmpty ? generalInstructions : instructions }
}
