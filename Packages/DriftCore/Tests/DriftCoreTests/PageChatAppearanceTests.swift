import DriftCore
import Foundation
import Testing

struct PageChatAppearanceTests {
    @Test func stepsThroughTheSizes() {
        var a = PageChatAppearance()
        #expect(a.textSize == 13 && a.isDefault)
        a = a.bigger()
        #expect(a.textSize == 14 && !a.isDefault)
        a = a.bigger().bigger().bigger().bigger().bigger().bigger()
        #expect(a.textSize == 20 && !a.canGrow && a.bigger() == a)
        a = PageChatAppearance(textSize: 11)
        #expect(!a.canShrink && a.smaller() == a && a.bigger().textSize == 12)
    }

    @Test func scalesFromTheChatsOwnSizes() {
        let big = PageChatAppearance(textSize: 18)
        #expect(big.size(13) == 18)
        #expect(big.size(12) == 16.5)
        #expect(big.size(17) == 23.5)
        #expect(PageChatAppearance().size(12) == 12)
    }

    @Test func spacingLoosensAndScales() {
        let compact = PageChatAppearance(spacing: .compact), relaxed = PageChatAppearance(spacing: .relaxed)
        #expect(compact.lineSpacing < PageChatAppearance().lineSpacing && PageChatAppearance().lineSpacing < relaxed.lineSpacing)
        #expect(compact.paragraphSpacing < relaxed.paragraphSpacing)
        #expect(compact.messageSpacing < relaxed.messageSpacing)
        #expect(PageChatAppearance(textSize: 20, spacing: .relaxed).paragraphSpacing > relaxed.paragraphSpacing)
    }

    @Test func savesAndLoadsForgivingly() throws {
        let a = PageChatAppearance(textSize: 16, font: .serif, spacing: .relaxed)
        #expect(PageChatAppearance.load(try JSONEncoder().encode(a)) == a)
        // Nothing saved, something unreadable, or an older or newer file: the chat's own look, or
        // what of it can be read.
        #expect(PageChatAppearance.load(nil) == PageChatAppearance())
        #expect(PageChatAppearance.load(Data("nonsense".utf8)) == PageChatAppearance())
        #expect(PageChatAppearance.load(Data(#"{"textSize": 17.2, "font": "comic"}"#.utf8)) == PageChatAppearance(textSize: 18))
        #expect(PageChatAppearance.load(Data(#"{"spacing": "compact"}"#.utf8)) == PageChatAppearance(spacing: .compact))
        #expect(PageChatAppearance(textSize: 99).textSize == 20)
    }
}
