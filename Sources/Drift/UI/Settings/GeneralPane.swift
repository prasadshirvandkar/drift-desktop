import SwiftUI

/// System integration in Dia's card idiom (Dia asks for these in onboarding and shows the
/// default-browser prompt at the top of its Account pane): default browser, Dock, login.
struct GeneralPane: View {
    private let system = SystemIntegration.shared

    var body: some View {
        SettingsCardPane {
            SettingsHeader("System")
            SettingsCard {
                SettingsCardRow {
                    Text("Default browser").font(.system(size: 13))
                } trailing: {
                    if system.isDefaultBrowser {
                        Label("Drift", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        if let name = system.defaultBrowserName { Text(name).font(.system(size: 13)).foregroundStyle(.secondary) }
                        Button(system.isPromptingDefault ? "Confirm in the Dialog…" : "Set Drift as Default") {
                            Task { await system.makeDefaultBrowser() }
                        }
                        .disabled(system.isPromptingDefault)
                    }
                }
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Dock").font(.system(size: 13))
                } trailing: {
                    if system.isInDock {
                        Label("Drift is in the Dock", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    } else {
                        Button("Add Drift to Dock") { if !system.addToDock() { error = "Drift could not be added to the Dock." } }
                    }
                }
                SettingsCardDivider()
                SettingsCardRow {
                    Text("Open Drift at login").font(.system(size: 13))
                } trailing: {
                    Toggle("Open Drift at login", isOn: Binding(get: { system.launchesAtLogin },
                                                               set: { error = system.setLaunchAtLogin($0) }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }
            if !system.isDefaultBrowser {
                SettingsFootnote("Drift works best as your default browser.")
            }
            if let error { SettingsFootnote(error).foregroundStyle(.red) }
        }
        .onAppear { system.refresh() }
    }

    @State private var error: String?
}
