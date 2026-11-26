import DriftCore
import Testing

/// Trackpad tick when a history swipe back commits (fingers up past the back x-axis threshold).
struct HistorySwipeHapticTests {
    @Test func aBackCommitTicks() {
        #expect(!HistorySwipeHaptic.shouldTickOnCommit(backwards: true))
    }

    @Test func aForwardCommitIsSilent() {
        #expect(!HistorySwipeHaptic.shouldTickOnCommit(backwards: false))
    }
}
