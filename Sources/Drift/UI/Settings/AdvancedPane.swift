import DriftCEF
import SwiftUI

/// Advanced: the page engine, and what this copy of Drift is.
struct AdvancedPane: View {
    let actions: SettingsActions
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsSection(title: "Page engine", footnote: "Restart Drift to apply an engine change.") {
                SettingsItemRow("Chrome engine for pages", detail: "Needed for extensions and Chrome DevTools.",
                                symbol: "cpu", color: Color(nsColor: .systemGray), isOn: $store.settings.chromeEngine)
            }
            SettingsSection(title: "About") {
                SettingsItemRow(title: "Drift \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")",
                                detail: "Chromium \(DriftCEFRuntime.chromiumVersion()) · CEF \(DriftCEFRuntime.cefVersion())",
                                symbol: "info", color: Color(nsColor: .systemBlue)) { EmptyView() }
                SettingsCardDivider()
                SettingsItemRow(title: "Data folder", detail: AppPaths.supportDir.path,
                                symbol: "folder.fill", color: Color(nsColor: .systemGray)) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.supportDir]) }
                }
            }
        }
    }
}

/// Import & Export: bring a browser's data over, or take Drift's sidebar out.
struct DataPane: View {
    let actions: SettingsActions
    @Environment(SidebarStore.self) private var store

    var body: some View {
        SettingsCardPane {
            SettingsSection(title: "Import") {
                SettingsItemRow(title: "Import from another browser", detail: importDetail,
                                symbol: "square.and.arrow.down.fill", color: Color(nsColor: .systemBlue)) {
                    Button("Import…") { actions.importData() }
                }
            }
            SettingsSection(title: "Export") {
                SettingsItemRow(title: "Export Spaces and pinned tabs",
                                detail: "A bookmarks file of every space’s favorites, pinned tabs and folders, for Chrome, Safari, Firefox and others.",
                                symbol: "square.and.arrow.up.fill", color: Color(nsColor: .systemGreen)) {
                    Button("Export…") { SidebarExport.run(store, in: NSApp.keyWindow) }
                }
            }
        }
    }

    private var importDetail: String {
        let names = ImportSource.allCases.filter { $0.kind != .safari && $0.isAvailable }.map(\.name)
        return names.isEmpty
            ? "Bookmarks, open tabs, passwords and sign-ins from Safari."
            : "Spaces, tabs, folders, favorites, passwords, sign-ins and extensions from \(names.joined(separator: ", ")), Safari and more."
    }
}

/// Chromium's default search engine, the one chrome://settings/searchEngines sets (Arc: Settings ▸
/// Profiles ▸ Default Search Engine, beside "Search Settings"): its built-in engines and whichever is
/// the default. The page adds, edits and removes the rest.
struct SearchEnginePicker: View {
    let store: SidebarStore
    let openURL: (String) -> Void
    @State private var engines: [ChromiumSearchEngine] = []
    @State private var selected = ""

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(get: { selected }, set: pick)) {
                ForEach(engines, id: \.keyword) { Text($0.name).tag($0.keyword) }
            }
            .labelsHidden()
            .fixedSize()
            Button("Manage…") { openURL(SearchEngines.settingsPage) }
                .help("Add, edit or remove search engines")
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        let current = SearchEngines.shared.defaultEngine(profilePath: nil, legacy: store.settings.searchEngine)
        var list = SearchEngines.shared.keywords(profilePath: nil).filter(\.isBuiltIn)
        if !list.contains(where: { $0.keyword == current.keyword }) { list.insert(current, at: 0) }
        engines = list
        selected = current.keyword
    }

    private func pick(_ keyword: String) {
        guard let engine = engines.first(where: { $0.keyword == keyword }) else { return }
        SearchEngines.shared.setDefault(engine, store: store)
        selected = keyword
    }
}
