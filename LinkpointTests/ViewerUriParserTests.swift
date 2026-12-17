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
