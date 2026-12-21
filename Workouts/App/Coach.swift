// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation
import SwiftData

/// The Coach's state: whose keys there are, which model answers, the saved review and the saved chats.
@MainActor @Observable
final class Coach {
    /// An answer on its way.
    struct Arriving: Equatable {
        let exchange: UUID
        var text = ""
    }

    /// The providers with a key in the Keychain.
    private(set) var providers: [CoachProvider] { didSet { setup.set(providers.map(\.rawValue), forKey: "coachKeys") } }
    /// The model that answers next, from any of them.
    private(set) var choice: ModelChoice? {
        didSet {
            setup.set(choice?.provider.rawValue, forKey: "coachProvider")
            Self.save(choice?.model, "coachModel", setup)
        }
    }
    /// What each provider said it offers, since the app was opened.
    private(set) var lists: [CoachProvider: [CoachModel]] = [:]

    private(set) var review: SavedReview? { didSet { Self.save(review, "coachReview", defaults) } }
    private(set) var isWriting = false
    private(set) var reviewError: String?

    /// The one asked last comes first.
    private(set) var chats: [Chat] = []
    /// The chat on screen. Nil is a new one, which begins with the review.
    var current: UUID?
    var currentChat: Chat? { chats.first { $0.id == current } }
    /// By chat.
    private(set) var arriving: [UUID: Arriving] = [:]

    @ObservationIgnored private var lastTry: Date? { didSet { defaults.set(lastTry, forKey: "coachLastTry") } }
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var answering: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let service: any CoachService
    @ObservationIgnored private let keys: KeyStore
    /// Which keys there are and which model was chosen. Kept with the keys, apart from what belongs to the log.
    @ObservationIgnored private let setup: UserDefaults
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let bodyMass: () async -> BodyMass?

    init(service: any CoachService, keys: KeyStore, setup: UserDefaults? = nil, defaults: UserDefaults, library: Library, settings: Settings,
         bodyMass: @escaping () async -> BodyMass? = { nil }) {
        self.service = service
        self.keys = keys
        let setup = setup ?? defaults
        self.setup = setup
        self.defaults = defaults
        self.library = library
        self.settings = settings
        self.bodyMass = bodyMass
        let chosen = setup.string(forKey: "coachProvider").flatMap(CoachProvider.init)
        // Before there could be several keys, the chosen provider was the one with a key.
        let known = setup.stringArray(forKey: "coachKeys")?.compactMap(CoachProvider.init) ?? [chosen].compactMap { $0 }
        // A backup restored to another iPhone brings the settings without the keys.
        providers = known.filter { !keys.lacks($0) }
        if let chosen, providers.contains(chosen), let model: CoachModel = Self.load("coachModel", setup) {
            choice = ModelChoice(provider: chosen, model: model)
        }
        review = Self.load("coachReview", defaults)
        lastTry = defaults.object(forKey: "coachLastTry") as? Date
        chats = (try? library.context.fetch(FetchDescriptor<Chat>(sortBy: [SortDescriptor(\.askedAt, order: .reverse)]))) ?? []
        // The Keychain outlives a deleted app. A key nobody remembers entering goes.
        for provider in CoachProvider.allCases where !providers.contains(provider) { keys.remove(provider) }
    }

    /// Turned on, with a key and a model: the Coach can write.
    var isReady: Bool { settings.coachIsOn && choice != nil }

    var hasRecentTraining: Bool {
        let first = library.today.adding(1 - CoachSummary.days)
        return library.history.sessions.contains { $0.day >= first }
    }

    // MARK: Setting up

    /// Tries the key by asking for the models it can use. Only a key that works is kept.
    func useKey(_ text: String, for provider: CoachProvider) async throws {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let models = try await service.models(provider, key: key)
        guard keys.save(key, for: provider) else { throw KeychainError() }
        lists[provider] = models
        providers = CoachProvider.allCases.filter { $0 == provider || providers.contains($0) }
        // The new key may not be allowed to use the model the old one was.
        if let choice, choice.provider == provider, !models.contains(where: { $0.id == choice.model.id }) { self.choice = nil }
    }

    /// Brings `lists` up to date for one provider.
    func loadModels(_ provider: CoachProvider) async throws {
        guard let key = keys.key(for: provider) else { throw KeychainError() }
        lists[provider] = try await service.models(provider, key: key)
    }

    func choose(_ model: CoachModel, from provider: CoachProvider) {
        guard providers.contains(provider) else { return }
        choice = ModelChoice(provider: provider, model: model)
    }

    /// The chats stay. The review goes with the last key.
    func removeKey(for provider: CoachProvider) {
        keys.remove(provider)
        providers.removeAll { $0 == provider }
        lists[provider] = nil
        if choice?.provider == provider {
            writing?.cancel()
            choice = nil
        }
        if providers.isEmpty {
            review = nil
            reviewError = nil
            lastTry = nil
        }
    }

    /// Drops what is being written, for when the Coach is turned off. The review stays due, and a question left without
    /// its answer can be asked again.
    func stop() {
        if isWriting {
            writing?.cancel()
            lastTry = nil
        }
        answering.values.forEach { $0.cancel() }
        answering = [:]
        arriving = [:]
    }

    private func access() -> CoachAccess? {
        guard let choice, let key = keys.key(for: choice.provider) else { return nil }
        return CoachAccess(provider: choice.provider, model: choice.model, key: key)
    }

    // MARK: What is sent

    /// What would be sent now. Nil unless the user turned it on and Apple Health has one.
    func bodyWeight() async -> BodyMass? { settings.sendsBodyWeight ? await bodyMass() : nil }

    private func summary() async -> String {
        let mass = await bodyWeight()
        // The weight lifted in pull-ups would give the body weight away.
        let history = settings.sendsBodyWeight ? library.history : History(library.history.sessions.map { $0.weighed(BodyWeights()) })
        return CoachSummary.text(history: history, catalog: library.catalog, log: library.dayLog, plans: library.openPlanNames,
                                 units: settings.units, bodyMass: mass)
    }

    // MARK: The review

    /// Called when the tab is opened. Writes at most once in seven days, and shows what it writes.
    func open() {
        guard isReady, hasRecentTraining, !isWriting, ReviewSchedule.isDue(lastTry: lastTry, now: library.now()) else { return }
        current = nil
        write()
    }

    /// Pulling to refresh always asks.
    func refresh() async {
        guard isReady, hasRecentTraining else { return }
        if !isWriting { write() }
        await writing?.value
    }

    private func write() {
        guard let access = access() else {
            reviewError = KeychainError().localizedDescription
            return
        }
        isWriting = true
        reviewError = nil
        lastTry = library.now()
        let week = library.today.week()[0]
        writing = Task {
            do {
                let new = try await service.review(access, summary: await summary())
                if !Task.isCancelled { review = SavedReview(writtenAt: library.now(), week: week, review: new.review, suggestions: new.suggestions) }
            } catch is CancellationError {
            } catch { if !Task.isCancelled { reviewError = error.localizedDescription } }
            isWriting = false
        }
    }

    // MARK: Workouts from a list

    /// Pictures are read on the phone. Only their text is sent.
    func workouts(typed: String, pictures: [Data]) async throws -> [WorkoutDraft] {
        guard settings.coachIsOn, let access = access() else { throw KeychainError() }
        var texts: [String] = []
        for picture in pictures { texts.append(try await PictureText.read(picture)) }
        let request = WorkoutImport.request(typed: typed, pictures: texts, catalog: library.catalog)
        let drafts = WorkoutImport.drafts(try await service.workouts(access, request: request), catalog: library.catalog)
        guard !drafts.isEmpty else { throw WorkoutImport.Problem.noExercises }
        return drafts
    }

    // MARK: Chats

    /// How many questions and answers a chat carries along.
    private static let memory = 20
    private static let reviewQuestion = "How was my week, and what should I do in the next session?"

    /// Starts a chat under the review. Its first question is also its name until the user changes it.
    func startChat(_ text: String) -> Chat? {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, isReady else { return nil }
        let chat = Chat(title: Chat.title(for: question), createdAt: library.now())
        chat.opening = review
        library.context.insert(chat)
        chats.insert(chat, at: 0)
        current = chat.id
        ask(question, in: chat)
        return chat
    }

    func ask(_ text: String, in chat: Chat) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, isReady, arriving[chat.id] == nil, let choice else { return }
        var earlier = Array(chat.exchanges.filter { !$0.isUnanswered }.suffix(Self.memory))
        // A question can be about the review, so it goes along as an answer like any other.
        if let opening = chat.opening { earlier.insert(Exchange(question: Self.reviewQuestion, answer: opening.text, model: ""), at: 0) }
        var exchange = Exchange(question: question, model: choice.model.name)
        let access = access()
        if access == nil { exchange.problem = KeychainError().localizedDescription }
        chat.exchanges.append(exchange)
        chat.askedAt = library.now()
        chats.sort { $0.askedAt > $1.askedAt }
        library.save()

        guard let access else { return }
        let id = chat.id
        arriving[id] = Arriving(exchange: exchange.id)
        answering[id] = Task {
            do {
                for try await text in service.answer(access, summary: await summary(), earlier: earlier, question: question) {
                    if !Task.isCancelled { arriving[id]?.text = text }
                }
            } catch { exchange.problem = error.localizedDescription }
            // A chat that was deleted in the meantime is not touched.
            guard !Task.isCancelled, let chat = chats.first(where: { $0.id == id }) else { return }
            exchange.answer = arriving[id]?.text ?? ""
            chat.exchanges = chat.exchanges.map { $0.id == exchange.id ? exchange : $0 }
            library.save()
            arriving[id] = nil
            answering[id] = nil
        }
    }

    /// Asks the last question once more, of the model chosen now.
    func askAgain(in chat: Chat) {
        guard isReady, arriving[chat.id] == nil, let last = chat.exchanges.last, last.isUnanswered else { return }
        chat.exchanges.removeLast()
        ask(last.question, in: chat)
    }

    /// An empty name changes nothing.
    func rename(_ chat: Chat, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        chat.title = name
        library.save()
    }

    func delete(_ chat: Chat) {
        let id = chat.id
        answering[id]?.cancel()
        answering[id] = nil
        arriving[id] = nil
        chats.removeAll { $0.id == id }
        if current == id { current = nil }
        library.context.delete(chat)
        library.save()
    }

    // MARK: Keeping

    private struct KeychainError: LocalizedError {
        var errorDescription: String? { String(localized: "Couldn't read your API key from the Keychain. Try adding it again in Profile.") }
    }

    private static func save(_ value: (some Encodable)?, _ key: String, _ defaults: UserDefaults) {
        if let value { defaults.set(try? JSONEncoder().encode(value), forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
