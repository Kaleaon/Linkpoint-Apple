// NotificationPresentationCoordinatorTests.swift — Unit tests for
// NotificationPresentationCoordinator and SessionLifecycleStore notification
// presentation wiring (parity with Kaleaon/Linkpoint-Android#305).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
private final class FakeTimerScheduler {
    struct ScheduledTimer {
        let id: Int
        let delayMs: Int64
        let action: @MainActor () -> Void
        var cancelled: Bool = false
        var fired: Bool = false
    }

    private var nextId = 0
    private(set) var timers: [ScheduledTimer] = []

    var activeCount: Int {
        timers.filter { !$0.cancelled && !$0.fired }.count
    }

    var cancelledCount: Int {
        timers.filter(\.cancelled).count
    }

    func schedule(delayMs: Int64, action: @escaping @MainActor () -> Void) -> NotificationPresentationCoordinator.TimerCanceller {
        let timerId = nextId
        nextId += 1
        timers.append(ScheduledTimer(id: timerId, delayMs: delayMs, action: action))
        return { [weak self] in
            guard let self, let idx = self.timers.firstIndex(where: { $0.id == timerId }) else { return }
            self.timers[idx].cancelled = true
        }
    }

    func fireAllActive() {
        for idx in timers.indices where !timers[idx].cancelled && !timers[idx].fired {
            timers[idx].fired = true
            timers[idx].action()
        }
    }

    func fireTimer(at index: Int) {
        guard timers.indices.contains(index), !timers[index].cancelled, !timers[index].fired else { return }
        timers[index].fired = true
        timers[index].action()
    }
}

@MainActor
final class NotificationPresentationCoordinatorTests: XCTestCase {
    // MARK: - Test Helpers

    private func alertRecord(
        id: String,
        body: String,
        modal: Bool = false,
        title: String = "Simulator Alert",
        subtitle: String = "",
        status: NotificationStatus = .unread
    ) -> NotificationRecord {
        NotificationRecord(
            id: id,
            category: .alerts,
            kind: .simulatorAlert,
            title: title,
            subtitle: subtitle,
            body: body,
            timestampMs: 1_000,
            status: status,
            modal: modal
        )
    }

    private func webLinkRecord(
        id: String,
        url: String,
        host: String? = "wiki.secondlife.com",
        sender: String = "Info Kiosk Sign",
        body: String = "Visit guide",
        status: NotificationStatus = .unread
    ) -> NotificationRecord {
        NotificationRecord(
            id: id,
            category: .links,
            kind: .webLink,
            title: "Web Link Request",
            subtitle: sender,
            body: body,
            timestampMs: 1_000,
            status: status,
            url: url,
            host: host
        )
    }

    // MARK: - Floating Non-Modal Alert Toasts

    func testNonModalAlertShowsToastFiresFeedbackAndAutoDismissesWithoutMarkingRead() {
        let scheduler = FakeTimerScheduler()
        var feedbackCount = 0
        var markedRead: [String] = []
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { false },
            onPlayAlertFeedback: { feedbackCount += 1 },
            onMarkNotificationRead: { markedRead.append($0) },
            timerScheduler: scheduler.schedule
        )

        let alert = alertRecord(id: "a1", body: "Welcome to Caledon")
        coordinator.onLiveNotification(alert)

        XCTAssertEqual(coordinator.activeAlertToasts, [alert])
        XCTAssertEqual(feedbackCount, 1)
        XCTAssertEqual(coordinator.alertFeedbackTick, 1)
        XCTAssertTrue(markedRead.isEmpty)
        XCTAssertEqual(scheduler.timers.count, 1)
        XCTAssertEqual(scheduler.timers[0].delayMs, NotificationPresentationCoordinator.defaultToastAutoDismissMs)

        // Fire the 6-second auto-dismiss timer: toast disappears, stays unread in drawer.
        scheduler.fireAllActive()
        XCTAssertTrue(coordinator.activeAlertToasts.isEmpty)
        XCTAssertTrue(markedRead.isEmpty, "Auto-dismiss must leave notification unread in drawer")
    }

    func testVisibleToastsCappedAtTwoAndEvictOldestWithTimerCancellation() {
        let scheduler = FakeTimerScheduler()
        var feedbackCount = 0
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { false },
            onPlayAlertFeedback: { feedbackCount += 1 },
            timerScheduler: scheduler.schedule
        )

        coordinator.onLiveNotification(alertRecord(id: "a1", body: "Alert 1"))
        coordinator.onLiveNotification(alertRecord(id: "a2", body: "Alert 2"))
        coordinator.onLiveNotification(alertRecord(id: "a3", body: "Alert 3"))

        XCTAssertEqual(coordinator.activeAlertToasts.map(\.id), ["a2", "a3"])
        XCTAssertEqual(feedbackCount, 3)
        XCTAssertTrue(scheduler.timers[0].cancelled, "Evicted oldest toast timer must be cancelled")
        XCTAssertEqual(scheduler.activeCount, 2)
    }

    func testDuplicateCoalescingWithinThreeSecondsAndManualDismissMarksAllRead() {
        let scheduler = FakeTimerScheduler()
        var now: Int64 = 10_000
        var feedbackCount = 0
        var markedRead: [String] = []
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { false },
            onPlayAlertFeedback: { feedbackCount += 1 },
            onMarkNotificationRead: { markedRead.append($0) },
            clockMs: { now },
            timerScheduler: scheduler.schedule
        )

        let first = alertRecord(id: "a1", body: "Script ping")
        let duplicate = alertRecord(id: "a2", body: "Script ping")
        coordinator.onLiveNotification(first)
        now += 1_500
        coordinator.onLiveNotification(duplicate)

        // Within 3-second window: coalesced into single visible toast and single feedback cue.
        XCTAssertEqual(coordinator.activeAlertToasts.map(\.id), ["a1"])
        XCTAssertEqual(coordinator.activeToasts.first?.messageCount, 2)
        XCTAssertEqual(feedbackCount, 1)
        // Fold refreshes expiry: original timer cancelled, one live.
        XCTAssertEqual(scheduler.timers.count, 2)
        XCTAssertTrue(scheduler.timers[0].cancelled)
        XCTAssertEqual(scheduler.activeCount, 1)

        // Manual dismiss cancels timer and marks both original and coalesced duplicate read.
        coordinator.dismissAlertToast(id: "a1")
        XCTAssertTrue(coordinator.activeAlertToasts.isEmpty)
        XCTAssertTrue(scheduler.timers[1].cancelled, "Manual dismiss must cancel auto-dismiss timer")
        XCTAssertEqual(markedRead, ["a1", "a2"])

        // After 3-second coalescing window expires, identical message displays again.
        now += 3_100
        let afterWindow = alertRecord(id: "a3", body: "Script ping")
        coordinator.onLiveNotification(afterWindow)
        XCTAssertEqual(coordinator.activeAlertToasts.map(\.id), ["a3"])
        XCTAssertEqual(feedbackCount, 2)
    }

    func testManualDismissOfUnknownToastIsNoOp() {
        var markedRead: [String] = []
        let coordinator = NotificationPresentationCoordinator(
            onMarkNotificationRead: { markedRead.append($0) }
        )

        coordinator.dismissAlertToast(id: "missing")
        XCTAssertTrue(markedRead.isEmpty)
    }

    // MARK: - Sequential Modal Queue (Simulator Alerts + LoadURL)

    func testModalAlertsAndWebLinksQueueSequentiallyWithoutOverlapping() {
        var feedbackCount = 0
        var markedRead: [String] = []
        var openedLinks: [String] = []
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { false },
            onPlayAlertFeedback: { feedbackCount += 1 },
            onMarkNotificationRead: { markedRead.append($0) },
            onMarkWebLinkOpened: { openedLinks.append($0) }
        )

        let modal1 = alertRecord(id: "m1", body: "Region restart in 5m", modal: true)
        let link1 = webLinkRecord(id: "l1", url: "https://wiki.secondlife.com/1")
        let link2 = webLinkRecord(id: "l2", url: "https://wiki.secondlife.com/2")
        let modal2 = alertRecord(id: "m2", body: "Estate notice", modal: true)

        coordinator.onLiveNotification(modal1)
        coordinator.onLiveNotification(link1)
        coordinator.onLiveNotification(link2)
        coordinator.onLiveNotification(modal2)

        XCTAssertEqual(feedbackCount, 4)
        // Strictly one modal active at a time: modal1 is shown, pendingWebLinkModal stays nil.
        XCTAssertEqual(coordinator.activeModalAlert?.id, "m1")
        XCTAssertNil(coordinator.pendingWebLinkModal)
        XCTAssertEqual(coordinator.pendingModalAlerts.map(\.id), ["m1", "m2"])

        // Acknowledging modal1 marks it read and promotes modal2.
        coordinator.acknowledgeModalAlert(id: "m1")
        XCTAssertEqual(markedRead, ["m1"])
        XCTAssertEqual(coordinator.activeModalAlert?.id, "m2")
        XCTAssertNil(coordinator.pendingWebLinkModal)

        // Acknowledging modal2 promotes queued link1 FIFO.
        coordinator.acknowledgeModalAlert(id: "m2")
        XCTAssertEqual(markedRead, ["m1", "m2"])
        XCTAssertNil(coordinator.activeModalAlert)
        XCTAssertEqual(coordinator.pendingWebLinkModal?.id, "l1")

        // Opening link1 marks it opened (not double-marked read) and promotes link2 FIFO.
        coordinator.markWebLinkOpenedAndDismiss()
        XCTAssertEqual(openedLinks, ["l1"])
        XCTAssertEqual(markedRead, ["m1", "m2"])
        XCTAssertEqual(coordinator.pendingWebLinkModal?.id, "l2")

        // Cancelling link2 marks it read and drains modal state.
        coordinator.dismissWebLinkCaution(markRead: true)
        XCTAssertEqual(markedRead, ["m1", "m2", "l2"])
        XCTAssertNil(coordinator.pendingWebLinkModal)
        XCTAssertNil(coordinator.activeModalAlert)
    }

    func testManualOpenWebLinkPausesActiveModalAlertAndResumesOnClose() {
        let coordinator = NotificationPresentationCoordinator()
        let modal1 = alertRecord(id: "m1", body: "Urgent region notice", modal: true)
        let manualLink = webLinkRecord(id: "l-manual", url: "https://secondlife.com")

        coordinator.onLiveNotification(modal1)
        XCTAssertEqual(coordinator.activeModalAlert?.id, "m1")

        coordinator.openWebLinkCaution(manualLink)
        XCTAssertNil(coordinator.activeModalAlert)
        XCTAssertEqual(coordinator.pendingWebLinkModal?.id, "l-manual")

        coordinator.dismissWebLinkCaution(markRead: true)
        XCTAssertNil(coordinator.pendingWebLinkModal)
        XCTAssertEqual(coordinator.activeModalAlert?.id, "m1")
    }

    // MARK: - Do Not Disturb (DND)

    func testDoNotDisturbSuppressesToastsWebLinkPopupsAndFeedbackButAllowsCriticalModalsSilently() {
        let scheduler = FakeTimerScheduler()
        var dnd = true
        var feedbackCount = 0
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { dnd },
            onPlayAlertFeedback: { feedbackCount += 1 },
            timerScheduler: scheduler.schedule
        )

        coordinator.onLiveNotification(alertRecord(id: "t1", body: "Non-modal toast", modal: false))
        coordinator.onLiveNotification(webLinkRecord(id: "l1", url: "https://example.com", host: "example.com"))
        XCTAssertTrue(coordinator.activeAlertToasts.isEmpty)
        XCTAssertNil(coordinator.pendingWebLinkModal)
        XCTAssertEqual(feedbackCount, 0)
        XCTAssertEqual(coordinator.alertFeedbackTick, 0)
        XCTAssertTrue(scheduler.timers.isEmpty)

        // Critical modal == true alert still surfaces under DND, silently.
        let urgent = alertRecord(id: "m1", body: "Region shutting down now", modal: true)
        coordinator.onLiveNotification(urgent)
        XCTAssertEqual(coordinator.activeModalAlert?.id, "m1")
        XCTAssertEqual(feedbackCount, 0)
        XCTAssertEqual(coordinator.alertFeedbackTick, 0)

        // Turning DND off resumes normal feedback and presentation for new items.
        dnd = false
        coordinator.onLiveNotification(alertRecord(id: "t2", body: "Toast after DND off", modal: false))
        XCTAssertEqual(coordinator.activeAlertToasts.map(\.id), ["t2"])
        XCTAssertEqual(feedbackCount, 1)
    }

    // MARK: - Restored History Protection

    func testRestoredHistoricalNotificationsNeverReplayAsPopupsOrChimes() {
        var feedbackCount = 0
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { false },
            onPlayAlertFeedback: { feedbackCount += 1 }
        )

        let historicalToast = alertRecord(id: "hist-1", body: "Old alert", modal: false)
        let historicalModal = alertRecord(id: "hist-2", body: "Old modal", modal: true)
        let historicalLink = webLinkRecord(id: "hist-3", url: "https://example.org")

        coordinator.ingestRestoredHistory([historicalToast, historicalModal, historicalLink])

        // Re-delivering restored IDs via onLiveNotification must be ignored.
        coordinator.onLiveNotification(historicalToast)
        coordinator.onLiveNotification(historicalModal)
        coordinator.onLiveNotification(historicalLink)

        XCTAssertTrue(coordinator.activeAlertToasts.isEmpty)
        XCTAssertNil(coordinator.activeModalAlert)
        XCTAssertNil(coordinator.pendingWebLinkModal)
        XCTAssertEqual(feedbackCount, 0)

        // A genuinely new live record still surfaces normally.
        let liveAlert = alertRecord(id: "live-1", body: "Fresh alert", modal: false)
        coordinator.onLiveNotification(liveAlert)
        XCTAssertEqual(coordinator.activeAlertToasts.map(\.id), ["live-1"])
        XCTAssertEqual(feedbackCount, 1)
    }

    // MARK: - Reset & SessionLifecycleStore Integration

    func testResetCancelsAllTimersAndClearsAllQueues() {
        let scheduler = FakeTimerScheduler()
        let coordinator = NotificationPresentationCoordinator(
            timerScheduler: scheduler.schedule
        )

        coordinator.onLiveNotification(alertRecord(id: "t1", body: "Toast 1", modal: false))
        coordinator.onLiveNotification(alertRecord(id: "t2", body: "Toast 2", modal: false))
        coordinator.onLiveNotification(alertRecord(id: "m1", body: "Modal 1", modal: true))
        coordinator.onLiveNotification(webLinkRecord(id: "l1", url: "https://example.com", host: "example.com"))

        XCTAssertEqual(scheduler.activeCount, 2)
        coordinator.reset()

        XCTAssertEqual(scheduler.activeCount, 0)
        XCTAssertEqual(scheduler.cancelledCount, 2)
        XCTAssertTrue(coordinator.activeAlertToasts.isEmpty)
        XCTAssertTrue(coordinator.pendingModalAlerts.isEmpty)
        XCTAssertNil(coordinator.activeModalAlert)
        XCTAssertNil(coordinator.pendingWebLinkModal)
    }

    func testSessionLifecycleStoreSyncsReadOpenedAndResetsOnDisconnectLogoutAndAccountSwitch() {
        let suiteName = "NotificationPresentationCoordinatorTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let agentId = "11111111-2222-3333-4444-555555555555"
        let historical = alertRecord(id: "hist-alert", body: "Saved before reconnect", modal: true)
        let persisted = PersistedNotifications(items: [historical], doNotDisturb: false)
        defaults.set(
            NotificationCenterPolicy.encode(persisted),
            forKey: NotificationCenterPolicy.storageKey(agentId: agentId)
        )

        let store = SessionLifecycleStore(defaults: defaults)
        var syncedReadIds: [String] = []
        var syncedOpenedIds: [String] = []
        var feedbackCount = 0
        store.onSyncNotificationRead = { syncedReadIds.append($0) }
        store.onSyncWebLinkOpened = { syncedOpenedIds.append($0) }
        store.onPlayAlertFeedback = { feedbackCount += 1 }

        // Restoring history populates the feed without replaying modals or chimes.
        store.restoreNotificationsForAgent(agentId: agentId)
        XCTAssertEqual(store.notifications.map(\.id), ["hist-alert"])
        XCTAssertNil(store.notificationPresentation.activeModalAlert)
        XCTAssertEqual(feedbackCount, 0)

        // Live toast + manual dismiss syncs read state to store and bridge callback.
        let liveToast = alertRecord(id: "live-toast", body: "Live non-modal", modal: false)
        store.receiveLiveNotification(liveToast)
        XCTAssertEqual(store.notificationPresentation.activeAlertToasts.map(\.id), ["live-toast"])
        XCTAssertEqual(store.unreadNotificationCount, 2)

        store.notificationPresentation.dismissAlertToast(id: "live-toast")
        XCTAssertEqual(syncedReadIds, ["live-toast"])
        XCTAssertEqual(store.notifications.first(where: { $0.id == "live-toast" })?.status, .read)

        // Live LoadURL + open marks link resolved/opened and notifies bridge callback.
        let liveLink = webLinkRecord(id: "live-link", url: "https://secondlife.com/guide", host: "secondlife.com")
        store.receiveLiveNotification(liveLink)
        XCTAssertEqual(store.notificationPresentation.pendingWebLinkModal?.id, "live-link")
        store.notificationPresentation.markWebLinkOpenedAndDismiss()
        XCTAssertEqual(syncedOpenedIds, ["live-link"])
        XCTAssertEqual(store.notifications.first(where: { $0.id == "live-link" })?.status, .resolved)

        // Disconnect resets active presentation state.
        let session = ConnectedSession(agentId: agentId, sessionId: "s1", displayName: "Resident", regionName: "Sandbox")
        store.updateState(.connected(session))
        store.receiveLiveNotification(alertRecord(id: "m-disc", body: "Modal before disconnect", modal: true))
        XCTAssertEqual(store.notificationPresentation.activeModalAlert?.id, "m-disc")
        store.updateState(.disconnected(DisconnectedSession(
            session: session,
            reasonKey: nil,
            isReconnecting: false,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil
        )))
        XCTAssertNil(store.notificationPresentation.activeModalAlert)

        // Account switch resets active presentation state.
        store.updateState(.connected(session))
        store.receiveLiveNotification(alertRecord(id: "m-switch", body: "Modal before switch", modal: true))
        XCTAssertEqual(store.notificationPresentation.activeModalAlert?.id, "m-switch")
        let otherProfile = LoginProfile(name: "Alt Resident", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 2_000)
        store.switchToSavedAccount(otherProfile)
        XCTAssertNil(store.notificationPresentation.activeModalAlert)

        // Logout resets presentation state and clears in-memory feed.
        store.receiveLiveNotification(alertRecord(id: "m-logout", body: "Modal before logout", modal: true))
        XCTAssertEqual(store.notificationPresentation.activeModalAlert?.id, "m-logout")
        store.resetForLogout()
        XCTAssertNil(store.notificationPresentation.activeModalAlert)
        XCTAssertTrue(store.notifications.isEmpty)
    }

    func testSocialChatStoreRecordWebLinkRoutesThroughCoordinatorAndDrawerOpenBypassesDnd() {
        let socialChatStore = SocialChatStore()
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { socialChatStore.notificationDoNotDisturb }
        )
        socialChatStore.onLiveWebLinkNotification = { record in
            coordinator.onLiveNotification(record)
        }

        // Live web link with DND off presents via NotificationPresentationCoordinator.
        socialChatStore.recordWebLink(
            objectName: "Info Kiosk",
            objectId: UUID().uuidString,
            message: "Read the guide",
            url: "https://secondlife.com/guide"
        )
        let firstRecord = socialChatStore.notifications.first
        XCTAssertNotNil(firstRecord)
        XCTAssertEqual(coordinator.pendingWebLinkModal?.id, firstRecord?.id)
        coordinator.dismissWebLinkCaution(markRead: true)
        XCTAssertNil(coordinator.pendingWebLinkModal)

        // Live web link with DND on is recorded in drawer history without popping up.
        socialChatStore.setNotificationDoNotDisturb(true)
        socialChatStore.recordWebLink(
            objectName: "Quiet Kiosk",
            objectId: UUID().uuidString,
            message: "Check later",
            url: "https://wiki.secondlife.com"
        )
        let dndRecord = socialChatStore.notifications.first
        XCTAssertNotNil(dndRecord)
        XCTAssertNil(coordinator.pendingWebLinkModal)

        // Explicit drawer Open Link tap opens LoadUrlCautionModalView even during DND.
        if let dndRecord {
            coordinator.openWebLinkCaution(dndRecord)
        }
        XCTAssertEqual(coordinator.pendingWebLinkModal?.id, dndRecord?.id)
    }

    func testDrawerDialogAndUnifiedLoadUrlCautionStructuralGuardrails() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let notifViews = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/NotificationCenterViews.swift"),
            encoding: .utf8
        )
        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LinkpointApp.swift"),
            encoding: .utf8
        )
        let storeSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/SocialChatStore.swift"),
            encoding: .utf8
        )
        let dialogView = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/ScriptDialogView.swift"),
            encoding: .utf8
        )

        XCTAssertFalse(notifViews.contains("struct LoadUrlModalView"))
        XCTAssertFalse(appSource.contains("LoadUrlModalView"))
        XCTAssertFalse(storeSource.contains("pendingWebLinkModal"))
        XCTAssertFalse(appSource.contains("pendingWebLinkModal"))
        XCTAssertTrue(notifViews.contains("lifecycleStore.notificationPresentation.openWebLinkCaution(item)"))
        XCTAssertTrue(notifViews.contains("modalCoordinator.transition(to: .scriptDialog(id: dialog.id))"))
        XCTAssertTrue(dialogView.contains("var targetDialogId: String?"))
        XCTAssertTrue(appSource.contains("ScriptDialogView(targetDialogId: dialogId)"))
    }

    // MARK: - Live Direct IM & Group Chat Toasts + Suppression Rules

    func testLiveImAndGroupToastsAppearWithQuickReplyAndRespectSuppressionRules() {
        let scheduler = FakeTimerScheduler()
        var dnd = false
        var zen = false
        var openConversation: ToastConversationKind?
        var feedbackCount = 0

        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { dnd },
            isZenMode: { zen },
            isConversationOpen: { $0 == openConversation },
            onPlayAlertFeedback: { feedbackCount += 1 },
            clockMs: { 10_000 },
            timerScheduler: scheduler.schedule
        )

        let aliceId = UUID()
        let groupId = UUID()

        // 1. Live direct IM appears as interactive quick-reply toast.
        coordinator.onLiveDirectMessage(
            id: "im-1",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Meet at the sandbox?",
            timestampMs: 2_000
        )
        XCTAssertEqual(coordinator.activeToasts.count, 1)
        XCTAssertEqual(coordinator.activeToasts.first?.title, "Alice Resident")
        XCTAssertEqual(coordinator.activeToasts.first?.body, "Meet at the sandbox?")
        XCTAssertTrue(coordinator.activeToasts.first?.supportsQuickReply == true)
        XCTAssertEqual(feedbackCount, 1)

        // 2. Live non-snoozed group message appears alongside IM (cap = 2).
        coordinator.onLiveGroupMessage(
            id: "grp-1",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Mesh upload ready",
            timestampMs: 2_100
        )
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-1", "grp-1"])
        XCTAssertEqual(coordinator.activeToasts.last?.subtitle, "Builders Collective")
        XCTAssertTrue(coordinator.activeToasts.last?.supportsQuickReply == true)
        XCTAssertEqual(feedbackCount, 2)

        coordinator.dismissToast(id: "im-1")
        coordinator.dismissToast(id: "grp-1")
        XCTAssertTrue(coordinator.activeToasts.isEmpty)

        // 3. Suppressed under Do Not Disturb.
        dnd = true
        coordinator.onLiveDirectMessage(
            id: "im-dnd",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Ping under DND",
            timestampMs: 2_200
        )
        XCTAssertTrue(coordinator.activeToasts.isEmpty)
        dnd = false

        // 4. Suppressed under Zen mode.
        zen = true
        coordinator.onLiveGroupMessage(
            id: "grp-zen",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Ping under Zen",
            timestampMs: 2_300
        )
        XCTAssertTrue(coordinator.activeToasts.isEmpty)
        zen = false

        // 5. Suppressed when sender is muted or group is snoozed.
        coordinator.onLiveDirectMessage(
            id: "im-muted",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Muted sender",
            timestampMs: 2_400,
            isMuted: true
        )
        coordinator.onLiveGroupMessage(
            id: "grp-snoozed",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Snoozed group",
            timestampMs: 2_500,
            isSnoozed: true
        )
        XCTAssertTrue(coordinator.activeToasts.isEmpty)

        // 6. Suppressed when target conversation is already open on screen.
        openConversation = .directMessage(partnerId: aliceId)
        coordinator.onLiveDirectMessage(
            id: "im-open",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Already reading",
            timestampMs: 2_600
        )
        openConversation = .groupMessage(groupId: groupId)
        coordinator.onLiveGroupMessage(
            id: "grp-open",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Already reading group",
            timestampMs: 2_700
        )
        XCTAssertTrue(coordinator.activeToasts.isEmpty)
    }

    func testStaleQuickReplyArrivalsDoNotToastButSkewAndBoundaryDo() {
        let scheduler = FakeTimerScheduler()
        let coordinator = NotificationPresentationCoordinator(
            clockMs: { 100_000 },
            timerScheduler: scheduler.schedule
        )
        let aliceId = UUID()
        let groupId = UUID()
        let stale = 100_000
            - NotificationPresentationCoordinator.quickReplyStaleMessageMs - 1

        // History replay older than the stale window never pops a toast,
        // for direct IM or group chat.
        coordinator.onLiveDirectMessage(
            id: "im-stale",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Replayed after reconnect",
            timestampMs: stale
        )
        coordinator.onLiveGroupMessage(
            id: "grp-stale",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Replayed group line",
            timestampMs: stale
        )
        XCTAssertTrue(coordinator.activeToasts.isEmpty)

        // Exactly at the boundary is still live; a future timestamp is
        // clock skew, not staleness; unknown timestamps never suppress.
        coordinator.onLiveDirectMessage(
            id: "im-boundary",
            partnerId: aliceId,
            partnerName: "Alice Resident",
            body: "Boundary arrival",
            timestampMs: stale + 1
        )
        coordinator.onLiveGroupMessage(
            id: "grp-skew",
            groupId: groupId,
            groupName: "Builders Collective",
            senderName: "Bob Builder",
            body: "Skewed clock arrival",
            timestampMs: 105_000
        )
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-boundary", "grp-skew"])
        XCTAssertFalse(
            NotificationPresentationCoordinator.isStaleQuickReplyArrival(
                timestampMs: 0, nowMs: 100_000
            )
        )
    }

    func testCoalesceFoldMovesCardToEndAndRefreshesExpiry() {
        let scheduler = FakeTimerScheduler()
        var now: Int64 = 10_000
        let coordinator = NotificationPresentationCoordinator(
            clockMs: { now },
            timerScheduler: scheduler.schedule
        )
        coordinator.onLiveNotification(alertRecord(id: "a1", body: "Script ping"))
        coordinator.onLiveNotification(alertRecord(id: "b1", body: "Other alert"))
        now += 1_000
        coordinator.onLiveNotification(alertRecord(id: "a2", body: "Script ping"))

        // Folded card moves behind the newer card with count 2; its
        // refreshed timer is the only extra one scheduled.
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["b1", "a1"])
        XCTAssertEqual(coordinator.activeToasts.last?.messageCount, 2)
        XCTAssertEqual(scheduler.activeCount, 2)
    }

    func testQuickReplyToastsUseTenSecondTtlAndFoldPerConversation() {
        let scheduler = FakeTimerScheduler()
        var now: Int64 = 10_000
        let coordinator = NotificationPresentationCoordinator(
            clockMs: { now },
            timerScheduler: scheduler.schedule
        )
        let aliceId = UUID()

        // Quick-reply toast arms the 10-second TTL, not the 6-second
        // alert TTL (Android TOAST_TTL_MS parity).
        coordinator.onLiveDirectMessage(
            id: "im-1", partnerId: aliceId, partnerName: "Alice",
            body: "First line", timestampMs: 9_000
        )
        XCTAssertEqual(scheduler.timers.count, 1)
        XCTAssertEqual(
            scheduler.timers[0].delayMs,
            NotificationPresentationCoordinator.quickReplyToastAutoDismissMs
        )

        // A different follow-up line in the same conversation inside
        // the coalesce window folds into the visible card: latest
        // body, count 2, refreshed 10-second expiry.
        now += 1_000
        coordinator.onLiveDirectMessage(
            id: "im-2", partnerId: aliceId, partnerName: "Alice",
            body: "Second line", timestampMs: 9_500
        )
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-1"])
        XCTAssertEqual(coordinator.activeToasts.first?.body, "Second line")
        XCTAssertEqual(coordinator.activeToasts.first?.messageCount, 2)
        XCTAssertEqual(scheduler.timers.count, 2)
        XCTAssertTrue(scheduler.timers[0].cancelled)
        XCTAssertEqual(
            scheduler.timers[1].delayMs,
            NotificationPresentationCoordinator.quickReplyToastAutoDismissMs
        )

        // Pause/resume keeps the quick-reply TTL.
        coordinator.pauseToastAutoDismiss(id: "im-1")
        coordinator.resumeToastAutoDismiss(id: "im-1")
        XCTAssertEqual(scheduler.timers.count, 3)
        XCTAssertEqual(
            scheduler.timers[2].delayMs,
            NotificationPresentationCoordinator.quickReplyToastAutoDismissMs
        )

        // Dismiss-only alerts keep the 6-second TTL.
        coordinator.onLiveNotification(alertRecord(id: "a1", body: "Ping"))
        XCTAssertEqual(scheduler.timers.count, 4)
        XCTAssertEqual(
            scheduler.timers[3].delayMs,
            NotificationPresentationCoordinator.defaultToastAutoDismissMs
        )
    }

    func testProtectedCapDropsNewToastInsteadOfEvictingPaused() {
        let scheduler = FakeTimerScheduler()
        let coordinator = NotificationPresentationCoordinator(
            clockMs: { 10_000 },
            timerScheduler: scheduler.schedule
        )
        let aliceId = UUID()
        let bobId = UUID()
        let carolId = UUID()
        coordinator.onLiveDirectMessage(
            id: "im-alice", partnerId: aliceId, partnerName: "Alice",
            body: "Hey!", timestampMs: 1_000
        )
        coordinator.onLiveDirectMessage(
            id: "im-bob", partnerId: bobId, partnerName: "Bob",
            body: "Hello!", timestampMs: 1_100
        )
        coordinator.pauseToastAutoDismiss(id: "im-alice")
        coordinator.pauseToastAutoDismiss(id: "im-bob")

        // Both visible toasts are being answered: Carol's toast is
        // dropped rather than evicting a paused card.
        coordinator.onLiveDirectMessage(
            id: "im-carol", partnerId: carolId, partnerName: "Carol",
            body: "Check this out", timestampMs: 1_200
        )
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-alice", "im-bob"])
    }

    func testQuickReplyPauseStopsAutoDismissAndProtectsToastFromEviction() {
        let scheduler = FakeTimerScheduler()
        let coordinator = NotificationPresentationCoordinator(
            clockMs: { 10_000 },
            timerScheduler: scheduler.schedule
        )

        let aliceId = UUID()
        let bobId = UUID()
        let carolId = UUID()

        coordinator.onLiveDirectMessage(
            id: "im-alice",
            partnerId: aliceId,
            partnerName: "Alice",
            body: "Hey!",
            timestampMs: 1_000
        )
        coordinator.onLiveDirectMessage(
            id: "im-bob",
            partnerId: bobId,
            partnerName: "Bob",
            body: "Hello!",
            timestampMs: 1_100
        )

        // Pausing Alice's toast cancels its timer and prevents auto-dismiss.
        coordinator.pauseToastAutoDismiss(id: "im-alice")
        XCTAssertTrue(coordinator.isToastAutoDismissPaused(id: "im-alice"))
        XCTAssertTrue(scheduler.timers[0].cancelled)

        // Third incoming toast evicts non-paused Bob instead of focused Alice.
        coordinator.onLiveDirectMessage(
            id: "im-carol",
            partnerId: carolId,
            partnerName: "Carol",
            body: "Check this out",
            timestampMs: 1_200
        )
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-alice", "im-carol"])

        // Firing timers expires Carol while paused Alice remains visible.
        scheduler.fireAllActive()
        XCTAssertEqual(coordinator.activeToasts.map(\.id), ["im-alice"])

        // Resuming Alice reschedules its timer and expires when fired.
        coordinator.resumeToastAutoDismiss(id: "im-alice")
        XCTAssertFalse(coordinator.isToastAutoDismissPaused(id: "im-alice"))
        scheduler.fireAllActive()
        XCTAssertTrue(coordinator.activeToasts.isEmpty)
    }

    // MARK: - Outgoing Typing Debounce & Per-Account Toggle Gating

    func testOutgoingTypingControllerDebouncesAndStopsOnIdleClearOrSend() {
        let scheduler = FakeTimerScheduler()
        var events: [Bool] = []
        let controller = OutgoingTypingController(
            idleTimeoutMs: 5_000,
            timerScheduler: scheduler.schedule,
            onTypingStateChanged: { events.append($0) }
        )

        // Whitespace-only input emits nothing.
        controller.onDraftChanged("   ")
        XCTAssertTrue(events.isEmpty)
        XCTAssertFalse(controller.isTyping)

        // First character emits START once and schedules idle timer.
        controller.onDraftChanged("H")
        XCTAssertEqual(events, [true])
        XCTAssertTrue(controller.isTyping)
        XCTAssertEqual(scheduler.activeCount, 1)

        // Subsequent keystrokes reset idle timer without duplicate START.
        controller.onDraftChanged("Hello")
        XCTAssertEqual(events, [true])
        XCTAssertTrue(scheduler.timers[0].cancelled)
        XCTAssertEqual(scheduler.activeCount, 1)

        // Idle timeout emits STOP.
        scheduler.fireAllActive()
        XCTAssertEqual(events, [true, false])
        XCTAssertFalse(controller.isTyping)

        // Typing again then clearing draft emits START then STOP immediately.
        controller.onDraftChanged("Next")
        controller.onDraftChanged("")
        XCTAssertEqual(events, [true, false, true, false])

        // Typing then sending (stopTyping) emits START then STOP without duplicates.
        controller.onDraftChanged("Final")
        controller.stopTyping()
        controller.stopTyping()
        XCTAssertEqual(events, [true, false, true, false, true, false])
    }

    func testSocialChatStoreSendTypingToggleGatesPacketsAndPersistsPerAccount() {
        let suiteName = "NotificationPresentationCoordinatorTests.sendTyping.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        var sentPackets: [(UUID, Bool)] = []
        store.onSendImTyping = { partnerId, typing in
            sentPackets.append((partnerId, typing))
        }

        let partnerId = UUID()
        store.bindSession(gridKey: "agni", name: "Alice Resident", agentId: "agent-alice")
        XCTAssertTrue(store.presenceConfig.sendTyping)

        // Enabled: transmits IM_TYPING_START and IM_TYPING_STOP.
        store.sendImTyping(partnerId: partnerId, typing: true)
        XCTAssertEqual(sentPackets.count, 1)
        XCTAssertEqual(sentPackets.last?.0, partnerId)
        XCTAssertEqual(sentPackets.last?.1, true)

        // Disabling mid-typing flushes IM_TYPING_STOP immediately and suppresses subsequent packets.
        store.setSendTypingEnabled(false)
        XCTAssertEqual(sentPackets.count, 2)
        XCTAssertEqual(sentPackets.last?.1, false)

        store.sendImTyping(partnerId: partnerId, typing: true)
        store.sendImTyping(partnerId: partnerId, typing: false)
        XCTAssertEqual(sentPackets.count, 2, "Disabled sendTyping must emit zero outgoing typing packets")

        // Per-account isolation: switching to Bob defaults to enabled; switching back to Alice restores disabled.
        store.bindSession(gridKey: "agni", name: "Bob Resident", agentId: "agent-bob")
        XCTAssertTrue(store.presenceConfig.sendTyping)
        store.bindSession(gridKey: "agni", name: "Alice Resident", agentId: "agent-alice")
        XCTAssertFalse(store.presenceConfig.sendTyping)
    }

    func testChatTypingPreferencesGateImTypingAndPersist() {
        let suiteName = "NotificationPresentationCoordinatorTests.chatTyping.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        var sentPackets: [(UUID, Bool)] = []
        store.onSendImTyping = { partnerId, typing in
            sentPackets.append((partnerId, typing))
        }
        let partnerId = UUID()
        store.bindSession(gridKey: "agni", name: "Alice Resident", agentId: "agent-alice")
        XCTAssertEqual(store.chatTypingPreferences, ChatTypingPreferences())

        store.sendImTyping(partnerId: partnerId, typing: true)
        XCTAssertEqual(sentPackets.count, 1)
        XCTAssertEqual(sentPackets.last?.1, true)

        // Disabling sendIm mid-typing flushes the stop at once
        // and suppresses later starts; other toggles untouched.
        var prefs = store.chatTypingPreferences
        prefs.sendIm = false
        store.setChatTypingPreferences(prefs)
        XCTAssertEqual(sentPackets.count, 2)
        XCTAssertEqual(sentPackets.last?.1, false)
        store.sendImTyping(partnerId: partnerId, typing: true)
        store.sendImTyping(partnerId: partnerId, typing: false)
        XCTAssertEqual(sentPackets.count, 2)

        // Persisted under the Android keys; a fresh store on
        // the same defaults loads sendIm off, the rest on.
        XCTAssertEqual(
            defaults.object(forKey: ChatTypingPreferences.Key.sendIm) as? Bool,
            false
        )
        let reloaded = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        XCTAssertFalse(reloaded.chatTypingPreferences.sendIm)
        XCTAssertTrue(reloaded.chatTypingPreferences.sendLocal)
        XCTAssertTrue(reloaded.chatTypingPreferences.playAnimation)

        // Both IM gates must allow: re-enabling sendIm while
        // the presence toggle is off still sends nothing.
        prefs.sendIm = true
        store.setChatTypingPreferences(prefs)
        store.setSendTypingEnabled(false)
        store.sendImTyping(partnerId: partnerId, typing: true)
        XCTAssertEqual(sentPackets.count, 2)
        store.setSendTypingEnabled(true)
        store.sendImTyping(partnerId: partnerId, typing: true)
        XCTAssertEqual(sentPackets.count, 3)
        XCTAssertEqual(sentPackets.last?.1, true)
        store.sendImTyping(partnerId: partnerId, typing: false)
        XCTAssertEqual(sentPackets.count, 4)
        XCTAssertEqual(sentPackets.last?.1, false)
    }

    // MARK: - Region Restart Countdown Banner & Actions

    func testRegionRestartAlertParsesCountdownBypassesDndAndSupportsTeleportHomeStayDismiss() {
        var now: Int64 = 100_000
        var dnd = true
        var markedRead: [String] = []
        let coordinator = NotificationPresentationCoordinator(
            isDoNotDisturb: { dnd },
            currentRegionName: { "Caledon Oxbridge" },
            onMarkNotificationRead: { markedRead.append($0) },
            clockMs: { now }
        )

        // Non-modal region restart alert bypasses DND and populates sticky countdown banner without toast duplication.
        let restartAlert = alertRecord(
            id: "restart-1",
            body: "Region will restart in 5 minutes for maintenance.",
            modal: false
        )
        coordinator.onLiveNotification(restartAlert)
        XCTAssertTrue(coordinator.activeToasts.isEmpty)
        XCTAssertEqual(coordinator.activeRegionRestart?.notificationId, "restart-1")
        XCTAssertEqual(coordinator.activeRegionRestart?.regionName, "Caledon Oxbridge")
        XCTAssertEqual(coordinator.activeRegionRestart?.restartAtMs, 100_000 + 300_000)

        let remaining = RegionRestartCountdownPolicy.remainingSeconds(
            restartAtMs: coordinator.activeRegionRestart?.restartAtMs,
            nowMs: now + 60_000
        )
        XCTAssertEqual(remaining, 240)
        XCTAssertEqual(RegionRestartCountdownPolicy.countdownText(remainingSeconds: 240), "4:00")

        // Teleport Home invokes handler, marks read, and clears banner.
        var teleportHomeCalled = false
        let initiated = coordinator.teleportHomeForRegionRestart {
            teleportHomeCalled = true
            return true
        }
        XCTAssertTrue(initiated)
        XCTAssertTrue(teleportHomeCalled)
        XCTAssertNil(coordinator.activeRegionRestart)
        XCTAssertEqual(markedRead, ["restart-1"])

        // Cancellation clears active restart banner.
        dnd = false
        now += 10_000
        coordinator.onLiveNotification(alertRecord(id: "restart-2", body: "Simulator will restart in 2 minutes", modal: false))
        XCTAssertNotNil(coordinator.activeRegionRestart)
        coordinator.onLiveNotification(alertRecord(id: "restart-cancel", body: "Region restart cancelled.", modal: false))
        XCTAssertNil(coordinator.activeRegionRestart)

        // Region change clears banner when leaving the restarting region, keeps it on same region.
        coordinator.onLiveNotification(alertRecord(id: "restart-3", body: "Region is restarting in 90 seconds", modal: false))
        coordinator.handleRegionChange(regionName: "Caledon Oxbridge", previousRegionName: "Caledon Oxbridge")
        XCTAssertNotNil(coordinator.activeRegionRestart)
        coordinator.handleRegionChange(regionName: "Ahern", previousRegionName: "Caledon Oxbridge")
        XCTAssertNil(coordinator.activeRegionRestart)

        // Stay and Dismiss clear banner and mark read.
        coordinator.onLiveNotification(alertRecord(id: "restart-4", body: "Rolling restart in 3m", modal: false))
        coordinator.stayForRegionRestart()
        XCTAssertNil(coordinator.activeRegionRestart)
        XCTAssertEqual(markedRead.last, "restart-4")

        coordinator.onLiveNotification(alertRecord(id: "restart-5", body: "Rolling restart in 3m", modal: false))
        coordinator.dismissRegionRestart()
        XCTAssertNil(coordinator.activeRegionRestart)
        XCTAssertEqual(markedRead.last, "restart-5")
    }
}
