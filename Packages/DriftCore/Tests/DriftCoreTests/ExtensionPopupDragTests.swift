import Testing
import CoreGraphics
@testable import DriftCore

struct ExtensionPopupDragTests {
    let frame = CGRect(x: 1000, y: 400, width: 300, height: 400)  // title bar: y 772…800

    @Test func heldButtonOnTitleBarIsADrag() {
        #expect(ExtensionPopupDrag.isUserDrag(mouseDown: true, mouse: CGPoint(x: 1100, y: 790), frame: frame, titleBarHeight: 28))
    }

    @Test func pointerLeadingTheFrameStillCounts() {
        #expect(ExtensionPopupDrag.isUserDrag(mouseDown: true, mouse: CGPoint(x: 1100, y: 815), frame: frame, titleBarHeight: 28))
    }

    @Test func releasedButtonIsNot() {
        #expect(!ExtensionPopupDrag.isUserDrag(mouseDown: false, mouse: CGPoint(x: 1100, y: 790), frame: frame, titleBarHeight: 28))
    }

    @Test func dragElsewhereIsNot() {
        // The browser window's own title bar being dragged moves the popup with it.
        #expect(!ExtensionPopupDrag.isUserDrag(mouseDown: true, mouse: CGPoint(x: 300, y: 1000), frame: frame, titleBarHeight: 28))
        // Inside the popup's page (a slider, a text selection).
        #expect(!ExtensionPopupDrag.isUserDrag(mouseDown: true, mouse: CGPoint(x: 1100, y: 500), frame: frame, titleBarHeight: 28))
    }
}
