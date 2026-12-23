import Foundation
@testable import LinkpointCore
import simd
import XCTest

final class AvatarRenderExceptionStoreTests: XCTestCase {
    private let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let friendId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private let heavyId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let normalId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

    // MARK: - JSON Codec Round-Trip & Safeguards

    func testJsonCodecRoundTripsValidNonDefaultEntries() {
        let entries = [
            AvatarRenderExceptionEntry(
                id: friendId,
                name: "  Alice Resident  ",
                setting: .alwaysRender,
                timestampMs: 2_000
            ),
            AvatarRenderExceptionEntry(
                id: heavyId,
                name: "Bob Heavy",
                setting: .doNotRender,
                timestampMs: 1_000
            ),
        ]

        let encoded = AvatarRenderExceptionPolicy.encode(entries)
        let decoded = AvatarRenderExceptionPolicy.decode(encoded)
        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].id, friendId)
        XCTAssertEqual(decoded[0].name, "Alice Resident")
        XCTAssertEqual(decoded[0].setting, .alwaysRender)
        XCTAssertEqual(decoded[0].timestampMs, 2_000)
        XCTAssertEqual(decoded[1].id, heavyId)
        XCTAssertEqual(decoded[1].name, "Bob Heavy")
        XCTAssertEqual(decoded[1].setting, .doNotRender)
        XCTAssertEqual(decoded[1].timestampMs, 1_000)
    }

    func testJsonCodecDropsZeroUuidDefaultAndUnknownSettingsAndDeduplicates() {
        let rawEntries = [
            AvatarRenderExceptionEntry(
                id: AvatarRenderExceptionPolicy.zeroUUID,
                name: "Zero",
                setting: .alwaysRender,
                timestampMs: 100
            ),
            AvatarRenderExceptionEntry(
                id: normalId,
                name: "Normal",
                setting: .renderNormally,
                timestampMs: 200
            ),
            AvatarRenderExceptionEntry(
                id: friendId,
                name: "First Wins",
                setting: .alwaysRender,
                timestampMs: 300
            ),
            AvatarRenderExceptionEntry(
                id: friendId,
                name: "Duplicate",
                setting: .doNotRender,
                timestampMs: 400
            ),
        ]
        let encoded = AvatarRenderExceptionPolicy.encode(rawEntries)
        let decoded = AvatarRenderExceptionPolicy.decode(encoded)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].id, friendId)
        XCTAssertEqual(decoded[0].name, "First Wins")
        XCTAssertEqual(decoded[0].setting, .alwaysRender)

        let unknownWireJson = """
        [
          {"id":"\(heavyId.uuidString)","name":"Corrupt","setting":"unknown_mode","timestampMs":500},
          {"id":"00000000-0000-0000-0000-000000000000","name":"Zero","setting":"always_render","timestampMs":500},
          {"id":"\(normalId.uuidString)","name":"Normal","setting":"render_normally","timestampMs":500}
        ]
        """
        XCTAssertEqual(AvatarRenderExceptionPolicy.decode(unknownWireJson), [])
        XCTAssertEqual(AvatarRenderExceptionPolicy.decode(nil), [])
        XCTAssertEqual(AvatarRenderExceptionPolicy.decode("   "), [])
        XCTAssertEqual(AvatarRenderExceptionPolicy.decode("not json"), [])
    }

    func testJsonCodecNormalizesAndCapsNameLength() {
        let longName = String(repeating: "A", count: AvatarRenderExceptionPolicy.maxNameLength + 40)
        let entry = AvatarRenderExceptionEntry(
            id: friendId,
            name: "   \(longName)   ",
            setting: .alwaysRender,
            timestampMs: -50
        )
        XCTAssertEqual(entry.name.count, AvatarRenderExceptionPolicy.maxNameLength)
        XCTAssertEqual(entry.timestampMs, 0)
    }

    // MARK: - Store Guards, Mutations & Filtering

    func testStoreRejectsZeroUuidAndSelfAvatar() {
        let store = AvatarRenderExceptionStore()
        XCTAssertFalse(
            store.setSetting(
                .alwaysRender,
                for: AvatarRenderExceptionPolicy.zeroUUID,
                name: "Zero",
                timestampMs: 1_000,
                selfAvatarId: selfId
            )
        )
        XCTAssertFalse(
            store.setSetting(
                .doNotRender,
                for: selfId,
                name: "Self",
                timestampMs: 1_000,
                selfAvatarId: selfId
            )
        )
        XCTAssertTrue(store.snapshot.isEmpty)
        XCTAssertEqual(store.version, 0)

        store.load(
            [
                AvatarRenderExceptionEntry(
                    id: selfId,
                    name: "Self",
                    setting: .doNotRender,
                    timestampMs: 1_000
                ),
                AvatarRenderExceptionEntry(
                    id: AvatarRenderExceptionPolicy.zeroUUID,
                    name: "Zero",
                    setting: .alwaysRender,
                    timestampMs: 1_000
                ),
                AvatarRenderExceptionEntry(
                    id: friendId,
                    name: "Friend",
                    setting: .alwaysRender,
                    timestampMs: 1_000
                ),
            ],
            selfAvatarId: selfId
        )
        XCTAssertEqual(store.snapshot.count, 1)
        XCTAssertEqual(store.setting(for: selfId), .renderNormally)
        XCTAssertEqual(store.setting(for: friendId), .alwaysRender)
    }

    func testSettingRenderNormallyDeletesEntryAndRestoresDefault() {
        let store = AvatarRenderExceptionStore()
        XCTAssertTrue(
            store.setSetting(
                .alwaysRender,
                for: friendId,
                name: "Alice",
                timestampMs: 1_000,
                selfAvatarId: selfId
            )
        )
        XCTAssertEqual(store.setting(for: friendId), .alwaysRender)
        XCTAssertEqual(store.overrides[friendId], .alwaysRender)
        let versionAfterAdd = store.version

        // Idempotent re-add does not bump version.
        XCTAssertTrue(
            store.setSetting(
                .alwaysRender,
                for: friendId,
                name: "Alice",
                timestampMs: 2_000,
                selfAvatarId: selfId
            )
        )
        XCTAssertEqual(store.version, versionAfterAdd)

        // Resetting back to Render Normally deletes the entry.
        XCTAssertTrue(
            store.setSetting(
                .renderNormally,
                for: friendId,
                name: "Alice",
                timestampMs: 3_000,
                selfAvatarId: selfId
            )
        )
        XCTAssertEqual(store.setting(for: friendId), .renderNormally)
        XCTAssertNil(store.overrides[friendId])
        XCTAssertTrue(store.snapshot.isEmpty)
        XCTAssertEqual(store.version, versionAfterAdd + 1)
    }

    func testFilterByModeAndSearchQuery() {
        let store = AvatarRenderExceptionStore()
        store.setSetting(.alwaysRender, for: friendId, name: "Alice Friend", timestampMs: 2_000)
        store.setSetting(.doNotRender, for: heavyId, name: "Bob Laggy", timestampMs: 1_000)

        XCTAssertEqual(
            AvatarRenderExceptionPolicy.filter(store.snapshot, mode: .all).map(\.id),
            [friendId, heavyId]
        )
        XCTAssertEqual(
            AvatarRenderExceptionPolicy.filter(store.snapshot, mode: .alwaysRender).map(\.id),
            [friendId]
        )
        XCTAssertEqual(
            AvatarRenderExceptionPolicy.filter(store.snapshot, mode: .doNotRender).map(\.id),
            [heavyId]
        )
        XCTAssertEqual(
            AvatarRenderExceptionPolicy.filter(store.snapshot, mode: .all, query: "laggy").map(\.id),
            [heavyId]
        )
        XCTAssertEqual(
            AvatarRenderExceptionPolicy.filter(store.snapshot, mode: .all, query: "22222222").map(\.id),
            [friendId]
        )
    }

    // MARK: - Per-Account Persistence in RenderingSettingsStore

    @MainActor
    func testRenderingSettingsStorePersistsPerAccountAndSwitchesCleanly() {
        let suiteName = "AvatarRenderExceptionStoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RenderingSettingsStore()
        store.avatarRenderExceptionsDefaults = defaults

        store.bindSession(gridKey: "agni", name: "Alice Resident", selfAvatarId: selfId)
        XCTAssertTrue(
            store.setAvatarRenderSetting(.alwaysRender, for: friendId, name: "Best Friend")
        )
        XCTAssertTrue(
            store.setAvatarRenderSetting(.doNotRender, for: heavyId, name: "Heavy Avatar")
        )
        XCTAssertFalse(
            store.setAvatarRenderSetting(.doNotRender, for: selfId, name: "Self")
        )
        XCTAssertEqual(store.avatarPoseCoordinator.avatarRenderOverrides[friendId], .alwaysRender)
        XCTAssertEqual(store.avatarPoseCoordinator.avatarRenderOverrides[heavyId], .doNotRender)

        // Switching accounts isolates exceptions per account/grid.
        store.resetForLogout()
        XCTAssertTrue(store.avatarRenderOverrides.isEmpty)
        XCTAssertTrue(store.avatarPoseCoordinator.avatarRenderOverrides.isEmpty)

        store.bindSession(gridKey: "agni", name: "Other Resident", selfAvatarId: normalId)
        XCTAssertTrue(store.avatarRenderOverrides.isEmpty)

        // Relaunching / re-binding original account restores saved exceptions.
        let relaunched = RenderingSettingsStore()
        relaunched.avatarRenderExceptionsDefaults = defaults
        relaunched.bindSession(gridKey: "agni", name: "Alice Resident", selfAvatarId: selfId)
        XCTAssertEqual(relaunched.avatarRenderSetting(for: friendId), .alwaysRender)
        XCTAssertEqual(relaunched.avatarRenderSetting(for: heavyId), .doNotRender)
        XCTAssertEqual(relaunched.avatarPoseCoordinator.avatarRenderOverrides[friendId], .alwaysRender)
        XCTAssertEqual(relaunched.avatarPoseCoordinator.avatarRenderOverrides[heavyId], .doNotRender)
    }

    // MARK: - WorldRenderEngine.stepAvatarPoses Precedence

    func testStepAvatarPosesPrecedenceAcrossAllThreeRenderStates() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.avatarPoseCoordinator.maxAvatarComplexity = 20_000

        let meshSupply = PrimMeshSupply()
        let heavyMeshId = UUID()
        let heavyVertices = [PrimMeshVertex](
            repeating: PrimMeshVertex(
                position: SIMD3<Float>(0, 0, 0),
                normal: SIMD3<Float>(0, 0, 1),
                uv: SIMD2<Float>(0, 0)
            ),
            count: 7_500
        )
        let heavyMesh = PrimMeshData(
            faces: [PrimMeshFace(vertices: heavyVertices, indices: [])],
            boundsMin: SIMD3<Float>(-1, -1, -1),
            boundsMax: SIMD3<Float>(1, 1, 1)
        )
        meshSupply.seedForTesting(assetId: heavyMeshId, mesh: heavyMesh)
        engine.meshSupply = meshSupply

        let selfAvatar = WorldRenderPrim(
            localId: 1000,
            fullId: selfId,
            name: "Self Avatar",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isAvatar: true,
            isSelfAvatar: true
        )
        let heavyFriend = WorldRenderPrim(
            localId: 1001,
            fullId: friendId,
            name: "Heavy Friend",
            position: SIMD3<Float>(134, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isAvatar: true
        )
        let lightForcedJelly = WorldRenderPrim(
            localId: 1002,
            fullId: heavyId,
            name: "Light Forced Jelly",
            position: SIMD3<Float>(136, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isAvatar: true
        )
        let normalHeavyAvatar = WorldRenderPrim(
            localId: 1003,
            fullId: normalId,
            name: "Normal Heavy",
            position: SIMD3<Float>(138, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isAvatar: true
        )
        let animeshPrim = WorldRenderPrim(
            localId: 1004,
            fullId: heavyId,
            name: "Animesh Companion",
            position: SIMD3<Float>(135, 130, 22),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .mesh,
            isAvatar: false,
            isAnimesh: true
        )
        let heavyFriendAttachment = WorldRenderPrim(
            localId: 2001,
            name: "Friend Heavy Attachment",
            position: SIMD3<Float>(134, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            parentId: 1001,
            sculptAssetId: heavyMeshId,
            sculptKind: .mesh,
            attachmentPoint: 1
        )
        let normalHeavyAttachment = WorldRenderPrim(
            localId: 2003,
            name: "Normal Heavy Attachment",
            position: SIMD3<Float>(138, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            parentId: 1003,
            sculptAssetId: heavyMeshId,
            sculptKind: .mesh,
            attachmentPoint: 1
        )

        engine.syncLiveScene(
            WorldLiveSceneSnapshot(
                isConnected: true,
                prims: [
                    selfAvatar,
                    heavyFriend,
                    lightForcedJelly,
                    normalHeavyAvatar,
                    animeshPrim,
                    heavyFriendAttachment,
                    normalHeavyAttachment,
                ],
                selfAvatarPosition: selfAvatar.position,
                selfAvatarLocalId: 1000
            )
        )

        // Apply overrides:
        // - selfId is set to .doNotRender in the map to verify !isSelf still wins.
        // - friendId is .alwaysRender despite exceeding maxAvatarComplexity.
        // - heavyId is .doNotRender despite having 0 attachment ARC.
        // - normalId has no override (.renderNormally) and exceeds maxAvatarComplexity.
        engine.updateAvatarRenderOverrides([
            selfId: .doNotRender,
            friendId: .alwaysRender,
            heavyId: .doNotRender,
        ])

        let cameraPos = SIMD3<Float>(124, 128, 23)
        engine.stepAvatarPoses(dt: 0.016, cameraPosition: cameraPos)

        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1000).jellyDolled)
        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1001).jellyDolled)
        XCTAssertTrue(engine.avatarPoseCoordinator.state(for: 1002).jellyDolled)
        XCTAssertTrue(engine.avatarPoseCoordinator.state(for: 1003).jellyDolled)
        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1004).jellyDolled)

        // Removing overrides immediately restores global maxAvatarComplexity evaluation.
        engine.updateAvatarRenderOverrides([:])
        engine.stepAvatarPoses(dt: 0.016, cameraPosition: cameraPos)

        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1000).jellyDolled)
        XCTAssertTrue(engine.avatarPoseCoordinator.state(for: 1001).jellyDolled)
        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1002).jellyDolled)
        XCTAssertTrue(engine.avatarPoseCoordinator.state(for: 1003).jellyDolled)
        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1004).jellyDolled)
    }
}

final class AvatarRenderOverrideLabelsTests: XCTestCase {
    func testCatalogKeysRegistered() {
        XCTAssertEqual(
            L10n.World.actionRenderOverrideAlwaysRender.rawValue,
            "world_action_render_override_always_render"
        )
        XCTAssertEqual(
            L10n.World.actionRenderOverrideAuto.rawValue,
            "world_action_render_override_auto"
        )
        XCTAssertEqual(
            L10n.World.actionRenderOverrideJellydoll.rawValue,
            "world_action_render_override_jellydoll"
        )
        XCTAssertEqual(
            L10n.World.actionArcLabel.rawValue,
            "world_action_arc_label"
        )
        XCTAssertEqual(
            L10n.World.actionArcLabelJellydoll.rawValue,
            "world_action_arc_label_jellydoll"
        )
        for key in [
            L10n.World.actionRenderOverrideAlwaysRender,
            L10n.World.actionRenderOverrideAuto,
            L10n.World.actionRenderOverrideJellydoll,
            L10n.World.actionArcLabel,
            L10n.World.actionArcLabelJellydoll,
        ] {
            XCTAssertTrue(L10n.World.allKeys.contains(key))
        }
    }

    func testUnmappedSettingsKeepEnglishLabels() {
        let locale = Locale(identifier: "en")
        XCTAssertEqual(
            AvatarRenderOverrideLabels.settingLabel(
                .renderNormally, locale: locale
            ),
            "Render Normally"
        )
        XCTAssertEqual(
            AvatarRenderOverrideLabels.settingLabel(
                .doNotRender, locale: locale
            ),
            "Do Not Render"
        )
        XCTAssertEqual(
            AvatarRenderOverrideLabels.filterLabel(
                .all, locale: locale
            ),
            "All"
        )
    }
}

final class ArcLabelPluralTests: XCTestCase {
    private func label(
        score: Int, count: Int, jelly: Bool = false,
        _ locale: String
    ) -> String {
        AvatarRenderOverrideLabels.arcLabel(
            score: score, attachmentCount: count,
            isJellyDoll: jelly,
            locale: Locale(identifier: locale)
        )
    }

    func testEnglishOneVsOtherKeepsScoreFirst() {
        XCTAssertEqual(
            label(score: 12345, count: 1, "en"),
            "ARC 12345 \u{00B7} 1 attachment"
        )
        XCTAssertEqual(
            label(score: 12345, count: 2, "en"),
            "ARC 12345 \u{00B7} 2 attachments"
        )
        XCTAssertEqual(
            label(score: 7, count: 1, jelly: true, "en"),
            "ARC 7 \u{00B7} 1 attachment (JellyDoll)"
        )
    }

    func testGermanAndRussianQuantities() {
        XCTAssertTrue(label(score: 9, count: 1, "de")
            .hasSuffix("1 Anhang"))
        XCTAssertTrue(label(score: 9, count: 3, "de")
            .hasSuffix("3 Anh\u{00E4}nge"))
        XCTAssertTrue(label(score: 9, count: 2, "ru")
            .hasSuffix("2 \u{0432}\u{043B}\u{043E}\u{0436}\u{0435}\u{043D}\u{0438}\u{044F}"))
        XCTAssertTrue(label(score: 9, count: 5, "ru")
            .hasSuffix("5 \u{0432}\u{043B}\u{043E}\u{0436}\u{0435}\u{043D}\u{0438}\u{0439}"))
    }

    func testArabicOneAndTwo() {
        XCTAssertTrue(label(score: 9, count: 1, "ar")
            .contains(": 1"))
        XCTAssertTrue(label(score: 9, count: 2, "ar")
            .contains(": 2"))
    }
}
