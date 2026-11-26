import AppKit

/// Drift's trackpad haptics, all through here (HapticCue says when and why): Settings ▸ Tabs ▸
/// "Haptic feedback" turns them off (and "…when reordering" a drag's), a cue too soon after the
/// same one is dropped, and each plays with its pattern at once or when the frame showing its
/// result is drawn. Where nothing can play them (a mouse, a trackpad without Force Touch, no
/// finger on it) macOS plays nothing: there's nothing to check first.
@MainActor
enum Haptics {
    /// Settings ▸ Tabs: haptics on, and on for reordering (AppDelegate sets it).
    static var settings: () -> (enabled: Bool, reordering: Bool, strength: HapticStrength) = { (true, true, .medium) }
    private static var gate = HapticGate()

    static func play(_ cue: HapticCue) {
        let s = settings()
        guard gate.allow(cue, at: ProcessInfo.processInfo.systemUptime, enabled: s.enabled, reordering: s.reordering) else { return }
        // A test copy says which cue played, for its scenarios, and never moves the real trackpad.
        if HitchMonitor.background {
            DriftLog.note("haptic \(cue.rawValue)")
            return
        }
        // The trackpad's actuator, at the strength picked (TrackpadActuator); else macOS's own.
        if TrackpadActuator.actuate(s.strength.actuation(firm: cue.isFirm)) { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch cue.pattern {
        case .alignment: pattern = .alignment
        case .levelChange: pattern = .levelChange
        case .generic: pattern = .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: cue.waitsForDraw ? .drawCompleted : .now)
    }
}
