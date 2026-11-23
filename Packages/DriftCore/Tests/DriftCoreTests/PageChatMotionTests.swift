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

    @Test func contentShowsOnlyOnceThereIsRoom() {
        #expect(PageChatMotion.contentAlpha(width: 0, full: 380) == 0)
        #expect(PageChatMotion.contentAlpha(width: 380 * 0.3, full: 380) == 0)
        #expect(PageChatMotion.contentAlpha(width: 380 * 0.6, full: 380) == 0.5)
        #expect(PageChatMotion.contentAlpha(width: 380, full: 380) == 1)
    }

    @Test func phases() {
        #expect(PageChat.Phase.reading.status == "Reading the page…")
        #expect(PageChat.Phase.thinking.status == "Thinking…")
        #expect(PageChat.Phase.answering.status == nil)
        #expect(PageChat.Phase.answering.inProgress && !PageChat.Phase.failed.inProgress)
    }

    @Test func readingStepSaysWhatWasRead() {
        let whole = PageChat.Page(title: "Kerning", url: nil, excerpt: .init(text: "x", fraction: 1))
        #expect(PageChat.readingStep(whole) == "Read “Kerning”")
        let part = PageChat.Page(title: nil, url: nil, excerpt: .init(text: "x", fraction: 0.42), selection: " pick ")
        #expect(PageChat.readingStep(part) == "Read 42% of the page and your selection")
        let long = PageChat.Page(title: String(repeating: "a", count: 80), url: nil, excerpt: .init(text: "x", fraction: 1))
        #expect(PageChat.readingStep(long).count == "Read “”".count + 48)
    }
}
