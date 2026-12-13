// Cycle-459 iOS tests — 1:1 mirror of Android MathTest
// (PR #116, 4ea36fc3; 6 tests). Landed cycle 460;
// no Xcode here, Apple proof pending.
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SceneMathPolicyTests: XCTestCase {
    typealias Vec3 = SceneMath.Vec3
    typealias Quat = SceneMath.Quat

    func testVec3NormalizedDefaultAndCustom() {
        let v = Vec3(3, 4, 0).normalized()
        XCTAssertEqual(v.x, 0.6, accuracy: 1e-6)
        XCTAssertEqual(v.y, 0.8, accuracy: 1e-6)
        XCTAssertEqual(v.z, 0, accuracy: 1e-6)
        XCTAssertEqual(Vec3.zero.normalized(), Vec3(0, 0, 1))
        XCTAssertEqual(Vec3(1e-13, 0, 0).normalized(), Vec3(0, 0, 1))
        XCTAssertEqual(
            Vec3(5e-7, 0, 0).normalized(eps: 1e-6, fallback: Vec3(1, 0, 0)),
            Vec3(1, 0, 0)
        )
        XCTAssertEqual(
            Vec3(5e-6, 0, 0).normalized(eps: 1e-5, fallback: Vec3(0, -1, 0)),
            Vec3(0, -1, 0)
        )
    }

    func testSimd3NormalizedDefaultAndCustom() {
        let unit = SceneMath.normalized(SIMD3<Float>(0, 1, 0))
        XCTAssertEqual(unit.x, 0, accuracy: 1e-6)
        XCTAssertEqual(unit.y, 1, accuracy: 1e-6)
        XCTAssertEqual(unit.z, 0, accuracy: 1e-6)

        let v = SceneMath.normalized(SIMD3<Float>(3, 4, 0))
        XCTAssertEqual(v.x, 0.6, accuracy: 1e-6)
        XCTAssertEqual(v.y, 0.8, accuracy: 1e-6)
        XCTAssertEqual(v.z, 0, accuracy: 1e-6)

        XCTAssertEqual(SceneMath.normalized(SIMD3<Float>(0, 0, 0)), SIMD3<Float>(1, 0, 0))
        XCTAssertEqual(SceneMath.normalized(SIMD3<Float>(5e-7, 0, 0)), SIMD3<Float>(1, 0, 0))
        XCTAssertEqual(
            SceneMath.normalized(SIMD3<Float>(5e-6, 0, 0), eps: 1e-5, fallback: SIMD3<Float>(0, -1, 0)),
            SIMD3<Float>(0, -1, 0)
        )
        XCTAssertEqual(
            SceneMath.normalized(SIMD3<Float>(0, 0, 0), eps: 1e-5, fallback: SIMD3<Float>(0, 0, 1)),
            SIMD3<Float>(0, 0, 1)
        )
    }

    func testDoubleArrayNormalizedDefaultAndCustom() {
        let unit = SceneMath.normalized([0.0, 0.0, 1.0])
        XCTAssertEqual(unit.count, 3)
        XCTAssertEqual(unit[0], 0.0, accuracy: 1e-12)
        XCTAssertEqual(unit[1], 0.0, accuracy: 1e-12)
        XCTAssertEqual(unit[2], 1.0, accuracy: 1e-12)

        let v = SceneMath.normalized([3.0, 4.0, 0.0])
        XCTAssertEqual(v[0], 0.6, accuracy: 1e-12)
        XCTAssertEqual(v[1], 0.8, accuracy: 1e-12)
        XCTAssertEqual(v[2], 0.0, accuracy: 1e-12)

        XCTAssertEqual(SceneMath.normalized([0.0, 0.0, 0.0]), [0, 0, 1])
        XCTAssertEqual(SceneMath.normalized([1e-13, 0.0, 0.0]), [0, 0, 1])
        XCTAssertEqual(
            SceneMath.normalized([5e-10, 0.0, 0.0], eps: 1e-9, fallback: [0.0, 0.0, 0.0]),
            [0.0, 0.0, 0.0]
        )
        XCTAssertEqual(
            SceneMath.normalized([0.0, 0.0, 0.0], eps: 1e-12, fallback: [0, 0, 1]),
            [0, 0, 1]
        )
        XCTAssertEqual(SceneMath.normalized([1.0, 2.0]), [0, 0, 1])
    }

    func testQuatNormalizedNonUnitAndNearZero() {
        let s = Quat(0, 0, 3, 4).normalized()
        XCTAssertEqual(s.x, 0, accuracy: 1e-6)
        XCTAssertEqual(s.y, 0, accuracy: 1e-6)
        XCTAssertEqual(s.z, 0.6, accuracy: 1e-6)
        XCTAssertEqual(s.w, 0.8, accuracy: 1e-6)
        XCTAssertEqual(Quat(0, 0, 0, 0).normalized(), .identity)
        XCTAssertEqual(Quat(1e-7, 0, 0, 0).normalized(), .identity)
        let custom = Quat(1, 0, 0, 0)
        XCTAssertEqual(
            Quat(1e-4, 0, 0, 0).normalized(eps: 1e-3, fallback: custom),
            custom
        )
    }

    func testSmoothstepCurveAndEqualEdgeGuard() {
        XCTAssertEqual(SceneMath.smoothstep(0, 1, -0.5), 0, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0, 1, 0), 0, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0, 1, 0.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0, 1, 1), 1, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0, 1, 2), 1, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(2, 6, 3), 0.15625, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0.5, 0.5, 0.49), 0, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0.5, 0.5, 0.5), 1, accuracy: 1e-6)
        XCTAssertEqual(SceneMath.smoothstep(0.5, 0.5, 0.51), 1, accuracy: 1e-6)
    }

    func testComposeTrsMatrixColumnMajor() {
        let pos = Vec3(10, 20, 30)
        let rot = Quat.aroundZ(Float.pi / 2)
        var out = [Float](repeating: 0, count: 16)
        SceneMath.composeTrsMatrix(
            position: pos, rotation: rot, sx: 2, sy: 3, sz: 4, into: &out
        )
        let expected: [Float] = [
            0, 2, 0, 0, -3, 0, 0, 0,
            0, 0, 4, 0, 10, 20, 30, 1,
        ]
        for i in 0 ..< 16 {
            XCTAssertEqual(out[i], expected[i], accuracy: 1e-5, "index \(i)")
        }
        var scalar = [Float](repeating: 0, count: 16)
        SceneMath.composeTrsMatrix(
            px: pos.x, py: pos.y, pz: pos.z,
            qx: rot.x, qy: rot.y, qz: rot.z, qw: rot.w,
            sx: 2, sy: 3, sz: 4, into: &scalar
        )
        for i in 0 ..< 16 {
            XCTAssertEqual(scalar[i], expected[i], accuracy: 1e-5)
        }
        var uniform = [Float](repeating: 0, count: 16)
        SceneMath.composeTrsMatrix(
            position: Vec3(1, 2, 3), rotation: .identity,
            scale: 5, into: &uniform
        )
        let expectedUniform: [Float] = [
            5, 0, 0, 0, 0, 5, 0, 0,
            0, 0, 5, 0, 1, 2, 3, 1,
        ]
        for i in 0 ..< 16 {
            XCTAssertEqual(uniform[i], expectedUniform[i], accuracy: 1e-6)
        }
    }

    func testNormalizeVec3ArrayInPlaceFallback() {
        var arr: [Float] = [3, 4, 0, 0, 0, 0, 1, 1, 1]
        SceneMath.normalizeVec3Array(
            &arr, eps: 1e-6, fallback: Vec3(0, 1, 0)
        )
        let inv = 1 / sqrt(Float(3))
        let expected: [Float] = [0.6, 0.8, 0, 0, 1, 0, inv, inv, inv]
        for i in 0 ..< 9 {
            XCTAssertEqual(arr[i], expected[i], accuracy: 1e-6)
        }
    }

    func testComputeSmoothNormalsBoundsAndFallbacks() {
        let positions: [Float] = [
            0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 1, 0, 5, 5, 5,
        ]
        let indices = [0, 1, 2, 1, 3, 2, 0, 99, 1, -1, 0, 1]
        let n = SceneMath.computeSmoothNormals(
            positions: positions, indices: indices
        )
        XCTAssertEqual(n.count, positions.count)
        for v in 0 ..< 5 {
            XCTAssertEqual(n[v * 3], 0, accuracy: 1e-6)
            XCTAssertEqual(n[v * 3 + 1], 0, accuracy: 1e-6)
            XCTAssertEqual(n[v * 3 + 2], 1, accuracy: 1e-6)
        }
        let y = SceneMath.computeSmoothNormals(
            positions: positions, indices: indices,
            fallback: Vec3(0, 1, 0)
        )
        XCTAssertEqual(y[12], 0, accuracy: 1e-6)
        XCTAssertEqual(y[13], 1, accuracy: 1e-6)
        XCTAssertEqual(y[14], 0, accuracy: 1e-6)
        var prev = [Float](repeating: 0, count: 15)
        prev[13] = 3
        prev[14] = 4
        let w = SceneMath.computeSmoothNormals(
            positions: positions, indices: indices,
            fallbackNormals: prev
        )
        XCTAssertEqual(w[12], 0, accuracy: 1e-6)
        XCTAssertEqual(w[13], 0.6, accuracy: 1e-6)
        XCTAssertEqual(w[14], 0.8, accuracy: 1e-6)
    }
}
