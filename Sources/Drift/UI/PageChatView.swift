import AppKit

/// One message in Page Chat as it shows.
struct PageChatEntry: Equatable {
    var role: PageChat.Role
    var text: String
    var pending = false
    var failed = false
}

/// Page Chat in the side panel's card (PageChatController): a bar with New Chat, the model and
/// Close; the conversation; the quick actions; and the field, with the page it reads over it.
final class PageChatView: NSView, NSTextViewDelegate {
    var onSend: (String) -> Void = { _ in }
    var onAction: (PageChat.Action) -> Void = { _ in }
    var onNewChat: () -> Void = {}
    var onClose: () -> Void = {}
    var onStop: () -> Void = {}
    /// The model menu's items, asked for each time it opens.
    var modelMenu: () -> NSMenu = { NSMenu() }

    private let topBar = NSView()
    private let newChatButton = ToolbarGlyphButton()
    private let closeButton = ToolbarGlyphButton()
    private let modelButton = NSButton(title: "", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let content = FlippedView()
    private var bubbles: [PageChatBubble] = []
    private let empty = PageChatEmptyView()
    private var chips: [NSButton] = []
    private let composer = NSView()
    private let contextChip = PageChatContextChip()
    private let fieldScroll = NSScrollView()
    let field = PageChatTextView()
    private let placeholder = NSTextField(labelWithString: "Ask a question about this page…")
    private let sendButton = NSButton()
    private let privacy = NSTextField(labelWithString: "")
    private(set) var entries: [PageChatEntry] = []
    private(set) var busy = false

    override var isFlipped: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(topBar)
        for b in [newChatButton, closeButton] { topBar.addSubview(b) }
        newChatButton.action = { [weak self] in self?.onNewChat() }
        closeButton.action = { [weak self] in self?.onClose() }
        modelButton.bezelStyle = .inline
        modelButton.isBordered = false
        modelButton.imagePosition = .imageLeading
        modelButton.font = .systemFont(ofSize: 12, weight: .medium)
        modelButton.target = self
        modelButton.action = #selector(showModelMenu)
        modelButton.toolTip = "The model that answers"
        topBar.addSubview(modelButton)

        scroll.documentView = content
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        addSubview(scroll)
        addSubview(empty)

        for action in PageChat.Action.allCases {
            let b = NSButton(title: action.title, image: NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil) ?? NSImage(),
                             target: self, action: #selector(chipPressed(_:)))
            b.tag = PageChat.Action.allCases.firstIndex(of: action)!
            b.bezelStyle = .push
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 14
            b.layer?.cornerCurve = .continuous
            b.font = .systemFont(ofSize: 12, weight: .medium)
            b.imagePosition = .imageLeading
            b.imageHugsTitle = true
            b.setAccessibilityIdentifier("pageChat.\(action.rawValue)")
            chips.append(b)
            addSubview(b)
        }

        composer.wantsLayer = true
        composer.layer?.cornerRadius = 16
        composer.layer?.cornerCurve = .continuous
        composer.layer?.borderWidth = 0.5
        composer.shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 10
            s.shadowOffset = NSSize(width: 0, height: -2)
            s.shadowColor = NSColor.black.withAlphaComponent(0.08)
            return s
        }()
        addSubview(composer)
        composer.addSubview(contextChip)
        field.isRichText = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13)
        field.textContainerInset = NSSize(width: 0, height: 2)
        field.textContainer?.lineFragmentPadding = 0
        field.isVerticallyResizable = true
        field.isHorizontallyResizable = false
        field.textContainer?.widthTracksTextView = true
        field.allowsUndo = true
        field.delegate = self
        field.onReturn = { [weak self] in self?.submit() }
        field.setAccessibilityIdentifier("pageChat.field")
        fieldScroll.documentView = field
        fieldScroll.drawsBackground = false
        fieldScroll.hasVerticalScroller = false
        composer.addSubview(fieldScroll)
        placeholder.font = .systemFont(ofSize: 13)
        placeholder.textColor = .placeholderTextColor
        composer.addSubview(placeholder)
        sendButton.isBordered = false
        sendButton.wantsLayer = true
        sendButton.layer?.cornerRadius = 14
        sendButton.target = self
        sendButton.action = #selector(sendPressed)
        sendButton.contentTintColor = .white
        sendButton.setAccessibilityIdentifier("pageChat.send")
        composer.addSubview(sendButton)
        privacy.font = .systemFont(ofSize: 10.5)
        privacy.textColor = .tertiaryLabelColor
        privacy.alignment = .center
        privacy.lineBreakMode = .byTruncatingTail
        addSubview(privacy)
        refreshColors()
        syncSendButton()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private var dark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    private func refreshColors() {
        let ink = dark ? NSColor(white: 1, alpha: 0.85) : NSColor(white: 0, alpha: 0.75)
        layer?.backgroundColor = (dark ? NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.16, alpha: 1)
                                       : NSColor(calibratedRed: 0.95, green: 0.97, blue: 0.99, alpha: 1)).cgColor
        let hover = NSColor(white: dark ? 1 : 0, alpha: 0.08)
        newChatButton.configure(symbol: "square.and.pencil", image: nil, help: "New Chat", enabled: true, width: 28, iconSize: 13,
                                tint: ink.withAlphaComponent(0.6), hover: hover)
        closeButton.configure(symbol: "xmark", image: nil, help: "Close Chat", enabled: true, width: 28, iconSize: 12,
                              tint: ink.withAlphaComponent(0.6), hover: hover)
        modelButton.contentTintColor = ink.withAlphaComponent(0.7)
        for b in chips {
            b.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.08 : 0.05).cgColor
            b.contentTintColor = ink.withAlphaComponent(0.75)
        }
        composer.layer?.backgroundColor = (dark ? NSColor(white: 0.19, alpha: 1) : NSColor.white).cgColor
        composer.layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: 0.08).cgColor
        field.textColor = .labelColor
        field.insertionPointColor = .controlAccentColor
        for b in bubbles { b.refreshColors(dark: dark) }
        syncSendButton()
    }

    // MARK: State

    func setModel(name: String, symbol: String, privacyNote: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        modelButton.image = image
        modelButton.attributedTitle = NSAttributedString(string: " \(name) ▾", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: modelButton.contentTintColor ?? .secondaryLabelColor])
        privacy.stringValue = privacyNote
        needsLayout = true
    }

    func setPage(title: String?, host: String?, icon: NSImage?) {
        contextChip.set(title: title, host: host, icon: icon)
        needsLayout = true
    }

    func update(entries new: [PageChatEntry], busy: Bool) {
        let wasAtBottom = isScrolledToBottom
        self.busy = busy
        while bubbles.count > new.count { bubbles.removeLast().removeFromSuperview() }
        while bubbles.count < new.count {
            let b = PageChatBubble()
            b.refreshColors(dark: dark)
            content.addSubview(b)
            bubbles.append(b)
        }
        for (b, e) in zip(bubbles, new) { b.entry = e }
        entries = new
        empty.isHidden = !new.isEmpty
        syncSendButton()
        layoutMessages()
        if wasAtBottom || new.last?.role == .user { scrollToBottom() }
    }

    func focusField() { window?.makeFirstResponder(field) }

    private var isScrolledToBottom: Bool {
        let visible = scroll.contentView.bounds
        return visible.maxY >= content.frame.height - 24
    }

    private func scrollToBottom() {
        let y = max(0, content.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func syncSendButton() {
        let hasText = !field.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let symbol = busy ? "stop.fill" : "arrow.up"
        sendButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: busy ? "Stop" : "Send")?
            .withSymbolConfiguration(.init(pointSize: busy ? 10 : 13, weight: .bold))
        sendButton.toolTip = busy ? "Stop" : "Send"
        let on = busy || hasText
        sendButton.layer?.backgroundColor = (on ? NSColor.controlAccentColor : NSColor(white: dark ? 1 : 0, alpha: 0.12)).cgColor
        sendButton.isEnabled = on
        placeholder.isHidden = !field.string.isEmpty
        for b in chips { b.isEnabled = !busy }
    }

    // MARK: Input

    @objc private func chipPressed(_ sender: NSButton) { onAction(PageChat.Action.allCases[sender.tag]) }

    /// drift://debug?pageChatAction=: the chip, as a click would press it.
    func debugAction(_ action: PageChat.Action) {
        guard let chip = chips.first(where: { $0.tag == PageChat.Action.allCases.firstIndex(of: action) }) else { return }
        chipPressed(chip)
    }

    @objc private func sendPressed() { busy ? onStop() : submit() }

    private func submit() {
        guard !busy else { return }
        let text = field.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        field.string = ""
        textDidChange(Notification(name: NSText.didChangeNotification))
        onSend(text)
    }

    @objc private func showModelMenu() {
        let menu = modelMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: modelButton.bounds.height + 4), in: modelButton)
    }

    func textDidChange(_ notification: Notification) {
        syncSendButton()
        needsLayout = true
    }

    override func cancelOperation(_ sender: Any?) { onClose() }

    // MARK: Layout

    private let pad: CGFloat = 12

    private var fieldHeight: CGFloat {
        guard let lm = field.layoutManager, let tc = field.textContainer else { return 18 }
        lm.ensureLayout(for: tc)
        return min(120, max(18, ceil(lm.usedRect(for: tc).height) + 4))
    }

    override func layout() {
        super.layout()
        let b = bounds
        let barH: CGFloat = 40
        topBar.frame = NSRect(x: 0, y: b.height - barH, width: b.width, height: barH)
        newChatButton.frame = NSRect(x: 8, y: (barH - 28) / 2, width: 28, height: 28)
        closeButton.frame = NSRect(x: b.width - 8 - 28, y: (barH - 28) / 2, width: 28, height: 28)
        let ms = modelButton.fittingSize
        let mw = min(ms.width, max(0, closeButton.frame.minX - newChatButton.frame.maxX - 16))
        modelButton.frame = NSRect(x: closeButton.frame.minX - 6 - mw, y: (barH - ms.height) / 2, width: mw, height: ms.height)

        privacy.frame = NSRect(x: pad, y: 6, width: b.width - pad * 2, height: 14)
        let fh = fieldHeight
        let chipH: CGFloat = 34
        let composerH = 12 + chipH + 8 + fh + 8 + 30 + 10
        composer.frame = NSRect(x: pad, y: privacy.frame.maxY + 6, width: b.width - pad * 2, height: composerH)
        let cw = composer.bounds.width
        sendButton.frame = NSRect(x: cw - 10 - 28, y: 10, width: 28, height: 28)
        fieldScroll.frame = NSRect(x: 12, y: sendButton.frame.maxY + 6, width: cw - 24, height: fh)
        field.frame.size.width = fieldScroll.contentSize.width
        field.minSize = NSSize(width: 0, height: fh)
        placeholder.sizeToFit()
        placeholder.frame.origin = NSPoint(x: 12, y: fieldScroll.frame.maxY - placeholder.frame.height)
        let chipW = min(cw - 24, contextChip.fittingWidth)
        contextChip.frame = NSRect(x: 12, y: composerH - 12 - chipH, width: chipW, height: chipH)

        var x = pad
        let chipY = composer.frame.maxY + 10
        for c in chips {
            let w = ceil(c.fittingSize.width) + 22
            c.frame = NSRect(x: x, y: chipY, width: w, height: 28)
            c.isHidden = x + w > b.width - pad
            x += w + 6
        }
        let top = topBar.frame.minY
        let bottom = chipY + 28 + 8
        scroll.frame = NSRect(x: 0, y: bottom, width: b.width, height: max(0, top - bottom))
        empty.frame = scroll.frame
        layoutMessages()
    }

    private func layoutMessages() {
        let w = scroll.contentSize.width
        guard w > 0 else { return }
        var y: CGFloat = 8
        for bubble in bubbles {
            let h = bubble.height(width: w - pad * 2)
            bubble.frame = NSRect(x: pad, y: y, width: w - pad * 2, height: h)
            y += h + 12
        }
        content.frame = NSRect(x: 0, y: 0, width: w, height: max(y, scroll.contentSize.height))
    }
}

/// The field: Return sends, ⇧Return starts a new line.
final class PageChatTextView: NSTextView {
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76, !event.modifierFlags.contains(.shift), !hasMarkedText() {
            onReturn()
            return
        }
        super.keyDown(with: event)
    }
}

/// The page the chat reads, over the field: its icon, title and site.
final class PageChatContextChip: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let host = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 12, weight: .medium)
        host.font = .systemFont(ofSize: 10.5)
        host.textColor = .secondaryLabelColor
        for l in [title, host] { l.lineBreakMode = .byTruncatingTail; l.cell?.usesSingleLineMode = true }
        addSubview(icon); addSubview(title); addSubview(host)
        setAccessibilityIdentifier("pageChat.context")
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(title t: String?, host h: String?, icon image: NSImage?) {
        title.stringValue = t?.isEmpty == false ? t! : "This page"
        host.stringValue = h ?? ""
        icon.image = image ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        needsLayout = true
    }

    var fittingWidth: CGFloat { 8 + 20 + 8 + max(title.intrinsicContentSize.width, host.intrinsicContentSize.width) + 12 }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.07 : 0.04).cgColor
    }

    override func layout() {
        super.layout()
        viewDidChangeEffectiveAppearance()
        let b = bounds
        icon.frame = NSRect(x: 8, y: (b.height - 18) / 2, width: 18, height: 18)
        let x = icon.frame.maxX + 8, w = max(0, b.width - x - 8)
        title.frame = NSRect(x: x, y: b.height / 2 - 1, width: w, height: 16)
        host.frame = NSRect(x: x, y: b.height / 2 - 15, width: w, height: 14)
    }
}

/// What shows before the first question.
private final class PageChatEmptyView: NSView {
    private let glyph = NSImageView()
    private let title = NSTextField(labelWithString: "Ask about this page")
    private let detail = NSTextField(wrappingLabelWithString: "Questions are answered from the page in front. Select text first to ask about just that part.")

    override init(frame: NSRect) {
        super.init(frame: frame)
        glyph.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 26, weight: .light))
        glyph.contentTintColor = .tertiaryLabelColor
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.alignment = .center
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .tertiaryLabelColor
        detail.alignment = .center
        addSubview(glyph); addSubview(title); addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let b = bounds, w = min(260, b.width - 40)
        let dh = ceil(detail.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 400)).height)
        let total = 32 + 10 + 20 + 6 + dh
        var y = b.midY + total / 2
        y -= 32; glyph.frame = NSRect(x: b.midX - 16, y: y, width: 32, height: 32)
        y -= 10 + 20; title.frame = NSRect(x: b.midX - w / 2, y: y, width: w, height: 20)
        y -= 6 + dh; detail.frame = NSRect(x: b.midX - w / 2, y: y, width: w, height: dh)
    }
}

/// One message: the reader's on the right in a tinted bubble; the answer as plain text, with
/// Markdown's emphasis and lists, and a Copy button once it's done.
final class PageChatBubble: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let background = NSView()
    private let copyButton = NSButton()
    private var dark = false

    var entry = PageChatEntry(role: .user, text: "") { didSet { if entry != oldValue { render() } } }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.cornerCurve = .continuous
        addSubview(background)
        label.isSelectable = true
        label.font = .systemFont(ofSize: 13)
        label.allowsEditingTextAttributes = true
        addSubview(label)
        copyButton.isBordered = false
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        copyButton.contentTintColor = .tertiaryLabelColor
        copyButton.toolTip = "Copy"
        copyButton.target = self
        copyButton.action = #selector(copy(_:))
        addSubview(copyButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshColors(dark: Bool) {
        self.dark = dark
        render()
    }

    @objc private func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.text, forType: .string)
    }

    private func render() {
        let user = entry.role == .user
        background.isHidden = !user
        background.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(dark ? 0.35 : 0.14).cgColor
        copyButton.isHidden = user || entry.pending || entry.failed || entry.text.isEmpty
        if entry.pending, entry.text.isEmpty {
            label.attributedStringValue = NSAttributedString(string: "Reading the page…", attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor])
        } else if entry.failed {
            label.attributedStringValue = NSAttributedString(string: entry.text, attributes: [
                .font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.systemRed])
        } else if user {
            label.attributedStringValue = NSAttributedString(string: entry.text, attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        } else {
            label.attributedStringValue = Self.markdown(entry.text)
        }
        needsLayout = true
        superview?.needsLayout = true
    }

    /// Inline Markdown (bold, italic, code, links) with "- " and "1. " lines kept as lists.
    static func markdown(_ text: String) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
        let out = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        for (i, raw) in lines.enumerated() {
            var line = raw
            var indent: CGFloat = 0
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                line = "•  " + trimmed.dropFirst(2)
                indent = 14
            } else if let dot = trimmed.firstIndex(of: "."), trimmed[..<dot].allSatisfy(\.isNumber), !trimmed[..<dot].isEmpty,
                      trimmed[trimmed.index(after: dot)...].hasPrefix(" ") {
                indent = 16
                line = trimmed
            } else if trimmed.hasPrefix("#") {
                line = String(trimmed.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                line = "**\(line)**"
            }
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            let piece: NSMutableAttributedString
            if let parsed = try? AttributedString(markdown: line, options: options) {
                piece = NSMutableAttributedString(parsed)
            } else {
                piece = NSMutableAttributedString(string: line)
            }
            let range = NSRange(location: 0, length: piece.length)
            piece.enumerateAttribute(.inlinePresentationIntent, in: range) { value, r, _ in
                var font = NSFont.systemFont(ofSize: 13)
                if let raw = value as? UInt {
                    let intent = InlinePresentationIntent(rawValue: raw)
                    if intent.contains(.code) { font = .monospacedSystemFont(ofSize: 12, weight: .regular) }
                    if intent.contains(.stronglyEmphasized) { font = .systemFont(ofSize: 13, weight: .semibold) }
                    if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                }
                piece.addAttribute(.font, value: font, range: r)
            }
            piece.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
            let para = NSMutableParagraphStyle()
            para.headIndent = indent
            para.paragraphSpacing = 4
            piece.addAttribute(.paragraphStyle, value: para, range: range)
            out.append(piece)
            if i < lines.count - 1 { out.append(NSAttributedString(string: "\n", attributes: base)) }
        }
        return out
    }

    private func labelSize(width: CGFloat) -> NSSize {
        label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude))
    }

    func height(width: CGFloat) -> CGFloat {
        if entry.role == .user { return ceil(labelSize(width: width * 0.85 - 24).height) + 16 }
        return ceil(labelSize(width: width).height) + (copyButton.isHidden ? 0 : 22)
    }

    override func layout() {
        super.layout()
        let b = bounds
        if entry.role == .user {
            let maxW = b.width * 0.85 - 24
            let s = labelSize(width: maxW)
            let w = min(maxW, ceil(s.width) + 2)
            let h = ceil(s.height)
            background.frame = NSRect(x: b.width - w - 24, y: 0, width: w + 24, height: h + 16)
            label.frame = NSRect(x: background.frame.minX + 12, y: 8, width: w, height: h)
        } else {
            let h = ceil(labelSize(width: b.width).height)
            label.frame = NSRect(x: 0, y: 0, width: b.width, height: h)
            copyButton.frame = NSRect(x: -2, y: h + 4, width: 18, height: 16)
        }
    }
}
