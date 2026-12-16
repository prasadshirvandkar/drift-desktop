import DriftCore
import Foundation
import Testing

/// Settings from an older Mac's bundle don't reset the choices it never wrote (#1723).
struct SettingsMergeTests {
    @Test func olderBundleCannotResetFieldsItNeverWrote() throws {
        var local = AppSettings()
        local.newTabsAtTop = false
        local.folderPreviews = false
        local.autoArchive = .ninetyDays
        let data = Data(#"{"warnBeforeQuitting":true,"autoArchive":"thirtyDays"}"#.utf8)
        let remote = try JSONDecoder().decode(AppSettings.self, from: data)
        let result = SettingsMerge.keepingOmitted(local: local, remote: remote, remoteData: data)
        #expect(!result.newTabsAtTop)
        #expect(!result.folderPreviews)
        #expect(result.warnBeforeQuitting)
        #expect(result.autoArchive == .thirtyDays)
    }

    @Test func currentBundleReplacesEverything() throws {
        var local = AppSettings()
        local.newTabsAtTop = false
        let remote = AppSettings()
        let data = try JSONEncoder().encode(remote)
        #expect(SettingsMerge.keepingOmitted(local: local, remote: remote, remoteData: data).newTabsAtTop)
    }

    @Test func noFileMeansTheRemoteWhole() {
        var local = AppSettings()
        local.newTabsAtTop = false
        #expect(SettingsMerge.keepingOmitted(local: local, remote: AppSettings(), remoteData: nil).newTabsAtTop)
    }
}
