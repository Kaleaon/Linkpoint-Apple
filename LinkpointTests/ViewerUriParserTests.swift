import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class ViewerUriMockProfileGateway: ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability = .available
    var fetchedIds: [UUID] = []
    var nextProfile = ResidentProfileDetails(bio: "Mock bio")

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected"))
            return
        }
        fetchedIds.append(id)
        completion(.live(nextProfile))
    }

    func updateOwnProfile(
        agentId _: UUID,
        draft _: ResidentProfileEditDraft,
        hasSession _: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        completion(.live(nil))
    }
}

final class ViewerUriParserTests: XCTestCase {
    // MARK: - Inline AttributedString substitution & internal link URL mapping

    func testAttributedTextReplacesViewerUrisInlineAndMapsInternalLinkIndices() {
        let agentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let groupId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

        let text = "Welcome (secondlife:///app/agent/\(agentId.uuidString)/completename)! "
            + "Join secondlife:///app/group/\(groupId.uuidString)/about, "
            + "run sl:///app/chat/7/Click%20Me., "
            + "visit secondlife://Ahern/128/128/30 and https://example.org/help."

        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 5)

        // Verify exact UTF-16 ranges after trailing punctuation trimming.
        for span in spans {
            let slice = (text as NSString).substring(with: NSRange(
                location: span.utf16Start,
                length: span.utf16EndExclusive - span.utf16Start
            ))
            XCTAssertEqual(slice, span.rawText)
        }

        // Verify inline AttributedString substitution and internal link URL mapping.
        let attributed = InlineChatLinkParser.attributedText(for: text, spans: spans) { span in
            switch span.viewerUri {
            case .agent: return "Alice Resident"
            case .group: return "Firestorm Support"
            case .chat(_, let msg): return msg
            case .teleport, .worldmap, .parcel, .objectIm, nil: return span.rawText
            }
        }
        let plain = String(attributed.characters)
        XCTAssertTrue(plain.contains("Welcome (Alice Resident)!"))
        XCTAssertTrue(plain.contains("Join Firestorm Support,"))
        XCTAssertTrue(plain.contains("run Click Me.,"))
        XCTAssertFalse(plain.contains(agentId.uuidString))
        XCTAssertFalse(plain.contains(groupId.uuidString))

        let linkedIndices = attributed.runs.compactMap { run -> Int? in
            guard let url = run.link else { return nil }
            return InlineChatLinkParser.spanIndex(forInternalLinkURL: url)
        }
        XCTAssertEqual(linkedIndices, [0, 1, 2, 3, 4])

        // Non-internal URLs never resolve to a span index.
        XCTAssertNil(InlineChatLinkParser.spanIndex(forInternalLinkURL: URL(string: "https://example.org/span/0")!))
        XCTAssertNil(InlineChatLinkParser.spanIndex(forInternalLinkURL: URL(string: "linkpoint-chat-link://other/0")!))
    }

    // MARK: - SocialChatStore caching, deduplication, router integration, and logout

    @MainActor
    func testSocialChatStoreCachesNamesDeduplicatesLookupsAndClearsOnLogout() async {
        let friendId = UUID()
        let nearbyId = UUID()
        let unknownId = UUID()
        let groupId = UUID()
        let selfId = UUID()
        let gateway = ViewerUriMockProfileGateway()

        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )
        store.applyFriends([FriendRow(id: friendId, name: "Alice Friend", online: true)])
        store.applyNearbyResidents([
            NearbyResidentRow(id: nearbyId, name: "Bob Nearby", distanceMetres: 5, isFriend: false),
        ])
        store.noteResolvedGroupName(groupId: groupId, name: "Builders Brewery")

        let friendSpan = InlineChatLinkParser.parse("secondlife:///app/agent/\(friendId.uuidString)/completename")[0]
        let nearbySpan = InlineChatLinkParser.parse("secondlife:///app/agent/\(nearbyId.uuidString)/mention")[0]
        let unknownSpan = InlineChatLinkParser.parse("secondlife:///app/agent/\(unknownId.uuidString)/about")[0]
        let groupSpan = InlineChatLinkParser.parse("secondlife:///app/group/\(groupId.uuidString)/about")[0]

        XCTAssertEqual(store.resolveViewerUriAgentName(for: selfId), "Self Resident")
        XCTAssertEqual(store.resolveViewerUriAgentName(for: friendId), "Alice Friend")
        XCTAssertEqual(store.resolveViewerUriAgentName(for: nearbyId), "Bob Nearby")
        XCTAssertEqual(store.resolveViewerUriGroupName(for: groupId), "Builders Brewery")
        XCTAssertEqual(
            ViewerUriRouter.cachedResidentName(for: selfId, socialChatStore: store),
            "Self Resident"
        )
        XCTAssertEqual(
            ViewerUriRouter.cachedResidentName(for: friendId, socialChatStore: store),
            "Alice Friend"
        )

        // Calling prepareViewerUriLookups repeatedly for the same unknown UUID emits at most one fetch.
        store.prepareViewerUriLookups(for: [friendSpan, nearbySpan, groupSpan, unknownSpan, unknownSpan])
        store.prepareViewerUriLookups(for: [unknownSpan])
        XCTAssertTrue(store.isViewerUriLookupInFlight(for: unknownSpan))
        XCTAssertFalse(store.isViewerUriLookupInFlight(for: friendSpan))
        await Task.yield()
        XCTAssertEqual(gateway.fetchedIds, [unknownId])

        // Logout clears cached names and lookup state.
        store.resetForLogout()
        XCTAssertTrue(store.cachedViewerUriAgentNames.isEmpty)
        XCTAssertTrue(store.inFlightViewerUriAgentLookups.isEmpty)
        XCTAssertNil(store.resolveViewerUriAgentName(for: friendId))
        XCTAssertNil(store.resolveViewerUriGroupName(for: groupId))
    }
}

final class HopTourShareCodecTests: XCTestCase {
    func testCanonicalSlurlClampsAndEncodesRegionSpaces() {
        XCTAssertEqual(
            HopTourShareCodec.canonicalSlurl(regionName: " Da Boom ", x: 300, y: -5, z: 9999),
            "secondlife://Da%20Boom/255/0/4095"
        )
        XCTAssertEqual(
            HopTourShareCodec.canonicalSlurl(
                regionName: "Welcome", x: 128, y: 128, z: 30, gridHost: "grid.example.com:8002"
            ),
            "hop://grid.example.com:8002/Welcome/128/128/30"
        )
        XCTAssertEqual(HopTourShareCodec.canonicalSlurl(regionName: "  "), "")
    }

    func testPlainTextRoundTripKeepsHeaderTitlesAndCoords() {
        let tour = HopItinerary(name: "Friday Hop", stops: [
            HopItineraryStop(title: "Club", regionName: "Da Boom", x: 10, y: 20, z: 30),
            HopItineraryStop(title: "", regionName: "Welcome", x: 1, y: 2, z: 3),
        ])
        let text = HopTourShareCodec.encodePlainText(tour)
        XCTAssertEqual(
            text,
            "# Friday Hop\n"
                + "1. Club - secondlife://Da%20Boom/10/20/30\n"
                + "2. Welcome - secondlife://Welcome/1/2/3"
        )
        let decoded = HopTourShareCodec.decode(text)
        XCTAssertEqual(decoded?.name, "Friday Hop")
        XCTAssertEqual(decoded?.stops.map(\.title), ["Club", "Welcome"])
        XCTAssertEqual(decoded?.stops.map(\.regionName), ["Da Boom", "Welcome"])
        XCTAssertEqual(decoded?.stops.map(\.x), [10, 1])
    }

    func testQrPayloadRoundTripEscapesSeparators() {
        let tour = HopItinerary(name: "A ~ B; C", stops: [
            HopItineraryStop(
                title: "Semi;Tilde~", regionName: "Da Boom", x: 10, y: 20, z: 30,
                gridScope: "grid.example.com"
            ),
        ])
        let payload = HopTourShareCodec.encodeQrPayload(tour)
        XCTAssertEqual(
            payload,
            "linkpoint://tour?name=A%20%7E%20B%3B%20C"
                + "&s=Da%20Boom~10~20~30~Semi%3BTilde%7E~grid.example.com"
        )
        let decoded = payload.flatMap(HopTourShareCodec.decodeQrUri)
        XCTAssertEqual(decoded?.name, "A ~ B; C")
        XCTAssertEqual(decoded?.stops.first?.title, "Semi;Tilde~")
        XCTAssertEqual(decoded?.stops.first?.gridScope, "grid.example.com")
        XCTAssertEqual(
            decoded?.stops.first?.slurl,
            "hop://grid.example.com/Da%20Boom/10/20/30"
        )
    }

    func testQrDecodeRejectsForeignAndMalformedPayloads() {
        XCTAssertNil(HopTourShareCodec.decodeQrUri("https://tour?name=X&s=A~1~2~3"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://other?s=A~1~2~3"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://tour?s=A~1~2~3#frag"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://tour:8080?s=A~1~2~3"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://tour?=bad&s=A~1~2~3"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://tour?name=X"))
        XCTAssertNil(HopTourShareCodec.decodeQrUri("linkpoint://tour?s=~1~2~3"))
        // Malformed stops are skipped; coord fallbacks use the defaults.
        let decoded = HopTourShareCodec.decodeQrUri(
            "linkpoint://tour?s=bad;Welcome~x~999~3"
        )
        XCTAssertEqual(decoded?.name, HopTourShareCodec.defaultTourName)
        XCTAssertEqual(decoded?.stops.first?.x, SlurlParser.defaultX)
        XCTAssertEqual(decoded?.stops.first?.y, SlurlParser.maxXY)
    }

    func testPlainDecodeAcceptsBareRegionCoordsAndFirstHeaderOnly() {
        let decoded = HopTourShareCodec.decode(
            "# First\n# Second\n- Welcome/10/20/30\nnot a stop\n"
        )
        XCTAssertEqual(decoded?.name, "First")
        XCTAssertEqual(decoded?.stops.count, 1)
        XCTAssertEqual(decoded?.stops.first?.regionName, "Welcome")
        XCTAssertEqual(
            decoded?.stops.first?.slurl, "secondlife://Welcome/10/20/30"
        )
        XCTAssertNil(HopTourShareCodec.decode("  \n# Only a header\n"))
    }

    func testNextActionableStopPrefersPendingThenDeferred() {
        let visited = HopItineraryStop(
            title: "A", regionName: "A", status: .visited
        )
        let deferred = HopItineraryStop(
            title: "B", regionName: "B", status: .deferred
        )
        let pending = HopItineraryStop(title: "C", regionName: "C")
        XCTAssertEqual(
            HopItinerary(name: "T", stops: [visited, deferred, pending])
                .nextActionableStop?.title,
            "C"
        )
        XCTAssertEqual(
            HopItinerary(name: "T", stops: [visited, deferred])
                .nextActionableStop?.title,
            "B"
        )
        XCTAssertNil(
            HopItinerary(name: "T", stops: [visited]).nextActionableStop
        )
        XCTAssertTrue(HopItinerary(name: "T", stops: [visited]).isCompleted)
        XCTAssertFalse(HopItinerary(name: "T").isCompleted)
    }

    func testQrPayloadCapsStopsAndBytes() {
        let many = HopItinerary(name: "T", stops: (0..<70).map {
            HopItineraryStop(title: "S\($0)", regionName: "R\($0)")
        })
        let payload = HopTourShareCodec.encodeQrPayload(many)
        XCTAssertEqual(
            payload?.components(separatedBy: ";").count,
            HopTourShareCodec.maxImportStops
        )
        let huge = HopItinerary(name: "T", stops: [
            HopItineraryStop(
                title: String(repeating: "x", count: 3_000), regionName: "Welcome"
            ),
        ])
        XCTAssertNil(HopTourShareCodec.encodeQrPayload(huge))
        XCTAssertNil(HopTourShareCodec.encodeQrPayload(HopItinerary(name: "T")))
    }
}

final class HopItineraryReducerTests: XCTestCase {
    private func stop(
        _ id: String, _ region: String, status: HopStopStatus = .pending
    ) -> HopItineraryStop {
        HopItineraryStop(
            id: id, title: region, regionName: region, status: status,
            visitedAtMs: status == .visited ? 7 : nil
        )
    }

    private func tour(_ id: String, stops: [HopItineraryStop] = []) -> HopItinerary {
        HopItinerary(id: id, name: id, stops: stops, createdAtMs: 1, updatedAtMs: 1)
    }

    func testCreatePrependsBlankNameDefaultsAndCapsAtFifty() {
        let many = HopItinerarySnapshot(
            itineraries: (0..<50).map { tour("t\($0)") }
        )
        let (next, created) = HopItineraryReducer.createItinerary(
            many, name: "  ", nowMs: 99, id: "new"
        )
        XCTAssertEqual(created.name, "Hop Tour")
        XCTAssertEqual(next.itineraries.count, 50)
        XCTAssertEqual(next.itineraries.first?.id, "new")
        XCTAssertEqual(next.itineraries.last?.id, "t48")
    }

    func testRenameBlankIsNoOpAndMoveClamps() {
        let snap = HopItinerarySnapshot(itineraries: [tour("a"), tour("b")])
        XCTAssertEqual(
            HopItineraryReducer.renameItinerary(
                snap, itineraryId: "a", newName: " ", nowMs: 5
            ),
            snap
        )
        let moved = HopItineraryReducer.moveItinerary(
            snap, itineraryId: "a", delta: 9
        )
        XCTAssertEqual(moved.itineraries.map(\.id), ["b", "a"])
    }

    func testDuplicateResetsStopsAndDeleteClearsActivePause() {
        let snap = HopItinerarySnapshot(
            itineraries: [tour("a", stops: [stop("s1", "Welcome", status: .visited)])],
            activeItineraryId: "a", activePaused: true
        )
        let (dupSnap, duplicated) = HopItineraryReducer.duplicateItinerary(
            snap, itineraryId: "a", copySuffix: "(copy)", nowMs: 10
        )
        XCTAssertEqual(duplicated?.name, "a (copy)")
        XCTAssertEqual(dupSnap.itineraries.count, 2)
        XCTAssertEqual(duplicated?.stops.first?.status, .pending)
        XCTAssertNil(duplicated?.stops.first?.visitedAtMs)
        XCTAssertNotEqual(duplicated?.stops.first?.id, "s1")
        let deleted = HopItineraryReducer.deleteItinerary(snap, itineraryId: "a")
        XCTAssertNil(deleted.activeItineraryId)
        XCTAssertFalse(deleted.activePaused)
    }

    func testRestoreRefusesDuplicateIdAndRestoresActive() {
        let snap = HopItinerarySnapshot(itineraries: [tour("a")])
        XCTAssertEqual(
            HopItineraryReducer.restoreItinerary(snap, itinerary: tour("a"), index: 0),
            snap
        )
        let restored = HopItineraryReducer.restoreItinerary(
            snap, itinerary: tour("b"), index: 9, wasActive: true, wasPaused: true
        )
        XCTAssertEqual(restored.itineraries.map(\.id), ["a", "b"])
        XCTAssertEqual(restored.activeItineraryId, "b")
        XCTAssertTrue(restored.activePaused)
    }

    func testStopOpsCapToggleAndRestoreGuard() {
        var snap = HopItinerarySnapshot(itineraries: [tour("a")])
        for i in 0..<70 {
            snap = HopItineraryReducer.addStop(
                snap, itineraryId: "a", stop: stop("s\(i)", "R\(i)"), nowMs: 2
            )
        }
        XCTAssertEqual(snap.itineraries[0].stops.count, 64)
        let toggled = HopItineraryReducer.toggleStopVisited(
            snap, itineraryId: "a", stopId: "s0", nowMs: 42
        )
        XCTAssertEqual(toggled.itineraries[0].stops[0].status, .visited)
        XCTAssertEqual(toggled.itineraries[0].stops[0].visitedAtMs, 42)
        XCTAssertEqual(
            HopItineraryReducer.restoreStop(
                snap, itineraryId: "a", stop: stop("s0", "R0"), index: 0, nowMs: 3
            ),
            snap
        )
    }

    func testArrivalPreferenceDeferNextAndImportReset() {
        let snap = HopItinerarySnapshot(itineraries: [
            tour("a", stops: [stop("s1", "Welcome"), stop("s2", "Welcome")]),
        ])
        let (arrived, matched) = HopItineraryReducer.markArrivalVisited(
            snap, itineraryId: "a", arrivedRegionName: "welcome",
            preferredStopId: "s2", nowMs: 50
        )
        XCTAssertEqual(matched?.id, "s2")
        XCTAssertEqual(arrived.itineraries[0].stops[1].status, .visited)
        let (deferred, nextOpen) = HopItineraryReducer.deferStopAndSelectNextOpen(
            snap, itineraryId: "a", stopId: "s1", nowMs: 51
        )
        XCTAssertEqual(deferred.itineraries[0].stops[0].status, .deferred)
        XCTAssertEqual(nextOpen?.id, "s2")
        let decoded = DecodedHopTour(
            name: " ", stops: [stop("x", "Welcome", status: .visited)]
        )
        let (_, imported) = HopItineraryReducer.importTour(
            snap, decoded: decoded, nowMs: 52
        )
        XCTAssertEqual(imported.name, HopTourShareCodec.defaultTourName)
        XCTAssertEqual(imported.stops.first?.status, .pending)
        XCTAssertNotEqual(imported.stops.first?.id, "x")
    }
}

final class HopItineraryPersistenceCodecTests: XCTestCase {
    func testRoundTripPreservesSnapshotAndOmitsNulls() throws {
        let stop = HopItineraryStop(
            id: "s1", title: "Club", regionName: "Ahern",
            x: 10, y: 20, z: 30, status: .visited, visitedAtMs: 99
        )
        let snapshot = HopItinerarySnapshot(
            itineraries: [HopItinerary(
                id: "t1", name: "Night", stops: [stop],
                createdAtMs: 1, updatedAtMs: 2
            )],
            activeItineraryId: "t1",
            activePaused: true
        )
        let encoded = try XCTUnwrap(HopItineraryPersistenceCodec.encode(snapshot))
        XCTAssertTrue(encoded.contains("\"schemaVersion\" : 1"))
        XCTAssertFalse(encoded.contains("landmarkAssetId"))
        XCTAssertEqual(HopItineraryPersistenceCodec.decode(encoded), snapshot)
    }

    func testDecodeRefusesOtherSchemaAndGarbage() {
        XCTAssertNil(HopItineraryPersistenceCodec.decode(
            #"{"schemaVersion":2,"itineraries":[]}"#
        ))
        XCTAssertNil(HopItineraryPersistenceCodec.decode("not json"))
        XCTAssertNil(HopItineraryPersistenceCodec.decode(
            #"{"itineraries":[{"name":"No Id"}]}"#
        ))
    }

    func testDecodeDefaultsAndRepairsLikeAndroid() throws {
        let raw = """
        {"futureKey":true,"activeItineraryId":"gone","activePaused":true,
         "itineraries":[{"id":" ","name":"  ","stops":[
           {"id":"","title":" ","regionName":" Da Boom ","status":"WEIRD"}]}]}
        """
        let decoded = try XCTUnwrap(HopItineraryPersistenceCodec.decode(raw))
        XCTAssertNil(decoded.activeItineraryId)
        XCTAssertFalse(decoded.activePaused)
        let tour = try XCTUnwrap(decoded.itineraries.first)
        XCTAssertFalse(tour.id.trimmingCharacters(in: .whitespaces).isEmpty)
        XCTAssertEqual(tour.name, "Hop Tour")
        let stop = try XCTUnwrap(tour.stops.first)
        XCTAssertFalse(stop.id.isEmpty)
        XCTAssertEqual(stop.title, " Da Boom ")
        XCTAssertEqual(stop.regionName, "Da Boom")
        XCTAssertEqual(stop.x, SlurlParser.defaultX)
        XCTAssertEqual(stop.y, SlurlParser.defaultY)
        XCTAssertEqual(stop.z, SlurlParser.defaultZ)
        XCTAssertEqual(stop.status, .pending)
        XCTAssertEqual(
            stop.slurl,
            HopTourShareCodec.canonicalSlurl(
                regionName: " Da Boom ",
                x: SlurlParser.defaultX,
                y: SlurlParser.defaultY,
                z: SlurlParser.defaultZ
            )
        )
    }

    func testDecodeKeepsValidActiveAndPause() throws {
        let raw = """
        {"schemaVersion":1,"activeItineraryId":"t1","activePaused":true,
         "itineraries":[{"id":"t1","name":"Tour"}]}
        """
        let decoded = try XCTUnwrap(HopItineraryPersistenceCodec.decode(raw))
        XCTAssertEqual(decoded.activeItineraryId, "t1")
        XCTAssertTrue(decoded.activePaused)
        XCTAssertEqual(decoded.itineraries.first?.stops.count, 0)
    }
}

final class HopItineraryFileStoreTests: XCTestCase {
    private var root: URL!
    private var store: HopItineraryFileStore!
    private let hash64 = String(repeating: "a", count: 64)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "hop-store-tests-" + UUID().uuidString, isDirectory: true
            )
        store = HopItineraryFileStore(storageDirectory: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func snapshot() -> HopItinerarySnapshot {
        HopItinerarySnapshot(
            itineraries: [
                HopItinerary(
                    id: "t1", name: "Tour",
                    stops: [
                        HopItineraryStop(
                            id: "s1", title: "Da Boom",
                            regionName: "Da Boom"
                        )
                    ],
                    createdAtMs: 10, updatedAtMs: 20
                )
            ],
            activeItineraryId: "t1",
            activePaused: true
        )
    }

    func testCanonicalScopePlacementAndRoundTrip() throws {
        let scope = "agni_" + hash64
        let file = try XCTUnwrap(store.fileURL(forAccountScope: scope))
        XCTAssertEqual(
            file.path,
            root.appendingPathComponent("agni")
                .appendingPathComponent(hash64)
                .appendingPathComponent("itineraries.json").path
        )
        store.save(accountScope: scope, snapshot: snapshot())
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(store.load(accountScope: scope), snapshot())
        XCTAssertEqual(store.perGridBytesOnDisk().keys.sorted(), ["agni"])
        XCTAssertGreaterThan(store.totalBytesOnDisk(), 0)
    }

    func testNonCanonicalScopeHashesDirectoryName() throws {
        let dir = try XCTUnwrap(
            store.directoryURL(forAccountScope: "  Joe Resident ")
        )
        XCTAssertEqual(dir.lastPathComponent.count, 32)
        XCTAssertFalse(dir.lastPathComponent.contains("joe"))
        XCTAssertNil(store.directoryURL(forAccountScope: "   "))
        XCTAssertEqual(
            store.load(accountScope: "   "), HopItinerarySnapshot()
        )
    }

    func testEmptySaveDeletesFiles() throws {
        let scope = "agni_" + hash64
        store.save(accountScope: scope, snapshot: snapshot())
        let file = try XCTUnwrap(store.fileURL(forAccountScope: scope))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        store.save(
            accountScope: scope, snapshot: HopItinerarySnapshot()
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(
            store.load(accountScope: scope), HopItinerarySnapshot()
        )
    }

    func testLegacyFileMigratesOnLoad() throws {
        let scope = "agni_" + hash64
        let legacy = store.legacyFileURL(forAccountScope: scope)
        XCTAssertTrue(
            legacy.lastPathComponent.hasPrefix("itineraries_")
        )
        XCTAssertEqual(legacy.lastPathComponent.count, 24 + 12 + 5)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true
        )
        let raw = try XCTUnwrap(
            HopItineraryPersistenceCodec.encode(snapshot())
        )
        try raw.write(to: legacy, atomically: false, encoding: .utf8)
        XCTAssertGreaterThan(store.sharedLegacyBytesOnDisk(), 0)
        XCTAssertEqual(store.load(accountScope: scope), snapshot())
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: legacy.path)
        )
        let file = try XCTUnwrap(store.fileURL(forAccountScope: scope))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testClearAccountGridAndAll() throws {
        let agni = "agni_" + hash64
        let aditi = "aditi_" + String(repeating: "b", count: 64)
        store.save(accountScope: agni, snapshot: snapshot())
        store.save(accountScope: aditi, snapshot: snapshot())
        store.clearGrid(gridCacheKey: "   ")
        XCTAssertGreaterThan(store.totalBytesOnDisk(), 0)
        store.clearAccount(accountScope: agni)
        XCTAssertEqual(
            store.load(accountScope: agni), HopItinerarySnapshot()
        )
        XCTAssertEqual(store.load(accountScope: aditi), snapshot())
        store.clearGrid(gridCacheKey: "aditi")
        XCTAssertEqual(
            store.load(accountScope: aditi), HopItinerarySnapshot()
        )
        store.save(accountScope: agni, snapshot: snapshot())
        store.clearAllGrids()
        XCTAssertEqual(store.totalBytesOnDisk(), 0)
    }

    func testMatchesGridAndCanonicalParse() {
        XCTAssertTrue(
            HopItineraryFileStore.matchesGrid(
                accountScope: "agni_" + hash64, gridCacheKey: "agni"
            )
        )
        XCTAssertFalse(
            HopItineraryFileStore.matchesGrid(
                accountScope: "agni_" + hash64, gridCacheKey: "aditi"
            )
        )
        XCTAssertTrue(
            HopItineraryFileStore.matchesGrid(
                accountScope: "mock:joe", gridCacheKey: "local"
            )
        )
        XCTAssertFalse(
            HopItineraryFileStore.matchesGrid(
                accountScope: "", gridCacheKey: "agni"
            )
        )
        XCTAssertNil(
            HopItineraryFileStore.parseCanonicalAccountScope(
                "agni_short"
            )
        )
        XCTAssertEqual(
            HopItineraryFileStore.parseCanonicalAccountScope(
                "mock_" + hash64
            )?.grid,
            "local"
        )
    }
}

final class HopItineraryControllerTests: XCTestCase {
    private func makeController() -> (
        HopItineraryController, HopItineraryFileStore, URL
    ) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "hop-controller-991-\(UUID().uuidString)",
                isDirectory: true
            )
        let store = HopItineraryFileStore(storageDirectory: dir)
        var tick: Int64 = 1_000
        let controller = HopItineraryController(store: store) {
            tick += 1
            return tick
        }
        return (controller, store, dir)
    }

    func testBindCreateAddStartPauseExitPersists() {
        let (controller, store, dir) = makeController()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(controller.isAccountBound)
        controller.bindAccount("  test-account-991  ")
        XCTAssertTrue(controller.isAccountBound)
        let tour = controller.createItinerary(name: "Gallery Hop")
        let stop = HopItineraryStop(
            title: "Gallery", regionName: "Ahern", x: 128, y: 64, z: 22
        )
        let withStop = controller.addStop(
            itineraryId: nil, stop: stop
        )
        XCTAssertEqual(withStop.id, tour.id)
        XCTAssertEqual(withStop.stops.count, 1)
        controller.startItinerary(itineraryId: tour.id)
        XCTAssertTrue(controller.currentState().isHudVisible)
        XCTAssertEqual(
            controller.currentState().nextActionableStop?.id, stop.id
        )
        controller.pauseActiveItinerary()
        XCTAssertTrue(controller.currentState().activePaused)
        controller.resumeActiveItinerary()
        XCTAssertFalse(controller.currentState().activePaused)
        controller.toggleHudCollapsed()
        XCTAssertTrue(controller.currentState().hudCollapsed)
        controller.exitActiveItinerary()
        XCTAssertNil(controller.currentState().activeItineraryId)
        let reloaded = HopItineraryController(store: store)
        reloaded.bindAccount("test-account-991")
        XCTAssertEqual(reloaded.currentState().itineraries.count, 1)
        XCTAssertEqual(
            reloaded.currentState().itineraries.first?.stops.count, 1
        )
    }

    func testDeleteAndRemoveUndoRestore() {
        let (controller, _, dir) = makeController()
        defer { try? FileManager.default.removeItem(at: dir) }
        controller.bindAccount("test-account-991")
        let tour = controller.createItinerary(name: "Undo Hop")
        let first = HopItineraryStop(
            title: "One", regionName: "Ahern"
        )
        let second = HopItineraryStop(
            title: "Two", regionName: "Dore"
        )
        controller.addStop(itineraryId: tour.id, stop: first)
        controller.addStop(itineraryId: tour.id, stop: second)
        controller.startItinerary(itineraryId: tour.id)
        let removedStop = controller.removeStopWithUndo(
            itineraryId: tour.id, stopId: first.id
        )
        XCTAssertEqual(removedStop?.originalIndex, 0)
        XCTAssertEqual(
            controller.currentState().activeItinerary?.stops.count, 1
        )
        XCTAssertTrue(controller.restoreStop(removedStop!))
        XCTAssertFalse(controller.restoreStop(removedStop!))
        let deleted = controller.deleteItineraryWithUndo(
            itineraryId: tour.id
        )
        XCTAssertEqual(deleted?.wasActive, true)
        XCTAssertTrue(controller.currentState().itineraries.isEmpty)
        XCTAssertTrue(controller.restoreItinerary(deleted!))
        XCTAssertFalse(controller.restoreItinerary(deleted!))
        XCTAssertEqual(
            controller.currentState().activeItineraryId, tour.id
        )
    }

    func testImportStagesPreLoginThenFlushesOnBind() {
        let (controller, _, dir) = makeController()
        defer { try? FileManager.default.removeItem(at: dir) }
        let decoded = DecodedHopTour(
            name: "Shared Hop",
            stops: [HopItineraryStop(
                title: "Shared", regionName: "Ahern"
            )]
        )
        let staged = controller.importTourWithResult(decoded)
        XCTAssertTrue(staged.stagedForNextLogin)
        XCTAssertTrue(controller.currentState().itineraries.isEmpty)
        controller.bindAccount("test-account-991")
        XCTAssertEqual(controller.currentState().itineraries.count, 1)
        XCTAssertEqual(
            controller.currentState().itineraries.first?.name,
            "Shared Hop"
        )
        let bound = controller.importTourWithResult(decoded)
        XCTAssertFalse(bound.stagedForNextLogin)
        XCTAssertEqual(controller.currentState().itineraries.count, 2)
    }

    func testClearAccountEvictsAndBlankBindResets() {
        let (controller, _, dir) = makeController()
        defer { try? FileManager.default.removeItem(at: dir) }
        controller.bindAccount("test-account-991")
        controller.createItinerary(name: "Clear Hop")
        XCTAssertEqual(controller.currentState().itineraries.count, 1)
        controller.clearAccount("TEST-ACCOUNT-991")
        XCTAssertFalse(controller.isAccountBound)
        XCTAssertTrue(controller.currentState().itineraries.isEmpty)
        controller.bindAccount("test-account-991")
        XCTAssertTrue(controller.currentState().itineraries.isEmpty)
        controller.createItinerary(name: "Again")
        controller.bindAccount("   ")
        XCTAssertFalse(controller.isAccountBound)
        XCTAssertTrue(controller.currentState().itineraries.isEmpty)
    }
}

final class HopItineraryControllerDispatchTests: XCTestCase {
    private final class Harness {
        var launched: [HopItineraryStop] = []
        var cancelCount = 0
        var gridScope = "grid-a"
    }

    private func makeController(
        _ harness: Harness
    ) -> (HopItineraryController, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "hop-dispatch-1860-\(UUID().uuidString)",
                isDirectory: true
            )
        let store = HopItineraryFileStore(storageDirectory: dir)
        var tick: Int64 = 2_000
        let controller = HopItineraryController(
            store: store,
            activeGridScopeProvider: { harness.gridScope },
            launchTeleport: { harness.launched.append($0) },
            cancelActiveTeleport: { harness.cancelCount += 1 }
        ) {
            tick += 1
            return tick
        }
        return (controller, dir)
    }

    func testNextStopResumesAndCrossGridPromptConfirmDismiss() {
        let harness = Harness()
        harness.gridScope = "GRID-A"
        let (controller, dir) = makeController(harness)
        defer { try? FileManager.default.removeItem(at: dir) }
        controller.bindAccount("dispatch-account-1860")
        let tour = controller.createItinerary(name: "Dispatch Hop")
        let first = HopItineraryStop(
            title: "One", regionName: "Ahern", gridScope: "grid-a"
        )
        let second = HopItineraryStop(
            title: "Two", regionName: "Dore", gridScope: "grid-b"
        )
        controller.addStop(itineraryId: tour.id, stop: first)
        controller.addStop(itineraryId: tour.id, stop: second)
        controller.startItinerary(itineraryId: tour.id)
        controller.pauseActiveItinerary()
        XCTAssertTrue(controller.teleportToNextStop())
        XCTAssertFalse(controller.currentState().activePaused)
        XCTAssertEqual(harness.launched.map(\.id), [first.id])
        XCTAssertEqual(
            controller.currentState().activeTargetStopId, first.id
        )
        XCTAssertTrue(
            controller.teleportToStop(
                itineraryId: tour.id, stopId: second.id
            )
        )
        XCTAssertEqual(harness.launched.count, 1)
        XCTAssertEqual(
            controller.currentState().pendingCrossGridStop?.stop.id,
            second.id
        )
        XCTAssertEqual(
            controller.currentState().pendingCrossGridStop?
                .activeGridScope,
            "GRID-A"
        )
        controller.dismissCrossGridStopTeleport()
        XCTAssertNil(controller.currentState().pendingCrossGridStop)
        XCTAssertTrue(
            controller.teleportToStop(
                itineraryId: tour.id, stopId: second.id
            )
        )
        controller.confirmCrossGridStopTeleport()
        XCTAssertNil(controller.currentState().pendingCrossGridStop)
        XCTAssertEqual(
            harness.launched.map(\.id), [first.id, second.id]
        )
        XCTAssertEqual(
            controller.currentState().activeTargetStopId, second.id
        )
        XCTAssertFalse(
            controller.teleportToStop(
                itineraryId: tour.id, stopId: "missing"
            )
        )
    }

    func testSkipRetryArrivalAndDeferAdvance() {
        let harness = Harness()
        let (controller, dir) = makeController(harness)
        defer { try? FileManager.default.removeItem(at: dir) }
        controller.bindAccount("dispatch-account-1860")
        let tour = controller.createItinerary(name: "Skip Hop")
        let first = HopItineraryStop(
            title: "One", regionName: "Ahern"
        )
        let second = HopItineraryStop(
            title: "Two", regionName: "Dore"
        )
        let third = HopItineraryStop(
            title: "Three", regionName: "Morris"
        )
        controller.addStop(itineraryId: tour.id, stop: first)
        controller.addStop(itineraryId: tour.id, stop: second)
        controller.addStop(itineraryId: tour.id, stop: third)
        controller.startItinerary(itineraryId: tour.id)
        XCTAssertTrue(controller.teleportToNextStop())
        var failed = TeleportSessionState(destination: "Ahern")
        failed.phase = .failed
        failed.reasonCode = TeleportFailurePolicy.codeRegionFull
        XCTAssertTrue(controller.canSkipAndRetryLater(failed))
        failed.reasonCode = "parcel_full"
        XCTAssertTrue(controller.canSkipAndRetryLater(failed))
        failed.reasonCode = "no_host"
        XCTAssertFalse(controller.canSkipAndRetryLater(failed))
        failed.phase = .completed
        failed.reasonCode = TeleportFailurePolicy.codeRegionFull
        XCTAssertFalse(controller.canSkipAndRetryLater(failed))
        XCTAssertFalse(controller.canSkipAndRetryLater(nil))
        XCTAssertTrue(controller.skipAndRetryLaterCurrentStop())
        XCTAssertEqual(harness.cancelCount, 1)
        XCTAssertEqual(
            harness.launched.map(\.id), [first.id, second.id]
        )
        let stops = controller.currentState().activeItinerary?.stops
        XCTAssertEqual(stops?.first?.status, .deferred)
        XCTAssertEqual(
            controller.currentState().activeTargetStopId, second.id
        )
        var completed = TeleportSessionState(destination: "Dore")
        completed.phase = .completed
        completed.regionName = "Dore"
        completed.attemptId = 7
        controller.onTeleportSessionStateChanged(completed)
        let afterArrival =
            controller.currentState().activeItinerary?.stops
        XCTAssertEqual(afterArrival?[1].status, .visited)
        XCTAssertNil(controller.currentState().activeTargetStopId)
        controller.onTeleportSessionStateChanged(completed)
        XCTAssertEqual(
            controller.currentState().activeItinerary?.stops[2]
                .status,
            .pending
        )
        XCTAssertFalse(controller.deferStopAndAdvance())
        let afterDefer =
            controller.currentState().activeItinerary?.stops
        XCTAssertEqual(afterDefer?[2].status, .deferred)
        XCTAssertNil(controller.currentState().activeTargetStopId)
    }
}

// MARK: - Hop HUD presentation tests (mirror cycle 992 stage, landed s1861)

final class HopHudPresentationTests: XCTestCase {
    private func stop(
        _ title: String, _ status: HopStopStatus
    ) -> HopItineraryStop {
        HopItineraryStop(
            title: title, regionName: title, status: status)
    }

    func testPendingHeadlineProgressAndSkip() {
        let tour = HopItinerary(name: "Clubs", stops: [
            stop("A", .visited), stop("B", .pending),
            stop("C", .deferred),
        ])
        let p = HopHudPresentation(
            itinerary: tour, paused: true, collapsed: false)
        XCTAssertEqual(p.progressLabel, "1/3")
        XCTAssertEqual(p.stopHeadline, "B")
        XCTAssertFalse(p.isDeferredRetry)
        XCTAssertEqual(p.nextActionLabel, "Next Stop")
        XCTAssertTrue(p.isNextEnabled)
        XCTAssertTrue(p.isSkipEnabled)
        XCTAssertTrue(p.showsPausedBadge)
        XCTAssertEqual(p.pauseActionLabel, "Resume")
        XCTAssertEqual(p.deferredSummary, "Deferred to retry: 1")
        XCTAssertEqual(p.collapseLabel, "Collapse hop tour HUD")
        XCTAssertEqual(p.collapseStateDescription, "Expanded")
    }

    func testDeferredRetryDisablesSkipAndCollapsedHidesSummary() {
        let tour = HopItinerary(name: "Clubs", stops: [
            stop("A", .visited), stop("B", .deferred),
        ])
        let p = HopHudPresentation(
            itinerary: tour, paused: false, collapsed: true)
        XCTAssertEqual(p.stopHeadline, "Retry: B")
        XCTAssertTrue(p.isDeferredRetry)
        XCTAssertEqual(p.nextActionLabel, "Retry")
        XCTAssertTrue(p.isNextEnabled)
        XCTAssertFalse(p.isSkipEnabled)
        XCTAssertFalse(p.showsDeferredSummary)
        XCTAssertNil(p.deferredSummary)
        XCTAssertEqual(p.pauseActionLabel, "Pause")
        XCTAssertEqual(p.collapseLabel, "Expand hop tour HUD")
        XCTAssertEqual(p.collapseStateDescription, "Collapsed")
    }

    func testCompletedAndEmptyHeadlinesDisableNext() {
        let done = HopItinerary(name: "Clubs", stops: [
            stop("A", .visited),
        ])
        let doneP = HopHudPresentation(
            itinerary: done, paused: false, collapsed: false)
        XCTAssertEqual(doneP.stopHeadline, "Tour complete")
        XCTAssertFalse(doneP.isNextEnabled)
        XCTAssertFalse(doneP.isSkipEnabled)

        let emptyP = HopHudPresentation(
            itinerary: HopItinerary(name: "Empty"),
            paused: false, collapsed: false)
        XCTAssertEqual(emptyP.progressLabel, "0/0")
        XCTAssertEqual(emptyP.stopHeadline, "No stops yet")
        XCTAssertFalse(emptyP.isNextEnabled)
    }

    func testCrossGridBodyArgumentOrderAndIdentifiers() {
        let prompt = CrossGridHopStopPrompt(
            itineraryId: "t1", stop: stop("B", .pending),
            stopGridScope: "osgrid.example",
            activeGridScope: "agni")
        XCTAssertEqual(
            HopHudPresentation.crossGridBody(prompt: prompt),
            "B targets osgrid.example, which differs from your "
                + "active grid (agni). Teleport anyway?")
        XCTAssertEqual(
            HopHudPresentation.pillIdentifier,
            "hop_itinerary_hud_pill")
        XCTAssertEqual(
            HopHudPresentation.nextStopIdentifier, "hop_hud_next_stop")
        XCTAssertEqual(HopHudLabels.catalogKeys.count, 19)
    }
}

/// s1862: hop HUD catalog keys landed in Localizable.xcstrings
/// (18 new keys; common.cancel reused for Android action_cancel).
final class HopHudCatalogKeys1862Tests: XCTestCase {
    func testCatalogKeysAreDottedAndComplete() {
        XCTAssertEqual(HopHudLabels.catalogKeys.count, 19)
        XCTAssertEqual(HopHudLabels.catalogKeys.first, "hop_itinerary.hud_completed")
        XCTAssertEqual(HopHudLabels.catalogKeys.last, "common.cancel")
        XCTAssertTrue(HopHudLabels.catalogKeys.contains("common.state_collapsed"))
        XCTAssertTrue(HopHudLabels.catalogKeys.contains("hop_itinerary.cross_grid_body"))
        XCTAssertEqual(Set(HopHudLabels.catalogKeys).count, 19)
    }

    func testTypedHopKeysMatchCatalogKeys() {
        let typed = LocalizedStrings.HopItinerary.allKeys.map(\.rawValue)
        XCTAssertEqual(typed.count, 16)
        for key in typed {
            XCTAssertTrue(HopHudLabels.catalogKeys.contains(key), key)
        }
        XCTAssertEqual(
            LocalizedStrings.Common.stateCollapsed.rawValue,
            "common.state_collapsed")
        XCTAssertEqual(
            LocalizedStrings.Common.stateExpanded.rawValue,
            "common.state_expanded")
    }
}

/// s1863: hop HUD host wiring (localized labels, host model,
/// action dispatch to the controller verbs).
final class HopHudHost1863Tests: XCTestCase {
    func testLocalizedLabelsResolveAndFallBack() {
        let labels = HopHudLabels.localized(
            in: Locale(identifier: "fr"),
            resolve: { key in
                key.rawValue == "hop_itinerary.hud_completed"
                    ? "Tour termine" : key.rawValue
            })
        XCTAssertEqual(labels.completed, "Tour termine")
        // Bundle miss keeps the English defaults.
        XCTAssertEqual(labels.empty, "No stops yet")
        XCTAssertEqual(labels.cancel, "Cancel")
        XCTAssertEqual(labels.collapsedState, "Collapsed")
    }

    func testHostModelVisibilityAndCrossGrid() {
        let stop = HopItineraryStop(
            id: "s1", title: "Alpha", regionName: "Alpha")
        let tour = HopItinerary(
            id: "t1", name: "Tour", stops: [stop])
        let prompt = CrossGridHopStopPrompt(
            itineraryId: "t1", stop: stop,
            stopGridScope: "osgrid.example",
            activeGridScope: "agni")
        let hidden = HopHudHostModel(state: HopItineraryUiState())
        XCTAssertFalse(hidden.isVisible)
        XCTAssertNil(hidden.crossGridBody)
        let shown = HopHudHostModel(state: HopItineraryUiState(
            itineraries: [tour], activeItineraryId: "t1",
            activePaused: true, hudCollapsed: true,
            pendingCrossGridStop: prompt))
        XCTAssertTrue(shown.isVisible)
        XCTAssertTrue(shown.paused)
        XCTAssertTrue(shown.collapsed)
        XCTAssertEqual(shown.presentation?.progressLabel, "0/1")
        XCTAssertEqual(
            shown.crossGridBody,
            "Alpha targets osgrid.example, which differs from "
                + "your active grid (agni). Teleport anyway?")
    }

    func testPerformDispatchesToController() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let store = HopItineraryFileStore(storageDirectory: dir)
        let controller = HopItineraryController(store: store)
        let model = HopHudHostModel(state: HopItineraryUiState())
        XCTAssertFalse(controller.currentState().hudCollapsed)
        model.perform(.toggleCollapsed, on: controller)
        XCTAssertTrue(controller.currentState().hudCollapsed)
        model.perform(.toggleCollapsed, on: controller)
        XCTAssertFalse(controller.currentState().hudCollapsed)
        // Dismiss with no prompt is a harmless no-op.
        model.perform(.dismissCrossGrid, on: controller)
        XCTAssertNil(controller.currentState().pendingCrossGridStop)
    }
}

// Mirror cycles 994-995 iOS: hop panel presentation + sheet.

final class HopPanelPresentation995Tests: XCTestCase {
    private func stop(
        _ id: String, _ title: String, _ status: HopStopStatus
    ) -> HopItineraryStop {
        HopItineraryStop(
            id: id, title: title, regionName: "Region \(id)",
            x: 128, y: 64, z: 25,
            slurl: "secondlife://Region%20\(id)/128/64/25",
            status: status
        )
    }

    func testEmptyStateShowsEmptyToursOnly() {
        let panel = HopPanelPresentation(state: HopItineraryUiState())
        XCTAssertTrue(panel.showsEmptyItineraries)
        XCTAssertFalse(panel.showsEmptyStops)
        XCTAssertTrue(panel.itineraryRows.isEmpty)
        XCTAssertTrue(panel.stopRows.isEmpty)
        XCTAssertNil(panel.selectedItineraryId)
    }

    func testActivePausedBadgesAndNextActionable() {
        let tour = HopItinerary(
            id: "t1", name: "Tour",
            stops: [
                stop("s1", "Done", .visited),
                stop("s2", "Later", .deferred),
                stop("s3", "Next", .pending),
            ]
        )
        let state = HopItineraryUiState(
            itineraries: [tour], activeItineraryId: "t1",
            activePaused: true, activeTargetStopId: "s3"
        )
        let panel = HopPanelPresentation(state: state)
        let row = panel.itineraryRows[0]
        XCTAssertEqual(row.progressLabel, "1/3")
        XCTAssertTrue(row.showsPausedBadge)
        XCTAssertFalse(row.showsActiveBadge)
        XCTAssertFalse(row.showsCompletedBadge)
        XCTAssertEqual(row.nextStopTitle, "Next")
        XCTAssertEqual(row.identifier, "hop_panel_itinerary_t1")
        // Pending outranks deferred for next-actionable.
        XCTAssertEqual(
            panel.stopRows.map(\.isNextActionable),
            [false, false, true]
        )
        XCTAssertEqual(
            panel.stopRows.map(\.isActiveTarget),
            [false, false, true]
        )
        XCTAssertEqual(panel.stopRows[2].subtitle, "Region s3 128, 64, 25")
        XCTAssertEqual(panel.stopRows[1].statusLabel, "Deferred")
    }

    func testCompletedOutranksPausedAndActive() {
        let tour = HopItinerary(
            id: "t1", name: "Done Tour",
            stops: [stop("s1", "Only", .visited)]
        )
        let state = HopItineraryUiState(
            itineraries: [tour], activeItineraryId: "t1",
            activePaused: true
        )
        let row = HopPanelPresentation(state: state).itineraryRows[0]
        XCTAssertTrue(row.showsCompletedBadge)
        XCTAssertFalse(row.showsPausedBadge)
        XCTAssertFalse(row.showsActiveBadge)
        XCTAssertNil(row.nextStopTitle)
        XCTAssertEqual(row.accessibilityValue, "1/1, Tour complete")
    }

    func testSelectedItineraryStopsAndEmptyStops() {
        let empty = HopItinerary(id: "t2", name: "Empty")
        let other = HopItinerary(
            id: "t1", name: "Other",
            stops: [stop("s1", "A", .pending)]
        )
        let state = HopItineraryUiState(
            itineraries: [other, empty], activeItineraryId: "t1"
        )
        let panel = HopPanelPresentation(
            state: state, selectedItineraryId: "t2"
        )
        XCTAssertEqual(panel.selectedItineraryId, "t2")
        XCTAssertTrue(panel.showsEmptyStops)
        XCTAssertFalse(panel.showsEmptyItineraries)
        // Unknown selection falls back to the active itinerary.
        let fallback = HopPanelPresentation(
            state: state, selectedItineraryId: "missing"
        )
        XCTAssertEqual(fallback.selectedItineraryId, "t1")
        XCTAssertEqual(fallback.stopRows.count, 1)
    }
}

// Session 1866: hop panel host wiring.
final class HopPanelHost1866Tests: XCTestCase {
    func testPerformDispatchesPanelVerbs() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let controller = HopItineraryController(
            store: HopItineraryFileStore(storageDirectory: dir))
        let tour = controller.createItinerary(name: "Tour")
        let model = HopPanelHostModel(
            state: controller.currentState())
        XCTAssertEqual(model.presentation.itineraryRows.count, 1)
        XCTAssertTrue(model.perform(
            .startItinerary(tour.id), on: controller))
        XCTAssertEqual(
            controller.currentState().activeItineraryId, tour.id)
        XCTAssertFalse(model.perform(
            .startItinerary("missing"), on: controller))
        XCTAssertFalse(model.perform(
            .selectStop("missing"), on: controller))
        XCTAssertFalse(model.perform(
            .toggleStopVisited(
                itineraryId: tour.id, stopId: "missing"),
            on: controller))
        XCTAssertTrue(model.perform(.exitItinerary, on: controller))
        XCTAssertNil(controller.currentState().activeItineraryId)
    }

    func testSelectStopWithoutSelectionIsNoOp() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let controller = HopItineraryController(
            store: HopItineraryFileStore(storageDirectory: dir))
        let model = HopPanelHostModel(state: HopItineraryUiState())
        XCTAssertNil(model.presentation.selectedItineraryId)
        XCTAssertFalse(model.perform(
            .selectStop("s1"), on: controller))
    }
}

/// s1867: per-locale HopPanelLabels over the s1862 catalog.
final class HopPanelLabels1867Tests: XCTestCase {
    func testLocalizedResolvesCataloguedFieldsOnly() {
        let labels = HopPanelLabels.localized(
            in: Locale(identifier: "fr"),
            resolve: { key in
                switch key.rawValue {
                case "hop_itinerary.hud_empty":
                    return "Aucune etape"
                case "hop_itinerary.hud_paused_badge":
                    return "En pause"
                default:
                    return key.rawValue
                }
            })
        XCTAssertEqual(labels.emptyStops, "Aucune etape")
        XCTAssertEqual(labels.pausedBadge, "En pause")
        // Bundle miss keeps the English default.
        XCTAssertEqual(labels.completedBadge, "Tour complete")
        // No Android hop-panel string: English defaults stay.
        XCTAssertEqual(labels.emptyItineraries, "No hop tours yet")
        XCTAssertEqual(labels.activeBadge, "Active")
        XCTAssertEqual(labels.pendingStatus, "Pending")
        XCTAssertEqual(labels.visitedStatus, "Visited")
        XCTAssertEqual(labels.deferredStatus, "Deferred")
        XCTAssertEqual(labels.statusLabel(.deferred), "Deferred")
    }

    func testCatalogKeysMatchTypedHudKeys() {
        XCTAssertEqual(HopPanelLabels.catalogKeys, [
            "hop_itinerary.hud_empty",
            "hop_itinerary.hud_paused_badge",
            "hop_itinerary.hud_completed",
        ])
        XCTAssertEqual(
            L10n.HopItinerary.hudEmpty.rawValue,
            HopPanelLabels.catalogKeys[0])
        XCTAssertEqual(
            L10n.HopItinerary.hudPausedBadge.rawValue,
            HopPanelLabels.catalogKeys[1])
        XCTAssertEqual(
            L10n.HopItinerary.hudCompleted.rawValue,
            HopPanelLabels.catalogKeys[2])
    }
}

// Session 1979: nil UUID is no identity in viewer
// deep links (Android a84184e1 shortcut arm; iOS has
// no launcher-shortcut host, deep links are the arm).
final class ViewerUriNilUuid1979Tests: XCTestCase {
    private let nilId = "00000000-0000-0000-0000-000000000000"

    func testNilUuidViewerUri1979() {
        for ns in ["agent", "group", "parcel",
                   "experience", "objectim"] {
            XCTAssertNil(
                SlurlParser.parseViewerUri(
                    "secondlife:///app/\(ns)/\(nilId)"),
                ns)
            XCTAssertNil(
                SlurlParser.parseViewerUri(
                    "secondlife:///app/\(ns)/\(nilId.uppercased())/about"),
                ns)
        }
        // Nil object owner rejects the whole link, as a
        // malformed owner already did.
        let real = "11111111-2222-3333-4444-555555555555"
        XCTAssertNil(SlurlParser.parseViewerUri(
            "secondlife:///app/objectim/\(real)?owner=\(nilId)"))
        // Partial-zero is a real identity and is kept.
        let partial = "00000000-0000-0000-0000-000000000001"
        XCTAssertEqual(
            SlurlParser.parseViewerUri(
                "secondlife:///app/agent/\(partial)/im"),
            .agent(
                id: UUID(uuidString: partial)!,
                action: .im))
    }
}
