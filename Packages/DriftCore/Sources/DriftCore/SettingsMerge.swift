import Foundation

/// Settings from another Mac's bundle, applied over this Mac's (#1723). An older Drift drops settings it doesn't know
/// when it writes its bundle, and decoding that file fills them with defaults: applied whole, it reset every setting
/// the older Mac never wrote. If decoding added keys, only the choices the file actually contains are taken; a
/// complete file still replaces this Mac's settings, so it can reset a choice or clear an optional value.
public enum SettingsMerge {
    public static func keepingOmitted(local: AppSettings, remote: AppSettings, remoteData: Data?) -> AppSettings {
        guard let remoteData,
              let sent = (try? JSONSerialization.jsonObject(with: remoteData)) as? [String: Any],
              var merged = fields(local), let r = fields(remote) else { return remote }
        // A complete file: every choice is the other Mac's.
        if Set(r.keys).isSubset(of: sent.keys) { return remote }
        for key in r.keys where sent[key] != nil {
            for k in together.first(where: { $0.contains(key) }) ?? [key] { merged[k] = r[k] }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return remote }
        return settings
    }

    /// Fields that hold one choice between them: 90 or 180 days is "thirtyDays" with autoArchiveDays (#278).
    static let together: [[String]] = [["autoArchive", "autoArchiveDays"]]

    private static func fields(_ settings: AppSettings) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(settings) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
