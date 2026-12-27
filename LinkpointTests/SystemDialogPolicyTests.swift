// XCTest goldens for SystemDialogPolicy.swift (mirror
// cycle 470, Android PR #236 merge 5fd69719), mirroring
// Android SystemDialogAndCsubTest.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SystemDialogPolicyTests: XCTestCase {
    private func alert(id: String, title: String, body: String = "",
                       kind: NotificationKind = .simulatorAlert,
                       status: NotificationStatus = .unread) -> NotificationRecord {
        NotificationRecord(id: id, category: .alerts, kind: kind,
                           title: title, body: body, timestampMs: 0,
                           status: status)
    }

    func testRegionRestartDetectorIdentifiesRestartAndShutdownAlertsOnly() {
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "a", title: "Region restart in 5 minutes")
        ))
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "b", title: "Simulator", body: "Shutting down for maintenance")
        ))
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "c", title: "Rolling restart scheduled")
        ))
        XCTAssertFalse(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "d", title: "Welcome to the region")
        ))
        XCTAssertFalse(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "e", title: "Region restart", kind: .offer)
        ))
        XCTAssertEqual(RegionRestartAlertDetector.restartPatterns.count, 12)
    }

    func testQueuePrioritizesAllEightMomentsDeterministically() {
        let queue = SystemDialogQueueBuilder.buildQueue(
            scriptPermissions: [
                ScriptPermissionMomentInput(id: "std", requiresCaution: false),
                ScriptPermissionMomentInput(id: "caution", requiresCaution: true),
            ],
            notifications: [
                alert(id: "general", title: "Estate notice"),
                alert(id: "restart", title: "Region will restart in 2 minutes"),
                alert(id: "read-restart", title: "Region restart", status: .read),
            ],
            offers: [
                OfferMomentInput(id: "inv", isTeleport: false),
                OfferMomentInput(id: "lure", isTeleport: true),
            ],
            paymentTargetId: "pay",
            dialogIds: ["dlg"],
            doNotDisturb: false
        )
        XCTAssertEqual(queue.map(\.priority), [0, 1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(queue.first, .cautionScriptPermission(id: "caution"))
        XCTAssertEqual(queue.last, .scriptDialogPrompt(id: "dlg"))
        XCTAssertEqual(SystemDialogQueueBuilder.queueBadgeText(queueCount: 8), "+7")
        XCTAssertNil(SystemDialogQueueBuilder.queueBadgeText(queueCount: 1))
    }

    func testDoNotDisturbAndZenSuppressNonUrgentOnly() {
        for zen in [false, true] {
            let queue = SystemDialogQueueBuilder.buildQueue(
                scriptPermissions: [
                    ScriptPermissionMomentInput(id: "std", requiresCaution: false),
                    ScriptPermissionMomentInput(id: "caution", requiresCaution: true),
                ],
                notifications: [
                    alert(id: "general", title: "Estate notice"),
                    alert(id: "restart", title: "Simulator is restarting"),
                ],
                offers: [OfferMomentInput(id: "lure", isTeleport: true)],
                paymentTargetId: "pay",
                dialogIds: ["dlg"],
                doNotDisturb: !zen, isZen: zen
            )
            XCTAssertEqual(queue.map(\.priority), [0, 1, 3])
            XCTAssertTrue(queue.allSatisfy(\.bypassesDoNotDisturb))
        }
    }

    func testCsubRegistryDefaultsSelectRejectReset() {
        let registry = ScreenSubViewRegistry()
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "local")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenPeople), "all")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenRadar), "nearby")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenMap), "region")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenWorld), "cam")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenOutfits), "outfits")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenBuild), "create")
        XCTAssertEqual(registry.entriesFor("build").count, 6)
        XCTAssertEqual(registry.entriesFor("NOPE").count, 0)

        registry.select(ScreenSubViewRegistry.screenChat, "group")
        registry.select(ScreenSubViewRegistry.screenOutfits, "shape")
        registry.select(ScreenSubViewRegistry.screenWorld, "gfx")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenChat], "group")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenOutfits], "shape")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenWorld], "gfx")

        registry.select(ScreenSubViewRegistry.screenChat, "nonexistent")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "group")

        registry.reset()
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "local")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenOutfits), "outfits")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenWorld), "cam")
    }

    func testSheetPresentationRule() {
        XCTAssertEqual(SystemDialogSheetPolicy.presentation(head: nil), .none)
        XCTAssertEqual(
            SystemDialogSheetPolicy.presentation(
                head: .cautionScriptPermission(id: "c")
            ), .cautionModal
        )
        XCTAssertEqual(
            SystemDialogSheetPolicy.presentation(
                head: .regionRestartAlert(id: "r")
            ), .bottomSheet
        )
        XCTAssertEqual(SystemDialogSheetPolicy.minTouchTargetPt, 48)
    }

    func testRegionRestartCountdownClassificationHardening() {
        // Param region + explicit seconds win over current.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart",
                    body: "Restarting soon",
                    params: ["region_name": "Beta",
                             "restart_seconds": "300",
                             "time": "9"],
                    currentRegionName: "Alpha"
                )
            ),
            .restarting(regionName: "Beta", durationSeconds: 300)
        )
        // Generic key is last resort only.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Simulator will restart",
                    body: "",
                    params: ["countdown": "90"],
                    currentRegionName: "Alpha"
                )
            ),
            .restarting(regionName: "Alpha", durationSeconds: 90)
        )
        // Negative / unbounded durations are unknown, not now.
        for raw in ["-5", "999999", "inf", "nan"] {
            XCTAssertEqual(
                RegionRestartCountdownPolicy.classify(
                    RegionRestartAlertInput(
                        title: "Region restart", body: "",
                        params: ["restart_seconds": raw]
                    )
                ),
                .restarting(regionName: nil, durationSeconds: nil),
                raw
            )
        }
        // Text composites and clock forms.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region: Beta will restart in 4:30",
                    body: ""
                )
            ),
            .restarting(regionName: "beta", durationSeconds: 270)
        )
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart in 1h 5m", body: ""
                )
            ),
            .restarting(regionName: nil, durationSeconds: 3900)
        )
        // Broad shutdown phrasing and object senders: none.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Shutting down", body: "going down for tea"
                )
            ),
            .none
        )
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart in 5 minutes", body: "",
                    senderIsObject: true
                )
            ),
            .none
        )
        // Cancellation checked before restart, named region kept.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart cancelled", body: "",
                    params: ["region_name": "Beta"],
                    currentRegionName: "Alpha"
                )
            ),
            .cancelled(regionName: "Beta")
        )
    }

    func testRegionRestartStateMachineRegionBinding() {
        let active = RegionRestartState(
            regionName: "Alpha", restartAtMs: 301_000,
            rawMessage: "restart", notificationId: "n1"
        )
        // Same-region follow-up updates the same notification.
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .restarting(
                    regionName: "alpha", durationSeconds: 120
                ),
                notificationId: "n2", rawMessage: "again",
                nowMs: 1_000, modal: true
            ),
            .updated(RegionRestartState(
                regionName: "alpha", restartAtMs: 121_000,
                rawMessage: "again", notificationId: "n1",
                modal: true
            ))
        )
        // Another region supersedes; its cancellation cannot
        // clear Alpha, Alpha's own cancellation can.
        if case .superseded(let previous, let state) =
            RegionRestartStateMachine.apply(
                current: active,
                classification: .restarting(
                    regionName: "Beta", durationSeconds: 60
                ),
                notificationId: "n3", rawMessage: "beta",
                nowMs: 1_000
            ) {
            XCTAssertEqual(previous, "n1")
            XCTAssertEqual(state.notificationId, "n3")
        } else { XCTFail("expected superseded") }
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .cancelled(regionName: "Beta"),
                notificationId: "n4", rawMessage: "",
                nowMs: 1_000
            ),
            .none
        )
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .cancelled(regionName: nil),
                notificationId: "n5", rawMessage: "",
                nowMs: 1_000
            ),
            .cleared(notificationId: "n1", reason: .cancelled)
        )
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Alpha"
            ), .none
        )
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Beta"
            ),
            .cleared(notificationId: "n1", reason: .leftRegion)
        )
        XCTAssertEqual(
            RegionRestartStateMachine.disconnect(current: active),
            .cleared(notificationId: "n1", reason: .disconnected)
        )
        // Mirror c743 (Android 17b7da91): handshake into
        // the restarting region keeps the warning even
        // when the previous region differs, any case.
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: " ALPHA ",
                previousRegionName: "Testville",
                newRegionId: "id-a",
                previousRegionId: "id-a"
            ), .none
        )
        // Blank restart name: vs-previous still clears
        // on a genuine move, keeps on a re-handshake.
        let unnamed = RegionRestartState(
            regionName: " ", restartAtMs: nil,
            rawMessage: "restart", notificationId: "n9"
        )
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: unnamed, regionName: "Beta",
                previousRegionName: "Alpha",
                newRegionId: nil, previousRegionId: nil
            ),
            .cleared(notificationId: "n9",
                     reason: .leftRegion)
        )
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: unnamed, regionName: "alpha",
                previousRegionName: "Alpha",
                newRegionId: nil, previousRegionId: nil
            ),
            .none
        )
        // Blank handshake name is no evidence of a move;
        // a changed region id clears even same-named.
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "  ",
                previousRegionName: "Testville",
                newRegionId: nil, previousRegionId: nil
            ),
            .none
        )
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Alpha",
                previousRegionName: "Alpha",
                newRegionId: "ID-B",
                previousRegionId: "id-a"
            ),
            .cleared(notificationId: "n1",
                     reason: .leftRegion)
        )
        // Countdown ceil / unknown / format.
        XCTAssertEqual(RegionRestartCountdownPolicy
            .remainingSeconds(restartAtMs: 301_000, nowMs: 1_500), 300)
        XCTAssertNil(RegionRestartCountdownPolicy
            .remainingSeconds(restartAtMs: nil, nowMs: 0))
        XCTAssertEqual(RegionRestartCountdownPolicy
            .countdownText(remainingSeconds: 3905), "1:05:05")
        XCTAssertEqual(RegionRestartCountdownPolicy
            .countdownText(remainingSeconds: 65), "1:05")
        XCTAssertFalse(RegionRestartCountdownPolicy.announcesPerTick)
    }

    func testRegionRestartEvacuationLandmarksAndActions() {
        let landmarks = RegionRestartEvacuationPolicy
            .evacuationLandmarks([
                RegionRestartLandmark(
                    itemId: "link", assetId: "A1",
                    label: "Link label", isLink: true
                ),
                RegionRestartLandmark(
                    itemId: "fav", assetId: "a1",
                    label: "Favourite label", isFavourite: true
                ),
                RegionRestartLandmark(
                    itemId: "null", assetId: RegionRestartEvacuationPolicy.nullAssetId,
                    label: "Null"
                ),
                RegionRestartLandmark(
                    itemId: "plain", assetId: "A2", label: "Plain"
                ),
                RegionRestartLandmark(
                    itemId: "plain", assetId: "A3", label: "Dupe"
                ),
            ])
        XCTAssertEqual(landmarks.map(\.itemId), ["fav", "plain"])
        XCTAssertEqual(landmarks.first?.label, "Favourite label")
        // Mirror cycle 789: unnamed landmark label falls
        // back to the localized name, never blank.
        XCTAssertEqual(RegionRestartEvacuationPolicy.displayLabel(
            name: "", fallbackName: "Landmark"
        ), "Landmark")
        XCTAssertEqual(RegionRestartEvacuationPolicy.displayLabel(
            name: "  \n ", fallbackName: "Repère"
        ), "Repère")
        XCTAssertEqual(RegionRestartEvacuationPolicy.displayLabel(
            name: "  Home  ", fallbackName: "Landmark"
        ), "Home")
        let state = RegionRestartState(
            regionName: "Alpha", restartAtMs: nil,
            rawMessage: "", notificationId: "n1"
        )
        // Strict id binding: stale card is a no-op.
        XCTAssertFalse(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportHome, state: state,
            notificationId: "stale", connected: true,
            surface: .sheet
        ).enabled)
        // Teleports are connected-gated; sheet stay marks
        // read and keeps the card, card actions dismiss.
        XCTAssertFalse(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportLandmark(itemId: "fav"), state: state,
            notificationId: "n1", connected: false,
            surface: .sheet
        ).enabled)
        XCTAssertEqual(RegionRestartEvacuationPolicy.actionPlan(
            action: .stay, state: state, notificationId: "n1",
            connected: true, surface: .sheet
        ),
        .init(enabled: true, markRead: true, dismissCard: false))
        XCTAssertEqual(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportHome, state: state,
            notificationId: "n1", connected: true,
            surface: .notificationCard
        ),
        .init(enabled: true, markRead: true, dismissCard: true))
    }

    @MainActor
    func testRegionRestartLifecycleAlertFollowUpAndObjectExclusion() {
        let suiteName = "RegionRestartLifecycleTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let lifecycleStore = SessionLifecycleStore(defaults: defaults)
        let socialChatStore = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        lifecycleStore.updateState(.connected(ConnectedSession(
            agentId: UUID().uuidString,
            sessionId: UUID().uuidString,
            displayName: "Resident",
            regionName: "Alpha"
        )))

        var activatedIds: [String] = []
        lifecycleStore.onRegionRestartActivated = { state in
            activatedIds.append(state.notificationId)
        }
        socialChatStore.onLiveSimulatorAlertNotification = { record, extraParams in
            let result = lifecycleStore.handleSimulatorAlert(
                record,
                extraParams: extraParams,
                currentRegionName: lifecycleStore.activeShellSession?.regionName,
                nowMs: 10_000
            )
            if result.record.id != record.id
                || result.record.body != record.body
                || result.record.modal != record.modal {
                socialChatStore.upsertNotification(result.record, replacingId: record.id)
            }
        }

        // Object-sender alert must never activate RegionRestartState.
        let objectRecord = socialChatStore.recordSimulatorAlert(
            message: "Region Alpha will restart in 5 minutes",
            modal: true,
            senderName: "Greeter Prim",
            senderIsObject: true,
            extraParams: ["restart_seconds": "300"]
        )
        XCTAssertNotNil(objectRecord)
        XCTAssertNil(lifecycleStore.regionRestartState)
        XCTAssertTrue(activatedIds.isEmpty)

        // Simulator restart alert activates state and opens modal.
        let firstRecord = socialChatStore.recordSimulatorAlert(
            message: "Region Alpha will restart in 5 minutes",
            modal: true,
            extraParams: ["region_name": "Alpha", "restart_seconds": "300"]
        )
        guard let firstId = firstRecord?.id else {
            XCTFail("expected simulator alert record")
            return
        }
        XCTAssertEqual(lifecycleStore.regionRestartState?.notificationId, firstId)
        XCTAssertEqual(lifecycleStore.regionRestartState?.restartAtMs, 310_000)
        XCTAssertEqual(lifecycleStore.regionRestartState?.modal, true)
        XCTAssertEqual(lifecycleStore.notificationPresentation.activeModalAlert?.id, firstId)
        XCTAssertEqual(activatedIds, [firstId])

        // Same-region follow-up updates the existing notificationId in place without duplicate cards.
        let secondRecord = socialChatStore.recordSimulatorAlert(
            message: "Region Alpha will restart in 2 minutes",
            modal: true,
            extraParams: ["region_name": "Alpha", "restart_seconds": "120"]
        )
        XCTAssertNotNil(secondRecord)
        XCTAssertEqual(lifecycleStore.regionRestartState?.notificationId, firstId)
        XCTAssertEqual(lifecycleStore.regionRestartState?.restartAtMs, 130_000)
        XCTAssertEqual(
            socialChatStore.notifications.filter { $0.kind == .simulatorAlert && !$0.senderIsObject }.count,
            1
        )
        XCTAssertEqual(
            socialChatStore.notifications.first(where: { $0.id == firstId })?.body,
            "Region Alpha will restart in 2 minutes"
        )
        XCTAssertEqual(
            lifecycleStore.notificationPresentation.activeModalAlert?.body,
            "Region Alpha will restart in 2 minutes"
        )

        // Matching cancellation clears state and removes the active restart modal.
        _ = socialChatStore.recordSimulatorAlert(
            message: "Region restart cancelled",
            modal: false,
            extraParams: ["region_name": "Alpha"]
        )
        XCTAssertNil(lifecycleStore.regionRestartState)
        XCTAssertNotEqual(lifecycleStore.notificationPresentation.activeModalAlert?.id, firstId)
    }

    @MainActor
    func testRegionRestartHandshakePreservationAndDisconnectClearing() {
        let suiteName = "RegionRestartHandshakeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let lifecycleStore = SessionLifecycleStore(defaults: defaults)
        lifecycleStore.updateState(.connected(ConnectedSession(
            agentId: UUID().uuidString,
            sessionId: UUID().uuidString,
            displayName: "Resident",
            regionName: "Alpha"
        )))

        // Record initial region before warning arrives.
        XCTAssertEqual(
            lifecycleStore.handleRegionHandshake(regionName: "PreviousSim", regionId: "id-a"),
            .none
        )

        let record = alert(id: "restart-1", title: "Simulator Alert", body: "Region Alpha will restart in 4 minutes")
        _ = lifecycleStore.handleSimulatorAlert(
            record,
            extraParams: ["region_name": "Alpha", "restart_seconds": "240"],
            currentRegionName: "Alpha",
            nowMs: 5_000
        )
        XCTAssertEqual(lifecycleStore.regionRestartState?.notificationId, "restart-1")

        // Same-region handshake preserves warning even when previous region differed.
        XCTAssertEqual(
            lifecycleStore.handleRegionHandshake(regionName: " ALPHA ", regionId: "id-a"),
            .none
        )
        XCTAssertEqual(lifecycleStore.regionRestartState?.notificationId, "restart-1")

        // Leaving to a different region clears warning.
        XCTAssertEqual(
            lifecycleStore.handleRegionHandshake(regionName: "Beta", regionId: "id-b"),
            .cleared(notificationId: "restart-1", reason: .leftRegion)
        )
        XCTAssertNil(lifecycleStore.regionRestartState)

        // Re-activate and verify disconnect clears warning.
        let record2 = alert(id: "restart-2", title: "Simulator Alert", body: "Region Beta will restart in 3 minutes")
        _ = lifecycleStore.handleSimulatorAlert(
            record2,
            extraParams: ["region_name": "Beta", "restart_seconds": "180"],
            currentRegionName: "Beta",
            nowMs: 10_000
        )
        XCTAssertEqual(lifecycleStore.regionRestartState?.notificationId, "restart-2")
        XCTAssertEqual(
            lifecycleStore.handleRegionRestartDisconnect(),
            .cleared(notificationId: "restart-2", reason: .disconnected)
        )
        XCTAssertNil(lifecycleStore.regionRestartState)
    }

    @MainActor
    func testRegionRestartLandmarksProviderAndLazyFolderFetch() {
        let store = CommerceInventoryStore()
        let gridKey = "test-grid-\(UUID().uuidString)"
        store.bindSession(gridKey: gridKey, name: "Resident", agentId: UUID())
        defer { store.landmarkFavoritesStore.clearGridData(gridKey: gridKey) }

        let landmarksFolderId = UUID()
        let emptySnapshot = InventorySnapshot(
            rootId: UUID(),
            folders: [
                landmarksFolderId: InventoryFolderInfo(
                    id: landmarksFolderId,
                    parentId: nil,
                    name: "Landmarks",
                    typeDefault: InventoryActionPolicy.assetLandmark,
                    version: 1
                ),
            ],
            items: [:],
            loaded: []
        )
        store.applyInventorySnapshot(emptySnapshot)

        var fetchedFolders: [UUID] = []
        var teleportHomeCount = 0
        store.onFetchInventoryFolder = { folderId, completion in
            fetchedFolders.append(folderId)
            completion(nil)
        }
        store.onTeleportHome = {
            teleportHomeCount += 1
            return true
        }

        // Empty cache triggers a single lazy Landmarks folder fetch without blocking Teleport Home.
        XCTAssertTrue(store.ensureRegionRestartLandmarksLoaded(forNotificationId: "alert-1"))
        XCTAssertEqual(fetchedFolders, [landmarksFolderId])
        XCTAssertFalse(store.ensureRegionRestartLandmarksLoaded(forNotificationId: "alert-1"))
        XCTAssertEqual(fetchedFolders.count, 1)

        store.teleportHome()
        XCTAssertEqual(teleportHomeCount, 1)

        // Populate landmarks (including favorite, link sharing asset, plain, and null asset).
        let sharedAsset = UUID()
        let plainAsset = UUID()
        let favItemId = UUID()
        let linkItemId = UUID()
        let plainItemId = UUID()
        let nullItemId = UUID()

        store.landmarkFavoritesStore.pin(favItemId.uuidString)
        let populatedSnapshot = InventorySnapshot(
            rootId: emptySnapshot.rootId,
            folders: emptySnapshot.folders,
            items: [
                landmarksFolderId: [
                    InventoryItemInfo(
                        id: linkItemId,
                        parentId: landmarksFolderId,
                        name: "Link Copy",
                        assetType: WearableResolutionPolicy.assetLink,
                        description: "",
                        assetId: favItemId,
                        invType: InventoryActionPolicy.assetLandmark
                    ),
                    InventoryItemInfo(
                        id: favItemId,
                        parentId: landmarksFolderId,
                        name: "Zeta Home Base",
                        assetType: InventoryActionPolicy.assetLandmark,
                        description: "",
                        assetId: sharedAsset
                    ),
                    InventoryItemInfo(
                        id: plainItemId,
                        parentId: landmarksFolderId,
                        name: "Alpha Plaza",
                        assetType: InventoryActionPolicy.assetLandmark,
                        description: "",
                        assetId: plainAsset
                    ),
                    InventoryItemInfo(
                        id: nullItemId,
                        parentId: landmarksFolderId,
                        name: "Broken Landmark",
                        assetType: InventoryActionPolicy.assetLandmark,
                        description: "",
                        assetId: InventoryStreaming.nullUuid
                    ),
                ],
            ],
            loaded: [landmarksFolderId]
        )
        store.applyInventorySnapshot(populatedSnapshot)

        let evacuation = store.regionRestartEvacuationLandmarks()
        XCTAssertEqual(evacuation.map(\.itemId), [favItemId.uuidString, plainItemId.uuidString])
        XCTAssertEqual(evacuation.first?.isFavourite, true)
        XCTAssertEqual(evacuation.first?.label, "Zeta Home Base")

        // Cached landmarks skip further lazy fetches.
        XCTAssertFalse(store.ensureRegionRestartLandmarksLoaded(forNotificationId: "alert-2"))
        XCTAssertEqual(fetchedFolders.count, 1)
    }

    @MainActor
    func testRegionRestartDualSurfaceActionPlansAndCardActionMapping() {
        let suiteName = "RegionRestartActionPlanTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let lifecycleStore = SessionLifecycleStore(defaults: defaults)
        lifecycleStore.updateState(.connected(ConnectedSession(
            agentId: UUID().uuidString,
            sessionId: UUID().uuidString,
            displayName: "Resident",
            regionName: "Alpha"
        )))

        var record = alert(id: "restart-act-1", title: "Simulator Alert", body: "Region Alpha will restart in 5 minutes")
        record.modal = true
        _ = lifecycleStore.handleSimulatorAlert(
            record,
            extraParams: ["region_name": "Alpha", "restart_seconds": "300"],
            currentRegionName: "Alpha",
            nowMs: 1_000
        )

        // NotificationCenterPolicy maps active restart alerts to .regionRestartEvacuation.
        XCTAssertEqual(
            NotificationCenterPolicy.cardAction(
                item: record,
                hasLivePermission: false,
                hasLiveOffer: false,
                hasLiveDialog: false,
                dialogIsTextBox: false,
                isActiveRegionRestart: true
            ),
            .regionRestartEvacuation
        )
        XCTAssertEqual(
            NotificationCenterPolicy.cardAction(
                item: record,
                hasLivePermission: false,
                hasLiveOffer: false,
                hasLiveDialog: false,
                dialogIsTextBox: false,
                isActiveRegionRestart: false
            ),
            .dismissOnly
        )

        var landmarkTeleports: [String] = []
        var homeTeleports = 0
        var dismissedCards: [String] = []

        // Disconnected gates teleport actions.
        let offlinePlan = lifecycleStore.executeRegionRestartAction(
            .teleportHome,
            notificationId: "restart-act-1",
            surface: .sheet,
            connected: false,
            onTeleportLandmark: { landmarkTeleports.append($0) },
            onTeleportHome: { homeTeleports += 1 },
            onDismissCard: { dismissedCards.append($0) }
        )
        XCTAssertFalse(offlinePlan.enabled)
        XCTAssertEqual(homeTeleports, 0)

        // Sheet Stay marks read and closes modal while keeping card active.
        let stayPlan = lifecycleStore.executeRegionRestartAction(
            .stay,
            notificationId: "restart-act-1",
            surface: .sheet,
            connected: true,
            onTeleportLandmark: { landmarkTeleports.append($0) },
            onTeleportHome: { homeTeleports += 1 },
            onDismissCard: { dismissedCards.append($0) }
        )
        XCTAssertEqual(stayPlan, .init(enabled: true, markRead: true, dismissCard: false))
        XCTAssertTrue(dismissedCards.isEmpty)
        XCTAssertNil(lifecycleStore.notificationPresentation.activeModalAlert)

        // Card Teleport to Landmark executes teleport and dismisses card.
        let cardLandmarkPlan = lifecycleStore.executeRegionRestartAction(
            .teleportLandmark(itemId: "lm-fav"),
            notificationId: "restart-act-1",
            surface: .notificationCard,
            connected: true,
            onTeleportLandmark: { landmarkTeleports.append($0) },
            onTeleportHome: { homeTeleports += 1 },
            onDismissCard: { dismissedCards.append($0) }
        )
        XCTAssertEqual(cardLandmarkPlan, .init(enabled: true, markRead: true, dismissCard: true))
        XCTAssertEqual(landmarkTeleports, ["lm-fav"])
        XCTAssertEqual(dismissedCards, ["restart-act-1"])

        // All seven typed L10n keys match RegionRestartCountdownPolicy constants.
        XCTAssertEqual(L10n.Shell.RegionRestart.countdown.rawValue, RegionRestartCountdownPolicy.countdownLabelKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.countdownUnknown.rawValue, RegionRestartCountdownPolicy.unknownCountdownKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.teleportLandmark.rawValue, RegionRestartCountdownPolicy.teleportLandmarkKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.teleportHome.rawValue, RegionRestartCountdownPolicy.teleportHomeKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.stay.rawValue, RegionRestartCountdownPolicy.stayKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.dismiss.rawValue, RegionRestartCountdownPolicy.dismissKey)
        XCTAssertEqual(L10n.Shell.RegionRestart.cancelled.rawValue, RegionRestartCountdownPolicy.cancelledKey)
    }
}

final class ScriptDialogWireframeChromeTests: XCTestCase {
    // Distinct slot colours so a swapped pair fails.
    private func scheme() -> LinkpointScheme {
        func rgb(_ v: Double) -> LinkpointRGB {
            LinkpointRGB(red: v, green: v, blue: v)
        }
        return LinkpointScheme(
            primary: rgb(0.11), onPrimary: rgb(0.12),
            primaryContainer: rgb(0.13),
            onPrimaryContainer: rgb(0.14),
            inversePrimary: rgb(0.15),
            secondary: rgb(0.21), onSecondary: rgb(0.22),
            secondaryContainer: rgb(0.23),
            onSecondaryContainer: rgb(0.24),
            tertiary: rgb(0.31), onTertiary: rgb(0.32),
            tertiaryContainer: rgb(0.33),
            onTertiaryContainer: rgb(0.34),
            background: rgb(0.41), onBackground: rgb(0.42),
            surface: rgb(0.43), onSurface: rgb(0.44),
            surfaceVariant: rgb(0.45),
            onSurfaceVariant: rgb(0.46),
            surfaceTint: rgb(0.47),
            inverseSurface: rgb(0.48),
            inverseOnSurface: rgb(0.49),
            error: rgb(0.51), onError: rgb(0.52),
            errorContainer: rgb(0.53),
            onErrorContainer: rgb(0.54),
            outline: rgb(0.61), outlineVariant: rgb(0.62),
            scrim: rgb(0.63), surfaceBright: rgb(0.64),
            surfaceDim: rgb(0.65),
            surfaceContainerLowest: rgb(0.66),
            surfaceContainerLow: rgb(0.67),
            surfaceContainer: rgb(0.68),
            surfaceContainerHigh: rgb(0.69),
            surfaceContainerHighest: rgb(0.70))
    }

    func testOpaqueContainerColorsAllTones() {
        let s = scheme()
        XCTAssertEqual(
            s.opaqueContainerColors(tone: .primary),
            ContrastSafeContainerColors(
                container: s.primaryContainer,
                content: s.onPrimaryContainer))
        XCTAssertEqual(
            s.opaqueContainerColors(tone: .secondary)
                .container, s.secondaryContainer)
        XCTAssertEqual(
            s.opaqueContainerColors(tone: .tertiary)
                .content, s.onTertiaryContainer)
        XCTAssertEqual(
            s.opaqueContainerColors(tone: .error),
            ContrastSafeContainerColors(
                container: s.errorContainer,
                content: s.onErrorContainer))
    }

    func testRecordingWireframeOpaqueSquareDot() {
        let s = scheme()
        let plan = ScriptDialogWireframeChromePolicy
            .recordingPlan(
                isRecording: true,
                usesWireframeHudChrome: true,
                sharpCorners: true, scheme: s)
        XCTAssertEqual(
            plan.containerFill, .opaque(s.tertiaryContainer))
        XCTAssertEqual(plan.content, s.onTertiaryContainer)
        XCTAssertEqual(plan.dotColor, s.onTertiaryContainer)
        XCTAssertTrue(plan.dotIsRectangle)
    }

    func testRecordingLiquidGlassTranslucentCircleDot() {
        let s = scheme()
        let plan = ScriptDialogWireframeChromePolicy
            .recordingPlan(
                isRecording: true,
                usesWireframeHudChrome: false,
                sharpCorners: false, scheme: s)
        XCTAssertEqual(
            plan.containerFill,
            .translucent(s.tertiaryContainer, alpha: 0.28))
        XCTAssertEqual(plan.content, s.tertiary)
        XCTAssertEqual(plan.dotColor, s.tertiary)
        XCTAssertFalse(plan.dotIsRectangle)
    }

    func testRecordingIdleSameInBothChromes() {
        let s = scheme()
        for wire in [true, false] {
            let plan = ScriptDialogWireframeChromePolicy
                .recordingPlan(
                    isRecording: false,
                    usesWireframeHudChrome: wire,
                    sharpCorners: wire, scheme: s)
            XCTAssertEqual(
                plan.containerFill,
                .opaque(s.surfaceContainerHigh))
            XCTAssertEqual(plan.content, s.onSurface)
            XCTAssertEqual(plan.dotIsRectangle, wire)
        }
    }

    func testTabPillSelectedArmsAndBorder() {
        let s = scheme()
        let wire = ScriptDialogWireframeChromePolicy
            .tabPillPlan(
                selected: true,
                usesWireframeHudChrome: true, scheme: s)
        XCTAssertEqual(
            wire.containerFill, .opaque(s.primaryContainer))
        XCTAssertEqual(wire.content, s.onPrimaryContainer)
        XCTAssertTrue(wire.usesDefaultBorder)
        let glass = ScriptDialogWireframeChromePolicy
            .tabPillPlan(
                selected: true,
                usesWireframeHudChrome: false, scheme: s)
        XCTAssertEqual(
            glass.containerFill,
            .translucent(s.primaryContainer, alpha: 0.26))
        XCTAssertEqual(glass.content, s.primary)
        XCTAssertFalse(glass.usesDefaultBorder)
    }

    func testTabPillUnselectedAndHistoryBadgeBorder() {
        let s = scheme()
        for wire in [true, false] {
            let pill = ScriptDialogWireframeChromePolicy
                .tabPillPlan(
                    selected: false,
                    usesWireframeHudChrome: wire, scheme: s)
            XCTAssertEqual(
                pill.containerFill,
                .opaque(s.surfaceContainerLow))
            XCTAssertEqual(pill.content, s.onSurfaceVariant)
            XCTAssertEqual(pill.usesDefaultBorder, wire)
            let badge = ScriptDialogWireframeChromePolicy
                .historyBadgePlan(
                    usesWireframeHudChrome: wire, scheme: s)
            XCTAssertEqual(
                badge.containerFill,
                .opaque(s.surfaceContainerLowest))
            XCTAssertEqual(badge.usesDefaultBorder, wire)
        }
        XCTAssertEqual(
            ScriptDialogWireframeChromePolicy
                .historyOutcomeIdentifier(index: 0),
            "script_dialog_history_outcome_0")
        XCTAssertEqual(
            ScriptDialogWireframeChromePolicy
                .recordingDotIdentifier,
            "script_dialog_record_macro_dot")
        XCTAssertEqual(
            ScriptDialogWireframeChromePolicy
                .minControlHeightPt, 48)
        XCTAssertEqual(
            ScriptDialogWireframeChromePolicy
                .recordingDotSizePt, 8)
    }
}

final class DocumentPickerFailurePolicyTests: XCTestCase {
    func testUserCancelledIsSilentNoOp() {
        let outcome = DocumentPickerFailurePolicy
            .outcome(for: CocoaError(.userCancelled))
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertFalse(
            DocumentPickerFailurePolicy
                .shouldSurfaceError(for: outcome))
        XCTAssertTrue(
            DocumentPickerFailurePolicy
                .clearsPendingRequest(for: outcome))
    }

    func testOtherCocoaErrorsSurface() {
        for code in [CocoaError.Code.fileReadNoSuchFile,
                     .fileReadNoPermission,
                     .fileWriteOutOfSpace] {
            let outcome = DocumentPickerFailurePolicy
                .outcome(for: CocoaError(code))
            XCTAssertEqual(outcome, .failed)
            XCTAssertTrue(
                DocumentPickerFailurePolicy
                    .shouldSurfaceError(for: outcome))
            XCTAssertTrue(
                DocumentPickerFailurePolicy
                    .clearsPendingRequest(for: outcome))
        }
    }

    func testNonCocoaErrorSurfaces() {
        let error = NSError(
            domain: "DocumentPicker", code: 42)
        XCTAssertEqual(
            DocumentPickerFailurePolicy
                .outcome(for: error), .failed)
    }

    // s1996: the same policy governs fileExporter
    // save panels — cancel silent, write failures
    // surface the host export-failed status.
    func testExportCancelSilentWriteFailureSurfaces() {
        let cancel = DocumentPickerFailurePolicy
            .outcome(for: CocoaError(.userCancelled))
        XCTAssertEqual(cancel, .cancelled)
        XCTAssertFalse(
            DocumentPickerFailurePolicy
                .shouldSurfaceError(for: cancel))
        for code in [CocoaError.Code.fileWriteOutOfSpace,
                     .fileWriteNoPermission,
                     .fileWriteVolumeReadOnly] {
            let outcome = DocumentPickerFailurePolicy
                .outcome(for: CocoaError(code))
            XCTAssertEqual(outcome, .failed)
            XCTAssertTrue(
                DocumentPickerFailurePolicy
                    .shouldSurfaceError(for: outcome))
        }
    }
}

// MARK: - Status dot shape (session 2038)

final class StatusDotShape2038Tests: XCTestCase {
    private typealias Policy =
        ScriptDialogWireframeChromePolicy

    func testChamferResolvesBeforeSharpFallback() {
        // Android 35434491: Cyberpunk/Stargate dot
        // matches badgeShape (cut corner), even
        // though the packs are sharp-cornered.
        XCTAssertEqual(
            Policy.statusDotShape(
                card: .chamfer, sharpCorners: true,
                cornerSmallPt: 2),
            .chamfer(cut: 4))
        XCTAssertEqual(
            Policy.statusDotShape(
                card: .chamfer, sharpCorners: true,
                cornerSmallPt: 6),
            .chamfer(cut: 6))
        XCTAssertEqual(
            Policy.statusDotShape(
                card: .chamfer, sharpCorners: false,
                cornerSmallPt: .nan),
            .chamfer(cut: 4))
    }

    func testSharpRectangleElseCircle() {
        XCTAssertEqual(
            Policy.statusDotShape(
                card: .box, sharpCorners: true,
                cornerSmallPt: 6),
            .rectangle)
        XCTAssertEqual(
            Policy.statusDotShape(
                card: .soft, sharpCorners: false,
                cornerSmallPt: 6),
            .circle)
    }

    func testRecordingPlanCarriesChamferDot() {
        func rgb(_ v: Double) -> LinkpointRGB {
            LinkpointRGB(red: v, green: v, blue: v)
        }
        let scheme = LinkpointScheme(
            primary: rgb(0.11), onPrimary: rgb(0.12),
            primaryContainer: rgb(0.13),
            onPrimaryContainer: rgb(0.14),
            inversePrimary: rgb(0.15),
            secondary: rgb(0.21), onSecondary: rgb(0.22),
            secondaryContainer: rgb(0.23),
            onSecondaryContainer: rgb(0.24),
            tertiary: rgb(0.31), onTertiary: rgb(0.32),
            tertiaryContainer: rgb(0.33),
            onTertiaryContainer: rgb(0.34),
            background: rgb(0.41), onBackground: rgb(0.42),
            surface: rgb(0.43), onSurface: rgb(0.44),
            surfaceVariant: rgb(0.45),
            onSurfaceVariant: rgb(0.46),
            surfaceTint: rgb(0.47),
            inverseSurface: rgb(0.48),
            inverseOnSurface: rgb(0.49),
            error: rgb(0.51), onError: rgb(0.52),
            errorContainer: rgb(0.53),
            onErrorContainer: rgb(0.54),
            outline: rgb(0.61), outlineVariant: rgb(0.62),
            scrim: rgb(0.63), surfaceBright: rgb(0.64),
            surfaceDim: rgb(0.65),
            surfaceContainerLowest: rgb(0.66),
            surfaceContainerLow: rgb(0.67),
            surfaceContainer: rgb(0.68),
            surfaceContainerHigh: rgb(0.69),
            surfaceContainerHighest: rgb(0.70))
        let plan = Policy.recordingPlan(
            isRecording: true,
            usesWireframeHudChrome: true,
            sharpCorners: true, scheme: scheme,
            card: .chamfer, cornerSmallPt: 6)
        XCTAssertEqual(plan.dotShape, .chamfer(cut: 6))
        XCTAssertFalse(plan.dotIsRectangle)
        // 8 pt dot: clip cut clamps to half the dot.
        XCTAssertEqual(plan.dotCutPt, 4)
        XCTAssertEqual(
            plan.containerFill,
            .opaque(scheme.tertiaryContainer))
        // Defaults preserve pre-35434491 behaviour.
        let legacy = Policy.recordingPlan(
            isRecording: true,
            usesWireframeHudChrome: true,
            sharpCorners: true, scheme: scheme)
        XCTAssertEqual(legacy.dotShape, .rectangle)
        XCTAssertTrue(legacy.dotIsRectangle)
        XCTAssertEqual(legacy.dotCutPt, 0)
    }
}
