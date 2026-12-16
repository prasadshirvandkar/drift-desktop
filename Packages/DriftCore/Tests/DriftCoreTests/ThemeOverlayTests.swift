import DriftCore
import Testing

struct ThemeOverlayTests {
    /// A grain layer under one 8-bit step changes no pixel but still costs a full-window blend every frame (#1068).
    @Test func grainUnderOneStepIsntDrawn() {
        #expect(!ThemeOverlay.isVisible(opacity: 0))
        #expect(!ThemeOverlay.isVisible(opacity: 0.5 / 255))
        #expect(ThemeOverlay.isVisible(opacity: 1.0 / 255))
        #expect(ThemeOverlay.isVisible(opacity: 0.1))
    }
}
