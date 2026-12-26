// Unit tests for WearablesController, WearablesCofCoordinator,
// InventorySnapshot outfit/wearable extensions, AppContentDispatcher
// .outfits routing, and InventoryWearableActionSpec.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class WearablesControllerTests: XCTestCase {
    // MARK: - Mock Transport

    @MainActor
    private final class MockWearablesTransport: WearablesTransport {
        var isConnected: Bool = true
        var hasCircuit: Bool = true
        var supportsLiveWearablePackets: Bool = true
        var currentInventorySnapshot: InventorySnapshot = InventorySnapshot()

        var allowAddGlobal: Bool = true
        var allowRemoveGlobal: Bool = true
        var blockedAddLayers: Set<String> = []
        var blockedRemoveLayers: Set<String> = []
        var blockedDetachIds: Set<UUID> = []

        var wearablesRequestCount = 0
        var wearablesUpdates: [(serial: Int64, wearables: [WearableResolutionPolicy.Worn])] = []
        var isNowWearingCalls: [[WearableResolutionPolicy.Worn]] = []
        var appearanceSyncCount = 0
        var rezzedAttachments: [(itemId: UUID, name: String, attachPoint: Int)] = []
        var detachedObjectIds: [UUID] = []

        var fetchedFolderIds: [UUID] = []
        var createdFolders: [(parentId: UUID, name: String, returnedId: UUID)] = []
        var createdLinks: [(folderId: UUID, targetId: UUID, assetType: Int, invType: Int, name: String, description: String)] = []
        var singleCreateLinkCallCount = 0
        var batchCreateLinkCalls: [(folderId: UUID, requests: [AisLinkRequest])] = []
        var deletedItemIds: [UUID] = []
        var operationLog: [String] = []
        var fetchFolderError: Error?
        var onFetchFolderStarted: (() -> Void)?
        var createLinksError: Error?
        var cofDeleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential
        var fetchFolderDelayNs: UInt64 = 0
        var createFolderDelayNs: UInt64 = 0
        var createLinksDelayNs: UInt64 = 0
        var deleteDelayNs: UInt64 = 0
        var activeFetchCount = 0
        var maxConcurrentFetches = 0
        var activeDeleteCount = 0
        var maxConcurrentDeletes = 0

        func canAddOutfit(layer: String?) -> Bool {
            guard allowAddGlobal else { return false }
            if let layer, blockedAddLayers.contains(layer) { return false }
            return true
        }

        func canRemoveOutfit(layer: String?) -> Bool {
            guard allowRemoveGlobal else { return false }
            if let layer, blockedRemoveLayers.contains(layer) { return false }
            return true
        }

        func canDetach(itemId: UUID) -> Bool {
            !blockedDetachIds.contains(itemId)
        }

        func sendAgentWearablesRequest() async -> Bool {
            wearablesRequestCount += 1
            return true
        }

        func sendAgentWearablesUpdate(
            serial: Int64,
            wearables: [WearableResolutionPolicy.Worn]
        ) async -> Bool {
            wearablesUpdates.append((serial: serial, wearables: wearables))
            return true
        }

        func sendAgentIsNowWearing(
            wearables: [WearableResolutionPolicy.Worn]
        ) async -> Bool {
            isNowWearingCalls.append(wearables)
            return true
        }

        func sendAgentSetAppearance() async -> Bool {
            appearanceSyncCount += 1
            return true
        }

        func rezSingleAttachmentFromInv(
            itemId: UUID,
            name: String,
            description: String,
            attachPoint: Int
        ) async -> Bool {
            _ = description
            rezzedAttachments.append((itemId: itemId, name: name, attachPoint: attachPoint))
            return true
        }

        func detachObject(itemId: UUID) async -> Bool {
            detachedObjectIds.append(itemId)
            return true
        }

        func fetchInventoryFolder(id: UUID) async throws {
            activeFetchCount += 1
            if activeFetchCount > maxConcurrentFetches {
                maxConcurrentFetches = activeFetchCount
            }
            defer { activeFetchCount -= 1 }
            onFetchFolderStarted?()
            if fetchFolderDelayNs > 0 {
                try await Task.sleep(for: .nanoseconds(fetchFolderDelayNs))
            }
            if let error = fetchFolderError {
                throw error
            }
            fetchedFolderIds.append(id)
        }

        func createInventoryFolder(parentId: UUID, name: String) async throws -> UUID {
            if createFolderDelayNs > 0 {
                try? await Task.sleep(for: .nanoseconds(createFolderDelayNs))
            }
            let newId = UUID()
            createdFolders.append((parentId: parentId, name: name, returnedId: newId))
            return newId
        }

        func createInventoryLink(
            folderId: UUID,
            targetId: UUID,
            assetType: Int,
            invType: Int,
            name: String,
            description: String
        ) async -> UUID {
            singleCreateLinkCallCount += 1
            createdLinks.append((
                folderId: folderId,
                targetId: targetId,
                assetType: assetType,
                invType: invType,
                name: name,
                description: description
            ))
            return UUID()
        }

        func createInventoryLinks(
            folderId: UUID,
            requests: [AisLinkRequest]
        ) async throws -> [UUID?] {
            try Task.checkCancellation()
            if let error = createLinksError {
                operationLog.append("createLinksError")
                throw error
            }
            if createLinksDelayNs > 0 {
                try await Task.sleep(for: .nanoseconds(createLinksDelayNs))
            }
            operationLog.append("createLinks:\(requests.count)")
            batchCreateLinkCalls.append((folderId: folderId, requests: requests))
            return requests.map { req in
                let targetUUID = UUID(uuidString: req.targetId) ?? UUID()
                createdLinks.append((
                    folderId: folderId,
                    targetId: targetUUID,
                    assetType: req.assetType,
                    invType: req.invType,
                    name: req.name,
                    description: req.description
                ))
                return UUID()
            }
        }

        func deleteInventoryItem(itemId: UUID) async -> Bool {
            activeDeleteCount += 1
            if activeDeleteCount > maxConcurrentDeletes {
                maxConcurrentDeletes = activeDeleteCount
            }
            defer { activeDeleteCount -= 1 }
            if deleteDelayNs > 0 {
                try? await Task.sleep(for: .nanoseconds(deleteDelayNs))
            }
            operationLog.append("deleteItem:\(itemId.uuidString.lowercased())")
            deletedItemIds.append(itemId)
            return true
        }

        var refreshSnapshotCount = 0

        func refreshInventorySnapshot() async -> InventorySnapshot {
            refreshSnapshotCount += 1
            return currentInventorySnapshot
        }
    }

    // MARK: - Helpers

    private func makeBaseSnapshot(
        rootId: UUID = UUID(),
        cofId: UUID = UUID(),
        myOutfitsId: UUID = UUID(),
        extraFolders: [InventoryFolderInfo] = [],
        items: [UUID: [InventoryItemInfo]] = [:],
        loaded: Set<UUID> = []
    ) -> (InventorySnapshot, UUID, UUID, UUID) {
        var folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
        ]
        for f in extraFolders {
            folders[f.id] = f
        }
        var allLoaded = loaded
        allLoaded.insert(rootId)
        allLoaded.insert(cofId)
        allLoaded.insert(myOutfitsId)
        let snap = InventorySnapshot(rootId: rootId, folders: folders, items: items, loaded: allLoaded)
        return (snap, rootId, cofId, myOutfitsId)
    }

    // MARK: - InventorySnapshot & AppContentDispatcher tests

    func testInventorySnapshotOutfitFoldersAndClassification() {
        let (baseSnap, rootId, cofId, myOutfitsId) = makeBaseSnapshot()
        XCTAssertEqual(baseSnap.currentOutfitFolderId(), cofId)
        XCTAssertEqual(baseSnap.myOutfitsFolderId(), myOutfitsId)

        // Build all 17 slots + AT_LINK chain + attachment (object 6 & mesh 49)
        var folderItems: [InventoryItemInfo] = []
        for slot in WearableResolutionPolicy.Slot.allCases {
            let assetType = slot.isBodyPart ? 13 : 5
            folderItems.append(InventoryItemInfo(
                id: UUID(), parentId: rootId, name: slot.label,
                assetType: assetType, description: "", assetId: UUID(),
                invType: 18, flags: slot.code
            ))
        }
        let targetShirt = folderItems[WearableResolutionPolicy.Slot.shirt.code]
        let link1 = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Link 1",
            assetType: 24, description: "", assetId: targetShirt.id,
            invType: 18, flags: 4
        )
        let link2 = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Link 2",
            assetType: 24, description: "", assetId: link1.id,
            invType: 18, flags: 0
        )
        let meshObj = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Mesh Boots",
            assetType: 49, description: "Rigged", assetId: UUID(),
            invType: 22, flags: 0
        )
        let primObj = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "HUD",
            assetType: 6, description: "", assetId: UUID(),
            invType: 6, flags: 0
        )

        let snap = InventorySnapshot(
            rootId: rootId,
            folders: baseSnap.folders,
            items: [rootId: folderItems + [meshObj, primObj], cofId: [link1, link2]],
            loaded: [rootId, cofId, myOutfitsId]
        )

        for slot in WearableResolutionPolicy.Slot.allCases {
            let item = folderItems[slot.code]
            XCTAssertEqual(snap.resolveWearableSlot(item), slot)
            XCTAssertEqual(snap.classifyOutfitItem(item), .wearable(slot))
        }
        XCTAssertEqual(snap.resolveLinkedItem(link2).id, targetShirt.id)
        XCTAssertEqual(snap.linkTargetId(link2), targetShirt.id)
        XCTAssertEqual(snap.resolveWearableSlot(link2), .shirt)
        XCTAssertEqual(snap.classifyOutfitItem(meshObj), .attachment)
        XCTAssertEqual(snap.classifyOutfitItem(primObj), .attachment)
    }

    func testMoreScreenOutfitsRouting() {
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .outfits), .outfits)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .inventory), .hostHandled)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .settings), .hostHandled)
    }

    // MARK: - Policy reconciliation & lifecycle tests

    func testDeterministicSortedOrderAndLifecycleReset() async {
        let transport = MockWearablesTransport()
        let controller = WearablesController(transport: transport)

        let jacketId = UUID(), shapeId = UUID(), tattooId = UUID()
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 7,
            entries: [
                InboundWearableEntry(slotCode: 14, itemId: tattooId, assetId: UUID(), name: "Sleeve Tattoo"),
                InboundWearableEntry(slotCode: 8, itemId: jacketId, assetId: UUID(), name: "Leather Jacket"),
                InboundWearableEntry(slotCode: 0, itemId: shapeId, assetId: UUID(), name: "Default Shape"),
                InboundWearableEntry(slotCode: 99, itemId: UUID(), assetId: UUID(), name: "Unknown"),
                InboundWearableEntry(slotCode: 4, itemId: WearablesController.nullUUID, assetId: UUID(), name: "Null"),
            ]
        )

        XCTAssertEqual(controller.wearableSerial, 8)
        XCTAssertEqual(controller.wornSorted.map(\.slot), [.shape, .jacket, .tattoo])

        // Other agent update is ignored
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .other,
            serial: 99,
            entries: []
        )
        XCTAssertEqual(controller.wearableSerial, 8)
        XCTAssertEqual(controller.wornSorted.count, 3)

        // One-shot request marks synced
        let requested = await controller.requestWearablesIfNeeded()
        XCTAssertTrue(requested)
        XCTAssertTrue(controller.wearablesSyncedFromServer)
        XCTAssertEqual(transport.wearablesRequestCount, 1)
        let requestedAgain = await controller.requestWearablesIfNeeded()
        XCTAssertFalse(requestedAgain)

        // Login reset clears map, synced flag, and resets serial to 1
        controller.resetForLogin()
        XCTAssertEqual(controller.wearableSerial, 1)
        XCTAssertTrue(controller.wornSorted.isEmpty)
        XCTAssertFalse(controller.wearablesSyncedFromServer)

        // Disconnect reset also resets serial to 1 and clears state
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .nullAgent,
            serial: 12,
            entries: [InboundWearableEntry(slotCode: 4, itemId: UUID(), assetId: UUID(), name: "Tee")]
        )
        _ = await controller.requestWearablesIfNeeded()
        controller.resetForDisconnect()
        XCTAssertEqual(controller.wearableSerial, 1)
        XCTAssertTrue(controller.wornSorted.isEmpty)
        XCTAssertFalse(controller.wearablesSyncedFromServer)
    }

    func testMandatoryBodyPartProtectionSurfacesExactNotice() async {
        let transport = MockWearablesTransport()
        let (_, rootId, _, _) = makeBaseSnapshot()
        let bodySlots: [WearableResolutionPolicy.Slot] = [.shape, .skin, .hair, .eyes]
        var bodyItems: [InventoryItemInfo] = []
        var inbound: [InboundWearableEntry] = []

        for slot in bodySlots {
            let itemId = UUID()
            bodyItems.append(InventoryItemInfo(
                id: itemId, parentId: rootId, name: "My \(slot.label)",
                assetType: 13, description: "", assetId: UUID(),
                invType: 18, flags: slot.code
            ))
            inbound.append(InboundWearableEntry(
                slotCode: slot.code, itemId: itemId, assetId: UUID(), name: "My \(slot.label)"
            ))
        }

        let (snap, _, _, _) = makeBaseSnapshot(rootId: rootId, items: [rootId: bodyItems])
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(agentMatch: .selfAgent, serial: 1, entries: inbound)

        for (slot, item) in zip(bodySlots, bodyItems) {
            let ok = await controller.takeOffOrDetachItem(item)
            XCTAssertFalse(ok)
            XCTAssertEqual(
                controller.lastNotice,
                WearableResolutionPolicy.bodyPartRemovalNotice(slot: slot)
            )
            XCTAssertNotNil(controller.wornBySlot[slot])

            let spec = InventoryWearableActionSpec.evaluate(
                item: item, snapshot: snap, worn: controller.wornSorted
            )
            XCTAssertTrue(spec.isMandatoryBodyPart)
            XCTAssertFalse(spec.takeOffEnabled)
            XCTAssertEqual(spec.mandatoryRefusalNotice, WearableResolutionPolicy.bodyPartRemovalNotice(slot: slot))
        }
    }

    func testRlvaRestrictionsBlockWearTakeOffAndDetach() async {
        let transport = MockWearablesTransport()
        let (_, rootId, cofId, _) = makeBaseSnapshot()
        let shirtId = UUID()
        let shirt = InventoryItemInfo(
            id: shirtId, parentId: rootId, name: "Silk Shirt",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let objId = UUID()
        let obj = InventoryItemInfo(
            id: objId, parentId: rootId, name: "Bracelet",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let (snap, _, _, _) = makeBaseSnapshot(rootId: rootId, cofId: cofId, items: [rootId: [shirt, obj]])
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 2,
            entries: [InboundWearableEntry(slotCode: 4, itemId: shirtId, assetId: UUID(), name: "Silk Shirt")]
        )

        transport.blockedRemoveLayers.insert("shirt")
        let tookOff = await controller.takeOffOrDetachItem(shirt)
        XCTAssertFalse(tookOff)
        XCTAssertEqual(controller.lastNotice, WearableResolutionPolicy.rlvaRemovalNotice(slot: .shirt))

        transport.blockedDetachIds.insert(objId)
        let detached = await controller.takeOffOrDetachItem(obj)
        XCTAssertFalse(detached)
        XCTAssertEqual(controller.lastNotice, "Detaching Bracelet is restricted by RLVa")
    }

    // MARK: - Actor-serialized COF cleanup tests

    func testCofCoordinatorSerializesConcurrentCleanups() async {
        let coordinator = WearablesCofCoordinator()
        actor OverlapTracker {
            var active = 0
            var maxConcurrent = 0
            var deletedOrder: [UUID] = []
            func enter(_ id: UUID) {
                active += 1
                if active > maxConcurrent { maxConcurrent = active }
                deletedOrder.append(id)
            }

            func leave() {
                active -= 1
            }
        }
        let tracker = OverlapTracker()
        let id1 = UUID(), id2 = UUID(), id3 = UUID()
        let cofId = UUID()
        let cofItems = [
            InventoryItemInfo(id: id1, parentId: cofId, name: "Shirt Link", assetType: 24, description: "", assetId: id1, invType: 18, flags: 4),
            InventoryItemInfo(id: id2, parentId: cofId, name: "Pants Link", assetType: 24, description: "", assetId: id2, invType: 18, flags: 5),
            InventoryItemInfo(id: id3, parentId: cofId, name: "Shoes Link", assetType: 24, description: "", assetId: id3, invType: 18, flags: 6),
        ]

        async let r1 = coordinator.takeOffStaleCleanup(cofItems: cofItems, removedItemId: id1) { id in
            await tracker.enter(id)
            try? await Task.sleep(for: .milliseconds(5))
            await tracker.leave()
            return true
        }
        async let r2 = coordinator.takeOffStaleCleanup(cofItems: cofItems, removedItemId: id2) { id in
            await tracker.enter(id)
            try? await Task.sleep(for: .milliseconds(5))
            await tracker.leave()
            return true
        }
        async let r3 = coordinator.takeOffStaleCleanup(cofItems: cofItems, removedItemId: id3) { id in
            await tracker.enter(id)
            try? await Task.sleep(for: .milliseconds(5))
            await tracker.leave()
            return true
        }

        let results = await (r1, r2, r3)
        XCTAssertEqual(results.0, [id1])
        XCTAssertEqual(results.1, [id2])
        XCTAssertEqual(results.2, [id3])
        let maxConcurrent = await tracker.maxConcurrent
        XCTAssertEqual(maxConcurrent, 1, "COF mutations must serialize inside the single actor queue")
    }

    // MARK: - Outfit replace & Save Outfit tests

    func testReplaceOutfitPreservesBodyPartsAndDetachesOldAttachments() async {
        let transport = MockWearablesTransport()
        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID(), outfitFolderId = UUID()
        let shapeId = UUID(), oldShirtId = UUID(), oldAttachmentId = UUID()
        let newShirtId = UUID(), newMeshId = UUID()

        let shape = InventoryItemInfo(id: shapeId, parentId: rootId, name: "Shape", assetType: 13, description: "", assetId: UUID(), invType: 18, flags: 0)
        let oldShirt = InventoryItemInfo(id: oldShirtId, parentId: rootId, name: "Old Shirt", assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4)
        let oldAttachment = InventoryItemInfo(id: oldAttachmentId, parentId: rootId, name: "Old Hat", assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0)
        let newShirt = InventoryItemInfo(id: newShirtId, parentId: rootId, name: "New Shirt", assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4)
        let newMesh = InventoryItemInfo(id: newMeshId, parentId: rootId, name: "New Cape", assetType: 49, description: "Cape", assetId: UUID(), invType: 22, flags: 0)

        let cofShapeLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shape", assetType: 24, description: "", assetId: shapeId, invType: 18, flags: 0)
        let cofOldShirtLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Old Shirt", assetType: 24, description: "", assetId: oldShirtId, invType: 18, flags: 4)
        let cofOldAttachLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Old Hat", assetType: 24, description: "", assetId: oldAttachmentId, invType: 6, flags: 0)
        let cofOldFolderLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Prev Outfit", assetType: 25, description: "", assetId: UUID(), invType: 8, flags: 0)

        let outfitShirtLink = InventoryItemInfo(id: UUID(), parentId: outfitFolderId, name: "New Shirt", assetType: 24, description: "", assetId: newShirtId, invType: 18, flags: 4)
        let outfitMeshLink = InventoryItemInfo(id: UUID(), parentId: outfitFolderId, name: "New Cape", assetType: 24, description: "", assetId: newMeshId, invType: 22, flags: 0)

        let outfitFolder = InventoryFolderInfo(id: outfitFolderId, parentId: myOutfitsId, name: "Evening Look", typeDefault: -1, version: 1)
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                rootId: [shape, oldShirt, oldAttachment, newShirt, newMesh],
                cofId: [cofShapeLink, cofOldShirtLink, cofOldAttachLink, cofOldFolderLink],
                outfitFolderId: [outfitShirtLink, outfitMeshLink],
            ],
            loaded: [outfitFolderId]
        )
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [
                InboundWearableEntry(slotCode: 0, itemId: shapeId, assetId: shape.assetId!, name: "Shape"),
                InboundWearableEntry(slotCode: 4, itemId: oldShirtId, assetId: oldShirt.assetId!, name: "Old Shirt"),
            ]
        )

        let ok = await controller.wearOutfitFolder(outfitFolder, replace: true)
        XCTAssertTrue(ok)
        XCTAssertEqual(controller.wornBySlot[.shape]?.itemId, shapeId)
        XCTAssertEqual(controller.wornBySlot[.shirt]?.itemId, newShirtId)
        XCTAssertEqual(transport.detachedObjectIds, [oldAttachmentId])
        XCTAssertEqual(transport.rezzedAttachments.count, 1)
        XCTAssertEqual(transport.rezzedAttachments.first?.itemId, newMeshId)
        XCTAssertEqual(transport.rezzedAttachments.first?.attachPoint, WearableResolutionPolicy.outfitAttachPoint)
        XCTAssertFalse(transport.deletedItemIds.contains(cofShapeLink.id))
        XCTAssertTrue(transport.deletedItemIds.contains(cofOldShirtLink.id))
        XCTAssertTrue(transport.deletedItemIds.contains(cofOldAttachLink.id))
        XCTAssertTrue(transport.deletedItemIds.contains(cofOldFolderLink.id))
        XCTAssertTrue(transport.createdLinks.contains { $0.assetType == 25 && $0.targetId == outfitFolderId })
    }

    func testCapabilityGatedFallbackAllowsInspectionAndSaveOutfit() async {
        let transport = MockWearablesTransport()
        transport.supportsLiveWearablePackets = false

        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID()
        let shirtId = UUID(), missingTargetId = UUID(), supplementPantsId = UUID(), hudId = UUID()

        let shirt = InventoryItemInfo(id: shirtId, parentId: rootId, name: "Linen Shirt", assetType: 5, description: "Summer", assetId: UUID(), invType: 18, flags: 4)
        let hud = InventoryItemInfo(id: hudId, parentId: rootId, name: "Compass HUD", assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0)

        let cofShirtLink1 = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Linen Shirt", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4)
        let cofShirtLinkDup = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Linen Shirt Dup", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4)
        let cofMissingLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Unloaded Boots", assetType: 24, description: "", assetId: missingTargetId, invType: 18, flags: 6)
        let cofHudLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Compass HUD", assetType: 24, description: "", assetId: hudId, invType: 6, flags: 0)
        let cofFolderLink = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Base Folder", assetType: 25, description: "", assetId: UUID(), invType: 8, flags: 0)

        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            items: [
                rootId: [shirt, hud],
                cofId: [cofShirtLink1, cofShirtLinkDup, cofMissingLink, cofHudLink, cofFolderLink],
            ]
        )
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 3,
            entries: [
                InboundWearableEntry(slotCode: 4, itemId: shirtId, assetId: shirt.assetId!, name: "Linen Shirt"),
                InboundWearableEntry(slotCode: 5, itemId: supplementPantsId, assetId: UUID(), name: ""),
            ]
        )

        // Live wear is gated cleanly without mutating state or sending packets
        let wearOk = await controller.wearItem(shirt)
        XCTAssertFalse(wearOk)
        XCTAssertEqual(controller.lastNotice, WearablesController.liveWearablesUnavailableNotice)
        XCTAssertTrue(transport.wearablesUpdates.isEmpty)

        // COF inspection still works when live packets are unavailable
        let uncounted = controller.wornAttachments(in: snap)
        XCTAssertEqual(uncounted.count, 1)
        XCTAssertEqual(uncounted.first?.assetId, hudId)
        XCTAssertEqual(controller.currentlyWornTotal(in: snap), 3) // 2 wearables + 1 uncounted attachment

        // Save outfit still works via existing inventory verbs, dedupes links,
        // skips link folders, handles missing target without crashing, and supplements unlinked worn items
        let saveResult = await controller.saveCurrentOutfit(named: "Beach Day")
        XCTAssertTrue(saveResult.succeeded)
        XCTAssertEqual(transport.createdFolders.count, 1)
        XCTAssertEqual(transport.createdFolders.first?.parentId, myOutfitsId)
        XCTAssertEqual(transport.createdFolders.first?.name, "Beach Day")
        XCTAssertEqual(saveResult.sentLinkCount, 3) // shirt (deduped), missingTarget, hud (link folder skipped)
        XCTAssertEqual(saveResult.supplementedLinkCount, 1) // supplementPantsId
        let createdTargets = transport.createdLinks.map(\.targetId)
        XCTAssertEqual(createdTargets, [shirtId, missingTargetId, hudId, supplementPantsId])
        XCTAssertEqual(transport.createdLinks.last?.name, "Pants") // blank worn name falls back to slot label
        XCTAssertEqual(transport.createdLinks.last?.invType, 18)
    }

    func testAttachItemPointIdEncodesAddReplaceAndRejectsOutOfRange() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let sword = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Mesh Sword",
            assetType: 49, description: "", assetId: UUID(), invType: 22, flags: 0
        )
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            items: [rootId: [sword]]
        )
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)

        // Add mode sets 0x80 bit (Right Hand = 6 -> 0x86)
        let addOk = await controller.attachItem(sword, pointId: 6, add: true)
        XCTAssertTrue(addOk)
        XCTAssertEqual(transport.rezzedAttachments.last?.attachPoint, 6 | 0x80)
        XCTAssertEqual(controller.lastActionResult, .success(itemCount: 1, detail: nil))

        // Replace mode clears 0x80 bit (Right Hand = 6 -> 6)
        let replaceOk = await controller.attachItem(sword, pointId: 6, add: false)
        XCTAssertTrue(replaceOk)
        XCTAssertEqual(transport.rezzedAttachments.last?.attachPoint, 6)

        // Out-of-range point (> 127 or < 0) is rejected cleanly without bit truncation
        let badHigh = await controller.attachItem(sword, pointId: 128, add: true)
        XCTAssertFalse(badHigh)
        if case .failed = controller.lastActionResult {
            // expected
        } else {
            XCTFail("Expected .failed for out-of-range attachment point 128")
        }
        let badNeg = await controller.attachItem(sword, pointId: -1, add: true)
        XCTAssertFalse(badNeg)
        XCTAssertEqual(transport.rezzedAttachments.count, 2)
    }

    func testCommerceInventoryStoreWiresLiveWearablesRlvaAndNeverSendsClientWearablesUpdate() async {
        let store = CommerceInventoryStore()
        // Disconnected store reports live wearable packets unavailable.
        XCTAssertFalse(store.supportsLiveWearablePackets)

        var wearRequests = 0
        var wornItemIds: [UUID] = []
        var takenOffSlots: [Int] = []
        var attachedCalls: [(UUID, Int)] = []
        var detachedIds: [UUID] = []
        var outfitCalls: [(UUID, Bool)] = []

        store.onHasLiveWearableCircuit = { true }
        store.onSendAgentWearablesRequest = { wearRequests += 1; return true }
        store.onWearInventoryItem = { wornItemIds.append($0); return true }
        store.onTakeOffWearable = { takenOffSlots.append($0); return true }
        store.onAttachInventoryItemLive = { attachedCalls.append(($0, $1)); return true }
        store.onDetachInventoryItem = { detachedIds.append($0); return true }
        store.onWearOutfitFolder = { outfitCalls.append(($0, $1)); return 2 }

        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        XCTAssertTrue(store.supportsLiveWearablePackets)
        XCTAssertTrue(store.delegatesMutationsToSession)

        // Client must NEVER send AgentWearablesUpdate on the wire.
        let sentUpdate = await store.sendAgentWearablesUpdate(serial: 1, wearables: [])
        XCTAssertFalse(sentUpdate)

        // One-shot wearables request succeeds when connected.
        let reqOk = await store.wearablesController.requestWearablesIfNeeded()
        XCTAssertTrue(reqOk)
        XCTAssertEqual(wearRequests, 1)

        // Streaming session.wornWearables updates WearablesController.
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let outfitFolderId = UUID()
        let shirtId = UUID()
        let swordId = UUID()
        let shirt = InventoryItemInfo(
            id: shirtId, parentId: rootId, name: "Blue Shirt",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let sword = InventoryItemInfo(
            id: swordId, parentId: rootId, name: "Sword",
            assetType: 49, description: "", assetId: UUID(), invType: 22, flags: 0
        )
        let outfitFolder = InventoryFolderInfo(
            id: outfitFolderId, parentId: myOutfitsId, name: "Casual", typeDefault: -1, version: 0
        )
        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: UUID(), name: "My Inventory", typeDefault: 8, version: 0),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 0),
                myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 0),
                outfitFolderId: outfitFolder,
            ],
            items: [rootId: [shirt, sword], outfitFolderId: [shirt, sword]],
            loaded: [rootId, cofId, myOutfitsId, outfitFolderId]
        )
        store.applyInventorySnapshot(snap)
        store.applyWornWearables(
            [InboundWearableEntry(slotCode: 4, itemId: shirtId, assetId: shirt.assetId!, name: "Blue Shirt")],
            serial: 5
        )
        XCTAssertEqual(store.wearablesController.wornSorted.count, 1)
        XCTAssertEqual(store.wearablesController.wornBySlot[.shirt]?.name, "Blue Shirt")
        XCTAssertEqual(store.wearablesController.wearableSerial, 5)

        // Mutations delegate directly to ViewerSession hooks.
        let wornOk = await store.wearablesController.wearItem(shirt)
        XCTAssertTrue(wornOk)
        XCTAssertEqual(wornItemIds, [shirtId])

        let attachOk = await store.wearablesController.attachItem(sword, pointId: 6, add: true)
        XCTAssertTrue(attachOk)
        XCTAssertEqual(attachedCalls.first?.0, swordId)
        XCTAssertEqual(attachedCalls.first?.1, 6 | 0x80)

        let outfitOk = await store.wearablesController.wearOutfitFolder(outfitFolder, replace: true)
        XCTAssertTrue(outfitOk)
        XCTAssertEqual(outfitCalls.first?.0, outfitFolderId)
        XCTAssertEqual(outfitCalls.first?.1, true)

        // Enabling RLVa @remoutfit:shirt blocks takeOffWearable with denial notice.
        let lockObj = UUID()
        store.updateRlvaRestrictions { rlva in
            rlva.enabled = true
            _ = rlva.handle(object: lockObj, behaviour: "remoutfit", option: "shirt", param: "n")
        }
        XCTAssertFalse(store.canRemoveOutfit(layer: "shirt"))
        XCTAssertFalse(store.rlvaOutfitGateBox.canRemoveOutfit(layer: "shirt"))
        let takeOffBlocked = await store.wearablesController.takeOffWearable(slot: .shirt)
        XCTAssertFalse(takeOffBlocked)
        XCTAssertTrue(takenOffSlots.isEmpty)
        if case .blockedByRlva = store.wearablesController.lastActionResult {
            // expected
        } else {
            XCTFail("Expected .blockedByRlva when @remoutfit:shirt is active")
        }

        // Logout resets wornBySlot, wearableSerial, wearablesSyncedFromServer, and RLVa restrictions.
        store.resetForLogout()
        XCTAssertTrue(store.wearablesController.wornBySlot.isEmpty)
        XCTAssertEqual(store.wearablesController.wearableSerial, 1)
        XCTAssertFalse(store.wearablesController.wearablesSyncedFromServer)
        XCTAssertTrue(store.canRemoveOutfit(layer: "shirt"))
        XCTAssertFalse(store.supportsLiveWearablePackets)
    }

    // MARK: - AIS v3 Batching, Concurrent Fetch & Bounded Delete Wave Tests

    private final class StubAisHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var recordedRequests: [URLRequest] = []
        private let handler: @Sendable (URLRequest, Int) async throws -> (Data, HTTPURLResponse)

        init(handler: @escaping @Sendable (URLRequest, Int) async throws -> (Data, HTTPURLResponse)) {
            self.handler = handler
        }

        var requests: [URLRequest] {
            lock.lock()
            defer { lock.unlock() }
            return recordedRequests
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let index: Int = lock.withLock {
                let idx = recordedRequests.count
                recordedRequests.append(request)
                return idx
            }
            return try await handler(request, index)
        }
    }

    func testFiftyItemSaveAndTwentyDeleteThirtyLinkReplaceRoundTrips() async {
        // 1. 50-item save: 1 folder create + 1 batch link call (down from 51 round trips).
        // Round-trip counts are asserted from transport call records, not wall clock:
        // elapsed-time asserts flaked under CI runner load (Appetize 49616497837) while
        // the deterministic concurrency/call-count proofs beside them held.
        let saveTransport = MockWearablesTransport()
        let callLatencyNs: UInt64 = 10_000_000 // 10 ms per network call
        saveTransport.createFolderDelayNs = callLatencyNs
        saveTransport.createLinksDelayNs = callLatencyNs

        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID()
        var rootItems: [InventoryItemInfo] = []
        var cofItems: [InventoryItemInfo] = []
        for idx in 0 ..< 50 {
            let itemId = UUID()
            rootItems.append(InventoryItemInfo(
                id: itemId, parentId: rootId, name: "Attachment \(idx)",
                assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
            ))
            cofItems.append(InventoryItemInfo(
                id: UUID(), parentId: cofId, name: "Attachment \(idx)",
                assetType: 24, description: "", assetId: itemId, invType: 6, flags: 0
            ))
        }
        let (saveSnap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            items: [rootId: rootItems, cofId: cofItems]
        )
        saveTransport.currentInventorySnapshot = saveSnap

        let saveController = WearablesController(transport: saveTransport)
        let saveResult = await saveController.saveCurrentOutfit(named: "Full 50-Item Outfit")

        XCTAssertTrue(saveResult.succeeded)
        XCTAssertEqual(saveResult.sentLinkCount, 50)
        XCTAssertEqual(saveResult.supplementedLinkCount, 0)
        XCTAssertEqual(saveTransport.singleCreateLinkCallCount, 0)
        XCTAssertEqual(saveTransport.batchCreateLinkCalls.count, 1)
        XCTAssertEqual(saveTransport.batchCreateLinkCalls.first?.requests.count, 50)
        // 2 round trips instead of 51 serial: proven by batchCreateLinkCalls == 1 above
        // (plus the folder create), with zero single-link calls.

        // 2. 20-delete + 30-link outfit replace:
        //    31 link creates (30 items + 1 base folder) drop from 31 calls to 1 batch call,
        //    and 20 deletes run in ceil(20 / 6) = 4 bounded waves.
        let replaceTransport = MockWearablesTransport()
        replaceTransport.cofDeleteTransport = .ais
        replaceTransport.deleteDelayNs = callLatencyNs
        replaceTransport.createLinksDelayNs = callLatencyNs

        let outfitFolderId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: outfitFolderId, parentId: myOutfitsId, name: "Party 30", typeDefault: -1, version: 1
        )
        var replaceRootItems: [InventoryItemInfo] = []
        var staleCofLinks: [InventoryItemInfo] = []
        for idx in 0 ..< 20 {
            let oldId = UUID()
            replaceRootItems.append(InventoryItemInfo(
                id: oldId, parentId: rootId, name: "Old Accessory \(idx)",
                assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
            ))
            staleCofLinks.append(InventoryItemInfo(
                id: UUID(), parentId: cofId, name: "Old Accessory \(idx)",
                assetType: 24, description: "", assetId: oldId, invType: 6, flags: 0
            ))
        }
        var incomingOutfitLinks: [InventoryItemInfo] = []
        for idx in 0 ..< 30 {
            let newId = UUID()
            replaceRootItems.append(InventoryItemInfo(
                id: newId, parentId: rootId, name: "New Accessory \(idx)",
                assetType: 49, description: "", assetId: UUID(), invType: 22, flags: 0
            ))
            incomingOutfitLinks.append(InventoryItemInfo(
                id: UUID(), parentId: outfitFolderId, name: "New Accessory \(idx)",
                assetType: 24, description: "", assetId: newId, invType: 22, flags: 0
            ))
        }
        let (replaceSnap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                rootId: replaceRootItems,
                cofId: staleCofLinks,
                outfitFolderId: incomingOutfitLinks,
            ],
            loaded: [outfitFolderId]
        )
        replaceTransport.currentInventorySnapshot = replaceSnap

        let replaceController = WearablesController(transport: replaceTransport)
        let replaceOk = await replaceController.wearOutfitFolder(outfitFolder, replace: true)

        XCTAssertTrue(replaceOk)
        XCTAssertEqual(replaceTransport.deletedItemIds.count, 20)
        XCTAssertEqual(replaceTransport.maxConcurrentDeletes, AisBatchCofSyncPolicy.defaultDeleteConcurrency)
        XCTAssertEqual(replaceTransport.singleCreateLinkCallCount, 0)
        XCTAssertEqual(replaceTransport.batchCreateLinkCalls.count, 1)
        XCTAssertEqual(replaceTransport.batchCreateLinkCalls.first?.requests.count, 31)
        XCTAssertEqual(
            AisBatchCofSyncPolicy.roundTrips(deletes: 20, links: 31, fetchNeeded: false),
            5
        )
        // 4 delete waves + 1 batch create = 5 round trips vs 51 serial: proven by
        // maxConcurrentDeletes, the single 31-link batch, and roundTrips == 5 above.
    }

    func testRefreshOutfitsInventoryFetchesCofAndMyOutfitsConcurrently() async {
        let transport = MockWearablesTransport()
        transport.fetchFolderDelayNs = 40_000_000 // 40 ms per fetch
        let (snap, _, cofId, myOutfitsId) = makeBaseSnapshot()
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        await controller.refreshOutfitsInventory()

        XCTAssertEqual(Set(transport.fetchedFolderIds), [cofId, myOutfitsId])
        XCTAssertEqual(transport.fetchedFolderIds.count, 2)
        // One simulated round trip, not two: proven by maxConcurrentFetches == 2
        // (both fetches in flight together), not by elapsed wall clock.
        XCTAssertEqual(transport.maxConcurrentFetches, 2, "Current Outfit and My Outfits must be fetched concurrently")
    }

    func testWearOutfitFolderFetchesUnloadedOutfitAndCofConcurrently() async {
        let transport = MockWearablesTransport()
        transport.fetchFolderDelayNs = 40_000_000 // 40 ms per fetch
        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID(), outfitFolderId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: outfitFolderId, parentId: myOutfitsId, name: "Unloaded Look", typeDefault: -1, version: 1
        )
        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
            outfitFolderId: outfitFolder,
        ]
        // Neither outfitFolderId nor cofId is in loaded -> fetchPlan == .concurrent.
        transport.currentInventorySnapshot = InventorySnapshot(
            rootId: rootId, folders: folders, items: [:], loaded: [rootId, myOutfitsId]
        )

        let controller = WearablesController(transport: transport)
        let ok = await controller.wearOutfitFolder(outfitFolder, replace: false)
        XCTAssertTrue(ok)
        XCTAssertEqual(Set(transport.fetchedFolderIds), [outfitFolderId, cofId])
        XCTAssertEqual(transport.maxConcurrentFetches, 2, "Unloaded outfit and COF folders must be fetched concurrently")
    }

    func testSaveCurrentOutfitChunks120ItemsInto50_50_20Batches() async {
        let transport = MockWearablesTransport()
        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID()
        var rootItems: [InventoryItemInfo] = []
        var cofItems: [InventoryItemInfo] = []

        // 118 COF links + 2 supplemented worn items = 120 total links -> chunks [50, 50, 20].
        for idx in 0 ..< 118 {
            let itemId = UUID()
            rootItems.append(InventoryItemInfo(
                id: itemId, parentId: rootId, name: "Item \(idx)",
                assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
            ))
            cofItems.append(InventoryItemInfo(
                id: UUID(), parentId: cofId, name: "Item \(idx)",
                assetType: 24, description: "", assetId: itemId, invType: 6, flags: 0
            ))
        }
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            items: [rootId: rootItems, cofId: cofItems]
        )
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        let wornShirtId = UUID(), wornPantsId = UUID()
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [
                InboundWearableEntry(slotCode: 4, itemId: wornShirtId, assetId: UUID(), name: "Extra Shirt"),
                InboundWearableEntry(slotCode: 5, itemId: wornPantsId, assetId: UUID(), name: "Extra Pants"),
            ]
        )

        let result = await controller.saveCurrentOutfit(named: "Mega Outfit")
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.sentLinkCount, 118)
        XCTAssertEqual(result.supplementedLinkCount, 2)
        XCTAssertEqual(transport.singleCreateLinkCallCount, 0)
        XCTAssertEqual(transport.batchCreateLinkCalls.map { $0.requests.count }, [50, 50, 20])
        XCTAssertEqual(transport.createdLinks.count, 120)
    }

    func testCommerceInventoryStoreCreateInventoryLinksParsesArrayAndMapPayloadsAndFallsBackOn405And501() async throws {
        let folderId = UUID()
        let t1 = UUID(), t2 = UUID()
        let l1 = UUID(), l2 = UUID()
        let requests = [
            AisLinkRequest(targetId: t1.uuidString.lowercased(), assetType: 24, invType: 18, name: "Shirt"),
            AisLinkRequest(targetId: t2.uuidString.lowercased(), assetType: 24, invType: 6, name: "HUD"),
        ]

        // 1. JSON array _embedded.links (returned out of order)
        let arrayBody = """
        {"_embedded":{"links":[
            {"item_id":"\(l2.uuidString.lowercased())","linked_id":"\(t2.uuidString.lowercased())"},
            {"id":"\(l1.uuidString.lowercased())","target_id":"\(t1.uuidString.lowercased())"}
        ]}}
        """
        let arrayTransport = StubAisHTTPTransport { req, _ in
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(arrayBody.utf8), response)
        }
        let arrayStore = CommerceInventoryStore(aisLinkTransport: arrayTransport)
        arrayStore.bindSession(gridKey: "agni", name: "Tester", agentId: UUID())
        arrayStore.applyCapabilities(["InventoryAPIv3": "https://sim.example/ais3"])

        let arrayIds = try await arrayStore.createInventoryLinks(folderId: folderId, requests: requests)
        XCTAssertEqual(arrayIds, [l1, l2])
        XCTAssertEqual(arrayTransport.requests.count, 1)

        // 2. UUID-keyed map _embedded.links
        let mapBody = """
        {"_embedded":{"links":{
            "\(l2.uuidString.lowercased())":{"target_id":"\(t2.uuidString.lowercased())"},
            "\(l1.uuidString.lowercased())":{"linked_id":"\(t1.uuidString.lowercased())"}
        }}}
        """
        let mapTransport = StubAisHTTPTransport { req, _ in
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(mapBody.utf8), response)
        }
        let mapStore = CommerceInventoryStore(aisLinkTransport: mapTransport)
        mapStore.bindSession(gridKey: "agni", name: "Tester", agentId: UUID())
        mapStore.applyCapabilities(["InventoryAPIv3": "https://sim.example/ais3"])

        let mapIds = try await mapStore.createInventoryLinks(folderId: folderId, requests: requests)
        XCTAssertEqual(mapIds, [l1, l2])
        XCTAssertEqual(mapTransport.requests.count, 1)

        // 3. HTTP 405 and 501 trigger sequential single-link fallback
        for unsupportedStatus in [405, 501] {
            let fallbackIds = [l1, l2]
            let fallbackTransport = StubAisHTTPTransport { req, callIndex in
                if callIndex == 0 {
                    let response = HTTPURLResponse(
                        url: req.url!, statusCode: unsupportedStatus, httpVersion: nil, headerFields: nil
                    )!
                    return (Data(), response)
                }
                let idx = min(callIndex - 1, fallbackIds.count - 1)
                let singleBody = #"{"item_id":"\#(fallbackIds[idx].uuidString.lowercased())"}"#
                let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(singleBody.utf8), response)
            }
            let store = CommerceInventoryStore(aisLinkTransport: fallbackTransport)
            store.bindSession(gridKey: "agni", name: "Tester", agentId: UUID())
            store.applyCapabilities(["InventoryAPIv3": "https://sim.example/ais3"])

            let result = try await store.createInventoryLinks(folderId: folderId, requests: requests)
            XCTAssertEqual(result, [l1, l2], "HTTP \(unsupportedStatus) should fall back sequentially without losing items")
            // 1 failed batch request + 2 sequential single-link requests
            XCTAssertEqual(fallbackTransport.requests.count, 3)
        }

        // 4. Cancellation propagates immediately
        let cancelTransport = StubAisHTTPTransport { _, _ in
            throw CancellationError()
        }
        let cancelStore = CommerceInventoryStore(aisLinkTransport: cancelTransport)
        cancelStore.bindSession(gridKey: "agni", name: "Tester", agentId: UUID())
        cancelStore.applyCapabilities(["InventoryAPIv3": "https://sim.example/ais3"])
        do {
            _ = try await cancelStore.createInventoryLinks(folderId: folderId, requests: requests)
            XCTFail("Expected CancellationError to propagate")
        } catch is CancellationError {
            // expected
        }
    }

    func testRegressionSaveAndSyncNeverRevertToSingleItemCreateInventoryLink() async {
        let transport = MockWearablesTransport()
        let rootId = UUID(), cofId = UUID(), myOutfitsId = UUID(), outfitFolderId = UUID()
        let shirtId = UUID(), hatId = UUID()
        let shirt = InventoryItemInfo(
            id: shirtId, parentId: rootId, name: "Tee",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let hat = InventoryItemInfo(
            id: hatId, parentId: rootId, name: "Hat",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let outfitFolder = InventoryFolderInfo(
            id: outfitFolderId, parentId: myOutfitsId, name: "Quick Look", typeDefault: -1, version: 1
        )
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId, cofId: cofId, myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                rootId: [shirt, hat],
                cofId: [
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Tee", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Hat", assetType: 24, description: "", assetId: hatId, invType: 6, flags: 0),
                ],
                outfitFolderId: [shirt, hat],
            ],
            loaded: [outfitFolderId]
        )
        transport.currentInventorySnapshot = snap

        let controller = WearablesController(transport: transport)
        let saveResult = await controller.saveCurrentOutfit(named: "Regression Check")
        XCTAssertTrue(saveResult.succeeded)
        XCTAssertEqual(
            transport.singleCreateLinkCallCount,
            0,
            "saveCurrentOutfit must use batched createInventoryLinks, never single-item createInventoryLink"
        )
        XCTAssertEqual(transport.batchCreateLinkCalls.count, 1)

        // Reset batch counter and verify syncCofAddItems / wearOutfitFolder also never uses single-item createInventoryLink.
        transport.batchCreateLinkCalls.removeAll()
        let wearOk = await controller.wearOutfitFolder(outfitFolder, replace: true)
        XCTAssertTrue(wearOk)
        XCTAssertEqual(
            transport.singleCreateLinkCallCount,
            0,
            "syncCofAddItems must use batched createInventoryLinks, never single-item createInventoryLink"
        )
        XCTAssertEqual(transport.batchCreateLinkCalls.count, 1)
    }

    func testInventorySnapshotDuplicateIdsLinksCyclesAndEquality() {
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let folderA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let folderB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let dupId = UUID()
        let linkToDupId = UUID()
        let hopTargetId = UUID()
        let hop1Id = UUID()
        let hop2Id = UUID()
        let cycleAId = UUID()
        let cycleBId = UUID()
        let missingTargetId = UUID()
        let danglingLinkId = UUID()

        let dupInA = InventoryItemInfo(
            id: dupId, parentId: folderA, name: "First Folder Item",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let dupInB = InventoryItemInfo(
            id: dupId, parentId: folderB, name: "Second Folder Item",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let linkToDup = InventoryItemInfo(
            id: linkToDupId, parentId: cofId, name: "Link To Dup",
            assetType: 24, description: "", assetId: dupId, invType: 6, flags: 0
        )
        let hopTarget = InventoryItemInfo(
            id: hopTargetId, parentId: folderB, name: "Final Attachment",
            assetType: 49, description: "", assetId: UUID(), invType: 22, flags: 0
        )
        let hop1 = InventoryItemInfo(
            id: hop1Id, parentId: folderA, name: "Hop 1",
            assetType: 24, description: "", assetId: hopTargetId, invType: 22, flags: 0
        )
        let hop2 = InventoryItemInfo(
            id: hop2Id, parentId: cofId, name: "Hop 2",
            assetType: 24, description: "", assetId: hop1Id, invType: 22, flags: 0
        )
        let cycleA = InventoryItemInfo(
            id: cycleAId, parentId: cofId, name: "Cycle A",
            assetType: 24, description: "", assetId: cycleBId, invType: 6, flags: 0
        )
        let cycleB = InventoryItemInfo(
            id: cycleBId, parentId: cofId, name: "Cycle B",
            assetType: 24, description: "", assetId: cycleAId, invType: 6, flags: 0
        )
        let danglingLink = InventoryItemInfo(
            id: danglingLinkId, parentId: cofId, name: "Missing Link",
            assetType: 24, description: "", assetId: missingTargetId, invType: 6, flags: 0
        )

        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: UUID(), name: "My Inventory", typeDefault: 8, version: 0),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 0),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 0),
            folderA: InventoryFolderInfo(id: folderA, parentId: rootId, name: "Folder A", typeDefault: -1, version: 0),
            folderB: InventoryFolderInfo(id: folderB, parentId: rootId, name: "Folder B", typeDefault: -1, version: 0),
        ]
        let items: [UUID: [InventoryItemInfo]] = [
            folderB: [dupInB, hopTarget],
            folderA: [dupInA, hop1],
            cofId: [linkToDup, hop2, cycleA, cycleB, danglingLink],
        ]
        let loaded: Set<UUID> = [rootId, cofId, myOutfitsId, folderA, folderB]

        let snap = InventorySnapshot(rootId: rootId, folders: folders, items: items, loaded: loaded)
        let equalSnap = InventorySnapshot(rootId: rootId, folders: folders, items: items, loaded: loaded)
        let differentSnap = InventorySnapshot(rootId: rootId, folders: folders, items: [folderA: [dupInA]], loaded: loaded)

        // Cached folder IDs and equality semantics.
        XCTAssertEqual(snap.currentOutfitFolderId(), cofId)
        XCTAssertEqual(snap.myOutfitsFolderId(), myOutfitsId)
        XCTAssertEqual(snap, equalSnap)
        XCTAssertNotEqual(snap, differentSnap)

        // Duplicate item IDs resolve to first match in sorted folder uuidString order (folderA < folderB).
        XCTAssertEqual(snap.findItem(id: dupId)?.name, "First Folder Item")
        XCTAssertEqual(snap.toWearablePolicyInventory().findItem(dupId)?.name, "First Folder Item")
        XCTAssertEqual(snap.resolveLinkedItem(linkToDup).name, "First Folder Item")

        // Multi-hop AT_LINK chain resolves to final target.
        XCTAssertEqual(snap.resolveLinkedItem(hop2), hopTarget)
        XCTAssertEqual(snap.linkTargetId(hop2), hopTargetId)

        // Cyclic links terminate safely.
        let resolvedCycle = snap.resolveLinkedItem(cycleA)
        XCTAssertTrue(resolvedCycle.id == cycleAId || resolvedCycle.id == cycleBId)
        let cycleTarget = snap.linkTargetId(cycleA)
        XCTAssertTrue(cycleTarget == cycleAId || cycleTarget == cycleBId)

        // Missing target returns the link item itself for resolveLinkedItem and missingTargetId for linkTargetId.
        XCTAssertEqual(snap.resolveLinkedItem(danglingLink), danglingLink)
        XCTAssertEqual(snap.linkTargetId(danglingLink), missingTargetId)
    }

    func testLargeInventoryOutfitResolutionBenchmark() {
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let folderCount = 500
        let itemsPerFolder = 20
        let wornAttachmentCount = 20

        var folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: UUID(), name: "My Inventory", typeDefault: 8, version: 0),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 0),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 0),
        ]
        var items: [UUID: [InventoryItemInfo]] = [:]
        var loaded: Set<UUID> = [rootId, cofId, myOutfitsId]
        var attachmentTargets: [InventoryItemInfo] = []

        for folderIndex in 0 ..< folderCount {
            let folderId = UUID()
            folders[folderId] = InventoryFolderInfo(
                id: folderId, parentId: rootId, name: "Folder \(folderIndex)",
                typeDefault: -1, version: 0
            )
            loaded.insert(folderId)

            var folderItems: [InventoryItemInfo] = []
            folderItems.reserveCapacity(itemsPerFolder)
            for itemIndex in 0 ..< itemsPerFolder {
                let item = InventoryItemInfo(
                    id: UUID(),
                    parentId: folderId,
                    name: "Attachment \(folderIndex)-\(itemIndex)",
                    assetType: 49,
                    description: "",
                    assetId: UUID(),
                    invType: 22,
                    flags: 0
                )
                folderItems.append(item)
                if itemIndex == 0 && attachmentTargets.count < wornAttachmentCount {
                    attachmentTargets.append(item)
                }
            }
            items[folderId] = folderItems
        }

        let cofLinks: [InventoryItemInfo] = attachmentTargets.enumerated().map { idx, target in
            InventoryItemInfo(
                id: UUID(),
                parentId: cofId,
                name: "COF Link \(idx)",
                assetType: 24,
                description: "",
                assetId: target.id,
                invType: 22,
                flags: 0
            )
        }
        items[cofId] = cofLinks

        let snap = InventorySnapshot(rootId: rootId, folders: folders, items: items, loaded: loaded)
        let transport = MockWearablesTransport()
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [
                InboundWearableEntry(slotCode: 0, itemId: UUID(), assetId: UUID(), name: "Shape"),
                InboundWearableEntry(slotCode: 1, itemId: UUID(), assetId: UUID(), name: "Skin"),
                InboundWearableEntry(slotCode: 4, itemId: UUID(), assetId: UUID(), name: "Shirt"),
                InboundWearableEntry(slotCode: 5, itemId: UUID(), assetId: UUID(), name: "Pants"),
            ]
        )

        let iterations = 50
        let start = Date().timeIntervalSinceReferenceDate
        var lastAttachments: [InventoryItemInfo] = []
        var lastTotalWorn = 0
        var lastResolvedNames: [String] = []
        for _ in 0 ..< iterations {
            let attachments = controller.wornAttachments(in: snap)
            let total = controller.currentlyWornTotal(in: snap)
            let resolvedNames = attachments.map { snap.resolveLinkedItem($0).name }
            lastAttachments = attachments
            lastTotalWorn = total
            lastResolvedNames = resolvedNames
        }
        let elapsedSeconds = Date().timeIntervalSinceReferenceDate - start

        XCTAssertEqual(lastAttachments.count, wornAttachmentCount)
        XCTAssertEqual(lastTotalWorn, 4 + wornAttachmentCount)
        XCTAssertEqual(lastResolvedNames, attachmentTargets.map(\.name))
        XCTAssertLessThan(
            elapsedSeconds,
            5.0,
            "50 outfit resolution passes over 10,000 items took \(String(format: "%.3f", elapsedSeconds))s"
        )
    }

    func testBusyWearQueuesUnloadedLinkAndDrainsAfterOperation() async {
        // Cycle 731: c730 queue hosted in WearablesController.
        // While an operation holds isBusy, wearing an
        // unloaded link queues (success, nothing rezzes),
        // duplicates coalesce, a resolved item fails fast
        // with the busy notice, and the queued link rezzes
        // its target once the guard clears.
        let transport = MockWearablesTransport()
        transport.fetchFolderDelayNs = 300_000_000
        let folderId = UUID()
        let targetId = UUID()
        let link = InventoryItemInfo(
            id: UUID(), parentId: folderId, name: "Hat link",
            assetType: 24, description: "", assetId: targetId,
            invType: 6
        )
        let resolved = InventoryItemInfo(
            id: UUID(), parentId: folderId, name: "Sword",
            assetType: 6, description: "", assetId: UUID(),
            invType: 6
        )
        let (snap, _, _, _) = makeBaseSnapshot(
            items: [folderId: [link, resolved]]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        let refresh = Task {
            await controller.refreshOutfitsInventory()
        }
        for _ in 0 ..< 200 where !controller.isBusy {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(controller.isBusy)

        let queued = await controller.wearItem(link)
        XCTAssertTrue(queued)
        XCTAssertEqual(controller.queuedPrefetchCount, 1)
        XCTAssertTrue(transport.rezzedAttachments.isEmpty)

        let duplicate = await controller.wearItem(link)
        XCTAssertTrue(duplicate)
        XCTAssertEqual(controller.queuedPrefetchCount, 1)

        let busyFail = await controller.wearItem(resolved)
        XCTAssertFalse(busyFail)
        XCTAssertEqual(
            controller.lastNotice,
            WearableLinkFetchPolicy.outfitBusyNotice
        )
        XCTAssertTrue(transport.rezzedAttachments.isEmpty)

        await refresh.value
        for _ in 0 ..< 400
            where controller.queuedPrefetchCount > 0
            || transport.rezzedAttachments.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(controller.queuedPrefetchCount, 0)
        XCTAssertEqual(
            transport.rezzedAttachments.map(\.itemId),
            [targetId]
        )

        // Session boundary drops anything still queued.
        controller.resetForDisconnect()
        XCTAssertEqual(controller.queuedPrefetchCount, 0)
    }

    // MARK: - Saved Outfit Overwrite, Item Editing & Take-Off

    func testOverwriteOutfitFolderAddsMissingLinksBeforeDeletingStaleLinks() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Everyday", typeDefault: -1, version: 1
        )

        let shapeOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "My Shape",
            assetType: 13, description: "", assetId: UUID(), invType: 18, flags: 0
        )
        let oldJacketOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Old Jacket",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 8
        )
        let newShirtOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "New Shirt",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let directNonLinkInFolder = InventoryItemInfo(
            id: UUID(), parentId: outfitFolder.id, name: "Original Note",
            assetType: 7, description: "", assetId: UUID(), invType: 7, flags: 0
        )

        let existingShapeLink = InventoryItemInfo(
            id: UUID(), parentId: outfitFolder.id, name: "My Shape",
            assetType: 24, description: "", assetId: shapeOriginal.id, invType: 18, flags: 0
        )
        let staleJacketLink = InventoryItemInfo(
            id: UUID(), parentId: outfitFolder.id, name: "Old Jacket",
            assetType: 24, description: "", assetId: oldJacketOriginal.id, invType: 18, flags: 8
        )
        let cofBaseLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Everyday",
            assetType: 25, description: "", assetId: outfitFolder.id, invType: 8
        )
        let cofShapeLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "My Shape",
            assetType: 24, description: "", assetId: shapeOriginal.id, invType: 18, flags: 0
        )
        let cofShirtLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "New Shirt",
            assetType: 24, description: "", assetId: newShirtOriginal.id, invType: 18, flags: 4
        )

        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                rootId: [shapeOriginal, oldJacketOriginal, newShirtOriginal],
                cofId: [cofBaseLink, cofShapeLink, cofShirtLink],
                outfitFolder.id: [existingShapeLink, staleJacketLink, directNonLinkInFolder],
            ],
            loaded: [outfitFolder.id]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        let result = await controller.overwriteOutfitFolder(outfitFolder)
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.folderId, outfitFolder.id)
        XCTAssertTrue(transport.createdFolders.isEmpty, "Overwrite must not create a duplicate folder")

        // Only the missing link (New Shirt) is created; existing Shape link is kept.
        XCTAssertEqual(transport.createdLinks.count, 1)
        XCTAssertEqual(transport.createdLinks.first?.folderId, outfitFolder.id)
        XCTAssertEqual(transport.createdLinks.first?.targetId, newShirtOriginal.id)

        // Only the stale AT_LINK (Old Jacket) is deleted; non-link original item is never deleted.
        XCTAssertEqual(transport.deletedItemIds, [staleJacketLink.id])
        XCTAssertFalse(transport.deletedItemIds.contains(directNonLinkInFolder.id))

        // Safe overwrite ordering: createInventoryLinks MUST execute before deleteInventoryItem.
        XCTAssertEqual(
            transport.operationLog,
            ["createLinks:1", "deleteItem:\(staleJacketLink.id.uuidString.lowercased())"]
        )
    }

    func testOverwriteOutfitFolderDoesNotDeleteStaleLinksWhenCreateFails() async {
        struct SimulatedNetworkError: Error {}

        let transport = MockWearablesTransport()
        transport.createLinksError = SimulatedNetworkError()
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Party", typeDefault: -1, version: 1
        )
        let staleTarget = UUID()
        let newTarget = UUID()
        let staleLink = InventoryItemInfo(
            id: UUID(), parentId: outfitFolder.id, name: "Stale Link",
            assetType: 24, description: "", assetId: staleTarget, invType: 18, flags: 4
        )
        let cofNewLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "New Link",
            assetType: 24, description: "", assetId: newTarget, invType: 18, flags: 4
        )
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                cofId: [cofNewLink],
                outfitFolder.id: [staleLink],
            ],
            loaded: [outfitFolder.id]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        let result = await controller.overwriteOutfitFolder(outfitFolder)
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(
            transport.deletedItemIds.isEmpty,
            "Mid-flight create failure must not delete existing links and empty the outfit"
        )
    }

    func testRemoveItemFromOutfitFolderProtectsOriginalsAndOtherFolders() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let myOutfitsId = UUID()
        let folderA = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Outfit A", typeDefault: -1, version: 1
        )
        let folderB = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Outfit B", typeDefault: -1, version: 1
        )
        let originalShirt = InventoryItemInfo(
            id: UUID(), parentId: folderA.id, name: "Original Shirt",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let linkInA = InventoryItemInfo(
            id: UUID(), parentId: folderA.id, name: "Shirt Link",
            assetType: 24, description: "", assetId: originalShirt.id, invType: 18, flags: 4
        )
        let linkInB = InventoryItemInfo(
            id: UUID(), parentId: folderB.id, name: "Other Link",
            assetType: 24, description: "", assetId: originalShirt.id, invType: 18, flags: 4
        )

        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            myOutfitsId: myOutfitsId,
            extraFolders: [folderA, folderB],
            items: [
                folderA.id: [originalShirt, linkInA],
                folderB.id: [linkInB],
            ],
            loaded: [folderA.id, folderB.id]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        // Non-link original inside outfit folder must NOT be deleted.
        let removedOriginal = await controller.removeItemFromOutfitFolder(originalShirt, folder: folderA)
        XCTAssertFalse(removedOriginal)
        XCTAssertTrue(transport.deletedItemIds.isEmpty)

        // Link from another folder must NOT be deleted when removing from folderA.
        let removedWrongFolder = await controller.removeItemFromOutfitFolder(linkInB, folder: folderA)
        XCTAssertFalse(removedWrongFolder)
        XCTAssertTrue(transport.deletedItemIds.isEmpty)

        // Valid AT_LINK inside folderA deletes ONLY the link item ID, never the original target.
        let removedLink = await controller.removeItemFromOutfitFolder(linkInA, folder: folderA)
        XCTAssertTrue(removedLink)
        XCTAssertEqual(transport.deletedItemIds, [linkInA.id])
        XCTAssertFalse(transport.deletedItemIds.contains(originalShirt.id))
    }

    func testAddItemToOutfitFolderCreatesLinkAndRejectsDuplicates() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let myOutfitsId = UUID()
        let trashId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Work", typeDefault: -1, version: 1
        )
        let trashFolder = InventoryFolderInfo(
            id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1
        )
        let existingShirt = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Blue Shirt",
            assetType: 5, description: "Cotton", assetId: UUID(), invType: 18, flags: 4
        )
        let newBoots = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Mesh Boots",
            assetType: 49, description: "Rigged", assetId: UUID(), invType: 22, flags: 0
        )
        let notecard = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Readme Note",
            assetType: 7, description: "", assetId: UUID(), invType: 7, flags: 0
        )
        let trashedHat = InventoryItemInfo(
            id: UUID(), parentId: trashId, name: "Trashed Hat",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let existingLink = InventoryItemInfo(
            id: UUID(), parentId: outfitFolder.id, name: "Blue Shirt",
            assetType: 24, description: "", assetId: existingShirt.id, invType: 18, flags: 4
        )

        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder, trashFolder],
            items: [
                rootId: [existingShirt, newBoots, notecard],
                trashId: [trashedHat],
                outfitFolder.id: [existingLink],
            ],
            loaded: [outfitFolder.id, trashId]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        // Picker eligibility filters to non-link wearables/attachments outside Trash.
        let eligibleAll = OutfitActionPolicy.eligibleItemsToAddToOutfit(snapshot: snap)
        XCTAssertEqual(eligibleAll.map(\.id), [existingShirt.id, newBoots.id])
        let eligibleFiltered = OutfitActionPolicy.eligibleItemsToAddToOutfit(snapshot: snap, query: "boots")
        XCTAssertEqual(eligibleFiltered.map(\.id), [newBoots.id])

        // Duplicate target is rejected.
        let duplicateResult = await controller.addItemToOutfitFolder(existingShirt, folder: outfitFolder)
        XCTAssertFalse(duplicateResult)
        XCTAssertEqual(transport.singleCreateLinkCallCount, 0)

        // Unsupported non-wearable/non-attachable item is rejected.
        let unsupportedResult = await controller.addItemToOutfitFolder(notecard, folder: outfitFolder)
        XCTAssertFalse(unsupportedResult)
        XCTAssertEqual(transport.singleCreateLinkCallCount, 0)

        // Eligible mesh attachment creates an AT_LINK in the target outfit folder.
        let addedResult = await controller.addItemToOutfitFolder(newBoots, folder: outfitFolder)
        XCTAssertTrue(addedResult)
        XCTAssertEqual(transport.singleCreateLinkCallCount, 1)
        XCTAssertEqual(transport.createdLinks.first?.folderId, outfitFolder.id)
        XCTAssertEqual(transport.createdLinks.first?.targetId, newBoots.id)
        XCTAssertEqual(transport.createdLinks.first?.assetType, AgentWearablesCofSyncPolicy.assetLink)
    }

    func testTakeOffOutfitFolderRespectsMandatoryBodyPartsAndRlvaLocks() async {
        let transport = MockWearablesTransport()
        transport.blockedRemoveLayers = ["pants"]

        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Layered Set", typeDefault: -1, version: 1
        )

        let shapeOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Base Shape",
            assetType: 13, description: "", assetId: UUID(), invType: 18, flags: 0
        )
        let shirtOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "T-Shirt",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let pantsOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Locked Jeans",
            assetType: 5, description: "", assetId: UUID(), invType: 18, flags: 5
        )
        let hatOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Sun Hat",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let lockedRingOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "RLVa Ring",
            assetType: 6, description: "", assetId: UUID(), invType: 6, flags: 0
        )
        transport.blockedDetachIds = [lockedRingOriginal.id]

        let cofShapeLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Base Shape",
            assetType: 24, description: "", assetId: shapeOriginal.id, invType: 18, flags: 0
        )
        let cofShirtLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "T-Shirt",
            assetType: 24, description: "", assetId: shirtOriginal.id, invType: 18, flags: 4
        )
        let cofPantsLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Locked Jeans",
            assetType: 24, description: "", assetId: pantsOriginal.id, invType: 18, flags: 5
        )
        let cofHatLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Sun Hat",
            assetType: 24, description: "", assetId: hatOriginal.id, invType: 6, flags: 0
        )
        let cofRingLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "RLVa Ring",
            assetType: 24, description: "", assetId: lockedRingOriginal.id, invType: 6, flags: 0
        )

        let folderLinks: [InventoryItemInfo] = [
            InventoryItemInfo(id: UUID(), parentId: outfitFolder.id, name: "Base Shape", assetType: 24, description: "", assetId: shapeOriginal.id, invType: 18, flags: 0),
            InventoryItemInfo(id: UUID(), parentId: outfitFolder.id, name: "T-Shirt", assetType: 24, description: "", assetId: shirtOriginal.id, invType: 18, flags: 4),
            InventoryItemInfo(id: UUID(), parentId: outfitFolder.id, name: "Locked Jeans", assetType: 24, description: "", assetId: pantsOriginal.id, invType: 18, flags: 5),
            InventoryItemInfo(id: UUID(), parentId: outfitFolder.id, name: "Sun Hat", assetType: 24, description: "", assetId: hatOriginal.id, invType: 6, flags: 0),
            InventoryItemInfo(id: UUID(), parentId: outfitFolder.id, name: "RLVa Ring", assetType: 24, description: "", assetId: lockedRingOriginal.id, invType: 6, flags: 0),
        ]

        // Intentionally leave outfitFolder.id unloaded to verify takeOffOutfitFolder fetches it.
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            myOutfitsId: myOutfitsId,
            extraFolders: [outfitFolder],
            items: [
                rootId: [shapeOriginal, shirtOriginal, pantsOriginal, hatOriginal, lockedRingOriginal],
                cofId: [cofShapeLink, cofShirtLink, cofPantsLink, cofHatLink, cofRingLink],
                outfitFolder.id: folderLinks,
            ]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 2,
            entries: [
                InboundWearableEntry(slotCode: 0, itemId: shapeOriginal.id, assetId: shapeOriginal.assetId!, name: shapeOriginal.name),
                InboundWearableEntry(slotCode: 4, itemId: shirtOriginal.id, assetId: shirtOriginal.assetId!, name: shirtOriginal.name),
                InboundWearableEntry(slotCode: 5, itemId: pantsOriginal.id, assetId: pantsOriginal.assetId!, name: pantsOriginal.name),
            ],
            inventory: snap
        )

        let ok = await controller.takeOffOutfitFolder(outfitFolder)
        XCTAssertTrue(ok)
        XCTAssertTrue(transport.fetchedFolderIds.contains(outfitFolder.id))

        // Shirt removed; Shape (mandatory) and Pants (RLVa-blocked) remain worn.
        XCTAssertNil(controller.wornBySlot[.shirt])
        XCTAssertEqual(controller.wornBySlot[.shape]?.itemId, shapeOriginal.id)
        XCTAssertEqual(controller.wornBySlot[.pants]?.itemId, pantsOriginal.id)

        // Unlocked Hat detached; RLVa-locked Ring stays attached.
        XCTAssertEqual(transport.detachedObjectIds, [hatOriginal.id])

        // COF links cleaned up only for removed Shirt and detached Hat.
        XCTAssertEqual(Set(transport.deletedItemIds), Set([cofShirtLink.id, cofHatLink.id]))

        // Wearables transmitted and appearance synced.
        XCTAssertEqual(transport.isNowWearingCalls.count, 1)
        XCTAssertEqual(transport.appearanceSyncCount, 1)
    }

    func testTakeOffOutfitFolderRespectsSupportsLiveWearablePackets() async {
        let transport = MockWearablesTransport()
        transport.supportsLiveWearablePackets = false
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Blocked", typeDefault: -1, version: 1
        )
        let (snap, _, _, _) = makeBaseSnapshot(myOutfitsId: myOutfitsId, extraFolders: [outfitFolder])
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        let ok = await controller.takeOffOutfitFolder(outfitFolder)
        XCTAssertFalse(ok)
        XCTAssertEqual(controller.lastNotice, WearablesController.liveWearablesUnavailableNotice)
        XCTAssertTrue(transport.detachedObjectIds.isEmpty)
        XCTAssertTrue(transport.deletedItemIds.isEmpty)
    }

    // MARK: - AsyncLoadState & Folder Fetch Error Propagation

    private enum StubFolderFetchError: Error {
        case networkTimeout
    }

    func testRefreshOutfitsInventoryTransitionsThroughLoadingLoadedEmptyErrorAndCancellation() async {
        let transport = MockWearablesTransport()
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Casual", typeDefault: -1, version: 1
        )
        let (populatedSnap, _, _, _) = makeBaseSnapshot(myOutfitsId: myOutfitsId, extraFolders: [outfitFolder])
        transport.currentInventorySnapshot = populatedSnap
        let controller = WearablesController(transport: transport)

        XCTAssertEqual(controller.outfitsLoadState, .idle)

        // 1. Loading -> Loaded
        var observedLoading = false
        transport.onFetchFolderStarted = { [weak controller] in
            if controller?.outfitsLoadState.kind == .loading {
                observedLoading = true
            }
        }
        await controller.refreshOutfitsInventory()
        XCTAssertTrue(observedLoading)
        XCTAssertEqual(controller.outfitsLoadState, .loaded(1))

        // 2. Empty when no saved outfits exist
        let (emptySnap, _, _, _) = makeBaseSnapshot(myOutfitsId: myOutfitsId)
        transport.currentInventorySnapshot = emptySnap
        await controller.refreshOutfitsInventory()
        XCTAssertEqual(controller.outfitsLoadState, .empty(message: nil))

        // 3. Error on non-cancellation failure
        transport.fetchFolderError = StubFolderFetchError.networkTimeout
        await controller.refreshOutfitsInventory()
        XCTAssertEqual(controller.outfitsLoadState.kind, .error)
        XCTAssertTrue(controller.outfitsLoadState.isRetryable)

        // 4. Cancellation restores prior non-loading state without error banner
        transport.fetchFolderError = nil
        transport.currentInventorySnapshot = populatedSnap
        await controller.refreshOutfitsInventory()
        XCTAssertEqual(controller.outfitsLoadState, .loaded(1))

        transport.fetchFolderError = CancellationError()
        await controller.refreshOutfitsInventory()
        XCTAssertEqual(controller.outfitsLoadState, .loaded(1))
    }

    func testWearOutfitFolderReportsFailedInsteadOfEmptyOnFetchErrorAndIgnoresCancellation() async {
        let transport = MockWearablesTransport()
        let myOutfitsId = UUID()
        let outfitFolder = InventoryFolderInfo(
            id: UUID(), parentId: myOutfitsId, name: "Evening", typeDefault: -1, version: 1
        )
        let (snap, _, _, _) = makeBaseSnapshot(myOutfitsId: myOutfitsId, extraFolders: [outfitFolder])
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        // Cancellation returns false without setting a failure banner or result.
        transport.fetchFolderError = CancellationError()
        let cancelledOk = await controller.wearOutfitFolder(outfitFolder, replace: true)
        XCTAssertFalse(cancelledOk)
        XCTAssertNil(controller.lastFolderResult)
        XCTAssertNil(controller.lastNotice)

        // Non-cancellation error sets .failed instead of .empty.
        transport.fetchFolderError = StubFolderFetchError.networkTimeout
        let failedOk = await controller.wearOutfitFolder(outfitFolder, replace: true)
        XCTAssertFalse(failedOk)
        if case .failed(let reason) = controller.lastFolderResult {
            XCTAssertTrue(reason.contains("Evening"))
        } else {
            XCTFail("Expected .failed folder result on fetch error, got \(String(describing: controller.lastFolderResult))")
        }
        XCTAssertNotNil(controller.lastNotice)
    }

    func testDetachAttachmentsHudsOnlyLeavesBodyAndClothingIntactAndSkipsRlva() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let cofId = UUID()
        let shirtOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Shirt", assetType: 5,
            description: "", assetId: UUID(), invType: 18, flags: 4
        )
        let hudUnlocked = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Radar HUD", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let hudLocked = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "RLV HUD", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let bodyHat = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Hat", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let cofShirt = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Shirt", assetType: 24,
            description: "", assetId: shirtOriginal.id, invType: 18, flags: 4
        )
        let cofHudUnlocked = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Radar HUD", assetType: 24,
            description: "", assetId: hudUnlocked.id, invType: 6, flags: 0
        )
        let cofHudLocked = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "RLV HUD", assetType: 24,
            description: "", assetId: hudLocked.id, invType: 6, flags: 0
        )
        let cofBodyHat = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Hat", assetType: 24,
            description: "", assetId: bodyHat.id, invType: 6, flags: 0
        )
        transport.deniedDetachItemIds.insert(hudLocked.id)
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            items: [
                rootId: [shirtOriginal, hudUnlocked, hudLocked, bodyHat],
                cofId: [cofShirt, cofHudUnlocked, cofHudLocked, cofBodyHat],
            ]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)
        controller.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [
                InboundWearableEntry(
                    slotCode: 4,
                    itemId: shirtOriginal.id,
                    assetId: shirtOriginal.assetId!,
                    name: shirtOriginal.name
                ),
            ],
            inventory: snap
        )

        let ok = await controller.detachAttachments([cofHudUnlocked, cofHudLocked], scope: .huds)
        XCTAssertTrue(ok)
        XCTAssertEqual(transport.detachedObjectIds, [hudUnlocked.id])
        XCTAssertEqual(transport.deletedItemIds, [cofHudUnlocked.id])
        XCTAssertEqual(transport.refreshSnapshotCount, 1)
        XCTAssertEqual(controller.wornBySlot[.shirt]?.itemId, shirtOriginal.id)
        XCTAssertEqual(controller.lastNotice, "Detached 1 HUD; 1 HUD stayed attached due to RLVa.")
    }

    func testDetachAttachmentsAllDetachesUnlockedHudAndBodyAndReportsRlva() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let cofId = UUID()
        let hudOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Dance HUD", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let bodyUnlocked = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Watch", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let bodyLocked = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Locked Collar", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let cofHud = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Dance HUD", assetType: 24,
            description: "", assetId: hudOriginal.id, invType: 6, flags: 0
        )
        let cofBodyUnlocked = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Watch", assetType: 24,
            description: "", assetId: bodyUnlocked.id, invType: 6, flags: 0
        )
        let cofBodyLocked = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Locked Collar", assetType: 24,
            description: "", assetId: bodyLocked.id, invType: 6, flags: 0
        )
        transport.deniedDetachItemIds.insert(bodyLocked.id)
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            items: [
                rootId: [hudOriginal, bodyUnlocked, bodyLocked],
                cofId: [cofHud, cofBodyUnlocked, cofBodyLocked],
            ]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        let ok = await controller.detachAttachments(
            [cofHud, cofBodyUnlocked, cofBodyLocked],
            scope: .allAttachments
        )
        XCTAssertTrue(ok)
        XCTAssertEqual(Set(transport.detachedObjectIds), Set([hudOriginal.id, bodyUnlocked.id]))
        XCTAssertEqual(Set(transport.deletedItemIds), Set([cofHud.id, cofBodyUnlocked.id]))
        XCTAssertEqual(controller.lastNotice, "Detached 2 attachments; 1 attachment stayed attached due to RLVa.")
    }

    func testMoveAttachmentReattachesToChosenPointAndRespectsRlvaDetachLock() async {
        let transport = MockWearablesTransport()
        let rootId = UUID()
        let cofId = UUID()
        let bagOriginal = InventoryItemInfo(
            id: UUID(), parentId: rootId, name: "Backpack", assetType: 6,
            description: "", assetId: UUID(), invType: 6, flags: 0
        )
        let cofBag = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Backpack", assetType: 24,
            description: "", assetId: bagOriginal.id, invType: 6, flags: 0
        )
        let (snap, _, _, _) = makeBaseSnapshot(
            rootId: rootId,
            cofId: cofId,
            items: [
                rootId: [bagOriginal],
                cofId: [cofBag],
            ]
        )
        transport.currentInventorySnapshot = snap
        let controller = WearablesController(transport: transport)

        // Blocked when RLVa locks detach on the worn item.
        transport.deniedDetachItemIds.insert(bagOriginal.id)
        let blocked = await controller.moveAttachment(cofBag, pointId: 35, add: true)
        XCTAssertFalse(blocked)
        XCTAssertTrue(transport.rezzedAttachments.isEmpty)
        XCTAssertEqual(controller.lastNotice, "Moving Backpack is restricted by RLVa")

        // Unlocked item reattaches in place to the target point with Add encoding (35 | 0x80).
        transport.deniedDetachItemIds.remove(bagOriginal.id)
        let moved = await controller.moveAttachment(cofBag, pointId: 35, add: true)
        XCTAssertTrue(moved)
        XCTAssertEqual(transport.rezzedAttachments.count, 1)
        XCTAssertEqual(transport.rezzedAttachments.first?.itemId, bagOriginal.id)
        XCTAssertEqual(transport.rezzedAttachments.first?.attachPoint, 35 | 0x80)
    }

    func testAttachmentMoveDetachPolicy1083() {
        typealias Policy = WearablesController.AttachmentMoveDetachPolicy
        // Same point (add-bit set on either side) skips the detach lock.
        XCTAssertEqual(Policy.decision(currentPointId: 35, destinationPointId: 35), .skipSamePoint)
        XCTAssertEqual(Policy.decision(currentPointId: 35 | 0x80, destinationPointId: 35), .skipSamePoint)
        XCTAssertEqual(Policy.decision(currentPointId: 35, destinationPointId: 35 | 0x80), .skipSamePoint)
        // A real move, an unknown current point, and zero/garbage points
        // all enforce the detach lock (Android 707b050b).
        XCTAssertEqual(Policy.decision(currentPointId: 35, destinationPointId: 36), .enforceDetach)
        XCTAssertEqual(Policy.decision(currentPointId: nil, destinationPointId: 35), .enforceDetach)
        XCTAssertEqual(Policy.decision(currentPointId: 0, destinationPointId: 35), .enforceDetach)
        XCTAssertEqual(Policy.decision(currentPointId: 35, destinationPointId: 0), .enforceDetach)
        XCTAssertEqual(Policy.decision(currentPointId: 0x80, destinationPointId: 0x80), .enforceDetach)
    }

    func testAttachmentPickerDestinationGate1981() {
        typealias Policy = WearablesController.AttachmentMoveDetachPolicy
        // Entry is outfit-mutation state only, never detach state
        // (Android dc7a0d1c).
        XCTAssertTrue(Policy.pickerEntryEnabled(canMutateOutfit: true))
        XCTAssertFalse(Policy.pickerEntryEnabled(canMutateOutfit: false))
        // Detach-locked: current point (add-bit either side) stays
        // enabled, every other point is gated off.
        XCTAssertTrue(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 35, canDetach: false))
        XCTAssertTrue(Policy.destinationEnabled(
            currentPointId: 35 | 0x80, destinationPointId: 35,
            canDetach: false))
        XCTAssertFalse(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 36, canDetach: false))
        // Unknown / zero current point enforces detach everywhere.
        XCTAssertFalse(Policy.destinationEnabled(
            currentPointId: nil, destinationPointId: 35, canDetach: false))
        XCTAssertFalse(Policy.destinationEnabled(
            currentPointId: 0, destinationPointId: 35, canDetach: false))
        // Unlocked: all destinations enabled.
        XCTAssertTrue(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 36, canDetach: true))
        XCTAssertTrue(Policy.destinationEnabled(
            currentPointId: nil, destinationPointId: 35, canDetach: true))
    }

    func testAdditiveDefaultPointAttachBypassesDetachLock1985() {
        typealias Policy = WearablesController.AttachmentMoveDetachPolicy
        // Only the explicit 0x80 additive form skips the
        // detach lock whatever the current point (Android
        // 0f2c8812, narrowed 46fded2d): it detaches and
        // displaces nothing.
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 0x80, add: true),
            .skipAdditiveDefault)
        XCTAssertEqual(Policy.decision(
            currentPointId: nil, destinationPointId: 0x80, add: true),
            .skipAdditiveDefault)
        XCTAssertEqual(Policy.decision(
            currentPointId: 0, destinationPointId: 0x80, add: true),
            .skipAdditiveDefault)
        // The ambiguous destination 0 / add form (no raw
        // 0x80 flag) keeps the detach check, as do a
        // replace at the default point and an additive
        // explicit-point move.
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 0, add: true),
            .enforceDetach)
        XCTAssertEqual(Policy.decision(
            currentPointId: nil, destinationPointId: 0, add: true),
            .enforceDetach)
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 0x80, add: false),
            .enforceDetach)
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 0, add: false),
            .enforceDetach)
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 36, add: true),
            .enforceDetach)
        XCTAssertEqual(Policy.decision(
            currentPointId: nil, destinationPointId: 35, add: true),
            .enforceDetach)
        // Same-point skip is unchanged; the picker verdict
        // follows the additive-default arm too.
        XCTAssertEqual(Policy.decision(
            currentPointId: 35, destinationPointId: 35, add: true),
            .skipSamePoint)
        XCTAssertTrue(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 0x80,
            canDetach: false, add: true))
        XCTAssertFalse(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 0,
            canDetach: false, add: true))
        XCTAssertFalse(Policy.destinationEnabled(
            currentPointId: 35, destinationPointId: 0,
            canDetach: false, add: false))
    }
}

final class AttachmentItemIdExpansionPolicyTests: XCTestCase {
    private func id(_ n: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, n))
    }

    func testExpandWithCofLinksMatchesAndroidVectors() {
        typealias Policy = AttachmentItemIdExpansionPolicy
        // Empty input stays empty even with links present.
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [], cofLinks: [(id(1), id(2))]),
            [])
        // No COF links passes input through in order.
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(3), id(1)], cofLinks: []),
            [id(3), id(1)])
        // Link entry in set adds its target; link target in
        // set adds the link entry.
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(1)], cofLinks: [(id(1), id(2))]),
            [id(1), id(2)])
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(2)], cofLinks: [(id(1), id(2))]),
            [id(2), id(1)])
        // Non-link entries (nil target) never expand.
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(1), id(2)],
                cofLinks: [(id(1), nil), (id(3), nil)]),
            [id(1), id(2)])
        // Unrelated links ignored; matches dedupe.
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(1), id(2)],
                cofLinks: [(id(1), id(2)), (id(1), id(2)), (id(8), id(9))]),
            [id(1), id(2)])
        // Single pass: an id added by expansion does not
        // trigger its own link (Android verbatim).
        XCTAssertEqual(
            Policy.expandWithCofLinks(
                itemIds: [id(1)],
                cofLinks: [(id(1), id(2)), (id(2), id(3))]),
            [id(1), id(2)])
    }
}
