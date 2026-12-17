// EventReminderNotificationCoordinator.swift — `UNUserNotificationCenter`
// coordinator for scheduled event teleport reminders with interactive
// "Teleport Now" and "Snooze 10 min" notification actions.
//
// Pure-Swift payload/category helpers compile unconditionally in `LinkpointCore`
// for `swift test`; `UNUserNotificationCenter` calls are guarded with
// `#if canImport(UserNotifications)`.

import Foundation
import Observation
#if canImport(UserNotifications)
    import UserNotifications
#endif

/// Mirrors `UNAuthorizationStatus` without requiring `UserNotifications` on
/// non-Apple platforms.
public enum EventReminderNotificationAuthState: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case provisional
    case denied
    case unavailable

    public var isAuthorized: Bool {
        self == .authorized || self == .provisional
    }
}

/// Pure-Swift notification payload representation for deterministic unit testing
/// and `UNMutableNotificationContent` construction.
public struct EventReminderNotificationPayload: Equatable, Sendable {
    public let identifier: String
    public let title: String
    public let body: String
    public let categoryIdentifier: String
    public let fireDate: Date
    public let userInfo: [String: String]
}

/// Coordinates local notification category registration, permission checks,
/// scheduling, cancellation, and interactive response routing for
/// `ScheduledEventReminder` items.
@MainActor
@Observable
public final class EventReminderNotificationCoordinator {
    public static let categoryIdentifier = "EVENT_TELEPORT_REMINDER"
    public static let actionTeleportNow = "EVENT_REMINDER_TELEPORT_NOW"
    public static let actionSnooze10Min = "EVENT_REMINDER_SNOOZE_10_MIN"
    public static let notificationIdPrefix = "linkpoint.event.reminder."
    public static let snoozeMinutes = 10

    public static let userInfoReminderId = "reminderId"
    public nonisolated static let userInfoSlurl = "slurl"
    public nonisolated static let userInfoHttpsSlurl = "httpsSlurl"
    public static let userInfoTitle = "eventTitle"
    public static let userInfoRegion = "regionName"

    public private(set) var authorizationState: EventReminderNotificationAuthState = .notDetermined

    /// Routes a tapped "Teleport Now" SLurl through the app's SLurl/teleport handler.
    @ObservationIgnored public var onTeleportSlurl: ((String) -> Void)?

    /// Snoozes a reminder by `snoozeMinutes` in `EventReminderStore` and awaits
    /// rescheduling its local notification with the active app locale.
    @ObservationIgnored public var onSnoozeReminder: ((String, Int) async -> Void)?

    public init() {}

    public static func notificationIdentifier(for reminderId: String) -> String {
        "\(notificationIdPrefix)\(reminderId)"
    }

    /// Builds a pure-Swift notification payload from a `ScheduledEventReminder`.
    public static func makePayload(
        for reminder: ScheduledEventReminder,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> EventReminderNotificationPayload {
        let localStart = reminder.formattedLocalStart(locale: locale, timeZone: timeZone)
        let body: String
        if !reminder.regionName.isEmpty {
            body = "\(localStart) · \(reminder.regionName)"
        } else {
            body = localStart
        }

        var userInfo: [String: String] = [
            userInfoReminderId: reminder.id,
            userInfoTitle: reminder.effectiveTitle,
            userInfoRegion: reminder.regionName,
        ]
        if let schemeSlurl = reminder.schemeSlurl {
            userInfo[userInfoSlurl] = schemeSlurl
        }
        if let httpsSlurl = reminder.httpsSlurl {
            userInfo[userInfoHttpsSlurl] = httpsSlurl
        }

        return EventReminderNotificationPayload(
            identifier: notificationIdentifier(for: reminder.id),
            title: reminder.effectiveTitle,
            body: body,
            categoryIdentifier: categoryIdentifier,
            fireDate: reminder.fireDate,
            userInfo: userInfo
        )
    }

    /// Extracts the preferred teleport SLurl from notification `userInfo`.
    public nonisolated static func extractSlurl(from userInfo: [AnyHashable: Any]) -> String? {
        if let scheme = userInfo[userInfoSlurl] as? String, !scheme.isEmpty {
            return scheme
        }
        if let https = userInfo[userInfoHttpsSlurl] as? String, !https.isEmpty {
            return https
        }
        return nil
    }

    #if canImport(UserNotifications)
        /// Builds the `EVENT_TELEPORT_REMINDER` notification category with
        /// **Teleport Now** and **Snooze 10 min** actions so callers can
        /// register all app categories in a single atomic batch.
        public func makeNotificationCategory(locale: Locale = .current) -> UNNotificationCategory {
            let teleportTitle = L10n.Shell.Calendar.teleportNow.localized(in: locale)
            let snoozeTitle = L10n.Shell.Calendar.snooze10Min.localized(in: locale)

            let teleportAction = UNNotificationAction(
                identifier: Self.actionTeleportNow,
                title: teleportTitle,
                options: [.foreground]
            )
            let snoozeAction = UNNotificationAction(
                identifier: Self.actionSnooze10Min,
                title: snoozeTitle,
                options: []
            )
            return UNNotificationCategory(
                identifier: Self.categoryIdentifier,
                actions: [teleportAction, snoozeAction],
                intentIdentifiers: [],
                options: [.customDismissAction]
            )
        }
    #endif

    /// Registers the `EVENT_TELEPORT_REMINDER` notification category with
    /// **Teleport Now** and **Snooze 10 min** actions without clobbering
    /// existing Voice or Direct-Reply categories.
    public func registerNotificationCategory(locale: Locale = .current) {
        #if canImport(UserNotifications)
            let category = makeNotificationCategory(locale: locale)
            let center = UNUserNotificationCenter.current()
            center.getNotificationCategories { existing in
                var updated = existing
                updated.update(with: category)
                center.setNotificationCategories(updated)
            }
        #endif
    }

    /// Refreshes and returns the current `UNUserNotificationCenter` authorization state.
    @discardableResult
    public func refreshAuthorizationStatus() async -> EventReminderNotificationAuthState {
        #if canImport(UserNotifications)
            let status = await withCheckedContinuation { continuation in
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    continuation.resume(returning: settings.authorizationStatus)
                }
            }
            let mapped = Self.mapAuthorizationStatus(status)
            authorizationState = mapped
            return mapped
        #else
            authorizationState = .unavailable
            return .unavailable
        #endif
    }

    /// Requests notification authorization if `.notDetermined`, returning the
    /// resulting authorization state.
    @discardableResult
    public func requestAuthorizationIfNeeded() async -> EventReminderNotificationAuthState {
        let current = await refreshAuthorizationStatus()
        guard current == .notDetermined else { return current }
        #if canImport(UserNotifications)
            let granted = await withCheckedContinuation { continuation in
                UNUserNotificationCenter.current().requestAuthorization(
                    options: [.alert, .sound, .badge]
                ) { allowed, _ in
                    continuation.resume(returning: allowed)
                }
            }
            let updated: EventReminderNotificationAuthState = granted ? .authorized : .denied
            authorizationState = updated
            return updated
        #else
            authorizationState = .unavailable
            return .unavailable
        #endif
    }

    /// Schedules (or replaces) the local notification for `reminder`.
    /// Returns `true` when scheduled, or `false` if notification permission is
    /// denied or unavailable.
    @discardableResult
    public func scheduleNotification(
        for reminder: ScheduledEventReminder,
        now: Date = Date(),
        locale: Locale = .current
    ) async -> Bool {
        let auth = await requestAuthorizationIfNeeded()
        guard auth.isAuthorized else { return false }

        #if canImport(UserNotifications)
            let payload = Self.makePayload(for: reminder, locale: locale)
            let content = UNMutableNotificationContent()
            content.title = payload.title
            content.body = payload.body
            content.sound = .default
            content.categoryIdentifier = payload.categoryIdentifier
            content.userInfo = payload.userInfo
            if #available(iOS 15.0, macOS 12.0, *) {
                content.interruptionLevel = .timeSensitive
            }

            let interval = max(payload.fireDate.timeIntervalSince(now), 5.0)
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: interval,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: payload.identifier,
                content: content,
                trigger: trigger
            )
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [payload.identifier])
            return await withCheckedContinuation { continuation in
                center.add(request) { error in
                    continuation.resume(returning: error == nil)
                }
            }
        #else
            return false
        #endif
    }

    /// Removes any pending or delivered notification for `reminderId`.
    public func cancelNotification(for reminderId: String) {
        #if canImport(UserNotifications)
            let identifier = Self.notificationIdentifier(for: reminderId)
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        #endif
    }

    #if canImport(UserNotifications)
        /// Handles interactive responses for `EVENT_TELEPORT_REMINDER`
        /// notifications. Returns `true` when this coordinator owns the response.
        public nonisolated func handleNotificationResponse(
            _ response: UNNotificationResponse,
            completionHandler: @escaping () -> Void
        ) -> Bool {
            let content = response.notification.request.content
            guard content.categoryIdentifier == Self.categoryIdentifier else {
                return false
            }

            let actionIdentifier = response.actionIdentifier
            let slurl = Self.extractSlurl(from: content.userInfo)
            let reminderId = content.userInfo[Self.userInfoReminderId] as? String

            Task { @MainActor [weak self] in
                defer { completionHandler() }
                guard let self else { return }

                switch actionIdentifier {
                case Self.actionTeleportNow, UNNotificationDefaultActionIdentifier:
                    if let slurl {
                        self.onTeleportSlurl?(slurl)
                    }
                case Self.actionSnooze10Min:
                    if let reminderId {
                        await self.onSnoozeReminder?(reminderId, Self.snoozeMinutes)
                    }
                default:
                    break
                }
            }
            return true
        }

        private static func mapAuthorizationStatus(
            _ status: UNAuthorizationStatus
        ) -> EventReminderNotificationAuthState {
            #if os(iOS)
                if status == .ephemeral {
                    return .authorized
                }
            #endif
            switch status {
            case .notDetermined:
                return .notDetermined
            case .authorized:
                return .authorized
            case .provisional:
                return .provisional
            case .denied:
                return .denied
            @unknown default:
                return .denied
            }
        }
    #endif
}
