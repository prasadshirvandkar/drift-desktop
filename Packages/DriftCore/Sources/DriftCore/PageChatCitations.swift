import Foundation

/// Page Chat's citations: the page goes to the model in numbered passages, the model cites them
/// like [3], and a citation clicked in an answer finds its passage on the page and highlights it.
extension PageChat {
    /// The longest a passage gets: longer paragraphs are cut at sentence ends.
    public static let passageLength = 400

    /// A page's text as passages a model can cite: its paragraphs, long ones cut at sentence ends.
    public static func passages(_ text: String, maxLength: Int = passageLength) -> [String] {
        var out: [String] = []
        for paragraph in text.components(separatedBy: .newlines) {
            let p = paragraph.trimmingCharacters(in: .whitespaces)
            guard !p.isEmpty else { continue }
            guard p.count > maxLength else { out.append(p); continue }
            var current = ""
            for sentence in sentences(p) {
                if !current.isEmpty, current.count + sentence.count > maxLength {
                    out.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                }
                current += sentence
            }
            if !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current.trimmingCharacters(in: .whitespaces)) }
        }
        return out
    }

    /// The sentences of a paragraph, each with the space after it.
    private static func sentences(_ p: String) -> [String] {
        var out: [String] = []
        var current = ""
        var last: Character = " "
        for c in p {
            if c == " ", ".!?".contains(last), current.count > 1 {
                out.append(current + " ")
                current = ""
            } else {
                current.append(c)
            }
            last = c
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// What a citation [n] points at: which page (an index into the pages asked about) and the
    /// passage's text.
    public struct Citation: Equatable, Sendable {
        public var page: Int
        public var passage: String
        public init(page: Int, passage: String) { self.page = page; self.passage = passage }
    }

    /// The passages of all the pages, numbered on from one page to the next as `context` numbers
    /// them: citation [n] is element n - 1.
    public static func citations(_ pages: [Page]) -> [Citation] {
        pages.enumerated().flatMap { i, page in passages(page.excerpt.text).map { Citation(page: i, passage: $0) } }
    }

    /// The JavaScript that finds `passage` on the page, scrolls it to the middle and highlights it
    /// for a few seconds; it evaluates to whether it found it. Spaces don't count when matching,
    /// so a passage read from the page's innerText matches across its elements.
    public static func highlightScript(passage: String, smooth: Bool = true) -> String {
        let needle = String(passage.lowercased().filter { !$0.isWhitespace })
        let data = (try? JSONEncoder().encode(needle)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        return """
        (() => {
          const needle = \(data);
          if (!needle || !document.body) return false;
          const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
            acceptNode: n => /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(n.parentElement?.tagName ?? '') ? 3 : 1 });
          let text = '';
          const nodes = [], offsets = [];
          for (let n; (n = walker.nextNode());) {
            const s = n.data.toLowerCase();
            for (let i = 0; i < s.length; i++) {
              if (/\\s/.test(s[i])) continue;
              text += s[i]; nodes.push(n); offsets.push(i);
            }
          }
          let at = text.indexOf(needle), length = needle.length;
          if (at < 0) { length = Math.min(40, needle.length); at = text.indexOf(needle.slice(0, length)); }
          if (at < 0) return false;
          const range = document.createRange();
          range.setStart(nodes[at], offsets[at]);
          range.setEnd(nodes[at + length - 1], offsets[at + length - 1] + 1);
          const el = range.startContainer.parentElement;
          el?.scrollIntoView({ block: 'center', behavior: '\(smooth ? "smooth" : "auto")' });
          if (window.CSS && CSS.highlights && window.Highlight) {
            if (!window.__driftCiteSheet) {
              window.__driftCiteSheet = new CSSStyleSheet();
              window.__driftCiteSheet.replaceSync('::highlight(drift-cite) { background-color: rgba(255, 200, 0, 0.45); }');
              document.adoptedStyleSheets = [...document.adoptedStyleSheets, window.__driftCiteSheet];
            }
            CSS.highlights.set('drift-cite', new Highlight(range));
            clearTimeout(window.__driftCiteTimer);
            window.__driftCiteTimer = setTimeout(() => CSS.highlights.delete('drift-cite'), 4000);
          } else {
            const sel = getSelection(); sel.removeAllRanges(); sel.addRange(range);
          }
          return true;
        })()
        """
    }
}
