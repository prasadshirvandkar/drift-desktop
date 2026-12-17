import AppKit
import DriftCore
import Observation

/// Overlay state shown on top of the web content: link status, find bar.
@MainActor
@Observable
final class OverlayState {
    var status = ""
    var findVisible = false
    var findQuery = ""
    var findFocusToken = 0
    /// Find in page results ("2/7" in the bar); nil until the page answers.
    var findMatchCount: Int?
    var findActiveMatch = 0
    /// Ask on Page's answer under the find bar; nil when no question was asked.
    var ask: AskCardState?
    /// Return asks rather than finds (the Mac's model is there and the text reads as a question).
    var askAvailable = false
}

/// The link under the pointer, bottom left over the page. AppKit: it changes on every link the
/// pointer crosses.
final class StatusBubbleView: NSView {
    private let overlay: OverlayState
    private let bubble = NSVisualEffectView()
    private let label = NSTextField.sidebarLabel(size: 11)

    init(overlay: OverlayState) {
        self.overlay = overlay
        super.init(frame: .zero)
        bubble.material = .popover
        bubble.blendingMode = .withinWindow
        bubble.state = .active
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 6
        bubble.layer?.cornerCurve = .continuous
        bubble.layer?.masksToBounds = true
        bubble.layer?.borderWidth = 1
        label.lineBreakMode = .byTruncatingMiddle
        label.textColor = .labelColor
        // SwiftUI's .thinMaterial is lighter than any AppKit material: the popover material at
        // about four fifths matches it over Drift's pages; the text stays on top at full strength.
        bubble.alphaValue = 0.81
        alphaValue = 0
        addSubview(bubble)
        addSubview(label)
        observe()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func observe() {
        let text = withObservationTracking { overlay.status } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        // Fades rather than blinking; on the way out the last link stays until it is gone, and
        // the pointer crossing link to link keeps the bubble up with no flicker.
        if !text.isEmpty { label.stringValue = text; needsLayout = true }
        let shown: CGFloat = text.isEmpty ? 0 : 1
        if window == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            alphaValue = shown
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = text.isEmpty ? Motion.quick : Motion.fade
            ctx.timingFunction = CAMediaTimingFunction(name: text.isEmpty ? .easeIn : .easeOut)
            animator().alphaValue = shown
        }
    }

    override func layout() {
        super.layout()
        bubble.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
        let s = label.attributedStringValue.size()
        let w = min(ceil(s.width) + 16, max(0, bounds.width - 12))
        let h = ceil(s.height) + 8
        bubble.frame = NSRect(x: 6, y: 6, width: w, height: h)
        label.frame = NSRect(x: 6 + 8 - SidebarText.inset, y: 6 + (h - ceil(s.height)) / 2, width: w - 16 + 2 * SidebarText.inset, height: ceil(s.height))
    }
}

/// Find in page, top trailing over the page: glyph, field, "2/7", previous, next, close. With the
/// Mac's model, a question asks it (Ask on Page), and the answer card opens under the bar.
final class FindBarView: NSView, NSTextFieldDelegate {
    private let overlay: OverlayState
    private let onFind: (String, Bool) -> Void   // query, forward
    private let onClose: () -> Void
    var onAsk: (String) -> Void = { _ in }
    var onCloseAsk: () -> Void = {}
    /// The size the bar and its answer card need, for the panel around them.
    var onSize: (NSSize) -> Void = { _ in }
    private let askCard = AskCardView()
    private var lastSize = DriftMetrics.findBarSize
    private var asksOnReturn = false
    private let card = MaterialCardView(radius: 10)
    private let glyph = NSImageView()
    private let field = NSTextField()
    private let count = NSTextField.sidebarLabel(size: 11)
    private var buttons: [ClosureButton] = []
    private var lastQuery = ""
    private var lastFocusToken = 0
    private var wasVisible = false

    init(overlay: OverlayState, onFind: @escaping (String, Bool) -> Void, onClose: @escaping () -> Void) {
        self.overlay = overlay
        self.onFind = onFind
        self.onClose = onClose
        super.init(frame: .zero)
        addSubview(card)
        glyph.image = SidebarSymbols.image("magnifyingglass", size: 13)
        glyph.contentTintColor = .secondaryLabelColor
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = "Find in page"
        askCard.isHidden = true
        askCard.onAsk = { [weak self] q in self?.onAsk(q) }
        askCard.onClose = { [weak self] in self?.onCloseAsk() }
        askCard.onFindQuote = { [weak self] q in self?.overlay.findQuery = AskOnPage.findText(for: q) }
        addSubview(askCard)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        addSubview(field)
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        addSubview(count)
        for (symbol, run) in [("chevron.up", { [weak self] in self.map { $0.onFind($0.overlay.findQuery, false) } }),
                              ("chevron.down", { [weak self] in self.map { $0.onFind($0.overlay.findQuery, true) } }),
                              ("xmark", { [weak self] in self?.onClose() })] as [(String, () -> Void)] {
            let b = ClosureButton(symbol: symbol, size: 13, onPress: run)
            buttons.append(b)
            addSubview(b)
        }
        observe()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func observe() {
        let (visible, query, matches, active, token, ask, canAsk) = withObservationTracking {
            (overlay.findVisible, overlay.findQuery, overlay.findMatchCount, overlay.findActiveMatch, overlay.findFocusToken,
             overlay.ask, overlay.askAvailable)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        // Hidden, the panel fades out with its contents still drawn: only showing changes them.
        if visible { for v in subviews where v !== askCard { v.isHidden = false } }
        field.placeholderString = canAsk ? "Find, or ask about this page" : "Find in page"
        // The glyph turns into sparkles when Return will ask.
        let asks = canAsk && AskOnPage.looksLikeQuestion(query)
        if asks != asksOnReturn {
            asksOnReturn = asks
            glyph.image = SidebarSymbols.image(asks ? "sparkles" : "magnifyingglass", size: 13)
            glyph.contentTintColor = asks ? .controlAccentColor : .secondaryLabelColor
            glyph.toolTip = asks ? "Return asks about this page" : nil
        }
        // Closing the bar leaves the card to fade with the panel; closing only the card fades it.
        if visible, !wasVisible { askCard.isHidden = ask == nil; askCard.alphaValue = 1 } else if visible { setAskShown(ask != nil) }
        if let ask { askCard.update(ask) }
        reportSize()
        if field.stringValue != query { field.stringValue = query }
        // Like SwiftUI's .onChange on the query: every change, typed or set, searches.
        if visible, query != lastQuery { onFind(query, true) }
        lastQuery = query
        if let matches, !query.isEmpty {
            let n = "\(matches == 0 ? 0 : active)/\(matches)"
            // The match count ticks with a quick cross-fade as you step through matches.
            if count.stringValue != n, !count.stringValue.isEmpty, !Motion.reduced {
                count.wantsLayer = true
                let t = CATransition()
                t.type = .fade
                t.duration = Motion.quick
                count.layer?.add(t, forKey: "count")
            }
            count.stringValue = n
            if visible { count.isHidden = false }
        } else if visible {
            count.stringValue = ""
            count.isHidden = true
        }
        if visible, !wasVisible || token != lastFocusToken { window?.makeFirstResponder(field) }
        wasVisible = visible
        lastFocusToken = token
        needsLayout = true
    }

    private func setAskShown(_ shown: Bool) {
        let target: CGFloat = shown ? 1 : 0
        guard shown == askCard.isHidden || askCard.alphaValue != target else { return }
        if shown, askCard.isHidden { askCard.alphaValue = 0; askCard.isHidden = false }
        guard window != nil, !Motion.reduced else { askCard.alphaValue = 1; askCard.isHidden = !shown; return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = shown ? Motion.fade : Motion.quick
            ctx.timingFunction = CAMediaTimingFunction(name: shown ? .easeOut : .easeIn)
            askCard.animator().alphaValue = target
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // A newer state wins: only hide if the card is still meant to be gone.
                guard let self, self.overlay.ask == nil else { return }
                self.askCard.isHidden = true
                self.askCard.alphaValue = 1
                self.reportSize()
                self.needsLayout = true
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if overlay.findVisible { window?.makeFirstResponder(field) }
    }

    func controlTextDidChange(_ obj: Notification) {
        overlay.findQuery = field.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            // ⌘Return always asks; Return asks what reads as a question.
            if overlay.askAvailable, flags.contains(.command) || asksOnReturn,
               !overlay.findQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                onAsk(overlay.findQuery)
                return true
            }
            onFind(overlay.findQuery, !flags.contains(.shift))
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onClose()
            return true
        default:
            return false
        }
    }

    /// The bar alone, or the bar with its answer card under it, wider.
    private func wantedSize() -> NSSize {
        let bar = DriftMetrics.findBarSize
        guard !askCard.isHidden else { return bar }
        return NSSize(width: AskCardView.width, height: bar.height + 6 + askCard.fittingHeight())
    }

    private func reportSize() {
        let size = wantedSize()
        guard size != lastSize else { return }
        lastSize = size
        onSize(size)
    }

    func focusAskField() { askCard.focusField() }

    override func layout() {
        super.layout()
        let h = DriftMetrics.findBarSize.height
        let top = bounds.height - h
        card.frame = NSRect(x: 0, y: top, width: bounds.width, height: h)
        askCard.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, top - 6))
        // padding 10, glyph, 6, field (flexible), 6, count, 6, ▲, 6, ▼, 6, ✕, padding 10.
        var x = bounds.width - 10
        for b in buttons.reversed() {
            let s = b.image?.size ?? .zero
            b.frame = NSRect(x: x - s.width, y: top + (h - s.height) / 2, width: s.width, height: s.height)
            x -= s.width + 6
        }
        if !count.isHidden {
            let w = ceil(count.attributedStringValue.size().width)
            count.frame = NSRect(x: x - w - SidebarText.inset, y: top + (h - 14) / 2, width: w + 2 * SidebarText.inset, height: 14)
            x -= w + 6
        }
        let gw = glyph.image?.size.width ?? 14
        glyph.frame = NSRect(x: 10, y: top, width: gw, height: h)
        let fx = 10 + gw + 6
        let fh = ceil(field.intrinsicContentSize.height)
        field.frame = NSRect(x: fx - SidebarText.inset, y: top + (h - fh) / 2, width: max(0, x - fx + 2 * SidebarText.inset), height: fh)
    }
}

/// The find bar's own window, just the bar's size, over the page windows. The
/// page-sized overlay panel can't take key and would swallow every click on the page.
final class FindBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: DriftMetrics.findBarSize),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
    }
}
