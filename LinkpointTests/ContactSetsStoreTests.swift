import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ContactSetsStoreTests: XCTestCase {
    private func makeTempRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-contact-sets-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - Per-Account Persistence & Isolation

    @MainActor
    func testPerAccountPersistenceAndIsolationAcrossRestarts() throws {
        let root = try makeTempRoot()
        let residentA = UUID()
        let residentB = UUID()

        let store = ContactSetsStore(rootDirectory: root)
        store.setAccount(gridKey: "agni", accountName: "Alice Resident")

        let rpSet = try XCTUnwrap(store.createSet(name: "Roleplay", colorHex: 0xFFD94E4E, initialMembers: [residentA]))
        store.setAlias("Captain Alice", for: residentA)
        XCTAssertEqual(store.sets.count, 1)
        XCTAssertEqual(store.alias(for: residentA), "Captain Alice")

        // Switch to another avatar on the same grid: must start empty.
        store.setAccount(gridKey: "agni", accountName: "Bob Resident")
        XCTAssertTrue(store.sets.isEmpty)
        XCTAssertNil(store.alias(for: residentA))

        let builders = try XCTUnwrap(store.createSet(name: "Builders", colorHex: 0xFF1F9D6B, initialMembers: [residentB]))
        store.setAlias("Lead Builder", for: residentB)

        // Switch to same avatar name on a different grid: must be isolated.
        store.setAccount(gridKey: "aditi", accountName: "Alice Resident")
        XCTAssertTrue(store.sets.isEmpty)
        XCTAssertNil(store.alias(for: residentA))

        // Sign out clears in-memory state.
        store.setAccount(gridKey: nil, accountName: nil)
        XCTAssertTrue(store.sets.isEmpty)
        XCTAssertTrue(store.aliases.isEmpty)

        // Fresh store instance simulates app restart and reloads persisted state.
        let reloaded = ContactSetsStore(rootDirectory: root)
        reloaded.setAccount(gridKey: "agni", accountName: "Alice Resident")
        XCTAssertEqual(reloaded.sets.count, 1)
        XCTAssertEqual(reloaded.sets.first?.id, rpSet.id)
        XCTAssertEqual(reloaded.sets.first?.name, "Roleplay")
        XCTAssertEqual(reloaded.sets.first?.memberIds, [residentA])
        XCTAssertEqual(reloaded.alias(for: residentA), "Captain Alice")

        reloaded.setAccount(gridKey: "agni", accountName: "Bob Resident")
        XCTAssertEqual(reloaded.sets.count, 1)
        XCTAssertEqual(reloaded.sets.first?.id, builders.id)
        XCTAssertEqual(reloaded.alias(for: residentB), "Lead Builder")
    }

    // MARK: - CRUD & Multi-Set Membership

    @MainActor
    func testCreateRenameRecolorDeleteAndMultiSetMembership() throws {
        let root = try makeTempRoot()
        let store = ContactSetsStore(rootDirectory: root)
        store.setAccount(gridKey: "agni", accountName: "Tester Resident")

        XCTAssertNil(store.createSet(name: "   "))

        let setA = try XCTUnwrap(store.createSet(name: "  Venue Staff  ", colorHex: 0xFF2E6FD9))
        let setB = try XCTUnwrap(store.createSet(name: "Allies", colorHex: 0xFF1F9D6B))
        XCTAssertEqual(setA.name, "Venue Staff")

        XCTAssertTrue(store.renameSet(id: setA.id, name: "Stage Crew"))
        XCTAssertFalse(store.renameSet(id: setA.id, name: "   "))
        XCTAssertEqual(store.set(id: setA.id)?.name, "Stage Crew")

        XCTAssertTrue(store.recolorSet(id: setA.id, colorHex: 0xFFC2418A))
        XCTAssertEqual(store.set(id: setA.id)?.colorHex, 0xFFC2418A)

        // Both friends and non-friend UUIDs can belong to multiple sets.
        let nonFriendId = UUID()
        XCTAssertTrue(store.addMember(nonFriendId, toSet: setA.id))
        XCTAssertTrue(store.addMember(nonFriendId, toSet: setA.id)) // deduplicated
        XCTAssertTrue(store.addMember(nonFriendId, toSet: setB.id))
        XCTAssertEqual(store.set(id: setA.id)?.memberIds, [nonFriendId])
        XCTAssertEqual(store.sets(for: nonFriendId).map(\.id), [setA.id, setB.id])

        // Toggle removes from setA.
        XCTAssertTrue(store.toggleMember(nonFriendId, inSet: setA.id))
        XCTAssertFalse(store.isMember(nonFriendId, ofSet: setA.id))
        XCTAssertEqual(store.sets(for: nonFriendId).map(\.id), [setB.id])

        // Delete setB.
        XCTAssertTrue(store.deleteSet(id: setB.id))
        XCTAssertTrue(store.sets(for: nonFriendId).isEmpty)
    }

    // MARK: - Multi-Set Priority & Colour Contrast / Colourblind Guardrails

    @MainActor
    func testMultiSetPriorityColorResolution() throws {
        let root = try makeTempRoot()
        let store = ContactSetsStore(rootDirectory: root)
        store.setAccount(gridKey: "agni", accountName: "Priority User")

        let residentId = UUID()
        let highSet = try XCTUnwrap(store.createSet(name: "VIP", colorHex: 0xFFD94E4E, initialMembers: [residentId]))
        let lowSet = try XCTUnwrap(store.createSet(name: "Club", colorHex: 0xFF2E6FD9, initialMembers: [residentId]))

        XCTAssertEqual(store.highestPrioritySet(for: residentId)?.id, highSet.id)

        // Promote lowSet to index 0.
        XCTAssertTrue(store.moveSet(id: lowSet.id, toIndex: 0))
        XCTAssertEqual(store.highestPrioritySet(for: residentId)?.id, lowSet.id)

        // Removing from top set falls back to remaining set.
        XCTAssertTrue(store.removeMember(residentId, fromSet: lowSet.id))
        XCTAssertEqual(store.highestPrioritySet(for: residentId)?.id, highSet.id)
    }

    func testResolvedColorsMeetWcagContrastAndColourblindGuardrails() {
        let darkSurface = LinkpointRGB(hex: 0xFF14181F)
        let lightSurface = LinkpointRGB(hex: 0xFFF7F8FA)
        let testHexes: [UInt32] = ContactSetColorPreset.presets.map(\.hex) + [
            0xFFFFFFFF, // pure white
            0xFF000000, // pure black
            0xFF808080, // mid grey
            0xFFFF0000, // saturated red
        ]

        for surface in [darkSurface, lightSurface] {
            for hex in testHexes {
                for preset in [AccessibilityColourblindPreset.off, .deutan, .protan, .tritan] {
                    let aa = ContactSetsPolicy.resolvedColorRGB(
                        rawHex: hex,
                        against: surface,
                        colourblindPreset: preset,
                        highContrast: false
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(aa, surface),
                        ColorContrast.wcagAAText - 0.05
                    )

                    let aaa = ContactSetsPolicy.resolvedColorRGB(
                        rawHex: hex,
                        against: surface,
                        colourblindPreset: preset,
                        highContrast: true
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(aaa, surface),
                        ColorContrast.wcagAAAText - 0.05
                    )
                }
            }
        }
    }

    // MARK: - Alias Fallback & RLVa Masking

    @MainActor
    func testAliasFallbackAndRlvaHideNamesMasking() throws {
        let root = try makeTempRoot()
        let store = ContactSetsStore(rootDirectory: root)
        store.setAccount(gridKey: "agni", accountName: "Alias User")
        let residentId = UUID()

        XCTAssertEqual(
            store.displayName(for: residentId, gridName: "Morgan Resident"),
            "Morgan Resident"
        )
        XCTAssertNil(store.secondaryGridName(for: residentId, gridName: "Morgan Resident"))

        store.setAlias("  DJ Morgan  ", for: residentId)
        XCTAssertEqual(
            store.displayName(for: residentId, gridName: "Morgan Resident"),
            "DJ Morgan"
        )
        XCTAssertEqual(
            store.secondaryGridName(for: residentId, gridName: "Morgan Resident"),
            "Morgan Resident"
        )

        // Under RLVa @shownames=n, alias must never leak.
        XCTAssertEqual(
            store.displayName(for: residentId, gridName: "Morgan Resident", hideResidentNames: true),
            "Resident"
        )
        XCTAssertNil(
            store.secondaryGridName(for: residentId, gridName: "Morgan Resident", hideResidentNames: true)
        )

        // Clearing alias falls back to grid name, then "Resident" if blank.
        store.setAlias("   ", for: residentId)
        XCTAssertNil(store.alias(for: residentId))
        XCTAssertEqual(store.displayName(for: residentId, gridName: ""), "Resident")
    }

    // MARK: - Conference IM Selection Capping

    func testConferenceSelectionCapsAtMaxParticipantsAndExcludesSelf() {
        let selfId = UUID()
        let nonFriendMembers = (0 ..< 25).map { _ in UUID() }
        let set = ContactSet(
            name: "Large Venue",
            memberIds: [selfId] + nonFriendMembers + [nonFriendMembers[0]]
        )

        let selection = ContactSetsPolicy.conferenceSelection(forSet: set, excluding: selfId)
        XCTAssertEqual(selection.participantIds.count, ConferenceImBounds.maxParticipants)
        XCTAssertEqual(selection.totalEligibleCount, 25)
        XCTAssertEqual(selection.truncatedCount, 5)
        XCTAssertTrue(selection.wasTruncated)
        XCTAssertTrue(selection.canStart)
        XCTAssertFalse(selection.participantIds.contains(selfId))

        // Below minimum (1 participant) cannot start.
        let tinySet = ContactSet(name: "Solo", memberIds: [UUID()])
        let tinySelection = ContactSetsPolicy.conferenceSelection(forSet: tinySet, excluding: selfId)
        XCTAssertEqual(tinySelection.participantIds.count, 1)
        XCTAssertFalse(tinySelection.wasTruncated)
        XCTAssertFalse(tinySelection.canStart)
    }

    // MARK: - Batch Teleport Offer Planning

    func testBatchTeleportPlanTargetsOnlyOnlineFriendsAndFlagsLargeSets() {
        let selfId = UUID()
        let onlineFriends = (1 ... 12).map { idx in
            FriendRow(id: UUID(), name: "Friend \(idx)", online: true)
        }
        let offlineFriend = FriendRow(id: UUID(), name: "Offline Pal", online: false)
        let nonFriendUuid = UUID()

        let largeSet = ContactSet(
            name: "Guild",
            memberIds: onlineFriends.map(\.id) + [offlineFriend.id, nonFriendUuid, selfId]
        )

        let largePlan = ContactSetsPolicy.batchTeleportPlan(
            forSet: largeSet,
            friends: onlineFriends + [offlineFriend, FriendRow(id: selfId, name: "Self", online: true)],
            excluding: selfId
        )
        XCTAssertEqual(largePlan.count, 12)
        XCTAssertTrue(largePlan.requiresLargeSetWarning)
        XCTAssertFalse(largePlan.recipients.contains { $0.id == offlineFriend.id })
        XCTAssertFalse(largePlan.recipients.contains { $0.id == nonFriendUuid })
        XCTAssertFalse(largePlan.recipients.contains { $0.id == selfId })

        let smallSet = ContactSet(
            name: "Small Circle",
            memberIds: Array(onlineFriends.prefix(3).map(\.id))
        )
        let smallPlan = ContactSetsPolicy.batchTeleportPlan(
            forSet: smallSet,
            friends: onlineFriends,
            excluding: selfId
        )
        XCTAssertEqual(smallPlan.count, 3)
        XCTAssertFalse(smallPlan.requiresLargeSetWarning)
    }

    func testBatchTeleportFeedbackFormattingForZeroSingularAndPluralCounts() {
        let emptyPlan = ContactSetBatchTeleportPlan(
            setId: UUID(),
            setName: "Empty Set",
            recipients: []
        )
        XCTAssertEqual(
            ContactSetsPolicy.batchTeleportFeedback(sentCount: 0, plan: emptyPlan),
            "Sent 0 of 0 teleport offers for \"Empty Set\"."
        )

        let singlePlan = ContactSetBatchTeleportPlan(
            setId: UUID(),
            setName: "VIP",
            recipients: [FriendRow(id: UUID(), name: "Alice Resident", online: true)]
        )
        XCTAssertEqual(
            ContactSetsPolicy.batchTeleportFeedback(sentCount: 1, plan: singlePlan),
            "Sent 1 of 1 teleport offer for \"VIP\"."
        )
        XCTAssertEqual(
            ContactSetsPolicy.batchTeleportFeedback(sentCount: 0, plan: singlePlan),
            "Sent 0 of 1 teleport offer for \"VIP\"."
        )

        let pluralPlan = ContactSetBatchTeleportPlan(
            setId: UUID(),
            setName: "Guild",
            recipients: [
                FriendRow(id: UUID(), name: "Alice Resident", online: true),
                FriendRow(id: UUID(), name: "Bob Resident", online: true),
                FriendRow(id: UUID(), name: "Cara Resident", online: true),
            ]
        )
        XCTAssertEqual(
            ContactSetsPolicy.batchTeleportFeedback(sentCount: 2, plan: pluralPlan),
            "Sent 2 of 3 teleport offers for \"Guild\"."
        )
        XCTAssertEqual(
            ContactSetsPolicy.batchTeleportFeedback(sentCount: 3, plan: pluralPlan),
            "Sent 3 of 3 teleport offers for \"Guild\"."
        )
    }

    @MainActor
    func testSocialChatStoreDispatchBatchTeleportOrdersRecipientsAndFormatsFeedback() throws {
        let suite = "contact-sets-batch-tp-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suite)
        }

        let store = SocialChatStore(muteDefaults: defaults)
        let mock = MockBatchTeleportSocialActionsGateway()
        store.socialActionsGateway = mock

        let friendA = FriendRow(id: UUID(), name: "Alice Resident", online: true)
        let friendB = FriendRow(id: UUID(), name: "Bob Resident", online: true)
        let friendC = FriendRow(id: UUID(), name: "Cara Resident", online: true)

        let pluralPlan = ContactSetBatchTeleportPlan(
            setId: UUID(),
            setName: "Guild",
            recipients: [friendA, friendB, friendC]
        )

        // Disconnected session sends 0 of 3 without invoking gateway dispatch.
        let offlineFeedback = store.dispatchBatchTeleport(pluralPlan)
        XCTAssertEqual(offlineFeedback, "Sent 0 of 3 teleport offers for \"Guild\".")
        XCTAssertTrue(mock.offeredTeleports.isEmpty)

        // Connected session dispatches in order and counts only succeeded offers.
        store.bindSession(
            gridKey: "agni",
            name: "Tester Resident",
            agentId: UUID().uuidString,
            displayName: "Tester"
        )
        mock.failingRecipientIds = [friendB.id]

        let partialFeedback = store.dispatchBatchTeleport(pluralPlan)
        XCTAssertEqual(partialFeedback, "Sent 2 of 3 teleport offers for \"Guild\".")
        XCTAssertEqual(mock.offeredTeleports.map(\.0), [friendA.id, friendB.id, friendC.id])

        // Singular recipient uses singular "offer".
        mock.offeredTeleports.removeAll()
        mock.failingRecipientIds.removeAll()
        let singlePlan = ContactSetBatchTeleportPlan(
            setId: UUID(),
            setName: "VIP",
            recipients: [friendA]
        )
        let singularFeedback = store.dispatchBatchTeleport(singlePlan)
        XCTAssertEqual(singularFeedback, "Sent 1 of 1 teleport offer for \"VIP\".")
        XCTAssertEqual(mock.offeredTeleports.map(\.0), [friendA.id])
    }

    // MARK: - Filter Merging (Friends, Nearby, Contacts)

    func testFilterMergingCombinesSetFilterAndAliasSearch() {
        let friendA = FriendRow(id: UUID(), name: "Avery Resident", online: true)
        let friendB = FriendRow(id: UUID(), name: "Blake Resident", online: false)
        let nonFriendId = UUID()
        let localNonFriend = LocalContact(
            name: "Casey Vendor",
            residentUUID: nonFriendId.uuidString,
            notes: "Mesh creator"
        )
        let set = ContactSet(name: "Creators", memberIds: [friendA.id, nonFriendId])
        let aliases: [UUID: String] = [
            friendA.id: "Avery Architect",
            nonFriendId: "Casey Builds",
        ]

        // Friends filtering by set + alias query.
        let filteredFriends = ContactSetsPolicy.filterFriends(
            [friendA, friendB],
            query: "architect",
            set: set,
            aliases: aliases
        )
        XCTAssertEqual(filteredFriends.map(\.id), [friendA.id])

        // Nearby filtering by set.
        let nearby = [
            NearbyResidentRow(id: friendA.id, name: friendA.name, distanceMetres: 12, isFriend: true),
            NearbyResidentRow(id: nonFriendId, name: "Casey Vendor", distanceMetres: 5, isFriend: false),
            NearbyResidentRow(id: friendB.id, name: friendB.name, distanceMetres: 3, isFriend: true),
        ]
        let filteredNearby = ContactSetsPolicy.filterNearby(nearby, query: "", set: set, aliases: aliases)
        XCTAssertEqual(filteredNearby.map(\.id), [nonFriendId, friendA.id])

        // Contacts directory filtering includes both friend and non-friend set members and matches alias.
        let merged = ContactsDirectoryMerger.merge(
            friends: [friendA, friendB],
            localContacts: [localNonFriend],
            query: ""
        )
        let setContacts = ContactSetsPolicy.filterContacts(merged, query: "", set: set, aliases: aliases)
        XCTAssertEqual(setContacts.count, 2)
        let aliasFiltered = ContactSetsPolicy.filterContacts(merged, query: "casey builds", set: set, aliases: aliases)
        XCTAssertEqual(aliasFiltered.count, 1)
        XCTAssertEqual(aliasFiltered.first?.residentId, nonFriendId)
    }
}

private final class MockBatchTeleportSocialActionsGateway: SocialActionsGateway {
    var capabilityStatus: CapabilityAvailability = .available
    var supportsTeleportRequest: Bool = true
    var offeredTeleports: [(UUID, String)] = []
    var failingRecipientIds: Set<UUID> = []

    func offerTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        offeredTeleports.append((toId, message))
        if failingRecipientIds.contains(toId) {
            return .failed(reason: "Simulated teleport failure")
        }
        return .succeeded(message: "Teleport offer sent.")
    }

    func requestTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        _ = (toId, message)
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Teleport request sent.")
    }

    func offerFriendship(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        _ = (toId, message)
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Friend request sent.")
    }

    func terminateFriendship(friendId: UUID, hasSession: Bool) -> SocialActionResult {
        _ = friendId
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Friend removed.")
    }

    func grantUserRights(friendId: UUID, rightsMask: Int, hasSession: Bool) -> SocialActionResult {
        _ = (friendId, rightsMask)
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Friend permissions updated.")
    }

    func muteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        _ = agentId
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Muted \(name).")
    }

    func unmuteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        _ = agentId
        guard hasSession else {
            return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
        }
        return .succeeded(message: "Unmuted \(name).")
    }

    func requestMuteList(hasSession: Bool) {
        _ = hasSession
    }
}

final class TeleportDefaultMessageLabelsTests: XCTestCase {
    func testResolveUsesLocalizedValues() {
        let labels = TeleportDefaultMessageLabels.resolve {
            "L:" + $0.rawValue
        }
        XCTAssertEqual(
            labels.offer,
            "L:social_teleport_default_offer_message"
        )
        XCTAssertEqual(
            labels.request,
            "L:social_teleport_default_request_message"
        )
    }

    func testResolveDegradesPerFieldToEnglish() {
        let labels = TeleportDefaultMessageLabels.resolve {
            switch $0.rawValue {
            case "social_teleport_default_offer_message":
                return "  "
            default:
                return $0.rawValue
            }
        }
        XCTAssertEqual(
            labels.offer,
            TeleportDefaultMessageLabels.english.offer
        )
        XCTAssertEqual(
            labels.request,
            TeleportDefaultMessageLabels.english.request
        )
    }

    func testResolvedFallsBackOnlyWhenBlank() {
        let labels = TeleportDefaultMessageLabels.english
        XCTAssertEqual(labels.resolvedOffer(message: nil), "Join me")
        XCTAssertEqual(labels.resolvedOffer(message: "  "), "Join me")
        XCTAssertEqual(
            labels.resolvedOffer(message: "Come see this"),
            "Come see this"
        )
        XCTAssertEqual(
            labels.resolvedRequest(message: nil),
            "Could you send me a teleport?"
        )
        XCTAssertEqual(
            labels.resolvedRequest(message: "TP please"),
            "TP please"
        )
    }

    // Session 1975 (Android c15dd273): the nil UUID is
    // no contact-set identity -- dropped from members
    // at init and on decode, never invited, never
    // aliased; partial-zero ids are real and kept.
    func testNilUUIDIsNoContactSetIdentity1975() throws {
        let nilId = try XCTUnwrap(UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"))
        let real = try XCTUnwrap(UUID(
            uuidString: "123e4567-e89b-12d3-a456-426614174000"))
        let partial = try XCTUnwrap(UUID(
            uuidString: "00000000-0000-0000-0000-000000000001"))
        XCTAssertTrue(ContactSet.isNilUUID(nilId))
        XCTAssertFalse(ContactSet.isNilUUID(partial))
        XCTAssertFalse(ContactSet.isNilUUID(real))
        XCTAssertEqual(
            ContactSet.deduplicated(
                [nilId, real, nilId, partial, real]),
            [real, partial])
        let set = ContactSet(
            name: "Crew", memberIds: [nilId, real, partial])
        XCTAssertEqual(set.memberIds, [real, partial])
        XCTAssertFalse(set.contains(nilId))
        let selection = ContactSetsPolicy.conferenceSelection(
            forSet: set)
        XCTAssertEqual(selection.participantIds, [real, partial])
        XCTAssertEqual(selection.totalEligibleCount, 2)
        let json = "{\"colorHex\":123,"
            + "\"id\":\"123e4567-e89b-12d3-a456-426614174001\","
            + "\"memberIds\":[\"00000000-0000-0000-0000-000000000000\","
            + "\"123e4567-e89b-12d3-a456-426614174000\","
            + "\"00000000-0000-0000-0000-000000000001\"],"
            + "\"name\":\"Crew\","
            + "\"updatedAt\":\"2026-12-25T00:00:00Z\"}"
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(
            ContactSet.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.memberIds, [real, partial])
        XCTAssertEqual(decoded.colorHex, 0xFF00_007B)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let roundTrip = try decoder.decode(
            ContactSet.self, from: encoder.encode(decoded))
        XCTAssertEqual(roundTrip, decoded)
    }

    @MainActor
    func testStoreRefusesNilMemberAndAlias1975() throws {
        let root = try makeTempRoot()
        let nilId = try XCTUnwrap(UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"))
        let real = try XCTUnwrap(UUID(
            uuidString: "123e4567-e89b-12d3-a456-426614174000"))
        let store = ContactSetsStore(rootDirectory: root)
        store.setAccount(
            gridKey: "agni", accountName: "Alice Resident")
        let set = try XCTUnwrap(store.createSet(
            name: "Crew", initialMembers: [nilId, real]))
        XCTAssertEqual(set.memberIds, [real])
        XCTAssertFalse(store.addMember(nilId, toSet: set.id))
        XCTAssertFalse(store.toggleMember(nilId, inSet: set.id))
        XCTAssertFalse(store.isMember(nilId, ofSet: set.id))
        store.setAlias("Nobody", for: nilId)
        XCTAssertNil(store.alias(for: nilId))
        XCTAssertTrue(store.aliases.isEmpty)
    }
}
