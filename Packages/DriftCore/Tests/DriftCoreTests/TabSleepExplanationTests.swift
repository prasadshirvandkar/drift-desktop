import Testing
@testable import DriftCore

struct TabSleepExplanationTests {
    @Test func eachSleepReasonSaysWhyTheTabReloaded() {
        #expect(TabSleepPolicy.Reason.timer.reloadExplanation.contains("asleep"))
        #expect(TabSleepPolicy.Reason.memoryPressure.reloadExplanation.contains("memory"))
        #expect(TabSleepPolicy.Reason.splitCopy.reloadExplanation.contains("split"))
    }
}
