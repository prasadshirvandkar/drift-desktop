import AppKit
import CoreImage
import SwiftUI
import DriftCore

/// The page a question was asked about, as its chip showed it.
struct PageChatAttachment {
    /// Which chip it is: its place in the context list.
    var key = ""
    var title: String?
    var host: String?
    var icon: NSImage?
    var others = 0
}

/// A passage an answer can cite, and the tab it's on.
struct PageChatSource: Equatable {
    var tabID: UUID?
    var passage: String
}

/// One message in Page Chat as it shows.
struct PageChatEntry: Equatable {
    var role: PageChat.Role
    var text: String
    /// An answer's state: reading the page, thinking, arriving, then done, failed or stopped.
    var phase: PageChat.Phase = .done
    /// What it did before answering ("Read “Title”").
    var steps: [String] = []
    /// What the answer's citations point at: [n] is element n - 1.
    var sources: [PageChatSource] = []
    /// Questions the reader might ask next, offered under the last answer.
    var followUps: [String] = []

    /// Nothing to show yet: the page is being read, or the model is thinking.
    var pending: Bool { phase == .reading || phase == .thinking }
    var failed: Bool { phase == .failed }
    /// The answer is still arriving: it reveals as it comes, with a caret at its end.
    var arriving: Bool { phase.inProgress }
}

/// Page Chat in the side panel's card (PageChatController): a bar with New Chat, the model and
/// Close; the conversation; the quick actions; and the field, with the page it reads over it.
final class PageChatView: NSView, NSTextViewDelegate {
    var onSend: (String) -> Void = { _ in }
    var onAction: (PageChat.Action) -> Void = { _ in }
    var onNewChat: () -> Void = {}
    var onClose: () -> Void = {}
    var onStop: () -> Void = {}
    var onOpenLink: (URL) -> Void = { _ in }
    var onRetry: () -> Void = {}
    /// Regenerate on the last answer.
    var onRegenerate: () -> Void = {}
    /// A suggested follow-up clicked.
    var onFollowUp: (String) -> Void = { _ in }
    /// A question edited and sent again: its index in the entries and the new text.
    var onResend: (Int, String) -> Void = { _, _ in }
    /// A citation clicked in an answer: the answer's index in the entries, and the citation's number.
    var onCite: (Int, Int) -> Void = { _, _ in }
    /// The model menu's items, asked for each time it opens.
    var modelMenu: () -> NSMenu = { NSMenu() }
    /// The look picked in the Aa menu: kept by the controller.
    var onAppearance: (PageChatAppearance) -> Void = { _ in }
    /// How the conversation and the field read (text size, font, spacing).
    var look = PageChatAppearance() {
        didSet {
            guard look != oldValue else { return }
            applyAppearance()
            onAppearance(look)
        }
    }

    private let topBar = NSView()
    private let newChatButton = ToolbarGlyphButton()
    private let appearanceButton = ToolbarGlyphButton()
    private let closeButton = ToolbarGlyphButton()
    private let modelButton = NSButton(title: "", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let content = FlippedView()
    private var bubbles: [PageChatBubble] = []
    private let empty = PageChatEmptyView()
    private var chips: [NSButton] = []
    private let composer = NSView()
    /// The tabs a question reads, over the field (none: a general question).
    private var contextChips: [PageChatContextChip] = []
    private let addTabsButton = NSButton()
    private let picker = PageChatTabPicker()
    /// The "@query" being typed, while the picker filters by it.
    private var mentionRange: NSRange?
    private var pickerMonitor: Any?
    /// The question being edited: its index in the entries.
    private(set) var editingIndex: Int?
    private let editingNote = NSTextField(labelWithString: "")
    private let cancelEditButton = NSButton(title: "Cancel", target: nil, action: nil)
    /// A chip's ✕: its index in the chips.
    var onRemoveContext: (Int) -> Void = { _ in }
    /// The picker's tabs for what's typed after "@" (empty: all of them).
    var pickerRows: (String) -> [PageChatPickerRow] = { _ in [] }
    /// A tab picked to read too.
    var onAddTab: (UUID) -> Void = { _ in }
    private let fieldScroll = NSScrollView()
    let field = PageChatTextView()
    private let placeholder = NSTextField(labelWithString: "Ask a question about this page…")
    private let sendButton = NSButton()
    private(set) var entries: [PageChatEntry] = []
    private(set) var busy = false

    override var isFlipped: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(topBar)
        for b in [newChatButton, closeButton] { topBar.addSubview(b) }
        newChatButton.action = { [weak self] in self?.onNewChat() }
        topBar.addSubview(appearanceButton)
        appearanceButton.action = { [weak self] in self?.showAppearanceMenu() }
        appearanceButton.setAccessibilityIdentifier("pageChat.appearance")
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
        empty.wantsLayer = true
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
        // A round + at the composer's bottom left, Send's mirror.
        addTabsButton.isBordered = false
        addTabsButton.wantsLayer = true
        addTabsButton.layer?.cornerRadius = 14
        addTabsButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add Tabs")?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .bold))
        addTabsButton.toolTip = "Add tabs to ask about (or type @)"
        addTabsButton.target = self
        addTabsButton.action = #selector(toggleTabPicker)
        addTabsButton.setAccessibilityIdentifier("pageChat.addTabs")
        composer.addSubview(addTabsButton)
        let pencil = NSTextAttachment()
        pencil.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        let note = NSMutableAttributedString(attachment: pencil)
        note.append(NSAttributedString(string: " Editing your question"))
        note.addAttributes([.font: NSFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: NSColor.controlAccentColor],
                           range: NSRange(location: 0, length: note.length))
        editingNote.attributedStringValue = note
        editingNote.isHidden = true
        editingNote.wantsLayer = true
        composer.addSubview(editingNote)
        cancelEditButton.isBordered = false
        cancelEditButton.attributedTitle = NSAttributedString(string: "Cancel", attributes: [
            .font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor])
        cancelEditButton.target = self
        cancelEditButton.action = #selector(cancelEditing)
        cancelEditButton.isHidden = true
        cancelEditButton.wantsLayer = true
        composer.addSubview(cancelEditButton)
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
        field.onUpInEmpty = { [weak self] in self?.editLastQuestion() ?? false }
        field.onPickerKey = { [weak self] key in self?.pickerKey(key) ?? false }
        field.onFocus = { [weak self] in self?.setExpanded(true) }
        field.onBlur = { [weak self] in
            guard let self, self.field.string.isEmpty, self.picker.isHidden else { return }
            self.setExpanded(false)
        }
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
        picker.onPick = { [weak self] id in self?.pick(id) }
        addSubview(picker)
        refreshColors()
        syncSendButton()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private var dark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    /// The space's backdrop behind the chat (the sidebar's: its blur, lift and colours), once a
    /// space's theme is set.
    private var backdrop: NSView?

    /// The chat wears the space's theme, as Dia's does the browser's: the sidebar's backdrop
    /// behind it, and the space's light or dark for its text and controls, whatever the Mac's.
    func setTheme(_ palette: SpacePalette) {
        backdrop?.removeFromSuperview()
        let v = SidebarCreationMenuColors(sidebar: palette).backdrop?() ?? NSView()
        v.frame = bounds
        v.autoresizingMask = [.width, .height]
        for s in v.subviews { s.frame = v.bounds; s.autoresizingMask = [.width, .height] }
        addSubview(v, positioned: .below, relativeTo: nil)
        backdrop = v
        appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        empty.colors = palette.gradientColors.map { NSColor($0) }
        refreshColors()
    }

    private func refreshColors() {
        let ink = dark ? NSColor(white: 1, alpha: 0.85) : NSColor(white: 0, alpha: 0.75)
        layer?.backgroundColor = backdrop != nil ? NSColor.clear.cgColor
            : (dark ? NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.16, alpha: 1)
                    : NSColor(calibratedRed: 0.95, green: 0.97, blue: 0.99, alpha: 1)).cgColor
        let hover = NSColor(white: dark ? 1 : 0, alpha: 0.08)
        appearanceButton.configure(symbol: "textformat.size", image: nil, help: "Text Size and Font", enabled: true, width: 28, iconSize: 13,
                                   tint: ink.withAlphaComponent(0.6), hover: hover)
        newChatButton.configure(symbol: "square.and.pencil", image: nil, help: "New Chat", enabled: true, width: 28, iconSize: 13,
                                tint: ink.withAlphaComponent(0.6), hover: hover)
        closeButton.configure(symbol: "xmark", image: nil, help: "Close Chat", enabled: true, width: 28, iconSize: 12,
                              tint: ink.withAlphaComponent(0.6), hover: hover)
        modelButton.contentTintColor = ink.withAlphaComponent(0.7)
        for b in chips {
            b.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.08 : 0.05).cgColor
            b.contentTintColor = ink.withAlphaComponent(b.isEnabled ? 0.75 : 0.75 * 0.35)
        }
        chipInk = ink
        // On the space's backdrop the composer is a lighter pane of it (Dia's), else a solid card.
        composer.layer?.backgroundColor = (backdrop != nil
            ? (dark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 1, alpha: 0.72))
            : (dark ? NSColor(white: 0.19, alpha: 1) : NSColor.white)).cgColor
        composer.layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: 0.08).cgColor
        addTabsButton.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.12 : 0.07).cgColor
        addTabsButton.contentTintColor = ink.withAlphaComponent(0.7)
        field.textColor = .labelColor
        field.insertionPointColor = .controlAccentColor
        for b in bubbles { b.refreshColors(dark: dark) }
        syncSendButton()
    }

    // MARK: State

    func setModel(name: String, symbol: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        modelButton.image = image
        modelButton.attributedTitle = NSAttributedString(string: " \(name) ▾", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: modelButton.contentTintColor ?? .secondaryLabelColor])
        needsLayout = true
    }

    /// The tabs a question reads, as chips over the field, in order. A new chip pops in; a
    /// removed one fades out.
    func setContext(_ items: [PageChatAttachment]) {
        let animate = window != nil
        var next: [PageChatContextChip] = [], added: [PageChatContextChip] = []
        for item in items {
            if let c = contextChips.first(where: { $0.shown.key == item.key }) {
                c.set(item)
                next.append(c)
            } else {
                let c = PageChatContextChip()
                c.set(item)
                c.onRemove = { [weak self, weak c] in
                    guard let self, let c, let i = self.contextChips.firstIndex(where: { $0 === c }) else { return }
                    self.onRemoveContext(i)
                }
                c.isHidden = shownCompact
                composer.addSubview(c)
                next.append(c)
                added.append(c)
            }
        }
        // A removed chip shrinks and fades where it was, then goes.
        for c in contextChips where !next.contains(where: { $0 === c }) {
            c.onRemove = {}
            if animate, !c.isHidden { PageChatSpring.tuck(c) { c.removeFromSuperview() } } else { c.removeFromSuperview() }
        }
        contextChips = next
        syncPlaceholder()
        if !picker.isHidden { refreshPicker() }
        // A tab added to the folded composer opens it, showing the tabs it reads.
        if !added.isEmpty, animate, !entries.isEmpty, !expanded {
            expanded = true
            syncCompact()
            return
        }
        guard animate, !shownCompact else { needsLayout = true; return }
        glide(popping: added)
    }

    /// Lays out again with the composer's parts gliding to their places on a springy curve (the
    /// list's edge on a plain one); `popping` chips spring in where they land, `stagger` apart.
    private func glide(popping: [PageChatContextChip] = [], stagger: TimeInterval = 0) {
        foldedLayout = shownCompact
        guard window != nil else { needsLayout = true; return }
        let parts: [NSView] = [composer, sendButton, addTabsButton, fieldScroll, placeholder, editingNote, cancelEditButton] + chips
            + contextChips.filter { c in !popping.contains { $0 === c } }
        let edges: [NSView] = [scroll, empty]
        let moving = parts + edges
        let before = moving.map(\.frame)
        layout()
        let after = moving.map(\.frame)
        for (i, c) in popping.enumerated() {
            c.isHidden = false
            PageChatSpring.springIn(c, delay: Double(i) * stagger)
        }
        guard !Motion.reduced else { return }
        for (v, f) in zip(moving, before) { v.frame = f }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = PageChatMotion.foldDuration
            // Overshoots a touch and settles: a spring's feel for frames.
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.3, 0.64, 1)
            for (v, f) in zip(parts, after.prefix(parts.count)) { v.animator().frame = f }
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = PageChatMotion.foldDuration
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            for (v, f) in zip(edges, after.suffix(edges.count)) { v.animator().frame = f }
        }
    }

    /// What a new question carries over its bubble: the first tab, and how many more.
    private var shownAttachment: PageChatAttachment? {
        guard var a = contextChips.first?.shown else { return nil }
        a.others = contextChips.count - 1
        return a
    }

    private func syncPlaceholder() {
        empty.text = contextChips.isEmpty ? "Ask anything" : contextChips.count > 1 ? "Ask about these tabs" : "Ask about this page"
        placeholder.stringValue = shownCompact ? "Ask another question…"
            : contextChips.isEmpty ? "Ask anything…"
            : contextChips.count > 1 ? "Ask a question about these tabs…" : "Ask a question about this page…"
    }

    // MARK: The tab picker

    @objc private func toggleTabPicker() {
        if picker.isHidden { showPicker(mention: nil) } else { hidePicker() }
        focusField()
    }

    private func showPicker(mention: NSRange?) {
        mentionRange = mention
        refreshPicker()
        needsLayout = true
        layoutSubtreeIfNeeded()
        guard picker.isHidden else { return }
        PageChatAnimation.setShown(picker, true, duration: Motion.duration(Motion.fade))
        if window != nil { picker.popIn() }
        pickerMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window == self.window else { return event }
            let p = self.convert(event.locationInWindow, from: nil)
            if !self.picker.frame.contains(p), !self.addTabsButton.convert(self.addTabsButton.bounds, to: self).contains(p) {
                self.hidePicker()
            }
            return event
        }
    }

    private func hidePicker() {
        mentionRange = nil
        if let m = pickerMonitor { NSEvent.removeMonitor(m); pickerMonitor = nil }
        guard !picker.isHidden else { return }
        PageChatAnimation.setShown(picker, false, duration: Motion.duration(Motion.quick))
    }

    private func refreshPicker() {
        let query = mentionRange.map { (field.string as NSString).substring(with: NSRange(location: $0.location + 1, length: $0.length - 1)) } ?? ""
        picker.set(rows: pickerRows(query))
        needsLayout = true
    }

    private func pick(_ id: UUID) {
        if let r = mentionRange, NSMaxRange(r) <= (field.string as NSString).length {
            field.textStorage?.replaceCharacters(in: r, with: "")
            field.setSelectedRange(NSRange(location: r.location, length: 0))
            field.didChangeText()
        }
        hidePicker()
        onAddTab(id)
        focusField()
    }

    /// The field's keys while the picker shows: true when the picker took it.
    private func pickerKey(_ key: PageChatTextView.PickerKey) -> Bool {
        guard !picker.isHidden else { return false }
        switch key {
        case .up: picker.move(-1)
        case .down: picker.move(1)
        case .pick:
            guard !picker.rows.isEmpty else { hidePicker(); return mentionRange != nil }
            picker.pickHighlighted()
        case .escape: hidePicker()
        }
        return true
    }

    /// "@" typed: the picker opens, filtered by what follows; the caret leaving it closes it.
    private func syncMention() {
        let caret = field.selectedRange().location
        if let m = PageChat.mention(in: field.string, caret: caret) {
            showPicker(mention: m.range)
        } else if mentionRange != nil {
            hidePicker()
        }
    }

    func update(entries new: [PageChatEntry], busy: Bool) {
        let wasAtBottom = isScrolledToBottom
        if let e = editingIndex, !(new.indices.contains(e) && new[e].role == .user) { endEditing() }
        var entering: [PageChatBubble] = []
        if busy != self.busy, window != nil { PageChatAnimation.crossfade(sendButton) }
        self.busy = busy
        while bubbles.count > new.count { bubbles.removeLast().removeFromSuperview() }
        while bubbles.count < new.count {
            let b = PageChatBubble()
            b.onOpenLink = { [weak self] url in self?.onOpenLink(url) }
            b.onResize = { [weak self] in self?.messagesResized() }
            b.onRetry = { [weak self] in self?.onRetry() }
            b.onRegenerate = { [weak self] in self?.onRegenerate() }
            b.onFollowUp = { [weak self] q in self?.onFollowUp(q) }
            b.onEdit = { [weak self, weak b] in
                guard let self, let b, let i = self.bubbles.firstIndex(where: { $0 === b }) else { return }
                self.beginEditing(i)
            }
            b.look = look
            b.onCite = { [weak self, weak b] n in
                guard let self, let b, let i = self.bubbles.firstIndex(where: { $0 === b }) else { return }
                self.onCite(i, n)
            }
            b.wantsLayer = true
            content.addSubview(b)
            bubbles.append(b)
            entering.append(b)
        }
        for (b, e) in zip(bubbles, new) where entering.contains(where: { $0 === b }) {
            // A new message starts from its own state, not by changing from an empty one.
            b.entry = e
            b.refreshColors(dark: dark)
        }
        for (b, e) in zip(bubbles, new) { b.entry = e }
        // Regenerate is on the last answer, once it's done.
        for (i, b) in bubbles.enumerated() { b.isLast = i == new.count - 1 && !busy }
        entries = new
        // A new question carries the page it was asked about, over its bubble (Dia's).
        for b in entering where b.entry.role == .user { b.attachment = shownAttachment }
        if window != nil { PageChatAnimation.setShown(empty, new.isEmpty, duration: Motion.duration(Motion.fade)) } else { empty.isHidden = !new.isEmpty }
        syncSendButton()
        syncCompact()
        layoutMessages()
        if wasAtBottom || new.last?.role == .user || !entering.isEmpty { scrollToBottom() }
        if window != nil { entering.forEach { PageChatAnimation.enter($0) } }
    }

    func focusField() { window?.makeFirstResponder(field) }

    /// An answer grew as it revealed: the list makes room, following it down if it was at the bottom.
    private func messagesResized() {
        let wasAtBottom = isScrolledToBottom
        layoutMessages()
        if wasAtBottom { scrollToBottom() }
    }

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
        // Send and Stop cross-fade as a reply starts or ends (typing alone keeps the glyph).
        if sendButton.toolTip != nil, sendButton.toolTip != (busy ? "Stop" : "Send") { sendButton.crossFade("glyph") }
        sendButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: busy ? "Stop" : "Send")?
            .withSymbolConfiguration(.init(pointSize: busy ? 10 : 13, weight: .bold))
        sendButton.toolTip = busy ? "Stop" : "Send"
        let on = busy || hasText
        // The fill eases between idle and ready, so typing the first character doesn't snap it to accent.
        let fill = (on ? NSColor.controlAccentColor : NSColor(white: dark ? 1 : 0, alpha: 0.12)).cgColor
        if let layer = sendButton.layer, layer.backgroundColor != fill {
            let d = window == nil ? 0 : Motion.duration(Motion.fade)
            if d > 0 {
                let a = CABasicAnimation(keyPath: "backgroundColor")
                a.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
                a.toValue = fill
                a.duration = d
                a.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(a, forKey: "fill")
            }
            layer.backgroundColor = fill
        }
        sendButton.isEnabled = on
        placeholder.isHidden = !field.string.isEmpty
        setChipsEnabled(!busy && !shownCompact)
    }

    // MARK: Input

    /// The chips' ink, for their disabled dimming (a tinted button stays at full ink otherwise).
    private var chipInk: NSColor?

    private func setChipsEnabled(_ on: Bool) {
        for b in chips where b.isEnabled != on {
            b.isEnabled = on
            if let chipInk { b.setTint(chipInk.withAlphaComponent(on ? 0.75 : 0.75 * 0.35)) }
        }
    }

    @objc private func chipPressed(_ sender: NSButton) { onAction(PageChat.Action.allCases[sender.tag]) }

    /// drift://debug?pageChatAction=: the chip, as a click would press it.
    func debugAction(_ action: PageChat.Action) {
        guard let chip = chips.first(where: { $0.tag == PageChat.Action.allCases.firstIndex(of: action) }) else { return }
        chipPressed(chip)
    }

    @objc private func sendPressed() { busy ? onStop() : submit() }

    private func submit() {
        let text = field.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let index = editingIndex {
            field.string = ""
            endEditing()
            textDidChange(Notification(name: NSText.didChangeNotification))
            onResend(index, text)
            return
        }
        guard !busy else { return }
        hidePicker()
        expanded = false
        field.string = ""
        textDidChange(Notification(name: NSText.didChangeNotification))
        onSend(text)
    }

    // MARK: Editing a question

    /// The question at `index` goes back in the field; sending it asks it again in its place,
    /// and what came after it goes.
    func beginEditing(_ index: Int) {
        guard entries.indices.contains(index), entries[index].role == .user else { return }
        editingIndex = index
        field.string = entries[index].text
        field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
        textDidChange(Notification(name: NSText.didChangeNotification))
        PageChatAnimation.setShown(editingNote, true)
        PageChatAnimation.setShown(cancelEditButton, true)
        syncCompact()
        focusField()
    }

    @objc private func cancelEditing() {
        field.string = ""
        endEditing()
        textDidChange(Notification(name: NSText.didChangeNotification))
    }

    private func endEditing() {
        editingIndex = nil
        PageChatAnimation.setShown(editingNote, false)
        PageChatAnimation.setShown(cancelEditButton, false)
        syncCompact()
    }

    /// ↑ in an empty field: the last question, to edit.
    private func editLastQuestion() -> Bool {
        guard editingIndex == nil, let i = entries.lastIndex(where: { $0.role == .user }) else { return false }
        beginEditing(i)
        return true
    }

    // MARK: Appearance

    /// The field, the placeholder and every message in the picked look.
    private func applyAppearance() {
        field.font = look.font(13)
        placeholder.font = look.font(13)
        for b in bubbles { b.look = look }
        textDidChange(Notification(name: NSText.didChangeNotification))
        layoutMessages()
        needsLayout = true
    }

    /// The Aa menu: text size, font and line spacing for the conversation.
    private func appearanceMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let a = look
        func header(_ title: String) {
            let h = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            h.isEnabled = false
            menu.addItem(h)
        }
        func item(_ title: String, key: String = "", on: Bool = false, enabled: Bool = true, font: NSFont? = nil,
                  _ next: PageChatAppearance) {
            let it = PageChatMenuAction.item(title, on: on) { [weak self] in self?.look = next }
            it.keyEquivalent = key
            it.keyEquivalentModifierMask = key.isEmpty ? [] : .command
            it.isEnabled = enabled
            if let font { it.attributedTitle = NSAttributedString(string: title, attributes: [.font: font]) }
            menu.addItem(it)
        }
        header("Text Size: \(Int(a.textSize)) pt")
        item("Bigger", key: "+", enabled: a.canGrow, a.bigger())
        item("Smaller", key: "-", enabled: a.canShrink, a.smaller())
        item("Actual Size", key: "0", enabled: a.textSize != PageChatAppearance.defaultSize,
             PageChatAppearance(font: a.font, spacing: a.spacing))
        menu.addItem(.separator())
        header("Font")
        for f in PageChatAppearance.Font.allCases {
            var next = a
            next.font = f
            item(f.title, on: a.font == f, font: next.face(13), next)
        }
        menu.addItem(.separator())
        header("Line Spacing")
        for sp in PageChatAppearance.Spacing.allCases {
            var next = a
            next.spacing = sp
            item(sp.title, on: a.spacing == sp, next)
        }
        if !a.isDefault {
            menu.addItem(.separator())
            item("Reset to Default", PageChatAppearance())
        }
        return menu
    }

    private func showAppearanceMenu() {
        appearanceMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: appearanceButton.bounds.height + 4), in: appearanceButton)
    }

    /// ⌘+, ⌘− and ⌘0 size the chat's text while it has the keys (the page's zoom otherwise).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]) == .command,
              let responder = window?.firstResponder as? NSView, responder.isDescendant(of: self) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "=", "+": look = look.bigger(); return true
        case "-": look = look.smaller(); return true
        case "0": look.textSize = PageChatAppearance.defaultSize; return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    @objc private func showModelMenu() {
        let menu = modelMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: modelButton.bounds.height + 4), in: modelButton)
    }

    func textDidChange(_ notification: Notification) {
        syncSendButton()
        syncMention()
        needsLayout = true
    }

    override func cancelOperation(_ sender: Any?) {
        if !picker.isHidden { hidePicker() } else if editingIndex != nil { cancelEditing() } else { onClose() }
    }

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
        appearanceButton.frame = NSRect(x: newChatButton.frame.maxX + 2, y: (barH - 28) / 2, width: 28, height: 28)
        closeButton.frame = NSRect(x: b.width - 8 - 28, y: (barH - 28) / 2, width: 28, height: 28)
        let ms = modelButton.fittingSize
        let mw = min(ms.width, max(0, closeButton.frame.minX - appearanceButton.frame.maxX - 16))
        modelButton.frame = NSRect(x: closeButton.frame.minX - 6 - mw, y: (barH - ms.height) / 2, width: mw, height: ms.height)

        let fh = fieldHeight
        if foldedLayout {
            layoutCompact(fieldHeight: fh)
            layoutPicker()
            return
        }
        composer.layer?.cornerRadius = 16
        let cw = b.width - pad * 2
        let rows = chipRows(width: cw)
        let composerH = (rows.height > 0 ? PageChatContextChip.inset + rows.height : 4) + 8 + fh + 8 + 30 + 10
        composer.frame = NSRect(x: pad, y: pad, width: cw, height: composerH)
        placeChips(rows, composerHeight: composerH)
        sendButton.frame = NSRect(x: cw - 10 - 28, y: 10, width: 28, height: 28)
        addTabsButton.frame = NSRect(x: 10, y: 10, width: 28, height: 28)
        fieldScroll.frame = NSRect(x: 12, y: sendButton.frame.maxY + 6, width: cw - 24, height: fh)
        let en = editingNote.fittingSize, cs = cancelEditButton.fittingSize
        editingNote.frame = NSRect(x: addTabsButton.frame.maxX + 8, y: sendButton.frame.midY - en.height / 2, width: en.width, height: en.height)
        cancelEditButton.frame = NSRect(x: editingNote.frame.maxX + 8, y: sendButton.frame.midY - cs.height / 2, width: cs.width, height: cs.height)
        field.frame.size.width = fieldScroll.contentSize.width
        field.minSize = NSSize(width: 0, height: fh)
        placeholder.sizeToFit()
        placeholder.frame.origin = NSPoint(x: 12, y: fieldScroll.frame.maxY - placeholder.frame.height)

        var x = pad
        let chipY = composer.frame.maxY + 10
        for c in chips {
            let w = ceil(c.fittingSize.width) + 22
            c.frame = NSRect(x: x, y: chipY, width: w, height: 28)
            c.isHidden = x + w > b.width - pad
            c.alphaValue = 1
            x += w + 6
        }
        let top = topBar.frame.minY
        let bottom = chipY + 28 + 8
        scroll.frame = NSRect(x: 0, y: bottom, width: b.width, height: max(0, top - bottom))
        empty.frame = scroll.frame
        layoutMessages()
        layoutPicker()
    }

    /// The chips in rows as wide as the composer: their frames measured down from the top of
    /// the block, and its height.
    private func chipRows(width cw: CGFloat) -> (chips: [NSRect], height: CGFloat) {
        let inset = PageChatContextChip.inset, h = PageChatContextChip.height, gap: CGFloat = 6
        var x = inset, y: CGFloat = 0, out: [NSRect] = []
        for c in contextChips {
            let w = min(cw - inset * 2, c.fittingWidth)
            if x > inset, x + w > cw - inset { x = inset; y += h + gap }
            out.append(NSRect(x: x, y: y, width: w, height: h))
            x += w + gap
        }
        return (out, out.isEmpty ? 0 : y + h)
    }

    /// The chips' rows at the composer's top.
    private func placeChips(_ rows: (chips: [NSRect], height: CGFloat), composerHeight: CGFloat) {
        let top = composerHeight - PageChatContextChip.inset
        for (c, f) in zip(contextChips, rows.chips) {
            c.frame = NSRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            c.isHidden = false
            c.alphaValue = 1
            PageChatSpring.untuck(c)
        }
    }

    /// The picker over the composer, as wide as it.
    private func layoutPicker() {
        let h = picker.preferredHeight
        let top = topBar.frame.minY - 8
        picker.frame = NSRect(x: composer.frame.minX, y: min(composer.frame.maxY + 6, top - h), width: composer.frame.width, height: h)
    }

    /// Once the conversation has started, the composer folds to one line, Dia's "Ask another
    /// question…": the field, Ask About Other Tabs and Send in a row; the page chip and the
    /// quick actions step aside (each question carries its page over its bubble instead).
    private var compact: Bool { !entries.isEmpty && editingIndex == nil && !expanded }
    private var shownCompact = false
    /// The folded composer opened again: the field clicked or focused, or a tab added. Sending
    /// folds it, as does leaving an empty field.
    private var expanded = false
    /// Which fold the last change asked for: a later one wins over a step still waiting.
    private var foldGeneration = 0
    /// The fold the layout shows: it follows `shownCompact` once the chips have tucked away.
    private var foldedLayout = false

    func setExpanded(_ on: Bool) {
        guard on != expanded else { return }
        expanded = on
        syncCompact()
    }

    private func syncCompact() {
        guard compact != shownCompact else { return }
        shownCompact = compact
        setChipsEnabled(!busy && !compact)
        syncPlaceholder()
        foldGeneration += 1
        let generation = foldGeneration
        guard window != nil, !Motion.reduced else {
            for c in contextChips { PageChatSpring.untuck(c); c.isHidden = shownCompact }
            foldedLayout = shownCompact
            needsLayout = true
            return
        }
        if shownCompact {
            // The chips tuck away first, then the composer springs down to one line.
            let shown = contextChips.filter { !$0.isHidden }
            shown.forEach { PageChatSpring.tuck($0) }
            let wait = shown.isEmpty ? 0 : Motion.quick
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.foldGeneration == generation else { return }
                self.glide()
            }
        } else {
            // It springs open, and the chips pop in one after another.
            glide(popping: contextChips, stagger: 0.03)
        }
    }

    private func layoutCompact(fieldHeight fh: CGFloat) {
        let b = bounds
        let rowH = max(44, fh + 26)
        composer.frame = NSRect(x: pad, y: pad, width: b.width - pad * 2, height: rowH)
        composer.layer?.cornerRadius = min(22, rowH / 2)
        let cw = composer.bounds.width
        sendButton.frame = NSRect(x: cw - 8 - 28, y: (rowH - 28) / 2, width: 28, height: 28)
        addTabsButton.frame = NSRect(x: 8, y: (rowH - 28) / 2, width: 28, height: 28)
        let fx = addTabsButton.frame.maxX + 8
        fieldScroll.frame = NSRect(x: fx, y: (rowH - fh) / 2, width: max(0, sendButton.frame.minX - 8 - fx), height: fh)
        field.frame.size.width = fieldScroll.contentSize.width
        field.minSize = NSSize(width: 0, height: fh)
        placeholder.sizeToFit()
        placeholder.frame.origin = NSPoint(x: fx, y: fieldScroll.frame.maxY - placeholder.frame.height)
        // Folded away; still the tabs the next question reads.
        for c in contextChips {
            c.frame.origin.y = rowH - PageChatContextChip.inset - c.frame.height
            c.isHidden = true
        }
        for c in chips { c.alphaValue = 0 }
        let top = topBar.frame.minY
        let bottom = composer.frame.maxY + 8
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
            y += h + CGFloat(look.messageSpacing)
        }
        content.frame = NSRect(x: 0, y: 0, width: w, height: max(y, scroll.contentSize.height))
    }
}

/// The field: Return sends, ⇧Return starts a new line.
final class PageChatTextView: NSTextView {
    var onReturn: () -> Void = {}
    /// ↑ in an empty field; true when it was used.
    var onUpInEmpty: () -> Bool = { false }
    enum PickerKey { case up, down, pick, escape }
    /// Clicked or focused, and focus leaving.
    var onFocus: () -> Void = {}
    var onBlur: () -> Void = {}

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onFocus() } }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onBlur() } }
        return ok
    }

    override func mouseDown(with event: NSEvent) {
        onFocus()
        super.mouseDown(with: event)
    }
    /// A key the tab picker may take while it shows: true when it did.
    var onPickerKey: (PickerKey) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            let key: PickerKey? = switch event.keyCode {
            case 126: .up
            case 125: .down
            case 36, 76, 48: event.modifierFlags.contains(.shift) ? nil : .pick
            case 53: .escape
            default: nil
            }
            if let key, onPickerKey(key) { return }
        }
        if event.keyCode == 36 || event.keyCode == 76, !event.modifierFlags.contains(.shift), !hasMarkedText() {
            onReturn()
            return
        }
        if event.keyCode == 126, string.isEmpty, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, onUpInEmpty() {
            return
        }
        super.keyDown(with: event)
    }
}

/// What shows before the first question.
private final class PageChatEmptyView: NSView {
    private let glow = CALayer()
    private let title = NSTextField(labelWithString: "Ask about this page")
    /// The Space's colours the glow is made of (none: the accent colour).
    var colors: [NSColor] = [] { didSet { renderedKey = nil; needsLayout = true } }
    var text = "Ask about this page" {
        didSet { guard text != oldValue else { return }; title.stringValue = text }
    }
    private var renderedKey: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        glow.contentsGravity = .resize
        glow.magnificationFilter = .linear
        layer?.addSublayer(glow)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.alignment = .center
        addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        renderedKey = nil
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds, w = min(260, b.width - 40)
        title.frame = NSRect(x: b.midX - w / 2, y: b.midY - 10, width: w, height: 20)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = b
        CATransaction.commit()
        renderGlow()
    }

    /// The glow: a few large soft colour blobs, blurred heavily, drawn once per theme and size
    /// (small, then scaled up, which softens it further). Static: no timers, no animation.
    private func renderGlow() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let size = NSSize(width: max(1, (bounds.width / 4).rounded()), height: max(1, (bounds.height / 4).rounded()))
        guard bounds.width > 8, bounds.height > 8 else { return }
        var base = colors.compactMap { $0.usingColorSpace(.sRGB) }.filter { $0.saturationComponent > 0.08 }
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        if base.isEmpty { base = [accent] }
        // Three blobs: the theme's colours, and hue-shifted neighbours when it has fewer.
        var blobs = Array(base.prefix(3))
        while blobs.count < 3 {
            let c = blobs[blobs.count - 1]
            blobs.append(NSColor(hue: (c.hueComponent + 0.09).truncatingRemainder(dividingBy: 1),
                                 saturation: c.saturationComponent, brightness: c.brightnessComponent, alpha: 1))
        }
        let key = "\(Int(size.width))x\(Int(size.height)) \(dark) " + blobs.map { "\($0.redComponent),\($0.greenComponent),\($0.blueComponent)" }.joined(separator: ";")
        guard key != renderedKey else { return }
        renderedKey = key
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let alpha: CGFloat = dark ? 0.42 : 0.34
        // Centres and radii as fractions of the area, overlapping around its middle.
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.32, 0.58, 0.55), (0.70, 0.50, 0.50), (0.50, 0.34, 0.45)]
        for (c, (fx, fy, fr)) in zip(blobs, spots) {
            let center = CGPoint(x: CGFloat(w) * fx, y: CGFloat(h) * fy)
            let r = min(CGFloat(w), CGFloat(h)) * fr
            let colors = [c.withAlphaComponent(alpha).cgColor, c.withAlphaComponent(0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) else { continue }
            ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: r, options: [])
        }
        guard let drawn = ctx.makeImage() else { return }
        let input = CIImage(cgImage: drawn)
        let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: Double(min(w, h)) / 10).cropped(to: input.extent)
        glow.contents = CIContext(options: nil).createCGImage(blurred, from: input.extent) ?? drawn
    }
}

/// One message: the reader's on the right in a tinted bubble. An answer shows its steps, then
/// "Reading the page…" and "Thinking…" until it starts, then its Markdown (PageChatMarkdownView)
/// as it arrives, with Copy once it's done; or what went wrong, with Try Again.
final class PageChatBubble: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let answer = PageChatMarkdownView()
    private let background = NSView()
    private let copyButton = NSButton()
    private let steps = PageChatStepsView()
    private let status = PageChatStatusView()
    private let error = PageChatErrorView()
    private let note = NSTextField(labelWithString: "Stopped")
    private var dark = false
    var onOpenLink: (URL) -> Void = { _ in } { didSet { answer.onOpenLink = onOpenLink } }
    var onRetry: () -> Void = {} { didSet { error.onRetry = onRetry } }
    var onCite: (Int) -> Void = { _ in } { didSet { answer.onCite = onCite } }
    var onRegenerate: () -> Void = {}
    var onEdit: () -> Void = {}
    var onFollowUp: (String) -> Void = { _ in }
    private var followUpButtons: [NSButton] = []
    /// The last message, with nothing arriving: its answer can be regenerated.
    var isLast = false { didSet { if isLast != oldValue { render(from: entry) } } }
    private let regenerateButton = NSButton()
    private let editButton = NSButton()
    private var hovering = false
    /// The answer's height changed while it revealed.
    var onResize: () -> Void = {}
    private var reveal = PageChatReveal()
    /// Whether this answer was seen arriving: one that was already done shows whole at once.
    private var animatesReveal = false
    private var revealLink: FrameLink?
    private var lastTick: CFTimeInterval = 0
    private var shownText: String?
    private var shownFade = 0
    private let caret = NSView()
    /// The page this question was asked about, in a chip over its bubble (Dia's): a soft box
    /// with the page's icon, title and host, laid out by the bubble itself.
    private let attachmentBox = NSView()
    private let attachmentIcon = NSImageView()
    private let attachmentTitle = NSTextField(labelWithString: "")
    private let attachmentHost = NSTextField(labelWithString: "")
    var attachment: PageChatAttachment? {
        didSet {
            if let a = attachment {
                attachmentTitle.stringValue = a.title?.isEmpty == false ? a.title! : "This page"
                attachmentHost.stringValue = PageChat.otherTabsNote(a.others) ?? a.host ?? ""
                attachmentIcon.image = a.icon ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
            }
            render(from: nil)
        }
    }
    private var attachmentWidth: CGFloat {
        8 + 20 + 8 + max(attachmentTitle.intrinsicContentSize.width, attachmentHost.intrinsicContentSize.width) + 12
    }
    private static let attachmentHeight: CGFloat = 40
    private static let showsCaret = false
    private var showsAttachment: Bool { entry.role == .user && attachment != nil }
    /// "Thought for 4 seconds ›" over an answer, as Dia's: how long it took to start. A click
    /// shows what it did meanwhile (its steps), folded away by default.
    private let thoughtButton = NSButton()
    private var thinkingSince: Date?
    private var thoughtSeconds: Int?
    private var stepsOpen = false
    private var showsThought: Bool { entry.role == .assistant && thoughtSeconds != nil && !showsStatus && !entry.failed }
    /// The passages the answer cited, listed under it once it's done.
    private let sourcesList = PageChatSourcesView()
    private var cited: [PageChatSourcesView.Item] = []
    private var showsSources: Bool { showsCopy && !cited.isEmpty }
    private var showsSteps: Bool { entry.role == .assistant && !entry.steps.isEmpty && (!showsThought || stepsOpen) }

    var entry = PageChatEntry(role: .user, text: "") { didSet { if entry != oldValue { render(from: oldValue) } } }
    /// The conversation's look: a change draws the message again in it.
    var look = PageChatAppearance() {
        didSet {
            guard look != oldValue else { return }
            label.font = look.font(13)
            note.font = look.font(11)
            status.look = look
            steps.look = look
            error.look = look
            shownText = nil
            followUpButtons.forEach { $0.removeFromSuperview() }
            followUpButtons = []
            render(from: nil)
        }
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.cornerCurve = .continuous
        addSubview(background)
        label.isSelectable = true
        label.font = .systemFont(ofSize: 13)
        addSubview(label)
        for v: NSView in [answer, steps, status, error, note] {
            v.wantsLayer = true
            v.isHidden = true
            addSubview(v)
        }
        note.font = .systemFont(ofSize: 11)
        note.textColor = .tertiaryLabelColor
        caret.wantsLayer = true
        caret.layer?.cornerRadius = 1
        caret.isHidden = true
        addSubview(caret)
        sourcesList.isHidden = true
        sourcesList.onPick = { [weak self] n in self?.onCite(n) }
        sourcesList.onResize = { [weak self] in
            self?.needsLayout = true
            self?.superview?.needsLayout = true
            self?.onResize()
        }
        addSubview(sourcesList)
        attachmentBox.wantsLayer = true
        attachmentBox.layer?.cornerRadius = 10
        attachmentBox.layer?.cornerCurve = .continuous
        attachmentIcon.imageScaling = .scaleProportionallyUpOrDown
        attachmentTitle.font = .systemFont(ofSize: 12, weight: .medium)
        attachmentHost.font = .systemFont(ofSize: 10.5)
        attachmentHost.textColor = .secondaryLabelColor
        for l in [attachmentTitle, attachmentHost] { l.lineBreakMode = .byTruncatingTail; l.cell?.usesSingleLineMode = true }
        for v: NSView in [attachmentBox, attachmentIcon, attachmentTitle, attachmentHost] {
            v.isHidden = true
            addSubview(v)
        }
        thoughtButton.isBordered = false
        thoughtButton.target = self
        thoughtButton.action = #selector(thoughtPressed)
        thoughtButton.wantsLayer = true
        thoughtButton.isHidden = true
        thoughtButton.setAccessibilityIdentifier("pageChat.thought")
        addSubview(thoughtButton)
        copyButton.isBordered = false
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        copyButton.contentTintColor = .tertiaryLabelColor
        copyButton.toolTip = "Copy"
        copyButton.target = self
        copyButton.action = #selector(copy(_:))
        copyButton.wantsLayer = true
        addSubview(copyButton)
        for (b, symbol, tip, id) in [(regenerateButton, "arrow.clockwise", "Regenerate", "pageChat.regenerate"),
                                     (editButton, "pencil", "Edit Question", "pageChat.edit")] {
            b.isBordered = false
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            b.contentTintColor = .tertiaryLabelColor
            b.toolTip = tip
            b.target = self
            b.wantsLayer = true
            b.isHidden = true
            b.setAccessibilityIdentifier(id)
            addSubview(b)
        }
        regenerateButton.action = #selector(regeneratePressed)
        editButton.action = #selector(editPressed)
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshColors(dark: Bool) {
        self.dark = dark
        render(from: nil)
    }

    @objc private func regeneratePressed() { onRegenerate() }

    @objc private func thoughtPressed() {
        stepsOpen.toggle()
        render(from: entry)
    }

    private var showsFollowUps: Bool { entry.role == .assistant && isLast && entry.phase == .done && !entry.followUps.isEmpty }

    /// The suggested follow-ups under the last answer, once it's done: they come in one after
    /// another, each a moment after the last.
    private func syncFollowUps(animate: Bool) {
        let wanted = showsFollowUps ? entry.followUps : []
        guard wanted != followUpButtons.compactMap(\.toolTip) else { return }
        followUpButtons.forEach { $0.removeFromSuperview() }
        followUpButtons = wanted.enumerated().map { i, q in
            let b = NSButton(title: q, target: self, action: #selector(followUpPressed(_:)))
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 12
            b.layer?.cornerCurve = .continuous
            b.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(dark ? 0.18 : 0.09).cgColor
            b.image = NSImage(systemSymbolName: "arrow.turn.down.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            b.imagePosition = .imageLeading
            b.imageHugsTitle = true
            b.contentTintColor = .controlAccentColor
            b.attributedTitle = NSAttributedString(string: " " + q, attributes: [
                .font: look.font(12, weight: .medium), .foregroundColor: NSColor.controlAccentColor])
            (b.cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
            b.toolTip = q
            b.tag = i
            b.setAccessibilityIdentifier("pageChat.followUp.\(i)")
            addSubview(b)
            if animate {
                b.alphaValue = 0
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(i)) { [weak b] in
                    guard let b else { return }
                    b.alphaValue = 1
                    PageChatAnimation.enter(b)
                }
            }
            return b
        }
        needsLayout = true
    }

    @objc private func followUpPressed(_ sender: NSButton) {
        guard entry.followUps.indices.contains(sender.tag) else { return }
        onFollowUp(entry.followUps[sender.tag])
    }
    @objc private func editPressed() { onEdit() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; syncEdit() }
    override func mouseExited(with event: NSEvent) { hovering = false; syncEdit() }

    /// The pencil beside a question shows while the pointer is over it.
    private func syncEdit() {
        PageChatAnimation.setShown(editButton, entry.role == .user && hovering, duration: 0.12)
    }

    @objc private func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.text, forType: .string)
    }

    /// The answer as it shows, for drift://debug.
    var renderedAnswer: String { answer.renderedText }

    private var showsMarkdown: Bool { entry.role == .assistant && !entry.failed && !entry.text.isEmpty }
    private var showsStatus: Bool { entry.role == .assistant && entry.pending && entry.text.isEmpty }
    private var showsRegenerate: Bool { entry.role == .assistant && isLast && entry.phase.canAnswerAgain }
    private var showsCopy: Bool { entry.role == .assistant && (entry.phase == .done || entry.phase == .stopped) && !entry.text.isEmpty }

    /// `old` is the entry before (nil: the same entry, redrawn): what changed fades between them.
    private func render(from old: PageChatEntry?) {
        let user = entry.role == .user
        let animate = old != nil && window != nil
        func show(_ v: NSView, _ on: Bool) {
            if animate { PageChatAnimation.setShown(v, on) } else { v.isHidden = !on; v.alphaValue = 1 }
        }
        background.isHidden = !user
        // Dia's question: a deep accent pill with white text on a dark theme.
        background.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(dark ? 0.55 : 0.16).cgColor
        label.isHidden = !user
        for v: NSView in [attachmentBox, attachmentIcon, attachmentTitle, attachmentHost] { v.isHidden = !showsAttachment }
        attachmentBox.layer?.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.08 : 0.05).cgColor
        if user {
            label.attributedStringValue = NSAttributedString(string: entry.text, attributes: [
                .font: look.font(13), .foregroundColor: dark ? NSColor.white : NSColor.labelColor])
        } else {
            // How long it thought: from "Reading…"/"Thinking…" to the answer's first words.
            if entry.pending, thinkingSince == nil { thinkingSince = Date() }
            if !entry.pending, !entry.text.isEmpty, thoughtSeconds == nil, let since = thinkingSince {
                thoughtSeconds = max(1, Int(Date().timeIntervalSince(since).rounded()))
            }
            if let n = thoughtSeconds {
                let title = NSMutableAttributedString(string: "Thought for \(n) second\(n == 1 ? "" : "s") ", attributes: [
                    .font: look.font(12, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor])
                title.append(NSAttributedString(string: stepsOpen ? "⌄" : "›", attributes: [
                    .font: look.font(12, weight: .semibold), .foregroundColor: NSColor.tertiaryLabelColor]))
                thoughtButton.attributedTitle = title
                thoughtButton.setAccessibilityLabel(stepsOpen ? "Hide what it did" : "Show what it did")
            }
            show(thoughtButton, showsThought)
            steps.set(entry.steps)
            show(steps, showsSteps)
            if entry.phase.status != nil { status.set(entry.phase) }
            show(status, showsStatus)
            error.set(message: entry.failed ? entry.text : "")
            show(error, entry.failed)
            show(note, entry.phase == .stopped)
            // Each passage cited, in the order first cited, that the answer's sources still have.
            // Read only once it's done: while it arrives the list doesn't show.
            cited = showsCopy && !entry.sources.isEmpty
                ? PageChatCitationTidy.numbers(PageChatMarkdown.parse(entry.text))
                    .filter { $0 >= 1 && $0 <= entry.sources.count }
                    .map { PageChatSourcesView.Item(number: $0, passage: entry.sources[$0 - 1].passage) }
                : []
            sourcesList.look = look
            sourcesList.set(cited)
            let sourcesArrive = animate && showsSources && sourcesList.isHidden
            show(sourcesList, showsSources)
            if sourcesArrive, !PageChatAnimation.reduceMotion { sourcesList.playEntrance() }
            show(copyButton, showsCopy)
            show(regenerateButton, showsRegenerate)
            syncFollowUps(animate: animate)
            answer.isHidden = !showsMarkdown
            if showsMarkdown {
                if animate, answer.alphaValue == 1, old?.text.isEmpty == true { PageChatAnimation.crossfade(answer) }
                if entry.arriving { animatesReveal = true }
                reveal.receive(entry.text.count, finished: !entry.arriving)
                if !animatesReveal || PageChatAnimation.reduceMotion { reveal.catchUp() }
                showRevealed()
                if !reveal.caughtUp || reveal.fading > 0 { startRevealing() }
            } else {
                placeCaret()
            }
        }
        needsLayout = true
        superview?.needsLayout = true
        onResize()
    }

    /// What has revealed so far, read as Markdown still arriving until it's all shown.
    private func showRevealed() {
        let text = reveal.count >= entry.text.count ? entry.text : String(entry.text.prefix(reveal.count))
        let fade = PageChatAnimation.reduceMotion ? 0 : reveal.fading
        if text != shownText || fade != shownFade {
            let arriving = entry.arriving || !reveal.caughtUp
            answer.set(blocks: PageChatCitationTidy.tidy(PageChatMarkdown.parse(text, streaming: arriving)), fadeTail: fade,
                       citations: entry.sources.map(\.passage), look: look)
            shownText = text
            shownFade = fade
            needsLayout = true
            onResize()
        }
        placeCaret()
    }

    private func startRevealing() {
        guard revealLink == nil, window != nil else { return }
        lastTick = 0
        let link = fastDisplayLink(target: self, selector: #selector(stepReveal(_:)))
        link.add(to: .main, forMode: .common)
        revealLink = link
    }

    private func stopRevealing() {
        revealLink?.invalidate()
        revealLink = nil
    }

    @objc private func stepReveal(_ link: FrameLink) {
        let now = link.targetTimestamp
        let dt = lastTick == 0 ? 1 / 60.0 : min(0.05, now - lastTick)
        lastTick = now
        reveal.step(dt)
        showRevealed()
        if reveal.caughtUp, reveal.fading == 0 { stopRevealing() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopRevealing() } else if !reveal.caughtUp || reveal.fading > 0 { startRevealing() }
    }

    /// No caret at the end of an answer arriving: its last words fade in instead (Dia's).
    private func placeCaret() {
        guard showsMarkdown, entry.arriving, Self.showsCaret, let r = answer.endCaretRect() else {
            caret.isHidden = true
            caret.layer?.removeAnimation(forKey: "blink")
            return
        }
        caret.frame = answer.convert(r, to: self)
        caret.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        caret.isHidden = false
        if caret.layer?.animation(forKey: "blink") == nil, !PageChatAnimation.reduceMotion {
            let blink = CABasicAnimation(keyPath: "opacity")
            blink.fromValue = 1
            blink.toValue = 0.15
            blink.duration = PageChatReveal.caretBlink / 2
            blink.autoreverses = true
            blink.repeatCount = .infinity
            blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            caret.layer?.add(blink, forKey: "blink")
        }
    }

    private func labelSize(width: CGFloat) -> NSSize {
        label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude))
    }

    private struct Frames {
        var steps = NSRect.zero, status = NSRect.zero, error = NSRect.zero, answer = NSRect.zero
        var note = NSRect.zero, copy = NSRect.zero, thought = NSRect.zero, sources = NSRect.zero
        var followUps: [NSRect] = []
        var height: CGFloat = 0
    }

    /// An answer's parts, top to bottom.
    private func frames(width w: CGFloat) -> Frames {
        var f = Frames()
        var y: CGFloat = 0
        // Thinking: "Thinking…" first, what it's doing under it (Dia's). Answering: "Thought for
        // N seconds ›", its steps under that when opened, then the answer.
        func placeSteps() {
            guard showsSteps else { return }
            let h = steps.height(width: w)
            f.steps = NSRect(x: 0, y: y, width: w, height: h)
            y += h + 6
        }
        if showsStatus {
            f.status = NSRect(x: 0, y: y, width: w, height: status.fittingHeight)
            y += status.fittingHeight
            if showsSteps { y += 6 }
            placeSteps()
        } else {
            if showsThought {
                let th = max(18, ceil(thoughtButton.fittingSize.height))
                f.thought = NSRect(x: 0, y: y, width: min(w, ceil(thoughtButton.fittingSize.width) + 4), height: th)
                y += th + 6
            }
            placeSteps()
        }
        if showsStatus {
            // Nothing else while it thinks.
        } else if entry.failed {
            let h = error.height(width: w)
            f.error = NSRect(x: 0, y: y, width: w, height: h)
            y += h
        } else if showsMarkdown {
            let h = answer.height(width: w)
            f.answer = NSRect(x: 0, y: y, width: w, height: h)
            y += h
        }
        if entry.phase == .stopped {
            let nh = ceil(note.intrinsicContentSize.height)
            f.note = NSRect(x: 0, y: y + 4, width: w, height: nh)
            y += nh + 4
        }
        if showsSources {
            let h = sourcesList.height(width: w)
            f.sources = NSRect(x: 0, y: y + 12, width: w, height: h)
            y += 12 + h
        }
        if showsCopy || showsRegenerate {
            f.copy = NSRect(x: -2, y: y + 6, width: 18, height: 16)
            y += 24
        }
        if showsFollowUps {
            y += 6
            for b in followUpButtons {
                let width = min(w, ceil(b.fittingSize.width) + 20)
                let h = max(26, ceil(b.fittingSize.height) + 8)
                f.followUps.append(NSRect(x: 0, y: y, width: width, height: h))
                y += h + 6
            }
        }
        f.height = y
        return f
    }

    func height(width: CGFloat) -> CGFloat {
        if entry.role == .user {
            return ceil(labelSize(width: width * 0.85 - 24).height) + 16 + (showsAttachment ? Self.attachmentHeight + 6 : 0)
        }
        return frames(width: width).height
    }

    override func layout() {
        super.layout()
        let b = bounds
        if entry.role == .user {
            let maxW = b.width * 0.85 - 24
            let s = labelSize(width: maxW)
            let w = min(maxW, ceil(s.width) + 2)
            let h = ceil(s.height)
            // The page it was asked about over it, right-aligned like the bubble.
            var top: CGFloat = 0
            if showsAttachment {
                let cw = min(b.width * 0.85, attachmentWidth), ch = Self.attachmentHeight
                let box = NSRect(x: b.width - cw, y: 0, width: cw, height: ch)
                attachmentBox.frame = box
                attachmentIcon.frame = NSRect(x: box.minX + 8, y: (ch - 18) / 2, width: 18, height: 18)
                let tx = attachmentIcon.frame.maxX + 8, tw = max(0, box.maxX - 8 - tx)
                // The bubble is flipped: the title above the host.
                attachmentTitle.frame = NSRect(x: tx, y: ch / 2 - 16, width: tw, height: 16)
                attachmentHost.frame = NSRect(x: tx, y: ch / 2 + 1, width: tw, height: 14)
                top = ch + 6
            }
            background.frame = NSRect(x: b.width - w - 28, y: top, width: w + 28, height: h + 18)
            background.layer?.cornerRadius = min(18, (h + 18) / 2)
            label.frame = NSRect(x: background.frame.minX + 14, y: top + 9, width: w, height: h)
            editButton.frame = NSRect(x: background.frame.minX - 26, y: top + (h + 18 - 20) / 2, width: 20, height: 20)
        } else {
            let f = frames(width: b.width)
            // A part fading out keeps its place until it's gone.
            if showsSteps { steps.frame = f.steps }
            if showsThought { thoughtButton.frame = f.thought }
            if showsSources { sourcesList.frame = f.sources }
            if showsStatus { status.frame = f.status }
            if entry.failed { error.frame = f.error }
            if showsMarkdown { answer.frame = f.answer }
            if entry.phase == .stopped { note.frame = f.note }
            if showsCopy { copyButton.frame = f.copy }
            for (b, r) in zip(followUpButtons, f.followUps) { b.frame = r }
            if showsRegenerate { regenerateButton.frame = f.copy.offsetBy(dx: showsCopy ? 24 : 0, dy: 0) }
            placeCaret()
        }
    }
}
