// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Observation
import UserNotifications

/// What iOS says about notifications. Tests bring their own answers.
@MainActor struct NotificationAccess {
    /// Shows the question the first time. False when the answer is or was no.
    var request: () async -> Bool
    var isDenied: () async -> Bool

    static let system = NotificationAccess {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    } isDenied: {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

/// Keeps the reminders iOS is going to show in step with the app, so none of them says something that is no longer true.
@MainActor
final class ReminderWriter: NSObject {
    private static let shared = ReminderWriter()
    private nonisolated static let prefix = "reminder-"

    /// Follows the app until it is gone.
    static func follow(_ app: AppModel) {
        UNUserNotificationCenter.current().delegate = shared
        Task { [weak app] in
            var last: [Reminder]?
            for await reminders in Observations.untilFinished({ [weak app] in app.map { .next($0.reminders) } ?? .finish }) where reminders != last {
                last = reminders
                await write(reminders)
            }
        }
    }

    private static func write(_ reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        center.removeDeliveredNotifications(withIdentifiers: shown)
        for reminder in reminders { try? await center.add(request(reminder)) }
    }

    /// Without a time zone, so it comes at the same time of day after a flight.
    static func request(_ reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.text ?? ""
        content.sound = .default
        let time = DateComponents(year: reminder.day.year, month: reminder.day.month, day: reminder.day.day,
                                  hour: reminder.minute / 60, minute: reminder.minute % 60)
        return UNNotificationRequest(identifier: prefix + reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false))
    }
}

extension ReminderWriter: UNUserNotificationCenterDelegate {
    /// A tap on a reminder leads to Today, where the workout starts.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let isReminder = response.notification.request.identifier.hasPrefix(Self.prefix)
        // iOS calls this on the main thread and wants its answer there.
        MainActor.assumeIsolated { if isReminder { AppModel.current?.showToday() } }
        done()
    }
}
