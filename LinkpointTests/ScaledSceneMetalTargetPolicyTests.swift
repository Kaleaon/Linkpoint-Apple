import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 594 (iOS): scaled-scene Metal target
// vectors for Android PR #662. UNVERIFIED-ON-APPLE.

final class ScaledSceneMetalTargetPolicyTests: XCTestCase {
    private typealias P = ScaledSceneMetalTargetPolicy

    func testCapabilityGate() {
        let ok = P.capability(
            metalTargetSupported: true, targetBroken: false
        )
        XCTAssertTrue(ok.dynamicResolutionEnabled)
        XCTAssertNil(ok.badge)
        XCTAssertNil(ok.unsupportedSummary)
        for (supported, broken) in [(false, false), (true, true), (false, true)] {
            let no = P.capability(
                metalTargetSupported: supported, targetBroken: broken
            )
            XCTAssertFalse(no.dynamicResolutionEnabled)
            XCTAssertNotNil(no.badge)
            XCTAssertNotNil(no.unsupportedSummary)
        }
    }

    func testQuantizeLadderAndNonFiniteFailsClosed() {
        XCTAssertEqual(P.quantizeScale(0.1), 0.50, accuracy: 1e-4)
        XCTAssertEqual(P.quantizeScale(0.72), 0.72, accuracy: 1e-4)
        XCTAssertEqual(P.quantizeScale(0.84), 0.80, accuracy: 1e-4)
        XCTAssertEqual(P.quantizeScale(2), 1.00, accuracy: 1e-4)
        XCTAssertEqual(P.quantizeScale(.nan), 1.00, accuracy: 1e-4)
        XCTAssertEqual(P.quantizeScale(.infinity), 1.00, accuracy: 1e-4)
    }

    func testResolveTargetScaleLoadPressure() {
        let profile = P.Profile(enabled: true, minScale: 0.5, maxScale: 0.9)
        XCTAssertEqual(
            P.resolveTargetScale(
                profile: profile, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 16,
                targetFrameTimeMs: 16.7
            ),
            0.9, accuracy: 1e-4
        )
        // sqrt(16.7/33.4) = 0.707, inside [0.5, 0.9].
        XCTAssertEqual(
            P.resolveTargetScale(
                profile: profile, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 33.4,
                targetFrameTimeMs: 16.7
            ),
            0.7071, accuracy: 1e-3
        )
        XCTAssertEqual(
            P.resolveTargetScale(
                profile: P.Profile(
                    enabled: false, minScale: 0.5, maxScale: 0.5
                ),
                metalTargetSupported: true, targetBroken: false,
                emaFrameTimeMs: 99, targetFrameTimeMs: 16.7
            ),
            1.0, accuracy: 1e-4
        )
        XCTAssertEqual(
            P.resolveTargetScale(
                profile: profile, metalTargetSupported: true,
                targetBroken: true, emaFrameTimeMs: 99,
                targetFrameTimeMs: 16.7
            ),
            1.0, accuracy: 1e-4
        )
    }

    func testControllerHysteresisCooldownAndFallback() {
        let conserve = P.Profile(enabled: true, minScale: 0.5, maxScale: 0.72)
        let full = P.Profile(enabled: true, minScale: 0.5, maxScale: 1.0)
        let c = P.Controller()
        let t0: Int64 = 1_000_000_000
        XCTAssertEqual(
            c.update(
                profile: conserve, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 30,
                targetFrameTimeMs: 33.33, nowNanos: t0
            ),
            0.72, accuracy: 1e-4
        )
        // Cooldown blocks the jump back to native.
        XCTAssertEqual(
            c.update(
                profile: full, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 10,
                targetFrameTimeMs: 16.7, nowNanos: t0 + 100_000_000
            ),
            0.72, accuracy: 1e-4
        )
        // Backwards clock is inside cooldown, not a bypass.
        XCTAssertEqual(
            c.update(
                profile: full, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 10,
                targetFrameTimeMs: 16.7, nowNanos: t0 - 1
            ),
            0.72, accuracy: 1e-4
        )
        // Broken target falls back immediately, cooldown or not.
        XCTAssertEqual(
            c.update(
                profile: conserve, metalTargetSupported: true,
                targetBroken: true, emaFrameTimeMs: 30,
                targetFrameTimeMs: 33.33, nowNanos: t0 + 16_000_000
            ),
            1.0, accuracy: 1e-4
        )
    }

    func testControllerDefersWhileSceneInactive() {
        let conserve = P.Profile(enabled: true, minScale: 0.5, maxScale: 0.72)
        let c = P.Controller()
        XCTAssertEqual(
            c.update(
                profile: conserve, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 30,
                targetFrameTimeMs: 33.33, nowNanos: 1_000_000_000,
                sceneActive: false
            ),
            1.0, accuracy: 1e-4
        )
        XCTAssertEqual(
            c.update(
                profile: conserve, metalTargetSupported: true,
                targetBroken: false, emaFrameTimeMs: 30,
                targetFrameTimeMs: 33.33, nowNanos: 1_016_000_000
            ),
            0.72, accuracy: 1e-4
        )
    }

    func testScaledDimensionsEvenAndValidated() {
        XCTAssertEqual(
            P.scaledDimensions(
                nativeWidth: 1080, nativeHeight: 2400,
                scale: 1, maxDimension: 16384
            ),
            P.Dimensions(width: 1080, height: 2400)
        )
        let scaled = P.scaledDimensions(
            nativeWidth: 1080, nativeHeight: 2400,
            scale: 0.72, maxDimension: 16384
        )
        XCTAssertEqual(scaled?.width, 778)
        XCTAssertEqual(scaled?.height, 1728)
        XCTAssertNil(P.scaledDimensions(
            nativeWidth: 0, nativeHeight: 2400,
            scale: 0.72, maxDimension: 16384
        ))
        XCTAssertNil(P.scaledDimensions(
            nativeWidth: 20000, nativeHeight: 2400,
            scale: 0.72, maxDimension: 16384
        ))
        XCTAssertNil(P.scaledDimensions(
            nativeWidth: 1080, nativeHeight: 2400,
            scale: .nan, maxDimension: 16384
        ))
    }

    func testAllocationPlanOnlySceneWhenAuxiliaryOff() {
        let scene = P.Dimensions(width: 778, height: 1728)
        let scaledOnly = P.allocationPlan(
            metalTargetSupported: true, targetBroken: false,
            scene: scene, wantOffscreenScene: true,
            wantBloom: false, wantDofDepth: false,
            colorFormat: .bgra8Unorm, depthFormat: .depth32Float,
            depthSampleable: true
        )
        XCTAssertTrue(scaledOnly.allocateSceneTarget)
        XCTAssertFalse(scaledOnly.allocateBloomTargets)
        XCTAssertFalse(scaledOnly.allocateDofTargets)
        XCTAssertFalse(scaledOnly.allocateDepthTexture)
        XCTAssertEqual(scaledOnly.half, P.Dimensions(width: 389, height: 864))

        let dof = P.allocationPlan(
            metalTargetSupported: true, targetBroken: false,
            scene: P.Dimensions(width: 972, height: 2160),
            wantOffscreenScene: true, wantBloom: false,
            wantDofDepth: true, colorFormat: .rgba16Float,
            depthFormat: .depth32Float, depthSampleable: true
        )
        XCTAssertTrue(dof.allocateDofTargets)
        XCTAssertTrue(dof.allocateDepthTexture)
        XCTAssertFalse(dof.allocateBloomTargets)
    }

    func testAllocationPlanFailsClosedIncomplete() {
        let scene = P.Dimensions(width: 778, height: 1728)
        let unsupportedDepth = P.allocationPlan(
            metalTargetSupported: true, targetBroken: false,
            scene: scene, wantOffscreenScene: true,
            wantBloom: true, wantDofDepth: true,
            colorFormat: .bgra8Unorm, depthFormat: .unsupported,
            depthSampleable: false
        )
        XCTAssertFalse(unsupportedDepth.allocateSceneTarget)
        XCTAssertNotNil(unsupportedDepth.failureReason)
        let broken = P.allocationPlan(
            metalTargetSupported: true, targetBroken: true,
            scene: scene, wantOffscreenScene: true,
            wantBloom: true, wantDofDepth: true,
            colorFormat: .bgra8Unorm, depthFormat: .depth32Float,
            depthSampleable: true
        )
        XCTAssertFalse(broken.allocateSceneTarget)
        let tiny = P.allocationPlan(
            metalTargetSupported: true, targetBroken: false,
            scene: P.Dimensions(width: 8, height: 8),
            wantOffscreenScene: true, wantBloom: false,
            wantDofDepth: false, colorFormat: .bgra8Unorm,
            depthFormat: .depth32Float, depthSampleable: true
        )
        XCTAssertFalse(tiny.allocateSceneTarget)
    }

    func testCompositePathAndMemoryWarning() {
        let scene = P.Dimensions(width: 778, height: 1728)
        let scaledOnly = P.allocationPlan(
            metalTargetSupported: true, targetBroken: false,
            scene: scene, wantOffscreenScene: true,
            wantBloom: false, wantDofDepth: false,
            colorFormat: .bgra8Unorm, depthFormat: .depth32Float,
            depthSampleable: true
        )
        XCTAssertEqual(
            P.compositePath(
                plan: scaledOnly, postProcessingActive: false,
                sceneActive: true
            ),
            .linearBlitToDrawable
        )
        XCTAssertEqual(
            P.compositePath(
                plan: scaledOnly, postProcessingActive: true,
                sceneActive: true
            ),
            .postCompositeToDrawable
        )
        XCTAssertEqual(
            P.compositePath(
                plan: scaledOnly, postProcessingActive: false,
                sceneActive: false
            ),
            .deferUntilSceneActive
        )
        XCTAssertEqual(
            P.memoryWarningAction(plan: scaledOnly), .releaseScene
        )
        XCTAssertTrue(P.compositeIsLinear)
        XCTAssertTrue(P.hudDrawsAtNativeSizeAfterComposite)
        XCTAssertEqual(P.minimumTouchTarget, 44)
    }

    func testEffectiveDrawDistanceFloor() {
        XCTAssertEqual(
            P.effectiveDrawDistanceMeters(
                userMeters: 160, drawDistanceScale: 1
            ),
            160, accuracy: 1e-3
        )
        XCTAssertEqual(
            P.effectiveDrawDistanceMeters(
                userMeters: 160, drawDistanceScale: 0.8
            ),
            128, accuracy: 1e-3
        )
        XCTAssertEqual(
            P.effectiveDrawDistanceMeters(
                userMeters: 80, drawDistanceScale: 0.6
            ),
            64, accuracy: 1e-3
        )
        XCTAssertEqual(
            P.effectiveDrawDistanceMeters(
                userMeters: 48, drawDistanceScale: 0.6
            ),
            48, accuracy: 1e-3
        )
        XCTAssertEqual(
            P.effectiveDrawDistanceMeters(
                userMeters: 160, drawDistanceScale: .nan
            ),
            160, accuracy: 1e-3
        )
    }

    func testGovernorCapsAndTelemetry() {
        XCTAssertEqual(
            P.governorCaps(thermal: .elevated, gpuOverloaded: false),
            P.GovernorCaps(drawDistanceScale: 0.8, maxRenderScale: 0.9)
        )
        XCTAssertEqual(
            P.governorCaps(thermal: .throttling, gpuOverloaded: false),
            P.GovernorCaps(drawDistanceScale: 0.6, maxRenderScale: 0.72)
        )
        XCTAssertNil(P.governorCaps(thermal: .none, gpuOverloaded: false))
        XCTAssertEqual(
            P.appliedRenderScalePercent(
                appliedScale: 0.72, offscreenAllocated: true
            ), 72
        )
        XCTAssertEqual(
            P.appliedRenderScalePercent(
                appliedScale: 0.72, offscreenAllocated: false
            ), 100
        )
    }
}
