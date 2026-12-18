import Foundation

/// Drift's update check: it reads GitHub's latest release of prasadshirvandkar/drift-desktop and
/// only tells the user about a newer one. Nothing is downloaded or installed.
public enum UpdateCheck {
    /// The one request Drift makes: no query, no cookies, a generic User-Agent.
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/prasadshirvandkar/drift-desktop/releases/latest")!
    public static let userAgent = "Drift"
    /// An automatic check runs at launch when the last one is older than this.
    public static let interval: TimeInterval = 24 * 60 * 60

    /// What a release on GitHub says, the fields Drift reads.
    public struct Release: Equatable, Sendable {
        public var tag: String
        public var pageURL: String
        public var draft: Bool
        public var prerelease: Bool
        /// The Drift.dmg asset's download link, when the release has one.
        public var dmgURL: String?

        public init(tag: String, pageURL: String, draft: Bool = false, prerelease: Bool = false, dmgURL: String? = nil) {
            self.tag = tag
            self.pageURL = pageURL
            self.draft = draft
            self.prerelease = prerelease
            self.dmgURL = dmgURL
        }

        /// The app version this release is, or nil when it isn't an app release (a draft, a
        /// pre-release, an engine-* tag or a tag that isn't a version).
        public var appVersion: Version? {
            guard !draft, !prerelease, !tag.lowercased().hasPrefix("engine") else { return nil }
            guard let v = Version(tag), v.preRelease == nil else { return nil }
            return v
        }
    }

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String?
            let browser_download_url: String?
        }
        let tag_name: String
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?
    }

    /// GitHub's releases/latest JSON.
    public static func parse(_ data: Data) throws -> Release {
        let p = try JSONDecoder().decode(Payload.self, from: data)
        let dmg = p.assets?.first { $0.name == "Drift.dmg" }?.browser_download_url
        return Release(tag: p.tag_name, pageURL: p.html_url, draft: p.draft ?? false,
                       prerelease: p.prerelease ?? false, dmgURL: dmg)
    }

    /// A semantic version: "v1.1.10", "1.2", "1.2.0-beta.1".
    public struct Version: Comparable, CustomStringConvertible, Sendable {
        public var parts: [Int]
        public var preRelease: String?

        public init?(_ string: String) {
            var s = string.trimmingCharacters(in: .whitespaces)
            if s.first == "v" || s.first == "V" { s.removeFirst() }
            let pieces = s.split(separator: "-", maxSplits: 1)
            guard let core = pieces.first, !core.isEmpty else { return nil }
            var nums: [Int] = []
            for c in core.split(separator: ".", omittingEmptySubsequences: false) {
                guard let n = Int(c), n >= 0 else { return nil }
                nums.append(n)
            }
            guard !nums.isEmpty, nums.count <= 4 else { return nil }
            parts = nums
            preRelease = pieces.count > 1 ? String(pieces[1]) : nil
        }

        public var description: String {
            parts.map(String.init).joined(separator: ".") + (preRelease.map { "-\($0)" } ?? "")
        }

        public static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }

        public static func < (a: Version, b: Version) -> Bool {
            for i in 0..<max(a.parts.count, b.parts.count) {
                let x = i < a.parts.count ? a.parts[i] : 0
                let y = i < b.parts.count ? b.parts[i] : 0
                if x != y { return x < y }
            }
            // 1.2.0-beta < 1.2.0.
            switch (a.preRelease, b.preRelease) {
            case (nil, nil), (nil, _?): return false
            case (_?, nil): return true
            case let (x?, y?): return x.compare(y, options: .numeric) == .orderedAscending
            }
        }
    }

    /// Why a check runs.
    public enum Trigger: Sendable { case launch, manual }

    /// An automatic check runs at launch when it is turned on and the last was over 24 h ago (or
    /// never ran); a manual one always runs.
    public static func shouldCheck(_ trigger: Trigger, enabled: Bool, lastCheck: Date?, now: Date) -> Bool {
        switch trigger {
        case .manual: return true
        case .launch:
            guard enabled else { return false }
            guard let lastCheck else { return true }
            return now.timeIntervalSince(lastCheck) > interval || lastCheck > now
        }
    }

    /// What a check comes to.
    public enum Outcome: Equatable, Sendable {
        /// A newer app version: tell the user.
        case available(Version, Release)
        /// Nothing newer (or the newer one was skipped, on an automatic check).
        case upToDate
    }

    /// The newest release against the running version. An automatic check stays quiet about a
    /// version the user skipped; a manual one still shows it.
    public static func outcome(current: String, latest: Release, skipped: String?, trigger: Trigger) -> Outcome {
        guard let latestVersion = latest.appVersion, let running = Version(current), running < latestVersion else {
            return .upToDate
        }
        if trigger == .launch, let skipped, let s = Version(skipped), s == latestVersion { return .upToDate }
        return .available(latestVersion, latest)
    }
}
