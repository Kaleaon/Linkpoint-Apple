import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for the Layer A SwiftUI social suite models and policies
/// (`SocialModels.swift` + `NotificationCenterPolicy.swift` integration):
/// - Local chat composer trigger parsing (`/lua`, `/me`, `/shout`, `/whisper`, `/<ch>`, CmdLine gate)
/// - System-line mention suppression (`kind == .system` -> `isMention == false`)
/// - 1-to-1 IM thread grouping, sorting, and name resolution
/// - Friends online-first sorting, nearby distance sorting, mention candidate deduplication
/// - ResidentProfileBuilder honest `.pendingBaseVerb` state
/// - Per-account `NotificationCenterStore` persistence & login/logout session-bound expiry
/// - Group snooze unread suppression + DND banner gating (caution modals always visible)
/// - Typing peers state transitions & indicator label
final class SocialSuiteTests: XCTestCase {
    // MARK: - LocalChatInputParser

    func testEmptyAndWhitespaceInput() {
        XCTAssertEqual(LocalChatInputParser.parse(line: ""), .empty)
        XCTAssertEqual(LocalChatInputParser.parse(line: "   \n\t  "), .empty)
    }

    func testLuaPrefixTakesPrecedenceAndNeverRoutesToChat() {
        let parsed = LocalChatInputParser.parse(
            line: "  /lua print('hello')  ",
            selectedMode: .shout,
            selectedChannel: 5,
            luaPrefix: "/lua"
        )
        XCTAssertEqual(parsed, .macro(line: "/lua print('hello')"))
    }

    func testMeEmotePreservesModeAndChannelAndDisablesCmdLine() {
        let parsed = LocalChatInputParser.parse(
            line: "/me waves hello",
            selectedMode: .whisper,
            selectedChannel: 0
        )
        XCTAssertEqual(
            parsed,
            .chat(text: "/me waves hello", mode: .whisper, channel: 0, allowCmdLine: false)
        )
    }

    func testShoutAndWhisperTriggersOverrideSelectedMode() {
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/shout Attention!", selectedMode: .say, selectedChannel: 0),
            .chat(text: "Attention!", mode: .shout, channel: 0, allowCmdLine: false)
        )
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/whisper psst", selectedMode: .shout, selectedChannel: 2),
            .chat(text: "psst", mode: .whisper, channel: 2, allowCmdLine: false)
        )
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/shout   ", selectedMode: .say, selectedChannel: 0),
            .empty
        )
    }

    func testNumericChannelTriggerSupportsPositiveNegativeAndZero() {
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/1 open door", selectedMode: .say, selectedChannel: 0),
            .chat(text: "open door", mode: .say, channel: 1, allowCmdLine: false)
        )
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/-42 ping", selectedMode: .whisper, selectedChannel: 0),
            .chat(text: "ping", mode: .whisper, channel: -42, allowCmdLine: false)
        )
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "/0 back to public", selectedMode: .say, selectedChannel: 9),
            .chat(text: "back to public", mode: .say, channel: 0, allowCmdLine: true)
        )
    }

    func testOrdinaryChatEnablesCmdLineOnlyOnChannelZero() {
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "tp Sandbox 128 128 25", selectedMode: .say, selectedChannel: 0),
            .chat(text: "tp Sandbox 128 128 25", mode: .say, channel: 0, allowCmdLine: true)
        )
        XCTAssertEqual(
            LocalChatInputParser.parse(line: "tp Sandbox 128 128 25", selectedMode: .say, selectedChannel: 7),
            .chat(text: "tp Sandbox 128 128 25", mode: .say, channel: 7, allowCmdLine: false)
        )
    }

    func testApplyEmotePrefixDoesNotDuplicate() {
        XCTAssertEqual(LocalChatInputParser.applyEmotePrefix(to: ""), "/me ")
        XCTAssertEqual(LocalChatInputParser.applyEmotePrefix(to: "waves"), "/me waves")
        XCTAssertEqual(LocalChatInputParser.applyEmotePrefix(to: "/me waves"), "/me waves")
        XCTAssertEqual(LocalChatInputParser.applyEmotePrefix(to: "/ME dances"), "/ME dances")
    }

    // MARK: - LocalChatEntry

    func testSystemLineNeverHighlightsAsMention() {
        let entry = LocalChatEntry(
            id: 1,
            fromId: nil,
            fromName: "Second Life",
            text: "Alice Resident is online",
            kind: .system,
            outgoing: false,
            timestampMs: 1_000,
            history: false,
            isMention: true
        )
        XCTAssertFalse(entry.isMention, "System lines must never highlight as mentions (F139.9)")
    }

    func testNonSystemLinePreservesMentionAndFormatsEmote() {
        let local = LocalChatEntry(
            id: 2,
            fromId: UUID(),
            fromName: "Bob Resident",
            text: "/me waves at @Alice",
            kind: .local,
            outgoing: false,
            timestampMs: 2_000,
            history: false,
            isMention: true
        )
        XCTAssertTrue(local.isMention)
        XCTAssertTrue(local.isEmote)
        XCTAssertEqual(local.displayText, "Bob Resident waves at @Alice")
    }

    // MARK: - ImThreadBuilder

    func testImThreadBuilderGroupsSortsNewestFirstAndResolvesNames() {
        let alice = UUID()
        let bob = UUID()
        let msgs: [ImMessageDescriptor] = [
            ImMessageDescriptor(
                id: 1, partnerId: alice, fromName: "Alice", text: "Hi there",
                outgoing: false, timestampMs: 1_000, isMention: false
            ),
            ImMessageDescriptor(
                id: 2, partnerId: bob, fromName: "Me", text: "Ping",
                outgoing: true, timestampMs: 2_500, isMention: false
            ),
            ImMessageDescriptor(
                id: 3, partnerId: alice, fromName: "Alice", text: "@Me check this",
                outgoing: false, timestampMs: 2_000, isMention: true
            ),
        ]

        let threads = ImThreadBuilder.buildThreads(
            messages: msgs,
            knownNames: [bob: "Bob Resident"],
            detachedPartners: [alice]
        )

        XCTAssertEqual(threads.count, 2)
        // Bob is newest (2500ms)
        XCTAssertEqual(threads[0].id, bob)
        XCTAssertEqual(threads[0].partnerName, "Bob Resident")
        XCTAssertEqual(threads[0].lastMessageText, "Ping")
        XCTAssertEqual(threads[0].messageCount, 1)
        XCTAssertFalse(threads[0].hasUnreadMention)
        XCTAssertFalse(threads[0].isDetached)

        // Alice is second (2000ms), detached, has mention
        XCTAssertEqual(threads[1].id, alice)
        XCTAssertEqual(threads[1].partnerName, "Alice")
        XCTAssertEqual(threads[1].lastMessageText, "@Me check this")
        XCTAssertEqual(threads[1].messageCount, 2)
        XCTAssertTrue(threads[1].hasUnreadMention)
        XCTAssertTrue(threads[1].isDetached)
    }

    // MARK: - PeopleListHelper

    func testSortedFriendsPutsOnlineFirstThenAlphabetical() {
        let f1 = FriendEntry(id: UUID(), name: "Zara", isOnline: true)
        let f2 = FriendEntry(id: UUID(), name: "Aaron", isOnline: false)
        let f3 = FriendEntry(id: UUID(), name: "Bella", isOnline: true)
        let f4 = FriendEntry(id: UUID(), name: "Charlie", isOnline: false)

        let sorted = PeopleListHelper.sortedFriends([f1, f2, f3, f4])
        XCTAssertEqual(sorted.map(\.name), ["Bella", "Zara", "Aaron", "Charlie"])
    }

    func testSortedNearbyPutsClosestFirstAndNilDistanceLast() {
        let n1 = NearbyResidentEntry(id: UUID(), name: "Far", distanceMeters: 42.3)
        let n2 = NearbyResidentEntry(id: UUID(), name: "Unknown", distanceMeters: nil)
        let n3 = NearbyResidentEntry(id: UUID(), name: "Near", distanceMeters: 3.6)

        let sorted = PeopleListHelper.sortedNearby([n1, n2, n3])
        XCTAssertEqual(sorted.map(\.name), ["Near", "Far", "Unknown"])
        XCTAssertEqual(sorted[0].distanceLabel, "4 m")
        XCTAssertEqual(sorted[2].distanceLabel, "—")
    }

    func testMentionCandidatesDeduplicatesAndExcludesSelf() {
        let friends = [
            FriendEntry(id: UUID(), name: "Alice Resident", isOnline: true),
            FriendEntry(id: UUID(), name: "Me Resident", isOnline: true),
        ]
        let nearby = [
            NearbyResidentEntry(id: UUID(), name: "Bob Resident", distanceMeters: 5),
            NearbyResidentEntry(id: UUID(), name: "Alice Resident", distanceMeters: 10),
        ]
        let candidates = PeopleListHelper.mentionCandidates(
            friends: friends,
            nearby: nearby,
            extraNames: ["Cara Resident", "  ", "me resident"],
            excluding: "Me Resident"
        )
        XCTAssertEqual(candidates, ["Alice Resident", "Bob Resident", "Cara Resident"])
    }

    // MARK: - ResidentProfileBuilder

    func testResidentProfileBuilderMergesFriendAndNearbyWithHonestPendingState() {
        let id = UUID()
        let profile = ResidentProfileBuilder.build(
            id: id,
            fallbackName: "Fallback",
            friends: [FriendEntry(id: id, name: "Alice Resident", isOnline: true)],
            nearby: [NearbyResidentEntry(id: id, name: "Alice Resident", distanceMeters: 12.4)]
        )
        XCTAssertEqual(profile.id, id)
        XCTAssertEqual(profile.displayName, "Alice Resident")
        XCTAssertTrue(profile.isFriend)
        XCTAssertEqual(profile.isOnline, true)
        XCTAssertEqual(profile.distanceMeters, 12.4)
        XCTAssertNil(profile.bio)
        XCTAssertEqual(profile.loadState, .pendingBaseVerb)
    }

    // MARK: - NotificationCenterStore (per-account persistence & expiry)

    func testNotificationCenterStoreIsolatesPerAccountAndExpiresOnLoginAndLogout() {
        let suiteName = "LinkpointTests.SocialSuite.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let agentA = "agent-a-\(UUID().uuidString)"
        let agentB = "agent-b-\(UUID().uuidString)"

        let lure = NotificationCenterPolicy.offerRecord(
            offerId: "offer-1",
            nowMs: 1_000,
            kind: .lure,
            fromName: "Alice",
            text: "Come see this build",
            senderId: UUID().uuidString
        )
        let webLink = NotificationCenterPolicy.webLinkRecord(
            nextId: 1,
            nowMs: 2_000,
            objectName: "Info Kiosk",
            objectId: UUID().uuidString,
            message: "Read docs",
            url: "https://secondlife.com"
        )

        // Save active items for Agent A with DND enabled.
        NotificationCenterStore.save(
            PersistedNotifications(items: [lure, webLink], doNotDisturb: true),
            agentId: agentA,
            defaults: defaults
        )

        // Agent B must see an empty store (per-account isolation).
        let restoredB = NotificationCenterStore.restoreForLogin(agentId: agentB, defaults: defaults)
        XCTAssertTrue(restoredB.items.isEmpty)
        XCTAssertFalse(restoredB.doNotDisturb)

        // Restoring Agent A expires session-bound lure, preserves web link & DND.
        let restoredA = NotificationCenterStore.restoreForLogin(agentId: agentA, defaults: defaults)
        XCTAssertTrue(restoredA.doNotDisturb)
        XCTAssertEqual(restoredA.items.count, 2)
        XCTAssertEqual(restoredA.items[0].status, .expired)
        XCTAssertEqual(restoredA.items[0].resolutionSummary, "Expired (previous session)")
        XCTAssertEqual(restoredA.items[1].status, .unread)

        // Add a fresh session-bound script permission and log out.
        let perm = NotificationCenterPolicy.scriptPermissionRecord(
            nextId: 2,
            nowMs: 3_000,
            taskId: "task-1",
            itemId: "item-1",
            objectName: "Tip Jar",
            objectOwner: "Bob",
            questions: NotificationCenterPolicy.permDebit,
            receivedAt: 3_000
        )
        let loggedOut = NotificationCenterStore.expireAndPersistOnLogout(
            PersistedNotifications(items: [perm, webLink], doNotDisturb: false),
            agentId: agentA,
            defaults: defaults
        )
        XCTAssertEqual(loggedOut.items[0].status, .expired)
        XCTAssertEqual(loggedOut.items[0].resolutionSummary, "Expired (logged out)")
        XCTAssertEqual(loggedOut.items[1].status, .unread)
    }

    // MARK: - GroupSnoozeNotificationFilter

    func testGroupSnoozeAndDndFilterKeepCautionModalVisible() {
        // Snoozed group unread badge is suppressed to 0 (O-139-1).
        XCTAssertEqual(GroupSnoozeNotificationFilter.visibleUnreadCount(rawUnread: 5, isSnoozed: true), 0)
        XCTAssertEqual(GroupSnoozeNotificationFilter.visibleUnreadCount(rawUnread: 5, isSnoozed: false), 5)
        XCTAssertEqual(GroupSnoozeNotificationFilter.visibleUnreadCount(rawUnread: 0, isSnoozed: false), 0)

        // Group banner suppressed when snoozed OR DND is on.
        XCTAssertTrue(GroupSnoozeNotificationFilter.shouldShowGroupBanner(isSnoozed: false, doNotDisturb: false))
        XCTAssertFalse(GroupSnoozeNotificationFilter.shouldShowGroupBanner(isSnoozed: true, doNotDisturb: false))
        XCTAssertFalse(GroupSnoozeNotificationFilter.shouldShowGroupBanner(isSnoozed: false, doNotDisturb: true))

        // DND suppresses offer banners & script dialogs, never caution modals.
        XCTAssertFalse(GroupSnoozeNotificationFilter.shouldShowOfferBanner(doNotDisturb: true))
        XCTAssertFalse(GroupSnoozeNotificationFilter.shouldShowScriptDialog(doNotDisturb: true))
        XCTAssertTrue(GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(hasCautionPrompt: true))
        XCTAssertFalse(GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(hasCautionPrompt: false))
    }

    // MARK: - Typing peers plumbing

    func testTypingPeersLifecycleAndIndicatorLabel() {
        let peerId = UUID().uuidString.lowercased()
        var peers: Set<String> = []

        // TYPING_START adds peer; null UUID ignored.
        peers = NotificationCenterPolicy.typingPeers(
            peers, dialog: NotificationCenterPolicy.imTypingStart, from: peerId, fromGroup: false
        )
        peers = NotificationCenterPolicy.typingPeers(
            peers, dialog: NotificationCenterPolicy.imTypingStart,
            from: NotificationCenterPolicy.nullUUIDString, fromGroup: false
        )
        XCTAssertEqual(peers, [peerId])
        XCTAssertEqual(
            NotificationCenterPolicy.typingIndicatorLabel(name: "Alice"),
            "Alice is typing…"
        )

        // Incoming 1-to-1 IM (dialog 0, fromGroup: false) clears typing state.
        peers = NotificationCenterPolicy.typingPeers(peers, dialog: 0, from: peerId, fromGroup: false)
        XCTAssertTrue(peers.isEmpty)

        // TYPING_START then TYPING_STOP also clears typing state.
        peers = NotificationCenterPolicy.typingPeers(
            peers, dialog: NotificationCenterPolicy.imTypingStart, from: peerId, fromGroup: false
        )
        peers = NotificationCenterPolicy.typingPeers(
            peers, dialog: NotificationCenterPolicy.imTypingStop, from: peerId, fromGroup: false
        )
        XCTAssertTrue(peers.isEmpty)
    }

    // MARK: - ResidentProfileDetails & AgentProfileUpdateCodec

    func testResidentProfileBuilderPopulatesFullGridDetailsAndSelfFlag() {
        let id = UUID()
        let partnerId = UUID()
        let imageId = UUID()
        let firstLifeImageId = UUID()
        let pickSnapshotId = UUID()
        let details = ResidentProfileDetails(
            bio: "Second Life builder",
            firstLifeBio: "Coffee enthusiast",
            bornOn: "2018-04-12",
            partnerId: partnerId,
            profileUrl: "https://example.com/profile",
            imageId: imageId,
            firstLifeImageId: firstLifeImageId,
            picks: [
                ResidentProfilePick(
                    id: UUID(),
                    name: "Home Sandbox",
                    description: "Building space",
                    simName: "Sandbox Island",
                    snapshotId: pickSnapshotId
                ),
            ],
            groups: [
                ResidentProfileGroup(id: UUID(), name: "Builders United"),
            ],
            allowPublish: true
        )

        let profile = ResidentProfileBuilder.build(
            id: id,
            fallbackName: "Alice Resident",
            friends: [],
            nearby: [],
            details: details,
            isMuted: true,
            isSelf: true,
            loadState: .loaded
        )

        XCTAssertEqual(profile.loadState, .loaded)
        XCTAssertEqual(profile.bio, "Second Life builder")
        XCTAssertEqual(profile.firstLifeBio, "Coffee enthusiast")
        XCTAssertEqual(profile.bornOn, "2018-04-12")
        XCTAssertEqual(profile.partnerId, partnerId)
        XCTAssertEqual(profile.profileUrl, "https://example.com/profile")
        XCTAssertEqual(profile.imageId, imageId)
        XCTAssertEqual(profile.firstLifeImageId, firstLifeImageId)
        XCTAssertTrue(profile.allowPublish)
        XCTAssertTrue(profile.isMuted)
        XCTAssertTrue(profile.isSelf)
        XCTAssertTrue(profile.hasValidUUID)
        XCTAssertEqual(profile.picks.count, 1)
        XCTAssertEqual(profile.picks[0].snapshotId, pickSnapshotId)
        XCTAssertEqual(profile.groups.map(\.name), ["Builders United"])
        XCTAssertEqual(profile.groupNames, ["Builders United"])
    }

    func testAgentProfileUpdateCodecEscapesXmlAndEncodesFields() {
        let draft = ResidentProfileEditDraft(
            about: "Hi <world> & \"friends\" 'ok'",
            firstLifeAbout: "RL > SL",
            allowPublish: true
        )
        let xml = AgentProfileUpdateCodec.encodeLlsdXml(draft)
        XCTAssertTrue(xml.contains("<key>sl_about_text</key><string>Hi &lt;world&gt; &amp; &quot;friends&quot; &apos;ok&apos;</string>"))
        XCTAssertTrue(xml.contains("<key>fl_about_text</key><string>RL &gt; SL</string>"))
        XCTAssertTrue(xml.contains("<key>allow_publish</key><boolean>1</boolean>"))

        let unpublished = ResidentProfileEditDraft(
            about: "",
            firstLifeAbout: "",
            allowPublish: false
        )
        XCTAssertTrue(AgentProfileUpdateCodec.encodeLlsdXml(unpublished).contains("<key>allow_publish</key><boolean>0</boolean>"))
    }

    // MARK: - ContactsDirectoryMerger

    func testContactsDirectoryMergerCombinesFriendsAndLocalContactsAndFilters() {
        let aliceId = UUID()
        let bobId = UUID()
        let caraId = UUID()

        let friends = [
            FriendRow(id: bobId, name: "Bob Resident", online: false),
            FriendRow(id: aliceId, name: "Alice Resident", online: true),
        ]
        let locals = [
            LocalContact(
                name: "Alice Alias",
                residentUUID: aliceId.uuidString,
                notes: "Met at sandbox",
                slurl: "secondlife://Sandbox/128/128/25"
            ),
            LocalContact(
                name: "Cara Local",
                residentUUID: caraId.uuidString,
                notes: "Shop owner",
                slurl: ""
            ),
        ]

        let all = ContactsDirectoryMerger.merge(friends: friends, localContacts: locals)
        XCTAssertEqual(all.count, 3)
        // Online friend first, offline friend second, local-only last.
        XCTAssertEqual(all[0].displayName, "Alice Resident")
        XCTAssertTrue(all[0].isFriend)
        XCTAssertTrue(all[0].isOnline)
        XCTAssertEqual(all[0].notes, "Met at sandbox")
        XCTAssertEqual(all[0].slurl, "secondlife://Sandbox/128/128/25")

        XCTAssertEqual(all[1].displayName, "Bob Resident")
        XCTAssertTrue(all[1].isFriend)
        XCTAssertFalse(all[1].isOnline)
        XCTAssertNil(all[1].localContact)

        XCTAssertEqual(all[2].displayName, "Cara Local")
        XCTAssertFalse(all[2].isFriend)
        XCTAssertEqual(all[2].residentId, caraId)

        // Query matches note text across merged entries.
        let noteSearch = ContactsDirectoryMerger.merge(friends: friends, localContacts: locals, query: "sandbox")
        XCTAssertEqual(noteSearch.map(\.displayName), ["Alice Resident"])
    }

    // MARK: - SocialChatStore + ResidentProfileGateway

    @MainActor
    func testSocialChatStoreRoutesProfileAndSocialVerbsThroughGateway() async {
        let selfId = UUID()
        let targetId = UUID()
        let gateway = MockResidentProfileGateway()
        gateway.nextProfile = ResidentProfileDetails(
            bio: "Live fetched bio",
            firstLifeBio: "Live FL",
            bornOn: "2020-01-15"
        )

        let store = SocialChatStore()
        store.residentProfileGateway = gateway

        // Disconnected open must not fabricate profile data.
        store.openResidentProfile(id: targetId, fallbackName: "Target Resident")
        XCTAssertEqual(store.residentProfileTarget?.loadState, .unavailable("Not connected to Second Life."))
        XCTAssertNil(store.residentProfileTarget?.bio)
        XCTAssertTrue(gateway.fetchedIds.isEmpty)

        // Bind an active session and open the profile again.
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )
        store.applyFriends([FriendRow(id: targetId, name: "Target Resident", online: true)])
        store.openResidentProfile(id: targetId, fallbackName: "Target Resident")
        await Task.yield()

        XCTAssertEqual(gateway.fetchedIds, [targetId])
        XCTAssertEqual(store.residentProfileTarget?.loadState, .loaded)
        XCTAssertEqual(store.residentProfileTarget?.bio, "Live fetched bio")
        XCTAssertEqual(store.residentProfileTarget?.bornOn, "2020-01-15")
        XCTAssertTrue(store.residentProfileTarget?.isFriend == true)

        // Unknown name lookup uses nilUUID instead of a fabricated random UUID.
        store.openResidentProfile(named: "Unknown Person")
        XCTAssertEqual(store.residentProfileTarget?.id, ResidentProfile.nilUUID)
        XCTAssertEqual(store.residentProfileTarget?.hasValidUUID, false)

        // Social verbs route through the gateway and update local store state.
        store.openResidentProfile(id: targetId, fallbackName: "Target Resident")
        assertLiveOutcome(store.sendFriendRequest(toId: targetId, message: "Hi"))
        XCTAssertEqual(gateway.friendRequests, [targetId])

        assertLiveOutcome(store.offerTeleport(toId: targetId, message: "Come here"))
        XCTAssertEqual(gateway.teleportOffers, [targetId])

        assertLiveOutcome(store.muteResident(id: targetId, name: "Target Resident"))
        XCTAssertTrue(store.mutedResidentIds.contains(targetId))
        XCTAssertEqual(store.residentProfileTarget?.isMuted, true)

        assertLiveOutcome(store.unmuteResident(id: targetId, name: "Target Resident"))
        XCTAssertFalse(store.mutedResidentIds.contains(targetId))
        XCTAssertEqual(store.residentProfileTarget?.isMuted, false)

        assertLiveOutcome(store.removeFriend(friendId: targetId))
        XCTAssertFalse(store.friendsList.contains(where: { $0.id == targetId }))
        XCTAssertEqual(store.residentProfileTarget?.isFriend, false)

        // Self-profile edit updates cached profile details.
        let editExp = expectation(description: "updateOwnProfile")
        let draft = ResidentProfileEditDraft(
            about: "Updated bio",
            firstLifeAbout: "Updated FL",
            allowPublish: true
        )
        store.updateOwnProfile(draft) { outcome in
            if case .live = outcome {
                editExp.fulfill()
            }
        }
        await fulfillment(of: [editExp], timeout: 2.0)
        XCTAssertEqual(gateway.updatedDrafts.last, draft)
    }

    private func assertLiveOutcome(
        _ outcome: SocialProfileGatewayOutcome<Void>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if case .live = outcome {
            return
        }
        XCTFail("Expected .live outcome, got \(outcome)", file: file, line: line)
    }
}

private final class MockResidentProfileGateway: ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability = .available
    var nextProfile = ResidentProfileDetails()
    var fetchedIds: [UUID] = []
    var updatedDrafts: [ResidentProfileEditDraft] = []
    var friendRequests: [UUID] = []
    var removedFriends: [UUID] = []
    var teleportOffers: [UUID] = []
    var mutedIds: [UUID] = []
    var unmutedIds: [UUID] = []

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
        draft: ResidentProfileEditDraft,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected"))
            return
        }
        updatedDrafts.append(draft)
        completion(.live(ResidentProfileDetails(
            bio: draft.about,
            firstLifeBio: draft.firstLifeAbout,
            allowPublish: draft.allowPublish
        )))
    }

    func sendFriendRequest(
        toId: UUID,
        message _: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected") }
        friendRequests.append(toId)
        return .live(())
    }

    func removeFriend(
        friendId: UUID,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected") }
        removedFriends.append(friendId)
        return .live(())
    }

    func offerTeleport(
        toId: UUID,
        message _: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected") }
        teleportOffers.append(toId)
        return .live(())
    }

    func requestMuteList(hasSession: Bool) -> SocialProfileGatewayOutcome<Void> {
        hasSession ? .live(()) : .failed("Not connected")
    }

    func muteResident(
        id: UUID,
        name _: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected") }
        mutedIds.append(id)
        return .live(())
    }

    func unmuteResident(
        id: UUID,
        name _: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected") }
        unmutedIds.append(id)
        return .live(())
    }
}
