import Foundation

/// Folders of deleted profiles, removed before Chromium starts (it keeps a loaded
/// profile's files open for the rest of the session).
enum ProfileCleanup {
    private static var file: JSONStore<[String]> { JSONStore("deleted-profiles.json") }

    static func schedule(_ directoryName: String) {
        file.saveNow(Array(Set(file.load(or: { [] }) + [directoryName])))
    }

    /// Told each folder name removed (WebKit's data for that profile goes too).
    nonisolated(unsafe) static var removed: ((String) -> Void)?

    /// Call before Chromium initializes.
    static func run() {
        let names = file.load(or: { [] })
        guard !names.isEmpty else { return }
        for name in names where name.hasPrefix("Profile ") {
            try? FileManager.default.removeItem(at: AppPaths.chromiumCache.appendingPathComponent(name, isDirectory: true))
            removed?(name)
        }
        file.saveNow([])
    }
}

enum AppPaths {
    static let supportDir: URL = {
        // DRIFT_DATA_DIR runs a second, independent Drift (testing next to the installed one).
        // Finder launches have no shell environment. The dev bundle must still stay
        // out of the signed application's profile when opened directly.
        // "Drift Native": the Electron Drift keeps "Drift" (its own format) while both are installed.
        let folder = Bundle.main.bundleIdentifier == "dev.drift.native.dev" ? "Drift Native Dev" : "Drift Native"
        let base = ProcessInfo.processInfo.environment["DRIFT_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()
    static var chromiumCache: URL { supportDir.appendingPathComponent("Chromium", isDirectory: true) }
    static var favicons: URL {
        let u = supportDir.appendingPathComponent("Favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var log: URL { supportDir.appendingPathComponent("chromium.log") }
    static func file(_ name: String) -> URL { supportDir.appendingPathComponent(name) }
}

/// Where every JSONStore encodes and writes, one file at a time and in call order. Off the
/// main thread, which is also Chromium's UI thread: encoding a 2000-entry archive.json
/// took ~30 ms there, two to four dropped frames after every tab switch.
private let persistenceQueue = DispatchQueue(label: "dev.drift.native.persistence", qos: .utility)

/// The latest save asked of each file, by any JSONStore on it. A debounced write still pending
/// when a newer one is asked (by a store since released and replaced, say, a sync reload or the
/// next launch's composition) is dropped, so a released store can't put its older copy back.
private final class SaveGenerations: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: [String: UInt64] = [:]
    func next(_ path: String) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        let n = (latest[path] ?? 0) &+ 1
        latest[path] = n
        return n
    }
    func isLatest(_ n: UInt64, _ path: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return latest[path] == n
    }
}
private let saveGenerations = SaveGenerations()

/// One JSON file, loaded once, saved with a short debounce. Writes are atomic
/// and the previous version is kept as `<name>.bak`, which is what Arc does
/// with its timestamped Storable*.json copies, minus the pile-up.
final class JSONStore<T: Codable> {
    let url: URL
    private var pending: DispatchWorkItem?
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(_ name: String) { url = AppPaths.file(name) }

    func load(or fallback: () -> T) -> T {
        guard let data = try? Data(contentsOf: url) else { return fallback() }
        do { return try Perf.time(.jsonLoad) { try decoder.decode(T.self, from: data) } } catch {
            // Corrupt file: keep it aside for forensics and start fresh.
            DriftLog.fault("\(url.lastPathComponent) unreadable, set aside as .corrupt: \(error)")
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("corrupt"))
            return fallback()
        }
    }

    func save(_ value: T, delay: TimeInterval = 0.4) {
        pending?.cancel()
        // Strong: a store released before the debounce fires still writes, unless a newer save
        // of the same file came since (SaveGenerations).
        let generation = saveGenerations.next(url.path)
        let item = DispatchWorkItem { [self] in
            guard saveGenerations.isLatest(generation, url.path) else { return }
            write(value)
        }
        pending = item
        persistenceQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Writes before returning (quit, launch-time bookkeeping), after any write in flight.
    func saveNow(_ value: T) {
        pending?.cancel()
        pending = nil
        _ = saveGenerations.next(url.path)
        persistenceQueue.sync { write(value) }
    }

    private func write(_ value: T) {
        let started = Perf.now()
        defer { Perf.time(.jsonSave, ms: Perf.ms(since: started)) }
        let data: Data
        do { data = try encoder.encode(value) } catch {
            DriftLog.fault("\(url.lastPathComponent) not saved, encoding failed: \(error)")
            return
        }
        let fm = FileManager.default
        let bak = url.appendingPathExtension("bak")
        if fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        do {
            try data.write(to: url, options: .atomic)
            Perf.count(.fileSaved, url.lastPathComponent)
        } catch {
            DriftLog.fault("\(url.lastPathComponent) not saved: \(error.localizedDescription)")
        }
    }
}
