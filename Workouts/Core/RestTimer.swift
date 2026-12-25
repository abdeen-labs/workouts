// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation

/// The rest timer, stored as timestamps. Nothing ticks: every reading is worked out from `now`.
struct RestTimer: Codable, Sendable, Equatable {
    static let standardLength = 120
    static let step = 15
    static let lengths = 15...900

    enum Phase: Sendable, Equatable { case idle, running, paused, over }

    /// Seconds the rest should last.
    var length: Int
    var startedAt: Date?
    /// Set while paused: how much had run by then.
    var pausedElapsed: TimeInterval?
    /// The session exercise whose set started it.
    var exerciseID: UUID?

    init(length: Int = standardLength) { self.length = length }

    func elapsed(at now: Date) -> TimeInterval {
        if let pausedElapsed { return pausedElapsed }
        return startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
    }

    func phase(at now: Date) -> Phase {
        guard startedAt != nil || pausedElapsed != nil else { return .idle }
        if elapsed(at: now) >= Double(length) { return .over }
        return pausedElapsed == nil ? .running : .paused
    }

    /// Whole seconds left, rounded up so the first second reads 2:00.
    func remaining(at now: Date) -> Int { max(0, Int((Double(length) - elapsed(at: now)).rounded(.up))) }
    func overtime(at now: Date) -> Int { max(0, Int(elapsed(at: now) - Double(length))) }

    /// The share of the rest that is left.
    func fraction(at now: Date) -> Double {
        guard length > 0, phase(at: now) != .idle else { return 0 }
        return phase(at: now) == .over ? 1 : max(0, min(1, 1 - elapsed(at: now) / Double(length)))
    }

    /// When a running rest reaches zero.
    var endsAt: Date? {
        guard pausedElapsed == nil else { return nil }
        return startedAt?.addingTimeInterval(Double(length))
    }

    mutating func start(length: Int, for exercise: UUID?, at now: Date) {
        self.length = length
        startedAt = now
        pausedElapsed = nil
        exerciseID = exercise
    }

    mutating func restart(at now: Date) {
        startedAt = now
        pausedElapsed = nil
    }

    mutating func pause(at now: Date) {
        guard phase(at: now) == .running else { return }
        pausedElapsed = elapsed(at: now)
        startedAt = nil
    }

    mutating func resume(at now: Date) {
        guard let elapsed = pausedElapsed else { return }
        startedAt = now.addingTimeInterval(-elapsed)
        pausedElapsed = nil
    }

    /// Skip while resting, dismiss once over.
    mutating func clear() {
        startedAt = nil
        pausedElapsed = nil
        exerciseID = nil
    }

    /// The usual ones to pick from, with the one that is set now.
    static func choices(with length: Int) -> [Int] {
        Set([30, 45, 60, 75, 90, 120, 150, 180, 240, 300, length]).sorted()
    }

    static func adjusted(_ length: Int, by delta: Int) -> Int {
        min(max(length + delta, lengths.lowerBound), lengths.upperBound)
    }
}
