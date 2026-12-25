// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import SwiftData

/// A name and its exercises. Nothing else: sets and weights come from what was done last time.
@Model
final class Workout {
    @Attribute(.unique) var id: UUID
    var name: String
    private var listData: Data
    var createdAt: Date

    var exercises: ExerciseList {
        get { ExerciseList(data: listData) }
        set { listData = newValue.data }
    }
    var exerciseIDs: [String] { exercises.ids }

    init(id: UUID = UUID(), name: String, exercises: ExerciseList, createdAt: Date) {
        self.id = id
        self.name = name
        listData = exercises.data
        self.createdAt = createdAt
    }
}

private extension ExerciseList {
    init(data: Data) { self = (try? JSONDecoder().decode(ExerciseList.self, from: data)) ?? [] }
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

/// One thing planned for one day: a rest day or a workout.
@Model
final class PlanItem {
    @Attribute(.unique) var id: UUID
    private(set) var dayText: String
    var isRest: Bool
    var workoutID: UUID?
    /// The workout as it was planned. Kept up to date until the day ends, then left alone, so later edits to the
    /// workout do not rewrite the past.
    var name: String
    private var listData: Data
    var createdAt: Date

    var day: DayKey { DayKey(dayText) ?? DayKey(year: 1970, month: 1, day: 1) }
    var exercises: ExerciseList {
        get { ExerciseList(data: listData) }
        set { listData = newValue.data }
    }
    var exerciseIDs: [String] { exercises.ids }

    init(day: DayKey, workout: Workout?, createdAt: Date) {
        id = UUID()
        dayText = day.description
        isRest = workout == nil
        workoutID = workout?.id
        name = workout?.name ?? ""
        listData = (workout?.exercises ?? []).data
        self.createdAt = createdAt
    }

    /// One from a file. Without a name it is a rest day.
    init(id: UUID, day: DayKey, name: String?, workoutID: UUID?, exercises: ExerciseList?, createdAt: Date) {
        self.id = id
        dayText = day.description
        isRest = name == nil
        self.workoutID = name == nil ? nil : workoutID
        self.name = name ?? ""
        listData = (exercises ?? []).data
        self.createdAt = createdAt
    }
}

/// A workout being done, or one that was.
@Model
final class Session {
    @Attribute(.unique) var id: UUID
    var workoutID: UUID?
    var planItemID: UUID?
    var name: String
    private(set) var dayText: String
    var startedAt: Date
    /// Nil while it is running.
    var endedAt: Date?
    var currentExerciseID: UUID?
    private var restData: Data?
    private var originalData: Data
    /// Nil when no heart rate was measured.
    private var heartData: Data?
    @Relationship(deleteRule: .cascade, inverse: \SessionExercise.session) var exercises: [SessionExercise] = []

    /// The day it started on, whenever it ends.
    var day: DayKey { DayKey(dayText) ?? DayKey(startedAt) }

    var rest: RestTimer {
        get { restData.flatMap { try? JSONDecoder().decode(RestTimer.self, from: $0) } ?? RestTimer() }
        set { restData = try? JSONEncoder().encode(newValue) }
    }

    var heart: HeartRate {
        get { heartData.map(HeartRate.init(data:)) ?? HeartRate() }
        set { heartData = newValue.isEmpty ? nil : newValue.data }
    }

    var ordered: [SessionExercise] { exercises.sorted { $0.order < $1.order } }

    /// The workout's exercises when the session started, to tell whether the user changed them.
    var original: ExerciseList { ExerciseList(data: originalData) }

    init(id: UUID = UUID(), workoutID: UUID?, planItemID: UUID? = nil, name: String, exercises: ExerciseList, startedAt: Date,
         day: DayKey? = nil) {
        self.id = id
        self.workoutID = workoutID
        self.planItemID = planItemID
        self.name = name
        originalData = exercises.data
        self.startedAt = startedAt
        dayText = (day ?? DayKey(startedAt)).description
    }
}

@Model
final class SessionExercise {
    @Attribute(.unique) var id: UUID
    var exerciseID: String
    var order: Int
    /// What the exercise was when it was done, so a later change to the dataset cannot reinterpret old sets.
    private var kindText: String
    var implements: Int
    var isPerSide: Bool
    private var rowsData: Data
    /// The same for the exercises done in turns with this one, which are next to it. Nil when there are none.
    var superset: UUID?
    /// Swapped for another exercise after sets were entered. They stay logged; the workout gets the replacement.
    var wasSwappedOut = false
    var session: Session?

    var kind: ExerciseKind { ExerciseKind(rawValue: kindText) ?? .weighted }

    var rows: [SetRow] {
        get { (try? JSONDecoder().decode([SetRow].self, from: rowsData)) ?? [] }
        set { rowsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var enteredSets: [SetRow] { rows.filter { $0.values.counts(as: kind) } }
    /// How many of them are not warm-ups.
    var workingSetCount: Int { rows.count { !$0.isWarmUp && $0.values.counts(as: kind) } }
    var hasSetsLeft: Bool { rows.contains { !$0.isWarmUp && !$0.values.counts(as: kind) } }

    init(exercise: Exercise, order: Int, superset: UUID? = nil, rows: [SetRow]) {
        id = UUID()
        exerciseID = exercise.id
        self.order = order
        self.superset = superset
        kindText = exercise.kind.rawValue
        implements = exercise.implements
        isPerSide = exercise.isPerSide
        rowsData = (try? JSONEncoder().encode(rows)) ?? Data()
    }

    /// One from a file.
    init(entry: ExportFile.ExerciseEntry, order: Int) {
        id = UUID()
        exerciseID = entry.id
        self.order = order
        superset = entry.superset
        kindText = entry.type
        implements = entry.implements
        isPerSide = entry.perSide
        rowsData = (try? JSONEncoder().encode(entry.sets.map(\.row))) ?? Data()
    }
}

/// An exercise the user made.
@Model
final class OwnExercise {
    @Attribute(.unique) var id: String
    private var detailsData: Data
    /// Deleted, and still in the log: past sets keep its name, and it is offered nowhere.
    var isRemoved = false
    var createdAt: Date

    var details: CustomExercise {
        get { (try? JSONDecoder().decode(CustomExercise.self, from: detailsData)) ?? CustomExercise(id: id) }
        set { detailsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(_ details: CustomExercise, createdAt: Date) {
        id = details.id
        detailsData = (try? JSONEncoder().encode(details)) ?? Data()
        self.createdAt = createdAt
    }
}

/// The rest length the user last chose for an exercise.
@Model
final class RestLength {
    @Attribute(.unique) var exerciseID: String
    var seconds: Int

    init(exerciseID: String, seconds: Int) {
        self.exerciseID = exerciseID
        self.seconds = seconds
    }
}

/// One question to the Coach and what came back.
struct Exchange: Codable, Sendable, Equatable, Identifiable {
    var id = UUID()
    var question: String
    var answer = ""
    /// Why there is no answer, or only part of one.
    var problem: String?
    /// The name of the model that was asked.
    var model: String
    /// What the Coach did in the app for it, in order.
    var changes: [CoachChange] = []

    /// Also true for a question the app was closed on. A model that did something may have nothing to add.
    var isUnanswered: Bool { problem != nil || (answer.isEmpty && changes.isEmpty) }
}

/// A conversation with the Coach. It is kept on this phone.
@Model
final class Chat {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    /// When the last question was asked.
    var askedAt: Date
    private var exchangesData: Data
    private var openingData: Data?

    /// The review the chat began under. It is the first thing said in it.
    var opening: SavedReview? {
        get { openingData.flatMap { try? JSONDecoder().decode(SavedReview.self, from: $0) } }
        set { openingData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var exchanges: [Exchange] {
        get { (try? JSONDecoder().decode([Exchange].self, from: exchangesData)) ?? [] }
        set { exchangesData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    /// What a chat is called until the user renames it: the first line of its first question.
    static func title(for question: String) -> String {
        question.split(whereSeparator: \.isNewline).first.map { String($0.prefix(80)) } ?? question
    }

    init(title: String, createdAt: Date) {
        id = UUID()
        self.title = title
        self.createdAt = createdAt
        askedAt = createdAt
        exchangesData = Data()
    }
}

enum Store {
    static let schema = Schema([Workout.self, PlanItem.self, Session.self, SessionExercise.self, OwnExercise.self, RestLength.self, Chat.self])

    /// The user's log, in a file of its own: Application Support/Workouts.store. Version 1.4 kept its workouts in
    /// SwiftData's `default.store`, with other models under the same names. Opening that file fails or empties it, so it
    /// is left alone. Without `groupContainer` SwiftData would put it where the widgets read, because the app has a group.
    static func configuration(inMemory: Bool = false) -> ModelConfiguration {
        ModelConfiguration(inMemory ? nil : "Workouts", schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none,
                           cloudKitDatabase: .none)
    }

    static func container(inMemory: Bool = false) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: configuration(inMemory: inMemory))
    }

    static func container(at file: URL) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: file, cloudKitDatabase: .none))
    }
}

extension LoggedSession {
    /// Nil for a session that is still running or has no entered sets.
    init?(_ session: Session) {
        guard let end = session.endedAt else { return nil }
        let exercises = session.ordered.compactMap { exercise -> LoggedExercise? in
            let sets = exercise.enteredSets
            guard !sets.isEmpty else { return nil }
            return LoggedExercise(id: exercise.id, exerciseID: exercise.exerciseID, kind: exercise.kind,
                                  implements: exercise.implements, isPerSide: exercise.isPerSide, superset: exercise.superset, sets: sets)
        }
        guard !exercises.isEmpty else { return nil }
        self.init(id: session.id, workoutID: session.workoutID, name: session.name, day: session.day,
                  start: session.startedAt, end: end, exercises: exercises, heart: session.heart)
    }
}
