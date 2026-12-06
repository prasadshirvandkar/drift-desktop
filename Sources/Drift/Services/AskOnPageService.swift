import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ask on Page on the Mac's own Apple Intelligence model: the page's text and the question go to
/// FoundationModels and nowhere else.
@MainActor
enum AskOnPageService {
    static var isAvailable: Bool { TidyTabsService.fakeModel || TidyTabsService.shared.modelAvailable }

    /// Streams the answer into `partial`; returns the last one, nil when the model failed.
    static func ask(question: String, title: String?, url: String?, excerpt: AskOnPage.Excerpt, history: [AskOnPage.Turn],
                    partial: (AskOnPage.Answer) -> Void) async -> AskOnPage.Answer? {
        if TidyTabsService.fakeModel {
            let answer = AskOnPage.fakeAnswer(page: excerpt.text, question: question)
            try? await Task.sleep(for: .seconds(0.3))
            partial(AskOnPage.Answer(quotes: answer.quotes, answer: ""))
            try? await Task.sleep(for: .seconds(0.3))
            return answer
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let prompt = AskOnPage.prompt(question: question, title: title, url: url, excerpt: excerpt, history: history)
            do {
                let session = LanguageModelSession(instructions: AskOnPage.instructions)
                let stream = session.streamResponse(to: prompt, generating: PageAnswer.self, options: GenerationOptions(samplingMode: .greedy))
                var last: AskOnPage.Answer?
                for try await snapshot in stream {
                    if Task.isCancelled { return nil }
                    let answer = AskOnPage.Answer(quotes: snapshot.content.quotes ?? [],
                                                  answer: snapshot.content.answer ?? "")
                    last = answer
                    partial(answer)
                }
                return last
            } catch {
                DriftLog.note("Ask on Page: the model failed: \(error)")
                return nil
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@Generable
struct PageAnswer {
    @Guide(description: "One or two short sentences copied word for word from the page that answer the question. Empty when the page doesn't say.", .maximumCount(2))
    var quotes: [String]
    @Guide(description: "The answer in one to three plain sentences.")
    var answer: String
}
#endif
