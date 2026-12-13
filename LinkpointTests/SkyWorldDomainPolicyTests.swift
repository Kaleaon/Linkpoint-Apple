// Linkpoint for iOS — sky world-domain policy tests (mirror cycle 414, STAGED).
// XCTest mirror of the Android 96331384 goldens
// (FilamentAtmosphereMaterialsTest + FilamentRenderPolicyTest additions).
// NOT executed here (no Xcode) — Apple proof pending.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SkyWorldDomainPolicyTests: XCTestCase {
    func testMaterialContractIsWorldDomainDepthCulledNoDepthWrite() {
        XCTAssertEqual(SkyWorldDomainPolicy.vertexDomain, "world")
        XCTAssertTrue(SkyWorldDomainPolicy.depthCulling)
        XCTAssertFalse(SkyWorldDomainPolicy.depthWrite)
    }

    func testDomeRadiiNestInsideFarPlaneBeyondDrawDistance() {
        XCTAssertEqual(SkyWorldDomainPolicy.skyDomeRadiusMeters, 1060)
        XCTAssertEqual(SkyWorldDomainPolicy.starsAuroraDomeRadiusMeters, 1050)
        XCTAssertEqual(SkyWorldDomainPolicy.cloudsDomeRadiusMeters, 1040)
        XCTAssertEqual(SkyWorldDomainPolicy.godRaysDomeRadiusMeters, 1030)
        XCTAssertLessThan(SkyWorldDomainPolicy.skyDomeRadiusMeters,
                          SkyWorldDomainPolicy.cameraFarMeters)
        XCTAssertGreaterThan(SkyWorldDomainPolicy.godRaysDomeRadiusMeters,
                             SkyWorldDomainPolicy.maxDrawDistanceMeters)
        // Strict nesting, outermost to innermost.
        let radii = SkyDomeLayer.allCases.map(\.radiusMeters)
        XCTAssertEqual(radii, radii.sorted(by: >))
    }

    func testPriorityHierarchy() {
        XCTAssertEqual(SkyWorldDomainPolicy.prioritySky, 0)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityStarsAndAurora, 1)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityClouds, 2)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityOpaqueWorld, 4)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityWater, 5)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityTransparentAndParticles, 6)
        XCTAssertEqual(SkyWorldDomainPolicy.priorityGodRays, 7)
    }

    func testRefractionGating() {
        func run(showWater: Bool = true, isolated: Bool = false,
                 underwater: Bool = false, prims: Bool = false,
                 cameraZ: Float = 30, waterH: Float = 20,
                 forwardZ: Float = 0, detail: Int = 2,
                 saver: Bool = false, overloaded: Bool = false) -> Bool {
            SkyWorldDomainPolicy.shouldRunRefractionPass(
                showWater: showWater, isolatedObject: isolated,
                isUnderwater: underwater, hasWaterPrims: prims,
                cameraZ: cameraZ, regionWaterHeight: waterH,
                cameraForwardZ: forwardZ, shadowDetail: detail,
                batterySaver: saver, gpuOverloaded: overloaded
            )
        }
        XCTAssertTrue(run())
        XCTAssertFalse(run(showWater: false))
        XCTAssertFalse(run(isolated: true))
        XCTAssertFalse(run(underwater: true))
        XCTAssertFalse(run(saver: true))
        XCTAssertFalse(run(overloaded: true))
        XCTAssertFalse(run(detail: 0))
        XCTAssertTrue(run(prims: true, detail: 0))
        XCTAssertFalse(run(cameraZ: 220)) // >180 m above water
        XCTAssertTrue(run(prims: true, cameraZ: 220))
        XCTAssertFalse(run(cameraZ: 100, forwardZ: 0.5)) // >64 m, looking up
        XCTAssertTrue(run(cameraZ: 100, forwardZ: 0.1))
    }

    func testCascadeResolution() {
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(shadowDetail: 0), 0)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(shadowDetail: 1), 2)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(shadowDetail: 2), 3)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(shadowDetail: 3), 4)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(
            shadowDetail: 3, gpuOverloaded: true
        ), 3)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(
            shadowDetail: 1, gpuOverloaded: true
        ), 1)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveSunCascadeCount(
            shadowDetail: 3, batterySaver: true
        ), 2)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveShadowMapMaxSize(shadowDetail: 1), 1024)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveShadowMapMaxSize(shadowDetail: 2), 1536)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveShadowMapMaxSize(shadowDetail: 3), 2048)
        XCTAssertEqual(SkyWorldDomainPolicy.resolveShadowMapMaxSize(
            shadowDetail: 3, batterySaver: true
        ), 1024)
    }

    func testCascadeSplitPositionsAlwaysThreeIncreasing() {
        for cascades in 1 ... 4 {
            let splits = SkyWorldDomainPolicy.selectCascadeSplitPositions(
                fullFourCascadeSplits: [0.08, 0.25, 0.55, 0.8], cascades: cascades
            )
            XCTAssertEqual(splits.count, 3)
            XCTAssertLessThan(splits[0], splits[1])
            XCTAssertLessThan(splits[1], splits[2])
            XCTAssertTrue(splits.allSatisfy { $0 > 0 && $0 < 1 })
        }
        // Non-finite / missing inputs fall back to the Android defaults.
        let fallback = SkyWorldDomainPolicy.selectCascadeSplitPositions(
            fullFourCascadeSplits: [], cascades: 4
        )
        XCTAssertEqual(fallback, [0.08, 0.25, 0.55])
    }

    func testSceneSyncThrottle() {
        func run(now: Int64, last: Int64, changed: Bool = true,
                 force: Bool = false, overloaded: Bool = false,
                 saver: Bool = false) -> Bool {
            SkyWorldDomainPolicy.shouldRunSceneSync(
                nowMs: now, lastSyncMs: last, sceneVersionChanged: changed,
                forceSync: force, gpuOverloaded: overloaded, batterySaver: saver
            )
        }
        XCTAssertTrue(run(now: 1000, last: 0))
        XCTAssertTrue(run(now: 1000, last: 999, force: true))
        XCTAssertFalse(run(now: 1050, last: 1000))
        XCTAssertTrue(run(now: 1080, last: 1000))
        XCTAssertFalse(run(now: 1100, last: 1000, overloaded: true))
        XCTAssertTrue(run(now: 1180, last: 1000, overloaded: true))
        XCTAssertFalse(run(now: 1200, last: 1000, changed: false))
        XCTAssertTrue(run(now: 1250, last: 1000, changed: false))
        XCTAssertFalse(run(now: 1400, last: 1000, changed: false, saver: true))
        XCTAssertTrue(run(now: 1500, last: 1000, changed: false, saver: true))
    }

    func testParticleClampsAndNearFade() {
        XCTAssertTrue(SkyWorldDomainPolicy.shouldRenderParticleBatch(
            hasRequestedTexture: false, textureResident: false
        ))
        XCTAssertFalse(SkyWorldDomainPolicy.shouldRenderParticleBatch(
            hasRequestedTexture: true, textureResident: false
        ))
        XCTAssertTrue(SkyWorldDomainPolicy.shouldRenderParticleBatch(
            hasRequestedTexture: true, textureResident: true
        ))
        XCTAssertEqual(SkyWorldDomainPolicy.sanitizeParticleScale(.nan), 0.01)
        XCTAssertEqual(SkyWorldDomainPolicy.sanitizeParticleScale(0), 0.01)
        XCTAssertEqual(SkyWorldDomainPolicy.sanitizeParticleScale(10), 4.0)
        XCTAssertEqual(SkyWorldDomainPolicy.sanitizeParticleScale(1.5), 1.5)
        XCTAssertEqual(SkyWorldDomainPolicy.particleNearCameraAlphaFactor(
            distanceMeters: 0.2
        ), 0)
        XCTAssertEqual(SkyWorldDomainPolicy.particleNearCameraAlphaFactor(
            distanceMeters: 2.0
        ), 1)
        let mid = SkyWorldDomainPolicy.particleNearCameraAlphaFactor(
            distanceMeters: 0.75
        )
        XCTAssertEqual(mid, 0.5, accuracy: 0.001)
    }
}
