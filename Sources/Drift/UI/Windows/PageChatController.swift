import AppKit
import DriftCEF

/// Page Chat (⇧⌘E, View ▸ Chat About This Page): a chat in the side panel's place, right of the
/// page, that reads the page in front to answer. It shares the place with an extension's side
/// panel, one at a time. The Mac's Apple Intelligence model answers unless the reader picked a
/// model of their own (Settings ▸ Apple Intelligence). One conversation per window; each question
/// reads the page showing when it's asked.
@MainActor
final class PageChatController {
    private unowned let shell: ShellView
    private weak var owner: MainWindowController?
    let view = PageChatView()
    private(set) var isShowing = false
    private var entries: [PageChatEntry] = []
    private var task: Task<Void, Never>?
    private var taskID: UUID?
    /// The tabs each question reads, as chips over the field: the tab in front to start with;
    /// none, a general question.
    private(set) var context = PageChatContextList<UUID>()

    private static let widthKey = "pageChatWidth"
    static var savedWidth: CGFloat {
        get { CGFloat(UserDefaults.standard.object(forKey: widthKey) as? Double ?? 380) }
        set { UserDefaults.standard.set(Double(newValue), forKey: widthKey) }
    }

    init(shell: ShellView, owner: MainWindowController) {
        self.shell = shell
        self.owner = owner
        view.isHidden = true
        view.frame = shell.sidePanel.bounds
        view.autoresizingMask = [.width, .height]
        shell.sidePanel.addSubview(view)
        view.onSend = { [weak self] q in self?.ask(q) }
        view.onAction = { [weak self] a in self?.run(a) }
        view.onNewChat = { [weak self] in self?.newChat() }
        view.onClose = { [weak self] in self?.hide() }
        view.onStop = { [weak self] in self?.stop() }
        view.onRetry = { [weak self] in self?.retry() }
        view.onCite = { [weak self] entry, n in self?.cite(n, in: entry) }
        view.onRegenerate = { [weak self] in self?.regenerate() }
        view.onFollowUp = { [weak self] q in self?.ask(q) }
        view.onResend = { [weak self] index, text in self?.resend(index, text: text) }
        // A link in an answer opens in a new tab beside the page the chat reads.
        view.onOpenLink = { [weak owner] url in
            guard let owner else { return }
            owner.store.createTab(url: url.absoluteString, select: true, window: owner.windowID)
        }
        view.modelMenu = { [weak self] in self?.modelMenu() ?? NSMenu() }
        // The look picked in the Aa menu, kept between launches and shared by every window's chat.
        view.look = PageChatAppearance.saved
        view.onAppearance = { look in
            guard look != PageChatAppearance.saved else { return }
            PageChatAppearance.saved = look
            DriftLog.note("page chat appearance: \(Self.describe(look))")
            NotificationCenter.default.post(name: Self.appearanceChanged, object: nil)
        }
        NotificationCenter.default.addObserver(forName: Self.appearanceChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.view.look = PageChatAppearance.saved }
        }
        view.onRemoveContext = { [weak self] i in self?.removeContext(at: i) }
        view.onAddTab = { [weak self] id in self?.addTab(id) }
        view.pickerRows = { [weak self] q in self?.pickerRows(query: q) ?? [] }
    }

    func toggle() { isShowing ? hide() : show() }

    func show() {
        guard let owner else { return }
        owner.sidePanel.hide()
        let wasShowing = isShowing
        isShowing = true
        view.isHidden = false
        if !wasShowing || view.alphaValue < 1 {
            // It slides in at its full width with the card's edge, clipped by the card as it grows:
            // never squeezed, and opaque all the way, so the card behind never flashes.
            let full = shell.sidePanelFullWidth(Self.savedWidth)
            view.autoresizingMask = []
            view.frame = NSRect(x: 0, y: 0, width: full, height: shell.contentContainer.bounds.height)
            view.alphaValue = 1
            shell.slideSidePanel(to: Self.savedWidth) { [weak self] in self?.settle() }
            // Reduce Motion: the place opens at once and the chat fades in.
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                view.alphaValue = 0
                PageChatAnimation.setShown(view, true)
            }
        }
        view.setTheme(owner.focusedSpace.theme.palette)
        refreshModel()
        refreshContext()
        render()
        view.focusField()
        DriftLog.note("page chat shows")
    }

    func hide() {
        guard isShowing else { return }
        isShowing = false
        owner?.window?.makeFirstResponder(nil)
        view.autoresizingMask = []
        shell.slideSidePanel(to: 0) { [weak self] in
            guard let self, !self.isShowing else { return }
            self.view.isHidden = true
            self.settle()
        }
        DriftLog.note("page chat hides")
    }

    /// The slide is over: the chat fills the card again and follows its size.
    private func settle() {
        view.alphaValue = 1
        view.frame = shell.sidePanel.bounds
        view.autoresizingMask = [.width, .height]
    }

    /// An extension's side panel takes the place: it sets the width itself.
    func yieldToExtension() {
        guard isShowing else { return }
        shell.cancelSidePanelSlide()
        isShowing = false
        view.isHidden = true
        settle()
    }

    func resize(by dx: CGFloat) {
        let w = ExtensionSidePanelWidth.clamp(Double(shell.sidePanelWidth - dx), container: Double(shell.contentContainer.bounds.width),
                                              gap: Double(SplitPaneLayout.Constants.gap), pages: shell.sidePanelPageMinimum)
        Self.savedWidth = CGFloat(w)
        shell.sidePanelWidth = CGFloat(w)
    }

    // MARK: The page and the model

    /// The tabs a question reads, as the chips over the field show them. Cheap: runs on every refresh.
    func refreshContext() {
        guard isShowing, let owner else { return }
        let front = owner.selectedTabID
        let chips: [PageChatAttachment] = context.items.compactMap { item in
            switch item {
            case .current:
                guard let id = front, let tab = owner.store.item(id)?.tab else {
                    return PageChatAttachment(key: "current", title: nil, host: nil, icon: nil)
                }
                let url = owner.currentBrowser?.currentURL ?? tab.url
                return PageChatAttachment(key: "current", title: owner.store.item(id)?.displayTitle, host: URL(string: url)?.host, icon: icon(url))
            case .tab(let id):
                // A closed tab's chip goes.
                guard let item = owner.store.item(id), let tab = item.tab else { return nil }
                return PageChatAttachment(key: id.uuidString, title: item.displayTitle, host: URL(string: tab.url)?.host, icon: icon(tab.url))
            }
        }
        view.setContext(chips)
    }

    private func icon(_ url: String) -> NSImage? {
        guard let owner else { return nil }
        return owner.app.favicons.image(for: url)
            ?? FaviconKey.key(for: url).flatMap { owner.app.favicons.image(forKey: FaviconKey.siteKey(of: $0)) }
    }

    // MARK: Context

    /// The tabs a question reads now, in the chips' order: still open, each once.
    private var contextTabs: [UUID] {
        guard let owner else { return [] }
        return context.resolved(front: owner.selectedTabID).filter { owner.store.item($0)?.tab != nil }
    }

    /// The tabs of the space in front, the one in front first.
    private var spaceTabs: [SidebarItem] {
        guard let owner else { return [] }
        let space = owner.store.focusedSpaceID(window: owner.windowID)
        return owner.store.visibleTabs(in: space)
    }

    /// The panes beside the one in front, when it's in a split.
    private var splitPartners: [UUID] {
        guard let owner, let front = owner.selectedTabID, owner.store.splitContaining(front) != nil else { return [] }
        return owner.store.paneTabIDs(for: front).filter { $0 != front }
    }

    private func removeContext(at i: Int) {
        guard context.items.indices.contains(i) else { return }
        context.remove(context.items[i])
        refreshContext()
        DriftLog.note("page chat: reads \(contextTabs.count) tabs")
    }

    private func addTab(_ id: UUID) {
        guard context.add(.tab(id), front: owner?.selectedTabID) else { return }
        refreshContext()
        DriftLog.note("page chat: reads \(contextTabs.count) tabs")
    }

    /// The picker's rows: the space's tabs not attached yet, the one in front first.
    private func pickerRows(query: String) -> [PageChatPickerRow] {
        guard let owner, !context.isFull else { return [] }
        let tabs = spaceTabs
        let front = owner.selectedTabID
        let ids = PageChat.pickerTabs(tabs.map { (id: $0.id, title: $0.displayTitle, url: $0.tab?.url ?? "") },
                                      front: front, query: query, attached: context)
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.prefix(30).compactMap { id in
            guard let t = byID[id] else { return nil }
            return PageChatPickerRow(id: id, title: t.displayTitle, icon: t.tab.flatMap { icon($0.url) }, current: id == front)
        }
    }

    /// drift://debug?pageChatTabs=all|split|none: which other tabs a question reads.
    func debugIncludeTabs(_ which: String) {
        context = PageChatContextList()
        let front = owner?.selectedTabID
        switch which {
        case "all": for t in spaceTabs { context.add(.tab(t.id), front: front) }
        case "split": for id in splitPartners { context.add(.tab(id), front: front) }
        case "general": context.remove(.current)
        default: break
        }
        refreshContext()
    }

    func refreshModel() {
        let store = AIProviderStore.shared
        if let p = store.selected {
            view.setModel(name: p.name, symbol: "cloud")
        } else {
            view.setModel(name: "Apple Intelligence", symbol: "apple.intelligence")
        }
    }

    private func modelMenu() -> NSMenu {
        let menu = NSMenu()
        let store = AIProviderStore.shared
        let apple = PageChatMenuAction.item("Apple Intelligence (on this Mac)", on: store.selected == nil) { [weak self] in
            store.select(nil)
            self?.refreshModel()
        }
        if !PageChatService.appleModelAvailable { apple.toolTip = "Apple Intelligence isn't on for this Mac." }
        menu.addItem(apple)
        for p in store.providers {
            menu.addItem(PageChatMenuAction.item("\(p.name) · \(p.model)", on: store.selected?.id == p.id) { [weak self] in
                store.select(p.id)
                self?.refreshModel()
            })
        }
        menu.addItem(.separator())
        menu.addItem(PageChatMenuAction.item("Add a Model…", on: false) { [weak self] in
            self?.owner?.app.showSettingsWindow(on: .max)
        })
        return menu
    }

    // MARK: Asking

    private func run(_ action: PageChat.Action) {
        guard let b = owner?.currentBrowser else { return ask(action.question(selection: nil)) }
        Task { @MainActor [weak self] in
            let selection = action == .explain ? await Self.selection(b) : nil
            self?.ask(action.question(selection: selection))
        }
    }

    func ask(_ question: String) {
        guard !question.isEmpty, task == nil else { return }
        let earlier = history(before: entries.count)
        entries.append(PageChatEntry(role: .user, text: question))
        answer(question, history: earlier)
    }

    /// Try Again on a failed answer: the question stays, and a new answer takes the failed one's place.
    func retry() {
        guard entries.last?.failed == true else { return }
        DriftLog.note("page chat: trying again")
        answerAgain()
    }

    /// Regenerate on the last answer: the same question, answered afresh in its place.
    func regenerate() {
        guard entries.last?.failed == false else { return retry() }
        DriftLog.note("page chat: regenerating")
        answerAgain()
    }

    private func answerAgain() {
        guard task == nil, let last = entries.last, last.role == .assistant, last.phase.canAnswerAgain,
              let q = entries.lastIndex(where: { $0.role == .user }) else { return }
        entries.removeLast()
        answer(entries[q].text, history: history(before: q))
    }

    /// An edited question sent: it takes the place of the question at `index`, and what came after
    /// it goes (an answer still arriving stops).
    func resend(_ index: Int, text: String) {
        guard entries.indices.contains(index), entries[index].role == .user, !text.isEmpty else { return }
        if task != nil { stop() }
        guard index < entries.count else { return }
        entries.removeSubrange(index...)
        DriftLog.note("page chat: asks an edited question")
        ask(text)
    }

    /// The messages before `index` a model gets with a question: no failed or empty answers.
    private func history(before index: Int) -> [PageChat.Message] {
        entries[..<index].filter { !$0.failed && !$0.pending && !$0.text.isEmpty }.map { PageChat.Message(role: $0.role, text: $0.text) }
    }

    /// Changes the answer in progress and shows it.
    private func updateAnswer(_ change: (inout PageChatEntry) -> Void) {
        guard let i = entries.indices.last, entries[i].role == .assistant else { return }
        change(&entries[i])
        render()
    }

    private func answer(_ question: String, history: [PageChat.Message]) {
        entries.append(PageChatEntry(role: .assistant, text: "", phase: .reading))
        render()
        let provider = AIProviderStore.shared.selected
        let started = Date()
        let id = UUID()
        taskID = id
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                // A stopped answer's task ends after the next question may have started.
                if self.taskID == id {
                    self.task = nil
                    self.taskID = nil
                    if self.entries.last?.arriving == true { self.entries[self.entries.count - 1].phase = .done }
                    self.render()
                }
            }
            let read = await self.readPages(question: question, onDevice: provider == nil)
            let pages = read.map(\.page)
            guard !Task.isCancelled else { return }
            self.updateAnswer {
                $0.phase = .thinking
                $0.steps = pages.isEmpty ? [] : [PageChat.readingStep(pages)]
                $0.sources = PageChat.citations(pages).map { PageChatSource(tabID: read[$0.page].tabID, passage: $0.passage) }
            }
            if provider == nil, !PageChatService.appleModelAvailable {
                self.fail(PageChatService.Failure.unavailable.errorDescription ?? "")
                return
            }
            do {
                var finalText: String?
                for try await text in PageChatService.answer(provider: provider, pages: pages, history: history, question: question) {
                    guard !Task.isCancelled else { break }
                    finalText = text
                    let (answer, followUps) = PageChat.splitFollowUps(text, streaming: true)
                    self.updateAnswer {
                        $0.text = answer
                        $0.followUps = followUps
                        if !answer.isEmpty { $0.phase = .answering }
                    }
                }
                guard !Task.isCancelled else { return }
                // All in: the follow-ups' last line is whole now.
                if let full = finalText {
                    let (answer, followUps) = PageChat.splitFollowUps(full)
                    self.updateAnswer {
                        $0.text = answer
                        $0.followUps = followUps
                    }
                }
                if self.entries.last?.text.isEmpty == true { self.fail("No answer came back.") }
                // Lengths and time only: the page and the question stay out of the log.
                DriftLog.note(String(format: "page chat: answered by %@ in %.1f s, %d characters (read %.0f%%)",
                                     provider?.kind.rawValue ?? "apple", Date().timeIntervalSince(started),
                                     self.entries.last?.text.count ?? 0, (pages.first?.excerpt.fraction ?? 0) * 100))
            } catch {
                guard !Task.isCancelled else { return }
                self.fail(error.localizedDescription)
                DriftLog.note("page chat: \(provider?.kind.rawValue ?? "apple") failed")
            }
        }
    }

    private func fail(_ message: String) {
        updateAnswer {
            $0.text = message
            $0.phase = .failed
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        taskID = nil
        // An answer that hadn't started goes; one partway keeps what came, marked stopped.
        if let last = entries.last, last.role == .assistant, last.arriving {
            if last.text.isEmpty { entries.removeLast() } else { entries[entries.count - 1].phase = .stopped }
        }
        render()
    }

    func newChat() {
        stop()
        entries = []
        render()
        view.focusField()
    }

    private func render() { view.update(entries: entries, busy: task != nil) }

    /// The pages an answer reads, each with its tab, in the chips' order, sharing the model's
    /// budget. None: a general question.
    private func readPages(question: String, onDevice: Bool) async -> [(tabID: UUID?, page: PageChat.Page)] {
        let tabs = contextTabs
        let budget = PageChat.budget(onDevice: onDevice, pages: max(1, tabs.count))
        var out: [(tabID: UUID?, page: PageChat.Page)] = []
        for id in tabs {
            let page = id == owner?.selectedTabID ? await readFront(question: question, budget: budget)
                                                   : await readTab(id, question: question, budget: budget)
            out.append((id, page))
        }
        return out
    }

    /// The page in front, cut to what the model can read, with what's selected on it.
    private func readFront(question: String, budget: Int) async -> PageChat.Page {
        guard let owner, let b = owner.currentBrowser else {
            return PageChat.Page(title: nil, url: nil, excerpt: .init(text: "(No page is open.)", fraction: 1))
        }
        let url = b.currentURL
        // Scenarios' screenshots hold the reading state a moment (DRIFT_PAGE_CHAT_READ_DELAY seconds).
        if let delay = ProcessInfo.processInfo.environment["DRIFT_PAGE_CHAT_READ_DELAY"].flatMap(Double.init) {
            try? await Task.sleep(for: .seconds(delay))
        }
        async let selection = Self.selection(b)
        let text = await MainWindowController.pageText(b)
        let excerpt = AskOnPage.excerpt(page: text?.text ?? "(This page has no text Drift can read.)", question: question, budget: budget)
        return PageChat.Page(title: text?.title, url: url, excerpt: excerpt, selection: await selection)
    }

    /// Another tab asked about: its text if it's loaded, or a note that it isn't.
    private func readTab(_ id: UUID, question: String, budget: Int) async -> PageChat.Page {
        let item = owner?.store.item(id)
        guard let b = owner?.browsers.runtime(for: id)?.browser else {
            return PageChat.Page(title: item?.displayTitle, url: item?.tab?.url,
                                 excerpt: .init(text: "(This tab is asleep, so its text couldn't be read.)", fraction: 1))
        }
        let text = await MainWindowController.pageText(b)
        let excerpt = AskOnPage.excerpt(page: text?.text ?? "(This page has no text Drift can read.)", question: question, budget: budget)
        return PageChat.Page(title: text?.title ?? item?.displayTitle, url: b.currentURL, excerpt: excerpt)
    }

    // MARK: Citations

    /// Citation [n] of the answer at `index` clicked: its tab comes to the front, and its passage
    /// scrolls into view, highlighted for a few seconds.
    func cite(_ n: Int, in index: Int) {
        guard let owner, entries.indices.contains(index), n >= 1, n <= entries[index].sources.count else { return }
        let source = entries[index].sources[n - 1]
        if let tab = source.tabID, tab != owner.selectedTabID,
           !(owner.selectedTabID.map { owner.store.paneTabIDs(for: $0).contains(tab) } ?? false) {
            owner.store.selectTab(tab, window: owner.windowID)
        }
        let tab = source.tabID ?? owner.selectedTabID
        guard let b = tab.flatMap({ owner.browsers.runtime(for: $0)?.browser }) ?? owner.currentBrowser else { return }
        let script = PageChat.highlightScript(passage: source.passage, smooth: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let params = (try? JSONSerialization.data(withJSONObject: ["expression": script, "returnByValue": true]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        b.sendDevToolsMethod("Runtime.evaluate", params: params) { result, _ in
            let o = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            let found = (o?["result"] as? [String: Any])?["value"] as? Bool ?? false
            DispatchQueue.main.async { DriftLog.note("page chat: citation \(n) found=\(found)") }
        }
    }

    /// drift://debug?pageChat=followups: the last answer's suggested follow-ups, logged.
    func debugFollowUps() {
        let f = entries.last(where: { $0.role == .assistant })?.followUps ?? []
        DriftLog.note("page chat follow-ups: " + f.joined(separator: " | "))
    }

    /// drift://debug?pageChat=followup&n=: the nth follow-up (from 1) of the last answer, asked.
    func debugAskFollowUp(_ n: Int) {
        let f = entries.last(where: { $0.role == .assistant })?.followUps ?? []
        guard n >= 1, n <= f.count else { return }
        ask(f[n - 1])
    }

    /// drift://debug?pageChat=cite&n=: citation n of the last answer, as a click would follow it.
    func debugCite(_ n: Int) {
        guard let i = entries.lastIndex(where: { $0.role == .assistant }) else { return }
        cite(n, in: i)
    }

    private static func selection(_ b: DriftBrowser) async -> String? {
        let params = #"{"expression":"String(window.getSelection ? window.getSelection() : '').slice(0, 4000)","returnByValue":true}"#
        return await withCheckedContinuation { c in
            b.sendDevToolsMethod("Runtime.evaluate", params: params) { result, _ in
                let o = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                let s = (o?["result"] as? [String: Any])?["value"] as? String
                c.resume(returning: s?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? s : nil)
            }
        }
    }

    // MARK: drift://debug

    /// One window's chat picked a new look: the others take it too.
    private static let appearanceChanged = Notification.Name("DriftPageChatAppearanceChanged")

    private static func describe(_ a: PageChatAppearance) -> String {
        "\(Int(a.textSize))pt \(a.font.rawValue) \(a.spacing.rawValue)"
    }

    /// drift://debug?pageChatAppearance=bigger|smaller|reset|system|rounded|serif|compact|standard|relaxed,
    /// as the Aa menu picks it; anything else logs the look as it is.
    func debugAppearance(_ what: String) {
        var a = view.look
        switch what {
        case "bigger": a = a.bigger()
        case "smaller": a = a.smaller()
        case "reset": a = PageChatAppearance()
        default:
            if let f = PageChatAppearance.Font(rawValue: what) { a.font = f }
            else if let s = PageChatAppearance.Spacing(rawValue: what) { a.spacing = s }
            else { return DriftLog.note("page chat appearance: \(Self.describe(a))") }
        }
        view.look = a
    }

    func stateDescription() -> String {
        let model = AIProviderStore.shared.selected.map { "\($0.kind.rawValue):\($0.model)" } ?? "apple"
        let lines = entries.map { e in "\(e.role.rawValue)\(e.pending ? "…" : "")\(e.failed ? "!" : ""): \(e.text.replacingOccurrences(of: "\n", with: " ⏎ "))" }
        let n = contextTabs.count
        let tabs = n > 1 ? " otherTabs=\(n - 1)" : n == 0 ? " general" : ""
        return "showing=\(isShowing) model=\(model) busy=\(task != nil) width=\(Int(shell.sidePanelWidth)) [\(lines.joined(separator: " | "))]\(tabs)"
    }
}

/// A menu row that runs a closure.
final class PageChatMenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }

    static func item(_ title: String, on: Bool, _ run: @escaping () -> Void) -> NSMenuItem {
        let a = PageChatMenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(fire), keyEquivalent: "")
        item.target = a
        item.representedObject = a
        item.state = on ? .on : .off
        return item
    }
}
