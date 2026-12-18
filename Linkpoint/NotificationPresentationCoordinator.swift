// NotificationPresentationCoordinator.swift — Pure-Swift coordinator for live
// simulator alert toasts, blocking simulator alert modal dialogs, and automatic
// LoadURL caution popups (parity with Kaleaon/Linkpoint-Android#305).
//
// Compiled in both `LinkpointCore` (SwiftPM `swift test`) and the iOS app
// target (`Linkpoint.xcodeproj`) with zero UIKit or `linkpoint_base` imports.

import Foundation
import Observation

/// Coordinates live on-screen presentation of incoming simulator alerts and
/// scripted `LoadURL` links.
///
/// - Non-modal `.simulatorAlert` records (`modal == false`) appear as floating
///   toasts capped at `maxVisibleToasts` simultaneous cards, coalescing
///   identical messages within `coalesceWindowMs`, and auto-dismissing after
///   `toastAutoDismissMs` without marking the notification read.
/// - Modal `.simulatorAlert` records (`modal == true`) are queued FIFO in
///   `pendingModalAlerts` and surfaced via `activeModalAlert`, even when Do Not
///   Disturb is active (silently under DND).
/// - Live `.webLink` records are queued FIFO and auto-opened via
///   `pendingWebLinkModal` when Do Not Disturb is off.
/// - `activeModalAlert` and `pendingWebLinkModal` are strictly mutually
///   exclusive so only one modal displays at a time; dismissing one promotes
///   the next queued modal automatically.
/// - Restored historical notifications registered via `ingestRestoredHistory`
///   never replay as popups or chimes on login/reconnect.
@MainActor
@Observable
public final class NotificationPresentationCoordinator {
    public static let maxVisibleToasts = 2
    public static let coalesceWindowMs: Int64 = 3_000
    public static let defaultToastAutoDismissMs: Int64 = 6_000

    public typealias TimerCanceller = @MainActor () -> Void
    public typealias TimerScheduler = @MainActor (_ delayMs: Int64, _ action: @escaping @MainActor () -> Void) -> TimerCanceller

    /// Currently visible floating non-modal simulator alert toasts (max 2).
    public private(set) var activeAlertToasts: [NotificationRecord] = []

    /// FIFO queue of pending modal simulator alerts (`modal == true`).
    public private(set) var pendingModalAlerts: [NotificationRecord] = []

    /// Active blocking simulator alert modal awaiting explicit `OK` acknowledgment.
    public private(set) var activeModalAlert: NotificationRecord?

    /// Active `LoadURL` / `IM_GOTO_URL` caution modal awaiting host confirmation.
    public private(set) var pendingWebLinkModal: NotificationRecord?

    /// Monotonic counter incremented whenever live alert feedback (sound/haptic)
    /// should fire while Do Not Disturb is off. SwiftUI views can bind
    /// `.gatedSensoryFeedback` to this tick.
    public private(set) var alertFeedbackTick: Int = 0

    @ObservationIgnored private let isDoNotDisturb: () -> Bool
    @ObservationIgnored private let onPlayAlertFeedback: () -> Void
    @ObservationIgnored private let onMarkNotificationRead: (String) -> Void
    @ObservationIgnored private let onMarkWebLinkOpened: (String) -> Void
    @ObservationIgnored private let clockMs: () -> Int64
    @ObservationIgnored private let toastAutoDismissMs: Int64
    @ObservationIgnored private let timerScheduler: TimerScheduler

    @ObservationIgnored private var modalAlertQueue: [NotificationRecord] = []
    @ObservationIgnored private var webLinkQueue: [NotificationRecord] = []
    @ObservationIgnored private var toastCancellers: [String: TimerCanceller] = [:]
    @ObservationIgnored private var coalescedToastIds: [String: [String]] = [:]
    @ObservationIgnored private var lastToastAtByKey: [String: Int64] = [:]
    @ObservationIgnored private var toastKeyById: [String: String] = [:]
    @ObservationIgnored private var restoredHistoryIds: Set<String> = []

    public init(
        isDoNotDisturb: @escaping () -> Bool = { false },
        onPlayAlertFeedback: @escaping () -> Void = {},
        onMarkNotificationRead: @escaping (String) -> Void = { _ in },
        onMarkWebLinkOpened: @escaping (String) -> Void = { _ in },
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) },
        toastAutoDismissMs: Int64 = NotificationPresentationCoordinator.defaultToastAutoDismissMs,
        timerScheduler: @escaping TimerScheduler = NotificationPresentationCoordinator.defaultTimerScheduler
    ) {
        self.isDoNotDisturb = isDoNotDisturb
        self.onPlayAlertFeedback = onPlayAlertFeedback
        self.onMarkNotificationRead = onMarkNotificationRead
        self.onMarkWebLinkOpened = onMarkWebLinkOpened
        self.clockMs = clockMs
        self.toastAutoDismissMs = toastAutoDismissMs
        self.timerScheduler = timerScheduler
    }

    public static func defaultTimerScheduler(
        delayMs: Int64,
        action: @escaping @MainActor () -> Void
    ) -> TimerCanceller {
        let clampedMs = max(0, delayMs)
        let task = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(clampedMs))
                guard !Task.isCancelled else { return }
                action()
            } catch {
                // Cancelled before expiration.
            }
        }
        return { task.cancel() }
    }

    /// Registers historical notifications restored from persistence on login or
    /// reconnect so they are never replayed as popups, toasts, or alert chimes.
    public func ingestRestoredHistory(_ records: [NotificationRecord]) {
        for record in records {
            restoredHistoryIds.insert(record.id)
        }
    }

    /// Routes a live incoming notification record to the appropriate surface.
    public func onLiveNotification(_ record: NotificationRecord) {
        guard record.isActive else { return }
        guard !restoredHistoryIds.contains(record.id) else { return }

        switch record.kind {
        case .simulatorAlert:
            if record.modal {
                enqueueModalAlert(record)
            } else {
                enqueueAlertToast(record)
            }
        case .webLink:
            enqueueWebLink(record)
        case .offer, .scriptDialog, .scriptPermission:
            break
        }
    }

    /// Manually dismisses a floating toast card, cancelling its auto-dismiss
    /// timer and marking the toast (and any coalesced duplicates) read.
    public func dismissAlertToast(id: String) {
        cancelToastTimer(id: id)
        toastKeyById.removeValue(forKey: id)
        let extras = coalescedToastIds.removeValue(forKey: id) ?? []
        let beforeCount = activeAlertToasts.count
        activeAlertToasts.removeAll { $0.id == id }
        guard activeAlertToasts.count != beforeCount else { return }

        onMarkNotificationRead(id)
        for duplicateId in extras {
            onMarkNotificationRead(duplicateId)
        }
    }

    /// Acknowledges a modal simulator alert, marking it read and promoting the
    /// next queued modal (if any).
    public func acknowledgeModalAlert(id: String) {
        let acknowledged: Bool
        if activeModalAlert?.id == id {
            if modalAlertQueue.first?.id == id {
                modalAlertQueue.removeFirst()
            } else {
                modalAlertQueue.removeAll { $0.id == id }
            }
            activeModalAlert = nil
            syncModalState()
            acknowledged = true
        } else {
            let before = modalAlertQueue.count
            modalAlertQueue.removeAll { $0.id == id }
            acknowledged = modalAlertQueue.count != before
            if acknowledged {
                syncModalState()
            }
        }

        if acknowledged {
            onMarkNotificationRead(id)
        }
    }

    /// Removes a modal simulator alert from the active slot or queue without
    /// marking it read (used when a region restart is cancelled, superseded,
    /// or cleared by leaving the region).
    public func removeModalAlert(id: String) {
        if activeModalAlert?.id == id {
            if modalAlertQueue.first?.id == id {
                modalAlertQueue.removeFirst()
            } else {
                modalAlertQueue.removeAll { $0.id == id }
            }
            activeModalAlert = nil
            syncModalState()
        } else {
            let before = modalAlertQueue.count
            modalAlertQueue.removeAll { $0.id == id }
            if modalAlertQueue.count != before {
                syncModalState()
            }
        }
    }

    /// Manually opens `LoadUrlCautionModalView` (e.g. from the Notification
    /// Center drawer). Pauses any currently visible modal alert at the head of
    /// `modalAlertQueue` so modals never overlap.
    public func openWebLinkCaution(_ record: NotificationRecord) {
        if pendingWebLinkModal?.id == record.id { return }
        webLinkQueue.removeAll { $0.id == record.id }
        if let current = pendingWebLinkModal {
            webLinkQueue.insert(current, at: 0)
        }
        if activeModalAlert != nil {
            activeModalAlert = nil
        }
        pendingWebLinkModal = record
    }

    /// Closes the current `LoadUrlCautionModalView` and promotes the next
    /// queued modal (if any).
    public func dismissWebLinkCaution(markRead: Bool = true) {
        guard let current = pendingWebLinkModal else { return }
        pendingWebLinkModal = nil
        syncModalState()
        if markRead {
            onMarkNotificationRead(current.id)
        }
    }

    /// Marks the active `LoadURL` record as opened and closes the caution modal,
    /// promoting the next queued modal without double-marking read.
    public func markWebLinkOpenedAndDismiss() {
        guard let current = pendingWebLinkModal else { return }
        pendingWebLinkModal = nil
        syncModalState()
        onMarkWebLinkOpened(current.id)
    }

    /// Clears all active toasts, cancels all timers, and resets modal queues
    /// and coalescing/restored-history state (called on disconnect, logout,
    /// and account switch).
    public func reset() {
        for cancel in toastCancellers.values {
            cancel()
        }
        toastCancellers.removeAll()
        coalescedToastIds.removeAll()
        lastToastAtByKey.removeAll()
        toastKeyById.removeAll()
        modalAlertQueue.removeAll()
        webLinkQueue.removeAll()
        restoredHistoryIds.removeAll()
        activeAlertToasts = []
        pendingModalAlerts = []
        activeModalAlert = nil
        pendingWebLinkModal = nil
    }

    // MARK: - Internal Queue & Timer Management

    private func enqueueModalAlert(_ record: NotificationRecord) {
        if activeModalAlert?.id == record.id {
            activeModalAlert = record
            if let index = modalAlertQueue.firstIndex(where: { $0.id == record.id }) {
                modalAlertQueue[index] = record
                pendingModalAlerts = modalAlertQueue
            }
            return
        }
        if let index = modalAlertQueue.firstIndex(where: { $0.id == record.id }) {
            modalAlertQueue[index] = record
            syncModalState()
            return
        }
        modalAlertQueue.append(record)
        syncModalState()
        if !isDoNotDisturb() {
            triggerAlertFeedback()
        }
    }

    private func enqueueWebLink(_ record: NotificationRecord) {
        guard !isDoNotDisturb() else { return }
        if pendingWebLinkModal?.id == record.id || webLinkQueue.contains(where: { $0.id == record.id }) {
            return
        }
        webLinkQueue.append(record)
        syncModalState()
        triggerAlertFeedback()
    }

    private func enqueueAlertToast(_ record: NotificationRecord) {
        guard !isDoNotDisturb() else { return }
        guard !activeAlertToasts.contains(where: { $0.id == record.id }) else { return }
        let key = coalesceKey(for: record)
        let now = clockMs()
        pruneExpiredCoalesceKeys(now: now)

        if let lastShown = lastToastAtByKey[key], now - lastShown < Self.coalesceWindowMs {
            if let visibleMatch = activeAlertToasts.last(where: { toastKeyById[$0.id] == key }),
               visibleMatch.id != record.id {
                var duplicates = coalescedToastIds[visibleMatch.id] ?? []
                if !duplicates.contains(record.id) {
                    duplicates.append(record.id)
                    coalescedToastIds[visibleMatch.id] = duplicates
                }
            }
            return
        }

        lastToastAtByKey[key] = now
        var current = activeAlertToasts
        while current.count >= Self.maxVisibleToasts {
            let evicted = current.removeFirst()
            cancelToastTimer(id: evicted.id)
            coalescedToastIds.removeValue(forKey: evicted.id)
            toastKeyById.removeValue(forKey: evicted.id)
        }
        current.append(record)
        toastKeyById[record.id] = key
        activeAlertToasts = current
        scheduleToastAutoDismiss(id: record.id)
        triggerAlertFeedback()
    }

    private func expireToast(id: String) {
        toastCancellers.removeValue(forKey: id)
        toastKeyById.removeValue(forKey: id)
        coalescedToastIds.removeValue(forKey: id)
        activeAlertToasts.removeAll { $0.id == id }
    }

    private func scheduleToastAutoDismiss(id: String) {
        cancelToastTimer(id: id)
        toastCancellers[id] = timerScheduler(toastAutoDismissMs) { [weak self] in
            self?.expireToast(id: id)
        }
    }

    private func cancelToastTimer(id: String) {
        if let cancel = toastCancellers.removeValue(forKey: id) {
            cancel()
        }
    }

    private func syncModalState() {
        pendingModalAlerts = modalAlertQueue
        if activeModalAlert != nil || pendingWebLinkModal != nil {
            return
        }
        if let nextAlert = modalAlertQueue.first {
            activeModalAlert = nextAlert
            return
        }
        if !webLinkQueue.isEmpty {
            pendingWebLinkModal = webLinkQueue.removeFirst()
        }
    }

    private func pruneExpiredCoalesceKeys(now: Int64) {
        lastToastAtByKey = lastToastAtByKey.filter { _, timestamp in
            now - timestamp < Self.coalesceWindowMs
        }
    }

    private func coalesceKey(for record: NotificationRecord) -> String {
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = record.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = record.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(title)\u{0000}\(subtitle)\u{0000}\(body)"
    }

    private func triggerAlertFeedback() {
        alertFeedbackTick &+= 1
        onPlayAlertFeedback()
    }
}
