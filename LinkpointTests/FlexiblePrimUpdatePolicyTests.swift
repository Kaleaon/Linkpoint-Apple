import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 665 — flexible-prim update culling/cadence policy
/// (Android PR #1057, d3ba73cb `SharedFlexiblePrimPolicy`).
/// Numbers are Android's verbatim; the iOS seams are
/// AdaptiveBudgetTier / ThermalHeadroomTier / FrustumCuller.
final class FlexiblePrimUpdatePolicyTests: XCTestCase {
    func testStepDivisorTable() {
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(tier: .full),
            1
        )
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(tier: .balanced),
            2
        )
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(tier: .conserve),
            3
        )
    }

    func testBatterySaverAndThermalOnlyRaiseDivisor() {
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: .full,
                batterySaverEnabled: true
            ),
            4
        )
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: .conserve,
                batterySaverEnabled: true,
                thermalTier: .throttled
            ),
            4
        )
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: .full,
                thermalTier: .throttled
            ),
            3
        )
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: .balanced,
                thermalTier: .throttled
            ),
            3
        )
        // Pre-throttle is the proactive step for scale/post-FX; it
        // does not step flexi cadence (Android THROTTLING only).
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: .full,
                thermalTier: .preThrottle
            ),
            1
        )
    }

    func testStaggerSlotsAndFloorMod() {
        for frame in Int64(0) ..< 4 {
            XCTAssertTrue(
                FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                    localId: 7,
                    frameIndex: frame,
                    stepDivisor: 1
                )
            )
        }
        // Divisor 2: even ids on even frames only.
        XCTAssertTrue(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: 10,
                frameIndex: 4,
                stepDivisor: 2
            )
        )
        XCTAssertFalse(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: 10,
                frameIndex: 5,
                stepDivisor: 2
            )
        )
        XCTAssertTrue(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: 11,
                frameIndex: 5,
                stepDivisor: 2
            )
        )
        // Negative ids/frames floor-mod like Java Math.floorMod.
        XCTAssertEqual(FlexiblePrimUpdatePolicy.floorMod(-1, 4), 3)
        XCTAssertEqual(FlexiblePrimUpdatePolicy.floorMod(-8, 4), 0)
        XCTAssertTrue(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: -1,
                frameIndex: 3,
                stepDivisor: 4
            )
        )
        XCTAssertFalse(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: -1,
                frameIndex: 0,
                stepDivisor: 4
            )
        )
        // Degenerate divisor clamps to every-frame.
        XCTAssertTrue(
            FlexiblePrimUpdatePolicy.shouldStepOnFrame(
                localId: 3,
                frameIndex: 9,
                stepDivisor: 0
            )
        )
    }

    func testExpandedBoundingRadiusFloorAndBendPadding() {
        // Default flex, zero extents: bend padding is below the
        // 0.5 m frustum-radius floor.
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.expandedBoundingRadius(
                worldHalfExtents: .zero,
                scale: CameraVec3(x: 1, y: 1, z: 1),
                flex: FlexibleParams()
            ),
            0.5,
            accuracy: 1e-6
        )
        // softness 3, tension 0.25, wind 5, force x 1, gravity 0:
        // flexScale 1.28, bend (7.68, 6.4, 0), local 9.99712,
        // max scale 2, base radius 1 -> 20.99424.
        var flex = FlexibleParams()
        flex.softness = 3
        flex.tension = 0.25
        flex.wind = 5
        flex.gravity = 0
        flex.force = CameraVec3(x: 1, y: 0, z: 0)
        XCTAssertEqual(
            FlexiblePrimUpdatePolicy.expandedBoundingRadius(
                worldHalfExtents: CameraVec3(x: 1, y: 0, z: 0),
                scale: CameraVec3(x: 2, y: 1, z: 1),
                flex: flex
            ),
            20.99424,
            accuracy: 1e-4
        )
    }

    func testDistanceGateAt48Meters() {
        let flex = FlexibleParams()
        func update(atX x: Float) -> Bool {
            FlexiblePrimUpdatePolicy.shouldUpdateFlexiPrim(
                localId: 1,
                worldCenterPos: CameraVec3(x: x, y: 0, z: 0),
                worldHalfExtents: CameraVec3(x: 0.5, y: 0.5, z: 0.5),
                scale: CameraVec3(x: 1, y: 1, z: 1),
                flex: flex,
                cameraPos: .zero,
                frustumCuller: nil,
                frameIndex: 0,
                stepDivisor: 1
            )
        }
        XCTAssertTrue(update(atX: 48))
        XCTAssertFalse(update(atX: 48.01))
        XCTAssertTrue(update(atX: 10))
    }

    func testFrustumGateAndNearCameraGuard() {
        // Camera at origin looking +X.
        let pose = CameraPose(
            eye: SIMD3<Float>(0, 0, 0),
            center: SIMD3<Float>(10, 0, 0),
            up: SIMD3<Float>(0, 0, 1),
            fovYDegrees: 60
        )
        let culler = FrustumCuller.fromCamera(pose: pose, aspect: 1)
        let flex = FlexibleParams()
        func update(atX x: Float) -> Bool {
            FlexiblePrimUpdatePolicy.shouldUpdateFlexiPrim(
                localId: 1,
                worldCenterPos: CameraVec3(x: x, y: 0, z: 0),
                worldHalfExtents: CameraVec3(x: 0.5, y: 0.5, z: 0.5),
                scale: CameraVec3(x: 1, y: 1, z: 1),
                flex: flex,
                cameraPos: .zero,
                frustumCuller: culler,
                frameIndex: 0,
                stepDivisor: 1
            )
        }
        XCTAssertTrue(update(atX: 20)) // in frustum
        XCTAssertFalse(update(atX: -20)) // behind, past near guard
        XCTAssertTrue(update(atX: -5)) // behind but inside 8 m guard
    }

    func testScratchBuffersGrowOnly() {
        let buffers = FlexiScratchBuffers()
        XCTAssertEqual(buffers.positions.count, 0)
        XCTAssertEqual(buffers.boundsMinMax.count, 6)
        buffers.ensureCapacity(vertexCount: 10)
        XCTAssertEqual(buffers.positions.count, 30)
        XCTAssertEqual(buffers.normals.count, 30)
        buffers.ensureCapacity(vertexCount: 4)
        XCTAssertEqual(buffers.positions.count, 30)
        buffers.ensureCapacity(vertexCount: 11)
        XCTAssertEqual(buffers.positions.count, 33)
    }
}
