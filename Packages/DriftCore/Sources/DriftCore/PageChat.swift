import Foundation

/// Page Chat: the chat in the side panel that reads the page in front. What it sends a model (the
/// page, the conversation so far, the question), its quick actions, and how much of a page each
/// kind of model gets.
public enum PageChat {
    public enum Role: String, Codable, Sendable { case user, assistant }

    public struct Message: Equatable, Codable, Sendable {
        public var role: Role
        public var text: String
        public init(role: Role, text: String) { self.role = role; self.text = text }
    }

    /// The page as the model reads it.
    public struct Page: Equatable, Sendable {
        public var title: String?
        public var url: String?
        public var excerpt: AskOnPage.Excerpt
        /// What the reader has selected on the page, if anything.
        public var selection: String?
        public init(title: String?, url: String?, excerpt: AskOnPage.Excerpt, selection: String? = nil) {
            self.title = title; self.url = url; self.excerpt = excerpt; self.selection = selection
        }
    }

    /// The chips over the field. Explain explains the selection when there is one.
    public enum Action: String, CaseIterable, Sendable {
        case summarize, analyze, explain

        public var title: String {
            switch self {
            case .summarize: "Summarize"
            case .analyze: "Analyze"
            case .explain: "Explain"
            }
        }

        public var symbol: String {
            switch self {
            case .summarize: "text.alignleft"
            case .analyze: "magnifyingglass"
            case .explain: "lightbulb"
            }
        }

        /// The question the chip asks, as it shows in the conversation.
        public func question(selection: String?) -> String {
            switch self {
            case .summarize:
                return "Summarize this page."
            case .analyze:
                return "Analyze this page: its main claims, what supports them, and anything missing or one-sided."
            case .explain:
                if let s = selection?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return "Explain this part of the page: \u{201C}\(String(s.prefix(600)))\u{201D}"
                }
                return "Explain what this page is about in plain words, for someone new to the topic."
            }
        }
    }

    /// Characters of page text a model reads. The Mac's model has 4,096 tokens for everything
    /// (AskOnPage.budget); a provider's model reads far more.
    public static func budget(onDevice: Bool) -> Int { onDevice ? AskOnPage.budget : 60_000 }

    /// Characters of each page's text when a question is about `pages` tabs at once: the budget
    /// shared evenly, never under 1,000 a page.
    public static func budget(onDevice: Bool, pages: Int) -> Int {
        max(1_000, budget(onDevice: onDevice) / max(1, pages))
    }

    /// The most tabs one question reads.
    public static let maximumPages = 6

    /// How many earlier messages go with a question: the Mac's model has room for few.
    public static func historyLimit(onDevice: Bool) -> Int { onDevice ? 4 : 20 }

    public static let instructions = """
    You are a helpful assistant inside a web browser. The user is reading the webpage given below \
    and asks about it. Answer from the page's text; when the page doesn't cover something, say so, \
    then answer from general knowledge if you can, marking it as such. Be concise: short paragraphs \
    or a few bullet points. Use Markdown for emphasis and lists, no headings, no tables. \
    The page's text comes in numbered passages like [3]. When a sentence of your answer uses the page, \
    end it with the numbers of the passages it used, like [3] or [2][5]; cite nothing the page doesn't say. \
    After your answer, write <followups> on a line of its own, then up to three short questions the user \
    might ask next about the page, one per line, then </followups>.
    """

    /// The page as text for a prompt.
    public static func context(_ page: Page) -> String { context([page]) }

    /// The pages as text for a prompt, each in its passages, numbered on from one page to the next
    /// (`citations`). The selection is the first page's, the one in front.
    public static func context(_ pages: [Page]) -> String {
        var lines: [String] = []
        var n = 0
        for page in pages {
            lines.append("<webpage>")
            if let url = page.url, !url.isEmpty { lines.append("URL: \(url)") }
            if let title = page.title, !title.isEmpty { lines.append("Title: \(title)") }
            if let note = AskOnPage.note(page.excerpt) { lines.append("(\(note))") }
            for p in passages(page.excerpt.text) {
                n += 1
                lines.append("[\(n)] \(p)")
            }
            lines.append("</webpage>")
        }
        if let s = pages.first?.selection?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            lines.append("<selection>\(String(s.prefix(2_000)))</selection>")
        }
        return lines.joined(separator: "\n")
    }

    /// One prompt for a model that takes a single turn (the Mac's): the page, the last messages,
    /// then the question.
    public static func prompt(page: Page, history: [Message], question: String, onDevice: Bool = true) -> String {
        prompt(pages: [page], history: history, question: question, onDevice: onDevice)
    }

    public static func prompt(pages: [Page], history: [Message], question: String, onDevice: Bool = true) -> String {
        // No page attached: a general question, the history and the question only.
        var lines = pages.isEmpty ? [] : [context(pages)]
        for m in history.suffix(historyLimit(onDevice: onDevice)) {
            lines.append("\(m.role == .user ? "User" : "Assistant"): \(m.text)")
        }
        lines.append("User: \(question)")
        return lines.joined(separator: "\n")
    }

    /// A conversation for a provider's chat API: the page goes with the first message of the
    /// window it sees, so each question reads the page as it is now.
    public static func conversation(page: Page, history: [Message], question: String) -> [Message] {
        conversation(pages: [page], history: history, question: question)
    }

    public static func conversation(pages: [Page], history: [Message], question: String) -> [Message] {
        let kept = Array(history.suffix(historyLimit(onDevice: false)))
        var out: [Message] = []
        for (i, m) in kept.enumerated() {
            // A provider wants turns that alternate, starting with the user's.
            if i == 0, m.role == .assistant { continue }
            out.append(m)
        }
        out.append(Message(role: .user, text: question))
        if !pages.isEmpty { out[0].text = context(pages) + "\n\n" + out[0].text }
        return out
    }
}
