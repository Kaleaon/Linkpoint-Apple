import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests covering shell presence sync animation transitions, Busy DND
/// save-and-restore semantics, Busy offer auto-decline filtering across all
/// five `PendingOffer` kinds, and `PresenceIdleAutoAwayPolicy` timeout and
/// manual-override rules.
final class PresenceIdleAutoAwayPolicyTests: XCTestCase {
    // MARK: - PresenceAnimationTransition

    func testAnimationTransitionsOnlineAwayBusyOnline() {
        let toAway = PresenceAnimationTransition.transition(activeAnimId: nil, to: .away)
        XCTAssertNil(toAway.stopAnimId)
        XCTAssertEqual(toAway.startAnimId, PresenceStatus.awayAnimId)
        XCTAssertEqual(toAway.nextActiveAnimId, PresenceStatus.awayAnimId)

        let toBusy = PresenceAnimationTransition.transition(
            activeAnimId: toAway.nextActiveAnimId,
            to: .busy
        )
        XCTAssertEqual(toBusy.stopAnimId, PresenceStatus.awayAnimId)
        XCTAssertEqual(toBusy.startAnimId, PresenceStatus.busyAnimId)
        XCTAssertEqual(toBusy.nextActiveAnimId, PresenceStatus.busyAnimId)

        let toOnline = PresenceAnimationTransition.transition(
            activeAnimId: toBusy.nextActiveAnimId,
            to: .online
        )
        XCTAssertEqual(toOnline.stopAnimId, PresenceStatus.busyAnimId)
        XCTAssertNil(toOnline.startAnimId)
        XCTAssertNil(toOnline.nextActiveAnimId)

        let idempotentOnline = PresenceAnimationTransition.transition(
            activeAnimId: toOnline.nextActiveAnimId,
            to: .online
        )
        XCTAssertNil(idempotentOnline.stopAnimId)
        XCTAssertNil(idempotentOnline.startAnimId)
        XCTAssertNil(idempotentOnline.nextActiveAnimId)
    }

    // MARK: - PresenceBusyDndPolicy

    func testBusyDndEnablesWhenOffAndRestoresOffOnLeave() {
        var state = PresenceBusyDndPolicy.State()
        let enterBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .online,
            to: .busy,
            currentDoNotDisturb: false,
            state: &state
        )
        XCTAssertEqual(enterBusy.nextDoNotDisturb, true)
        XCTAssertEqual(state.priorManualDoNotDisturb, false)

        // Idempotent Busy must not clobber saved manual DND = false.
        let repeatBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .busy,
            to: .busy,
            currentDoNotDisturb: true,
            state: &state
        )
        XCTAssertEqual(repeatBusy.nextDoNotDisturb, true)
        XCTAssertEqual(state.priorManualDoNotDisturb, false)

        let leaveBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .busy,
            to: .online,
            currentDoNotDisturb: true,
            state: &state
        )
        XCTAssertEqual(leaveBusy.nextDoNotDisturb, false)
        XCTAssertNil(state.priorManualDoNotDisturb)
    }

    func testBusyDndPreservesPriorManualDndWhenAlreadyEnabled() {
        var state = PresenceBusyDndPolicy.State()
        let enterBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .online,
            to: .busy,
            currentDoNotDisturb: true,
            state: &state
        )
        XCTAssertEqual(enterBusy.nextDoNotDisturb, true)
        XCTAssertEqual(state.priorManualDoNotDisturb, true)

        let leaveBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .busy,
            to: .away,
            currentDoNotDisturb: true,
            state: &state
        )
        XCTAssertEqual(leaveBusy.nextDoNotDisturb, true)
        XCTAssertNil(state.priorManualDoNotDisturb)
    }

    func testManualDndToggleWhileBusyUpdatesSavedPreference() {
        var state = PresenceBusyDndPolicy.State()
        _ = PresenceBusyDndPolicy.handleStatusChange(
            from: .online,
            to: .busy,
            currentDoNotDisturb: false,
            state: &state
        )
        // User manually enables/keeps DND explicitly while Busy.
        PresenceBusyDndPolicy.handleManualDoNotDisturbChange(
            enabled: true,
            currentStatus: .busy,
            state: &state
        )
        let leaveBusy = PresenceBusyDndPolicy.handleStatusChange(
            from: .busy,
            to: .online,
            currentDoNotDisturb: true,
            state: &state
        )
        XCTAssertEqual(leaveBusy.nextDoNotDisturb, true)
    }

    // MARK: - SocialChatStore Busy DND + Notification Center recording

    @MainActor
    func testSocialChatStoreBusyDndSaveRestoreAndLifecycleSync() {
        let suite = "linkpoint.test.presence.dnd.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        var syncedDnd: [Bool] = []
        var syncedStatuses: [PresenceStatus] = []
        store.onSetNotificationDoNotDisturb = { syncedDnd.append($0) }
        store.onSetPresenceStatus = { syncedStatuses.append($0) }

        XCTAssertFalse(store.notificationDoNotDisturb)

        // Online -> Busy enables DND.
        store.setPresenceStatus(.busy)
        XCTAssertTrue(store.notificationDoNotDisturb)
        XCTAssertEqual(syncedDnd, [true])
        XCTAssertEqual(syncedStatuses, [.busy])

        // Busy -> Online restores DND to false.
        store.setPresenceStatus(.online)
        XCTAssertFalse(store.notificationDoNotDisturb)
        XCTAssertEqual(syncedDnd, [true, false])
        XCTAssertEqual(syncedStatuses, [.busy, .online])

        // Manual DND on -> Busy -> Online keeps DND on.
        store.setNotificationDoNotDisturb(true)
        store.setPresenceStatus(.busy)
        XCTAssertTrue(store.notificationDoNotDisturb)
        store.setPresenceStatus(.online)
        XCTAssertTrue(store.notificationDoNotDisturb)
        XCTAssertEqual(syncedDnd.last, true)
    }

    @MainActor
    func testSocialChatStoreRecordsDismissedBusyOffersForAllExpandedKinds() {
        let suite = "linkpoint.test.presence.offers.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        let inventoryOfferId = UUID().uuidString
        let friendOfferId = UUID().uuidString
        let groupOfferId = UUID().uuidString
        let senderId = UUID().uuidString
        let groupId = UUID()

        store.recordBusyAutoDeclinedInventory(
            offerId: inventoryOfferId,
            fromId: senderId,
            fromName: "Gift Box",
            text: "Welcome Shirt",
            assetType: 5,
            fromTask: true,
            nowMs: 1_000
        )
        store.recordBusyAutoDeclinedFriend(
            offerId: friendOfferId,
            fromId: senderId,
            fromName: "Alice Resident",
            text: "Let's be friends!",
            nowMs: 1_001
        )
        store.recordBusyAutoDeclinedGroupInvite(
            offerId: groupOfferId,
            groupId: groupId,
            fromName: "Bob Resident",
            text: "Builders Guild",
            fee: 0,
            nowMs: 1_002
        )

        for offerId in [inventoryOfferId, friendOfferId, groupOfferId] {
            let record = store.notifications.first { $0.referenceId == offerId }
            XCTAssertNotNil(record)
            XCTAssertEqual(record?.status, .dismissed)
            XCTAssertEqual(record?.resolutionSummary, "Auto-declined (Busy)")
        }
    }

    // MARK: - PresenceOfferAutoDeclinePolicy

    func testOfferAutoDeclineFilteringCoversAllFiveKinds() {
        let defaultBusy = PresenceConfig(status: .busy)
        XCTAssertTrue(PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: .lure, config: defaultBusy))
        XCTAssertTrue(PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: .teleportRequest, config: defaultBusy))
        XCTAssertTrue(PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: .inventory, config: defaultBusy))
        XCTAssertFalse(PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: .friend, config: defaultBusy))
        XCTAssertFalse(PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: .groupInvite, config: defaultBusy))

        let allEnabledBusy = PresenceConfig(
            status: .busy,
            busyAutoDeclineTp: true,
            busyAutoDeclineInventory: true,
            busyAutoDeclineFriend: true,
            busyAutoDeclineGroupInvite: true
        )
        for kind in PresenceOfferKind.allCases {
            XCTAssertTrue(
                PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: kind, config: allEnabledBusy)
            )
            // Historical offline offers must never be auto-declined.
            XCTAssertFalse(
                PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                    kind: kind,
                    config: allEnabledBusy,
                    isHistoricalOffline: true
                )
            )
        }

        // Online and Away never auto-decline offers.
        let awayConfig = PresenceConfig(
            status: .away,
            busyAutoDeclineTp: true,
            busyAutoDeclineInventory: true,
            busyAutoDeclineFriend: true,
            busyAutoDeclineGroupInvite: true
        )
        for kind in PresenceOfferKind.allCases {
            XCTAssertFalse(
                PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(kind: kind, config: awayConfig)
            )
        }
    }

    // MARK: - PresenceIdleAutoAwayPolicy

    func testIdleAutoAwayTransitionsAndRestoresOnInteraction() {
        var state = PresenceIdleAutoAwayPolicy.State()
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: 1_000, state: &state)

        // Before timeout: no action.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 300,
                nowMs: 300_999,
                state: &state
            ),
            .none
        )

        // At timeout: transition to Away.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 300,
                nowMs: 301_000,
                state: &state
            ),
            .setAutoAway
        )
        XCTAssertTrue(state.isAutoAwayActive)

        // Next foreground interaction restores Online.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.recordUserInteraction(
                currentStatus: .away,
                nowMs: 305_000,
                state: &state
            ),
            .restoreOnline
        )
        XCTAssertFalse(state.isAutoAwayActive)
    }

    func testIdleAutoAwayDoesNotOverwriteManualAwayOrBusy() {
        var state = PresenceIdleAutoAwayPolicy.State()
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: 1_000, state: &state)
        PresenceIdleAutoAwayPolicy.recordManualStatusChange(.away, nowMs: 2_000, state: &state)

        // Timeout does not fire when already manually Away.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .away,
                timeoutSeconds: 60,
                nowMs: 120_000,
                state: &state
            ),
            .none
        )

        // User tap does not clear manual Away.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.recordUserInteraction(
                currentStatus: .away,
                nowMs: 125_000,
                state: &state
            ),
            .none
        )

        // Manual Busy is also untouched by timeout or interaction.
        PresenceIdleAutoAwayPolicy.recordManualStatusChange(.busy, nowMs: 130_000, state: &state)
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .busy,
                timeoutSeconds: 60,
                nowMs: 250_000,
                state: &state
            ),
            .none
        )
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.recordUserInteraction(
                currentStatus: .busy,
                nowMs: 255_000,
                state: &state
            ),
            .none
        )
    }

    func testIdleAutoAwayPausesInBackgroundAndDisabledWhenTimeoutOff() {
        var state = PresenceIdleAutoAwayPolicy.State()
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: 1_000, state: &state)

        // Timeout Off (0) never triggers auto-away.
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 0,
                nowMs: 999_000,
                state: &state
            ),
            .none
        )

        // Background pauses timeout evaluation.
        PresenceIdleAutoAwayPolicy.recordScenePhase(isForegroundActive: false, nowMs: 2_000, state: &state)
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 60,
                nowMs: 500_000,
                state: &state
            ),
            .none
        )

        // Returning to foreground refreshes the idle clock.
        PresenceIdleAutoAwayPolicy.recordScenePhase(isForegroundActive: true, nowMs: 500_000, state: &state)
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 60,
                nowMs: 559_999,
                state: &state
            ),
            .none
        )
        XCTAssertEqual(
            PresenceIdleAutoAwayPolicy.evaluateTimeout(
                currentStatus: .online,
                timeoutSeconds: 60,
                nowMs: 560_000,
                state: &state
            ),
            .setAutoAway
        )
    }

    func testBackgroundAutoAwaySetsAwayAndRestoresOnlineOnForegroundReturn() {
        var state = PresenceIdleAutoAwayPolicy.State()
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: 10_000, state: &state)

        let toBackground = PresenceIdleAutoAwayPolicy.recordScenePhase(
            isForegroundActive: false,
            autoAwayOnBackground: true,
            currentStatus: .online,
            nowMs: 20_000,
            state: &state
        )
        XCTAssertEqual(toBackground, .setAutoAway)
        XCTAssertTrue(state.isAutoAwayActive)
        XCTAssertTrue(state.isBackgroundAutoAwayActive)

        let backToForeground = PresenceIdleAutoAwayPolicy.recordScenePhase(
            isForegroundActive: true,
            autoAwayOnBackground: true,
            currentStatus: .away,
            nowMs: 40_000,
            state: &state
        )
        XCTAssertEqual(backToForeground, .restoreOnline)
        XCTAssertFalse(state.isAutoAwayActive)
        XCTAssertFalse(state.isBackgroundAutoAwayActive)
    }

    func testBackgroundAutoAwayDoesNotOverrideManualAwayOrBusy() {
        var state = PresenceIdleAutoAwayPolicy.State()
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: 10_000, state: &state)
        PresenceIdleAutoAwayPolicy.recordManualStatusChange(.away, nowMs: 11_000, state: &state)

        let toBackground = PresenceIdleAutoAwayPolicy.recordScenePhase(
            isForegroundActive: false,
            autoAwayOnBackground: true,
            currentStatus: .away,
            nowMs: 20_000,
            state: &state
        )
        XCTAssertEqual(toBackground, .none)

        let backToForeground = PresenceIdleAutoAwayPolicy.recordScenePhase(
            isForegroundActive: true,
            autoAwayOnBackground: true,
            currentStatus: .away,
            nowMs: 40_000,
            state: &state
        )
        XCTAssertEqual(backToForeground, .none)
    }
}

final class OfferNotificationAssetTypeLocaleTests: XCTestCase {
    @MainActor
    func testBusyDeclinedInventoryOfferBodyUsesNotificationLocale() {
        let suite = "linkpoint.test.offer.locale.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SocialChatStore(
            chatLogStore: nil, muteDefaults: defaults
        )
        store.notificationLocale = Locale(identifier: "de")
        let offerId = UUID().uuidString
        store.recordBusyAutoDeclinedInventory(
            offerId: offerId,
            fromId: UUID().uuidString,
            fromName: "Gift Box",
            text: "",
            assetType: 6,
            fromTask: true,
            nowMs: 1_000
        )
        let expected = AssetTypeLabels
            .localized(in: Locale(identifier: "de"))
            .label(for: 6)
        let record = store.notifications.first {
            $0.referenceId == offerId
        }
        XCTAssertEqual(record?.body, "\(expected): Item")
        XCTAssertNotEqual(expected, "Object")
    }

    @MainActor
    func testLiveInventoryOfferBodyUsesNotificationLocale() {
        let store = SocialChatStore()
        store.notificationLocale = Locale(identifier: "de")
        let offer = PendingOfferRow.inventory(
            id: UUID(),
            fromId: UUID(),
            fromName: "Dan",
            text: "Gift",
            assetType: 7,
            objectId: UUID(),
            fromTask: false
        )
        store.applyPendingOffers([offer])
        store.syncLiveOffersAndDialogsToNotifications(
            nowMs: 1_700_000_000_000
        )
        let expected = AssetTypeLabels
            .localized(in: Locale(identifier: "de"))
            .label(for: 7)
        let record = store.notifications.first {
            $0.referenceId == offer.id.uuidString
        }
        XCTAssertEqual(record?.body, "\(expected): Gift")
        XCTAssertNotEqual(expected, "Notecard")
    }
}
