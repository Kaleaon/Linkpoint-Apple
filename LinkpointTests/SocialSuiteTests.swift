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
}
