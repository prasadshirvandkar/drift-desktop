import CoreGraphics
import DriftCore
import Testing

/// A sidebar tab dragged over the page: which half takes it and where it goes among the panes.
struct SplitDropZoneTests {
    private let page = CGRect(x: 0, y: 0, width: 1000, height: 600)

    @Test func onePageSplitsLeftOrRight() {
        let left = SplitDropZone.target(at: CGPoint(x: 200, y: 300), panes: [page], vertical: false)
        #expect(left == .init(index: 0, pane: 0, rect: CGRect(x: 0, y: 0, width: 497, height: 600)))
        let right = SplitDropZone.target(at: CGPoint(x: 800, y: 300), panes: [page], vertical: false)
        #expect(right == .init(index: 1, pane: 0, rect: CGRect(x: 503, y: 0, width: 497, height: 600)))
    }

    @Test func onePageIsCutSideBySideEvenIfTheSplitWouldBeVertical() {
        #expect(SplitDropZone.target(at: CGPoint(x: 800, y: 50), panes: [page], vertical: true)?.index == 1)
    }

    @Test func outsideEveryPaneIsNoTarget() {
        #expect(SplitDropZone.target(at: CGPoint(x: -5, y: 300), panes: [page], vertical: false) == nil)
        #expect(SplitDropZone.target(at: CGPoint(x: 10, y: 10), panes: [], vertical: false) == nil)
    }

    @Test func eachPaneHasABeforeAndAnAfterHalf() {
        let panes = [CGRect(x: 0, y: 0, width: 400, height: 600), CGRect(x: 406, y: 0, width: 400, height: 600)]
        #expect(SplitDropZone.target(at: CGPoint(x: 100, y: 1), panes: panes, vertical: false)?.index == 0)
        #expect(SplitDropZone.target(at: CGPoint(x: 300, y: 1), panes: panes, vertical: false)?.index == 1)
        #expect(SplitDropZone.target(at: CGPoint(x: 500, y: 1), panes: panes, vertical: false)?.index == 1)
        #expect(SplitDropZone.target(at: CGPoint(x: 700, y: 1), panes: panes, vertical: false)?.index == 2)
    }

    /// A stacked split in AppKit's coordinates: the first pane is the upper one, the larger y.
    @Test func stackedPanesGoTopToBottom() {
        let top = CGRect(x: 0, y: 300, width: 800, height: 300), bottom = CGRect(x: 0, y: 0, width: 800, height: 294)
        let upperHalfOfTop = SplitDropZone.target(at: CGPoint(x: 10, y: 550), panes: [top, bottom], vertical: true)
        #expect(upperHalfOfTop?.index == 0)
        #expect(upperHalfOfTop?.rect == CGRect(x: 0, y: 453, width: 800, height: 147))
        #expect(SplitDropZone.target(at: CGPoint(x: 10, y: 320), panes: [top, bottom], vertical: true)?.index == 1)
        #expect(SplitDropZone.target(at: CGPoint(x: 10, y: 10), panes: [top, bottom], vertical: true)?.index == 2)
    }

    @Test func aPaneDroppedBesideItselfStays() {
        #expect(!SplitDropZone.moves(from: 1, to: 1))
        #expect(!SplitDropZone.moves(from: 1, to: 2))
        #expect(SplitDropZone.moves(from: 1, to: 0))
        #expect(SplitDropZone.moves(from: 0, to: 2))
    }
}
