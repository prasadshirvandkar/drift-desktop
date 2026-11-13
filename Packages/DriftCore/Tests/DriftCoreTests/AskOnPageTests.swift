import DriftCore
import Testing

struct AskOnPageTests {
    @Test(arguments: [
        ("what is kerning?", true),
        ("kerning?", true),
        ("How does kerning work", true),
        ("is it free", true),
        ("kerning", false),
        ("font size", false),
        ("what", false),
        ("?", false),
        ("Where to buy", true),
    ])
    func question(_ text: String, _ expected: Bool) {
        #expect(AskOnPage.looksLikeQuestion(text) == expected)
    }

    @Test func shortPageIsWhole() {
        let e = AskOnPage.excerpt(page: "One.\n\n  Two.  \n", question: "two?")
        #expect(e.text == "One.\nTwo.")
        #expect(e.complete)
        #expect(AskOnPage.note(e) == nil)
    }

    @Test func longPageKeepsOpeningAndMatches() {
        var lines = ["Intro about fonts."]
        for i in 0..<200 { lines.append("Filler paragraph number \(i) with nothing useful in it at all.") }
        lines.append("Kerning adjusts the space between two letters.")
        lines += (0..<50).map { "More filler \($0) here." }
        let e = AskOnPage.excerpt(page: lines.joined(separator: "\n"), question: "What is kerning?", budget: 600)
        #expect(e.text.hasPrefix("Intro about fonts."))
        #expect(e.text.contains("Kerning adjusts the space"))
        #expect(e.text.contains("…"))
        #expect(e.text.count <= 640)
        #expect(!e.complete)
        #expect(AskOnPage.note(e)?.contains("% of it") == true)
    }

    @Test func quotesMustBeOnThePage() {
        let page = "Kerning is the process of adjusting the space between  two characters.\nOther text."
        let kept = AskOnPage.verifiedQuotes(["“Kerning is the process of adjusting the space between two characters.”",
                                             "Kerning is made up by the model and not on the page.",
                                             "kerning is the process of adjusting the space between two characters",
                                             "Short"], page: page)
        #expect(kept == ["Kerning is the process of adjusting the space between two characters"])
    }

    @Test func findTextIsTheQuotesStart() {
        #expect(AskOnPage.findText(for: "\"Short quote.\"") == "Short quote")
        let long = "Kerning is the process of adjusting the spacing between characters in a proportional font."
        let f = AskOnPage.findText(for: long)
        #expect(f.count <= 60)
        #expect(long.hasPrefix(f))
        #expect(!f.hasSuffix(" "))
    }

    @Test func promptCarriesHistory() {
        let p = AskOnPage.prompt(question: "and why?", title: "T", url: "https://a.b", excerpt: .init(text: "Body", fraction: 1),
                                 history: [.init(question: "q1", answer: "a1"), .init(question: "q2", answer: "a2"), .init(question: "q3", answer: "a3")])
        #expect(!p.contains("q1"))
        #expect(p.contains("Earlier question: q3"))
        #expect(p.hasSuffix("Question: and why?"))
    }

    @Test func fakeAnswerQuotesBestSentence() {
        let a = AskOnPage.fakeAnswer(page: "Fonts are nice. Kerning adjusts letter space. Bye now everyone.", question: "what is kerning?")
        #expect(a.quotes == ["Kerning adjusts letter space."])
    }
}
