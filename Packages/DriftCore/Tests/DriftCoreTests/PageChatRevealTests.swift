import DriftCore
import Testing

struct PageChatRevealTests {
    @Test func revealsAtAnEvenPaceThatKeepsUp() {
        var r = PageChatReveal()
        r.receive(9)
        r.step(1 / 60.0)
        // A short burst: the minimum pace, 1.5 characters a frame.
        #expect(r.count == 1)
        // A long burst: it keeps within maximumLag of the text that came.
        r.receive(600)
        var t = 0.0
        while !r.caughtUp, t < 2 { r.step(1 / 60.0); t += 1 / 60.0 }
        #expect(r.caughtUp)
        #expect(t <= PageChatReveal.maximumLag + 0.02)
        #expect(!r.done)
    }

    @Test func finishingCatchesUpFasterThenStopsAnimating() {
        var r = PageChatReveal()
        r.receive(400, finished: true)
        var t = 0.0
        while !r.caughtUp { r.step(1 / 60.0); t += 1 / 60.0 }
        #expect(t <= PageChatReveal.finishLag + 0.02)
        #expect(r.fading > 0)
        // The last characters finish fading in, then nothing is left to draw.
        r.step(PageChatReveal.fadeDuration)
        #expect(r.fading == 0 && r.done)
    }

    @Test func fadeCoversTheNewestCharacters() {
        var r = PageChatReveal()
        r.receive(1_000)
        r.step(1 / 60.0)
        // Fast text fades over more characters than slow text, for the same fade time.
        let fast = r.fading
        var slow = PageChatReveal()
        slow.receive(10)
        slow.step(1 / 60.0)
        #expect(fast > slow.fading && slow.fading >= 1)
        #expect(fast <= r.count)
    }

    @Test func catchUpShowsEverything() {
        var r = PageChatReveal()
        r.receive(50, finished: true)
        r.catchUp()
        #expect(r.count == 50 && r.done)
        // A shorter text (a new answer) never shows more than it has.
        r.receive(10)
        #expect(r.count == 10)
    }
}
