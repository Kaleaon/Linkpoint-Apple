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
        XCTAssertEqual(StagedMaterialCatalog.coreNames.count, 15)
        XCTAssertEqual(StagedMaterialCatalog.optionalNames, [
            "beacon", "prim_blend_highlight", "prim_lit_skinned", "prim_lit_skinned_mask",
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

    // Android #856 RenderAttemptRecoveryTest
    // .optionalMaterialFailureDoesNotAbortStaging, iOS form.
    @MainActor
    func testOptionalPrepareFailureDoesNotAbortStaging() async throws {
        var reported: [StagedOptionalFailure] = []
        let summary = try await StagedOptionalMaterialRunner.run(
            names: ["broken", "good"],
            prepare: { name in
                if name == "broken" {
                    throw NSError(
                        domain: "test", code: 1,
                        userInfo: [
                            NSLocalizedDescriptionKey: "compile failed",
                        ]
                    )
                }
                return name
            },
            attach: { _, _ in true },
            onFailure: { reported.append($0) }
        )
        XCTAssertEqual(summary.attached, ["good"])
        XCTAssertEqual(summary.skipped, [])
        XCTAssertEqual(summary.failures.map(\.name), ["broken"])
        XCTAssertEqual(summary.failures.map(\.phase), [.prepare])
        XCTAssertEqual(reported, summary.failures)
    }

    @MainActor
    func testAttachDeclineSkipsWarmAndWarmFailureKeepsAttached(
    ) async throws {
        var warmed: [String] = []
        let summary = try await StagedOptionalMaterialRunner.run(
            names: ["declined", "attachFails", "warmFails", "good"],
            prepare: { name in name },
            attach: { name, _ in
                if name == "attachFails" {
                    throw NSError(domain: "test", code: 2)
                }
                return name != "declined"
            },
            warm: { name in
                warmed.append(name)
                if name == "warmFails" {
                    throw NSError(domain: "test", code: 3)
                }
            }
        )
        XCTAssertEqual(summary.attached, ["warmFails", "good"])
        XCTAssertEqual(summary.skipped, ["declined"])
        XCTAssertEqual(summary.failures.map(\.name),
                       ["attachFails", "warmFails"])
        XCTAssertEqual(summary.failures.map(\.phase),
                       [.attach, .warm])
        // Declined and attach-failed materials never warm up.
        XCTAssertEqual(warmed, ["warmFails", "good"])
    }

    // Cycle 643: the synchronous runner wired into
    // FilamentWorldRenderEngine init — optional prepare/attach
    // failures are recorded per phase and staging continues;
    // a declined attach skips warm-up with no failure record.
    func testSyncRunnerOptionalFailuresDoNotAbortStaging() {
        var reported: [StagedOptionalFailure] = []
        var warmed: [String] = []
        let summary = StagedOptionalMaterialRunner.runSynchronously(
            names: ["broken", "declined", "attachFails", "good"],
            prepare: { name in
                if name == "broken" {
                    throw NSError(domain: "test", code: 1)
                }
                return name
            },
            attach: { name, _ in
                if name == "attachFails" {
                    throw NSError(domain: "test", code: 2)
                }
                return name != "declined"
            },
            warm: { warmed.append($0) },
            onFailure: { reported.append($0) }
        )
        XCTAssertEqual(summary.attached, ["good"])
        XCTAssertEqual(summary.skipped, ["declined"])
        XCTAssertEqual(summary.failures.map(\.name),
                       ["broken", "attachFails"])
        XCTAssertEqual(summary.failures.map(\.phase),
                       [.prepare, .attach])
        XCTAssertEqual(reported, summary.failures)
        XCTAssertEqual(warmed, ["good"])
    }

    // Cycle 643 engine-init partition guard: core + optional
    // must cover the 21-material bundle catalog exactly, or a
    // catalog material would silently never load at init.
    func testStagedPartitionCoversBundleCatalogExactly() {
        let partitioned = StagedMaterialCatalog.coreNames
            + StagedMaterialCatalog.optionalNames
        XCTAssertEqual(partitioned.count, 22)
        XCTAssertEqual(Set(partitioned).count, 22)
        XCTAssertEqual(Set(partitioned),
                       Set(MaterialBundlePolicy.catalog))
    }

    @MainActor
    func testCancellationPropagatesAndStopsStaging() async {
        var attached: [String] = []
        var reported: [StagedOptionalFailure] = []
        do {
            _ = try await StagedOptionalMaterialRunner.run(
                names: ["good", "cancelled", "never"],
                prepare: { name in
                    if name == "cancelled" {
                        throw CancellationError()
                    }
                    return name
                },
                attach: { name, _ in
                    attached.append(name)
                    return true
                },
                onFailure: { reported.append($0) }
            )
            XCTFail("cancellation must propagate")
        } catch is CancellationError {
            // Expected: never a per-material failure record.
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(attached, ["good"])
        XCTAssertTrue(reported.isEmpty)
    }

    // Cycle 644 post-first-frame pump: the 7 optionals drain
    // in catalog order at the per-frame budget (2), so the
    // first frame renders core-only and staging completes
    // four ticks later; a name leaves exactly once.
    func testStagingQueueDrainsAtFrameBudgetInOrder() {
        var queue = OptionalMaterialStagingQueue()
        XCTAssertFalse(queue.isComplete)
        XCTAssertEqual(queue.nextBatch(),
                       ["beacon", "prim_lit_skinned"])
        XCTAssertEqual(queue.nextBatch(),
                       ["prim_lit_skinned_mask",
                        "prim_unlit_skinned"])
        XCTAssertEqual(queue.nextBatch(),
                       ["aurora_sky", "god_rays"])
        XCTAssertEqual(queue.nextBatch(), ["weather_precip"])
        XCTAssertTrue(queue.isComplete)
        XCTAssertEqual(queue.nextBatch(), [])
    }

    func testStagingQueueGateAndCancel() {
        XCTAssertFalse(
            OptionalMaterialStagingQueue.shouldStage(
                hasRenderedFirstFrame: false,
                isForegroundActive: true,
                isDestroyed: false
            )
        )
        XCTAssertFalse(
            OptionalMaterialStagingQueue.shouldStage(
                hasRenderedFirstFrame: true,
                isForegroundActive: false,
                isDestroyed: false
            )
        )
        XCTAssertFalse(
            OptionalMaterialStagingQueue.shouldStage(
                hasRenderedFirstFrame: true,
                isForegroundActive: true,
                isDestroyed: true
            )
        )
        XCTAssertTrue(
            OptionalMaterialStagingQueue.shouldStage(
                hasRenderedFirstFrame: true,
                isForegroundActive: true,
                isDestroyed: false
            )
        )
        var queue = OptionalMaterialStagingQueue()
        _ = queue.nextBatch()
        queue.cancel()
        XCTAssertTrue(queue.isComplete)
        XCTAssertEqual(queue.nextBatch(), [])
        var zero = OptionalMaterialStagingQueue(names: ["a"])
        XCTAssertEqual(zero.nextBatch(maxCount: 0), [])
        XCTAssertEqual(zero.pending, ["a"])
    }
}
