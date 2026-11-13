import AppKit

private extension NSMenuItem {
    /// A sender whose tag names the find action, as NSTextView's find bar reads it.
    static func findTag(_ action: NSTextFinder.Action) -> NSMenuItem {
        let item = NSMenuItem()
        item.tag = action.rawValue
        return item
    }
}

/// Window ▸ Notes (⌥⌘N): one plain-text page kept in Drift, like textarea.org, for quick text.
/// It lives in the data folder as notes.txt, not in a website's storage, so clearing browsing
/// data leaves it alone. Saved half a second after typing stops, and again when the window
/// closes or Drift quits. The window keeps its size and place; its subtitle counts the words.
@MainActor
final class NotesWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    static let shared = NotesWindowController()

    /// Where the page is kept: notes.txt in Drift's data folder (DRIFT_DATA_DIR's in a test copy).
    static var fileURL: URL { AppPaths.file("notes.txt") }

    private let textView: NSTextView
    private var saveWork: DispatchWorkItem?
    private var loaded = false

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        window.title = "Notes"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 320, height: 240)
        window.tabbingMode = .disallowed
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        textView = scroll.documentView as! NSTextView
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 24, height: 22)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes[.paragraphStyle] = paragraph
        textView.setAccessibilityLabel("Notes")
        window.contentView = scroll
        super.init(window: window)
        window.delegate = self
        textView.delegate = self
        window.setFrameAutosaveName("DriftNotes")
        if !window.setFrameUsingName("DriftNotes") { window.center() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotesWindowController.shared.saveNow() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Shows the page in front, or closes it when it is already in front (⌥⌘N toggles).
    func toggle() {
        if let window, window.isKeyWindow { window.performClose(nil); return }
        show()
    }

    func show() {
        load()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(textView)
        NSApp.activate()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let text = (try? String(contentsOf: Self.fileURL, encoding: .utf8)) ?? ""
        textView.string = text
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        textView.undoManager?.removeAllActions()
        updateCount()
    }

    /// Drift's commands while Notes is the key window: ⌘W closes it, ⌘F and ⌘G search the page.
    /// False for everything else, which goes on to the browser window as usual.
    func handle(action id: String) -> Bool {
        guard let window, window.isKeyWindow else { return false }
        switch id {
        case "closeTab", "closeWindow":
            window.performClose(nil)
        case "find":
            textView.performFindPanelAction(NSMenuItem.findTag(.showFindInterface))
        case "findNext":
            textView.performFindPanelAction(NSMenuItem.findTag(.nextMatch))
        case "findPrevious":
            textView.performFindPanelAction(NSMenuItem.findTag(.previousMatch))
        default:
            return false
        }
        return true
    }

    // MARK: Saving

    func textDidChange(_ notification: Notification) {
        updateCount()
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        guard loaded else { return }
        let url = Self.fileURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try textView.string.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            DriftLog.note("notes: couldn't save (\(error.localizedDescription))")
        }
    }

    func windowWillClose(_ notification: Notification) { saveNow() }

    private func updateCount() {
        let words = textView.string.split { $0.isWhitespace || $0.isNewline }.count
        window?.subtitle = words == 1 ? "1 word" : "\(words) words"
    }
}
