import Foundation

/// Page Chat's suggested follow-ups: the model ends its answer with a few questions the reader
/// might ask next, in a <followups> block the chat takes off the answer and shows as buttons.
extension PageChat {
    public static let followUpsTag = "<followups>"
    public static let maximumFollowUps = 3

    /// The answer, and the follow-ups after it. `streaming`: the text is still arriving, so the
    /// start of a tag at its end is cut too, never showing as text first.
    public static func splitFollowUps(_ text: String, streaming: Bool = false) -> (answer: String, followUps: [String]) {
        let lower = text.lowercased()
        guard let open = lower.range(of: followUpsTag) else {
            guard streaming else { return (text, []) }
            for k in stride(from: followUpsTag.count - 1, through: 1, by: -1) where lower.hasSuffix(String(followUpsTag.prefix(k))) {
                return (trimEnd(String(text.dropLast(k))), [])
            }
            return (text, [])
        }
        let answer = trimEnd(String(text[..<open.lowerBound]))
        var rest = String(text[open.upperBound...])
        if let close = rest.lowercased().range(of: "</followups>") { rest = String(rest[..<close.lowerBound]) }
        var lines = rest.components(separatedBy: .newlines)
        // While it streams, the last line may be half a question.
        if streaming, !text.lowercased().contains("</followups>") { lines = Array(lines.dropLast()) }
        let questions = lines.map(cleanFollowUp).filter { !$0.isEmpty && !$0.hasPrefix("<") }
        return (answer, Array(questions.prefix(maximumFollowUps)))
    }

    private static func trimEnd(_ s: String) -> String {
        var s = s
        while let last = s.last, last.isWhitespace { s.removeLast() }
        return s
    }

    /// A follow-up line without its list marker or quotes, at most 140 characters.
    private static func cleanFollowUp(_ line: String) -> String {
        var t = line.trimmingCharacters(in: .whitespaces)
        if let r = t.range(of: #"^([-*•]|\d{1,2}[.)])\s+"#, options: .regularExpression) { t.removeSubrange(r) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'` ").union(.whitespaces))
        return t.count > 140 ? String(t.prefix(139)) + "…" : t
    }
}
