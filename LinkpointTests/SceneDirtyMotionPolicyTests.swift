// Mirror cycle 443 (STAGED behind s896) — XCTest goldens for
// SceneDirtyMotionPolicy, mirroring Android PR66 tests
// (SceneStoreMotionVersionTest / ObjectMediaTest / WaterPrimTest /
// AdaptiveOptimizationPipelineTest). Apple proof pending (no Xcode).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SceneDirtyMotionPolicyTests: XCTestCase {
    typealias P = SceneDirtyMotionPolicy

    func testPureMotionKeepsStructuralAndExpandsDepth8() {
        var v = P.VersionSplit()
        v.applyPacket(structuralChanged: P.packetIsStructural(
            hasFull: false, hasRemovedKilled: false,
            hasTextureBearingMotion: false
        ))
        XCTAssertEqual(v.version, 1)
        XCTAssertEqual(v.structuralVersion, 0)
        var children: [Int64: [Int64]] = [:]
        for id in Int64(1) ... 9 { children[id] = [id + 1] }
        XCTAssertEqual(P.motionExpansion(root: 1, children: children),
                       Array(Int64(1) ... 9))
    }

    func testStructuralMatrix() {
        XCTAssertTrue(P.packetIsStructural(hasFull: true,
                                           hasRemovedKilled: false, hasTextureBearingMotion: false))
        XCTAssertTrue(P.packetIsStructural(hasFull: false,
                                           hasRemovedKilled: true, hasTextureBearingMotion: false))
        XCTAssertTrue(P.packetIsStructural(hasFull: false,
                                           hasRemovedKilled: false, hasTextureBearingMotion: true))
        var v = P.VersionSplit()
        v.applyStructuralMutator()
        XCTAssertEqual(v.version, 1)
        XCTAssertEqual(v.structuralVersion, 1)
    }

    func testMotionQueueOverflow2048() {
        let q = P.BoundedMotionQueue()
        q.addAll((1 ... P.maxDirtyMotionIds).map { Int64($0) })
        XCTAssertFalse(q.drain().overflowed)
        q.addAll((1 ... (P.maxDirtyMotionIds + 20)).map { Int64($0) })
        let batch = q.drain()
        XCTAssertTrue(batch.overflowed)
        XCTAssertTrue(batch.localIds.isEmpty)
        XCTAssertEqual(q.drain(), .empty)
        q.addAll([7, 7, 8])
        XCTAssertEqual(Set(q.drain().localIds), [7, 8])
    }

    func testMediaDirtyRules() {
        let id = UUID()
        let first = P.ObjectFacts(localId: 77, fullId: id,
                                  mediaVersion: "v1", text: nil, parentId: 0,
                                  attachmentPoint: 0, isAvatar: false)
        XCTAssertTrue(P.recordDirty(prev: nil, next: first).mediaDirty)
        XCTAssertFalse(P.recordDirty(prev: first, next: first).mediaDirty)
        var newer = first; newer.mediaVersion = "v2"
        XCTAssertTrue(P.recordDirty(prev: first, next: newer).mediaDirty)
        var noMedia = first; noMedia.mediaVersion = nil
        XCTAssertFalse(P.recordDirty(prev: nil, next: noMedia).mediaDirty)
        XCTAssertEqual(P.markAllMediaDirty(objects: [first, noMedia]), [77])
    }

    func testWaterDirtyAndKilled() {
        let a = UUID(), b = UUID()
        let plain = P.ObjectFacts(localId: 10, fullId: a,
                                  mediaVersion: nil, text: nil, parentId: 0,
                                  attachmentPoint: 0, isAvatar: false)
        XCTAssertFalse(P.recordDirty(prev: nil, next: plain).waterDirty)
        var marked = plain; marked.text = "marker"
        XCTAssertTrue(P.recordDirty(prev: plain, next: marked).waterDirty)
        var replaced = marked; replaced.fullId = b
        let rec = P.recordDirty(prev: marked, next: replaced)
        XCTAssertEqual(rec.killedFullId, a)
        XCTAssertTrue(rec.waterDirty)
        var tracker: Set<UUID> = [a, b]
        P.trackerRemoveAll(marked: &tracker, killed: [b])
        XCTAssertEqual(tracker, [a])
    }

    func testDrainAndRequeue() {
        var ids: Set<Int64> = [1, 2, 3]
        XCTAssertEqual(Set(P.drainDirty(ids: &ids, present: [1, 3])), [1, 3])
        XCTAssertTrue(ids.isEmpty)
        P.requeue(id: 9, into: &ids, present: [1])
        XCTAssertTrue(ids.isEmpty)
        P.requeue(id: 1, into: &ids, present: [1])
        XCTAssertEqual(ids, [1])
    }

    func testMediaAndWaterActions() {
        XCTAssertEqual(P.mediaAction(launched: 2, launchCap: 2,
                                     hasFullId: true, versionParses: true, isNewer: true,
                                     fetchActive: false, inCooldown: false), .requeue)
        XCTAssertEqual(P.mediaAction(launched: 0, launchCap: 2,
                                     hasFullId: true, versionParses: true, isNewer: false,
                                     fetchActive: false, inCooldown: false), .skip)
        XCTAssertEqual(P.mediaAction(launched: 0, launchCap: 2,
                                     hasFullId: true, versionParses: true, isNewer: true,
                                     fetchActive: true, inCooldown: false), .requeue)
        XCTAssertEqual(P.mediaAction(launched: 0, launchCap: 2,
                                     hasFullId: true, versionParses: true, isNewer: true,
                                     fetchActive: false, inCooldown: false), .launch)
        XCTAssertEqual(P.waterAction(hasFullId: true, isMarker: true,
                                     isTracked: false, noteEvent: 1, hasCircuit: false,
                                     launched: 0, launchCap: 2), .requeue)
        XCTAssertEqual(P.waterAction(hasFullId: true, isMarker: false,
                                     isTracked: false, noteEvent: 1, hasCircuit: true,
                                     launched: 0, launchCap: 2), .skip)
        XCTAssertFalse(P.waterEligible(attachmentPoint: 1,
                                       hasAttachmentRoot: false, isAvatar: false))
        XCTAssertTrue(P.waterEligible(attachmentPoint: 0,
                                      hasAttachmentRoot: false, isAvatar: false))
    }

    func testFrameAndPatchDecisions() {
        XCTAssertEqual(P.filamentFrame(structuralChanged: false,
                                       forceSync: false, motionOverflowed: true, motionCount: 0,
                                       syncGateAllows: true), .structuralSync)
        XCTAssertEqual(P.filamentFrame(structuralChanged: false,
                                       forceSync: false, motionOverflowed: false, motionCount: 3,
                                       syncGateAllows: true), .patchMotion)
        XCTAssertEqual(P.glesFrame(structuralChanged: false,
                                   forceSync: false, motionOverflowed: false, motionCount: 3,
                                   nanosSinceSync: 200_000_001), .structuralSync)
        XCTAssertEqual(P.glesFrame(structuralChanged: false,
                                   forceSync: false, motionOverflowed: false, motionCount: 3,
                                   nanosSinceSync: 200_000_000), .patchMotion)
        XCTAssertEqual(P.filamentPatchKind(isAvatar: false,
                                           isAnimesh: false, hasRiggedDecoded: false,
                                           hasOwnerAvatar: true, inAnimatedDrawn: true), .animatedSkip)
        XCTAssertEqual(P.effectiveLodFactor(lodFactor: 0.1,
                                            lodScaleMultiplier: 1), 0.25, accuracy: 0.0001)
        XCTAssertTrue(P.isTransparentFace(useAlphaMask: false,
                                          alpha: 0.97, bomClearAlphaSkin: false, texHasAlpha: false))
        XCTAssertFalse(P.isTransparentFace(useAlphaMask: true,
                                           alpha: 0.5, bomClearAlphaSkin: false, texHasAlpha: true))
    }
}
