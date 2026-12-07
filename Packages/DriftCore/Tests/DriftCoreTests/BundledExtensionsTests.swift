import DriftCore
import Foundation
import Testing

/// uBlock Origin Lite, SponsorBlock, Return YouTube Dislike and Clean Links ship inside Drift.
struct BundledExtensionsTests {
    let all = ["sponsorblock", "clean-links", "ublock-origin-lite", "return-youtube-dislike"]

    @Test func everyBundledOneLoadsInNameOrder() {
        #expect(BundledExtensions.toLoad(bundled: all, installedIDs: []) ==
                ["clean-links", "return-youtube-dislike", "sponsorblock", "ublock-origin-lite"])
    }

    @Test func oneTheUserInstalledThemselvesIsNotLoadedTwice() {
        let loaded = BundledExtensions.toLoad(bundled: all, installedIDs: ["ddkjiahejlhfcafbddmgiahcphecmpfh", "other"])
        #expect(!loaded.contains("ublock-origin-lite"))
        #expect(loaded.contains("sponsorblock") && loaded.contains("clean-links"))
    }

    @Test func oneTurnedOffInSettingsDoesNotLoad() {
        let off = BundledExtensions.off(fromJSON: BundledExtensions.json(off: ["ublock-origin-lite"]))
        #expect(off == ["ublock-origin-lite"])
        #expect(BundledExtensions.toLoad(bundled: all, installedIDs: [], off: off) ==
                ["clean-links", "return-youtube-dislike", "sponsorblock"])
    }

    @Test func noFileTurnsNoneOff() {
        #expect(BundledExtensions.off(fromJSON: nil).isEmpty)
        #expect(BundledExtensions.off(fromJSON: Data("junk".utf8)).isEmpty)
    }

    @Test func settingsListsEveryBundledOne() {
        #expect(Set(BundledExtensions.all.map(\.folder)) == Set(all))
    }
}
