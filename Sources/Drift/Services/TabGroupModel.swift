import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The model that names tab groups and runs Tidy: the Mac's Apple Intelligence where it runs, else
/// the model picked for Page Chat (or the first added with a key) in Settings ▸ Apple Intelligence:
/// OpenAI, Anthropic's Claude, Google Gemini or a server of one's own, by API key. Without either,
/// Drift names groups and tidies by the topics it knows (TabAutoGroup).
@MainActor
enum TabGroupModel {
    enum Source: Equatable {
        case apple
        case provider(AIProvider)
        case none
    }

    static var source: Source {
        if TidyTabsService.shared.modelAvailable { return .apple }
        let store = AIProviderStore.shared
        let usable = { (p: AIProvider) in p.kind == .openAICompatible || store.hasKey(for: p.id) }
        if let p = store.selected, usable(p) { return .provider(p) }
        if let p = store.providers.first(where: usable) { return .provider(p) }
        return .none
    }

    /// For the log: which kind of model, never a key or a name.
    static var sourceName: String {
        switch source {
        case .apple: return "apple"
        case .provider(let p): return p.kind.rawValue
        case .none: return "rules"
        }
    }

    /// What Settings and the Tidy button say about the model grouping uses.
    static var explanation: String {
        let status = TidyTabsService.shared.status
        switch source {
        case .apple:
            return "Groups are named on this Mac by Apple Intelligence. Nothing is sent anywhere."
        case .provider(let p):
            return "\(status.explanation) Groups are named by \(p.name) instead, with the key you added; tab titles and sites are sent to it."
        case .none:
            return "\(status.explanation) You can add an OpenAI, Anthropic (Claude) or Google Gemini API key in Settings ▸ Apple Intelligence to use one of those instead. Until then, groups are named and tidied by the topics Drift knows."
        }
    }

    /// A name for a group of `tabs`; nil when no model answered.
    static func name(_ tabs: [TidyTabs.Tab]) async -> String? {
        guard tabs.count >= 1 else { return nil }
        if TidyTabsService.fakeModel {
            return TabAutoGroup.fallbackName(titles: tabs.map(\.title), urls: tabs.map { "https://\($0.host)/" })
        }
        let text = await complete(system: TidyTabs.namingInstructions, prompt: TidyTabs.namingPrompt(tabs: tabs))
        return text.flatMap(TidyTabs.cleanName)
    }

    /// A provider model's Tidy answer (Apple's has its own, structured: TidyTabsService).
    static func tidyByProvider(_ provider: AIProvider, prompt: String) async -> [TidyTabs.Proposal]? {
        guard let text = await remote(provider, system: TidyTabs.jsonInstructions, prompt: prompt) else { return nil }
        return TidyTabs.proposals(fromJSON: text)
    }

    /// The model's whole answer as text; nil when none could answer.
    static func complete(system: String, prompt: String) async -> String? {
        switch source {
        case .apple:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) {
                do {
                    let session = LanguageModelSession(instructions: system)
                    return try await session.respond(to: prompt, options: GenerationOptions(samplingMode: .greedy)).content
                } catch {
                    DriftLog.note("tab groups: Apple Intelligence failed: \(error)")
                    return nil
                }
            }
            #endif
            return nil
        case .provider(let p):
            return await remote(p, system: system, prompt: prompt)
        case .none:
            return nil
        }
    }

    private static func remote(_ provider: AIProvider, system: String, prompt: String) async -> String? {
        do {
            let request = try AIProviderAPI.request(provider, key: AIProviderStore.shared.key(for: provider.id), system: system,
                                                    messages: [PageChat.Message(role: .user, text: prompt)], maxTokens: 600)
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
                DriftLog.note("tab groups: \(provider.kind.rawValue) answered HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return nil
            }
            var text = ""
            for try await line in bytes.lines {
                if let delta = AIProviderAPI.delta(provider.kind, line: line) { text += delta }
            }
            return text
        } catch {
            DriftLog.note("tab groups: \(provider.kind.rawValue) failed: \(error.localizedDescription)")
            return nil
        }
    }
}

/// A group made from a link (SidebarStore.autoGroup) gets a model's name once its new page has a
/// title, unless it was renamed meanwhile.
@MainActor
enum TabGroupNaming {
    /// How long the new page has to load its title before the group is named.
    static let delay: TimeInterval = 2.5

    static func start(store: SidebarStore) {
        store.onGroupMade = { id, provisional in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                guard let g = store.item(id), g.isTabGroup, g.title == provisional else { return }
                let tabs = store.children(of: id).filter(\.isTab).map { t in
                    TidyTabs.Tab(title: t.displayTitle, host: t.tab.flatMap { URL(string: $0.url)?.host() } ?? "")
                }
                guard let name = await TabGroupModel.name(tabs), name != provisional,
                      store.item(id)?.title == provisional else { return }
                store.rename(id, to: name)
                // The name stays out of the log: it's made from tab titles.
                DriftLog.note("tab groups: a new group named by \(TabGroupModel.sourceName)")
            }
        }
    }
}
