import DriftCore
import Foundation
import Testing

struct PageChatTests {
    private let page = PageChat.Page(title: "Kerning", url: "https://fonts.example/kerning",
                                     excerpt: .init(text: "Kerning adjusts the space between letters.", fraction: 1))

    @Test func explainUsesTheSelection() {
        #expect(PageChat.Action.explain.question(selection: "  optical kerning ").contains("“optical kerning”"))
        #expect(PageChat.Action.explain.question(selection: nil).hasPrefix("Explain what this page is about"))
        #expect(PageChat.Action.summarize.question(selection: "x") == "Summarize this page.")
    }

    @Test func promptHasPageHistoryAndQuestion() {
        let history = (1...6).flatMap { [PageChat.Message(role: .user, text: "q\($0)"), PageChat.Message(role: .assistant, text: "a\($0)")] }
        let p = PageChat.prompt(page: page, history: history, question: "and why?")
        #expect(p.hasPrefix("<webpage>\nURL: https://fonts.example/kerning\nTitle: Kerning"))
        #expect(p.contains("Kerning adjusts the space"))
        // The Mac's model sees the last four messages.
        #expect(!p.contains("q4") && p.contains("q5") && p.contains("Assistant: a6"))
        #expect(p.hasSuffix("User: and why?"))
    }

    @Test func partialPageSaysSo() {
        let long = PageChat.Page(title: nil, url: nil, excerpt: .init(text: "Part", fraction: 0.4), selection: "picked")
        let c = PageChat.context(long)
        #expect(c.contains("I read 40% of it"))
        #expect(c.hasSuffix("<selection>picked</selection>"))
    }

    @Test func conversationStartsWithTheUserAndCarriesThePage() {
        let history = [PageChat.Message(role: .assistant, text: "hello"), .init(role: .user, text: "q1"), .init(role: .assistant, text: "a1")]
        let c = PageChat.conversation(page: page, history: history, question: "q2")
        #expect(c.map(\.role) == [.user, .assistant, .user])
        #expect(c[0].text.hasPrefix("<webpage>") && c[0].text.hasSuffix("\n\nq1"))
        #expect(c[2].text == "q2")
        // No history: the question itself carries the page.
        let first = PageChat.conversation(page: page, history: [], question: "q")
        #expect(first.count == 1 && first[0].text.hasPrefix("<webpage>") && first[0].text.hasSuffix("\n\nq"))
    }

    @Test func budgets() {
        #expect(PageChat.budget(onDevice: true) == AskOnPage.budget)
        #expect(PageChat.budget(onDevice: false) > 50_000)
    }
}

struct AIProviderTests {
    @Test func listRoundTripsAndSelects() throws {
        let a = AIProvider(kind: .anthropic, name: "Work")
        let list = AIProviderList(providers: [a, AIProvider(kind: .openAICompatible)], selectedID: a.id)
        let data = try JSONEncoder().encode(list)
        let back = try JSONDecoder().decode(AIProviderList.self, from: data)
        #expect(back == list)
        #expect(back.selected?.name == "Work")
        #expect(AIProviderList(providers: [], selectedID: a.id).selected == nil)
        // An empty file is the Mac's model alone.
        #expect(try JSONDecoder().decode(AIProviderList.self, from: Data("{}".utf8)) == AIProviderList())
    }

    @Test func localServersAreLocal() {
        #expect(AIProvider(kind: .openAICompatible).isLocal)
        #expect(!AIProvider(kind: .openAI).isLocal)
        #expect(AIProvider(kind: .anthropic).host == "api.anthropic.com")
    }

    @Test func openAIRequest() throws {
        let p = AIProvider(kind: .openAI, baseURL: "https://api.openai.com/v1/", model: "m")
        let r = try AIProviderAPI.request(p, key: "sk", system: "sys", messages: [.init(role: .user, text: "hi")])
        #expect(r.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer sk")
        let body = try #require(try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "m" && body["stream"] as? Bool == true)
        let msgs = try #require(body["messages"] as? [[String: String]])
        #expect(msgs == [["role": "system", "content": "sys"], ["role": "user", "content": "hi"]])
    }

    @Test func anthropicRequest() throws {
        let p = AIProvider(kind: .anthropic, model: "m")
        let r = try AIProviderAPI.request(p, key: "k", system: "sys", messages: [.init(role: .user, text: "hi")])
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(r.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let body = try #require(try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])
        #expect(body["system"] as? String == "sys" && body["max_tokens"] as? Int == 1_500)
    }

    /// Google Gemini as its own provider: Google's OpenAI-compatible endpoint, a key, and the
    /// same request and stream as OpenAI's.
    @Test func geminiIsBuiltIn() throws {
        let p = AIProvider(kind: .gemini)
        #expect(p.name == "Google Gemini" && p.host == "generativelanguage.googleapis.com" && !p.isLocal)
        #expect(p.kind.needsKey && p.kind.keyPage?.host == "aistudio.google.com")
        #expect(AIProvider.Kind.allCases == [.openAI, .anthropic, .gemini, .openAICompatible])
        let r = try AIProviderAPI.request(AIProvider(kind: .gemini, model: "gemini-test"), key: "AIza",
                                          system: "sys", messages: [.init(role: .user, text: "hi")])
        #expect(r.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer AIza")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == nil)
        let body = try #require(try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "gemini-test" && body["stream"] as? Bool == true)
        let msgs = try #require(body["messages"] as? [[String: String]])
        #expect(msgs == [["role": "system", "content": "sys"], ["role": "user", "content": "hi"]])
        // Gemini's stream is OpenAI's shape.
        #expect(AIProviderAPI.delta(.gemini, line: #"data: {"choices":[{"delta":{"content":"Hi","role":"assistant"},"index":0}]}"#) == "Hi")
        #expect(AIProviderAPI.delta(.gemini, line: "data: [DONE]") == nil)
        // A saved Gemini provider comes back as one.
        let list = AIProviderList(providers: [p], selectedID: p.id)
        #expect(try JSONDecoder().decode(AIProviderList.self, from: JSONEncoder().encode(list)).selected?.kind == .gemini)
    }

    @Test func badURLIsRefused() {
        #expect(throws: AIProviderAPI.Failure.badURL) {
            try AIProviderAPI.request(AIProvider(kind: .openAI, baseURL: "ftp://x"), key: nil, system: "", messages: [])
        }
    }

    @Test func streamDeltas() {
        #expect(AIProviderAPI.delta(.openAI, line: #"data: {"choices":[{"delta":{"content":"Hel"}}]}"#) == "Hel")
        #expect(AIProviderAPI.delta(.openAI, line: "data: [DONE]") == nil)
        #expect(AIProviderAPI.delta(.openAI, line: ": ping") == nil)
        #expect(AIProviderAPI.delta(.anthropic, line: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lo"}}"#) == "lo")
        #expect(AIProviderAPI.delta(.anthropic, line: #"data: {"type":"message_start","message":{}}"#) == nil)
        #expect(AIProviderAPI.streamError(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#) == "Overloaded")
    }

    @Test func errorMessages() {
        #expect(AIProviderAPI.errorMessage(status: 401, body: #"{"error":{"message":"Invalid API key"}}"#) == "Invalid API key")
        #expect(AIProviderAPI.errorMessage(status: 500, body: "") == "HTTP 500")
    }
}
