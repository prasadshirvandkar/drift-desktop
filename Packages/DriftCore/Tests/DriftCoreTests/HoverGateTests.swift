import CoreGraphics
import DriftCore
import Testing

/// The command bar's rows take the selection from a moving pointer, never from one at rest.
struct HoverGateTests {
    @Test func rowsAppearingUnderARestingPointerDontSelect() {
        var gate = HoverGate()
        gate.reset(at: CGPoint(x: 400, y: 300))
        let appeared = gate.accept(CGPoint(x: 400, y: 300))
        #expect(!appeared)
        let again = gate.accept(CGPoint(x: 400, y: 300))
        #expect(!again)
    }

    @Test func movingThePointerSelects() {
        var gate = HoverGate()
        gate.reset(at: CGPoint(x: 400, y: 300))
        let moved = gate.accept(CGPoint(x: 400, y: 290))
        #expect(moved)
        // Then resting on that row while more rows load doesn't count as moving again.
        let resting = gate.accept(CGPoint(x: 400, y: 290))
        #expect(!resting)
    }
}
