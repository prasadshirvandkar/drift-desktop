import AppKit
import DriftCEF
import DriftCore

/// Settings ▸ Privacy ▸ "Block ads and trackers", fed by the lists ad blockers use: EasyList,
/// EasyPrivacy and Peter Lowe's. Their licences don't let Drift ship them, so they're downloaded
/// on first use into Application Support/Drift/filters and refreshed weekly. Their whole-domain
/// rules join the bundled list in the engine's blocker; their element hiding rules hide the boxes
/// a blocked ad leaves empty, applied as each page loads. Until a download lands (or offline), the
/// bundled list blocks on its own and nothing is hidden.
@MainActor
final class FilterLists {
    static let shared = FilterLists()

    static let sources: [(name: String, url: String)] = [
        ("easylist", "https://easylist.to/easylist/easylist.txt"),
        ("easyprivacy", "https://easylist.to/easylist/easyprivacy.txt"),
        ("peterlowe", "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=nohtml&showintro=0&mimetype=plaintext"),
    ]
    static let refreshAfter: TimeInterval = 7 * 24 * 3600

    private(set) var list = FilterList()
    private var loading = false
    private var dir: URL { AppPaths.supportDir.appendingPathComponent("filters", isDirectory: true) }

    /// At launch and whenever blocking is turned on: what's on disk now, then a refresh if it's old.
    func start(bundledDomains: String?) {
        guard !loading else { return }
        loading = true
        let dir = dir, sources = Self.sources
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let stale = sources.filter { s in
                let f = dir.appendingPathComponent(s.name + ".txt")
                let age = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow }
                return age.map { $0 > Self.refreshAfter } ?? true
            }
            // What's there already first, so a slow network never leaves pages unhidden.
            await Self.install(dir: dir, sources: sources, bundled: bundledDomains)
            guard !stale.isEmpty else { await MainActor.run { FilterLists.shared.loading = false }; return }
            var fetched = 0
            for s in stale {
                guard let url = URL(string: s.url) else { continue }
                var req = URLRequest(url: url, timeoutInterval: 60)
                req.setValue("Drift", forHTTPHeaderField: "User-Agent")
                guard let (data, response) = try? await URLSession.shared.data(for: req),
                      (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1000 else { continue }
                try? data.write(to: dir.appendingPathComponent(s.name + ".txt"), options: .atomic)
                fetched += 1
            }
            if fetched > 0 { await Self.install(dir: dir, sources: sources, bundled: bundledDomains) }
            await MainActor.run { FilterLists.shared.loading = false }
        }
    }

    /// Parses the lists on disk and hands their domains, with the bundled ones, to the engine.
    nonisolated private static func install(dir: URL, sources: [(name: String, url: String)], bundled: String?) async {
        var list = FilterList()
        var any = false
        for s in sources {
            guard let text = try? String(contentsOf: dir.appendingPathComponent(s.name + ".txt"), encoding: .utf8) else { continue }
            list.add(text)
            any = true
        }
        guard any else { return }
        var domains = list.domains
        if let bundled, let text = try? String(contentsOfFile: bundled, encoding: .utf8) {
            var b = FilterList(); b.add(text); domains.formUnion(b.domains)
        }
        let merged = dir.appendingPathComponent("merged-domains.txt")
        try? domains.sorted().joined(separator: "\n").write(to: merged, atomically: true, encoding: .utf8)
        let hide = list.genericHide.count
        await MainActor.run {
            FilterLists.shared.list = list
            DriftCEFRuntime.loadBlockedDomains(fromFile: merged.path) { n in
                DriftLog.note("ad blocking: \(n) domains, \(hide) hiding rules from the downloaded filter lists")
            }
        }
    }

    /// A page loaded: hide what the lists say is an ad box on its site. Top frame only.
    func apply(_ browser: DriftBrowser, url: String, enabled: Bool) {
        guard enabled, let u = URL(string: url), ["http", "https"].contains(u.scheme ?? ""), let host = u.host else { return }
        let selectors = list.hidingSelectors(forHost: host)
        guard !selectors.isEmpty else { return }
        // Grouped so one rule the page's CSS engine rejects only drops its own group.
        var css = ""
        var i = 0
        while i < selectors.count {
            css += selectors[i..<min(i + 40, selectors.count)].joined(separator: ",\n") + "{display:none!important}\n"
            i += 40
        }
        guard let json = try? JSONSerialization.data(withJSONObject: [css]), let arg = String(data: json, encoding: .utf8) else { return }
        let js = "(c => { let s = document.getElementById('__drift-adhide'); if (!s) { s = document.createElement('style'); s.id = '__drift-adhide'; (document.head || document.documentElement).appendChild(s); } s.textContent = c; })(\(arg)[0])"
        let p: [String: Any] = ["expression": js, "returnByValue": true]
        guard let pd = try? JSONSerialization.data(withJSONObject: p), let params = String(data: pd, encoding: .utf8) else { return }
        browser.evaluate(inIsolatedWorld: PageScript.world, params: params) { _, _ in }
    }
}
