import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupNoticeHistoryAndComposerTests: XCTestCase {
    // MARK: - GroupMembership Send-Notice Permission (`1 << 42`)

    func testGroupMembershipCanSendNoticesChecksBit42() {
        let groupId = UUID()
        let sendBit: UInt64 = 1 << 42
        XCTAssertEqual(GroupMembership.sendNoticesPowerMask, sendBit)

        let exactBit = GroupMembership(id: groupId, name: "Hosts", acceptNotices: true, powers: sendBit)
        XCTAssertTrue(exactBit.canSendNotices)

        let combinedBits = GroupMembership(
            id: groupId,
            name: "Officers",
            acceptNotices: true,
            powers: sendBit | (1 << 15) | (1 << 48)
        )
        XCTAssertTrue(combinedBits.canSendNotices)

        let noPowers = GroupMembership(id: groupId, name: "Members", acceptNotices: true, powers: 0)
        XCTAssertFalse(noPowers.canSendNotices)

        let adjacentBitsOnly = GroupMembership(
            id: groupId,
            name: "Adjacent",
            acceptNotices: true,
            powers: (1 << 41) | (1 << 43)
        )
        XCTAssertFalse(adjacentBitsOnly.canSendNotices)
    }

    // MARK: - Merged Chronological Notice Deduplication

    func testMergeGroupNoticeItemsDeduplicatesByUuidAndSortsNewestFirst() {
        let groupId = UUID()
        let otherGroupId = UUID()
        let sharedId = UUID()
        let summaryOnlyId = UUID()
        let liveOnlyId = UUID()
        let otherGroupNoticeId = UUID()

        let summaries: [UUID: [GroupNoticeSummaryRow]] = [
            groupId: [
                GroupNoticeSummaryRow(
                    id: sharedId,
                    groupId: groupId,
                    groupName: "—",
                    fromName: "DJ Nova",
                    subject: "Friday Set",
                    timestampMs: 2_000,
                    hasAttachment: true,
                    attachmentAssetType: 3
                ),
                GroupNoticeSummaryRow(
                    id: summaryOnlyId,
                    groupId: groupId,
                    groupName: "—",
                    fromName: "Host Aria",
                    subject: "Earlier Notice",
                    timestampMs: 1_000,
                    hasAttachment: false,
                    attachmentAssetType: nil
                ),
            ],
            otherGroupId: [
                GroupNoticeSummaryRow(
                    id: otherGroupNoticeId,
                    groupId: otherGroupId,
                    groupName: "Other Group",
                    fromName: "Kai",
                    subject: "Other Group Event",
                    timestampMs: 4_000,
                    hasAttachment: false,
                    attachmentAssetType: nil
                ),
            ],
        ]

        let fullNotices = [
            GroupNoticeRow(
                id: sharedId,
                groupId: groupId,
                groupName: "—",
                fromName: "DJ Nova",
                subject: "Friday Set",
                body: "Full body fetched via dialog 37",
                timestampMs: 2_000,
                hasAttachment: true,
                attachmentAssetType: 3,
                attachmentName: "Club Landmark",
                attachmentState: .accepted
            ),
            GroupNoticeRow(
                id: liveOnlyId,
                groupId: groupId,
                groupName: "—",
                fromName: "Host Aria",
                subject: "Live Breaking Notice",
                body: "Arrived live during session",
                timestampMs: 3_000,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            ),
        ]

        let groupMerged = mergeGroupNoticeItems(
            summariesByGroup: summaries,
            fullNotices: fullNotices,
            groupId: groupId,
            groupNames: [groupId: "Synthwave Club"]
        )

        XCTAssertEqual(groupMerged.map(\.id), [liveOnlyId, sharedId, summaryOnlyId])
        XCTAssertNotNil(groupMerged[0].fullNotice)
        XCTAssertNotNil(groupMerged[1].fullNotice)
        XCTAssertEqual(groupMerged[1].fullNotice?.body, "Full body fetched via dialog 37")
        XCTAssertEqual(groupMerged[1].fullNotice?.attachmentState, .accepted)
        XCTAssertEqual(groupMerged[1].groupName, "Synthwave Club")
        XCTAssertNotNil(groupMerged[2].summaryNotice)
        XCTAssertEqual(groupMerged[2].groupName, "Synthwave Club")

        let allMerged = mergeGroupNoticeItems(
            summariesByGroup: summaries,
            fullNotices: fullNotices,
            groupId: nil,
            groupNames: [groupId: "Synthwave Club", otherGroupId: "Builders Guild"]
        )
        XCTAssertEqual(allMerged.map(\.id), [otherGroupNoticeId, liveOnlyId, sharedId, summaryOnlyId])
        XCTAssertEqual(allMerged[0].groupName, "Builders Guild")
    }

    // MARK: - Composer Validation (Non-Empty Subject + 512-Char Body Limit)

    func testComposerValidatorRejectsEmptyOrWhitespaceSubject() {
        let emptyResult = GroupNoticeComposerValidator.validate(subject: "", body: "Hello residents")
        XCTAssertFalse(emptyResult.isValid)
        XCTAssertEqual(emptyResult.error, .emptySubject)

        let whitespaceResult = GroupNoticeComposerValidator.validate(subject: "   \n\t ", body: "Hello")
        XCTAssertFalse(whitespaceResult.isValid)
        XCTAssertEqual(whitespaceResult.error, .emptySubject)
    }

    func testComposerValidatorEnforces512CharacterBodyLimit() {
        let exactBody = String(repeating: "a", count: 512)
        let exactResult = GroupNoticeComposerValidator.validate(subject: "  Event Tonight  ", body: exactBody)
        XCTAssertTrue(exactResult.isValid)
        XCTAssertEqual(exactResult.trimmedSubject, "Event Tonight")
        XCTAssertEqual(exactResult.bodyCharacterCount, 512)
        XCTAssertEqual(exactResult.remainingBodyCharacters, 0)
        XCTAssertNil(exactResult.error)

        let overBody = String(repeating: "b", count: 513)
        let overResult = GroupNoticeComposerValidator.validate(subject: "Too Long", body: overBody)
        XCTAssertFalse(overResult.isValid)
        XCTAssertEqual(overResult.bodyCharacterCount, 513)
        XCTAssertEqual(overResult.remainingBodyCharacters, -1)
        XCTAssertEqual(overResult.error, .bodyTooLong(currentCount: 513, maxLength: 512))
    }

    // MARK: - Inventory Attachment Picker Logic

    func testAttachmentPickerAllowsTransferableItemsAndBlocksNonTransferableOrLinks() {
        let rootId = UUID()
        let landmarkId = UUID()
        let notecardId = UUID()
        let noTransferId = UUID()
        let linkId = UUID()

        let rootFolder = InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1)
        let landmark = InventoryItemInfo(
            id: landmarkId,
            parentId: rootId,
            name: "Club Rooftop",
            assetType: 3,
            description: "Teleport here",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCMT
        )
        let notecard = InventoryItemInfo(
            id: notecardId,
            parentId: rootId,
            name: "Event Schedule",
            assetType: 7,
            description: "Weekly lineup",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCMT
        )
        let noTransferObject = InventoryItemInfo(
            id: noTransferId,
            parentId: rootId,
            name: "Personal HUD",
            assetType: 6,
            description: "No transfer",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let linkItem = InventoryItemInfo(
            id: linkId,
            parentId: rootId,
            name: "Shortcut",
            assetType: 24,
            description: "Link",
            assetId: landmarkId,
            ownerMask: InventoryPermissions.permCMT
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [rootId: rootFolder],
            items: [rootId: [landmark, notecard, noTransferObject, linkItem]],
            loaded: [rootId]
        )

        XCTAssertTrue(GroupNoticeAttachmentPickerLogic.canAttach(in: snapshot, item: landmark))
        XCTAssertTrue(GroupNoticeAttachmentPickerLogic.canAttach(in: snapshot, item: notecard))
        XCTAssertFalse(GroupNoticeAttachmentPickerLogic.canAttach(in: snapshot, item: noTransferObject))
        XCTAssertEqual(
            GroupNoticeAttachmentPickerLogic.evaluateItem(in: snapshot, item: noTransferObject).blockedReason,
            .notTransferable
        )
        XCTAssertFalse(GroupNoticeAttachmentPickerLogic.canAttach(in: snapshot, item: linkItem))
        XCTAssertEqual(
            GroupNoticeAttachmentPickerLogic.evaluateItem(in: snapshot, item: linkItem).blockedReason,
            .link
        )

        let selection = GroupNoticeAttachmentPickerLogic.selection(for: landmark)
        XCTAssertEqual(selection, GroupNoticeAttachmentSelection(id: landmarkId, name: "Club Rooftop", assetType: 3))

        let filtered = GroupNoticeAttachmentPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: rootId,
            query: "schedule"
        )
        XCTAssertTrue(filtered.isGlobalSearch)
        XCTAssertEqual(filtered.items.map(\.id), [notecardId])
    }

    // MARK: - SocialChatStore Lifecycle & Permission-Gated Send

    @MainActor
    func testSocialChatStoreRefreshDetailFetchAndAttachmentStatePreservation() {
        let store = SocialChatStore(chatLogStore: nil)
        let groupId = UUID()
        let noticeId = UUID()
        var requestedGroupIds: [UUID] = []
        var requestedNoticeIds: [UUID] = []

        store.onRequestGroupNotices = { id in
            requestedGroupIds.append(id)
            return true
        }
        store.onRequestGroupNotice = { id in
            requestedNoticeIds.append(id)
            return true
        }

        store.bindSession(gridKey: "agni", name: "Tester Resident")
        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Music Guild", acceptNotices: true, powers: 0),
        ])

        store.refreshGroupChat()
        XCTAssertEqual(requestedGroupIds, [groupId])
        XCTAssertTrue(store.loadingNoticeListGroupIds.contains(groupId))

        store.applyGroupNoticeSummaries([
            groupId: [
                GroupNoticeSummaryRow(
                    id: noticeId,
                    groupId: groupId,
                    groupName: "Music Guild",
                    fromName: "DJ Echo",
                    subject: "Weekend Show",
                    timestampMs: 5_000,
                    hasAttachment: true,
                    attachmentAssetType: 3
                ),
            ],
        ])
        XCTAssertFalse(store.loadingNoticeListGroupIds.contains(groupId))
        XCTAssertEqual(store.mergedNotices(for: groupId).count, 1)
        XCTAssertNotNil(store.mergedNotices(for: groupId).first?.summaryNotice)

        XCTAssertTrue(store.requestGroupNoticeDetail(noticeId: noticeId, groupId: groupId))
        XCTAssertEqual(requestedNoticeIds, [noticeId])
        XCTAssertTrue(store.loadingNoticeDetailIds.contains(noticeId))

        let fullNotice = GroupNoticeRow(
            id: noticeId,
            groupId: groupId,
            groupName: "Music Guild",
            fromName: "DJ Echo",
            subject: "Weekend Show",
            body: "Doors open at 6 PM SLT",
            timestampMs: 5_000,
            hasAttachment: true,
            attachmentAssetType: 3,
            attachmentName: "Venue LM",
            attachmentState: .available
        )
        store.applyGroupNotices([fullNotice])
        XCTAssertFalse(store.loadingNoticeDetailIds.contains(noticeId))
        XCTAssertEqual(store.mergedNotices(for: groupId).count, 1)
        XCTAssertEqual(store.mergedNotices(for: groupId).first?.fullNotice?.body, "Doors open at 6 PM SLT")

        store.answerGroupNoticeAttachment(notice: fullNotice, accept: true)
        XCTAssertEqual(store.groupNotices.first?.attachmentState, .accepted)

        // Subsequent core emission with `.available` preserves shell-local `.accepted`
        store.applyGroupNotices([fullNotice])
        XCTAssertEqual(store.groupNotices.first?.attachmentState, .accepted)
    }

    @MainActor
    func testSocialChatStorePermissionGatedSendAndPostSendRefresh() {
        let store = SocialChatStore(chatLogStore: nil)
        let authorizedGroupId = UUID()
        let readOnlyGroupId = UUID()
        let attachmentId = UUID()

        var sentPayloads: [(UUID, String, String, UUID?)] = []
        var refreshedGroupIds: [UUID] = []

        store.onSendGroupNotice = { groupId, subject, body, attachmentItemId, completion in
            sentPayloads.append((groupId, subject, body, attachmentItemId))
            completion(.success(()))
        }
        store.onRequestGroupNotices = { groupId in
            refreshedGroupIds.append(groupId)
            return true
        }

        store.bindSession(gridKey: "agni", name: "Officer Resident")
        store.applyGroupMemberships([
            GroupMembership(
                id: authorizedGroupId,
                name: "Officers Group",
                acceptNotices: true,
                powers: GroupMembership.sendNoticesPowerMask
            ),
            GroupMembership(
                id: readOnlyGroupId,
                name: "Member Group",
                acceptNotices: true,
                powers: 0
            ),
        ])

        XCTAssertTrue(store.canSendGroupNotice(groupId: authorizedGroupId))
        XCTAssertFalse(store.canSendGroupNotice(groupId: readOnlyGroupId))
        XCTAssertEqual(store.authorizedNoticeGroups.map(\.id), [authorizedGroupId])

        let unauthorizedResult = store.sendGroupNotice(
            groupId: readOnlyGroupId,
            subject: "Hello",
            body: "Not allowed"
        )
        XCTAssertEqual(unauthorizedResult, .unauthorized)
        XCTAssertTrue(sentPayloads.isEmpty)

        let invalidResult = store.sendGroupNotice(
            groupId: authorizedGroupId,
            subject: "   ",
            body: "Missing subject"
        )
        XCTAssertEqual(invalidResult, .validationFailed(.emptySubject))
        XCTAssertTrue(sentPayloads.isEmpty)

        let sentResult = store.sendGroupNotice(
            groupId: authorizedGroupId,
            subject: "  Party Tonight  ",
            body: "  Join us on the rooftop!  ",
            attachmentItemId: attachmentId
        )
        XCTAssertEqual(sentResult, .sent)
        XCTAssertEqual(sentPayloads.count, 1)
        XCTAssertEqual(sentPayloads[0].0, authorizedGroupId)
        XCTAssertEqual(sentPayloads[0].1, "Party Tonight")
        XCTAssertEqual(sentPayloads[0].2, "Join us on the rooftop!")
        XCTAssertEqual(sentPayloads[0].3, attachmentId)
        XCTAssertEqual(refreshedGroupIds, [authorizedGroupId])
        XCTAssertEqual(store.noticeStatusByGroup[authorizedGroupId]?.isError, false)

        store.clearGroupChat()
        XCTAssertTrue(store.groupNoticeSummariesByGroup.isEmpty)
        XCTAssertTrue(store.loadingNoticeListGroupIds.isEmpty)
        XCTAssertTrue(store.loadingNoticeDetailIds.isEmpty)
        XCTAssertTrue(store.noticeStatusByGroup.isEmpty)
        XCTAssertNil(store.globalNoticeStatus)
    }

    @MainActor
    func testSocialChatStoreOfflineRefreshAndDetailFetchReportErrorCleanly() {
        let store = SocialChatStore(chatLogStore: nil)
        let groupId = UUID()
        let noticeId = UUID()

        XCTAssertFalse(store.refreshGroupNotices(groupId: groupId))
        XCTAssertEqual(store.noticeStatusByGroup[groupId]?.isError, true)
        XCTAssertFalse(store.loadingNoticeListGroupIds.contains(groupId))

        XCTAssertFalse(store.requestGroupNoticeDetail(noticeId: noticeId, groupId: groupId))
        XCTAssertEqual(store.noticeStatusByGroup[groupId]?.isError, true)
        XCTAssertFalse(store.loadingNoticeDetailIds.contains(noticeId))
    }
}
