import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupNoticeComposerTests: XCTestCase {
    // MARK: - GroupNoticePowers & GroupMembership

    func testGroupNoticePowersBitPositionsAndMembershipGating() {
        XCTAssertEqual(GroupNoticePowers.sendNotices, 1 << 42)
        XCTAssertEqual(GroupNoticePowers.receiveNotices, 1 << 43)

        let groupId = UUID()
        let officer = GroupMembership(
            id: groupId,
            name: "Builders Guild",
            acceptNotices: true,
            powers: GroupNoticePowers.sendNotices | GroupNoticePowers.receiveNotices,
            listInProfile: false
        )
        XCTAssertTrue(officer.canSendNotices)
        XCTAssertTrue(officer.canReceiveNotices)
        XCTAssertFalse(officer.listInProfile)

        let regularMember = GroupMembership(
            id: groupId,
            name: "Builders Guild",
            acceptNotices: true,
            powers: GroupNoticePowers.receiveNotices | ParcelGroupPowers.landChangeIdentity.rawValue
        )
        XCTAssertFalse(regularMember.canSendNotices)
        XCTAssertTrue(regularMember.canReceiveNotices)
        XCTAssertTrue(regularMember.listInProfile)

        let noPowers = GroupMembership(
            id: groupId,
            name: "Builders Guild",
            acceptNotices: false,
            powers: 0
        )
        XCTAssertFalse(noPowers.canSendNotices)
        XCTAssertFalse(noPowers.canReceiveNotices)
    }

    // MARK: - LinkpointBaseCapabilities Probing

    func testLinkpointBaseCapabilitiesProbesGroupNoticeSelectors() {
        XCTAssertFalse(LinkpointBaseCapabilities.none.sendGroupNotice)
        XCTAssertFalse(LinkpointBaseCapabilities.none.requestGroupNotices)
        XCTAssertFalse(LinkpointBaseCapabilities.none.setGroupAcceptNotices)

        XCTAssertTrue(LinkpointBaseCapabilities.allLive.sendGroupNotice)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.requestGroupNotices)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.setGroupAcceptNotices)

        let supportedSelectors: Set<String> = [
            "sendGroupNoticeGroupId:subject:body:attachmentItemId:",
            "requestGroupNoticesGroupId:",
            "setGroupAcceptNoticesGroupId:acceptNotices:listInProfile:",
        ]
        let probed = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { supportedSelectors.contains($0) },
            groupInfoRespondsTo: { $0 == "powers" }
        )
        XCTAssertTrue(probed.sendGroupNotice)
        XCTAssertTrue(probed.requestGroupNotices)
        XCTAssertTrue(probed.setGroupAcceptNotices)
        XCTAssertTrue(probed.groupPowers)

        let legacy = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(legacy.sendGroupNotice)
        XCTAssertFalse(legacy.requestGroupNotices)
        XCTAssertFalse(legacy.setGroupAcceptNotices)
        XCTAssertFalse(legacy.groupPowers)
    }

    // MARK: - Notice Form Validation

    func testNoticeFormValidationEnforcesSubjectAndProtocolByteLimits() {
        if case .invalid = GroupNoticeComposerValidation.validate(subject: "", body: "Hello") {
            // Expected
        } else {
            XCTFail("Empty subject must be rejected")
        }

        if case .invalid = GroupNoticeComposerValidation.validate(subject: "   \n\t  ", body: "Hello") {
            // Expected
        } else {
            XCTFail("Whitespace-only subject must be rejected")
        }

        let valid = GroupNoticeComposerValidation.validate(
            subject: "  Weekend Store Release  ",
            body: "  Doors open at 6 PM SLT!  "
        )
        XCTAssertEqual(
            valid,
            .valid(.init(subject: "Weekend Store Release", body: "Doors open at 6 PM SLT!"))
        )

        // Text-only notice with empty body is allowed as long as subject is valid.
        let subjectOnly = GroupNoticeComposerValidation.validate(subject: "Quick update", body: "")
        XCTAssertEqual(subjectOnly, .valid(.init(subject: "Quick update", body: "")))

        // Exact 63 UTF-8 byte boundary passes; 64 bytes fails.
        let maxSubject = String(repeating: "a", count: 63)
        XCTAssertEqual(
            GroupNoticeComposerValidation.validate(subject: maxSubject, body: ""),
            .valid(.init(subject: maxSubject, body: ""))
        )
        let overSubject = String(repeating: "a", count: 64)
        if case .invalid = GroupNoticeComposerValidation.validate(subject: overSubject, body: "") {
            // Expected
        } else {
            XCTFail("64-byte subject must be rejected")
        }

        // Multibyte UTF-8 characters count by UTF-8 bytes (21 * 3 = 63 passes, 22 * 3 = 66 fails).
        let maxUtf8Subject = String(repeating: "日", count: 21)
        XCTAssertEqual(GroupNoticeComposerValidation.subjectUtf8ByteCount(maxUtf8Subject), 63)
        XCTAssertEqual(
            GroupNoticeComposerValidation.validate(subject: maxUtf8Subject, body: ""),
            .valid(.init(subject: maxUtf8Subject, body: ""))
        )
        let overUtf8Subject = String(repeating: "日", count: 22)
        if case .invalid = GroupNoticeComposerValidation.validate(subject: overUtf8Subject, body: "") {
            // Expected
        } else {
            XCTFail("66-byte UTF-8 subject must be rejected")
        }

        // Exact 511 UTF-8 byte body passes; 512 bytes fails.
        let maxBody = String(repeating: "b", count: 511)
        XCTAssertEqual(
            GroupNoticeComposerValidation.validate(subject: "Title", body: maxBody),
            .valid(.init(subject: "Title", body: maxBody))
        )
        let overBody = String(repeating: "b", count: 512)
        if case .invalid = GroupNoticeComposerValidation.validate(subject: "Title", body: overBody) {
            // Expected
        } else {
            XCTFail("512-byte body must be rejected")
        }
    }

    // MARK: - Attachment Eligibility & Generalized Picker Logic

    func testNoticeAttachmentPickerFiltersByCopyTransferPermissionsAndPreservesBuildStudio() {
        let rootId = UUID()
        let landmarksId = UUID()
        let texturesId = UUID()
        let trashId = UUID()

        let copyTransferMask = InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        let noCopyMask = InventoryPermissions.permTransfer
        let noTransferMask = InventoryPermissions.permCopy

        let eligibleLandmark = InventoryItemInfo(
            id: UUID(),
            parentId: landmarksId,
            name: "Mainstore Landmark",
            assetType: 3,
            description: "Teleport to store",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask,
            nextOwnerMask: noTransferMask
        )
        let eligibleNotecard = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Event Schedule",
            assetType: 7,
            description: "Lineup details",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask
        )
        let noCopyObject = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Gacha Rare",
            assetType: 6,
            description: "No copy item",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: noCopyMask
        )
        let noTransferObject = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Personal Gift",
            assetType: 6,
            description: "No transfer item",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: noTransferMask
        )
        let restrictedBaseMask = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Base Restricted",
            assetType: 7,
            description: "Base mask lacks transfer",
            assetId: UUID(),
            baseMask: noTransferMask,
            ownerMask: copyTransferMask
        )
        let folderAssetItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Pseudo Folder",
            assetType: 8,
            description: "",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask
        )
        let resolvedLink = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Link to Landmark",
            assetType: 24,
            description: "",
            assetId: eligibleLandmark.id,
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask
        )
        let brokenLink = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Broken Link",
            assetType: 24,
            description: "",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask
        )
        let trashedLandmark = InventoryItemInfo(
            id: UUID(),
            parentId: trashId,
            name: "Old Landmark",
            assetType: 3,
            description: "",
            assetId: UUID(),
            baseMask: copyTransferMask,
            ownerMask: copyTransferMask
        )
        let textureItem = InventoryItemInfo(
            id: UUID(),
            parentId: texturesId,
            name: "Wood Planks",
            assetType: 0,
            description: "Seamless",
            assetId: UUID(),
            baseMask: noTransferMask,
            ownerMask: noTransferMask
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                landmarksId: InventoryFolderInfo(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3, version: 1),
                texturesId: InventoryFolderInfo(id: texturesId, parentId: rootId, name: "Textures", typeDefault: 0, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            ],
            items: [
                rootId: [
                    eligibleNotecard,
                    noCopyObject,
                    noTransferObject,
                    restrictedBaseMask,
                    folderAssetItem,
                    resolvedLink,
                    brokenLink,
                ],
                landmarksId: [eligibleLandmark],
                texturesId: [textureItem],
                trashId: [trashedLandmark],
            ],
            loaded: [rootId, landmarksId, texturesId, trashId]
        )

        // Default folder for noticeAttachment is root; for Texture is Textures folder.
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(in: snapshot, filterMode: .noticeAttachment),
            rootId
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(in: snapshot, filterMode: .assetType(0)),
            texturesId
        )

        // Root folder in noticeAttachment mode lists child folders + only eligible items (notecard + resolved link).
        let rootEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: rootId,
            filterMode: .noticeAttachment,
            query: ""
        )
        XCTAssertFalse(rootEntries.isGlobalSearch)
        XCTAssertEqual(rootEntries.folders.count, 3)
        XCTAssertEqual(rootEntries.items.map(\.id), [eligibleNotecard.id, resolvedLink.id])

        // Resolving the link unwraps to the target landmark item ID (never the link's own ID).
        XCTAssertEqual(
            InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: resolvedLink)?.id,
            eligibleLandmark.id
        )
        XCTAssertNil(InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: brokenLink))
        XCTAssertNil(InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: trashedLandmark))
        XCTAssertNil(InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: noCopyObject))
        XCTAssertNil(InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: noTransferObject))
        XCTAssertNil(InventoryAssetPickerLogic.resolveNoticeAttachmentItem(in: snapshot, item: restrictedBaseMask))

        // Global search in noticeAttachment mode finds Mainstore Landmark but excludes Trash and ineligible items.
        let searchEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: rootId,
            filterMode: .noticeAttachment,
            query: "landmark"
        )
        XCTAssertTrue(searchEntries.isGlobalSearch)
        XCTAssertEqual(
            Set(searchEntries.items.map(\.id)),
            Set([eligibleLandmark.id, resolvedLink.id])
        )

        // Existing Build Studio Texture mode still works (even for no-transfer textures).
        let textureEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: texturesId,
            assetType: 0,
            query: ""
        )
        XCTAssertEqual(textureEntries.items.map(\.id), [textureItem.id])
    }

    // MARK: - SocialChatStore Callback Dispatch & Gating

    @MainActor
    func testSocialChatStoreSendNoticeGatingAndDispatch() {
        let store = SocialChatStore(chatLogStore: nil)
        let groupId = UUID()
        let attachmentId = UUID()

        var sentPayloads: [(UUID, String, String, UUID?)] = []
        var refreshedGroups: [UUID] = []

        store.onSendGroupNotice = { gid, subject, body, itemId, completion in
            sentPayloads.append((gid, subject, body, itemId))
            completion(.success(()))
        }
        store.onRequestGroupNotices = { gid in
            refreshedGroups.append(gid)
            return true
        }

        // Fail closed when capability is missing even if member has GP_NOTICES_SEND.
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Event Hosts",
                acceptNotices: true,
                powers: GroupNoticePowers.sendNotices
            ),
        ])
        XCTAssertFalse(store.canPublishGroupNotice(groupId: groupId))
        XCTAssertEqual(
            store.publishGroupNotice(groupId: groupId, subject: "Live Set", body: "Starts now"),
            .unsupported
        )
        XCTAssertTrue(sentPayloads.isEmpty)

        // Enable capabilities; remove GP_NOTICES_SEND -> fail closed with .unauthorized.
        store.applyMuteCapabilities(LinkpointBaseCapabilities(
            groupPowers: true,
            sendGroupNotice: true,
            requestGroupNotices: true,
            setGroupAcceptNotices: true
        ))
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Event Hosts",
                acceptNotices: true,
                powers: GroupNoticePowers.receiveNotices
            ),
        ])
        XCTAssertFalse(store.canPublishGroupNotice(groupId: groupId))
        XCTAssertEqual(
            store.publishGroupNotice(groupId: groupId, subject: "Live Set", body: "Starts now"),
            .unauthorized
        )
        XCTAssertTrue(sentPayloads.isEmpty)

        // Grant GP_NOTICES_SEND -> invalid subject fails before dispatch.
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Event Hosts",
                acceptNotices: true,
                powers: GroupNoticePowers.sendNotices
            ),
        ])
        XCTAssertTrue(store.canPublishGroupNotice(groupId: groupId))
        if case .invalidInput = store.publishGroupNotice(groupId: groupId, subject: "   ", body: "Body") {
            // Expected
        } else {
            XCTFail("Blank subject must return .invalidInput")
        }
        XCTAssertTrue(sentPayloads.isEmpty)

        // c767 guard: a valid notice while disconnected surfaces the
        // reconnecting copy and never dispatches (draft preserved).
        XCTAssertEqual(
            store.publishGroupNotice(groupId: groupId, subject: "Live Set", body: "Starts now"),
            .failed("Not connected. Reconnect to send a group notice.")
        )
        XCTAssertTrue(sentPayloads.isEmpty)

        store.bindSession(gridKey: "test-grid", name: "Tester")

        // Valid notice with attachment dispatches and refreshes group notices.
        let outcome = store.publishGroupNotice(
            groupId: groupId,
            subject: "  Store Opening  ",
            body: "  Grab your gift!  ",
            attachmentItemId: attachmentId
        )
        XCTAssertEqual(outcome, .sent)
        XCTAssertEqual(sentPayloads.count, 1)
        XCTAssertEqual(sentPayloads[0].0, groupId)
        XCTAssertEqual(sentPayloads[0].1, "Store Opening")
        XCTAssertEqual(sentPayloads[0].2, "Grab your gift!")
        XCTAssertEqual(sentPayloads[0].3, attachmentId)
        XCTAssertEqual(refreshedGroups, [groupId])

        // Bridge send failure returns .failed without refreshing.
        struct BridgeSendError: LocalizedError {
            var errorDescription: String? { "Bridge send failed." }
        }
        store.onSendGroupNotice = { _, _, _, _, completion in
            completion(.failure(BridgeSendError()))
        }
        let failOutcome = store.publishGroupNotice(groupId: groupId, subject: "Retry", body: "")
        if case .failed = failOutcome {
            // Expected
        } else {
            XCTFail("Bridge failure must return .failed")
        }
        XCTAssertEqual(refreshedGroups, [groupId])
    }

    @MainActor
    func testSocialChatStoreRequestNoticesAndSetAcceptNotices() {
        let store = SocialChatStore(chatLogStore: nil)
        let groupId = UUID()

        var requestedGroups: [UUID] = []
        var acceptUpdates: [(UUID, Bool, Bool)] = []

        store.onRequestGroupNotices = { gid in
            requestedGroups.append(gid)
            return true
        }
        store.onSetGroupAcceptNotices = { gid, accept, listInProfile in
            acceptUpdates.append((gid, accept, listInProfile))
            return true
        }

        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Creators Club",
                acceptNotices: true,
                powers: GroupNoticePowers.receiveNotices,
                listInProfile: false
            ),
        ])

        // Fail closed when capabilities are off.
        XCTAssertFalse(store.requestGroupNotices(groupId: groupId))
        XCTAssertFalse(store.setGroupAcceptNotices(groupId: groupId, acceptNotices: false))
        XCTAssertTrue(requestedGroups.isEmpty)
        XCTAssertTrue(acceptUpdates.isEmpty)

        // Enable capabilities.
        store.applyMuteCapabilities(LinkpointBaseCapabilities(
            requestGroupNotices: true,
            setGroupAcceptNotices: true
        ))

        XCTAssertTrue(store.requestGroupNotices(groupId: groupId))
        XCTAssertEqual(requestedGroups, [groupId])

        XCTAssertTrue(store.setGroupAcceptNotices(groupId: groupId, acceptNotices: false))
        XCTAssertEqual(acceptUpdates.count, 1)
        XCTAssertEqual(acceptUpdates[0].0, groupId)
        XCTAssertFalse(acceptUpdates[0].1)
        XCTAssertFalse(acceptUpdates[0].2) // listInProfile preserved
        XCTAssertEqual(store.groupMemberships.first?.acceptNotices, false)
        XCTAssertEqual(store.groupMemberships.first?.listInProfile, false)
    }
}
