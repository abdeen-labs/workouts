// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import AnyLanguageModel
import Foundation
import HTTPTypes
import Testing
@testable import Workouts

@Suite struct ModelListTests {
    @Test(arguments: CoachProvider.allCases) func theKeyIsNeverInTheAddress(provider: CoachProvider) {
        let request = ModelList.request(provider, key: "secret-key", page: "next")
        #expect(request.url!.scheme == "https")
        #expect(!request.url!.absoluteString.contains("secret-key"))
        #expect(request.allHTTPHeaderFields!.values.contains { $0.contains("secret-key") })
        #expect(request.httpMethod == "GET")
    }

    @Test func eachProviderIsAskedAtItsOwnAddress() {
        #expect(ModelList.request(.anthropic, key: "k").url!.host() == "api.anthropic.com")
        #expect(ModelList.request(.openAI, key: "k").url!.host() == "api.openai.com")
        #expect(ModelList.request(.google, key: "k").url!.host() == "generativelanguage.googleapis.com")
        #expect(ModelList.request(.deepSeek, key: "k").url!.host() == "api.deepseek.com")
    }

    @Test func readsAnthropic() throws {
        let page = try ModelList.parse(.anthropic, Data(#"""
            {"data":[{"type":"model","id":"model-b","display_name":"Model B","max_tokens":64000,"created_at":"2026-09-21T00:00:00Z"},
                     {"type":"model","id":"model-a","display_name":"Model A","max_tokens":0}],
             "has_more":true,"first_id":"model-b","last_id":"model-a"}
            """#.utf8))
        #expect(page.models == [CoachModel(id: "model-b", name: "Model B", maxOutput: 64000), CoachModel(id: "model-a", name: "Model A")])
        #expect(page.next == "model-a")
    }

    @Test func readsOpenAIWithoutTheModelsForOtherJobs() throws {
        let page = try ModelList.parse(.openAI, Data(#"""
            {"object":"list","data":[{"id":"chat-old","object":"model","created":1,"owned_by":"x"},{"id":"text-embedding-9","created":9},
             {"id":"chat-new","created":5},{"id":"chat-new-transcribe","created":6}]}
            """#.utf8))
        #expect(page.models.map(\.id) == ["chat-new", "chat-old"])
        #expect(page.next == nil)
    }

    @Test func readsGoogleWithoutItsPrefix() throws {
        let page = try ModelList.parse(.google, Data(#"""
            {"models":[{"name":"models/chat-1","displayName":"Chat 1","outputTokenLimit":8192,"supportedGenerationMethods":["generateContent","countTokens"]},
                       {"name":"models/embed-1","displayName":"Embed","supportedGenerationMethods":["embedContent"]}],"nextPageToken":"more"}
            """#.utf8))
        #expect(page.models == [CoachModel(id: "chat-1", name: "Chat 1", maxOutput: 8192)])
        #expect(page.next == "more")
    }

    @Test func readsDeepSeek() throws {
        let page = try ModelList.parse(.deepSeek, Data(#"""
            {"object":"list","data":[{"id":"chat-1","object":"model","owned_by":"deepseek","name":"Chat 1","context_window":1048576,"max_output_tokens":393216},
                                     {"id":"chat-2","object":"model","owned_by":"deepseek"}]}
            """#.utf8))
        #expect(page.models == [CoachModel(id: "chat-1", name: "Chat 1", maxOutput: 393_216), CoachModel(id: "chat-2", name: "chat-2")])
        #expect(page.next == nil)
    }

    @Test func nonsenseIsNotAList() {
        #expect(throws: CoachError.unreadable) { try ModelList.parse(.openAI, Data("<html>".utf8)) }
    }
}

/// Stands in for the network: keeps what was sent and answers with what the provider's documentation shows.
private final class FakeTransport: HTTPTransport, @unchecked Sendable {
    let status: Int, answer: String
    private(set) var requests: [(request: HTTPRequest, body: [String: Any])] = []
    init(status: Int = 200, _ answer: String) { self.status = status; self.answer = answer }

    func send<Return>(request: HTTPRequest, body: Data?, timeout: Duration?,
                      responseHandler: (HTTPResponse, HTTPResponseBody) async throws -> Return) async throws -> Return {
        requests.append((request, (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any] ?? [:]))
        let chunks = AsyncStream<Data> { $0.yield(Data(answer.utf8)); $0.finish() }
        return try await responseHandler(HTTPResponse(status: .init(code: status)), HTTPResponseBody(chunks))
    }
}

@Suite struct ProviderServiceTests {
    private static let draft = #"{"review":"A good week.","suggestions":[{"title":"Plank","detail":"Hold 1:10."},{"title":"Squat","detail":"Add 5."}]}"#
    private static var quoted: String { String(decoding: try! JSONEncoder().encode(draft), as: UTF8.self) }

    private static func answer(_ provider: CoachProvider) -> String {
        switch provider {
        case .anthropic: #"{"id":"m","type":"message","role":"assistant","model":"x","content":[{"type":"text","text":\#(quoted)}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}"#
        case .openAI: #"{"id":"r","object":"response","status":"completed","output":[{"type":"message","id":"o","role":"assistant","status":"completed","content":[{"type":"output_text","text":\#(quoted),"annotations":[]}]}]}"#
        case .google: #"{"candidates":[{"content":{"role":"model","parts":[{"text":\#(quoted)}]},"finishReason":"STOP"}]}"#
        case .deepSeek: #"{"id":"c","object":"chat.completion","created":1,"model":"x","choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":\#(quoted),"reasoning_content":"Hm."}}],"usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}"#
        }
    }

    private func access(_ provider: CoachProvider, maxOutput: Int? = nil) -> CoachAccess {
        CoachAccess(provider: provider, model: CoachModel(id: "some-model", name: "Some", maxOutput: maxOutput), key: "secret-key")
    }

    @Test(arguments: [(CoachProvider.anthropic, "api.anthropic.com"), (.openAI, "api.openai.com"), (.google, "generativelanguage.googleapis.com"), (.deepSeek, "api.deepseek.com")])
    func asksOnlyTheChosenProvider(provider: CoachProvider, host: String) async throws {
        let transport = FakeTransport(Self.answer(provider))
        let result = try await ProviderService(transport: transport).review(access(provider), summary: "SUMMARY-TEXT")
        #expect(result.review == "A good week.")
        #expect(result.suggestions.map(\.title) == ["Plank", "Squat"])
        #expect(transport.requests.count == 1)
        let sent = transport.requests[0]
        #expect(sent.request.authority == host)
        #expect(sent.request.scheme == "https")
        #expect(sent.request.path?.contains("secret-key") == false)
        let body = String(decoding: try JSONSerialization.data(withJSONObject: sent.body), as: UTF8.self)
        #expect(body.contains("SUMMARY-TEXT"))
        #expect(!body.contains("secret-key"))
        #expect(sent.body["temperature"] == nil)
    }

    @Test func openAIIsToldNotToKeepAnswers() async throws {
        let transport = FakeTransport(Self.answer(.openAI))
        _ = try await ProviderService(transport: transport).review(access(.openAI), summary: "")
        #expect(transport.requests[0].body["store"] as? Bool == false)
    }

    @Test func deepSeekIsAskedForJSONInWords() async throws {
        let transport = FakeTransport(Self.answer(.deepSeek))
        _ = try await ProviderService(transport: transport).review(access(.deepSeek, maxOutput: 393_216), summary: "")
        let sent = transport.requests[0]
        #expect(sent.request.path == "/chat/completions")
        #expect(sent.body["response_format"] as? [String: String] == ["type": "json_object"])
        #expect(String(decoding: try JSONSerialization.data(withJSONObject: sent.body["messages"]!), as: UTF8.self).contains("json only"))
        #expect(sent.body["store"] == nil)
    }

    @Test(arguments: [(nil, 4_096), (2_000, 2_000), (64_000, 16_000)]) func anthropicGetsALimitItsModelAllows(most: Int?, sent: Int) async throws {
        let transport = FakeTransport(Self.answer(.anthropic))
        _ = try await ProviderService(transport: transport).review(access(.anthropic, maxOutput: most), summary: "")
        #expect(transport.requests[0].body["max_tokens"] as? Int == sent)
    }

    @Test(arguments: CoachProvider.allCases) func aRefusedKeyIsNamed(provider: CoachProvider) async {
        let transport = FakeTransport(status: 401, #"{"error":{"message":"bad key"}}"#)
        await #expect(throws: CoachError.refused(provider, status: 401)) {
            try await ProviderService(transport: transport).review(access(provider), summary: "")
        }
        #expect(CoachError.refused(provider, status: 401).localizedDescription.contains(provider.name))
    }

    @Test func answersArriveInPiecesAndRememberTheLog() async throws {
        let events = [#"{"type":"message_start","message":{"id":"m","type":"message","role":"assistant","model":"x","content":[],"stop_reason":null,"usage":{"input_tokens":1,"output_tokens":1}}}"#,
                      #"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
                      #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Keep "}}"#,
                      #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"going."}}"#,
                      #"{"type":"content_block_stop","index":0}"#,
                      #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":3}}"#, #"{"type":"message_stop"}"#]
        let transport = FakeTransport(events.map { "event: \($0.split(separator: "\"")[3])\ndata: \($0)\n\n" }.joined())
        let talk = ProviderService(transport: transport).conversation(access(.anthropic), summary: "SUMMARY-TEXT")
        var seen: [String] = []
        for try await text in talk.ask("How am I doing?") { seen.append(text) }
        #expect(seen.last == "Keep going.")
        #expect((transport.requests[0].body["system"] as? String)?.contains("SUMMARY-TEXT") == true)
    }
}

@Suite struct CoachSummaryTests {
    private func text(_ history: History, today: String = "2026-12-19", plans: [DayKey: [String]] = [:]) -> String {
        let log = DayLog(doneDays: Set(history.sessions.map(\.day)), firstDay: day("2026-11-01"), today: day(today))
        return CoachSummary.text(history: history, catalog: catalog, log: log, plans: plans, units: lb)
    }

    @Test func coversFourWeeksAndNothingOlder() {
        let history = History([
            session("2026-11-21", [logged("pull-up", [SetValues(reps: 3)])]),
            session("2026-11-22", [logged("bench-press", [weighted(135, 7)])]),
            session("2026-12-19", [logged("incline-db-press", [weighted(60, 10), weighted(55, 8)])], minutes: 52),
        ])
        let text = text(history)
        #expect(text.contains("2026-11-22"))
        #expect(!text.contains("2026-11-21"))
        #expect(!text.contains(catalog["pull-up"]!.name))
        #expect(text.contains("  2026-12-19: 60 × 10; 55 × 8"))
        #expect(text.contains("weight is for each of 2"))
        #expect(text.contains("2026-12-13 to 2026-12-19: 1 workouts, 52 min, \((60 * 10 + 55 * 8) * 2) lb lifted"))
    }

    @Test func staysCompact() {
        // Five hard sessions a week for a year.
        let ids = ["incline-db-press", "bench-press", "pull-up", "front-squat", "romanian-deadlift", "high-plank"]
        let sessions = (0..<365).filter { $0 % 7 < 5 }.map { back in
            session(day("2026-12-19").adding(-back).description, ids.map { logged($0, [weighted(100, 10), weighted(100, 9), weighted(100, 8)]) })
        }
        #expect(text(History(sessions)).utf8.count < 12_000)
    }

    @Test func namesWhatIsPlanned() {
        #expect(text(History(), plans: [day("2026-12-20"): ["rest day"], day("2026-12-18"): ["Old"]]).contains("2026-12-20 Sun: rest day"))
    }
}

/// Counts calls and answers at once.
private final class FakeService: CoachService, @unchecked Sendable {
    var reviews = 0
    var failure: CoachError?
    func models(_ provider: CoachProvider, key: String) async throws -> [CoachModel] {
        if key == "bad" { throw CoachError.refused(provider, status: 401) }
        return [CoachModel(id: "one", name: "One")]
    }
    func review(_ access: CoachAccess, summary: String) async throws -> (review: String, suggestions: [SavedReview.Suggestion]) {
        reviews += 1
        if let failure { throw failure }
        return ("Review \(reviews)", [])
    }
    func conversation(_ access: CoachAccess, summary: String) -> any CoachConversation { Echo() }
    struct Echo: CoachConversation {
        func ask(_ question: String) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { $0.yield("Re: \(question)"); $0.finish() }
        }
    }
}

@MainActor @Suite(.serialized) struct CoachStateTests {
    private let service = FakeService()
    private let keys = KeyStore(service: "tests.coach.\(UUID().uuidString)")
    private let name = "tests.\(UUID().uuidString)"
    private let world = World(at("2026-12-19", 18))

    private func coach() -> Coach {
        let defaults = UserDefaults(suiteName: name)!
        return Coach(service: service, keys: keys, defaults: defaults, library: world.library,
                     settings: Settings(defaults: defaults, today: world.library.today, folder: .temporaryDirectory.appending(path: name)))
    }

    private func settle(_ coach: Coach) async { while coach.isWriting || coach.isAnswering { await Task.yield() } }

    private func train() { world.log(world.workout(["incline-db-press"]), on: "2026-12-18", [[weighted(60, 10)]]) }

    @Test func nothingIsAskedWithoutAKey() async {
        train()
        let coach = coach()
        coach.open()
        await coach.refresh()
        coach.ask("Hello?")
        #expect(service.reviews == 0)
        #expect(coach.exchanges.isEmpty)
    }

    @Test func onlyAWorkingKeyIsKept() async throws {
        let coach = coach()
        await #expect(throws: CoachError.refused(.google, status: 401)) { try await coach.useKey("bad", for: .google) }
        #expect(coach.provider == nil)
        #expect(keys.key(for: .google) == nil)
        _ = try await coach.useKey("  good\n", for: .google)
        #expect(keys.key(for: .google) == "good")
        // One key at a time.
        _ = try await coach.useKey("other", for: .openAI)
        #expect(keys.key(for: .google) == nil)
        #expect(keys.key(for: .openAI) == "other")
        // Not in the preferences.
        #expect(!UserDefaults(suiteName: name)!.dictionaryRepresentation().values.contains { "\($0)".contains("other") })
        coach.removeKey()
        #expect(keys.key(for: .openAI) == nil)
    }

    @Test func writesByItselfOnceAWeekAndAlwaysWhenPulled() async throws {
        train()
        let coach = coach()
        _ = try await coach.useKey("good", for: .anthropic)
        coach.open()
        #expect(service.reviews == 0, "no model chosen yet")
        coach.choose(CoachModel(id: "one", name: "One"))
        coach.open(); await settle(coach)
        #expect(coach.review?.review == "Review 1")
        world.advance(6 * 24 * 3600)
        coach.open(); await settle(coach)
        #expect(service.reviews == 1)
        await coach.refresh()
        #expect(coach.review?.review == "Review 2")
        world.advance(7 * 24 * 3600)
        coach.open(); await settle(coach)
        #expect(service.reviews == 3)
        // Kept for the next launch.
        #expect(self.coach().review?.review == "Review 3")
        coach.removeKey()
    }

    @Test func aFailureKeepsTheOldReviewAndIsNotRetriedByItself() async throws {
        train()
        let coach = coach()
        _ = try await coach.useKey("good", for: .anthropic)
        coach.choose(CoachModel(id: "one", name: "One"))
        coach.open(); await settle(coach)
        service.failure = .offline
        await coach.refresh()
        #expect(coach.review?.review == "Review 1")
        #expect(coach.reviewError == CoachError.offline.localizedDescription)
        coach.open(); await settle(coach)
        #expect(service.reviews == 2)
        coach.removeKey()
    }

    @Test func withNothingLoggedNothingIsSent() async throws {
        let coach = coach()
        _ = try await coach.useKey("good", for: .anthropic)
        coach.choose(CoachModel(id: "one", name: "One"))
        coach.open()
        await coach.refresh()
        #expect(service.reviews == 0)
        coach.removeKey()
    }

    @Test func questionsAreAnswered() async throws {
        train()
        let coach = coach()
        _ = try await coach.useKey("good", for: .anthropic)
        coach.choose(CoachModel(id: "one", name: "One"))
        coach.ask("  More legs? ")
        await settle(coach)
        #expect(coach.exchanges.map(\.answer) == ["Re: More legs?"])
        coach.ask("   ")
        #expect(coach.exchanges.count == 1)
        coach.removeKey()
    }
}
