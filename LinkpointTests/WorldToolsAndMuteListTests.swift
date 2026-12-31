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
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice1Unpack)
        XCTAssertFalse(LinkpointBaseCapabilities.none.supportsSlice2AnyParcelMutation)
        XCTAssertFalse(LinkpointBaseCapabilities.none.muteListSync)
        // Cycle 610 origin fix: derender defaults fail-closed,
        // so `.none` and a bare init report no capability.
        XCTAssertFalse(LinkpointBaseCapabilities.none.localAssetDerender)
        XCTAssertFalse(LinkpointBaseCapabilities().localAssetDerender)

        XCTAssertTrue(LinkpointBaseCapabilities.allLive.supportsSlice1Unpack)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.supportsSlice2AnyParcelMutation)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.muteListSync)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.localAssetDerender)

        let partialUnpack = LinkpointBaseCapabilities(
            objectProperties: true,
            taskInventory: true,
            deleteObject: false
        )
        XCTAssertTrue(partialUnpack.objectProperties)
        XCTAssertFalse(partialUnpack.supportsSlice1Unpack)
        XCTAssertFalse(partialUnpack.supportsSlice2AnyParcelMutation)
        XCTAssertFalse(partialUnpack.muteListSync)
    }

    // MARK: - Slice 1: Area Search & CommerceInventoryStore

    func testAreaSearchFilterMatchesMetadataKindAndSale() {
        let avatarId = UUID()
        let boxId = UUID()
        let avatarMeta = WorldObjectMetadata(
            localId: 10,
            fullId: avatarId,
            name: "Alex Resident",
            ownerName: "Alex Resident",
            isAvatar: true
        )
        let boxMeta = WorldObjectMetadata(
            localId: 20,
            fullId: boxId,
            name: "Vintage Lamp Box",
            descriptionText: "Copyable warm lamp",
            creatorName: "Builder One",
            ownerName: "Merchant Two",
            saleType: 2,
            salePrice: 75
        )

        XCTAssertTrue(AreaSearchFilter.matches(
            query: "",
            kind: .avatars,
            forSaleOnly: false,
            localId: 10,
            fullId: avatarId.uuidString,
            isAvatar: true,
            isAnimeshRoot: false,
            metadata: avatarMeta
        ))
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            kind: .avatars,
            forSaleOnly: false,
            localId: 20,
            fullId: boxId.uuidString,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: boxMeta
        ))
        XCTAssertTrue(AreaSearchFilter.matches(
            query: "lamp",
            kind: .objects,
            forSaleOnly: true,
            localId: 20,
            fullId: boxId.uuidString,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: boxMeta
        ))
        XCTAssertTrue(AreaSearchFilter.matches(
            query: "builder one",
            kind: .objects,
            forSaleOnly: false,
            localId: 20,
            fullId: boxId.uuidString,
            isAvatar: false,
            isAnimeshRoot: false,
            metadata: boxMeta
        ))
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "",
            kind: .objects,
            forSaleOnly: true,
            localId: 10,
            fullId: avatarId.uuidString,
            isAvatar: true,
            isAnimeshRoot: false,
            metadata: avatarMeta
        ))
    }

    // Cycle 610 origin fix: invalid sale types are never
    // for-sale, and area-search kind words match whole-token
    // only (no reverse-substring "a" -> avatar matches).
    func testInvalidSaleTypeAndKindSubstringFailClosed() {
        for saleType in [1, 2, 3] {
            XCTAssertTrue(
                WorldObjectMetadata(localId: 1, saleType: saleType).isForSale,
                "saleType \(saleType) should be for sale"
            )
        }
        for saleType in [0, 4, 99, -1] {
            let metadata = WorldObjectMetadata(localId: 1, saleType: saleType)
            XCTAssertFalse(metadata.isForSale, "saleType \(saleType)")
            XCTAssertEqual(metadata.saleTypeLabel, "Not for Sale")
        }

        let invalidSale = WorldObjectMetadata(
            localId: 987654, name: "Zqx", saleType: 4, salePrice: 10
        )
        XCTAssertFalse(AreaSearchFilter.matches(
            query: "zqx", kind: .objects, forSaleOnly: true,
            localId: 987654, fullId: nil, isAvatar: false,
            isAnimeshRoot: false, metadata: invalidSale
        ))

        func kindMatch(
            _ query: String, isAvatar: Bool, isAnimeshRoot: Bool
        ) -> Bool {
            AreaSearchFilter.matches(
                query: query, kind: .all, forSaleOnly: false,
                localId: 987654, fullId: nil, isAvatar: isAvatar,
                isAnimeshRoot: isAnimeshRoot,
                metadata: WorldObjectMetadata(
                    localId: 987654, name: "Zqx",
                    isAvatar: isAvatar, isAnimeshRoot: isAnimeshRoot
                )
            )
        }
        XCTAssertFalse(kindMatch("a", isAvatar: true, isAnimeshRoot: false))
        XCTAssertFalse(kindMatch("ava", isAvatar: true, isAnimeshRoot: false))
        XCTAssertTrue(kindMatch("avatar", isAvatar: true, isAnimeshRoot: false))
        XCTAssertTrue(kindMatch(" Avatar ", isAvatar: true, isAnimeshRoot: false))
        XCTAssertFalse(kindMatch("ani", isAvatar: false, isAnimeshRoot: true))
        XCTAssertTrue(kindMatch("animesh", isAvatar: false, isAnimeshRoot: true))
        XCTAssertFalse(kindMatch("obj", isAvatar: false, isAnimeshRoot: false))
        XCTAssertTrue(kindMatch("object", isAvatar: false, isAnimeshRoot: false))
        XCTAssertFalse(kindMatch("avatar", isAvatar: false, isAnimeshRoot: false))
    }

    @MainActor
    func testCommerceStoreSlice1FallsBackHonestlyWhenCapabilitiesDisabled() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID())
        store.applyBaseCapabilities(.none)

        let inspected = await store.inspectObject(localId: 42)
        XCTAssertNil(inspected)

        let removed = await store.removeTaskInventoryItem(localId: 42, itemId: UUID())
        XCTAssertFalse(removed)

        let deleted = await store.deleteObject(localId: 42)
        XCTAssertFalse(deleted)

        let buyResult = await store.buyObject(localId: 42, saleType: 2, salePrice: 50)
        if case .invalidSale(let message) = buyResult {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected .invalidSale when buyObject capability is disabled, got \(buyResult)")
        }
    }

    @MainActor
    func testQuickUnpackerNeverDeletesTempBoxWhenCopyConfirmationIsZero() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID())
        store.applyBaseCapabilities(.allLive)
        store.unpackTiming = UnpackTimingConfig(
            rezPollIntervalMs: 1,
            rezTimeoutMs: 50,
            taskInventoryPollIntervalMs: 1,
            taskInventoryTimeoutMs: 50,
            copySpacingMs: 0,
            verifyPollMs: 1,
            verifyDeadlineMs: 10
        )

        let rootId = UUID()
        let destFolderId = UUID()
        let boxItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Starter Outfit Box",
            assetType: 6,
            description: "",
            assetId: UUID(),
            invType: 6,
            flags: 0,
            creatorId: UUID(),
            ownerId: UUID(),
            groupId: UUID(),
            groupOwned: false,
            baseMask: 0,
            ownerMask: 0,
            groupMask: 0,
            everyoneMask: 0,
            nextOwnerMask: 0,
            saleType: 0,
            salePrice: 0,
            creationDate: 0
        )
        store.applyInventorySnapshot(InventorySnapshot(rootId: rootId, folders: [:], items: [:], loaded: [rootId]))

        var rezzed = false
        var deleteCalled = false
        store.onRezInventoryItem = { _, _, completion in
            rezzed = true
            completion(nil)
        }
        store.onRezzedObjectCandidates = {
            rezzed ? [RezzedObjectCandidate(localId: 9001, parentId: 0, isAvatar: false, name: "Starter Outfit Box")] : []
        }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in
            [TaskInventoryEntry(id: UUID(), name: "Jacket", assetType: 5, canCopy: true, isScript: false)]
        }
        store.onCreateInventoryFolderReturningId = { _, _, completion in
            completion(destFolderId, nil)
        }
        store.onCopyTaskInventoryToFolder = { _, _, _ in true }
        store.onDeleteObject = { _, _ in
            deleteCalled = true
            return true
        }

        await store.unpackBoxItemAsync(item: boxItem)

        XCTAssertFalse(deleteCalled, "Temporary rezzed box MUST NOT be deleted when copy confirmation returns 0")
        if case .unconfirmed(let name, let reason, let localId) = store.unpackProgress {
            XCTAssertEqual(name, "Starter Outfit Box")
            XCTAssertFalse(reason.isEmpty)
            XCTAssertEqual(localId, 9001)
        } else {
            XCTFail("Expected .unconfirmed state when confirmed count is 0, got \(store.unpackProgress)")
        }
    }

    @MainActor
    func testQuickUnpackerDeletesTempBoxWhenCopyConfirmed() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID())
        store.applyBaseCapabilities(.allLive)
        store.unpackTiming = UnpackTimingConfig(
            rezPollIntervalMs: 1,
            rezTimeoutMs: 50,
            taskInventoryPollIntervalMs: 1,
            taskInventoryTimeoutMs: 50,
            copySpacingMs: 0,
            verifyPollMs: 1,
            verifyDeadlineMs: 10
        )

        let rootId = UUID()
        let destFolderId = UUID()
        let deliveredItem = InventoryItemInfo(
            id: UUID(),
            parentId: destFolderId,
            name: "Boots",
            assetType: 5,
            description: "",
            assetId: UUID(),
            invType: 18,
            flags: 0,
            creatorId: UUID(),
            ownerId: UUID(),
            groupId: UUID(),
            groupOwned: false,
            baseMask: 0,
            ownerMask: 0,
            groupMask: 0,
            everyoneMask: 0,
            nextOwnerMask: 0,
            saleType: 0,
            salePrice: 0,
            creationDate: 0
        )
        let boxItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Verified Outfit Box",
            assetType: 6,
            description: "",
            assetId: UUID(),
            invType: 6,
            flags: 0,
            creatorId: UUID(),
            ownerId: UUID(),
            groupId: UUID(),
            groupOwned: false,
            baseMask: 0,
            ownerMask: 0,
            groupMask: 0,
            everyoneMask: 0,
            nextOwnerMask: 0,
            saleType: 0,
            salePrice: 0,
            creationDate: 0
        )
        store.applyInventorySnapshot(InventorySnapshot(rootId: rootId, folders: [:], items: [:], loaded: [rootId]))

        var rezzed = false
        var deletedLocalId: Int64?
        store.onRezInventoryItem = { _, _, completion in
            rezzed = true
            completion(nil)
        }
        store.onRezzedObjectCandidates = {
            rezzed ? [RezzedObjectCandidate(localId: 9002, parentId: 0, isAvatar: false, name: "Verified Outfit Box")] : []
        }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in
            [TaskInventoryEntry(id: UUID(), name: "Boots", assetType: 5, canCopy: true, isScript: false)]
        }
        store.onCreateInventoryFolderReturningId = { _, _, completion in
            completion(destFolderId, nil)
        }
        store.onCopyTaskInventoryToFolder = { _, _, _ in
            store.applyInventorySnapshot(InventorySnapshot(
                rootId: rootId,
                folders: [:],
                items: [destFolderId: [deliveredItem]],
                loaded: [rootId, destFolderId]
            ))
            return true
        }
        store.onDeleteObject = { localId, _ in
            deletedLocalId = localId
            return true
        }

        await store.unpackBoxItemAsync(item: boxItem)

        XCTAssertEqual(deletedLocalId, 9002)
        if case .done(let name, let summary) = store.unpackProgress {
            XCTAssertEqual(name, "Verified Outfit Box")
            XCTAssertEqual(summary, SafeUnpackPolicy.verifiedSummary(
                confirmed: 1, copied: 1, boxName: "Verified Outfit Box"
            ))
        } else {
            XCTFail("Expected .done state when copy confirmed, got \(store.unpackProgress)")
        }
    }

    // MARK: - Slice 2: Parcel Administration & Gating

    func testGroupMembershipPowersMapIntoParcelAdminGroup() {
        let groupId = UUID()
        let membership = GroupMembership(
            id: groupId,
            name: "Builders Guild",
            acceptNotices: true,
            powers: ParcelGroupPowers.landChangeIdentity.rawValue
                | ParcelGroupPowers.landReturnGroupOwned.rawValue
        )
        let adminGroup = membership.parcelAdminGroup
        XCTAssertEqual(adminGroup.id, groupId)
        XCTAssertEqual(
            adminGroup.powers,
            ParcelGroupPowers.landChangeIdentity.rawValue
                | ParcelGroupPowers.landReturnGroupOwned.rawValue
        )
    }

    @MainActor
    func testTeleportStoreEnforcesPerActionParcelAdminPolicyAndSyncWait() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "sl", name: "Test Resident")
        // Generous wait: confirmation arrives via an async MainActor
        // Task in the handler below; a 50 ms budget raced it under
        // simulator load and flaked the .confirmed assert.
        store.parcelSaveWaitTimeoutSeconds = 2.0
        store.parcelSaveWaitPollIntervalNs = 5_000_000
        store.applyParcelCapabilities(.allLive)

        let groupId = UUID()
        let selfId = UUID()
        let snapshot = ParcelSnapshot(
            localId: 7,
            name: "Sandbox",
            descriptionText: "Old desc",
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true,
            area: 1024,
            flags: 0,
            maxPrims: 351,
            totalPrims: 10,
            revision: 1
        )
        store.applyParcelInfo(snapshot)

        // Member ONLY has landChangeIdentity power — NOT manageAllowed/manageBanned or returnObjects.
        let identityOnlyGroup = ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landChangeIdentity.rawValue
        )

        var accessMutationCalled = false
        store.updateParcelAccessListHandler = { _, _ in
            accessMutationCalled = true
            return .sent
        }
        let accessOk = await store.updateParcelAccessList(
            isBanList: true,
            entries: [],
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertFalse(accessOk, "Single group-power bit must NOT grant access-list mutation")
        XCTAssertFalse(accessMutationCalled)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.notAuthorizedMessage)

        var returnCalled = false
        store.returnParcelObjectsHandler = { _, _ in
            returnCalled = true
            return .sent
        }
        let returnOk = await store.returnParcelObjects(
            kind: .others,
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertFalse(returnOk, "Single group-power bit must NOT grant object return")
        XCTAssertFalse(returnCalled)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.notAuthorizedMessage)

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
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.notAuthorizedMessage)

        // Editing identity IS authorized, and incrementing parcelPropertiesRevision confirms via ParcelSaveSyncWait.
        let identityDraft = ParcelPropertyUpdateDraft(
            name: "Updated Sandbox",
            descriptionText: "New desc",
            musicUrl: "",
            mediaUrl: "",
            flags: 0
        )
        var capturedRequest: ParcelPropertiesUpdateRequest?
        store.saveParcelPropertiesHandler = { request, _ in
            capturedRequest = request
            Task { @MainActor in
                let updated = ParcelSnapshot(
                    localId: 7,
                    name: "Updated Sandbox",
                    descriptionText: "New desc",
                    ownerId: groupId,
                    groupId: groupId,
                    isGroupOwned: true,
                    area: 1024,
                    flags: 0,
                    maxPrims: 351,
                    totalPrims: 10,
                    revision: 2
                )
                store.applyParcelInfo(updated)
            }
            return .sent
        }
        let identityOutcome = await store.updateParcelProperties(
            draft: identityDraft,
            selfId: selfId,
            groups: [identityOnlyGroup]
        )
        XCTAssertEqual(identityOutcome, .confirmed)
        XCTAssertEqual(capturedRequest?.parcelLocalId, 7)
        XCTAssertEqual(capturedRequest?.name, "Updated Sandbox")
        XCTAssertEqual(capturedRequest?.requiredAction, .editIdentity)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.savedMessage)
        XCTAssertFalse(store.parcelAdminSaving)
    }

    @MainActor
    func testTeleportStoreParcelAdminAuthorizedDispatchCapabilityOffDisconnectedAndTimeout() async {
        let store = TeleportStore()
        store.parcelSaveWaitTimeoutSeconds = 0.04
        store.parcelSaveWaitPollIntervalNs = 5_000_000

        let ownerId = UUID()
        let bannedResidentId = UUID()
        let snapshot = ParcelSnapshot(
            localId: 12,
            name: "Home Parcel",
            descriptionText: "Welcome",
            ownerId: ownerId,
            groupId: nil,
            isGroupOwned: false,
            area: 512,
            flags: 0,
            maxPrims: 175,
            totalPrims: 5,
            revision: 1
        )
        store.applyParcelInfo(snapshot)

        let draft = ParcelPropertyUpdateDraft(
            name: "Renamed Parcel",
            descriptionText: "Welcome",
            musicUrl: "https://radio.example.org/live",
            mediaUrl: "",
            flags: 1
        )

        // 1. Disconnected session distinguishes clearly from permission errors.
        let disconnectedProp = await store.updateParcelProperties(draft: draft, selfId: ownerId, groups: [])
        XCTAssertEqual(disconnectedProp, .notAuthorized)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Not connected to grid.")

        let disconnectedAccess = await store.updateParcelAccessList(
            isBanList: true,
            entries: [ParcelAccessEntry(id: bannedResidentId, name: "Griefer")],
            selfId: ownerId,
            groups: []
        )
        XCTAssertFalse(disconnectedAccess)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Not connected to grid.")

        let disconnectedReturn = await store.returnParcelObjects(kind: .others, selfId: ownerId, groups: [])
        XCTAssertFalse(disconnectedReturn)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Not connected to grid.")

        // 2. Connected, but capabilities are disabled -> fails closed with unsupported status.
        store.bindSession(gridKey: "sl", name: "Owner Resident")
        store.applyParcelCapabilities(.none)
        var propDispatched = 0
        var accessDispatched = 0
        var returnDispatched = 0
        store.saveParcelPropertiesHandler = { _, _ in
            propDispatched += 1
            return .sent
        }
        store.updateParcelAccessListHandler = { _, _ in
            accessDispatched += 1
            return .sent
        }
        store.returnParcelObjectsHandler = { _, _ in
            returnDispatched += 1
            return .sent
        }

        let capOffProp = await store.updateParcelProperties(draft: draft, selfId: ownerId, groups: [])
        XCTAssertEqual(capOffProp, .notAuthorized)
        XCTAssertEqual(propDispatched, 0)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Parcel property updates are not supported by this linkpoint-base build.")

        let capOffAccess = await store.updateParcelAccessList(
            isBanList: true,
            entries: [ParcelAccessEntry(id: bannedResidentId, name: "Griefer")],
            selfId: ownerId,
            groups: []
        )
        XCTAssertFalse(capOffAccess)
        XCTAssertEqual(accessDispatched, 0)
        XCTAssertTrue(store.parcelBanList.isEmpty)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Parcel access-list updates are not supported by this linkpoint-base build.")

        let capOffReturn = await store.returnParcelObjects(kind: .group, selfId: ownerId, groups: [])
        XCTAssertFalse(capOffReturn)
        XCTAssertEqual(returnDispatched, 0)
        XCTAssertEqual(store.parcelAdminStatusMessage, "Parcel object returns are not supported by this linkpoint-base build.")

        // 3. Capabilities enabled -> authorized access-list update & object return dispatch cleanly.
        store.applyParcelCapabilities(.allLive)
        var lastAccessReq: ParcelAccessListUpdateRequest?
        var lastReturnReq: ParcelReturnObjectsRequest?
        store.updateParcelAccessListHandler = { req, _ in
            accessDispatched += 1
            lastAccessReq = req
            return .sent
        }
        store.returnParcelObjectsHandler = { req, _ in
            returnDispatched += 1
            lastReturnReq = req
            return .sent
        }

        let banEntries = [ParcelAccessEntry(id: bannedResidentId, name: "Griefer")]
        let accessSent = await store.updateParcelAccessList(
            isBanList: true,
            entries: banEntries,
            selfId: ownerId,
            groups: []
        )
        XCTAssertTrue(accessSent)
        XCTAssertEqual(accessDispatched, 1)
        XCTAssertEqual(lastAccessReq?.parcelLocalId, 12)
        XCTAssertEqual(lastAccessReq?.isBanList, true)
        XCTAssertEqual(lastAccessReq?.entryIds, [bannedResidentId])
        XCTAssertEqual(store.parcelBanList, banEntries)

        let returnSent = await store.returnParcelObjects(kind: .others, selfId: ownerId, groups: [])
        XCTAssertTrue(returnSent)
        XCTAssertEqual(returnDispatched, 1)
        XCTAssertEqual(lastReturnReq?.parcelLocalId, 12)
        XCTAssertEqual(lastReturnReq?.mode, .nonGroup)

        // 4. Simulator confirmation timeout when no ParcelProperties revision echo arrives.
        let timedOutOutcome = await store.updateParcelProperties(draft: draft, selfId: ownerId, groups: [])
        XCTAssertEqual(timedOutOutcome, .timedOut)
        XCTAssertEqual(propDispatched, 1)
        XCTAssertFalse(store.parcelAdminSaving)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.saveTimeoutMessage)
    }

    func testParcelAdminPatchAndSelectorWiringAudit() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        func readFile(_ relativePath: String) throws -> String {
            try String(contentsOf: repoRoot.appendingPathComponent(relativePath), encoding: .utf8)
        }

        let patch = try readFile("docs/linkpoint-base-parcel-admin.patch")
        XCTAssertTrue(patch.contains("fun updateParcelProperties("))
        XCTAssertTrue(patch.contains("fun updateParcelAccessList("))
        XCTAssertTrue(patch.contains("suspend fun requestParcelAccessList("))
        XCTAssertTrue(patch.contains("fun returnParcelObjects("))

        let buildScript = try readFile("scripts/build-linkpoint-base-xcframework.sh")
        XCTAssertTrue(buildScript.contains("docs/linkpoint-base-parcel-admin.patch"))
        XCTAssertTrue(buildScript.contains("fun updateParcelProperties("))

        let gateways = try readFile("Linkpoint/LinkpointBaseGateways.swift")
        XCTAssertTrue(gateways.contains("updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:"))
        XCTAssertTrue(gateways.contains("updateParcelAccessListLocalId:isBanList:entries:"))
        XCTAssertTrue(gateways.contains("requestParcelAccessListLocalId:timeoutMs:completionHandler:"))
        XCTAssertTrue(gateways.contains("returnParcelObjectsLocalId:returnType:"))

        let sessionBridge = try readFile("Linkpoint/SessionBridge.swift")
        XCTAssertTrue(sessionBridge.contains("teleportStore.onRequestParcelAccessLists"))
        // SessionBridge dispatches through the ParcelAdminGateway
        // protocol; the exported selectors live on the live gateway.
        XCTAssertTrue(sessionBridge.contains("parcelAdminGateway.updateParcelProperties("))
        XCTAssertTrue(sessionBridge.contains("parcelAdminGateway.updateParcelAccessList("))
        XCTAssertTrue(sessionBridge.contains("parcelAdminGateway.returnParcelObjects("))
        XCTAssertTrue(gateways.contains("static let updateParcelPropertiesSelector"))
        XCTAssertTrue(gateways.contains("static let updateParcelAccessListSelector"))
        XCTAssertTrue(gateways.contains("static let returnParcelObjectsSelector"))

        let teleportStore = try readFile("Linkpoint/TeleportStore.swift")
        XCTAssertFalse(teleportStore.contains("onUpdateParcelProperties"))
        XCTAssertFalse(teleportStore.contains("onUpdateParcelAccessList"))
        XCTAssertFalse(teleportStore.contains("onReturnParcelObjects"))
    }

    // MARK: - Slice 3: Moderation, Mute List & Asset Blacklist

    func testMuteListPolicyValidatesDeduplicatesSortsAndFilters() {
        let idA = UUID()
        let idB = UUID()

        XCTAssertFalse(MuteListPolicy.isValidEntry(id: MuteListPolicy.zeroUUID, name: "   ", type: .resident))
        XCTAssertFalse(MuteListPolicy.isValidEntry(id: idA, name: "Self", type: .resident, selfAgentId: idA))
        XCTAssertTrue(MuteListPolicy.isValidEntry(id: idA, name: "Griefer Resident", type: .resident))
        XCTAssertTrue(MuteListPolicy.isValidEntry(id: MuteListPolicy.zeroUUID, name: "Spammer", type: .byName))

        let entries = [
            MuteEntry(id: idB, name: "Zeta Object", type: .object),
            MuteEntry(id: idA, name: "Alpha Resident", type: .resident),
            MuteEntry(id: idA, name: "Alpha Resident", type: .resident),
        ]
        let normalized = MuteListPolicy.deduplicated(entries)
        XCTAssertEqual(normalized.count, 2)
        XCTAssertEqual(normalized.map(\.name), ["Alpha Resident", "Zeta Object"])

        let filtered = MuteListPolicy.filtered(normalized, query: "zeta", typeFilter: .object)
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.id, idB)
    }

    @MainActor
    func testSocialChatStoreMuteListAndAssetBlacklistLifecycle() async {
        let store = SocialChatStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID().uuidString)

        // Capability disabled -> honest pending status and no mutation.
        store.applyMuteCapabilities(.none)
        let gatedAdd = await store.addMuteEntry(id: UUID(), name: "Blocked User", type: .resident)
        XCTAssertFalse(gatedAdd)
        XCTAssertNotNil(store.muteListStatusMessage)

        // Capability enabled -> live sync add/remove.
        store.applyMuteCapabilities(.allLive)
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

    func testMuteFlagsBitmaskParsingAndLegacyEffectiveFlags() {
        XCTAssertEqual(MuteFlags.text.rawValue, 0x1)
        XCTAssertEqual(MuteFlags.voice.rawValue, 0x2)
        XCTAssertEqual(MuteFlags.particles.rawValue, 0x4)
        XCTAssertEqual(MuteFlags.sounds.rawValue, 0x8)
        XCTAssertEqual(MuteFlags.all.rawValue, 0xF)

        let combined: MuteFlags = [.text, .particles]
        XCTAssertEqual(combined.rawValue, 0x5)
        XCTAssertTrue(combined.contains(.text))
        XCTAssertFalse(combined.contains(.voice))
        XCTAssertTrue(combined.contains(.particles))
        XCTAssertFalse(combined.contains(.sounds))

        // Legacy flags == 0 from server is treated as full mute in UI.
        XCTAssertEqual(MuteFlags.effective(from: 0), .all)
        XCTAssertEqual(MuteFlags.effective(from: 0x9), [.text, .sounds])

        let legacyEntry = MuteEntry(id: UUID(), name: "Legacy Mute", type: .resident, flags: 0)
        XCTAssertEqual(legacyEntry.effectiveFlags, .all)

        let partialEntry = MuteEntry(id: UUID(), name: "Noisy Cube", type: .object, flags: MuteFlags.sounds.rawValue)
        XCTAssertEqual(partialEntry.effectiveFlags, .sounds)

        XCTAssertEqual(MuteFlags.Channel.allCases.map(\.flag), [.text, .voice, .particles, .sounds])
    }

    @MainActor
    func testSocialChatStoreReplacesFlagsOnRemuteAndSubmitsObjectMute() async {
        let store = SocialChatStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID().uuidString)
        store.applyMuteCapabilities(.allLive)

        var submittedEntries: [MuteEntry] = []
        store.onAddMuteEntry = { entry in
            submittedEntries.append(entry)
            return true
        }
        store.onRemoveMuteEntry = { _ in true }

        let objectId = UUID()
        let firstAdded = await store.addMuteEntry(
            id: objectId,
            name: "Spam Fountain",
            type: .object,
            flags: MuteFlags.all.rawValue
        )
        XCTAssertTrue(firstAdded)
        XCTAssertEqual(store.muteList.count, 1)
        XCTAssertEqual(store.muteEntry(id: objectId, type: .object)?.type, .object)
        XCTAssertEqual(store.muteEntry(id: objectId, type: .object)?.flags, MuteFlags.all.rawValue)

        // Re-submitting the same entry replaces its old flags locally instead of keeping stale 0xF.
        let updatedFlags: MuteFlags = [.particles, .sounds]
        let updatedAdded = await store.addMuteEntry(
            id: objectId,
            name: "Spam Fountain",
            type: .object,
            flags: updatedFlags.rawValue
        )
        XCTAssertTrue(updatedAdded)
        XCTAssertEqual(store.muteList.count, 1)
        XCTAssertEqual(store.muteEntry(id: objectId, type: .object)?.flags, updatedFlags.rawValue)
        XCTAssertEqual(submittedEntries.count, 2)
        XCTAssertEqual(submittedEntries.last?.type, .object)
        XCTAssertEqual(submittedEntries.last?.flags, updatedFlags.rawValue)
    }

    func testRadarObjectInlineActionIncludesMute() {
        XCTAssertTrue(RadarObjectInlineAction.allCases.contains(.mute))
        XCTAssertEqual(RadarObjectInlineAction.mute.id, "mute")
        XCTAssertEqual(RadarObjectInlineAction.mute.title, "Mute")
        XCTAssertEqual(RadarObjectInlineAction.mute.systemImage, "speaker.slash")
    }

    // MARK: - Slice 4: Runtime Selector Probing

    func testLinkpointBaseCapabilitiesProbeCoversAllCreatorWriteSelectors() {
        let empty = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertEqual(empty, .none)
        XCTAssertFalse(empty.supportsCreatorMaterialCommits)

        let creatorWriteSelectors: Set<String> = [
            "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:",
            "updateParcelAccessListLocalId:isBanList:entries:",
            "returnParcelObjectsLocalId:returnType:",
            "estateOwnerId",
            "isGodlike",
            "applyEnvironmentToGridParcelLocalId:envLlsdXml:completionHandler:",
            "uploadSettingsAssetName:description:folderId:data:nextOwnerMask:completionHandler:",
            "sendObjectImageLocalId:textureEntry:",
            "commitPbrMaterialBatchObjectId:sides:baseMaterialId:overrideGltfJson:completionHandler:",
            "requestParcelInfoParcelId:completionHandler:",
        ]
        let probed = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { creatorWriteSelectors.contains($0) },
            groupInfoRespondsTo: { $0 == "powers" }
        )
        XCTAssertTrue(probed.updateParcelProperties)
        XCTAssertTrue(probed.updateParcelAccessList)
        XCTAssertTrue(probed.returnParcelObjects)
        XCTAssertTrue(probed.groupPowers)
        XCTAssertTrue(probed.parcelAdminMeta)
        XCTAssertTrue(probed.eepGridApply)
        XCTAssertTrue(probed.eepAssetUpload)
        XCTAssertTrue(probed.objectImageWrite)
        XCTAssertTrue(probed.modifyMaterialParams)
        XCTAssertTrue(probed.directoryParcelTeleport)
        XCTAssertTrue(probed.supportsCreatorMaterialCommits)
        XCTAssertTrue(probed.supportsSlice2AnyParcelMutation)
        XCTAssertFalse(probed.deleteObject)
    }

    // MARK: - Live Object Properties Probe, Gateway, Mapping & Batch Prefetch

    func testObjectPropertiesCapabilityProbeMatchesLiveAndLegacySelectors() {
        XCTAssertTrue(
            LinkpointBaseCapabilityProbe.supportsObjectProperties {
                $0 == "requestObjectPropertiesIds:requestFlags:completionHandler:"
            }
        )
        XCTAssertTrue(
            LinkpointBaseCapabilityProbe.supportsObjectProperties {
                $0 == "propertiesStore"
            }
        )
        XCTAssertTrue(
            LinkpointBaseCapabilityProbe.supportsObjectProperties {
                $0 == "requestObjectPropertiesLocalId:"
            }
        )
        XCTAssertFalse(
            LinkpointBaseCapabilityProbe.supportsObjectProperties { _ in false }
        )
    }

    func testLiveObjectPropertiesGatewayCapabilityAndNoFabrication() {
        var connected = false
        var supported = false
        var cachedByLocalId: [Int64: ObjectPropertiesSnapshot] = [:]
        var requestedLocalIds: [Int64] = []

        let gateway = LiveObjectPropertiesGateway(
            hasSessionProvider: { connected },
            supportsObjectPropertiesProvider: { supported },
            cachedPropertiesProvider: { cachedByLocalId[$0] },
            requestPropertiesHandler: { localId in
                requestedLocalIds.append(localId)
                return true
            }
        )

        // Disconnected: unavailable and never fabricates metadata.
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
        XCTAssertNil(gateway.cachedProperties(localId: 101, hasSession: false))
        XCTAssertEqual(gateway.requestProperties(localId: 101, hasSession: false), .unavailable)
        XCTAssertTrue(requestedLocalIds.isEmpty)

        // Connected without live selector support: pendingBase.
        connected = true
        supported = false
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)
        XCTAssertNil(gateway.cachedProperties(localId: 101, hasSession: true))
        XCTAssertEqual(gateway.requestProperties(localId: 101, hasSession: true), .pendingBase)
        XCTAssertTrue(requestedLocalIds.isEmpty)

        // Connected with live selector support: available, returns cached or nil (no fabrication).
        supported = true
        XCTAssertEqual(gateway.capabilityStatus, .available)
        XCTAssertNil(gateway.cachedProperties(localId: 101, hasSession: true))
        XCTAssertEqual(gateway.requestProperties(localId: 101, hasSession: true), .available)
        XCTAssertEqual(requestedLocalIds, [101])

        let snapshot = ObjectPropertiesSnapshot(
            localId: 101,
            objectId: UUID(),
            name: "Coffee Vendor",
            description: "Fresh espresso",
            creatorId: UUID(),
            ownerId: UUID(),
            saleType: 2,
            saleTypeLabel: "Copy",
            salePrice: 50
        )
        cachedByLocalId[101] = snapshot
        XCTAssertEqual(gateway.cachedProperties(localId: 101, hasSession: true), snapshot)
    }

    func testObjectPropertiesMapperMapsRawPropertiesAndResolvesAgentNames() {
        let fullId = UUID()
        let creatorId = UUID()
        let ownerId = UUID()
        let raw = RawObjectProperties(
            fullId: fullId,
            name: "  Artisan Bench  ",
            descriptionText: "  Sit to relax  ",
            creatorId: creatorId,
            ownerId: ownerId,
            groupId: ObjectPropertiesMapper.nilUUID,
            saleType: 2,
            salePrice: 125
        )
        let metadata = ObjectPropertiesMapper.worldMetadata(
            localId: 500,
            raw: raw,
            isAvatar: false,
            isAnimeshRoot: false,
            parentId: 0,
            knownAgentNames: [
                creatorId: "Maya Builder",
                ownerId: "Liam Merchant",
            ]
        )

        XCTAssertEqual(metadata.localId, 500)
        XCTAssertEqual(metadata.fullId, fullId)
        XCTAssertEqual(metadata.name, "Artisan Bench")
        XCTAssertEqual(metadata.descriptionText, "Sit to relax")
        XCTAssertEqual(metadata.creatorId, creatorId)
        XCTAssertEqual(metadata.creatorName, "Maya Builder")
        XCTAssertEqual(metadata.ownerId, ownerId)
        XCTAssertEqual(metadata.ownerName, "Liam Merchant")
        XCTAssertNil(metadata.groupId)
        XCTAssertTrue(metadata.isForSale)
        XCTAssertEqual(metadata.salePrice, 125)

        let snapshot = ObjectPropertiesMapper.snapshot(from: metadata)
        XCTAssertEqual(snapshot.localId, 500)
        XCTAssertEqual(snapshot.objectId, fullId)
        XCTAssertEqual(snapshot.name, "Artisan Bench")
        XCTAssertEqual(snapshot.description, "Sit to relax")
        XCTAssertEqual(snapshot.saleTypeLabel, "Copy")
        XCTAssertEqual(snapshot.salePrice, 125)

        // Blank raw properties never fabricate names or sale prices.
        let emptyRaw = RawObjectProperties(
            fullId: ObjectPropertiesMapper.nilUUID,
            name: "   ",
            descriptionText: "",
            creatorId: ObjectPropertiesMapper.nilUUID,
            ownerId: ObjectPropertiesMapper.nilUUID,
            saleType: 0,
            salePrice: -10
        )
        let emptyMeta = ObjectPropertiesMapper.worldMetadata(localId: 501, raw: emptyRaw)
        XCTAssertNil(emptyMeta.fullId)
        XCTAssertEqual(emptyMeta.name, "")
        XCTAssertEqual(emptyMeta.displayName, "Object 501")
        XCTAssertNil(emptyMeta.creatorName)
        XCTAssertNil(emptyMeta.ownerName)
        XCTAssertEqual(emptyMeta.salePrice, 0)
        XCTAssertFalse(emptyMeta.isForSale)
    }

    func testObjectPropertiesPrefetchPolicyPrioritizesRootsDeduplicatesAndChunks() {
        let rootA = UUID()
        let rootB = UUID()
        let childA = UUID()
        let alreadyNamedId = UUID()
        let alreadyRequestedId = UUID()
        let avatarId = UUID()

        let objects: [TextModeObject] = [
            TextModeObject(localId: 1, fullId: childA.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 10),
            TextModeObject(localId: 2, fullId: avatarId.uuidString, isAvatar: true, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 3, fullId: rootA.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 4, fullId: rootA.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(
                localId: 5,
                fullId: alreadyNamedId.uuidString,
                isAvatar: false,
                isAnimeshRoot: false,
                name: "Cached Chair",
                parentId: 0
            ),
            TextModeObject(localId: 6, fullId: alreadyRequestedId.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 7, fullId: rootB.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 8, fullId: ObjectPropertiesMapper.nilUUID.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
        ]

        let candidates = ObjectPropertiesPrefetchPolicy.selectCandidates(
            from: objects,
            cachedByLocalId: [:],
            alreadyRequestedIds: [alreadyRequestedId],
            maxCount: 10
        )

        XCTAssertEqual(candidates.map(\.fullId), [rootA, rootB, childA])
        let chunks = ObjectPropertiesPrefetchPolicy.chunked(candidates, chunkSize: 2)
        XCTAssertEqual(chunks.count, 2)
        XCTAssertEqual(chunks[0].map(\.fullId), [rootA, rootB])
        XCTAssertEqual(chunks[1].map(\.fullId), [childA])
    }

    @MainActor
    func testCommerceStoreBatchPrefetchChunkingDeduplicationNameBackfillAndReset() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "sl", name: "Test Resident", agentId: UUID())
        store.applyBaseCapabilities(.allLive)
        store.objectPropertiesPrefetchChunkSize = 2
        store.objectPropertiesPrefetchDelayNanoseconds = 0

        let ownerId = UUID()
        let creatorId = UUID()
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let objects: [TextModeObject] = [
            TextModeObject(localId: 11, fullId: id1.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 12, fullId: id2.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
            TextModeObject(localId: 13, fullId: id3.uuidString, isAvatar: false, isAnimeshRoot: false, parentId: 0),
        ]
        let localIdByUuid: [UUID: Int64] = [id1: 11, id2: 12, id3: 13]
        var requestedBatches: [[UUID]] = []

        store.onRequestObjectPropertiesBatch = { ids in
            requestedBatches.append(ids)
            return ids.compactMap { uuid in
                guard let localId = localIdByUuid[uuid] else { return nil }
                return WorldObjectMetadata(
                    localId: localId,
                    fullId: uuid,
                    name: "Prim \(localId)",
                    descriptionText: "Live description",
                    creatorId: creatorId,
                    ownerId: ownerId,
                    saleType: localId == 12 ? 2 : 0,
                    salePrice: localId == 12 ? 40 : 0
                )
            }
        }

        await store.prefetchObjectProperties(for: objects)
        XCTAssertEqual(requestedBatches, [[id1, id2], [id3]])
        XCTAssertEqual(store.objectPropertiesByLocalId[11]?.name, "Prim 11")
        XCTAssertEqual(store.objectPropertiesByLocalId[12]?.salePrice, 40)
        XCTAssertEqual(store.objectPropertiesByLocalId[13]?.name, "Prim 13")
        XCTAssertEqual(store.requestedObjectPropertyIds, [id1, id2, id3])

        // Re-running prefetch in the same region deduplicates already-requested UUIDs.
        await store.prefetchObjectProperties(for: objects)
        XCTAssertEqual(requestedBatches.count, 2)

        // Late agent name arrival backfills cached WorldObjectMetadata entries.
        store.applyKnownAgentNames([
            creatorId: "Creator Alpha",
            ownerId: "Owner Beta",
        ])
        XCTAssertEqual(store.objectPropertiesByLocalId[11]?.creatorName, "Creator Alpha")
        XCTAssertEqual(store.objectPropertiesByLocalId[11]?.ownerName, "Owner Beta")

        // Region change resets both metadata cache and pending deduplication set.
        store.resetObjectPropertiesForRegionChange()
        XCTAssertTrue(store.objectPropertiesByLocalId.isEmpty)
        XCTAssertTrue(store.requestedObjectPropertyIds.isEmpty)

        // After region reset, prefetch can fetch again cleanly.
        await store.prefetchObjectProperties(for: [objects[0]])
        XCTAssertEqual(requestedBatches.count, 3)
        XCTAssertEqual(requestedBatches[2], [id1])

        // Logout clears cache and deduplication set.
        store.resetForLogout()
        XCTAssertTrue(store.objectPropertiesByLocalId.isEmpty)
        XCTAssertTrue(store.requestedObjectPropertyIds.isEmpty)
    }

    @MainActor
    func testTeleportStoreSupportsParcelMutationRequiresCapabilitiesAndCallbacks() {
        let store = TeleportStore()

        // Default state: no capabilities and no wired callbacks.
        XCTAssertFalse(store.supportsParcelMutation)

        // Capabilities alone without wired callbacks stay read-only.
        store.applyParcelCapabilities(.allLive)
        XCTAssertFalse(store.supportsParcelMutation)

        // Callbacks alone without runtime capabilities stay read-only.
        store.applyParcelCapabilities(.none)
        store.saveParcelPropertiesHandler = { _, _ in .sent }
        XCTAssertFalse(store.supportsParcelMutation)

        // Both capability flag and at least one wired callback enable parcel admin copy.
        store.applyParcelCapabilities(.allLive)
        XCTAssertTrue(store.supportsParcelMutation)

        // Verify each individual mutation callback satisfies the wired-handler requirement.
        store.saveParcelPropertiesHandler = nil
        XCTAssertFalse(store.supportsParcelMutation)

        store.updateParcelAccessListHandler = { _, _ in .sent }
        XCTAssertTrue(store.supportsParcelMutation)

        store.updateParcelAccessListHandler = nil
        store.returnParcelObjectsHandler = { _, _ in .sent }
        XCTAssertTrue(store.supportsParcelMutation)

        store.returnParcelObjectsHandler = nil
        XCTAssertFalse(store.supportsParcelMutation)
    }

    // MARK: - DeRezObject Take & Take Copy

    func testLinkpointBaseCapabilitiesProbesTakeAndTakeCopyFailClosed() {
        XCTAssertFalse(LinkpointBaseCapabilities.none.takeObject)
        XCTAssertFalse(LinkpointBaseCapabilities.none.takeObjectCopy)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.takeObject)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.takeObjectCopy)

        let empty = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(empty.takeObject)
        XCTAssertFalse(empty.takeObjectCopy)

        let takeOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "takeObjectLocalId:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(takeOnly.takeObject)
        XCTAssertFalse(takeOnly.takeObjectCopy)

        let takeCopyOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "takeObjectCopyLocalId:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(takeCopyOnly.takeObject)
        XCTAssertTrue(takeCopyOnly.takeObjectCopy)

        let combinedDeRez = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "deRezObjectLocalId:destination:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(combinedDeRez.takeObject)
        XCTAssertTrue(combinedDeRez.takeObjectCopy)
    }

    func testObjectPropertiesMapperProjectsPermissionMasksWithSafeZeroDefaults() {
        let fullId = UUID()
        let ownerId = UUID()
        let copyMask = ObjectTakePolicy.permCopy

        let withMasks = RawObjectProperties(
            fullId: fullId,
            name: "Copyable Crate",
            ownerId: ownerId,
            baseMask: copyMask | 0x4000,
            ownerMask: copyMask,
            everyoneMask: copyMask
        )
        let metadata = ObjectPropertiesMapper.worldMetadata(localId: 700, raw: withMasks)
        XCTAssertEqual(metadata.baseMask, copyMask | 0x4000)
        XCTAssertEqual(metadata.ownerMask, copyMask)
        XCTAssertEqual(metadata.everyoneMask, copyMask)

        let snapshot = ObjectPropertiesMapper.snapshot(from: metadata)
        XCTAssertEqual(snapshot.baseMask, copyMask | 0x4000)
        XCTAssertEqual(snapshot.ownerMask, copyMask)
        XCTAssertEqual(snapshot.everyoneMask, copyMask)

        let withoutMasks = RawObjectProperties(fullId: fullId, name: "Legacy Prim")
        let defaultMetadata = ObjectPropertiesMapper.worldMetadata(localId: 701, raw: withoutMasks)
        XCTAssertEqual(defaultMetadata.baseMask, 0)
        XCTAssertEqual(defaultMetadata.ownerMask, 0)
        XCTAssertEqual(defaultMetadata.everyoneMask, 0)

        let defaultSnapshot = ObjectPropertiesMapper.snapshot(from: defaultMetadata)
        XCTAssertEqual(defaultSnapshot.baseMask, 0)
        XCTAssertEqual(defaultSnapshot.ownerMask, 0)
        XCTAssertEqual(defaultSnapshot.everyoneMask, 0)

        let defaultSale = ObjectSaleMetadata(
            objectId: fullId,
            name: "Legacy Prim",
            description: "",
            ownerId: ownerId,
            groupId: nil,
            saleType: 0,
            salePrice: 0
        )
        XCTAssertEqual(defaultSale.baseMask, 0)
        XCTAssertEqual(defaultSale.ownerMask, 0)
        XCTAssertEqual(defaultSale.everyoneMask, 0)
    }

    func testObjectTakePolicyEligibilityAcrossOwnershipPermissionsAndCapabilities() {
        let selfId = UUID()
        let otherOwnerId = UUID()
        let copy = ObjectTakePolicy.permCopy
        let modify: Int64 = 0x0000_4000
        let allLive = LinkpointBaseCapabilities.allLive

        // Owned copyable: both Take and Take Copy enabled.
        let ownedCopyable = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy | modify,
            ownerMask: copy | modify,
            everyoneMask: 0
        )
        XCTAssertTrue(ownedCopyable.canTake)
        XCTAssertTrue(ownedCopyable.canTakeCopy)

        // Owned no-copy (ownerMask lacks permCopy): Take enabled, Take Copy disabled.
        let ownedNoCopyOwner = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy | modify,
            ownerMask: modify,
            everyoneMask: 0
        )
        XCTAssertTrue(ownedNoCopyOwner.canTake)
        XCTAssertFalse(ownedNoCopyOwner.canTakeCopy)

        // Owned no-copy (baseMask lacks permCopy): Take enabled, Take Copy disabled.
        let ownedNoCopyBase = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: selfId,
            baseMask: modify,
            ownerMask: copy | modify,
            everyoneMask: 0
        )
        XCTAssertTrue(ownedNoCopyBase.canTake)
        XCTAssertFalse(ownedNoCopyBase.canTakeCopy)

        // Unowned Anyone Copy: Take disabled, Take Copy enabled.
        let unownedAnyoneCopy = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: otherOwnerId,
            baseMask: 0,
            ownerMask: 0,
            everyoneMask: copy
        )
        XCTAssertFalse(unownedAnyoneCopy.canTake)
        XCTAssertTrue(unownedAnyoneCopy.canTakeCopy)

        // Unowned locked: neither enabled.
        let unownedLocked = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: otherOwnerId,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: 0
        )
        XCTAssertFalse(unownedLocked.canTake)
        XCTAssertFalse(unownedLocked.canTakeCopy)

        // Nil UUID owner never counts as owned by self.
        let nilOwner = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: ObjectPropertiesMapper.nilUUID,
            ownerId: ObjectPropertiesMapper.nilUUID,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: 0
        )
        XCTAssertFalse(nilOwner.canTake)
        XCTAssertFalse(nilOwner.canTakeCopy)

        // Avatar target: neither enabled even if masks and IDs match.
        let avatar = ObjectTakePolicy.evaluate(
            isAvatar: true,
            hasActiveSession: true,
            capabilities: allLive,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: copy
        )
        XCTAssertEqual(avatar, .none)

        // Disconnected session: neither enabled.
        let disconnected = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: false,
            capabilities: allLive,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: copy
        )
        XCTAssertEqual(disconnected, .none)

        // Pending capabilities: each flag fails closed independently.
        let takeOnlyCaps = LinkpointBaseCapabilities(takeObject: true, takeObjectCopy: false)
        let pendingTakeCopy = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: takeOnlyCaps,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: copy
        )
        XCTAssertTrue(pendingTakeCopy.canTake)
        XCTAssertFalse(pendingTakeCopy.canTakeCopy)

        let copyOnlyCaps = LinkpointBaseCapabilities(takeObject: false, takeObjectCopy: true)
        let pendingTake = ObjectTakePolicy.evaluate(
            isAvatar: false,
            hasActiveSession: true,
            capabilities: copyOnlyCaps,
            selfId: selfId,
            ownerId: selfId,
            baseMask: copy,
            ownerMask: copy,
            everyoneMask: copy
        )
        XCTAssertFalse(pendingTake.canTake)
        XCTAssertTrue(pendingTake.canTakeCopy)
    }

    @MainActor
    func testCommerceInventoryStoreTakeClearsCacheAndTakeCopyRetainsCache() async {
        let store = CommerceInventoryStore()
        let selfId = UUID()
        let localId: Int64 = 4242

        store.bindSession(gridKey: "agni", name: "Resident", agentId: selfId)
        store.applyBaseCapabilities(.allLive)
        store.applyObjectProperties(
            WorldObjectMetadata(
                localId: localId,
                fullId: UUID(),
                name: "No-Copy Chair",
                ownerId: selfId,
                baseMask: ObjectTakePolicy.permCopy,
                ownerMask: ObjectTakePolicy.permCopy
            )
        )
        store.applyTaskInventory(
            localId: localId,
            items: [
                ShoppingTaskItem(
                    itemId: UUID(),
                    name: "Sit Script",
                    assetType: 10,
                    typeLabel: "Script",
                    nextOwnerMask: 0x0000_8000
                ),
            ]
        )

        var takenIds: [Int64] = []
        var copiedIds: [Int64] = []
        store.onTakeObject = { id in
            takenIds.append(id)
            return true
        }
        store.onTakeObjectCopy = { id in
            copiedIds.append(id)
            return true
        }

        // Take Copy succeeds and retains cached properties and task inventory.
        let copied = await store.takeObjectCopy(localId: localId)
        XCTAssertTrue(copied)
        XCTAssertEqual(copiedIds, [localId])
        XCTAssertNotNil(store.objectPropertiesByLocalId[localId])
        XCTAssertNotNil(store.taskInventoryByLocalId[localId])

        // Take succeeds and clears cached properties and task inventory.
        let taken = await store.takeObject(localId: localId)
        XCTAssertTrue(taken)
        XCTAssertEqual(takenIds, [localId])
        XCTAssertNil(store.objectPropertiesByLocalId[localId])
        XCTAssertNil(store.taskInventoryByLocalId[localId])

        // Pending capabilities fail closed without invoking handlers.
        store.applyBaseCapabilities(.none)
        let blockedTake = await store.takeObject(localId: localId)
        let blockedCopy = await store.takeObjectCopy(localId: localId)
        XCTAssertFalse(blockedTake)
        XCTAssertFalse(blockedCopy)
        XCTAssertEqual(takenIds, [localId])
        XCTAssertEqual(copiedIds, [localId])
    }

    func testParcelSnapshotCovenantAndSaleMetadataHelpers() {
        let covenantId = UUID()
        let buyerId = UUID()
        let otherBuyerId = UUID()
        let snapshot = ParcelSnapshot(
            localId: 12,
            name: "Emerald Cove",
            flags: ParcelFlags.forSale
                | ParcelFlags.forSaleObjects
                | ParcelFlags.allowDeedToGroup
                | ParcelFlags.contributeWithDeed,
            salePrice: 4096,
            covenantId: covenantId,
            covenantText: "Residential use only.",
            estateName: "Emerald Estates",
            authorizedBuyerId: buyerId,
            saleIncludesObjects: true
        )

        XCTAssertTrue(snapshot.isForSale)
        XCTAssertTrue(snapshot.includesObjectsInSale)
        XCTAssertTrue(snapshot.allowsDeedToGroup)
        XCTAssertTrue(snapshot.defaultContributeWithDeed)
        XCTAssertTrue(snapshot.hasCovenantMetadata)
        XCTAssertTrue(snapshot.requiresCovenantAcceptance)
        XCTAssertTrue(snapshot.isAuthorizedBuyer(buyerId))
        XCTAssertFalse(snapshot.isAuthorizedBuyer(otherBuyerId))

        let openParcel = ParcelSnapshot(
            localId: 13,
            name: "Mainland Plot",
            salePrice: 500
        )
        XCTAssertTrue(openParcel.isForSale)
        XCTAssertFalse(openParcel.includesObjectsInSale)
        XCTAssertFalse(openParcel.hasCovenantMetadata)
        XCTAssertFalse(openParcel.requiresCovenantAcceptance)
        XCTAssertTrue(openParcel.isAuthorizedBuyer(otherBuyerId))
    }

    func testLinkpointBaseCapabilitiesProbeLandCommerceSelectors() {
        let none = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertFalse(none.fetchEstateCovenant)
        XCTAssertFalse(none.buyParcel)
        XCTAssertFalse(none.deedParcel)
        XCTAssertFalse(none.abandonParcel)
        XCTAssertFalse(none.supportsAnyLandTransfer)

        let selectors: Set<String> = [
            "requestEstateCovenantTimeoutMs:completionHandler:",
            "buyParcelLocalId:forGroup:groupId:removeContribution:parcelArea:parcelPrice:",
            "deedParcelToGroupLocalId:groupId:contributeWithDeed:",
            "abandonParcelLocalId:",
        ]
        let probed = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { selectors.contains($0) },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertTrue(probed.fetchEstateCovenant)
        XCTAssertTrue(probed.buyParcel)
        XCTAssertTrue(probed.deedParcel)
        XCTAssertTrue(probed.abandonParcel)
        XCTAssertTrue(probed.supportsAnyLandTransfer)
        XCTAssertTrue(probed.supportsSlice2AnyParcelMutation)
    }

    func testPendingBaseParcelAdminGatewayLandTransferFailClosed() async {
        let gateway = PendingBaseParcelAdminGateway()
        let ownerId = UUID()
        let groupId = UUID()
        let parcel = ParcelAdminParcel(localId: 5, ownerId: ownerId)
        let ownerAuth = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: ownerId,
            groups: [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landDeed.rawValue)]
        )
        let visitorAuth = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: UUID(),
            groups: []
        )

        // Covenant fails closed when disconnected, unsupported when connected.
        let covenantOffline = await gateway.requestEstateCovenant(parcelLocalId: 5, hasSession: false)
        if case .failed = covenantOffline {} else { XCTFail("Expected .failed when disconnected") }
        let covenantPending = await gateway.requestEstateCovenant(parcelLocalId: 5, hasSession: true)
        if case .unsupported = covenantPending {} else { XCTFail("Expected .unsupported on pending gateway") }

        // Group buy rejects without landDeed power before reporting unsupported.
        let groupBuy = ParcelBuyRequest(parcelLocalId: 5, forGroup: true, groupId: groupId, parcelArea: 512, parcelPrice: 1000)
        XCTAssertEqual(gateway.buyParcel(groupBuy, groups: [], hasSession: true), .notAuthorized)
        let groupBuyPending = gateway.buyParcel(groupBuy, groups: ownerAuth.groups, hasSession: true)
        if case .unsupported = groupBuyPending {} else { XCTFail("Expected .unsupported for authorized group buy") }

        // Deed & abandon enforce authority before reporting unsupported.
        let deedReq = ParcelDeedRequest(parcelLocalId: 5, groupId: groupId, contributeWithDeed: true)
        XCTAssertEqual(gateway.deedParcel(deedReq, authority: visitorAuth, hasSession: true), .notAuthorized)
        let deedPending = gateway.deedParcel(deedReq, authority: ownerAuth, hasSession: true)
        if case .unsupported = deedPending {} else { XCTFail("Expected .unsupported for authorized deed") }

        let abandonReq = ParcelAbandonRequest(parcelLocalId: 5)
        XCTAssertEqual(gateway.abandonParcel(abandonReq, authority: visitorAuth, hasSession: true), .notAuthorized)
        let abandonPending = gateway.abandonParcel(abandonReq, authority: ownerAuth, hasSession: true)
        if case .unsupported = abandonPending {} else { XCTFail("Expected .unsupported for authorized abandon") }
    }

    @MainActor
    func testTeleportStoreBuyDeedAbandonAndCovenantFlows() async {
        let store = TeleportStore()
        let ownerId = UUID()
        let groupId = UUID()
        let covenantId = UUID()
        let parcel = ParcelSnapshot(
            localId: 42,
            name: "Harbor Point",
            ownerId: ownerId,
            area: 1024,
            flags: 1 << 7,
            salePrice: 2000,
            covenantId: covenantId,
            covenantText: "No skyboxes below 1000m.",
            estateName: "Harbor Estate"
        )
        store.bindSession(gridKey: "sl", name: "Test Resident")
        store.applyParcelInfo(parcel)

        // Fail-closed when capabilities are absent.
        store.applyParcelCapabilities(.none)
        let buyBlocked = store.buyParcel(
            ParcelBuyRequest(parcelLocalId: 42, forGroup: false, parcelArea: 1024, parcelPrice: 2000),
            groups: []
        )
        if case .unsupported = buyBlocked {} else { XCTFail("Expected .unsupported without buyParcel capability") }

        // Inline covenant fallback works when parcel already carries covenant metadata.
        let fallbackCovenant = await store.requestEstateCovenant(parcelLocalId: 42)
        if case .loaded(let reply) = fallbackCovenant {
            XCTAssertEqual(reply.covenantId, covenantId)
            XCTAssertTrue(reply.requiresAcceptance)
        } else {
            XCTFail("Expected inline covenant fallback to succeed")
        }

        // With capabilities and handlers wired, buy/deed/abandon dispatch cleanly.
        store.applyParcelCapabilities(.allLive)
        var bought = 0
        var deeded = 0
        var abandoned = 0
        store.buyParcelHandler = { _, _ in
            bought += 1
            return .sent
        }
        store.deedParcelHandler = { _, _ in
            deeded += 1
            return .sent
        }
        store.abandonParcelHandler = { _, _ in
            abandoned += 1
            return .sent
        }

        let deedGroups = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landDeed.rawValue)]
        XCTAssertEqual(
            store.buyParcel(
                ParcelBuyRequest(parcelLocalId: 42, forGroup: true, groupId: groupId, parcelArea: 1024, parcelPrice: 2000),
                groups: deedGroups
            ),
            .sent
        )
        XCTAssertEqual(bought, 1)

        XCTAssertEqual(
            store.deedParcel(
                ParcelDeedRequest(parcelLocalId: 42, groupId: groupId, contributeWithDeed: true),
                selfId: ownerId,
                groups: deedGroups
            ),
            .sent
        )
        XCTAssertEqual(deeded, 1)

        XCTAssertEqual(
            store.abandonParcel(selfId: ownerId, groups: deedGroups),
            .sent
        )
        XCTAssertEqual(abandoned, 1)

        store.resetForLogout()
        XCTAssertNil(store.currentCovenant)
    }

    func testLinkpointBaseCapabilitiesProbeLandTransactionsIndividually() {
        let covenantOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "requestEstateCovenantTimeoutMs:completionHandler:" },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertTrue(covenantOnly.fetchEstateCovenant)
        XCTAssertFalse(covenantOnly.buyParcel)
        XCTAssertFalse(covenantOnly.deedParcel)
        XCTAssertFalse(covenantOnly.abandonParcel)
        XCTAssertFalse(covenantOnly.supportsAnyLandTransfer)

        let buyOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "buyParcelLocalId:forGroup:groupId:removeContribution:parcelArea:parcelPrice:" },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertFalse(buyOnly.fetchEstateCovenant)
        XCTAssertTrue(buyOnly.buyParcel)
        XCTAssertFalse(buyOnly.deedParcel)
        XCTAssertFalse(buyOnly.abandonParcel)
        XCTAssertTrue(buyOnly.supportsAnyLandTransfer)

        let deedOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "deedParcelToGroupLocalId:groupId:contributeWithDeed:" },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertFalse(deedOnly.buyParcel)
        XCTAssertTrue(deedOnly.deedParcel)
        XCTAssertFalse(deedOnly.abandonParcel)
        XCTAssertTrue(deedOnly.supportsAnyLandTransfer)

        let abandonOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "abandonParcelLocalId:" },
            groupInfoRespondsTo: { _ in false },
            localAssetDerender: false
        )
        XCTAssertFalse(abandonOnly.buyParcel)
        XCTAssertFalse(abandonOnly.deedParcel)
        XCTAssertTrue(abandonOnly.abandonParcel)
        XCTAssertTrue(abandonOnly.supportsAnyLandTransfer)
    }

    @MainActor
    func testTeleportStoreLandTransactionsSerializeArgumentsEnforceAuthAndSurfaceFailures() async {
        let store = TeleportStore()
        let ownerId = UUID()
        let visitorId = UUID()
        let groupId = UUID()
        let parcel = ParcelSnapshot(
            localId: 77,
            name: "Cedar Cove",
            ownerId: ownerId,
            area: 2048,
            flags: 1 << 7,
            salePrice: 4500
        )
        store.bindSession(gridKey: "sl", name: "Resident")
        store.applyParcelCapabilities(.allLive)
        store.applyParcelInfo(parcel)

        var capturedBuy: ParcelBuyRequest?
        var capturedDeed: ParcelDeedRequest?
        var capturedAbandon: ParcelAbandonRequest?
        var buyCalls = 0
        var deedCalls = 0
        var abandonCalls = 0

        store.buyParcelHandler = { request, _ in
            buyCalls += 1
            capturedBuy = request
            return .sent
        }
        store.deedParcelHandler = { request, _ in
            deedCalls += 1
            capturedDeed = request
            return .sent
        }
        store.abandonParcelHandler = { request, _ in
            abandonCalls += 1
            capturedAbandon = request
            return .sent
        }

        // Unauthorized group buy, deed, and abandon must reject before invoking handlers.
        let groupBuyRequest = ParcelBuyRequest(
            parcelLocalId: 77,
            forGroup: true,
            groupId: groupId,
            removeContribution: true,
            parcelArea: 2048,
            parcelPrice: 4500
        )
        XCTAssertEqual(store.buyParcel(groupBuyRequest, groups: []), .notAuthorized)
        XCTAssertEqual(buyCalls, 0)

        let deedRequest = ParcelDeedRequest(
            parcelLocalId: 77,
            groupId: groupId,
            contributeWithDeed: true
        )
        XCTAssertEqual(store.deedParcel(deedRequest, selfId: visitorId, groups: []), .notAuthorized)
        XCTAssertEqual(deedCalls, 0)

        XCTAssertEqual(store.abandonParcel(selfId: visitorId, groups: []), .notAuthorized)
        XCTAssertEqual(abandonCalls, 0)

        // Authorized calls forward exact serialized request payloads.
        let deedGroups = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landDeed.rawValue)]
        XCTAssertEqual(store.buyParcel(groupBuyRequest, groups: deedGroups), .sent)
        XCTAssertEqual(capturedBuy, groupBuyRequest)

        XCTAssertEqual(store.deedParcel(deedRequest, selfId: ownerId, groups: deedGroups), .sent)
        XCTAssertEqual(capturedDeed, deedRequest)

        XCTAssertEqual(store.abandonParcel(selfId: ownerId, groups: deedGroups), .sent)
        XCTAssertEqual(capturedAbandon, ParcelAbandonRequest(parcelLocalId: 77))

        // Gateway failures and covenant timeouts surface cleanly without faking confirmation.
        store.requestEstateCovenantHandler = { _ in
            .failed("Timed out waiting for estate covenant reply.")
        }
        let covenantTimeout = await store.requestEstateCovenant(parcelLocalId: 77)
        XCTAssertEqual(covenantTimeout, .failed("Timed out waiting for estate covenant reply."))
        XCTAssertNil(store.currentCovenant)

        store.buyParcelHandler = { _, _ in .failed("Failed to send parcel purchase request to simulator.") }
        let buyFailed = store.buyParcel(
            ParcelBuyRequest(parcelLocalId: 77, forGroup: false, parcelArea: 2048, parcelPrice: 4500),
            groups: []
        )
        XCTAssertEqual(buyFailed, .failed("Failed to send parcel purchase request to simulator."))
        XCTAssertEqual(store.parcelAdminStatusMessage, "Failed to send parcel purchase request to simulator.")

        // Disconnected session fails closed without calling handlers.
        store.resetForLogout()
        let offlineCovenant = await store.requestEstateCovenant(parcelLocalId: 77)
        XCTAssertEqual(offlineCovenant, .failed("Not connected to grid"))
        let offlineBuy = store.buyParcel(
            ParcelBuyRequest(parcelLocalId: 77, forGroup: false, parcelArea: 2048, parcelPrice: 4500),
            groups: []
        )
        XCTAssertEqual(offlineBuy, .failed("Not connected to grid"))
    }

    func testLinkpointBaseCapabilitiesProbeLiveNotificationProtocols() {
        // Older linkpoint_base binary without new selectors falls back cleanly.
        let legacyCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(legacyCaps.liveLoadUrl)
        XCTAssertFalse(legacyCaps.liveScriptQuestion)
        XCTAssertFalse(legacyCaps.revokeScriptPermissions)
        XCTAssertFalse(legacyCaps.forceScriptControlRelease)
        XCTAssertFalse(legacyCaps.supportsLiveNotificationProtocols)

        // LoadURL alone is insufficient for full live notification protocols.
        let loadUrlOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "loadUrlEvents" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(loadUrlOnly.liveLoadUrl)
        XCTAssertFalse(loadUrlOnly.liveScriptQuestion)
        XCTAssertFalse(loadUrlOnly.supportsLiveNotificationProtocols)

        // Inbound ScriptQuestion without outbound ScriptAnswerYes stays disabled.
        let inboundQuestionOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "loadUrlEvents" || $0 == "scriptQuestions" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(inboundQuestionOnly.liveLoadUrl)
        XCTAssertFalse(inboundQuestionOnly.liveScriptQuestion)
        XCTAssertFalse(inboundQuestionOnly.supportsLiveNotificationProtocols)

        // Both LoadURL and full ScriptQuestion + ScriptAnswerYes enable live protocols.
        let fullLiveSelectors: Set<String> = [
            "loadUrlEvents",
            "scriptQuestions",
            "answerScriptQuestionTaskId:itemId:questions:",
            "revokeScriptPermissionsTaskId:permissions:",
            "forceScriptControlRelease",
        ]
        let fullCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { fullLiveSelectors.contains($0) },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(fullCaps.liveLoadUrl)
        XCTAssertTrue(fullCaps.liveScriptQuestion)
        XCTAssertTrue(fullCaps.revokeScriptPermissions)
        XCTAssertTrue(fullCaps.forceScriptControlRelease)
        XCTAssertTrue(fullCaps.supportsLiveNotificationProtocols)
    }

    // MARK: - WorldToolsMenuItem.poseStand Routing

    func testWorldToolsPoseStandChipMetadataVisibilityAndRouting() {
        XCTAssertEqual(WorldToolsMenuItem.poseStand.testTag, "world_pose_stand_chip")
        XCTAssertEqual(WorldToolsMenuItem.poseStand.label, "Pose Stand")
        XCTAssertEqual(WorldToolsMenuItem.poseStand.systemImage, "figure.arms.open")
        XCTAssertNil(WorldToolsMenuItem.poseStand.moreDestination)
        XCTAssertEqual(
            WorldToolsMenu.hostSupportedItems.intersection([.poseStand]),
            [.poseStand]
        )

        var cockpit = WorldCockpitState()
        let defaultMenu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )
        XCTAssertFalse(cockpit.poseStandAvailable)
        XCTAssertEqual(defaultMenu.visibleItems.filter { $0 == .poseStand }, [])

        cockpit.poseStandAvailable = true
        cockpit.poseStandActive = true
        let enabledMenu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )
        XCTAssertEqual(enabledMenu.visibleItems.filter { $0 == .poseStand }, [.poseStand])

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .poseStand,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(resolution.tool, .none)
        XCTAssertEqual(resolution.action, .presentPoseStandSheet)
    }

    // MARK: - ParcelDivide & ParcelJoin Capabilities, Gateway, and Store Confirmation

    func testDivideAndJoinCapabilityProbingAndGatewayFallbacks() {
        let none = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(none.divideParcel)
        XCTAssertFalse(none.joinParcel)

        let divideOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "divideParcelWest:south:east:north:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(divideOnly.divideParcel)
        XCTAssertFalse(divideOnly.joinParcel)
        XCTAssertTrue(divideOnly.supportsAnyLandTransfer)

        let joinOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "parcelJoinWest:south:east:north:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(joinOnly.divideParcel)
        XCTAssertTrue(joinOnly.joinParcel)
        XCTAssertTrue(joinOnly.supportsSlice2AnyParcelMutation)

        let ownerId = UUID()
        let visitorId = UUID()
        let parcel = ParcelAdminParcel(localId: 42, ownerId: ownerId)
        let ownerAuth = ParcelAdminAuthorityContext(parcel: parcel, selfId: ownerId, groups: [])
        let visitorAuth = ParcelAdminAuthorityContext(parcel: parcel, selfId: visitorId, groups: [])
        let gateway = StubParcelAdminGateway()
        let selection = ParcelGridSelection(west: 0, south: 0, east: 16, north: 32)
        let divideReq = ParcelDivideRequest(parcelLocalId: 42, selection: selection)
        let joinReq = ParcelJoinRequest(parcelLocalId: 42, selection: selection)

        XCTAssertEqual(gateway.divideParcel(divideReq, authority: visitorAuth, hasSession: true), .notAuthorized)
        XCTAssertEqual(gateway.joinParcel(joinReq, authority: visitorAuth, hasSession: true), .notAuthorized)

        if case .unsupported = gateway.divideParcel(divideReq, authority: ownerAuth, hasSession: true) {
            // Expected honest unsupported state on stub gateway.
        } else {
            XCTFail("Expected .unsupported for authorized divideParcel on StubParcelAdminGateway")
        }
        if case .unsupported = gateway.joinParcel(joinReq, authority: ownerAuth, hasSession: true) {
            // Expected honest unsupported state on stub gateway.
        } else {
            XCTFail("Expected .unsupported for authorized joinParcel on StubParcelAdminGateway")
        }
    }

    func testTeleportStoreDivideAndJoinConfirmationViaOverlaySnapshotAndTimeout() async {
        await MainActor.run {
            let store = TeleportStore()
            let ownerId = UUID()
            let visitorId = UUID()
            let groupId = UUID()
            let parcel = ParcelSnapshot(
                localId: 91,
                name: "Pine Ridge",
                ownerId: groupId,
                groupId: groupId,
                isGroupOwned: true,
                area: 2048
            )
            store.bindSession(gridKey: "sl", name: "Resident")
            store.applyParcelCapabilities(.allLive)
            store.applyParcelInfo(parcel)
            store.applyRegionFlags(ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges)

            let baselineOverlay = MinimapParcelOverlay(
                regionHandle: 1234,
                gridWidth: 64,
                gridHeight: 64,
                cellSizeMetres: 4.0,
                cells: [UInt8](repeating: 0, count: 64 * 64),
                revision: 5
            )
            store.applyParcelOverlay(baselineOverlay, nowMonotonic: 100)

            var capturedDivide: ParcelDivideRequest?
            var capturedJoin: ParcelJoinRequest?
            store.divideParcelHandler = { req, _ in
                capturedDivide = req
                return .sent
            }
            store.joinParcelHandler = { req, _ in
                capturedJoin = req
                return .sent
            }

            let splitSelection = ParcelGridSelection(west: 0, south: 0, east: 16, north: 32)
            let officerGroups = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landDivideJoin.rawValue)]

            // Visitor rejected before invoking handler.
            XCTAssertEqual(
                store.divideParcel(splitSelection, selfId: visitorId, groups: [], nowMonotonic: 101),
                .notAuthorized
            )
            XCTAssertNil(capturedDivide)

            // Authorized group officer dispatches ParcelDivide and confirms on next ParcelOverlay revision.
            XCTAssertEqual(
                store.divideParcel(splitSelection, selfId: ownerId, groups: officerGroups, nowMonotonic: 102),
                .sent
            )
            XCTAssertEqual(capturedDivide, ParcelDivideRequest(parcelLocalId: 91, selection: splitSelection))
            XCTAssertTrue(store.parcelAdminSaving)

            let updatedOverlay = MinimapParcelOverlay(
                regionHandle: 1234,
                gridWidth: 64,
                gridHeight: 64,
                cellSizeMetres: 4.0,
                cells: [UInt8](repeating: 0x40, count: 64 * 64),
                revision: 6
            )
            store.applyParcelOverlay(updatedOverlay, nowMonotonic: 103)
            XCTAssertFalse(store.parcelAdminSaving)
            XCTAssertEqual(store.parcelAdminStatusMessage, "Subdivided parcel (confirmed by simulator).")

            // Join rejects single 4x4m unit, accepts multi-unit selection, and confirms on ParcelSnapshot update.
            let singleUnit = ParcelGridSelection(west: 0, south: 0, east: 4, north: 4)
            if case .failed = store.joinParcel(singleUnit, selfId: ownerId, groups: officerGroups, nowMonotonic: 110) {
                // Expected validation failure for single-unit join.
            } else {
                XCTFail("Expected .failed for single-unit join selection")
            }

            let joinSelection = ParcelGridSelection(west: 0, south: 0, east: 32, north: 32)
            XCTAssertEqual(
                store.joinParcel(joinSelection, selfId: ownerId, groups: officerGroups, nowMonotonic: 111),
                .sent
            )
            XCTAssertEqual(capturedJoin, ParcelJoinRequest(parcelLocalId: 91, selection: joinSelection))
            XCTAssertTrue(store.parcelAdminSaving)

            let mergedParcel = ParcelSnapshot(
                localId: 92,
                name: "Pine Ridge",
                ownerId: groupId,
                groupId: groupId,
                isGroupOwned: true,
                area: 3072
            )
            store.applyParcelInfo(mergedParcel, nowMonotonic: 112)
            XCTAssertFalse(store.parcelAdminSaving)
            XCTAssertEqual(store.parcelAdminStatusMessage, "Joined parcels (confirmed by simulator).")

            // Monotonic timeout surfaces timeout copy without faking confirmation.
            XCTAssertEqual(
                store.divideParcel(splitSelection, selfId: ownerId, groups: officerGroups, nowMonotonic: 200),
                .sent
            )
            XCTAssertTrue(store.parcelAdminSaving)
            store.checkParcelSaveWaitTimeout(nowMonotonic: 205.5)
            XCTAssertFalse(store.parcelAdminSaving)
            XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.saveTimeoutMessage)

            // Older linkpoint-base build without divide/join capability reports honest .unsupported.
            store.applyParcelCapabilities(.none)
            if case .unsupported = store.divideParcel(splitSelection, selfId: ownerId, groups: officerGroups, nowMonotonic: 210) {
                // Expected.
            } else {
                XCTFail("Expected .unsupported when divideParcel capability is false")
            }
        }
    }

    // MARK: - WorldToolsMenu Progressive Disclosure & Unified Icon Registry

    func testWorldToolsMenuCategoriesCoverAllItemsAndDefaultCollapsed() {
        XCTAssertEqual(
            WorldToolsCategory.allCases,
            [.cameraPhoto, .avatarAppearance, .navigationWorld, .diagnostics]
        )
        XCTAssertTrue(
            WorldToolsMenu.defaultExpandedCategories.isEmpty,
            "All 4 workflow accordions must default to collapsed"
        )
        XCTAssertEqual(WorldToolsMenu.maxQuickTools, 6)
        XCTAssertGreaterThanOrEqual(WorldToolsMenu.minTouchTargetPt, 48)

        let registryByKey = Dictionary(uniqueKeysWithValues: LinkpointIcons.all.map { ($0.key, $0) })
        let allCategories = Set(WorldToolsCategory.allCases)
        for category in WorldToolsCategory.allCases {
            XCTAssertFalse(category.title.isEmpty)
            XCTAssertFalse(category.icon.systemName.isEmpty)
            XCTAssertEqual(
                registryByKey[category.icon.key],
                category.icon,
                "Category \(category.rawValue) icon \(category.icon.key) must exist in LinkpointIcons.all"
            )
        }

        for item in WorldToolsMenuItem.allCases {
            XCTAssertTrue(Set([item.category]).isSubset(of: allCategories))
            XCTAssertFalse(item.testTag.isEmpty)
            XCTAssertFalse(item.icon.systemName.isEmpty)
            XCTAssertEqual(item.systemImage, item.icon.systemName)
            XCTAssertEqual(
                registryByKey[item.icon.key],
                item.icon,
                "Item \(item) icon \(item.icon.key) must exist in LinkpointIcons.all"
            )
        }
    }

    func testWorldToolsMenuCapsQuickToolsAtSixAndRoutesSafetyControlsToTopStrip() {
        var cockpit = WorldCockpitState()
        cockpit.isConnected = true
        cockpit.visualLensAvailable = true
        cockpit.buildStudioAvailable = true
        cockpit.poserAvailable = true
        cockpit.poseStandAvailable = true
        cockpit.outfitsAvailable = true
        cockpit.avatarHealthAvailable = true
        cockpit.animationExplorerAvailable = true
        cockpit.scriptDebugAvailable = true
        cockpit.soundExplorerAvailable = true
        cockpit.rlvaEnabled = true
        cockpit.rlvaRestrictionCount = 3
        cockpit.developerMode = true
        cockpit.diagnosticPickMode = false
        cockpit.mcpAgentAvailable = true
        cockpit.mcpRunning = true

        let menu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems,
            onToggleRenderStats: {}
        )

        // Even with all 22+ tools enabled, Quick Tools is strictly capped at 6.
        XCTAssertGreaterThanOrEqual(menu.visibleItems.count, 20)
        XCTAssertEqual(menu.quickTools.count, WorldToolsMenu.maxQuickTools)
        XCTAssertLessThanOrEqual(menu.quickTools.count, 6)
        XCTAssertEqual(
            menu.quickTools,
            [.photo, .camera, .search, .quickTouch, .gestures, .pictureInPicture]
        )

        // Active safety controls surface in the top Safety strip and never leak into Quick Tools or accordions.
        XCTAssertEqual(menu.safetyItems, [.rlva, .mcpKillSwitch])
        let safetySet = Set(menu.safetyItems)
        XCTAssertTrue(safetySet.isDisjoint(with: Set(menu.quickTools)))
        for safetyItem in menu.safetyItems {
            XCTAssertTrue(safetyItem.isSafetyControl)
        }
        for category in WorldToolsCategory.allCases {
            XCTAssertTrue(safetySet.isDisjoint(with: Set(menu.categoryItems(for: category))))
        }

        // Non-safety visible items partition cleanly across the 4 workflow categories.
        let categorizedItems = WorldToolsCategory.allCases.flatMap { menu.categoryItems(for: $0) }
        let nonSafetyVisible = menu.visibleItems.filter { !$0.isSafetyControl }
        XCTAssertEqual(Set(categorizedItems), Set(nonSafetyVisible))
        XCTAssertEqual(categorizedItems.count, nonSafetyVisible.count)

        // Diagnostics badge count includes the conditional Render Stats chip when wired.
        let menuWithoutStats = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems,
            onToggleRenderStats: nil
        )
        XCTAssertEqual(
            menu.categoryToolCount(for: .diagnostics),
            menuWithoutStats.categoryToolCount(for: .diagnostics) + 1
        )
        XCTAssertEqual(RenderStatsHudPolicy.toggleChipIdentifier, "world_render_stats_chip")
    }
}
