import Foundation

/// `Perf/session.open`: made once Chromium has started, removed when Drift quits normally. Found
/// at the next launch, it means that session ended without quitting: a crash, a force quit,
/// `kill -9` or the Mac losing power.
public struct PerfSessionMarker: Codable, Equatable, Sendable {
    public var id: String
    public var launch: Int
    public var startedAt: Date
    public var pid: Int32
    public var driftVersion: String

    public init(id: String, launch: Int, startedAt: Date, pid: Int32, driftVersion: String) {
        self.id = id
        self.launch = launch
        self.startedAt = startedAt
        self.pid = pid
        self.driftVersion = driftVersion
    }

    private enum CodingKeys: String, CodingKey { case id, launch, startedAt, pid, driftVersion, craVersion }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        launch = try c.decode(Int.self, forKey: .launch)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        pid = try c.decode(Int32.self, forKey: .pid)
        driftVersion = try c.decodeIfPresent(String.self, forKey: .driftVersion)
            ?? c.decode(String.self, forKey: .craVersion)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(launch, forKey: .launch)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(pid, forKey: .pid)
        try c.encode(driftVersion, forKey: .driftVersion)
    }
}

/// The session before this one, as this launch found it.
public struct PerfPreviousSession: Codable, Equatable, Sendable {
    public var id: String
    public var launch: Int
    public var startedAt: Date
    public var driftVersion: String
    /// Ended without quitting (its marker was still there).
    public var abnormal: Bool
    /// When it quit; nil after an abnormal end.
    public var endedAt: Date?

    public init(id: String, launch: Int, startedAt: Date, driftVersion: String, abnormal: Bool, endedAt: Date?) {
        self.id = id
        self.launch = launch
        self.startedAt = startedAt
        self.driftVersion = driftVersion
        self.abnormal = abnormal
        self.endedAt = endedAt
    }

    private enum CodingKeys: String, CodingKey { case id, launch, startedAt, driftVersion, craVersion, abnormal, endedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        launch = try c.decode(Int.self, forKey: .launch)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        driftVersion = try c.decodeIfPresent(String.self, forKey: .driftVersion)
            ?? c.decode(String.self, forKey: .craVersion)
        abnormal = try c.decode(Bool.self, forKey: .abnormal)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(launch, forKey: .launch)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(driftVersion, forKey: .driftVersion)
        try c.encode(abnormal, forKey: .abnormal)
        try c.encodeIfPresent(endedAt, forKey: .endedAt)
    }
}

/// When Drift records and when it writes (GitHub #91).
public enum PerfSessionRules {
    /// Settings ▸ Performance ▸ "Record performance", unless `DRIFT_PERF=0` turns it off for a
    /// development run.
    public static func recording(setting: Bool, environment: [String: String]) -> Bool {
        environment["DRIFT_PERF"] != "0" && setting
    }

    /// Only the Drift that owns the data folder writes, like DriftLog's rotation: a second launch
    /// that hands its URLs over and quits must not replace the running one's files.
    public static func writesFiles(owner: Bool, recording: Bool) -> Bool { owner && recording }

    /// The session before this one: the marker it left (abnormal), else the one history recorded
    /// as quitting normally, else none (the first launch, or recording was off).
    public static func previous(marker: PerfSessionMarker?, history: PerfHistory) -> PerfPreviousSession? {
        if let m = marker {
            return PerfPreviousSession(id: m.id, launch: m.launch, startedAt: m.startedAt, driftVersion: m.driftVersion, abnormal: true, endedAt: nil)
        }
        return history.lastSession
    }
}
