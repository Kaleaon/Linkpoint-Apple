// iOS catch-up of mirror cycle 494's camera-bookmark slice
// (Android PR #264). Behaviour tests only;
// UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CameraBookmarkPolicyTests: XCTestCase {
    typealias P = CameraBookmarkPolicy

    private func bm(_ id: String, _ name: String,
                    yaw: Float = 0.5, pitch: Float = 0.1,
                    distance: Float = 8) -> CameraBookmark {
        CameraBookmark(id: id, name: name, yaw: yaw,
                       pitch: pitch, distance: distance)
    }

    func testSanitizeClampsAndWraps() {
        let out = P.sanitize([CameraBookmark(
            id: "a", name: "  Home  ", yaw: 4.0, pitch: 9,
            distance: 500, fovDegrees: 999,
            focusTarget: CameraVec3(x: 99999, y: -99999, z: 1),
            freeOffset: CameraVec3(x: .nan, y: 2, z: 3),
            rollDegrees: -999
        )])
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].name, "Home")
        XCTAssertEqual(out[0].yaw, 4.0 - 2 * Float.pi, accuracy: 1e-5)
        XCTAssertEqual(out[0].pitch, 1.42)
        XCTAssertEqual(out[0].distance, 64)
        XCTAssertEqual(out[0].fovDegrees, 150)
        XCTAssertEqual(out[0].focusTarget?.x, 4096)
        XCTAssertEqual(out[0].focusTarget?.y, -4096)
        XCTAssertEqual(out[0].freeOffset.x, 0)
        XCTAssertEqual(out[0].rollDegrees, -180)
    }

    func testWrapAngleIdentityInsideRange() {
        XCTAssertEqual(P.wrapAngle(0), 0)
        XCTAssertEqual(P.wrapAngle(Float.pi), Float.pi)
        XCTAssertEqual(P.wrapAngle(-Float.pi + 0.1),
                       -Float.pi + 0.1, accuracy: 1e-6)
        XCTAssertEqual(P.wrapAngle(.nan), 0)
        XCTAssertEqual(P.wrapAngle(.infinity), 0)
    }

    func testBlankNamesFilteredBeforeCap() {
        // Defect 1 fix: blanks must not consume cap slots.
        var input = (0 ..< 10).map { bm("blank\($0)", "   ") }
        input += (0 ..< 60).map { bm("id\($0)", "B\($0)") }
        let out = P.sanitize(input)
        XCTAssertEqual(out.count, P.maxSavedBookmarks)
        XCTAssertEqual(out.first?.name, "B0")
    }

    func testNonFiniteCoreFieldsDropped() {
        let out = P.sanitize([
            bm("a", "A", yaw: .nan),
            bm("b", "B", pitch: .infinity),
            bm("c", "C", distance: .nan),
            bm("d", "D"),
        ])
        XCTAssertEqual(out.map(\.id), ["d"])
    }

    func testNameAndIdTruncationAndFallback() {
        let long = String(repeating: "x", count: 100)
        let out = P.sanitize([bm("", long)])
        XCTAssertEqual(out[0].name.count, 64)
        XCTAssertEqual(out[0].id, out[0].name)
    }

    func testDuplicateIdsDeduped() {
        let out = P.sanitize([bm("same", "A"), bm("same", "B"),
                              bm("same", "C")])
        XCTAssertEqual(out.map(\.id), ["same", "same-2", "same-3"])
    }

    func testEncodeDecodeRoundTrip() {
        let input = [CameraBookmark(
            id: "a", name: "Home", yaw: 0.5, pitch: -0.2,
            distance: 12, fovDegrees: 75, mode: .focus,
            focusTarget: CameraVec3(x: 128, y: 64, z: 22),
            freeOffset: CameraVec3(x: 1, y: 2, z: 3),
            rollDegrees: 15
        )]
        XCTAssertEqual(P.decode(P.encode(input)), P.sanitize(input))
    }

    func testDecodeLegacyFovAndUnknownMode() {
        let raw = "[{\"name\":\"Old\",\"yaw\":0,\"pitch\":0,"
            + "\"distance\":5,\"fov\":90,\"mode\":\"WAT\"}]"
        let out = P.decode(raw)
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].fovDegrees, 90)
        XCTAssertEqual(out[0].mode, .orbit)
        XCTAssertEqual(out[0].id, "Old")
    }

    func testDecodeWrapperAndMalformed() {
        let wrapped = "{\"items\":[{\"id\":\"a\",\"name\":\"A\","
            + "\"yaw\":0,\"pitch\":0,\"distance\":5}]}"
        XCTAssertEqual(P.decode(wrapped).count, 1)
        XCTAssertEqual(P.decode(nil), [])
        XCTAssertEqual(P.decode(""), [])
        XCTAssertEqual(P.decode("not json"), [])
        XCTAssertEqual(P.decode("{\"nope\":1}"), [])
        XCTAssertEqual(P.decode("[{\"name\":\"X\"}]"), [])
    }

    func testStoreV1FirstLegacyFallbackAndClear() {
        let suite = "CameraBookmarkPolicyTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        // Legacy only -> loads legacy.
        defaults.set(P.encode([bm("l", "Legacy")]),
                     forKey: P.legacyKey)
        XCTAssertEqual(P.load(from: defaults).map(\.id), ["l"])
        // Save writes v1 and clears legacy (defect 3 fix).
        P.save([bm("v", "V1")], to: defaults)
        XCTAssertNil(defaults.string(forKey: P.legacyKey))
        XCTAssertEqual(P.load(from: defaults).map(\.id), ["v"])
        // Blanking v1 must not resurrect legacy.
        P.save([], to: defaults)
        XCTAssertEqual(P.load(from: defaults), [])
        defaults.removePersistentDomain(forName: suite)
    }

    func testAddAndRemove() {
        let suite = "CameraBookmarkPolicyTests2"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(P.add(bm("a", "A"), to: defaults).count, 1)
        XCTAssertEqual(P.add(bm("b", "B"), to: defaults).count, 2)
        XCTAssertEqual(P.remove(id: "a", from: defaults).map(\.id),
                       ["b"])
        XCTAssertEqual(P.load(from: defaults).map(\.id), ["b"])
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: Preset naming + overwrite (cycle 673)

    func testSanitizeNameCollapsesAndTruncates() {
        XCTAssertEqual(P.sanitizeName("   Sunset   Portrait\t 50mm   "), "Sunset Portrait 50mm")
        let overlong = String(repeating: "A", count: P.maxNameLength + 20)
        XCTAssertEqual(P.sanitizeName(overlong).count,
                       P.maxNameLength)
        XCTAssertEqual(P.sanitizeName("  \t\n "), "")
    }

    func testResolvePresetNameCustomAndFallback() {
        XCTAssertEqual(P.resolvePresetName(rawInput: "  Hero   Shot ", existing: [], fovDeg: 50, rollDeg: 0), "Hero Shot")
        XCTAssertEqual(P.resolvePresetName(rawInput: "", existing: [], fovDeg: 60, rollDeg: 0), "Shot #1 (60°, 0°)")
        XCTAssertEqual(P.resolvePresetName(rawInput: "   \t\n  ", existing: [bm("b1", "Shot #1 (60°, 0°)")], fovDeg: 60, rollDeg: 0), "Shot #2 (60°, 0°)")
        XCTAssertEqual(P.resolvePresetName(rawInput: "  ", existing: [], fovDeg: 35, rollDeg: 12), "Shot #1 (35°, +12°)")
        // Deleted #1 is reused; surviving #2 never collides.
        XCTAssertEqual(P.resolvePresetName(rawInput: "", existing: [bm("b2", "Shot #2 (60°, 0°)")], fovDeg: 60, rollDeg: 0), "Shot #1 (60°, 0°)")
        XCTAssertEqual(P.resolvePresetName(rawInput: "", existing: [bm("b1", "Shot #1 (60°, 0°)"), bm("b2", "Shot #2 (60°, 0°)")], fovDeg: 60, rollDeg: 0), "Shot #3 (60°, 0°)")
    }

    func testCaptureAndOverwritePreservesIdAndName() {
        let original = CameraBookmark(id: "preset-42", name: "Hero Close-Up", yaw: 0.25, pitch: 0.10, distance: 4, fovDegrees: 60, mode: .orbit, rollDegrees: 0)
        let overwritten = P.capturePreset(id: original.id, name: original.name, yaw: 1.75, pitch: -0.35, distance: 2.2, fovDegrees: 35, mode: .freePan, focusTarget: nil, freeOffset: CameraVec3(x: 1, y: 2, z: 3), rollDegrees: -8)
        let persisted = P.addOrReplace([original], overwritten)
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted[0].id, "preset-42")
        XCTAssertEqual(persisted[0].name, "Hero Close-Up")
        XCTAssertEqual(persisted[0].yaw, 1.75, accuracy: 1e-5)
        XCTAssertEqual(persisted[0].pitch, -0.35, accuracy: 1e-5)
        XCTAssertEqual(persisted[0].distance, 2.2, accuracy: 1e-5)
        XCTAssertEqual(persisted[0].fovDegrees, 35)
        XCTAssertEqual(persisted[0].rollDegrees, -8)
        XCTAssertEqual(persisted[0].mode, .freePan)
        XCTAssertEqual(persisted[0].freeOffset,
                       CameraVec3(x: 1, y: 2, z: 3))
    }

    func testAddOrReplaceByNameCapAndBlankNoOp() {
        // Same sanitized name replaces even under a new id,
        // and the replacement moves to the end.
        let replaced = P.addOrReplace([bm("a", "Alpha"), bm("b", "Beta")], bm("c", "  Alpha  "))
        XCTAssertEqual(replaced.map(\.id), ["b", "c"])
        // Blank name keeps the list untouched.
        XCTAssertEqual(P.addOrReplace([bm("a", "Alpha")], bm("x", "   ")).map(\.id), ["a"])
        // At cap a new preset drops the oldest, not itself.
        let full = (0 ..< P.maxSavedBookmarks).map {
            bm("id\($0)", "B\($0)")
        }
        let capped = P.addOrReplace(full, bm("new", "Newest"))
        XCTAssertEqual(capped.count, P.maxSavedBookmarks)
        XCTAssertEqual(capped.first?.name, "B1")
        XCTAssertEqual(capped.last?.name, "Newest")
    }

    func testStoreAddOrReplaceOverwrite() {
        let suite = "CameraBookmarkPolicyTests673"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(P.addOrReplace(bm("a", "Alpha"), to: defaults).count, 1)
        let stored = P.addOrReplace(bm("a", "Alpha", yaw: 1.0), to: defaults)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored[0].yaw, 1.0, accuracy: 1e-5)
        XCTAssertEqual(P.load(from: defaults), stored)
        defaults.removePersistentDomain(forName: suite)
    }

    func testDecodeTreatsBooleansAsAbsentNotOne() {
        // JSON booleans bridge to NSNumber: a boolean required
        // field skips the bookmark instead of inventing a pose,
        // boolean optionals fall back (legacy fov wins, roll
        // 0, vectors absent), and genuine 0/1 still count.
        let raw = """
        [
          {"name":"BoolYaw","yaw":true,"pitch":0.1,"distance":8},
          {"name":"BoolOptionals","yaw":0.5,"pitch":0.1,"distance":8,
           "fovDegrees":true,"fov":45,"rollDegrees":false,
           "focusTarget":{"x":true,"y":2,"z":3},
           "freeOffset":{"x":1,"y":true,"z":3}},
          {"name":"Genuine","yaw":1,"pitch":0,"distance":1,
           "fovDegrees":1,"rollDegrees":1,
           "focusTarget":{"x":1,"y":0,"z":1}}
        ]
        """
        let out = P.decode(raw)
        XCTAssertEqual(out.map(\.name), ["BoolOptionals", "Genuine"])
        XCTAssertEqual(out[0].fovDegrees, 45)
        XCTAssertEqual(out[0].rollDegrees, 0)
        XCTAssertNil(out[0].focusTarget)
        XCTAssertEqual(out[0].freeOffset, .zero)
        XCTAssertEqual(out[1].yaw, 1, accuracy: 1e-5)
        XCTAssertEqual(out[1].pitch, 0)
        XCTAssertEqual(out[1].distance, P.minDistance)
        XCTAssertEqual(out[1].fovDegrees, P.minFovDegrees)
        XCTAssertEqual(out[1].rollDegrees, 1)
        XCTAssertEqual(out[1].focusTarget,
                       CameraVec3(x: 1, y: 0, z: 1))
    }

    func testUnconstrainedMaxDistanceAllows512MeterBookmarkRoundTrip() {
        XCTAssertEqual(P.effectiveMaxDistance(disableCameraConstraints: false), P.maxDistance, accuracy: 1e-4)
        XCTAssertEqual(
            P.effectiveMaxDistance(disableCameraConstraints: true),
            P.unconstrainedMaxDistance,
            accuracy: 1e-4
        )

        let farBookmark = CameraBookmark(
            id: "far-1",
            name: "Region Overview",
            yaw: 0.5,
            pitch: 0.3,
            distance: 320,
            fovDegrees: 60,
            mode: .focus
        )
        let overCeiling = CameraBookmark(
            id: "far-2",
            name: "Beyond Ceiling",
            yaw: 0.5,
            pitch: 0.3,
            distance: 900,
            fovDegrees: 60,
            mode: .focus
        )

        // Default sanitize clamps both to 64 m.
        let defaultSanitized = P.sanitize([farBookmark, overCeiling])
        XCTAssertEqual(defaultSanitized.map(\.distance), [64, 64])

        // Unconstrained 512 m ceiling preserves 320 m and caps 900 m at 512 m.
        let unconstrainedSanitized = P.sanitize(
            [farBookmark, overCeiling],
            maxDistance: P.unconstrainedMaxDistance
        )
        XCTAssertEqual(unconstrainedSanitized.map(\.distance), [320, 512])

        // Encode/decode round-trip preserves 320 m when unconstrained, and clamps to 64 m by default.
        let encoded = P.encode(
            [farBookmark, overCeiling],
            maxDistance: P.unconstrainedMaxDistance
        )
        let decodedUnconstrained = P.decode(encoded, maxDistance: P.unconstrainedMaxDistance)
        XCTAssertEqual(decodedUnconstrained.map(\.distance), [320, 512])
        let decodedDefault = P.decode(encoded)
        XCTAssertEqual(decodedDefault.map(\.distance), [64, 64])

        // Non-finite maxDistance falls back cleanly to default 64 m clamp.
        let nonFiniteMax = P.sanitize([farBookmark], maxDistance: .nan)
        XCTAssertEqual(nonFiniteMax.first?.distance, P.maxDistance)
    }
}
