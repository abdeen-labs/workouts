// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import AnyLanguageModel
import Foundation

/// Carries out a request and returns what the model is told about it.
typealias CoachAct = @Sendable (CoachRequest) async -> String

/// One thing a model can do in a chat. It only turns what the model wrote into a `CoachRequest`.
struct CoachTool: Tool {
    let name: String
    let description: String
    let parameters: GenerationSchema
    private let request: @Sendable (GeneratedContent) throws -> CoachRequest
    private let act: CoachAct

    private init<Input: Generable>(_ name: String, _ description: String, _ act: @escaping CoachAct, _ request: @escaping @Sendable (Input) -> CoachRequest) {
        self.name = name
        self.description = description
        self.act = act
        parameters = Input.generationSchema
        self.request = { request(try Input($0)) }
    }

    /// Never throws, because that would end the answer. The model can correct itself and call again.
    func call(arguments: GeneratedContent) async -> String {
        guard let request = try? request(arguments) else { return "Nothing was done: these arguments do not fit the tool." }
        return await act(request)
    }

    static func all(_ act: @escaping CoachAct) -> [CoachTool] {
        [
            CoachTool("find_exercises", "Finds exercises in the app by name, muscle and equipment. Use it before you name exercises that are not in the log or a saved workout.", act) { (input: FindInput) in
                .findExercises(words: input.name ?? "", muscle: input.muscle ?? "", equipment: input.equipment ?? "")
            },
            CoachTool("show_exercise", "Shows one exercise: its muscles, similar ones, its rest time, their best and their latest sets, however long ago.", act) { (input: ExerciseInput) in
                .showExercise(input.exercise)
            },
            CoachTool("show_log", "Shows the workouts they did in a stretch of time, also before the four weeks you were given.", act) { (input: LogInput) in
                .showLog(from: input.from ?? "", to: input.to ?? "")
            },
            CoachTool("create_workout", "Saves a new workout.", act) { (input: CreateInput) in
                .createWorkout(name: input.name, exercises: input.exercises)
            },
            CoachTool("change_workout", "Renames a saved workout or gives it another list of exercises: to add, remove, swap or reorder them.", act) { (input: ChangeInput) in
                .changeWorkout(input.workout, name: input.name ?? "", exercises: input.exercises ?? [])
            },
            CoachTool("delete_workout", "Asks them whether to delete a saved workout. Only their tap deletes it.", act) { (input: WorkoutInput) in
                .deleteWorkout(input.workout)
            },
            CoachTool("delete_logged_workout", "Asks them whether to delete a workout they did from their log, with all its sets. Only their tap deletes it.", act) { (input: LoggedInput) in
                .deleteLogged(day: input.day, workout: input.workout ?? "")
            },
            CoachTool("create_exercise", "Adds an exercise the app does not have. First look for it with find_exercises, also under other names.", act) { (input: NewExerciseInput) in
                .createExercise(name: input.name, logged: input.logged, muscles: input.muscles, helping: input.helpingMuscles ?? [],
                                equipment: input.equipment ?? "", isPerSide: input.isPerSide ?? false)
            },
            CoachTool("plan_days", "Sets what is planned for one or more days, today or later. It replaces what is planned on those days and leaves all other days alone.", act) { (input: PlanInput) in
                .plan(input.days.map { CoachRequest.Day(day: $0.day, workouts: $0.workouts ?? [], isRest: $0.isRestDay ?? false) })
            },
            CoachTool("start_workout", "Starts a saved workout right now. Only when they ask to start it.", act) { (input: WorkoutInput) in
                .startWorkout(input.workout)
            },
            CoachTool("set_rest", "Sets how long the rest timer runs after a set of an exercise.", act) { (input: RestInput) in
                .setRest(exercise: input.exercise, seconds: input.seconds)
            },
            CoachTool("correct_set", "Asks them whether to correct a set in their log that they say is wrong. Only their tap changes it. Give all its wrong numbers in one call.", act) { (input: CorrectInput) in
                let numbers: [SetField: Double?] = [
                    .weight: input.weight, .reps: input.reps.map(Double.init), .time: input.seconds.map(Double.init), .distance: input.distance,
                    .incline: input.incline, .speed: input.speed, .level: input.level,
                ]
                return .correctSet(day: input.day, exercise: input.exercise, set: input.set, isWarmUp: input.isWarmUp ?? false, numbers: numbers.compactMapValues { $0 })
            },
        ]
    }
}

/// Runs the tools a model calls at once one after the other, in its order. The library would run them side by side, and a
/// workout has to be saved before it can be planned.
struct InOrder: ToolExecutionDelegate {
    let tools: [CoachTool]

    func toolCallDecision(for call: Transcript.ToolCall, in session: LanguageModelSession) async -> ToolExecutionDecision {
        // The library answers for a tool that does not exist.
        guard let tool = tools.first(where: { $0.name == call.toolName }) else { return .execute }
        return .provideOutput([.text(.init(content: await tool.call(arguments: call.arguments)))])
    }
}

/// The library puts what a model says before and after using a tool together without a gap. Here each is its own paragraph.
struct Paragraphs {
    private var ends: [Int] = []

    /// - Parameter rounds: How many times the model has used tools so far.
    mutating func text(_ all: String, rounds: Int) -> String {
        let bytes = Array(all.utf8)
        while ends.count < rounds { ends.append(bytes.count) }
        guard !ends.isEmpty else { return all }
        return zip([0] + ends, ends + [bytes.count])
            .map { String(decoding: bytes[min($0, $1)..<$1], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

@Generable(description: "Which exercises to find. What is left out does not narrow it down")
private struct FindInput {
    @Guide(description: "Words of the name, such as: incline press")
    var name: String?
    @Guide(description: "The main muscle or body part, such as: chest, lats, quads, legs")
    var muscle: String?
    @Guide(description: "One kind of equipment, such as: barbell, dumbbell, cable, machine, bodyweight")
    var equipment: String?
}

@Generable(description: "One exercise")
private struct ExerciseInput {
    @Guide(description: "Its name in the app")
    var exercise: String
}

@Generable(description: "A stretch of time")
private struct LogInput {
    @Guide(description: "The first day, as 2026-12-19. Left out, it is the day of their first workout")
    var from: String?
    @Guide(description: "The last day. Left out, it is today")
    var to: String?
}

@Generable(description: "A new workout")
private struct CreateInput {
    @Guide(description: "Two or three words that no other saved workout has")
    var name: String
    @Guide(description: "The names of its exercises in the app, in order. Exercises done in turns as a superset are one entry, joined by a plus: Dumbbell Curl + Triceps Pushdown")
    var exercises: [String]
}

@Generable(description: "A new exercise")
private struct NewExerciseInput {
    @Guide(description: "Its name, with the equipment if there is more than one version")
    var name: String
    @Guide(description: "How a set of it is logged: weight and reps, bodyweight and reps, reps, time, time and distance, or weight and distance")
    var logged: String
    @Guide(description: "The one or two muscles it is for, such as: chest, lats, quads")
    var muscles: [String]
    @Guide(description: "Muscles that help")
    var helpingMuscles: [String]?
    @Guide(description: "One kind of equipment, such as: barbell, dumbbell, cable, machine. Left out, it is bodyweight")
    var equipment: String?
    @Guide(description: "True when the reps are counted for each side")
    var isPerSide: Bool?
}

@Generable(description: "A change to a saved workout")
private struct ChangeInput {
    @Guide(description: "Its name now")
    var workout: String
    @Guide(description: "Its new name, if it gets one")
    var name: String?
    @Guide(description: "All the exercises it should have afterwards, in order, with those that stay. A superset is one entry, joined by a plus. Leave it out to keep them as they are")
    var exercises: [String]?
}

@Generable(description: "One saved workout")
private struct WorkoutInput {
    @Guide(description: "Its name")
    var workout: String
}

@Generable(description: "One workout in the log")
private struct LoggedInput {
    @Guide(description: "The day it was done, as 2026-12-19")
    var day: String
    @Guide(description: "Its name. Needed when there was more than one that day")
    var workout: String?
}

@Generable(description: "Days to plan")
private struct PlanInput {
    @Guide(description: "Each day once")
    var days: [PlanDayInput]
}

@Generable(description: "What one day should have afterwards")
struct PlanDayInput {
    @Guide(description: "The day, as 2026-12-19")
    var day: String
    @Guide(description: "The names of all the saved workouts it should have, with those that stay. Empty clears the day")
    var workouts: [String]?
    @Guide(description: "True for a rest day, which has no workouts")
    var isRestDay: Bool?
}

@Generable(description: "A rest time")
private struct RestInput {
    @Guide(description: "The exercise's name in the app")
    var exercise: String
    @Guide(description: "From 15 to 900")
    var seconds: Int
}

@Generable(description: "A set to correct. Only the numbers that are wrong, in the units the log shows for that set")
private struct CorrectInput {
    @Guide(description: "The day it was logged, as 2026-12-19")
    var day: String
    @Guide(description: "The exercise's name in the app")
    var exercise: String
    @Guide(description: "Which set of that day, counted from 1 without the warm-ups")
    var set: Int
    @Guide(description: "True when it is a warm-up. Then the set is counted among the warm-ups")
    var isWarmUp: Bool?
    @Guide(description: "The right weight")
    var weight: Double?
    @Guide(description: "The right number of reps")
    var reps: Int?
    @Guide(description: "The right time, in seconds")
    var seconds: Int?
    @Guide(description: "The right distance")
    var distance: Double?
    @Guide(description: "The right incline")
    var incline: Double?
    @Guide(description: "The right speed")
    var speed: Double?
    @Guide(description: "The right level")
    var level: Double?
}
