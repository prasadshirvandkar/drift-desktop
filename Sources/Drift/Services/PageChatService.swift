import Foundation
import Observation
import Security
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The models Page Chat can use: the Mac's own Apple Intelligence model, always first, and the
/// providers added in Settings (`ai-providers.json`; their keys in the Keychain).
@MainActor @Observable
final class AIProviderStore {
    static let shared = AIProviderStore()

    private(set) var list: AIProviderList
    private let file = AppPaths.file("ai-providers.json")

    private init() {
        list = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(AIProviderList.self, from: $0) } ?? AIProviderList()
    }

    var providers: [AIProvider] { list.providers }
    /// The model Page Chat uses: nil for the Mac's.
    var selected: AIProvider? { list.selected }

    func select(_ id: UUID?) { list.selectedID = id; save() }

    func add(_ provider: AIProvider, key: String?) {
        list.providers.append(provider)
        if let key { setKey(key, for: provider.id) }
        save()
    }

    func update(_ provider: AIProvider) {
        guard let i = list.providers.firstIndex(where: { $0.id == provider.id }) else { return }
        list.providers[i] = provider
        save()
    }

    func remove(_ id: UUID) {
        list.providers.removeAll { $0.id == id }
        if list.selectedID == id { list.selectedID = nil }
        setKey(nil, for: id)
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(list) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // MARK: Keys

    private static let service = "Drift AI Provider"

    func key(for id: UUID) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                                    kSecAttrAccount as String: id.uuidString, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func hasKey(for id: UUID) -> Bool { key(for: id)?.isEmpty == false }

    /// Stores the key, or deletes it for nil or "".
    func setKey(_ key: String?, for id: UUID) {
        let match: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                                    kSecAttrAccount as String: id.uuidString]
        SecItemDelete(match as CFDictionary)
        guard let key, !key.isEmpty else { return }
        var item = match
        item[kSecAttrLabel as String] = Self.service
        item[kSecValueData as String] = Data(key.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess { DriftLog.note("page chat: saving a provider key failed (\(status))") }
    }
}

/// Streams Page Chat's answers from the chosen model.
@MainActor
enum PageChatService {
    enum Failure: LocalizedError {
        case unavailable
        case provider(String)

        var errorDescription: String? {
            switch self {
            case .unavailable: "Apple Intelligence isn't available on this Mac. Turn it on in System Settings, or add a model in Settings ▸ Apple Intelligence."
            case .provider(let message): message
            }
        }
    }

    static var appleModelAvailable: Bool { TidyTabsService.fakeModel || TidyTabsService.shared.modelAvailable }

    /// The answer so far, each time it grows. `provider` nil: the Mac's model. `pages`: the tabs
    /// asked about, in the chips' order (none: a general question).
    static func answer(provider: AIProvider?, pages: [PageChat.Page], history: [PageChat.Message],
                       question: String) -> AsyncThrowingStream<String, Error> {
        if let provider {
            let key = AIProviderStore.shared.key(for: provider.id)
            return remote(provider, key: key, system: PageChat.instructions(pages: pages),
                          messages: PageChat.conversation(pages: pages, history: history, question: question))
        }
        return onDevice(prompt: PageChat.prompt(pages: pages, history: history, question: question), pages: pages, question: question)
    }

    private static func onDevice(prompt: String, pages: [PageChat.Page], question: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                if TidyTabsService.fakeModel {
                    // Scenarios' stand-in: the page's sentence closest to the question, in two parts.
                    let answer = AskOnPage.fakeAnswer(page: pages.first?.excerpt.text ?? "", question: question).answer
                    let half = answer.index(answer.startIndex, offsetBy: answer.count / 2)
                    try? await Task.sleep(for: .seconds(0.2))
                    continuation.yield(String(answer[..<half]))
                    try? await Task.sleep(for: .seconds(0.2))
                    continuation.yield(answer)
                    continuation.finish()
                    return
                }
                #if canImport(FoundationModels)
                if #available(macOS 26.0, *), TidyTabsService.shared.modelAvailable {
                    do {
                        let session = LanguageModelSession(instructions: PageChat.instructions(pages: pages))
                        for try await snapshot in session.streamResponse(to: prompt) {
                            if Task.isCancelled { break }
                            continuation.yield(snapshot.content)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: Failure.provider(Self.describe(error)))
                    }
                    return
                }
                #endif
                continuation.finish(throwing: Failure.unavailable)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    #if canImport(FoundationModels)
    private static func describe(_ error: Error) -> String {
        if #available(macOS 26.0, *), let e = error as? LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize: return "That was too much for the Mac's model. Start a new chat, or ask about a shorter part of the page."
            case .guardrailViolation: return "The Mac's model won't answer that about this page."
            default: break
            }
        }
        return error.localizedDescription
    }
    #else
    private static func describe(_ error: Error) -> String { error.localizedDescription }
    #endif

    private static func remote(_ provider: AIProvider, key: String?, system: String, messages: [PageChat.Message]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try AIProviderAPI.request(provider, key: key, system: system, messages: messages)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200..<300).contains(status) else {
                        var body = ""
                        for try await line in bytes.lines { body += line; if body.count > 4_000 { break } }
                        throw Failure.provider(AIProviderAPI.errorMessage(status: status, body: body))
                    }
                    var text = ""
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if let message = AIProviderAPI.streamError(line: line) { throw Failure.provider(message) }
                        guard let delta = AIProviderAPI.delta(provider.kind, line: line), !delta.isEmpty else { continue }
                        text += delta
                        continuation.yield(text)
                    }
                    continuation.finish()
                } catch AIProviderAPI.Failure.badURL {
                    continuation.finish(throwing: Failure.provider("\(provider.name)'s address isn't a web address."))
                } catch let e as Failure {
                    continuation.finish(throwing: e)
                } catch {
                    continuation.finish(throwing: Failure.provider("\(provider.name): \(error.localizedDescription)"))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
