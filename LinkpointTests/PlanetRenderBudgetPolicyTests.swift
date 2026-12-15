import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 597: planet render budgets, trim, pacing, and
/// Metal pre-flight (Android PR #798 translated to iOS).
final class PlanetRenderBudgetPolicyTests: XCTestCase {
    private typealias Policy = PlanetRenderBudgetPolicy

    func testConstrainedProfile() {
        let profile = Policy.resolveProfile(deviceTier: .constrained)
        XCTAssertEqual(profile.mesh.terrain, 24)
        XCTAssertEqual(profile.mesh.sea, 16)
        XCTAssertTrue(profile.postProcessingEnabled)
        XCTAssertFalse(profile.antiAliasingEnabled)
        XCTAssertFalse(profile.temporalDitheringEnabled)
        XCTAssertTrue(profile.capTo30Fps)
        XCTAssertEqual(profile.preferredFramesPerSecond, 30)
        XCTAssertEqual(profile.resolution.minScale, 0.60, accuracy: 1e-4)
        XCTAssertEqual(profile.resolution.maxScale, 1.0, accuracy: 1e-4)
        XCTAssertTrue(profile.resolution.enabled)
    }

    func testStandardAndHighEndProfiles() {
        for tier in [PlanetDeviceTier.standard, .highEnd] {
            let normal = Policy.resolveProfile(deviceTier: tier)
            XCTAssertEqual(normal.mesh.terrain, 48)
            XCTAssertEqual(normal.mesh.sea, 32)
            XCTAssertTrue(normal.antiAliasingEnabled)
            XCTAssertTrue(normal.temporalDitheringEnabled)
            XCTAssertFalse(normal.capTo30Fps)
            XCTAssertNil(normal.preferredFramesPerSecond)
            XCTAssertEqual(
                normal.resolution.minScale,
                WorldRenderOptimization.defaultDynamicResMinScale,
                accuracy: 1e-4
            )
            XCTAssertEqual(normal.resolution.maxScale, 1.0, accuracy: 1e-4)

            let pre = Policy.resolveProfile(
                deviceTier: tier, thermalTier: .preThrottle
            )
            XCTAssertTrue(pre.antiAliasingEnabled)
            XCTAssertTrue(pre.temporalDitheringEnabled)
            XCTAssertFalse(pre.capTo30Fps)
            XCTAssertEqual(pre.resolution.maxScale, 0.90, accuracy: 1e-4)
            XCTAssertTrue(pre.resolution.capOptionalPostFx)

            let throttled = Policy.resolveProfile(
                deviceTier: tier, thermalTier: .throttled
            )
            XCTAssertFalse(throttled.antiAliasingEnabled)
            XCTAssertFalse(throttled.temporalDitheringEnabled)
            XCTAssertTrue(throttled.capTo30Fps)
            XCTAssertEqual(
                throttled.resolution.minScale,
                WorldRenderOptimization.batterySaverMinResScale,
                accuracy: 1e-4
            )
            XCTAssertEqual(
                throttled.resolution.maxScale,
                WorldRenderOptimization.batterySaverMaxResScale,
                accuracy: 1e-4
            )

            let lowPower = Policy.resolveProfile(
                deviceTier: tier, lowPowerModeEnabled: true
            )
            XCTAssertTrue(lowPower.capTo30Fps)
            XCTAssertTrue(lowPower.antiAliasingEnabled)
            XCTAssertEqual(lowPower.resolution.minScale, 0.50, accuracy: 1e-4)
            XCTAssertEqual(lowPower.resolution.maxScale, 0.72, accuracy: 1e-4)
        }
    }

    func testPictureInPictureProfileAndPrecedence() {
        let pip = Policy.resolveProfile(
            deviceTier: .highEnd, pictureInPicture: true
        )
        XCTAssertTrue(pip.capTo30Fps)
        XCTAssertEqual(pip.resolution.minScale, 0.50, accuracy: 1e-4)
        XCTAssertEqual(pip.resolution.maxScale, 0.65, accuracy: 1e-4)
        XCTAssertFalse(pip.resolution.highQualityUpscaling)
        // PiP outranks Low Power / throttled resolution caps.
        let pipThrottled = Policy.resolveProfile(
            deviceTier: .standard, lowPowerModeEnabled: true,
            thermalTier: .throttled, pictureInPicture: true
        )
        XCTAssertEqual(pipThrottled.resolution.maxScale, 0.65, accuracy: 1e-4)
        XCTAssertFalse(pipThrottled.antiAliasingEnabled)
    }

    func testMeshVertexCounts() {
        let constrained = Policy.meshResolution(for: .constrained)
        XCTAssertEqual(constrained.terrainVertexCount, 6 * 25 * 25)
        XCTAssertEqual(constrained.seaVertexCount, 6 * 17 * 17)
        XCTAssertEqual(constrained.totalVertexCount, 5_484)
        let full = Policy.meshResolution(for: .standard)
        XCTAssertEqual(full.terrainVertexCount, 6 * 49 * 49)
        XCTAssertEqual(full.seaVertexCount, 6 * 33 * 33)
        XCTAssertEqual(full.totalVertexCount, 20_940)
        let reduction = 1.0 - Double(constrained.totalVertexCount)
            / Double(full.totalVertexCount)
        XCTAssertGreaterThanOrEqual(reduction, 0.70)
    }

    func testResolveMeshResolutionBands() {
        XCTAssertEqual(
            Policy.resolveMeshResolution(
                band: .midOrAbove, powerConstrained: false,
                deviceTier: .constrained
            ).terrain, 24
        )
        XCTAssertEqual(
            Policy.resolveMeshResolution(
                band: .low, powerConstrained: false,
                deviceTier: .highEnd
            ).terrain, 24
        )
        XCTAssertEqual(
            Policy.resolveMeshResolution(
                band: .midOrAbove, powerConstrained: true,
                deviceTier: .standard
            ).sea, 16
        )
        let lowMid = Policy.resolveMeshResolution(
            band: .lowMid, powerConstrained: false, deviceTier: .standard
        )
        XCTAssertEqual(lowMid.terrain, 36)
        XCTAssertEqual(lowMid.sea, 24)
        XCTAssertEqual(
            Policy.resolveMeshResolution(
                band: .midOrAbove, powerConstrained: false,
                deviceTier: .highEnd
            ).terrain, 48
        )
    }

    func testAntiAliasingGateCoversFxaaTaaMsaa() {
        let reduced = Policy.resolveProfile(deviceTier: .constrained)
        XCTAssertFalse(reduced.fxaaEnabled(requested: true))
        XCTAssertFalse(reduced.taaEnabled(requested: true))
        XCTAssertEqual(reduced.effectiveMsaaSampleCount(requested: 4), 1)
        XCTAssertFalse(reduced.temporalDithering(requested: true))
        let full = Policy.resolveProfile(deviceTier: .standard)
        XCTAssertTrue(full.fxaaEnabled(requested: true))
        XCTAssertFalse(full.fxaaEnabled(requested: false))
        XCTAssertEqual(full.effectiveMsaaSampleCount(requested: 4), 4)
        XCTAssertEqual(full.effectiveMsaaSampleCount(requested: 0), 1)
    }

    func testPacingSkipsIntermediateVsyncsWhenCapped() {
        let capped = Policy.resolveProfile(deviceTier: .constrained)
        let step: Int64 = 16_666_667
        var rendered = 0
        var last: Int64 = 0
        for tick in 0 ..< 60 {
            let frame = 1_000_000_000 + Int64(tick) * step
            if Policy.shouldRenderFrame(
                profile: capped, frameTimeNanos: frame,
                lastRenderedFrameNanos: last
            ) {
                rendered += 1
                last = frame
            }
        }
        XCTAssertEqual(rendered, 30)
        let uncapped = Policy.resolveProfile(deviceTier: .highEnd)
        XCTAssertTrue(Policy.shouldRenderFrame(
            profile: uncapped, frameTimeNanos: 1_000_000_000 + step,
            lastRenderedFrameNanos: 1_000_000_000
        ))
        // Cubemap capture bypasses the cap; clock jumps render.
        XCTAssertTrue(Policy.shouldRenderFrame(
            profile: capped, frameTimeNanos: 1_000_000_000 + step,
            lastRenderedFrameNanos: 1_000_000_000,
            capturingCubemap: true
        ))
        XCTAssertTrue(Policy.shouldRenderFrame(
            profile: capped, frameTimeNanos: 5,
            lastRenderedFrameNanos: 1_000_000_000
        ))
    }

    func testTrimTierFractionsAndSignalMapping() {
        XCTAssertEqual(
            PlanetMemoryTrimTier.moderate.gpuTextureBudgetFraction, 0.75
        )
        XCTAssertEqual(
            PlanetMemoryTrimTier.normal.gpuTextureBudgetFraction, 0.50
        )
        XCTAssertEqual(
            PlanetMemoryTrimTier.aggressive.gpuTextureBudgetFraction, 0.0
        )
        XCTAssertTrue(PlanetMemoryTrimTier.aggressive.isAggressive)
        XCTAssertFalse(PlanetMemoryTrimTier.normal.isAggressive)
        XCTAssertEqual(
            PlanetMemoryTrimTier.tier(
                memoryWarning: true, sceneBackgrounded: true
            ), .aggressive
        )
        XCTAssertEqual(
            PlanetMemoryTrimTier.tier(
                memoryWarning: false, sceneBackgrounded: true
            ), .normal
        )
        XCTAssertNil(PlanetMemoryTrimTier.tier(
            memoryWarning: false, sceneBackgrounded: false
        ))
    }

    func testPendingTrimCoalescesToMostSevere() {
        var pending = PlanetPendingTrim()
        XCTAssertFalse(pending.isPending)
        pending.request(.moderate)
        pending.request(.aggressive)
        pending.request(.normal)
        XCTAssertEqual(pending.pending, .aggressive)
        XCTAssertEqual(pending.consume(), .aggressive)
        XCTAssertNil(pending.consume())
        pending.request(.normal)
        pending.cancel()
        XCTAssertFalse(pending.isPending)
    }

    func testTrimDrainPlan() {
        XCTAssertNil(PlanetTrimPolicy.drainPlan(
            pending: nil, started: true, destroyed: false
        ))
        XCTAssertNil(PlanetTrimPolicy.drainPlan(
            pending: .aggressive, started: false, destroyed: true
        ))
        let running = PlanetTrimPolicy.drainPlan(
            pending: .normal, started: true, destroyed: false
        )
        XCTAssertEqual(running?.trimMaterialCachesAggressively, false)
        XCTAssertEqual(running?.flushAndWait, false)
        let stopped = PlanetTrimPolicy.drainPlan(
            pending: .aggressive, started: false, destroyed: false
        )
        XCTAssertEqual(stopped?.trimMaterialCachesAggressively, true)
        XCTAssertEqual(stopped?.flushAndWait, true)
    }

    func testTrimRegistryKeepsPlanetAndSecondLifeSeparate() {
        final class Box {}
        let planet = Box()
        let sl = Box()
        let other = Box()
        var registry = PlanetTrimRegistry()
        registry.register(kind: .secondLife, id: ObjectIdentifier(sl))
        registry.register(kind: .planet, id: ObjectIdentifier(planet))
        // Registering the planet renderer must not evict Second Life.
        XCTAssertEqual(
            registry.trimRecipients,
            [ObjectIdentifier(planet), ObjectIdentifier(sl)]
        )
        XCTAssertEqual(
            registry.gpuCacheInvalidationTarget(
                flushTextures: true, flushGeometry: false
            ),
            ObjectIdentifier(sl)
        )
        XCTAssertNil(registry.gpuCacheInvalidationTarget(
            flushTextures: false, flushGeometry: false
        ))
        // Unregistering a non-current identity is a no-op.
        registry.unregister(kind: .planet, id: ObjectIdentifier(other))
        XCTAssertEqual(registry.planetID, ObjectIdentifier(planet))
        registry.unregister(kind: .planet, id: ObjectIdentifier(planet))
        XCTAssertEqual(registry.trimRecipients, [ObjectIdentifier(sl)])
        registry.unregister(kind: .secondLife, id: ObjectIdentifier(sl))
        XCTAssertTrue(registry.trimRecipients.isEmpty)
        XCTAssertNil(registry.gpuCacheInvalidationTarget(
            flushTextures: true, flushGeometry: true
        ))
    }

    func testPreFlightMetalParameters() {
        let ok = PlanetPreFlightPolicy.evaluate(
            metalSupported: true, filamentInitFailed: false
        )
        XCTAssertTrue(ok.isSupported)
        XCTAssertTrue(ok.mayInitializeNativeGraphics)
        XCTAssertTrue(ok.mayConstructRenderer)
        XCTAssertFalse(ok.showsRequirementNotice)

        let noMetal = PlanetPreFlightPolicy.evaluate(
            metalSupported: false, filamentInitFailed: false
        )
        XCTAssertEqual(noMetal.blockReason, .metalUnavailable)
        XCTAssertFalse(noMetal.mayInitializeNativeGraphics)
        XCTAssertFalse(noMetal.mayConstructRenderer)
        XCTAssertTrue(noMetal.showsRequirementNotice)
        XCTAssertTrue(noMetal.leaveControlEnabled)
        XCTAssertFalse(noMetal.reportsBug)

        // A known init failure is never masked by Metal support.
        let initFailed = PlanetPreFlightPolicy.evaluate(
            metalSupported: true, filamentInitFailed: true
        )
        XCTAssertEqual(initFailed.blockReason, .filamentInitFailed)
        XCTAssertFalse(initFailed.isSupported)
        XCTAssertTrue(initFailed.leaveControlEnabled)
    }
}
