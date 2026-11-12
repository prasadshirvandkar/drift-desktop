import AppKit
import DriftCore

/// The placeholder shown while a sidebar tab is dragged over the page: the half of the pane the
/// tab will take, tinted with the accent colour, with the tab's name in it. Pages are windows of
/// their own above the main window, so it lives in a click-through panel above them, there only
/// while the drag is over a page (a page-sized panel left up made screenshots of the page blank, #346).
@MainActor
final class SplitDropPreview {
    private var panel: NSPanel?
    private let box = CALayer()
    private let badge = CALayer()
    private let icon = CALayer()
    private let label = CATextLayer()
    /// The pane frames (screen) the panel was laid out for, and the placeholder's screen rect.
    private var area: NSRect = .zero
    private(set) var shownRect: NSRect?

    var isShown: Bool { shownRect != nil }

    /// Shows the placeholder at `rect` (screen) inside `area` (screen: every pane), sliding to it
    /// when it already shows elsewhere; the first time it grows out of `from`, the pane it splits.
    func show(_ rect: NSRect, from pane: NSRect, in area: NSRect, title: String, cornerRadius: CGFloat, over window: NSWindow) {
        let panel = ensurePanel(over: window)
        if self.area != area || panel.frame != area {
            panel.setFrame(area, display: false)
            self.area = area
        }
        let local = { (r: NSRect) in r.offsetBy(dx: -area.minX, dy: -area.minY) }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let first = shownRect == nil
        if first {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            box.frame = local(reduceMotion ? rect : pane.insetBy(dx: 8, dy: 8))
            box.opacity = 0
            box.cornerRadius = cornerRadius
            label.string = title
            layoutContent()
            CATransaction.commit()
            if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
            panel.orderFront(nil)
        }
        label.string = title
        CATransaction.begin()
        CATransaction.setAnimationDuration(reduceMotion ? 0.12 : 0.28)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        box.frame = local(rect)
        box.opacity = 1
        layoutContent()
        CATransaction.commit()
        shownRect = rect
    }

    /// Fades the placeholder out and takes the panel down.
    func hide() {
        guard let panel, shownRect != nil else { return }
        shownRect = nil
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            guard let self, self.shownRect == nil, let panel else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        box.opacity = 0
        CATransaction.commit()
    }

    private func ensurePanel(over window: NSWindow) -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let view = NSView()
        view.wantsLayer = true
        p.contentView = view
        let accent = NSColor.controlAccentColor
        box.backgroundColor = accent.withAlphaComponent(0.16).cgColor
        box.borderColor = accent.withAlphaComponent(0.9).cgColor
        box.borderWidth = 2
        box.cornerCurve = .continuous
        box.shadowColor = NSColor.black.cgColor
        box.shadowOpacity = 0.18
        box.shadowRadius = 12
        box.shadowOffset = CGSize(width: 0, height: -2)
        badge.backgroundColor = accent.cgColor
        badge.cornerRadius = 22
        let symbol = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 20, weight: .semibold).applying(.init(paletteColors: [.white])))
        icon.contents = symbol
        icon.contentsGravity = .resizeAspect
        icon.contentsScale = window.backingScaleFactor
        label.fontSize = 13
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.alignmentMode = .center
        label.truncationMode = .end
        label.foregroundColor = NSColor.labelColor.cgColor
        label.contentsScale = window.backingScaleFactor
        badge.addSublayer(icon)
        box.addSublayer(badge)
        box.addSublayer(label)
        view.layer?.addSublayer(box)
        panel = p
        return p
    }

    /// The badge and the tab's name, centred in the placeholder.
    private func layoutContent() {
        let b = box.bounds
        let d: CGFloat = 44
        badge.frame = CGRect(x: b.midX - d / 2, y: b.midY - d / 2 + 12, width: d, height: d)
        icon.frame = badge.bounds.insetBy(dx: 10, dy: 10)
        let w = max(0, min(b.width - 32, 260))
        label.frame = CGRect(x: b.midX - w / 2, y: badge.frame.minY - 26, width: w, height: 18)
    }
}

extension MainWindowController {
    /// What a sidebar tab dropped at `screenPoint` would do here: nil when it isn't over a page
    /// that can take it. Splits hold at most four panes; an empty page and the tab's own lone
    /// page take nothing, and incognito tabs only go to incognito windows.
    func splitDropPlan(_ dragged: UUID, at screenPoint: NSPoint) -> (target: SplitDropZone.Target, panes: [UUID], frames: [NSRect])? {
        guard window != nil, !isBlank, let item = store.item(dragged), item.isTab, !item.isSplit,
              store.isIncognito(item: dragged) == isIncognito,
              let current = selectedTabID, store.item(current)?.isEmptyTab == false else { return nil }
        let panes = store.paneTabIDs(for: current)
        let frames = panes.compactMap { lastPaneFramesOnScreen[$0] }
        guard frames.count == panes.count, !frames.isEmpty else { return nil }
        let vertical = store.splitContaining(current)?.split?.orientation == .vertical
        guard let target = SplitDropZone.target(at: screenPoint, panes: frames, vertical: vertical) else { return nil }
        if let from = panes.firstIndex(of: dragged) {
            guard panes.count > 1, SplitDropZone.moves(from: from, to: target.index) else { return nil }
        } else if panes.count >= 4 {
            return nil
        }
        return (target, panes, frames)
    }

    /// The drag moved: the placeholder follows it. True while it is over a half that takes the tab.
    func splitDragMoved(_ dragged: UUID, to screenPoint: NSPoint) -> Bool {
        guard let window, let plan = splitDropPlan(dragged, at: screenPoint) else {
            splitDropPreview.hide()
            return false
        }
        let area = plan.frames.dropFirst().reduce(plan.frames[0]) { $0.union($1) }
        let title = store.item(dragged)?.displayTitle ?? ""
        splitDropPreview.show(plan.target.rect, from: plan.frames[plan.target.pane], in: area, title: title,
                              cornerRadius: DriftMetrics.cardCornerRadius(in: window), over: window)
        return true
    }

    /// The drag ended at `screenPoint`: over a half, the tab joins the page in a split there.
    /// True when it did.
    @discardableResult
    func splitDragEnded(_ dragged: UUID, at screenPoint: NSPoint) -> Bool {
        let plan = splitDropPreview.isShown ? splitDropPlan(dragged, at: screenPoint) : nil
        splitDropPreview.hide()
        guard let plan, let current = selectedTabID else { return false }
        let index = plan.target.index
        let split: SidebarItem?
        if plan.panes.contains(dragged), let sp = store.splitContaining(current) {
            store.moveWithinSplit(sp.id, tabID: dragged, to: index)
            split = store.item(sp.id)
        } else if plan.panes.count == 1 {
            split = store.createSplit(with: index == 0 ? [dragged, current] : [current, dragged], at: current)
        } else if let sp = store.splitContaining(current) {
            store.addToSplit(sp.id, tabID: dragged, at: index)
            split = store.item(sp.id)
        } else {
            split = nil
        }
        guard let split else { return false }
        store.selectTab(store.paneID(for: dragged, in: split) ?? dragged, window: windowID)
        DriftLog.note("split drop: pane \(index) of \(store.paneTabIDs(for: store.paneID(for: dragged, in: split) ?? dragged).count)")
        return true
    }

    /// The panes' page areas on screen, from the frames the page windows were last laid out to.
    var lastPaneFramesOnScreen: [UUID: NSRect] {
        guard let window else { return [:] }
        return lastPaneFrames.mapValues { window.convertToScreen($0) }
    }
}
