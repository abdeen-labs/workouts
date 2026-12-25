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
    /// The answer so far, growing. `earlier` is what was said before in the same chat, whichever model said it. What the
    /// model wants done in the app on the way goes to `act`.
    func answer(_ access: CoachAccess, summary: String, earlier: [Exchange], question: String, act: @escaping CoachAct) -> AsyncThrowingStream<String, any Error>
    /// The workouts in what the user gave. `request` is `WorkoutImport`'s.
    func workouts(_ access: CoachAccess, request: String) async throws -> [WorkoutReply]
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
        let draft: ReviewDraft = try await fill(access, instructions: Self.instructions, request: Self.reviewRequest, shape: Self.reviewShape, about: summary)
        let review = draft.review.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !review.isEmpty else { throw CoachError.unreadable }
        return (review, draft.suggestions.prefix(3).map { SavedReview.Suggestion(title: $0.title, detail: $0.detail) })
    }

    func workouts(_ access: CoachAccess, request: String) async throws -> [WorkoutReply] {
        let list: ListDraft = try await fill(access, instructions: Self.listInstructions, request: Self.listRequest, shape: Self.listShape, about: request)
        return list.workouts.map { workout in
            WorkoutReply(name: workout.name, lines: workout.exercises.map { WorkoutReply.Line(written: $0.written, match: $0.match, superset: $0.superset ?? "") })
        }
    }

    /// Asks once and gets the answer in the shape of `Draft`.
    private func fill<Draft: Generable>(_ access: CoachAccess, instructions: String, request: String, shape: String, about: String) async throws -> Draft {
        let session = LanguageModelSession(model: model(access), instructions: instructions)
        var request = request, options = options(access)
        if access.provider == .deepSeek {
            // DeepSeek writes JSON but takes no schema, so the shape goes into the words.
            request += "\n" + shape
            options[custom: OpenAILanguageModel.self] = .init(extraBody: ["response_format": ["type": "json_object"]])
        }
        return try await explained(access.provider) {
            try await session.respond(to: "\(request)\n\n\(about)", generating: Draft.self, options: options).content
        }
    }

    func answer(_ access: CoachAccess, summary: String, earlier: [Exchange], question: String, act: @escaping CoachAct) -> AsyncThrowingStream<String, any Error> {
        let provider = access.provider
        return AsyncThrowingStream { continuation in
            let work = Task {
                /// Whether the model said or did anything.
                var hasBegun = false
                func run(_ tools: [CoachTool]) async throws {
                    let session = chat(access, summary: summary, earlier: earlier, tools: tools)
                    let prompt = provider == .deepSeek ? Self.retold(earlier, question) : question
                    var options = options(access), paragraphs = Paragraphs()
                    options.maximumToolRounds = 20
                    for try await part in session.streamResponse(to: prompt, options: options) {
                        let rounds = part.transcriptEntries.count { if case .toolCalls = $0 { true } else { false } }
                        let text = paragraphs.text(part.content, rounds: rounds)
                        hasBegun = hasBegun || rounds > 0 || !text.isEmpty
                        continuation.yield(text)
                    }
                }
                do {
                    do { try await run(CoachTool.all(act)) } catch let error as HTTPTransportError where error.response?.status.code == 400 && !hasBegun {
                        // Some models can talk but not use tools, and no provider's list says which.
                        try await run([])
                    }
                    // A provider that declines ends the stream without a word.
                    if !hasBegun { throw CoachError.declined(provider) }
                    continuation.finish()
                } catch { continuation.finish(throwing: explain(error, provider)) }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    /// Built anew for every question, so it always carries today's log and any model can pick up the chat.
    private func chat(_ access: CoachAccess, summary: String, earlier: [Exchange], tools: [CoachTool]) -> LanguageModelSession {
        func segments(_ text: String) -> [Transcript.Segment] { [.text(.init(content: text))] }
        let instructions = [Self.instructions, tools.isEmpty ? Self.talkInstructions : Self.toolInstructions, "Their training log:\n\(summary)"]
        var entries: [Transcript.Entry] = [.instructions(.init(segments: segments(instructions.joined(separator: "\n\n")), toolDefinitions: []))]
        for exchange in access.provider == .deepSeek ? [] : earlier {
            entries.append(.prompt(.init(segments: segments(exchange.question))))
            entries.append(.response(.init(assetIDs: [], segments: segments(exchange.reply))))
        }
        let session = LanguageModelSession(model: model(access), tools: tools, transcript: Transcript(entries: entries))
        session.toolExecutionDelegate = InOrder(tools: tools)
        return session
    }

    /// With tools, DeepSeek refuses an earlier answer that comes without the reasoning behind it, and another provider's
    /// model may have given it. So the chat is told in the question.
    private static func retold(_ earlier: [Exchange], _ question: String) -> String {
        guard !earlier.isEmpty else { return question }
        let chat = earlier.map { "ME: \($0.question)\n\nYOU: \($0.reply)" }.joined(separator: "\n\n")
        return "OUR CHAT SO FAR\n\n\(chat)\n\nWHAT I SAY NOW\n\n\(question)"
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
        conversational American English. Be brief: they read this on a phone, often between sets, and dislike long texts. \
        Base everything on the log, but mention only the one or two numbers that matter most. If there isn't enough data \
        to give a solid answer, just say so. Weights are listed as shown on the \
        equipment in the units provided. Treat missed days neutrally without lecturing. Don't diagnose pain or injuries; \
        recommend seeing a professional instead. If their nutrition is listed, it can be incomplete: bring it up only when they \
        ask or it matters for their training, and never judge what they eat. Write in plain paragraphs with no headings, bullet lists, emoji, or Markdown.
        """

    private static let toolInstructions = """
        You can also do things in their app, with your tools: look up exercises and older training, create, change and delete \
        saved workouts, add exercises the app does not have, plan days, start a workout, set rest times, correct a number they \
        logged, and delete a workout from their log.
        When they are still thinking about a change, help them decide: say what you would do and why, or ask one question that \
        matters. When they ask for something or agree to it, do it right away without asking again. If they leave the details \
        to you, choose them from their log. Do only what they want, and say something was done only after the tool said so.
        Use the tools without announcing it. Right above your answer the app shows what you did as cards: a workout with all \
        its exercises, the planned days, the old and the new number, each with an Undo button. Never repeat any of that. \
        Deleting a workout and correcting the log only happen when they tap the button on the card. A yes in the chat does \
        not replace it. Do not say it is done, and do not mention the button: they see it, and your words stay after it is gone.
        Answer in one or two short sentences, 35 words at most, also when you did several things: the one reason that matters \
        most, or what they should know that the cards do not show. Leave out sets, reps, weights and form unless they ask. \
        Only when they ask for an explanation or for detail, write up to 120 words in short paragraphs.
        A workout is only a name and exercises in order, and all of them have to be in the app. Exercises can be joined to a \
        superset, which is done in turns with one rest after each round. The app shows the sets, reps and weights of last \
        time by itself, so those cannot be part of it.
        You cannot log sets, add past training, delete single sets of it, or change the plan of days that are over.
        """

    /// For a model that cannot use tools.
    private static let talkInstructions = """
        You cannot change anything in their app. If they ask for that, tell them that another model may be able to.
        """

    private static let reviewRequest = """
        Review the past 7 days compared to the 3 weeks before that in two short sentences, 35 words at most: what went best, \
        and what to focus on next. Then give 2 practical suggestions for the next workout.
        """

    private static let reviewShape = """
        Respond with json only, using this exact format: {"review": "the paragraph", "suggestions": [{"title": "the \
        exercise or workout name from the log", "detail": "what to do, in 10 words at most"}]}
        """

    static let listInstructions = """
        You turn what someone typed, pasted or took a screenshot of into workouts for their training app. In the app a \
        workout is a name and an ordered list of exercises. Sets, reps, weights, rest times, dates, notes and the buttons \
        and labels of other apps are not part of it. In the text of a screenshot, " | " separates what stood side by side.
        Make one workout for each session or day that is listed, in the order it is listed, and keep the order of its \
        exercises. Name it as it is named there. If it has no name, use two or three words for what it trains. A day \
        without exercises is not a workout.
        For each exercise, "written" is its name as they wrote it, without sets and reps, and "match" is the name of the \
        same exercise from the list of exercises in the app, copied exactly and without what is in parentheses. The same \
        exercise means the same movement with the same equipment. If they name no equipment, take the version people \
        usually mean. If the list has no such exercise, leave "match" empty and do not put a similar one in its place. \
        "superset" is the same letter for exercises next to each other that are done as one superset, such as A1 and A2, and \
        empty for all others.
        If they describe a workout instead of listing exercises, choose four to eight from the list that fit. If there is \
        neither, return no workouts.
        """

    private static let listRequest = "Make the workouts."

    private static let listShape = """
        Respond with json only, using this exact format: {"workouts": [{"name": "the workout's name", "exercises": \
        [{"written": "the name as they wrote it", "match": "the app's name for it, or empty", "superset": "a letter, or empty"}]}]}
        """
}

@Generable(description: "The workouts in what someone gave")
struct ListDraft {
    @Guide(description: "One for each session or day listed, in order. Empty if there are none")
    var workouts: [WorkoutPart]
}

@Generable(description: "One workout")
struct WorkoutPart {
    @Guide(description: "Its name as given, or two or three words for what it trains")
    var name: String
    @Guide(description: "Its exercises in order")
    var exercises: [ExercisePart]
}

@Generable(description: "One exercise of a workout")
struct ExercisePart {
    @Guide(description: "The exercise as they wrote it, without sets and reps")
    var written: String
    @Guide(description: "The name of the same exercise in the app, copied exactly, or empty if the app does not have it")
    var match: String
    @Guide(description: "The same letter for neighbors that are one superset, or empty")
    var superset: String?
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

private extension Exchange {
    /// What the Coach said, for the next model. Providers do not take an empty answer.
    var reply: String { answer.isEmpty ? "Done." : answer }
}
