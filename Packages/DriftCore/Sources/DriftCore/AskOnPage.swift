import Foundation

/// Ask on Page: ⌘F answers a question about the page from the page's own text, on the Mac's
/// model. What to send it (the parts of a long page closest to the question), the prompt, and the
/// quotes it gives back, kept only when they really are on the page.
public enum AskOnPage {
    /// What the model reads of the page.
    public struct Excerpt: Equatable, Sendable {
        public var text: String
        /// The share of the page's text the model read, 0…1.
        public var fraction: Double
        public var complete: Bool { fraction >= 0.999 }
        public init(text: String, fraction: Double) { self.text = text; self.fraction = fraction }
    }

    /// One question with its answer, for follow-ups.
    public struct Turn: Equatable, Sendable {
        public var question: String
        public var answer: String
        public init(question: String, answer: String) { self.question = question; self.answer = answer }
    }

    /// The model's answer: quotes from the page first, then the answer in its own words.
    public struct Answer: Equatable, Sendable {
        public var quotes: [String]
        public var answer: String
        public init(quotes: [String], answer: String) { self.quotes = quotes; self.answer = answer }
    }

    /// About 9,000 characters: the on-device model's context is 4,096 tokens, and the
    /// instructions, follow-ups and the answer need the rest.
    public static let budget = 9_000

    public static let instructions = """
    You answer questions about the webpage the user is reading, using only the page text you are given. \
    First copy one or two short sentences from the page, word for word, that answer the question. \
    Then answer in one to three plain sentences. If the page doesn't say, answer that the page doesn't say, and give no quotes.
    """

    private static let questionWords: Set<String> = [
        "what", "why", "how", "who", "whom", "whose", "when", "where", "which", "is", "are", "was", "were", "does", "do",
        "did", "can", "could", "should", "would", "will", "has", "have", "explain", "summarize", "summarise", "tell", "list",
        "describe", "define", "compare",
    ]

    /// Typed text that reads as a question rather than words to find: it ends in "?", or starts
    /// with a question word and has at least three words. Return asks it; anything else finds.
    public static func looksLikeQuestion(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasSuffix("?") && t.count > 1 { return true }
        let words = t.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" })
        guard words.count >= 3, let first = words.first else { return false }
        return questionWords.contains(String(first))
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "are", "was", "were", "what", "why", "how", "who", "when", "where", "which", "does", "did",
        "this", "that", "with", "from", "about", "page", "can", "could", "should", "would", "will", "has", "have", "you",
        "your", "they", "their", "there", "into", "than", "then", "them", "its", "it's", "not", "but", "any", "all",
        "tell", "explain", "describe", "mean", "means", "is", "of", "to", "in", "on", "a", "an",
    ]

    /// The question's words worth looking for: three letters or more, no stop words.
    public static func keywords(_ question: String) -> Set<String> {
        Set(question.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init).filter { $0.count >= 3 && !stopWords.contains($0) })
    }

    /// The page's text, whole when it fits. A longer page keeps its opening (where most pages say
    /// what they are about), then the paragraphs that share the most words with the question, in
    /// page order, with "…" where parts were left out.
    public static func excerpt(page: String, question: String, budget: Int = budget) -> Excerpt {
        let paragraphs = page.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let whole = paragraphs.joined(separator: "\n")
        guard whole.count > budget else { return Excerpt(text: whole, fraction: 1) }
        let total = whole.count
        var chosen = Set<Int>()
        var used = 0
        func take(_ i: Int) -> Bool {
            let n = paragraphs[i].count + 1
            guard used + n <= budget else { return false }
            chosen.insert(i)
            used += n
            return true
        }
        // The opening: a quarter of the budget.
        for i in paragraphs.indices {
            if used >= budget / 4 { break }
            if !take(i) { break }
        }
        let words = keywords(question)
        let scored = paragraphs.indices.filter { !chosen.contains($0) }.map { i -> (Int, Int) in
            let lower = paragraphs[i].lowercased()
            return (i, words.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) })
        }.filter { $0.1 > 0 }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        for (i, _) in scored { _ = take(i) }
        // What's left goes to the page from the top.
        for i in paragraphs.indices where !chosen.contains(i) { if used >= budget { break }; _ = take(i) }
        var parts: [String] = []
        var last = -1
        for i in chosen.sorted() {
            if last >= 0, i != last + 1 { parts.append("…") }
            parts.append(paragraphs[i])
            last = i
        }
        if let lastKept = chosen.max(), lastKept < paragraphs.count - 1 { parts.append("…") }
        return Excerpt(text: parts.joined(separator: "\n"), fraction: min(1, Double(used) / Double(total)))
    }

    /// The line over the answer when the model read only part of the page.
    public static func note(_ excerpt: Excerpt) -> String? {
        guard !excerpt.complete else { return nil }
        let percent = max(1, min(99, Int((excerpt.fraction * 100).rounded())))
        return "This page was long, so I read \(percent)% of it, the parts closest to your question."
    }

    public static func prompt(question: String, title: String?, url: String?, excerpt: Excerpt, history: [Turn]) -> String {
        var page: [String] = []
        if let url, !url.isEmpty { page.append("URL: \(url)") }
        if let title, !title.isEmpty { page.append("Title: \(title)") }
        page.append(excerpt.text)
        var lines = ["<webpage>", page.joined(separator: "\n"), "</webpage>"]
        // The last two questions, so a follow-up like "and the second one?" makes sense.
        for turn in history.suffix(2) {
            lines.append("Earlier question: \(turn.question)")
            lines.append("Earlier answer: \(turn.answer)")
        }
        lines.append("Question: \(question)")
        return lines.joined(separator: "\n")
    }

    /// Text compared loosely: curly quotes straight, runs of space as one, lowercased.
    static func normalized(_ s: String) -> String {
        var out = ""
        var space = false
        for ch in s.lowercased() {
            let c: Character
            switch ch {
            case "\u{2018}", "\u{2019}": c = "'"
            case "\u{201C}", "\u{201D}": c = "\""
            case "\u{2013}", "\u{2014}": c = "-"
            default: c = ch
            }
            if c.isWhitespace { space = true; continue }
            if space, !out.isEmpty { out.append(" ") }
            space = false
            out.append(c)
        }
        return out
    }

    /// A quote trimmed of the quote marks and "…" models put around it.
    static func bare(_ quote: String) -> String {
        quote.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’…. "))
    }

    /// The model's quotes that are on the page, at most two, none repeated. A quote it made up or
    /// reworded is left out: Find on Page has to find it.
    public static func verifiedQuotes(_ quotes: [String], page: String) -> [String] {
        let text = normalized(page)
        var kept: [String] = []
        for q in quotes {
            let b = bare(q)
            guard b.count >= 12, text.contains(normalized(b)) else { continue }
            if kept.contains(where: { normalized($0) == normalized(b) }) { continue }
            kept.append(b)
            if kept.count == 2 { break }
        }
        return kept
    }

    /// What Find on Page searches for a quote: its first words, up to 60 characters at a word's
    /// end. Chromium finds text within one run of the page, and a whole sentence often crosses a
    /// link or an emphasis.
    public static func findText(for quote: String) -> String {
        let q = bare(quote).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard q.count > 60 else { return q }
        let cut = q.prefix(60)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= 20 {
            return String(cut[..<space])
        }
        return String(cut)
    }

    /// Scenarios' stand-in for the model: the sentence sharing the most words with the question,
    /// quoted and given as the answer.
    public static func fakeAnswer(page: String, question: String) -> Answer {
        let words = keywords(question)
        let sentences = page.components(separatedBy: CharacterSet(charactersIn: ".\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 12 }
        let best = sentences.max { a, b in
            let la = a.lowercased(), lb = b.lowercased()
            return words.filter(la.contains).count < words.filter(lb.contains).count
        }
        guard let best, !words.filter(best.lowercased().contains).isEmpty else {
            return Answer(quotes: [], answer: "The page doesn't say.")
        }
        return Answer(quotes: [best + "."], answer: best + ".")
    }
}
