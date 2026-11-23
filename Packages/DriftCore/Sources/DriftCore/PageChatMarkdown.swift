import Foundation

/// Page Chat's Markdown: the blocks and styled runs an answer shows as, the way GitHub reads them
/// (headings, emphasis, inline code, fenced code, lists to any depth, links, block quotes, tables,
/// rules), and how an answer still arriving reads without flicker.
///
/// While `streaming`, what comes last is read as finished early, so it never shows as raw syntax
/// first and changes later: an open `**` is bold to the end, an open backtick code to the end, an
/// open fence a code block, a link whose address is still arriving its text. A last line that may
/// yet turn into something else (`#`, `-`, `1.`, a fence, a table row before the table is certain)
/// waits for its line to end.
public enum PageChatMarkdown {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1)
        public static let italic = Style(rawValue: 2)
        public static let code = Style(rawValue: 4)
        public static let strike = Style(rawValue: 8)
        /// A citation of the page's passage, `[3]`: its text is the number, its link `cite:3`.
        public static let citation = Style(rawValue: 16)
    }

    /// A run of text in one style; `link` is its address when it's a link.
    public struct Span: Equatable, Sendable {
        public var text: String
        public var style: Style
        public var link: String?
        public init(_ text: String, _ style: Style = [], link: String? = nil) {
            self.text = text; self.style = style; self.link = link
        }
    }

    public enum Alignment: Equatable, Sendable { case leading, center, trailing }

    public indirect enum Block: Equatable, Sendable {
        case heading(level: Int, spans: [Span])
        case paragraph([Span])
        /// Each item is blocks of its own: a paragraph, then maybe a nested list.
        case list(ordered: Bool, start: Int, items: [[Block]])
        /// `closed` false: the fence hasn't ended (the answer is still arriving, or it never did).
        case code(language: String?, text: String, closed: Bool)
        case quote([Block])
        case table(header: [[Span]], alignments: [Alignment], rows: [[[Span]]])
        case rule
    }

    public static func parse(_ text: String, streaming: Bool = false) -> [Block] {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n")
        let source = streaming ? stable(normal) : normal
        let lines = source.components(separatedBy: "\n")
        return blocks(lines[...], streaming: streaming)
    }

    /// The text without a last line that may still turn into another kind of block.
    public static func stable(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        var open: Fence?
        for line in lines.dropLast() {
            if let f = open {
                if closes(line, f) { open = nil }
            } else if let f = fence(line) {
                open = f
            }
        }
        guard let last = lines.last else { return text }
        if let f = open {
            // Code shows as it comes; only what may be the closing fence waits.
            let t = last.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, t.allSatisfy({ $0 == f.char }) { lines.removeLast() }
            return lines.joined(separator: "\n")
        }
        // Table rows wait until the line under the first, complete, shows it's a table; then rows
        // show as they come.
        var end = lines.count
        if lines[end - 1].isEmpty { end -= 1 }
        var start = end
        while start > 0, lines[start - 1].trimmingCharacters(in: .whitespaces).hasPrefix("|") { start -= 1 }
        if start < end {
            let certain = start + 1 < lines.count - 1
                && separatorRow(lines[start + 1])?.count == splitRow(lines[start]).count
            if !certain { lines.removeSubrange(start..<lines.count) }
            return lines.joined(separator: "\n")
        }
        if mayStartBlock(last) { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    private static func mayStartBlock(_ line: String) -> Bool {
        let t = line.drop { $0 == " " || $0 == "\t" }
        guard let first = t.first else { return false }
        if t.allSatisfy({ $0 == "#" }) { return true }
        if t.count <= 3, t.allSatisfy({ "-*+_=".contains($0) }) { return true }
        if first == "`" || first == "~", t.prefix(3).allSatisfy({ $0 == first }) { return true }
        if t.allSatisfy(\.isASCIIDigit) { return t.count < 10 }
        if let m = marker(line), m.content.isEmpty { return true }
        if t == ">" { return true }
        return false
    }

    // MARK: Blocks

    private static func blocks(_ lines: ArraySlice<String>, streaming: Bool) -> [Block] {
        var out: [Block] = []
        var i = lines.startIndex
        let end = lines.endIndex
        while i < end {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }
            if let f = fence(line) {
                var body: [String] = []
                var j = i + 1
                var closed = false
                while j < end {
                    if closes(lines[j], f) { closed = true; j += 1; break }
                    body.append(dropIndent(lines[j], f.indent))
                    j += 1
                }
                let language = f.info.split(separator: " ").first.map(String.init)
                out.append(.code(language: language, text: body.joined(separator: "\n"), closed: closed))
                i = j
                continue
            }
            if let (level, body) = heading(line) {
                i += 1
                out.append(.heading(level: level, spans: inline(body, streaming: streaming && i == end)))
                continue
            }
            if isRule(line) { out.append(.rule); i += 1; continue }
            if quoteContent(line) != nil {
                var inner: [String] = []
                var j = i
                while j < end, let q = quoteContent(lines[j]) { inner.append(q); j += 1 }
                out.append(.quote(blocks(inner[...], streaming: streaming && j == end)))
                i = j
                continue
            }
            if let aligns = tableStart(lines, i) {
                let header = splitRow(line).map { inline($0) }
                var rows: [[[Span]]] = []
                var j = i + 2
                while j < end, !isBlank(lines[j]), lines[j].contains("|") {
                    var cells = splitRow(lines[j])
                    if cells.count < aligns.count { cells += Array(repeating: "", count: aligns.count - cells.count) }
                    let last = streaming && j + 1 == end
                    rows.append(cells.prefix(aligns.count).map { inline($0, streaming: last) })
                    j += 1
                }
                out.append(.table(header: header, alignments: aligns, rows: rows))
                i = j
                continue
            }
            if let m = marker(line) {
                let (block, next) = list(lines, from: i, first: m, streaming: streaming)
                out.append(block)
                i = next
                continue
            }
            var para = [line.trimmingCharacters(in: .whitespaces)]
            var j = i + 1
            while j < end, !interrupts(lines, j) {
                para.append(lines[j].trimmingCharacters(in: .whitespaces))
                j += 1
            }
            out.append(.paragraph(inline(para.joined(separator: "\n"), streaming: streaming && j == end)))
            i = j
        }
        return out
    }

    /// Whether line `j` ends a paragraph above it.
    private static func interrupts(_ lines: ArraySlice<String>, _ j: Int) -> Bool {
        let line = lines[j]
        if isBlank(line) || fence(line) != nil || heading(line) != nil || isRule(line) || quoteContent(line) != nil { return true }
        if let m = marker(line), !m.content.isEmpty, m.indent < 4 { return true }
        return tableStart(lines, j) != nil
    }

    private static func list(_ lines: ArraySlice<String>, from start: Int, first: Marker,
                             streaming: Bool) -> (Block, Int) {
        var items: [[String]] = []
        var current = [first.content]
        var contentIndent = first.contentIndent
        var sawBlank = false
        var j = start + 1
        let end = lines.endIndex
        while j < end {
            let line = lines[j]
            if isBlank(line) { sawBlank = true; current.append(""); j += 1; continue }
            let ind = indent(line)
            if let m = marker(line), ind <= first.indent + 1, ind < contentIndent {
                guard m.ordered == first.ordered else { break }
                items.append(current)
                current = [m.content]
                contentIndent = m.contentIndent
                sawBlank = false
                j += 1
                continue
            }
            if ind >= first.indent + 2 {
                current.append(dropIndent(line, min(ind, contentIndent)))
                sawBlank = false
                j += 1
                continue
            }
            // Not indented: the item's paragraph goes on, unless a blank line or a new block came first.
            if sawBlank || fence(line) != nil || heading(line) != nil || isRule(line) || quoteContent(line) != nil
                || tableStart(lines, j) != nil { break }
            current.append(line.trimmingCharacters(in: .whitespaces))
            j += 1
        }
        // Blank lines the list took at its end belong to no item.
        var trailingBlank = false
        while current.count > 1, current.last?.isEmpty == true { current.removeLast(); trailingBlank = true }
        items.append(current)
        let blocks = items.enumerated().map { k, lines in
            Self.blocks(lines[...], streaming: streaming && !trailingBlank && j == end && k == items.count - 1)
        }
        return (.list(ordered: first.ordered, start: first.number, items: blocks), j)
    }

    private static func isBlank(_ line: String) -> Bool { line.allSatisfy { $0 == " " || $0 == "\t" } }

    private static func indent(_ s: String) -> Int {
        var n = 0
        for c in s {
            if c == " " { n += 1 } else if c == "\t" { n += 4 - n % 4 } else { break }
        }
        return n
    }

    private static func dropIndent(_ s: String, _ count: Int) -> String {
        var n = 0
        var idx = s.startIndex
        while idx < s.endIndex, n < count {
            let c = s[idx]
            if c == " " { n += 1 } else if c == "\t" { n += 4 - n % 4 } else { break }
            idx = s.index(after: idx)
        }
        return String(s[idx...])
    }

    private struct Fence { let char: Character; let count: Int; let indent: Int; let info: String }

    private static func fence(_ line: String) -> Fence? {
        let ind = indent(line)
        guard ind < 4 else { return nil }
        let t = line.drop { $0 == " " || $0 == "\t" }
        guard let c = t.first, c == "`" || c == "~" else { return nil }
        let run = t.prefix { $0 == c }.count
        guard run >= 3 else { return nil }
        let info = t.dropFirst(run).trimmingCharacters(in: .whitespaces)
        if c == "`", info.contains("`") { return nil }
        return Fence(char: c, count: run, indent: ind, info: info)
    }

    private static func closes(_ line: String, _ f: Fence) -> Bool {
        guard indent(line) < 4 else { return false }
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count >= f.count && t.allSatisfy { $0 == f.char }
    }

    private static func heading(_ line: String) -> (Int, String)? {
        guard indent(line) < 4 else { return nil }
        let t = line.drop { $0 == " " }
        let hashes = t.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = t.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var body = rest.trimmingCharacters(in: .whitespaces)
        // A closing run of #s, set off by a space, isn't part of the heading.
        if let r = body.range(of: #"(^|\s+)#+$"#, options: .regularExpression) { body.removeSubrange(r) }
        return (hashes, body)
    }

    private static func isRule(_ line: String) -> Bool {
        guard indent(line) < 4 else { return false }
        let t = line.filter { $0 != " " && $0 != "\t" }
        guard t.count >= 3, let c = t.first, "-*_".contains(c) else { return false }
        return t.allSatisfy { $0 == c }
    }

    private static func quoteContent(_ line: String) -> String? {
        guard indent(line) < 4 else { return nil }
        let t = line.drop { $0 == " " }
        guard t.first == ">" else { return nil }
        let rest = t.dropFirst()
        return String(rest.first == " " ? rest.dropFirst() : rest)
    }

    private struct Marker {
        let ordered: Bool
        let number: Int
        let indent: Int
        let contentIndent: Int
        let content: String
    }

    private static func marker(_ line: String) -> Marker? {
        let ind = indent(line)
        let t = Substring(dropIndent(line, ind))
        guard let c = t.first else { return nil }
        let width: Int
        var number = 0
        if "-*+".contains(c) {
            width = 1
        } else {
            let digits = t.prefix(while: \.isASCIIDigit)
            guard (1...9).contains(digits.count), let n = Int(digits) else { return nil }
            let after = t.dropFirst(digits.count)
            guard let d = after.first, d == "." || d == ")" else { return nil }
            width = digits.count + 1
            number = n
        }
        let after = t.dropFirst(width)
        guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
        let spaces = after.prefix { $0 == " " }.count
        let gap = (1...4).contains(spaces) ? spaces : 1
        let content = after.trimmingCharacters(in: .whitespaces)
        return Marker(ordered: width > 1 || c.isASCIIDigit, number: number, indent: ind, contentIndent: ind + width + gap,
                      content: content)
    }

    /// The column alignments when line `i` heads a table (the line under it is its `---` row).
    private static func tableStart(_ lines: ArraySlice<String>, _ i: Int) -> [Alignment]? {
        guard i + 1 < lines.endIndex, lines[i].contains("|"), let aligns = separatorRow(lines[i + 1]),
              aligns.count == splitRow(lines[i]).count else { return nil }
        return aligns
    }

    private static func separatorRow(_ line: String) -> [Alignment]? {
        guard line.contains("-"), line.contains("|") || line.contains(":") else { return nil }
        var out: [Alignment] = []
        for cell in splitRow(line) {
            let t = cell.trimmingCharacters(in: .whitespaces)
            guard t.contains("-"), t.allSatisfy({ $0 == "-" || $0 == ":" }) else { return nil }
            let l = t.hasPrefix(":"), r = t.hasSuffix(":")
            out.append(l && r ? .center : r ? .trailing : .leading)
        }
        return out.isEmpty ? nil : out
    }

    private static func splitRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var cur = ""
        var inCode = false
        var escaped = false
        for ch in t {
            if escaped {
                if ch != "|" { cur.append("\\") }
                cur.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" { escaped = true; continue }
            if ch == "`" { inCode.toggle() }
            if ch == "|", !inCode {
                cells.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
                continue
            }
            cur.append(ch)
        }
        if escaped { cur.append("\\") }
        cells.append(cur.trimmingCharacters(in: .whitespaces))
        return cells
    }

    // MARK: Inline

    /// The styled runs of a paragraph, heading or cell.
    public static func inline(_ text: String, streaming: Bool = false) -> [Span] {
        let source = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        let parser = InlineParser(c: Array(source), streaming: streaming)
        var out: [Span] = []
        for s in parser.parse(0, parser.c.count, style: [], link: nil) where !s.text.isEmpty {
            if let last = out.last, last.style == s.style, last.link == s.link {
                out[out.count - 1].text += s.text
            } else {
                out.append(s)
            }
        }
        return out
    }

    private struct InlineParser {
        let c: [Character]
        let streaming: Bool

        /// Whether `to` is the end of an answer still arriving: what's open there reads as closed.
        private func open(_ to: Int) -> Bool { streaming && to == c.count }

        private func run(_ i: Int, _ to: Int) -> Int {
            var r = 0
            while i + r < to, c[i + r] == c[i] { r += 1 }
            return r
        }

        private func isSpace(_ i: Int, _ to: Int) -> Bool { i < 0 || i >= to || c[i].isWhitespace }

        func parse(_ from: Int, _ to: Int, style: Style, link: String?) -> [Span] {
            var out: [Span] = []
            var buf = ""
            func flush() {
                if !buf.isEmpty { out.append(Span(buf, style, link: link)); buf = "" }
            }
            var i = from
            while i < to {
                let ch = c[i]
                if ch == "\\", i + 1 < to, c[i + 1].isPunctuation || c[i + 1].isSymbol {
                    buf.append(c[i + 1]); i += 2; continue
                }
                if ch == "`" {
                    let r = run(i, to)
                    if let close = backticks(r, from: i + r, to: to) {
                        flush()
                        out.append(Span(codeText(i + r, close), style.union(.code), link: link))
                        i = close + r
                        continue
                    }
                    if open(to) {
                        flush()
                        out.append(Span(String(c[(i + r)..<to]), style.union(.code), link: link))
                        i = to
                        continue
                    }
                    buf += String(repeating: "`", count: r); i += r; continue
                }
                if ch == "*" || ch == "_" || ch == "~" {
                    let r = run(i, to)
                    // Delimiters alone at the end of an arriving answer: what they open hasn't come yet.
                    if open(to), c[i..<to].allSatisfy({ "*_~".contains($0) }) { i = to; continue }
                    if let (next, spans) = emphasis(at: i, run: r, to: to, style: style, link: link) {
                        flush(); out += spans; i = next; continue
                    }
                    buf += String(repeating: ch, count: r); i += r; continue
                }
                if ch == "[", let (end, numbers) = citation(i, to) {
                    flush()
                    out += numbers.map { Span("\($0)", style.union(.citation), link: "cite:\($0)") }
                    i = end
                    continue
                }
                // A citation still arriving waits for its ].
                if ch == "[", open(to), c[(i + 1)..<to].allSatisfy({ $0.isASCIIDigit || $0 == "," || $0 == " " }) {
                    i = to
                    continue
                }
                if ch == "[" || (ch == "!" && i + 1 < to && c[i + 1] == "[") {
                    let s = ch == "!" ? i + 1 : i
                    if let close = bracket(s, to) {
                        if close + 1 < to, c[close + 1] == "(", let paren = paren(close + 1, to) {
                            flush()
                            out += parse(s + 1, close, style: style, link: destination(close + 2, paren))
                            i = paren + 1
                            continue
                        }
                        if open(to), close + 1 == to || c[close + 1] == "(" {
                            // The address is still arriving: the link's text, for now.
                            flush(); out += parse(s + 1, close, style: style, link: link); i = to; continue
                        }
                    } else if open(to) {
                        flush(); out += parse(s + 1, to, style: style, link: link); i = to; continue
                    }
                    buf.append(ch); i += 1; continue
                }
                if ch == "<", let close = c[i..<to].firstIndex(of: ">"), close > i + 1 {
                    let inner = String(c[(i + 1)..<close])
                    if inner.hasPrefix("http://") || inner.hasPrefix("https://"), !inner.contains(where: \.isWhitespace) {
                        flush(); out.append(Span(inner, style, link: inner)); i = close + 1; continue
                    }
                }
                if ch == "h", link == nil, i == 0 || !(c[i - 1].isLetter || c[i - 1].isNumber), let end = bareURL(i, to) {
                    flush()
                    let url = String(c[i..<end])
                    out.append(Span(url, style, link: url))
                    i = end
                    continue
                }
                buf.append(ch)
                i += 1
            }
            flush()
            return out
        }

        /// `[3]` or `[2, 5]` at `i`, not a link's text: where it ends and its numbers.
        private func citation(_ i: Int, _ to: Int) -> (Int, [Int])? {
            var j = i + 1
            var numbers: [Int] = []
            while j < to {
                var digits = ""
                while j < to, c[j].isASCIIDigit, digits.count < 4 { digits.append(c[j]); j += 1 }
                guard (1...3).contains(digits.count), let n = Int(digits), n > 0 else { return nil }
                numbers.append(n)
                guard j < to else { return nil }
                if c[j] == "]" {
                    if j + 1 < to, c[j + 1] == "(" { return nil }
                    return (j + 1, numbers)
                }
                guard c[j] == "," else { return nil }
                j += 1
                while j < to, c[j] == " " { j += 1 }
            }
            return nil
        }

        private func codeText(_ from: Int, _ to: Int) -> String {
            var s = String(c[from..<to]).replacingOccurrences(of: "\n", with: " ")
            if s.count >= 2, s.hasPrefix(" "), s.hasSuffix(" "), s.contains(where: { $0 != " " }) {
                s.removeFirst(); s.removeLast()
            }
            return s
        }

        /// Where a run of `n` backticks closes the code span opened before `from`.
        private func backticks(_ n: Int, from: Int, to: Int) -> Int? {
            var j = from
            while j < to {
                if c[j] == "`" {
                    let r = run(j, to)
                    if r == n { return j }
                    j += r
                } else {
                    j += 1
                }
            }
            return nil
        }

        private func emphasis(at i: Int, run r: Int, to: Int, style: Style, link: String?) -> (Int, [Span])? {
            let ch = c[i]
            let n = ch == "~" ? 2 : min(r, 3)
            guard ch != "~" || r == 2 else { return nil }
            guard !isSpace(i + n, to) else { return nil }
            if ch == "_", i > 0, c[i - 1].isLetter || c[i - 1].isNumber { return nil }
            var add: Style = ch == "~" ? .strike : n == 1 ? .italic : n == 2 ? .bold : [.bold, .italic]
            if r > n, ch != "~" { add = [.bold, .italic] }
            let width = ch == "~" ? 2 : min(r, 3)
            if let close = closer(of: ch, n: width, from: i + width, to: to, depth: 0) {
                return (close + width, parse(i + width, close, style: style.union(add), link: link))
            }
            if open(to) { return (to, parse(i + width, to, style: style.union(add), link: link)) }
            return nil
        }

        /// Where the run of `n` `ch` opened before `from` closes: inner spans opened in between
        /// close first.
        private func closer(of ch: Character, n: Int, from: Int, to: Int, depth: Int) -> Int? {
            var j = from
            while j < to {
                let x = c[j]
                if x == "\\" { j += 2; continue }
                if x == "`" {
                    let r = run(j, to)
                    if let e = backticks(r, from: j + r, to: to) { j = e + r } else { j += r }
                    continue
                }
                guard x == "*" || x == "_" || x == "~" else { j += 1; continue }
                let r = run(j, to)
                let before = isSpace(j - 1, to)
                let after = isSpace(j + r, to)
                if x == ch, !before, r >= n, ch != "_" || after || c[j + r].isPunctuation { return j }
                if !after, before || c[j - 1].isPunctuation, depth < 8 {
                    let w = x == "~" ? 2 : min(r, 3)
                    if let inner = closer(of: x, n: w, from: j + w, to: to, depth: depth + 1) {
                        j = inner + w
                        continue
                    }
                }
                j += r
            }
            return nil
        }

        private func bracket(_ s: Int, _ to: Int) -> Int? {
            var depth = 0
            var j = s
            while j < to {
                switch c[j] {
                case "\\": j += 1
                case "[": depth += 1
                case "]":
                    depth -= 1
                    if depth == 0 { return j }
                default: break
                }
                j += 1
            }
            return nil
        }

        private func paren(_ s: Int, _ to: Int) -> Int? {
            var depth = 0
            var j = s
            while j < to {
                switch c[j] {
                case "(": depth += 1
                case ")":
                    depth -= 1
                    if depth == 0 { return j }
                case "\n": return nil
                default: break
                }
                j += 1
            }
            return nil
        }

        private func destination(_ from: Int, _ to: Int) -> String {
            var d = String(c[from..<to]).trimmingCharacters(in: .whitespaces)
            if let space = d.firstIndex(of: " ") { d = String(d[..<space]) }
            if d.hasPrefix("<"), d.hasSuffix(">") { d = String(d.dropFirst().dropLast()) }
            return d
        }

        private func bareURL(_ i: Int, _ to: Int) -> Int? {
            let head = String(c[i..<min(to, i + 8)])
            guard head.hasPrefix("https://") || head.hasPrefix("http://") else { return nil }
            var j = i
            while j < to, !c[j].isWhitespace, c[j] != "<" { j += 1 }
            // Punctuation after a link ends the sentence, not the link.
            while j > i, ".,;:!?*_'\"".contains(c[j - 1]) || (c[j - 1] == ")" && !c[i..<j].contains("(")) { j -= 1 }
            return j > i + 8 ? j : nil
        }
    }
}

extension PageChatMarkdown.Block {
    /// The block's text without its Markdown, for VoiceOver and tests.
    public var plainText: String {
        func spans(_ s: [PageChatMarkdown.Span]) -> String { s.map(\.text).joined() }
        switch self {
        case .heading(_, let s), .paragraph(let s): return spans(s)
        case .list(_, _, let items): return items.map { $0.map(\.plainText).joined(separator: "\n") }.joined(separator: "\n")
        case .code(_, let text, _): return text
        case .quote(let blocks): return blocks.map(\.plainText).joined(separator: "\n")
        case .table(let header, _, let rows):
            return ([header] + rows).map { $0.map(spans).joined(separator: "\t") }.joined(separator: "\n")
        case .rule: return ""
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
