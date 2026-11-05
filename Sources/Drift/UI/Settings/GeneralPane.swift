import SwiftUI

/// General: Drift on this Mac (default browser, Dock, login), search, and quitting.
struct GeneralPane: View {
    let actions: SettingsActions
    @Environment(SidebarStore.self) private var store
    private let system = SystemIntegration.shared

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsHeader("Drift on this Mac")
            SettingsCard {
                SettingsItemRow(title: "Default browser", detail: "Links from other apps open in Drift.",
                                symbol: "globe", color: Color(nsColor: .systemBlue)) {
                    if system.isDefaultBrowser {
                        Label("Drift", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        Button(system.isPromptingDefault ? "Confirm in the Dialog…" : "Make Default") {
                            Task { await system.makeDefaultBrowser() }
                        }
                        .disabled(system.isPromptingDefault)
                    }
                }
                SettingsCardDivider()
                SettingsItemRow(title: "Dock", symbol: "dock.rectangle", color: Color(nsColor: .systemGray)) {
                    if system.isInDock {
                        Label("In the Dock", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        Button("Add to Dock") { if !system.addToDock() { error = "Drift could not be added to the Dock." } }
                    }
                }
                SettingsCardDivider()
                SettingsItemRow("Open Drift at login", symbol: "power", color: Color(nsColor: .systemGreen),
                                isOn: Binding(get: { system.launchesAtLogin }, set: { error = system.setLaunchAtLogin($0) }))
            }
            if !system.isDefaultBrowser {
                SettingsFootnote(system.defaultBrowserName.map { "\($0) is your default browser now. Drift works best as the default." } ?? "Drift works best as your default browser.")
            }
            if let error { SettingsFootnote(error).foregroundStyle(.red) }

            SettingsSection(title: "Search") {
                SettingsItemRow(title: "Search engine", detail: "Used for searches from the command bar.",
                                symbol: "magnifyingglass", color: Color(nsColor: .systemBlue)) {
                    SearchEnginePicker(store: store, openURL: actions.openURL)
                }
                SettingsCardDivider()
                SettingsItemRow("Show search suggestions", detail: "Suggestions come from your search engine as you type.",
                                symbol: "text.magnifyingglass", color: Color(nsColor: .systemBlue), isOn: $store.settings.searchSuggestions)
            }
            .padding(.top, 20)
            SettingsSection(title: "Quitting") {
                SettingsItemRow("Warn before quitting", detail: "Ask before ⌘Q closes every window.",
                                symbol: "exclamationmark.triangle.fill", color: Color(nsColor: .systemOrange), isOn: $store.settings.warnBeforeQuitting)
            }
        }
        .onAppear { system.refresh() }
    }

    @State private var error: String?
}
