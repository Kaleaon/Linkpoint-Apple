import Foundation
import Observation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 339 — D261 client-side AO (Android
/// `a60b1d1c`, `core/tools/PresenceAndAo.kt` +
/// `PresenceAndAoTest.kt`).
///
/// The controller / codec vectors below are the trunk's
/// own vectors from `PresenceAndAoTest.kt`
/// (stand cycle, same-stand silence, RUN→WALK fallback,
/// smart sit, disable-stop, codec round-trip with
/// escaped names), cross-checked against an independent
/// Python re-implementation of the KOTLIN controller +
/// codec (`/tmp/c339-ios-ao-vectors.py`, written from
/// the Kotlin source, not from the Swift — 31 vectors,
/// all passing), plus the fallback / precedence vectors
/// the trunk test does not cover (FLY_UP→FLY,
/// HOVER→FLY, TURN→STAND, forceNextStand, shuffle
/// no-immediate-repeat, empty-STAND stop, FALL-line
/// skip, bad-UUID skip, empty-decode default).
///
/// These tests do NOT run on this VM (no Xcode, no
/// simulator); they run on the first Xcode build /
/// Appetize run. No live-socket tests: the controller
/// and codec are pure, the store test writes only to
/// the test host's own Application Support container
/// and removes its directory afterwards.
final class ClientAoTests: XCTestCase {
    // MARK: - Fixtures (fixed UUIDs, deterministic)

    private func uuid(_ s: String) -> UUID { UUID(uuidString: s)! }

    private var stand1: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("11111111-1111-1111-1111-111111111111"),
            assetId: uuid("11111111-1111-1111-1111-111111111112"),
            name: "Stand 1"
        )
    }

    private var stand2: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("22222222-2222-2222-2222-222222222222"),
            assetId: uuid("22222222-2222-2222-2222-222222222223"),
            name: "Stand 2"
        )
    }

    private var walk: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("33333333-3333-3333-3333-333333333333"),
            assetId: uuid("33333333-3333-3333-3333-333333333334"),
            name: "Catwalk"
        )
    }

    private var sit: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("44444444-4444-4444-4444-444444444444"),
            assetId: uuid("44444444-4444-4444-4444-444444444445"),
            name: "Lounge Sit"
        )
    }

    private var fly: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("55555555-5555-5555-5555-555555555555"),
            assetId: uuid("55555555-5555-5555-5555-555555555556"),
            name: "Fly"
        )
    }

    /// The trunk test's set: STAND ×2 (10 s cycle),
    /// WALK ×1, SIT ×1, overrideSits off.
    private func baseSet(overrideSits: Bool = false) -> ClientAoSet {
        ClientAoSet(
            id: "set1", name: "Daily",
            slots: [.stand: [stand1, stand2], .walk: [walk], .sit: [sit]],
            standCycleSeconds: 10, randomizeStands: false, overrideSits: overrideSits
        )
    }

    private func baseProfile(overrideSits: Bool = false, enabled: Bool = true) -> ClientAoProfile {
        ClientAoProfile(enabled: enabled, activeSetId: "set1", sets: [baseSet(overrideSits: overrideSits)])
    }

    // MARK: - Controller: the trunk's vectors

    func testStandCycleAndSilence() {
        let controller = ClientAoController()
        let profile = baseProfile()
        // Standing starts stand1.
        let (u1, r1) = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000)
        XCTAssertEqual(u1.map { $0.0 }, [stand1.assetId])
        XCTAssertEqual(u1.map { $0.1 }, [true])
        XCTAssertEqual(r1.playingAssetId, stand1.assetId)
        // Same stand within the 10 s interval: zero
        // redundant packets.
        let (u2, _) = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 5_000)
        XCTAssertTrue(u2.isEmpty)
        // After the interval: cycles to stand2.
        let (u3, r3) = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 12_000)
        XCTAssertEqual(u3.map { $0.0 }, [stand1.assetId, stand2.assetId])
        XCTAssertEqual(u3.map { $0.1 }, [false, true])
        XCTAssertEqual(r3.playingAssetId, stand2.assetId)
    }

    func testRunFallsBackToWalkAndSmartSit() {
        let controller = ClientAoController()
        let profile = baseProfile()
        _ = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000)
        _ = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 12_000)
        // Walking (RUN with no RUN entry) switches from
        // stand2 to walk.
        let (u4, r4) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(forward: 1, isRunning: true),
            nowMs: 13_000
        )
        XCTAssertEqual(u4.map { $0.0 }, [stand2.assetId, walk.assetId])
        XCTAssertEqual(u4.map { $0.1 }, [false, true])
        XCTAssertEqual(r4.playingAssetId, walk.assetId)
        // Smart Sit Override OFF: sitting stops walk and
        // yields to the furniture animation.
        let (u5, r5) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(isSeated: true),
            nowMs: 14_000
        )
        XCTAssertEqual(u5.map { $0.0 }, [walk.assetId])
        XCTAssertEqual(u5.map { $0.1 }, [false])
        XCTAssertNil(r5.playingAssetId)
        // Smart Sit Override ON: plays our SIT animation.
        let overrideProfile = baseProfile(overrideSits: true)
        let (u6, r6) = controller.evaluate(
            profile: overrideProfile,
            locomotion: ClientAoLocomotionState(isSeated: true),
            nowMs: 15_000
        )
        XCTAssertEqual(u6.map { $0.0 }, [sit.assetId])
        XCTAssertEqual(u6.map { $0.1 }, [true])
        XCTAssertEqual(r6.playingAssetId, sit.assetId)
        // Disabling AO stops the active animation cleanly.
        let (u7, r7) = controller.evaluate(
            profile: baseProfile(overrideSits: true, enabled: false),
            locomotion: ClientAoLocomotionState(isSeated: true),
            nowMs: 16_000
        )
        XCTAssertEqual(u7.map { $0.0 }, [sit.assetId])
        XCTAssertEqual(u7.map { $0.1 }, [false])
        XCTAssertFalse(r7.enabled)
        XCTAssertNil(r7.playingAssetId)
    }

    func testForceNextStandCyclesEarly() {
        let controller = ClientAoController()
        let profile = baseProfile()
        _ = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000)
        let (u, _) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 2_000, forceNextStand: true
        )
        XCTAssertEqual(u.map { $0.0 }, [stand1.assetId, stand2.assetId])
        XCTAssertEqual(u.map { $0.1 }, [false, true])
    }

    func testShuffleNoImmediateRepeat() {
        // Deterministic stub: always "picks" index 0 —
        // the current stand — so the no-immediate-repeat
        // rule must advance it to index 1.
        let controller = ClientAoController(randomIndex: { _ in 0 })
        let set = ClientAoSet(id: "s7", name: "Shuffle", slots: [.stand: [stand1, stand2]],
                              standCycleSeconds: 10, randomizeStands: true)
        let profile = ClientAoProfile(enabled: true, activeSetId: "s7", sets: [set])
        _ = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000)
        let (u, r) = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 12_000)
        XCTAssertEqual(u.map { $0.0 }, [stand1.assetId, stand2.assetId])
        XCTAssertEqual(r.playingAssetId, stand2.assetId)
    }

    func testEmptyStandStops() {
        let controller = ClientAoController()
        let set = ClientAoSet(id: "s4", name: "Stands", slots: [.stand: [stand1, stand2]])
        let profile = ClientAoProfile(enabled: true, activeSetId: "s4", sets: [set])
        _ = controller.evaluate(profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000)
        // TURN_LEFT falls back to STAND and keeps stand1.
        let (u1, _) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(turn: 1), nowMs: 2_000
        )
        XCTAssertTrue(u1.isEmpty)
        // Walking with no WALK entry: nothing to play,
        // so the standing override stops.
        let (u2, r2) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(forward: 1), nowMs: 3_000
        )
        XCTAssertEqual(u2.map { $0.0 }, [stand1.assetId])
        XCTAssertEqual(u2.map { $0.1 }, [false])
        XCTAssertNil(r2.playingAssetId)
    }

    // MARK: - Fallbacks + precedence

    func testFlyUpAndHoverFallBackToFly() {
        let controller = ClientAoController()
        let set = ClientAoSet(id: "s3", name: "Fly", slots: [.fly: [fly], .stand: [stand1]])
        let profile = ClientAoProfile(enabled: true, activeSetId: "s3", sets: [set])
        // HOVER with no HOVER entry falls back to FLY.
        let (u1, _) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(isFlying: true), nowMs: 1_000
        )
        XCTAssertEqual(u1.map { $0.0 }, [fly.assetId])
        // FLY_DOWN falls back to FLY too; already playing,
        // so no diff.
        let (u2, _) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(up: -1, isFlying: true), nowMs: 2_000
        )
        XCTAssertTrue(u2.isEmpty)
    }

    func testDirectSlotWinsOverFallback() {
        // Direct HOVER beats the HOVER→FLY fallback.
        let controller = ClientAoController()
        let hover = ClientAoAnimEntry(
            itemId: uuid("66666666-6666-6666-6666-666666666666"),
            assetId: uuid("66666666-6666-6666-6666-666666666667"),
            name: "Hover"
        )
        let set = ClientAoSet(id: "s2", name: "Fly", slots: [.fly: [fly], .hover: [hover], .stand: [stand1]])
        let profile = ClientAoProfile(enabled: true, activeSetId: "s2", sets: [set])
        _ = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(up: 1, isFlying: true), nowMs: 1_000
        )
        let (u, r) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(isFlying: true), nowMs: 2_000
        )
        XCTAssertEqual(u.map { $0.0 }, [fly.assetId, hover.assetId])
        XCTAssertEqual(r.playingAssetId, hover.assetId)
    }

    func testSlotPrecedence() {
        let jump = ClientAoAnimEntry(
            itemId: uuid("77777777-7777-7777-7777-777777777777"),
            assetId: uuid("77777777-7777-7777-7777-777777777778"),
            name: "Jump"
        )
        let crouch = ClientAoAnimEntry(
            itemId: uuid("88888888-8888-8888-8888-888888888888"),
            assetId: uuid("88888888-8888-8888-8888-888888888889"),
            name: "Crouch"
        )
        let groundSit = ClientAoAnimEntry(
            itemId: uuid("99999999-9999-9999-9999-999999999999"),
            assetId: uuid("99999999-9999-9999-9999-99999999999a"),
            name: "Ground Sit"
        )
        let set = ClientAoSet(id: "s5", name: "Precedence",
                              slots: [.sit: [sit], .fly: [fly], .jump: [jump],
                                      .crouch: [crouch], .groundSit: [groundSit]],
                              overrideSits: true)
        let profile = ClientAoProfile(enabled: true, activeSetId: "s5", sets: [set])
        let controller = ClientAoController()
        // Sit beats fly.
        let (_, r1) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(isFlying: true, isSeated: true), nowMs: 1_000
        )
        XCTAssertEqual(r1.detectedSlot, .sit)
        XCTAssertEqual(r1.playingAssetId, sit.assetId)
        // Ground sit beats fly.
        let (_, r2) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(isFlying: true, isGroundSitting: true), nowMs: 2_000
        )
        XCTAssertEqual(r2.detectedSlot, .groundSit)
        XCTAssertEqual(r2.playingAssetId, groundSit.assetId)
        // Jump beats walk.
        let (_, r3) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(forward: 1, up: 1), nowMs: 3_000
        )
        XCTAssertEqual(r3.detectedSlot, .jump)
        XCTAssertEqual(r3.playingAssetId, jump.assetId)
        // Crouch-walk (c829 trunk precedence) beats walk;
        // its animation falls back to the crouch entry.
        let (_, r4) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(forward: 1, up: -1), nowMs: 4_000
        )
        XCTAssertEqual(r4.detectedSlot, .crouchWalk)
        XCTAssertEqual(r4.playingAssetId, crouch.assetId)
        // Turn right with no TURN entry falls back to
        // STAND — and STAND is empty here, so it stops.
        let (u5, r5) = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(turn: -1), nowMs: 5_000
        )
        XCTAssertEqual(r5.detectedSlot, .turnRight)
        XCTAssertEqual(u5.map { $0.0 }, [crouch.assetId])
        XCTAssertEqual(u5.map { $0.1 }, [false])
    }

    func testLocomotionFromAxes() {
        // The 0.01 deadzone matches `WorldInputAxes.hasMotion`.
        let axes = WorldInputAxes(moveForward: 0.5, moveStrafe: -0.005, moveUp: 0, turnYaw: -0.9)
        let state = ClientAoLocomotionState.from(axes: axes)
        XCTAssertEqual(state.forward, 1)
        XCTAssertEqual(state.strafe, 0)
        XCTAssertEqual(state.up, 0)
        XCTAssertEqual(state.turn, -1)
        XCTAssertEqual(state.detectSlot(), .walk)
        XCTAssertEqual(ClientAoLocomotionState.from(axes: WorldInputAxes()).detectSlot(), .stand)
    }

    // MARK: - Codec

    func testCodecRoundTripWithEscapedNames() {
        let anim = ClientAoAnimEntry(
            itemId: uuid("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            assetId: uuid("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
            name: "Fancy | Stand \\ 1"
        )
        let setA = ClientAoSet(id: "a", name: "Casual | Everyday",
                               slots: [.stand: [anim]],
                               standCycleSeconds: 45, randomizeStands: true, overrideSits: true)
        let setB = ClientAoSet(id: "b", name: "Dance", standCycleSeconds: 15)
        let profile = ClientAoProfile(enabled: true, activeSetId: "a", sets: [setA, setB])
        let encoded = ClientAoCodec.encode(profile)
        let decoded = ClientAoCodec.decode(encoded)
        XCTAssertTrue(decoded.enabled)
        XCTAssertEqual(decoded.activeSetId, "a")
        XCTAssertEqual(decoded.sets.count, 2)
        let decodedA = decoded.sets.first { $0.id == "a" }!
        XCTAssertEqual(decodedA.name, "Casual | Everyday")
        XCTAssertEqual(decodedA.standCycleSeconds, 45)
        XCTAssertTrue(decodedA.randomizeStands)
        XCTAssertTrue(decodedA.overrideSits)
        XCTAssertEqual(decodedA.animationsFor(.stand), [anim])
        // Byte-stable: re-encoding the decoded profile
        // reproduces the same bytes.
        XCTAssertEqual(ClientAoCodec.encode(decoded), encoded)
    }

    func testCodecSkipsMalformedLines() {
        let goodItem = uuid("cccccccc-cccc-cccc-cccc-cccccccccccc")
        let goodAsset = uuid("dddddddd-dddd-dddd-dddd-dddddddddddd")
        let raw = """
        v=1
        enabled=true
        active=a
        set|a|Set A|45|false|false
        anim|a|FALL|\(goodItem.uuidString)|\(goodAsset.uuidString)|Fall anim
        anim|a|STAND|not-a-uuid|\(goodAsset.uuidString)|Bad item
        anim|a|STAND|\(goodItem.uuidString)|not-a-uuid|Bad asset
        anim|a|STAND|\(goodItem.uuidString)|\(goodAsset.uuidString)|Good
        set|b|Set B|999|false|false
        """
        let decoded = ClientAoCodec.decode(raw)
        XCTAssertEqual(decoded.sets.count, 2)
        // FALL line skipped, bad-UUID lines skipped: one
        // STAND entry survives.
        XCTAssertEqual(decoded.sets[0].animationsFor(.stand).count, 1)
        XCTAssertEqual(decoded.sets[0].animationsFor(.stand)[0].name, "Good")
        // Cycle clamped 999 → 600.
        XCTAssertEqual(decoded.sets[1].standCycleSeconds, 600)
    }

    func testCodecEmptyDecodeIsViewerDefaults() {
        XCTAssertEqual(ClientAoCodec.decode(nil), .viewerDefaults)
        XCTAssertEqual(ClientAoCodec.decode(""), .viewerDefaults)
        XCTAssertEqual(ClientAoCodec.decode("  \n  "), .viewerDefaults)
        let decoded = ClientAoCodec.decode("enabled=true\n")
        XCTAssertEqual(decoded.sets.count, 1)
        XCTAssertEqual(decoded.sets[0].id, ClientAoProfile.defaultSetId)
        XCTAssertEqual(decoded.sets[0].name, "Default AO")
    }

    func testFromKeyIsCaseInsensitive() {
        XCTAssertEqual(ClientAoSlot.fromKey("stand"), .stand)
        XCTAssertEqual(ClientAoSlot.fromKey("  Fly_Up "), .flyUp)
        XCTAssertEqual(ClientAoSlot.fromKey("FALL"), .fall)
        XCTAssertEqual(ClientAoSlot.fromKey("TYPING"), .typing)
        XCTAssertNil(ClientAoSlot.fromKey(nil))
        XCTAssertNil(ClientAoSlot.fromKey("  "))
    }

    // MARK: - Store

    @MainActor
    func testStoreFileRoundTrip() {
        // Writes only to the test host's own Application
        // Support container, under a throwaway account,
        // and removes its directory afterwards.
        let account = "ClientAo Test Resident"
        defer {
            if let dir = ClientAoFile.directory(for: account) {
                try? FileManager.default.removeItem(at: dir)
            }
        }
        let store = ClientAoStore(account: account)
        XCTAssertEqual(store.profile, .viewerDefaults)
        let profile = ClientAoProfile(enabled: true, activeSetId: "a", sets: [
            ClientAoSet(id: "a", name: "Casual | Everyday",
                        slots: [.stand: [stand1]], standCycleSeconds: 45,
                        randomizeStands: true, overrideSits: true),
            ClientAoSet(id: "b", name: "Dance", standCycleSeconds: 15),
        ])
        store.update(profile)
        XCTAssertNil(store.lastError)
        // A fresh store for the same account loads the
        // same profile back.
        let reloaded = ClientAoStore(account: account)
        XCTAssertEqual(reloaded.profile, profile)
        // Switching to another account never leaks the
        // first account's profile.
        reloaded.setAccount("Somebody Else")
        XCTAssertEqual(reloaded.profile, .viewerDefaults)
        // Sanitiser: path separators and ".." cannot
        // escape the account directory, and matches AccountFileStore.
        XCTAssertEqual(ClientAoFile.sanitizeAccount("../../x"), ".._.._x")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("First Last"), "First_Last")
        XCTAssertEqual(
            ClientAoFile.sanitizeAccount("First  Last"),
            AccountFileStore.sanitize("First  Last", policy: .preserveUnderscoreRuns)
        )
    }

    func testClientAoFileRejectsDotOnlyAccountsAndEnforcesContainment() throws {
        XCTAssertEqual(ClientAoFile.sanitizeAccount(".."), "default")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("."), "default")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("..."), "default")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("first.last"), "first.last")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("grid.osgrid.org"), "grid.osgrid.org")

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClientAoContainmentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let canonicalBase = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(ClientAoFile.category, isDirectory: true)
            .standardizedFileURL.path
        let legacyBase = tempRoot
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent(ClientAoFile.folderName, isDirectory: true)
            .standardizedFileURL.path

        for dotOnly in ["..", ".", "..."] {
            let canonicalDir = try XCTUnwrap(
                ClientAoFile.directory(for: dotOnly, rootDirectory: tempRoot)
            )
            XCTAssertTrue(canonicalDir.standardizedFileURL.path.hasPrefix(canonicalBase + "/"))
            XCTAssertEqual(canonicalDir.lastPathComponent, "default")

            let legacyDir = try XCTUnwrap(
                ClientAoFile.legacyDirectory(for: dotOnly, rootDirectory: tempRoot)
            )
            XCTAssertTrue(legacyDir.standardizedFileURL.path.hasPrefix(legacyBase + "/"))
            XCTAssertEqual(legacyDir.lastPathComponent, "default")
        }

        // Default Application Support resolution also stays strictly inside the category folder.
        if let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first {
            let appCanonicalBase = support
                .appendingPathComponent("linkpoint", isDirectory: true)
                .appendingPathComponent(ClientAoFile.category, isDirectory: true)
                .standardizedFileURL.path
            for dotOnly in ["..", "."] {
                let dir = try XCTUnwrap(ClientAoFile.directory(for: dotOnly))
                XCTAssertTrue(dir.standardizedFileURL.path.hasPrefix(appCanonicalBase + "/"))
                XCTAssertEqual(dir.lastPathComponent, "default")
            }
        }
    }

    @MainActor
    func testStoreLegacyUppercaseFallbackAndMigrationOnSave() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClientAoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let account = "Legacy AO Resident"
        let legacyURL = try XCTUnwrap(ClientAoFile.legacyFileURL(for: account, rootDirectory: tempRoot))
        let canonicalURL = try XCTUnwrap(ClientAoFile.fileURL(for: account, rootDirectory: tempRoot))
        XCTAssertTrue(legacyURL.path.contains("/Linkpoint/ClientAo/Legacy_AO_Resident/ao_profile.txt"))
        XCTAssertTrue(canonicalURL.path.contains("/linkpoint/client-ao/Legacy_AO_Resident/ao_profile.txt"))

        let legacyProfile = ClientAoProfile(enabled: true, activeSetId: "legacy", sets: [
            ClientAoSet(id: "legacy", name: "Legacy Set", slots: [.stand: [stand1]], standCycleSeconds: 30),
        ])
        try FileManager.default.createDirectory(
            at: legacyURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try ClientAoCodec.encode(legacyProfile).write(to: legacyURL, atomically: true, encoding: .utf8)
        XCTAssertFalse(FileManager.default.fileExists(atPath: canonicalURL.path))

        // Loading falls back to the legacy uppercase Linkpoint/ClientAo path.
        let store = ClientAoStore(account: account, rootDirectory: tempRoot)
        XCTAssertEqual(store.profile, legacyProfile)

        // Saving writes to the canonical lowercase linkpoint/client-ao path.
        store.setEnabled(false)
        XCTAssertNil(store.lastError)
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalURL.path))

        // Subsequent loads read the canonical path rather than the stale legacy file.
        let reloaded = ClientAoStore(account: account, rootDirectory: tempRoot)
        XCTAssertFalse(reloaded.profile.enabled)
        XCTAssertEqual(reloaded.profile.activeSetId, "legacy")
    }

    @MainActor
    func testStoreSaveErrorPopulatesLastError() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClientAoErrorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // A regular file at the root blocks directory creation and forces a write error.
        let blockingFile = tempRoot.appendingPathComponent("blocked-root", isDirectory: false)
        try Data("block".utf8).write(to: blockingFile)

        let store = ClientAoStore(account: "Error Resident", rootDirectory: blockingFile)
        XCTAssertNil(store.lastError)
        store.setEnabled(true)
        XCTAssertNotNil(store.lastError)
        XCTAssertTrue(store.lastError?.hasPrefix("Could not save the AO profile (") == true)
    }

    @MainActor
    func testStoreSetMutations() {
        let store = ClientAoStore(account: nil)
        XCTAssertEqual(store.profile.sets.count, 1)
        let id = store.createSet(name: "  Evening  ")
        XCTAssertNotNil(id)
        XCTAssertEqual(store.profile.activeSetId, id)
        XCTAssertEqual(store.profile.sets.count, 2)
        XCTAssertNil(store.createSet(name: "   "))
        store.addAnimation(slot: .stand, itemId: nil, assetId: stand1.assetId, name: "Stand 1")
        XCTAssertEqual(store.profile.activeSet().animationsFor(.stand).count, 1)
        // Duplicate asset id is ignored.
        store.addAnimation(slot: .stand, itemId: nil, assetId: stand1.assetId, name: "Stand 1")
        XCTAssertEqual(store.profile.activeSet().animationsFor(.stand).count, 1)
        // itemId falls back to the asset id on the UUID path.
        XCTAssertEqual(store.profile.activeSet().animationsFor(.stand)[0].itemId, stand1.assetId)
        store.removeAnimation(slot: .stand, assetId: stand1.assetId)
        XCTAssertTrue(store.profile.activeSet().animationsFor(.stand).isEmpty)
        store.deleteSet(id: id!)
        XCTAssertEqual(store.profile.sets.count, 1)
        // The last set cannot be deleted.
        store.deleteSet(id: ClientAoProfile.defaultSetId)
        XCTAssertEqual(store.profile.sets.count, 1)
        // Options clamp to the sheet's 5–180 s range.
        store.updateActiveSetOptions(standCycleSeconds: 999)
        XCTAssertEqual(store.profile.activeSet().standCycleSeconds, 180)
        store.updateActiveSetOptions(standCycleSeconds: 1)
        XCTAssertEqual(store.profile.activeSet().standCycleSeconds, 5)
    }

    // MARK: - Observation (mirror cycle 617)

    @MainActor
    func testStoreAccountIsObservationTracked() {
        // G-616-1 audit: `account` was
        // @ObservationIgnored, so a reader of
        // `account` alone never invalidated across
        // an account switch. It is tracked now;
        // `setAccount`'s equality guard keeps a
        // same-account call silent.
        let store = ClientAoStore(account: nil)
        var invalidated = false
        withObservationTracking {
            _ = store.account
        } onChange: {
            invalidated = true
        }
        store.setAccount("Alice Resident")
        XCTAssertTrue(invalidated)
        XCTAssertEqual(store.account, "Alice Resident")

        var invalidatedAgain = false
        withObservationTracking {
            _ = store.account
        } onChange: {
            invalidatedAgain = true
        }
        store.setAccount("Alice Resident")
        XCTAssertFalse(invalidatedAgain)
    }

    // MARK: - Adapter (no session attached)

    @MainActor
    func testAdapterDiffMappingWithoutSession() {
        // With no bridge attached the adapter still
        // evaluates (the sheet's read-out stays truthful)
        // and returns the diff — but sends nothing.
        let adapter = ClientAoSessionAdapter()
        XCTAssertFalse(adapter.isConnected)
        let profile = baseProfile()
        let updates = adapter.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000
        )
        XCTAssertEqual(updates.map { $0.0 }, [stand1.assetId])
        XCTAssertEqual(updates.map { $0.1 }, [true])
        XCTAssertEqual(adapter.runtime.playingAssetId, stand1.assetId)
        XCTAssertEqual(adapter.runtime.detectedSlot, .stand)
        // Re-evaluate with the same snapshot: the wall
        // clock is far past the 10 s stand cycle, so it
        // cycles to stand2 — proving reevaluate uses the
        // last snapshot and real time.
        adapter.reevaluate(profile: profile)
        XCTAssertEqual(adapter.runtime.playingAssetId, stand2.assetId)
        // Sit tracking feeds the next evaluate.
        adapter.noteSeated(true)
        XCTAssertTrue(adapter.lastLocomotion.isSeated)
        adapter.noteStandUp()
        XCTAssertFalse(adapter.lastLocomotion.isSeated)
        adapter.noteGroundSitting(true)
        XCTAssertTrue(adapter.lastLocomotion.isGroundSitting)
        adapter.noteSeated(true)
        XCTAssertTrue(adapter.lastLocomotion.isSeated)
        XCTAssertFalse(adapter.lastLocomotion.isGroundSitting)
        adapter.detach()
        XCTAssertFalse(adapter.isConnected)
        XCTAssertNil(adapter.runtime.playingAssetId)
    }

    // MARK: - Per-slot config / sit mode (s1650, Android 88a4220f)

    func testSlotConfigDefaultsAndClamp() {
        let set = ClientAoSet(standCycleSeconds: 45, randomizeStands: true)
        let stand = set.slotConfigFor(.stand)
        XCTAssertTrue(stand.cycleEnabled)
        XCTAssertTrue(stand.randomize)
        XCTAssertEqual(stand.cycleSeconds, 45)
        let walk = set.slotConfigFor(.walk)
        XCTAssertFalse(walk.cycleEnabled)
        XCTAssertEqual(walk.cycleSeconds, 30)
        let clamped = set.withSlotConfig(
            slot: .walk,
            config: ClientAoSlotConfig(
                cycleEnabled: true, randomize: false, cycleSeconds: 9999
            )
        )
        XCTAssertEqual(clamped.slotConfigFor(.walk).cycleSeconds, 600)
        let low = set.withSlotConfig(
            slot: .stand,
            config: ClientAoSlotConfig(
                cycleEnabled: false, randomize: true, cycleSeconds: 1
            )
        )
        XCTAssertEqual(low.standCycleSeconds, 5)
        XCTAssertTrue(low.randomizeStands)
        XCTAssertFalse(low.slotConfigFor(.stand).cycleEnabled)
    }

    func testSitOverrideModeResolution() {
        XCTAssertEqual(
            ClientAoSet(overrideSits: true).resolvedSitOverrideMode(),
            .always
        )
        XCTAssertEqual(
            ClientAoSet().resolvedSitOverrideMode(), .off
        )
        let smart = ClientAoSet(overrideSits: true)
            .withSitOverrideMode(.smart)
        XCTAssertEqual(smart.resolvedSitOverrideMode(), .smart)
        XCTAssertFalse(smart.overrideSits)
        XCTAssertEqual(
            ClientAoSitOverrideMode.fromKey(" smart "), .smart
        )
        XCTAssertNil(ClientAoSitOverrideMode.fromKey("bogus"))
        XCTAssertNil(ClientAoSitOverrideMode.fromKey(nil))
    }

    func testAnimationMoved() {
        var set = ClientAoSet()
        for name in ["a", "b", "c"] {
            set = set.withAnimationAdded(
                slot: .stand,
                entry: ClientAoAnimEntry(
                    itemId: UUID(), assetId: UUID(), name: name
                )
            )
        }
        let moved = set.withAnimationMoved(
            slot: .stand, fromIndex: 0, toIndex: 2
        )
        XCTAssertEqual(
            moved.animationsFor(.stand).map(\.name), ["b", "c", "a"]
        )
        XCTAssertEqual(
            set.withAnimationMoved(slot: .stand, fromIndex: 1, toIndex: 1),
            set
        )
        XCTAssertEqual(
            set.withAnimationMoved(slot: .stand, fromIndex: 0, toIndex: 9),
            set
        )
    }

    func testCodecSlotConfigRoundTripAndLegacyDecode() {
        var set = ClientAoSet(
            id: "s1", name: "Main", standCycleSeconds: 45,
            yieldToHudAo: true, mouselookStandDisable: true
        ).withSitOverrideMode(.smart)
        set = set.withSlotConfig(
            slot: .walk,
            config: ClientAoSlotConfig(
                cycleEnabled: true, randomize: true, cycleSeconds: 12
            )
        )
        let profile = ClientAoProfile(
            enabled: true, activeSetId: "s1", sets: [set]
        )
        let encoded = ClientAoCodec.encode(profile)
        XCTAssertTrue(encoded.contains("slotcfg|s1|WALK|true|true|12"))
        XCTAssertTrue(encoded.contains("|true|SMART|true"))
        XCTAssertEqual(ClientAoCodec.decode(encoded), profile)
        // Legacy file (pre-88a4220f): no trailing fields.
        let legacy = "v=1\nenabled=true\nactive=s1\n"
            + "set|s1|Main|45|true|true\n"
        let decoded = ClientAoCodec.decode(legacy)
        XCTAssertEqual(decoded.sets[0].resolvedSitOverrideMode(), .always)
        XCTAssertFalse(decoded.sets[0].yieldToHudAo)
        XCTAssertTrue(decoded.sets[0].slotConfigs.isEmpty)
        XCTAssertTrue(decoded.sets[0].slotConfigFor(.stand).randomize)
        XCTAssertNil(decoded.sets[0].sitOverrideMode)
    }

    func testCodecSitModeCanonicalRoundTrip() {
        // Legacy sets (nil explicit mode) round-trip identically
        // for both boolean values; explicit .off / .always
        // canonicalize to the legacy form on decode; only
        // .smart stays explicit.
        for sits in [false, true] {
            let legacy = ClientAoProfile(
                enabled: true, activeSetId: "s1",
                sets: [ClientAoSet(
                    id: "s1", name: "Main", overrideSits: sits
                )]
            )
            XCTAssertEqual(
                ClientAoCodec.decode(ClientAoCodec.encode(legacy)),
                legacy
            )
        }
        for mode in [ClientAoSitOverrideMode.off, .always] {
            let explicit = ClientAoProfile(
                enabled: true, activeSetId: "s1",
                sets: [ClientAoSet(id: "s1", name: "Main")
                    .withSitOverrideMode(mode)]
            )
            let decoded = ClientAoCodec.decode(
                ClientAoCodec.encode(explicit)
            )
            XCTAssertNil(decoded.sets[0].sitOverrideMode)
            XCTAssertEqual(
                decoded.sets[0].resolvedSitOverrideMode(), mode
            )
            XCTAssertEqual(
                decoded.sets[0].overrideSits, mode == .always
            )
        }
        let smart = ClientAoProfile(
            enabled: true, activeSetId: "s1",
            sets: [ClientAoSet(id: "s1", name: "Main")
                .withSitOverrideMode(.smart)]
        )
        XCTAssertEqual(
            ClientAoCodec.decode(ClientAoCodec.encode(smart)),
            smart
        )
    }

    func testCodecTrunkAndLegacyIosFieldOrderDecode() {
        // Trunk order: yield | sitMode | mouselook (Android
        // PresenceAndAo.kt). Legacy iOS order swapped the
        // last two. Both must decode to the same set, and
        // encode must emit trunk order (s1657).
        let trunk = "v=1\nenabled=true\nactive=s1\n"
            + "set|s1|Main|45|false|false|true|smart|true\n"
        let legacyIos = "v=1\nenabled=true\nactive=s1\n"
            + "set|s1|Main|45|false|false|true|true|SMART\n"
        for raw in [trunk, legacyIos] {
            let decoded = ClientAoCodec.decode(raw)
            XCTAssertTrue(decoded.sets[0].yieldToHudAo)
            XCTAssertTrue(decoded.sets[0].mouselookStandDisable)
            XCTAssertEqual(decoded.sets[0].sitOverrideMode, .smart)
            XCTAssertEqual(
                decoded.sets[0].resolvedSitOverrideMode(), .smart
            )
        }
        let encoded = ClientAoCodec.encode(
            ClientAoCodec.decode(trunk)
        )
        XCTAssertTrue(encoded.contains("|true|SMART|true"))
        XCTAssertFalse(encoded.contains("|true|true|SMART"))
    }

    // MARK: - Controller per-slot facet (s1653)

    private var walk2: ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: uuid("66666666-6666-6666-6666-666666666666"),
            assetId: uuid("66666666-6666-6666-6666-666666666667"),
            name: "Strut"
        )
    }

    private func facetProfile(
        _ mutate: (inout ClientAoSet) -> Void = { _ in }
    ) -> ClientAoProfile {
        var set = ClientAoSet(
            id: "s1", name: "Main",
            slots: [
                .stand: [stand1, stand2],
                .walk: [walk, walk2],
                .sit: [sit],
            ],
            standCycleSeconds: 10
        )
        mutate(&set)
        return ClientAoProfile(
            enabled: true, activeSetId: "s1", sets: [set]
        )
    }

    func testPerSlotWalkCyclingAndCycleDisabledHold() {
        var profile = facetProfile()
        profile.sets[0] = profile.sets[0].withSlotConfig(
            slot: .walk,
            config: ClientAoSlotConfig(
                cycleEnabled: true, cycleSeconds: 5
            )
        )
        let controller = ClientAoController()
        let walking = ClientAoLocomotionState(forward: 1)
        var result = controller.evaluate(
            profile: profile, locomotion: walking, nowMs: 1_000
        )
        XCTAssertEqual(result.runtime.playingName, "Catwalk")
        result = controller.evaluate(
            profile: profile, locomotion: walking, nowMs: 5_999
        )
        XCTAssertEqual(result.runtime.playingName, "Catwalk")
        XCTAssertTrue(result.updates.isEmpty)
        result = controller.evaluate(
            profile: profile, locomotion: walking, nowMs: 6_000
        )
        XCTAssertEqual(result.runtime.playingName, "Strut")
        XCTAssertEqual(controller.selectedIndexForSlot(.walk), 1)
        XCTAssertEqual(
            controller.remainingSlotCycleMs(
                set: profile.sets[0], slot: .walk, nowMs: 6_000
            ),
            5_000
        )
        // Cycle off: holds past any interval.
        profile.sets[0] = profile.sets[0].withSlotConfig(
            slot: .walk,
            config: ClientAoSlotConfig(
                cycleEnabled: false, cycleSeconds: 5
            )
        )
        result = controller.evaluate(
            profile: profile, locomotion: walking, nowMs: 999_000
        )
        XCTAssertEqual(result.runtime.playingName, "Strut")
    }

    func testTransportStepSelectAndClear() {
        let profile = facetProfile()
        let controller = ClientAoController()
        let standing = ClientAoLocomotionState()
        var result = controller.evaluate(
            profile: profile, locomotion: standing, nowMs: 1_000
        )
        XCTAssertEqual(result.runtime.playingName, "Stand 1")
        result = controller.evaluate(
            profile: profile, locomotion: standing, nowMs: 2_000,
            forceStepDirection: .previous
        )
        XCTAssertEqual(result.runtime.playingName, "Stand 2")
        result = controller.evaluate(
            profile: profile, locomotion: standing, nowMs: 3_000,
            selectSlot: .stand, selectAssetId: stand1.assetId
        )
        XCTAssertEqual(result.runtime.playingName, "Stand 1")
        XCTAssertFalse(controller.selectSlotIndex(
            set: profile.sets[0], slot: .stand,
            assetId: walk.assetId, nowMs: 3_500
        ))
        XCTAssertFalse(controller.clearPlayingAsset(walk.assetId))
        XCTAssertTrue(
            controller.clearPlayingAsset(stand1.assetId)
        )
        result = controller.evaluate(
            profile: profile, locomotion: standing, nowMs: 4_000
        )
        XCTAssertEqual(result.runtime.playingName, "Stand 1")
        controller.invalidateSimulatorState()
        XCTAssertNil(controller.currentPlayingAssetId())
    }

    func testMouselookHudYieldAndSitModes() {
        let standing = ClientAoLocomotionState(isMouselook: true)
        var profile = facetProfile { $0.mouselookStandDisable = true }
        let controller = ClientAoController()
        var result = controller.evaluate(
            profile: profile, locomotion: standing, nowMs: 1_000
        )
        XCTAssertNil(result.runtime.playingName)
        XCTAssertTrue(result.runtime.mouselookSuppressed)
        // Other slots unaffected by mouselook stand disable.
        result = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(
                forward: 1, isMouselook: true
            ),
            nowMs: 2_000
        )
        XCTAssertEqual(result.runtime.playingName, "Catwalk")

        profile = facetProfile { $0.yieldToHudAo = true }
        result = controller.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(),
            nowMs: 3_000, hudAoConflictDetected: true,
            hudAoConflictSourceName: "HUD AO"
        )
        XCTAssertNil(result.runtime.playingName)
        XCTAssertTrue(result.runtime.yieldedToHudAo)
        XCTAssertEqual(
            result.runtime.hudAoConflictSourceName, "HUD AO"
        )

        let seated = ClientAoLocomotionState(isSeated: true)
        profile = facetProfile {
            $0 = $0.withSitOverrideMode(.smart)
        }
        result = controller.evaluate(
            profile: profile, locomotion: seated, nowMs: 4_000
        )
        XCTAssertEqual(result.runtime.playingName, "Lounge Sit")
        result = controller.evaluate(
            profile: profile, locomotion: seated, nowMs: 5_000,
            worldAnimationSourceActive: true,
            worldAnimationSourceName: "Chair"
        )
        XCTAssertNil(result.runtime.playingName)
        XCTAssertTrue(result.runtime.smartSitYielded)
        XCTAssertEqual(
            result.runtime.furnitureSitSourceName, "Chair"
        )
        profile = facetProfile {
            $0 = $0.withSitOverrideMode(.always)
        }
        result = controller.evaluate(
            profile: profile, locomotion: seated, nowMs: 6_000,
            foreignSeatAnimationActive: true
        )
        XCTAssertEqual(result.runtime.playingName, "Lounge Sit")
        profile = facetProfile()
        result = controller.evaluate(
            profile: profile, locomotion: seated, nowMs: 7_000
        )
        XCTAssertNil(result.runtime.playingName)
        XCTAssertFalse(result.runtime.yieldedToFurnitureSit)
    }

    // MARK: - Drawer UI wiring (s1654)

    @MainActor
    func testStoreAoDrawerOptionsAndSlotConfig() {
        let store = ClientAoStore(account: nil)
        store.updateActiveSetOptions(
            yieldToHudAo: true,
            mouselookStandDisable: true,
            sitOverrideMode: .smart
        )
        var set = store.profile.activeSet()
        XCTAssertTrue(set.yieldToHudAo)
        XCTAssertTrue(set.mouselookStandDisable)
        XCTAssertEqual(set.resolvedSitOverrideMode(), .smart)
        XCTAssertFalse(set.overrideSits)
        store.updateActiveSetOptions(sitOverrideMode: .always)
        set = store.profile.activeSet()
        XCTAssertEqual(set.resolvedSitOverrideMode(), .always)
        XCTAssertTrue(set.overrideSits)
        // Per-slot config clamps to the sheet range.
        store.updateActiveSetSlotConfig(
            slot: .walk,
            config: ClientAoSlotConfig(
                cycleEnabled: true, randomize: true, cycleSeconds: 999
            )
        )
        let walk = store.profile.activeSet().slotConfigFor(.walk)
        XCTAssertTrue(walk.cycleEnabled)
        XCTAssertTrue(walk.randomize)
        XCTAssertEqual(walk.cycleSeconds, 180)
        // STAND config mirrors the legacy stand fields.
        store.updateActiveSetSlotConfig(
            slot: .stand,
            config: ClientAoSlotConfig(
                cycleEnabled: true, randomize: true, cycleSeconds: 45
            )
        )
        set = store.profile.activeSet()
        XCTAssertEqual(set.standCycleSeconds, 45)
        XCTAssertTrue(set.randomizeStands)
    }

    @MainActor
    func testAdapterTransportStepAndSelect() {
        let adapter = ClientAoSessionAdapter()
        let profile = baseProfile()
        _ = adapter.evaluate(
            profile: profile, locomotion: ClientAoLocomotionState(), nowMs: 1_000
        )
        XCTAssertEqual(adapter.runtime.playingAssetId, stand1.assetId)
        adapter.stepNow(direction: .next, profile: profile)
        XCTAssertEqual(adapter.runtime.playingAssetId, stand2.assetId)
        adapter.stepNow(direction: .previous, profile: profile)
        XCTAssertEqual(adapter.runtime.playingAssetId, stand1.assetId)
        adapter.selectNow(slot: .stand, assetId: stand2.assetId, profile: profile)
        XCTAssertEqual(adapter.runtime.playingAssetId, stand2.assetId)
    }

    // MARK: - Rename set + move animation (s1655)

    @MainActor
    func testStoreRenameSetAndMoveAnimation() {
        let store = ClientAoStore(account: nil)
        // Rename trims and persists on the active set.
        XCTAssertTrue(store.renameSet(
            id: ClientAoProfile.defaultSetId, name: "  Evening AO  "
        ))
        XCTAssertEqual(store.profile.activeSet().name, "Evening AO")
        // Blank names and unknown ids are refused.
        XCTAssertFalse(store.renameSet(
            id: ClientAoProfile.defaultSetId, name: "   "
        ))
        XCTAssertFalse(store.renameSet(id: "nope", name: "Nope"))
        XCTAssertEqual(store.profile.activeSet().name, "Evening AO")
        // Move up/down reorders within the slot.
        store.addAnimation(
            slot: .stand, itemId: nil,
            assetId: stand1.assetId, name: "Stand 1"
        )
        store.addAnimation(
            slot: .stand, itemId: nil,
            assetId: stand2.assetId, name: "Stand 2"
        )
        store.moveAnimation(slot: .stand, fromIndex: 1, toIndex: 0)
        XCTAssertEqual(
            store.profile.activeSet().animationsFor(.stand)
                .map(\.assetId),
            [stand2.assetId, stand1.assetId]
        )
        store.moveAnimation(slot: .stand, fromIndex: 0, toIndex: 1)
        XCTAssertEqual(
            store.profile.activeSet().animationsFor(.stand)
                .map(\.assetId),
            [stand1.assetId, stand2.assetId]
        )
        // Out-of-range and same-index moves are no-ops.
        store.moveAnimation(slot: .stand, fromIndex: 0, toIndex: 5)
        store.moveAnimation(slot: .stand, fromIndex: 1, toIndex: 1)
        XCTAssertEqual(
            store.profile.activeSet().animationsFor(.stand)
                .map(\.assetId),
            [stand1.assetId, stand2.assetId]
        )
    }

    // MARK: - 24-slot parity (mirror c829)

    func testSlotCatalogMatchesTrunkOrderAndLabels() {
        XCTAssertEqual(ClientAoSlot.allCases.count, 24)
        XCTAssertEqual(
            ClientAoSlot.allCases.map(\.rawValue),
            ["STAND", "WALK", "RUN", "FLY", "FLY_SLOW", "HOVER",
             "FLY_UP", "FLY_DOWN", "SIT", "GROUND_SIT", "PRE_JUMP",
             "JUMP", "FALL", "LAND", "SOFT_LAND", "CROUCH",
             "CROUCH_WALK", "TURN_LEFT", "TURN_RIGHT", "SWIM_IDLE",
             "SWIM_FORWARD", "SWIM_UP", "SWIM_DOWN", "TYPING"]
        )
        XCTAssertEqual(ClientAoSlot.flySlow.label, "Flying Slow")
        XCTAssertEqual(ClientAoSlot.swimIdle.shortLabel, "Float")
        XCTAssertEqual(ClientAoSlot.fromKey(" swim_up "), .swimUp)
        XCTAssertNil(ClientAoSlot.fromKey("BOGUS"))
    }

    func testDetectSlotTrunkPrecedenceForNewSlots() {
        var s = ClientAoLocomotionState()
        s.isGroundSitting = true; s.isSeated = true
        XCTAssertEqual(s.detectSlot(), .groundSit)
        s = ClientAoLocomotionState(up: 1, isSwimming: true)
        XCTAssertEqual(s.detectSlot(), .swimUp)
        s = ClientAoLocomotionState(forward: 1, isSwimming: true)
        XCTAssertEqual(s.detectSlot(), .swimForward)
        s = ClientAoLocomotionState(isSwimming: true)
        XCTAssertEqual(s.detectSlot(), .swimIdle)
        s = ClientAoLocomotionState(forward: 1, isFlying: true, isFlyingSlow: true)
        XCTAssertEqual(s.detectSlot(), .flySlow)
        s = ClientAoLocomotionState(isFalling: true, isPreJumping: true)
        XCTAssertEqual(s.detectSlot(), .fall)
        s = ClientAoLocomotionState(up: 1, isPreJumping: true)
        XCTAssertEqual(s.detectSlot(), .preJump)
        s = ClientAoLocomotionState(isLanding: true, isSoftLanding: true)
        XCTAssertEqual(s.detectSlot(), .softLand)
        s = ClientAoLocomotionState(forward: 1, isCrouching: true)
        XCTAssertEqual(s.detectSlot(), .crouchWalk)
        // Typing alone never selects a slot (trunk behaviour).
        s = ClientAoLocomotionState(isTyping: true)
        XCTAssertEqual(s.detectSlot(), .stand)
    }

    func testFallbackChainForNewSlots() {
        let controller = ClientAoController()
        func entry(_ n: String) -> ClientAoAnimEntry {
            ClientAoAnimEntry(itemId: UUID(), assetId: UUID(), name: n)
        }
        var set = ClientAoSet(id: "s", name: "S")
        set = set.withAnimationAdded(slot: .crouch, entry: entry("C"))
        set = set.withAnimationAdded(slot: .swimIdle, entry: entry("F"))
        set = set.withAnimationAdded(slot: .land, entry: entry("L"))
        set = set.withAnimationAdded(slot: .jump, entry: entry("J"))
        XCTAssertEqual(controller.resolveFallbackSlotAndCandidates(set, slot: .crouchWalk).0, .crouch)
        XCTAssertEqual(controller.resolveFallbackSlotAndCandidates(set, slot: .swimUp).0, .swimIdle)
        XCTAssertEqual(controller.resolveFallbackSlotAndCandidates(set, slot: .softLand).0, .land)
        XCTAssertEqual(controller.resolveFallbackSlotAndCandidates(set, slot: .preJump).0, .jump)
        // No fallback for FALL / TYPING / SWIM_IDLE themselves.
        XCTAssertTrue(controller.resolveFallbackSlotAndCandidates(set, slot: .fall).1.isEmpty)
        XCTAssertTrue(controller.resolveFallbackSlotAndCandidates(set, slot: .typing).1.isEmpty)
    }

    // MARK: - Built-in Pose Stand mode

    func testPoseStandCatalogMatchesFirestormPosestandXml() {
        XCTAssertEqual(ClientAoPoseStandPreset.catalog.count, 11)
        XCTAssertEqual(ClientAoPoseStandPreset.defaultPreset, .tPose)
        XCTAssertEqual(
            ClientAoPoseStandPreset.tPose.assetId,
            uuid("3481ccd5-cc6c-65ca-c466-dc9df1bf3944")
        )
        XCTAssertEqual(
            ClientAoPoseStandPreset.armsDownLegsTogether.assetId,
            uuid("0b4ee516-5dfd-ef4b-4ab6-300bb44cb045")
        )
        XCTAssertEqual(
            Set(ClientAoPoseStandPreset.catalog.map(\.assetId)).count,
            11
        )
    }

    func testControllerPoseStandPausesLocomotionDiffsWithoutChangingProfileEnabled() {
        let controller = ClientAoController()
        let profile = baseProfile(enabled: true)

        let (startDiff, startRuntime) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(),
            nowMs: 1_000
        )
        XCTAssertEqual(startDiff.map(\.0), [stand1.assetId])
        XCTAssertEqual(startDiff.map(\.1), [true])
        XCTAssertFalse(startRuntime.poseStandActive)
        XCTAssertNil(startRuntime.poseStandPreset)

        let suspendDiff = controller.suspendForPoseStand(preset: .tPose)
        XCTAssertEqual(suspendDiff.map(\.0), [stand1.assetId])
        XCTAssertEqual(suspendDiff.map(\.1), [false])
        XCTAssertTrue(controller.isPoseStandSuspended)

        // Locomotion ticks while Pose Stand is active emit zero AO diffs
        // and preserve profile.enabled without mutating it.
        let (walkDiff, walkRuntime) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(forward: 1),
            nowMs: 5_000
        )
        XCTAssertTrue(walkDiff.isEmpty)
        XCTAssertTrue(walkRuntime.enabled)
        XCTAssertTrue(walkRuntime.poseStandActive)
        XCTAssertEqual(walkRuntime.poseStandPreset, .tPose)
        XCTAssertNil(walkRuntime.playingAssetId)
        XCTAssertTrue(profile.enabled)

        // Resuming from Pose Stand restores AO evaluation automatically.
        controller.resumeFromPoseStand()
        XCTAssertFalse(controller.isPoseStandSuspended)
        let (resumeDiff, resumeRuntime) = controller.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(),
            nowMs: 6_000
        )
        XCTAssertEqual(resumeDiff.map(\.0), [stand1.assetId])
        XCTAssertEqual(resumeDiff.map(\.1), [true])
        XCTAssertFalse(resumeRuntime.poseStandActive)
        XCTAssertNil(resumeRuntime.poseStandPreset)
        XCTAssertEqual(resumeRuntime.playingAssetId, stand1.assetId)
    }

    @MainActor
    func testAdapterPoseStandOfflineGuardSendsNoPackets() {
        let store = CommerceInventoryStore()
        var events: [String] = []
        store.onStopAllAnimations = { events.append("stopAll") }
        store.onStartAnimation = { events.append("start:\($0)") }
        store.onStopAnimation = { events.append("stop:\($0)") }

        let adapter = ClientAoSessionAdapter()
        XCTAssertFalse(adapter.startPoseStand(preset: .tPose))
        XCTAssertFalse(adapter.selectPoseStandPreset(.armsDownLegsTogether))
        XCTAssertFalse(adapter.runtime.poseStandActive)
        XCTAssertTrue(events.isEmpty)

        // Attached to a disconnected store still fails closed.
        adapter.attach(store: store)
        XCTAssertFalse(store.isConnected)
        XCTAssertFalse(adapter.startPoseStand(preset: .tPose))
        XCTAssertFalse(adapter.runtime.poseStandActive)
        XCTAssertTrue(events.isEmpty)
    }

    @MainActor
    func testAdapterPoseStandPauseSwitchAndAutoResume() {
        let store = CommerceInventoryStore()
        var events: [String] = []
        store.onStopAllAnimations = { events.append("stopAll") }
        store.onStartAnimation = { events.append("start:\($0)") }
        store.onStopAnimation = { events.append("stop:\($0)") }
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())

        let adapter = ClientAoSessionAdapter()
        adapter.attach(store: store)
        let profile = baseProfile(enabled: true)

        // Start AO standing animation first.
        _ = adapter.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(),
            nowMs: 1_000
        )
        XCTAssertEqual(events, ["start:\(stand1.assetId.uuidString.lowercased())"])
        events.removeAll()

        // Starting Pose Stand stops active animations and starts the preset.
        XCTAssertTrue(adapter.startPoseStand(preset: .tPose))
        XCTAssertTrue(adapter.runtime.poseStandActive)
        XCTAssertEqual(adapter.runtime.poseStandPreset, .tPose)
        XCTAssertNil(adapter.runtime.playingAssetId)
        XCTAssertEqual(events, [
            "stopAll",
            "start:\(ClientAoPoseStandPreset.tPose.id)",
        ])
        events.removeAll()

        // Locomotion ticks emit zero animation packets while Pose Stand is active.
        let tickDiff = adapter.evaluate(
            profile: profile,
            locomotion: ClientAoLocomotionState(forward: 1),
            nowMs: 2_000
        )
        XCTAssertTrue(tickDiff.isEmpty)
        XCTAssertTrue(events.isEmpty)
        XCTAssertTrue(adapter.runtime.poseStandActive)

        // Switching presets stops previous pose UUID then starts new pose UUID.
        XCTAssertTrue(adapter.selectPoseStandPreset(.armsDownLegsTogether))
        XCTAssertEqual(adapter.runtime.poseStandPreset, .armsDownLegsTogether)
        XCTAssertEqual(events, [
            "stop:\(ClientAoPoseStandPreset.tPose.id)",
            "start:\(ClientAoPoseStandPreset.armsDownLegsTogether.id)",
        ])
        events.removeAll()

        // Stopping Pose Stand stops the pose and resumes the enabled AO.
        adapter.stopPoseStand(profile: profile)
        XCTAssertFalse(adapter.runtime.poseStandActive)
        XCTAssertNil(adapter.runtime.poseStandPreset)
        XCTAssertEqual(events, [
            "stop:\(ClientAoPoseStandPreset.armsDownLegsTogether.id)",
            "start:\(walk.assetId.uuidString.lowercased())",
        ])
    }

    @MainActor
    func testAdapterPoseStandStopDoesNotEnableDisabledAoAndDetachCleansUp() {
        let store = CommerceInventoryStore()
        var events: [String] = []
        store.onStopAllAnimations = { events.append("stopAll") }
        store.onStartAnimation = { events.append("start:\($0)") }
        store.onStopAnimation = { events.append("stop:\($0)") }
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())

        let adapter = ClientAoSessionAdapter()
        adapter.attach(store: store)
        let disabledProfile = baseProfile(enabled: false)

        XCTAssertTrue(adapter.startPoseStand(preset: .tPose))
        events.removeAll()
        adapter.stopPoseStand(profile: disabledProfile)
        XCTAssertFalse(adapter.runtime.poseStandActive)
        XCTAssertFalse(adapter.runtime.enabled)
        XCTAssertEqual(events, ["stop:\(ClientAoPoseStandPreset.tPose.id)"])
        events.removeAll()

        // Disconnect / detach stops the active pose and clears suspension state.
        XCTAssertTrue(adapter.startPoseStand(preset: .armsUpwardLegsApart))
        events.removeAll()
        adapter.detach()
        XCTAssertFalse(adapter.isConnected)
        XCTAssertFalse(adapter.runtime.poseStandActive)
        XCTAssertNil(adapter.runtime.poseStandPreset)
        XCTAssertEqual(events, ["stop:\(ClientAoPoseStandPreset.armsUpwardLegsApart.id)"])
    }
}

final class AoSubtitleLabelsTests: XCTestCase {
    func testEnglishByteIdentical() {
        XCTAssertEqual(
            AoSubtitleLabels.noOverride(
                slotLabel: "Stand",
                template: "Active \u{00B7} %1$@ "
                    + "(no override assigned)"
            ),
            "Active \u{00B7} Stand (no override assigned)"
        )
    }

    func testDegradation() {
        for bad in ["", "  ", "world_ao_subtitle_no_override",
                    "Active"] {
            XCTAssertEqual(
                AoSubtitleLabels.noOverride(
                    slotLabel: "Walk", template: bad
                ),
                "Active \u{00B7} Walk (no override assigned)"
            )
        }
    }
}

final class ClientAoTypingOverride1760Tests: XCTestCase {
    private func entry(_ n: Int) -> ClientAoAnimEntry {
        ClientAoAnimEntry(
            itemId: UUID(uuidString:
                "00000000-0000-0000-0000-00000000000\(n)")!,
            assetId: UUID(uuidString:
                "11111111-1111-1111-1111-11111111111\(n)")!,
            name: "Typing \(n)"
        )
    }

    private func profile(
        enabled: Bool = true,
        typing: [ClientAoAnimEntry]? = nil
    ) -> ClientAoProfile {
        ClientAoProfile(
            enabled: enabled,
            activeSetId: "s",
            sets: [ClientAoSet(
                id: "s", name: "S",
                slots: [.typing: typing
                    ?? [entry(1), entry(2)]]
            )]
        )
    }

    func testSelectedIndexWins() {
        XCTAssertEqual(
            ClientAoTypingOverridePolicy.animationId(
                profile: profile(),
                yieldedToHudAo: false,
                selectedIndex: 1
            ),
            entry(2).assetId
        )
    }

    func testOutOfRangeIndexFallsBackToFirst() {
        for index in [-1, 2, 99] {
            XCTAssertEqual(
                ClientAoTypingOverridePolicy.animationId(
                    profile: profile(),
                    yieldedToHudAo: false,
                    selectedIndex: index
                ),
                entry(1).assetId
            )
        }
    }

    func testDisabledOrYieldedOrEmptyIsNil() {
        XCTAssertNil(
            ClientAoTypingOverridePolicy.animationId(
                profile: profile(enabled: false),
                yieldedToHudAo: false,
                selectedIndex: 0
            )
        )
        XCTAssertNil(
            ClientAoTypingOverridePolicy.animationId(
                profile: profile(),
                yieldedToHudAo: true,
                selectedIndex: 0
            )
        )
        XCTAssertNil(
            ClientAoTypingOverridePolicy.animationId(
                profile: profile(typing: []),
                yieldedToHudAo: false,
                selectedIndex: 0
            )
        )
    }

    @MainActor
    func testAdapterAccessorUsesRuntimeYield() {
        let adapter = ClientAoSessionAdapter()
        XCTAssertEqual(
            adapter.typingAnimationId(profile: profile()),
            entry(1).assetId
        )
        XCTAssertNil(adapter.typingAnimationId(
            profile: profile(enabled: false)
        ))
    }
}

// Session 1930: AO simulator-reconcile decisions
// (Android 53f3391c).
final class ClientAoReconcile1930Tests: XCTestCase {
    private typealias Policy = ClientAoReconcilePolicy
    private let clip = UUID(
        uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
    private let other = UUID(
        uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!

    func testVerdictConfirmedWithinGraceAndStopped() {
        XCTAssertEqual(
            Policy.verdict(
                playingAssetId: clip,
                simulatorActiveAnimations: [clip],
                playbackConfirmed: false,
                startEmittedAtMs: 1_000, nowMs: 1_100),
            .confirmed)
        // Unconfirmed and inside the 1.5 s grace.
        XCTAssertEqual(
            Policy.verdict(
                playingAssetId: clip,
                simulatorActiveAnimations: [other],
                playbackConfirmed: false,
                startEmittedAtMs: 1_000, nowMs: 2_499),
            .withinGrace)
        // Grace boundary counts as elapsed.
        XCTAssertEqual(
            Policy.verdict(
                playingAssetId: clip,
                simulatorActiveAnimations: [],
                playbackConfirmed: false,
                startEmittedAtMs: 1_000, nowMs: 2_500),
            .externallyStopped)
        // Confirmed-then-missing stops at once.
        XCTAssertEqual(
            Policy.verdict(
                playingAssetId: clip,
                simulatorActiveAnimations: [],
                playbackConfirmed: true,
                startEmittedAtMs: 1_000, nowMs: 1_100),
            .externallyStopped)
        // Nothing to reconcile without sim data/clip.
        XCTAssertNil(Policy.verdict(
            playingAssetId: clip,
            simulatorActiveAnimations: nil,
            playbackConfirmed: true,
            startEmittedAtMs: 0, nowMs: 9_999))
        XCTAssertNil(Policy.verdict(
            playingAssetId: nil,
            simulatorActiveAnimations: [],
            playbackConfirmed: true,
            startEmittedAtMs: 0, nowMs: 9_999))
    }

    func testBackoffTableAndRetryGate() {
        XCTAssertEqual(Policy.backoffMs(
            consecutiveExternalStops: 0), 0)
        XCTAssertEqual(Policy.backoffMs(
            consecutiveExternalStops: 1), 0)
        XCTAssertEqual(Policy.backoffMs(
            consecutiveExternalStops: 2), 1_000)
        XCTAssertEqual(Policy.backoffMs(
            consecutiveExternalStops: 3), 2_000)
        XCTAssertNil(Policy.backoffMs(
            consecutiveExternalStops: 4))
        XCTAssertTrue(Policy.retryAllowed(
            consecutiveExternalStops: 1,
            lastExternalStopMs: 5_000, nowMs: 5_000))
        XCTAssertFalse(Policy.retryAllowed(
            consecutiveExternalStops: 2,
            lastExternalStopMs: 5_000, nowMs: 5_999))
        XCTAssertTrue(Policy.retryAllowed(
            consecutiveExternalStops: 2,
            lastExternalStopMs: 5_000, nowMs: 6_000))
        XCTAssertFalse(Policy.retryAllowed(
            consecutiveExternalStops: 4,
            lastExternalStopMs: 5_000, nowMs: 999_999))
    }

    func testManualStopSuppression() {
        XCTAssertTrue(Policy.suppressedByManualStop(
            allowManualStopRestart: false,
            manuallyStoppedAssetId: clip,
            manuallyStoppedSlot: .stand,
            desiredAssetId: clip, slot: .stand))
        XCTAssertFalse(Policy.suppressedByManualStop(
            allowManualStopRestart: true,
            manuallyStoppedAssetId: clip,
            manuallyStoppedSlot: .stand,
            desiredAssetId: clip, slot: .stand))
        XCTAssertFalse(Policy.suppressedByManualStop(
            allowManualStopRestart: false,
            manuallyStoppedAssetId: clip,
            manuallyStoppedSlot: .stand,
            desiredAssetId: clip, slot: .walk))
        XCTAssertFalse(Policy.suppressedByManualStop(
            allowManualStopRestart: false,
            manuallyStoppedAssetId: other,
            manuallyStoppedSlot: .stand,
            desiredAssetId: clip, slot: .stand))
    }
}
