// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// One measurement.
struct HeartReading: Sendable, Equatable {
    var date: Date
    var bpm: Int

    /// Whether it still says how fast the heart beats now. A monitor that was taken off says nothing any more.
    func isCurrent(at now: Date) -> Bool { now.timeIntervalSince(date) < 30 }
}

/// The heart rate through a workout: one byte for every five seconds since it started, 0 where nothing was measured. It is
/// this small because all past workouts are held in memory.
struct HeartRate: Sendable, Equatable {
    static let step = 5
    /// What a heart can do. Anything else is a bad measurement.
    private static let real = 25...250
    /// Twelve hours, for a workout that was never ended.
    private static let limit = 12 * 3600 / step

    private(set) var data = Data()

    init() {}
    init(data: Data) { self.data = data }

    /// From a file, which can say anything.
    init(bpm: [Int]) { data = Data(bpm.prefix(Self.limit).map { Self.real.contains($0) ? UInt8($0) : 0 }) }

    var bpm: [Int] { data.map(Int.init) }

    /// - Parameter seconds: Since the workout started.
    mutating func add(_ bpm: Int, at seconds: TimeInterval) {
        guard Self.real.contains(bpm), seconds >= 0, seconds < Double(Self.limit * Self.step) else { return }
        let slot = Int(seconds) / Self.step
        if slot >= data.count { data.append(Data(count: slot + 1 - data.count)) }
        data[slot] = UInt8(bpm)
    }

    var isEmpty: Bool { !data.contains { $0 > 0 } }

    /// Nil when nothing was measured, like the highest.
    var average: Int? {
        let measured = data.filter { $0 > 0 }
        guard !measured.isEmpty else { return nil }
        return Int((Double(measured.reduce(0) { $0 + Int($1) }) / Double(measured.count)).rounded())
    }

    var highest: Int? { data.max().flatMap { $0 > 0 ? Int($0) : nil } }

    var lowest: Int? { data.filter { $0 > 0 }.min().map(Int.init) }

    /// What a chart draws: the lowest and the highest in each of some equal parts of the workout.
    struct Bars: Sendable, Equatable {
        /// Nil where nothing was measured.
        var ranges: [ClosedRange<Int>?]
        /// All of them together.
        var seconds: Double

        /// The middle of one, since the workout started.
        func time(of bar: Int) -> Double { (Double(bar) + 0.5) / Double(ranges.count) * seconds }

        /// The measured one that is closest to a place between 0, the left end, and 1.
        func nearest(to place: Double) -> Int? {
            let place = place * Double(ranges.count) - 0.5
            return ranges.indices.filter { ranges[$0] != nil }.min { abs(Double($0) - place) < abs(Double($1) - place) }
        }
    }

    /// Fewer than asked for when the workout was too short to fill them.
    func bars(_ count: Int, over duration: TimeInterval) -> Bars {
        let slots = max(data.count, Int((duration / Double(Self.step)).rounded(.up))), count = max(0, min(count, slots))
        let ranges = (0..<count).map { i -> ClosedRange<Int>? in
            let measured = (slots * i / count..<slots * (i + 1) / count).compactMap { $0 < data.count && data[$0] > 0 ? Int(data[$0]) : nil }
            guard let low = measured.min(), let high = measured.max() else { return nil }
            return low...high
        }
        return Bars(ranges: ranges, seconds: Double(slots * Self.step))
    }
}

extension LoggedSession {
    /// The one that was being done this many seconds into the workout. A set is entered when it is over.
    func exercise(at seconds: TimeInterval) -> LoggedExercise? {
        let sets = exercises.flatMap { exercise in exercise.sets.compactMap { set in set.enteredAt.map { (exercise: exercise, end: $0) } } }.sorted { $0.end < $1.end }
        return (sets.first { $0.end >= start + seconds } ?? sets.last)?.exercise
    }
}
