import AppKit
import SwiftUI

/// Callbacks the panes hand back to the app.
struct SettingsActions {
    var importData: () -> Void = {}
    var rebuildArcProfiles: () -> Void = {}
    var openURL: (String) -> Void = { _ in }
    var exportDiagnostics: () -> Void = {}
    var newProfile: () -> Void = {}
}

/// The panes, in the order and groups the sidebar shows them. Raw values stay stable: a
/// drift://debug?settingsPane= link names them.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, tabs, appearance, links, privacy, max, profiles, extensions, shortcuts, data, advanced
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .tabs: return "Tabs & Spaces"
        case .appearance: return "Appearance"
        case .links: return "Links"
        case .privacy: return "Privacy & Security"
        case .max: return "Apple Intelligence"
        case .profiles: return "Profiles"
        case .extensions: return "Extensions"
        case .shortcuts: return "Keyboard Shortcuts"
        case .data: return "Import & Export"
        case .advanced: return "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .tabs: return "square.on.square"
        case .appearance: return "paintbrush"
        case .links: return "link"
        case .privacy: return "hand.raised"
        // macOS 15.1 added Apple's mark; before it, sparkles.
        case .max: return NSImage(systemSymbolName: "apple.intelligence", accessibilityDescription: nil) != nil ? "apple.intelligence" : "sparkles"
        case .profiles: return "person.2"
        case .extensions: return "puzzlepiece.extension"
        case .shortcuts: return "keyboard"
        case .data: return "square.and.arrow.down.on.square"
        case .advanced: return "slider.horizontal.3"
        }
    }

    /// The sidebar's groups.
    static let groups: [(title: String, panes: [SettingsPane])] = [
        ("Browser", [.general, .tabs, .appearance, .links]),
        ("Privacy", [.privacy, .max]),
        ("Personal", [.profiles, .extensions, .shortcuts]),
        ("Data", [.data, .advanced]),
    ]

    /// What each pane holds, for the sidebar's search.
    var keywords: [String] {
        switch self {
        case .general: return ["default browser", "dock", "login", "startup", "search engine", "google", "suggestions", "quit", "warn"]
        case .tabs: return ["new tab", "spaces", "favorites", "archive", "cleanup", "sleep", "memory", "picture in picture", "pip", "video"]
        case .appearance: return ["toolbar", "edge to edge", "margin", "window", "folder preview", "haptic", "sidebar"]
        case .links: return ["background tabs", "air traffic control", "routes", "other apps", "open links"]
        case .privacy: return ["ads", "trackers", "blocking", "https", "secure connections", "dns", "clear browsing data", "cookies", "history", "passwords"]
        case .max: return ["ai", "tidy tabs", "tab titles", "apple intelligence"]
        case .profiles: return ["profile", "accounts", "sign in"]
        case .extensions: return ["extension", "chrome web store", "add-ons"]
        case .shortcuts: return ["keyboard", "shortcut", "keys", "hotkey"]
        case .data: return ["import", "export", "arc", "dia", "chrome", "safari", "bookmarks"]
        case .advanced: return ["engine", "devtools", "version", "about", "data folder"]
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || title.lowercased().contains(q) || keywords.contains { $0.contains(q) }
    }
}

/// Selected pane plus the back/forward history behind the toolbar pill.
@MainActor
@Observable
final class SettingsNavigation {
    private(set) var pane: SettingsPane = .general
    private(set) var back: [SettingsPane] = []
    private(set) var forward: [SettingsPane] = []
    /// The window is on screen: panes that refresh (Performance) stop while it is closed or covered.
    var isOpen = false

    func show(_ p: SettingsPane) {
        guard p != pane else { return }
        back.append(pane)
        forward = []
        pane = p
    }
    func goBack() {
        guard let p = back.popLast() else { return }
        forward.append(pane)
        pane = p
    }
    func goForward() {
        guard let p = forward.popLast() else { return }
        back.append(pane)
        pane = p
    }
}

/// Dia's Settings window: 778×509, close button only, a 204 pt full-height source-list
/// sidebar in an NSSplitViewController and a unified 52 pt toolbar with the back/forward
/// pill and the pane title after the sidebar (measured on Dia 1.54.2, see
/// docs/arc-reverse-engineering.md "Dia Settings window"). The pill and title are drawn by
/// the content view under the (empty) toolbar: macOS 26 would wrap toolbar items in a
/// shared glass capsule that Dia does not have.
@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    private let nav = SettingsNavigation()

    func show(_ pane: SettingsPane) { nav.show(pane) }

    init(store: SidebarStore, bindings: KeyBindingRegistry, actions: SettingsActions) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsMetrics.windowSize),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Settings"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        // The content view draws the pill and title under the toolbar; the titlebar must not
        // blur them, and Dia has no separator line under its toolbar.
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false

        let split = NSSplitViewController()
        let sidebar = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: SettingsSidebar(nav: nav)))
        // macOS 26 insets the sidebar panel 8 pt; Dia's split sits at 204 with its list 8 in.
        sidebar.minimumThickness = SettingsMetrics.sidebarWidth - 8
        sidebar.maximumThickness = SettingsMetrics.sidebarWidth - 8
        sidebar.canCollapse = false
        let content = NSHostingController(rootView: SettingsContent(nav: nav, actions: actions)
            .environment(store).environment(bindings))
        let contentItem = NSSplitViewItem(viewController: content)
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(contentItem)
        split.splitView.dividerStyle = .thin
        window.contentViewController = split

        let toolbar = NSToolbar(identifier: "drift.settings")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        // Size last: the toolbar and full-size content change how the frame is derived.
        window.setFrame(NSRect(origin: .zero, size: SettingsMetrics.windowSize), display: false)
        window.center()
        // On screen: shown and not entirely covered (the window needn't be key).
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [nav] note in
                MainActor.assumeIsolated {
                    guard let w = note.object as? NSWindow else { return }
                    let open = note.name != NSWindow.willCloseNotification && w.occlusionState.contains(.visible)
                    if nav.isOpen != open { nav.isOpen = open }
                }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        nil
    }
}

/// Dia's back/forward pill: 69×38 capsule, black 25% in dark mode, two chevrons.
struct SettingsNavPill: View {
    let nav: SettingsNavigation
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", enabled: !nav.back.isEmpty) { nav.goBack() }
            arrow("chevron.right", enabled: !nav.forward.isEmpty) { nav.goForward() }
        }
        .frame(width: SettingsMetrics.navPillSize.width, height: SettingsMetrics.navPillSize.height)
        .background(Capsule().fill(Color.black.opacity(scheme == .dark ? 0.25 : 0.06)))
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(enabled ? 0.75 : 0.3))
                .frame(width: SettingsMetrics.navPillSize.width / 2, height: SettingsMetrics.navPillSize.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// The toolbar row over the content: pill 10 in from the split, title text 10 after it.
struct SettingsToolbarRow: View {
    let nav: SettingsNavigation
    var body: some View {
        HStack(spacing: 10) {
            SettingsNavPill(nav: nav)
            Text(nav.pane.title).font(.system(size: 15, weight: .bold))
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .frame(height: SettingsMetrics.toolbarHeight)
    }
}

/// The settings sidebar: a search field, then the panes in groups. Typing narrows the list
/// to the panes holding a matching setting; Return opens the first.
struct SettingsSidebar: View {
    let nav: SettingsNavigation
    @Environment(\.controlActiveState) private var activeState
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
                TextField("Search settings", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit { if let first = matches.first { nav.show(first) } }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if query.isEmpty {
                        ForEach(SettingsPane.groups, id: \.title) { group in
                            Text(group.title.uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 20)
                                .padding(.top, 10)
                                .padding(.bottom, 3)
                            ForEach(group.panes) { row($0) }
                        }
                    } else if matches.isEmpty {
                        Text("No settings match “\(query)”.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .padding(.horizontal, 20).padding(.top, 8)
                    } else {
                        ForEach(matches) { row($0) }
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
        }
        .padding(.top, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var matches: [SettingsPane] { SettingsPane.allCases.filter { $0.matches(query) } }

    private func row(_ p: SettingsPane) -> some View {
        let selected = nav.pane == p
        let key = activeState == .key
        return Button { nav.show(p) } label: {
            HStack(spacing: 9) {
                Image(systemName: p.symbol)
                    .font(.system(size: 14))
                    .frame(width: 20, height: 20)
                    .foregroundStyle(selected && key ? Color.white : Color.accentColor)
                Text(p.title)
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? (key ? Color.white : Color.accentColor) : Color.primary)
                Spacer(minLength: 0)
            }
            .padding(.leading, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? (key ? Color.accentColor : Color.primary.opacity(0.1)) : Color.clear))
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsContent: View {
    let nav: SettingsNavigation
    let actions: SettingsActions

    var body: some View {
        VStack(spacing: 0) {
            SettingsToolbarRow(nav: nav)
            Group {
                switch nav.pane {
                case .general: GeneralPane(actions: actions)
                case .tabs: TabsPane()
                case .appearance: AppearancePane()
                case .links: LinksPane()
                case .max: MaxPane()
                case .privacy: PrivacyPane(actions: actions)
                case .profiles: ProfilesPane(actions: actions)
                case .extensions: ExtensionsPane(actions: actions)
                case .shortcuts: ShortcutsPane()
                case .data: DataPane(actions: actions)
                case .advanced: AdvancedPane(actions: actions)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea(.container, edges: .top)
    }
}
