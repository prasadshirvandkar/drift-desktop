import Foundation

/// When a committed two-finger history swipe (Chromium's HistorySwiper) asks the trackpad for a
/// tick. Chromium only calls `navigateInDirection:onWindow:` once the fingers lift past its back
/// x-axis threshold; Drift ticks `.alignment` then for a back commit (page history or closing a
/// link's tab to its referrer, #370), the same pattern as a space-page detent. Forward stays
/// silent; the mouse's back button never goes through the swiper.
public enum HistorySwipeHaptic: Sendable {
    /// Whether a committed swipe in `backwards` should tick.
    public static func shouldTickOnCommit(backwards: Bool) -> Bool { backwards }
}
