// Linkpoint for iOS — pose / rigged-skinning unify
// (mirror cycle 454, STAGED).
//
// Swift translation of Android PR #112 merge
// ea17f1bc7adc0f76b8274e2ca9ba13510a8869eb (5 files +412/-630:
// AvatarRenderer +89/-506, WorldRenderer +118/-109,
// GlesWorldRenderer +29/-13, SharedAvatarPoseCoordinator
// +19/-2, FilamentSharedCoreTest +157), read exactly via PAT
// gh_file.py at the merge and its first parent 67ab41c5.
// Landing BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. No Xcode — Apple proof pending,
// UNVERIFIED-ON-APPLE, honestly unwired.
//
// What PR112 actually did: the Filament AvatarRenderer carried
// a DUPLICATE pose state machine (AvatarState/AnimeshState,
// processAvatar/processAnimesh, selfPoserOverrides) beside
// shared/SharedAvatarPoseCoordinator, which GLES already used.
// PR112 deletes the duplicate (-506) and delegates every pose
// query to the one coordinator; moves selfPoserOverrides INTO
// the coordinator (dirty-marking all avatar states on change,
// same-map no-op, applied self-only in both frame-0 creation
// and steady-state computePose); makes GLES forward
// avatarPoseState changes into coordinator.selfPoserOverrides
// (previously Filament-only, so the Poser did nothing on GLES);
// filters Animesh pose tracking to SculptKind.MESH only;
// unifies rigged build (buildRiggedOrStaticMeshDrawn /
// buildRiggedFaces) and per-frame reskin
// (reskinRiggedIfNeeded / reskinRiggedIfWithinDistance) across
// rigged attachments and Animesh, with the JellyDoll guard on
// the avatar path in BOTH backends.
//
// Credited, not re-mirrored: cycle-429 GpuSkinningPolicy
// (variant selection, 1...255 gate, compaction, cache keys —
// PR112 does not change eligibility); iOS RenderBackendSelector
// AvatarPoseCoordinator (already ONE coordinator shared by
// full/reduced Metal — the duplication PR112 removes on
// Android never existed here) and Poser.swift PoserQuat /
// PoserJointEdit.rotationDelta. Gaps staged here: no
// selfPoserOverrides on the iOS coordinator, no Animesh state
// or mesh-only filter, no unified rigged build/reskin
// decision. GLES itself is Android-only; intent translated:
// on iOS both Metal tiers consume this one policy, exactly as
// Filament+GLES now consume the one coordinator. Touch /
// single-window / safe-area parameters bind at the Poser view
// layer, not this policy.

import Foundation

/// Quaternion rotation delta used by `PoseRiggedUnifyPolicy.SelfPoserOverrides`
/// (matches the `PoserQuat(x:y:z:w:)` shape from the staged Poser surface).
struct PoserQuat: Equatable, Hashable, Sendable {
    var x: Float
    var y: Float
    var z: Float
    var w: Float

    static let identity = PoserQuat(x: 0, y: 0, z: 0, w: 1)

    /// Converts XYZ Euler angles in degrees (pitch, yaw, roll) into a normalized quaternion.
    static func fromEulerDegrees(pitch: Float, yaw: Float, roll: Float) -> PoserQuat {
        let degToRad = Float.pi / 180.0
        let halfPitch = pitch * degToRad * 0.5
        let halfYaw = yaw * degToRad * 0.5
        let halfRoll = roll * degToRad * 0.5

        let cx = cos(halfPitch)
        let sx = sin(halfPitch)
        let cy = cos(halfYaw)
        let sy = sin(halfYaw)
        let cz = cos(halfRoll)
        let sz = sin(halfRoll)

        let rawX = sx * cy * cz - cx * sy * sz
        let rawY = cx * sy * cz + sx * cy * sz
        let rawZ = cx * cy * sz - sx * sy * cz
        let rawW = cx * cy * cz + sx * sy * sz
        let length = sqrt(rawX * rawX + rawY * rawY + rawZ * rawZ + rawW * rawW)
        guard length > 1e-6 else { return .identity }
        return PoserQuat(x: rawX / length, y: rawY / length, z: rawZ / length, w: rawW / length)
    }
}

/// Local-space joint position offset in meters (`+X` forward, `+Y` left, `+Z` up)
/// for Bento facial and body poser tracks.
struct PoserPositionOffset: Equatable, Hashable, Sendable, Codable {
    private static let zeroThresholdMeters: Float = 1e-4
    static let maxOffsetMeters: Float = 0.05
    static let maxFaceOffsetMeters: Float = 0.012
    static let zero = PoserPositionOffset()

    var x: Float = 0
    var y: Float = 0
    var z: Float = 0

    var isZero: Bool {
        abs(x) < Self.zeroThresholdMeters
            && abs(y) < Self.zeroThresholdMeters
            && abs(z) < Self.zeroThresholdMeters
    }

    func clamped(maxMeters: Float = PoserPositionOffset.maxOffsetMeters) -> PoserPositionOffset {
        let limit = max(maxMeters, 0)
        func clampAxis(_ value: Float) -> Float {
            guard value.isFinite else { return 0 }
            return min(max(value, -limit), limit)
        }
        return PoserPositionOffset(
            x: clampAxis(x),
            y: clampAxis(y),
            z: clampAxis(z)
        )
    }
}

/// Per-bone Euler rotation offsets in degrees for the live Avatar Poser.
struct PoserEulerDegrees: Equatable, Hashable, Sendable {
    var pitch: Float = 0
    var yaw: Float = 0
    var roll: Float = 0

    static let zero = PoserEulerDegrees()

    var isZero: Bool {
        abs(pitch) < 0.001 && abs(yaw) < 0.001 && abs(roll) < 0.001
    }

    func clamped() -> PoserEulerDegrees {
        func clampAngle(_ v: Float) -> Float {
            guard v.isFinite else { return 0 }
            return min(max(v, -180), 180)
        }
        return PoserEulerDegrees(
            pitch: clampAngle(pitch),
            yaw: clampAngle(yaw),
            roll: clampAngle(roll)
        )
    }

    var quaternion: PoserQuat {
        PoserQuat.fromEulerDegrees(pitch: pitch, yaw: yaw, roll: roll)
    }
}

/// Canonical Second Life skeleton joint metadata for `DockedPoserPanelHost`.
struct PoserBoneDescriptor: Equatable, Identifiable, Sendable {
    let id: String
    let label: String

    static let catalog: [PoserBoneDescriptor] = [
        PoserBoneDescriptor(id: "mPelvis", label: "Pelvis"),
        PoserBoneDescriptor(id: "mTorso", label: "Torso"),
        PoserBoneDescriptor(id: "mChest", label: "Chest"),
        PoserBoneDescriptor(id: "mNeck", label: "Neck"),
        PoserBoneDescriptor(id: "mHead", label: "Head"),
        PoserBoneDescriptor(id: "mShoulderLeft", label: "Left Shoulder"),
        PoserBoneDescriptor(id: "mElbowLeft", label: "Left Elbow"),
        PoserBoneDescriptor(id: "mWristLeft", label: "Left Wrist"),
        PoserBoneDescriptor(id: "mShoulderRight", label: "Right Shoulder"),
        PoserBoneDescriptor(id: "mElbowRight", label: "Right Elbow"),
        PoserBoneDescriptor(id: "mWristRight", label: "Right Wrist"),
        PoserBoneDescriptor(id: "mHipLeft", label: "Left Hip"),
        PoserBoneDescriptor(id: "mKneeLeft", label: "Left Knee"),
        PoserBoneDescriptor(id: "mAnkleLeft", label: "Left Ankle"),
        PoserBoneDescriptor(id: "mHipRight", label: "Right Hip"),
        PoserBoneDescriptor(id: "mKneeRight", label: "Right Knee"),
        PoserBoneDescriptor(id: "mAnkleRight", label: "Right Ankle"),
    ]
}

/// Built-in avatar poser presets for quick photography posing.
struct PoserPreset: Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let rotations: [String: PoserEulerDegrees]

    static let builtIn: [PoserPreset] = [
        PoserPreset(
            id: "neutral",
            label: "Neutral",
            rotations: [:]
        ),
        PoserPreset(
            id: "casual",
            label: "Casual",
            rotations: [
                "mHead": PoserEulerDegrees(pitch: 4, yaw: -12, roll: 5),
                "mTorso": PoserEulerDegrees(pitch: 0, yaw: 8, roll: -3),
                "mShoulderLeft": PoserEulerDegrees(pitch: 10, yaw: 0, roll: -12),
                "mShoulderRight": PoserEulerDegrees(pitch: -5, yaw: 0, roll: 14),
            ]
        ),
        PoserPreset(
            id: "wave",
            label: "Wave",
            rotations: [
                "mHead": PoserEulerDegrees(pitch: -5, yaw: 8, roll: 6),
                "mShoulderRight": PoserEulerDegrees(pitch: -35, yaw: 15, roll: 75),
                "mElbowRight": PoserEulerDegrees(pitch: -40, yaw: 0, roll: 25),
            ]
        ),
        PoserPreset(
            id: "hands_on_hips",
            label: "Hands on Hips",
            rotations: [
                "mShoulderLeft": PoserEulerDegrees(pitch: 12, yaw: -15, roll: -38),
                "mElbowLeft": PoserEulerDegrees(pitch: 0, yaw: 55, roll: 45),
                "mShoulderRight": PoserEulerDegrees(pitch: 12, yaw: 15, roll: 38),
                "mElbowRight": PoserEulerDegrees(pitch: 0, yaw: -55, roll: -45),
            ]
        ),
    ]
}

/// Live local-avatar poser editing state forwarded to `AvatarPoseCoordinator`.
struct AvatarPoserState: Equatable, Sendable {
    var enabled: Bool = false
    var selectedJoint: String = "mHead"
    var jointRotations: [String: PoserEulerDegrees] = [:]

    var activeJointCount: Int {
        jointRotations.values.filter { !$0.isZero }.count
    }

    func rotation(for joint: String) -> PoserEulerDegrees {
        jointRotations[joint] ?? .zero
    }

    mutating func setRotation(_ euler: PoserEulerDegrees, for joint: String) {
        let clamped = euler.clamped()
        if clamped.isZero {
            jointRotations.removeValue(forKey: joint)
        } else {
            jointRotations[joint] = clamped
            enabled = true
        }
    }

    mutating func resetJoint(_ joint: String) {
        jointRotations.removeValue(forKey: joint)
    }

    mutating func resetAll() {
        jointRotations.removeAll()
    }

    mutating func applyPreset(_ preset: PoserPreset) {
        jointRotations = preset.rotations.filter { !$0.value.isZero }
        enabled = !jointRotations.isEmpty
    }

    /// Converts active per-bone Euler angles into the quaternion override map
    /// consumed by `AvatarPoseCoordinator.selfPoserOverrides`. Returns an empty
    /// map whenever `enabled == false` (`AvatarPoser.toQuaternionMap` contract).
    func toQuaternionMap() -> [String: PoserQuat] {
        guard enabled else { return [:] }
        var result: [String: PoserQuat] = [:]
        for (joint, euler) in jointRotations where !euler.isZero {
            result[joint] = euler.quaternion
        }
        return result
    }
}

enum PoseRiggedUnifyPolicy {
    /// Android WorldRenderer.AVATAR_SKIN_DISTANCE.
    static let avatarSkinDistance: Float = 48

    // MARK: - Self poser overrides (coordinator-owned)

    /// Live local-avatar bone rotation overrides. Setting a
    /// DIFFERENT map dirties every tracked avatar state;
    /// re-assigning the same map is a no-op (Android setter
    /// `if (field != value)`). Returns the dirtied local ids
    /// (empty on no-op) so the shell coordinator can set
    /// `overridesDirty` without owning this store.
    struct SelfPoserOverrides: Equatable {
        private(set) var map: [String: PoserQuat] = [:]
        private(set) var positionMap: [String: PoserPositionOffset] = [:]
        init() {}

        var isEmpty: Bool {
            map.isEmpty && positionMap.isEmpty
        }

        @discardableResult
        mutating func set(_ value: [String: PoserQuat],
                          trackedAvatarIds: [Int64]) -> [Int64] {
            guard map != value else { return [] }
            map = value
            return trackedAvatarIds
        }

        @discardableResult
        mutating func setPositions(_ value: [String: PoserPositionOffset],
                                   trackedAvatarIds: [Int64]) -> [Int64] {
            guard positionMap != value else { return [] }
            positionMap = value
            return trackedAvatarIds
        }

        @discardableResult
        mutating func set(rotations: [String: PoserQuat],
                          positions: [String: PoserPositionOffset],
                          trackedAvatarIds: [Int64]) -> [Int64] {
            guard map != rotations || positionMap != positions else { return [] }
            map = rotations
            positionMap = positions
            return trackedAvatarIds
        }

        /// Overrides apply to the SELF avatar only; remote
        /// avatars and Animesh always get the empty map
        /// (Android `if (isSelf) selfPoserOverrides else
        /// emptyMap()`, both creation and update paths — so
        /// frame-0 creation with poser active poses self
        /// immediately).
        func overrides(isSelf: Bool) -> [String: PoserQuat] {
            isSelf ? map : [:]
        }

        /// Position offsets apply to the SELF avatar only; remote
        /// avatars and Animesh always receive an empty map.
        func positionOverrides(isSelf: Bool) -> [String: PoserPositionOffset] {
            isSelf ? positionMap : [:]
        }
    }

    /// Backend pose-state forwarding (GLES setter, translated):
    /// forward only on change. `enabled == false` yields the
    /// empty map (AvatarPoser.toQuaternionMap contract).
    static func shouldForwardPoserState<PoserState: Equatable>(
        old: PoserState, new: PoserState
    ) -> Bool { old != new }

    // MARK: - Animesh tracking filter

    enum SculptKind: Equatable { case mesh, other, none }

    /// Only mesh-sculpt Animesh are pose-tracked; non-mesh
    /// Animesh neither creates state nor enters the seen set
    /// (so a stale state for it is pruned as unseen).
    static func tracksAnimesh(sculpt: SculptKind) -> Bool {
        sculpt == .mesh
    }

    // MARK: - Unified rigged build decision

    struct RiggedBuild: Equatable {
        var isAnimesh: Bool
        var poseOwnerId: Int64
        var fallbackScaleZ: Float
        var isRiggedAttachment: Bool
        var isBodyAttachment: Bool
        var isSelfAttachment: Bool
        var attachmentPointName: String?
        var ownerAvatarLocalId: Int64?
        var boneCount: Int
        var prioritize: Bool
    }

    /// One setup for rigged attachment (ownerAvatar != nil) and
    /// Animesh (ownerAvatar == nil), Android
    /// buildRiggedOrStaticMeshDrawn: Animesh suppresses
    /// self-attachment / attachment-point, boneCount is the
    /// joint count only when GPU-skinned (else 0), streaming
    /// priority when progressive and (owner is self or within
    /// avatarSkinDistance — strict <).
    static func riggedBuild(
        objectLocalId: Int64, objectScaleZ: Float,
        ownerAvatarLocalId: Int64?, ownerScaleZ: Float?,
        selfLocalId: Int64?, isSelfAttachment: Bool,
        attachmentPointName: String?,
        useGpu: Bool, jointCount: Int,
        progressiveStreaming: Bool, distance: Float
    ) -> RiggedBuild {
        let isAnimesh = ownerAvatarLocalId == nil
        return RiggedBuild(
            isAnimesh: isAnimesh,
            poseOwnerId: isAnimesh ? objectLocalId : ownerAvatarLocalId!,
            fallbackScaleZ: isAnimesh ? objectScaleZ : ownerScaleZ!,
            isRiggedAttachment: !isAnimesh,
            isBodyAttachment: !isAnimesh,
            isSelfAttachment: isAnimesh ? false : isSelfAttachment,
            attachmentPointName: isAnimesh ? nil : attachmentPointName,
            ownerAvatarLocalId: ownerAvatarLocalId,
            boneCount: useGpu ? jointCount : 0,
            prioritize: progressiveStreaming
                && (ownerAvatarLocalId == selfLocalId
                    || distance < avatarSkinDistance)
        )
    }

    /// Static (unrigged) fallback keeps owner/body/self/point
    /// for attachments and suppresses them for Animesh, same
    /// suppression as the rigged path.
    static func staticFallbackIsBodyAttachment(
        ownerAvatarLocalId: Int64?
    ) -> Bool {
        ownerAvatarLocalId != nil
    }

    /// Pose resolution fallback scale: Animesh clamps to
    /// 0.5...3, avatar path is unclamped (resolveRiggedPose).
    static func fallbackPoseScaleZ(isAnimesh: Bool,
                                   scaleZ: Float) -> Float {
        isAnimesh ? min(max(scaleZ, 0.5), 3) : scaleZ
    }

    // MARK: - Unified per-frame reskin decision

    enum Reskin: Equatable {
        case skipNoSkin, skipNoState, skipJellyDolled
        case skipRevisionCurrent, skipFaceCountMismatch
        case uploadBonePalette, reskinCpuFaces
    }

    /// Android reskinRiggedIfNeeded, both backends: no skin or
    /// no owner state skips; JellyDolled avatar attachments
    /// skip (Animesh has no jellydoll); current revision
    /// skips; GPU uploads the palette, CPU reskins only when
    /// face counts still match.
    static func reskin(
        hasSkin: Bool, isAnimesh: Bool, hasState: Bool,
        jellyDolled: Bool, appliedPoseRevision: Int64,
        poseRevision: Int64, isGpuSkinned: Bool,
        decodedFaceCount: Int, drawnFaceCount: Int
    ) -> Reskin {
        guard hasSkin else { return .skipNoSkin }
        guard hasState else { return .skipNoState }
        if !isAnimesh && jellyDolled { return .skipJellyDolled }
        guard appliedPoseRevision != poseRevision else {
            return .skipRevisionCurrent
        }
        if isGpuSkinned { return .uploadBonePalette }
        guard decodedFaceCount == drawnFaceCount else {
            return .skipFaceCountMismatch
        }
        return .reskinCpuFaces
    }

    /// Distance gate (reskinRiggedIfWithinDistance): squared
    /// distance <= the GPU or CPU limit, inclusive.
    static func withinReskinDistance(
        dx: Float, dy: Float, dz: Float, isGpuSkinned: Bool,
        maxSkinDistance: Float, maxGpuSkinDistance: Float
    ) -> Bool {
        let limit = isGpuSkinned ? maxGpuSkinDistance : maxSkinDistance
        return dx * dx + dy * dy + dz * dz <= limit * limit
    }
}
