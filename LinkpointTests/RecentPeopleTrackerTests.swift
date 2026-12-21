import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RecentPeopleTrackerTests: XCTestCase {
    private func makeTempRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-recent-people-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "linkpoint.recent.people.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    // MARK: - Tracker Core Behavior

    func testRecordExcludesSelfAndNullUUID() {
        let tracker = RecentPeopleTracker()
        let selfId = UUID()
        let otherId = UUID()

        XCTAssertNil(
            tracker.record(
                id: RecentPeopleCodec.nullUUID,
                name: "Null Resident",
                source: .nearby,
                timestampMs: 1_000,
                selfId: selfId
            )
        )
        XCTAssertNil(
            tracker.record(
                id: selfId,
                name: "Self Resident",
                source: .localChat,
                timestampMs: 2_000,
                selfId: selfId
            )
        )

        let updated = tracker.record(
            id: otherId,
            name: "Alice Linden",
            source: .localChat,
            timestampMs: 3_000,
            selfId: selfId
        )
        XCTAssertEqual(updated?.count, 1)
        XCTAssertEqual(updated?.first?.id, otherId)
        XCTAssertEqual(updated?.first?.name, "Alice Linden")
        XCTAssertEqual(updated?.first?.source, .localChat)
    }

    func testCapAt200EntriesEvictsOldestFirst() {
        let tracker = RecentPeopleTracker()
        var idsByTimestamp: [(Int64, UUID)] = []

        for index in 1 ... 205 {
            let id = UUID()
            let ts = Int64(index * 1_000)
            idsByTimestamp.append((ts, id))
            _ = tracker.record(
                id: id,
                name: "Resident \(index)",
                source: .nearby,
                timestampMs: ts
            )
        }

        let snapshot = tracker.snapshot()
        XCTAssertEqual(snapshot.count, RecentPeopleTracker.maxEntries)
        XCTAssertEqual(snapshot.first?.lastSeenAtMs, 205_000)
        XCTAssertEqual(snapshot.last?.lastSeenAtMs, 6_000)

        let survivingIds = Set(snapshot.map(\.id))
        for index in 0 ..< 5 {
            XCTAssertFalse(survivingIds.contains(idsByTimestamp[index].1))
        }
    }

    func testLocalChatEntryFilteringAndRecording() {
        let tracker = RecentPeopleTracker()
        let selfId = UUID()
        let senderId = UUID()

        let historical = LocalChatEntry(
            id: 1,
            kind: .local,
            fromId: senderId,
            fromName: "Bob",
            text: "Old line",
            outgoing: false,
            timestampMs: 1_000,
            history: true,
            isMention: false
        )
        XCTAssertNil(tracker.recordLocalChatEntry(historical, selfId: selfId))

        let outgoing = LocalChatEntry(
            id: 2,
            kind: .local,
            fromId: senderId,
            fromName: "Me",
            text: "Hello",
            outgoing: true,
            timestampMs: 2_000,
            history: false,
            isMention: false
        )
        XCTAssertNil(tracker.recordLocalChatEntry(outgoing, selfId: selfId))

        let systemLine = LocalChatEntry(
            id: 3,
            kind: .system,
            fromId: senderId,
            fromName: "System",
            text: "Notice",
            outgoing: false,
            timestampMs: 3_000,
            history: false,
            isMention: false
        )
        XCTAssertNil(tracker.recordLocalChatEntry(systemLine, selfId: selfId))

        let objectIm = LocalChatEntry(
            id: 4,
            kind: .objectIm,
            fromId: senderId,
            fromName: "Vendor Box",
            text: "Thanks",
            outgoing: false,
            timestampMs: 4_000,
            history: false,
            isMention: false
        )
        XCTAssertNil(tracker.recordLocalChatEntry(objectIm, selfId: selfId))

        let liveIncoming = LocalChatEntry(
            id: 5,
            kind: .local,
            fromId: senderId,
            fromName: "Bob Builder",
            text: "Hi there!",
            outgoing: false,
            timestampMs: 5_000,
            history: false,
            isMention: false
        )
        let snapshot = tracker.recordLocalChatEntry(liveIncoming, selfId: selfId)
        XCTAssertEqual(snapshot?.count, 1)
        XCTAssertEqual(snapshot?.first?.id, senderId)
        XCTAssertEqual(snapshot?.first?.name, "Bob Builder")
        XCTAssertEqual(snapshot?.first?.source, .localChat)
        XCTAssertEqual(snapshot?.first?.lastSeenAtMs, 5_000)
    }

    func testImEntryRecordingIncomingAndOutgoing() {
        let tracker = RecentPeopleTracker()
        let selfId = UUID()
        let partnerA = UUID()
        let partnerB = UUID()

        XCTAssertNil(
            tracker.recordImEntry(
                partnerId: partnerA,
                fromId: partnerA,
                fromName: "Historical",
                outgoing: false,
                history: true,
                timestampMs: 1_000,
                selfId: selfId
            )
        )

        let incoming = tracker.recordImEntry(
            partnerId: partnerA,
            fromId: partnerA,
            fromName: "Cara",
            outgoing: false,
            history: false,
            timestampMs: 2_000,
            selfId: selfId
        )
        XCTAssertEqual(incoming?.first?.id, partnerA)
        XCTAssertEqual(incoming?.first?.source, .im)
        XCTAssertEqual(incoming?.first?.name, "Cara")

        let outgoing = tracker.recordImEntry(
            partnerId: partnerB,
            fromId: selfId,
            fromName: "Self",
            outgoing: true,
            history: false,
            timestampMs: 3_000,
            selfId: selfId,
            knownNameLookup: { $0 == partnerB ? "Devon" : nil }
        )
        XCTAssertEqual(outgoing?.count, 2)
        XCTAssertEqual(outgoing?.first?.id, partnerB)
        XCTAssertEqual(outgoing?.first?.name, "Devon")
        XCTAssertEqual(outgoing?.first?.source, .im)
    }

    func testNearbyPreservesRicherSourceAndTransitionsLeftRegion() {
        let tracker = RecentPeopleTracker()
        let chatterId = UUID()
        let passerbyId = UUID()

        // Chatter interacted in local chat first.
        _ = tracker.record(
            id: chatterId,
            name: "Chatter",
            source: .localChat,
            timestampMs: 10_000
        )

        // Both appear on radar.
        let arrived = tracker.recordNearbyUpdate(
            currentNearby: [
                (id: chatterId, name: "Chatter"),
                (id: passerbyId, name: "Passerby"),
            ],
            previousNearbyIds: [],
            timestampMs: 20_000
        )
        XCTAssertEqual(arrived?.count, 2)
        let chatterAfterNearby = arrived?.first { $0.id == chatterId }
        let passerbyAfterNearby = arrived?.first { $0.id == passerbyId }
        XCTAssertEqual(chatterAfterNearby?.source, .localChat)
        XCTAssertEqual(passerbyAfterNearby?.source, .nearby)

        // Routine radar tick within 60s should not churn snapshot.
        let routineTick = tracker.recordNearbyUpdate(
            currentNearby: [
                (id: chatterId, name: "Chatter"),
                (id: passerbyId, name: "Passerby"),
            ],
            previousNearbyIds: [chatterId, passerbyId],
            timestampMs: 40_000
        )
        XCTAssertNil(routineTick)

        // Both leave radar: passerby transitions to .leftRegion, chatter keeps .localChat.
        let departed = tracker.recordNearbyUpdate(
            currentNearby: [],
            previousNearbyIds: [chatterId, passerbyId],
            timestampMs: 50_000
        )
        XCTAssertEqual(departed?.first { $0.id == passerbyId }?.source, .leftRegion)
        XCTAssertEqual(departed?.first { $0.id == chatterId }?.source, .localChat)

        // Passerby returns to radar -> transitions back from .leftRegion to .nearby.
        let returned = tracker.recordNearbyUpdate(
            currentNearby: [(id: passerbyId, name: "Passerby")],
            previousNearbyIds: [],
            timestampMs: 60_000
        )
        XCTAssertEqual(returned?.first { $0.id == passerbyId }?.source, .nearby)
        XCTAssertEqual(returned?.first { $0.id == passerbyId }?.lastSeenAtMs, 60_000)
    }

    func testUpdateKnownNameRefreshesTrackedResident() {
        let tracker = RecentPeopleTracker()
        let id = UUID()
        _ = tracker.record(id: id, name: nil, source: .nearby, timestampMs: 1_000)

        let updated = tracker.updateKnownName(id: id, name: "  Resolved Name  ")
        XCTAssertEqual(updated?.first?.name, "Resolved Name")
        XCTAssertNil(tracker.updateKnownName(id: id, name: "Resolved Name"))
        XCTAssertNil(tracker.updateKnownName(id: UUID(), name: "Untracked"))
    }

    // MARK: - Codec & Per-Account Store

    func testCodecDropsMalformedAndNullClampsNamesDeduplicatesAndRecoversCorrupt() {
        let validId = UUID()
        let longName = String(repeating: "A", count: 160)
        let rawJson = """
        {
          "version": 1,
          "entries": [
            {"id": "not-a-uuid", "name": "Broken", "source": "NEARBY", "lastSeenAtMs": 5000},
            {"id": "00000000-0000-0000-0000-000000000000", "name": "Null", "source": "IM", "lastSeenAtMs": 6000},
            {"id": "\(validId.uuidString)", "name": "\(longName)", "source": "LOCAL_CHAT", "lastSeenAtMs": 1000},
            {"id": "\(validId.uuidString.lowercased())", "name": null, "source": "IM", "lastSeenAtMs": 4000}
          ]
        }
        """
        let decoded = RecentPeopleCodec.decode(Data(rawJson.utf8))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.id, validId)
        XCTAssertEqual(decoded.first?.source, .im)
        XCTAssertEqual(decoded.first?.lastSeenAtMs, 4_000)
        XCTAssertEqual(decoded.first?.name?.count, RecentPeopleCodec.maxNameLength)

        XCTAssertEqual(RecentPeopleCodec.decode(Data("not json at all {{{".utf8)), [])
        XCTAssertEqual(RecentPeopleCodec.decode(Data()), [])
    }

    func testStorePerAccountPersistenceIsolationAndClear() throws {
        let root = try makeTempRoot()
        let store = RecentPeopleStore(rootDirectory: root)
        let aliceId = UUID()
        let bobId = UUID()

        XCTAssertTrue(
            store.save(
                [RecentPerson(id: aliceId, name: "Alice", source: .localChat, lastSeenAtMs: 5_000)],
                gridKey: "agni",
                name: "User One"
            )
        )
        XCTAssertTrue(
            store.save(
                [RecentPerson(id: bobId, name: "Bob", source: .im, lastSeenAtMs: 9_000)],
                gridKey: "agni",
                name: "User Two"
            )
        )

        let expectedPath = root
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("recent_people", isDirectory: true)
            .appendingPathComponent("agni_User_One", isDirectory: true)
            .appendingPathComponent("recent-people.json", isDirectory: false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedPath.path))

        let loadedOne = store.load(gridKey: "agni", name: "User One")
        let loadedTwo = store.load(gridKey: "agni", name: "User Two")
        XCTAssertEqual(loadedOne.map(\.id), [aliceId])
        XCTAssertEqual(loadedTwo.map(\.id), [bobId])

        XCTAssertTrue(store.clear(gridKey: "agni", name: "User One"))
        XCTAssertEqual(store.load(gridKey: "agni", name: "User One"), [])
        XCTAssertEqual(store.load(gridKey: "agni", name: "User Two").map(\.id), [bobId])
    }

    // MARK: - Filter, Sort & Relative Time Logic

    func testFilterAndSortWithAliasesAndContactSets() {
        let chatId = UUID()
        let imId = UUID()
        let leftId = UUID()

        let people = [
            RecentPerson(id: chatId, name: "Zelda", source: .localChat, lastSeenAtMs: 1_000),
            RecentPerson(id: imId, name: "Aaron", source: .im, lastSeenAtMs: 3_000),
            RecentPerson(id: leftId, name: "Maya", source: .leftRegion, lastSeenAtMs: 2_000),
        ]
        let aliases: [UUID: String] = [chatId: "Alpha Alias"]

        // Source filters: .nearby includes .leftRegion.
        let nearbyFiltered = RecentPeopleFilterSortLogic.filterAndSort(
            people: people,
            query: "",
            filter: .nearby,
            sort: .mostRecent
        )
        XCTAssertEqual(nearbyFiltered.map(\.id), [leftId])

        let imFiltered = RecentPeopleFilterSortLogic.filterAndSort(
            people: people,
            query: "",
            filter: .im,
            sort: .mostRecent
        )
        XCTAssertEqual(imFiltered.map(\.id), [imId])

        // Search matches Contact Set alias as well as grid name.
        let aliasSearch = RecentPeopleFilterSortLogic.filterAndSort(
            people: people,
            query: "alpha",
            filter: .all,
            sort: .mostRecent,
            aliases: aliases
        )
        XCTAssertEqual(aliasSearch.map(\.id), [chatId])

        // Sort by Name uses alias ("Alpha Alias" < "Aaron" is false; "Aaron" < "Alpha Alias" < "Maya").
        let sortedByName = RecentPeopleFilterSortLogic.filterAndSort(
            people: people,
            query: "",
            filter: .all,
            sort: .name,
            aliases: aliases
        )
        XCTAssertEqual(sortedByName.map(\.id), [imId, chatId, leftId])

        // ContactSet filter restricts to set members.
        let set = ContactSet(name: "Crew", memberIds: [chatId, leftId])
        let setFiltered = RecentPeopleFilterSortLogic.filterAndSort(
            people: people,
            query: "",
            filter: .all,
            sort: .mostRecent,
            activeContactSet: set
        )
        XCTAssertEqual(setFiltered.map(\.id), [leftId, chatId])
    }

    func testInitialsAndRelativeTimeDescriptors() {
        XCTAssertEqual(RecentPeopleFilterSortLogic.initials(for: "Alice Linden"), "AL")
        XCTAssertEqual(RecentPeopleFilterSortLogic.initials(for: "Resident"), "RE")
        XCTAssertEqual(RecentPeopleFilterSortLogic.initials(for: "—"), "?")
        XCTAssertEqual(RecentPeopleFilterSortLogic.initials(for: "   "), "?")

        XCTAssertNil(RecentPeopleFilterSortLogic.relativeTimeDescriptor(lastSeenAtMs: 0, nowMs: 100_000))
        XCTAssertEqual(
            RecentPeopleFilterSortLogic.relativeTimeDescriptor(lastSeenAtMs: 90_000, nowMs: 100_000),
            RecentPeopleFilterSortLogic.RelativeTimeDescriptor(
                localizationKey: "people.recent.time.just_now",
                count: nil
            )
        )
        XCTAssertEqual(
            RecentPeopleFilterSortLogic.relativeTimeDescriptor(lastSeenAtMs: 100_000, nowMs: 400_000),
            RecentPeopleFilterSortLogic.RelativeTimeDescriptor(
                localizationKey: "people.recent.time.minutes_ago",
                count: 5
            )
        )
        XCTAssertEqual(
            RecentPeopleFilterSortLogic.relativeTimeDescriptor(lastSeenAtMs: 0 + 1_000, nowMs: 7_201_000),
            RecentPeopleFilterSortLogic.RelativeTimeDescriptor(
                localizationKey: "people.recent.time.hours_ago",
                count: 2
            )
        )
        XCTAssertEqual(
            RecentPeopleFilterSortLogic.relativeTimeDescriptor(lastSeenAtMs: 1_000, nowMs: 172_801_000),
            RecentPeopleFilterSortLogic.RelativeTimeDescriptor(
                localizationKey: "people.recent.time.days_ago",
                count: 2
            )
        )
    }

    // MARK: - SocialChatStore Integration

    func testSocialChatStoreIngestionPersistenceLogoutAndAccountIsolation() async throws {
        let root = try makeTempRoot()
        let defaults = makeIsolatedDefaults()
        let selfA = UUID()
        let selfB = UUID()
        let chatPartner = UUID()
        let imPartner = UUID()
        let nearbyResident = UUID()

        await MainActor.run {
            let store = SocialChatStore(
                chatLogStore: nil,
                muteDefaults: defaults,
                recentPeopleRootDirectory: root
            )
            store.bindSession(gridKey: "agni", name: "AccountA", agentId: selfA.uuidString)

            // Live local chat entry recorded; historical ignored.
            store.applyLocalChatEntries([
                LocalChatEntry(
                    id: 1,
                    kind: .local,
                    fromId: chatPartner,
                    fromName: "Chat Friend",
                    text: "Hello!",
                    outgoing: false,
                    timestampMs: 10_000,
                    history: false,
                    isMention: false
                ),
            ])
            XCTAssertEqual(store.recentPeople.map(\.id), [chatPartner])
            XCTAssertEqual(store.recentPeople.first?.source, .localChat)

            // Live IM entry recorded.
            store.ingestRecentPeopleFromImEntries([
                ImChatEntry(
                    id: 1,
                    partnerId: imPartner,
                    fromId: imPartner,
                    fromName: "IM Partner",
                    text: "Hey",
                    outgoing: false,
                    timestampMs: 20_000,
                    offline: false,
                    history: false,
                    isMention: false
                ),
            ])
            XCTAssertEqual(store.recentPeople.first?.id, imPartner)
            XCTAssertEqual(store.recentPeople.first?.source, .im)

            // Nearby resident arrives, then departs -> marked .leftRegion.
            store.applyNearbyResidents([
                NearbyResidentRow(id: nearbyResident, name: "Radar Avatar", distanceMetres: 12, isFriend: false),
            ])
            XCTAssertEqual(store.recentPeople.first { $0.id == nearbyResident }?.source, .nearby)

            store.applyNearbyResidents([])
            XCTAssertEqual(store.recentPeople.first { $0.id == nearbyResident }?.source, .leftRegion)

            // Name resolution refreshes stored display name.
            store.noteResolvedAgentName(id: nearbyResident, name: "Radar Avatar Updated")
            XCTAssertEqual(store.recentPeople.first { $0.id == nearbyResident }?.name, "Radar Avatar Updated")

            // Logout clears in-memory entries without deleting saved file.
            store.resetForLogout()
            XCTAssertTrue(store.recentPeople.isEmpty)

            // Signing into a different account isolates its history.
            store.bindSession(gridKey: "agni", name: "AccountB", agentId: selfB.uuidString)
            XCTAssertTrue(store.recentPeople.isEmpty)
            store.resetForLogout()

            // Signing back into AccountA restores persisted entries.
            store.bindSession(gridKey: "agni", name: "AccountA", agentId: selfA.uuidString)
            XCTAssertEqual(Set(store.recentPeople.map(\.id)), Set([chatPartner, imPartner, nearbyResident]))
            XCTAssertEqual(store.recentPeople.first { $0.id == nearbyResident }?.name, "Radar Avatar Updated")

            // Explicit Clear All removes both in-memory and on-disk history.
            store.clearRecentPeople()
            XCTAssertTrue(store.recentPeople.isEmpty)
            store.resetForLogout()
            store.bindSession(gridKey: "agni", name: "AccountA", agentId: selfA.uuidString)
            XCTAssertTrue(store.recentPeople.isEmpty)
        }
    }
}
