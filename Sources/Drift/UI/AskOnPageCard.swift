import AppKit

/// Ask on Page's answer, under the find bar: the question, quotes from the page that Find on Page
/// jumps to, the answer, and a field for a follow-up.
struct AskCardState: Equatable {
    var question: String
    /// "This page was long, so I read 46% of it…"; nil for a page read whole.
    var note: String?
    var quotes: [String] = []
    var answer = ""
    var reading = true
    var finished = false
    var failed = false
}

final class AskCardView: NSView, NSTextFieldDelegate {
    static let width: CGFloat = 380
    static let maxHeight: CGFloat = 460

    var onAsk: (String) -> Void = { _ in }
    var onFindQuote: (String) -> Void = { _ in }
    var onClose: () -> Void = {}

    private let card = MaterialCardView(radius: 12)
    private let scroll = NSScrollView()
    private let content = FlippedView()
    private let questionLabel = AskCardView.wrapping(size: 13, weight: .semibold)
    private let noteLabel = AskCardView.wrapping(size: 11)
    private let statusLabel = AskCardView.wrapping(size: 12)
    private let answerLabel = AskCardView.wrapping(size: 13)
    private var quoteViews: [QuoteView] = []
    private let close = ClosureButton(symbol: "xmark", size: 11, tint: .secondaryLabelColor) {}
    private let fieldBox = NSView()
    private let field = NSTextField()
    private let askButton = ClosureButton(title: "Ask", controlSize: .small) {}
    private(set) var state: AskCardState?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(card)
        questionLabel.textColor = .controlAccentColor
        noteLabel.textColor = .secondaryLabelColor
        statusLabel.textColor = .secondaryLabelColor
        answerLabel.textColor = .labelColor
        answerLabel.isSelectable = true
        for l in [questionLabel, noteLabel, statusLabel, answerLabel] { content.addSubview(l) }
        scroll.documentView = content
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        addSubview(scroll)
        close.onPress = { [weak self] in self?.onClose() }
        close.toolTip = "Close the answer"
        addSubview(close)
        fieldBox.wantsLayer = true
        fieldBox.layer?.cornerRadius = 8
        fieldBox.layer?.cornerCurve = .continuous
        addSubview(fieldBox)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = "Ask a follow-up…"
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        addSubview(field)
        askButton.bezelColor = .controlAccentColor
        askButton.keyEquivalent = ""
        askButton.onPress = { [weak self] in self?.submit() }
        addSubview(askButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func wrapping(size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: "")
        l.font = .systemFont(ofSize: size, weight: weight)
        l.isSelectable = false
        return l
    }

    func update(_ state: AskCardState) {
        guard state != self.state else { return }
        self.state = state
        questionLabel.stringValue = state.question
        noteLabel.stringValue = state.note ?? ""
        noteLabel.isHidden = state.note == nil
        answerLabel.stringValue = state.answer
        // The answer's first words fade in where "Thinking…" was, rather than cutting over it.
        if answerLabel.isHidden, !state.answer.isEmpty, window != nil, !Motion.reduced {
            PageChatAnimation.setShown(answerLabel, true, duration: Motion.fade)
        } else {
            answerLabel.isHidden = state.answer.isEmpty
            if state.answer.isEmpty { answerLabel.alphaValue = 1 }
        }
        let status: String? = state.failed ? "Couldn't answer from this page."
            : state.reading ? "Reading the page…"
            : (state.answer.isEmpty && state.quotes.isEmpty && !state.finished) ? "Thinking…" : nil
        statusLabel.stringValue = status ?? ""
        statusLabel.isHidden = status == nil
        while quoteViews.count > state.quotes.count { quoteViews.removeLast().removeFromSuperview() }
        while quoteViews.count < state.quotes.count {
            let v = QuoteView()
            v.onFind = { [weak self, weak v] in if let q = v?.quote { self?.onFindQuote(q) } }
            content.addSubview(v)
            quoteViews.append(v)
        }
        for (v, q) in zip(quoteViews, state.quotes) { v.quote = q }
        needsLayout = true
    }

    func focusField() { window?.makeFirstResponder(field) }

    private func submit() {
        let q = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        field.stringValue = ""
        onAsk(q)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): submit(); return true
        case #selector(NSResponder.cancelOperation(_:)): onClose(); return true
        default: return false
        }
    }

    // MARK: Layout

    private let pad: CGFloat = 14
    private let fieldHeight: CGFloat = 32

    /// The card's height for its content, at most `maxHeight`.
    func fittingHeight() -> CGFloat {
        min(Self.maxHeight, contentHeight(width: Self.width) + fieldHeight + pad + 4)
    }

    private func height(_ l: NSTextField, _ w: CGFloat) -> CGFloat {
        guard !l.isHidden, !l.stringValue.isEmpty else { return 0 }
        return ceil(l.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: .greatestFiniteMagnitude)).height)
    }

    /// Lays the scrolled part out at `width` and returns its height.
    @discardableResult
    private func contentHeight(width: CGFloat, place: Bool = false) -> CGFloat {
        let w = width - pad * 2
        var y: CGFloat = pad
        func put(_ v: NSView, _ h: CGFloat, gap: CGFloat = 8, inset: CGFloat = 0) {
            guard h > 0 else { return }
            if place { v.frame = NSRect(x: pad + inset, y: y, width: w - inset, height: h) }
            y += h + gap
        }
        put(questionLabel, height(questionLabel, w - 20))
        if place { questionLabel.frame.size.width = w - 20 }
        put(noteLabel, height(noteLabel, w))
        put(statusLabel, height(statusLabel, w))
        for q in quoteViews { put(q, q.fittingHeight(width: w), gap: 10) }
        put(answerLabel, height(answerLabel, w))
        return y
    }

    override func layout() {
        super.layout()
        card.frame = bounds
        let fh = fieldHeight
        let boxFrame = NSRect(x: pad, y: pad - 4, width: bounds.width - pad * 2, height: fh)
        fieldBox.frame = boxFrame
        fieldBox.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        let bs = askButton.fittingSize
        askButton.frame = NSRect(x: boxFrame.maxX - bs.width - 4, y: boxFrame.midY - bs.height / 2, width: bs.width, height: bs.height)
        let th = ceil(field.intrinsicContentSize.height)
        field.frame = NSRect(x: boxFrame.minX + 8, y: boxFrame.midY - th / 2, width: askButton.frame.minX - boxFrame.minX - 14, height: th)
        let ch = contentHeight(width: bounds.width, place: true)
        scroll.frame = NSRect(x: 0, y: boxFrame.maxY + 4, width: bounds.width, height: bounds.height - boxFrame.maxY - 4)
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(ch, scroll.contentSize.height))
        let cs = close.image?.size ?? .zero
        close.frame = NSRect(x: bounds.width - pad - cs.width + 2, y: bounds.height - pad - cs.height + 1, width: cs.width, height: cs.height)
    }

    override var isFlipped: Bool { false }
}

/// A quote from the page with a left rule, and Find on Page under it.
private final class QuoteView: NSView {
    var onFind: () -> Void = {}
    var quote = "" { didSet { label.stringValue = quote; needsLayout = true } }
    private let rule = NSView()
    private let label = NSTextField(wrappingLabelWithString: "")
    private let find = ClosureButton(title: "Find on Page →", controlSize: .small) {}

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        rule.wantsLayer = true
        addSubview(rule)
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = .labelColor
        label.isSelectable = true
        addSubview(label)
        find.isBordered = false
        find.font = .systemFont(ofSize: 11, weight: .medium)
        find.contentTintColor = .secondaryLabelColor
        find.attributedTitle = NSAttributedString(string: "Find on Page →", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor])
        find.sizeToFit()
        find.onPress = { [weak self] in self?.onFind() }
        addSubview(find)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func labelHeight(_ w: CGFloat) -> CGFloat {
        ceil(label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: .greatestFiniteMagnitude)).height)
    }

    func fittingHeight(width: CGFloat) -> CGFloat { labelHeight(width - 12) + 4 + find.fittingSize.height }

    override func layout() {
        super.layout()
        let lh = labelHeight(bounds.width - 12)
        rule.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.25).cgColor
        rule.frame = NSRect(x: 0, y: 0, width: 2, height: lh)
        label.frame = NSRect(x: 12 - SidebarText.inset, y: 0, width: bounds.width - 12 + SidebarText.inset, height: lh)
        let fs = find.fittingSize
        find.frame = NSRect(x: 12 - 2, y: lh + 4, width: fs.width, height: fs.height)
    }
}
