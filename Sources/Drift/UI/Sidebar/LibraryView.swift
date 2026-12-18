import AppKit
import DriftCore
import SwiftUI
import UniformTypeIdentifiers

/// The Library's pages Drift has, in the order of Arc's rail.
enum LibraryPage: String, CaseIterable {
    case downloads, spaces, bookmarks, archive, notes

    /// The pages on the rail. Notes isn't a page of the
    /// Library: its button opens the Notes page (https://notes.drift/) in a tab. Bookmarks isn't
    /// Arc's: every space's favorites and pinned tabs in one list (LibraryBookmarks).
    static let shown: [LibraryPage] = [.downloads, .spaces, .bookmarks, .archive, .notes]

    var title: String {
        switch self {
        case .downloads: "Downloads"
        case .spaces: "Spaces"
        case .bookmarks: "Bookmarks"
        case .archive: "Archived Tabs"
        case .notes: "Notes"
        }
    }
    var symbol: String {
        switch self {
        case .downloads: "arrow.down.circle"
        case .spaces: "square.on.square"
        case .bookmarks: "bookmark"
        case .archive: "archivebox"
        case .notes: "note.text"
        }
    }
    var selectedSymbol: String {
        switch self {
        case .notes: symbol
        default: symbol + ".fill"
        }
    }
    var searchPrompt: String {
        switch self {
        case .downloads: "Search Downloads…"
        case .bookmarks: "Search Bookmarks…"
        default: "Search Archive…"
        }
    }
}

/// Arc's Library: not a window but a mode of the sidebar (WindowState+Library, HomeButton/*),
/// so it never ends up behind the browser. Measured on Arc 1.170 (window captures + AX tree,
/// 1728×1084 window, 27 Oct 2026):
/// - The sidebar becomes 417 pt whatever the tab sidebar's width (LibraryWidth): a 113 pt rail (a faint white wash brightening
///   toward its right edge, ending in a 1 pt hairline) and the page's list.
/// - Rail buttons 97×80 at x 8, 100 pt apart, the group centred vertically: an 18 pt glyph
///   22 pt from the top, the 12 pt semibold label under it (white 60 %). The page shown gets
///   a white 7 % fill and its glyph filled in the space's accent.
/// - The list column: a 36 pt search field ("Search Archive…") from x 120 and a Filter button
///   at the top, 10 pt from the window top; day headers ("Today", 13 pt semibold); rows 56 pt
///   apart with a 24 pt icon at x 130, the title at x 164 (14 pt) and the URL under it (12 pt).
/// - A back arrow (32×32 at x 8, 8 pt above the bottom) leaves the Library.
/// - Arc leaves it by the shortcut, Escape, that arrow or a swipe (LibraryCloseSource), never by
///   clicking elsewhere, and reopens it on the page last shown.
/// - Opening takes 2–3 frames (the Library slides in from a little to the left); closing slides
///   it left over ~0.1 s while the tab list fades back in.
enum LibraryMetrics {
    static let rail = CGFloat(LibraryWidth.rail)
}

/// The Library column: the page rail on the left, the page's search and list on the right.
@MainActor
final class LibraryView: NSView {
    private let store: SidebarStore
    private let actions: SidebarActions
    private let favicons: FaviconCache
    private let rail = LibraryRailView()
    private let list: LibraryListView
    private let ui: SidebarUIState
    /// The Spaces page (Manage Spaces…) shows every space instead of a list.
    private var spaces: SpacesManagerView?
    var page: LibraryPage { didSet { if page != oldValue { pageChanged() } } }
    var palette: SpacePalette { didSet { apply() } }

    init(page: LibraryPage, palette: SpacePalette, store: SidebarStore, ui: SidebarUIState, actions: SidebarActions, favicons: FaviconCache) {
        self.page = page
        self.palette = palette
        self.store = store
        self.ui = ui
        self.actions = actions
        self.favicons = favicons
        list = LibraryListView(page: page, store: store, actions: actions, favicons: favicons)
        super.init(frame: .zero)
        rail.onPick = { $0 == .notes ? actions.openNotes() : actions.showLibrary($0) }
        rail.onBack = { actions.closeLibrary() }
        rail.pageMenu = { [store, weak self] p in LibraryListView.pageMenu(p, store: store, profile: (self?.window?.windowController as? MainWindowController)?.profileDirectoryName) }
        list.onEscape = { actions.closeLibrary() }
        addSubview(rail)
        addSubview(list)
        apply()
        pageChanged()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func pageChanged() {
        rail.show(page: page)
        if page == .spaces {
            if spaces == nil {
                let v = SpacesManagerView(store: store, ui: ui, actions: actions, favicons: favicons)
                v.accent = accent
                addSubview(v)
                spaces = v
            }
        } else {
            list.page = page
        }
        list.isHidden = page == .spaces
        spaces?.isHidden = page != .spaces
        needsLayout = true
    }

    /// The space's accent pair (Arc 1.172.1): on a light theme the folder's tinted light with its
    /// shaded dark on it; on a dark one near-white with dark.
    private var accent: (fill: NSColor, ink: NSColor) {
        palette.isDark ? (NSColor.white.withAlphaComponent(0.88), NSColor.black.withAlphaComponent(0.8))
                       : (NSColor(palette.folderFill), NSColor(palette.folderTint))
    }

    private func apply() {
        rail.accent = accent
        spaces?.accent = accent
        rail.colors = SidebarColors(palette)
        // Light themes: Arc's switch is the folder's shaded dark with a tinted-light knob.
        list.colors = SidebarColors(palette)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A swipe brings the Library in under the fingers; its search takes the keys once it lands.
        if ui.libraryReveal == nil { list.focusSearch() }
    }

    func focusSearch() { list.focusSearch() }

    /// drift://debug?libraryBookmarks=: the Bookmarks page's rows, and its grouping.
    var bookmarkReadout: String { list.bookmarkReadout }
    func setBookmarkGrouping(_ g: LibraryBookmarks.Grouping) { list.setBookmarkGrouping(g) }

    /// The Library showing in `view`'s tree, if any.
    static func find(in view: NSView) -> LibraryView? {
        if let v = view as? LibraryView { return v }
        for sub in view.subviews { if let v = find(in: sub) { return v } }
        return nil
    }

    override func cancelOperation(_ sender: Any?) { actions.closeLibrary() }

    override func layout() {
        super.layout()
        rail.frame = NSRect(x: 0, y: 0, width: LibraryMetrics.rail, height: bounds.height)
        list.frame = NSRect(x: LibraryMetrics.rail, y: 0, width: max(0, bounds.width - LibraryMetrics.rail), height: bounds.height)
        spaces?.frame = list.frame
    }
}

/// The rail: a faint wash brightening to the right, ending in a hairline; the page buttons
/// centred; the back arrow at the bottom.
private final class LibraryRailView: NSView {
    var onPick: (LibraryPage) -> Void = { _ in }
    /// A rail button's right-click menu.
    var pageMenu: (LibraryPage) -> NSMenu? = { _ in nil }
    var onBack: () -> Void = {}
    var colors = SidebarColors() { didSet { refresh() } }
    /// The selected page's glyph: the space's accent pair, not the Mac's accent colour (Arc).
    var accent: (fill: NSColor, ink: NSColor) = (.controlAccentColor, .white) { didSet { refresh() } }
    private let wash = CAGradientLayer()
    private let hairline = CALayer()
    private var buttons: [LibraryRailButton] = []
    private var back: SidebarGlyphButton?
    private var page: LibraryPage = .downloads

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        wash.startPoint = CGPoint(x: 0, y: 0.5)
        wash.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(wash)
        layer?.addSublayer(hairline)
        for p in LibraryPage.shown {
            let b = LibraryRailButton(page: p)
            b.onPress = { [weak self] in self?.onPick(p) }
            b.menuProvider = { [weak self] in self?.pageMenu(p) }
            buttons.append(b)
            addSubview(b)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(page: LibraryPage) {
        self.page = page
        refresh()
    }

    private func refresh() {
        let ink: NSColor = colors.isDark ? .white : .black
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.colors = [ink.withAlphaComponent(0.02).cgColor, ink.withAlphaComponent(0.045).cgColor]
        hairline.backgroundColor = ink.withAlphaComponent(0.09).cgColor
        CATransaction.commit()
        for b in buttons { b.show(selected: b.page == page, ink: ink, accent: accent) }
        if back == nil {
            let b = SidebarGlyphButton(symbol: "arrow.left", size: 32, height: 32, iconSize: 15, weight: .regular,
                                       help: "Exit the Library (Esc)", colors: colors) { [weak self] in self?.onBack() }
            addSubview(b)
            back = b
        }
        back?.colors = colors
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = LibraryMetrics.rail - 1, h = bounds.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.frame = NSRect(x: 0, y: 0, width: w, height: h)
        hairline.frame = NSRect(x: w, y: 0, width: 1, height: h)
        CATransaction.commit()
        // Spacer(minLength: title area), the buttons 6 apart, Spacer, the back arrow 8 pt in.
        // (Arc's 80 pt buttons 20 apart left tall gaps between five short labels.)
        let bh: CGFloat = 64, gap: CGFloat = 6
        let group = CGFloat(buttons.count) * bh + CGFloat(max(0, buttons.count - 1)) * gap
        let free = max(0, h - group - 40)
        let top = max(DriftMetrics.titleAreaHeight, free / 2)
        for (i, b) in buttons.enumerated() {
            b.frame = NSRect(x: (w - 97) / 2, y: top + CGFloat(i) * (bh + gap), width: 97, height: bh)
        }
        back?.frame = NSRect(x: 8, y: h - 8 - 32, width: 32, height: 32)
    }
}

private final class LibraryRailButton: NSView {
    let page: LibraryPage
    var onPress: () -> Void = {}
    var menuProvider: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }
    private let glyph = NSImageView()
    private let label = NSTextField.sidebarLabel(size: 12, weight: .semibold)
    private var selected = false
    private var ink = NSColor.white
    private var hovering = false { didSet { if hovering != oldValue { refresh() } } }

    init(page: LibraryPage) {
        self.page = page
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        label.stringValue = page.title
        label.alignment = .center
        addSubview(label)
        setAccessibilityLabel(page.title)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private var accent: (fill: NSColor, ink: NSColor) = (.controlAccentColor, .white)

    func show(selected: Bool, ink: NSColor, accent: (fill: NSColor, ink: NSColor)) {
        // The outlined glyph cross-fades to the filled one as the section is picked.
        if selected != self.selected { glyph.crossFade() }
        self.selected = selected
        self.ink = ink
        self.accent = accent
        refresh()
    }

    private func refresh() {
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        if selected {
            // The filled glyph in palette mode: the space's dark mark on its light tint (Arc 1.172.1).
            glyph.image = NSImage(systemSymbolName: page.selectedSymbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config.applying(.init(paletteColors: [accent.ink, accent.fill])))
            glyph.contentTintColor = nil
        } else {
            glyph.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            glyph.contentTintColor = ink.withAlphaComponent(0.6)
        }
        label.setInk(ink.withAlphaComponent(selected ? 0.82 : 0.6))
        layer?.setFill(ink.withAlphaComponent(selected ? 0.07 : (hovering ? 0.04 : 0)))
    }

    override func layout() {
        super.layout()
        // The glyph in a 20 pt band 13 pt down, the label 8 pt under it.
        glyph.frame = NSRect(x: 0, y: 13, width: bounds.width, height: 20)
        label.frame = NSRect(x: 0, y: 41, width: bounds.width, height: 15)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }
}

/// The page's list column: search, then the downloads or the archived tabs by day.
private final class LibraryListView: NSView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    enum Row {
        case header(String)
        case download(DownloadHistory.Listed)
        case archived(ArchivedItem)
        /// A folder's name (its path) over the bookmarks in it.
        case folder([String])
        /// A favorite or pinned tab; `detail` is what shows under its title.
        case bookmark(LibraryBookmarks.Bookmark, detail: String)

        /// The row as ListRefresh names it: a header by its text, a download by its id. Other rows rebuild the list.
        var refreshKey: String? {
            switch self {
            case .header(let label): return "h:" + label
            case .download(let e): return "d:" + e.id
            default: return nil
            }
        }

        /// The row as ListRefresh.edit names it to animate a pure insert or removal: an archived
        /// tab by its id as well.
        var editKey: String? {
            if case .archived(let a) = self { return "a:" + a.id.uuidString }
            return refreshKey
        }
    }

    private let store: SidebarStore
    private let actions: SidebarActions
    private let favicons: FaviconCache
    var onEscape: () -> Void = {}
    var page: LibraryPage { didSet { if page != oldValue { field.stringValue = ""; query = ""; field.placeholderString = page.searchPrompt; if filtering { filtering = false }; reload(); needsLayout = true } } }
    var colors = SidebarColors() { didSet { if colors != oldValue { refresh(); table.reloadData() } } }
    private var query = ""
    private var rows: [Row] = []
    /// The width the grid rows were last sized for.
    private var gridWidth: CGFloat = 0
    private let searchBox = NSView()
    private let searchGlyph = NSImageView()
    private let field = LibrarySearchField()
    private let menuButton = NSView()
    private let menuGlyph = NSImageView()
    private let filterLabel = NSTextField.sidebarLabel(size: 14, weight: .medium)
    private let scroll = SidebarListScrollView()
    private let table = LibraryTable()
    private let empty = LibraryEmptyView()

    init(page: LibraryPage, store: SidebarStore, actions: SidebarActions, favicons: FaviconCache) {
        self.page = page
        self.store = store
        self.actions = actions
        self.favicons = favicons
        super.init(frame: .zero)
        searchBox.wantsLayer = true
        searchBox.layer?.cornerRadius = 12
        searchBox.layer?.cornerCurve = .continuous
        addSubview(searchBox)
        searchGlyph.image = SidebarSymbols.image("magnifyingglass", size: 14)
        searchGlyph.imageScaling = .scaleNone
        searchBox.addSubview(searchGlyph)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.placeholderString = page.searchPrompt
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.onFocus = { [weak self] in self?.searchFocused = true }
        searchBox.addSubview(field)
        menuButton.wantsLayer = true
        menuButton.layer?.cornerRadius = 12
        menuButton.layer?.cornerCurve = .continuous
        // Arc's Filter button: a line.3 circle and "Filter", 73 × 36 pt.
        menuGlyph.image = SidebarSymbols.image("line.3.horizontal.decrease.circle", size: 14, weight: .medium)
        menuGlyph.imageScaling = .scaleNone
        menuGlyph.frame = NSRect(x: 9, y: 0, width: 18, height: 36)
        menuButton.addSubview(menuGlyph)
        filterLabel.font = .systemFont(ofSize: 14, weight: .medium)
        filterLabel.stringValue = "Filter"
        menuButton.addSubview(filterLabel)
        menuButton.setAccessibilityElement(true)
        menuButton.setAccessibilityRole(.button)
        menuButton.setAccessibilityLabel("Filter")
        addSubview(menuButton)
        let column = NSTableColumn(identifier: .init("row"))
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.style = .plain
        table.usesAutomaticRowHeights = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.menu = NSMenu()
        table.menu?.delegate = self
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 12, right: 0)
        scroll.automaticallyAdjustsContentInsets = false
        addSubview(scroll)
        addSubview(empty)
        observe()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func focusSearch() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window else { return }
            w.makeFirstResponder(self.field)
        }
    }

    private func observe() {
        withObservationTracking {
            _ = store.archive
            _ = DownloadHistory.shared.entries
            _ = DownloadHistory.shared.live
            _ = DownloadHistory.shared.thumbnails.count
            // The bookmarks read every space's favorites and pinned items: a change to any of
            // them shows.
            if page == .bookmarks { _ = currentBookmarks() }
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        reload()
    }

    private var needle: String { query.lowercased().trimmingCharacters(in: .whitespaces) }

    private func reload() {
        var out: [Row] = []
        switch page {
        case .downloads:
            // Running, failed and cancelled downloads too, as in the tray (#245).
            let all = DownloadHistory.shared.library(query: "")
            let shown = (needle.isEmpty ? all : DownloadHistory.shared.library(query: query)).filter {
                guard case .finished(let e) = $0 else { return downloadFilter.isEmpty }
                return downloadFilter.shows(profile: e.profile ?? "Default")
            }
            for (label, entries) in Self.grouped(shown, date: \.date) {
                out.append(.header(label))
                out += entries.map { .download($0) }
            }
            // Arc's words.
            empty.show(symbol: "arrow.down.circle", title: all.isEmpty ? "Nothing here yet!" : "No matches",
                       detail: all.isEmpty ? "Come back after you’ve found some cool stuff to save." : nil)
        case .spaces, .notes:
            break
        case .bookmarks:
            let all = currentBookmarks()
            let spaces = store.orderedSpaces
            let groups = LibraryBookmarks.groups(all, spaces: spaces, by: bookmarkGrouping, query: query,
                                                 spacesShown: bookmarkSpaces)
            let names = Dictionary(spaces.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            for g in groups {
                out.append(.header(g.emoji.isEmpty ? g.title : "\(g.emoji)  \(g.title)"))
                for section in g.sections {
                    if !section.folders.isEmpty { out.append(.folder(section.folders)) }
                    for b in section.bookmarks {
                        // By site, a bookmark says where it is; by space, its address.
                        let detail = bookmarkGrouping == .site
                            ? ([names[b.spaceID] ?? ""] + b.folders).filter { !$0.isEmpty }.joined(separator: " ▸ ")
                            : SuggestionEngine.humanURL(b.url)
                        out.append(.bookmark(b, detail: detail))
                    }
                }
            }
            empty.show(symbol: "bookmark", title: all.isEmpty ? "No bookmarks yet" : "No matches",
                       detail: all.isEmpty ? "Pin a tab (⌘D) or make it a favorite, and it shows here." : nil)
        case .archive:
            let filter = archiveFilter
            let shown = (needle.isEmpty ? store.archive : store.archive.filter {
                $0.item.displayTitle.lowercased().contains(needle) || ($0.item.tab?.url.lowercased().contains(needle) ?? false)
            }).filter(filter.shows)
            for (label, entries) in Self.grouped(shown, date: \.archivedAt) {
                out.append(.header(label))
                out += entries.map { .archived($0) }
            }
            empty.show(symbol: "archivebox", title: store.archive.isEmpty ? "Nothing here yet!" : "No matches",
                       detail: store.archive.isEmpty ? "Tabs you close end up here." : nil)
        }
        let inPlace = ListRefresh.inPlace(old: rows.map(\.refreshKey), new: out.map(\.refreshKey))
        let edit = inPlace || window == nil || scroll.isHidden ? nil : ListRefresh.edit(old: rows.map(\.editKey), new: out.map(\.editKey))
        rows = out
        needsLayout = true
        empty.setEmptyStateShown(out.isEmpty)
        scroll.isHidden = out.isEmpty
        // A running download's progress keeps its rows: they show the new numbers in place, so the hovered row keeps its
        // view and its tip (#1172, ported from Cra ba5aa97e9). A rebuild took every row out of the window.
        // A row added or taken away (a new download, a deleted or restored tab) fades in or out
        // where it is; any other change rebuilds the list.
        if inPlace {
            refreshVisibleRows()
        } else if let edit, !out.isEmpty {
            let fx: NSTableView.AnimationOptions = Motion.reduced ? [] : .effectFade
            switch edit {
            case .inserted(let i): table.insertRows(at: IndexSet(i), withAnimation: fx)
            case .removed(let i): table.removeRows(at: IndexSet(i), withAnimation: fx)
            }
        } else {
            table.reloadData()
        }
        refresh()
    }

    private func refreshVisibleRows() {
        let visible = table.rows(in: table.visibleRect)
        for i in visible.location..<(visible.location + visible.length) where rows.indices.contains(i) {
            guard case .download(let e) = rows[i], let v = table.view(atColumn: 0, row: i, makeIfNecessary: false) as? LibraryItemCell else { continue }
            v.showDownload(e, colors: colors)
        }
    }

    private func refresh() {
        let ink: NSColor = colors.isDark ? .white : .black
        // Typing in it (Tab or a click) the box deepens and takes a hairline, so the keyboard's
        // place reads without the system ring (the field has none).
        searchBox.layer?.setFill(ink.withAlphaComponent(searchFocused ? 0.12 : 0.08))
        searchBox.layer?.borderWidth = 1
        searchBox.layer?.setStroke(searchFocused ? ink.withAlphaComponent(0.16) : .clear, animated: window != nil)
        searchGlyph.contentTintColor = ink.withAlphaComponent(0.5)
        field.textColor = colors.textPrimary
        // Picked chips show on the button: Arc's dark pill.
        menuButton.layer?.setFill(filterActive ? ink.withAlphaComponent(colors.isDark ? 0.85 : 0.68) : ink.withAlphaComponent(0.08))
        let label = filterActive ? (colors.isDark ? NSColor.black : NSColor.white) : ink.withAlphaComponent(0.7)
        menuGlyph.contentTintColor = label
        filterLabel.textColor = label
        empty.ink = ink
    }

    // MARK: Bookmarks

    private func currentBookmarks() -> [LibraryBookmarks.Bookmark] {
        LibraryBookmarks.bookmarks(spaces: store.orderedSpaces, item: { [store] in store.item($0) })
    }

    private static let groupingKey = "libraryBookmarksGrouping"
    private var bookmarkGrouping = LibraryBookmarks.Grouping(rawValue: UserDefaults.standard.string(forKey: groupingKey) ?? "") ?? .space {
        didSet { UserDefaults.standard.set(bookmarkGrouping.rawValue, forKey: Self.groupingKey) }
    }
    private var bookmarkSpaces: Set<UUID> = []

    /// drift://debug?libraryBookmarks=: the rows the page shows now, as one line.
    var bookmarkReadout: String {
        rows.map { row -> String in
            switch row {
            case .header(let t): return "# " + t
            case .folder(let path): return "> " + path.joined(separator: " ▸ ")
            case .bookmark(let b, _): return b.title
            default: return ""
            }
        }.joined(separator: " | ")
    }

    func setBookmarkGrouping(_ g: LibraryBookmarks.Grouping) {
        bookmarkGrouping = g
        reload()
    }

    private static func grouped<T>(_ items: [T], date: KeyPath<T, Date>) -> [(String, [T])] {
        let cal = Calendar.current
        let df = DateFormatter()
        df.dateStyle = .medium
        var order: [String] = []
        var groups: [String: [T]] = [:]
        for e in items {
            let d = e[keyPath: date]
            let label = cal.isDateInToday(d) ? "Today" : (cal.isDateInYesterday(d) ? "Yesterday" : df.string(from: d))
            if groups[label] == nil { order.append(label) }
            groups[label, default: []].append(e)
        }
        return order.map { ($0, groups[$0]!) }
    }

    override func layout() {
        super.layout()
        // HStack(spacing: 4) 10 pt down, 7 pt in, 8 pt from the right: the field, the ⋯ button
        // (only on pages with filters).
        let w = bounds.width
        menuButton.isHidden = !hasFilter || filtering
        searchBox.isHidden = filtering
        let fw: CGFloat = 73
        searchBox.frame = NSRect(x: 7, y: 10, width: max(0, w - 7 - 8 - (hasFilter ? 7 + fw : 0)), height: 36)
        menuButton.frame = NSRect(x: w - 8 - fw, y: 10, width: fw, height: 36)
        filterLabel.frame = NSRect(x: 31, y: (36 - 18) / 2, width: fw - 33, height: 18)
        let gw = searchGlyph.image?.size.width ?? 14
        searchGlyph.frame = NSRect(x: 12, y: 0, width: gw, height: 36)
        let fh = ceil(field.intrinsicContentSize.height)
        let fx = 12 + gw + 10
        field.frame = NSRect(x: fx - SidebarText.inset, y: (36 - fh) / 2, width: max(0, searchBox.bounds.width - fx - 12) + 2 * SidebarText.inset, height: fh)
        // Arc leaves room between the search and the first item (Arc 1.172.1, 8 Nov 2026, 2x stills):
        // a day header brings its own.
        let gap: CGFloat
        switch rows.first {
        case .header?, nil: gap = 0
        default: gap = 10
        }
        var top: CGFloat = 46
        if let host = filterHost {
            if host.rootView.width != w { host.rootView = filterPanel() }
            let h = host.fittingSize.height
            host.frame = NSRect(x: 0, y: 0, width: w, height: h)
            top = h + 4
        }
        scroll.frame = NSRect(x: 0, y: top + gap, width: w, height: max(0, bounds.height - top - gap))
        table.tableColumns.first?.width = w
        if w != gridWidth {
            gridWidth = w
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }
        empty.frame = scroll.frame
    }

    // MARK: Search

    private var searchFocused = false { didSet { if searchFocused != oldValue { refresh() } } }
    func controlTextDidEndEditing(_ obj: Notification) { searchFocused = false }

    func controlTextDidChange(_ obj: Notification) {
        query = field.stringValue
        reload()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { onEscape(); return true }
        return false
    }

    // MARK: ⋯ menu (Arc's Filter button; Drift's holds the page's actions)

    /// A rail button's right-click: what Drift's ⋯
    /// held before Arc's Filter took its place (Open Downloads Folder, Clear Archive).
    static func pageMenu(_ page: LibraryPage, store: SidebarStore, profile: String?) -> NSMenu? {
        switch page {
        case .downloads:
            let m = NSMenu()
            MenuItems.add(m, "Open Downloads Folder") {
                NSWorkspace.shared.open(DownloadDestinations.folder(profileID: DownloadDestinations.profileID(profilePath: profile)))
            }
            return m
        case .archive:
            let m = NSMenu()
            m.autoenablesItems = false
            MenuItems.add(m, "Clear Archive", enabled: !store.archive.isEmpty) { store.clearArchive() }
            return m
        default: return nil
        }
    }

    // MARK: Filter (Arc's, on Archived Tabs and Downloads)

    private var archiveFilter = ArchiveFilter()
    private var downloadFilter = DownloadFilter()
    private var filtering = false { didSet { showFilterPanel() } }
    private var filterHost: NSHostingView<LibraryFilterPanel>?

    private var hasFilter: Bool { page == .archive || page == .downloads || page == .bookmarks }
    private var filterActive: Bool {
        switch page {
        case .archive: !archiveFilter.isEmpty
        case .downloads: !downloadFilter.isEmpty
        case .bookmarks: bookmarkGrouping != .space || !bookmarkSpaces.isEmpty
        default: false
        }
    }

    private func filterPanel() -> LibraryFilterPanel {
        typealias Chip = LibraryFilterPanel.Chip
        var sections: [LibraryFilterPanel.Section] = []
        if page == .archive {
            let f = archiveFilter
            sections.append(.init(title: "How was the tab closed?", chips: [
                Chip(id: "auto", label: "Auto-Closed", on: f.closed.contains(.auto)),
                Chip(id: "manual", label: "Manually Closed", on: f.closed.contains(.manual)),
            ]))
            var places = [Chip(id: "little", label: "Little Window", on: f.places.contains(.littleWindow))]
            for id in store.spaceOrder {
                guard let sp = store.space(id) else { continue }
                places.append(Chip(id: "space:" + id.uuidString, label: sp.title, icon: sp.emoji.isEmpty ? nil : sp.emoji,
                                   on: f.places.contains(.space(id))))
            }
            sections.append(.init(title: "Where was the tab?", chips: places))
        } else if page == .bookmarks {
            sections.append(.init(title: "Group by", chips: [
                Chip(id: "group:space", label: "Space and Folder", on: bookmarkGrouping == .space),
                Chip(id: "group:site", label: "Site", on: bookmarkGrouping == .site),
            ]))
            var spaces: [Chip] = []
            for sp in store.orderedSpaces where sp.standaloneWindowID == nil {
                spaces.append(Chip(id: "space:" + sp.id.uuidString, label: sp.title, icon: sp.emoji.isEmpty ? nil : sp.emoji,
                                   on: bookmarkSpaces.contains(sp.id)))
            }
            sections.append(.init(title: "Spaces", chips: spaces))
        } else {
            var chips = [Chip(id: "Default", label: "Default", on: downloadFilter.profiles.contains("Default"))]
            for p in store.profiles { chips.append(Chip(id: p.directoryName, label: p.name, on: downloadFilter.profiles.contains(p.directoryName))) }
            sections.append(.init(title: "Profiles", chips: chips))
        }
        let title = page == .archive ? "Filter Archived Tabs" : page == .bookmarks ? "Filter Bookmarks" : "Filter Downloads…"
        return LibraryFilterPanel(title: title, sections: sections, width: max(200, bounds.width),
                                  dark: colors.isDark, toggle: { [weak self] id in self?.toggleChip(id) },
                                  done: { [weak self] in self?.filtering = false })
    }

    private func toggleChip(_ id: String) {
        func flip<T: Hashable>(_ set: inout Set<T>, _ v: T) { if set.contains(v) { set.remove(v) } else { set.insert(v) } }
        if page == .bookmarks {
            switch id {
            case "group:space": bookmarkGrouping = .space
            case "group:site": bookmarkGrouping = .site
            default: if let u = UUID(uuidString: String(id.dropFirst(6))) { flip(&bookmarkSpaces, u) }
            }
        } else if page == .archive {
            switch id {
            case "auto": flip(&archiveFilter.closed, .auto)
            case "manual": flip(&archiveFilter.closed, .manual)
            case "little": flip(&archiveFilter.places, .littleWindow)
            default: if let u = UUID(uuidString: String(id.dropFirst(6))) { flip(&archiveFilter.places, .space(u)) }
            }
        } else {
            flip(&downloadFilter.profiles, id)
        }
        filterHost?.rootView = filterPanel()
        reload()
    }

    private func showFilterPanel() {
        if filtering, hasFilter {
            let host = filterHost ?? NSHostingView(rootView: filterPanel())
            // The window's title bar is no inset here: the panel takes the search row's place.
            host.safeAreaRegions = []
            host.rootView = filterPanel()
            if filterHost == nil { addSubview(host); filterHost = host }
        } else {
            filterHost?.removeFromSuperview()
            filterHost = nil
            window?.makeFirstResponder(field)
        }
        searchBox.isHidden = filtering
        menuButton.isHidden = filtering || !hasFilter
        refresh()
        needsLayout = true
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard hasFilter, !filtering, menuButton.frame.contains(p) else { return super.mouseDown(with: event) }
        filtering = true
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { return 40 }
        if case .folder = rows[row] { return 28 }
        // The list's own width: the table may not have its width yet when this is first asked.
        return 56
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let label):
            let v = tableView.makeView(withIdentifier: .init("header"), owner: nil) as? LibraryHeaderCell ?? LibraryHeaderCell()
            v.identifier = .init("header")
            v.show(label, ink: colors.isDark ? .white : .black)
            return v
        case .download(let e):
            let v = tableView.makeView(withIdentifier: .init("item"), owner: nil) as? LibraryItemCell ?? LibraryItemCell()
            v.identifier = .init("item")
            v.showDownload(e, colors: colors)
            return v
        case .archived(let e):
            let v = tableView.makeView(withIdentifier: .init("item"), owner: nil) as? LibraryItemCell ?? LibraryItemCell()
            v.identifier = .init("item")
            v.showArchived(e, icon: favicons.image(forKey: e.item.tab?.faviconKey), colors: colors,
                           restore: { [actions] in actions.restoreArchived(e.id) },
                           remove: { [store] in store.removeFromArchive(e.id) })
            return v
        case .folder(let path):
            let v = tableView.makeView(withIdentifier: .init("folder"), owner: nil) as? LibraryFolderCell ?? LibraryFolderCell()
            v.identifier = .init("folder")
            v.show(path, ink: colors.isDark ? .white : .black)
            return v
        case .bookmark(let b, let detail):
            let v = tableView.makeView(withIdentifier: .init("item"), owner: nil) as? LibraryItemCell ?? LibraryItemCell()
            v.identifier = .init("item")
            v.showBookmark(b, detail: detail, icon: favicons.image(forKey: store.item(b.id)?.tab?.faviconKey), colors: colors,
                           open: { [actions] in actions.openBookmark(b.id) })
            return v
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

}

extension LibraryListView: NSMenuDelegate {
    /// The row's context menu, built for the row under the pointer.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.menuRow
        guard rows.indices.contains(row) else { return }
        switch rows[row] {
        case .header, .folder: break
        case .bookmark(let b, _):
            let actions = actions, store = store
            MenuItems.add(menu, "Open") { actions.openBookmark(b.id) }
            MenuItems.add(menu, "Show in Sidebar") { actions.revealBookmark(b.id) }
            MenuItems.add(menu, "Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(b.url, forType: .string)
            }
            menu.addItem(.separator())
            // Unpinning moves it to Today, as ⌘D does: it stays open, just not kept.
            MenuItems.add(menu, b.folders.first == "Favorites" ? "Remove from Favorites" : "Unpin") { store.unpinTab(b.id) }
        case .archived(let e):
            let actions = actions, store = store
            MenuItems.add(menu, "Restore") { actions.restoreArchived(e.id) }
            MenuItems.add(menu, "Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(e.item.tab?.url ?? "", forType: .string)
            }
            menu.addItem(.separator())
            MenuItems.add(menu, "Remove from Archive") { store.removeFromArchive(e.id) }
        case .download(let d):
            // Arc's Download Context Menu, the tray's too (#272).
            DownloadRowMenu.fill(menu, for: d)
        }
    }
}

/// Arc draws no ring round the row a right-click is on: the table hands out the row's menu itself
/// (NSTableView's own path outlines the clicked row).
private final class LibraryTable: NSTableView {
    private(set) var menuRow = -1
    override func menu(for event: NSEvent) -> NSMenu? {
        menuRow = row(at: convert(event.locationInWindow, from: nil))
        guard let m = menu else { return nil }
        m.delegate?.menuNeedsUpdate?(m)
        return m.items.isEmpty ? nil : m
    }
}

private final class LibraryHeaderCell: NSView {
    private let label = NSTextField.sidebarLabel(size: 13, weight: .semibold)

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ text: String, ink: NSColor) {
        label.stringValue = text
        label.textColor = ink.withAlphaComponent(0.6)
    }

    override func layout() {
        super.layout()
        // 11 pt in, 18 pt above, 6 pt below.
        label.frame = NSRect(x: 11 - SidebarText.inset, y: 18, width: bounds.width - 11, height: 16)
    }
}

/// A folder over the bookmarks in it: a small folder glyph and its path, quieter than a space.
private final class LibraryFolderCell: NSView {
    private let glyph = NSImageView()
    private let label = NSTextField.sidebarLabel(size: 12, weight: .medium)

    override init(frame: NSRect) {
        super.init(frame: frame)
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        label.lineBreakMode = .byTruncatingHead
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ path: [String], ink: NSColor) {
        let favorites = path == ["Favorites"]
        glyph.image = SidebarSymbols.image(favorites ? "star" : "folder", size: 11, weight: .medium)
        glyph.contentTintColor = ink.withAlphaComponent(0.45)
        label.stringValue = path.joined(separator: " ▸ ")
        label.textColor = ink.withAlphaComponent(0.55)
        setAccessibilityLabel(label.stringValue)
    }

    override func layout() {
        super.layout()
        glyph.frame = NSRect(x: 13, y: 8, width: 14, height: 16)
        label.frame = NSRect(x: 33 - SidebarText.inset, y: 8, width: max(0, bounds.width - 33 - 8), height: 16)
    }
}

/// An archived tab (24 pt icon tile, title over URL) or a download (32 pt thumbnail, name over
/// age): 52 pt tall inside 4 × 2 pt of padding, the space's hover fill under the pointer.
private final class LibraryItemCell: NSView, NSDraggingSource {
    private let card = FlippedView()
    private let tile = NSView()
    private let icon = NSImageView()
    private let title = NSTextField.sidebarLabel(size: 14)
    private let detail = NSTextField.sidebarLabel(size: 12)
    private var tip: ArcTooltipAnchorView?
    private var colors = SidebarColors()
    /// A finished download's file: opened by a click, dragged out.
    private var download: DownloadHistory.Entry?
    private var isDownloadRow = false
    private var restore: (() -> Void)?
    /// An archived tab's hover buttons (Arc 1.172.1): the bin removes it from the archive, the
    /// curved arrow brings it back.
    private var remove: (() -> Void)?
    private let binButton = NSImageView()
    private let restoreButton = NSImageView()
    private var downAt: NSPoint?
    private var hovering = false { didSet { if hovering != oldValue { refreshHover(); needsLayout = true } } }

    private static let age: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.cornerCurve = .continuous
        addSubview(card)
        tile.wantsLayer = true
        tile.layer?.cornerRadius = 6
        tile.layer?.cornerCurve = .continuous
        tile.layer?.masksToBounds = true
        tile.layer?.contentsGravity = .resizeAspectFill
        card.addSubview(tile)
        icon.imageScaling = .scaleProportionallyUpOrDown
        tile.addSubview(icon)
        card.addSubview(title)
        card.addSubview(detail)
        for (b, symbol, label) in [(binButton, "trash", "Delete"), (restoreButton, "arrow.uturn.backward", "Restore")] {
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            b.imageScaling = .scaleNone
            b.isHidden = true
            b.setAccessibilityElement(true)
            b.setAccessibilityRole(.button)
            b.setAccessibilityLabel(label)
            card.addSubview(b)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func showArchived(_ e: ArchivedItem, icon image: NSImage?, colors: SidebarColors, restore: @escaping () -> Void, remove: @escaping () -> Void) {
        self.colors = colors
        download = nil
        isDownloadRow = false
        self.restore = restore
        self.remove = remove
        let ink: NSColor = colors.isDark ? .white : .black
        tile.layer?.contents = nil
        tile.layer?.backgroundColor = ink.withAlphaComponent(0.04).cgColor
        icon.isHidden = image == nil
        icon.image = image
        title.stringValue = e.item.displayTitle
        title.lineBreakMode = .byTruncatingTail
        detail.stringValue = SuggestionEngine.humanURL(e.item.tab?.url ?? "")
        let url = e.item.tab?.url ?? ""
        if let tip { (tip.text, tip.keys) = (url, []) } else if !url.isEmpty { tip = ArcTooltipAnchorView.attach(to: self, help: url) }
        tip?.text = url
        apply(ink: ink)
    }

    /// A bookmark on Library ▸ Bookmarks: laid out as an archived tab; a click opens it.
    func showBookmark(_ b: LibraryBookmarks.Bookmark, detail text: String, icon image: NSImage?, colors: SidebarColors,
                      open: @escaping () -> Void) {
        self.colors = colors
        download = nil
        isDownloadRow = false
        restore = open
        remove = nil
        let ink: NSColor = colors.isDark ? .white : .black
        tile.layer?.contents = nil
        tile.layer?.backgroundColor = ink.withAlphaComponent(0.04).cgColor
        icon.isHidden = image == nil
        icon.image = image
        title.stringValue = b.title
        title.lineBreakMode = .byTruncatingTail
        detail.stringValue = text
        if let tip { (tip.text, tip.keys) = (b.url, []) } else if !b.url.isEmpty { tip = ArcTooltipAnchorView.attach(to: self, help: b.url) }
        tip?.text = b.url
        setAccessibilityLabel(b.title)
        apply(ink: ink)
    }

    /// A download on Library ▸ Downloads: a finished file (thumbnail, name, age) or one still
    /// running, failed or cancelled (its type's icon, name, progress or what went wrong; #245).
    func showDownload(_ listed: DownloadHistory.Listed, colors: SidebarColors) {
        self.colors = colors
        isDownloadRow = true
        restore = nil
        remove = nil
        let ink: NSColor = colors.isDark ? .white : .black
        icon.isHidden = true
        let image: NSImage?
        switch listed {
        case .finished(let e):
            download = e
            image = DownloadHistory.shared.thumbnail(for: e.path)
            detail.stringValue = Self.age.localizedString(for: min(e.date, Date()), relativeTo: Date())
        case .live(let l):
            download = nil
            image = NSWorkspace.shared.icon(for: UTType(filenameExtension: (l.name as NSString).pathExtension) ?? .data)
            detail.stringValue = DownloadRow.subtitle(l.row, now: Date())
        }
        if let image {
            var rect = NSRect(x: 0, y: 0, width: 32, height: 32)
            let scale = window?.backingScaleFactor ?? 2
            tile.layer?.contents = image.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: scale)])
            tile.layer?.contentsScale = scale
            tile.layer?.backgroundColor = nil
        } else {
            tile.layer?.contents = nil
            tile.layer?.backgroundColor = ink.withAlphaComponent(0.04).cgColor
        }
        title.stringValue = listed.name
        title.lineBreakMode = .byTruncatingMiddle
        tip?.text = ""
        apply(ink: ink)
    }

    private func apply(ink: NSColor) {
        title.textColor = ink.withAlphaComponent(0.82)
        detail.textColor = ink.withAlphaComponent(0.55)
        refreshHover()
        needsLayout = true
    }

    private func refreshHover() {
        card.layer?.setFill((hovering ? colors.hoverFill : .clear))
    }

    override func layout() {
        super.layout()
        card.frame = bounds.insetBy(dx: 4, dy: 2)
        let h = card.bounds.height
        // Archived: 24 pt tile 9 pt in; download: 32 pt thumbnail 5 pt in; the text 10 pt after.
        let isDownload = isDownloadRow
        let t: CGFloat = isDownload ? 32 : 24
        let x: CGFloat = isDownload ? 5 : 9
        tile.frame = NSRect(x: x, y: (h - t) / 2, width: t, height: t)
        icon.frame = NSRect(x: (t - 16) / 2, y: (t - 16) / 2, width: 16, height: 16)
        // Arc's archived row on hover: the bin and the restore arrow 34 pt apart, 14 pt from the right.
        let showsButtons = hovering && remove != nil && !isDownloadRow
        binButton.isHidden = !showsButtons
        restoreButton.isHidden = !showsButtons
        let ink: NSColor = colors.isDark ? .white : .black
        binButton.contentTintColor = ink.withAlphaComponent(0.6)
        restoreButton.contentTintColor = ink.withAlphaComponent(0.6)
        restoreButton.frame = NSRect(x: card.bounds.width - 14 - 24, y: (h - 24) / 2, width: 24, height: 24)
        binButton.frame = restoreButton.frame.offsetBy(dx: -34, dy: 0)
        // HStack(spacing: 10) ends in a Spacer, so the text stops 10 + 8 pt short of the edge.
        let tx = x + t + 10, tw = max(0, (showsButtons ? binButton.frame.minX - 8 : card.bounds.width - 18) - tx)
        // VStack(spacing: 1) of 17 + 15, centred.
        let top = (h - 33) / 2
        title.frame = NSRect(x: tx - SidebarText.inset, y: top, width: tw + 2 * SidebarText.inset, height: 17)
        detail.frame = NSRect(x: tx - SidebarText.inset, y: top + 18, width: tw + 2 * SidebarText.inset, height: 15)
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func mouseDown(with event: NSEvent) { downAt = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt, let download else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
        downAt = nil
        let item = NSDraggingItem(pasteboardWriter: URL(fileURLWithPath: download.path) as NSURL)
        item.setDraggingFrame(convert(tile.frame, from: card), contents: DownloadHistory.shared.thumbnail(for: download.path) ?? NSWorkspace.shared.icon(forFile: download.path))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downAt = nil }
        guard downAt != nil, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        let p = card.convert(event.locationInWindow, from: nil)
        if !binButton.isHidden, binButton.frame.insetBy(dx: -4, dy: -4).contains(p) { remove?(); return }
        if let download { NSWorkspace.shared.open(URL(fileURLWithPath: download.path)) } else if !isDownloadRow { restore?() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : .copy
    }
}

private final class LibraryEmptyView: NSView {
    var ink = NSColor.white { didSet { refresh() } }
    private let glyph = NSImageView()
    private let title = NSTextField.sidebarLabel(size: 17, weight: .semibold)
    private let detail = NSTextField(wrappingLabelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        glyph.imageScaling = .scaleNone
        addSubview(glyph)
        title.alignment = .center
        addSubview(title)
        detail.font = .systemFont(ofSize: 14)
        detail.alignment = .center
        addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(symbol: String, title text: String, detail d: String?) {
        glyph.image = SidebarSymbols.image(symbol, size: 30, weight: .light)
        title.stringValue = text
        detail.stringValue = d ?? ""
        detail.isHidden = d == nil
        refresh()
    }

    private func refresh() {
        glyph.contentTintColor = ink.withAlphaComponent(0.45)
        title.textColor = ink.withAlphaComponent(0.9)
        detail.textColor = ink.withAlphaComponent(0.7)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // 260 pt down, 16 pt in: the glyph (+4), 8, the title, 8, the detail.
        let w = max(0, bounds.width - 32)
        let gh = glyph.image?.size.height ?? 30
        var y: CGFloat = 260 - 46
        glyph.frame = NSRect(x: 16, y: y, width: w, height: gh)
        y += gh + 4 + 8
        title.frame = NSRect(x: 16, y: y, width: w, height: 21)
        y += 21 + 8
        let dh = detail.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 200)).height ?? 17
        detail.frame = NSRect(x: 16, y: y, width: w, height: ceil(dh))
    }
}

/// The Library's search field: tells its box when it takes the keyboard (before anything is typed).
final class LibrarySearchField: NSTextField {
    var onFocus: () -> Void = {}
    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { onFocus() }
        return took
    }
}
