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
            if fetchFolderDelayNs > 0 {
                try? await Task.sleep(nanoseconds: fetchFolderDelayNs)
            }
            fetchedFolderIds.append(id)
        }

        func createInventoryFolder(parentId: UUID, name: String) async throws -> UUID {
            if createFolderDelayNs > 0 {
                try? await Task.sleep(nanoseconds: createFolderDelayNs)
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
            if createLinksDelayNs > 0 {
                try await Task.sleep(nanoseconds: createLinksDelayNs)
            }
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
                try? await Task.sleep(nanoseconds: deleteDelayNs)
            }
            deletedItemIds.append(itemId)
            return true
        }

        func refreshInventorySnapshot() async -> InventorySnapshot {
            currentInventorySnapshot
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
            try? await Task.sleep(nanoseconds: 5_000_000)
            await tracker.leave()
            return true
        }
        async let r2 = coordinator.takeOffStaleCleanup(cofItems: cofItems, removedItemId: id2) { id in
            await tracker.enter(id)
            try? await Task.sleep(nanoseconds: 5_000_000)
            await tracker.leave()
            return true
        }
        async let r3 = coordinator.takeOffStaleCleanup(cofItems: cofItems, removedItemId: id3) { id in
            await tracker.enter(id)
            try? await Task.sleep(nanoseconds: 5_000_000)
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
            try? await Task.sleep(nanoseconds: 5_000_000)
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
            try? await Task.sleep(nanoseconds: 5_000_000)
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
}
