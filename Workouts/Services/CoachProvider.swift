// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

enum CoachProvider: String, Codable, Sendable, CaseIterable, Identifiable {
    case anthropic, openAI, google, deepSeek

    var id: String { rawValue }

    var name: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAI: "OpenAI"
        case .google: "Google"
        case .deepSeek: "DeepSeek"
        }
    }

    /// Where the user makes a key.
    var keyPage: String {
        switch self {
        case .anthropic: "platform.claude.com"
        case .openAI: "platform.openai.com"
        case .google: "aistudio.google.com"
        case .deepSeek: "platform.deepseek.com"
        }
    }
}

struct CoachModel: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var name: String
    /// The most the model can write in one answer, when the provider says.
    var maxOutput: Int?
}

/// The model that answers, and whose it is.
struct ModelChoice: Sendable, Equatable {
    var provider: CoachProvider
    var model: CoachModel
}

/// Asks a provider which models the user's key can use. The chat library does not list models, so this is the one
/// request the app makes itself.
enum ModelList {
    static func fetch(_ provider: CoachProvider, key: String, over session: URLSession) async throws -> [CoachModel] {
        var models: [CoachModel] = [], page: String?
        // Every provider answers in one or two pages. The limit only stops a server that never ends.
        for _ in 0..<10 {
            let (data, response) = try await session.data(for: request(provider, key: key, page: page))
            guard let status = (response as? HTTPURLResponse)?.statusCode else { throw CoachError.unreadable }
            guard status == 200 else { throw CoachError.refused(provider, status: status) }
            let answer = try parse(provider, data)
            models += answer.models
            page = answer.next
            if page == nil { break }
        }
        guard !models.isEmpty else { throw CoachError.noModels(provider) }
        return models
    }

    /// The key always travels in a header, never in the address.
    static func request(_ provider: CoachProvider, key: String, page: String? = nil) -> URLRequest {
        var address: URLComponents
        switch provider {
        case .anthropic:
            address = URLComponents(string: "https://api.anthropic.com/v1/models")!
            address.queryItems = [URLQueryItem(name: "limit", value: "1000")] + (page.map { [URLQueryItem(name: "after_id", value: $0)] } ?? [])
        case .openAI:
            address = URLComponents(string: "https://api.openai.com/v1/models")!
        case .google:
            address = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models")!
            address.queryItems = [URLQueryItem(name: "pageSize", value: "1000")] + (page.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
        case .deepSeek:
            address = URLComponents(string: "https://api.deepseek.com/models")!
        }
        var request = URLRequest(url: address.url!, timeoutInterval: 30)
        switch provider {
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openAI, .deepSeek: request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .google: request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        }
        return request
    }

    static func parse(_ provider: CoachProvider, _ data: Data) throws -> (models: [CoachModel], next: String?) {
        do {
            switch provider {
            case .anthropic:
                let page = try JSONDecoder().decode(AnthropicPage.self, from: data)
                return (page.data.map { CoachModel(id: $0.id, name: $0.display_name, maxOutput: $0.max_tokens.flatMap { $0 > 0 ? $0 : nil }) },
                        page.has_more ? page.last_id : nil)
            case .openAI:
                let page = try JSONDecoder().decode(OpenAIPage.self, from: data)
                // OpenAI lists everything it serves and does not say what each is for, so the ones named after
                // another job are left out. Newest first, as the other two already are.
                let chat = page.data.filter { model in !Self.otherJobs.contains { model.id.contains($0) } }
                return (chat.sorted { ($0.created ?? 0, $1.id) > ($1.created ?? 0, $0.id) }.map { CoachModel(id: $0.id, name: $0.id) }, nil)
            case .google:
                let page = try JSONDecoder().decode(GooglePage.self, from: data)
                let chat = (page.models ?? []).filter { $0.supportedGenerationMethods?.contains("generateContent") == true }
                return (chat.map { CoachModel(id: $0.name.replacing("models/", with: "", maxReplacements: 1), name: $0.displayName ?? $0.name, maxOutput: $0.outputTokenLimit) },
                        page.nextPageToken.flatMap { $0.isEmpty ? nil : $0 })
            case .deepSeek:
                let page = try JSONDecoder().decode(DeepSeekPage.self, from: data)
                return (page.data.map { CoachModel(id: $0.id, name: $0.name ?? $0.id, maxOutput: $0.max_output_tokens) }, nil)
            }
        } catch { throw CoachError.unreadable }
    }

    private static let otherJobs = ["embedding", "moderation", "whisper", "tts", "audio", "realtime", "transcribe", "image", "dall-e", "sora", "babbage", "davinci"]

    private struct AnthropicPage: Decodable {
        struct Model: Decodable { let id: String; let display_name: String; let max_tokens: Int? }
        let data: [Model]; let has_more: Bool; let last_id: String?
    }
    private struct OpenAIPage: Decodable {
        struct Model: Decodable { let id: String; let created: Int? }
        let data: [Model]
    }
    private struct GooglePage: Decodable {
        struct Model: Decodable { let name: String; let displayName: String?; let outputTokenLimit: Int?; let supportedGenerationMethods: [String]? }
        let models: [Model]?; let nextPageToken: String?
    }
    private struct DeepSeekPage: Decodable {
        struct Model: Decodable { let id: String; let name: String?; let max_output_tokens: Int? }
        let data: [Model]
    }
}

/// What can go wrong, in words that say what to do.
enum CoachError: LocalizedError, Equatable {
    case refused(CoachProvider, status: Int)
    case offline
    case noModels(CoachProvider)
    case declined(CoachProvider)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .refused(let provider, 401), .refused(let provider, 403): String(localized: "\(provider.name) didn't accept this API key.")
        // Google answers 400 for a key it does not know.
        case .refused(.google, 400): String(localized: "Google rejected the request. Double-check your API key and selected model.")
        case .refused(let provider, 404): String(localized: "This model is no longer available from \(provider.name). Choose another one.")
        case .refused(let provider, 402), .refused(let provider, 429):
            String(localized: "\(provider.name) reported that this API key is out of credits or over its rate limit.")
        case .refused(let provider, let status): String(localized: "\(provider.name) returned an error (\(status)).")
        case .offline: String(localized: "No internet connection.")
        case .noModels(let provider): String(localized: "No compatible models were found for this \(provider.name) key.")
        case .declined(let provider): String(localized: "\(provider.name) declined to answer.")
        case .unreadable: String(localized: "Couldn't read the response.")
        }
    }
}
