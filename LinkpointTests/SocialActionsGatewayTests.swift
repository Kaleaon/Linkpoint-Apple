// SocialActionsGatewayTests.swift — Pure-Swift unit tests for
// SocialActionsGateway, ResidentMuteStore, SocialChatStore social verbs,
// incoming ChangeUserRights / TerminateFriendship packet reconciliation,
// dialog-26 TeleportRequestOffer handling, and TeleportStore radar wiring.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class MockSocialActionsGateway: SocialActionsGateway {
    var capabilityStatus: CapabilityAvailability = .available
    var supportsTeleportRequest: Bool = true

    var offeredTeleports: [(UUID, String)] = []
    var requestedTeleports: [(UUID, String)] = []
    var offeredFriendships: [(UUID, String)] = []
    var terminatedFriendships: [UUID] = []
    var grantedRights: [(UUID, Int)] = []
    var mutedAvatars: [(UUID, String)] = []
    var unmutedAvatars: [(UUID, String)] = []
    var muteListRequestCount = 0

    func offerTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        offeredTeleports.append((toId, message))
        return .succeeded(message: "Teleport offer sent.")
    }

    func requestTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        requestedTeleports.append((toId, message))
        return .succeeded(message: "Teleport request sent.")
    }

    func offerFriendship(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        offeredFriendships.append((toId, message))
        return .succeeded(message: "Friend request sent.")
    }

    func terminateFriendship(friendId: UUID, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        terminatedFriendships.append(friendId)
        return .succeeded(message: "Friend removed.")
    }

    func grantUserRights(friendId: UUID, rightsMask: Int, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        grantedRights.append((friendId, rightsMask))
        return .succeeded(message: "Friend permissions updated.")
    }

    func muteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        mutedAvatars.append((agentId, name))
        return .succeeded(message: "Muted \(name).")
    }

    func unmuteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        guard hasSession else { return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason) }
        unmutedAvatars.append((agentId, name))
        return .succeeded(message: "Unmuted \(name).")
    }

    func requestMuteList(hasSession: Bool) {
        if hasSession { muteListRequestCount += 1 }
    }
}

@MainActor
final class SocialActionsGatewayTests: XCTestCase {
    private func makeIsolatedDefaults(suite: String = UUID().uuidString) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testGatewayRoutingAndPermissionClamping() {
        let suite = "social-gateway-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let mock = MockSocialActionsGateway()
        store.socialActionsGateway = mock

        let selfId = UUID()
        let friendId = UUID()

        // Disconnected state returns honest .disconnected
        let offlineOffer = store.offerTeleport(toId: friendId, name: "Alice")
        XCTAssertEqual(offlineOffer, .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason))
        XCTAssertTrue(mock.offeredTeleports.isEmpty)

        // Connect session
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: selfId.uuidString, displayName: "Tester")
        XCTAssertEqual(mock.muteListRequestCount, 1)

        // Self-target rejection
        let selfOffer = store.offerTeleport(toId: selfId, name: "Tester")
        XCTAssertFalse(selfOffer.isSuccess)
        if case .rejected = selfOffer { } else { XCTFail("Expected .rejected for self teleport offer") }

        // Offer Teleport
        let tpOffer = store.offerTeleport(toId: friendId, name: "Alice", message: "Come visit")
        XCTAssertTrue(tpOffer.isSuccess)
        XCTAssertEqual(mock.offeredTeleports.count, 1)
        XCTAssertEqual(mock.offeredTeleports.first?.0, friendId)
        XCTAssertEqual(mock.offeredTeleports.first?.1, "Come visit")

        // Request Teleport (dialog 26)
        let tpReq = store.requestTeleport(toId: friendId, name: "Alice", message: "TP me?")
        XCTAssertTrue(tpReq.isSuccess)
        XCTAssertEqual(mock.requestedTeleports.count, 1)
        XCTAssertEqual(mock.requestedTeleports.first?.0, friendId)

        // Offer Friendship
        let addFriend = store.offerFriendship(toId: friendId, name: "Alice")
        XCTAssertTrue(addFriend.isSuccess)
        XCTAssertEqual(mock.offeredFriendships.count, 1)

        // Grant User Rights clamps out-of-range bits to RadarFriendRights.all (0x7)
        let rawMask = 0xFF
        let grantRes = store.grantUserRights(friendId: friendId, rightsMask: rawMask)
        XCTAssertTrue(grantRes.isSuccess)
        XCTAssertEqual(mock.grantedRights.count, 1)
        XCTAssertEqual(mock.grantedRights.first?.1, RadarFriendRights.all)

        // Terminate Friendship removes friend locally and calls gateway
        store.applyFriends([FriendRow(id: friendId, name: "Alice", online: true, rightsGiven: 3, rightsHas: 1)])
        XCTAssertTrue(store.isFriend(friendId))

        let removeRes = store.terminateFriendship(friendId: friendId, name: "Alice")
        XCTAssertTrue(removeRes.isSuccess)
        XCTAssertEqual(mock.terminatedFriendships, [friendId])
        XCTAssertFalse(store.isFriend(friendId))

        defaults.removePersistentDomain(forName: suite)
    }

    func testIncomingChangeUserRightsAndTerminateFriendshipPackets() {
        let suite = "social-packets-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let me = UUID()
        let sessionId = UUID()
        let friendId = UUID()

        store.bindSession(gridKey: "agni", name: "Me Resident", agentId: me.uuidString, displayName: "Me")
        store.applyFriends([
            FriendRow(id: friendId, name: "Bob", online: true, rightsGiven: 1, rightsHas: 1),
        ])

        // Build Low 321 ChangeUserRights packet where we granted Online | Map | Modify (7)
        var writer = RadarWireWriter()
        writer.uuid(me)
        writer.u8(1)
        writer.uuid(friendId)
        writer.s32(Int32(RadarFriendRights.online | RadarFriendRights.map | RadarFriendRights.modify))
        let appliedRights = store.applyChangeUserRightsPacket(Data(writer.bytes))
        XCTAssertTrue(appliedRights)
        XCTAssertEqual(store.friendRightsGiven(for: friendId), RadarFriendRights.all)
        XCTAssertEqual(store.friendRightsHas(for: friendId), RadarFriendRights.online)

        // Incoming ChangeUserRights from friend updates rightsHas without clobbering rightsGiven
        var friendWriter = RadarWireWriter()
        friendWriter.uuid(friendId)
        friendWriter.u8(1)
        friendWriter.uuid(me)
        friendWriter.s32(Int32(RadarFriendRights.online | RadarFriendRights.map | RadarFriendRights.modify | 0x40))
        let appliedReceivedRights = store.applyChangeUserRightsPacket(Data(friendWriter.bytes))
        XCTAssertTrue(appliedReceivedRights)
        XCTAssertEqual(store.friendRightsHas(for: friendId), RadarFriendRights.all)
        XCTAssertEqual(store.friendRightsGiven(for: friendId), RadarFriendRights.all)
        XCTAssertEqual(store.friendRightsHas(for: UUID()), 0)

        // Build Low 300 TerminateFriendship packet
        let termMsg = RadarWire.terminateFriendship(agentId: me, sessionId: sessionId, exFriendId: friendId)
        let appliedTerm = store.applyTerminateFriendshipPacket(termMsg.body)
        XCTAssertTrue(appliedTerm)
        XCTAssertFalse(store.isFriend(friendId))

        defaults.removePersistentDomain(forName: suite)
    }

    func testMutePersistenceFilteringAndVoiceSync() {
        let suite = "social-mute-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let grieferId = UUID()
        let friendlyId = UUID()
        let selfId = UUID()

        let store1 = SocialChatStore(muteDefaults: defaults)
        let mock1 = MockSocialActionsGateway()
        store1.socialActionsGateway = mock1

        var voiceMuteCalls: [(UUID, Bool)] = []
        store1.onSetVoicePeerMuted = { id, muted in
            voiceMuteCalls.append((id, muted))
        }
        store1.bindSession(gridKey: "agni", name: "User One", agentId: selfId.uuidString, displayName: "User One")

        // Mute griefer
        let muteResult = store1.muteResident(agentId: grieferId, name: "Griefer", nowMs: 1_000)
        XCTAssertTrue(muteResult.isSuccess)
        XCTAssertTrue(store1.isResidentMuted(grieferId))
        XCTAssertEqual(mock1.mutedAvatars.count, 1)
        XCTAssertEqual(voiceMuteCalls.last?.0, grieferId)
        XCTAssertEqual(voiceMuteCalls.last?.1, true)

        // Local chat filtering suppresses muted avatar, keeps friendly + system + outgoing
        let chatRows = [
            LocalChatEntry(id: 1, kind: .local, fromId: grieferId, fromName: "Griefer", text: "spam", outgoing: false, timestampMs: 10, history: false, isMention: false),
            LocalChatEntry(id: 2, kind: .local, fromId: friendlyId, fromName: "Friend", text: "hello", outgoing: false, timestampMs: 20, history: false, isMention: false),
            LocalChatEntry(id: 3, kind: .system, fromId: nil, fromName: "Second Life", text: "notice", outgoing: false, timestampMs: 30, history: false, isMention: false),
        ]
        store1.applyLocalChatEntries(chatRows)
        XCTAssertEqual(store1.localChatEntries.map(\.id), [2, 3])

        // Reconnect with a fresh SocialChatStore backed by the same defaults: mute persists!
        let store2 = SocialChatStore(muteDefaults: defaults)
        let mock2 = MockSocialActionsGateway()
        store2.socialActionsGateway = mock2
        var reconnectVoiceMutes: [(UUID, Bool)] = []
        store2.onSetVoicePeerMuted = { id, muted in
            reconnectVoiceMutes.append((id, muted))
        }
        store2.bindSession(gridKey: "agni", name: "User One", agentId: selfId.uuidString, displayName: "User One")
        XCTAssertTrue(store2.isResidentMuted(grieferId))
        XCTAssertEqual(reconnectVoiceMutes.count, 1)
        XCTAssertEqual(reconnectVoiceMutes.first?.0, grieferId)
        XCTAssertEqual(reconnectVoiceMutes.first?.1, true)

        // Unmute clears mute and unmutes voice
        let unmuteRes = store2.unmuteResident(agentId: grieferId, name: "Griefer")
        XCTAssertTrue(unmuteRes.isSuccess)
        XCTAssertFalse(store2.isResidentMuted(grieferId))
        XCTAssertEqual(reconnectVoiceMutes.last?.0, grieferId)
        XCTAssertEqual(reconnectVoiceMutes.last?.1, false)

        defaults.removePersistentDomain(forName: suite)
    }

    func testDialog26TeleportRequestPendingOfferAcceptAndDecline() {
        let suite = "social-tp-req-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let mock = MockSocialActionsGateway()
        store.socialActionsGateway = mock

        let selfId = UUID()
        let requesterId = UUID()
        store.bindSession(gridKey: "agni", name: "Host", agentId: selfId.uuidString, displayName: "Host")

        // Accept sends StartLure via offerTeleport and removes offer
        let offer1 = TeleportRequestOffer(
            id: RadarTeleportRequest.freshSessionId(),
            fromName: "Guest One",
            text: "Please TP me",
            fromId: requesterId
        )
        store.receiveTeleportRequest(offer1, nowMs: 5_000)
        XCTAssertEqual(store.pendingOffers.count, 1)
        XCTAssertEqual(store.pendingOffers.first?.badgeTitle, "Teleport Request")
        XCTAssertEqual(store.pendingOffers.first?.acceptLabel, "Offer Teleport")

        if let pending = store.pendingOffers.first {
            store.acceptPendingOffer(pending)
        }
        XCTAssertTrue(store.pendingOffers.isEmpty)
        XCTAssertEqual(mock.offeredTeleports.count, 1)
        XCTAssertEqual(mock.offeredTeleports.first?.0, requesterId)

        // Decline sends NO packet and removes offer
        let offer2 = TeleportRequestOffer(
            id: RadarTeleportRequest.freshSessionId(),
            fromName: "Guest Two",
            text: "Can I come?",
            fromId: UUID()
        )
        store.receiveTeleportRequest(offer2, nowMs: 6_000)
        XCTAssertEqual(store.pendingOffers.count, 1)
        if let pending = store.pendingOffers.first {
            store.declinePendingOffer(pending)
        }
        XCTAssertTrue(store.pendingOffers.isEmpty)
        XCTAssertEqual(mock.offeredTeleports.count, 1, "Declining a teleport request must send no packet")

        defaults.removePersistentDomain(forName: suite)
    }

    func testTeleportStoreRadarAvailabilityEnablesProfileAndMute() {
        let teleportStore = TeleportStore()
        let avatarId = UUID()
        let marker = MinimapMarker(
            id: avatarId.uuidString,
            name: "Nearby Pal",
            kind: .other,
            x: 130,
            y: 132,
            z: 25,
            distanceMetres: 5,
            altitudeMark: .none,
            isLeader: false
        )
        let resident = RadarResident(marker: marker)
        let availability = teleportStore.radarActionAvailability(
            for: resident,
            isConnected: true,
            movementAutoPilotState: .idle
        )
        XCTAssertTrue(availability.profileLookupSupported)
        XCTAssertTrue(availability.avatarMuteSupported)
        XCTAssertTrue(availability.isEnabled(RadarActionKind.profile))
        XCTAssertTrue(availability.isEnabled(RadarActionKind.mute))

        var profileCalledFor: UUID?
        teleportStore.onRequestResidentProfile = { id, _ in
            profileCalledFor = id
            return .requestedProfile(agentId: id)
        }
        let profileResult = teleportStore.requestResidentProfile(
            isConnected: true,
            agentId: avatarId,
            name: "Nearby Pal"
        )
        XCTAssertEqual(profileResult, .requestedProfile(agentId: avatarId))
        XCTAssertEqual(profileCalledFor, avatarId)

        var muteCalledFor: UUID?
        teleportStore.onMuteAvatar = { id, _ in
            muteCalledFor = id
            return .mutedAvatar(agentId: id)
        }
        let muteResult = teleportStore.muteAvatar(
            isConnected: true,
            agentId: avatarId,
            name: "Nearby Pal"
        )
        XCTAssertEqual(muteResult, .mutedAvatar(agentId: avatarId))
        XCTAssertEqual(muteCalledFor, avatarId)
    }

    func testDestructiveSocialConfirmationSpecs() {
        let id = UUID()
        let removeSpec = SocialDestructiveConfirmationPolicy.spec(for: .removeFriend(id: id, name: "Alice"))
        XCTAssertEqual(removeSpec.title, "Remove Friend?")
        XCTAssertEqual(removeSpec.confirmAccessibilityId, "social_remove_friend_confirm")
        XCTAssertTrue(removeSpec.message.contains("Alice"))

        let muteSpec = SocialDestructiveConfirmationPolicy.spec(for: .muteResident(id: id, name: "Griefer"))
        XCTAssertEqual(muteSpec.title, "Mute Griefer?")
        XCTAssertEqual(muteSpec.confirmAccessibilityId, "social_mute_resident_confirm")
        XCTAssertTrue(muteSpec.message.contains("Griefer"))

        let modifySpec = SocialDestructiveConfirmationPolicy.spec(for: .grantModifyObjects(id: id, name: "Alice"))
        XCTAssertEqual(modifySpec.title, "Allow Object Modification?")
        XCTAssertEqual(modifySpec.confirmLabel, "Grant Permission")
        XCTAssertEqual(modifySpec.confirmAccessibilityId, "social_grant_modify_objects_confirm")
        XCTAssertEqual(
            modifySpec.message,
            "Allows Alice to edit, delete, or take your objects in-world. This permission takes effect on the grid immediately."
        )

        let blankModifySpec = SocialDestructiveConfirmationPolicy.spec(for: .grantModifyObjects(id: id, name: "   "))
        XCTAssertEqual(
            blankModifySpec.message,
            "Allows this resident to edit, delete, or take your objects in-world. This permission takes effect on the grid immediately."
        )
    }

    func testOutgoingRequestTeleportRoutingAndCapabilityGating() {
        let suite = "social-tp-gating-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let selfId = UUID()
        let targetId = UUID()

        // Default PendingBaseSocialActionsGateway reports unsupported and gates UI controls.
        XCTAssertFalse(store.supportsTeleportRequest)
        XCTAssertFalse(store.canRequestTeleport)
        let offlineFallback = store.requestTeleport(toId: targetId, name: "Alice")
        XCTAssertEqual(offlineFallback, .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason))

        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: selfId.uuidString, displayName: "Tester")
        XCTAssertFalse(store.supportsTeleportRequest)
        XCTAssertFalse(store.canRequestTeleport)
        let unsupportedResult = store.requestTeleport(toId: targetId, name: "Alice")
        XCTAssertEqual(unsupportedResult, .unsupported(reason: PendingBaseSocialActionsGateway.unsupportedReason))

        // Gateway with supportsTeleportRequest == false keeps canRequestTeleport false even when connected.
        let mock = MockSocialActionsGateway()
        mock.supportsTeleportRequest = false
        store.socialActionsGateway = mock
        XCTAssertFalse(store.supportsTeleportRequest)
        XCTAssertFalse(store.canRequestTeleport)

        // Enabling runtime support unlocks canRequestTeleport while connected.
        mock.supportsTeleportRequest = true
        XCTAssertTrue(store.supportsTeleportRequest)
        XCTAssertTrue(store.canRequestTeleport)

        // Self-target is rejected before reaching the gateway.
        let selfRequest = store.requestTeleport(toId: selfId, name: "Tester")
        if case .rejected = selfRequest { } else { XCTFail("Expected .rejected for self teleport request") }
        XCTAssertTrue(mock.requestedTeleports.isEmpty)

        // Connected request routes through the gateway with the provided message.
        let sent = store.requestTeleport(toId: targetId, name: "Alice", message: "Can you TP me?")
        XCTAssertTrue(sent.isSuccess)
        XCTAssertEqual(mock.requestedTeleports.count, 1)
        XCTAssertEqual(mock.requestedTeleports.first?.0, targetId)
        XCTAssertEqual(mock.requestedTeleports.first?.1, "Can you TP me?")

        defaults.removePersistentDomain(forName: suite)
    }

    func testCoreTeleportRequestOfferAcceptAndDeclineSyncWithSession() {
        let suite = "social-tp-core-sync-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let mock = MockSocialActionsGateway()
        store.socialActionsGateway = mock

        var acceptedCoreOffers: [PendingOfferRow] = []
        var declinedCoreOffers: [PendingOfferRow] = []
        store.onAcceptPendingOffer = { offer in
            acceptedCoreOffers.append(offer)
        }
        store.onDeclinePendingOffer = { offer in
            declinedCoreOffers.append(offer)
        }

        let selfId = UUID()
        let guestOneId = UUID()
        let guestTwoId = UUID()
        store.bindSession(gridKey: "agni", name: "Host", agentId: selfId.uuidString, displayName: "Host")

        let offer1 = PendingOfferRow.teleportRequest(
            id: RadarTeleportRequest.freshSessionId(),
            fromId: guestOneId,
            fromName: "Guest One",
            text: "Please TP me"
        )
        let offer2 = PendingOfferRow.teleportRequest(
            id: RadarTeleportRequest.freshSessionId(),
            fromId: guestTwoId,
            fromName: "Guest Two",
            text: "Can I join?"
        )
        store.applyPendingOffers([offer1, offer2])
        XCTAssertEqual(store.pendingOffers.count, 2)

        // Accepting a core teleport request notifies session.acceptOffer once without double-sending via gateway.
        store.acceptPendingOffer(offer1)
        XCTAssertEqual(acceptedCoreOffers, [offer1])
        XCTAssertTrue(mock.offeredTeleports.isEmpty, "Core session.acceptOffer owns sending StartLure")
        XCTAssertEqual(store.pendingOffers, [offer2])

        // Declining a core teleport request notifies session.declineOffer (clears session.offers) and sends no lure.
        store.declinePendingOffer(offer2)
        XCTAssertEqual(declinedCoreOffers, [offer2])
        XCTAssertTrue(mock.offeredTeleports.isEmpty, "Declining a dialog-26 request must send no wire packet")
        XCTAssertTrue(store.pendingOffers.isEmpty)

        defaults.removePersistentDomain(forName: suite)
    }

    func testTeleportRequestMutedSenderFilteringAndBusyAutoDecline() {
        let suite = "social-tp-mute-busy-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        let mock = MockSocialActionsGateway()
        store.socialActionsGateway = mock

        let selfId = UUID()
        let mutedId = UUID()
        let allowedId = UUID()
        store.bindSession(gridKey: "agni", name: "Host", agentId: selfId.uuidString, displayName: "Host")
        _ = store.muteResident(agentId: mutedId, name: "Spammer", nowMs: 1_000)

        let mutedByIdOffer = PendingOfferRow.teleportRequest(
            id: RadarTeleportRequest.freshSessionId(),
            fromId: mutedId,
            fromName: "Other Name",
            text: "TP me"
        )
        let mutedByNameOffer = PendingOfferRow.teleportRequest(
            id: RadarTeleportRequest.freshSessionId(),
            fromId: UUID(),
            fromName: "Spammer",
            text: "TP me too"
        )
        let allowedOffer = PendingOfferRow.teleportRequest(
            id: RadarTeleportRequest.freshSessionId(),
            fromId: allowedId,
            fromName: "Friendly Guest",
            text: "May I join?"
        )

        store.applyPendingOffers([mutedByIdOffer, mutedByNameOffer, allowedOffer])
        XCTAssertEqual(store.pendingOffers, [allowedOffer])

        // Busy auto-decline suppresses incoming teleport requests and records a dismissed notification.
        store.applyPendingOffers([])
        store.setPresenceStatus(.busy)
        let busyOffer = TeleportRequestOffer(
            id: RadarTeleportRequest.freshSessionId(),
            fromName: "Friendly Guest",
            text: "Are you free?",
            fromId: allowedId
        )
        store.receiveTeleportRequest(busyOffer, nowMs: 2_000)
        XCTAssertTrue(store.pendingOffers.isEmpty)
        let busyNotice = store.notifications.first { $0.referenceId == busyOffer.id.uuidString }
        XCTAssertEqual(busyNotice?.status, .dismissed)
        XCTAssertEqual(busyNotice?.resolutionSummary, "Auto-declined (Busy)")

        defaults.removePersistentDomain(forName: suite)
    }

    func testOverheadChatHostFeedWatermarkAndMutePurge() {
        let suite = "social-bubble-feed-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        let store = SocialChatStore(muteDefaults: defaults)
        store.socialActionsGateway = MockSocialActionsGateway()
        store.bindSession(
            gridKey: "agni", name: "User One",
            agentId: UUID().uuidString,
            displayName: "User One"
        )
        let speaker = UUID()
        let other = UUID()
        var fed: [Int64] = []
        var purgeCount = 0
        store.onLiveLocalChatEntry = { fed.append($0.id) }
        store.onMuteFiltersReapplied = { purgeCount += 1 }
        func row(
            _ id: Int64, _ kind: LocalChatKind = .local,
            from: UUID? = nil, history: Bool = false,
            chatType: Int = 1
        ) -> LocalChatEntry {
            LocalChatEntry(
                id: id, kind: kind, fromId: from,
                fromName: "Speaker", text: "hi",
                outgoing: false, timestampMs: id * 10,
                history: history, isMention: false,
                chatType: chatType
            )
        }
        // History, system, and speaker-less rows never
        // feed; live local/object rows feed once even
        // under full-list republication.
        let first = [
            row(1, from: speaker, history: true),
            row(2, .system),
            row(3),
            row(4, from: speaker, chatType: 0),
            row(5, .objectIm, from: other, chatType: 2),
        ]
        store.applyLocalChatEntries(first)
        XCTAssertEqual(fed, [4, 5])
        store.applyLocalChatEntries(first)
        XCTAssertEqual(fed, [4, 5])
        store.applyLocalChatEntries(
            first + [row(6, from: speaker)]
        )
        XCTAssertEqual(fed, [4, 5, 6])
        // A restarted id stream (new session) resets
        // the watermark instead of swallowing rows.
        store.applyLocalChatEntries([row(1, from: speaker)])
        XCTAssertEqual(fed, [4, 5, 6, 1])
        // Muting reapplies filters and signals the
        // host to purge recorded bubbles; muted rows
        // stop feeding.
        let before = purgeCount
        _ = store.muteResident(
            agentId: speaker, name: "Speaker",
            nowMs: 1_000
        )
        XCTAssertGreaterThan(purgeCount, before)
        store.applyLocalChatEntries([
            row(2, from: speaker), row(3, from: other),
        ])
        XCTAssertEqual(fed, [4, 5, 6, 1, 3])
        defaults.removePersistentDomain(forName: suite)
    }
}

// Mirror cycle 941: ownerId provenance on local
// chat rows (c940-staged recipe, shell hops).
final class OwnerIdProvenance941Tests: XCTestCase {
    private func row(
        kind: LocalChatKind = .objectIm,
        from: UUID?,
        owner: UUID? = nil
    ) -> LocalChatEntry {
        LocalChatEntry(
            id: 1, kind: kind, fromId: from,
            fromName: "Object", text: "hi",
            outgoing: false, timestampMs: 10,
            history: false, isMention: false,
            chatType: 1, ownerId: owner
        )
    }

    func testObjectRowKeepsWireOwner() {
        let object = UUID()
        let owner = UUID()
        let entry = row(from: object, owner: owner)
        XCTAssertEqual(entry.ownerId, owner)
        XCTAssertNotEqual(entry.ownerId, object)
    }

    func testAbsentOwnerStaysNilNotSpeaker() {
        let speaker = UUID()
        XCTAssertNil(row(from: speaker).ownerId)
        XCTAssertNil(
            row(kind: .local, from: speaker).ownerId
        )
    }

    func testZeroUuidOwnerIsAbsent() {
        let zero = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"
        )
        XCTAssertNotNil(zero)
        XCTAssertNil(row(from: UUID(), owner: zero).ownerId)
    }

    func testAvatarRowKeepsWireOwnerWhenCarried() {
        let owner = UUID()
        XCTAssertEqual(
            row(kind: .local, from: UUID(), owner: owner)
                .ownerId,
            owner
        )
    }

    func testNilUUIDIsNoResidentMuteIdentity1080() throws {
        let suite = "social-mute-nil-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let nilId = try XCTUnwrap(UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"))
        let partial = try XCTUnwrap(UUID(
            uuidString: "00000000-0000-0000-0000-000000000001"))
        let real = UUID()
        let store = ResidentMuteStore(defaults: defaults)
        store.bindAccount(gridKey: "agni", avatarName: "Alice")
        _ = store.mute(agentId: nilId, name: "", nowMs: 1)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(store.isMuted(agentId: nilId))
        _ = store.mute(agentId: partial, name: "Partial", nowMs: 2)
        _ = store.mute(agentId: real, name: "Real", nowMs: 3)
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertTrue(store.isMuted(agentId: partial))
        let merged = store.reconcileFromGrid([
            MutedResidentRecord(id: nilId, name: "", mutedAtMs: 4),
            MutedResidentRecord(id: real, name: "Real", mutedAtMs: 5),
        ])
        XCTAssertEqual(merged.map(\.id), [real])
        // Legacy persisted nil entry is dropped on load.
        let legacy = try JSONEncoder().encode([
            MutedResidentRecord(id: nilId, name: "", mutedAtMs: 6),
            MutedResidentRecord(id: real, name: "Real", mutedAtMs: 7),
        ])
        defaults.set(
            legacy,
            forKey: "linkpoint.muted_residents.v1.agni.alice")
        let reloaded = ResidentMuteStore(defaults: defaults)
        reloaded.bindAccount(gridKey: "agni", avatarName: "Alice")
        XCTAssertEqual(reloaded.entries.map(\.id), [real])
        XCTAssertFalse(reloaded.isMuted(agentId: nilId))
    }
}
