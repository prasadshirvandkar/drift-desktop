import Foundation

/// An answer's citations, tidied for reading. Small models cite where they like: at the start of
/// a list item ("[3] Gmail is mentioned.") or in a closing line of nothing but numbers. A
/// citation reads best after the words it backs, and the Sources list under the answer already
/// names every passage, so a closing line of numbers says nothing more.
public enum PageChatCitationTidy {
    public typealias Block = PageChatMarkdown.Block
    public typealias Span = PageChatMarkdown.Span

    /// Leading citations move to the end of their paragraph, heading or list item; a last
    /// paragraph of nothing but citations goes.
    public static func tidy(_ blocks: [Block]) -> [Block] {
        var out = blocks.map(tidy)
        if case .paragraph(let spans)? = out.last, !spans.isEmpty, spans.allSatisfy(isCitationOrBlank),
           spans.contains(where: isCitation) {
            out.removeLast()
        }
        return out
    }

    /// Every number cited, in the order first cited.
    public static func numbers(_ blocks: [Block]) -> [Int] {
        var seen: [Int] = []
        func visit(_ spans: [Span]) {
            for s in spans where isCitation(s) { if let n = Int(s.text), !seen.contains(n) { seen.append(n) } }
        }
        func walk(_ b: Block) {
            switch b {
            case .heading(_, let spans), .paragraph(let spans): visit(spans)
            case .list(_, _, let items): items.forEach { $0.forEach(walk) }
            case .quote(let inner): inner.forEach(walk)
            case .table(let header, _, let rows): header.forEach(visit); rows.forEach { $0.forEach(visit) }
            case .code, .rule: break
            }
        }
        blocks.forEach(walk)
        return seen
    }

    private static func tidy(_ b: Block) -> Block {
        switch b {
        case .paragraph(let spans): return .paragraph(moveLeading(spans))
        case .heading(let level, let spans): return .heading(level: level, spans: moveLeading(spans))
        case .list(let ordered, let start, let items): return .list(ordered: ordered, start: start, items: items.map { $0.map(tidy) })
        case .quote(let inner): return .quote(inner.map(tidy))
        default: return b
        }
    }

    /// "[3] Gmail is mentioned." reads "Gmail is mentioned. [3]". Spans with nothing after the
    /// citations stay as they are.
    static func moveLeading(_ spans: [Span]) -> [Span] {
        guard let first = spans.firstIndex(where: { !isCitationOrBlank($0) }), first > 0,
              spans[..<first].contains(where: isCitation) else { return spans }
        let lead = spans[..<first].filter(isCitation)
        var rest = Array(spans[first...])
        rest[0].text = String(rest[0].text.drop { $0 == " " })
        return rest + lead
    }

    static func isCitation(_ s: Span) -> Bool { s.style.contains(.citation) }
    static func isCitationOrBlank(_ s: Span) -> Bool {
        isCitation(s) || s.text.allSatisfy { $0 == " " || $0 == "\u{00A0}" }
    }
}
