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
