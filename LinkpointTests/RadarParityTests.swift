import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Radar parity tests (mirror cycle 184, Android c1c850b5).
/// Every vector mirrors an Android test in the same commit:
/// WorldChatBarTest (parser), SocialTest (wire codecs + end-to-end
/// rules, here as pure-unit equivalents), and
/// MapRadarLogoAccessibilityTest (radar/map geometry). The Android
/// end-to-end FakeSim session test has no iOS equivalent yet — the
/// iOS shell has no session surface for these verbs — so the
/// session-level rules are tested here through the pure state
/// machines (TeleportHistoryState, AutoPilotEngine) instead.
final class RadarParityTests: XCTestCase {
    // MARK: - Slash parser (Android WorldChatBarTest)

    func testSlashParserLocalCoordsAndDestinations() {
        XCTAssertEqual(
            SlashCommandParser.parse("/tp 128 64 30"),
            .teleportLocalCoords(x: 128, y: 64, z: 30)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp 128, 64"),
            .teleportLocalCoords(x: 128, y: 64, z: nil)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp Ahern/128/128/25"),
            .teleportDestination(regionName: "Ahern", x: 128, y: 128, z: 25)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp secondlife://Ahern/100/200/35"),
            .teleportDestination(regionName: "Ahern", x: 100, y: 200, z: 35)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp Sandbox Island 50 60 22"),
            .teleportDestination(regionName: "Sandbox Island", x: 50, y: 60, z: 22)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp Ahern 100 200"),
            .teleportDestination(regionName: "Ahern", x: 100, y: 200, z: 25)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/tp Ahern"),
            .teleportDestination(regionName: "Ahern", x: 128, y: 128, z: 25)
        )
    }

    func testSlashParserHomeLandmarkFollowStopLookAt() {
        XCTAssertEqual(SlashCommandParser.parse("/home"), .teleportHome)
        XCTAssertEqual(SlashCommandParser.parse("/gth"), .teleportHome)
        XCTAssertEqual(SlashCommandParser.parse("/sethome"), .setHomeHere)
        XCTAssertEqual(
            SlashCommandParser.parse("/landmark"),
            .createLandmarkHere(name: nil)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/landmark Club Dock"),
            .createLandmarkHere(name: "Club Dock")
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/lm Club Dock"),
            .createLandmarkHere(name: "Club Dock")
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/follow Pal Friendly"),
            .followResident(query: "Pal Friendly")
        )
        XCTAssertEqual(SlashCommandParser.parse("/stop"), .stopAutoPilot)
        XCTAssertEqual(
            SlashCommandParser.parse("/lookat Pal"),
            .lookAtResident(query: "Pal")
        )
        // Commands are case-insensitive (Android lowercases the token).
        XCTAssertEqual(SlashCommandParser.parse("/TP 128 64 30"),
                       .teleportLocalCoords(x: 128, y: 64, z: 30))
        XCTAssertEqual(SlashCommandParser.parse("/HOME"), .teleportHome)
    }

    func testSlashParserChatRangesChannelsAndFallbacks() {
        XCTAssertEqual(
            SlashCommandParser.parse("/shout hello everyone", range: .say),
            .sendChat(message: "hello everyone", chatType: 2, channel: 0)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/whisper quiet message", range: .shout),
            .sendChat(message: "quiet message", chatType: 0, channel: 0)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/say normal say", range: .shout),
            .sendChat(message: "normal say", chatType: 1, channel: 0)
        )
        // /me is sent verbatim on channel 0 (Android's
        // parseLocalChatCommand has no /me special case).
        XCTAssertEqual(
            SlashCommandParser.parse("/me dances", range: .say),
            .sendChat(message: "/me dances", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/42 activate", range: .say),
            .sendChat(message: "activate", chatType: 1, channel: 42)
        )
        // Plain text takes the composer's range.
        XCTAssertEqual(
            SlashCommandParser.parse("hello", range: .say),
            .sendChat(message: "hello", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("hello", range: .shout),
            .sendChat(message: "hello", chatType: 2, channel: 0)
        )
        // A known command word with unexpected args falls through to
        // verbatim chat — Android's actual behaviour, pinned here.
        XCTAssertEqual(
            SlashCommandParser.parse("/home extra", range: .say),
            .sendChat(message: "/home extra", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            SlashCommandParser.parse("/frobnicate x", range: .say),
            .sendChat(message: "/frobnicate x", chatType: 1, channel: 0)
        )
    }

    func testSlashParserEmptyAndMissingArgumentsReturnNil() {
        XCTAssertNil(SlashCommandParser.parse("   "))
        XCTAssertNil(SlashCommandParser.parse("/follow"))
        XCTAssertNil(SlashCommandParser.parse("/lookat"))
        XCTAssertNil(SlashCommandParser.parse("/tp"))
        XCTAssertNil(SlashCommandParser.parse("/shout"))
        XCTAssertNil(SlashCommandParser.parse("/whisper"))
        XCTAssertNil(SlashCommandParser.parse("/say"))
        XCTAssertNil(SlashCommandParser.parse("/42"))
        XCTAssertNil(SlashCommandParser.parse("/1"))
    }

    // MARK: - Teleport history (Android SocialTest end-to-end, pure form)

    private func entry(_ name: String, _ x: Float, handle: Int64 = 1) -> TeleportHistoryEntry {
        TeleportHistoryEntry(regionName: name, regionHandle: handle, x: x, y: 128, z: 30, timestampMs: 1_700_000_000_000)
    }

    func testTeleportHistoryRecordsDepartureAndDedupes() {
        var history = TeleportHistoryState()
        XCTAssertFalse(history.canGoBack)
        history.recordDeparture(entry("Ahern", 128))
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
        // A departure within 1 m of the last one is a dedupe, not a step.
        history.recordDeparture(entry("Ahern", 128.5))
        XCTAssertEqual(history.backStack.count, 1)
        // A real move records a second step.
        history.recordDeparture(entry("Ahern", 200))
        XCTAssertEqual(history.backStack.count, 2)
    }

    func testTeleportHistoryCapsAt32() {
        var history = TeleportHistoryState()
        for i in 0 ..< 35 {
            history.recordDeparture(entry("R\(i)", Float(10 + i * 10)))
        }
        XCTAssertEqual(history.backStack.count, 32)
        // The oldest entries dropped; the newest 32 remain.
        XCTAssertEqual(history.backStack.first?.regionName, "R3")
        XCTAssertEqual(history.backStack.last?.regionName, "R34")
    }

    func testTeleportHistoryBackForwardSymmetry() {
        var history = TeleportHistoryState()
        history.recordDeparture(entry("Ahern", 128))
        history.recordDeparture(entry("Bay City", 200))
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        // Back returns to the previous spot and enables Forward.
        let back = history.stepBack(current: entry("Sandbox", 64))
        XCTAssertEqual(back?.regionName, "Bay City")
        XCTAssertTrue(history.canGoBack)
        XCTAssertTrue(history.canGoForward)

        // Back again reaches the start; Forward is now two deep.
        let back2 = history.stepBack(current: entry("Bay City", 200))
        XCTAssertEqual(back2?.regionName, "Ahern")
        XCTAssertFalse(history.canGoBack)
        XCTAssertTrue(history.canGoForward)

        // Forward re-applies the destination (recordHistory=false:
        // stepping does not push new departures).
        let forward = history.stepForward(current: entry("Ahern", 128))
        XCTAssertEqual(forward?.regionName, "Bay City")
        XCTAssertTrue(history.canGoBack)
        XCTAssertTrue(history.canGoForward)
    }

    func testTeleportHistoryStepBackOnEmptyReturnsNil() {
        var history = TeleportHistoryState()
        XCTAssertNil(history.stepBack(current: entry("Ahern", 128)))
        XCTAssertNil(history.stepForward(current: entry("Ahern", 128)))
    }

    func testTeleportHistoryNewDepartureClearsForward() {
        var history = TeleportHistoryState()
        history.recordDeparture(entry("Ahern", 128))
        history.recordDeparture(entry("Bay City", 200))
        _ = history.stepBack(current: entry("Sandbox", 64))
        XCTAssertTrue(history.canGoForward)
        history.recordDeparture(entry("Morris", 90))
        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.backStack.count, 2)
    }

    // MARK: - Auto-Pilot (Android stepAutoPilot rules, pure form)

    func testAutoPilotWalkToSteersAndArrives() {
        var engine = AutoPilotEngine()
        engine.startWalkingTo(x: 180, y: 190, z: 30, label: "Plaza", from: (128, 128, 25))
        // sqrt(52^2 + 62^2 + 5^2) = sqrt(6573) ~= 81.07.
        guard case .walkingTo(let label, let tx, let ty, let tz, _) = engine.state else {
            XCTFail("expected walkingTo, got \(engine.state)")
            return
        }
        XCTAssertEqual(label, "Plaza")
        XCTAssertEqual(tx, 180)
        XCTAssertEqual(ty, 190)
        XCTAssertEqual(tz, 30)
        XCTAssertEqual(engine.stateDistance ?? -1, 81.07, accuracy: 0.01)
        // Far away: forward, fast, flies (dz 5 > 4), climbs (dz > 2).
        let step = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
        guard case .steering(let movement, _) = step else {
            XCTFail("expected steering, got \(step)")
            return
        }
        XCTAssertEqual(movement.forward, 1)
        XCTAssertEqual(movement.up, 1)
        XCTAssertTrue(movement.fly)
        XCTAssertTrue(movement.fast)
        XCTAssertEqual(movement.yaw, Float(atan2(Double(62), Double(52))), accuracy: 0.01)
        // Within stop distance: arrived.
        var arrived = AutoPilotEngine()
        arrived.startWalkingTo(x: 180, y: 190, z: 30, label: "Plaza", from: (128, 128, 25))
        let done = arrived.step(myPosition: (179, 189, 30), bodyYaw: 0)
        XCTAssertEqual(done, .arrived(message: "Arrived at Plaza"))
        XCTAssertEqual(arrived.state, .idle)
    }

    func testAutoPilotWalkToDescendsAndWalksWhenLevel() {
        var engine = AutoPilotEngine()
        engine.startWalkingTo(x: 180, y: 190, z: 15, label: "Low", from: (128, 128, 25))
        let step = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
        guard case .steering(let movement, _) = step else {
            XCTFail("expected steering, got \(step)")
            return
        }
        XCTAssertTrue(movement.fly)
        XCTAssertEqual(movement.up, -1)
        // Level flight: no climb, no fly.
        var level = AutoPilotEngine()
        level.startWalkingTo(x: 180, y: 190, z: 25, label: "Flat", from: (128, 128, 25))
        let flat = level.step(myPosition: (128, 128, 25), bodyYaw: 0)
        guard case .steering(let flatMovement, _) = flat else {
            XCTFail("expected steering, got \(flat)")
            return
        }
        XCTAssertFalse(flatMovement.fly)
        XCTAssertEqual(flatMovement.up, 0)
    }

    func testAutoPilotFollowPausesWithinStopDistance() {
        let target = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
        var engine = AutoPilotEngine()
        XCTAssertTrue(engine.startFollowing(
            targetId: target, targetName: "Neighbor Resident",
            targetPosition: (129, 129, 25), from: (128, 128, 25)
        ))
        // Within 2.5 m: face the target, stop walking.
        let pause = engine.step(myPosition: (128, 128, 25), bodyYaw: 0, targetPosition: (129, 129, 25))
        guard case .steering(let movement, let updated) = pause else {
            XCTFail("expected steering pause, got \(pause)")
            return
        }
        XCTAssertEqual(movement.forward, 0)
        XCTAssertEqual(movement.up, 0)
        XCTAssertFalse(movement.fly)
        XCTAssertEqual(movement.yaw, Float(Double.pi / 4), accuracy: 0.01)
        // sqrt(1^2 + 1^2) ~= 1.414 m from the target.
        guard case .following(let followedId, let followedName, _) = updated else {
            XCTFail("expected following, got \(updated)")
            return
        }
        XCTAssertEqual(followedId, target)
        XCTAssertEqual(followedName, "Neighbor Resident")
        XCTAssertEqual(engine.stateDistance ?? -1, 1.414, accuracy: 0.01)
    }

    func testAutoPilotManualMovementAndTeleportCancel() {
        var engine = AutoPilotEngine()
        engine.startWalkingTo(x: 180, y: 190, z: 30, label: "Plaza", from: (128, 128, 25))
        XCTAssertNotEqual(engine.state, .idle)
        engine.noteManualMovement(forward: 1, strafe: 0, up: 0, turn: 0)
        XCTAssertEqual(engine.state, .idle)
        XCTAssertEqual(engine.step(myPosition: (128, 128, 25), bodyYaw: 0), .idle)

        engine.startWalkingTo(x: 180, y: 190, z: 30, label: "Plaza", from: (128, 128, 25))
        engine.noteTeleport()
        XCTAssertEqual(engine.state, .idle)
    }

    func testAutoPilotTargetGoneStops() {
        let target = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
        var engine = AutoPilotEngine()
        XCTAssertTrue(engine.startFollowing(
            targetId: target, targetName: "Neighbor Resident",
            targetPosition: (140, 150, 32), from: (128, 128, 25)
        ))
        let gone = engine.step(myPosition: (128, 128, 25), bodyYaw: 0, targetPosition: nil)
        XCTAssertEqual(gone, .targetGone(message: "Neighbor Resident is no longer nearby"))
        XCTAssertEqual(engine.state, .idle)
    }

    func testAutoPilotStartFollowingRequiresTarget() {
        let target = UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!
        var engine = AutoPilotEngine()
        XCTAssertFalse(engine.startFollowing(
            targetId: target, targetName: "Ghost",
            targetPosition: nil, from: (128, 128, 25)
        ))
        XCTAssertEqual(engine.state, .idle)
    }

    // MARK: - Friend rights + wire codecs (Android SocialTest)

    private let agentId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let sessionId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private let friendId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let folderId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    private let transactionId = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!

    func testFriendRightsClampAndEchoMapping() {
        XCTAssertEqual(RadarFriendRights.clamped(0xFF), 7)
        XCTAssertEqual(RadarFriendRights.clamped(5), 5)
        XCTAssertEqual(RadarFriendRights.clamped(0), 0)
        XCTAssertEqual(RadarFriendRights.online | RadarFriendRights.map | RadarFriendRights.modify, 7)

        let friend = RadarFriend(id: friendId, name: "Pal", rightsGiven: 0, rightsHas: 0)
        // Our grant echoes back as rightsGiven.
        let afterGrant = RadarFriendList.applyingChangeUserRights(
            [friend], agentId: agentId, messageAgentId: agentId,
            rights: [(friendId, 3)]
        )
        XCTAssertEqual(afterGrant[0].rightsGiven, 3)
        XCTAssertEqual(afterGrant[0].rightsHas, 0)
        // Their grant echoes back as rightsHas.
        let afterTheirs = RadarFriendList.applyingChangeUserRights(
            [friend], agentId: agentId, messageAgentId: friendId,
            rights: [(agentId, 5)]
        )
        XCTAssertEqual(afterTheirs[0].rightsGiven, 0)
        XCTAssertEqual(afterTheirs[0].rightsHas, 5)
        // A third party naming the friend updates rightsGiven.
        let stranger = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        let afterThird = RadarFriendList.applyingChangeUserRights(
            [friend], agentId: agentId, messageAgentId: stranger,
            rights: [(friendId, 1)]
        )
        XCTAssertEqual(afterThird[0].rightsGiven, 1)
    }

    func testTerminateFriendshipWireRoundTrip() {
        // TerminateFriendship (Low 300 -> 0xFFFF012C).
        XCTAssertEqual(RadarWire.terminateFriendshipId, 0xFFFF_012C)
        let msg = RadarWire.terminateFriendship(agentId: agentId, sessionId: sessionId, exFriendId: friendId)
        XCTAssertEqual(msg.id, RadarWire.terminateFriendshipId)
        var reader = RadarWireReader(msg.body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.uuid(), friendId)
        XCTAssertEqual(reader.remaining, 0)
        let decoded = RadarWire.decodeTerminateFriendship(msg.body)
        XCTAssertEqual(decoded?.agentId, agentId)
        XCTAssertEqual(decoded?.exFriendId, friendId)
    }

    func testGrantUserRightsWireLayout() {
        // GrantUserRights (Low 320 -> 0xFFFF0140).
        XCTAssertEqual(RadarWire.grantUserRightsId, 0xFFFF_0140)
        let rightsBits = RadarFriendRights.online | RadarFriendRights.map | RadarFriendRights.modify
        let msg = RadarWire.grantUserRights(agentId: agentId, sessionId: sessionId, friendId: friendId, rightsMask: rightsBits)
        XCTAssertEqual(msg.id, RadarWire.grantUserRightsId)
        var reader = RadarWireReader(msg.body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.u8(), 1)
        XCTAssertEqual(reader.uuid(), friendId)
        XCTAssertEqual(reader.s32(), Int32(rightsBits))
        XCTAssertEqual(reader.remaining, 0)
    }

    func testChangeUserRightsDecode() {
        // ChangeUserRights (Low 321 -> 0xFFFF0141).
        XCTAssertEqual(RadarWire.changeUserRightsId, 0xFFFF_0141)
        var writer = RadarWireWriter()
        writer.uuid(agentId); writer.u8(1); writer.uuid(friendId)
        writer.s32(Int32(RadarFriendRights.online | RadarFriendRights.map))
        let decoded = RadarWire.decodeChangeUserRights(Data(writer.bytes))
        XCTAssertEqual(decoded?.agentId, agentId)
        XCTAssertEqual(decoded?.rights.count, 1)
        XCTAssertEqual(decoded?.rights[0].relatedId, friendId)
        XCTAssertEqual(decoded?.rights[0].mask, 3)
    }

    func testSetStartLocationRequestWireLayout() {
        // SetStartLocationRequest (Low 324 -> 0xFFFF0144).
        XCTAssertEqual(RadarWire.setStartLocationRequestId, 0xFFFF_0144)
        let msg = RadarWire.setStartLocationRequest(
            agentId: agentId, sessionId: sessionId,
            simName: "Ahern", position: (100, 110, 25),
            lookAt: (1, 0, 0), locationId: 1
        )
        XCTAssertEqual(msg.id, RadarWire.setStartLocationRequestId)
        var reader = RadarWireReader(msg.body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.str1(), "Ahern")
        XCTAssertEqual(reader.u32(), 1)
        XCTAssertEqual(reader.f32() ?? -1, 100, accuracy: 0.01)
        XCTAssertEqual(reader.f32() ?? -1, 110, accuracy: 0.01)
        XCTAssertEqual(reader.f32() ?? -1, 25, accuracy: 0.01)
        XCTAssertEqual(reader.f32() ?? -1, 1, accuracy: 0.01)
        XCTAssertEqual(reader.f32() ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(reader.f32() ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(reader.remaining, 0)
    }

    func testCreateInventoryItemWireLayout() {
        // CreateInventoryItem (Low 305 -> 0xFFFF0131).
        XCTAssertEqual(RadarWire.createInventoryItemId, 0xFFFF_0131)
        let msg = RadarWire.createInventoryItem(
            agentId: agentId, sessionId: sessionId,
            folderId: folderId, transactionId: transactionId,
            callbackId: 7, nextOwnerMask: 0x0008_E000,
            assetType: 3, invType: 3, wearableType: 0,
            name: "Ahern (128, 128, 25)", description: "Landmark"
        )
        XCTAssertEqual(msg.id, RadarWire.createInventoryItemId)
        var reader = RadarWireReader(msg.body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.u32(), 7)
        XCTAssertEqual(reader.uuid(), folderId)
        XCTAssertEqual(reader.uuid(), transactionId)
        XCTAssertEqual(reader.u32(), 0x0008_E000)
        XCTAssertEqual(reader.u8(), 3)
        XCTAssertEqual(reader.u8(), 3)
        XCTAssertEqual(reader.u8(), 0)
        XCTAssertEqual(reader.str1(), "Ahern (128, 128, 25)")
        XCTAssertEqual(reader.str1(), "Landmark")
        XCTAssertEqual(reader.remaining, 0)
    }

    // MARK: - Teleport requests (IM dialog 26)

    func testTeleportRequestDialog26AndFreshSessionIds() {
        XCTAssertEqual(RadarTeleportRequest.dialog, 26)
        // Every request carries a fresh session UUID.
        XCTAssertNotEqual(RadarTeleportRequest.freshSessionId(), RadarTeleportRequest.freshSessionId())
        // The offer id is the IM session id when non-zero.
        let session = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
        XCTAssertEqual(RadarTeleportRequest.offerId(forSessionId: session), session)
        // A zero session id gets a fresh UUID instead.
        let zero = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        XCTAssertNotEqual(RadarTeleportRequest.offerId(forSessionId: zero), zero)
    }

    func testTeleportRequestAcceptSendsLureRefusalSendsNoPacket() {
        let offer = TeleportRequestOffer(
            id: UUID(uuidString: "88888888-8888-8888-8888-888888888888")!,
            fromName: "Neighbor Resident", text: "Please teleport me",
            fromId: friendId
        )
        XCTAssertEqual(offer.accept(), .sendLure)
        XCTAssertEqual(offer.refuse(), .noPacket)
    }

    // MARK: - Map / radar geometry (Android MapRadarLogoAccessibilityTest)

    func testTileTapToLocalCoordsCornersAndCenter() {
        // Center of tile -> (128, 128).
        let center = RadarMapGeometry.tileTapToLocalCoords(tapX: 50, tapY: 50, tileWidth: 100, tileHeight: 100)
        XCTAssertEqual(center.x, 128, accuracy: 0.01)
        XCTAssertEqual(center.y, 128, accuracy: 0.01)
        // Top-left corner clamps inside [1, 254] with North (+Y) at top.
        let topLeft = RadarMapGeometry.tileTapToLocalCoords(tapX: 0, tapY: 0, tileWidth: 100, tileHeight: 100)
        XCTAssertEqual(topLeft.x, 1, accuracy: 0.01)
        XCTAssertEqual(topLeft.y, 254, accuracy: 0.01)
        // Bottom-right corner clamps inside [1, 254] with South (-Y) at bottom.
        let bottomRight = RadarMapGeometry.tileTapToLocalCoords(tapX: 100, tapY: 100, tileWidth: 100, tileHeight: 100)
        XCTAssertEqual(bottomRight.x, 254, accuracy: 0.01)
        XCTAssertEqual(bottomRight.y, 1, accuracy: 0.01)
    }

    func testRegionHandleEncodingCrossCheck() {
        // The iOS handle must match Android's regionHandleForGrid:
        // (gridX*256 shl 32) | (gridY*256).
        let handle = RadarMapGeometry.regionHandle(gridX: 1000, gridY: 1001)
        XCTAssertEqual(handle, MinimapGeometry.regionHandle(gridX: 1000, gridY: 1001))
        XCTAssertEqual(UInt64(bitPattern: handle) >> 32, 1000 * 256)
        XCTAssertEqual(UInt64(bitPattern: handle) & 0xFFFF_FFFF, 1001 * 256)
    }

    func testRadarCanvasRoundTripAndHitTest() {
        let pos = RadarMapGeometry.regionCoordsToCanvasOffset(regionX: 64, regionY: 192, canvasWidth: 256, canvasHeight: 256)
        XCTAssertEqual(pos.x, 64, accuracy: 0.01)
        XCTAssertEqual(pos.y, 64, accuracy: 0.01) // North (+Y) maps toward top (smaller canvas Y)
        let back = RadarMapGeometry.canvasOffsetToRegionCoords(tapX: pos.x, tapY: pos.y, canvasWidth: 256, canvasHeight: 256)
        XCTAssertEqual(back.x, 64, accuracy: 0.01)
        XCTAssertEqual(back.y, 192, accuracy: 0.01)

        let near = RadarNearbyAvatar(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000a")!, name: "Near Dot", x: 64, y: 192, z: 25)
        let far = RadarNearbyAvatar(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!, name: "Far Dot", x: 200, y: 40, z: 25)
        let hit = RadarMapGeometry.hitTestAvatarOnCanvas(
            tapX: 68, tapY: 66, canvasWidth: 256, canvasHeight: 256,
            nearby: [near, far], hitRadiusPx: 20
        )
        XCTAssertEqual(hit?.id, near.id)
        let miss = RadarMapGeometry.hitTestAvatarOnCanvas(
            tapX: 128, tapY: 128, canvasWidth: 256, canvasHeight: 256,
            nearby: [near, far], hitRadiusPx: 20
        )
        XCTAssertNil(miss)
    }

    func testTeleportToAvatarPersonalSpaceOffset() {
        // Scene-precision target: 1.5 m back toward the viewer.
        let dest = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 32), myPosition: (128, 128, 25), targetIsCoarse: false
        )
        XCTAssertEqual(dest.x, 139.28, accuracy: 0.01)
        XCTAssertEqual(dest.y, 148.68, accuracy: 0.01)
        XCTAssertEqual(dest.z, 32, accuracy: 0.01)
        // Coarse target below the avatar: defect #2 fixed — uses the
        // target's coarse Z (not max(target.z, myPosition.z)) so
        // teleporting to a lower avatar doesn't drop the viewer above them.
        let coarse = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 20), myPosition: (128, 128, 25), targetIsCoarse: true
        )
        XCTAssertEqual(coarse.z, 20, accuracy: 0.01)
        // Same spot: the offset falls back to -1.5 m on X.
        let same = RadarMapGeometry.teleportToAvatarDestination(
            target: (128, 128, 25), myPosition: (128, 128, 25), targetIsCoarse: false
        )
        XCTAssertEqual(same.x, 126.5, accuracy: 0.01)
        XCTAssertEqual(same.y, 128, accuracy: 0.01)
    }

    // MARK: - Set Home / Landmark parameters

    func testSetHomeParametersDefaultsAndLookAt() {
        let params = RadarHomeLandmark.setHomeParameters(regionName: "Ahern", position: nil, bodyYaw: 0)
        XCTAssertEqual(params?.simName, "Ahern")
        XCTAssertEqual(params?.position.x ?? -1, 128, accuracy: 0.01)
        XCTAssertEqual(params?.position.y ?? -1, 128, accuracy: 0.01)
        XCTAssertEqual(params?.position.z ?? -1, 30, accuracy: 0.01)
        XCTAssertEqual(params?.lookAt.x ?? -1, 1, accuracy: 0.01)
        XCTAssertEqual(params?.lookAt.y ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(params?.lookAt.z ?? -1, 0, accuracy: 0.01)
        // Facing east (+Y at yaw pi/2): lookAt (0, 1, 0).
        let east = RadarHomeLandmark.setHomeParameters(regionName: "Ahern", position: (100, 110, 25), bodyYaw: Float(Double.pi / 2))
        XCTAssertEqual(east?.lookAt.x ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(east?.lookAt.y ?? -1, 1, accuracy: 0.01)
        // No region: no parameters (Android returns false).
        XCTAssertNil(RadarHomeLandmark.setHomeParameters(regionName: nil, position: nil, bodyYaw: 0))
        XCTAssertNil(RadarHomeLandmark.setHomeParameters(regionName: "", position: nil, bodyYaw: 0))
    }

    func testLandmarkNameFallbacks() {
        XCTAssertEqual(
            RadarHomeLandmark.landmarkName(customName: "Club Dock", parcelName: "The Pub", regionName: "Ahern", x: 128, y: 128, z: 25),
            "Club Dock"
        )
        XCTAssertEqual(
            RadarHomeLandmark.landmarkName(customName: nil, parcelName: "The Pub", regionName: "Ahern", x: 128, y: 128, z: 25),
            "The Pub, Ahern (128, 128, 25)"
        )
        XCTAssertEqual(
            RadarHomeLandmark.landmarkName(customName: nil, parcelName: nil, regionName: "Ahern", x: 128, y: 128, z: 25),
            "Ahern (128, 128, 25)"
        )
        XCTAssertEqual(
            RadarHomeLandmark.landmarkDescription(regionName: "Ahern", x: 128, y: 128, z: 25),
            "Ahern (128, 128, 25)"
        )
    }

    // MARK: - Aurora normal-transform guard (c1c850b5 GLSL rule)

    func testAuroraNormalTransformDegenerateFallsBackToPositiveZ() {
        // c1c850b5's GLSL helper: `nrmLen > 1e-5 ? rawNrm / nrmLen :
        // vec3(0, 0, 1)` — a degenerate (zero-length) transformed
        // normal falls back to +Z. The CPU-side
        // GeometryNormals.transformNormal implements the same rule
        // (transformedLength > 1e-5, else +Z); this pins the
        // c1c850b5 guard equivalence. The d6a4cc1c rename of the
        // GLSL local `nrmLen` -> `transformedLength` LANDED cycle
        // 186 (see docs/MIRROR-CYCLE-186.md).
        let zero: [Float] = [Float](repeating: 0, count: 16)
        let out = GeometryNormals.transformNormal(matrix: zero, normal: CameraVec3(x: 0, y: 0, z: 1))
        XCTAssertEqual(out.x, 0, accuracy: 1e-5)
        XCTAssertEqual(out.y, 0, accuracy: 1e-5)
        XCTAssertEqual(out.z, 1, accuracy: 1e-5)
    }
}

// MARK: - Test helpers

private extension AutoPilotEngine {
    /// The distance carried by the current state, for assertions.
    var stateDistance: Float? {
        switch state {
        case .idle: return nil
        case .walkingTo(_, _, _, _, let d): return d
        case .following(_, _, let d): return d
        }
    }
}
