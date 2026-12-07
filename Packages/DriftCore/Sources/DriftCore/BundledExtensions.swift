import Foundation

/// Extensions Drift ships inside the app (Contents/Resources/extensions/<folder>), loaded in every
/// profile with --load-extension next to the user's own. Each has its own switch in Settings ▸
/// Extensions (built-in-extensions.json keeps the ones turned off), read when Drift starts. A built-in
/// one is also left out while the user has the same extension installed themselves (Chrome Web
/// Store, or an Arc/Dia import), so it never runs twice.
public enum BundledExtensions {
    public struct Info: Sendable, Identifiable {
        public let folder: String
        public let name: String
        public let detail: String
        /// The Chrome Web Store ID of the same extension, if it has one there.
        public let webStoreID: String?
        public var id: String { folder }
    }

    /// In the order Settings lists them.
    public static let all: [Info] = [
        Info(folder: "ublock-origin-lite", name: "uBlock Origin Lite",
             detail: "Blocks ads and trackers on every site. Chromium applies its rules itself, so pages don’t slow down.",
             webStoreID: "ddkjiahejlhfcafbddmgiahcphecmpfh"),
        Info(folder: "sponsorblock", name: "SponsorBlock",
             detail: "Skips sponsor segments, intros and reminders in YouTube videos. Runs only on YouTube.",
             webStoreID: "mnjggcdmjocbbbhaepdhchncahnbgone"),
        Info(folder: "return-youtube-dislike", name: "Return YouTube Dislike",
             detail: "Shows dislike counts on YouTube again. Runs only on YouTube.",
             webStoreID: "gebbhagfogifgggkldgodflihgfeippi"),
        Info(folder: "clean-links", name: "Clean Links",
             detail: "Removes tracking parameters such as utm_source and fbclid from links before they load.",
             webStoreID: nil),
    ]

    /// The bundled folders to load, in name order: every one with a manifest, except those turned off
    /// (`off`) and those whose Web Store ID is among `installedIDs` (the profiles' Extensions/<id>
    /// folders and the user's own extension folders).
    public static func toLoad(bundled: [String], installedIDs: Set<String>, off: Set<String> = []) -> [String] {
        bundled.sorted().filter { folder in
            if off.contains(folder) { return false }
            guard let id = all.first(where: { $0.folder == folder })?.webStoreID else { return true }
            return !installedIDs.contains(id)
        }
    }

    /// built-in-extensions.json: `{"off": [folder, …]}`. A missing or unreadable file turns none off.
    public static func off(fromJSON data: Data?) -> Set<String> {
        guard let data, let obj = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [] }
        return Set(obj["off"] ?? [])
    }

    public static func json(off: Set<String>) -> Data {
        (try? JSONEncoder().encode(["off": off.sorted()])) ?? Data()
    }
}
