import AppKit
import SwiftUI

/// Installed unpacked extensions in Dia's card idiom, with the add/manage buttons under the
/// card the way Dia places "Advanced Settings" under its Privacy card.
struct ExtensionsPane: View {
    let actions: SettingsActions
    @Environment(SidebarStore.self) private var store
    @State private var extensions = ExtensionStore()
    @State private var error: String?

    var body: some View {
        SettingsCardPane {
            // Drift's own four (BundledExtensions), each with its switch.
            SettingsHeader("Built-in extensions")
            SettingsCard {
                ForEach(Array(BundledExtensions.all.enumerated()), id: \.element.id) { i, info in
                    if i > 0 { SettingsCardDivider() }
                    SettingsToggleRow(info.name, detail: info.detail,
                                      isOn: Binding(get: { !extensions.builtInTurnedOff.contains(info.folder) },
                                                    set: { extensions.setBuiltIn(info.folder, on: $0) }),
                                      enabled: store.settings.chromeEngine)
                }
            }
            if extensions.needsRestart {
                HStack(spacing: 8) {
                    Text("Restart Drift to apply the change.").font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("Restart Now") { (NSApp.delegate as? AppDelegate)?.relaunch() }
                    Spacer()
                }
                .padding(.top, 7.5)
            }
            SettingsHeader("Installed extensions")
            SettingsCard {
                if extensions.entries.isEmpty {
                    // An empty state with a picture and a way in, not a line of grey text.
                    VStack(spacing: 6) {
                        Image(systemName: "puzzlepiece.extension")
                            .font(.system(size: 22, weight: .regular)).foregroundStyle(.secondary)
                        Text("No extensions yet").font(.system(size: 13, weight: .semibold))
                        Text("Add one from the Chrome Web Store, or load an unpacked extension folder.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Open Chrome Web Store") { actions.openURL("https://chromewebstore.google.com") }
                            .buttonStyle(.link).font(.system(size: 11))
                            .disabled(!store.settings.chromeEngine)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                ForEach(Array(extensions.entries.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { SettingsCardDivider() }
                    SettingsCardRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(e.name) \(e.version)").font(.system(size: 13))
                            if !e.description.isEmpty {
                                Text(e.description).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    } trailing: {
                        if e.managedByChrome {
                            Button("Remove…") { actions.openURL("chrome://extensions/?id=\(e.extensionID)") }
                        } else {
                            Button("Remove") { extensions.remove(e) }
                        }
                    }
                }
            }
            // Together under the card (they sat at its opposite corners).
            HStack(spacing: 8) {
                Button("Add Unpacked Extension…") { addExtension() }
                Button("Manage in Chrome…") { actions.openURL("chrome://extensions") }
                    .disabled(!store.settings.chromeEngine)
                Spacer()
            }
            .padding(.top, 7.5)
            if let error { SettingsFootnote(error).foregroundStyle(.red) }
            SettingsFootnote(store.settings.chromeEngine
                             ? (extensions.needsRestart ? "Restart Drift to apply the change." : "Extensions load when Drift starts.")
                             : "Extensions need the Chrome engine (Advanced pane).")
        }
    }

    private func addExtension() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        panel.message = "Choose an unpacked extension folder (it holds manifest.json)."
        if panel.runModal() == .OK, let url = panel.url {
            do { try extensions.add(folder: url); error = nil } catch { self.error = error.localizedDescription }
        }
    }
}
