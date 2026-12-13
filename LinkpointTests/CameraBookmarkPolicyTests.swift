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
}
