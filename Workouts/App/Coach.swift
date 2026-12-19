// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation

/// The Coach tab's state: whose key, which model, the saved review, and the questions asked since the app opened.
@MainActor @Observable
final class Coach {
    struct Exchange: Identifiable, Equatable {
        let id = UUID()
        let question: String
        var answer = ""
        var error: String?
        var isAnswering = true
    }

    /// Set once a key for it is in the Keychain.
    private(set) var provider: CoachProvider? { didSet { defaults.set(provider?.rawValue, forKey: "coachProvider") } }
    private(set) var model: CoachModel? { didSet { save(model, "coachModel") } }
    private(set) var review: SavedReview? { didSet { save(review, "coachReview") } }
    private(set) var isWriting = false
    private(set) var reviewError: String?
    private(set) var exchanges: [Exchange] = []

    @ObservationIgnored private var lastTry: Date? { didSet { defaults.set(lastTry, forKey: "coachLastTry") } }
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var answering: Task<Void, Never>?
    @ObservationIgnored private var conversation: (any CoachConversation)?
    @ObservationIgnored private let service: any CoachService
    @ObservationIgnored private let keys: KeyStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let settings: Settings

    init(service: any CoachService, keys: KeyStore, defaults: UserDefaults, library: Library, settings: Settings) {
        self.service = service
        self.keys = keys
        self.defaults = defaults
        self.library = library
        self.settings = settings
        provider = defaults.string(forKey: "coachProvider").flatMap(CoachProvider.init)
        model = Self.load("coachModel", defaults)
        review = Self.load("coachReview", defaults)
        lastTry = defaults.object(forKey: "coachLastTry") as? Date
        // The Keychain outlives a deleted app. A key nobody remembers entering goes.
        if provider == nil { keys.removeAll() }
    }

    /// A key and a model: the Coach can write.
    var isReady: Bool { provider != nil && model != nil }

    var hasRecentTraining: Bool {
        let first = library.today.adding(1 - CoachSummary.days)
        return library.history.sessions.contains { $0.day >= first }
    }

    // MARK: Setting up

    /// Tries the key by asking for the models it can use. Only a key that works is kept.
    func useKey(_ text: String, for provider: CoachProvider) async throws -> [CoachModel] {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let models = try await service.models(provider, key: key)
        guard keys.save(key, for: provider) else { throw KeychainError() }
        if provider != self.provider || !models.contains(where: { $0.id == model?.id }) { model = nil }
        self.provider = provider
        forgetConversation()
        return models
    }

    func models() async throws -> [CoachModel] {
        guard let provider else { return [] }
        guard let key = keys.key(for: provider) else { throw KeychainError() }
        return try await service.models(provider, key: key)
    }

    func choose(_ model: CoachModel) {
        guard model != self.model else { return }
        self.model = model
        forgetConversation()
    }

    /// Also forgets what the provider wrote.
    func removeKey() {
        writing?.cancel()
        keys.removeAll()
        provider = nil
        model = nil
        review = nil
        reviewError = nil
        lastTry = nil
        forgetConversation()
    }

    private func forgetConversation() {
        answering?.cancel()
        conversation = nil
        exchanges = []
    }

    // MARK: The review

    /// Called when the tab is opened. Writes at most once in seven days.
    func open() {
        guard isReady, hasRecentTraining, !isWriting, ReviewSchedule.isDue(lastTry: lastTry, now: library.now()) else { return }
        write()
    }

    /// Pulling to refresh always asks.
    func refresh() async {
        guard isReady, hasRecentTraining else { return }
        if !isWriting { write() }
        await writing?.value
    }

    private func write() {
        guard let access = access() else { return }
        isWriting = true
        reviewError = nil
        lastTry = library.now()
        let summary = summary(), week = library.today.week()[0]
        writing = Task {
            do {
                let new = try await service.review(access, summary: summary)
                if !Task.isCancelled { review = SavedReview(writtenAt: library.now(), week: week, review: new.review, suggestions: new.suggestions) }
            } catch is CancellationError {
            } catch { if !Task.isCancelled { reviewError = error.localizedDescription } }
            isWriting = false
        }
    }

    private func access() -> CoachAccess? {
        guard let provider, let model else { return nil }
        guard let key = keys.key(for: provider) else {
            reviewError = KeychainError().localizedDescription
            return nil
        }
        return CoachAccess(provider: provider, model: model, key: key)
    }

    private func summary() -> String {
        CoachSummary.text(history: library.history, catalog: library.catalog, log: library.dayLog, plans: library.openPlanNames, units: settings.units)
    }

    // MARK: Questions

    var isAnswering: Bool { exchanges.last?.isAnswering == true }

    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering, let access = access() else { return }
        let talk = conversation ?? service.conversation(access, summary: summary())
        conversation = talk
        let exchange = Exchange(question: question)
        exchanges.append(exchange)
        answering = Task {
            do {
                for try await text in talk.ask(question) { update(exchange.id) { $0.answer = text } }
                update(exchange.id) { $0.isAnswering = false }
            } catch is CancellationError {
            } catch {
                update(exchange.id) { $0.isAnswering = false; $0.error = error.localizedDescription }
                // What the failed turn left behind is not worth building on.
                conversation = nil
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout Exchange) -> Void) {
        guard let i = exchanges.firstIndex(where: { $0.id == id }) else { return }
        change(&exchanges[i])
    }

    // MARK: Keeping

    private struct KeychainError: LocalizedError {
        var errorDescription: String? { String(localized: "The API key could not be read from the Keychain. Add it again in Profile.") }
    }

    private func save(_ value: (some Encodable)?, _ key: String) {
        if let value { defaults.set(try? JSONEncoder().encode(value), forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
