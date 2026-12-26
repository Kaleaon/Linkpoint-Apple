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
        let slImageId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let flImageId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let draft = ResidentProfileEditDraft(
            about: "Hi <world> & \"friends\" 'ok'",
            firstLifeAbout: "RL > SL",
            allowPublish: true,
            imageId: slImageId,
            firstLifeImageId: flImageId,
            profileUrl: "https://example.com/profile?tab=about&ref=sl"
        )
        let xml = AgentProfileUpdateCodec.encodeLlsdXml(draft)
        XCTAssertTrue(xml.contains("<key>sl_about_text</key><string>Hi &lt;world&gt; &amp; &quot;friends&quot; &apos;ok&apos;</string>"))
        XCTAssertTrue(xml.contains("<key>fl_about_text</key><string>RL &gt; SL</string>"))
        XCTAssertTrue(xml.contains("<key>allow_publish</key><boolean>1</boolean>"))
        XCTAssertTrue(xml.contains("<key>sl_image_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>"))
        XCTAssertTrue(xml.contains("<key>fl_image_id</key><uuid>aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee</uuid>"))
        XCTAssertTrue(xml.contains("<key>profile_url</key><string>https://example.com/profile?tab=about&amp;ref=sl</string>"))

        let unpublished = ResidentProfileEditDraft(
            about: "",
            firstLifeAbout: "",
            allowPublish: false
        )
        let unpublishedXml = AgentProfileUpdateCodec.encodeLlsdXml(unpublished)
        XCTAssertTrue(unpublishedXml.contains("<key>allow_publish</key><boolean>0</boolean>"))
        XCTAssertTrue(unpublishedXml.contains("<key>sl_image_id</key><uuid>00000000-0000-0000-0000-000000000000</uuid>"))
        XCTAssertTrue(unpublishedXml.contains("<key>fl_image_id</key><uuid>00000000-0000-0000-0000-000000000000</uuid>"))
        XCTAssertTrue(unpublishedXml.contains("<key>profile_url</key><string></string>"))
    }

    func testAgentProfileUpdateCodecValidatesProfileUrlsBeforeEncoding() {
        XCTAssertNil(AgentProfileUpdateCodec.validateProfileUrl(""))
        XCTAssertNil(AgentProfileUpdateCodec.validateProfileUrl("   "))
        XCTAssertNil(AgentProfileUpdateCodec.validateProfileUrl("https://secondlife.com/resident/alice?a=1&b=2"))
        XCTAssertNil(AgentProfileUpdateCodec.validateProfileUrl("http://example.org"))

        XCTAssertNotNil(AgentProfileUpdateCodec.validateProfileUrl("javascript:alert(1)"))
        XCTAssertNotNil(AgentProfileUpdateCodec.validateProfileUrl("ftp://example.com/file"))
        XCTAssertNotNil(AgentProfileUpdateCodec.validateProfileUrl("example.com/no-scheme"))
        XCTAssertNotNil(AgentProfileUpdateCodec.validateProfileUrl("https://example.com/has space"))

        let unsafeDraft = ResidentProfileEditDraft(
            about: "Bio",
            profileUrl: "javascript:alert(1)"
        )
        let xml = AgentProfileUpdateCodec.encodeLlsdXml(unsafeDraft)
        XCTAssertTrue(xml.contains("<key>profile_url</key><string></string>"))
        XCTAssertFalse(xml.contains("javascript:"))
    }

    func testResidentProfilePickAndClassifiedDeriveDirectoryCoordsAndTeleport() {
        let parcelId = UUID()
        let snapshotId = UUID()
        let pickGlobal = ResidentGlobalPosition(
            x: 1000.0 * 256.0 + 128.0,
            y: 1002.0 * 256.0 + 64.0,
            z: 35.0
        )
        let pick = ResidentProfilePick(
            id: UUID(),
            name: "Home Sandbox",
            description: "Favorite build platform",
            simName: "Sandbox Island",
            snapshotId: snapshotId,
            parcelId: parcelId,
            posGlobal: pickGlobal
        )

        XCTAssertEqual(pick.parcelId, parcelId)
        XCTAssertEqual(pick.posGlobal, pickGlobal)
        XCTAssertTrue(pick.directoryCoords.hasPosition)
        XCTAssertEqual(pick.directoryCoords.gridX, 1000)
        XCTAssertEqual(pick.directoryCoords.gridY, 1002)
        XCTAssertEqual(pick.directoryCoords.localX, 128, accuracy: 0.5)
        XCTAssertEqual(pick.directoryCoords.localY, 64, accuracy: 0.5)
        XCTAssertEqual(pick.directoryCoords.localZ, 35, accuracy: 0.5)
        XCTAssertEqual(
            pick.directoryCoords.regionHandle,
            MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1002)
        )
        if case .byHandle(let handle, let x, let y, let z, let label) = pick.inspectorTeleport {
            XCTAssertEqual(handle, MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1002))
            XCTAssertEqual(x, 128, accuracy: 0.5)
            XCTAssertEqual(y, 64, accuracy: 0.5)
            XCTAssertEqual(z, 35, accuracy: 0.5)
            XCTAssertEqual(label, "Home Sandbox (128, 64, 35)")
        } else {
            XCTFail("Expected .byHandle teleport for pick with valid posGlobal")
        }

        // Nil UUIDs are normalized to nil.
        let nilPick = ResidentProfilePick(
            id: UUID(),
            name: "Empty Pick",
            snapshotId: ResidentProfile.nilUUID,
            parcelId: ResidentProfile.nilUUID
        )
        XCTAssertNil(nilPick.snapshotId)
        XCTAssertNil(nilPick.parcelId)
        XCTAssertFalse(nilPick.directoryCoords.hasPosition)
        XCTAssertEqual(nilPick.inspectorTeleport, .unavailable)

        let classifiedGlobal = ResidentGlobalPosition(
            x: 1010.0 * 256.0 + 42.0,
            y: 1020.0 * 256.0 + 210.0,
            z: 22.0
        )
        let classified = ResidentProfileClassified(
            id: UUID(),
            name: "Skyline Mall",
            description: "Mesh clothing and gadgets",
            simName: "Skyline",
            parcelName: "Main Plaza",
            parcelId: parcelId,
            snapshotId: snapshotId,
            posGlobal: classifiedGlobal,
            category: 1,
            classifiedFlags: 0x01,
            priceForListing: 500
        )

        XCTAssertEqual(classified.categoryLabel, "Shopping")
        XCTAssertEqual(classified.maturityLabel, "Moderate")
        XCTAssertEqual(classified.priceForListing, 500)
        XCTAssertTrue(classified.directoryCoords.hasPosition)
        XCTAssertEqual(classified.directoryCoords.gridX, 1010)
        XCTAssertEqual(classified.directoryCoords.gridY, 1020)
        XCTAssertEqual(
            classified.directoryCoords.regionHandle,
            MapSearchTeleportPolicy.regionHandle(gridX: 1010, gridY: 1020)
        )
        if case .byHandle(let handle, let x, let y, let z, let label) = classified.inspectorTeleport {
            XCTAssertEqual(handle, MapSearchTeleportPolicy.regionHandle(gridX: 1010, gridY: 1020))
            XCTAssertEqual(x, 42, accuracy: 0.5)
            XCTAssertEqual(y, 210, accuracy: 0.5)
            XCTAssertEqual(z, 22, accuracy: 0.5)
            XCTAssertEqual(label, "Skyline Mall (42, 210, 22)")
        } else {
            XCTFail("Expected .byHandle teleport for classified with valid posGlobal")
        }

        // Propagates classifieds through ResidentProfileBuilder.
        let details = ResidentProfileDetails(classifieds: [classified])
        let profile = ResidentProfileBuilder.build(
            id: UUID(),
            fallbackName: "Merchant Resident",
            friends: [],
            nearby: [],
            details: details,
            loadState: .loaded
        )
        XCTAssertEqual(profile.classifieds, [classified])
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
        store.openProfile(id: targetId, name: "Target Resident")
        XCTAssertEqual(store.profileTarget?.loadState, .unavailable("Not connected to Second Life."))
        XCTAssertNil(store.profileTarget?.bio)
        XCTAssertTrue(gateway.fetchedIds.isEmpty)

        // Bind an active session and open the profile again.
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )
        store.applyFriends([FriendRow(id: targetId, name: "Target Resident", online: true)])
        store.openProfile(id: targetId, name: "Target Resident")
        await Task.yield()

        XCTAssertEqual(gateway.fetchedIds, [targetId])
        XCTAssertEqual(store.profileTarget?.loadState, .loaded)
        XCTAssertEqual(store.profileTarget?.bio, "Live fetched bio")
        XCTAssertEqual(store.profileTarget?.bornOn, "2020-01-15")
        XCTAssertTrue(store.profileTarget?.isFriend == true)

        // Unknown name lookup uses nilUUID instead of a fabricated random UUID.
        store.openProfile(named: "Unknown Person")
        XCTAssertEqual(store.profileTarget?.id, ResidentProfile.nilUUID)
        XCTAssertEqual(store.profileTarget?.hasValidUUID, false)

        // Social verbs route through the gateway and update local store state.
        store.openProfile(id: targetId, name: "Target Resident")
        assertLiveOutcome(store.sendFriendRequest(toId: targetId, message: "Hi"))
        XCTAssertEqual(gateway.friendRequests, [targetId])

        assertLiveOutcome(store.offerTeleport(toId: targetId, message: "Come here"))
        XCTAssertEqual(gateway.teleportOffers, [targetId])

        assertLiveOutcome(store.muteResident(id: targetId, name: "Target Resident"))
        XCTAssertTrue(store.mutedResidentIds.contains(targetId))
        XCTAssertEqual(store.profileTarget?.isMuted, true)

        assertLiveOutcome(store.unmuteResident(id: targetId, name: "Target Resident"))
        XCTAssertFalse(store.mutedResidentIds.contains(targetId))
        XCTAssertEqual(store.profileTarget?.isMuted, false)

        assertLiveOutcome(store.removeFriend(friendId: targetId))
        XCTAssertFalse(store.friendsList.contains(where: { $0.id == targetId }))
        XCTAssertEqual(store.profileTarget?.isFriend, false)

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

    @MainActor
    func testProfileSectionLoadStatesPropagateIndependentlyWhilePreservingBio() async {
        let residentId = UUID()
        let pick = ResidentProfilePick(id: UUID(), name: "Home", description: "My parcel", simName: "Sandbox")
        let gateway = MockResidentProfileGateway()
        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self",
            agentId: UUID().uuidString,
            displayName: "Self"
        )

        // Before live reply, target reports loading for picks and classifieds.
        let loadingTarget = store.resolvedProfileTarget(id: residentId, fallbackName: "Alex")
        XCTAssertEqual(loadingTarget.picksLoadState.kind, .loading)
        XCTAssertEqual(loadingTarget.classifiedsLoadState.kind, .loading)

        // Partial failure: picks fail, classifieds empty, bio still visible.
        gateway.nextProfile = ResidentProfileDetails(
            bio: "Builder and explorer",
            picks: [],
            classifieds: [],
            picksLoadState: .error(message: "Could not load picks. Check your connection and try again."),
            classifiedsLoadState: .empty(message: nil)
        )
        store.refreshProfile(id: residentId, fallbackName: "Alex")
        await Task.yield()

        let partialTarget = store.resolvedProfileTarget(id: residentId, fallbackName: "Alex")
        XCTAssertEqual(partialTarget.bio, "Builder and explorer")
        XCTAssertEqual(partialTarget.picksLoadState.kind, .error)
        XCTAssertTrue(partialTarget.picksLoadState.isRetryable)
        XCTAssertEqual(partialTarget.classifiedsLoadState.kind, .empty)

        // Retry succeeds: picks loaded, classifieds fail, bio still visible.
        gateway.nextProfile = ResidentProfileDetails(
            bio: "Builder and explorer",
            picks: [pick],
            classifieds: [],
            picksLoadState: .loaded([pick]),
            classifiedsLoadState: .error(message: "Could not load classifieds. Check your connection and try again.")
        )
        store.refreshProfile(id: residentId, fallbackName: "Alex")
        await Task.yield()

        let retriedTarget = store.resolvedProfileTarget(id: residentId, fallbackName: "Alex")
        XCTAssertEqual(retriedTarget.bio, "Builder and explorer")
        XCTAssertEqual(retriedTarget.picksLoadState, .loaded([pick]))
        XCTAssertEqual(retriedTarget.classifiedsLoadState.kind, .error)
    }

    @MainActor
    func testRadarPrefetchUsesSummaryAndOpenProfileStillLoadsFullDetails() async {
        let selfId = UUID()
        let ids = (0 ..< 4).map { _ in UUID() }
        let gateway = DeferredResidentProfileGateway()
        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )

        var notifiedBornOn: [(UUID, String)] = []
        store.onProfileBornOnCached = { id, bornOn in
            notifiedBornOn.append((id, bornOn))
        }

        store.prefetchProfilesForRadar(ids: ids)
        XCTAssertEqual(gateway.summaryFetchedIds.count, SocialChatStore.maxConcurrentRadarProfileLookups)
        XCTAssertTrue(gateway.fullFetchedIds.isEmpty)
        XCTAssertEqual(store.inFlightProfileSummaryFetchIds.count, SocialChatStore.maxConcurrentRadarProfileLookups)

        // Completing the first summary hydrates bornOn without populating cachedProfileDetails
        // and drains the 4th queued resident into the freed radar slot.
        let firstId = ids[0]
        gateway.completeNextSummary(for: firstId, outcome: .live(ResidentProfileDetails(bornOn: "2026-12-10")))
        await Task.yield()

        XCTAssertEqual(store.cachedProfileBornOn[firstId], "2026-12-10")
        XCTAssertEqual(store.cachedBornOn(for: firstId), "2026-12-10")
        XCTAssertNil(store.cachedProfileDetails[firstId])
        XCTAssertEqual(notifiedBornOn.count, 1)
        XCTAssertEqual(notifiedBornOn.first?.0, firstId)
        XCTAssertEqual(notifiedBornOn.first?.1, "2026-12-10")
        XCTAssertEqual(gateway.summaryFetchedIds.count, 4)

        // Opening the resident afterward still triggers a full fetch for picks and classifieds.
        store.openProfile(id: firstId, name: "Newbie Resident")
        XCTAssertEqual(store.profileTarget?.loadState, .loading)
        XCTAssertEqual(gateway.fullFetchedIds, [firstId])

        let fullPick = ResidentProfilePick(id: UUID(), name: "Home Parcel")
        gateway.completeNextFull(for: firstId, outcome: .live(ResidentProfileDetails(
            bio: "Full profile bio",
            bornOn: "2026-12-10",
            picks: [fullPick]
        )))
        await Task.yield()

        XCTAssertEqual(store.profileTarget?.loadState, .loaded)
        XCTAssertEqual(store.profileTarget?.bio, "Full profile bio")
        XCTAssertEqual(store.cachedProfileDetails[firstId]?.picks, [fullPick])
    }

    @MainActor
    func testProfileFetchCoalescesAcrossOpenProfileSheetAppearViewerUriAndRadar() async {
        let selfId = UUID()
        let targetId = UUID()
        let gateway = DeferredResidentProfileGateway()
        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )

        store.openProfile(id: targetId, name: "Target Resident")
        // Simulate ResidentProfileSheet.onAppear firing while loadState is .loading.
        store.refreshProfile(id: targetId, fallbackName: "Target Resident")
        // Viewer URI and radar lookups for the same UUID must share in-flight tracking.
        store.requestViewerUriAgentNameIfNeeded(for: targetId)
        store.prefetchProfilesForRadar(ids: [targetId])

        XCTAssertEqual(gateway.fullFetchedIds, [targetId])
        XCTAssertTrue(gateway.summaryFetchedIds.isEmpty)
        XCTAssertTrue(store.inFlightProfileFetchIds.contains(targetId))

        gateway.completeNextFull(for: targetId, outcome: .live(ResidentProfileDetails(
            bio: "Coalesced bio",
            bornOn: "2021-05-01"
        )))
        await Task.yield()

        XCTAssertFalse(store.inFlightProfileFetchIds.contains(targetId))
        XCTAssertTrue(store.inFlightViewerUriAgentLookups.isEmpty)
        XCTAssertEqual(store.profileTarget?.loadState, .loaded)
        XCTAssertEqual(store.profileTarget?.bio, "Coalesced bio")
        XCTAssertEqual(store.cachedBornOn(for: targetId), "2021-05-01")
    }

    @MainActor
    func testUpdateOwnProfileForcesRefreshWhenNilReturnedAndLogoutClearsProfileState() async {
        let selfId = UUID()
        let radarId = UUID()
        let gateway = DeferredResidentProfileGateway()
        gateway.nextUpdateOutcome = .live(nil)
        let store = SocialChatStore()
        store.residentProfileGateway = gateway
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )

        // Start an initial full fetch so selfId is already in flight.
        store.openProfile(id: selfId, name: "Self Resident")
        XCTAssertEqual(gateway.fullFetchedIds, [selfId])

        let editExp = expectation(description: "updateOwnProfile nil details")
        let draft = ResidentProfileEditDraft(about: "Fresh bio", firstLifeAbout: "", allowPublish: true)
        store.updateOwnProfile(draft) { outcome in
            if case .live = outcome {
                editExp.fulfill()
            }
        }
        await fulfillment(of: [editExp], timeout: 2.0)

        // force: true must launch a fresh full fetch even while the first is in flight.
        XCTAssertEqual(gateway.fullFetchedIds, [selfId, selfId])
        XCTAssertTrue(store.inFlightProfileFetchIds.contains(selfId))

        // Completing only the first fetch keeps selfId in-flight until the forced fetch finishes.
        gateway.completeNextFull(for: selfId, outcome: .live(ResidentProfileDetails(bio: "Stale bio")))
        await Task.yield()
        XCTAssertTrue(store.inFlightProfileFetchIds.contains(selfId))

        gateway.completeNextFull(for: selfId, outcome: .live(ResidentProfileDetails(bio: "Fresh bio")))
        await Task.yield()
        XCTAssertFalse(store.inFlightProfileFetchIds.contains(selfId))
        XCTAssertEqual(store.profileTarget?.bio, "Fresh bio")

        // Verify clearGroupChat() via resetForLogout() resets in-flight sets and cachedProfileBornOn.
        store.prefetchProfilesForRadar(ids: [radarId])
        XCTAssertTrue(store.inFlightProfileSummaryFetchIds.contains(radarId))
        store.resetForLogout()
        XCTAssertTrue(store.inFlightProfileFetchIds.isEmpty)
        XCTAssertTrue(store.inFlightProfileSummaryFetchIds.isEmpty)
        XCTAssertTrue(store.cachedProfileBornOn.isEmpty)
        XCTAssertNil(store.cachedBornOn(for: selfId))
    }

    @MainActor
    func testResolvedProfileTargetTracksCacheAndLoadStatesWithoutMutatingProfileTarget() async {
        let selfId = UUID()
        let peerId = UUID()
        let gateway = MockResidentProfileGateway()
        gateway.nextProfile = ResidentProfileDetails(
            bio: "Second Life bio",
            firstLifeBio: "First Life bio",
            bornOn: "2019-06-01"
        )

        let store = SocialChatStore()
        store.residentProfileGateway = gateway

        // Disconnected resolution returns unavailable instead of loading and keeps profileTarget nil.
        let disconnected = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(disconnected.loadState, .unavailable("Not connected to Second Life."))
        XCTAssertNil(disconnected.bio)

        // Connected resolution starts in loading without mutating profileTarget.
        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )
        let initial = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(initial.loadState, .loading)
        XCTAssertTrue(initial.isSelf)

        // Live refresh populates observable cache and load state while keeping profileTarget nil.
        store.refreshProfile(id: selfId, fallbackName: "Self Resident")
        await Task.yield()
        let loaded = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(loaded.loadState, .loaded)
        XCTAssertEqual(loaded.bio, "Second Life bio")
        XCTAssertEqual(loaded.firstLifeBio, "First Life bio")
        XCTAssertEqual(loaded.bornOn, "2019-06-01")

        // Self-profile edits update the observable cache and load state without opening a modal.
        let editExp = expectation(description: "updateOwnProfile docked")
        let updatedImageId = UUID()
        let updatedFlImageId = UUID()
        let draft = ResidentProfileEditDraft(
            about: "Edited SL bio",
            firstLifeAbout: "Edited FL bio",
            allowPublish: true,
            imageId: updatedImageId,
            firstLifeImageId: updatedFlImageId,
            profileUrl: "https://example.com/self"
        )
        store.updateOwnProfile(draft) { outcome in
            if case .live = outcome {
                editExp.fulfill()
            }
        }
        await fulfillment(of: [editExp], timeout: 2.0)
        let updated = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(updated.loadState, .loaded)
        XCTAssertEqual(updated.bio, "Edited SL bio")
        XCTAssertEqual(updated.firstLifeBio, "Edited FL bio")
        XCTAssertEqual(updated.imageId, updatedImageId)
        XCTAssertEqual(updated.firstLifeImageId, updatedFlImageId)
        XCTAssertEqual(updated.profileUrl, "https://example.com/self")
        XCTAssertTrue(updated.allowPublish)

        // Unsupported (.pendingBase) records .pendingBaseVerb without mutating profileTarget.
        gateway.capabilityStatus = .pendingBase
        gateway.nextFetchOutcome = .unsupported("Pending bridge")
        store.refreshProfile(id: peerId, fallbackName: "Peer Resident")
        await Task.yield()
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(
            store.resolvedProfileTarget(id: peerId, fallbackName: "Peer Resident").loadState,
            .pendingBaseVerb
        )

        // Unsupported (non-pending) records .unavailable(reason).
        gateway.capabilityStatus = .available
        gateway.nextFetchOutcome = .unsupported("Disabled on region")
        store.refreshProfile(id: peerId, fallbackName: "Peer Resident")
        await Task.yield()
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(
            store.resolvedProfileTarget(id: peerId, fallbackName: "Peer Resident").loadState,
            .unavailable("Disabled on region")
        )

        // Failed fetch records .unavailable(reason).
        gateway.nextFetchOutcome = .failed("Request timed out")
        store.refreshProfile(id: peerId, fallbackName: "Peer Resident")
        await Task.yield()
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(
            store.resolvedProfileTarget(id: peerId, fallbackName: "Peer Resident").loadState,
            .unavailable("Request timed out")
        )

        // Session reset clears cached profile details and recorded load states.
        store.resetForLogout()
        XCTAssertTrue(store.cachedProfileDetails.isEmpty)
        XCTAssertTrue(store.profileLoadStates.isEmpty)
        let afterLogout = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertEqual(afterLogout.loadState, .unavailable("Not connected to Second Life."))
        XCTAssertNil(afterLogout.bio)

        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )
        let afterReconnect = store.resolvedProfileTarget(id: selfId, fallbackName: "Self Resident")
        XCTAssertNil(store.profileTarget)
        XCTAssertEqual(afterReconnect.loadState, .loading)
        XCTAssertNil(afterReconnect.bio)
    }

    func testGroupMembershipCanSendNoticesChecksBit42() {
        let groupId = UUID()
        let noPowers = GroupMembership(id: groupId, name: "Builders", acceptNotices: true)
        XCTAssertFalse(noPowers.canSendNotices)

        let otherPowers = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: (1 << 15) | (1 << 37) | (1 << 41) | (1 << 43)
        )
        XCTAssertFalse(otherPowers.canSendNotices)

        let exactSendNotice = GroupMembership(
            id: groupId,
            name: "Officers",
            acceptNotices: true,
            powers: 1 << 42
        )
        XCTAssertTrue(exactSendNotice.canSendNotices)

        let combinedPowers = GroupMembership(
            id: groupId,
            name: "Owners",
            acceptNotices: true,
            powers: (1 << 15) | (1 << 42) | (1 << 48)
        )
        XCTAssertTrue(combinedPowers.canSendNotices)
    }

    @MainActor
    func testSocialChatStoreActivateGroupTagUpdatesActiveGroupWithoutJoiningChat() {
        let groupA = UUID()
        let groupB = UUID()
        let store = SocialChatStore()
        var openedChatGroups: [UUID] = []
        store.onOpenGroupChat = { openedChatGroups.append($0) }

        // Disconnected store rejects activation.
        var disconnectedResult: (Bool, String)?
        store.activateGroupTag(groupId: groupA, name: "Alpha") { ok, message in
            disconnectedResult = (ok, message)
        }
        XCTAssertEqual(disconnectedResult?.0, false)
        XCTAssertNil(store.activeGroupId)

        // Connected store without callback reports unavailable.
        store.bindSession(gridKey: "agni", name: "Resident One")
        var missingCallbackResult: (Bool, String)?
        store.activateGroupTag(groupId: groupA, name: "Alpha") { ok, message in
            missingCallbackResult = (ok, message)
        }
        XCTAssertEqual(missingCallbackResult?.0, false)
        XCTAssertNil(store.activeGroupId)

        // Successful activation updates activeGroupId without opening group chat.
        var activatedIds: [UUID] = []
        store.onActivateGroupTag = { id, completion in
            activatedIds.append(id)
            completion(.success(true))
        }
        var firstResult: (Bool, String)?
        store.activateGroupTag(groupId: groupA, name: "Alpha") { ok, message in
            firstResult = (ok, message)
        }
        XCTAssertEqual(firstResult?.0, true)
        XCTAssertEqual(store.activeGroupId, groupA)
        XCTAssertEqual(activatedIds, [groupA])
        XCTAssertTrue(openedChatGroups.isEmpty)

        // Switching to a second group moves activeGroupId.
        store.activateGroupTag(groupId: groupB, name: "Beta")
        XCTAssertEqual(store.activeGroupId, groupB)
        XCTAssertEqual(activatedIds, [groupA, groupB])
        XCTAssertTrue(openedChatGroups.isEmpty)

        // Failure preserves the existing activeGroupId.
        struct TagError: LocalizedError {
            var errorDescription: String? { "Grid rejected tag switch." }
        }
        store.onActivateGroupTag = { _, completion in
            completion(.failure(TagError()))
        }
        var failedResult: (Bool, String)?
        store.activateGroupTag(groupId: groupA, name: "Alpha") { ok, message in
            failedResult = (ok, message)
        }
        XCTAssertEqual(failedResult?.0, false)
        XCTAssertEqual(failedResult?.1, "Grid rejected tag switch.")
        XCTAssertEqual(store.activeGroupId, groupB)
    }

    @MainActor
    func testSocialChatStoreLeaveGroupClearsActiveTagAndClosesChatSession() {
        let groupA = UUID()
        let groupB = UUID()
        let store = SocialChatStore()
        store.bindSession(gridKey: "agni", name: "Resident One")
        store.applyGroupMemberships([
            GroupMembership(id: groupA, name: "Alpha", acceptNotices: true),
            GroupMembership(id: groupB, name: "Beta", acceptNotices: true),
        ])
        store.applyGroupChatSessions([
            GroupChatSessionRow(id: groupA, name: "Alpha", joined: true),
        ])
        store.noteActiveGroupTag(groupA)

        var leftGroupIds: [UUID] = []
        var closedChatIds: [UUID] = []
        store.onLeaveGroup = { id, completion in
            leftGroupIds.append(id)
            completion(.success(()))
        }
        store.onLeaveGroupChat = { id in
            closedChatIds.append(id)
        }

        // Leaving a non-active group without an open chat keeps activeGroupId and skips leaveGroupChat.
        var leaveBResult: (Bool, String)?
        store.leaveGroup(groupId: groupB) { ok, message in
            leaveBResult = (ok, message)
        }
        XCTAssertEqual(leaveBResult?.0, true)
        XCTAssertEqual(leftGroupIds, [groupB])
        XCTAssertTrue(closedChatIds.isEmpty)
        XCTAssertEqual(store.activeGroupId, groupA)
        XCTAssertEqual(store.groupMemberships.map(\.id), [groupA])

        // Leaving the active group with an open chat clears activeGroupId and calls leaveGroupChat.
        var leaveAResult: (Bool, String)?
        store.leaveGroup(groupId: groupA) { ok, message in
            leaveAResult = (ok, message)
        }
        XCTAssertEqual(leaveAResult?.0, true)
        XCTAssertEqual(leftGroupIds, [groupB, groupA])
        XCTAssertEqual(closedChatIds, [groupA])
        XCTAssertNil(store.activeGroupId)
        XCTAssertTrue(store.groupMemberships.isEmpty)
        XCTAssertTrue(store.groupChatSessions.isEmpty)
    }

    @MainActor
    func testSocialChatStoreSendGroupNoticeValidatesAndDispatches() {
        let groupId = UUID()
        let attachmentId = UUID()
        let store = SocialChatStore()
        store.bindSession(gridKey: "agni", name: "Resident One")

        var sentNotices: [(UUID, String, String, UUID?)] = []
        store.onSendGroupNotice = { id, subject, body, attachment, completion in
            sentNotices.append((id, subject, body, attachment))
            completion(.success(()))
        }

        // Blank subject or body is rejected before invoking callback.
        var emptySubjectResult: (Bool, String)?
        store.sendGroupNotice(groupId: groupId, subject: "   ", body: "Hello") { ok, message in
            emptySubjectResult = (ok, message)
        }
        XCTAssertEqual(emptySubjectResult?.0, false)
        XCTAssertTrue(sentNotices.isEmpty)

        var emptyBodyResult: (Bool, String)?
        store.sendGroupNotice(groupId: groupId, subject: "Event", body: "\n ") { ok, message in
            emptyBodyResult = (ok, message)
        }
        XCTAssertEqual(emptyBodyResult?.0, false)
        XCTAssertTrue(sentNotices.isEmpty)

        // Valid notice without attachment trims and dispatches.
        var plainResult: (Bool, String)?
        store.sendGroupNotice(groupId: groupId, subject: " Meeting ", body: " Tonight at 6 PM ") { ok, message in
            plainResult = (ok, message)
        }
        XCTAssertEqual(plainResult?.0, true)
        XCTAssertEqual(sentNotices.count, 1)
        XCTAssertEqual(sentNotices[0].0, groupId)
        XCTAssertEqual(sentNotices[0].1, "Meeting")
        XCTAssertEqual(sentNotices[0].2, "Tonight at 6 PM")
        XCTAssertNil(sentNotices[0].3)

        // Valid notice with inventory attachment forwards attachmentItemId.
        var attachedResult: (Bool, String)?
        store.sendGroupNotice(
            groupId: groupId,
            subject: "Landmark",
            body: "See attached",
            attachmentItemId: attachmentId
        ) { ok, message in
            attachedResult = (ok, message)
        }
        XCTAssertEqual(attachedResult?.0, true)
        XCTAssertEqual(sentNotices.count, 2)
        XCTAssertEqual(sentNotices[1].3, attachmentId)

        // Bridge error propagates clearly.
        struct NoticeError: LocalizedError {
            var errorDescription: String? { "Sending group notices is not supported on this grid." }
        }
        store.onSendGroupNotice = { _, _, _, _, completion in
            completion(.failure(NoticeError()))
        }
        var failedResult: (Bool, String)?
        store.sendGroupNotice(groupId: groupId, subject: "Update", body: "Details") { ok, message in
            failedResult = (ok, message)
        }
        XCTAssertEqual(failedResult?.0, false)
        XCTAssertEqual(failedResult?.1, "Sending group notices is not supported on this grid.")
    }

    @MainActor
    func testSocialChatStoreSessionUnbindClearsActiveGroupId() {
        let groupId = UUID()
        let store = SocialChatStore()
        store.bindSession(gridKey: "agni", name: "Resident One")
        store.noteActiveGroupTag(groupId)
        XCTAssertEqual(store.activeGroupId, groupId)

        store.resetForLogout()
        XCTAssertNil(store.activeGroupId)
        XCTAssertFalse(store.hasActiveSession)

        store.noteActiveGroupTag(groupId)
        XCTAssertEqual(store.activeGroupId, groupId)
        store.clearGroupChat()
        XCTAssertNil(store.activeGroupId)
    }

    // MARK: - Profile Pick, Classified & Notes Validators and Store Flows

    func testResidentGlobalPositionFromRegionHandleAndLocalPosition() {
        let handle = Int64(bitPattern: MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1002))
        let pos = ResidentGlobalPosition.from(
            regionHandle: handle,
            localPosition: (x: 128.5, y: 64.25, z: 30.0)
        )
        XCTAssertEqual(pos.x, 1000.0 * 256.0 + 128.5, accuracy: 0.001)
        XCTAssertEqual(pos.y, 1002.0 * 256.0 + 64.25, accuracy: 0.001)
        XCTAssertEqual(pos.z, 30.0, accuracy: 0.001)
        XCTAssertTrue(pos.hasPosition)

        let zeroPos = ResidentGlobalPosition.from(regionHandle: 0, localPosition: nil)
        XCTAssertFalse(zeroPos.hasPosition)
    }

    func testResidentProfileWriteValidatorPickRules() {
        let emptyDraft = ResidentProfilePickDraft(name: "   ", description: "Hello")
        XCTAssertNotNil(ResidentProfileWriteValidator.validatePick(emptyDraft))
        XCTAssertNil(ResidentProfileWriteValidator.normalizedPick(emptyDraft))

        let tooLongName = ResidentProfilePickDraft(
            name: String(repeating: "a", count: ResidentProfileWriteValidator.maxPickNameLength + 1)
        )
        XCTAssertNotNil(ResidentProfileWriteValidator.validatePick(tooLongName))

        let controlCharName = ResidentProfilePickDraft(name: "Club\nLine2")
        XCTAssertNotNil(ResidentProfileWriteValidator.validatePick(controlCharName))

        let tooLongDesc = ResidentProfilePickDraft(
            name: "Valid Pick",
            description: String(repeating: "d", count: ResidentProfileWriteValidator.maxPickDescriptionLength + 1)
        )
        XCTAssertNotNil(ResidentProfileWriteValidator.validatePick(tooLongDesc))

        let validDraft = ResidentProfilePickDraft(
            name: "  Sunset Beach  ",
            description: "  Line 1\nLine 2  "
        )
        XCTAssertNil(ResidentProfileWriteValidator.validatePick(validDraft))
        let normalized = ResidentProfileWriteValidator.normalizedPick(validDraft)
        XCTAssertEqual(normalized?.name, "Sunset Beach")
        XCTAssertEqual(normalized?.description, "Line 1\nLine 2")
    }

    func testResidentProfileWriteValidatorClassifiedRulesAndFeeConfirmation() {
        let emptyTitle = ResidentProfileClassifiedDraft(name: "")
        XCTAssertNotNil(ResidentProfileWriteValidator.validateClassified(emptyTitle))

        let badCategory = ResidentProfileClassifiedDraft(name: "Shop", category: 99)
        XCTAssertNotNil(ResidentProfileWriteValidator.validateClassified(badCategory))

        let negativePrice = ResidentProfileClassifiedDraft(name: "Shop", priceForListing: -10)
        XCTAssertNotNil(ResidentProfileWriteValidator.validateClassified(negativePrice))

        let newListing = ResidentProfileClassifiedDraft(
            name: "  Main Store  ",
            description: "  Quality goods  ",
            category: ResidentClassifiedCategory.shopping.rawValue,
            maturity: .moderate,
            autoRenew: true,
            priceForListing: 150,
            isNew: true,
            originalPrice: 0
        )
        XCTAssertNil(ResidentProfileWriteValidator.validateClassified(newListing))
        XCTAssertEqual(newListing.classifiedFlags, 0x01 | ResidentProfileClassifiedDraft.autoRenewFlagBit)
        XCTAssertTrue(newListing.requiresFeeConfirmation)
        XCTAssertEqual(newListing.feeConfirmationAmount, 150)

        let existing = ResidentProfileClassified(
            id: UUID(),
            name: "Main Store",
            description: "Quality goods",
            simName: "Ahern",
            parcelName: "Market",
            category: ResidentClassifiedCategory.shopping.rawValue,
            classifiedFlags: 0x02 | ResidentProfileClassifiedDraft.autoRenewFlagBit,
            priceForListing: 100
        )
        var editDraft = ResidentProfileClassifiedDraft(from: existing)
        XCTAssertEqual(editDraft.maturity, .adult)
        XCTAssertTrue(editDraft.autoRenew)
        XCTAssertFalse(editDraft.requiresFeeConfirmation)
        XCTAssertEqual(editDraft.feeConfirmationAmount, 0)

        editDraft.priceForListing = 250
        XCTAssertTrue(editDraft.requiresFeeConfirmation)
        XCTAssertEqual(editDraft.feeConfirmationAmount, 150)
    }

    func testResidentProfileWriteValidatorNotesRules() {
        XCTAssertNil(ResidentProfileWriteValidator.validateNotes(""))
        XCTAssertEqual(ResidentProfileWriteValidator.normalizedNotes("  Met at Ahern\nBuilder  "), "Met at Ahern\nBuilder")

        let tooLong = String(repeating: "n", count: ResidentProfileWriteValidator.maxNotesLength + 1)
        XCTAssertNotNil(ResidentProfileWriteValidator.validateNotes(tooLong))

        let nulByte = "Bad\0Note"
        XCTAssertNotNil(ResidentProfileWriteValidator.validateNotes(nulByte))
    }

    @MainActor
    func testSocialChatStoreSavesAndDeletesPicksClassifiedsAndNotes() async {
        let store = SocialChatStore()
        let gateway = MockResidentProfileGateway()
        let selfId = UUID()
        let otherId = UUID()
        store.residentProfileGateway = gateway
        store.hasActiveSession = true
        store.signedInAgentId = selfId
        store.signedInDisplayName = "Test Resident"
        store.openProfile(id: selfId, name: "Test Resident")

        let pickDraft = ResidentProfilePickDraft(
            name: "Favorite Cafe",
            description: "Great coffee",
            simName: "Ahern",
            posGlobal: ResidentGlobalPosition(x: 256_128, y: 256_128, z: 25),
            isNew: true
        )
        let savePickOutcome = await store.savePick(pickDraft)
        if case .live(let refreshed) = savePickOutcome {
            XCTAssertEqual(refreshed?.picks.count, 1)
            XCTAssertEqual(refreshed?.picks.first?.name, "Favorite Cafe")
        } else {
            XCTFail("Expected .live pick save outcome, got \(savePickOutcome)")
        }
        XCTAssertEqual(gateway.savedPicks.count, 1)
        XCTAssertEqual(store.profileTarget?.picks.first?.name, "Favorite Cafe")

        let deletePickOutcome = await store.deletePick(pickId: pickDraft.pickId)
        if case .live(let refreshed) = deletePickOutcome {
            XCTAssertEqual(refreshed?.picks.count, 0)
        } else {
            XCTFail("Expected .live pick delete outcome, got \(deletePickOutcome)")
        }
        XCTAssertEqual(gateway.deletedPickIds, [pickDraft.pickId])
        XCTAssertEqual(store.profileTarget?.picks.count, 0)

        let classifiedDraft = ResidentProfileClassifiedDraft(
            name: "Weekend Sale",
            description: "50% off furniture",
            category: ResidentClassifiedCategory.shopping.rawValue,
            maturity: .general,
            autoRenew: true,
            priceForListing: 75,
            simName: "Ahern",
            isNew: true
        )
        let saveClassifiedOutcome = await store.saveClassified(classifiedDraft)
        if case .live(let refreshed) = saveClassifiedOutcome {
            XCTAssertEqual(refreshed?.classifieds.count, 1)
            XCTAssertEqual(refreshed?.classifieds.first?.priceForListing, 75)
        } else {
            XCTFail("Expected .live classified save outcome, got \(saveClassifiedOutcome)")
        }
        XCTAssertEqual(gateway.savedClassifieds.count, 1)
        XCTAssertEqual(store.profileTarget?.classifieds.first?.name, "Weekend Sale")

        let deleteClassifiedOutcome = await store.deleteClassified(classifiedId: classifiedDraft.classifiedId)
        if case .live(let refreshed) = deleteClassifiedOutcome {
            XCTAssertEqual(refreshed?.classifieds.count, 0)
        } else {
            XCTFail("Expected .live classified delete outcome, got \(deleteClassifiedOutcome)")
        }
        XCTAssertEqual(gateway.deletedClassifiedIds, [classifiedDraft.classifiedId])
        XCTAssertEqual(store.profileTarget?.classifieds.count, 0)

        gateway.notesByAvatarId[otherId] = "Met at sandbox"
        store.openProfile(id: otherId, name: "Other Resident")
        let loadNotesOutcome = await store.loadNotes(for: otherId)
        XCTAssertEqual(loadNotesOutcome, .live("Met at sandbox"))
        XCTAssertEqual(store.profileTarget?.notes, "Met at sandbox")

        let saveNotesOutcome = await store.saveNotes("  Co-builder on Ahern  ", for: otherId)
        XCTAssertEqual(saveNotesOutcome, .live("Co-builder on Ahern"))
        XCTAssertEqual(gateway.notesByAvatarId[otherId], "Co-builder on Ahern")
        XCTAssertEqual(store.profileTarget?.notes, "Co-builder on Ahern")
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
    var nextFetchOutcome: SocialProfileGatewayOutcome<ResidentProfileDetails>?
    var fetchedIds: [UUID] = []
    var updatedDrafts: [ResidentProfileEditDraft] = []
    var savedPicks: [ResidentProfilePickDraft] = []
    var deletedPickIds: [UUID] = []
    var savedClassifieds: [ResidentProfileClassifiedDraft] = []
    var deletedClassifiedIds: [UUID] = []
    var notesByAvatarId: [UUID: String] = [:]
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
        completion(nextFetchOutcome ?? .live(nextProfile))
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
            profileUrl: draft.profileUrl.isEmpty ? nil : draft.profileUrl,
            imageId: draft.imageId,
            firstLifeImageId: draft.firstLifeImageId,
            allowPublish: draft.allowPublish
        )))
    }

    func savePick(
        agentId _: UUID,
        draft: ResidentProfilePickDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession else { return .failed("Not connected") }
        savedPicks.append(draft)
        let pick = ResidentProfilePick(
            id: draft.pickId,
            name: draft.name,
            description: draft.description,
            simName: draft.simName,
            snapshotId: draft.snapshotId,
            parcelId: draft.parcelId,
            posGlobal: draft.posGlobal
        )
        let updatedPicks = nextProfile.picks.filter { $0.id != pick.id } + [pick]
        nextProfile = ResidentProfileDetails(
            bio: nextProfile.bio,
            firstLifeBio: nextProfile.firstLifeBio,
            bornOn: nextProfile.bornOn,
            partnerId: nextProfile.partnerId,
            profileUrl: nextProfile.profileUrl,
            imageId: nextProfile.imageId,
            firstLifeImageId: nextProfile.firstLifeImageId,
            picks: updatedPicks,
            classifieds: nextProfile.classifieds,
            groups: nextProfile.groups,
            allowPublish: nextProfile.allowPublish,
            isOnline: nextProfile.isOnline,
            notes: nextProfile.notes
        )
        return .live(nextProfile)
    }

    func deletePick(
        agentId _: UUID,
        pickId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession else { return .failed("Not connected") }
        deletedPickIds.append(pickId)
        let updatedPicks = nextProfile.picks.filter { $0.id != pickId }
        nextProfile = ResidentProfileDetails(
            bio: nextProfile.bio,
            firstLifeBio: nextProfile.firstLifeBio,
            bornOn: nextProfile.bornOn,
            partnerId: nextProfile.partnerId,
            profileUrl: nextProfile.profileUrl,
            imageId: nextProfile.imageId,
            firstLifeImageId: nextProfile.firstLifeImageId,
            picks: updatedPicks,
            classifieds: nextProfile.classifieds,
            groups: nextProfile.groups,
            allowPublish: nextProfile.allowPublish,
            isOnline: nextProfile.isOnline,
            notes: nextProfile.notes
        )
        return .live(nextProfile)
    }

    func saveClassified(
        agentId _: UUID,
        draft: ResidentProfileClassifiedDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession else { return .failed("Not connected") }
        savedClassifieds.append(draft)
        let classified = ResidentProfileClassified(
            id: draft.classifiedId,
            name: draft.name,
            description: draft.description,
            simName: draft.simName,
            parcelName: draft.parcelName,
            parcelId: draft.parcelId,
            snapshotId: draft.snapshotId,
            posGlobal: draft.posGlobal,
            category: draft.category,
            classifiedFlags: draft.classifiedFlags,
            priceForListing: draft.priceForListing
        )
        let updatedClassifieds = nextProfile.classifieds.filter { $0.id != classified.id } + [classified]
        nextProfile = ResidentProfileDetails(
            bio: nextProfile.bio,
            firstLifeBio: nextProfile.firstLifeBio,
            bornOn: nextProfile.bornOn,
            partnerId: nextProfile.partnerId,
            profileUrl: nextProfile.profileUrl,
            imageId: nextProfile.imageId,
            firstLifeImageId: nextProfile.firstLifeImageId,
            picks: nextProfile.picks,
            classifieds: updatedClassifieds,
            groups: nextProfile.groups,
            allowPublish: nextProfile.allowPublish,
            isOnline: nextProfile.isOnline,
            notes: nextProfile.notes
        )
        return .live(nextProfile)
    }

    func deleteClassified(
        agentId _: UUID,
        classifiedId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession else { return .failed("Not connected") }
        deletedClassifiedIds.append(classifiedId)
        let updatedClassifieds = nextProfile.classifieds.filter { $0.id != classifiedId }
        nextProfile = ResidentProfileDetails(
            bio: nextProfile.bio,
            firstLifeBio: nextProfile.firstLifeBio,
            bornOn: nextProfile.bornOn,
            partnerId: nextProfile.partnerId,
            profileUrl: nextProfile.profileUrl,
            imageId: nextProfile.imageId,
            firstLifeImageId: nextProfile.firstLifeImageId,
            picks: nextProfile.picks,
            classifieds: updatedClassifieds,
            groups: nextProfile.groups,
            allowPublish: nextProfile.allowPublish,
            isOnline: nextProfile.isOnline,
            notes: nextProfile.notes
        )
        return .live(nextProfile)
    }

    func fetchNotes(
        avatarId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        guard hasSession else { return .failed("Not connected") }
        return .live(notesByAvatarId[avatarId] ?? "")
    }

    func updateNotes(
        avatarId: UUID,
        notes: String,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        guard hasSession else { return .failed("Not connected") }
        notesByAvatarId[avatarId] = notes
        return .live(notes)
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

private final class DeferredResidentProfileGateway: ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability = .available
    var fullFetchedIds: [UUID] = []
    var summaryFetchedIds: [UUID] = []
    var nextUpdateOutcome: SocialProfileGatewayOutcome<ResidentProfileDetails?> = .live(nil)

    private var pendingFullCompletions: [UUID: [(SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void]] = [:]
    private var pendingSummaryCompletions: [UUID: [(SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void]] = [:]

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected"))
            return
        }
        fullFetchedIds.append(id)
        pendingFullCompletions[id, default: []].append(completion)
    }

    func fetchProfileSummary(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected"))
            return
        }
        summaryFetchedIds.append(id)
        pendingSummaryCompletions[id, default: []].append(completion)
    }

    func updateOwnProfile(
        agentId _: UUID,
        draft _: ResidentProfileEditDraft,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected"))
            return
        }
        completion(nextUpdateOutcome)
    }

    func completeNextFull(for id: UUID, outcome: SocialProfileGatewayOutcome<ResidentProfileDetails>) {
        guard var completions = pendingFullCompletions[id], !completions.isEmpty else { return }
        let completion = completions.removeFirst()
        pendingFullCompletions[id] = completions
        completion(outcome)
    }

    func completeNextSummary(for id: UUID, outcome: SocialProfileGatewayOutcome<ResidentProfileDetails>) {
        guard var completions = pendingSummaryCompletions[id], !completions.isEmpty else { return }
        let completion = completions.removeFirst()
        pendingSummaryCompletions[id] = completions
        completion(outcome)
    }
}

// Session 1881: BoM sentinel snapshot/insignia ids
// mask like the null UUID (Android aaaafdc8);
// blank/invisible stay real textures.
final class Session1881SnapshotInsigniaTests: XCTestCase {
    func testPolicyMasksBomAndNullKeepsBlankInvisible() {
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(AvatarTextureSlots.bomHead))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(AvatarTextureSlots.bomUpper))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(ResidentProfile.nilUUID))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(nil))
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(AvatarTextureSlots.blankId),
            AvatarTextureSlots.blankId)
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(AvatarTextureSlots.imgInvisible),
            AvatarTextureSlots.imgInvisible)
    }

    func testProfileModelsAndDraftsMaskBom() {
        let pick = ResidentProfilePick(
            id: UUID(), name: "Home",
            snapshotId: AvatarTextureSlots.bomHead)
        XCTAssertNil(pick.snapshotId)
        let classified = ResidentProfileClassified(
            id: UUID(), name: "Shop",
            snapshotId: AvatarTextureSlots.bomUpper)
        XCTAssertNil(classified.snapshotId)
        let group = ResidentProfileGroup(
            id: UUID(), name: "Builders",
            insigniaId: AvatarTextureSlots.bomLower)
        XCTAssertNil(group.insigniaId)
        let blankGroup = ResidentProfileGroup(
            id: UUID(), name: "Builders",
            insigniaId: AvatarTextureSlots.blankId)
        XCTAssertEqual(blankGroup.insigniaId,
                       AvatarTextureSlots.blankId)
        // BoM assigned after init clears in the
        // normalized outbound drafts.
        var pickDraft = ResidentProfilePickDraft(name: "Home")
        pickDraft.snapshotId = AvatarTextureSlots.bomHead
        XCTAssertNil(ResidentProfileWriteValidator
            .normalizedPick(pickDraft)?.snapshotId)
        var classifiedDraft = ResidentProfileClassifiedDraft(
            name: "Shop")
        classifiedDraft.snapshotId = AvatarTextureSlots.bomUpper
        XCTAssertNil(ResidentProfileWriteValidator
            .normalizedClassified(classifiedDraft)?.snapshotId)
    }

    func testDirectoryAndGroupModelsMaskBom() {
        let group = GridSearchGroupResult(
            id: UUID(), name: "Builders",
            insigniaId: AvatarTextureSlots.bomHead)
        XCTAssertNil(group.insigniaId)
        XCTAssertNil(group.toModalProfile().insigniaId)
        let classified = GridSearchClassifiedResult(
            id: UUID(), name: "Shop",
            snapshotId: AvatarTextureSlots.bomUpper)
        XCTAssertNil(classified.snapshotId)
        let draft = GroupInfoEditDraft(
            insigniaId: AvatarTextureSlots.bomLower)
        XCTAssertNil(draft.insigniaId)
        if case .valid(let normalized) =
            GroupInfoEditValidation.validate(draft) {
            XCTAssertNil(normalized.insigniaId)
        } else {
            XCTFail("Expected valid group edit draft")
        }
        let parcel = GroupOwnedParcelRow(
            ownerId: UUID(), name: "North", actualArea: 1024,
            snapshotId: AvatarTextureSlots.bomHead)
        XCTAssertNil(parcel.snapshotId)
        let modal = SearchActionsPolicy.GroupModalProfile(
            name: "Builders", memberCount: 1,
            openEnrollment: true, membershipFee: 0,
            charter: "", memberTitle: "",
            insigniaId: AvatarTextureSlots.imgInvisible,
            founderId: nil)
        XCTAssertEqual(modal.insigniaId,
                       AvatarTextureSlots.imgInvisible)
    }
}

final class Session1882ProfileImageTests: XCTestCase {
    func testDetailsAndProfileMaskBomKeepInvisible() {
        let details = ResidentProfileDetails(
            imageId: AvatarTextureSlots.bomUpper,
            firstLifeImageId: AvatarTextureSlots.bomHead)
        XCTAssertNil(details.imageId)
        XCTAssertNil(details.firstLifeImageId)
        let kept = ResidentProfileDetails(
            imageId: AvatarTextureSlots.imgInvisible,
            firstLifeImageId: AvatarTextureSlots.imgInvisible)
        XCTAssertEqual(kept.imageId,
                       AvatarTextureSlots.imgInvisible)
        XCTAssertEqual(kept.firstLifeImageId,
                       AvatarTextureSlots.imgInvisible)
        let profile = ResidentProfile(
            id: UUID(), displayName: "Resident",
            isFriend: false, isOnline: nil,
            distanceMeters: nil, sharedGroups: [],
            imageId: AvatarTextureSlots.bomLower,
            firstLifeImageId: ResidentProfile.nilUUID)
        XCTAssertNil(profile.imageId)
        XCTAssertNil(profile.firstLifeImageId)
    }

    func testDraftInitAndEncodeMaskBom() {
        var draft = ResidentProfileEditDraft(
            about: "hi",
            imageId: AvatarTextureSlots.bomUpper,
            firstLifeImageId: AvatarTextureSlots.imgInvisible)
        XCTAssertNil(draft.imageId)
        XCTAssertEqual(draft.firstLifeImageId,
                       AvatarTextureSlots.imgInvisible)
        // Post-init assignment is re-masked at encode.
        draft.imageId = AvatarTextureSlots.bomHead
        let xml = AgentProfileUpdateCodec.encodeLlsdXml(draft)
        XCTAssertTrue(xml.contains(
            "<key>sl_image_id</key><uuid>"
                + "00000000-0000-0000-0000-000000000000</uuid>"))
        XCTAssertTrue(xml.contains(
            AvatarTextureSlots.imgInvisible
                .uuidString.lowercased()))
        XCTAssertFalse(xml.contains(
            AvatarTextureSlots.bomHead
                .uuidString.lowercased()))
    }
}

final class MirrorCycle1009MapDialogImageTests: XCTestCase {
    func testPolicyMasksBomAndNullKeepsBlankInvisible() {
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(AvatarTextureSlots.bomHead))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(AvatarTextureSlots.bomUpper))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(AvatarTextureSlots.bomLower))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(ResidentProfile.nilUUID))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(nil))
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(AvatarTextureSlots.blankId),
            AvatarTextureSlots.blankId)
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(AvatarTextureSlots.imgInvisible),
            AvatarTextureSlots.imgInvisible)
    }

    func testMapBlockMasksBomMapImageKeepsInvisible() {
        let masked = MapSearchTeleportPolicy.MapBlock(
            x: 1000, y: 1000, name: "Region", access: 13,
            waterHeight: 20, agents: 3,
            mapImageId: AvatarTextureSlots.bomUpper)
        XCTAssertNil(masked.mapImageId)
        let kept = MapSearchTeleportPolicy.MapBlock(
            x: 1000, y: 1000, name: "Region", access: 13,
            waterHeight: 20, agents: 3,
            mapImageId: AvatarTextureSlots.imgInvisible)
        XCTAssertEqual(kept.mapImageId,
                       AvatarTextureSlots.imgInvisible)
        let unset = MapSearchTeleportPolicy.MapBlock(
            x: 1000, y: 1000, name: "Region", access: 13,
            waterHeight: 20, agents: 3)
        XCTAssertNil(unset.mapImageId)
    }
}

final class Session1883ParcelMediaTests: XCTestCase {
    func testParcelMediaIdMasksBomAndNullKeepsBlankInvisible() {
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .parcelMediaId(AvatarTextureSlots.bomHead))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .parcelMediaId(AvatarTextureSlots.bomUpper))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .parcelMediaId(AvatarTextureSlots.bomLower))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .parcelMediaId(ResidentProfile.nilUUID))
        XCTAssertNil(CapabilityAssetSentinelPolicy
            .parcelMediaId(nil))
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .parcelMediaId(AvatarTextureSlots.blankId),
            AvatarTextureSlots.blankId)
        XCTAssertEqual(CapabilityAssetSentinelPolicy
            .parcelMediaId(AvatarTextureSlots.imgInvisible),
            AvatarTextureSlots.imgInvisible)
    }

    func testParcelSnapshotMasksBomMediaKeepsInvisible() {
        let masked = ParcelSnapshot(
            localId: 7, name: "Parcel",
            mediaId: AvatarTextureSlots.bomUpper)
        XCTAssertNil(masked.mediaId)
        let kept = ParcelSnapshot(
            localId: 7, name: "Parcel",
            mediaId: AvatarTextureSlots.imgInvisible)
        XCTAssertEqual(kept.mediaId,
                       AvatarTextureSlots.imgInvisible)
        let unset = ParcelSnapshot(localId: 7, name: "Parcel")
        XCTAssertNil(unset.mediaId)
    }

    // Mirror cycle 1078 (iOS): Android f9df9782 -- a
    // nil-id contact carries no agent identity, so no
    // Profile / IM / Sets / Alias actions are offered
    // for it; local edit/delete remain.
    func testNilIdContactHasNoAgentIdentity1078() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        XCTAssertNil(LocalContact.contactIdentityUUID(nilId))
        XCTAssertNil(
            LocalContact.contactIdentityUUID(nilId.uppercased()))
        XCTAssertNil(LocalContact.contactIdentityUUID(""))
        XCTAssertNil(LocalContact.contactIdentityUUID("  "))
        // A legacy non-UUID key is local identity only.
        XCTAssertNil(LocalContact.contactIdentityUUID("legacy-key"))
        XCTAssertTrue(LocalContact.isNilResidentUUIDString(nilId))
        XCTAssertFalse(
            LocalContact.isNilResidentUUIDString("legacy-key"))
        let real = UUID(
            uuidString: "123E4567-E89B-12D3-A456-426614174000")!
        XCTAssertEqual(
            LocalContact.contactIdentityUUID(
                "123e4567-e89b-12d3-a456-426614174000"), real)
        let partial = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertEqual(
            LocalContact.contactIdentityUUID(
                "00000000-0000-0000-0000-000000000001"), partial)
        XCTAssertNil(LocalContact.contactIdentityUUID(
            UUID(uuidString: nilId)!))
        XCTAssertEqual(LocalContact.contactIdentityUUID(real), real)
        // Host wiring: parsed id and merged rows.
        XCTAssertNil(LocalContact(
            name: "Nil", residentUUID: nilId).parsedResidentUUID)
        let merged = ContactsDirectoryMerger.merge(
            friends: [FriendRow(
                id: UUID(uuidString: nilId)!,
                name: "Nil Friend", online: true)],
            localContacts: [LocalContact(
                name: "Nil Local", residentUUID: nilId)])
        XCTAssertEqual(merged.count, 2)
        for entry in merged {
            XCTAssertNil(entry.residentId, entry.id)
        }
        // Local edit/delete stay available for the local row.
        XCTAssertNotNil(
            merged.first { !$0.isFriend }?.localContact)
    }
}
