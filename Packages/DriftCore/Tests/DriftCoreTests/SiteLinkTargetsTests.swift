import DriftCore
import Foundation
import Testing

/// Help ▸ Release Notes, "Learn more" on the search-suggestions notice and on protected media each
/// open their own page, not the repository's front page (they all did after the rebrand).
struct SiteLinkTargetsTests {
    @Test func eachLinkHasItsOwnPage() {
        let pages = [SiteLinks.releaseNotes, SiteLinks.issues, SiteLinks.privacy, SiteLinks.protectedMedia]
        #expect(Set(pages).count == pages.count)
        #expect(!pages.contains(SiteLinks.repository))
        #expect(pages.allSatisfy { $0.hasPrefix(SiteLinks.repository + "/") })
    }

    @Test func theDocsTheyNameExist() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for link in [SiteLinks.privacy, SiteLinks.protectedMedia] {
            let path = String(link.dropFirst((SiteLinks.repository + "/blob/main/").count))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path), "\(path) is in the repository")
        }
    }
}
