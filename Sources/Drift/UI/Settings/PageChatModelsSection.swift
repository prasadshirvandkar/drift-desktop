import SwiftUI

/// Settings ▸ Apple Intelligence ▸ Page Chat: which model answers in Page Chat (⇧⌘E), and the
/// reader's own models beside the Mac's: an OpenAI or Anthropic account, or an OpenAI-compatible
/// server such as Ollama. Keys go to the Keychain.
struct PageChatModelsSection: View {
    @State private var editing: AIProvider?
    @State private var adding = false
    private var store: AIProviderStore { AIProviderStore.shared }

    var body: some View {
        SettingsHeader("Page Chat").padding(.top, 20)
        SettingsFeatureCard {
            SettingsPlainRow("Model",
                             detail: "What answers in the chat beside the page (\(KeyBindingRegistry.shared.action("pageChat")?.primary?.display ?? "⇧⌘E")). Apple Intelligence runs on this Mac; another model gets the page’s text and your questions.",
                             trailing: {
                Picker("", selection: Binding(get: { store.selected?.id }, set: { store.select($0) })) {
                    Text("Apple Intelligence").tag(UUID?.none)
                    ForEach(store.providers) { p in Text(p.name).tag(Optional(p.id)) }
                }
                .labelsHidden()
                .frame(width: 200)
            })
            ForEach(store.providers) { p in
                SettingsCardDivider()
                SettingsPlainRow(p.name, detail: "\(p.kind.title) · \(p.model) · \(p.host)\(p.kind.needsKey && !store.hasKey(for: p.id) ? " · no API key" : "")",
                                 trailing: {
                    HStack(spacing: 8) {
                        Button("Edit…") { editing = p }
                        Button("Remove") { store.remove(p.id) }
                    }
                })
            }
            SettingsCardDivider()
            SettingsPlainRow("Add a model", detail: "Your own OpenAI, Anthropic or Google Gemini account, or a server on this Mac that speaks OpenAI’s API (Ollama, LM Studio).",
                             trailing: { Button("Add Model…") { adding = true } })
        }
        .sheet(isPresented: $adding) {
            AIProviderForm(provider: AIProvider(kind: .openAI), isNew: true) { p, key in
                store.add(p, key: key)
                store.select(p.id)
            }
        }
        .sheet(item: $editing) { p in
            AIProviderForm(provider: p, isNew: false) { p, key in
                store.update(p)
                if let key { store.setKey(key, for: p.id) }
            }
        }
    }
}

/// Adding or editing a model: its kind, a name, the server, the model's name and the API key.
private struct AIProviderForm: View {
    @State var provider: AIProvider
    let isNew: Bool
    let save: (AIProvider, String?) -> Void
    @State private var key = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Add a Model" : "Edit \(provider.name)").font(.headline)
            Form {
                Picker("Provider", selection: Binding(get: { provider.kind }, set: { kind in
                    let old = provider.kind
                    provider.kind = kind
                    if provider.name == old.title { provider.name = kind.title }
                    if provider.baseURL == old.defaultBaseURL { provider.baseURL = kind.defaultBaseURL }
                    if provider.model == old.defaultModel { provider.model = kind.defaultModel }
                })) {
                    ForEach(AIProvider.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Name", text: $provider.name)
                TextField("Server", text: $provider.baseURL)
                TextField("Model", text: $provider.model)
                SecureField(provider.kind.needsKey ? "API key" : "API key (if the server needs one)", text: $key,
                            prompt: Text(isNew ? "" : "Leave empty to keep the saved key"))
                if let page = provider.kind.keyPage {
                    Link("Get an API key from \(page.host ?? provider.kind.title)", destination: page).font(.system(size: 11))
                }
            }
            .formStyle(.columns)
            Text(AIProvider(kind: provider.kind, baseURL: provider.baseURL).isLocal
                 ? "This server is on your Mac: pages and questions stay on it."
                 : "Page Chat sends the page’s text and your questions to \(provider.host) when this model is picked.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    save(provider, key.isEmpty ? (isNew ? nil : nil) : key)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(provider.name.trimmingCharacters(in: .whitespaces).isEmpty
                          || provider.model.trimmingCharacters(in: .whitespaces).isEmpty
                          || URL(string: provider.baseURL)?.host == nil
                          || (isNew && provider.kind.needsKey && key.isEmpty))
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
