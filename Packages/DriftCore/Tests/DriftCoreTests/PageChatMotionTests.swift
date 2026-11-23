import DriftCore
import Testing

struct PageChatMotionTests {
    @Test func panelEasesOutAndReduceMotionJumps() {
        let start = PageChatMotion.panelWidth(from: 0, to: 380, at: 0, reduceMotion: false)
        let early = PageChatMotion.panelWidth(from: 0, to: 380, at: PageChatMotion.panelDuration * 0.25, reduceMotion: false)
        let end = PageChatMotion.panelWidth(from: 0, to: 380, at: PageChatMotion.panelDuration, reduceMotion: false)
        #expect(abs(start) < 0.01)
        // Ease-out: more than a quarter of the way after a quarter of the time.
        #expect(early > 380 * 0.4 && early < 380)
        #expect(abs(end - 380) < 0.5)
        // Never past the end (no overshoot), both ways.
        for i in 0...20 {
            let t = PageChatMotion.panelDuration * Double(i) / 20
            #expect(PageChatMotion.panelWidth(from: 380, to: 0, at: t, reduceMotion: false) >= -0.01)
            #expect(PageChatMotion.panelWidth(from: 0, to: 380, at: t, reduceMotion: false) <= 380.01)
        }
        #expect(PageChatMotion.panelWidth(from: 0, to: 380, at: 0, reduceMotion: true) == 380)
        #expect(PageChatMotion.duration(0.2, reduceMotion: true) == 0)
        #expect(PageChatMotion.duration(0.2, reduceMotion: false) == 0.2)
    }

    @Test func phases() {
        #expect(PageChat.Phase.reading.status == "Reading the page…")
        #expect(PageChat.Phase.thinking.status == "Thinking…")
        #expect(PageChat.Phase.answering.status == nil)
        #expect(PageChat.Phase.answering.inProgress && !PageChat.Phase.failed.inProgress)
        let ended: [PageChat.Phase] = [.done, .stopped, .failed], going: [PageChat.Phase] = [.reading, .thinking, .answering]
        for p in ended { #expect(p.canAnswerAgain) }
        for p in going { #expect(!p.canAnswerAgain) }
    }

    @Test func readingStepSaysWhatWasRead() {
        let whole = PageChat.Page(title: "Kerning", url: nil, excerpt: .init(text: "x", fraction: 1))
        #expect(PageChat.readingStep(whole) == "Read “Kerning”")
        let part = PageChat.Page(title: nil, url: nil, excerpt: .init(text: "x", fraction: 0.42), selection: " pick ")
        #expect(PageChat.readingStep(part) == "Read 42% of the page and your selection")
        let long = PageChat.Page(title: String(repeating: "a", count: 80), url: nil, excerpt: .init(text: "x", fraction: 1))
        #expect(PageChat.readingStep(long).count == "Read “”".count + 48)
    }

    @Test func severalTabs() {
        func page(_ t: String?) -> PageChat.Page { .init(title: t, url: nil, excerpt: .init(text: "x", fraction: 0.5)) }
        #expect(PageChat.readingStep([page("A")]) == "Read 50% of “A”")
        #expect(PageChat.readingStep([page("A"), page(nil)]) == "Read “A” and a page")
        #expect(PageChat.readingStep([page("A"), page("B"), page("C"), page("D")]) == "Read “A”, “B” and 2 more")
        #expect(PageChat.otherTabsNote(0) == nil && PageChat.otherTabsNote(1) == "and 1 other tab" && PageChat.otherTabsNote(3) == "and 3 other tabs")
        #expect(PageChat.budget(onDevice: false, pages: 3) == 20_000)
        #expect(PageChat.budget(onDevice: true, pages: 20) == 1_000)
        #expect(PageChat.budget(onDevice: true, pages: 1) == PageChat.budget(onDevice: true))
    }
}
