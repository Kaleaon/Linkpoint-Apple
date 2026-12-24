// Linkpoint for iOS — .anim joint constraints (mirror cycle 175, design §14).
//
// Swift-side mirror of the trunk's AnimConstraints.kt
// (Linkpoint-Android remote main e62cc9fb, "feat(core): .anim joint
// constraints — POINT/PLANE solver, player collection, rig FK apply
// (Phase 1)", parent d8dc1da7, committed 2026-12-04T21:16:47Z):
// the POINT/PLANE joint-constraint solver from Second Life's
// `LLKeyframeMotion::applyConstraint` / `applyConstraints`
// (`indra/llcharacter/llkeyframemotion.cpp`), the joint table it
// solves over, and the blended-pose seam the player and rig land
// on.
//
// Semantics (from the trunk file's KDoc, verified against the
// fetched blob — see docs/ANIM-CONSTRAINTS-IOS.md):
// - Constraint types: 0 = POINT (source volume pulled straight at
//   the target point), 1 = PLANE (target projected onto the plane
//   through the keyframed source position whose normal points from
//   the target joint to the target point). Unknown types skipped.
// - `targetVolume == "GROUND"` constrains to the ground; there is
//   no ground in avatar-root space, so GROUND constraints are
//   skipped (recorded, not faked).
// - `chainLength` is NOT inclusive of the source bone itself: for
//   source `R_HAND` with chain length 2 the chain joints are
//   `R_LOWER_ARM` (elbow) and `R_UPPER_ARM` (shoulder). The chain
//   is the source joint's ancestors: index 0 is the source joint's
//   parent, index `chainLength` is the root. Per the SL Wiki,
//   chain length 4 crashes the viewer and > 4 prevents the
//   animation from playing, so only 0...3 are applied here.
// - Weight is the constraint's own ease-window factor:
//   `min(clampRescale(time, easeInStart, easeInStop, 0, 1),
//   clampRescale(time, easeOutStart, easeOutStop, 1, 0))`, 0 before
//   `easeInStart`, 0 after `easeOutStop` — including the viewer's
//   quirk that `easeOutStop == 0` deactivates the constraint for
//   any `time > 0` while the weight formula itself treats 0 as
//   "no ease-out". Mirrored exactly.
// - A chain constraint shears the chain toward the goal (each
//   intermediate joint moves toward its keyframed position plus
//   its fraction of the source-to-target vector), relaxes the
//   segment lengths with the viewer's verlet step
//   (`JOINT_LENGTH_K = 0.7`, 20 iterations max, early exit when
//   every acceleration is below `0.0005^2`), then rotates each
//   chain joint root-down with a shortest-arc fixup so its child
//   points at the relaxed position. The end joint keeps its
//   pre-solve world orientation.
// - A `chainLength == 0` constraint is positional only: the source
//   joint's local position offset moves by
//   `source_to_target * weight` (in the source joint's parent
//   space).
//
// Known deviations from the viewer (stateless first cut — the
// solver is a pure function of one frame, with no per-constraint
// state carried between frames): the trunk's list, carried over
// verbatim — the viewer smooths the reachability weight over
// frames (`mWeight` lerps 0.3/frame toward 1 when reachable,
// 0.1/frame toward 0 when not) and keeps the previous frame's
// intermediate positions in pelvis space (`mPositions`,
// `mFixupDistanceRMS`); here the reachability weight applies
// immediately (1 / 0) and each frame starts from the keyframed
// pose. The viewer scales the relaxation iteration count by the
// character's pixel area (1...20); here it is always at most 20
// with the same early exit. The viewer's `velocities` array is
// uninitialised stack memory on the first frame; here it starts
// at zero (the sane value). The viewer requires every chain joint
// to have a joint-motion track in the animation; here any rig
// joint may be a chain joint. A `chainLength == 0` constraint
// moves the source joint itself here (the viewer moves the END
// joint and only when its joint state has POS usage — pelvis only
// in practice; the two agree on the source point's world delta).
// `targetDir` / `mUseTargetOffset` are parsed but unused by the
// viewer's `applyConstraint` in this source version, so they are
// unused here too.
//
// iOS notes (this file's own adaptations, none behavioural):
// - Operates on CameraQuat / CameraVec3 (CameraPresets.swift) —
//   the tree's quat/vec types, the Swift mirrors of core Quat /
//   Vec3. `CameraVec3.normalized()` matches the trunk's exactly
//   (degenerate returns (0, 0, 1)), and `CameraQuat`'s `*` is the
//   trunk's Hamilton product (Director.swift extension).
// - `CameraQuat.inverse()` is added here: the trunk's
//   `Quat.inverse()` is the plain conjugate ("rotations in this
//   codebase are unit quaternions, so the conjugate is the
//   inverse") — mirrored exactly, no length division.
// - The weight < 1 blends use `AnimSlerp.nlerp` (AnimSlerp.swift,
//   cycle 133) — the trunk's `KeyframeAnim.nlerpQuat`, already
//   mirrored; no second nlerp lives here.
// - No `.anim` player or rig exists on iOS yet (no AnimDecoder /
//   AnimationPlayer / AvatarRig — O-SL-2). `AnimConstraint` is the
//   trunk's `KeyframeAnim.AnimConstraint` record as a standalone
//   value type so the solver is usable and testable now; the
//   decoder owns it when it lands. `AnimBlendedPose` is the
//   SessionBridge seam: the trunk's `BlendedPose.constraints`
//   collection, the solve-after-FK + re-run-FK step of
//   `AvatarRig.computePose`, and the constraints-only-poses-are-
//   non-null rule of `AvatarRenderer` all land on it — see its
//   doc comment. Nothing in this file touches SessionBridge.swift
//   itself (it imports UIKit + linkpoint_base and is excluded
//   from the SwiftPM target); the seam is the contract, and the
//   wiring lands with the player.
//
// No Xcode compile — Apple proof pending.

import Foundation

extension CameraQuat {
    /// The inverse rotation — the trunk's `Quat.inverse()`,
    /// verbatim: rotations in this codebase are unit quaternions,
    /// so the conjugate IS the inverse (no length division).
    func inverse() -> CameraQuat {
        CameraQuat(x: -x, y: -y, z: -z, w: w)
    }
}

/// One skeleton joint — the trunk's `AvatarRig.JointDef`
/// (name, parent name or nil for the root, rest offset in parent
/// space, base scale). The trunk's table is parent-before-child.
struct AnimJointDef: Equatable {
    var name: String
    var parent: String?
    var pos: CameraVec3
    var scale: CameraVec3

    init(name: String, parent: String?, pos: CameraVec3,
         scale: CameraVec3 = CameraVec3(x: 1, y: 1, z: 1)) {
        self.name = name
        self.parent = parent
        self.pos = pos
        self.scale = scale
    }
}

/// The full Second Life / OpenSim avatar skeleton hierarchy (base
/// bones, Bento bones, collision volumes) — the trunk's
/// `AvatarRig.JOINTS`, verbatim: 157 joints in topological
/// parent-before-child order, rest offsets from Second Life's
/// official `avatar_skeleton.xml` (meters, Z-up, +X forward,
/// +Y left). The solver needs the whole table: constraint volumes
/// name collision volumes (`L_HAND`, `CHEST`) as well as bones,
/// and the end-to-end hand-to-chest vector runs over it.
enum AnimRigJoints {
    static let joints: [AnimJointDef] = [
        // Root & Spine
        AnimJointDef(name: "mPelvis", parent: nil, pos: CameraVec3(x: 0, y: 0, z: 0)),
        AnimJointDef(name: "mSpine1", parent: "mPelvis", pos: CameraVec3(x: 0, y: 0, z: 0.042)),
        AnimJointDef(name: "mSpine2", parent: "mSpine1", pos: CameraVec3(x: 0, y: 0, z: 0.042)),
        AnimJointDef(name: "mTorso", parent: "mPelvis", pos: CameraVec3(x: 0, y: 0, z: 0.084)),
        AnimJointDef(name: "mSpine3", parent: "mTorso", pos: CameraVec3(x: 0, y: 0, z: 0.102)),
        AnimJointDef(name: "mSpine4", parent: "mSpine3", pos: CameraVec3(x: 0, y: 0, z: 0.103)),
        AnimJointDef(name: "mChest", parent: "mTorso", pos: CameraVec3(x: 0, y: 0, z: 0.205)),
        AnimJointDef(name: "mNeck", parent: "mChest", pos: CameraVec3(x: -0.010, y: 0, z: 0.251)),
        AnimJointDef(name: "mHead", parent: "mNeck", pos: CameraVec3(x: 0, y: 0, z: 0.076)),
        AnimJointDef(name: "mSkull", parent: "mHead", pos: CameraVec3(x: 0, y: 0, z: 0.079)),
        AnimJointDef(name: "mEyeLeft", parent: "mHead", pos: CameraVec3(x: 0.098, y: 0.036, z: 0.079)),
        AnimJointDef(name: "mEyeRight", parent: "mHead", pos: CameraVec3(x: 0.098, y: -0.036, z: 0.079)),
        AnimJointDef(name: "mGroin", parent: "mPelvis", pos: CameraVec3(x: 0.038, y: 0, z: -0.097)),
        // Left arm
        AnimJointDef(name: "mCollarLeft", parent: "mChest", pos: CameraVec3(x: -0.021, y: 0.085, z: 0.165)),
        AnimJointDef(name: "mShoulderLeft", parent: "mCollarLeft", pos: CameraVec3(x: 0, y: 0.079, z: -0.010)),
        AnimJointDef(name: "mElbowLeft", parent: "mShoulderLeft", pos: CameraVec3(x: 0, y: 0.248, z: 0)),
        AnimJointDef(name: "mWristLeft", parent: "mElbowLeft", pos: CameraVec3(x: 0, y: 0.205, z: 0)),
        // Right arm
        AnimJointDef(name: "mCollarRight", parent: "mChest", pos: CameraVec3(x: -0.021, y: -0.085, z: 0.165)),
        AnimJointDef(name: "mShoulderRight", parent: "mCollarRight", pos: CameraVec3(x: 0, y: -0.079, z: -0.010)),
        AnimJointDef(name: "mElbowRight", parent: "mShoulderRight", pos: CameraVec3(x: 0, y: -0.248, z: 0)),
        AnimJointDef(name: "mWristRight", parent: "mElbowRight", pos: CameraVec3(x: 0, y: -0.205, z: 0)),
        // Left leg
        AnimJointDef(name: "mHipLeft", parent: "mPelvis", pos: CameraVec3(x: 0.034, y: 0.127, z: -0.041)),
        AnimJointDef(name: "mKneeLeft", parent: "mHipLeft", pos: CameraVec3(x: -0.001, y: -0.046, z: -0.491)),
        AnimJointDef(name: "mAnkleLeft", parent: "mKneeLeft", pos: CameraVec3(x: -0.029, y: 0.001, z: -0.468)),
        AnimJointDef(name: "mFootLeft", parent: "mAnkleLeft", pos: CameraVec3(x: 0.112, y: 0, z: -0.061)),
        AnimJointDef(name: "mToeLeft", parent: "mFootLeft", pos: CameraVec3(x: 0.109, y: 0, z: 0)),
        // Right leg
        AnimJointDef(name: "mHipRight", parent: "mPelvis", pos: CameraVec3(x: 0.034, y: -0.127, z: -0.041)),
        AnimJointDef(name: "mKneeRight", parent: "mHipRight", pos: CameraVec3(x: -0.001, y: 0.046, z: -0.491)),
        AnimJointDef(name: "mAnkleRight", parent: "mKneeRight", pos: CameraVec3(x: -0.029, y: -0.001, z: -0.468)),
        AnimJointDef(name: "mFootRight", parent: "mAnkleRight", pos: CameraVec3(x: 0.112, y: 0, z: -0.061)),
        AnimJointDef(name: "mToeRight", parent: "mFootRight", pos: CameraVec3(x: 0.109, y: 0, z: 0)),
        // Bento Left Hand
        AnimJointDef(name: "mHandThumb1Left", parent: "mWristLeft", pos: CameraVec3(x: 0.031, y: 0.026, z: 0.004)),
        AnimJointDef(name: "mHandThumb2Left", parent: "mHandThumb1Left", pos: CameraVec3(x: 0.028, y: 0.032, z: -0.001)),
        AnimJointDef(name: "mHandThumb3Left", parent: "mHandThumb2Left", pos: CameraVec3(x: 0.023, y: 0.031, z: -0.001)),
        AnimJointDef(name: "mHandIndex1Left", parent: "mWristLeft", pos: CameraVec3(x: 0.038, y: 0.097, z: 0.015)),
        AnimJointDef(name: "mHandIndex2Left", parent: "mHandIndex1Left", pos: CameraVec3(x: 0.017, y: 0.036, z: -0.006)),
        AnimJointDef(name: "mHandIndex3Left", parent: "mHandIndex2Left", pos: CameraVec3(x: 0.014, y: 0.032, z: -0.006)),
        AnimJointDef(name: "mHandMiddle1Left", parent: "mWristLeft", pos: CameraVec3(x: 0.013, y: 0.101, z: 0.016)),
        AnimJointDef(name: "mHandMiddle2Left", parent: "mHandMiddle1Left", pos: CameraVec3(x: -0.002, y: 0.040, z: -0.006)),
        AnimJointDef(name: "mHandMiddle3Left", parent: "mHandMiddle2Left", pos: CameraVec3(x: -0.001, y: 0.043, z: -0.008)),
        AnimJointDef(name: "mHandRing1Left", parent: "mWristLeft", pos: CameraVec3(x: -0.010, y: 0.099, z: 0.009)),
        AnimJointDef(name: "mHandRing2Left", parent: "mHandRing1Left", pos: CameraVec3(x: -0.013, y: 0.038, z: -0.009)),
        AnimJointDef(name: "mHandRing3Left", parent: "mHandRing2Left", pos: CameraVec3(x: -0.014, y: 0.040, z: -0.009)),
        AnimJointDef(name: "mHandPinky1Left", parent: "mWristLeft", pos: CameraVec3(x: -0.031, y: 0.095, z: 0.003)),
        AnimJointDef(name: "mHandPinky2Left", parent: "mHandPinky1Left", pos: CameraVec3(x: -0.024, y: 0.025, z: -0.006)),
        AnimJointDef(name: "mHandPinky3Left", parent: "mHandPinky2Left", pos: CameraVec3(x: -0.015, y: 0.018, z: -0.004)),
        // Bento Right Hand
        AnimJointDef(name: "mHandThumb1Right", parent: "mWristRight", pos: CameraVec3(x: 0.031, y: -0.026, z: 0.004)),
        AnimJointDef(name: "mHandThumb2Right", parent: "mHandThumb1Right", pos: CameraVec3(x: 0.028, y: -0.032, z: -0.001)),
        AnimJointDef(name: "mHandThumb3Right", parent: "mHandThumb2Right", pos: CameraVec3(x: 0.023, y: -0.031, z: -0.001)),
        AnimJointDef(name: "mHandIndex1Right", parent: "mWristRight", pos: CameraVec3(x: 0.038, y: -0.097, z: 0.015)),
        AnimJointDef(name: "mHandIndex2Right", parent: "mHandIndex1Right", pos: CameraVec3(x: 0.017, y: -0.036, z: -0.006)),
        AnimJointDef(name: "mHandIndex3Right", parent: "mHandIndex2Right", pos: CameraVec3(x: 0.014, y: -0.032, z: -0.006)),
        AnimJointDef(name: "mHandMiddle1Right", parent: "mWristRight", pos: CameraVec3(x: 0.013, y: -0.101, z: 0.016)),
        AnimJointDef(name: "mHandMiddle2Right", parent: "mHandMiddle1Right", pos: CameraVec3(x: -0.002, y: -0.040, z: -0.006)),
        AnimJointDef(name: "mHandMiddle3Right", parent: "mHandMiddle2Right", pos: CameraVec3(x: -0.001, y: -0.043, z: -0.008)),
        AnimJointDef(name: "mHandRing1Right", parent: "mWristRight", pos: CameraVec3(x: -0.010, y: -0.099, z: 0.009)),
        AnimJointDef(name: "mHandRing2Right", parent: "mHandRing1Right", pos: CameraVec3(x: -0.013, y: -0.038, z: -0.009)),
        AnimJointDef(name: "mHandRing3Right", parent: "mHandRing2Right", pos: CameraVec3(x: -0.014, y: -0.040, z: -0.009)),
        AnimJointDef(name: "mHandPinky1Right", parent: "mWristRight", pos: CameraVec3(x: -0.031, y: -0.095, z: 0.003)),
        AnimJointDef(name: "mHandPinky2Right", parent: "mHandPinky1Right", pos: CameraVec3(x: -0.024, y: -0.025, z: -0.006)),
        AnimJointDef(name: "mHandPinky3Right", parent: "mHandPinky2Right", pos: CameraVec3(x: -0.015, y: -0.018, z: -0.004)),
        // Bento Face
        AnimJointDef(name: "mFaceRoot", parent: "mHead", pos: CameraVec3(x: 0.028, y: 0, z: 0.043)),
        AnimJointDef(name: "mFaceJaw", parent: "mFaceRoot", pos: CameraVec3(x: 0.005, y: 0, z: -0.044)),
        AnimJointDef(name: "mFaceJawShaper", parent: "mFaceRoot", pos: CameraVec3(x: 0.005, y: 0, z: -0.044)),
        AnimJointDef(name: "mFaceChin", parent: "mFaceJaw", pos: CameraVec3(x: 0.072, y: 0, z: -0.049)),
        AnimJointDef(name: "mFaceTeethLower", parent: "mFaceJaw", pos: CameraVec3(x: 0.032, y: 0, z: -0.026)),
        AnimJointDef(name: "mFaceTeethUpper", parent: "mFaceRoot", pos: CameraVec3(x: 0.032, y: 0, z: -0.056)),
        AnimJointDef(name: "mFaceTongueBase", parent: "mFaceTeethLower", pos: CameraVec3(x: 0.020, y: 0, z: 0.005)),
        AnimJointDef(name: "mFaceTongueTip", parent: "mFaceTongueBase", pos: CameraVec3(x: 0.028, y: 0, z: 0)),
        AnimJointDef(name: "mFaceEar1Left", parent: "mFaceRoot", pos: CameraVec3(x: -0.028, y: 0.068, z: 0.008)),
        AnimJointDef(name: "mFaceEar2Left", parent: "mFaceEar1Left", pos: CameraVec3(x: -0.012, y: 0.018, z: 0.008)),
        AnimJointDef(name: "mFaceEar1Right", parent: "mFaceRoot", pos: CameraVec3(x: -0.028, y: -0.068, z: 0.008)),
        AnimJointDef(name: "mFaceEar2Right", parent: "mFaceEar1Right", pos: CameraVec3(x: -0.012, y: -0.018, z: 0.008)),
        AnimJointDef(name: "mFaceNoseBridge", parent: "mFaceRoot", pos: CameraVec3(x: 0.070, y: 0, z: 0.030)),
        AnimJointDef(name: "mFaceNoseCenter", parent: "mFaceRoot", pos: CameraVec3(x: 0.088, y: 0, z: 0.004)),
        AnimJointDef(name: "mFaceNoseBase", parent: "mFaceRoot", pos: CameraVec3(x: 0.076, y: 0, z: -0.018)),
        AnimJointDef(name: "mFaceNoseLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.074, y: 0.014, z: -0.014)),
        AnimJointDef(name: "mFaceNoseRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.074, y: -0.014, z: -0.014)),
        AnimJointDef(name: "mFaceLipUpperCenter", parent: "mFaceRoot", pos: CameraVec3(x: 0.080, y: 0, z: -0.040)),
        AnimJointDef(name: "mFaceLipUpperLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.076, y: 0.015, z: -0.040)),
        AnimJointDef(name: "mFaceLipUpperRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.076, y: -0.015, z: -0.040)),
        AnimJointDef(name: "mFaceLipCornerLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: 0.026, z: -0.046)),
        AnimJointDef(name: "mFaceLipCornerRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: -0.026, z: -0.046)),
        AnimJointDef(name: "mFaceLipLowerCenter", parent: "mFaceJaw", pos: CameraVec3(x: 0.076, y: 0, z: -0.010)),
        AnimJointDef(name: "mFaceLipLowerLeft", parent: "mFaceJaw", pos: CameraVec3(x: 0.072, y: 0.015, z: -0.010)),
        AnimJointDef(name: "mFaceLipLowerRight", parent: "mFaceJaw", pos: CameraVec3(x: 0.072, y: -0.015, z: -0.010)),
        AnimJointDef(name: "mFaceEyeLidUpperLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: 0.034, z: 0.040)),
        AnimJointDef(name: "mFaceEyeLidLowerLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: 0.034, z: 0.028)),
        AnimJointDef(name: "mFaceEyeLidUpperRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: -0.034, z: 0.040)),
        AnimJointDef(name: "mFaceEyeLidLowerRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: -0.034, z: 0.028)),
        AnimJointDef(name: "mFaceEyebrowOuterLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.060, y: 0.052, z: 0.056)),
        AnimJointDef(name: "mFaceEyebrowCenterLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.070, y: 0.034, z: 0.060)),
        AnimJointDef(name: "mFaceEyebrowInnerLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.074, y: 0.014, z: 0.056)),
        AnimJointDef(name: "mFaceEyebrowOuterRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.060, y: -0.052, z: 0.056)),
        AnimJointDef(name: "mFaceEyebrowCenterRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.070, y: -0.034, z: 0.060)),
        AnimJointDef(name: "mFaceEyebrowInnerRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.074, y: -0.014, z: 0.056)),
        AnimJointDef(name: "mFaceCheekUpperLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.056, y: 0.045, z: 0.008)),
        AnimJointDef(name: "mFaceCheekLowerLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.052, y: 0.042, z: -0.028)),
        AnimJointDef(name: "mFaceCheekUpperRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.056, y: -0.045, z: 0.008)),
        AnimJointDef(name: "mFaceCheekLowerRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.052, y: -0.042, z: -0.028)),
        AnimJointDef(name: "mFaceForeheadLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.056, y: 0.034, z: 0.084)),
        AnimJointDef(name: "mFaceForeheadCenter", parent: "mFaceRoot", pos: CameraVec3(x: 0.066, y: 0, z: 0.088)),
        AnimJointDef(name: "mFaceForeheadRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.056, y: -0.034, z: 0.084)),
        AnimJointDef(name: "mFaceEyeAltLeft", parent: "mFaceRoot", pos: CameraVec3(x: 0.070, y: 0.036, z: 0.036)),
        AnimJointDef(name: "mFaceEyeAltRight", parent: "mFaceRoot", pos: CameraVec3(x: 0.070, y: -0.036, z: 0.036)),
        // Bento Wings, Tail, Hind Limbs
        AnimJointDef(name: "mWingsRoot", parent: "mChest", pos: CameraVec3(x: -0.088, y: 0, z: 0.140)),
        AnimJointDef(name: "mWing1Left", parent: "mWingsRoot", pos: CameraVec3(x: -0.04, y: 0.08, z: 0.04)),
        AnimJointDef(name: "mWing2Left", parent: "mWing1Left", pos: CameraVec3(x: -0.06, y: 0.22, z: 0.10)),
        AnimJointDef(name: "mWing3Left", parent: "mWing2Left", pos: CameraVec3(x: -0.04, y: 0.26, z: 0.02)),
        AnimJointDef(name: "mWing4Left", parent: "mWing3Left", pos: CameraVec3(x: -0.02, y: 0.24, z: -0.06)),
        AnimJointDef(name: "mWing4FanLeft", parent: "mWing4Left", pos: CameraVec3(x: -0.02, y: 0.16, z: -0.08)),
        AnimJointDef(name: "mWing1Right", parent: "mWingsRoot", pos: CameraVec3(x: -0.04, y: -0.08, z: 0.04)),
        AnimJointDef(name: "mWing2Right", parent: "mWing1Right", pos: CameraVec3(x: -0.06, y: -0.22, z: 0.10)),
        AnimJointDef(name: "mWing3Right", parent: "mWing2Right", pos: CameraVec3(x: -0.04, y: -0.26, z: 0.02)),
        AnimJointDef(name: "mWing4Right", parent: "mWing3Right", pos: CameraVec3(x: -0.02, y: -0.24, z: -0.06)),
        AnimJointDef(name: "mWing4FanRight", parent: "mWing4Right", pos: CameraVec3(x: -0.02, y: -0.16, z: -0.08)),
        AnimJointDef(name: "mTail1", parent: "mPelvis", pos: CameraVec3(x: -0.114, y: 0, z: -0.032)),
        AnimJointDef(name: "mTail2", parent: "mTail1", pos: CameraVec3(x: -0.130, y: 0, z: -0.020)),
        AnimJointDef(name: "mTail3", parent: "mTail2", pos: CameraVec3(x: -0.130, y: 0, z: -0.015)),
        AnimJointDef(name: "mTail4", parent: "mTail3", pos: CameraVec3(x: -0.120, y: 0, z: -0.010)),
        AnimJointDef(name: "mTail5", parent: "mTail4", pos: CameraVec3(x: -0.110, y: 0, z: 0)),
        AnimJointDef(name: "mTail6", parent: "mTail5", pos: CameraVec3(x: -0.100, y: 0, z: 0.010)),
        AnimJointDef(name: "mHindLimbsRoot", parent: "mPelvis", pos: CameraVec3(x: -0.20, y: 0, z: 0)),
        AnimJointDef(name: "mHindLimb1Left", parent: "mHindLimbsRoot", pos: CameraVec3(x: -0.06, y: 0.12, z: -0.04)),
        AnimJointDef(name: "mHindLimb2Left", parent: "mHindLimb1Left", pos: CameraVec3(x: -0.02, y: -0.02, z: -0.45)),
        AnimJointDef(name: "mHindLimb3Left", parent: "mHindLimb2Left", pos: CameraVec3(x: -0.03, y: 0, z: -0.45)),
        AnimJointDef(name: "mHindLimb4Left", parent: "mHindLimb3Left", pos: CameraVec3(x: 0.08, y: 0, z: -0.08)),
        AnimJointDef(name: "mHindLimb1Right", parent: "mHindLimbsRoot", pos: CameraVec3(x: -0.06, y: -0.12, z: -0.04)),
        AnimJointDef(name: "mHindLimb2Right", parent: "mHindLimb1Right", pos: CameraVec3(x: -0.02, y: 0.02, z: -0.45)),
        AnimJointDef(name: "mHindLimb3Right", parent: "mHindLimb2Right", pos: CameraVec3(x: -0.03, y: 0, z: -0.45)),
        AnimJointDef(name: "mHindLimb4Right", parent: "mHindLimb3Right", pos: CameraVec3(x: 0.08, y: 0, z: -0.08)),
        // Fitted-mesh Collision Volumes (official avatar_skeleton.xml offsets & base scales)
        AnimJointDef(name: "PELVIS", parent: "mPelvis", pos: CameraVec3(x: 0.01, y: 0, z: -0.02), scale: CameraVec3(x: 0.12, y: 0.16, z: 0.16)),
        AnimJointDef(name: "BUTT", parent: "mPelvis", pos: CameraVec3(x: -0.06, y: 0, z: -0.10), scale: CameraVec3(x: 0.10, y: 0.18, z: 0.12)),
        AnimJointDef(name: "BELLY", parent: "mTorso", pos: CameraVec3(x: 0.028, y: 0, z: 0.040), scale: CameraVec3(x: 0.11, y: 0.14, z: 0.12)),
        AnimJointDef(name: "LOWER_BACK", parent: "mTorso", pos: CameraVec3(x: -0.015, y: 0, z: 0.010), scale: CameraVec3(x: 0.10, y: 0.12, z: 0.10)),
        AnimJointDef(name: "LEFT_HANDLE", parent: "mTorso", pos: CameraVec3(x: 0, y: 0.075, z: 0.020), scale: CameraVec3(x: 0.06, y: 0.05, z: 0.06)),
        AnimJointDef(name: "RIGHT_HANDLE", parent: "mTorso", pos: CameraVec3(x: 0, y: -0.075, z: 0.020), scale: CameraVec3(x: 0.06, y: 0.05, z: 0.06)),
        AnimJointDef(name: "CHEST", parent: "mChest", pos: CameraVec3(x: 0.015, y: 0, z: 0.085), scale: CameraVec3(x: 0.12, y: 0.15, z: 0.13)),
        AnimJointDef(name: "UPPER_BACK", parent: "mChest", pos: CameraVec3(x: -0.020, y: 0, z: 0.100), scale: CameraVec3(x: 0.10, y: 0.14, z: 0.12)),
        AnimJointDef(name: "LEFT_PEC", parent: "mChest", pos: CameraVec3(x: 0.082, y: 0.082, z: 0.042), scale: CameraVec3(x: 0.05, y: 0.05, z: 0.05)),
        AnimJointDef(name: "RIGHT_PEC", parent: "mChest", pos: CameraVec3(x: 0.082, y: -0.082, z: 0.042), scale: CameraVec3(x: 0.05, y: 0.05, z: 0.05)),
        AnimJointDef(name: "NECK", parent: "mNeck", pos: CameraVec3(x: 0.010, y: 0, z: 0.040), scale: CameraVec3(x: 0.05, y: 0.05, z: 0.05)),
        AnimJointDef(name: "HEAD", parent: "mHead", pos: CameraVec3(x: 0.020, y: 0, z: 0.070), scale: CameraVec3(x: 0.11, y: 0.09, z: 0.11)),
        AnimJointDef(name: "L_CLAVICLE", parent: "mCollarLeft", pos: CameraVec3(x: 0.020, y: 0.020, z: 0.020), scale: CameraVec3(x: 0.05, y: 0.07, z: 0.05)),
        AnimJointDef(name: "R_CLAVICLE", parent: "mCollarRight", pos: CameraVec3(x: 0.020, y: -0.020, z: 0.020), scale: CameraVec3(x: 0.05, y: 0.07, z: 0.05)),
        AnimJointDef(name: "L_UPPER_ARM", parent: "mShoulderLeft", pos: CameraVec3(x: 0, y: 0.120, z: 0.010), scale: CameraVec3(x: 0.05, y: 0.17, z: 0.05)),
        AnimJointDef(name: "R_UPPER_ARM", parent: "mShoulderRight", pos: CameraVec3(x: 0, y: -0.120, z: 0.010), scale: CameraVec3(x: 0.05, y: 0.17, z: 0.05)),
        AnimJointDef(name: "L_LOWER_ARM", parent: "mElbowLeft", pos: CameraVec3(x: 0, y: 0.100, z: 0), scale: CameraVec3(x: 0.04, y: 0.14, z: 0.04)),
        AnimJointDef(name: "R_LOWER_ARM", parent: "mElbowRight", pos: CameraVec3(x: 0, y: -0.100, z: 0), scale: CameraVec3(x: 0.04, y: 0.14, z: 0.04)),
        AnimJointDef(name: "L_HAND", parent: "mWristLeft", pos: CameraVec3(x: 0.010, y: 0.050, z: 0), scale: CameraVec3(x: 0.05, y: 0.08, z: 0.03)),
        AnimJointDef(name: "R_HAND", parent: "mWristRight", pos: CameraVec3(x: 0.010, y: -0.050, z: 0), scale: CameraVec3(x: 0.05, y: 0.08, z: 0.03)),
        AnimJointDef(name: "L_UPPER_LEG", parent: "mHipLeft", pos: CameraVec3(x: -0.020, y: 0, z: -0.200), scale: CameraVec3(x: 0.09, y: 0.09, z: 0.32)),
        AnimJointDef(name: "R_UPPER_LEG", parent: "mHipRight", pos: CameraVec3(x: -0.020, y: 0, z: -0.200), scale: CameraVec3(x: 0.09, y: 0.09, z: 0.32)),
        AnimJointDef(name: "L_LOWER_LEG", parent: "mKneeLeft", pos: CameraVec3(x: -0.020, y: 0, z: -0.200), scale: CameraVec3(x: 0.06, y: 0.06, z: 0.25)),
        AnimJointDef(name: "R_LOWER_LEG", parent: "mKneeRight", pos: CameraVec3(x: -0.020, y: 0, z: -0.200), scale: CameraVec3(x: 0.06, y: 0.06, z: 0.25)),
        AnimJointDef(name: "L_FOOT", parent: "mAnkleLeft", pos: CameraVec3(x: 0.077, y: 0, z: -0.041), scale: CameraVec3(x: 0.11, y: 0.05, z: 0.05)),
        AnimJointDef(name: "R_FOOT", parent: "mAnkleRight", pos: CameraVec3(x: 0.077, y: 0, z: -0.041), scale: CameraVec3(x: 0.11, y: 0.05, z: 0.05)),
    ]

    /// Name → index, the trunk's `AvatarRig.JOINT_INDEX`.
    static let index: [String: Int] = {
        var map: [String: Int] = [:]
        for (i, joint) in joints.enumerated() { map[joint.name] = i }
        return map
    }()
}

/// One `.anim` joint constraint — the trunk's
/// `KeyframeAnim.AnimConstraint` (decoded by `AnimDecoder`, carried
/// on `KeyframeAnim`), as a standalone value type: no decoder
/// exists on iOS yet, and the solver + its tests need the record
/// now. Field order and meanings match the trunk exactly;
/// `targetDir` is parsed but unused by the viewer's
/// `applyConstraint` in this source version, so it is unused here
/// too. The decoder owns this type when it lands (O-SL-2).
struct AnimConstraint: Equatable {
    var chainLength: Int
    var constraintType: Int
    var sourceVolume: String
    var sourceOffset: CameraVec3
    var targetVolume: String
    var targetOffset: CameraVec3
    var targetDir: CameraVec3
    var easeInStart: Float
    var easeInStop: Float
    var easeOutStart: Float
    var easeOutStop: Float
}

/// Blended per-joint local overrides for one avatar — the trunk's
/// `BlendedPose` (`AnimationPlayer.evaluate` output), as the
/// SessionBridge seam the player and rig land on.
///
/// The three trunk touchpoints, and what lands on this type:
/// - Player collection: `AnimationPlayer.evaluate` collects the
///   live animations' constraints into `constraints` (each with
///   its animation-sample time) — the player's `constraints`
///   flatMap over its live samples. When the iOS player lands,
///   its `evaluate` returns this type with `constraints` filled.
/// - Rig solve: `AvatarRig.computePose` solves `constraints`
///   AFTER the first FK pass and re-runs FK with the solved
///   rotations/positions — the rig's `computePose` takes this
///   type as its `blendedPose` and calls
///   `AnimConstraints.apply` between its two FK passes.
/// - Renderer non-null: `AvatarRenderer` treats a
///   constraints-only pose as non-null — `isNull` is false when
///   rotations, positions, OR constraints is non-empty (the
///   trunk's `pose.rotations.isEmpty() && pose.positions.isEmpty()
///   && pose.constraints.isEmpty()` check, inverted). A pose with
///   no joint tracks but live constraints still contributes: its
///   constraints solve in `computePose`.
struct AnimBlendedPose: Equatable {
    /// Per-joint local rotation overrides.
    var rotations: [String: CameraQuat] = [:]
    /// Per-joint local position offset overrides in meters.
    var positions: [String: CameraVec3] = [:]
    /// True when at least one real `.anim` track contributed.
    var hasActiveKeyframeTracks: Bool = false
    /// Live `.anim` joint constraints with the animation-sample
    /// time each applies at, for `AnimConstraints` to solve after
    /// forward kinematics. Empty when no live animation carries one.
    var constraints: [AnimConstraints.ConstraintApplication] = []

    /// The trunk's renderer rule: a pose is null only when it has
    /// no rotations, no positions, AND no constraints — a
    /// constraints-only animation still counts.
    var isNull: Bool {
        rotations.isEmpty && positions.isEmpty && constraints.isEmpty
    }
}

/// `.anim` joint-constraint application — the trunk's
/// `AnimConstraints` object, ported verbatim onto CameraQuat /
/// CameraVec3. Stateless first cut: a pure function of one frame.
enum AnimConstraints {
    /// Constraint type 0: pull the source volume straight at the target point.
    static let constraintTypePoint = 0

    /// Constraint type 1: pull the source volume at the target point projected onto a plane.
    static let constraintTypePlane = 1

    /// Target volume name the viewer reserves for a ground constraint.
    static let groundTargetVolume = "GROUND"

    /// Chain lengths above this are not applied (wiki: 4 crashes the viewer, > 4 will not play).
    static let maxAppliedChainLength = 3

    private static let jointLengthK: Float = 0.7
    private static let maxIterations = 20
    private static let minIterationCount = 1
    private static let minAccelerationSquared: Float = 0.0005 * 0.0005
    private static let unreachableSlop: Float = 0.95

    /// One live constraint with its animation-sample time, owning
    /// priority, sequence ID, and track ease weight (mirror cycle
    /// 672, Android PR #1105). Defaults keep pre-arbitration
    /// callers source-compatible: priority 0, sequence 0, full
    /// track weight.
    struct ConstraintApplication: Equatable {
        var constraint: AnimConstraint
        var sampleTimeSec: Float
        var priority: Int = 0
        var sequenceId: Int = 0
        var trackWeight: Float = 1
    }

    /// Adjusted local rotations (full map: every input entry, chain
    /// joints replaced) plus extra local position offsets (only
    /// joints a `chainLength == 0` positional constraint moved).
    struct SolvedConstraints: Equatable {
        var rotations: [String: CameraQuat]
        var positions: [String: CameraVec3]
    }

    /// The constraint's own ease-window weight at `timeSec`,
    /// mirroring the viewer's early returns and weight formula
    /// exactly (see the file header): 0 before `easeInStart`, 0
    /// after `easeOutStop` — including the quirk that
    /// `easeOutStop == 0` deactivates the constraint for any
    /// `time > 0` while the weight formula itself treats 0 as
    /// "no ease-out".
    static func constraintWeight(_ c: AnimConstraint, _ timeSec: Float) -> Float {
        if timeSec < c.easeInStart { return 0 }
        if timeSec > c.easeOutStop { return 0 }
        if c.easeOutStop == 0 { return 1 }
        let easeIn = clampRescale(timeSec, c.easeInStart, c.easeInStop, 0, 1)
        let easeOut = clampRescale(timeSec, c.easeOutStart, c.easeOutStop, 1, 0)
        return min(max(min(easeIn, easeOut), 0), 1)
    }

    /// `clamp_rescale` with a guard for degenerate (zero-span) windows.
    static func clampRescale(_ value: Float, _ inMin: Float, _ inMax: Float, _ outMin: Float, _ outMax: Float) -> Float {
        if inMax - inMin <= 1e-9 { return value >= inMin ? outMax : outMin }
        let t = min(max((value - inMin) / (inMax - inMin), 0), 1)
        return outMin + t * (outMax - outMin)
    }

    /// Shortest-arc rotation taking `from` onto `to` (both need not be unit).
    static func shortestArc(_ from: CameraVec3, _ to: CameraVec3) -> CameraQuat {
        if from.length() < 1e-9 || to.length() < 1e-9 { return .identity }
        let f = from.normalized()
        let t = to.normalized()
        let dot = min(max(f.dot(t), -1), 1)
        if dot > 1 - 1e-6 { return .identity }
        if dot < -1 + 1e-6 {
            // 180 degrees: any axis perpendicular to `from` will do.
            let axis = abs(f.x) < 0.9 ? CameraVec3(x: 1, y: 0, z: 0).cross(f) : CameraVec3(x: 0, y: 1, z: 0).cross(f)
            let a = axis.normalized()
            return CameraQuat(x: a.x, y: a.y, z: a.z, w: 0)
        }
        let cross = f.cross(t)
        let q = CameraQuat(x: cross.x, y: cross.y, z: cross.z, w: 1 + dot)
        return normalizeQuat(q)
    }

    private static func normalizeQuat(_ q: CameraQuat) -> CameraQuat {
        let len = sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
        if len > 1e-6 {
            return CameraQuat(x: q.x / len, y: q.y / len, z: q.z / len, w: q.w / len)
        }
        return .identity
    }

    /// World position of a volume: its joint's world position plus `offset` rotated by the joint's world rotation.
    private static func volumePos(_ jointIdx: Int, _ worldPositions: [CameraVec3], _ worldRotations: [CameraQuat], _ offset: CameraVec3) -> CameraVec3 {
        worldPositions[jointIdx] + worldRotations[jointIdx].rotate(offset)
    }

    /// Leftover blend weight in `0...1` available on a joint for a
    /// constraint at `(priority, sequenceId)`, after subtracting
    /// claims from strictly higher-priority keyframes or strictly
    /// higher `(priority, sequenceId)` constraints already applied
    /// this frame (Android PR #1105). When keyframe and constraint
    /// claims share a priority, only the larger counts.
    static func availableJointWeight(
        jointIdx: Int,
        priority: Int,
        sequenceId: Int,
        kfPriorities: [Int],
        kfWeights: [Float],
        cPriorities: [Int],
        cSequenceIds: [Int],
        cWeights: [Float]
    ) -> Float {
        let kfWeight = kfWeights[jointIdx]
        let kfPriority = kfPriorities[jointIdx]
        let kfClaimed: Float = kfWeight > 0 && kfPriority > priority ? kfWeight : 0
        let cWeight = cWeights[jointIdx]
        let cPriority = cPriorities[jointIdx]
        let cSequenceId = cSequenceIds[jointIdx]
        let cClaimed: Float = cWeight > 0
            && (cPriority > priority || (cPriority == priority && cSequenceId > sequenceId))
            ? cWeight : 0
        let claimed: Float
        if kfClaimed > 0 && cClaimed > 0 && kfPriority == cPriority {
            claimed = max(kfClaimed, cClaimed)
        } else {
            claimed = min(max(kfClaimed + cClaimed, 0), 1)
        }
        return min(max(1 - claimed, 0), 1)
    }

    /// Record that a constraint at `(priority, sequenceId)` applied
    /// with `weight` on a joint (Android PR #1105): a strictly
    /// higher priority replaces the claim, the same
    /// `(priority, sequenceId)` keeps the larger weight, anything
    /// else accumulates clamped to 1.
    static func recordConstraintClaim(
        jointIdx: Int,
        priority: Int,
        sequenceId: Int,
        weight: Float,
        cPriorities: inout [Int],
        cSequenceIds: inout [Int],
        cWeights: inout [Float]
    ) {
        let clamped = min(max(weight, 0), 1)
        if clamped <= 0 { return }
        let curWeight = cWeights[jointIdx]
        let curPriority = cPriorities[jointIdx]
        let curSequenceId = cSequenceIds[jointIdx]
        if curWeight <= 0 || priority > curPriority {
            cPriorities[jointIdx] = priority
            cSequenceIds[jointIdx] = sequenceId
            cWeights[jointIdx] = clamped
        } else if priority == curPriority && sequenceId == curSequenceId {
            if clamped > curWeight { cWeights[jointIdx] = clamped }
        } else {
            cWeights[jointIdx] = min(max(curWeight + clamped, 0), 1)
        }
    }

    /// Apply `applications` to the posed skeleton.
    ///
    /// `joints` is the rig (parent-before-child order); `localOffsets`
    /// the per-joint local offsets in parent space (rest + shape
    /// morph + `.anim` position tracks, scaled — the same values
    /// the FK pass used); `localRotations` the local rotations the
    /// FK pass used; `worldPositions` / `worldRotations` the FK
    /// result for those inputs. `forwardKinematics` re-runs the FK
    /// for new rotations / extra position offsets and returns the
    /// new world positions and rotations; it is called after each
    /// joint fixup so the next fixup sees live values, exactly as
    /// the viewer's live joints do.
    ///
    /// Constraints are sorted stably in descending
    /// `(priority, sequenceId)` order before solving and
    /// arbitrated against `jointPriorities` / `jointWeights`
    /// (keyframe claims by joint name) and previously applied
    /// higher-priority constraints (Android PR #1105); each
    /// application's ease weight is scaled by its clamped
    /// `trackWeight` (non-finite counts as 0). Unknown volumes,
    /// unknown types, GROUND targets, out-of-range chain lengths,
    /// and zero-weight or suppressed constraints are skipped
    /// without touching the pose.
    static func apply(
        joints: [AnimJointDef],
        localOffsets: [CameraVec3],
        localRotations: [String: CameraQuat],
        worldPositions: [CameraVec3],
        worldRotations: [CameraQuat],
        applications: [ConstraintApplication],
        jointPriorities: [String: Int] = [:],
        jointWeights: [String: Float] = [:],
        forwardKinematics: ([String: CameraQuat], [String: CameraVec3]) -> ([CameraVec3], [CameraQuat])
    ) -> SolvedConstraints {
        var jointIndex: [String: Int] = [:]
        for (i, joint) in joints.enumerated() { jointIndex[joint.name] = i }
        var rotations = localRotations
        var extraPositions: [String: CameraVec3] = [:]
        var worldPos = worldPositions
        var worldRot = worldRotations

        var kfPriorities = [Int](repeating: Int.min, count: joints.count)
        var kfWeights = [Float](repeating: 0, count: joints.count)
        for (name, priority) in jointPriorities {
            guard let idx = jointIndex[name] else { continue }
            let weight = jointWeights[name] ?? 0
            kfPriorities[idx] = priority
            kfWeights[idx] = weight.isFinite ? min(max(weight, 0), 1) : 0
        }
        var cPriorities = [Int](repeating: Int.min, count: joints.count)
        var cSequenceIds = [Int](repeating: Int.min, count: joints.count)
        var cWeights = [Float](repeating: 0, count: joints.count)

        // Swift's sort is stable, so equal (priority, sequenceId)
        // applications keep list order, as on Android.
        let orderedApps = applications.count <= 1 ? applications : applications.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.sequenceId > $1.sequenceId
        }

        for app in orderedApps {
            let c = app.constraint
            let trackWeight: Float = app.trackWeight.isFinite
                ? min(max(app.trackWeight, 0), 1) : 0
            let easeWeight = constraintWeight(c, app.sampleTimeSec) * trackWeight
            if easeWeight <= 1e-4 { continue }
            if c.constraintType != constraintTypePoint && c.constraintType != constraintTypePlane { continue }
            if c.targetVolume == groundTargetVolume { continue } // No ground in avatar-root space.
            guard let srcIdx = jointIndex[c.sourceVolume] else { continue }
            guard let tgtIdx = jointIndex[c.targetVolume] else { continue }
            let chainLength = c.chainLength
            if chainLength < 0 || chainLength > maxAppliedChainLength { continue }

            // Keyframed source point and target point (both in avatar-root space).
            let keyframeSourcePos = volumePos(srcIdx, worldPos, worldRot, c.sourceOffset)
            var targetPos = volumePos(tgtIdx, worldPos, worldRot, c.targetOffset)
            if c.constraintType == constraintTypePlane {
                var norm = targetPos - worldPos[tgtIdx]
                if norm.length() < 1e-9 {
                    norm = worldRot[srcIdx].rotate(c.sourceOffset * -1)
                }
                norm = norm.normalized()
                targetPos = keyframeSourcePos + norm * ((targetPos - keyframeSourcePos).dot(norm))
            }
            let sourceToTarget = targetPos - keyframeSourcePos

            if chainLength == 0 {
                let availableWeight = availableJointWeight(
                    jointIdx: srcIdx, priority: app.priority, sequenceId: app.sequenceId,
                    kfPriorities: kfPriorities, kfWeights: kfWeights,
                    cPriorities: cPriorities, cSequenceIds: cSequenceIds, cWeights: cWeights
                )
                let weight = min(easeWeight, availableWeight)
                if weight <= 1e-4 { continue }
                // Simple positional constraint: move the source joint's local
                // position offset by source_to_target * weight, expressed in
                // the source joint's parent space.
                let parentIdx = joints[srcIdx].parent.flatMap { jointIndex[$0] }
                let parentRot = parentIdx.map { worldRot[$0] } ?? .identity
                let delta = parentRot.inverse().rotate(sourceToTarget * weight)
                let name = joints[srcIdx].name
                extraPositions[name] = (extraPositions[name] ?? .zero) + delta
                recordConstraintClaim(
                    jointIdx: srcIdx, priority: app.priority, sequenceId: app.sequenceId,
                    weight: weight,
                    cPriorities: &cPriorities, cSequenceIds: &cSequenceIds, cWeights: &cWeights
                )
                let (np, nr) = forwardKinematics(rotations, extraPositions)
                worldPos = np
                worldRot = nr
                continue
            }

            // Chain indices: index 0 is the source joint's parent, index
            // `chainLength` is the root (chainLength-th ancestor).
            var chain: [Int] = []
            chain.reserveCapacity(chainLength + 1)
            var cur = srcIdx
            var chainOk = true
            for _ in 0 ... chainLength {
                guard let parent = joints[cur].parent.flatMap({ jointIndex[$0] }) else {
                    chainOk = false
                    break
                }
                chain.append(parent)
                cur = parent
            }
            if !chainOk { continue }
            // Minimum available leftover weight across the chain
            // joints caps the whole solve (Android PR #1105).
            var minAvailableWeight: Float = 1
            for idx in chain {
                let avail = availableJointWeight(
                    jointIdx: idx, priority: app.priority, sequenceId: app.sequenceId,
                    kfPriorities: kfPriorities, kfWeights: kfWeights,
                    cPriorities: cPriorities, cSequenceIds: cSequenceIds, cWeights: cWeights
                )
                if avail < minAvailableWeight { minAvailableWeight = avail }
            }
            if minAvailableWeight <= 1e-4 { continue }
            let rootIdx = chain[chainLength]
            let rootPos = worldPos[rootIdx]

            // Segment lengths from the current (keyframed) world positions.
            var jointLengths = [Float](repeating: 0, count: chainLength)
            jointLengths[0] = (worldPos[chain[1]] - keyframeSourcePos).length()
            for j in 1 ..< chainLength {
                jointLengths[j] = (worldPos[chain[j]] - worldPos[chain[j + 1]]).length()
            }
            let totalLength = jointLengths.reduce(0, +) + (keyframeSourcePos - worldPos[chain[0]]).length()
            if totalLength <= 1e-9 { continue }
            var fractions = [Float](repeating: 0, count: chainLength)
            for j in 1 ..< chainLength {
                fractions[j] = jointLengths[j] / totalLength
            }

            // Reachability: the viewer smooths this over frames (mWeight);
            // the stateless cut applies it immediately.
            let toTarget = rootPos - targetPos
            let toTargetSq = toTarget.dot(toTarget)
            let reachable = toTargetSq * unreachableSlop <= totalLength * totalLength
            let weight = min(reachable ? easeWeight : 0, minAvailableWeight)
            if weight <= 1e-4 { continue }

            // Shear the chain toward the goal, then relax segment lengths.
            var positions = [CameraVec3](repeating: .zero, count: chainLength + 1)
            positions[0] = keyframeSourcePos + sourceToTarget * weight
            positions[chainLength] = rootPos
            for j in 1 ..< chainLength {
                positions[j] = worldPos[chain[j]] + sourceToTarget * fractions[j]
            }
            var velocities = [CameraVec3](repeating: .zero, count: max(0, chainLength - 1))
            for iteration in 0 ..< maxIterations {
                var finished = 0
                for j in 1 ..< chainLength {
                    let toChild = positions[j - 1] - positions[j]
                    let toParent = positions[j + 1] - positions[j]
                    let accel = toChild * ((toChild.length() - jointLengths[j - 1]) * jointLengthK) +
                        toParent * ((toParent.length() - jointLengths[j]) * jointLengthK)
                    if accel.dot(accel) < minAccelerationSquared { finished += 1 }
                    velocities[j - 1] *= 0.7
                    positions[j] = positions[j] + velocities[j - 1] + accel * 0.5
                    velocities[j - 1] += accel
                }
                if iteration >= minIterationCount && finished == chainLength - 1 { break }
            }

            // Shortest-arc fixups, root down. The end joint keeps its
            // pre-solve world orientation.
            let endIdx = chain[0]
            let endWorldRotBefore = worldRot[endIdx]
            for j in (1 ... chainLength).reversed() {
                let curIdx = chain[j]
                let childIdx = chain[j - 1]
                let curRot = worldRot[curIdx]
                let targetAt = positions[j - 1] - positions[j]
                let currentAt: CameraVec3
                if j == 1 {
                    currentAt = volumePos(srcIdx, worldPos, worldRot, c.sourceOffset) - worldPos[curIdx]
                } else {
                    let childOff = localOffsets[childIdx] + (extraPositions[joints[childIdx].name] ?? .zero)
                    currentAt = curRot.rotate(childOff)
                }
                let fixup = shortestArc(currentAt, targetAt)
                let targetWorldRot = curRot * fixup
                let parentIdx = joints[curIdx].parent.flatMap { jointIndex[$0] }
                let parentRot = parentIdx.map { worldRot[$0] } ?? .identity
                var targetLocal = targetWorldRot * parentRot.inverse()
                if weight < 1 - 1e-6 {
                    let curLocal = rotations[joints[curIdx].name] ?? .identity
                    targetLocal = AnimSlerp.nlerp(curLocal, targetLocal, weight)
                }
                rotations[joints[curIdx].name] = normalizeQuat(targetLocal)
                let (np, nr) = forwardKinematics(rotations, extraPositions)
                worldPos = np
                worldRot = nr
            }
            let endParentIdx = joints[endIdx].parent.flatMap { jointIndex[$0] }
            let endParentRot = endParentIdx.map { worldRot[$0] } ?? .identity
            let endLocal = endWorldRotBefore * endParentRot.inverse()
            if weight < 1 - 1e-6 {
                let curLocal = rotations[joints[endIdx].name] ?? .identity
                rotations[joints[endIdx].name] = AnimSlerp.nlerp(curLocal, normalizeQuat(endLocal), weight)
            } else {
                rotations[joints[endIdx].name] = normalizeQuat(endLocal)
            }
            for idx in chain {
                recordConstraintClaim(
                    jointIdx: idx, priority: app.priority, sequenceId: app.sequenceId,
                    weight: weight,
                    cPriorities: &cPriorities, cSequenceIds: &cSequenceIds, cWeights: &cWeights
                )
            }
            let (np, nr) = forwardKinematics(rotations, extraPositions)
            worldPos = np
            worldRot = nr
        }

        return SolvedConstraints(rotations: rotations, positions: extraPositions)
    }
}

// Session 1903: shared Filament MorphTargetBuffer cache
// (Android 1d096f19 SharedMorphTargetBufferCache.kt,
// verified live at 0210745b). One cached GPU morph
// target buffer for classic avatar morphs, with
// deferred retirement: an evicted buffer is never
// destroyed while a live renderable still references
// it (identity-compared, Android IdentityHashMap set).
// iOS audit at 776e730a: no SharedMorphTargetBuffer
// Cache / gpuMorph / pendingRetirement seam (search
// 0); Filament MorphTargetBuffer exists only as the
// vendored framework header. The Metal renderable
// wiring that allocates/destroys the real buffer is
// owed; this is the lifecycle contract it lands on.
// UNVERIFIED-ON-APPLE.

/// Lifecycle of a single cached GPU morph target
/// buffer with deferred retirement (Android
/// `SharedMorphTargetBufferCache`, verbatim semantics).
final class SharedMorphTargetBufferCache<Buffer: AnyObject> {
    private var cached: Buffer?
    private var pendingRetirement: [Buffer] = []

    var current: Buffer? { cached }

    var pendingRetirementCount: Int {
        pendingRetirement.count
    }

    /// Return the cached buffer or allocate and cache
    /// one via `create` (called at most once while a
    /// buffer is cached).
    func getOrCreate(_ create: () -> Buffer) -> Buffer {
        if let existing = cached { return existing }
        let created = create()
        cached = created
        return created
    }

    /// Evict the cached buffer into the deferred
    /// retirement queue; false when nothing is cached.
    /// Identity-deduped: the same buffer never queues
    /// twice.
    @discardableResult
    func evict() -> Bool {
        guard let existing = cached else { return false }
        cached = nil
        if !pendingRetirement.contains(
            where: { $0 === existing }
        ) {
            pendingRetirement.append(existing)
        }
        return true
    }

    /// Destroy retired buffers not present (by
    /// identity) in `activeBuffers`, newest first;
    /// returns how many were destroyed. A buffer a
    /// live renderable still references is kept.
    @discardableResult
    func sweepPending(
        activeBuffers: [Buffer],
        destroy: (Buffer) -> Void
    ) -> Int {
        if pendingRetirement.isEmpty { return 0 }
        var destroyedCount = 0
        var index = pendingRetirement.count - 1
        while index >= 0 {
            let buffer = pendingRetirement[index]
            if !activeBuffers.contains(
                where: { $0 === buffer }
            ) {
                pendingRetirement.remove(at: index)
                destroy(buffer)
                destroyedCount += 1
            }
            index -= 1
        }
        return destroyedCount
    }

    /// Teardown: destroy the cached buffer and every
    /// pending retired buffer (identity-deduped, so a
    /// buffer both cached and pending dies once), after
    /// all referencing renderables are gone.
    func destroyAll(destroy: (Buffer) -> Void) {
        let currentBuffer = cached
        cached = nil
        if let currentBuffer {
            destroy(currentBuffer)
        }
        if !pendingRetirement.isEmpty {
            let snapshot = pendingRetirement
            pendingRetirement.removeAll()
            for buffer in snapshot
            where buffer !== currentBuffer {
                destroy(buffer)
            }
        }
    }
}
