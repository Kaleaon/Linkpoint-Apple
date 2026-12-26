import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests covering the pure-Swift social view helpers:
/// - Local chat mention filtering (`kind != .system`)
/// - 1:1 IM partner thread grouping (`ImThreadGrouper`)
/// - Friends and Nearby directory search & sort (`FriendsDirectory`)
final class SocialViewsTests: XCTestCase {
    // MARK: - Local chat mention filtering (kind != .system)

    func testLocalMentionMatchesOnLocalChat() {
        XCTAssertTrue(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Hey @Kaleaon, are you nearby?",
            fromName: "Alice Liddell",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
        XCTAssertTrue(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Kaleaon: check this out",
            fromName: "Alice Liddell",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
    }

    func testLocalMentionMatchesOnObjectIm() {
        XCTAssertTrue(LocalChatMentionFilter.isMention(
            kind: .objectIm,
            text: "Welcome @Kaleaon Resident to the plaza!",
            fromName: "Greeter Bot",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
    }

    func testLocalMentionExcludedForSystemLines() {
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .system,
            text: "@Kaleaon Resident entered the region.",
            fromName: "Second Life",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
    }

    func testLocalMentionExcludedForOutgoingHistorySelfAndNilName() {
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Testing @Kaleaon",
            fromName: "Kaleaon Resident",
            outgoing: true,
            history: false,
            fullName: "Kaleaon Resident"
        ))
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Old @Kaleaon ping",
            fromName: "Alice Liddell",
            outgoing: false,
            history: true,
            fullName: "Kaleaon Resident"
        ))
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Self @Kaleaon ping",
            fromName: "Kaleaon Resident",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Hey @Kaleaon",
            fromName: "Alice Liddell",
            outgoing: false,
            history: false,
            fullName: nil
        ))
        XCTAssertFalse(LocalChatMentionFilter.isMention(
            kind: .local,
            text: "Kaleaons are here",
            fromName: "Alice Liddell",
            outgoing: false,
            history: false,
            fullName: "Kaleaon Resident"
        ))
    }

    // MARK: - 1:1 IM partner grouping

    func testImThreadGrouperGroupsByPartnerAndSortsLatestFirst() {
        let aliceId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let bobId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let entries: [ImChatEntry] = [
            ImChatEntry(
                id: 1, partnerId: aliceId, fromId: aliceId,
                fromName: "Alice Liddell", text: "Hi!", outgoing: false,
                timestampMs: 1_000, offline: false, history: false, isMention: false
            ),
            ImChatEntry(
                id: 2, partnerId: bobId, fromId: bobId,
                fromName: "Bob Builder", text: "Yo", outgoing: false,
                timestampMs: 3_000, offline: false, history: false, isMention: false
            ),
            ImChatEntry(
                id: 3, partnerId: aliceId, fromId: nil,
                fromName: "Kaleaon Resident", text: "Hello back", outgoing: true,
                timestampMs: 2_000, offline: false, history: false, isMention: false
            ),
        ]

        let summaries = ImThreadGrouper.group(entries: entries)
        XCTAssertEqual(summaries.count, 2)
        // Bob has timestamp 3_000 > Alice's 2_000.
        XCTAssertEqual(summaries[0].id, bobId)
        XCTAssertEqual(summaries[0].partnerName, "Bob Builder")
        XCTAssertEqual(summaries[0].entries.map(\.id), [2])

        XCTAssertEqual(summaries[1].id, aliceId)
        XCTAssertEqual(summaries[1].partnerName, "Alice Liddell")
        XCTAssertEqual(summaries[1].entries.map(\.id), [1, 3])
        XCTAssertEqual(summaries[1].lastEntry?.id, 3)
    }

    func testImThreadGrouperResolvesOutgoingOnlyPartnerNameFromFriendsAndNearby() {
        let friendId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let nearbyId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let entries: [ImChatEntry] = [
            ImChatEntry(
                id: 10, partnerId: friendId, fromId: nil,
                fromName: "Kaleaon Resident", text: "Ping friend", outgoing: true,
                timestampMs: 5_000, offline: false, history: false, isMention: false
            ),
            ImChatEntry(
                id: 11, partnerId: nearbyId, fromId: nil,
                fromName: "Kaleaon Resident", text: "Ping nearby", outgoing: true,
                timestampMs: 4_000, offline: false, history: false, isMention: false
            ),
        ]
        let friends = [FriendRow(id: friendId, name: "Cara Friend", online: true)]
        let nearby = [NearbyResidentRow(id: nearbyId, name: "Dan Nearby", distanceMetres: 8.5, isFriend: false)]

        let summaries = ImThreadGrouper.group(entries: entries, friends: friends, nearby: nearby)
        XCTAssertEqual(summaries.count, 2)
        XCTAssertEqual(summaries[0].partnerName, "Cara Friend")
        XCTAssertEqual(summaries[1].partnerName, "Dan Nearby")
    }

    func testImThreadGrouperIncludesEmptyPendingImTarget() {
        let targetId = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let target = ImTarget(partnerId: targetId, partnerName: "Eve Target")

        let summaries = ImThreadGrouper.group(entries: [], imTarget: target)
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries[0].id, targetId)
        XCTAssertEqual(summaries[0].partnerName, "Eve Target")
        XCTAssertTrue(summaries[0].entries.isEmpty)
        XCTAssertNil(summaries[0].lastEntry)
    }

    // MARK: - FriendsDirectory search & sort helpers

    func testFriendsDirectorySortsOnlineFirstThenAlphabetical() {
        let zOnline = FriendRow(id: UUID(), name: "Zoe Online", online: true)
        let aOffline = FriendRow(id: UUID(), name: "Alpha Offline", online: false)
        let bOnline = FriendRow(id: UUID(), name: "beta Online", online: true)
        let cOffline = FriendRow(id: UUID(), name: "Charlie Offline", online: false)

        let sorted = FriendsDirectory.sortFriends([aOffline, zOnline, cOffline, bOnline])
        XCTAssertEqual(sorted.map(\.name), [
            "beta Online",
            "Zoe Online",
            "Alpha Offline",
            "Charlie Offline",
        ])
    }

    func testFriendsDirectoryFiltersFriendsByNameAndUuidCaseInsensitive() {
        let aliceId = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let bobId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let friends = [
            FriendRow(id: aliceId, name: "Alice Wonderland", online: true),
            FriendRow(id: bobId, name: "Bob Builder", online: false),
        ]

        XCTAssertEqual(FriendsDirectory.filterFriends(friends, query: "  ").count, 2)
        XCTAssertEqual(FriendsDirectory.filterFriends(friends, query: "wonder").map(\.id), [aliceId])
        XCTAssertEqual(FriendsDirectory.filterFriends(friends, query: "aaaa-bbbb").map(\.id), [aliceId])
        XCTAssertEqual(FriendsDirectory.filterFriends(friends, query: "BUILDER").map(\.id), [bobId])
        XCTAssertTrue(FriendsDirectory.filterFriends(friends, query: "nonexistent").isEmpty)
    }

    func testFriendsDirectorySortsNearbyByDistanceAscendingNilLast() {
        let far = NearbyResidentRow(id: UUID(), name: "Far", distanceMetres: 45.0, isFriend: false)
        let unknown = NearbyResidentRow(id: UUID(), name: "AAA Unknown", distanceMetres: nil, isFriend: true)
        let near = NearbyResidentRow(id: UUID(), name: "Near", distanceMetres: 3.2, isFriend: true)
        let mid = NearbyResidentRow(id: UUID(), name: "Mid", distanceMetres: 12.0, isFriend: false)

        let sorted = FriendsDirectory.sortNearby([far, unknown, near, mid])
        XCTAssertEqual(sorted.map(\.name), ["Near", "Mid", "Far", "AAA Unknown"])
    }

    func testFriendsDirectoryFiltersNearbyByQuery() {
        let nearId = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!
        let nearby = [
            NearbyResidentRow(id: nearId, name: "River Song", distanceMetres: 6.0, isFriend: true),
            NearbyResidentRow(id: UUID(), name: "Pond Amy", distanceMetres: 18.0, isFriend: false),
        ]

        XCTAssertEqual(FriendsDirectory.filterNearby(nearby, query: "river").map(\.id), [nearId])
        XCTAssertEqual(FriendsDirectory.filterNearby(nearby, query: "99999999").map(\.id), [nearId])
        XCTAssertEqual(FriendsDirectory.filterNearby(nearby, query: "").count, 2)
    }

    // Mirror cycle 1082 (Android 90887b1a
    // nearbyWithIdentity): nil-UUID nearby rows
    // are dropped before count/list/actions;
    // partial-zero ids are kept.
    func testNearbyWithIdentityDropsNil1082() {
        let nilId = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000")!
        let partialId = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        let realId = UUID()
        func row(_ id: UUID) -> NearbyResidentRow {
            NearbyResidentRow(
                id: id, name: "Resident",
                distanceMetres: 4, isFriend: false)
        }
        XCTAssertEqual(
            FriendsDirectory.nearbyWithIdentity(
                [row(nilId), row(partialId), row(nilId), row(realId)]
            ).map(\.id),
            [partialId, realId])
        XCTAssertTrue(
            FriendsDirectory.nearbyWithIdentity([]).isEmpty)
    }

    func testMentionCandidatesFromCanonicalFriendAndNearbyRows() {
        let friends = [
            FriendRow(id: UUID(), name: "Alice Resident", online: true),
            FriendRow(id: UUID(), name: "Me Resident", online: true),
        ]
        let nearby = [
            NearbyResidentRow(id: UUID(), name: "Bob Resident", distanceMetres: 5, isFriend: false),
            NearbyResidentRow(id: UUID(), name: "Alice Resident", distanceMetres: 10, isFriend: true),
        ]
        let candidates = PeopleListHelper.mentionCandidates(
            friends: friends,
            nearby: nearby,
            extraNames: ["Cara Resident", "  ", "me resident"],
            excluding: "Me Resident"
        )
        XCTAssertEqual(candidates, ["Alice Resident", "Bob Resident", "Cara Resident"])
    }

    // MARK: - RadarFriendRights coupling & confirmation rules

    func testRadarFriendRightsOnlineBeforeMapCoupling() {
        // Enabling map from 0 automatically enables online as well.
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.map, enabled: true, in: 0),
            RadarFriendRights.online | RadarFriendRights.map
        )

        // Enabling map while modify is already granted preserves modify and enables online.
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.map, enabled: true, in: RadarFriendRights.modify),
            RadarFriendRights.all
        )

        // Disabling online clears both online and map while preserving modify.
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.online, enabled: false, in: RadarFriendRights.all),
            RadarFriendRights.modify
        )

        // Disabling map keeps online intact.
        XCTAssertEqual(
            RadarFriendRights.toggling(
                RadarFriendRights.map,
                enabled: false,
                in: RadarFriendRights.online | RadarFriendRights.map
            ),
            RadarFriendRights.online
        )

        // Enabling online alone does not enable map.
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.online, enabled: true, in: 0),
            RadarFriendRights.online
        )

        // Toggling modify does not affect online or map bits, and clamps out-of-range bits.
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.modify, enabled: true, in: 0xF0),
            RadarFriendRights.modify
        )
        XCTAssertEqual(
            RadarFriendRights.toggling(RadarFriendRights.modify, enabled: false, in: RadarFriendRights.all),
            RadarFriendRights.online | RadarFriendRights.map
        )

        // Bit presence helper respects clamping.
        XCTAssertTrue(RadarFriendRights.has(RadarFriendRights.map, in: RadarFriendRights.online | RadarFriendRights.map))
        XCTAssertFalse(RadarFriendRights.has(RadarFriendRights.modify, in: RadarFriendRights.online | RadarFriendRights.map))
        XCTAssertFalse(RadarFriendRights.has(0, in: RadarFriendRights.all))
    }

    func testRadarFriendRightsModifyGrantConfirmationRule() {
        XCTAssertTrue(RadarFriendRights.requiresConfirmation(toggling: RadarFriendRights.modify, enabled: true))
        XCTAssertFalse(RadarFriendRights.requiresConfirmation(toggling: RadarFriendRights.modify, enabled: false))
        XCTAssertFalse(RadarFriendRights.requiresConfirmation(toggling: RadarFriendRights.online, enabled: true))
        XCTAssertFalse(RadarFriendRights.requiresConfirmation(toggling: RadarFriendRights.map, enabled: true))
    }

    // MARK: - Group & IM Conversation Indexes

    func testImThreadGrouperComputesHasIncomingMentionForIncomingOutgoingAndEmptyTarget() {
        let incomingMentionPartner = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let outgoingMentionPartner = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        let pendingTargetPartner = UUID(uuidString: "10000000-0000-0000-0000-000000000003")!

        let entries: [ImChatEntry] = [
            ImChatEntry(
                id: 1,
                partnerId: incomingMentionPartner,
                fromId: incomingMentionPartner,
                fromName: "Alice",
                text: "Hello there",
                outgoing: false,
                timestampMs: 1_000,
                offline: false,
                history: false,
                isMention: false
            ),
            ImChatEntry(
                id: 2,
                partnerId: incomingMentionPartner,
                fromId: incomingMentionPartner,
                fromName: "Alice",
                text: "Hey @Kaleaon!",
                outgoing: false,
                timestampMs: 2_000,
                offline: false,
                history: false,
                isMention: true
            ),
            ImChatEntry(
                id: 3,
                partnerId: outgoingMentionPartner,
                fromId: nil,
                fromName: "Kaleaon Resident",
                text: "@Bob ping",
                outgoing: true,
                timestampMs: 3_000,
                offline: false,
                history: false,
                isMention: true
            ),
            ImChatEntry(
                id: 4,
                partnerId: outgoingMentionPartner,
                fromId: outgoingMentionPartner,
                fromName: "Bob",
                text: "Pong",
                outgoing: false,
                timestampMs: 4_000,
                offline: false,
                history: false,
                isMention: false
            ),
        ]

        let summaries = ImThreadGrouper.group(
            entries: entries,
            imTarget: ImTarget(partnerId: pendingTargetPartner, partnerName: "Cara Pending")
        )
        let byId = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0) })

        XCTAssertEqual(byId[incomingMentionPartner]?.hasIncomingMention, true)
        XCTAssertEqual(byId[outgoingMentionPartner]?.hasIncomingMention, false)
        XCTAssertEqual(byId[pendingTargetPartner]?.hasIncomingMention, false)

        let defaultSummary = ImConversationSummary(
            id: pendingTargetPartner,
            partnerName: "Cara Pending",
            entries: [],
            lastTimestampMs: nil
        )
        XCTAssertFalse(defaultSummary.hasIncomingMention)
    }

    func testMergeGroupConversationsPreservesOrderSessionNamesFirstNoticeNameAndFallback() {
        let memberId = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        let activeSessionId = UUID(uuidString: "20000000-0000-0000-0000-000000000002")!
        let chatOnlyId = UUID(uuidString: "20000000-0000-0000-0000-000000000003")!
        let noticeOnlyId = UUID(uuidString: "20000000-0000-0000-0000-000000000004")!

        let notices = [
            GroupNoticeRow(
                id: UUID(uuidString: "20000000-0000-0000-0000-000000000101")!,
                groupId: noticeOnlyId,
                groupName: "First Notice Guild",
                fromName: "Alice",
                subject: "First",
                body: "Body 1",
                timestampMs: 1_000,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            ),
            GroupNoticeRow(
                id: UUID(uuidString: "20000000-0000-0000-0000-000000000102")!,
                groupId: noticeOnlyId,
                groupName: "Second Notice Guild",
                fromName: "Bob",
                subject: "Second",
                body: "Body 2",
                timestampMs: 2_000,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            ),
        ]

        let merged = mergeGroupConversations(
            memberships: [GroupMembership(id: memberId, name: "Member Group", acceptNotices: true)],
            activeSessionIds: [memberId, activeSessionId, activeSessionId],
            chatSessionIds: [activeSessionId, chatOnlyId],
            notices: notices,
            sessionNames: [activeSessionId: "  Live Session Name  "]
        )

        XCTAssertEqual(merged, [
            GroupConversationRow(id: memberId, name: "Member Group", isMember: true),
            GroupConversationRow(id: activeSessionId, name: "Live Session Name", isMember: false),
            GroupConversationRow(id: chatOnlyId, name: "—", isMember: false),
            GroupConversationRow(id: noticeOnlyId, name: "First Notice Guild", isMember: false),
        ])
    }

    @MainActor
    func testSocialChatStoreGroupIndexesTrackMutationsMutesAndLogout() {
        let suiteName = "SocialViewsTests.groupIndexes.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        let memberGroupId = UUID(uuidString: "30000000-0000-0000-0000-000000000001")!
        let nonMemberSessionId = UUID(uuidString: "30000000-0000-0000-0000-000000000002")!
        let mutedOnlyChatGroupId = UUID(uuidString: "30000000-0000-0000-0000-000000000003")!
        let noticeOnlyGroupId = UUID(uuidString: "30000000-0000-0000-0000-000000000004")!
        let cleanSenderId = UUID(uuidString: "30000000-0000-0000-0000-000000000010")!
        let mutedSenderId = UUID(uuidString: "30000000-0000-0000-0000-000000000011")!
        let sharedNoticeId = UUID(uuidString: "30000000-0000-0000-0000-000000000101")!
        let summaryOnlyNoticeId = UUID(uuidString: "30000000-0000-0000-0000-000000000102")!
        let extraGroupNoticeId = UUID(uuidString: "30000000-0000-0000-0000-000000000103")!

        store.applyGroupMemberships([
            GroupMembership(id: memberGroupId, name: "Builders", acceptNotices: true),
        ])
        store.applyGroupChatSessions([
            GroupChatSessionRow(id: nonMemberSessionId, name: "Event Lounge", joined: true),
        ])
        store.applyGroupNoticeSummaries([
            memberGroupId: [
                GroupNoticeSummaryRow(
                    id: sharedNoticeId,
                    groupId: memberGroupId,
                    groupName: "Builders",
                    fromName: "Alice",
                    subject: "Build Night",
                    timestampMs: 1_000,
                    hasAttachment: false,
                    attachmentAssetType: nil
                ),
                GroupNoticeSummaryRow(
                    id: summaryOnlyNoticeId,
                    groupId: memberGroupId,
                    groupName: "Builders",
                    fromName: "Alice",
                    subject: "Archive Notice",
                    timestampMs: 900,
                    hasAttachment: false,
                    attachmentAssetType: nil
                ),
            ],
        ])
        store.applyGroupNotices([
            GroupNoticeRow(
                id: sharedNoticeId,
                groupId: memberGroupId,
                groupName: "Builders",
                fromName: "Alice",
                subject: "Build Night",
                body: "Full body",
                timestampMs: 1_000,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            ),
            GroupNoticeRow(
                id: extraGroupNoticeId,
                groupId: noticeOnlyGroupId,
                groupName: "Notice Guild",
                fromName: "Cara",
                subject: "Welcome",
                body: "Hello",
                timestampMs: 1_100,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            ),
        ])
        store.applyGroupChatEntries([
            GroupChatEntry(
                id: 1,
                groupId: memberGroupId,
                fromId: cleanSenderId,
                fromName: "Clean Sender",
                text: "First clean line",
                outgoing: false,
                timestampMs: 1_000,
                offline: false,
                history: false,
                isMention: false
            ),
            GroupChatEntry(
                id: 2,
                groupId: memberGroupId,
                fromId: mutedSenderId,
                fromName: "Noisy Sender",
                text: "Spam line",
                outgoing: false,
                timestampMs: 2_000,
                offline: false,
                history: false,
                isMention: false
            ),
            GroupChatEntry(
                id: 3,
                groupId: mutedOnlyChatGroupId,
                fromId: mutedSenderId,
                fromName: "Noisy Sender",
                text: "Only line in ad-hoc group",
                outgoing: false,
                timestampMs: 3_000,
                offline: false,
                history: false,
                isMention: false
            ),
        ])

        XCTAssertEqual(store.groupConversations, [
            GroupConversationRow(id: memberGroupId, name: "Builders", isMember: true),
            GroupConversationRow(id: nonMemberSessionId, name: "Event Lounge", isMember: false),
            GroupConversationRow(id: mutedOnlyChatGroupId, name: "—", isMember: false),
            GroupConversationRow(id: noticeOnlyGroupId, name: "Notice Guild", isMember: false),
        ])
        XCTAssertEqual(store.activeGroupSessionIds, [nonMemberSessionId])
        XCTAssertEqual(store.lastGroupChatEntryByGroupId[memberGroupId]?.id, 2)
        XCTAssertEqual(store.lastGroupChatEntryByGroupId[mutedOnlyChatGroupId]?.id, 3)
        XCTAssertNil(store.lastGroupChatEntryByGroupId[nonMemberSessionId])
        XCTAssertEqual(store.groupNoticeCountsByGroupId[memberGroupId], store.mergedNotices(for: memberGroupId).count)
        XCTAssertEqual(store.groupNoticeCountsByGroupId[memberGroupId], 2)
        XCTAssertEqual(store.groupNoticeCountsByGroupId[noticeOnlyGroupId], 1)

        // Muting the noisy sender must immediately rebuild lastGroupChatEntryByGroupId and groupConversations.
        store.applyGridMuteEntries([
            MutedResidentRecord(id: mutedSenderId, name: "Noisy Sender", mutedAtMs: 4_000),
        ])
        XCTAssertEqual(store.lastGroupChatEntryByGroupId[memberGroupId]?.id, 1)
        XCTAssertNil(store.lastGroupChatEntryByGroupId[mutedOnlyChatGroupId])
        XCTAssertEqual(store.groupConversations.map(\.id), [
            memberGroupId,
            nonMemberSessionId,
            noticeOnlyGroupId,
        ])

        // clearGroupChat() must empty all four derived indexes.
        store.clearGroupChat()
        XCTAssertTrue(store.groupConversations.isEmpty)
        XCTAssertTrue(store.lastGroupChatEntryByGroupId.isEmpty)
        XCTAssertTrue(store.activeGroupSessionIds.isEmpty)
        XCTAssertTrue(store.groupNoticeCountsByGroupId.isEmpty)

        // Re-populate and verify resetForLogout() leaves no stale derived rows.
        store.applyGroupMemberships([
            GroupMembership(id: memberGroupId, name: "Builders", acceptNotices: true),
        ])
        store.applyGroupChatSessions([
            GroupChatSessionRow(id: memberGroupId, name: "Builders", joined: true),
        ])
        XCTAssertEqual(store.groupConversations.count, 1)
        XCTAssertTrue(store.activeGroupSessionIds.contains(memberGroupId))

        store.resetForLogout()
        XCTAssertTrue(store.groupConversations.isEmpty)
        XCTAssertTrue(store.lastGroupChatEntryByGroupId.isEmpty)
        XCTAssertTrue(store.activeGroupSessionIds.isEmpty)
        XCTAssertTrue(store.groupNoticeCountsByGroupId.isEmpty)
    }

    @MainActor
    func testGroupAndImIndexBenchmarks() {
        let suiteName = "SocialViewsTests.benchmarks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let groupCount = 50
        let groupIds = (0 ..< groupCount).map { _ in UUID() }
        let memberships = groupIds.prefix(40).enumerated().map { idx, id in
            GroupMembership(id: id, name: "Group \(idx)", acceptNotices: true)
        }
        let sessions = groupIds.prefix(16).enumerated().map { idx, id in
            GroupChatSessionRow(id: id, name: "Session \(idx)", joined: true)
        }
        let groupEntries = (0 ..< 1_000).map { idx in
            GroupChatEntry(
                id: Int64(idx + 1),
                groupId: groupIds[idx % groupCount],
                fromId: nil,
                fromName: "Resident \(idx % 12)",
                text: "Message \(idx)",
                outgoing: false,
                timestampMs: Int64(1_000 + idx),
                offline: false,
                history: true,
                isMention: false
            )
        }
        let notices = (0 ..< 100).map { idx in
            GroupNoticeRow(
                id: UUID(),
                groupId: groupIds[idx % groupCount],
                groupName: "Notice Group \(idx % groupCount)",
                fromName: "Officer",
                subject: "Notice \(idx)",
                body: "Body \(idx)",
                timestampMs: Int64(2_000 + idx),
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            )
        }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        store.applyGroupMemberships(memberships)
        store.applyGroupChatSessions(sessions)
        store.applyGroupNotices(notices)
        store.applyGroupChatEntries(groupEntries)

        let iterations = 25
        var baselineChecksum = 0
        let baselineGroupStart = Date().timeIntervalSinceReferenceDate
        for _ in 0 ..< iterations {
            let sessionNames = Dictionary(
                uniqueKeysWithValues: store.groupChatSessions.compactMap { row in
                    row.name.map { (row.id, $0) }
                }
            )
            let rowsFirst = mergeGroupConversations(
                memberships: store.groupMemberships,
                activeSessionIds: store.groupChatSessions.map(\.id),
                chatSessionIds: store.groupChatEntries.map(\.groupId),
                notices: store.groupNotices,
                sessionNames: sessionNames
            )
            let rowsSecond = mergeGroupConversations(
                memberships: store.groupMemberships,
                activeSessionIds: store.groupChatSessions.map(\.id),
                chatSessionIds: store.groupChatEntries.map(\.groupId),
                notices: store.groupNotices,
                sessionNames: sessionNames
            )
            if !rowsFirst.isEmpty {
                for row in rowsSecond {
                    let last = store.groupChatEntries.filter { $0.groupId == row.id }.last
                    let active = store.groupChatSessions.contains { $0.id == row.id }
                    let noticeCount = store.groupNotices.filter { $0.groupId == row.id }.count
                    baselineChecksum += Int(last?.id ?? 0) + (active ? 1 : 0) + noticeCount
                }
            }
        }
        let baselineGroupElapsed = Date().timeIntervalSinceReferenceDate - baselineGroupStart

        var indexedChecksum = 0
        let indexedGroupStart = Date().timeIntervalSinceReferenceDate
        for _ in 0 ..< iterations {
            let rows = store.groupConversations
            if !rows.isEmpty {
                for row in rows {
                    let last = store.lastGroupChatEntryByGroupId[row.id]
                    let active = store.activeGroupSessionIds.contains(row.id)
                    let noticeCount = store.groupNoticeCountsByGroupId[row.id] ?? 0
                    indexedChecksum += Int(last?.id ?? 0) + (active ? 1 : 0) + noticeCount
                }
            }
        }
        let indexedGroupElapsed = Date().timeIntervalSinceReferenceDate - indexedGroupStart

        XCTAssertEqual(indexedChecksum, baselineChecksum)
        XCTAssertLessThan(indexedGroupElapsed, baselineGroupElapsed)

        let imThreadCount = 40
        let partnerIds = (0 ..< imThreadCount).map { _ in UUID() }
        let imEntries = (0 ..< 1_000).map { idx -> ImChatEntry in
            let partnerIndex = idx % imThreadCount
            let outgoing = idx % 3 == 0
            let isMention = (!outgoing && partnerIndex % 4 == 0 && idx == partnerIndex + imThreadCount)
                || (outgoing && partnerIndex % 2 == 1)
            return ImChatEntry(
                id: Int64(idx + 1),
                partnerId: partnerIds[partnerIndex],
                fromId: outgoing ? nil : partnerIds[partnerIndex],
                fromName: outgoing ? "Me" : "Partner \(partnerIndex)",
                text: "IM \(idx)",
                outgoing: outgoing,
                timestampMs: Int64(5_000 + idx),
                offline: false,
                history: false,
                isMention: isMention
            )
        }
        let threads = ImThreadGrouper.group(entries: imEntries)
        XCTAssertEqual(threads.count, imThreadCount)

        var baselineImMentions = 0
        let baselineImStart = Date().timeIntervalSinceReferenceDate
        for _ in 0 ..< iterations {
            for thread in threads {
                let hasMention = imEntries.contains {
                    $0.partnerId == thread.id && !$0.outgoing && $0.isMention
                }
                if hasMention {
                    baselineImMentions += 1
                }
            }
        }
        let baselineImElapsed = Date().timeIntervalSinceReferenceDate - baselineImStart

        var indexedImMentions = 0
        let indexedImStart = Date().timeIntervalSinceReferenceDate
        for _ in 0 ..< iterations {
            for thread in threads where thread.hasIncomingMention {
                indexedImMentions += 1
            }
        }
        let indexedImElapsed = Date().timeIntervalSinceReferenceDate - indexedImStart

        XCTAssertEqual(indexedImMentions, baselineImMentions)
        XCTAssertLessThan(indexedImElapsed, baselineImElapsed)
    }
}
