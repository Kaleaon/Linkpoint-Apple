// Mirror cycle 454 (STAGED) — XCTest for PoseRiggedUnifyPolicy.
// Android PR #112 ea17f1bc; Apple proof pending, UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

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

    func testAvatarPoserStateEulerToQuaternionAndPresets() {
        let identity = PoserQuat.fromEulerDegrees(pitch: 0, yaw: 0, roll: 0)
        XCTAssertEqual(identity.x, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.y, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.z, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.w, 1, accuracy: 1e-5)

        var state = AvatarPoserState()
        XCTAssertTrue(state.toQuaternionMap().isEmpty)

        // Setting a non-zero rotation auto-enables the poser.
        state.setRotation(PoserEulerDegrees(pitch: 25, yaw: -15, roll: 10), for: "mHead")
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(state.activeJointCount, 1)
        XCTAssertEqual(state.toQuaternionMap().count, 1)

        // Disabling returns an empty quaternion map while preserving sliders.
        state.enabled = false
        XCTAssertTrue(state.toQuaternionMap().isEmpty)
        XCTAssertEqual(state.activeJointCount, 1)

        // Built-in preset populates joints and enables poser.
        if let wave = PoserPreset.builtIn.first(where: { $0.id == "wave" }) {
            state.applyPreset(wave)
            XCTAssertTrue(state.enabled)
            XCTAssertEqual(state.activeJointCount, wave.rotations.count)
        } else {
            XCTFail("Expected built-in wave preset")
        }

        state.resetJoint("mHead")
        XCTAssertEqual(state.rotation(for: "mHead"), .zero)

        state.resetAll()
        XCTAssertEqual(state.activeJointCount, 0)
        XCTAssertTrue(state.toQuaternionMap().isEmpty)
    }

    #if !canImport(LinkpointCore)
        @MainActor
        func testAvatarPoseCoordinatorSelfPoserOverridesAndAnimesh() {
            let coordinator = AvatarPoseCoordinator()
            _ = coordinator.state(for: 50)
            _ = coordinator.state(for: 51)
            XCTAssertEqual(Set(coordinator.trackedAvatarIds), Set([50, 51]))

            let head = ["mHead": PoserQuat.fromEulerDegrees(pitch: 20, yaw: 0, roll: 0)]
            coordinator.selfPoserOverrides = head
            XCTAssertTrue(coordinator.state(for: 50).overridesDirty)
            XCTAssertTrue(coordinator.state(for: 51).overridesDirty)
            XCTAssertEqual(coordinator.poserOverrides(isSelf: true), head)
            XCTAssertTrue(coordinator.poserOverrides(isSelf: false).isEmpty)

            // Same map is a no-op: clear the dirty flags, re-assign,
            // and nothing is dirtied again.
            coordinator.notePoseStepped(localId: 50, phaseSeconds: 0)
            coordinator.notePoseStepped(localId: 51, phaseSeconds: 0)
            coordinator.selfPoserOverrides = head
            XCTAssertFalse(coordinator.state(for: 50).overridesDirty)
            XCTAssertFalse(coordinator.state(for: 51).overridesDirty)

            // Mesh-only Animesh tracking.
            XCTAssertFalse(coordinator.trackAnimesh(localId: 80, sculptKind: .other))
            XCTAssertTrue(coordinator.trackAnimesh(localId: 80, sculptKind: .mesh))
            XCTAssertNotNil(coordinator.animeshState(for: 80))

            // RenderingSettingsStore forwards poser updates into AvatarPoseCoordinator.
            let store = RenderingSettingsStore()
            var received: [String: PoserQuat] = [:]
            store.onSelfPoserOverridesChanged = { received = $0 }

            var poser = AvatarPoserState()
            poser.setRotation(PoserEulerDegrees(pitch: 15, yaw: 10, roll: 0), for: "mHead")
            store.updateAvatarPoserState(poser)
            XCTAssertEqual(store.avatarPoseCoordinator.selfPoserOverrides.count, 1)
            XCTAssertEqual(received.count, 1)

            store.resetForLogout()
            XCTAssertTrue(store.avatarPoseCoordinator.selfPoserOverrides.isEmpty)
            XCTAssertFalse(store.avatarPoserState.enabled)
        }
    #endif
}
