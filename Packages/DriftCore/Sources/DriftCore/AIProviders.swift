import Foundation

/// A model the reader adds in Settings ▸ Apple Intelligence for Page Chat, beside the Mac's own:
/// their OpenAI, Anthropic or Google Gemini account, or any server that speaks OpenAI's chat API
/// (Ollama, LM Studio, OpenRouter). Its API key is in the Keychain, never in this file.
public struct AIProvider: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Google's Gemini API, through its OpenAI-compatible endpoint: an API key from Google AI
        /// Studio (a Gemini app subscription doesn't include one), sent as a bearer token.
        case openAI, anthropic, gemini, openAICompatible

        public var title: String {
            switch self {
            case .openAI: "OpenAI"
            case .anthropic: "Anthropic"
            case .gemini: "Google Gemini"
            case .openAICompatible: "OpenAI-compatible server"
            }
        }

        public var defaultBaseURL: String {
            switch self {
            case .openAI: "https://api.openai.com/v1"
            case .anthropic: "https://api.anthropic.com/v1"
            case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
            case .openAICompatible: "http://localhost:11434/v1"
            }
        }

        public var defaultModel: String {
            switch self {
            case .openAI: "gpt-5-mini"
            case .anthropic: "claude-sonnet-5-5"
            case .gemini: "gemini-2.5-flash"
            case .openAICompatible: "llama3.2"
            }
        }

        /// A local server (Ollama, LM Studio) usually has no key.
        public var needsKey: Bool { self != .openAICompatible }

        /// Where the provider hands out API keys, for the sheet's link; nil for a server of one's own.
        public var keyPage: URL? {
            switch self {
            case .openAI: URL(string: "https://platform.openai.com/api-keys")
            case .anthropic: URL(string: "https://console.anthropic.com/settings/keys")
            case .gemini: URL(string: "https://aistudio.google.com/apikey")
            case .openAICompatible: nil
            }
        }
    }

    public var id: UUID
    public var kind: Kind
    public var name: String
    public var baseURL: String
    public var model: String

    public init(id: UUID = UUID(), kind: Kind, name: String? = nil, baseURL: String? = nil, model: String? = nil) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.title
        self.baseURL = baseURL ?? kind.defaultBaseURL
        self.model = model ?? kind.defaultModel
    }

    /// The host the page goes to, for the line that says so.
    public var host: String { URL(string: baseURL)?.host ?? baseURL }

    /// Whether what it's sent stays on this Mac.
    public var isLocal: Bool {
        let h = host.lowercased()
        return h == "localhost" || h == "127.0.0.1" || h == "::1" || h.hasSuffix(".local")
    }
}

/// `ai-providers.json`: the providers and which model Page Chat uses (nil: the Mac's own).
public struct AIProviderList: Codable, Equatable, Sendable {
    public var providers: [AIProvider]
    public var selectedID: UUID?

    public init(providers: [AIProvider] = [], selectedID: UUID? = nil) {
        self.providers = providers
        self.selectedID = selectedID
    }

    /// The chosen provider; nil for the Mac's model, or when the chosen one was removed.
    public var selected: AIProvider? { selectedID.flatMap { id in providers.first { $0.id == id } } }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providers = try c.decodeIfPresent([AIProvider].self, forKey: .providers) ?? []
        selectedID = try c.decodeIfPresent(UUID.self, forKey: .selectedID)
    }
}

/// The HTTP side of a provider: the request for a streamed chat, and the text in each event.
public enum AIProviderAPI {
    public enum Failure: Error, Equatable, Sendable {
        case badURL
        case http(Int, String)
    }

    public static func request(_ provider: AIProvider, key: String?, system: String,
                               messages: [PageChat.Message], maxTokens: Int = 1_500) throws -> URLRequest {
        let base = provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = provider.kind == .anthropic ? "/messages" : "/chat/completions"
        guard let url = URL(string: base + path), url.scheme == "https" || url.scheme == "http" else { throw Failure.badURL }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 120
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let turns = messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        var body: [String: Any]
        switch provider.kind {
        case .anthropic:
            if let key, !key.isEmpty { r.setValue(key, forHTTPHeaderField: "x-api-key") }
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = ["model": provider.model, "system": system, "messages": turns, "max_tokens": maxTokens, "stream": true]
        case .openAI, .gemini, .openAICompatible:
            if let key, !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            body = ["model": provider.model, "messages": [["role": "system", "content": system]] + turns, "stream": true]
        }
        r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    /// The text one server-sent event adds to the answer: `data:` lines only, nil for the rest
    /// (`[DONE]`, pings, Anthropic's start and stop events).
    public static func delta(_ kind: AIProvider.Kind, line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        switch kind {
        case .anthropic:
            guard json["type"] as? String == "content_block_delta",
                  let d = json["delta"] as? [String: Any], d["type"] as? String == "text_delta" else { return nil }
            return d["text"] as? String
        case .openAI, .gemini, .openAICompatible:
            let choice = (json["choices"] as? [[String: Any]])?.first
            return (choice?["delta"] as? [String: Any])?["content"] as? String
        }
    }

    /// An error event's message in a stream (Anthropic's `error`, an OpenAI-style `error` object).
    public static func streamError(line: String) -> String? {
        guard line.hasPrefix("data:"), let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any] else { return nil }
        return error["message"] as? String ?? "The provider reported an error."
    }

    /// The message in an error response's body, else the start of the body.
    public static func errorMessage(status: Int, body: String) -> String {
        if let data = body.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let e = json["error"] as? [String: Any], let m = e["message"] as? String { return m }
            if let m = json["message"] as? String { return m }
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "HTTP \(status)" : "HTTP \(status): \(String(trimmed.prefix(200)))"
    }
}
