#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 442 (iOS, STAGED behind s896) — XCTest for
// UploadedCpuEvictionPolicy. Apple proof pending (no Xcode).
import XCTest

final class UploadedCpuEvictionPolicyTests: XCTestCase {
    typealias P = UploadedCpuEvictionPolicy

    func testCaps() {
        XCTAssertEqual(P.defaultMaxRiggedGeometryPoolBytes, 24 * 1024 * 1024)
        XCTAssertEqual(P.defaultMaxReadyForGpuBytes, 32 * 1024 * 1024)
        XCTAssertEqual(P.coercedCap(1), 1024)
        XCTAssertEqual(P.stagingMaxTotalRetainedBytes, 12 * 1024 * 1024)
    }

    func testPinDepthFloorsAtZero() {
        XCTAssertFalse(P.isPinned(depth: 0))
        XCTAssertTrue(P.isPinned(depth: P.pinDepth(afterBegin: 0)))
        XCTAssertEqual(P.pinDepth(afterEnd: 0), 0)
        XCTAssertEqual(P.pinDepth(afterEnd: 2), 1)
    }

    func testConsumeTexturePinnedAbsentPresent() {
        XCTAssertFalse(P.consumeTexture(pinned: true, entryBytes: 10,
                                        poolBytes: 10).removed)
        let absent = P.consumeTexture(pinned: false, entryBytes: nil,
                                      poolBytes: 10)
        XCTAssertFalse(absent.removed)
        XCTAssertTrue(absent.notifyStreamer)
        let hit = P.consumeTexture(pinned: false, entryBytes: 30,
                                   poolBytes: 10)
        XCTAssertTrue(hit.removed)
        XCTAssertEqual(hit.poolBytes, 0)
    }

    func testConsumeGeometryKeepCpuFaces() {
        let kept = P.consumeGeometry(
            pinned: false, present: true, keepCpuFacesForSkinning: true,
            cpuBytes: 100, packedBytes: 50, poolBytes: 150,
            maxGeometryPoolBytes: P.defaultMaxGeometryPoolBytes,
            maxRiggedGeometryPoolBytes: P.defaultMaxRiggedGeometryPoolBytes
        )
        XCTAssertEqual(kept, .keptCpuFaces(
            poolBytes: 100,
            evictOthersToCap: P.defaultMaxRiggedGeometryPoolBytes
        ))
        XCTAssertEqual(P.consumeGeometry(
            pinned: true, present: true, keepCpuFacesForSkinning: false,
            cpuBytes: 1, packedBytes: 1, poolBytes: 2,
            maxGeometryPoolBytes: 96, maxRiggedGeometryPoolBytes: 24
        ),
        .refused)
    }

    func testReadyQueueEvictsLowestExcludingNew() {
        let low = P.ReadyRequest(id: "low", priorityTier: 9, distanceSq: 100,
                                 generation: 1, entryBytes: 3000, isActive: false)
        let high = P.ReadyRequest(id: "self", priorityTier: 0, distanceSq: 0,
                                  generation: 2, entryBytes: 3000, isActive: false)
        let r = P.enqueueReadyBounded(queue: [low], trackedBytes: 3000,
                                      newRequest: high, maxReadyForGpuBytes: 4096)
        XCTAssertEqual(r.evicted.map(\.id), ["low"])
        XCTAssertEqual(r.queue.map(\.id), ["self"])
        XCTAssertEqual(r.trackedBytes, 3000)
    }

    func testDispatchGateAndFlip() {
        XCTAssertTrue(P.dispatchBlocked(readyBytes: 32, maxReady: 32))
        XCTAssertFalse(P.dispatchBlocked(readyBytes: 31, maxReady: 32))
        XCTAssertTrue(P.shouldFlipRows(width: 2, height: 2, level0Bytes: 16))
        XCTAssertFalse(P.shouldFlipRows(width: 2, height: 1, level0Bytes: 8))
        XCTAssertEqual(P.flippedRows([1, 2, 3, 4, 5, 6, 7, 8], width: 1, height: 2),
                       [5, 6, 7, 8, 1, 2, 3, 4])
    }

    func testRiggedFillRules() {
        XCTAssertTrue(P.useUintIndices(isEs3: true, vertexCount: 65536))
        XCTAssertFalse(P.useUintIndices(isEs3: true, vertexCount: 65535))
        XCTAssertEqual(P.clampedJoint(99, maxBoneIndex: 10), 10)
        let w = P.normalizedWeights((0, 0, 0, 0))
        XCTAssertEqual(w.0, 1)
        XCTAssertEqual(w.1, 0)
    }

    func testPreviewMipNotConsumed() {
        XCTAssertFalse(P.shouldConsumeTexture(isPreviewMip: true))
        XCTAssertTrue(P.shouldConsumeTexture(isPreviewMip: false))
        XCTAssertTrue(P.shouldPoolOnUpload(pinned: true))
        XCTAssertFalse(P.shouldPoolOnUpload(pinned: false))
    }
}
