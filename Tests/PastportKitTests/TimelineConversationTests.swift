import Foundation
import FoundationModels
import Synchronization
import Testing
@testable import PastportKit

/// A `LanguageModel` that plays canned replies in order, one per turn, and records each request's transcript.
private struct ScriptedModel: LanguageModel {
    final class Log: Sendable {
        private let storage = Mutex<[Transcript]>([])
        func append(_ transcript: Transcript) { storage.withLock { $0.append(transcript) } }
        var transcripts: [Transcript] { storage.withLock { $0 } }
    }

    let replies: [String]
    let log = Log()
    private let identity = UUID()

    init(_ replies: [String]) { self.replies = replies }

    var requests: [Transcript] { log.transcripts }
    var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.toolCalling, .guidedGeneration]) }
    var executorConfiguration: UUID { identity }

    struct Executor: LanguageModelExecutor {
        typealias Model = ScriptedModel
        init(configuration: UUID) {}

        func respond(to request: LanguageModelExecutorGenerationRequest, model: ScriptedModel,
                     streamingInto channel: LanguageModelExecutorGenerationChannel) async throws {
            model.log.append(request.transcript)
            let turn = request.transcript.filter { if case .response = $0 { true } else { false } }.count
            await channel.send(.response(entryID: UUID().uuidString, action: .appendText(model.replies[turn], tokenCount: 0)))
        }
    }
}

private func prompts(_ transcript: Transcript) -> [String] {
    transcript.compactMap { entry in
        guard case .prompt(let prompt) = entry else { return nil }
        return prompt.segments.map { if case .text(let text) = $0 { text.content } else { "" } }.joined()
    }
}

private func reply(_ text: String) -> String { #"{"answer": "\#(text)", "evidenceKinds": []}"# }

private func answer(_ answerer: FoundationTimelineAnswerer, _ question: String) async throws -> [TimelineAnswerProgress] {
    var all: [TimelineAnswerProgress] = []
    for try await progress in answerer.answer(question, evidence: TimelineEvidence(
        window: "this week", photoEvents: [], screenshots: [], historyAvailable: false)) { all.append(progress) }
    return all
}

@Suite("Timeline conversation")
struct TimelineConversationTests {
    @Test("a follow-up question sees the earlier turn in the same session")
    func secondQuestionSeesTheFirst() async throws {
        let model = ScriptedModel([reply("You added no screenshots this week."), reply("I don't know which trip you mean.")])
        let answerer = FoundationTimelineAnswerer(model: model, availability: { .available })
        let session = answerer.session

        _ = try await answer(answerer, "What did I add this week?")
        let second = try await answer(answerer, "And the trip?")

        #expect(answerer.session === session)
        #expect(model.requests.count == 2)
        #expect(prompts(model.requests[1]) == ["What did I add this week?", "And the trip?"])
        #expect(second.last?.text == "I don't know which trip you mean.")
    }

    @Test("reset starts a new conversation")
    func resetForgetsEarlierTurns() async throws {
        let model = ScriptedModel([reply("You added no screenshots."), reply("I don't know.")])
        let answerer = FoundationTimelineAnswerer(model: model, availability: { .available })

        _ = try await answer(answerer, "What did I add?")
        answerer.reset()
        _ = try await answer(answerer, "What about photos?")

        #expect(prompts(model.requests[1]) == ["What about photos?"])
    }
}
