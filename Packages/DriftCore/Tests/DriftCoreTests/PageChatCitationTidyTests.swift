import DriftCore
import Testing

struct PageChatCitationTidyTests {
    /// A list item that starts with its citation reads with it at the end.
    @Test func leadingCitationMovesToTheEnd() {
        let blocks = PageChatCitationTidy.tidy(PageChatMarkdown.parse("- [3] Gmail is mentioned.\n- [5] AI Mode is listed."))
        guard case .list(_, _, let items) = blocks.first, case .paragraph(let spans)? = items.first?.first else {
            Issue.record("not a list: \(blocks)")
            return
        }
        #expect(spans.first?.text == "Gmail is mentioned.")
        #expect(spans.last?.style.contains(.citation) == true && spans.last?.text == "3")
    }

    /// A closing line of nothing but citations goes: the Sources list names them.
    @Test func closingCitationsOnlyLineGoes() {
        let blocks = PageChatCitationTidy.tidy(PageChatMarkdown.parse("Gmail is mentioned [3].\n\n[3][5][9]"))
        #expect(blocks.count == 1)
    }

    /// A citation already after its words stays put.
    @Test func trailingCitationStays() {
        let parsed = PageChatMarkdown.parse("The page is about typography [2].")
        #expect(PageChatCitationTidy.tidy(parsed) == parsed)
    }

    /// The numbers an answer cites, each once, in the order first cited.
    @Test func numbersInOrder() {
        let blocks = PageChatMarkdown.parse("A [5]. B [3][5].\n\n- C [9]")
        #expect(PageChatCitationTidy.numbers(blocks) == [5, 3, 9])
    }
}
