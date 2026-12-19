// NotificationPresentationCoordinator.swift — Pure-Swift coordinator for live
// simulator alert toasts, blocking simulator alert modal dialogs, and automatic
// LoadURL caution popups (parity with Kaleaon/Linkpoint-Android#305).
//
// Compiled in both `LinkpointCore` (SwiftPM `swift test`) and the iOS app
// target (`Linkpoint.xcodeproj`) with zero UIKit or `linkpoint_base` imports.

import Foundation
import Observation

/// Conversation target identity used to suppress floating toasts when the
/// matching IM or group thread is already visible on screen.
public enum ToastConversationKind: Equatable, Sendable {
    case directMessage(partnerId: UUID)
    case groupMessage(groupId: UUID)
}

/// Payload target for a floating top-overlay toast card.
public enum FloatingToastTarget: Equatable, Sendable {
    case simulatorAlert(record: NotificationRecord)
    case directMessage(partnerId: UUID, partnerName: String)
    case groupMessage(groupId: UUID, groupName: String, senderName: String)
}

/// Floating top-overlay toast card model supporting dismiss-only simulator
/// alerts as well as interactive direct IM and group chat quick-reply toasts.
public struct FloatingToastItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let timestampMs: Int64
    /// Arrivals folded into this card by coalescing (1 = single).
    public let messageCount: Int
    public let target: FloatingToastTarget

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        body: String,
        timestampMs: Int64,
        messageCount: Int = 1,
        target: FloatingToastTarget
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.timestampMs = timestampMs
        self.messageCount = max(1, messageCount)
        self.target = target
    }

    public init(simulatorAlert record: NotificationRecord) {
        self.id = record.id
        self.title = record.title
        self.subtitle = record.subtitle
        self.body = record.body
        self.timestampMs = record.timestampMs
        self.messageCount = 1
        self.target = .simulatorAlert(record: record)
    }

    /// True for direct IM and group chat toasts that support inline quick-reply
    /// and tap-to-open-conversation; false for dismiss-only simulator alerts.
    public var supportsQuickReply: Bool {
        switch target {
        case .simulatorAlert:
            return false
        case .directMessage, .groupMessage:
            return true
        }
    }
}

/// Coordinates live on-screen presentation of incoming simulator alerts,
/// direct/group IM toasts, scripted `LoadURL` links, and sticky region restart
/// countdown banners.
///
/// - Non-modal `.simulatorAlert` records (`modal == false`), live 1-on-1 IMs,
///   and non-snoozed group messages appear as floating toasts capped at
///   `maxVisibleToasts` simultaneous cards, coalescing identical messages
///   within `coalesceWindowMs`, and auto-dismissing after `toastAutoDismissMs`
///   (quick-reply toasts after `quickReplyToastAutoDismissMs`)
///   without marking simulator alert notifications read.
/// - Expanding inline quick-reply on an IM or group toast pauses its
///   auto-dismiss timer until the reply field loses focus or collapses.
/// - Simulator alerts matching `RegionRestartAlertDetector` or
///   `RegionRestartCountdownPolicy` drive `activeRegionRestart`, bypassing Do
///   Not Disturb per `SystemDialogMoment.bypassesDoNotDisturb`.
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
    public nonisolated static let maxVisibleToasts = 2
    public nonisolated static let coalesceWindowMs: Int64 = 3_000
    public nonisolated static let defaultToastAutoDismissMs: Int64 = 6_000

    /// Quick-reply (direct IM / group) toasts live longer than
    /// dismiss-only alerts so there is time to read and answer
    /// inline (Android QuickReplyToastPolicy.TOAST_TTL_MS parity).
    public nonisolated static let quickReplyToastAutoDismissMs: Int64 = 10_000

    /// Arrivals older than this are replay/history, not live messages
    /// (Android QuickReplyToastPolicy.STALE_MESSAGE_MS parity).
    public nonisolated static let quickReplyStaleMessageMs: Int64 = 30_000

    /// True when a quick-reply arrival is too old to still be
    /// "incoming" and must not pop a toast. A future timestamp is
    /// clock skew, not staleness; an unknown (non-positive)
    /// timestamp never suppresses.
    public nonisolated static func isStaleQuickReplyArrival(
        timestampMs: Int64,
        nowMs: Int64
    ) -> Bool {
        timestampMs > 0 && nowMs - timestampMs > quickReplyStaleMessageMs
    }

    public typealias TimerCanceller = @MainActor () -> Void
    public typealias TimerScheduler = @MainActor (_ delayMs: Int64, _ action: @escaping @MainActor () -> Void) -> TimerCanceller

    /// Currently visible floating toasts across simulator alerts, direct IMs,
    /// and group chat messages (max 2).
    public private(set) var activeToasts: [FloatingToastItem] = []

    /// Currently visible floating non-modal simulator alert toasts (projection
    /// of `activeToasts` for backward compatibility).
    public var activeAlertToasts: [NotificationRecord] {
        activeToasts.compactMap { item in
            if case .simulatorAlert(let record) = item.target {
                return record
            }
            return nil
        }
    }

    /// Sticky region restart countdown state surfaced above the 3D viewport
    /// even under Do Not Disturb.
    public private(set) var activeRegionRestart: RegionRestartState?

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
    @ObservationIgnored private let isZenMode: () -> Bool
    @ObservationIgnored private let isConversationOpen: (ToastConversationKind) -> Bool
    @ObservationIgnored private let currentRegionName: () -> String?
    @ObservationIgnored private let onPlayAlertFeedback: () -> Void
    @ObservationIgnored private let onMarkNotificationRead: (String) -> Void
    @ObservationIgnored private let onMarkWebLinkOpened: (String) -> Void
    @ObservationIgnored private let clockMs: () -> Int64
    @ObservationIgnored private let toastAutoDismissMs: Int64
    @ObservationIgnored private let quickReplyToastAutoDismissMs: Int64
    @ObservationIgnored private let timerScheduler: TimerScheduler

    @ObservationIgnored private var modalAlertQueue: [NotificationRecord] = []
    @ObservationIgnored private var webLinkQueue: [NotificationRecord] = []
    @ObservationIgnored private var toastCancellers: [String: TimerCanceller] = [:]
    @ObservationIgnored private var pausedToastIds: Set<String> = []
    @ObservationIgnored private var coalescedToastIds: [String: [String]] = [:]
    @ObservationIgnored private var lastToastAtByKey: [String: Int64] = [:]
    @ObservationIgnored private var toastKeyById: [String: String] = [:]
    @ObservationIgnored private var restoredHistoryIds: Set<String> = []

    public init(
        isDoNotDisturb: @escaping () -> Bool = { false },
        isZenMode: @escaping () -> Bool = { false },
        isConversationOpen: @escaping (ToastConversationKind) -> Bool = { _ in false },
        currentRegionName: @escaping () -> String? = { nil },
        onPlayAlertFeedback: @escaping () -> Void = {},
        onMarkNotificationRead: @escaping (String) -> Void = { _ in },
        onMarkWebLinkOpened: @escaping (String) -> Void = { _ in },
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) },
        toastAutoDismissMs: Int64 = NotificationPresentationCoordinator.defaultToastAutoDismissMs,
        quickReplyToastAutoDismissMs: Int64 = NotificationPresentationCoordinator.quickReplyToastAutoDismissMs,
        timerScheduler: @escaping TimerScheduler = NotificationPresentationCoordinator.defaultTimerScheduler
    ) {
        self.isDoNotDisturb = isDoNotDisturb
        self.isZenMode = isZenMode
        self.isConversationOpen = isConversationOpen
        self.currentRegionName = currentRegionName
        self.onPlayAlertFeedback = onPlayAlertFeedback
        self.onMarkNotificationRead = onMarkNotificationRead
        self.onMarkWebLinkOpened = onMarkWebLinkOpened
        self.clockMs = clockMs
        self.toastAutoDismissMs = toastAutoDismissMs
        self.quickReplyToastAutoDismissMs = quickReplyToastAutoDismissMs
        self.timerScheduler = timerScheduler
    }

    public nonisolated static func defaultTimerScheduler(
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
            let restartClassification = classifyRegionRestart(record)
            if restartClassification != .none {
                applyRegionRestartClassification(restartClassification, record: record)
            }
            if record.modal {
                enqueueModalAlert(
                    record,
                    preemptsQueuedModals: restartClassification != .none
                )
            } else if restartClassification == .none {
                enqueueToast(FloatingToastItem(simulatorAlert: record))
            }
        case .webLink:
            enqueueWebLink(record)
        case .offer, .scriptDialog, .scriptPermission:
            break
        }
    }

    /// Routes a live incoming 1-on-1 instant message to the floating toast host.
    ///
    /// Suppressed when Do Not Disturb or Zen mode is active, when the sender is
    /// muted, when the target IM conversation is already open on screen, or
    /// when the arrival is stale (history replay after reconnect).
    public func onLiveDirectMessage(
        id: String,
        partnerId: UUID,
        partnerName: String,
        body: String,
        timestampMs: Int64,
        isMuted: Bool = false
    ) {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return }
        guard !restoredHistoryIds.contains(id) else { return }
        guard !Self.isStaleQuickReplyArrival(
            timestampMs: timestampMs, nowMs: clockMs()
        ) else { return }
        guard !isDoNotDisturb(), !isZenMode(), !isMuted else { return }
        guard !isConversationOpen(.directMessage(partnerId: partnerId)) else { return }

        let resolvedName = partnerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Resident"
            : partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let toast = FloatingToastItem(
            id: id,
            title: resolvedName,
            subtitle: "",
            body: trimmedBody,
            timestampMs: timestampMs,
            target: .directMessage(partnerId: partnerId, partnerName: resolvedName)
        )
        enqueueToast(toast)
    }

    /// Routes a live incoming group chat message to the floating toast host.
    ///
    /// Suppressed when Do Not Disturb or Zen mode is active, when the sender is
    /// muted, when the group is snoozed, when the target group conversation
    /// is already open on screen, or when the arrival is stale.
    public func onLiveGroupMessage(
        id: String,
        groupId: UUID,
        groupName: String,
        senderName: String,
        body: String,
        timestampMs: Int64,
        isMuted: Bool = false,
        isSnoozed: Bool = false
    ) {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return }
        guard !restoredHistoryIds.contains(id) else { return }
        guard !Self.isStaleQuickReplyArrival(
            timestampMs: timestampMs, nowMs: clockMs()
        ) else { return }
        guard !isDoNotDisturb(), !isZenMode(), !isMuted, !isSnoozed else { return }
        guard !isConversationOpen(.groupMessage(groupId: groupId)) else { return }

        let resolvedSender = senderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Resident"
            : senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedGroup = groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Group"
            : groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        let toast = FloatingToastItem(
            id: id,
            title: resolvedSender,
            subtitle: resolvedGroup,
            body: trimmedBody,
            timestampMs: timestampMs,
            target: .groupMessage(groupId: groupId, groupName: resolvedGroup, senderName: resolvedSender)
        )
        enqueueToast(toast)
    }

    /// Pauses the auto-dismiss timer for a floating toast (e.g. while inline
    /// quick-reply is expanded or focused).
    public func pauseToastAutoDismiss(id: String) {
        guard activeToasts.contains(where: { $0.id == id }) else { return }
        pausedToastIds.insert(id)
        cancelToastTimer(id: id)
    }

    /// Resumes the auto-dismiss timer for a floating toast once inline
    /// quick-reply loses focus or collapses.
    public func resumeToastAutoDismiss(id: String) {
        pausedToastIds.remove(id)
        guard activeToasts.contains(where: { $0.id == id }) else { return }
        scheduleToastAutoDismiss(id: id)
    }

    /// Returns whether the auto-dismiss timer for `id` is currently paused.
    public func isToastAutoDismissPaused(id: String) -> Bool {
        pausedToastIds.contains(id)
    }

    /// Manually dismisses a floating toast card, cancelling its auto-dismiss
    /// timer and marking simulator alert toasts (and any coalesced duplicates)
    /// read.
    public func dismissToast(id: String) {
        cancelToastTimer(id: id)
        pausedToastIds.remove(id)
        toastKeyById.removeValue(forKey: id)
        let extras = coalescedToastIds.removeValue(forKey: id) ?? []
        guard let removedIndex = activeToasts.firstIndex(where: { $0.id == id }) else { return }
        let removed = activeToasts.remove(at: removedIndex)

        if case .simulatorAlert = removed.target {
            onMarkNotificationRead(id)
            for duplicateId in extras {
                onMarkNotificationRead(duplicateId)
            }
        }
    }

    /// Alias for `dismissToast(id:)` preserving existing call sites.
    public func dismissAlertToast(id: String) {
        dismissToast(id: id)
    }

    // MARK: - Region Restart Countdown Banner Actions

    /// Updates `activeRegionRestart` when the resident enters or crosses into
    /// another region. Leaving the restarting region clears the banner.
    public func handleRegionChange(
        regionName: String?,
        previousRegionName: String? = nil,
        newRegionId: String? = nil,
        previousRegionId: String? = nil
    ) {
        let transition = RegionRestartStateMachine.handshake(
            current: activeRegionRestart,
            regionName: regionName,
            previousRegionName: previousRegionName,
            newRegionId: newRegionId,
            previousRegionId: previousRegionId
        )
        if case .cleared = transition {
            activeRegionRestart = nil
        }
    }

    /// Invokes `performTeleport` (wired to `TeleportStore.teleportHome()`),
    /// marks the restart notification read, and dismisses the banner when the
    /// teleport request is accepted.
    @discardableResult
    public func teleportHomeForRegionRestart(performTeleport: () -> Bool) -> Bool {
        guard let state = activeRegionRestart else { return false }
        let initiated = performTeleport()
        guard initiated else { return false }
        completeRegionRestartAction(notificationId: state.notificationId)
        return true
    }

    /// Acknowledges the region restart banner with "Stay", marking the alert
    /// read and dismissing the banner without teleporting.
    public func stayForRegionRestart() {
        guard let state = activeRegionRestart else { return }
        completeRegionRestartAction(notificationId: state.notificationId)
    }

    /// Dismisses the region restart banner and marks the alert read.
    public func dismissRegionRestart() {
        guard let state = activeRegionRestart else { return }
        completeRegionRestartAction(notificationId: state.notificationId)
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

    /// Clears all active toasts, cancels all timers, and resets modal queues,
    /// region restart banner, and coalescing/restored-history state (called on
    /// disconnect, logout, and account switch).
    public func reset() {
        for cancel in toastCancellers.values {
            cancel()
        }
        toastCancellers.removeAll()
        pausedToastIds.removeAll()
        coalescedToastIds.removeAll()
        lastToastAtByKey.removeAll()
        toastKeyById.removeAll()
        modalAlertQueue.removeAll()
        webLinkQueue.removeAll()
        restoredHistoryIds.removeAll()
        activeToasts = []
        activeRegionRestart = nil
        pendingModalAlerts = []
        activeModalAlert = nil
        pendingWebLinkModal = nil
    }

    // MARK: - Internal Queue & Timer Management

    private func classifyRegionRestart(_ record: NotificationRecord) -> RegionRestartClassification {
        let input = RegionRestartAlertInput(
            title: record.title,
            body: record.body,
            currentRegionName: currentRegionName(),
            senderIsObject: record.senderIsObject
        )
        let classified = RegionRestartCountdownPolicy.classify(input)
        if classified != .none {
            return classified
        }
        if !record.senderIsObject && RegionRestartAlertDetector.isRegionRestartAlert(record) {
            let combined = (record.title + " " + record.body).lowercased()
            let duration = RegionRestartCountdownPolicy.textDurationSeconds(combined)
            return .restarting(regionName: currentRegionName(), durationSeconds: duration)
        }
        return .none
    }

    private func applyRegionRestartClassification(
        _ classification: RegionRestartClassification,
        record: NotificationRecord
    ) {
        let rawMessage = record.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? record.title
            : record.body
        let transition = RegionRestartStateMachine.apply(
            current: activeRegionRestart,
            classification: classification,
            notificationId: record.id,
            rawMessage: rawMessage,
            nowMs: clockMs(),
            modal: record.modal
        )
        switch transition {
        case .none:
            break
        case .updated(let state), .superseded(_, let state):
            activeRegionRestart = state
            if !record.modal && !isDoNotDisturb() {
                triggerAlertFeedback()
            }
        case .cleared:
            activeRegionRestart = nil
        }
    }

    private func completeRegionRestartAction(notificationId: String) {
        activeRegionRestart = nil
        if activeModalAlert?.id == notificationId || modalAlertQueue.contains(where: { $0.id == notificationId }) {
            acknowledgeModalAlert(id: notificationId)
        } else {
            onMarkNotificationRead(notificationId)
        }
    }

    /// Queues a modal alert FIFO, except a region-restart modal
    /// preempts a currently active non-restart modal (session
    /// 1574): the restart countdown is time-critical, so it must
    /// not sit behind an earlier object/estate alert until that
    /// is acknowledged. The displaced modal stays queued behind
    /// it and resurfaces on acknowledgement; restarts among
    /// themselves keep FIFO order.
    private func enqueueModalAlert(
        _ record: NotificationRecord,
        preemptsQueuedModals: Bool = false
    ) {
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
        if preemptsQueuedModals,
           let active = activeModalAlert,
           classifyRegionRestart(active) == .none {
            modalAlertQueue.insert(record, at: 0)
            activeModalAlert = record
            pendingModalAlerts = modalAlertQueue
        } else if preemptsQueuedModals, activeModalAlert == nil {
            modalAlertQueue.insert(record, at: 0)
            syncModalState()
        } else {
            modalAlertQueue.append(record)
            syncModalState()
        }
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

    private func enqueueToast(_ toast: FloatingToastItem) {
        guard !isDoNotDisturb() else { return }
        guard !activeToasts.contains(where: { $0.id == toast.id }) else { return }
        let key = coalesceKey(for: toast)
        let now = clockMs()
        pruneExpiredCoalesceKeys(now: now)

        // Mirror cycle 758: coalesce only onto a still-visible match;
        // a dismissed/evicted/expired match must not swallow the alert.
        switch ToastCoalescePolicy.decision(
            lastShownMs: lastToastAtByKey[key],
            nowMs: now,
            windowMs: Self.coalesceWindowMs,
            visibleMatchId: activeToasts.last(where: { toastKeyById[$0.id] == key })?.id,
            toastId: toast.id
        ) {
        case .coalesce(let visibleMatchId):
            var duplicates = coalescedToastIds[visibleMatchId] ?? []
            if !duplicates.contains(toast.id) {
                duplicates.append(toast.id)
                coalescedToastIds[visibleMatchId] = duplicates
            }
            // Android QuickReplyToastController fold parity: the
            // latest arrival wins on the visible card, the count
            // increments, the card moves to the end, and expiry
            // refreshes (scheduleToastAutoDismiss no-ops while
            // paused, so a being-answered card keeps its pause).
            // Identity (id/target) stays with the visible card so
            // reply state and mark-read bookkeeping are preserved.
            if let index = activeToasts.firstIndex(where: { $0.id == visibleMatchId }) {
                let existing = activeToasts.remove(at: index)
                let foldedTitle = toast.title
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? existing.title : toast.title
                activeToasts.append(FloatingToastItem(
                    id: existing.id,
                    title: foldedTitle,
                    subtitle: toast.subtitle,
                    body: toast.body,
                    timestampMs: toast.timestampMs,
                    messageCount: existing.messageCount + 1,
                    target: existing.target
                ))
                lastToastAtByKey[key] = now
                scheduleToastAutoDismiss(id: existing.id)
            }
            return
        case .present:
            break
        }

        var current = activeToasts
        while current.count >= Self.maxVisibleToasts {
            // Protected cap (Android droppedForProtectedCap parity):
            // never evict a paused, being-answered toast to make
            // room; drop the new arrival instead. The message
            // itself is unaffected, only its toast is lost.
            guard let evictIndex = current.firstIndex(
                where: { !pausedToastIds.contains($0.id) }
            ) else { return }
            let evicted = current.remove(at: evictIndex)
            cancelToastTimer(id: evicted.id)
            pausedToastIds.remove(evicted.id)
            coalescedToastIds.removeValue(forKey: evicted.id)
            toastKeyById.removeValue(forKey: evicted.id)
        }
        lastToastAtByKey[key] = now
        current.append(toast)
        toastKeyById[toast.id] = key
        activeToasts = current
        scheduleToastAutoDismiss(id: toast.id)
        triggerAlertFeedback()
    }

    private func expireToast(id: String) {
        guard !pausedToastIds.contains(id) else { return }
        toastCancellers.removeValue(forKey: id)
        toastKeyById.removeValue(forKey: id)
        coalescedToastIds.removeValue(forKey: id)
        activeToasts.removeAll { $0.id == id }
    }

    private func scheduleToastAutoDismiss(id: String) {
        cancelToastTimer(id: id)
        guard !pausedToastIds.contains(id) else { return }
        let delayMs = activeToasts.first(where: { $0.id == id })
            .map { $0.supportsQuickReply
                ? quickReplyToastAutoDismissMs : toastAutoDismissMs }
            ?? toastAutoDismissMs
        toastCancellers[id] = timerScheduler(delayMs) { [weak self] in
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

    private func coalesceKey(for toast: FloatingToastItem) -> String {
        // Kind + source are part of the identity (mirror cycle 758).
        ToastCoalescePolicy.key(for: toast)
    }

    private func triggerAlertFeedback() {
        alertFeedbackTick &+= 1
        onPlayAlertFeedback()
    }
}
