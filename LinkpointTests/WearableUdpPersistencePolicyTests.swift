// Mirror cycle 566 — XCTest mirror of Android PR #537
// (merge b66738fd): acknowledged UDP wearable persistence,
// translated to the iOS policy. Not executed here: no Xcode
// on this VM — UNVERIFIED-ON-APPLE, Appetize owed (G-566-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WearableUdpPersistencePolicyTests: XCTestCase {
    private typealias Policy = WearableUdpPersistencePolicy
    private let nullId = WearableUdpPersistencePolicy.nullUUID
    private let agent = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555"
    )!
    private let itemA = UUID(
        uuidString: "AAAAAAAA-0000-0000-0000-000000000001"
    )!
    private let itemB = UUID(
        uuidString: "AAAAAAAA-0000-0000-0000-000000000002"
    )!
    private let assetA = UUID(
        uuidString: "BBBBBBBB-0000-0000-0000-000000000001"
    )!
    private let txA = UUID(
        uuidString: "CCCCCCCC-0000-0000-0000-000000000001"
    )!
    private let txB = UUID(
        uuidString: "CCCCCCCC-0000-0000-0000-000000000002"
    )!

    func testAllSixFlowsAndKinds() {
        XCTAssertEqual(WearableSaveFlow.allCases.count, 6)
        XCTAssertEqual(
            WearableSaveFlow.saveWearableAsCopy.kind, .copy
        )
        XCTAssertEqual(
            WearableSaveFlow.saveWornShapeAs.kind, .copy
        )
        XCTAssertEqual(
            WearableSaveFlow.uploadWearableAsset.kind,
            .uploadOnly
        )
        XCTAssertEqual(
            WearableSaveFlow.saveAndSyncShape.kind(saveAsNew: true),
            .copy
        )
        XCTAssertEqual(
            WearableSaveFlow.saveAndSyncShape.kind(
                saveAsNew: false
            ),
            .inPlace
        )
        XCTAssertFalse(
            WearableSaveFlow.uploadWearableAsset.requiresCofSync
        )
        XCTAssertTrue(
            WearableSaveFlow.saveWearableInPlace.requiresCofSync
        )
    }

    func testPipelineOrderPerKind() {
        XCTAssertEqual(
            Policy.steps(for: .copy).first, .createInventoryItem
        )
        XCTAssertFalse(
            Policy.steps(for: .inPlace)
                .contains(.createInventoryItem)
        )
        let upload = Policy.steps(for: .uploadOnly)
        XCTAssertFalse(upload.contains(.cofLinkSync))
        XCTAssertFalse(upload.contains(.wearAndBake))
        let copy = Policy.steps(for: .copy)
        XCTAssertLessThan(
            copy.firstIndex(of: .updateInventoryItem)!,
            copy.firstIndex(of: .awaitConfirmation)!
        )
        XCTAssertLessThan(
            copy.firstIndex(of: .cofLinkSync)!,
            copy.firstIndex(of: .wearAndBake)!
        )
    }

    func testWearablesNeverUseNewFileAgentInventory() {
        XCTAssertFalse(
            Policy.usesNewFileAgentInventory(isWearable: true)
        )
        XCTAssertTrue(
            Policy.usesNewFileAgentInventory(isWearable: false)
        )
    }

    func testCreateParametersExact() {
        let body = Policy.createParameters(
            isBodyPart: true, wearableTypeCode: 0,
            name: "  Shape  ", description: " desc "
        )
        XCTAssertEqual(body?.assetType, 13)
        XCTAssertEqual(body?.invType, 18)
        XCTAssertEqual(body?.wearableTypeCode, 0)
        XCTAssertEqual(body?.name, "Shape")
        let cloth = Policy.createParameters(
            isBodyPart: false, wearableTypeCode: 4,
            name: "Shirt", description: ""
        )
        XCTAssertEqual(cloth?.assetType, 5)
        XCTAssertEqual(cloth?.wearableTypeCode, 4)
    }

    func testCreateParametersRejectBlankAndNegative() {
        XCTAssertNil(Policy.createParameters(
            isBodyPart: true, wearableTypeCode: 0,
            name: "   ", description: ""
        ))
        XCTAssertNil(Policy.createParameters(
            isBodyPart: true, wearableTypeCode: -1,
            name: "Shape", description: ""
        ))
        let long = Policy.createParameters(
            isBodyPart: false, wearableTypeCode: 4,
            name: String(repeating: "a", count: 100),
            description: String(repeating: "b", count: 200)
        )
        XCTAssertEqual(long?.name.count, 63)
        XCTAssertEqual(long?.description.count, 127)
    }

    func testTimingScheduleAndValidation() {
        let timing = Policy.Timing.standard
        XCTAssertTrue(timing.isValid)
        XCTAssertEqual(timing.createTimeoutMs, 1_500)
        XCTAssertEqual(timing.updateTimeoutMs, 1_500)
        XCTAssertEqual(timing.fallbackDelayMs(attempt: 0), 450)
        XCTAssertEqual(timing.fallbackDelayMs(attempt: 1), 600)
        XCTAssertEqual(timing.fallbackDelayMs(attempt: 3), 600)
        XCTAssertNil(timing.fallbackDelayMs(attempt: 4))
        let bad = Policy.Timing(
            createTimeoutMs: 0, updateTimeoutMs: 1_500,
            fallbackPollAttempts: 4, fallbackPollDelayMs: 450
        )
        XCTAssertFalse(bad.isValid)
        XCTAssertNil(bad.fallbackDelayMs(attempt: 0))
    }

    func testRegisterNeverEvictsSilently() {
        let entry = Policy.PendingUpdate(
            callbackId: 7, transactionId: txA,
            itemId: itemA, expectedAssetId: assetA
        )
        XCTAssertEqual(Policy.register(entry, into: []),
                       .registered)
        let full = (0 ..< Policy.pendingCapacity).map { i in
            Policy.PendingUpdate(
                callbackId: Int64(i + 100),
                transactionId: UUID(),
                itemId: itemA, expectedAssetId: assetA
            )
        }
        XCTAssertEqual(Policy.register(entry, into: full),
                       .capacityExceeded)
        XCTAssertEqual(Policy.register(entry, into: [entry]),
                       .duplicateCallback)
        let sameTx = Policy.PendingUpdate(
            callbackId: 8, transactionId: txA,
            itemId: itemB, expectedAssetId: assetA
        )
        XCTAssertEqual(Policy.register(sameTx, into: [entry]),
                       .duplicateTransaction)
        let invalid = Policy.PendingUpdate(
            callbackId: 0, transactionId: txB,
            itemId: itemA, expectedAssetId: assetA
        )
        XCTAssertEqual(Policy.register(invalid, into: []),
                       .invalidIdentity)
    }

    func testMatchUpdateSignals() {
        let entry = Policy.PendingUpdate(
            callbackId: 7, transactionId: txA,
            itemId: itemA, expectedAssetId: assetA
        )
        let byCallback = Policy.DeliveredItem(
            itemId: itemA, assetId: assetA,
            callbackId: 7, transactionId: nullId
        )
        XCTAssertEqual(
            Policy.matchUpdate(byCallback, pending: [entry]),
            .matched(entry)
        )
        let byItemAsset = Policy.DeliveredItem(
            itemId: itemA, assetId: assetA,
            callbackId: 0, transactionId: nullId
        )
        XCTAssertEqual(
            Policy.matchUpdate(byItemAsset, pending: [entry]),
            .matched(entry)
        )
        let stranger = Policy.DeliveredItem(
            itemId: itemB, assetId: assetA,
            callbackId: 99, transactionId: txB
        )
        XCTAssertEqual(
            Policy.matchUpdate(stranger, pending: [entry]),
            .noMatch
        )
        let nullItem = Policy.DeliveredItem(
            itemId: nullId, assetId: assetA,
            callbackId: 7, transactionId: txA
        )
        XCTAssertEqual(
            Policy.matchUpdate(nullItem, pending: [entry]),
            .nullItem
        )
    }

    func testMatchUpdateAmbiguousSignalsResolveNeither() {
        let first = Policy.PendingUpdate(
            callbackId: 7, transactionId: txA,
            itemId: itemA, expectedAssetId: assetA
        )
        let second = Policy.PendingUpdate(
            callbackId: 8, transactionId: txB,
            itemId: itemB, expectedAssetId: assetA
        )
        let crossed = Policy.DeliveredItem(
            itemId: itemB, assetId: assetA,
            callbackId: 7, transactionId: txB
        )
        XCTAssertEqual(
            Policy.matchUpdate(
                crossed, pending: [first, second]
            ),
            .ambiguous
        )
    }

    func testMatchCreation() {
        let delivered = Policy.DeliveredItem(
            itemId: itemA, assetId: assetA,
            callbackId: 7, transactionId: nullId
        )
        XCTAssertTrue(Policy.matchCreation(
            delivered, callbackId: 7, transactionId: txA,
            syntheticItemId: nullId
        ))
        XCTAssertFalse(Policy.matchCreation(
            delivered, callbackId: 8, transactionId: txA,
            syntheticItemId: nullId
        ))
        XCTAssertFalse(Policy.matchCreation(
            delivered, callbackId: 7, transactionId: txA,
            syntheticItemId: itemB
        ))
    }

    func testFallbackCandidateAmbiguity() {
        let before: Set<UUID> = [itemA]
        let one = [Policy.FolderItem(itemId: itemA, assetType: 13),
                   Policy.FolderItem(itemId: itemB, assetType: 13)]
        XCTAssertEqual(
            Policy.fallbackCandidate(
                folderItems: one, beforeIds: before,
                assetType: 13
            ),
            .accepted(itemB)
        )
        XCTAssertEqual(
            Policy.fallbackCandidate(
                folderItems: one, beforeIds: before,
                assetType: 5
            ),
            .keepPolling
        )
        let two = one + [Policy.FolderItem(
            itemId: agent, assetType: 13
        )]
        if case .ambiguous(let ids) = Policy.fallbackCandidate(
            folderItems: two, beforeIds: before, assetType: 13
        ) {
            XCTAssertEqual(Set(ids), [itemB, agent])
        } else {
            XCTFail("expected ambiguous")
        }
    }

    func testCreateOutcomeNeverFabricates() {
        XCTAssertEqual(Policy.createOutcome(deliveredItemId: itemA),
                       .created(itemA))
        XCTAssertEqual(Policy.createOutcome(deliveredItemId: nullId),
                       .retryableFailure)
        XCTAssertEqual(Policy.createOutcome(deliveredItemId: nil),
                       .retryableFailure)
    }

    func testCopyPermissionsReset() {
        let perms = Policy.copyPermissions(
            agentId: agent, nextOwnerMask: 0x1_FFFF_FFFF
        )
        XCTAssertEqual(perms?.baseMaskAll, true)
        XCTAssertEqual(perms?.ownerMaskAll, true)
        XCTAssertEqual(perms?.groupMask, 0)
        XCTAssertEqual(perms?.everyoneMask, 0)
        XCTAssertEqual(perms?.nextOwnerMask, 0xFFFF_FFFF)
        XCTAssertEqual(perms?.creatorId, agent)
        XCTAssertEqual(perms?.lastOwnerId, nullId)
        XCTAssertEqual(perms?.saleInfoReset, true)
        XCTAssertNil(Policy.copyPermissions(
            agentId: nullId, nextOwnerMask: 0
        ))
    }

    func testTargetFolderPrecedence() {
        XCTAssertEqual(
            Policy.targetFolder(
                explicit: itemA, defaultFolder: itemB,
                root: agent
            ),
            itemA
        )
        XCTAssertEqual(
            Policy.targetFolder(
                explicit: nullId, defaultFolder: itemB,
                root: agent
            ),
            itemB
        )
        XCTAssertEqual(
            Policy.targetFolder(
                explicit: nil, defaultFolder: nil, root: agent
            ),
            agent
        )
        XCTAssertNil(Policy.targetFolder(
            explicit: nil, defaultFolder: nullId, root: nil
        ))
    }

    func testExistingAssetPlan() {
        XCTAssertEqual(
            Policy.existingAssetPlan(
                liveWornAssetId: nil, itemAssetId: nullId,
                fetchSucceeded: false, parseSucceeded: false
            ),
            .buildFresh
        )
        XCTAssertEqual(
            Policy.existingAssetPlan(
                liveWornAssetId: assetA, itemAssetId: itemA,
                fetchSucceeded: true, parseSucceeded: true
            ),
            .fetch(assetA)
        )
        XCTAssertEqual(
            Policy.existingAssetPlan(
                liveWornAssetId: assetA, itemAssetId: nil,
                fetchSucceeded: false, parseSucceeded: true
            ),
            .abortRetryable
        )
        XCTAssertEqual(
            Policy.existingAssetPlan(
                liveWornAssetId: nullId, itemAssetId: assetA,
                fetchSucceeded: true, parseSucceeded: false
            ),
            .abortRetryable
        )
    }

    func testCacheKeys() {
        XCTAssertTrue(Policy.cacheKey(
            isBodyPart: true, assetId: assetA
        )
        .hasPrefix("wearable_bodypart_"))
        XCTAssertTrue(Policy.cacheKey(
            isBodyPart: false, assetId: assetA
        )
        .hasPrefix("wearable_clothing_"))
        XCTAssertNotNil(Policy.legacyShapeCacheKey(
            isShape: true, assetId: assetA
        ))
        XCTAssertNil(Policy.legacyShapeCacheKey(
            isShape: false, assetId: assetA
        ))
    }

    func testCofSyncGate() {
        XCTAssertEqual(Policy.cofSyncOutcome(syncSucceeded: true),
                       .proceedToWear)
        XCTAssertEqual(Policy.cofSyncOutcome(syncSucceeded: false),
                       .abortUnmutated)
    }

    func testIosLifecycleParameters() {
        XCTAssertEqual(
            Policy.lifecycleAction(.sheetDismissed), .keepWaiting
        )
        XCTAssertEqual(
            Policy.lifecycleAction(.sceneBackgrounded),
            .keepWaiting
        )
        XCTAssertEqual(
            Policy.lifecycleAction(.sceneForegrounded),
            .reconcileOnForeground
        )
        XCTAssertEqual(
            Policy.lifecycleAction(.logout), .cancelAndClearAll
        )
        XCTAssertEqual(Policy.minimumTouchTargetPt, 44)
        XCTAssertFalse(Policy.failureAnnouncementIsAssertive)
        XCTAssertTrue(Policy.failureOffersRetry)
    }
}
