// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import AnyLanguageModel
import Foundation

/// Which model answers, and with whose key.
struct CoachAccess: Sendable {
    var provider: CoachProvider
    var model: CoachModel
    var key: String
}

/// Everything the Coach asks of the network. Tests and demos bring their own.
protocol CoachService: Sendable {
    func models(_ provider: CoachProvider, key: String) async throws -> [CoachModel]
    func review(_ access: CoachAccess, summary: String) async throws -> (review: String, suggestions: [SavedReview.Suggestion])
    /// The answer so far, growing. `earlier` is what was said before in the same chat, whichever model said it.
    func answer(_ access: CoachAccess, summary: String, earlier: [Exchange], question: String) -> AsyncThrowingStream<String, any Error>
}

/// The real thing. Hugging Face's AnyLanguageModel speaks to all four providers.
struct ProviderService: CoachService {
    /// Keeps no cookies and writes no answers to disk.
    static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        // A model can think for minutes before its first word.
        setup.timeoutIntervalForRequest = 300
        setup.httpShouldSetCookies = false
        return URLSession(configuration: setup)
    }()

    var transport: any HTTPTransport = Self.session

    func models(_ provider: CoachProvider, key: String) async throws -> [CoachModel] {
        try await explained(provider) { try await ModelList.fetch(provider, key: key, over: Self.session) }
    }

    func review(_ access: CoachAccess, summary: String) async throws -> (review: String, suggestions: [SavedReview.Suggestion]) {
        let session = LanguageModelSession(model: model(access), instructions: Self.instructions)
        var request = Self.reviewRequest, options = options(access)
        if access.provider == .deepSeek {
            // DeepSeek writes JSON but takes no schema, so the shape goes into the words.
            request += "\n" + Self.reviewShape
            options[custom: OpenAILanguageModel.self] = .init(extraBody: ["response_format": ["type": "json_object"]])
        }
        let draft = try await explained(access.provider) {
            try await session.respond(to: "\(request)\n\n\(summary)", generating: ReviewDraft.self, options: options).content
        }
        let review = draft.review.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !review.isEmpty else { throw CoachError.unreadable }
        return (review, draft.suggestions.prefix(3).map { SavedReview.Suggestion(title: $0.title, detail: $0.detail) })
    }

    func answer(_ access: CoachAccess, summary: String, earlier: [Exchange], question: String) -> AsyncThrowingStream<String, any Error> {
        func segments(_ text: String) -> [Transcript.Segment] { [.text(.init(content: text))] }
        // Built anew for every question, so it always carries today's log and any model can pick up the chat.
        var entries: [Transcript.Entry] = [
            .instructions(.init(segments: segments("\(Self.instructions)\n\nTheir training log:\n\(summary)"), toolDefinitions: [])),
        ]
        for exchange in earlier {
            entries.append(.prompt(.init(segments: segments(exchange.question))))
            entries.append(.response(.init(assetIDs: [], segments: segments(exchange.answer))))
        }
        let session = LanguageModelSession(model: model(access), transcript: Transcript(entries: entries))
        let options = options(access), provider = access.provider
        return AsyncThrowingStream { continuation in
            let work = Task {
                do {
                    var text = ""
                    for try await part in session.streamResponse(to: question, options: options) {
                        text = part.content
                        continuation.yield(text)
                    }
                    // A provider that declines ends the stream without a word.
                    if text.isEmpty { throw CoachError.declined(provider) }
                    continuation.finish()
                } catch { continuation.finish(throwing: explain(error, provider)) }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private func model(_ access: CoachAccess) -> any LanguageModel {
        let key = access.key, id = access.model.id
        switch access.provider {
        case .anthropic: return AnthropicLanguageModel(apiKey: key, model: id, transport: transport)
        case .openAI: return OpenAILanguageModel(apiKey: key, model: id, apiVariant: .responses, transport: transport)
        case .google: return GeminiLanguageModel(apiKey: key, model: id, transport: transport)
        case .deepSeek:
            return OpenAILanguageModel(baseURL: URL(string: "https://api.deepseek.com/")!, apiKey: key, model: id, apiVariant: .chatCompletions, transport: transport)
        }
    }

    private func options(_ access: CoachAccess) -> GenerationOptions {
        // Thinking counts toward the limit, so it is roomy, but never more than the model allows. A provider that
        // does not say what its models allow is left to its own default, except Anthropic, which needs a number.
        let most: Int? = switch access.provider {
        case .anthropic: access.model.maxOutput.map { min($0, 16_000) } ?? 4_096
        case .google: access.model.maxOutput.map { min($0, 16_000) }
        case .openAI, .deepSeek: nil
        }
        var options = GenerationOptions(maximumResponseTokens: most)
        // OpenAI keeps answers for thirty days unless told not to.
        if access.provider == .openAI { options[custom: OpenAILanguageModel.self] = .init(store: false) }
        return options
    }

    private static let instructions = """
        You are a training coach reviewing one person's workout log. Write to them directly as "you" in natural, \
        conversational American English. Base everything on the log and reference specific exercises, numbers, and dates \
        from it. If there isn't enough data to give a solid answer, just say so. Weights are listed as shown on the \
        equipment in the units provided. Treat missed days neutrally without lecturing. Don't diagnose pain or injuries; \
        recommend seeing a professional instead. Write in plain paragraphs with no headings, bullet lists, emoji, or Markdown.
        """

    private static let reviewRequest = """
        Review the past 7 days compared to the 3 weeks before that in one paragraph of 3 to 5 sentences, covering what \
        went well, what fell behind, and what to focus on next. Then give 2 or 3 practical suggestions for the next workout.
        """

    private static let reviewShape = """
        Respond with json only, using this exact format: {"review": "the paragraph", "suggestions": [{"title": "the \
        exercise or workout name from the log", "detail": "one short sentence explaining what to do"}]}
        """
}

@Generable(description: "A review of a week of training")
struct ReviewDraft {
    @Guide(description: "One paragraph of three to five sentences")
    var review: String
    @Guide(description: "Two or three suggestions for the next session, most useful first")
    var suggestions: [SuggestionDraft]
}

@Generable(description: "One thing to do in the next session")
struct SuggestionDraft {
    @Guide(description: "The exercise or workout it is about, as the log names it")
    var title: String
    @Guide(description: "One short sentence that says what to do")
    var detail: String
}

private func explained<T>(_ provider: CoachProvider, _ work: () async throws -> T) async throws -> T {
    do { return try await work() } catch { throw explain(error, provider) }
}

private func explain(_ error: any Error, _ provider: CoachProvider) -> any Error {
    switch error {
    case is CoachError, is CancellationError: return error
    case let error as URLError:
        return error.code == .cancelled ? CancellationError() : CoachError.offline
    case let error as HTTPTransportError:
        guard let status = error.response?.status.code else { return CoachError.unreadable }
        // A stream can fail after it has begun with a good status.
        return status == 200 ? CoachError.unreadable : CoachError.refused(provider, status: status)
    case LanguageModelSession.GenerationError.refusal: return CoachError.declined(provider)
    default: return CoachError.unreadable
    }
}
