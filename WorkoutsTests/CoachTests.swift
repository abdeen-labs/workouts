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
    /// One for each request. The last one also answers all that follow.
    let answers: [(status: Int, text: String)]
    private(set) var requests: [(request: HTTPRequest, body: [String: Any])] = []
    init(status: Int = 200, _ answer: String) { answers = [(status, answer)] }
    init(_ answers: [(status: Int, text: String)]) { self.answers = answers }

    func body(_ i: Int) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: requests[i].body, options: .withoutEscapingSlashes), as: UTF8.self)
    }

    func send<Return>(request: HTTPRequest, body: Data?, timeout: Duration?,
                      responseHandler: (HTTPResponse, HTTPResponseBody) async throws -> Return) async throws -> Return {
        requests.append((request, (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any] ?? [:]))
        let answer = answers[min(requests.count, answers.count) - 1]
        let chunks = AsyncStream<Data> { $0.yield(Data(answer.text.utf8)); $0.finish() }
        return try await responseHandler(HTTPResponse(status: .init(code: answer.status)), HTTPResponseBody(chunks))
    }
}

@Suite struct ProviderServiceTests {
    private static let draft = #"{"review":"A good week.","suggestions":[{"title":"Plank","detail":"Hold 1:10."},{"title":"Squat","detail":"Add 5."}]}"#

    private static func answer(_ provider: CoachProvider, _ draft: String = draft) -> String {
        let quoted = String(decoding: try! JSONEncoder().encode(draft), as: UTF8.self)
        return switch provider {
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

    @Test(arguments: CoachProvider.allCases) func everyProviderCanReadAList(provider: CoachProvider) async throws {
        let transport = FakeTransport(Self.answer(provider, #"{"workouts":[{"name":"Push","exercises":[{"written":"bench","match":"Barbell Bench Press"},{"written":"JM press","match":""}]}]}"#))
        let replies = try await ProviderService(transport: transport).workouts(access(provider), request: "LIST-TEXT")
        #expect(replies == [WorkoutReply(name: "Push", lines: [.init(written: "bench", match: "Barbell Bench Press"), .init(written: "JM press", match: "")])])
        let body = String(decoding: try JSONSerialization.data(withJSONObject: transport.requests[0].body), as: UTF8.self)
        #expect(body.contains("LIST-TEXT"))
        #expect(!body.contains("secret-key"))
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
        var seen: [String] = []
        for try await text in ProviderService(transport: transport).answer(access(.anthropic), summary: "SUMMARY-TEXT", earlier: [], question: "How am I doing?", act: { _ in "" }) { seen.append(text) }
        #expect(seen.last == "Keep going.")
        #expect((transport.requests[0].body["system"] as? String)?.contains("SUMMARY-TEXT") == true)
    }

    /// A chat can be picked up by any provider's model, so each must get all of it, in order.
    @Test(arguments: CoachProvider.allCases) func aChatGoesOnWithWhatWasSaid(provider: CoachProvider) async throws {
        let transport = FakeTransport("")
        let earlier = [Exchange(question: "FIRST-QUESTION", answer: "FIRST-ANSWER", model: "a"), Exchange(question: "SECOND-QUESTION", answer: "SECOND-ANSWER", model: "b")]
        // Only what is sent matters here: the empty answer is refused.
        await #expect(throws: (any Error).self) {
            for try await _ in ProviderService(transport: transport).answer(access(provider), summary: "SUMMARY-TEXT", earlier: earlier, question: "THIRD-QUESTION", act: { _ in "" }) {}
        }
        let body = try #require(transport.requests.first?.body)
        let turns = try #require(body["messages"] ?? body["input"] ?? body["contents"])
        let text = String(decoding: try JSONSerialization.data(withJSONObject: turns), as: UTF8.self)
        let places = ["FIRST-QUESTION", "FIRST-ANSWER", "SECOND-QUESTION", "SECOND-ANSWER", "THIRD-QUESTION"].map { text.range(of: $0)?.lowerBound }
        #expect(!places.contains(nil))
        #expect(places.compactMap { $0 } == places.compactMap { $0 }.sorted())
        #expect(String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self).contains("SUMMARY-TEXT"))
        // DeepSeek refuses earlier answers without their reasoning once there are tools, so there it is all one question.
        #expect(turns is [Any] && (turns as! [[String: Any]]).contains { $0["role"] as? String == (provider == .google ? "model" : "assistant") } == (provider != .deepSeek))
    }

    // MARK: Tools

    /// One round as each provider streams it: what the model says, then the tools it calls.
    private static func round(_ provider: CoachProvider, _ text: String, calls: [(name: String, input: String)] = []) -> String {
        func quoted(_ text: String) -> String { String(decoding: try! JSONEncoder().encode(text), as: UTF8.self) }
        func lines(_ events: [String]) -> String { events.map { "data: \($0)\n\n" }.joined() }
        switch provider {
        case .anthropic:
            let blocks = [#"{"type":"text","text":""}"#] + calls.enumerated().map { #"{"type":"tool_use","id":"call\#($0)","name":"\#($1.name)","input":{}}"# }
            let deltas = [#"{"type":"text_delta","text":\#(quoted(text))}"#] + calls.map { #"{"type":"input_json_delta","partial_json":\#(quoted($0.input))}"# }
            var events = [#"{"type":"message_start","message":{"id":"m","type":"message","role":"assistant","model":"x","content":[],"stop_reason":null,"usage":{"input_tokens":1,"output_tokens":1}}}"#]
            for (i, (block, delta)) in zip(blocks, deltas).enumerated() {
                events += [#"{"type":"content_block_start","index":\#(i),"content_block":\#(block)}"#, #"{"type":"content_block_delta","index":\#(i),"delta":\#(delta)}"#, #"{"type":"content_block_stop","index":\#(i)}"#]
            }
            events += [#"{"type":"message_delta","delta":{"stop_reason":"\#(calls.isEmpty ? "end_turn" : "tool_use")"},"usage":{"output_tokens":3}}"#, #"{"type":"message_stop"}"#]
            return lines(events)
        case .openAI:
            let output = [#"{"type":"reasoning","id":"rs","summary":[],"encrypted_content":"SEALED"}"#, #"{"type":"message","id":"o","role":"assistant","status":"completed","content":[{"type":"output_text","text":\#(quoted(text)),"annotations":[]}]}"#]
                + calls.enumerated().map { #"{"type":"function_call","id":"fc\#($0)","call_id":"call\#($0)","name":"\#($1.name)","arguments":\#(quoted($1.input)),"status":"completed"}"# }
            return lines([#"{"type":"response.output_text.delta","item_id":"o","output_index":0,"content_index":0,"delta":\#(quoted(text))}"#,
                          #"{"type":"response.completed","response":{"id":"r","object":"response","status":"completed","output":[\#(output.joined(separator: ","))]}}"#])
        case .google:
            let parts = [#"{"text":\#(quoted(text))}"#] + calls.map { #"{"functionCall":{"name":"\#($0.name)","args":\#($0.input)},"thoughtSignature":"SEALED"}"# }
            return lines([#"{"candidates":[{"content":{"role":"model","parts":[\#(parts.joined(separator: ","))]},"finishReason":"STOP"}]}"#])
        case .deepSeek:
            func chunk(_ delta: String) -> String { #"{"id":"c","object":"chat.completion.chunk","created":1,"model":"x","choices":[{"index":0,"delta":\#(delta),"finish_reason":null}]}"# }
            let tools = calls.enumerated().map { #"{"index":\#($0),"id":"call\#($0)","type":"function","function":{"name":"\#($1.name)","arguments":\#(quoted($1.input))}}"# }
            return lines([chunk(#"{"role":"assistant","reasoning_content":"SEALED"}"#), chunk(#"{"content":\#(quoted(text))}"#)]
                + (tools.isEmpty ? [] : [chunk(#"{"tool_calls":[\#(tools.joined(separator: ","))]}"#)]) + ["[DONE]"])
        }
    }

    private actor Hands {
        private(set) var requests: [CoachRequest] = []
        func act(_ request: CoachRequest) -> String {
            requests.append(request)
            return "REPLY-\(requests.count)"
        }
    }

    private func ask(_ transport: FakeTransport, _ provider: CoachProvider, _ hands: Hands, earlier: [Exchange] = []) async throws -> [String] {
        var seen: [String] = []
        for try await text in ProviderService(transport: transport).answer(access(provider), summary: "SUMMARY-TEXT", earlier: earlier, question: "Make one", act: { await hands.act($0) }) { seen.append(text) }
        return seen
    }

    @Test(arguments: CoachProvider.allCases) func everyProviderCanUseTheTools(provider: CoachProvider) async throws {
        let calls = [(name: "create_workout", input: #"{"name":"Push","exercises":["Barbell Bench Press"]}"#),
                     (name: "plan_days", input: #"{"days":[{"day":"2026-12-24","workouts":["Push"]},{"day":"2026-12-25","isRestDay":true}]}"#)]
        let transport = FakeTransport([(200, Self.round(provider, "On it.", calls: calls)), (200, Self.round(provider, "Planned."))]), hands = Hands()
        let seen = try await ask(transport, provider, hands)
        #expect(await hands.requests == [.createWorkout(name: "Push", exercises: ["Barbell Bench Press"]),
                                         .plan([.init(day: "2026-12-24", workouts: ["Push"]), .init(day: "2026-12-25", isRest: true)])], "in the order the model gave")
        #expect(seen.first == "On it.")
        #expect(seen.last == "On it.\n\nPlanned.")
        #expect(transport.requests.count == 2)
        for tool in CoachTool.all({ _ in "" }) { #expect(transport.body(0).contains(#""\#(tool.name)""#)) }
        // The model hears what became of it, and gets its own reasoning back.
        for text in ["REPLY-1", "REPLY-2", provider == .anthropic ? "On it." : "SEALED"] { #expect(transport.body(1).contains(text)) }
        #expect(!transport.body(1).contains("secret-key"))
    }

    @Test func oneCallCorrectsAWholeSet() async throws {
        let input = #"{"day":"2026-12-20","exercise":"Incline Treadmill Walk","set":1,"distance":3.1,"seconds":3900}"#
        let transport = FakeTransport([(200, Self.round(.anthropic, "", calls: [(name: "correct_set", input: input)])), (200, Self.round(.anthropic, "Yours to confirm."))]), hands = Hands()
        _ = try await ask(transport, .anthropic, hands)
        #expect(await hands.requests == [.correctSet(day: "2026-12-20", exercise: "Incline Treadmill Walk", set: 1, numbers: [.distance: 3.1, .time: 3900])])
    }

    @Test func aModelThatMixesUpAToolCanTryAgain() async throws {
        let calls = [(name: "create_workout", input: #"{"name":"Push"}"#), (name: "make_coffee", input: "{}")]
        let transport = FakeTransport([(200, Self.round(.anthropic, "", calls: calls)), (200, Self.round(.anthropic, "Sorry."))]), hands = Hands()
        #expect(try await ask(transport, .anthropic, hands).last == "Sorry.")
        #expect(await hands.requests.isEmpty)
        #expect(transport.body(1).contains("do not fit the tool"))
        #expect(transport.body(1).contains("Tool not found"))
    }

    @Test func aModelThatDoesSomethingMaySayNothing() async throws {
        let transport = FakeTransport([(200, Self.round(.google, "", calls: [(name: "delete_workout", input: #"{"workout":"Push"}"#)])), (200, Self.round(.google, ""))]), hands = Hands()
        #expect(try await ask(transport, .google, hands).last == "")
        #expect(await hands.requests == [.deleteWorkout("Push")])
        // Without a word and without a tool it is a refusal.
        await #expect(throws: CoachError.declined(.google)) { try await ask(FakeTransport(Self.round(.google, "")), .google, hands) }
    }

    @Test func aModelWithoutToolsStillAnswers() async throws {
        let transport = FakeTransport([(400, #"{"error":{"message":"Function calling is not enabled"}}"#), (200, Self.round(.google, "Hello."))]), hands = Hands()
        #expect(try await ask(transport, .google, hands).last == "Hello.")
        #expect(transport.requests[0].body["tools"] != nil)
        #expect(transport.requests[1].body["tools"] == nil)
        #expect(!transport.body(1).contains("Undo button"))
        // A request that is bad either way is still reported.
        await #expect(throws: CoachError.refused(.google, status: 400)) { try await ask(FakeTransport(status: 400, "{}"), .google, hands) }
    }

    @Test func roundsBecomeParagraphs() {
        var paragraphs = Paragraphs()
        #expect(paragraphs.text("Let me ", rounds: 0) == "Let me ")
        #expect(paragraphs.text("Let me see.", rounds: 1) == "Let me see.")
        #expect(paragraphs.text("Let me see.Dö", rounds: 1) == "Let me see.\n\nDö")
        #expect(paragraphs.text("Let me see.Döne. ", rounds: 3) == "Let me see.\n\nDöne.")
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

    @Test func theBodyWeightIsOnlyThereWhenGiven() {
        let log = DayLog(firstDay: day("2026-11-01"), today: day("2026-12-19"))
        func text(_ mass: BodyMass?, _ units: UnitPreference) -> String {
            CoachSummary.text(history: History(), catalog: catalog, log: log, plans: [:], units: units, bodyMass: mass)
        }
        #expect(!text(nil, lb).localizedCaseInsensitiveContains("body weight"))
        let mass = BodyMass(kg: 78.2, day: day("2026-12-16"))
        #expect(text(mass, lb).contains("Body weight: 172.4 lb, weighed on 2026-12-16."))
        #expect(text(mass, kg).contains("Body weight: 78.2 kg, weighed on 2026-12-16."))
    }

    @Test func whatWasEatenIsOnlyThereWhenGiven() {
        let today = day("2026-12-19"), log = DayLog(firstDay: day("2026-11-01"), today: today)
        func text(_ nutrition: Nutrition) -> String {
            CoachSummary.text(history: History(), catalog: catalog, log: log, plans: [:], units: lb, nutrition: nutrition)
        }
        #expect(!text(Nutrition()).localizedCaseInsensitiveContains("nutrition"))
        let eaten = text(Nutrition([NutritionDay(day: day("2026-12-18"), kcal: 2429.6, protein: 161, fat: 77), NutritionDay(day: today, kcal: 900)], today: today))
        #expect(eaten.contains("average a day: 2430 cal, 161 g protein, 77 g fat\n2026-12-19 Sat: 900 cal\n2026-12-18 Fri: 2430 cal, 161 g protein, 77 g fat"))
    }

    @Test func namesWhatIsPlanned() {
        #expect(text(History(), plans: [day("2026-12-20"): ["rest day"], day("2026-12-18"): ["Old"]]).contains("2026-12-20 Sun: rest day"))
    }
}

/// Counts calls and answers at once, or when told to.
private final class FakeService: CoachService, @unchecked Sendable {
    var reviews = 0
    var failure: CoachError?
    var summaries: [String] = []
    var asked: [(access: CoachAccess, earlier: [Exchange], question: String)] = []
    /// Keeps answers open until it is turned off.
    var holds = false
    var lists: [String] = []
    var replies: [WorkoutReply] = []
    /// What the next answer asks the app to do, and what it was told.
    var requests: [CoachRequest] = []
    var told: [String] = []

    func workouts(_ access: CoachAccess, request: String) async throws -> [WorkoutReply] {
        lists.append(request)
        if let failure { throw failure }
        return replies
    }

    func models(_ provider: CoachProvider, key: String) async throws -> [CoachModel] {
        if key == "bad" { throw CoachError.refused(provider, status: 401) }
        return [CoachModel(id: "\(provider.rawValue)-one", name: "One"), CoachModel(id: "shared", name: "Shared")].filter { key != "small" || $0.id == "shared" }
    }
    func review(_ access: CoachAccess, summary: String) async throws -> (review: String, suggestions: [SavedReview.Suggestion]) {
        reviews += 1
        summaries.append(summary)
        if let failure { throw failure }
        return ("Review \(reviews)", [])
    }
    func answer(_ access: CoachAccess, summary: String, earlier: [Exchange], question: String, act: @escaping CoachAct) -> AsyncThrowingStream<String, any Error> {
        asked.append((access, earlier, question))
        summaries.append(summary)
        let requests = requests
        self.requests = []
        return AsyncThrowingStream { continuation in
            continuation.yield("Re:")
            Task {
                while holds { await Task.yield() }
                for request in requests { told.append(await act(request)) }
                if let failure { return continuation.finish(throwing: failure) }
                continuation.yield("Re: \(question)")
                continuation.finish()
            }
        }
    }
}

@MainActor @Suite(.serialized) final class CoachStateTests {
    private let service = FakeService()
    private let keys = KeyStore(service: "tests.coach.\(UUID().uuidString)")
    private let name = "tests.\(UUID().uuidString)"
    private let world = World(at("2026-12-19", 18))
    private var mass: BodyMass?
    private var meals = Nutrition()
    private lazy var defaults = UserDefaults(suiteName: name)!
    private lazy var settings = Settings(defaults: defaults, today: world.library.today, folder: .temporaryDirectory.appending(path: name))

    deinit { for provider in CoachProvider.allCases { keys.remove(provider) } }

    /// The second call is what a relaunch finds.
    private func coach() -> Coach {
        Coach(service: service, keys: keys, defaults: defaults, library: world.library, settings: settings, bodyMass: { [unowned self] in mass },
              meals: { [unowned self] in meals })
    }

    private func ready() async throws -> Coach {
        let coach = coach()
        try await coach.useKey("good", for: .anthropic)
        coach.choose(CoachModel(id: "anthropic-one", name: "One"), from: .anthropic)
        return coach
    }

    private func settle(_ coach: Coach) async { while coach.isWriting || !coach.arriving.isEmpty { await Task.yield() } }

    private func train() { world.log(world.workout(["incline-db-press"]), on: "2026-12-18", [[weighted(60, 10)]]) }

    @Test func nothingIsAskedWithoutAKey() async {
        train()
        let coach = coach()
        coach.open()
        await coach.refresh()
        #expect(coach.startChat("Hello?") == nil)
        #expect(service.reviews == 0)
        #expect(service.asked.isEmpty)
        #expect(coach.chats.isEmpty)
    }

    // MARK: Workouts from a list

    @Test func aListBecomesWorkouts() async throws {
        let coach = try await ready()
        service.replies = [WorkoutReply(name: " Push ", lines: [.init(written: "bench", match: "Barbell Bench Press"), .init(written: "JM press", match: "")])]
        let drafts = try await coach.workouts(typed: "bench 3x5\nJM press", pictures: [])
        #expect(drafts == [WorkoutDraft(name: "Push", exercises: ["bench-press"], missing: ["JM press"])])
        #expect(service.lists.count == 1)
        #expect(service.lists[0].contains("bench 3x5"))
        // Nothing is saved before the user does.
        #expect(world.library.workouts.isEmpty)
        // The training log is not needed for it.
        #expect(service.summaries.isEmpty)
    }

    @Test func aListWithoutExercisesSaysSo() async throws {
        let coach = try await ready()
        await #expect(throws: WorkoutImport.Problem.noExercises) { try await coach.workouts(typed: "milk, eggs", pictures: []) }
    }

    @Test func noListIsSentWhileTheCoachIsOff() async throws {
        let coach = try await ready()
        settings.coachIsOn = false
        await #expect(throws: (any Error).self) { try await coach.workouts(typed: "bench", pictures: []) }
        #expect(service.lists.isEmpty)
    }

    // MARK: Keys and models

    @Test func onlyAWorkingKeyIsKept() async throws {
        let coach = coach()
        await #expect(throws: CoachError.refused(.google, status: 401)) { try await coach.useKey("bad", for: .google) }
        #expect(coach.providers.isEmpty)
        #expect(keys.key(for: .google) == nil)
        try await coach.useKey("  good\n", for: .google)
        #expect(keys.key(for: .google) == "good")
        // A bad one does not replace it.
        await #expect(throws: CoachError.refused(.google, status: 401)) { try await coach.useKey("bad", for: .google) }
        #expect(keys.key(for: .google) == "good")
        // Not in the preferences.
        try await coach.useKey("very-secret", for: .openAI)
        #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains("very-secret") })
    }

    /// As after restoring a backup to another iPhone.
    @Test func aKeyThatIsGoneIsAskedForAgain() async throws {
        let coach = try await ready()
        try await coach.useKey("other", for: .google)
        keys.remove(.anthropic)
        let again = self.coach()
        #expect(again.providers == [.google])
        #expect(again.choice == nil)
        #expect(!again.isReady)
    }

    @Test func openingTheAppOnOtherDataLeavesTheKeysAlone() async throws {
        _ = try await ready()
        _ = world.app()
        #expect(keys.key(for: .anthropic) == "good")
    }

    @Test func eachProviderKeepsItsOwnKey() async throws {
        let coach = try await ready()
        try await coach.useKey("other", for: .deepSeek)
        try await coach.useKey("third", for: .openAI)
        #expect(coach.providers == [.anthropic, .openAI, .deepSeek])
        #expect(CoachProvider.allCases.map(keys.key) == ["good", "third", nil, "other"])
        // Adding keys changes nothing about the model in use, and each provider's models are there to pick from.
        #expect(coach.choice?.model.id == "anthropic-one")
        #expect(coach.lists.keys.count == 3)
        coach.choose(CoachModel(id: "shared", name: "Shared"), from: .deepSeek)
        _ = coach.startChat("Hi")
        await settle(coach)
        #expect(service.asked[0].access.provider == .deepSeek)
        #expect(service.asked[0].access.key == "other")
        // All of it is there after a relaunch.
        let again = self.coach()
        #expect(again.providers == [.anthropic, .openAI, .deepSeek])
        #expect(again.choice == ModelChoice(provider: .deepSeek, model: CoachModel(id: "shared", name: "Shared")))
        #expect(keys.key(for: .anthropic) == "good")
    }

    @Test func removingAKeyTouchesOnlyThatProvider() async throws {
        train()
        let coach = try await ready()
        try await coach.useKey("other", for: .google)
        coach.open(); await settle(coach)
        coach.removeKey(for: .google)
        #expect(coach.isReady)
        #expect(keys.key(for: .google) == nil)
        try await coach.useKey("other", for: .google)
        coach.removeKey(for: .anthropic)
        #expect(!coach.isReady, "its model was the one in use")
        #expect(coach.providers == [.google])
        #expect(keys.key(for: .google) == "other")
        #expect(coach.review != nil)
        coach.removeKey(for: .google)
        #expect(coach.review == nil)
    }

    @Test func aNewKeyThatCannotUseTheModelAsksForAnother() async throws {
        let coach = try await ready()
        try await coach.useKey("another", for: .anthropic)
        #expect(coach.isReady)
        try await coach.useKey("small", for: .anthropic)
        #expect(!coach.isReady)
        #expect(coach.providers == [.anthropic])
    }

    @Test func theKeyFromBeforeThereCouldBeSeveralIsKept() throws {
        #expect(keys.save("mine", for: .anthropic))
        #expect(keys.save("forgotten", for: .google))
        defaults.set("anthropic", forKey: "coachProvider")
        defaults.set(try JSONEncoder().encode(CoachModel(id: "m", name: "M")), forKey: "coachModel")
        let coach = coach()
        #expect(coach.providers == [.anthropic])
        #expect(coach.choice == ModelChoice(provider: .anthropic, model: CoachModel(id: "m", name: "M")))
        #expect(keys.key(for: .anthropic) == "mine")
        // Left over from a deleted app.
        #expect(keys.key(for: .google) == nil)
    }

    // MARK: The review

    @Test func writesByItselfOnceAWeekAndAlwaysWhenPulled() async throws {
        train()
        let coach = coach()
        try await coach.useKey("good", for: .anthropic)
        coach.open()
        #expect(service.reviews == 0, "no model chosen yet")
        coach.choose(CoachModel(id: "anthropic-one", name: "One"), from: .anthropic)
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
    }

    @Test func aFailureKeepsTheOldReviewAndIsNotRetriedByItself() async throws {
        train()
        let coach = try await ready()
        coach.open(); await settle(coach)
        service.failure = .offline
        await coach.refresh()
        #expect(coach.review?.review == "Review 1")
        #expect(coach.reviewError == CoachError.offline.localizedDescription)
        coach.open(); await settle(coach)
        #expect(service.reviews == 2)
    }

    @Test func withNothingLoggedNoReviewIsAsked() async throws {
        let coach = try await ready()
        coach.open()
        await coach.refresh()
        #expect(service.reviews == 0)
    }

    // MARK: Chats

    @Test func aChatIsSavedWithItsAnswers() async throws {
        let coach = try await ready()
        let chat = try #require(coach.startChat("  More legs? "))
        #expect(chat.title == "More legs?")
        #expect(chat.exchanges.map(\.question) == ["More legs?"], "saved before the answer is there")
        await settle(coach)
        world.advance(60)
        coach.ask("And arms?", in: chat)
        await settle(coach)
        coach.ask("   ", in: chat)
        #expect(chat.exchanges.map(\.answer) == ["Re: More legs?", "Re: And arms?"])
        #expect(service.asked.map(\.earlier.count) == [0, 1])
        #expect(service.asked[1].earlier[0].answer == "Re: More legs?")
        // After a relaunch it goes on, with another model too.
        _ = world.relaunch()
        let again = self.coach(), saved = try #require(again.chats.first)
        #expect(again.chats.count == 1)
        #expect(saved.exchanges.map(\.question) == ["More legs?", "And arms?"])
        try await again.useKey("other", for: .google)
        again.choose(CoachModel(id: "shared", name: "Shared"), from: .google)
        again.ask("Third", in: saved)
        await settle(again)
        #expect(service.asked[2].earlier.count == 2)
        #expect(saved.exchanges.map(\.model) == ["One", "One", "Shared"])
    }

    /// The review is the first thing said in a chat, so it can be asked about, and it stays as it was read.
    @Test func aChatGoesOnFromTheReview() async throws {
        train()
        let coach = try await ready()
        coach.open(); await settle(coach)
        let chat = try #require(coach.startChat("Why?"))
        await settle(coach)
        #expect(service.asked[0].earlier.map(\.answer) == ["Review 1"])
        await coach.refresh()
        #expect(coach.review?.review == "Review 2")
        coach.ask("And now?", in: chat)
        await settle(coach)
        #expect(service.asked[1].earlier.map(\.answer) == ["Review 1", "Re: Why?"])
        _ = world.relaunch()
        #expect(self.coach().chats.first?.opening?.review == "Review 1")
    }

    @Test func oneChatIsOnScreenAndANewReviewOpensANewOne() async throws {
        train()
        let coach = try await ready()
        #expect(coach.currentChat == nil)
        coach.open(); await settle(coach)
        let first = try #require(coach.startChat("First"))
        #expect(coach.currentChat === first)
        await settle(coach)
        // Coming back to the tab finds it as it was left.
        world.advance(24 * 3600)
        coach.open(); await settle(coach)
        #expect(coach.currentChat === first)
        world.advance(7 * 24 * 3600)
        coach.open()
        #expect(coach.currentChat == nil)
        await settle(coach)
        let second = try #require(coach.startChat("Second"))
        await settle(coach)
        coach.delete(first)
        #expect(coach.currentChat === second)
        coach.delete(second)
        #expect(coach.currentChat == nil)
    }

    @Test func theChatAskedLastComesFirst() async throws {
        let coach = try await ready()
        let first = try #require(coach.startChat("First\nwith a second line"))
        world.advance(60)
        let second = try #require(coach.startChat("Second"))
        await settle(coach)
        #expect(coach.chats.map(\.title) == ["Second", "First"])
        world.advance(60)
        coach.ask("More", in: first)
        await settle(coach)
        #expect(coach.chats.map(\.id) == [first.id, second.id])
    }

    @Test func chatsCanBeRenamedAndDeleted() async throws {
        let coach = try await ready()
        let first = try #require(coach.startChat("First")), second = try #require(coach.startChat("Second"))
        await settle(coach)
        coach.rename(first, to: "  Leg day  ")
        coach.rename(second, to: "   ")
        #expect(Set(coach.chats.map(\.title)) == ["Leg day", "Second"])
        coach.delete(second)
        #expect(coach.chats.map(\.title) == ["Leg day"])
        _ = world.relaunch()
        #expect(self.coach().chats.map(\.title) == ["Leg day"])
    }

    @Test func aChatCanBeDeletedWhileItIsAnswered() async throws {
        let coach = try await ready()
        service.holds = true
        let chat = try #require(coach.startChat("Long one")), other = try #require(coach.startChat("Other"))
        while coach.arriving[chat.id]?.text.isEmpty != false { await Task.yield() }
        coach.delete(chat)
        service.holds = false
        await settle(coach)
        for _ in 0..<50 { await Task.yield() }
        #expect(coach.chats.map(\.title) == ["Other"])
        #expect(other.exchanges.map(\.answer) == ["Re: Other"], "the two were answered at the same time")
    }

    @Test func aFailedQuestionStaysAndCanBeAskedAgain() async throws {
        let coach = try await ready()
        service.failure = .offline
        let chat = try #require(coach.startChat("Hello?"))
        await settle(coach)
        #expect(chat.exchanges.map(\.problem) == [CoachError.offline.localizedDescription])
        #expect(chat.exchanges[0].answer == "Re:", "what did arrive is kept")
        service.failure = nil
        coach.askAgain(in: chat)
        await settle(coach)
        #expect(chat.exchanges.map(\.answer) == ["Re: Hello?"])
        #expect(chat.exchanges[0].problem == nil)
        #expect(service.asked.last?.earlier.isEmpty == true, "a half answer is not built on")
        // There is nothing left to ask again.
        coach.askAgain(in: chat)
        #expect(service.asked.count == 2)
    }

    @Test func chatsOutliveTheKey() async throws {
        let coach = try await ready()
        let chat = try #require(coach.startChat("Hello?"))
        await settle(coach)
        coach.removeKey(for: .anthropic)
        #expect(coach.chats.count == 1)
        coach.ask("Anyone?", in: chat)
        #expect(chat.exchanges.count == 1)
    }

    // MARK: Doing things

    @Test func whatTheCoachDoesIsKeptWithItsAnswerAndCanBeUndone() async throws {
        let coach = try await ready()
        service.requests = [.createWorkout(name: "Push", exercises: ["Barbell Bench Press"]), .plan([.init(day: "2026-12-20", workouts: ["Push"])])]
        let chat = try #require(coach.startChat("Make me a push day"))
        await settle(coach)
        #expect(chat.exchanges[0].answer == "Re: Make me a push day")
        let changes = try #require(chat.exchanges[0].changes)
        #expect(changes.map(\.state) == [.done, .done])
        #expect(world.library.workouts.map(\.name) == ["Push"])
        #expect(world.library.openPlans(on: day("2026-12-20")).map(\.name) == ["Push"])
        coach.undo(changes[1], in: chat.id)
        #expect(world.library.openPlans(on: day("2026-12-20")).isEmpty)
        coach.undo(changes[0], in: chat.id)
        #expect(world.library.workouts.isEmpty)
        #expect(chat.exchanges[0].changes?.map(\.state) == [.undone, .undone])
        #expect(!coach.canUndo(try #require(chat.exchanges[0].changes?[0])))
        // The model knows about it from then on, also after a relaunch.
        _ = world.relaunch()
        let again = self.coach()
        again.ask("And now?", in: try #require(again.chats.first))
        await settle(again)
        #expect(service.summaries.last?.contains("Created the workout Push: they undid it") == true)
    }

    @Test func nothingIsDeletedWithoutATap() async throws {
        let push = world.workout("Push", ["bench-press"])
        world.library.plan(push, on: day("2026-12-20"))
        let coach = try await ready()
        service.requests = [.deleteWorkout("push"), .deleteWorkout("Push")]
        let chat = try #require(coach.startChat("Delete push"))
        await settle(coach)
        #expect(world.library.workouts.count == 1)
        #expect(service.told[0].contains("Not deleted yet"))
        #expect(service.told[1].contains("already"), "one question is enough")
        // Saying yes is not a tap.
        service.requests = [.deleteWorkout("Push")]
        coach.ask("Yes, do it", in: chat)
        await settle(coach)
        #expect(world.library.workouts.count == 1)
        let question = try #require(chat.exchanges.flatMap { $0.changes ?? [] }.first)
        #expect(chat.exchanges.flatMap { $0.changes ?? [] }.count == 1)
        #expect(!coach.canUndo(question))
        coach.undo(question, in: chat.id)
        #expect(chat.exchanges[0].changes?[0].state == .asking)
        coach.confirm(question, in: chat.id)
        #expect(world.library.workouts.isEmpty)
        #expect(world.library.openPlans(on: day("2026-12-20")).isEmpty)
        #expect(chat.exchanges[0].changes?[0].state == .done)
    }

    @Test func aNoIsKept() async throws {
        _ = world.workout("Push", ["bench-press"])
        let coach = try await ready()
        service.requests = [.deleteWorkout("Push")]
        let chat = try #require(coach.startChat("Delete push"))
        await settle(coach)
        coach.decline(try #require(chat.exchanges[0].changes?[0]), in: chat.id)
        let declined = try #require(chat.exchanges[0].changes?[0])
        #expect(declined.state == .declined)
        // The buttons are gone, and so is what they do.
        coach.confirm(declined, in: chat.id)
        #expect(world.library.workouts.count == 1)
    }

    /// The connection can break after the workout was saved. Asking again must not save another one.
    @Test func askingAgainKnowsWhatWasDone() async throws {
        let coach = try await ready()
        service.requests = [.createWorkout(name: "Push", exercises: ["Barbell Bench Press"])]
        service.failure = .offline
        let chat = try #require(coach.startChat("Make me a push day"))
        await settle(coach)
        #expect(chat.exchanges[0].isUnanswered)
        #expect(chat.exchanges[0].changes?.count == 1)
        service.failure = nil
        service.requests = [.createWorkout(name: "Push", exercises: ["Barbell Bench Press"])]
        coach.askAgain(in: chat)
        await settle(coach)
        #expect(service.summaries.last?.contains("Created the workout Push: done") == true)
        #expect(service.told.last?.contains("already is a workout called Push") == true)
        #expect(world.library.workouts.count == 1)
        #expect(chat.exchanges.count == 1)
        #expect(chat.exchanges[0].changes?.count == 1)
    }

    @Test func anAnswerThatWasStoppedDoesNothingMore() async throws {
        let coach = try await ready()
        service.holds = true
        service.requests = [.createWorkout(name: "Push", exercises: ["Barbell Bench Press"])]
        let chat = try #require(coach.startChat("Make me a push day"))
        while coach.arriving[chat.id]?.text.isEmpty != false { await Task.yield() }
        coach.stop()
        service.holds = false
        while service.told.isEmpty { await Task.yield() }
        #expect(service.told == ["Stopped. Nothing was done."])
        #expect(world.library.workouts.isEmpty)
    }

    @Test func aChatKnowsWhatIsSavedAndTheReviewDoesNot() async throws {
        train()
        let coach = try await ready()
        await coach.refresh()
        #expect(service.summaries.last?.contains("SAVED WORKOUTS") == false)
        _ = coach.startChat("Hi")
        await settle(coach)
        #expect(service.summaries.last?.contains("Upper Body: \(catalog["incline-db-press"]!.name)") == true)
        #expect(service.summaries.last?.contains("2026-12-19 Sat, 2026-12-20 Sun") == true)
    }

    // MARK: Turned off

    @Test func nothingIsAskedWhileItIsOff() async throws {
        train()
        let coach = try await ready()
        let chat = try #require(coach.startChat("Am I strong?"))
        await settle(coach)
        let asked = service.asked.count
        settings.coachIsOn = false
        coach.open()
        await coach.refresh()
        coach.ask("And now?", in: chat)
        #expect(coach.startChat("Hello?") == nil)
        #expect(service.reviews == 0)
        #expect(service.asked.count == asked)
        // The key, the model and the chats are there when it is turned on again, also after a relaunch.
        #expect(!Settings(defaults: defaults, today: world.library.today, folder: .temporaryDirectory.appending(path: name)).coachIsOn)
        settings.coachIsOn = true
        let again = self.coach()
        #expect(again.isReady)
        #expect(again.chats.count == 1)
    }

    @Test func stoppingDropsTheAnswerOnItsWay() async throws {
        train()
        let coach = try await ready()
        service.holds = true
        let chat = try #require(coach.startChat("Am I strong?"))
        while coach.arriving[chat.id]?.text.isEmpty != false { await Task.yield() }
        coach.stop()
        service.holds = false
        #expect(coach.arriving.isEmpty)
        for _ in 0..<50 { await Task.yield() }
        #expect(chat.exchanges.map(\.isUnanswered) == [true])
        coach.askAgain(in: chat)
        await settle(coach)
        #expect(chat.exchanges.map(\.answer) == ["Re: Am I strong?"])
    }

    @Test func aReviewThatWasStoppedIsStillDue() async throws {
        train()
        let coach = try await ready()
        coach.open()
        #expect(coach.isWriting)
        coach.stop()
        await settle(coach)
        #expect(coach.review == nil)
        coach.open()
        await settle(coach)
        #expect(coach.review != nil)
    }

    @Test func turningItOffLeavesItsTab() {
        let app = world.app()
        #expect(app.settings.coachIsOn)
        app.tab = .coach
        app.setCoach(false)
        #expect(app.tab == .today)
        #expect(!app.settings.coachIsOn)
    }

    // MARK: Body weight

    @Test func theBodyWeightIsSentOnlyWhenTurnedOn() async throws {
        train()
        mass = BodyMass(kg: 80, day: day("2026-12-10"))
        let coach = try await ready()
        #expect(!settings.sendsBodyWeight)
        await coach.refresh()
        let chat = try #require(coach.startChat("Am I strong?"))
        await settle(coach)
        #expect(service.summaries.count == 2)
        #expect(!service.summaries.contains { $0.contains("Body weight") })
        #expect(await coach.bodyWeight() == nil)
        settings.sendsBodyWeight = true
        coach.ask("And now?", in: chat)
        await settle(coach)
        #expect(service.summaries.last?.contains("Body weight: ") == true)
        #expect(Settings(defaults: defaults, today: world.library.today, folder: .temporaryDirectory.appending(path: name)).sendsBodyWeight)
        // On, but Health has none.
        mass = nil
        coach.ask("And now?", in: chat)
        await settle(coach)
        #expect(service.summaries.last?.contains("Body weight") == false)
    }

    @Test func nutritionIsSentOnlyWhenTurnedOn() async throws {
        train()
        meals = Nutrition([NutritionDay(day: world.library.today, kcal: 2000)], today: world.library.today)
        // Showing it in the app does not share it.
        settings.showsNutrition = true
        let coach = try await ready()
        #expect(!settings.sendsNutrition)
        await coach.refresh()
        let chat = try #require(coach.startChat("Do I eat enough?"))
        await settle(coach)
        #expect(service.summaries.count == 2 && !service.summaries.contains { $0.contains("NUTRITION") })
        settings.sendsNutrition = true
        coach.ask("And now?", in: chat)
        await settle(coach)
        #expect(service.summaries.last?.contains("average a day: 2000 cal") == true)
        #expect(Settings(defaults: defaults, today: world.library.today, folder: .temporaryDirectory.appending(path: name)).sendsNutrition)
    }

    @Test func pullUpsGiveTheBodyWeightAwayOnlyWhenItIsSent() async throws {
        _ = world.log(world.workout(["pull-up"]), on: "2026-12-18", [[weighted(nil, 10)]])
        world.library.bodyWeights = BodyWeights([BodyMass(kg: 80, day: day("2026-12-18"))])
        mass = BodyMass(kg: 80, day: day("2026-12-18"))
        let coach = try await ready()
        await coach.refresh()
        #expect(service.summaries.last?.contains(" 0 lb lifted") == true)
        settings.sendsBodyWeight = true
        await coach.refresh()
        #expect(service.summaries.last?.contains(" 1764 lb lifted") == true)
    }
}

@MainActor @Suite struct ChatListTests {
    @Test func aChatSaysWhenItWasLastUsed() {
        let today = day("2026-12-19")
        func text(_ date: String) -> String { Format.moment(at(date, 23, 59), today: today) }
        #expect(text("2026-12-19") == "Today")
        #expect(text("2026-12-18") == "Yesterday")
        #expect(text("2026-12-17") == day("2026-12-17").date().formatted(.dateTime.weekday(.abbreviated)))
        #expect(text("2026-12-13") == day("2026-12-13").date().formatted(.dateTime.weekday(.abbreviated)))
        #expect(text("2026-12-12") == Format.dayAndMonth(day("2026-12-12"), today: day("2026-12-19")))
    }

    @Test func theExcerptIsOneParagraphWithoutMarkdown() {
        #expect(Prose.plain("Try **65** next.\n\nThen *rest*.") == "Try 65 next. Then rest.")
    }
}

@MainActor @Suite struct SettingsRouteTests {
    @Test func savingAKeyLeadsToTheModels() {
        func after(_ path: [SettingsPage], startsAtModels: Bool = false) -> [SettingsPage] {
            let route = SettingsRoute(startsAtModels: startsAtModels) { _ in }
            route.path = path
            route.showModels()
            return route.path
        }
        // From Profile: the first key, another one, and another one from the list of models.
        #expect(after([.provider, .key(.google)]) == [.model])
        #expect(after([.coach, .provider, .key(.google)]) == [.coach, .model])
        #expect(after([.coach, .model, .provider, .key(.google)]) == [.coach, .model])
        // From the Coach tab.
        #expect(after([.key(.google)]) == [.model])
        #expect(after([.provider, .key(.google)], startsAtModels: true) == [])
    }
}
