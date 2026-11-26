import DriftCore
import Testing

/// Drift's trackpad haptics: when a cue plays, and what keeps it from repeating (HapticCue).
struct HapticCueTests {
    /// Off means off; a drag's cues also need "Haptic feedback when reordering".
    @Test func settingsGate() {
        var gate = HapticGate()
        let r1 = gate.allow(.splitSnap, at: 0, enabled: false, reordering: true)
        #expect(!r1)
        let r2 = gate.allow(.drop, at: 0, enabled: true, reordering: false)
        #expect(!r2)
        let r3 = gate.allow(.splitSnap, at: 0, enabled: true, reordering: false)
        #expect(r3)
        let r4 = gate.allow(.drop, at: 0, enabled: true, reordering: true)
        #expect(r4)
    }

    /// The same cue again too soon is dropped; another cue isn't held up by it.
    @Test func rapidRepeatsTickOnce() {
        var gate = HapticGate()
        let r5 = gate.allow(.historySwipe, at: 10, enabled: true, reordering: true)
        #expect(r5)
        let r6 = gate.allow(.historySwipe, at: 10.1, enabled: true, reordering: true)
        #expect(!r6)
        let r7 = gate.allow(.drop, at: 10.1, enabled: true, reordering: true)
        #expect(r7)
        let r8 = gate.allow(.historySwipe, at: 10.4, enabled: true, reordering: true)
        #expect(r8)
        // Detents may come quickly as a swipe passes several pages.
        let r9 = gate.allow(.pageDetent, at: 20, enabled: true, reordering: true)
        #expect(r9)
        let r10 = gate.allow(.pageDetent, at: 20.07, enabled: true, reordering: true)
        #expect(r10)
    }

    /// A snap ticks on entering and leaving it, not while it holds; a canceled drag that never
    /// reached it says nothing.
    @Test func edgesTickOnChangeOnly() {
        var edge = HapticEdge()
        let r11 = edge.update(false)
        #expect(!r11)
        let r12 = edge.update(true)
        #expect(r12)
        let r13 = edge.update(true)
        #expect(!r13)
        let r14 = edge.update(true)
        #expect(!r14)
        let r15 = edge.update(false)
        #expect(r15)
        let r16 = edge.update(false)
        #expect(!r16)
    }

    /// Results wait for the frame that shows them; detents play at once.
    @Test func patternsAndTiming() {
        #expect(HapticCue.tidied.pattern == .levelChange && HapticCue.tidied.waitsForDraw)
        #expect(HapticCue.splitSnap.pattern == .alignment && !HapticCue.splitSnap.waitsForDraw)
        #expect(HapticCue.dropTarget.pattern == .generic && HapticCue.dropTarget.isReordering)
    }
}

/// A back or forward swipe ticks once, firmly, when it's ready to navigate (SwipeHapticProgress).
struct SwipeHapticProgressTests {
    @Test func onlyTheThresholdTicks() {
        var p = SwipeHapticProgress()
        var cues: [HapticCue?] = []
        for x in [0.1, 0.26, 0.51, 0.76, 0.9, 1.0, 1.0] { cues.append(p.update(x)) }
        #expect(cues == [nil, nil, nil, nil, nil, .swipeReady, nil])
    }

    /// Hovering at the threshold doesn't repeat it; pulling back well below and pushing on does.
    @Test func pullingBackRearms() {
        var p = SwipeHapticProgress()
        _ = p.update(1.0)
        let jitter = p.update(0.97)
        #expect(jitter == nil)
        let still = p.update(1.0)
        #expect(still == nil)
        _ = p.update(0.6)
        let again = p.update(1.0)
        #expect(again == .swipeReady)
    }

    @Test func strengthsPickHarderWaveforms() {
        #expect(HapticStrength.light.actuation(firm: false) < HapticStrength.strong.actuation(firm: false))
        #expect(HapticStrength.medium.actuation(firm: true) == 6)
        #expect(HapticCue.swipeReady.isFirm && !HapticCue.pageDetent.isFirm)
    }
}
