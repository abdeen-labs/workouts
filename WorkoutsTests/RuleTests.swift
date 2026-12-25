// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Testing
@testable import Workouts

@Suite struct DayTests {
    @Test func weeksStartOnTheLocalesFirstDay() {
        #expect(day("2026-12-19").week(calendar: calendar(firstWeekday: 2)).map(\.day) == [14, 15, 16, 17, 18, 19, 20])
        #expect(day("2026-12-19").week(calendar: calendar(firstWeekday: 1)).map(\.day) == [13, 14, 15, 16, 17, 18, 19])
    }

    @Test func daysCrossMonthsAndClockChanges() {
        let c = calendar()
        #expect(day("2026-12-31").adding(1, calendar: c) == day("2027-01-01"))
        #expect(day("2026-10-31").adding(2, calendar: c) == day("2026-11-02"))
        #expect(day("2026-03-07").days(until: day("2026-03-09"), calendar: c) == 2)
        #expect(DayKey(day("2026-03-01").date()) == day("2026-03-01"))
    }
}

@Suite struct CountingTests {
    @Test func eachKindCountsOnItsOwnTerms() {
        #expect(weighted(60, 10).counts(as: .weighted))
        #expect(!weighted(60, nil).counts(as: .weighted))
        #expect(!weighted(nil, 10).counts(as: .weighted))
        #expect(weighted(0, 10).counts(as: .weighted))
        #expect(weighted(nil, 8).counts(as: .bodyweight))
        #expect(!weighted(25, nil).counts(as: .bodyweight))
        #expect(SetValues(reps: 12).counts(as: .repsOnly))
        #expect(SetValues(seconds: 45).counts(as: .hold))
        #expect(!weighted(50, nil).counts(as: .hold))
        #expect(SetValues(seconds: 600).counts(as: .cardio))
        #expect(!SetValues(distance: 1, distanceUnit: .mi).counts(as: .cardio))
        #expect(SetValues(weight: 60, weightUnit: .lb, distance: 100, distanceUnit: .ft).counts(as: .carry))
        #expect(!SetValues(weight: 60, weightUnit: .lb).counts(as: .carry))
        #expect(!SetValues(distance: 100, distanceUnit: .ft).counts(as: .carry))
    }

    @Test func volumeCountsImplementsAndSidesAndBodyWeight() {
        func pounds(_ id: String, body: Double? = nil, _ sets: SetValues...) -> Double {
            (WeightUnit.lb.fromKg(Volume.kg(logged(id, sets), bodyKg: body.map(WeightUnit.lb.toKg))) * 100).rounded() / 100
        }
        #expect(pounds("front-squat", weighted(100, 5)) == 500)
        #expect(pounds("incline-db-press", weighted(60, 10)) == 1200)
        #expect(pounds("one-arm-kettlebell-row", weighted(35, 10)) == 700)
        #expect(pounds("bulgarian-split-squat", weighted(30, 8)) == 960)
        #expect(pounds("front-squat", body: 180, weighted(100, 5)) == 500)
        // A pull-up lifts the body, and what is added or taken off it.
        #expect(pounds("pull-up", body: 180, weighted(nil, 9)) == 1620)
        #expect(pounds("pull-up", body: 180, weighted(25, 5)) == 1025)
        #expect(pounds("pull-up", body: 180, weighted(-40, 8)) == 1120)
        #expect(pounds("pull-up", body: 30, weighted(-40, 8)) == 0)
        // Without a body weight from Apple Health, only what was added.
        #expect(pounds("pull-up", weighted(nil, 9)) == 0)
        #expect(pounds("pull-up", weighted(25, 5)) == 125)
        #expect(pounds("pull-up", weighted(-40, 8)) == 0)
        #expect(pounds("high-plank", body: 180, SetValues(seconds: 60)) == 0)
    }

    @Test func aSessionCountsTheWeightOfItsDay() {
        let weights = BodyWeights([BodyMass(kg: 81, day: day("2026-12-10")), BodyMass(kg: 80, day: day("2026-12-01")),
                                   BodyMass(kg: 79, day: day("2026-12-10"))])
        #expect(weights.days.count == 2)
        #expect(weights.newest == BodyMass(kg: 79, day: day("2026-12-10")))
        #expect(weights.kg(on: day("2026-12-05")) == 80)
        #expect(weights.kg(on: day("2026-12-10")) == 79)
        #expect(weights.kg(on: day("2026-12-19")) == 79)
        // Before the first weight, the first one is the best guess.
        #expect(weights.kg(on: day("2026-11-01")) == 80)
        #expect(BodyWeights().kg(on: day("2026-12-19")) == nil)

        let pullUps = session("2026-12-05", [logged("pull-up", [weighted(nil, 10)])])
        #expect(Volume.kg(pullUps) == 0)
        #expect(Volume.kg(pullUps.weighed(weights)) == 800)
    }
}

@Suite struct GreyValueTests {
    let last = [weighted(60, 10), weighted(60, 9), weighted(55, 8)].map { SetRow(values: $0) }

    @Test func rowsMatchLastTime() {
        let rows = GreyValues.startingRows(last: last)
        #expect(rows.count == 3)
        #expect(rows.allSatisfy { $0.values.isEmpty })
        #expect(GreyValues.placeholders(rows: rows, last: last, units: lb) == last.map(\.values))
    }

    @Test func neverDoneStartsWithThreeEmptyRows() {
        let rows = GreyValues.startingRows(last: [])
        #expect(rows.count == 3)
        #expect(GreyValues.placeholders(rows: rows, last: [], units: lb).allSatisfy { $0.isEmpty })
    }

    @Test func aChangedWeightCarriesDownAndAKeptOneDoesNot() {
        var rows = GreyValues.startingRows(last: last)
        rows[0].values = weighted(60, 10)
        #expect(GreyValues.placeholders(rows: rows, last: last, units: lb).map(\.weight) == [60, 60, 55])
        rows[0].values = weighted(65, 8)
        let grey = GreyValues.placeholders(rows: rows, last: last, units: lb)
        #expect(grey.map(\.weight) == [60, 65, 65])
        #expect(grey.map(\.reps) == [10, 9, 8])
        rows[1].values = weighted(50, 8)
        #expect(GreyValues.placeholders(rows: rows, last: last, units: lb).map(\.weight) == [60, 65, 50])
    }

    @Test func addedRowsTakeTheWeightAbove() {
        var rows = GreyValues.startingRows(last: last)
        rows.append(SetRow())
        let grey = GreyValues.placeholders(rows: rows, last: last, units: lb)
        #expect(grey[3].weight == 55 && grey[3].reps == nil)
    }

    @Test func deletingARowLeavesTheOthersTheirOwnNumbers() {
        var rows = GreyValues.startingRows(last: last)
        rows.remove(at: 1)
        #expect(GreyValues.placeholders(rows: rows, last: last, units: lb) == [last[0].values, last[2].values])
    }

    @Test func otherUnitsAreConvertedForShowOnly() {
        let rows = GreyValues.startingRows(last: last)
        let grey = GreyValues.placeholders(rows: rows, last: last, units: kg)
        #expect(grey[0].weight == 27 && grey[0].weightUnit == .kg)
        #expect(last[0].values.weight == 60 && last[0].values.weightUnit == .lb)
        #expect(weighted(60, 10).shown(in: lb) == weighted(60, 10))
    }
}

@Suite struct StreakTests {
    func log(done: [String] = [], rest: [String] = [], planned: [String] = [], active: String? = nil, today: String = "2026-12-19",
             first: String = "2026-12-01") -> DayLog {
        DayLog(restDays: Set(rest.map(day)), plannedDays: Set(planned.map(day)), doneDays: Set(done.map(day)),
               activeDay: active.map(day), firstDay: day(first), today: day(today))
    }

    @Test func workoutsAndRestDaysBothCount() {
        let log = log(done: ["2026-12-15", "2026-12-17", "2026-12-18"], rest: ["2026-12-16"])
        #expect(log.currentStreak() == 4)
        #expect(log.bestStreak() == 4)
    }

    @Test func aMissResetsIt() {
        let log = log(done: ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-18"])
        #expect(log.currentStreak() == 1)
        #expect(log.bestStreak() == 3)
        #expect(log.status(day("2026-12-17")) == .missed)
    }

    @Test func todayDoesNotBreakItButAddsToIt() {
        #expect(log(done: ["2026-12-18"]).currentStreak() == 1)
        #expect(log(done: ["2026-12-18", "2026-12-19"]).currentStreak() == 2)
        #expect(log(done: ["2026-12-18"], planned: ["2026-12-19"]).currentStreak() == 1)
        #expect(log(done: ["2026-12-17"]).currentStreak() == 0)
    }

    @Test func aRestDayPlannedAheadDoesNotCountYet() {
        let log = log(done: ["2026-12-19"], rest: ["2026-12-20", "2026-12-21"])
        #expect(log.currentStreak() == 1 && log.bestStreak() == 1)
    }

    @Test func aWorkoutPlannedButNotDoneIsAMiss() {
        #expect(log(planned: ["2026-12-18"]).status(day("2026-12-18")) == .missed)
        #expect(log(planned: ["2026-12-19"]).status(day("2026-12-19")) == .planned)
        #expect(log(planned: ["2026-12-25"]).status(day("2026-12-25")) == .planned)
    }

    @Test func aWorkoutRunningPastMidnightIsNotAMissWhileItRuns() {
        let log = log(done: ["2026-12-17"], active: "2026-12-18")
        #expect(log.status(day("2026-12-18")) == .inProgress)
        #expect(log.currentStreak() == 1)
    }

    @Test func nothingBeforeFirstUseIsJudged() {
        #expect(log(first: "2026-12-10").status(day("2026-12-09")) == .none)
        #expect(log(first: "2026-12-10").status(day("2026-12-10")) == .missed)
    }

    @Test func daysInARowShareAMarkUnlessTheyAreOnlyPlanned() {
        // Two before first use, two misses, two workouts, two rest days, then today and tomorrow planned.
        let log = log(done: ["2026-12-15", "2026-12-16"], rest: ["2026-12-17", "2026-12-18"], planned: ["2026-12-19", "2026-12-20"],
                      first: "2026-12-13")
        let runs = log.runs((0..<10).map { day("2026-12-11").adding($0) })
        #expect(runs.map(\.status) == [.none, .none, .missed, .done, .rest, .planned, .planned])
        #expect(runs.map(\.count) == [1, 1, 2, 2, 2, 1, 1])
        #expect(runs[3].first == day("2026-12-15"))
    }

    @Test func theSameKindApartKeepsItsOwnMarks() {
        let runs = log(done: ["2026-12-14", "2026-12-16", "2026-12-17"], rest: ["2026-12-15"]).runs((14...17).map { day("2026-12-\($0)") })
        #expect(runs.map(\.status) == [.done, .rest, .done])
        #expect(runs.map(\.count) == [1, 1, 2])
    }
}

@Suite struct RestTimerTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func readsFromTimestamps() {
        var rest = RestTimer()
        #expect(rest.length == 120 && rest.phase(at: start) == .idle)
        rest.start(length: 120, for: nil, at: start)
        #expect(rest.phase(at: start + 48) == .running && rest.remaining(at: start + 48) == 72)
        #expect(abs(rest.fraction(at: start + 48) - 0.6) < 0.001)
        #expect(rest.phase(at: start + 134) == .over && rest.overtime(at: start + 134) == 14)
        #expect(rest.endsAt == start + 120)
    }

    @Test func pausesResumesRestartsAndClears() {
        var rest = RestTimer()
        rest.start(length: 120, for: nil, at: start)
        rest.pause(at: start + 48)
        #expect(rest.phase(at: start + 5000) == .paused && rest.remaining(at: start + 5000) == 72 && rest.endsAt == nil)
        rest.resume(at: start + 5000)
        #expect(rest.remaining(at: start + 5010) == 62)
        rest.restart(at: start + 6000)
        #expect(rest.remaining(at: start + 6000) == 120)
        rest.clear()
        #expect(rest.phase(at: start + 6001) == .idle && rest.length == 120)
    }

    @Test func survivesBeingStored() throws {
        var rest = RestTimer()
        rest.start(length: 90, for: UUID(), at: start)
        let back = try JSONDecoder().decode(RestTimer.self, from: JSONEncoder().encode(rest))
        #expect(back == rest && back.remaining(at: start + 30) == 60)
    }

    @Test func lengthStaysInRange() {
        #expect(RestTimer.adjusted(120, by: 15) == 135)
        #expect(RestTimer.adjusted(15, by: -15) == 15)
    }

    @Test func theLengthThatIsSetCanBePicked() {
        let usual = RestTimer.choices(with: 120)
        #expect(usual.contains(120) && Set(usual).count == usual.count)
        #expect(RestTimer.choices(with: 105) == (usual + [105]).sorted())
    }
}

@Suite struct KeypadTests {
    @Test func opensWithTheGreyValueAndTypingReplacesIt() {
        var pad = Keypad(field: .weight, loaded: 60)
        #expect(pad.value == 60 && pad.text == "60" && !pad.wasTyped)
        pad.digit(6); pad.digit(5)
        #expect(pad.value == 65 && pad.wasTyped)
    }

    @Test func stepKeysFollowTheUnit() {
        var pounds = Keypad(field: .weight, loaded: 60, weightUnit: .lb)
        pounds.stepBy(1)
        #expect(pounds.value == 65)
        var kilos = Keypad(field: .weight, loaded: 60, weightUnit: .kg)
        kilos.stepBy(-1)
        #expect(kilos.value == 57.5 && kilos.text == "57.5")
        var empty = Keypad(field: .weight, loaded: 0)
        empty.stepBy(-1)
        #expect(empty.value == 0)
    }

    @Test func decimalsAndDelete() {
        var pad = Keypad(field: .weight, loaded: nil)
        #expect(pad.value == nil)
        for d in [6, 2] { pad.digit(d) }
        pad.decimal(); pad.digit(5); pad.decimal()
        #expect(pad.value == 62.5)
        pad.delete(); pad.delete()
        #expect(pad.value == 62)
        var reps = Keypad(field: .reps, loaded: 9)
        reps.decimal()
        #expect(reps.value == 9)
        reps.delete()
        #expect(reps.value == nil)
    }

    @Test func assistanceKeepsItsSign() {
        var pad = Keypad(field: .weight, loaded: 0, allowsNegative: true)
        #expect(pad.display == "BW")
        pad.stepBy(-1)
        #expect(pad.display == "−5")
        pad.digit(4); pad.digit(0)
        #expect(pad.value == -40 && pad.display == "−40")
        var added = Keypad(field: .weight, loaded: 0, allowsNegative: true)
        added.digit(2); added.digit(5)
        #expect(added.value == 25 && added.display == "+25")
    }

    @Test func timeIsTypedLikeAClock() {
        var pad = Keypad(field: .time, loaded: 50)
        #expect(pad.display == "0:50" && pad.value == 50)
        for d in [1, 3, 0] { pad.digit(d) }
        #expect(pad.value == 90 && pad.display == "1:30")
        #expect(Keypad(field: .time, loaded: 3723).value == 3723)
    }
}

@Suite struct MeasureTests {
    @Test func bestSetRanksByEstimatedMaxAndShowsTheSet() throws {
        let best = try #require(Headline.of(logged("incline-db-press", [weighted(60, 10), weighted(65, 5), weighted(70, 1)])))
        #expect(best.values == weighted(60, 10))
        #expect(Format.headline(best) == "10 × 60 lb")
        #expect(abs(WeightUnit.lb.fromKg(best.score) - 80) < 0.001)
    }

    @Test func eachKindHasItsMeasure() {
        #expect(Headline.of(logged("pull-up", [weighted(nil, 7), weighted(nil, 9)])).map(Format.headline) == "9 reps")
        #expect(Headline.of(logged("band-pull-apart", [SetValues(reps: 15)])).map(Format.headline) == "15 reps")
        #expect(Headline.of(logged("high-plank", [SetValues(seconds: 45), SetValues(seconds: 60)])).map(Format.headline) == "1:00")
        let walk = logged("incline-treadmill-walk", [SetValues(seconds: 900, distance: 0.5, distanceUnit: .mi), SetValues(seconds: 600, distance: 1.1, distanceUnit: .mi)])
        #expect(Headline.of(walk).map(Format.headline) == "1.10 mi")
        #expect(Headline.of(logged("incline-treadmill-walk", [SetValues(seconds: 900)])).map(Format.headline) == "15:00")
    }

    @Test func addedWeightCountsInABodyweightBest() {
        func best(_ sets: SetValues..., body: Double? = nil) -> String? { Headline.of(logged("pull-up", sets), bodyKg: body).map(Format.headline) }
        #expect(best(weighted(nil, 10), weighted(45, 5)) == "5 × +45 lb")
        #expect(best(weighted(nil, 20), weighted(10, 1)) == "20 reps")
        #expect(best(weighted(-50, 10), weighted(-30, 8)) == "8 × −30 lb")
        #expect(best(weighted(20, 5, .kg), weighted(45, 5)) == "5 × +45 lb")
        // The lighter the body, the more the plates are.
        #expect(best(weighted(nil, 14), weighted(45, 5), body: 60) == "5 × +45 lb")
        #expect(best(weighted(nil, 14), weighted(45, 5), body: 110) == "14 reps")
    }

    @Test func theFirstAddedWeightCanBeANewBest() {
        let first = session("2026-12-01", [logged("pull-up", [weighted(nil, 10)])])
        let second = session("2026-12-05", [logged("pull-up", [weighted(45, 5)])])
        let third = session("2026-12-09", [logged("pull-up", [weighted(nil, 11)])])
        let history = History([first, second, third])
        #expect(history.bests(in: second).map { Format.headline($0.headline) } == ["5 × +45 lb"])
        #expect(history.bests(in: third).isEmpty)
        #expect(history.headlines(for: "pull-up").map(\.headline.measure) == [.load, .load, .load])
        #expect(history.bestDay(for: "pull-up") == day("2026-12-05"))
    }

    @Test func losingWeightDoesNotUndoABest() {
        var heavy = session("2026-06-01", [logged("pull-up", [weighted(nil, 10)])]), light = session("2026-12-01", [logged("pull-up", [weighted(nil, 11)])])
        (heavy.bodyKg, light.bodyKg) = (100, 80)
        #expect(History([heavy, light]).bests(in: light).map { Format.headline($0.headline) } == ["11 reps"])
    }

    @Test func aMatchedBestKeepsItsFirstDay() {
        let history = History(["2026-12-01", "2026-12-05", "2026-12-09"].map { session($0, [logged("front-squat", [weighted($0 == "2026-12-01" ? 95 : 135, 5)])]) })
        #expect(history.bestDay(for: "front-squat") == day("2026-12-05"))
    }

    @Test func aDistanceTakesOverFromTimes() {
        func walk(_ on: String, _ seconds: Int, _ miles: Double?) -> LoggedSession {
            session(on, [logged("incline-treadmill-walk", [SetValues(seconds: seconds, distance: miles, distanceUnit: miles == nil ? nil : .mi)])])
        }
        let history = History([walk("2026-12-01", 900, nil), walk("2026-12-02", 600, 0.5), walk("2026-12-03", 1200, nil), walk("2026-12-04", 600, 0.6)])
        #expect(history.sessions.map { history.bests(in: $0).count } == [0, 0, 0, 1])
    }

    @Test func unitsCompareFairly() {
        let history = History([session("2026-12-01", [logged("front-squat", [weighted(100, 5, .kg)])]),
                               session("2026-12-05", [logged("front-squat", [weighted(200, 5, .lb)])])])
        #expect(history.best(for: "front-squat").map(Format.headline) == "5 × 100 kg")
    }

    @Test func onlyDatesFarBackSayTheirYear() {
        let today = day("2027-01-05")
        #expect(!Format.lastDone(day("2026-12-19"), today: today).contains("2026"))
        #expect(Format.lastDone(day("2026-01-19"), today: today).contains("2026"))
        #expect(Format.longDay(day("2025-12-19"), today: today).contains("2025") && Format.shortDay(day("2025-12-19"), today: today).contains("2025"))
    }

    @Test func bestYetNeedsSomethingToBeat() {
        let first = session("2026-12-01", [logged("incline-db-press", [weighted(60, 9)]), logged("pull-up", [weighted(nil, 9)])])
        let second = session("2026-12-05", [logged("incline-db-press", [weighted(60, 10)]), logged("pull-up", [weighted(nil, 9)]),
                                            logged("high-plank", [SetValues(seconds: 60)])])
        let history = History([first, second])
        #expect(history.bests(in: second).map(\.exerciseID) == ["incline-db-press"])
        #expect(history.bests(in: first).isEmpty)
    }
}

@Suite struct InsightTests {
    let today = day("2026-12-19")

    @Test func risingNeedsThreeRisesInARow() {
        func history(_ reps: [Int]) -> History {
            History(reps.enumerated().map { session("2026-12-\(10 + $0.offset)", [logged("pull-up", [weighted(nil, $0.element)])]) })
        }
        #expect(Insights.rising(history: history([6, 7, 8, 9]), catalog: catalog, units: lb)
            == [Insight(kind: .rising, title: "Pull-Up", figures: ["7", "8", "9"], caption: "reps, up 3 sessions in a row")])
        #expect(Insights.rising(history: history([7, 8, 9]), catalog: catalog, units: lb).isEmpty)
        #expect(Insights.rising(history: history([6, 7, 7, 9]), catalog: catalog, units: lb).isEmpty)
    }

    @Test func risingWeightsNameTheirUnitOnce() {
        let history = History([50, 55, 60, 65].enumerated().map { session("2026-12-\(10 + $0.offset)", [logged("incline-db-press", [weighted($0.element, 8)])]) })
        let insight = Insights.rising(history: history, catalog: catalog, units: lb).first
        #expect(insight?.figures == ["8 × 55", "8 × 60", "8 × 65"])
        #expect(insight?.unit == "lb")
    }

    @Test func volumeNeedsFifteenPercent() {
        func history(_ before: Double, _ now: Double) -> History {
            History([session("2026-12-10", [logged("front-squat", [weighted(before, 10)])]), session("2026-12-17", [logged("front-squat", [weighted(now, 10)])])])
        }
        #expect(Insights.volumeChanges(history: history(100, 79), catalog: catalog, today: today).first == Insight(kind: .volume, title: "Lower body", figures: ["21%"], caption: "less volume than last week"))
        #expect(Insights.volumeChanges(history: history(100, 115), catalog: catalog, today: today).count == 1)
        #expect(Insights.volumeChanges(history: history(100, 110), catalog: catalog, today: today).isEmpty)
    }

    @Test func untrainedMeansFifteenToSixtyDays() {
        func history(_ on: String) -> History { History([session(on, [logged("standing-calf-raise", [weighted(100, 10)])])]) }
        #expect(Insights.untrained(history: history("2026-12-03"), catalog: catalog, today: today).contains(Insight(kind: .untrained, title: "Calves", figures: ["16 days"], caption: "since last trained")))
        #expect(Insights.untrained(history: history("2026-12-05"), catalog: catalog, today: today).isEmpty)
        #expect(Insights.untrained(history: history("2026-10-01"), catalog: catalog, today: today).isEmpty)
    }
}

@Suite struct HealthTests {
    func activity(_ ids: String...) -> HealthPlan.Activity {
        let one = SetValues(weight: 10, weightUnit: .lb, reps: 5, seconds: 600, distance: 1, distanceUnit: .mi)
        return HealthPlan.activity(for: session("2026-12-19", ids.map { logged($0, [one]) }), catalog: catalog)
    }

    @Test func activityFollowsWhatWasDone() {
        #expect(activity("incline-db-press", "incline-treadmill-walk") == .strength)
        #expect(activity("pull-up") == .strength)
        #expect(activity("incline-treadmill-walk") == .walking)
        #expect(activity("treadmill-running") == .running)
        #expect(activity("stationary-bike", "air-bike") == .cycling)
        #expect(activity("rowing-machine") == .rowing)
        #expect(activity("elliptical-trainer") == .elliptical)
        #expect(activity("stair-climber") == .stairClimbing)
        #expect(activity("running", "cycling") == .mixedCardio)
        #expect(activity("burpees") == .mixedCardio)
        #expect(activity("cat-cow", "bench-hamstring-stretch") == .flexibility)
        #expect(activity("running", "cat-cow") == .running)
    }

    @Test func energyUsesEachShareOfTheTime() throws {
        let walk = logged("incline-treadmill-walk", [SetValues(seconds: 1200, distance: 1, distanceUnit: .mi)])
        let press = logged("incline-db-press", [weighted(60, 10), weighted(60, 10)])
        let done = session("2026-12-19", [walk, press], minutes: 60)
        let shares = HealthPlan.shares(of: done)
        #expect(shares.map(\.seconds) == [1200, 2400])
        let plan = HealthPlan(session: done, catalog: catalog, bodyMassKg: 80)
        let expected = 8.0 * 80 * 1200 / 3600 + 6.0 * 80 * 2400 / 3600
        let energy = try #require(plan.kilocalories)
        #expect(abs(energy - expected) < 0.001)
        #expect(abs((plan.distances[.walkingRunning] ?? 0) - 1609.344) < 0.001)
        #expect(HealthPlan(session: done, catalog: catalog, bodyMassKg: nil).kilocalories == nil)
    }
}
