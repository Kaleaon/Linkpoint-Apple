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
}
