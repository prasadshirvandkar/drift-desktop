import DriftCore
import Testing

/// Address bar resting label: host + contextual page name, full path only when asked.
struct ContextualAddressTests {
    @Test func showsHostAndPageTitle() {
        let d = ContextualAddress.display(
            url: "https://cursor.com/projects/bc-edbec2de/bc-eb48b873",
            title: "Cursor Agent - Turn your ideas into code")
        #expect(d.primary == "cursor.com")
        #expect(d.secondary == " / Cursor Agent - Turn your ideas into code")
        #expect(d.label == "cursor.com / Cursor Agent - Turn your ideas into code")
    }

    @Test func dropsWWWFromTheHost() {
        let d = ContextualAddress.display(url: "https://www.example.com/docs/a", title: "Docs")
        #expect(d.primary == "example.com")
        #expect(d.secondary == " / Docs")
    }

    @Test func hidesATitleThatIsJustTheHost() {
        let d = ContextualAddress.display(url: "https://example.com/a", title: "example.com")
        #expect(d.primary == "example.com")
        #expect(d.secondary.isEmpty)
    }

    @Test func hidesEmptyAndNewTabTitles() {
        #expect(ContextualAddress.display(url: "https://example.com/", title: "").secondary.isEmpty)
        #expect(ContextualAddress.display(url: "https://example.com/", title: "New Tab").secondary.isEmpty)
        #expect(ContextualAddress.display(url: "https://example.com/", title: "  ").secondary.isEmpty)
    }

    @Test func showFullURLUsesThePathInsteadOfTheTitle() {
        let d = ContextualAddress.display(
            url: "https://cursor.com/projects/abc/def",
            title: "Cursor Agent - Turn your ideas into code",
            showFullURL: true)
        #expect(d.primary == "cursor.com")
        #expect(d.secondary == "/projects/abc/def")
    }

    @Test func pagesWithoutAHostKeepAShortHumanLabel() {
        let d = ContextualAddress.display(url: "about:blank", title: "New Tab")
        #expect(d.primary == "about:blank")
        #expect(d.secondary.isEmpty)
    }

    @Test func contextualTitleHelperRejectsDuplicates() {
        #expect(ContextualAddress.contextualTitle("Example", host: "example.com", url: "https://example.com/") == "Example")
        #expect(ContextualAddress.contextualTitle("example.com", host: "example.com", url: "https://example.com/") == nil)
        #expect(ContextualAddress.contextualTitle("https://example.com/a", host: "example.com",
                                                  url: "https://example.com/a") == nil)
    }
}
