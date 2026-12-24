// Mirror cycle 440 (iOS, STAGED behind s896) — staged tests for
// WaterMaterialDriverPolicy. Not wired into LinkpointTests until
// landing (Joe's go-ahead on s896); Apple proof pending, no Xcode.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WaterMaterialDriverPolicyTests: XCTestCase {
    typealias P = WaterMaterialDriverPolicy

    func testParamsShape() {
        XCTAssertEqual(P.paramsFieldCount, 32)
        XCTAssertEqual(P.paramsDefaultCount, 10)
        let d = P.SurfaceParamsDefaults()
        XCTAssertEqual(d.waterBlend, 0)
        XCTAssertTrue(d.dynamicWaves)
        XCTAssertFalse(d.volumetricLighting)
        XCTAssertTrue(d.normalNextDefaultsToCurrent)
    }

    func testInitAndUnderwaterUniforms() {
        XCTAssertEqual(P.initWaterUniforms.count, 23)
        XCTAssertEqual(P.initUnderwaterUniforms, ["uLightDir", "uVolumetric"])
        XCTAssertEqual(P.underwaterSyncUniforms.count, 9)
        XCTAssertEqual(P.underwaterUniformCount, 9)
    }

    func testWaterFogSyncUniforms1525() {
        // Surface fog pair mirrors the underwater fog pair, in
        // the same order, so both instances fog identically.
        XCTAssertEqual(P.waterFogSyncUniforms,
                       ["uFogColor", "uFogDensity"])
        XCTAssertEqual(Array(P.underwaterSyncUniforms.prefix(2)),
                       P.waterFogSyncUniforms)
    }

    func testIdentityGatedBinds() {
        XCTAssertEqual(P.bindAction(changed: false, hasTexture: true),
                       .noOpUnchanged)
        XCTAssertEqual(P.bindAction(changed: true, hasTexture: true),
                       .bindTexture(useFlag: 1))
        XCTAssertEqual(P.bindAction(changed: true, hasTexture: false),
                       .bindWhitePlaceholder(useFlag: 0))
        XCTAssertEqual(P.sampler(forRefraction: true), .clampLinearSampler)
        XCTAssertEqual(P.sampler(forRefraction: false), .repeatingSampler)
    }

    func testNormalBind() {
        XCTAssertEqual(P.normalBindAction(useNormalMap: true,
                                          currentlyEnabled: false),
                       .bindAndEnable)
        XCTAssertEqual(P.normalBindAction(useNormalMap: true,
                                          currentlyEnabled: true),
                       .bindAlreadyEnabled)
        XCTAssertEqual(P.normalBindAction(useNormalMap: false,
                                          currentlyEnabled: true),
                       .unbindToWhiteAndDisable)
        XCTAssertEqual(P.normalBindAction(useNormalMap: false,
                                          currentlyEnabled: false), .noOp)
        XCTAssertTrue(P.normalSlotNeedsRebind(idChanged: false,
                                              textureIdentityChanged: true))
        XCTAssertFalse(P.normalSlotNeedsRebind(idChanged: false,
                                               textureIdentityChanged: false))
    }

    func testUnderwaterSwap() {
        XCTAssertEqual(P.swapPlan(wantUnderwater: true, applied: false,
                                  hasRenderableInstance: true),
                       P.SwapPlan(setMaterialInstance: true,
                                  appliedAfter: true))
        // Applied flips even when the renderable instance is absent.
        XCTAssertEqual(P.swapPlan(wantUnderwater: true, applied: false,
                                  hasRenderableInstance: false),
                       P.SwapPlan(setMaterialInstance: false,
                                  appliedAfter: true))
        XCTAssertEqual(P.swapPlan(wantUnderwater: true, applied: true,
                                  hasRenderableInstance: true),
                       P.SwapPlan(setMaterialInstance: false,
                                  appliedAfter: true))
    }

    func testDestroyPaths() {
        XCTAssertEqual(P.onBeforeDestroy(referenced: false,
                                         hasReplacement: false),
                       .noOpNotReferenced)
        XCTAssertEqual(P.onBeforeDestroy(referenced: true,
                                         hasReplacement: true),
                       .rebindToReplacement)
        XCTAssertEqual(P.onBeforeDestroy(referenced: true,
                                         hasReplacement: false),
                       .rebindToWhiteClearAndDisable)
        XCTAssertEqual(P.destroyOrder, ["waterMi", "underwaterMi"])
        XCTAssertTrue(P.unbindBeforeUninstall)
        XCTAssertFalse(P.rendererWritesUniformsDirectly)
        XCTAssertEqual(P.worldBindForwarding.count, 4)
    }
}

final class Session1902WaterLodGridTests: XCTestCase {
    typealias G = WaterLodGridPolicy

    func testRingLayout() {
        XCTAssertEqual(G.rings.count, 8)
        XCTAssertEqual(G.rings.map(\.stepMeters),
                       [0.5, 1, 2, 4, 8, 16, 32, 64])
        XCTAssertEqual(G.rings.first?.outerRadiusMeters, 16)
        XCTAssertEqual(G.rings.last?.outerRadiusMeters, 1536)
        XCTAssertEqual(G.snapStepMeters, 8)
        XCTAssertEqual(G.boundsMin, -1408)
        XCTAssertEqual(G.boundsMax, 1664)
    }

    func testBuildCountsAndBounds() {
        let mesh = G.build()
        XCTAssertEqual(mesh.vertexCount, 24_353)
        XCTAssertEqual(mesh.triangleCount, 48_512)
        XCTAssertEqual(mesh.indexCount, 145_536)
        XCTAssertLessThan(mesh.vertexCount, G.maxUshortVertices)
        XCTAssertEqual(mesh.indices.max().map(Int.init),
                       mesh.vertexCount - 1)
        let xs = stride(from: 0, to: mesh.positions.count, by: 3)
            .map { mesh.positions[$0] }
        XCTAssertEqual(xs.min(), -1536)
        XCTAssertEqual(xs.max(), 1536)
        let zs = stride(from: 2, to: mesh.positions.count, by: 3)
            .map { mesh.positions[$0] }
        XCTAssertTrue(zs.allSatisfy { $0 == 0 })
    }

    func testSnappedOriginAndOuterMapping() {
        let origin = G.snappedOrigin(cameraX: 13, cameraY: 128)
        XCTAssertEqual(origin.x, 16)
        XCTAssertEqual(origin.y, 128)
        let clamped = G.snappedOrigin(cameraX: 100_000, cameraY: -100_000)
        XCTAssertEqual(clamped.x, G.boundsMax - 264)
        XCTAssertEqual(clamped.y, G.boundsMin + 264)
        XCTAssertEqual(G.mapAxis(localCoord: -1536, origin: 128),
                       G.boundsMin)
        XCTAssertEqual(G.mapAxis(localCoord: 1536, origin: 128),
                       G.boundsMax)
        XCTAssertEqual(G.mapAxis(localCoord: 0, origin: 128), 128)
        XCTAssertEqual(G.mapAxis(localCoord: 256, origin: 128), 384)
        XCTAssertLessThan(G.mapAxis(localCoord: -512, origin: 128),
                          G.mapAxis(localCoord: -256, origin: 128))
    }

    func testDisplacementAttenuation() {
        XCTAssertEqual(G.displacementAttenuation(distanceMeters: 0), 1)
        XCTAssertEqual(G.displacementAttenuation(distanceMeters: 64), 1)
        XCTAssertEqual(G.displacementAttenuation(distanceMeters: 160),
                       0.5, accuracy: 0.0001)
        XCTAssertEqual(G.displacementAttenuation(distanceMeters: 256), 0)
        XCTAssertEqual(G.displacementAttenuation(distanceMeters: 512), 0)
    }
}
