import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ViewerUriRouterTests: XCTestCase {
    private let sampleAgentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let sampleGroupId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let sampleParcelId = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
    private let sampleObjectId = UUID(uuidString: "fedcba98-7654-3210-fedc-ba9876543210")!
    private let sampleOwnerId = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!

    // MARK: - SlurlParser.parseViewerUri

    func testParseViewerUriAllSupportedNamespaces() {
        let teleport = SlurlParser.parseViewerUri("secondlife:///app/teleport/Ahern/128/64/30")
        XCTAssertEqual(
            teleport,
            .teleport(SlurlDestination(region: "Ahern", x: 128, y: 64, z: 30, gridHost: nil))
        )

        let worldmap = SlurlParser.parseViewerUri("sl:///app/worldmap/Sandbox%20Cordova/42/88/25")
        XCTAssertEqual(
            worldmap,
            .worldmap(SlurlDestination(region: "Sandbox Cordova", x: 42, y: 88, z: 25, gridHost: nil))
        )

        let agentAbout = SlurlParser.parseViewerUri("secondlife:///app/agent/\(sampleAgentId.uuidString)/about")
        XCTAssertEqual(agentAbout, .agent(id: sampleAgentId, action: .about))

        let agentDefault = SlurlParser.parseViewerUri("sl:///app/agent/\(sampleAgentId.uuidString)")
        XCTAssertEqual(agentDefault, .agent(id: sampleAgentId, action: .about))

        let agentIm = SlurlParser.parseViewerUri("SECONDLIFE:///APP/AGENT/\(sampleAgentId.uuidString)/IM")
        XCTAssertEqual(agentIm, .agent(id: sampleAgentId, action: .im))

        let groupInspect = SlurlParser.parseViewerUri("secondlife:///app/group/\(sampleGroupId.uuidString)/inspect")
        XCTAssertEqual(groupInspect, .group(id: sampleGroupId, action: .inspect))

        let groupDefault = SlurlParser.parseViewerUri("sl:///app/group/\(sampleGroupId.uuidString)")
        XCTAssertEqual(groupDefault, .group(id: sampleGroupId, action: .about))

        let parcelAbout = SlurlParser.parseViewerUri("secondlife:///app/parcel/\(sampleParcelId.uuidString)/about")
        XCTAssertEqual(parcelAbout, .parcel(id: sampleParcelId, action: .about))

        let chatPositive = SlurlParser.parseViewerUri("secondlife:///app/chat/42/Hello%20World")
        XCTAssertEqual(chatPositive, .chat(channel: 42, message: "Hello World"))

        let chatNegative = SlurlParser.parseViewerUri("sl:///app/chat/-99/ping%20menu")
        XCTAssertEqual(chatNegative, .chat(channel: -99, message: "ping menu"))

        let objectIm = SlurlParser.parseViewerUri(
            "secondlife:///app/objectim/\(sampleObjectId.uuidString)?name=Greeter%20Box&owner=\(sampleOwnerId.uuidString)&groupowned=true&slurl=Ahern/100/120/25"
        )
        XCTAssertEqual(
            objectIm,
            .objectIm(
                id: sampleObjectId,
                name: "Greeter Box",
                ownerId: sampleOwnerId,
                groupOwned: true,
                slurl: "Ahern/100/120/25"
            )
        )
    }

    func testParseViewerUriRejectsMalformedUuidsAndInvalidPaths() {
        XCTAssertNil(SlurlParser.parseViewerUri(""))
        XCTAssertNil(SlurlParser.parseViewerUri("https://example.com/app/agent/\(sampleAgentId.uuidString)/about"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife://Ahern/128/128/30"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/unknown/\(sampleAgentId.uuidString)"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/agent/not-a-uuid/about"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/agent/\(sampleAgentId.uuidString)/bogusaction"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/agent/\(sampleAgentId.uuidString)/about/extra"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/group/12345/about"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/group/\(sampleGroupId.uuidString)/invalid"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/parcel/bad-uuid/about"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/chat/notanint/hello"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/chat/0/"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/chat/0/bad%2Gencoding"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/objectim/not-a-uuid?name=Box"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/objectim/\(sampleObjectId.uuidString)?owner=bad-uuid"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/objectim/\(sampleObjectId.uuidString)?name=Bad%ZZ"))

        // Backward compatibility: SlurlParser.parseUrl must still reject non-teleport Viewer URIs.
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/agent/\(sampleAgentId.uuidString)/about"))
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/group/\(sampleGroupId.uuidString)/about"))
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/parcel/\(sampleParcelId.uuidString)/about"))
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/chat/0/hello"))
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/objectim/\(sampleObjectId.uuidString)"))
    }

    // MARK: - InlineChatLinkParser classification, trailing punctuation, and VoiceOver labels

    func testInlineChatLinkParserClassifiesViewerUrisAndTrimsTrailingPunctuation() {
        let text = "Profile (secondlife:///app/agent/\(sampleAgentId.uuidString)/about), "
            + "Group: secondlife:///app/group/\(sampleGroupId.uuidString)/inspect! "
            + "Parcel: sl:///app/parcel/\(sampleParcelId.uuidString)/about. "
            + "Cmd: secondlife:///app/chat/12/open%20menu; "
            + "Obj: secondlife:///app/objectim/\(sampleObjectId.uuidString)?name=Vendor%20HUD."

        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 5)
        XCTAssertEqual(spans[0].viewerUri, .agent(id: sampleAgentId, action: .about))
        XCTAssertEqual(spans[1].viewerUri, .group(id: sampleGroupId, action: .inspect))
        XCTAssertEqual(spans[2].viewerUri, .parcel(id: sampleParcelId, action: .about))
        XCTAssertEqual(spans[3].viewerUri, .chat(channel: 12, message: "open menu"))
        XCTAssertEqual(
            spans[4].viewerUri,
            .objectIm(id: sampleObjectId, name: "Vendor HUD", ownerId: nil, groupOwned: false, slurl: nil)
        )

        for span in spans {
            let route = InlineChatLinkParser.tapRoute(for: span)
            XCTAssertEqual(route, .viewerUri(span.viewerUri!))
        }

        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[0], resolvedLabel: "Alice Resident"),
            "Resident profile link for Alice Resident"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[1], resolvedLabel: "Builders Guild"),
            "Group profile link for Builders Guild"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[2]),
            "Parcel link for \(sampleParcelId.uuidString)"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[3]),
            "Chat command link on channel 12: open menu"
        )
        XCTAssertEqual(
            InlineChatLinkParser.accessibilityLabel(for: spans[4]),
            "Object link for Vendor HUD"
        )
    }

    // MARK: - NotecardParser link extraction

    func testNotecardParserExtractsSlurlsWebLinksAndViewerUrisDistinctly() {
        let body = """
        Welcome!
        Visit secondlife://Ahern/128/128/30 and secondlife://Ahern/128/128/30.
        Contact secondlife:///app/agent/\(sampleAgentId.uuidString)/about
        Join secondlife:///app/group/\(sampleGroupId.uuidString)/about
        Docs: https://community.secondlife.com/
        """

        let links = NotecardParser.extractLinks(body)
        XCTAssertEqual(links.count, 4)
        XCTAssertEqual(links[0].kind, .slurl)
        XCTAssertEqual(links[1].viewerUri, .agent(id: sampleAgentId, action: .about))
        XCTAssertEqual(links[2].viewerUri, .group(id: sampleGroupId, action: .about))
        XCTAssertEqual(links[3].kind, .web)

        let viewerUris = NotecardParser.extractViewerUris(body)
        XCTAssertEqual(viewerUris.count, 2)
        XCTAssertEqual(viewerUris[0], .agent(id: sampleAgentId, action: .about))
        XCTAssertEqual(viewerUris[1], .group(id: sampleGroupId, action: .about))
    }

    // MARK: - ViewerUriRouter route resolution & guarded dispatch

    @MainActor
    func testViewerUriRouterResolvesEveryNamespace() {
        let agentAboutRoute = ViewerUriRouter.resolveRoute(
            for: .agent(id: sampleAgentId, action: .about),
            residentNameResolver: { $0 == sampleAgentId ? "Alice Resident" : nil }
        )
        XCTAssertEqual(agentAboutRoute, .residentProfile(id: sampleAgentId, name: "Alice Resident"))

        let agentImRoute = ViewerUriRouter.resolveRoute(
            for: .agent(id: sampleAgentId, action: .im),
            residentNameResolver: { $0 == sampleAgentId ? "Alice Resident" : nil }
        )
        XCTAssertEqual(agentImRoute, .instantMessage(partnerId: sampleAgentId, partnerName: "Alice Resident"))

        let groupRoute = ViewerUriRouter.resolveRoute(
            for: .group(id: sampleGroupId, action: .about),
            groupNameResolver: { $0 == sampleGroupId ? "Builders Guild" : nil }
        )
        XCTAssertEqual(
            groupRoute,
            .groupProfile(group: GridSearchGroupResult(id: sampleGroupId, name: "Builders Guild"))
        )

        let teleportDest = SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertEqual(
            ViewerUriRouter.resolveRoute(for: .teleport(teleportDest)),
            .externalSlurl("secondlife:///app/teleport/Ahern/128/128/30")
        )
        XCTAssertEqual(
            ViewerUriRouter.resolveRoute(for: .worldmap(teleportDest)),
            .externalSlurl("secondlife:///app/worldmap/Ahern/128/128/30")
        )

        let chatRoute = ViewerUriRouter.resolveRoute(for: .chat(channel: 5, message: "dance"))
        XCTAssertEqual(
            chatRoute,
            .chatConfirmation(PendingViewerChatCommand(channel: 5, message: "dance"))
        )
    }

    @MainActor
    func testViewerUriRouterDispatchesAgentGroupChatParcelObjectImAndWebSafely() {
        let router = ViewerUriRouter()
        let socialChatStore = SocialChatStore()
        let teleportStore = TeleportStore()
        let suiteName = "ViewerUriRouterTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let lifecycleStore = SessionLifecycleStore(defaults: defaults)

        var sentChat: [(String, Int)] = []
        socialChatStore.onSendChatLine = { line, _, channel, completion in
            sentChat.append((line, channel))
            completion(.sent)
        }

        // 1. Agent profile
        _ = router.open(
            .agent(id: sampleAgentId, action: .about),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        XCTAssertEqual(socialChatStore.profileTarget?.id, sampleAgentId)

        // 2. Agent IM
        _ = router.open(
            .agent(id: sampleAgentId, action: .im),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        XCTAssertEqual(socialChatStore.imTarget?.partnerId, sampleAgentId)

        // 3. Chat command MUST NOT auto-send before confirmation
        _ = router.open(
            .chat(channel: 7, message: "hello"),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        XCTAssertTrue(sentChat.isEmpty)
        XCTAssertEqual(router.pendingChatCommand, PendingViewerChatCommand(channel: 7, message: "hello"))

        router.confirmPendingChatCommand(using: socialChatStore)
        XCTAssertNil(router.pendingChatCommand)
        XCTAssertEqual(sentChat.count, 1)
        XCTAssertEqual(sentChat.first?.0, "hello")
        XCTAssertEqual(sentChat.first?.1, 7)

        // 4. Parcel detail sheet fallback when disconnected
        _ = router.open(
            .parcel(id: sampleParcelId, action: .about),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        if case .parcel(let details) = router.presentedDetail {
            XCTAssertEqual(details.parcelId, sampleParcelId)
            XCTAssertNotNil(details.fallbackMessage)
        } else {
            XCTFail("Expected parcel detail presentation")
        }

        // 5. Object IM detail sheet
        _ = router.open(
            .objectIm(
                id: sampleObjectId,
                name: "Greeter",
                ownerId: sampleOwnerId,
                groupOwned: false,
                slurl: "Ahern/10/20/30"
            ),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        if case .objectIm(let details) = router.presentedDetail {
            XCTAssertEqual(details.objectId, sampleObjectId)
            XCTAssertEqual(details.name, "Greeter")
            XCTAssertEqual(details.ownerId, sampleOwnerId)
            XCTAssertEqual(details.destination, SlurlDestination(region: "Ahern", x: 10, y: 20, z: 30))
        } else {
            XCTFail("Expected objectIm detail presentation")
        }

        // 6. Group profile hydration via TeleportStore
        _ = router.open(
            .group(id: sampleGroupId, action: .about),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        XCTAssertEqual(router.presentedGroupProfile?.id, sampleGroupId)

        // 7. Teleport URI routes through SessionLifecycleStore.handleExternalSlurl
        _ = router.open(
            .teleport(SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30)),
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
        XCTAssertEqual(lifecycleStore.pendingLoginDestination?.region, "Ahern")
    }

    @MainActor
    func testChatInlineLinkWiringSenderResolutionAndRouting() {
        let router = ViewerUriRouter()
        let socialChatStore = SocialChatStore()
        let teleportStore = TeleportStore()
        let suiteName = "ViewerUriRouterTests.Wiring.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let lifecycleStore = SessionLifecycleStore(defaults: defaults)

        let imWiring = ChatInlineLinkWiring(
            viewerUriRouter: router,
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: false,
            fallbackSenderName: "Partner Resident"
        )
        XCTAssertEqual(
            imWiring.resolvedSenderName(fromName: "Ada Resident", outgoing: false),
            "Ada Resident"
        )
        XCTAssertEqual(
            imWiring.resolvedSenderName(fromName: "", outgoing: false),
            "Partner Resident"
        )

        let hiddenImWiring = ChatInlineLinkWiring(
            viewerUriRouter: router,
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: true,
            fallbackSenderName: "Partner Resident"
        )
        XCTAssertNil(
            hiddenImWiring.resolvedSenderName(fromName: "Ada Resident", outgoing: false)
        )
        XCTAssertEqual(
            hiddenImWiring.resolvedSenderName(fromName: "Me Resident", outgoing: true),
            "Me Resident"
        )
        XCTAssertEqual(
            hiddenImWiring.resolvedSenderName(fromName: "Vendor Box", outgoing: false, isObject: true),
            "Vendor Box"
        )

        let groupWiring = ChatInlineLinkWiring(
            viewerUriRouter: router,
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: false
        )
        XCTAssertNil(
            groupWiring.resolvedSenderName(fromName: "", outgoing: false)
        )

        let spans = InlineChatLinkParser.parse("Check https://example.com")
        XCTAssertEqual(spans.count, 1)
        imWiring.openLink(
            spans[0],
            fromName: "",
            outgoing: false,
            body: "Check https://example.com"
        )
        XCTAssertEqual(socialChatStore.notifications.first?.senderName, "Partner Resident")
    }

    @MainActor
    func testMentionCompletionCandidatesProviderRespectsHideResidentNames() {
        let socialChatStore = SocialChatStore()
        let suiteName = "ViewerUriRouterTests.Mentions.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let lifecycleStore = SessionLifecycleStore(defaults: defaults)

        let provider = MentionCompletion.candidatesProvider(
            socialChatStore: socialChatStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: false
        )
        XCTAssertEqual(provider("no mention here"), [])

        let hiddenProvider = MentionCompletion.candidatesProvider(
            socialChatStore: socialChatStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: true
        )
        XCTAssertEqual(hiddenProvider("hi @"), [])
    }
}
