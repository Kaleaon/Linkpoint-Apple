// WorldToolsAndMuteListTests.swift — Unit tests for phased `linkpoint_base`
// runtime-capability-gated world tools across Slices 1, 2, and 3:
// - Slice 1: LinkpointBaseCapabilities, AreaSearchFilter, CommerceInventoryStore
//   object inspection, task inventory, purchase/delete, Quick Unpacker safety,
//   and notecard creation/editing.
// - Slice 2: GroupMembership powers, ParcelSnapshot revision/estateOwnerId,
//   per-action ParcelAdminGatingPolicy enforcement, and ParcelSaveSyncWait.
// - Slice 3: MuteListPolicy validation/sorting/filtering, SocialChatStore
//   capability-gated mute list sync, and local AssetBlacklistStore lifecycle.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldToolsAndMuteListTests: XCTestCase {
    // MARK: - Capability Gating

    func testLinkpointBaseCapabilitiesSliceReadiness() {
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice1Objects)
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice1Unpack)
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice2ParcelAdmin)
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice3MuteList)

        XCTAssertTrue(LinkpointBaseCapabilities.all.supportsSlice1Objects)
        XCTAssertTrue(LinkpointBaseCapabilities.all.supportsSlice1Unpack)
        XCTAssertTrue(LinkpointBaseCapabilities.all.supportsSlice2ParcelAdmin)
        XCTAssertTrue(LinkpointBaseCapabilities.all.supportsSlice3MuteList)

        let partialUnpack = LinkpointBaseCapabilities(
            objectProperties: true,
            taskInventory: true,
            copyTaskInventory: true,
            deleteObject: false
        )
        XCTAssertTrue(partialUnpack.supportsSlice1Objects)
        XCTAssertTrue(partialUnpack.supportsSlice1Unpack)
        XCTAssertFalse(partialUnpack.supportsSlice2ParcelAdmin)
        XCTAssertFalse(partialUnpack.supportsSlice3MuteList)
    }

    // MARK: - Slice 1: Area Search & CommerceInventoryStore

    func testAreaSearchFilterMatchesMetadataKindSaleAndDistance() {
        let avatar = TextModeObject(
            localId: 10,
            fullId: UUID(),
            posX: 128,
            posY: 128,
            posZ: 25,
            isAvatar: true,
            name: "Alex Resident",
            ownerName: "Alex Resident",
            saleType: 0,
            salePrice: 0
        )
        let forSaleBox = TextModeObject(
            localId: 20,
            fullId: UUID(),
            posX: 130,
            posY: 128,
            posZ: 25,
            isAvatar: false,
            name: "Vintage Lamp Box",
            descriptionText: "Copyable warm lamp",
            creatorName: "Builder One",
            ownerName: "Merchant Two",
            saleType: 2,
            salePrice: 75
        )
        let farPrim = TextModeObject(
            localId: 30,
            fullId: UUID(),
            posX: 250,
            posY: 250,
            posZ: 25,
            isAvatar: false,
            name: "Distant Sign",
            saleType: 0,
            salePrice: 0
        )
        let objects = [avatar, forSaleBox, farPrim]

        let avatarsOnly = AreaSearchFilter(kind: .avatars).apply(to: objects, agentPosition: (128, 128, 25))
        XCTAssertEqual(avatarsOnly.map(\.localId), [10])

        let saleMatches = AreaSearchFilter(query: "lamp", kind: .objects, forSaleOnly: true, maxDistanceMeters: 20)
            .apply(to: objects, agentPosition: (128, 128, 25))
        XCTAssertEqual(saleMatches.map(\.localId), [20])

        let creatorMatches = AreaSearchFilter(query: "builder one", kind: .objects)
            .apply(to: objects, agentPosition: (128, 128, 25))
        XCTAssertEqual(creatorMatches.map(\.localId), [20])

        let distanceFiltered = AreaSearchFilter(kind: .objects, maxDistanceMeters: 50)
            .apply(to: objects, agentPosition: (128, 128, 25))
        XCTAssertEqual(distanceFiltered.map(\.localId), [20])
    }

    @MainActor
    func testCommerceStoreSlice1FallsBackHonestlyWhenCapabilitiesDisabled() async {
        let store = CommerceInventoryStore()
        store.setActiveSession(true)
        store.updateBaseCapabilities(.none)

        let inspected = await store.inspectObject(localId: 42)
        XCTAssertNil(inspected)

        let removed = await store.removeTaskInventoryItem(localId: 42, itemId: UUID())
        XCTAssertFalse(removed)

        let deleted = await store.deleteObject(localId: 42)
        XCTAssertFalse(deleted)

        let buyResult = await store.buyObject(localId: 42, saleType: 2, salePrice: 50)
        if case .failed(let message) = buyResult {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected .failed when buyObject capability is disabled, got \(buyResult)")
        }

        do {
            try await store.createNotecard(folderId: UUID(), name: "Notes", body: "Hello")
            XCTFail("Expected notecardSaveUnavailable when notecardWrite capability is disabled")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .notecardSaveUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testQuickUnpackerNeverDeletesTempBoxWhenCopyConfirmationIsZero() async {
        let store = CommerceInventoryStore()
        store.setActiveSession(true)
        store.updateBaseCapabilities(.all)

        let boxItem = InventoryItemInfo(
            itemId: UUID(),
            parentId: UUID(),
            name: "Starter Outfit Box",
            assetType: 6,
            invType: 6,
            assetId: UUID(),
            descriptionText: "",
            flags: 0,
            creationDate: 0
        )

        var deleteCalled = false
        store.onRezInventoryItem = { _ in 9001 }
        store.onRequestTaskInventory = { _ in
            [
                TaskInventoryItem(
                    itemId: UUID(),
                    name: "Jacket",
                    assetType: 5,
                    invType: 18,
                    creatorId: UUID(),
                    ownerId: UUID(),
                    permissions: 0,
                    descriptionText: ""
                ),
            ]
        }
        store.onCopyTaskInventoryToFolder = { _, _, _ in 0 }
        store.onDeleteObject = { _ in
            deleteCalled = true
            return true
        }

        await store.unpackBoxItemAsync(item: boxItem)

        XCTAssertFalse(deleteCalled, "Temporary rezzed box MUST NOT be deleted when copy confirmation returns 0")
        if case .unconfirmed(let name, let folderName, let localId) = store.unpackProgress {
            XCTAssertEqual(name, "Starter Outfit Box")
            XCTAssertFalse(folderName.isEmpty)
            XCTAssertEqual(localId, 9001)
        } else {
            XCTFail("Expected .unconfirmed state when confirmed count is 0, got \(store.unpackProgress)")
        }
    }

    @MainActor
    func testQuickUnpackerDeletesTempBoxWhenCopyConfirmed() async {
        let store = CommerceInventoryStore()
        store.setActiveSession(true)
        store.updateBaseCapabilities(.all)

        let boxItem = InventoryItemInfo(
            itemId: UUID(),
            parentId: UUID(),
            name: "Verified Outfit Box",
            assetType: 6,
            invType: 6,
            assetId: UUID(),
            descriptionText: "",
            flags: 0,
            creationDate: 0
        )

        var deletedLocalId: Int64?
        store.onRezInventoryItem = { _ in 9002 }
        store.onRequestTaskInventory = { _ in
            [
                TaskInventoryItem(
                    itemId: UUID(),
                    name: "Boots",
                    assetType: 5,
                    invType: 18,
                    creatorId: UUID(),
                    ownerId: UUID(),
                    permissions: 0,
                    descriptionText: ""
                ),
            ]
        }
        store.onCopyTaskInventoryToFolder = { _, _, _ in 1 }
        store.onDeleteObject = { localId in
            deletedLocalId = localId
            return true
        }

        await store.unpackBoxItemAsync(item: boxItem)

        XCTAssertEqual(deletedLocalId, 9002)
        if case .done(let name, _, let copiedCount) = store.unpackProgress {
            XCTAssertEqual(name, "Verified Outfit Box")
            XCTAssertEqual(copiedCount, 1)
        } else {
            XCTFail("Expected .done state when copy confirmed, got \(store.unpackProgress)")
        }
    }

    // MARK: - Slice 2: Parcel Administration & Gating

    func testGroupMembershipPowersMapIntoParcelAdminGroup() {
        let groupId = UUID()
        let membership = GroupMembership(
            groupId: groupId,
            name: "Builders Guild",
            title: "Officer",
            powers: ParcelAdminGroupPowers.landChangeIdentity | ParcelAdminGroupPowers.landReturnGroupOwned
        )
        let adminGroup = membership.parcelAdminGroup
        XCTAssertEqual(adminGroup.id, groupId)
        XCTAssertEqual(
            adminGroup.powers,
            ParcelAdminGroupPowers.landChangeIdentity | ParcelAdminGroupPowers.landReturnGroupOwned
        )
    }

    @MainActor
    func testTeleportStoreEnforcesPerActionParcelAdminPolicyAndSyncWait() async {
        let store = TeleportStore()
        store.setActiveSession(true)
        store.parcelSaveWaitTimeoutSeconds = 0.05
        store.parcelSaveWaitPollIntervalNs = 5_000_000
        store.setParcelCapabilities(.all)

        let groupId = UUID()
        let selfId = UUID()
        let snapshot = ParcelSnapshot(
            localId: 7,
            name: "Sandbox",
            descriptionText: "Old desc",
            ownerId: groupId,
            isGroupOwned: true,
            groupId: groupId,
            areaSqm: 1024,
            primCount: 10,
            maxPrims: 351,
            flags: 0,
            revision: 1
        )
        store.updateParcelSnapshot(snapshot)

        // Member ONLY has landChangeIdentity power — NOT manageAllowed/manageBanned or returnObjects.
        let identityOnlyGroup = ParcelAdminGroup(
            id: groupId,
            powers: ParcelAdminGroupPowers.landChangeIdentity
        )

        var accessMutationCalled = false
        store.onUpdateParcelAccessList = { _, _, _ in
            accessMutationCalled = true
            return true
        }
        let accessOk = await store.updateParcelAccessList(
            isBanList: true,
            entries: [],
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertFalse(accessOk, "Single group-power bit must NOT grant access-list mutation")
        XCTAssertFalse(accessMutationCalled)

        var returnCalled = false
        store.onReturnParcelObjects = { _, _ in
            returnCalled = true
            return true
        }
        let returnOk = await store.returnParcelObjects(
            kind: .others,
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertFalse(returnOk, "Single group-power bit must NOT grant object return")
        XCTAssertFalse(returnCalled)

        // Changing media without changeMedia power must also fail.
        let mediaDraft = ParcelPropertyUpdateDraft(
            name: "Sandbox",
            descriptionText: "Old desc",
            musicUrl: "https://example.com/stream",
            mediaUrl: "",
            flags: 0
        )
        let mediaOutcome = await store.updateParcelProperties(
            draft: mediaDraft,
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertEqual(mediaOutcome, .notAuthorized)

        // Editing identity IS authorized, and incrementing parcelRevision confirms via ParcelSaveSyncWait.
        let identityDraft = ParcelPropertyUpdateDraft(
            name: "Updated Sandbox",
            descriptionText: "New desc",
            musicUrl: "",
            mediaUrl: "",
            flags: 0
        )
        store.onUpdateParcelProperties = { _, _ in
            Task { @MainActor in
                var updated = snapshot
                updated.name = "Updated Sandbox"
                updated.revision = 2
                store.updateParcelSnapshot(updated)
            }
            return true
        }
        let identityOutcome = await store.updateParcelProperties(
            draft: identityDraft,
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertEqual(identityOutcome, .confirmed)
    }

    // MARK: - Slice 3: Moderation, Mute List & Asset Blacklist

    func testMuteListPolicyValidatesDeduplicatesSortsAndFilters() {
        let idA = UUID()
        let idB = UUID()

        XCTAssertFalse(MuteListPolicy.isValidEntry(id: MuteListPolicy.zeroUUID, name: "   ", type: .resident))
        XCTAssertFalse(MuteListPolicy.isValidEntry(id: idA, name: "Self", type: .resident, selfAvatarId: idA))
        XCTAssertTrue(MuteListPolicy.isValidEntry(id: idA, name: "Griefer Resident", type: .resident))
        XCTAssertTrue(MuteListPolicy.isValidEntry(id: MuteListPolicy.zeroUUID, name: "Spammer", type: .byName))

        let entries = [
            MuteEntry(id: idB, name: "Zeta Object", type: .object),
            MuteEntry(id: idA, name: "Alpha Resident", type: .resident),
            MuteEntry(id: idA, name: "Alpha Resident", type: .resident),
        ]
        let normalized = MuteListPolicy.normalized(entries)
        XCTAssertEqual(normalized.count, 2)
        XCTAssertEqual(normalized.map(\.name), ["Alpha Resident", "Zeta Object"])

        let filtered = MuteListPolicy.filtered(normalized, query: "zeta", typeFilter: .object)
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.id, idB)
    }

    @MainActor
    func testSocialChatStoreMuteListAndAssetBlacklistLifecycle() async {
        let store = SocialChatStore()
        store.setActiveSession(true)

        // Capability disabled -> honest pending status and no mutation.
        store.setMuteCapabilities(.none)
        let gatedAdd = await store.addMuteEntry(id: UUID(), name: "Blocked User", type: .resident)
        XCTAssertFalse(gatedAdd)
        XCTAssertNotNil(store.muteListStatusMessage)

        // Capability enabled -> live sync add/remove.
        store.setMuteCapabilities(.all)
        let targetId = UUID()
        store.onAddMuteEntry = { _ in true }
        store.onRemoveMuteEntry = { _ in true }

        let added = await store.addMuteEntry(id: targetId, name: "Blocked User", type: .resident)
        XCTAssertTrue(added)
        XCTAssertEqual(store.muteList.count, 1)

        if let entry = store.muteList.first {
            let removed = await store.removeMuteEntry(entry)
            XCTAssertTrue(removed)
            XCTAssertTrue(store.muteList.isEmpty)
        }

        // Local Asset Blacklist: temporary clears on region change, permanent survives.
        let tempId = UUID()
        let permId = UUID()
        let tempEntry = AssetBlacklistEntry(
            id: tempId,
            name: "Lag Cube",
            type: .object,
            regionName: "Sandbox",
            timestampMs: 1_000
        )
        let permEntry = AssetBlacklistEntry(
            id: permId,
            name: "Noisy Particle",
            type: .object,
            regionName: "Sandbox",
            timestampMs: 2_000
        )
        XCTAssertTrue(store.addAssetBlacklistEntry(tempEntry, permanent: false))
        XCTAssertTrue(store.addAssetBlacklistEntry(permEntry, permanent: true))
        XCTAssertEqual(store.assetBlacklistSnapshot.temporaryEntries.count, 1)
        XCTAssertEqual(store.assetBlacklistSnapshot.permanentEntries.count, 1)

        store.handleRegionChangedForBlacklist()
        XCTAssertTrue(store.assetBlacklistSnapshot.temporaryEntries.isEmpty)
        XCTAssertEqual(store.assetBlacklistSnapshot.permanentEntries.count, 1)
        XCTAssertTrue(store.assetBlacklistSnapshot.isPermanent(permId))
    }
}
