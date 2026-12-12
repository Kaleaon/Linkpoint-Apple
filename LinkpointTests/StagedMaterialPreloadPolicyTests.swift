// XCTest goldens for StagedMaterialPreloadPolicy.swift (mirror
// cycle 471, Android PR #295 merge fbc7976c), mirroring Android
// AsyncMaterialPreloadAndStagedInitTest (9 tests).
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; Appetize owed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class StagedMaterialPreloadPolicyTests: XCTestCase {
    func testCatalogPartitions13CoreAnd7OptionalWithoutOverlap() {
        XCTAssertEqual(StagedMaterialCatalog.coreNames.count, 13)
        XCTAssertEqual(StagedMaterialCatalog.optionalNames, [
            "beacon", "prim_lit_skinned", "prim_lit_skinned_mask",
            "prim_unlit_skinned", "aurora_sky", "god_rays",
            "weather_precip",
        ])
        XCTAssertTrue(Set(StagedMaterialCatalog.coreNames)
            .isDisjoint(with: StagedMaterialCatalog.optionalNames))
        // Exactly the cycle-466 20-material Metal bundle catalog.
        XCTAssertEqual(
            Set(StagedMaterialCatalog.coreNames
                + StagedMaterialCatalog.optionalNames),
            Set(MaterialBundlePolicy.catalog)
        )
        XCTAssertTrue(StagedMaterialCatalog.isCore("prim_lit"))
        XCTAssertFalse(StagedMaterialCatalog.isOptional("prim_lit"))
    }

    func testPayloadPrepPrefersBundledAssetThenCacheThenCompile() {
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: true, hasDiskCache: true,
            hasMatSource: true, compileSucceeds: true,
            cancelled: false
        ), .useBundledAsset)
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: false, hasDiskCache: true,
            hasMatSource: true, compileSucceeds: true,
            cancelled: false
        ), .useDiskCache)
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: false, hasDiskCache: false,
            hasMatSource: true, compileSucceeds: true,
            cancelled: false
        ), .compileAndCacheAtomically)
        XCTAssertEqual(MaterialPayloadPrep.tempCacheName(
            for: "beacon.filamat"
        ), "beacon.filamat.tmp")
    }

    func testPayloadPrepMissingCompileErrorAndCancellation() {
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: false, hasDiskCache: false,
            hasMatSource: false, compileSucceeds: false,
            cancelled: false
        ), .missing)
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: false, hasDiskCache: false,
            hasMatSource: true, compileSucceeds: false,
            cancelled: false
        ), .compileFailedFallback)
        // Cancellation rethrows; never a fallback payload.
        XCTAssertEqual(MaterialPayloadPrep.decide(
            hasBundledAsset: true, hasDiskCache: true,
            hasMatSource: true, compileSucceeds: true,
            cancelled: true
        ), .cancelled)
        XCTAssertTrue(MaterialPayloadPrep
            .shouldRetryCorruptedCache(alreadyRetried: false))
        XCTAssertFalse(MaterialPayloadPrep
            .shouldRetryCorruptedCache(alreadyRetried: true))
    }

    func testPreloadedPayloadUsedOnlyWhenNonEmpty() {
        let empty = PreparedMaterialPayload(
            name: "prim", byteCount: 0, source: .asset,
            elapsedMs: 5
        )
        XCTAssertFalse(empty.isUsablePreload)
        let ready = PreparedMaterialPayload(
            name: "prim", byteCount: 1024, source: .diskCache,
            elapsedMs: 5
        )
        XCTAssertTrue(ready.isUsablePreload)
        XCTAssertEqual(ready.recordedElapsedMs(buildMs: 3), 8)
        XCTAssertEqual(MaterialPayloadSource.compiled.rawValue,
                       "Mobile Compiled (filamat-android)")
    }

    func testStagedPlanPreloadsCoreThenAttachesOptionalInOrder() {
        let plan = StagedMaterialPreloaderPolicy.plan(
            needsCorePreload: true, shouldStageOptional: true
        )
        XCTAssertEqual(Array(plan.prefix(5)), [
            .checkpoint("beforeCorePreload"), .preloadCore,
            .checkpoint("beforeCreateEngine"),
            .createEngine(corePreloaded: true), .publishEngine,
        ])
        let attaches = plan.compactMap { step -> String? in
            if case .attachOptional(let n) = step { return n }
            return nil
        }
        XCTAssertEqual(attaches, StagedMaterialCatalog.optionalNames)
        // No core preload -> engine built from bundled assets;
        // staging declined -> publish is the last step.
        let bare = StagedMaterialPreloaderPolicy.plan(
            needsCorePreload: false, shouldStageOptional: false
        )
        XCTAssertEqual(bare, [
            .checkpoint("beforeCreateEngine"),
            .createEngine(corePreloaded: false), .publishEngine,
        ])
    }

    func testCancellationCheckpointsStopStagingCleanly() {
        let plan = StagedMaterialPreloaderPolicy.plan(
            needsCorePreload: true, shouldStageOptional: true
        )
        // Cancel before engine creation: no engine, no publish.
        let early = StagedMaterialPreloaderPolicy.executedSteps(
            plan: plan, cancelledAtCheckpoint: "beforeCreateEngine"
        )
        XCTAssertEqual(early, [
            .checkpoint("beforeCorePreload"), .preloadCore,
        ])
        // Cancel before attaching god_rays: payload prepared,
        // never attached; later optionals never prepared.
        let mid = StagedMaterialPreloaderPolicy.executedSteps(
            plan: plan,
            cancelledAtCheckpoint: "beforeAttach:god_rays"
        )
        XCTAssertTrue(mid.contains(.prepareOptional("god_rays")))
        XCTAssertFalse(mid.contains(.attachOptional("god_rays")))
        XCTAssertFalse(mid.contains(
            .prepareOptional("weather_precip")
        ))
        XCTAssertTrue(mid.contains(.attachOptional("aurora_sky")))
    }

    func testOptionalAttachRegistryGuards() {
        var reg = OptionalMaterialRegistry()
        XCTAssertTrue(reg.attach(name: "beacon",
                                 payloadBuilds: true))
        XCTAssertFalse(reg.attach(name: "beacon",
                                  payloadBuilds: true))
        XCTAssertFalse(reg.attach(name: "prim",
                                  payloadBuilds: true))
        XCTAssertFalse(reg.attach(name: "god_rays",
                                  payloadBuilds: false))
        XCTAssertEqual(OptionalMaterialRegistry.attachSideEffects(
            name: "prim_lit_skinned", beaconEntityExists: false,
            beaconUsesCustomMaterial: false
        ),
        ["forceSyncSkinnedMeshes"])
        XCTAssertEqual(OptionalMaterialRegistry.attachSideEffects(
            name: "beacon", beaconEntityExists: true,
            beaconUsesCustomMaterial: false
        ),
        ["upgradeFallbackBeacon"])
        XCTAssertEqual(OptionalMaterialRegistry.attachSideEffects(
            name: "beacon", beaconEntityExists: true,
            beaconUsesCustomMaterial: true
        ), [])
        reg.destroy()
        XCTAssertTrue(reg.attached.isEmpty)
        XCTAssertFalse(reg.attach(name: "aurora_sky",
                                  payloadBuilds: true))
    }

    func testFrameBudgetCoreFirstThenBudgetedDeferred() {
        var lib = FrameCompileBudget()
        lib.compileCore { _ in true }
        XCTAssertEqual(lib.compiled,
                       Set(FrameCompileBudget.corePrograms))
        XCTAssertTrue(lib.hasPendingDeferred)
        XCTAssertFalse(lib.peek("water")) // peek never compiles
        lib.beginFrame() // default budget 2
        XCTAssertEqual(lib.warmUpNext { _ in true }, 1)
        XCTAssertTrue(lib.peek("water"))
        // One budget slot left: lazy demand uses it, next waits.
        XCTAssertTrue(lib.program("hud") { _ in true })
        XCTAssertFalse(lib.program("particle") { _ in true })
        lib.beginFrame(maxCompilesPerFrame: 2)
        XCTAssertTrue(lib.program("particle") { _ in true })
        // Attempted failure is memoized, never retried.
        lib.beginFrame(maxCompilesPerFrame: 2)
        XCTAssertFalse(lib.program("post_bloom") { _ in false })
        lib.beginFrame(maxCompilesPerFrame: 2)
        XCTAssertFalse(lib.program("post_bloom") { _ in true })
        lib.destroy()
        XCTAssertTrue(lib.hasPendingDeferred)
        XCTAssertEqual(FrameCompileBudget.deferredPrograms.count, 9)
    }

    func testDeferredGpuAllocationGates() {
        XCTAssertFalse(DeferredGpuAllocation.shouldAllocateWeather(
            precipitationActive: true,
            weatherPrecipAttached: false
        ))
        XCTAssertTrue(DeferredGpuAllocation.shouldAllocateWeather(
            precipitationActive: true,
            weatherPrecipAttached: true
        ))
        XCTAssertFalse(DeferredGpuAllocation
            .shouldAllocateStereoRefraction(
                stereoPreviewEnabled: true, viewportWidth: 1
            ))
        XCTAssertTrue(DeferredGpuAllocation
            .shouldAllocateStereoRefraction(
                stereoPreviewEnabled: true, viewportWidth: 800
            ))
        XCTAssertEqual(DeferredGpuAllocation.stereoEyeWidth(
            viewportWidth: 801
        ), 400)
        XCTAssertFalse(DeferredGpuAllocation.shouldBuildSkyEffect(
            showSky: true, skyLayerVisible: true,
            effectiveStrength: 0.005, materialAttached: true
        ))
        XCTAssertTrue(DeferredGpuAllocation.shouldBuildSkyEffect(
            showSky: true, skyLayerVisible: true,
            effectiveStrength: 0.006, materialAttached: true
        ))
        XCTAssertFalse(DeferredGpuAllocation.shouldBuildSkyEffect(
            showSky: true, skyLayerVisible: true,
            effectiveStrength: 0.5, materialAttached: false
        ))
    }
}
