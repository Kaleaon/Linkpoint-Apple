// Mirror cycle 435 staged tests — Android PR77 goldens translated.
// STAGED behind s896; landing adds these to LinkpointTests.
// No Xcode on this VM: Apple proof pending.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PredictivePreloadOffloadPolicyTests: XCTestCase {
    func testWorkerDropsOverlapAndDrainsFifo() {
        let queue = PredictivePreloadWorkerQueue()
        XCTAssertTrue(queue.tryBegin())
        XCTAssertFalse(queue.tryBegin(), "overlap dropped, not queued")
        let a = UUID(), b = UUID()
        queue.enqueueResults([a, b], preloaderEnabled: true)
        queue.finish()
        XCTAssertEqual(queue.drain(), [a, b])
        XCTAssertTrue(queue.drain().isEmpty)
        XCTAssertTrue(queue.tryBegin())
        queue.finish()
    }

    func testWorkerBufferCapsAt128EvictingOldest() {
        let queue = PredictivePreloadWorkerQueue()
        let ids = (0 ..< 130).map { _ in UUID() }
        queue.enqueueResults(ids, preloaderEnabled: true)
        XCTAssertEqual(queue.drain(), Array(ids.suffix(128)))
    }

    func testWorkerDisabledClosedAndClearDropResults() {
        let queue = PredictivePreloadWorkerQueue()
        queue.enqueueResults([UUID()], preloaderEnabled: false)
        XCTAssertTrue(queue.drain().isEmpty)
        queue.enqueueResults([UUID()], preloaderEnabled: true)
        queue.clearQueued()
        XCTAssertTrue(queue.drain().isEmpty)
        queue.shutdown()
        XCTAssertFalse(queue.tryBegin())
        queue.enqueueResults([UUID()], preloaderEnabled: true)
        XCTAssertTrue(queue.drain().isEmpty)
        XCTAssertTrue(queue.drain(maxCount: 0).isEmpty)
    }

    func testResidentFullIndexRules() {
        let index = ResidentFullTextureIndex()
        let id = UUID()
        XCTAssertFalse(index.isResidentFull(id))
        index.noteUploaded(id, isPreviewMip: true)
        XCTAssertFalse(index.isResidentFull(id), "preview mip is not full")
        index.noteUploaded(id, isPreviewMip: false)
        XCTAssertTrue(index.isResidentFull(id))
        index.noteEvicted(id, mediaCopyRemains: true)
        XCTAssertTrue(index.isResidentFull(id))
        index.noteEvicted(id, mediaCopyRemains: false)
        XCTAssertFalse(index.isResidentFull(id))
        index.noteMediaResident(id)
        index.noteMediaPruned(id, regularIsFullRes: true)
        XCTAssertTrue(index.isResidentFull(id))
        index.noteMediaPruned(id, regularIsFullRes: false)
        XCTAssertFalse(index.isResidentFull(id))
        index.markResidentFullForTest(id, resident: true)
        index.clear()
        XCTAssertFalse(index.isResidentFull(id))
    }

    func testScheduleThrottleAndWarmBudget() {
        XCTAssertFalse(PredictivePreloadSchedulePolicy.shouldSchedule(
            predictivePreloadsAllowed: false, enabled: true,
            nowNs: 200_000_000, lastScheduleNs: 0
        ))
        XCTAssertFalse(PredictivePreloadSchedulePolicy.shouldSchedule(
            predictivePreloadsAllowed: true, enabled: false,
            nowNs: 200_000_000, lastScheduleNs: 0
        ))
        XCTAssertFalse(PredictivePreloadSchedulePolicy.shouldSchedule(
            predictivePreloadsAllowed: true, enabled: true,
            nowNs: 99_999_999, lastScheduleNs: 0
        ))
        XCTAssertTrue(PredictivePreloadSchedulePolicy.shouldSchedule(
            predictivePreloadsAllowed: true, enabled: true,
            nowNs: 100_000_000, lastScheduleNs: 0
        ))
        XCTAssertEqual(PredictivePreloadSchedulePolicy.maxWarm(streamerWarmed: 0), 2)
        XCTAssertEqual(PredictivePreloadSchedulePolicy.maxWarm(streamerWarmed: 2), 0)
        XCTAssertEqual(PredictivePreloadSchedulePolicy.maxWarm(streamerWarmed: 5), 0)
        var warm: [UUID] = []
        let ids = (0 ..< 50).map { _ in UUID() }
        PredictivePreloadSchedulePolicy.appendToWarmQueue(
            &warm, drained: ids, cap: PredictivePreloadOffload.maxPredictiveWarmQueue
        )
        XCTAssertEqual(warm, Array(ids.suffix(48)))
    }

    func testTopKCutoffExactSemantics() {
        var cutoff = PredictiveTopKCutoff(maxRequests: 3)
        XCTAssertFalse(cutoff.rejectsNewTexture(score: 999))
        cutoff.update(score: 10); cutoff.update(score: 30); cutoff.update(score: 20)
        XCTAssertTrue(cutoff.filled)
        XCTAssertEqual(cutoff.cutoffScore, 30)
        XCTAssertTrue(cutoff.rejectsNewTexture(score: 31))
        XCTAssertFalse(cutoff.rejectsNewTexture(score: 30), "equal passes")
        cutoff.update(score: 5)
        XCTAssertEqual(cutoff.cutoffScore, 20)
        XCTAssertTrue(cutoff.skipsWorldObject(score: 21, targetDim: 32, minPreloadMipDim: 32))
        XCTAssertFalse(cutoff.skipsWorldObject(score: 21, targetDim: 64, minPreloadMipDim: 32))
    }

    func testFlatFrustumSphereAndAabb() {
        var data = [Float](repeating: 0, count: 24)
        // Six planes forming the box [-10,10]^3 (inward normals).
        FlatFrustum.writePlane(into: &data, offset: 0, point: (-10, 0, 0), normal: (1, 0, 0))
        FlatFrustum.writePlane(into: &data, offset: 4, point: (10, 0, 0), normal: (-1, 0, 0))
        FlatFrustum.writePlane(into: &data, offset: 8, point: (0, -10, 0), normal: (0, 1, 0))
        FlatFrustum.writePlane(into: &data, offset: 12, point: (0, 10, 0), normal: (0, -1, 0))
        FlatFrustum.writePlane(into: &data, offset: 16, point: (0, 0, -10), normal: (0, 0, 1))
        FlatFrustum.writePlane(into: &data, offset: 20, point: (0, 0, 10), normal: (0, 0, -1))
        XCTAssertTrue(FlatFrustum.intersectsSphere(
            planeData: data, cx: 0, cy: 0, cz: 0, radius: 1
        ))
        XCTAssertTrue(FlatFrustum.intersectsSphere(
            planeData: data, cx: 12, cy: 0, cz: 0, radius: 2
        ))
        XCTAssertFalse(FlatFrustum.intersectsSphere(
            planeData: data, cx: 13, cy: 0, cz: 0, radius: 2
        ))
        XCTAssertFalse(FlatFrustum.intersectsSphere(
            planeData: data, cx: 13, cy: 0, cz: 0, radius: -5
        ),
        "negative radius clamps to 0")
        XCTAssertTrue(FlatFrustum.intersectsAabb(
            planeData: data, minX: 9, minY: -1, minZ: -1, maxX: 12, maxY: 1, maxZ: 1
        ))
        XCTAssertFalse(FlatFrustum.intersectsAabb(
            planeData: data, minX: 11, minY: -1, minZ: -1, maxX: 12, maxY: 1, maxZ: 1
        ))
    }

    func testOctreeEmitExcludeAndNearGuard() {
        // Inside viewport (exclude hit): not emitted, not culled.
        var r = OctreeEmitPolicy.shouldEmit(
            dx: 20, dy: 0, dz: 0, radius: 1, maxDistanceMeters: 100,
            nearGuardDistSq: 64, includeIntersects: true, excludeIntersects: true
        )
        XCTAssertFalse(r.emit); XCTAssertFalse(r.culled)
        // Outside include frustum beyond near guard: culled.
        r = OctreeEmitPolicy.shouldEmit(
            dx: 20, dy: 0, dz: 0, radius: 1, maxDistanceMeters: 100,
            nearGuardDistSq: 64, includeIntersects: false, excludeIntersects: false
        )
        XCTAssertFalse(r.emit); XCTAssertTrue(r.culled)
        // Inside near guard the include culler is skipped.
        r = OctreeEmitPolicy.shouldEmit(
            dx: 4, dy: 0, dz: 0, radius: 1, maxDistanceMeters: 100,
            nearGuardDistSq: 64, includeIntersects: false, excludeIntersects: false
        )
        XCTAssertTrue(r.emit)
        // Radius reach past max distance.
        r = OctreeEmitPolicy.shouldEmit(
            dx: 105, dy: 0, dz: 0, radius: 10, maxDistanceMeters: 100,
            nearGuardDistSq: 64, includeIntersects: nil, excludeIntersects: nil
        )
        XCTAssertTrue(r.emit)
        r = OctreeEmitPolicy.shouldEmit(
            dx: 111, dy: 0, dz: 0, radius: 10, maxDistanceMeters: 100,
            nearGuardDistSq: 64, includeIntersects: nil, excludeIntersects: nil
        )
        XCTAssertFalse(r.emit)
    }

    func testIndexedQueryPlanAndDedupe() {
        let queries = IndexedPreloadQueryPlan.queries(
            nearHaloRadius: 18, outerFar: 118, hasLookAhead: true
        )
        XCTAssertEqual(queries.count, 3)
        XCTAssertFalse(queries[0].hasIncludeCuller)
        XCTAssertTrue(queries.allSatisfy { $0.excludesViewport })
        XCTAssertEqual(queries.map { $0.guaranteedPredictive }, [false, true, true])
        XCTAssertEqual(
            IndexedPreloadQueryPlan.queries(
                nearHaloRadius: 10, outerFar: 64, hasLookAhead: false
            ).count, 2
        )
        XCTAssertEqual(
            IndexedPreloadQueryPlan.dedupeInOrder([[1, 2], [2, 3], [3, 4]]),
            [1, 2, 3, 4]
        )
    }

    func testApproachBonusAndStateGate() {
        XCTAssertEqual(ApproachBonusPolicy.bonus(
            speedMps: 0.39, angularTurnDot: 0.997, velocityDot: 1, turnDot: 1
        ), 0)
        XCTAssertEqual(ApproachBonusPolicy.bonus(
            speedMps: 0.4, angularTurnDot: 1, velocityDot: 0.5, turnDot: 1
        ), 9)
        XCTAssertEqual(ApproachBonusPolicy.bonus(
            speedMps: 0, angularTurnDot: 0.99, velocityDot: 1, turnDot: 0.5
        ), 11)
        XCTAssertEqual(ApproachBonusPolicy.bonus(
            speedMps: 2, angularTurnDot: 0.9, velocityDot: -1, turnDot: -1
        ), 0)

        let gate = PredictivePreloaderStateGate()
        XCTAssertTrue(gate.enabled)
        XCTAssertTrue(gate.tryBeginPass(nowMs: 1000, minIntervalMs: 240, significantMove: false))
        XCTAssertFalse(gate.tryBeginPass(nowMs: 1100, minIntervalMs: 240, significantMove: false))
        XCTAssertTrue(gate.tryBeginPass(nowMs: 1120, minIntervalMs: 240, significantMove: true),
                      "significant move halves the interval")
        gate.resetMotion()
        XCTAssertTrue(gate.tryBeginPass(nowMs: 1121, minIntervalMs: 240, significantMove: false))
        gate.noteQueued(3); gate.noteQueued(2)
        XCTAssertEqual(gate.totalMipsQueued, 5)
        XCTAssertTrue(PredictivePreloaderStateGate.isSignificantMove(
            speedMps: 1.5, angularTurnDot: 1
        ))
        XCTAssertTrue(PredictivePreloaderStateGate.isSignificantMove(
            speedMps: 0, angularTurnDot: 0.991
        ))
        XCTAssertFalse(PredictivePreloaderStateGate.isSignificantMove(
            speedMps: 1.49, angularTurnDot: 0.992
        ))
    }

    func testPredictiveTexturePreloaderOffloadHostIntegration() {
        let preloader = PredictiveTexturePreloader()
        XCTAssertTrue(preloader.shouldScheduleOffload(
            predictivePreloadsAllowed: true,
            nowNs: 200_000_000,
            lastScheduleNs: 50_000_000
        ))
        XCTAssertFalse(preloader.shouldScheduleOffload(
            predictivePreloadsAllowed: true,
            nowNs: 100_000_000,
            lastScheduleNs: 50_000_000
        ))

        let texA = UUID()
        let texB = UUID()
        preloader.residentFullIndex.markResidentFullForTest(texA, resident: true)
        XCTAssertTrue(preloader.residentFullIndex.isResidentFull(texA))
        XCTAssertFalse(preloader.residentFullIndex.isResidentFull(texB))

        preloader.workerQueue.enqueueResults([texA, texB], preloaderEnabled: true)
        let drained = preloader.drainOffloadResults()
        XCTAssertEqual(drained, [texA, texB])

        preloader.workerQueue.enqueueResults([texB], preloaderEnabled: true)
        preloader.resetMotion()
        XCTAssertTrue(preloader.drainOffloadResults().isEmpty)

        preloader.suspendedByDataSaver = true
        XCTAssertFalse(preloader.shouldScheduleOffload(
            predictivePreloadsAllowed: true,
            nowNs: 500_000_000,
            lastScheduleNs: 0
        ))
    }

    // Mirror cycle 899: reactive preloading policy.
    func testReactivePreloadingRequiresEveryGateClear() {
        for mask in 0 ..< 32 {
            let enabled = ReactivePreloadingPolicy
                .effectivePredictivePreloading(
                    savedEnabled: mask & 1 != 0,
                    isConstrainedTier: mask & 2 != 0,
                    effectiveBatterySaver: mask & 4 != 0,
                    thermalProtectionActive: mask & 8 != 0,
                    dataSaverSuspends: mask & 16 != 0
                )
            XCTAssertEqual(enabled, mask == 0b00001)
        }
    }

    func testReactivePreloadingRestoresWhenGatesClear() {
        XCTAssertTrue(ReactivePreloadingPolicy
            .effectivePredictivePreloading(
                savedEnabled: true,
                isConstrainedTier: false,
                effectiveBatterySaver: false,
                thermalProtectionActive: false,
                dataSaverSuspends: false
            ))
        XCTAssertFalse(ReactivePreloadingPolicy
            .effectivePredictivePreloading(
                savedEnabled: false,
                isConstrainedTier: false,
                effectiveBatterySaver: false,
                thermalProtectionActive: false,
                dataSaverSuspends: false
            ))
    }

    func testAvatarPrefetchCapConstrainedVsDefault() {
        XCTAssertEqual(
            ReactivePreloadingPolicy.avatarPrefetchMaxAvatars(
                isConstrainedTier: true
            ), 8
        )
        XCTAssertEqual(
            ReactivePreloadingPolicy.avatarPrefetchMaxAvatars(
                isConstrainedTier: false
            ), 24
        )
        XCTAssertEqual(
            BackgroundAssetCacheEngine.defaultPrefetchMaxAvatars, 24
        )
    }

    // Session 1741: reactive-policy suspension wiring.
    func testReactivePolicySuspensionKeepsSavedEnabled() {
        let preloader = PredictiveTexturePreloader()
        preloader.enabled = true
        XCTAssertTrue(preloader.effectiveEnabled)
        preloader.suspendedByReactivePolicy = true
        XCTAssertTrue(preloader.enabled)
        XCTAssertFalse(preloader.effectiveEnabled)
        preloader.suspendedByReactivePolicy = false
        XCTAssertTrue(preloader.effectiveEnabled)
        // Data Saver suspension stays independent.
        preloader.suspendedByDataSaver = true
        XCTAssertTrue(preloader.enabled)
        XCTAssertFalse(preloader.effectiveEnabled)
        preloader.suspendedByDataSaver = false
        XCTAssertTrue(preloader.effectiveEnabled)
        // Saved-off stays off whatever the flags do.
        preloader.enabled = false
        XCTAssertFalse(preloader.effectiveEnabled)
    }
}
