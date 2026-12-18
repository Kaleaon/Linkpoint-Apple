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
                for preset in [AccessibilityColourblindPreset.off, .deuteranopia, .protanopia, .tritanopia] {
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
