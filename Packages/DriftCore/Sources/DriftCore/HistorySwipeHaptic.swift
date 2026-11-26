import Foundation

/// When a committed two-finger history swipe (Chromium's HistorySwiper) asks the trackpad for a
/// tick. Chromium only calls `navigateInDirection:onWindow:` once the fingers lift past its back
/// x-axis threshold; Drift ticks `.alignment` then for a commit either way (back: page history or
/// closing a link's tab to its referrer, #370; forward: history), the same pattern as a
/// space-page detent. A tick says nothing of direction; the page moving does. A swipe let go
/// short of the threshold commits nothing and says nothing; the mouse's buttons never go
/// through the swiper.
public enum HistorySwipeHaptic: Sendable {
    /// Whether a committed swipe (back or forward) should tick: never now. The commit comes as the
    /// fingers lift, so nothing could feel it; the swipe ticks as it goes and when it's ready
    /// (SwipeHapticProgress) instead.
    public static func shouldTickOnCommit(backwards: Bool) -> Bool { false }
}
