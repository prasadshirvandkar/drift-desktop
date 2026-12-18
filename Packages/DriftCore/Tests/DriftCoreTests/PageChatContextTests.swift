import DriftCore
import Foundation
import Testing

struct PageChatContextTests {
    typealias List = PageChatContextList<Int>

    @Test func startsWithTheTabInFront() {
        let l = List()
        #expect(l.items == [.current])
        #expect(l.resolved(front: 7) == [7])
        #expect(l.resolved(front: nil) == [])
    }

    @Test func addsInOrderWithoutDuplicates() {
        var l = List()
        do { let ok = l.add(.tab(2), front: 1); #expect(ok) }
        do { let ok = l.add(.tab(3), front: 1); #expect(ok) }
        do { let ok = l.add(.tab(2), front: 1); #expect(!ok) }
        // The tab in front is already there as .current.
        do { let ok = l.add(.tab(1), front: 1); #expect(!ok) }
        #expect(l.items == [.current, .tab(2), .tab(3)])
        #expect(l.resolved(front: 1) == [1, 2, 3])
        // Switching to an attached tab reads it once.
        #expect(l.resolved(front: 3) == [3, 2])
    }

    @Test func removeAllLeavesAGeneralQuestionAndAddsBack() {
        var l = List()
        l.add(.tab(2), front: 1)
        l.remove(.current)
        l.remove(.tab(2))
        #expect(l.isEmpty && l.resolved(front: 1) == [])
        // Picking the tab in front from the picker brings back .current.
        do { let ok = l.add(.tab(1), front: 1); #expect(ok) }
        #expect(l.items == [.current])
    }

    @Test func currentIsNotAddedOverItsOwnTab() {
        var l = List(items: [])
        l.add(.tab(4), front: nil)
        do { let ok = l.add(.current, front: 4); #expect(!ok) }
        do { let ok = l.add(.current, front: 5); #expect(ok) }
    }

    @Test func capsAtTheMostPages() {
        var l = List()
        for i in 10..<30 { l.add(.tab(i), front: 1) }
        #expect(l.items.count == PageChat.maximumPages && l.isFull)
    }

    @Test func pickerPutsTheFrontFirstFiltersAndSkipsAttached() {
        let tabs = [(id: 1, title: "Docs", url: "https://a.com"), (id: 2, title: "Mail", url: "https://mail.b.com"),
                    (id: 3, title: "News", url: "https://c.com")]
        var l = List(items: [])
        #expect(PageChat.pickerTabs(tabs, front: 3, query: "", attached: l) == [3, 1, 2])
        #expect(PageChat.pickerTabs(tabs, front: 3, query: "MA", attached: l) == [2])
        #expect(PageChat.pickerTabs(tabs, front: 3, query: "c.com", attached: l) == [3])
        l.add(.current, front: 3)
        l.add(.tab(1), front: 3)
        #expect(PageChat.pickerTabs(tabs, front: 3, query: "", attached: l) == [2])
    }

    @Test func mentionFindsTheAtQueryBeforeTheCaret() {
        let m = PageChat.mention(in: "compare @gith", caret: 13)
        #expect(m?.query == "gith" && m?.range == NSRange(location: 8, length: 5))
        #expect(PageChat.mention(in: "@", caret: 1)?.query == "")
        #expect(PageChat.mention(in: "mail me@x", caret: 9) == nil)
        #expect(PageChat.mention(in: "@a b", caret: 4) == nil)
        #expect(PageChat.mention(in: "hi", caret: 0) == nil)
    }

    @Test func combinedPagesAreLabelledInOrder() {
        let a = PageChat.Page(title: "One", url: "https://one.com", excerpt: .init(text: "Alpha.", fraction: 1))
        let b = PageChat.Page(title: "Two", url: "https://two.com", excerpt: .init(text: "(This tab is asleep, so its text couldn't be read.)", fraction: 1))
        let p = PageChat.prompt(pages: [a, b], history: [], question: "q")
        let one = p.range(of: "Title: One")!, two = p.range(of: "Title: Two")!
        #expect(one.lowerBound < two.lowerBound && p.contains("URL: https://two.com") && p.contains("asleep"))
        #expect(PageChat.instructions(pages: [a]) == PageChat.instructions)
    }

    @Test func noPagesIsAGeneralQuestion() {
        let history = [PageChat.Message(role: .user, text: "q1"), .init(role: .assistant, text: "a1")]
        #expect(PageChat.prompt(pages: [], history: [], question: "why?") == "User: why?")
        #expect(!PageChat.prompt(pages: [], history: history, question: "q2").contains("<webpage>"))
        let c = PageChat.conversation(pages: [], history: history, question: "q2")
        #expect(c[0].text == "q1" && c.last?.text == "q2")
        #expect(PageChat.instructions(pages: []) == PageChat.generalInstructions)
    }
}

struct PageChatFoldMotionTests {
    @Test func foldSettlesWithinASpringsTime() {
        #expect(PageChatMotion.foldDuration >= PageChatMotion.composerDuration && PageChatMotion.foldDuration <= 0.4)
    }
}
