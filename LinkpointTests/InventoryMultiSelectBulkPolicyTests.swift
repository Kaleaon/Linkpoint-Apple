// XCTest goldens for InventoryMultiSelectBulkPolicy.swift
// (mirror cycle 547, Android PR #356 inventory
// multi-select mode + bulk actions).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica. Appetize owed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryMultiSelectBulkPolicyTests: XCTestCase {
    private typealias P = InventoryMultiSelectBulkPolicy

    private func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(
            format: "00000000-0000-4000-8000-%012d", n
        ))!
    }

    /// root(1) > Objects(2, user) > Sub(3); Trash(4, type
    /// 14); Lost & Found(5, type 16); Clothing folder(6,
    /// type 5, protected). Items in Objects: shirt(11,
    /// clothing), mesh(12), notecard(13); trashed item(14)
    /// in Trash.
    private func snapshot() -> InventorySnapshot {
        let folders: [InventoryFolderInfo] = [
            InventoryFolderInfo(id: uuid(1), parentId: nil,
                                name: "My Inventory",
                                typeDefault: -1, version: 1),
            InventoryFolderInfo(id: uuid(2), parentId: uuid(1),
                                name: "Objects",
                                typeDefault: -1, version: 1),
            InventoryFolderInfo(id: uuid(3), parentId: uuid(2),
                                name: "Sub",
                                typeDefault: -1, version: 1),
            InventoryFolderInfo(id: uuid(4), parentId: uuid(1),
                                name: "Trash",
                                typeDefault: 14, version: 1),
            InventoryFolderInfo(id: uuid(5), parentId: uuid(1),
                                name: "Lost And Found",
                                typeDefault: 16, version: 1),
            InventoryFolderInfo(id: uuid(6), parentId: uuid(1),
                                name: "Clothing",
                                typeDefault: 5, version: 1),
        ]
        func item(_ n: Int, _ parent: Int, _ type: Int) -> InventoryItemInfo {
            InventoryItemInfo(id: uuid(n), parentId: uuid(parent),
                              name: "item\(n)", assetType: type,
                              description: "", assetId: nil)
        }
        return InventorySnapshot(
            rootId: uuid(1),
            folders: Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) }),
            items: [
                uuid(2): [item(11, 2, 5), item(12, 2, 49), item(13, 2, 7)],
                uuid(4): [item(14, 4, 5)],
            ],
            loaded: [uuid(1), uuid(2)]
        )
    }

    func testExactConstantsAndStrings() {
        XCTAssertEqual(P.folderTypeTrash, 14)
        XCTAssertEqual(P.folderTypeLostAndFound, 16)
        XCTAssertEqual(P.udpBulkThrottleMs, 50)
        XCTAssertEqual(P.touchTargetPt, 48)
        XCTAssertEqual(P.multiSelectToggleIdentifier,
                       "inventory_multi_select_toggle")
        XCTAssertEqual(P.protectedHintText,
                       "System folders cannot be moved or deleted.")
        XCTAssertEqual(InventoryBulkAction.allCases.map(\.label),
                       ["Move", "Delete", "Wear / Add", "Detach", "Share"])
        XCTAssertEqual(InventoryBulkAction.deleteToTrash.progressVerb,
                       "Moving to Trash")
        XCTAssertEqual(InventoryBulkAction.wearOrAdd.pastTense, "Wore/added")
        XCTAssertTrue(InventoryBulkAction.deleteToTrash
            .requiresDestructiveConfirmation)
        XCTAssertTrue(InventoryBulkAction.move.requiresPicker)
        XCTAssertTrue(InventoryBulkAction.share.requiresPicker)
        XCTAssertFalse(InventoryBulkAction.detach.requiresPicker)
    }

    func testSelectionStateTransitions() {
        let a = uuid(11), b = uuid(12), c = uuid(13)
        var state = InventoryMultiSelectState()
        // Toggle outside the mode is a no-op (explicit entry).
        state = state.toggled(a)
        XCTAssertFalse(state.isMultiSelectMode)
        XCTAssertEqual(state.selectedCount, 0)
        // Long-press entry seeds the pressed row.
        state = state.entered(initialId: a)
        XCTAssertTrue(state.isMultiSelectMode)
        XCTAssertEqual(state.selectedIds, [a])
        state = state.toggled(b).toggled(a)
        XCTAssertEqual(state.selectedIds, [b])
        // Select All unions visible, keeps hidden, ordered.
        state = state.selectedAll(visibleIds: [a, b, c])
        XCTAssertEqual(state.selectedIds, [b, a, c])
        XCTAssertEqual(state.visibleSelectedCount(visibleIds: [a, c]), 2)
        // Clear keeps the mode; retain-valid prunes.
        state = state.cleared()
        XCTAssertTrue(state.isMultiSelectMode)
        XCTAssertFalse(state.hasSelection)
        state = state.selectedAll(visibleIds: [a, b])
            .retainingValid([b])
        XCTAssertEqual(state.selectedIds, [b])
        XCTAssertTrue(state.isMultiSelectMode)
        // Exit clears everything.
        state = state.exited()
        XCTAssertFalse(state.isMultiSelectMode)
        XCTAssertEqual(state.selectedCount, 0)
    }

    func testProtectedForBulkGuards() {
        let snap = snapshot()
        XCTAssertTrue(P.isProtectedForBulk(
            snapshot: snap, folder: snap.folders[uuid(1)]!
        ))
        XCTAssertTrue(P.isProtectedForBulk(
            snapshot: snap, folder: snap.folders[uuid(4)]!
        ))
        XCTAssertTrue(P.isProtectedForBulk(
            snapshot: snap, folder: snap.folders[uuid(5)]!
        ))
        XCTAssertTrue(P.isProtectedForBulk(
            snapshot: snap, folder: snap.folders[uuid(6)]!
        ))
        XCTAssertFalse(P.isProtectedForBulk(
            snapshot: snap, folder: snap.folders[uuid(2)]!
        ))
    }

    func testBulkCapabilitiesIntersection() {
        let snap = snapshot()
        let shirt = P.facts(
            snapshot: snap,
            target: .item(snap.items[uuid(2)]![0]),
            wornWearableIds: [uuid(11)],
            transferableItemIds: [uuid(11)],
            noCopyItemIds: [uuid(11)]
        )
        let mesh = P.facts(
            snapshot: snap,
            target: .item(snap.items[uuid(2)]![1]),
            attachedIds: [uuid(12)],
            transferableItemIds: [uuid(12)]
        )
        var caps = P.bulkCapabilities(facts: [shirt, mesh])
        XCTAssertEqual(caps.selectedCount, 2)
        XCTAssertTrue(caps.canMove)
        XCTAssertTrue(caps.canMoveToTrash)
        XCTAssertTrue(caps.canWearOrAdd)
        XCTAssertTrue(caps.canDetach)
        XCTAssertTrue(caps.canShare)
        XCTAssertTrue(caps.requiresNoCopyTransferConfirm)
        XCTAssertFalse(caps.hasProtectedSelection)
        // A notecard kills wear/detach/share, keeps move/trash.
        let note = P.facts(
            snapshot: snap, target: .item(snap.items[uuid(2)]![2])
        )
        caps = P.bulkCapabilities(facts: [shirt, note])
        XCTAssertTrue(caps.canMove)
        XCTAssertTrue(caps.canMoveToTrash)
        XCTAssertFalse(caps.canWearOrAdd)
        XCTAssertFalse(caps.canDetach)
        XCTAssertFalse(caps.canShare)
        XCTAssertFalse(caps.requiresNoCopyTransferConfirm)
        // Mandatory body part cannot detach; trashed item
        // cannot wear or trash again.
        let mandatory = P.facts(
            snapshot: snap,
            target: .item(snap.items[uuid(2)]![0]),
            wornWearableIds: [uuid(11)],
            mandatoryBodyPartIds: [uuid(11)]
        )
        XCTAssertFalse(mandatory.canDetach)
        let trashed = P.facts(
            snapshot: snap, target: .item(snap.items[uuid(4)]![0]),
            transferableItemIds: [uuid(14)]
        )
        XCTAssertFalse(trashed.canWearOrAdd)
        XCTAssertFalse(trashed.canMoveToTrash)
        XCTAssertFalse(trashed.canShare)
        // Protected folder poisons move/trash/share only.
        let trash = P.facts(
            snapshot: snap, target: .folder(snap.folders[uuid(4)]!)
        )
        caps = P.bulkCapabilities(facts: [shirt, trash])
        XCTAssertTrue(caps.hasProtectedSelection)
        XCTAssertFalse(caps.canMove)
        XCTAssertFalse(caps.canMoveToTrash)
        XCTAssertFalse(caps.canShare)
        XCTAssertFalse(caps.canWearOrAdd)
        // Empty selection allows nothing.
        caps = P.bulkCapabilities(facts: [])
        XCTAssertEqual(caps.selectedCount, 0)
        XCTAssertFalse(caps.hasAnyAction)
    }

    func testEligibleBulkMoveTargetsExcludeTrashAndSelectedSubtrees() {
        let snap = snapshot()
        let targets: [InventoryTarget] = [
            .folder(snap.folders[uuid(2)]!),
        ]
        let eligible = P.eligibleBulkMoveTargets(
            snapshot: snap, targets: targets
        ).map(\.id)
        XCTAssertFalse(eligible.contains(uuid(2)))
        XCTAssertFalse(eligible.contains(uuid(3)))
        XCTAssertFalse(eligible.contains(uuid(4)))
        XCTAssertTrue(eligible.contains(uuid(1)))
        XCTAssertTrue(P.isValidBulkMoveDestination(
            snapshot: snap, targets: targets, destinationId: uuid(1)
        ))
        XCTAssertFalse(P.isValidBulkMoveDestination(
            snapshot: snap, targets: targets, destinationId: uuid(3)
        ))
        XCTAssertFalse(P.isValidBulkMoveDestination(
            snapshot: snap, targets: targets, destinationId: uuid(4)
        ))
    }

    func testExecutionPlanOrderDedupeThrottleAndProtectedBlock() {
        let snap = snapshot()
        let itemFact = P.facts(
            snapshot: snap, target: .item(snap.items[uuid(2)]![0])
        )
        let folderFact = P.facts(
            snapshot: snap, target: .folder(snap.folders[uuid(2)]!)
        )
        let protectedFact = P.facts(
            snapshot: snap, target: .folder(snap.folders[uuid(5)]!)
        )
        // Folders first, duplicate id once, UDP throttle
        // between steps only.
        let plan = P.executionPlan(
            action: .deleteToTrash,
            facts: [itemFact, folderFact, itemFact, protectedFact],
            transport: .udpFallback
        )
        XCTAssertEqual(plan.steps.map(\.id), [uuid(2), uuid(5), uuid(11)])
        XCTAssertEqual(plan.steps.map(\.delayBeforeMs), [0, 50, 50])
        XCTAssertEqual(plan.steps.map(\.blockedProtected),
                       [false, true, false])
        XCTAssertEqual(plan.progressText(done: 2),
                       "Moving to Trash (2/3)…")
        // AIS move: no pacing. Wear always paces.
        let ais = P.executionPlan(
            action: .move, facts: [folderFact, itemFact],
            transport: .ais
        )
        XCTAssertEqual(ais.steps.map(\.delayBeforeMs), [0, 0])
        let wear = P.executionPlan(
            action: .wearOrAdd, facts: [itemFact, itemFact],
            transport: .ais
        )
        XCTAssertEqual(wear.total, 1)
        // Fold: protected fails without dispatch, other
        // failures do not abort the rest.
        let result = P.foldOutcomes(plan: plan) { step in
            step.id == uuid(11) ? "grid said no" : nil
        }
        XCTAssertEqual(result.succeeded, 1)
        XCTAssertEqual(result.failed, 2)
        XCTAssertEqual(result.failedIds, [uuid(5), uuid(11)])
        XCTAssertEqual(result.summary(action: .deleteToTrash),
                       "Moved to Trash 1 item (2 failed).")
    }

    func testSummaryShapesAndAfterResultSelection() {
        XCTAssertEqual(
            InventoryBulkResult(succeeded: 3).summary(action: .move),
            "Moved 3 items."
        )
        XCTAssertEqual(
            InventoryBulkResult(succeeded: 1).summary(action: .share),
            "Shared 1 item."
        )
        XCTAssertEqual(
            InventoryBulkResult(failed: 2).summary(action: .detach),
            "Failed for 2 items."
        )
        XCTAssertEqual(
            InventoryBulkResult().summary(action: .move),
            "No items were changed."
        )
        let state = InventoryMultiSelectState()
            .entered().selectedAll(visibleIds: [uuid(11), uuid(12)])
        let partial = state.afterBulkResult(InventoryBulkResult(
            succeeded: 1, failed: 1, failedIds: [uuid(12)]
        ))
        XCTAssertTrue(partial.isMultiSelectMode)
        XCTAssertEqual(partial.selectedIds, [uuid(12)])
        let done = state.afterBulkResult(
            InventoryBulkResult(succeeded: 2)
        )
        XCTAssertFalse(done.isMultiSelectMode)
        XCTAssertEqual(done.selectedCount, 0)
    }

    func testResolveAndBulkSelectionBridge() {
        let snap = snapshot()
        let targets = P.resolveSelectedTargets(
            snapshot: snap,
            selectedIds: [uuid(11), uuid(99), uuid(2), uuid(11)]
        )
        XCTAssertEqual(targets.map(\.id), [uuid(11), uuid(2)])
        // Protected folders never enter execution targets.
        let state = InventoryMultiSelectState().entered()
            .selectedAll(visibleIds: [uuid(4), uuid(2), uuid(11)])
        let execution = state.bulkSelection(in: snap)
            .resolvedTargets(in: snap)
        XCTAssertEqual(execution.map(\.id), [uuid(2)])
    }

    func testUiPlanDecisions() {
        let off = InventoryMultiSelectState()
        let on = off.entered(initialId: uuid(11))
        XCTAssertEqual(P.rowTapDecision(state: off), .inspect)
        XCTAssertEqual(P.rowTapDecision(state: on), .toggleSelection)
        XCTAssertEqual(P.backDecision(state: off), .navigateBack)
        XCTAssertEqual(P.backDecision(state: on), .exitMultiSelect)
        let snap = snapshot()
        let fact = P.facts(
            snapshot: snap, target: .item(snap.items[uuid(2)]![0]),
            transferableItemIds: [uuid(11)]
        )
        let caps = P.bulkCapabilities(facts: [fact])
        let bar = P.bulkBarPlan(
            state: on, capabilities: caps,
            visibleIds: [uuid(11), uuid(12)], isRunning: false
        )
        XCTAssertTrue(bar.isVisible)
        XCTAssertEqual(bar.countText, "1 selected")
        XCTAssertEqual(bar.enabledActions,
                       [.move, .deleteToTrash, .wearOrAdd, .share])
        XCTAssertTrue(bar.selectAllEnabled)
        XCTAssertTrue(bar.clearEnabled)
        XCTAssertEqual(bar.touchTargetPt, 48)
        XCTAssertTrue(bar.respectsSafeArea)
        let running = P.bulkBarPlan(
            state: on, capabilities: caps,
            visibleIds: [uuid(11)], isRunning: true
        )
        XCTAssertEqual(running.enabledActions, [])
        XCTAssertFalse(running.clearEnabled)
        XCTAssertEqual(
            P.rowAccessibilityLabel(name: "Shirt", isSelected: true,
                                    inMultiSelectMode: true),
            "Shirt, selected"
        )
        XCTAssertEqual(
            P.rowAccessibilityLabel(name: "Shirt", isSelected: false,
                                    inMultiSelectMode: false),
            "Shirt"
        )
    }

    func testDeriveBulkTargetFactsWornMandatoryAttachedTransferableAndNoCopy() {
        let rootId = uuid(1)
        let objectsId = uuid(2)
        let cofId = uuid(7)
        let trashId = uuid(4)

        let wornShirt = InventoryItemInfo(
            id: uuid(21), parentId: objectsId, name: "Blue Shirt",
            assetType: 5, description: "", assetId: uuid(121),
            invType: 18, flags: 4,
            ownerMask: InventoryPermissions.permTransfer | InventoryPermissions.permCopy
        )
        let mandatoryShape = InventoryItemInfo(
            id: uuid(22), parentId: objectsId, name: "My Shape",
            assetType: 13, description: "", assetId: uuid(122),
            invType: 18, flags: 0,
            ownerMask: InventoryPermissions.permCopy
        )
        let attachedMesh = InventoryItemInfo(
            id: uuid(23), parentId: objectsId, name: "HUD Ring",
            assetType: 49, description: "", assetId: uuid(123),
            ownerMask: InventoryPermissions.permTransfer
        )
        let unattachedObject = InventoryItemInfo(
            id: uuid(24), parentId: objectsId, name: "Crate",
            assetType: 6, description: "", assetId: uuid(124),
            ownerMask: InventoryPermissions.permCopy
        )
        let linkItem = InventoryItemInfo(
            id: uuid(25), parentId: objectsId, name: "Shirt Link",
            assetType: 24, description: "", assetId: wornShirt.id,
            ownerMask: InventoryPermissions.permAll
        )
        let cofAttachmentLink = InventoryItemInfo(
            id: uuid(26), parentId: cofId, name: "HUD Ring Link",
            assetType: 24, description: "", assetId: attachedMesh.id
        )

        let folders: [InventoryFolderInfo] = [
            InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
            InventoryFolderInfo(id: objectsId, parentId: rootId, name: "Objects", typeDefault: -1, version: 1),
            InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
        ]
        let snap = InventorySnapshot(
            rootId: rootId,
            folders: Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) }),
            items: [
                objectsId: [wornShirt, mandatoryShape, attachedMesh, unattachedObject, linkItem],
                cofId: [cofAttachmentLink],
            ],
            loaded: [rootId, objectsId, cofId]
        )
        let worn: [WearableResolutionPolicy.Worn] = [
            WearableResolutionPolicy.Worn(slot: .shirt, itemId: wornShirt.id, assetId: uuid(121), name: "Blue Shirt"),
            WearableResolutionPolicy.Worn(slot: .shape, itemId: mandatoryShape.id, assetId: uuid(122), name: "My Shape"),
        ]

        let targets: [InventoryTarget] = [
            .item(wornShirt),
            .item(mandatoryShape),
            .item(attachedMesh),
            .item(unattachedObject),
            .item(linkItem),
        ]
        let facts = CommerceInventoryStore.deriveBulkTargetFacts(
            snapshot: snap,
            targets: targets,
            worn: worn
        )
        let byId = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })

        // Worn shirt: wearable, detachable, transferable, copyable (no confirm).
        XCTAssertEqual(byId[wornShirt.id]?.canWearOrAdd, true)
        XCTAssertEqual(byId[wornShirt.id]?.canDetach, true)
        XCTAssertEqual(byId[wornShirt.id]?.canShare, true)
        XCTAssertEqual(byId[wornShirt.id]?.requiresNoCopyTransferConfirm, false)

        // Mandatory shape: worn, but mandatory body part cannot detach and is no-transfer.
        XCTAssertEqual(byId[mandatoryShape.id]?.canWearOrAdd, true)
        XCTAssertEqual(byId[mandatoryShape.id]?.canDetach, false)
        XCTAssertEqual(byId[mandatoryShape.id]?.canShare, false)
        XCTAssertEqual(byId[mandatoryShape.id]?.requiresNoCopyTransferConfirm, false)

        // Attached mesh (linked in COF) with transfer-only mask: detachable + no-copy confirm.
        XCTAssertEqual(byId[attachedMesh.id]?.canWearOrAdd, true)
        XCTAssertEqual(byId[attachedMesh.id]?.canDetach, true)
        XCTAssertEqual(byId[attachedMesh.id]?.canShare, true)
        XCTAssertEqual(byId[attachedMesh.id]?.requiresNoCopyTransferConfirm, true)

        // Unattached copy-only object: wearable/attachable, not detachable, not shareable.
        XCTAssertEqual(byId[unattachedObject.id]?.canWearOrAdd, true)
        XCTAssertEqual(byId[unattachedObject.id]?.canDetach, false)
        XCTAssertEqual(byId[unattachedObject.id]?.canShare, false)

        // Inventory link: never shareable even with full permission mask.
        XCTAssertEqual(byId[linkItem.id]?.canShare, false)
        XCTAssertEqual(byId[linkItem.id]?.requiresNoCopyTransferConfirm, false)
    }

    @MainActor
    func testTransportSelectionFromInventoryApiV3CapUrl() {
        let store = CommerceInventoryStore()
        XCTAssertEqual(store.bulkInventoryTransport, .udpFallback)

        store.applyCapabilities(["InventoryAPIv3": ""])
        XCTAssertEqual(store.bulkInventoryTransport, .udpFallback)

        store.applyCapabilities(["InventoryAPIv3": "   "])
        XCTAssertEqual(store.bulkInventoryTransport, .udpFallback)

        store.applyCapabilities(["InventoryAPIv3": "https://sim.example.com/cap/ais3"])
        XCTAssertEqual(store.bulkInventoryTransport, .ais)
    }

    @MainActor
    func testSupportsInventoryShareAndDispatchHook() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.supportsInventoryShare)

        let item = InventoryItemInfo(
            id: uuid(31), parentId: uuid(2), name: "Gift",
            assetType: 6, description: "", assetId: nil
        )
        var capturedError: Error?
        store.shareInventoryTarget(.item(item), recipientId: uuid(99)) { err in
            capturedError = err
        }
        XCTAssertNotNil(capturedError)

        var dispatched: (InventoryTarget, UUID)?
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: uuid(50))
        store.onShareInventoryTarget = { target, recipientId, completion in
            dispatched = (target, recipientId)
            completion(nil)
        }
        XCTAssertTrue(store.supportsInventoryShare)

        var shareError: Error?
        store.shareInventoryTarget(.item(item), recipientId: uuid(99)) { err in
            shareError = err
        }
        XCTAssertNil(shareError)
        XCTAssertEqual(dispatched?.0.id, item.id)
        XCTAssertEqual(dispatched?.1, uuid(99))
    }

    func testPartialFailureStateRetentionAndAncestorDeduplication() {
        let snap = snapshot()
        // Selecting parent folder (2) and its child item (11) plus sibling item (14)
        // deduplicates item (11) under folder (2).
        let state = InventoryMultiSelectState()
            .entered(initialId: uuid(2))
            .toggled(uuid(11))
            .toggled(uuid(14))
        let deduped = state.bulkSelection(in: snap).resolvedTargets(in: snap)
        XCTAssertEqual(deduped.map(\.id), [uuid(2), uuid(14)])

        let facts = deduped.map { P.facts(snapshot: snap, target: $0) }
        let plan = P.executionPlan(action: .move, facts: facts, transport: .udpFallback)
        XCTAssertEqual(plan.steps.map(\.id), [uuid(2), uuid(14)])
        XCTAssertEqual(plan.steps.map(\.delayBeforeMs), [0, P.udpBulkThrottleMs])

        let partialResult = P.foldOutcomes(plan: plan) { step in
            step.id == uuid(14) ? "move rejected" : nil
        }
        XCTAssertEqual(partialResult.succeeded, 1)
        XCTAssertEqual(partialResult.failed, 1)
        XCTAssertEqual(partialResult.failedIds, [uuid(14)])
        XCTAssertEqual(partialResult.summary(action: .move), "Moved 1 item (1 failed).")

        let retained = state.afterBulkResult(partialResult)
        XCTAssertTrue(retained.isMultiSelectMode)
        XCTAssertEqual(retained.selectedIds, [uuid(14)])

        let completed = retained.afterBulkResult(InventoryBulkResult(succeeded: 1))
        XCTAssertFalse(completed.isMultiSelectMode)
        XCTAssertEqual(completed.selectedCount, 0)
    }

    func testRetainingValidInSnapshotMatchesSetOverloadAndSkipsWhenEmpty() {
        let snap = snapshot()
        let missingId = uuid(999)

        // Empty selection returns unchanged without allocating a valid-ID set.
        let idle = InventoryMultiSelectState()
        XCTAssertEqual(idle.retainingValid(in: snap), idle)
        let activeEmpty = InventoryMultiSelectState().entered()
        XCTAssertEqual(activeEmpty.retainingValid(in: snap), activeEmpty)

        // Active selection prunes deleted folder/item IDs identically to retainingValid(_:).
        let mixed = InventoryMultiSelectState()
            .entered(initialId: uuid(2))
            .toggled(uuid(11))
            .toggled(missingId)
        var validIds = Set(snap.folders.keys)
        for list in snap.items.values {
            for item in list { validIds.insert(item.id) }
        }
        XCTAssertEqual(mixed.retainingValid(in: snap), mixed.retainingValid(validIds))
        XCTAssertEqual(mixed.retainingValid(in: snap).selectedIds, [uuid(2), uuid(11)])
        XCTAssertTrue(mixed.retainingValid(in: snap).isMultiSelectMode)
    }
}
