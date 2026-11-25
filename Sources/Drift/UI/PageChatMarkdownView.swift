import AppKit

/// An answer's Markdown (DriftCore PageChatMarkdown) drawn in a TextKit 1 text view: headings,
/// emphasis, inline and fenced code (monospaced, on a rounded card with a Copy button), lists to
/// any depth, block quotes, tables and rules. Links open in a new tab through `onOpenLink`.
final class PageChatMarkdownView: NSView, NSTextViewDelegate {
    var onOpenLink: (URL) -> Void = { _ in }
    /// A citation pill clicked: its number.
    var onCite: (Int) -> Void = { _ in }

    private let storage = NSTextStorage()
    private let layoutManager = NSLayoutManager()
    private let container = NSTextContainer(size: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
    let textView: NSTextView
    private var codeButtons: [PageChatCodeCopyButton] = []
    private var codeBlocks: [(block: NSTextBlock, code: String)] = []
    private(set) var blocks: [PageChatMarkdown.Block] = []

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        textView = NSTextView(frame: frame, textContainer: container)
        super.init(frame: frame)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.delegate = self
        textView.linkTextAttributes = [.foregroundColor: NSColor.controlAccentColor, .cursor: NSCursor.pointingHand]
        textView.setAccessibilityIdentifier("pageChat.answer")
        addSubview(textView)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The answer's text as shown, for drift://debug and VoiceOver.
    var renderedText: String { storage.string }

    /// `fadeTail`: the last characters fade in, the newest nearly clear (an answer arriving).
    func set(blocks new: [PageChatMarkdown.Block], fadeTail: Int = 0, citations: [String] = [],
             look: PageChatAppearance = PageChatAppearance()) {
        blocks = new
        let built = PageChatMarkdownRenderer.attributed(new, tips: citations, look: look)
        codeBlocks = built.code
        let text = NSMutableAttributedString(attributedString: built.text)
        PageChatMarkdownRenderer.fade(text, tail: fadeTail)
        storage.setAttributedString(text)
        syncCodeButtons()
        needsLayout = true
    }

    func height(width: CGFloat) -> CGFloat {
        guard !storage.string.isEmpty else { return 0 }
        if container.size.width != width { container.size = NSSize(width: width, height: .greatestFiniteMagnitude) }
        layoutManager.ensureLayout(for: container)
        return ceil(layoutManager.usedRect(for: container).height)
    }

    /// The end of the text, in this view: where the caret sits while an answer arrives.
    func endCaretRect() -> NSRect? {
        let n = layoutManager.numberOfGlyphs
        guard n > 0 else { return nil }
        layoutManager.ensureLayout(for: container)
        let last = n - 1
        let line = layoutManager.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil)
        let glyph = layoutManager.boundingRect(forGlyphRange: NSRange(location: last, length: 1), in: container)
        let font = (storage.attribute(.font, at: max(0, storage.length - 1), effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 13)
        let h = ceil(font.ascender - font.descender)
        return NSRect(x: glyph.maxX + 2, y: line.maxY - h - 1, width: 2, height: h)
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        if container.size.width != w { container.size = NSSize(width: w, height: .greatestFiniteMagnitude) }
        textView.frame = bounds
        layoutManager.ensureLayout(for: container)
        placeCodeButtons()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        textView.needsDisplay = true
    }

    private func syncCodeButtons() {
        while codeButtons.count > codeBlocks.count { codeButtons.removeLast().removeFromSuperview() }
        while codeButtons.count < codeBlocks.count {
            let b = PageChatCodeCopyButton()
            addSubview(b)
            codeButtons.append(b)
        }
        for (b, c) in zip(codeButtons, codeBlocks) { b.code = c.code }
    }

    private func placeCodeButtons() {
        for (b, c) in zip(codeButtons, codeBlocks) {
            let range = storage.range(of: c.block)
            guard range.length > 0 else { b.isHidden = true; continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layoutManager.boundsRect(for: c.block, glyphRange: glyphs)
            b.isHidden = rect.isEmpty
            let size = b.fittingSize
            b.frame = NSRect(x: rect.maxX - size.width - 6, y: rect.minY + 4, width: size.width, height: size.height)
        }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        if url?.scheme == PageChatMarkdownRenderer.citationScheme, let n = Int(url?.absoluteString.split(separator: ":").last ?? "") {
            onCite(n)
            return true
        }
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return true }
        onOpenLink(url)
        return true
    }
}

private extension NSTextStorage {
    /// Where the paragraphs in `block` are.
    func range(of block: NSTextBlock) -> NSRange {
        var found: NSRange?
        enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: length)) { value, r, _ in
            guard let p = value as? NSParagraphStyle, p.textBlocks.contains(where: { $0 === block }) else { return }
            found = found.map { NSUnionRange($0, r) } ?? r
        }
        return found ?? NSRange(location: 0, length: 0)
    }
}

/// Copy on a code block's card; "Copied" for a moment after.
final class PageChatCodeCopyButton: NSButton {
    var code = ""
    private var resetWork: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .inline
        imagePosition = .imageLeading
        target = self
        action = #selector(copyCode)
        toolTip = "Copy Code"
        setAccessibilityLabel("Copy Code")
        show(copied: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func show(copied: Bool) {
        image = NSImage(systemSymbolName: copied ? "checkmark" : "doc.on.doc", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        attributedTitle = NSAttributedString(string: copied ? " Copied" : " Copy", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor])
        contentTintColor = .secondaryLabelColor
    }

    @objc private func copyCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        show(copied: true)
        resetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.show(copied: false) }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

/// A text block drawn as a rounded card (code), a bar on the left (quote) or a hairline (rule).
final class PageChatTextBlock: NSTextBlock {
    enum Kind { case code(language: String?), quote, rule }
    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
        super.init()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func drawBackground(withFrame frameRect: NSRect, in controlView: NSView?, characterRange charRange: NSRange,
                                 layoutManager: NSLayoutManager) {
        let dark = (controlView?.effectiveAppearance ?? NSApp.effectiveAppearance).bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let r = frameRect.insetBy(dx: 0, dy: 0)
        switch kind {
        case .code(let language):
            // The block's frame includes its margins: the card is what's inside them.
            let card = NSRect(x: r.minX + width(for: .margin, edge: .minX), y: r.minY + width(for: .margin, edge: .minY),
                              width: r.width - width(for: .margin, edge: .minX) - width(for: .margin, edge: .maxX),
                              height: r.height - width(for: .margin, edge: .minY) - width(for: .margin, edge: .maxY))
            let path = NSBezierPath(roundedRect: card, xRadius: 8, yRadius: 8)
            NSColor(white: dark ? 1 : 0, alpha: dark ? 0.07 : 0.045).setFill()
            path.fill()
            NSColor(white: dark ? 1 : 0, alpha: dark ? 0.09 : 0.07).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            if let language, !language.isEmpty {
                let label = NSAttributedString(string: language, attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor])
                label.draw(at: NSPoint(x: card.minX + 10, y: card.minY + 6))
            }
        case .quote:
            let bar = NSRect(x: r.minX + width(for: .margin, edge: .minX), y: r.minY + 2, width: 3, height: r.height - 4)
            NSColor.controlAccentColor.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
        case .rule:
            NSColor.separatorColor.setFill()
            NSRect(x: r.minX, y: r.midY.rounded(), width: r.width, height: 1).fill()
        }
    }
}

/// Builds the attributed text for an answer's blocks.
@MainActor
enum PageChatMarkdownRenderer {
    /// The look the text being built is in (set by `attributed` for the length of one build).
    private static var look = PageChatAppearance()
    private static var bodySize: CGFloat { look.scaled(13) }
    private static var codeSize: CGFloat { look.scaled(12) }
    private static func sz(_ base: CGFloat) -> CGFloat { look.scaled(base) }
    private static let listIndent: CGFloat = 20
    private static let bullets = ["•", "◦", "▪︎"]

    struct Built {
        let text: NSAttributedString
        let code: [(block: NSTextBlock, code: String)]
    }

    private struct Context {
        var indent: CGFloat = 0
        var blocks: [NSTextBlock] = []
        var color: NSColor = .labelColor
        var spacing: CGFloat = 8
        var listDepth = 0
        /// Each citation's passage, shown when the pointer rests on it.
        var tips: [String] = []
    }

    static func attributed(_ blocks: [PageChatMarkdown.Block], tips: [String] = [],
                           look: PageChatAppearance = PageChatAppearance()) -> Built {
        Self.look = look
        let out = NSMutableAttributedString()
        var code: [(NSTextBlock, String)] = []
        var c = Context()
        c.tips = tips
        c.spacing = CGFloat(look.paragraphSpacing)
        append(blocks, to: out, context: c, code: &code)
        // The last paragraph's newline and spacing would only add height under the answer.
        if out.string.hasSuffix("\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        return Built(text: out, code: code)
    }

    /// The last `tail` characters fade in: the newest is nearly clear, older ones solid.
    static func fade(_ text: NSMutableAttributedString, tail: Int) {
        guard tail > 0, text.length > 0 else { return }
        let n = min(tail, text.length)
        let ns = text.string as NSString
        for k in 0..<n {
            let i = text.length - 1 - k
            if ns.character(at: i) == 10 { continue }
            let alpha = CGFloat(k + 1) / CGFloat(n + 1)
            let color = (text.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor) ?? .labelColor
            text.addAttribute(.foregroundColor, value: color.withAlphaComponent(color.alphaComponent * alpha),
                              range: NSRange(location: i, length: 1))
        }
    }

    private static func paragraph(_ c: Context, spacing: CGFloat? = nil, head: CGFloat? = nil) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = CGFloat(look.lineSpacing)
        p.paragraphSpacing = spacing ?? c.spacing
        p.firstLineHeadIndent = c.indent
        p.headIndent = head ?? c.indent
        p.textBlocks = c.blocks
        return p
    }

    private static func append(_ blocks: [PageChatMarkdown.Block], to out: NSMutableAttributedString, context c: Context,
                               code: inout [(NSTextBlock, String)]) {
        for (n, block) in blocks.enumerated() {
            let last = n == blocks.count - 1
            switch block {
            case .paragraph(let spans):
                let p = paragraph(c, spacing: last && c.listDepth > 0 ? sz(3) : c.spacing)
                out.append(inline(spans, size: bodySize, weight: .regular, color: c.color, paragraph: p, tips: c.tips))
                out.append(newline(p))
            case .heading(let level, let spans):
                let size: CGFloat = sz(level == 1 ? 17 : level == 2 ? 15 : 13.5)
                let p = paragraph(c, spacing: sz(4))
                p.paragraphSpacingBefore = n == 0 ? 0 : sz(6)
                out.append(inline(spans, size: size, weight: level <= 2 ? .bold : .semibold, color: c.color, paragraph: p, tips: c.tips))
                out.append(newline(p))
            case .list(let ordered, let start, let items):
                let marker: CGFloat = sz(ordered ? 22 : 16)
                for (k, item) in items.enumerated() {
                    let label = ordered ? "\(start + k)." : bullets[c.listDepth % bullets.count]
                    var inner = c
                    inner.indent = c.indent + marker
                    inner.listDepth = c.listDepth + 1
                    inner.spacing = sz(3)
                    let itemText = NSMutableAttributedString()
                    append(item.isEmpty ? [.paragraph([])] : item, to: itemText, context: inner, code: &code)
                    // The marker hangs in the item's first line, left of its text.
                    let firstEnd = (itemText.string as NSString).range(of: "\n").location
                    let firstRange = NSRange(location: 0, length: firstEnd == NSNotFound ? itemText.length : firstEnd + 1)
                    let base = (itemText.length > 0 ? itemText.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil)
                        ?? paragraph(inner)
                    let p = base.mutableCopy() as! NSMutableParagraphStyle
                    p.firstLineHeadIndent = c.indent
                    p.tabStops = [NSTextTab(textAlignment: .left, location: c.indent + marker)]
                    p.defaultTabInterval = marker
                    itemText.addAttribute(.paragraphStyle, value: p, range: firstRange)
                    let font: NSFont = ordered ? .monospacedDigitSystemFont(ofSize: bodySize, weight: .regular) : look.face(bodySize)
                    itemText.insert(NSAttributedString(string: label + "\t", attributes: [
                        .font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p]), at: 0)
                    out.append(itemText)
                }
                if !last { out.append(spacer(c)) }
                if !last, let lastStyle = out.attribute(.paragraphStyle, at: out.length - 1, effectiveRange: nil) as? NSParagraphStyle {
                    let p = lastStyle.mutableCopy() as! NSMutableParagraphStyle
                    p.paragraphSpacing = c.spacing
                    var r = NSRange()
                    _ = out.attribute(.paragraphStyle, at: out.length - 1, effectiveRange: &r)
                    out.addAttribute(.paragraphStyle, value: p, range: r)
                }
            case .code(let language, let text, _):
                let card = PageChatTextBlock(.code(language: language))
                card.setContentWidth(100, type: .percentageValueType)
                card.setWidth(10, type: .absoluteValueType, for: .padding)
                card.setWidth(28, type: .absoluteValueType, for: .padding, edge: .minY)
                card.setWidth(c.indent, type: .absoluteValueType, for: .margin, edge: .minX)
                card.setWidth(2, type: .absoluteValueType, for: .margin, edge: .minY)
                card.setWidth(c.spacing, type: .absoluteValueType, for: .margin, edge: .maxY)
                var inner = c
                inner.blocks = c.blocks + [card]
                inner.indent = 0
                let p = paragraph(inner, spacing: 0)
                p.lineSpacing = 1
                p.lineBreakMode = .byCharWrapping
                out.append(NSAttributedString(string: (text.isEmpty ? " " : text) + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular), .foregroundColor: c.color,
                    .paragraphStyle: p]))
                code.append((card, text))
            case .quote(let inner):
                let bar = PageChatTextBlock(.quote)
                bar.setContentWidth(100, type: .percentageValueType)
                bar.setWidth(c.indent, type: .absoluteValueType, for: .margin, edge: .minX)
                bar.setWidth(c.spacing, type: .absoluteValueType, for: .margin, edge: .maxY)
                bar.setWidth(13, type: .absoluteValueType, for: .padding, edge: .minX)
                var q = c
                q.blocks = c.blocks + [bar]
                q.indent = 0
                q.color = .secondaryLabelColor
                q.spacing = sz(4)
                append(inner, to: out, context: q, code: &code)
            case .table(let header, let alignments, let rows):
                appendTable(header: header, alignments: alignments, rows: rows, to: out, context: c)
                if !last { out.append(spacer(c)) }
            case .rule:
                let line = PageChatTextBlock(.rule)
                line.setContentWidth(100, type: .percentageValueType)
                line.setWidth(c.indent, type: .absoluteValueType, for: .margin, edge: .minX)
                var inner = c
                inner.blocks = c.blocks + [line]
                let p = paragraph(inner, spacing: c.spacing)
                out.append(NSAttributedString(string: "\u{00A0}\n", attributes: [.font: NSFont.systemFont(ofSize: 6), .paragraphStyle: p]))
            }
        }
    }

    private static func appendTable(header: [[PageChatMarkdown.Span]], alignments: [PageChatMarkdown.Alignment],
                                    rows: [[[PageChatMarkdown.Span]]], to out: NSMutableAttributedString, context c: Context) {
        let table = NSTextTable()
        table.numberOfColumns = max(1, alignments.count)
        table.collapsesBorders = true
        table.hidesEmptyCells = false
        table.setContentWidth(100, type: .percentageValueType)
        table.setWidth(c.indent, type: .absoluteValueType, for: .margin, edge: .minX)
        table.setWidth(c.spacing, type: .absoluteValueType, for: .margin, edge: .maxY)
        let border = NSColor.separatorColor
        for (r, row) in ([header] + rows).enumerated() {
            for col in 0..<table.numberOfColumns {
                let cell = NSTextTableBlock(table: table, startingRow: r, rowSpan: 1, startingColumn: col, columnSpan: 1)
                cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                cell.setBorderColor(border)
                cell.setWidth(5, type: .absoluteValueType, for: .padding)
                cell.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minX)
                cell.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxX)
                if r == 0 { cell.backgroundColor = NSColor(name: nil) { a in
                    NSColor(white: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.05)
                } }
                var inner = c
                inner.blocks = c.blocks + [cell]
                inner.indent = 0
                let p = paragraph(inner, spacing: 0)
                p.lineSpacing = 1
                switch col < alignments.count ? alignments[col] : .leading {
                case .leading: p.alignment = .natural
                case .center: p.alignment = .center
                case .trailing: p.alignment = .right
                }
                let spans = col < row.count ? row[col] : []
                out.append(inline(spans, size: sz(12), weight: r == 0 ? .semibold : .regular, color: c.color, paragraph: p, tips: c.tips))
                out.append(newline(p))
            }
        }
    }

    /// An empty line `c.spacing` high: the gap after a list or a table, whose own last lines sit tight.
    private static func spacer(_ c: Context) -> NSAttributedString {
        let p = paragraph(c, spacing: 0)
        p.lineSpacing = 0
        p.minimumLineHeight = c.spacing
        p.maximumLineHeight = c.spacing
        return NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 2), .paragraphStyle: p])
    }

    private static func newline(_ p: NSParagraphStyle) -> NSAttributedString {
        NSAttributedString(string: "\n", attributes: [.font: look.face(bodySize), .paragraphStyle: p])
    }

    /// A citation's pill: its number in the accent colour on a soft accent capsule, sized to the
    /// text around it. Drawn when shown, so it follows the light or dark it's drawn in.
    static func citationPill(_ n: Int, size: CGFloat) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, (size * 0.72).rounded()), weight: .semibold)
        let label = NSAttributedString(string: "\(n)", attributes: [.font: font])
        let ts = label.size()
        let h = ceil(ts.height) + 3
        let w = max(h, ceil(ts.width) + 9)
        let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            NSColor.controlAccentColor.withAlphaComponent(dark ? 0.28 : 0.14).setFill()
            NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2).fill()
            let ink = dark ? (NSColor.controlAccentColor.blended(withFraction: 0.55, of: .white) ?? .white) : NSColor.controlAccentColor
            NSAttributedString(string: "\(n)", attributes: [.font: font, .foregroundColor: ink])
                .draw(at: NSPoint(x: (w - ts.width) / 2, y: (h - ts.height) / 2))
            return true
        }
        image.accessibilityDescription = "Source \(n)"
        return image
    }

    /// Where a citation pill links: drift-cite:<n>.
    static let citationScheme = "drift-cite"

    static func inline(_ spans: [PageChatMarkdown.Span], size: CGFloat, weight: NSFont.Weight, color: NSColor,
                       paragraph: NSParagraphStyle, tips: [String] = []) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for s in spans {
            if s.style.contains(.citation), let n = Int(s.text) {
                // A small rounded pill on the line, in the accent colour: the passage it cites
                // shows on hover, and a click finds it on the page. Drawn as an image, so it keeps
                // its shape (a text background made a tall square box).
                let body = look.face(size)
                let pill = NSTextAttachment()
                let image = citationPill(n, size: size)
                pill.image = image
                pill.bounds = NSRect(x: 0, y: ((body.capHeight - image.size.height) / 2).rounded(),
                                     width: image.size.width, height: image.size.height)
                let attachment = NSMutableAttributedString(attachment: pill)
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: body, .paragraphStyle: paragraph, .link: URL(string: "\(citationScheme):\(n)")!,
                ]
                if n - 1 < tips.count { attrs[.toolTip] = String(tips[n - 1].prefix(280)) }
                attachment.addAttributes(attrs, range: NSRange(location: 0, length: attachment.length))
                // A narrow no-break space in place of the space before it: the pill never wraps
                // away from the words it cites; one between pills side by side.
                while out.string.hasSuffix(" ") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
                out.append(NSAttributedString(string: "\u{202F}", attributes: [.font: body, .paragraphStyle: paragraph]))
                out.append(attachment)
                continue
            }
            var font: NSFont = s.style.contains(.code) ? .monospacedSystemFont(ofSize: size - 1, weight: weight)
                : look.face(size, weight: s.style.contains(.bold) ? .semibold : weight)
            if s.style.contains(.bold), s.style.contains(.code) { font = .monospacedSystemFont(ofSize: size - 1, weight: .semibold) }
            var slant = false
            if s.style.contains(.italic) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                // A family with no italic (SF Rounded) slants instead, so emphasis still shows.
                slant = !NSFontManager.shared.traits(of: font).contains(.italicFontMask)
            }
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
            if slant { attrs[.obliqueness] = 0.18 }
            if s.style.contains(.code) {
                attrs[.backgroundColor] = NSColor(name: nil) { a in
                    NSColor(white: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.08)
                }
            }
            if s.style.contains(.strike) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = s.link, let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                attrs[.link] = url
                attrs[.toolTip] = link
            }
            out.append(NSAttributedString(string: s.text, attributes: attrs))
        }
        return out
    }
}
