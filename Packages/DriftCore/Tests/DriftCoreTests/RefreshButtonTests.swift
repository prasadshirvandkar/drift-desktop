import DriftCore
import Foundation
import Testing

struct RefreshButtonTests {
    /// Arc keeps ↻ for the first half second of a load: a quick load never shows ✕ (#1733).
    @Test func stopOnlyHalfASecondIntoALoad() {
        #expect(RefreshButton.glyph(loadingFor: nil) == .reload)
        #expect(RefreshButton.glyph(loadingFor: 0.2) == .reload)
        #expect(RefreshButton.glyph(loadingFor: 0.5) == .stop)
        #expect(RefreshButton.nextChange(loadingFor: 0.2) == 0.3)
        #expect(RefreshButton.nextChange(loadingFor: 0.6) == nil)
        #expect(RefreshButton.nextChange(loadingFor: nil) == nil)
    }

    @Test func trackerTimesTheLoadOfThePageShown() {
        var t = RefreshButton.Tracker()
        let start = Date(timeIntervalSince1970: 1000)
        #expect(t.update(key: "a", isLoading: false, now: start) == .init(glyph: .reload, recheck: nil))
        let began = t.update(key: "a", isLoading: true, now: start)
        #expect(began.glyph == .reload && began.recheck == 0.5)
        #expect(t.update(key: "a", isLoading: true, now: start.addingTimeInterval(0.5)).glyph == .stop)
        #expect(t.update(key: "a", isLoading: false, now: start.addingTimeInterval(0.6)).glyph == .reload)
        // Switching to a page that is already loading shows ✕ at once.
        #expect(t.update(key: "b", isLoading: true, now: start.addingTimeInterval(1)).glyph == .stop)
    }
}
