#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 454 (STAGED) — XCTest for PoseRiggedUnifyPolicy.
// Android PR #112 ea17f1bc; Apple proof pending, UNVERIFIED-ON-APPLE.
import XCTest

final class PoseRiggedUnifyPolicyTests: XCTestCase {
    typealias P = PoseRiggedUnifyPolicy

    func testSelfPoserDirtyOnlyOnChangeAndSelfOnly() {
        var store = P.SelfPoserOverrides()
        let head = ["mHead": PoserQuat(x: 0.1, y: 0, z: 0, w: 0.99)]
        XCTAssertEqual(store.set(head, trackedAvatarIds: [50, 51]), [50, 51])
        XCTAssertEqual(store.set(head, trackedAvatarIds: [50, 51]), [])
        XCTAssertEqual(store.overrides(isSelf: true), head)
        XCTAssertTrue(store.overrides(isSelf: false).isEmpty)
        XCTAssertEqual(store.set([:], trackedAvatarIds: [50]), [50])
    }

    func testAnimeshMeshOnly() {
        XCTAssertTrue(P.tracksAnimesh(sculpt: .mesh))
        XCTAssertFalse(P.tracksAnimesh(sculpt: .other))
        XCTAssertFalse(P.tracksAnimesh(sculpt: .none))
    }

    func testRiggedBuildAttachmentVsAnimesh() {
        let att = P.riggedBuild(objectLocalId: 9, objectScaleZ: 1,
                                ownerAvatarLocalId: 50, ownerScaleZ: 1.8, selfLocalId: 50,
                                isSelfAttachment: true, attachmentPointName: "Chest",
                                useGpu: true, jointCount: 90,
                                progressiveStreaming: true, distance: 200)
        XCTAssertFalse(att.isAnimesh); XCTAssertEqual(att.poseOwnerId, 50)
        XCTAssertEqual(att.fallbackScaleZ, 1.8); XCTAssertEqual(att.boneCount, 90)
        XCTAssertTrue(att.isRiggedAttachment && att.isBodyAttachment)
        XCTAssertTrue(att.isSelfAttachment); XCTAssertEqual(att.attachmentPointName, "Chest")
        XCTAssertTrue(att.prioritize) // owner is self
        let ani = P.riggedBuild(objectLocalId: 80, objectScaleZ: 2,
                                ownerAvatarLocalId: nil, ownerScaleZ: nil, selfLocalId: 50,
                                isSelfAttachment: true, attachmentPointName: "Chest",
                                useGpu: false, jointCount: 90,
                                progressiveStreaming: true, distance: 48)
        XCTAssertTrue(ani.isAnimesh); XCTAssertEqual(ani.poseOwnerId, 80)
        XCTAssertEqual(ani.boneCount, 0); XCTAssertFalse(ani.isSelfAttachment)
        XCTAssertNil(ani.attachmentPointName); XCTAssertFalse(ani.prioritize)
    }

    func testFallbackScaleClampAnimeshOnly() {
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: true, scaleZ: 0.1), 0.5)
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: true, scaleZ: 9), 3)
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: false, scaleZ: 9), 9)
    }

    func testReskinDecisionOrder() {
        func r(skin: Bool = true, ani: Bool = false, state: Bool = true,
               jelly: Bool = false, applied: Int64 = 1, rev: Int64 = 2,
               gpu: Bool = true, df: Int = 3, wf: Int = 3) -> P.Reskin {
            P.reskin(hasSkin: skin, isAnimesh: ani, hasState: state,
                     jellyDolled: jelly, appliedPoseRevision: applied,
                     poseRevision: rev, isGpuSkinned: gpu,
                     decodedFaceCount: df, drawnFaceCount: wf)
        }
        XCTAssertEqual(r(skin: false), .skipNoSkin)
        XCTAssertEqual(r(state: false), .skipNoState)
        XCTAssertEqual(r(jelly: true), .skipJellyDolled)
        XCTAssertEqual(r(ani: true, jelly: true), .uploadBonePalette)
        XCTAssertEqual(r(applied: 2), .skipRevisionCurrent)
        XCTAssertEqual(r(gpu: false, df: 2), .skipFaceCountMismatch)
        XCTAssertEqual(r(gpu: false), .reskinCpuFaces)
    }

    func testDistanceGateInclusive() {
        XCTAssertTrue(P.withinReskinDistance(dx: 48, dy: 0, dz: 0,
                                             isGpuSkinned: false, maxSkinDistance: 48, maxGpuSkinDistance: 96))
        XCTAssertFalse(P.withinReskinDistance(dx: 49, dy: 0, dz: 0,
                                              isGpuSkinned: false, maxSkinDistance: 48, maxGpuSkinDistance: 96))
        XCTAssertTrue(P.withinReskinDistance(dx: 49, dy: 0, dz: 0,
                                             isGpuSkinned: true, maxSkinDistance: 48, maxGpuSkinDistance: 96))
    }
}
