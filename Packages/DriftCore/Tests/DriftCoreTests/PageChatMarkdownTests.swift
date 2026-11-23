import DriftCore
import Testing

struct PageChatMarkdownTests {
    typealias MD = PageChatMarkdown
    typealias Span = MD.Span

    @Test func headingsAndParagraphs() {
        let blocks = MD.parse("# Kerning\n\nSpace between *letters*.\nSecond line.\n\n### Notes ###")
        #expect(blocks == [
            .heading(level: 1, spans: [Span("Kerning")]),
            .paragraph([Span("Space between "), Span("letters", .italic), Span(".\nSecond line.")]),
            .heading(level: 3, spans: [Span("Notes")]),
        ])
        // No space after the hashes: a paragraph, as on GitHub.
        #expect(MD.parse("#hashtag") == [.paragraph([Span("#hashtag")])])
    }

    @Test func emphasisNestsAndLeavesArithmeticAlone() {
        #expect(MD.inline("**bold *both* bold**") == [Span("bold ", .bold), Span("both", [.bold, .italic]), Span(" bold", .bold)])
        #expect(MD.inline("*it **bold** it*") == [Span("it ", .italic), Span("bold", [.bold, .italic]), Span(" it", .italic)])
        #expect(MD.inline("***all***") == [Span("all", [.bold, .italic])])
        #expect(MD.inline("~~gone~~ __strong__ _em_") == [Span("gone", .strike), Span(" "), Span("strong", .bold), Span(" "), Span("em", .italic)])
        #expect(MD.inline("2 * 3 * 4") == [Span("2 * 3 * 4")])
        #expect(MD.inline("snake_case_name") == [Span("snake_case_name")])
        #expect(MD.inline(#"\*not\*"#) == [Span("*not*")])
        // Unclosed in a finished answer: the asterisks show.
        #expect(MD.inline("**never closed") == [Span("**never closed")])
    }

    @Test func inlineCodeKeepsItsContent() {
        #expect(MD.inline("call `a * b` now") == [Span("call "), Span("a * b", .code), Span(" now")])
        #expect(MD.inline("``has ` tick``") == [Span("has ` tick", .code)])
        #expect(MD.inline("**`x`**") == [Span("x", [.bold, .code])])
    }

    @Test func links() {
        #expect(MD.inline("see [the *docs*](https://a.example/x \"title\").") == [
            Span("see "), Span("the ", link: "https://a.example/x"), Span("docs", .italic, link: "https://a.example/x"), Span("."),
        ])
        #expect(MD.inline("go to https://a.example/page, then <https://b.example>") == [
            Span("go to "), Span("https://a.example/page", link: "https://a.example/page"), Span(", then "),
            Span("https://b.example", link: "https://b.example"),
        ])
        #expect(MD.inline("(https://a.example/x)") == [Span("("), Span("https://a.example/x", link: "https://a.example/x"), Span(")")])
        #expect(MD.inline("[1] and [note]") == [Span("[1] and [note]")])
    }

    @Test func fencedCode() {
        let blocks = MD.parse("Run:\n\n```swift\nlet a = 1\n\n  print(a) // *not emphasis*\n```\nDone.")
        #expect(blocks == [
            .paragraph([Span("Run:")]),
            .code(language: "swift", text: "let a = 1\n\n  print(a) // *not emphasis*", closed: true),
            .paragraph([Span("Done.")]),
        ])
        #expect(MD.parse("~~~\nraw\n~~~") == [.code(language: nil, text: "raw", closed: true)])
        #expect(MD.parse("```\nnever closed") == [.code(language: nil, text: "never closed", closed: false)])
    }

    @Test func listsNestAndNumber() {
        let text = """
        - one
        - two
          - two a
            - deep
          - two b
        - three

        3. third
        4. fourth
           with more
        """
        let blocks = MD.parse(text)
        #expect(blocks == [
            .list(ordered: false, start: 0, items: [
                [.paragraph([Span("one")])],
                [.paragraph([Span("two")]), .list(ordered: false, start: 0, items: [
                    [.paragraph([Span("two a")]), .list(ordered: false, start: 0, items: [[.paragraph([Span("deep")])]])],
                    [.paragraph([Span("two b")])],
                ])],
                [.paragraph([Span("three")])],
            ]),
            .list(ordered: true, start: 3, items: [
                [.paragraph([Span("third")])],
                [.paragraph([Span("fourth\nwith more")])],
            ]),
        ])
    }

    @Test func modelsIndentNumberedListsByTwo() {
        // Models often nest two spaces under "1. ": still a child of the item, not a new list.
        let blocks = MD.parse("1. **Setup**\n  - install\n  - run\n2. Use")
        #expect(blocks == [.list(ordered: true, start: 1, items: [
            [.paragraph([Span("Setup", .bold)]), .list(ordered: false, start: 0, items: [[.paragraph([Span("install")])], [.paragraph([Span("run")])]])],
            [.paragraph([Span("Use")])],
        ])])
    }

    @Test func quotesAndRules() {
        let blocks = MD.parse("> quoted **bold**\n> - item\n\n---\nafter")
        #expect(blocks == [
            .quote([.paragraph([Span("quoted "), Span("bold", .bold)]), .list(ordered: false, start: 0, items: [[.paragraph([Span("item")])]])]),
            .rule,
            .paragraph([Span("after")]),
        ])
    }

    @Test func tables() {
        let blocks = MD.parse("| Font | Size |  Note |\n|:-----|-----:|:----:|\n| *Inter* | 13 | a \\| b |\n| Mono | 12 |\n\nAfter")
        #expect(blocks == [
            .table(header: [[Span("Font")], [Span("Size")], [Span("Note")]], alignments: [.leading, .trailing, .center],
                   rows: [[[Span("Inter", .italic)], [Span("13")], [Span("a | b")]], [[Span("Mono")], [Span("12")], []]]),
            .paragraph([Span("After")]),
        ])
        // Without the --- row it's a paragraph that has pipes in it.
        #expect(MD.parse("a | b") == [.paragraph([Span("a | b")])])
    }

    // MARK: Streaming

    @Test func openEmphasisReadsAsClosedWhileStreaming() {
        #expect(MD.parse("This is **impor", streaming: true) == [.paragraph([Span("This is "), Span("impor", .bold)])])
        #expect(MD.parse("Use `let x", streaming: true) == [.paragraph([Span("Use "), Span("let x", .code)])])
        // A delimiter on its own waits for what it opens.
        #expect(MD.parse("Then **", streaming: true) == [.paragraph([Span("Then ")])])
        #expect(MD.parse("Then *", streaming: true) == [.paragraph([Span("Then ")])])
        // Only the end is open: an earlier paragraph's stray ** stays as written.
        #expect(MD.parse("a **b\n\nc **d", streaming: true) == [.paragraph([Span("a **b")]), .paragraph([Span("c "), Span("d", .bold)])])
    }

    @Test func linksArrivingShowTheirText() {
        #expect(MD.parse("See [the guide](https://exa", streaming: true) == [.paragraph([Span("See the guide")])])
        #expect(MD.parse("See [the gui", streaming: true) == [.paragraph([Span("See the gui")])])
        #expect(MD.parse("See [the guide]", streaming: true) == [.paragraph([Span("See the guide")])])
        #expect(MD.parse("See [the guide](https://a.example)", streaming: true)
            == [.paragraph([Span("See "), Span("the guide", link: "https://a.example")])])
    }

    @Test func lastLineWaitsWhenItMayBecomeABlock() {
        #expect(MD.stable("Intro\n#") == "Intro")
        #expect(MD.stable("Intro\n- ") == "Intro")
        #expect(MD.stable("Intro\n12") == "Intro")
        #expect(MD.stable("Intro\n``") == "Intro")
        #expect(MD.stable("Intro\n```py") == "Intro")
        #expect(MD.stable("Intro\n- item") == "Intro\n- item")
        #expect(MD.stable("Intro\n## Head") == "Intro\n## Head")
        // Inside an open fence the code shows as it comes, but not what may be its closing fence.
        #expect(MD.stable("```\n# comment\nlet") == "```\n# comment\nlet")
        #expect(MD.stable("```\nlet a\n``") == "```\nlet a")
    }

    @Test func tableWaitsUntilItIsCertain() {
        #expect(MD.stable("Sizes:\n| a | b |") == "Sizes:")
        #expect(MD.stable("Sizes:\n| a | b |\n") == "Sizes:")
        #expect(MD.stable("Sizes:\n| a | b |\n|--") == "Sizes:")
        #expect(MD.stable("Sizes:\n| a | b |\n|---|---|\n| 1 | 2") == "Sizes:\n| a | b |\n|---|---|\n| 1 | 2")
        let blocks = MD.parse("| a | b |\n|---|---|\n| 1", streaming: true)
        #expect(blocks == [.table(header: [[Span("a")], [Span("b")]], alignments: [.leading, .leading], rows: [[[Span("1")], []]])])
    }

    /// Every prefix of an answer, as it streams in, parses to blocks whose kinds only grow: no
    /// block turns into another kind and back (what shows as flicker).
    @Test func everyPrefixOfAnAnswerKeepsItsBlockKinds() {
        let answer = """
        ## Summary

        Kerning is **the space** between *pairs* of letters; see [Kerning](https://en.example/k).

        1. Pick a font
           - check `font-kerning`
        2. Compare

        | Font | Kerning |
        |------|---------|
        | Inter | auto |

        > Good type is invisible.

        ```css
        p { font-kerning: normal; }
        ```
        Done.
        """
        func kinds(_ blocks: [MD.Block]) -> [String] {
            blocks.map {
                switch $0 {
                case .heading: "heading"
                case .paragraph: "paragraph"
                case .list: "list"
                case .code: "code"
                case .quote: "quote"
                case .table: "table"
                case .rule: "rule"
                }
            }
        }
        let final = kinds(MD.parse(answer))
        #expect(final == ["heading", "paragraph", "list", "table", "quote", "code", "paragraph"])
        let chars = Array(answer)
        for n in 0...chars.count {
            let k = kinds(MD.parse(String(chars[..<n]), streaming: true))
            // Each block already showing is the kind it ends up; only the last may still be growing.
            #expect(Array(final.prefix(k.count)) == k, "prefix \(n): \(k)")
        }
    }

    @Test func plainText() {
        let blocks = MD.parse("**A** [b](https://x.example)\n\n- c\n- d")
        #expect(blocks.map(\.plainText) == ["A b", "c\nd"])
    }
}
