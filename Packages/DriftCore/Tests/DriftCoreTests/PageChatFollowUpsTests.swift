import DriftCore
import Testing

struct PageChatFollowUpsTests {
    @Test func takesTheFollowUpsOffTheAnswer() {
        let text = "Kerning is spacing [1].\n\n<followups>\n- Who invented it?\n2. \"How is tracking different?\"\n\nWhat about **CSS**?\nA fourth\n</followups>"
        let (answer, followUps) = PageChat.splitFollowUps(text)
        #expect(answer == "Kerning is spacing [1].")
        #expect(followUps == ["Who invented it?", "How is tracking different?", "What about **CSS**?"])
        #expect(PageChat.splitFollowUps("No suggestions.") == ("No suggestions.", []))
        // A model that forgets to close the block.
        #expect(PageChat.splitFollowUps("A.\n<FOLLOWUPS>\nB?").followUps == ["B?"])
    }

    @Test func tagArrivingNeverShows() {
        #expect(PageChat.splitFollowUps("Answer.\n<follo", streaming: true) == ("Answer.", []))
        #expect(PageChat.splitFollowUps("Answer.\n<", streaming: true) == ("Answer.", []))
        // Half a question waits for its line to end.
        #expect(PageChat.splitFollowUps("Answer.\n<followups>\nWho inv", streaming: true) == ("Answer.", []))
        #expect(PageChat.splitFollowUps("Answer.\n<followups>\nWho invented it?\nHow", streaming: true) == ("Answer.", ["Who invented it?"]))
        // Done, a "<" at the end is the answer's.
        #expect(PageChat.splitFollowUps("a <").answer == "a <")
    }
}
