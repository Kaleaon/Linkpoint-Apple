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
    // MARK: - ViewerUriParser

    func testParsesAllSupportedAgentGroupAndChatViewerUris() {
        let agentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let groupId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!

        let agentCases: [(String, ViewerUriAgentAction)] = [
            ("secondlife:///app/agent/\(agentId.uuidString)/about", .about),
            ("secondlife:///app/agent/\(agentId.uuidString)/inspect", .inspect),
            ("secondlife:///app/agent/\(agentId.uuidString)/mention", .mention),
            ("secondlife:///app/agent/\(agentId.uuidString)/completename", .completename),
            ("secondlife:///app/agent/\(agentId.uuidString)/displayname", .displayname),
            ("sl:///app/agent/\(agentId.uuidString)/username", .username),
            ("SECONDLIFE:///APP/AGENT/\(agentId.uuidString.lowercased())/COMPLETENAME?foo=1", .completename),
        ]
        for (raw, expectedAction) in agentCases {
            XCTAssertEqual(
                ViewerUriParser.parse(raw),
                .agent(id: agentId, action: expectedAction),
                "Expected valid agent URI for \(raw)"
            )
            // SlurlParser.parseUrl must stay strictly location-only.
            XCTAssertNil(SlurlParser.parseUrl(raw))
        }

        XCTAssertEqual(
            ViewerUriParser.parse("secondlife:///app/group/\(groupId.uuidString)/about"),
            .group(id: groupId, action: .about)
        )
        XCTAssertEqual(
            ViewerUriParser.parse("sl:///app/group/\(groupId.uuidString)/inspect"),
            .group(id: groupId, action: .inspect)
        )
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/group/\(groupId.uuidString)/about"))

        XCTAssertEqual(
            ViewerUriParser.parse("secondlife:///app/chat/0/Hello%20World%21"),
            .chat(channel: 0, message: "Hello World!")
        )
        XCTAssertEqual(
            ViewerUriParser.parse("sl:///app/chat/42/activate%20hud"),
            .chat(channel: 42, message: "activate hud")
        )
        XCTAssertEqual(
            ViewerUriParser.parse("secondlife:///app/chat/-99/ping%2Fpong"),
            .chat(channel: -99, message: "ping/pong")
        )
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/chat/0/Hello%20World"))
    }

    func testRejectsMalformedUuidsEmptyChatPayloadsAndUnsupportedNamespaces() {
        let validId = "11111111-2222-3333-4444-555555555555"

        // Malformed UUIDs and actions
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/agent/not-a-uuid/about"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/agent/12345/completename"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/agent/\(validId)/unknownaction"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/agent/\(validId)/about/extra"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/group/not-a-uuid/about"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/group/\(validId)/join"))

        // Empty, whitespace-only, or malformed chat payloads/channels
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/chat/0/"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/chat/0/%20%20"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/chat/abc/hello"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/chat/0/bad%2Gescape"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/chat/0"))

        // Location SLURLs and out-of-scope namespaces stay nil
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/teleport/Ahern/128/128/30"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/worldmap/Ahern/128/128/30"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/parcel/\(validId)/about"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/classified/\(validId)/about"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/inventory/\(validId)/select"))
        XCTAssertNil(ViewerUriParser.parse("secondlife:///app/objectim/\(validId)/?name=Box"))
        XCTAssertNil(ViewerUriParser.parse("https://example.com/app/agent/\(validId)/about"))
    }

    // MARK: - InlineChatLinkParser integration

    func testInlineChatLinkParserDetectsViewerUrisAlongsideSlurlsAndWebLinks() {
        let agentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let groupId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let text = "Welcome (secondlife:///app/agent/\(agentId.uuidString)/completename)! "
            + "Join secondlife:///app/group/\(groupId.uuidString)/about, "
            + "run sl:///app/chat/7/Click%20Me., "
            + "visit secondlife://Ahern/128/128/30 and https://example.org/help."

        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 5)

        XCTAssertEqual(spans[0].kind, .viewerUri)
        XCTAssertEqual(spans[0].viewerUri, .agent(id: agentId, action: .completename))
        XCTAssertEqual(InlineChatLinkParser.tapRoute(for: spans[0]), .agentProfile(id: agentId))

        XCTAssertEqual(spans[1].kind, .viewerUri)
        XCTAssertEqual(spans[1].viewerUri, .group(id: groupId, action: .about))
        XCTAssertEqual(InlineChatLinkParser.tapRoute(for: spans[1]), .groupInfo(id: groupId))

        XCTAssertEqual(spans[2].kind, .viewerUri)
        XCTAssertEqual(spans[2].viewerUri, .chat(channel: 7, message: "Click Me"))
        XCTAssertEqual(
            InlineChatLinkParser.tapRoute(for: spans[2]),
            .scriptChat(channel: 7, message: "Click Me")
        )

        XCTAssertEqual(spans[3].kind, .slurl)
        XCTAssertEqual(spans[3].slurl?.region, "Ahern")
        XCTAssertEqual(spans[4].kind, .web)
        XCTAssertEqual(spans[4].url, "https://example.org/help")

        // Verify exact UTF-16 ranges after trailing punctuation trimming.
        for span in spans {
            let slice = (text as NSString).substring(with: NSRange(
                location: span.utf16Start,
                length: span.utf16EndExclusive - span.utf16Start
            ))
            XCTAssertEqual(slice, span.rawText)
        }

        // Verify accessibility labels for all Viewer URI types.
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[0], resolvedLabel: "Alice Resident"),
            "Resident profile link for Alice Resident"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[1], resolvedLabel: "Firestorm Support"),
            "Group link for Firestorm Support"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[2]),
            "Script chat command on channel 7: Click Me"
        )

        // Verify inline AttributedString substitution and internal link URL mapping.
        let attributed = InlineChatLinkParser.attributedText(for: text, spans: spans) { span in
            switch span.viewerUri {
            case .agent: return "Alice Resident"
            case .group: return "Firestorm Support"
            case .chat(_, let msg): return msg
            case nil: return span.rawText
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
    }

    // MARK: - SocialChatStore caching, deduplication, logout, and confirmation gating

    @MainActor
    func testSocialChatStoreCachesNamesDeduplicatesLookupsAndClearsOnLogout() async {
        let friendId = UUID()
        let nearbyId = UUID()
        let unknownId = UUID()
        let groupId = UUID()
        let gateway = ViewerUriMockProfileGateway()

        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: UUID().uuidString,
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

        XCTAssertEqual(store.displayLabel(for: friendSpan), "Alice Friend")
        XCTAssertEqual(store.displayLabel(for: nearbySpan), "@Bob Nearby")
        XCTAssertEqual(store.displayLabel(for: groupSpan), "Builders Brewery")

        // Calling prepareViewerUriLookups repeatedly for the same unknown UUID emits at most one fetch.
        store.prepareViewerUriLookups(for: [friendSpan, nearbySpan, unknownSpan, unknownSpan])
        store.prepareViewerUriLookups(for: [unknownSpan])
        XCTAssertEqual(store.displayLabel(for: unknownSpan), "Loading resident…")
        await Task.yield()
        XCTAssertEqual(gateway.fetchedIds, [unknownId])

        // Logout clears cached names and lookup state.
        store.resetForLogout()
        XCTAssertTrue(store.cachedViewerUriAgentNames.isEmpty)
        XCTAssertTrue(store.inFlightViewerUriAgentLookups.isEmpty)
        XCTAssertNil(store.resolveViewerUriAgentName(for: friendId))
        XCTAssertNil(store.resolveViewerUriGroupName(for: groupId))
    }

    @MainActor
    func testScriptChatViewerUriRequiresExplicitConfirmationBeforeSending() {
        let store = SocialChatStore()
        var sentPayloads: [(line: String, channel: Int)] = []
        store.onSendChatLine = { line, _, channel, completion in
            sentPayloads.append((line: line, channel: channel))
            completion(.sent)
        }

        let span = InlineChatLinkParser.parse("secondlife:///app/chat/42/activate%20hud")[0]
        let sourceId = UUID()

        // Tapping stages confirmation without sending immediately.
        let handled = store.handleInlineChatLink(
            span,
            senderName: "Tip Jar",
            body: span.rawText,
            scriptChatSourceId: sourceId
        ) { _ in }
        XCTAssertTrue(handled)
        XCTAssertTrue(sentPayloads.isEmpty)
        XCTAssertEqual(store.pendingScriptChatConfirmation?.channel, 42)
        XCTAssertEqual(store.pendingScriptChatConfirmation?.message, "activate hud")
        XCTAssertEqual(store.pendingScriptChatConfirmation?.sourceId, sourceId)
        XCTAssertTrue(store.pendingScriptChatConfirmation?.confirmationMessage.contains("42") == true)
        XCTAssertTrue(store.pendingScriptChatConfirmation?.confirmationMessage.contains("activate hud") == true)

        // Canceling clears pending state without sending.
        store.cancelPendingScriptChat()
        XCTAssertNil(store.pendingScriptChatConfirmation)
        XCTAssertTrue(sentPayloads.isEmpty)

        // Re-staging and confirming sends through sendChatLine.
        _ = store.handleInlineChatLink(span, senderName: nil, body: span.rawText) { _ in }
        var outcome: ChatComposerOutcome?
        store.confirmPendingScriptChat { outcome = $0 }
        XCTAssertNil(store.pendingScriptChatConfirmation)
        XCTAssertEqual(outcome, .sent)
        XCTAssertEqual(sentPayloads.count, 1)
        XCTAssertEqual(sentPayloads[0].channel, 42)
        XCTAssertEqual(sentPayloads[0].line, "activate hud")
    }
}
