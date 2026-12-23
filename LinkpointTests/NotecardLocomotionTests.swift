import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 354 — `NotecardEncoder` byte vectors + locomotion
/// snapshot feed vectors.
///
/// Depends on staged cycle 339 (a) (`ClientAo.swift`:
/// `ClientAoLocomotionState` / `detectSlot()`) and staged cycle 338
/// (`VirtualTouchJoystick.swift`'s `WorldInput.swift` patch for
/// `axes.runDetent` — the feed tests read `runDetent` only as a
/// parameter, never from `WorldInputAxes`, so they compile even
/// before 338 lands; the `ClientAoSessionAdapter` patch in the landing note is the
/// piece that needs `axes.runDetent`). Land 338, then 339, then 354.
///
/// Encode expectations are the Kotlin bytes verbatim
/// (`PresenceAndAo.kt` :437–453, blob `983ef37b…`): header
/// `Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount
/// 0\n}\nText length <bytes>\n`, body, footer `\n}\n`. `Text length`
/// counts UTF-8 BYTES. The Android test body
/// ("Welcome to Linkpoint!…", `PresenceAndAoTest.kt` :147–153) is
/// 79 characters / 84 bytes — pinned here as length 84.
final class NotecardLocomotionTests: XCTestCase {
    // MARK: - Test-only envelope parser (NOT a production decode)

    /// Parses `Text length N`, slices exactly N bytes, and checks the
    /// `\n}\n` footer. Test-only: the production decode is Android's
    /// `NotecardParser.extractBodyText`, not ported this cycle (D354.5).
    private enum NotecardTestEnvelope {
        static func parse(_ data: Data) -> (declaredLength: Int, body: String)? {
            let marker = Data("Text length ".utf8)
            guard let markerRange = data.range(of: marker) else { return nil }
            var idx = markerRange.upperBound
            var digits = Data()
            while idx < data.endIndex, (48 ... 57).contains(data[idx]) {
                digits.append(data[idx])
                idx += 1
            }
            guard let n = Int(String(decoding: digits, as: UTF8.self)),
                  idx < data.endIndex, data[idx] == 0x0A else { return nil }
            let bodyStart = idx + 1
            guard bodyStart + n <= data.endIndex else { return nil }
            let bodyData = data[bodyStart ..< (bodyStart + n)]
            guard data[(bodyStart + n)...] == Data("\n}\n".utf8) else { return nil }
            guard let body = String(data: bodyData, encoding: .utf8) else { return nil }
            return (n, body)
        }
    }

    private func header(_ length: Int) -> Data {
        Data("Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount 0\n}\nText length \(length)\n".utf8)
    }

    // MARK: - Encode: exact bytes

    func testEmptyEncodesExactEnvelope() {
        let encoded = NotecardEncoder.encodeLindenTextV2("")
        // Header (76 bytes for a 1-digit length) + 0 body + footer (3).
        XCTAssertEqual(encoded.count, 79)
        XCTAssertEqual(encoded, header(0) + Data("\n}\n".utf8))
    }

    func testHelloEncodesExactBytes() {
        let encoded = NotecardEncoder.encodeLindenTextV2("Hello")
        XCTAssertEqual(encoded, header(5) + Data("Hello".utf8) + Data("\n}\n".utf8))
        XCTAssertEqual(encoded.count, 84)
    }

    func testCrlfNormalizesToLf() {
        let encoded = NotecardEncoder.encodeLindenTextV2("a\r\nb")
        XCTAssertEqual(encoded, header(3) + Data("a\nb".utf8) + Data("\n}\n".utf8))
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.body, "a\nb")
    }

    func testLoneCrNormalizesToLf() {
        let encoded = NotecardEncoder.encodeLindenTextV2("a\rb")
        XCTAssertEqual(encoded, header(3) + Data("a\nb".utf8) + Data("\n}\n".utf8))
    }

    func testDoubleCrLfEdgeMatchesKotlinReplaceOrder() {
        // Kotlin: replace("\r\n", "\n") then replace("\r", "\n"):
        // "\r\r\n" -> "\r\n" -> "\n\n". Swift must do the same.
        let encoded = NotecardEncoder.encodeLindenTextV2("a\r\r\nb")
        XCTAssertEqual(encoded, header(4) + Data("a\n\nb".utf8) + Data("\n}\n".utf8))
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.body, "a\n\nb")
    }

    func testAndroidTestBodyByteCount84() {
        let body = "Welcome to Linkpoint!\nLine 2 — café & 3D worlds ✨\nsecondlife://Ahern/128/128/25"
        XCTAssertEqual(body.count, 79) // characters, NOT the length field
        let encoded = NotecardEncoder.encodeLindenTextV2(body)
        let parsed = NotecardTestEnvelope.parse(encoded)
        XCTAssertEqual(parsed?.declaredLength, 84) // UTF-8 BYTES
        XCTAssertEqual(parsed?.body, body)
        XCTAssertEqual(encoded.count, 77 + 84 + 3) // header (2-digit length) + body + footer
    }

    func testMoonEmojiCountsFourBytes() {
        let encoded = NotecardEncoder.encodeLindenTextV2("🌙")
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.declaredLength, 4)
        XCTAssertEqual(encoded.count, 76 + 4 + 3)
    }

    func testHeaderAndFooterAreAscii() {
        let encoded = NotecardEncoder.encodeLindenTextV2("café ✨")
        let parsed = NotecardTestEnvelope.parse(encoded)
        XCTAssertEqual(parsed?.declaredLength, 9) // 6 chars, 9 bytes
        // Every byte outside the body is ASCII (< 128).
        let bodyStart = 76
        let body = encoded[bodyStart ..< (bodyStart + 9)]
        XCTAssertEqual(String(data: body, encoding: .utf8), "café ✨")
        XCTAssertTrue(encoded[..<bodyStart].allSatisfy { $0 < 128 })
        XCTAssertTrue(encoded[(bodyStart + 9)...].allSatisfy { $0 < 128 })
    }

    func testRoundTripPreservesBody() {
        let body = "Line one\nLine two\n\tTabbed — café ✨\n"
        let encoded = NotecardEncoder.encodeLindenTextV2(body)
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.body, body)
    }

    func testNoCarriageReturnSurvives() {
        let encoded = NotecardEncoder.encodeLindenTextV2("a\r\nb\rc\r\nd")
        XCTAssertFalse(encoded.contains(0x0D))
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.body, "a\nb\nc\nd")
    }

    func testTextLengthCountsBytesNotCharacters() {
        // "café ✨" is 6 characters but 9 UTF-8 bytes.
        let encoded = NotecardEncoder.encodeLindenTextV2("café ✨")
        XCTAssertEqual(NotecardTestEnvelope.parse(encoded)?.declaredLength, 9)
    }

    // MARK: - detectSlot matrix (staged-339 ClientAoLocomotionState)

    func testDetectSlotStand() {
        XCTAssertEqual(ClientAoLocomotionState().detectSlot(), .stand)
    }

    func testDetectSlotWalkAndRun() {
        XCTAssertEqual(ClientAoLocomotionState(forward: 1).detectSlot(), .walk)
        XCTAssertEqual(ClientAoLocomotionState(forward: 1, isRunning: true).detectSlot(), .run)
        XCTAssertEqual(ClientAoLocomotionState(strafe: -1, isRunning: true).detectSlot(), .run)
        // Running flag alone, without motion, is still STAND.
        XCTAssertEqual(ClientAoLocomotionState(isRunning: true).detectSlot(), .stand)
    }

    func testDetectSlotTurns() {
        XCTAssertEqual(ClientAoLocomotionState(turn: 1).detectSlot(), .turnLeft)
        XCTAssertEqual(ClientAoLocomotionState(turn: -1).detectSlot(), .turnRight)
        // Motion beats turn: forward + turn is WALK, not TURN_LEFT.
        XCTAssertEqual(ClientAoLocomotionState(forward: 1, turn: 1).detectSlot(), .walk)
    }

    func testDetectSlotJumpCrouch() {
        XCTAssertEqual(ClientAoLocomotionState(up: 1).detectSlot(), .jump)
        XCTAssertEqual(ClientAoLocomotionState(up: -1).detectSlot(), .crouch)
    }

    func testDetectSlotFlyFamily() {
        XCTAssertEqual(ClientAoLocomotionState(up: 1, isFlying: true).detectSlot(), .flyUp)
        XCTAssertEqual(ClientAoLocomotionState(up: -1, isFlying: true).detectSlot(), .flyDown)
        XCTAssertEqual(ClientAoLocomotionState(forward: 1, isFlying: true).detectSlot(), .fly)
        XCTAssertEqual(ClientAoLocomotionState(strafe: 1, isFlying: true).detectSlot(), .fly)
        XCTAssertEqual(ClientAoLocomotionState(isFlying: true).detectSlot(), .hover)
    }

    func testDetectSlotSitBeatsFly() {
        XCTAssertEqual(ClientAoLocomotionState(forward: 1, isFlying: true, isSeated: true).detectSlot(), .sit)
        XCTAssertEqual(ClientAoLocomotionState(up: 1, isFlying: true, isGroundSitting: true).detectSlot(), .groundSit)
        // Ground-sitting beats seated (c829 trunk precedence).
        XCTAssertEqual(ClientAoLocomotionState(isSeated: true, isGroundSitting: true).detectSlot(), .groundSit)
    }

    func testDetectSlotPrecedenceFlyOverJump() {
        // Flying + up is FLY_UP, not JUMP.
        XCTAssertEqual(ClientAoLocomotionState(up: 1, isFlying: true).detectSlot(), .flyUp)
        // Ground-sit beats jump.
        XCTAssertEqual(ClientAoLocomotionState(up: 1, isGroundSitting: true).detectSlot(), .groundSit)
    }

    // MARK: - Feed (LocomotionSnapshotFeed)

    func testFeedThresholdIsPointTwoNotPointZeroOne() {
        // ±0.2 (cycle-339 ClientAoSessionAdapter rule), NOT the 0.01 hasMotion deadzone.
        XCTAssertEqual(LocomotionSnapshotFeed.direction(0.21), 1)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(0.2), 0)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(-0.21), -1)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(-0.2), 0)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(0.01), 0)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(-0.01), 0)
        XCTAssertEqual(LocomotionSnapshotFeed.direction(0), 0)
    }

    func testFeedRunDetentNeedsMotion() {
        let axes = WorldInputAxes(moveForward: 0, turnYaw: 0)
        // Run detent with no motion is still STAND (Android's
        // (fast || alwaysRun) && moving rule).
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: axes, runDetent: true).detectSlot(), .stand
        )
        let moving = WorldInputAxes(moveForward: 0.5)
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: moving, runDetent: true).detectSlot(), .run
        )
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: moving, runDetent: false).detectSlot(), .walk
        )
    }

    func testFeedRunDetentNilFallsBackToAvatarFlag() {
        let moving = WorldInputAxes(moveForward: 0.5)
        let running = AvatarLocomotionFlags(isRunning: true)
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: moving, avatar: running).detectSlot(), .run
        )
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: moving, avatar: running, runDetent: false).detectSlot(), .walk
        )
    }

    func testFeedFlagsPassThrough() {
        let up = WorldInputAxes(moveUp: 0.8)
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(
                axes: up, avatar: AvatarLocomotionFlags(isFlying: true)
            ).detectSlot(), .flyUp
        )
        let idle = WorldInputAxes()
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(
                axes: idle, avatar: AvatarLocomotionFlags(isSeated: true)
            ).detectSlot(), .sit
        )
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(
                axes: idle, avatar: AvatarLocomotionFlags(isGroundSitting: true)
            ).detectSlot(), .groundSit
        )
    }

    func testFeedDefaultsToStand() {
        let snapshot = LocomotionSnapshotFeed.snapshot(axes: WorldInputAxes())
        XCTAssertEqual(snapshot, ClientAoLocomotionState())
        XCTAssertEqual(snapshot.detectSlot(), .stand)
    }

    func testFeedStrafeCountsAsMotion() {
        let strafing = WorldInputAxes(moveStrafe: -0.6)
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: strafing).detectSlot(), .walk
        )
        XCTAssertEqual(
            LocomotionSnapshotFeed.snapshot(axes: strafing, runDetent: true).detectSlot(), .run
        )
    }

    // MARK: - Avatar flags store

    func testStoreNoteSeatedAndStandUp() {
        var store = AvatarLocomotionFlagsStore()
        XCTAssertFalse(store.flags.isSeated)
        store.noteSeated(true)
        XCTAssertTrue(store.flags.isSeated)
        store.noteStandUp()
        XCTAssertFalse(store.flags.isSeated)
        store.noteGroundSitting(true)
        XCTAssertTrue(store.flags.isGroundSitting)
        store.noteStandUp()
        XCTAssertFalse(store.flags.isGroundSitting)
        XCTAssertFalse(store.flags.isSeated)
    }

    func testStoreNoteFlyingAndRunning() {
        var store = AvatarLocomotionFlagsStore()
        store.noteFlying(true)
        store.noteRunning(true)
        XCTAssertTrue(store.flags.isFlying)
        XCTAssertTrue(store.flags.isRunning)
        store.noteFlying(false)
        XCTAssertFalse(store.flags.isFlying)
        XCTAssertTrue(store.flags.isRunning)
    }
}

// Session 1795: airborne flags into AO snapshot.
final class AirborneSnapshot1795Tests: XCTestCase {
    func testFallingSnapshotDetectsFall() {
        let snap = LocomotionSnapshotFeed.snapshot(
            axes: WorldInputAxes(),
            avatar: AvatarLocomotionFlags(isFalling: true)
        )
        XCTAssertTrue(snap.isFalling)
        XCTAssertEqual(snap.detectSlot(), .fall)
    }

    func testJumpingSnapshotDetectsJump() {
        let snap = LocomotionSnapshotFeed.snapshot(
            axes: WorldInputAxes(),
            avatar: AvatarLocomotionFlags(isJumping: true)
        )
        XCTAssertTrue(snap.isJumping)
        XCTAssertEqual(snap.detectSlot(), .jump)
    }

    func testStoreNotesAirborne() {
        var store = AvatarLocomotionFlagsStore()
        XCTAssertFalse(store.flags.isFalling)
        store.noteFalling(true)
        store.noteJumping(true)
        XCTAssertTrue(store.flags.isFalling)
        XCTAssertTrue(store.flags.isJumping)
        store.noteFalling(false)
        XCTAssertFalse(store.flags.isFalling)
    }
}
