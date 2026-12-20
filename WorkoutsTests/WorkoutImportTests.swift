// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
import UIKit
@testable import Workouts

@Suite struct WorkoutImportTests {
    private func drafts(_ lines: (String, String)...) -> [WorkoutDraft] {
        WorkoutImport.drafts([WorkoutReply(name: "Pull", lines: lines.map { .init(written: $0.0, match: $0.1) })], catalog: catalog)
    }

    @Test func namesAreLookedUpAndKeepTheirOrder() {
        let draft = drafts(("rdl", "Romanian Deadlift"), ("reverse crossovers", "cable reverse fly"), ("trap bar", "Trap Bar Deadlift"))
        #expect(draft == [WorkoutDraft(name: "Pull", exerciseIDs: ["romanian-deadlift", "cable-reverse-fly", "hex-bar-deadlift"])])
    }

    @Test func whatTheAppDoesNotHaveIsNamedAndNotReplaced() {
        #expect(drafts(("Belt squat - 3 x 10", ""), ("Pendulum squat", "Pendulum Squat"), ("JM Press 3x8-12", ""))
            == [WorkoutDraft(name: "Pull", exerciseIDs: [], missing: ["Belt squat", "Pendulum squat", "JM Press"])])
    }

    @Test func anEmptyMatchIsStillFoundByWhatWasWritten() {
        #expect(drafts(("Hack Squat", "")).first?.exerciseIDs == ["hack-squat"])
        // Several could be meant, so none is picked.
        #expect(drafts(("squat", "")).first?.missing == ["squat"])
    }

    @Test func anExerciseIsInAWorkoutOnce() {
        #expect(drafts(("bench 3x5", "Barbell Bench Press"), ("bench 2x10", "Barbell Bench Press")).first?.exerciseIDs == ["bench-press"])
    }

    @Test func emptyWorkoutsAreLeftOut() {
        #expect(WorkoutImport.drafts([WorkoutReply(name: "Rest", lines: [])], catalog: catalog).isEmpty)
        #expect(drafts(("", "")).isEmpty)
    }

    @Test func theRequestHasEveryExerciseAndWhatWasGiven() {
        let text = WorkoutImport.request(typed: " bench \n", pictures: ["Row | 3 x 8"], catalog: catalog)
        #expect(catalog.exercises.allSatisfy { text.contains($0.name) })
        #expect(text.contains("Cable Reverse Fly (also Reverse Cable Crossover"))
        #expect(text.contains("WHAT THEY TYPED\nbench\n"))
        #expect(text.hasSuffix("TEXT OF A SCREENSHOT\nRow | 3 x 8"))
        #expect(!WorkoutImport.request(typed: " ", pictures: ["Row"], catalog: catalog).contains("TYPED"))
        #expect(text.utf8.count < 20_000)
    }

    @Test func columnsStaySideBySide() {
        let pieces = [("Legs", 0.5, 0.9), ("Squat", 0.5, 0.8), ("Push", 0.1, 0.902), ("Bench", 0.1, 0.799)]
        #expect(WorkoutImport.lines(pieces.map { ($0.0, CGRect(x: $0.1, y: $0.2, width: 0.2, height: 0.03)) }) == "Push | Legs\nBench | Squat")
    }

    private func picture(_ lines: [String]) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 600, height: 900)).pngData { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 40, y: 60 + index * 90), withAttributes: [.font: UIFont.systemFont(ofSize: 34), .foregroundColor: UIColor.white])
            }
        }
    }

    @Test func aScreenshotIsReadOnThePhone() async throws {
        let text = try await PictureText.read(picture(["Push Day", "Bench Press 3 x 8", "Cable Lateral Raise"]))
        #expect(text.split(separator: "\n").count == 3)
        #expect(text.contains("Push Day") && text.contains("Bench Press") && text.contains("Cable Lateral Raise"), "\(text)")
        await #expect(throws: WorkoutImport.Problem.noText) { try await PictureText.read(picture([])) }
    }
}
