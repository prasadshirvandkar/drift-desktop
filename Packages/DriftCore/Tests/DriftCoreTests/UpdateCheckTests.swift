import DriftCore
import Foundation
import Testing

struct UpdateCheckTests {
    typealias V = UpdateCheck.Version

    static let json = """
    {"tag_name":"v1.1.10","html_url":"https://github.com/prasadshirvandkar/drift-desktop/releases/tag/v1.1.10",
     "draft":false,"prerelease":false,"name":"Drift 1.1.10",
     "assets":[{"name":"Drift.dmg.sha256","browser_download_url":"https://example.invalid/sha"},
               {"name":"Drift.dmg","browser_download_url":"https://github.com/prasadshirvandkar/drift-desktop/releases/download/v1.1.10/Drift.dmg"}]}
    """

    @Test func parsesLatestRelease() throws {
        let r = try UpdateCheck.parse(Data(Self.json.utf8))
        #expect(r.tag == "v1.1.10")
        #expect(r.pageURL == "https://github.com/prasadshirvandkar/drift-desktop/releases/tag/v1.1.10")
        #expect(r.dmgURL == "https://github.com/prasadshirvandkar/drift-desktop/releases/download/v1.1.10/Drift.dmg")
        #expect(!r.draft && !r.prerelease)
        #expect(r.appVersion == V("1.1.10"))
    }

    @Test func parsesWithoutAssets() throws {
        let r = try UpdateCheck.parse(Data(#"{"tag_name":"v2.0.0","html_url":"https://x"}"#.utf8))
        #expect(r.dmgURL == nil)
        #expect(r.appVersion == V("2.0.0"))
    }

    @Test func rejectsGarbage() {
        #expect(throws: (any Error).self) { try UpdateCheck.parse(Data(#"{"message":"Not Found"}"#.utf8)) }
    }

    @Test func comparesVersions() throws {
        #expect(try #require(V("v1.1.10")) > #require(V("v1.1.9")))
        #expect(V("v1.1.4") == V("1.1.4"))
        #expect(V("1.2") == V("1.2.0"))
        #expect(try #require(V("2.0.0")) > #require(V("1.99.99")))
        #expect(try #require(V("1.2.0-beta.1")) < #require(V("1.2.0")))
        #expect(V("engine-140") == nil)
        #expect(V("") == nil)
        #expect(V("1.x") == nil)
    }

    @Test func preReleasesAndEngineTagsAreNotAppUpdates() {
        #expect(UpdateCheck.Release(tag: "v9.0.0", pageURL: "", prerelease: true).appVersion == nil)
        #expect(UpdateCheck.Release(tag: "v9.0.0", pageURL: "", draft: true).appVersion == nil)
        #expect(UpdateCheck.Release(tag: "v9.0.0-rc.1", pageURL: "").appVersion == nil)
        #expect(UpdateCheck.Release(tag: "engine-v9.0.0", pageURL: "").appVersion == nil)
        #expect(UpdateCheck.Release(tag: "engine-140.0.1", pageURL: "").appVersion == nil)
    }

    @Test func launchChecksOncePerDay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdateCheck.shouldCheck(.launch, enabled: true, lastCheck: nil, now: now))
        #expect(!UpdateCheck.shouldCheck(.launch, enabled: true, lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdateCheck.shouldCheck(.launch, enabled: true, lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
        #expect(!UpdateCheck.shouldCheck(.launch, enabled: false, lastCheck: nil, now: now))
        // A clock that went back doesn't stop checks for good.
        #expect(UpdateCheck.shouldCheck(.launch, enabled: true, lastCheck: now.addingTimeInterval(3600), now: now))
        #expect(UpdateCheck.shouldCheck(.manual, enabled: false, lastCheck: now, now: now))
    }

    @Test func outcomeAndSkippedVersion() {
        let r = UpdateCheck.Release(tag: "v1.1.5", pageURL: "https://x")
        #expect(UpdateCheck.outcome(current: "1.1.4", latest: r, skipped: nil, trigger: .launch) == .available(V("1.1.5")!, r))
        #expect(UpdateCheck.outcome(current: "1.1.5", latest: r, skipped: nil, trigger: .launch) == .upToDate)
        #expect(UpdateCheck.outcome(current: "1.1.6", latest: r, skipped: nil, trigger: .manual) == .upToDate)
        #expect(UpdateCheck.outcome(current: "1.1.4", latest: r, skipped: "1.1.5", trigger: .launch) == .upToDate)
        #expect(UpdateCheck.outcome(current: "1.1.4", latest: r, skipped: "v1.1.5", trigger: .manual) == .available(V("1.1.5")!, r))
        // A skipped older version doesn't hide a newer one.
        #expect(UpdateCheck.outcome(current: "1.1.4", latest: r, skipped: "1.1.4", trigger: .launch) == .available(V("1.1.5")!, r))
        #expect(UpdateCheck.outcome(current: "dev", latest: r, skipped: nil, trigger: .manual) == .upToDate)
    }

    @Test func settingsDefaultOnAndOldFilesDecode() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(s.checkForUpdates)
        #expect(s.skippedUpdateVersion == nil)
        #expect(s.lastUpdateCheck == nil)
        let off = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"checkForUpdates":false,"skippedUpdateVersion":"1.1.5"}"#.utf8))
        #expect(!off.checkForUpdates)
        #expect(off.skippedUpdateVersion == "1.1.5")
    }
}
