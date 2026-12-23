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

// MARK: - Pose Stand (session 1751)

// Swift port of Android core PoseStandController.kt
// (e3a4ba89dd15d7ec5af795a197382aa6b379561b): the
// built-in client-side Pose Stand. Curated neutral
// fitting stances modeled on Firestorm Viewer's
// posestand.xml, dispatched client-side via
// AgentAnimation (or local preview when offline) --
// zero parcel rez permissions, never rezzing in-world
// prim objects. Pure state machine: transitions
// describe side effects, callers dispatch them.
// Caller/UI/prefs wiring landed c909/s1754/s1755
// (sheet reconciliation at the end of this file);
// UNVERIFIED-ON-APPLE.
enum PoseStandStance: String, CaseIterable, Equatable {
    case tPose = "t_pose"
    case armsDownward = "arms_downward"
    case armsForward = "arms_forward"
    case armsStraight = "arms_straight"
    case armsUpward = "arms_upward"
    case neutralStand = "neutral_stand"
    case neutralSit = "neutral_sit"

    var displayName: String {
        switch self {
        case .tPose: return "T-Pose"
        case .armsDownward: return "Arms Downward"
        case .armsForward: return "Arms Forward"
        case .armsStraight: return "Arms Straight"
        case .armsUpward: return "Arms Upward"
        case .neutralStand: return "Neutral Stand"
        case .neutralSit: return "Neutral Sit"
        }
    }

    var shortLabel: String {
        switch self {
        case .tPose: return "T-Pose"
        case .armsDownward: return "Arms Down"
        case .armsForward: return "Arms Forward"
        case .armsStraight: return "Arms Straight"
        case .armsUpward: return "Arms Up"
        case .neutralStand: return "Stand"
        case .neutralSit: return "Sit"
        }
    }

    var firestormKey: String {
        switch self {
        case .tPose: return "PS_T_Pose"
        case .armsDownward:
            return "PS_Arms_downward_Legs_apart"
        case .armsForward:
            return "PS_Arms_forward_Legs_apart"
        case .armsStraight:
            return "PS_Arms_straight_Legs_apart"
        case .armsUpward:
            return "PS_Arms_upward_Legs_apart"
        case .neutralStand:
            return "PS_Arms_Down_Legs_together"
        case .neutralSit: return "PS_Arms_down_sitting"
        }
    }

    var animationId: UUID {
        switch self {
        case .tPose:
            return UUID(uuidString:
                "3481ccd5-cc6c-65ca-c466-dc9df1bf3944")!
        case .armsDownward:
            return UUID(uuidString:
                "e14fee5f-3735-a236-2e26-94f92f366d81")!
        case .armsForward:
            return UUID(uuidString:
                "cff5559e-c915-0b5e-d587-f789b5cc299a")!
        case .armsStraight:
            return UUID(uuidString:
                "b2f312aa-2c1e-27b8-50fe-a0fa4ff3df4e")!
        case .armsUpward:
            return UUID(uuidString:
                "2cfeed25-04f9-caff-f3d2-776cddea5771")!
        case .neutralStand:
            return UUID(uuidString:
                "0b4ee516-5dfd-ef4b-4ab6-300bb44cb045")!
        case .neutralSit:
            return UUID(uuidString:
                "b23c52ef-0b15-11f2-852d-8fbd33417847")!
        }
    }

    static func fromId(_ id: String?) -> PoseStandStance {
        guard let id, let stance = PoseStandStance(
            rawValue: id
        ) else { return .tPose }
        return stance
    }
}

struct PoseStandState: Equatable {
    var active = false
    var selectedStance: PoseStandStance = .tPose
    var rememberedAoEnabled: Bool?
    var aoPausedByStand = false
    var autoStandOnShapeStudio = false
    var autoStandActivated = false
}

struct PoseStandAnimationUpdate: Equatable {
    var animationId: UUID
    var start: Bool
}

struct PoseStandTransition: Equatable {
    var state: PoseStandState
    var animationUpdates: [PoseStandAnimationUpdate] = []
    var aoEnabledChange: Bool?
    var localPreviewAnimationId: UUID?
    var clearLocalPreview = false
}

final class PoseStandController {
    private(set) var state: PoseStandState

    init(
        initialStance: PoseStandStance = .tPose,
        initialAutoStand: Bool = false
    ) {
        state = PoseStandState(
            selectedStance: initialStance,
            autoStandOnShapeStudio: initialAutoStand
        )
    }

    private static let nullUuid = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    /// Activate with `stance` (default: selected).
    /// Inactive -> active snapshots the AO state and
    /// pauses client AO if it was enabled; connected
    /// stops active non-stand animations and starts
    /// the stance, offline emits no AgentAnimation
    /// updates and previews locally instead.
    @discardableResult
    func activate(
        stance: PoseStandStance? = nil,
        currentAoEnabled: Bool,
        activeAvatarAnimations: [UUID] = [],
        connected: Bool = true,
        triggeredByAutoStand: Bool = false
    ) -> PoseStandTransition {
        let stance = stance ?? state.selectedStance
        if state.active {
            if state.selectedStance == stance {
                return PoseStandTransition(state: state)
            }
            return selectStance(
                stance, connected: connected
            )
        }
        var next = state
        next.active = true
        next.selectedStance = stance
        next.rememberedAoEnabled = currentAoEnabled
        next.aoPausedByStand = currentAoEnabled
        next.autoStandActivated = triggeredByAutoStand
        state = next
        var updates: [PoseStandAnimationUpdate] = []
        if connected {
            var seen: Set<UUID> = []
            for animId in activeAvatarAnimations
                where seen.insert(animId).inserted {
                if animId != Self.nullUuid
                    && animId != stance.animationId {
                    updates.append(PoseStandAnimationUpdate(
                        animationId: animId, start: false
                    ))
                }
            }
            updates.append(PoseStandAnimationUpdate(
                animationId: stance.animationId,
                start: true
            ))
        }
        return PoseStandTransition(
            state: next,
            animationUpdates: updates,
            aoEnabledChange: currentAoEnabled
                ? false : nil,
            localPreviewAnimationId: connected
                ? nil : stance.animationId,
            clearLocalPreview: connected
        )
    }

    /// Deactivate: stop the stance animation (when
    /// connected and `sendStopPacket`) and restore
    /// the remembered AO state if the stand paused it.
    @discardableResult
    func deactivate(
        connected: Bool = true,
        sendStopPacket: Bool? = nil
    ) -> PoseStandTransition {
        guard state.active else {
            return PoseStandTransition(state: state)
        }
        let sendStop = sendStopPacket ?? connected
        let previousStance = state.selectedStance
        let shouldRestoreAo = state.aoPausedByStand
            && state.rememberedAoEnabled == true
        var next = state
        next.active = false
        next.rememberedAoEnabled = nil
        next.aoPausedByStand = false
        next.autoStandActivated = false
        state = next
        return PoseStandTransition(
            state: next,
            animationUpdates: connected && sendStop
                ? [PoseStandAnimationUpdate(
                    animationId: previousStance.animationId,
                    start: false
                )]
                : [],
            aoEnabledChange: shouldRestoreAo
                ? true : nil,
            clearLocalPreview: true
        )
    }

    /// Switch stance; while active, stop the prior
    /// stance and start the new one (or swap the
    /// local preview offline).
    @discardableResult
    func selectStance(
        _ stance: PoseStandStance,
        connected: Bool = true
    ) -> PoseStandTransition {
        let previous = state.selectedStance
        var next = state
        next.selectedStance = stance
        state = next
        guard next.active, previous != stance else {
            return PoseStandTransition(state: next)
        }
        return PoseStandTransition(
            state: next,
            animationUpdates: connected
                ? [PoseStandAnimationUpdate(
                    animationId: previous.animationId,
                    start: false
                ),
                PoseStandAnimationUpdate(
                    animationId: stance.animationId,
                    start: true
                )]
                : [],
            localPreviewAnimationId: connected
                ? nil : stance.animationId
        )
    }

    @discardableResult
    func setAutoStand(
        _ enabled: Bool
    ) -> PoseStandTransition {
        guard state.autoStandOnShapeStudio != enabled
        else { return PoseStandTransition(state: state) }
        var next = state
        next.autoStandOnShapeStudio = enabled
        state = next
        return PoseStandTransition(state: next)
    }

    /// Body Shape Studio opened: auto-activate when
    /// Auto-Stand is on and the stand is inactive.
    @discardableResult
    func onBodyShapeStudioOpened(
        currentAoEnabled: Bool,
        activeAvatarAnimations: [UUID] = [],
        connected: Bool = true
    ) -> PoseStandTransition {
        guard state.autoStandOnShapeStudio, !state.active
        else { return PoseStandTransition(state: state) }
        return activate(
            stance: state.selectedStance,
            currentAoEnabled: currentAoEnabled,
            activeAvatarAnimations: activeAvatarAnimations,
            connected: connected,
            triggeredByAutoStand: true
        )
    }

    /// Body Shape Studio closed: release only an
    /// auto-activated stand; manual stands stay.
    @discardableResult
    func onBodyShapeStudioClosed(
        connected: Bool = true
    ) -> PoseStandTransition {
        guard state.active, state.autoStandActivated
        else { return PoseStandTransition(state: state) }
        return deactivate(
            connected: connected,
            sendStopPacket: connected
        )
    }

    /// Teleport / region change: stop and restore AO.
    @discardableResult
    private func onRegionChanged(
        connected: Bool = true
    ) -> PoseStandTransition {
        deactivate(
            connected: connected,
            sendStopPacket: connected
        )
    }

    /// Disconnect: clear without packets, restore AO.
    @discardableResult
    func onDisconnected() -> PoseStandTransition {
        deactivate(
            connected: false, sendStopPacket: false
        )
    }

    /// Manual AO toggle while active clears the
    /// remembered snapshot so deactivation never
    /// overwrites the explicit manual choice.
    @discardableResult
    func onManualAoChanged(
        _ enabled: Bool
    ) -> PoseStandTransition {
        guard state.active else {
            return PoseStandTransition(state: state)
        }
        var next = state
        next.rememberedAoEnabled = enabled
        next.aoPausedByStand = false
        state = next
        return PoseStandTransition(state: next)
    }
}

// MARK: - Pose Stand preferences + labels (cycle 909)

// Caller-side seam owed by session 1751: persistence and
// user-facing labels for PoseStandController, translated
// to iOS parameters (touch, single-window sheet; the
// sheet reconciliation landed in s1755 -- the existing
// ClientAoPoseStandPreset sheet stays the ONE surface
// driving AgentAnimation, bridged below). Android contract read live
// 2026-12-22: pref keys pose_stand_auto_stand /
// pose_stand_selected_stance in viewer/data/Prefs.kt +
// PrefsKeyRegistry.kt; 13 world_pose_stand_* strings in
// values/strings_world.xml, English-only (no locale
// variants on Android yet), so the English defaults
// below are verbatim; Localizable.xcstrings entries
// landed in s1754 (English verbatim x11). Persistence is app-private
// UserDefaults (sandbox, no iCloud sync, foreground
// reads/writes only -- strict iOS lifecycle), keyed
// exactly as Android so a future settings export keeps
// one vocabulary. UNVERIFIED-ON-APPLE.
struct PoseStandPreferences: Equatable {
    var autoStand = false
    var selectedStance: PoseStandStance = .tPose
}

struct PoseStandPreferencesStore {
    private static let autoStandKey = "pose_stand_auto_stand"
    static let selectedStanceKey =
        "pose_stand_selected_stance"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Missing keys load as Android defaults (auto-stand
    /// off, T-Pose); an unknown stored stance id falls
    /// back to T-Pose via PoseStandStance.fromId, never
    /// a crash or a silently different stance.
    func load() -> PoseStandPreferences {
        PoseStandPreferences(
            autoStand: defaults.bool(
                forKey: Self.autoStandKey
            ),
            selectedStance: PoseStandStance.fromId(
                defaults.string(
                    forKey: Self.selectedStanceKey
                )
            )
        )
    }

    func save(_ preferences: PoseStandPreferences) {
        defaults.set(
            preferences.autoStand,
            forKey: Self.autoStandKey
        )
        defaults.set(
            preferences.selectedStance.rawValue,
            forKey: Self.selectedStanceKey
        )
    }

    func saveAutoStand(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.autoStandKey)
    }

    func saveSelectedStance(_ stance: PoseStandStance) {
        defaults.set(
            stance.rawValue,
            forKey: Self.selectedStanceKey
        )
    }

    /// Persist the two durable fields of a controller
    /// state after any transition; transient fields
    /// (active, AO snapshot) are session-only, exactly
    /// as on Android.
    func save(state: PoseStandState) {
        save(PoseStandPreferences(
            autoStand: state.autoStandOnShapeStudio,
            selectedStance: state.selectedStance
        ))
    }

    func makeController() -> PoseStandController {
        let preferences = load()
        return PoseStandController(
            initialStance: preferences.selectedStance,
            initialAutoStand: preferences.autoStand
        )
    }
}

/// The 13 Android world_pose_stand_* strings, English
/// verbatim. A localized lookup may override per field;
/// blank or raw-key results degrade to the English
/// default field-by-field, never to a key on screen.
struct PoseStandLabels: Equatable {
    var title = "Pose Stand"
    var on = "Pose Stand: On"
    var off = "Pose Stand: Off"
    var aoPaused = "AO Paused"
    var autoStand = "Auto-Stand"
    var hudAoHintTemplate =
        "Scripted HUD AO (%@) may override Pose Stand "
            + "until paused."
    var stanceTPose = "T-Pose"
    var stanceArmsDownward = "Arms Down"
    var stanceArmsForward = "Arms Forward"
    var stanceArmsStraight = "Arms Straight"
    var stanceArmsUpward = "Arms Up"
    var stanceNeutralStand = "Stand"
    var stanceNeutralSit = "Sit"

    static let english = PoseStandLabels()

    static let keys = [
        "world_pose_stand_title",
        "world_pose_stand_on",
        "world_pose_stand_off",
        "world_pose_stand_ao_paused",
        "world_pose_stand_auto_stand",
        "world_pose_stand_hud_ao_hint",
        "world_pose_stand_stance_t_pose",
        "world_pose_stand_stance_arms_downward",
        "world_pose_stand_stance_arms_forward",
        "world_pose_stand_stance_arms_straight",
        "world_pose_stand_stance_arms_upward",
        "world_pose_stand_stance_neutral_stand",
        "world_pose_stand_stance_neutral_sit",
    ]

    init() {}

    init(lookup: (String) -> String?) {
        func field(
            _ key: String, _ fallback: String
        ) -> String {
            guard let value = lookup(key) else {
                return fallback
            }
            let trimmed = value.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if trimmed.isEmpty || trimmed == key {
                return fallback
            }
            return value
        }
        title = field("world_pose_stand_title", title)
        on = field("world_pose_stand_on", on)
        off = field("world_pose_stand_off", off)
        aoPaused = field(
            "world_pose_stand_ao_paused", aoPaused
        )
        autoStand = field(
            "world_pose_stand_auto_stand", autoStand
        )
        let hint = field(
            "world_pose_stand_hud_ao_hint",
            hudAoHintTemplate
        )
        .replacingOccurrences(
            of: "%1$s", with: "%@"
        )
        .replacingOccurrences(
            of: "{hudName}", with: "%@"
        )
        // A template without exactly one placeholder
        // would drop or garble the HUD name; keep the
        // English template instead.
        if hint.components(separatedBy: "%@").count == 2 {
            hudAoHintTemplate = hint
        }
        stanceTPose = field(
            "world_pose_stand_stance_t_pose",
            stanceTPose
        )
        stanceArmsDownward = field(
            "world_pose_stand_stance_arms_downward",
            stanceArmsDownward
        )
        stanceArmsForward = field(
            "world_pose_stand_stance_arms_forward",
            stanceArmsForward
        )
        stanceArmsStraight = field(
            "world_pose_stand_stance_arms_straight",
            stanceArmsStraight
        )
        stanceArmsUpward = field(
            "world_pose_stand_stance_arms_upward",
            stanceArmsUpward
        )
        stanceNeutralStand = field(
            "world_pose_stand_stance_neutral_stand",
            stanceNeutralStand
        )
        stanceNeutralSit = field(
            "world_pose_stand_stance_neutral_sit",
            stanceNeutralSit
        )
    }

    /// Catalog-backed labels (s1754): resolves the
    /// world_pose_stand_* keys through L10nKey, with
    /// the same per-field English degradation.
    static func localized(
        in locale: Locale
    ) -> PoseStandLabels {
        PoseStandLabels(lookup: { key in
            L10nKey(rawValue: key)
                .localized(in: locale)
        })
    }

    /// Android stance strings equal the stance
    /// shortLabels verbatim in English (T-Pose / Arms
    /// Down / Arms Forward / Arms Straight / Arms Up /
    /// Stand / Sit); localized fields override.
    func stanceLabel(_ stance: PoseStandStance) -> String {
        switch stance {
        case .tPose: return stanceTPose
        case .armsDownward: return stanceArmsDownward
        case .armsForward: return stanceArmsForward
        case .armsStraight: return stanceArmsStraight
        case .armsUpward: return stanceArmsUpward
        case .neutralStand: return stanceNeutralStand
        case .neutralSit: return stanceNeutralSit
        }
    }

    func hudAoHint(hudName: String) -> String {
        String(format: hudAoHintTemplate, hudName)
    }
}

// MARK: - Pose Stand sheet reconciliation (s1755)

// The Android PoseStandController stances (s1751) and
// the older iOS ClientAoPoseStandPreset catalog are
// the same Firestorm posestand.xml poses: 7 of the 11
// presets match a stance exactly on animation UUID
// AND firestormKey. This bridge is the single mapping
// so the existing PoseStandSheetView stays the ONE
// surface driving AgentAnimation (via
// ClientAoSessionAdapter) while binding the Android
// stance vocabulary, labels (s1754), and persisted
// preferences (c909). The 4 legs-together/sitting
// presets have no Android stance and stay iOS-only
// extras; they never write a selected stance.
extension PoseStandStance {
    var preset: ClientAoPoseStandPreset? {
        ClientAoPoseStandPreset.catalog.first {
            $0.assetId == animationId
                && $0.firestormKey == firestormKey
        }
    }
}

extension ClientAoPoseStandPreset {
    var stance: PoseStandStance? {
        PoseStandStance.allCases.first {
            $0.animationId == assetId
                && $0.firestormKey == firestormKey
        }
    }
}

// Mirror cycle 910 (iOS), landed cycle 911: Pose Stand sheet
// mount + AO dispatch reconciliation. s1751 landed
// PoseStandController, c909 prefs/labels, s1754 the xcstrings x11, s1755 the sheet
// bridge/labels/prefs; still owed: the arbitration
// + dispatch seam and reconciliation
// with the older ClientAoPoseStandPreset sheet in
// AvatarHealthSheetView -- two pose-stand surfaces
// must not both drive AgentAnimation. This policy is
// that single arbitration + dispatch seam, pure so
// the sheet view stays a renderer of its output.
// iOS parameters: touch, single window (one sheet
// owner at a time, replace never stack), safe-area
// sheet, 44 pt touch floor, strict lifecycle (no
// dispatch while backgrounded; coalesce to latest).
// No new strings: announcements reuse PoseStandLabels.

/// Which surface currently owns pose-stand presentation.
/// The legacy ClientAo preset sheet may still present,
/// but its selections route through PoseStandController
/// like the new sheet -- it never dispatches directly.
enum PoseStandSheetOwner910: Equatable {
    case none
    case poseStand
    case legacyClientAoPreset
}

struct PoseStandSheetMountPlan910: Equatable {
    var owner: PoseStandSheetOwner910
    /// True when presenting replaces the other sheet
    /// instead of stacking a second sheet on it.
    var replacesExisting: Bool
    /// Always true: whichever sheet is up, stance/AO
    /// effects come only from PoseStandController
    /// transitions through the dispatcher below.
    var routesThroughController: Bool
    /// Swipe-down / backdrop dismissal never stops an
    /// active stand; only the explicit stop control,
    /// region change, disconnect, or Body Shape Studio
    /// close (auto-stand only) deactivate. Reopening
    /// the sheet reflects live state, no re-activate.
    var dismissalDeactivatesStand: Bool
}

enum PoseStandSheetReconcile910 {
    static let minimumTouchTargetPoints: Double = 44

    static func mountPlan(
        current: PoseStandSheetOwner910,
        requested: PoseStandSheetOwner910
    ) -> PoseStandSheetMountPlan910 {
        PoseStandSheetMountPlan910(
            owner: requested,
            replacesExisting: current != .none
                && requested != .none
                && current != requested,
            routesThroughController: true,
            dismissalDeactivatesStand: false
        )
    }

    /// Ordered side effects for one controller
    /// transition. Ordering is the reconciliation
    /// contract: pausing AO precedes animation stops/
    /// starts (AO must not re-assert a stance the
    /// stand just stopped), restoring AO follows the
    /// stance stop (AO resumes only once the stand
    /// released the avatar), local-preview swap next,
    /// persistence last so a crash mid-dispatch never
    /// records a stance that was not dispatched.
    static func effects(
        for transition: PoseStandTransition
    ) -> [PoseStandDispatchEffect910] {
        var effects: [PoseStandDispatchEffect910] = []
        if transition.aoEnabledChange == false {
            effects.append(.setAoEnabled(false))
        }
        for update in transition.animationUpdates {
            effects.append(.animation(
                id: update.animationId,
                start: update.start
            ))
        }
        if transition.aoEnabledChange == true {
            effects.append(.setAoEnabled(true))
        }
        if transition.clearLocalPreview {
            effects.append(.clearLocalPreview)
        }
        if let preview = transition.localPreviewAnimationId {
            effects.append(.localPreview(id: preview))
        }
        effects.append(.persistPreferences)
        return effects
    }
}

enum PoseStandDispatchEffect910: Equatable {
    case setAoEnabled(Bool)
    case animation(id: UUID, start: Bool)
    case localPreview(id: UUID)
    case clearLocalPreview
    case persistPreferences
}

struct PoseStandDispatchPlan910: Equatable {
    /// Caller-monotonic sequence, starting at 1. The
    /// dispatcher drops stale/duplicate plans, so a
    /// SwiftUI onAppear double-fire or a sheet
    /// re-present can never dispatch a transition
    /// twice.
    var sequence: Int
    var effects: [PoseStandDispatchEffect910]
}

/// Stateful gate between controller transitions and
/// the session/AO/preview callers. While the scene is
/// not active (background/inactive) plans are deferred
/// and coalesced to the latest only -- iOS may suspend
/// the process, and replaying every queued stance on
/// foreground would flap AgentAnimation; only the
/// newest state matters. Flush on becoming active.
struct PoseStandDispatcher910: Equatable {
    private(set) var lastAppliedSequence = 0
    private(set) var pending: PoseStandDispatchPlan910?

    /// Returns effects to dispatch now (empty when the
    /// plan is stale/duplicate or deferred).
    mutating func submit(
        _ plan: PoseStandDispatchPlan910,
        sceneActive: Bool
    ) -> [PoseStandDispatchEffect910] {
        guard plan.sequence > lastAppliedSequence,
              plan.sequence > (pending?.sequence ?? 0)
        else { return [] }
        guard sceneActive else {
            pending = plan
            return []
        }
        pending = nil
        lastAppliedSequence = plan.sequence
        return plan.effects
    }

    /// Scene became active: dispatch the coalesced
    /// latest deferred plan, if any, exactly once.
    mutating func flushOnForeground()
        -> [PoseStandDispatchEffect910] {
        guard let plan = pending,
              plan.sequence > lastAppliedSequence
        else {
            pending = nil
            return []
        }
        pending = nil
        lastAppliedSequence = plan.sequence
        return plan.effects
    }
}

// Mirror cycle 912 (iOS): legacy Pose sheet owner
// arbitration at presentation. c910/c911 landed the
// reconcile policy, s1756 mounted the dispatcher in
// the adapter, s1757 wired Shape Studio auto-stand;
// the mountPlan arbitration itself still had no
// caller -- AvatarHealthSheetView (legacy preset
// toggle) and PoseStandSheetView could both believe
// they owned pose-stand presentation. This pure
// arbitration state is the single owner record the
// adapter holds (it outlives either sheet): claiming
// replaces, never stacks (single window, touch,
// safe-area sheet); a stale release from a replaced
// sheet never clears the new owner; dismissal never
// deactivates an active stand.
struct PoseStandSheetArbitration912: Equatable {
    private(set) var owner: PoseStandSheetOwner910 = .none

    @discardableResult
    mutating func claim(
        _ requested: PoseStandSheetOwner910
    ) -> PoseStandSheetMountPlan910 {
        let plan = PoseStandSheetReconcile910.mountPlan(
            current: owner, requested: requested
        )
        owner = plan.owner
        return plan
    }

    /// Sheet dismissed: only the current owner can
    /// release; never touches stand/AO state.
    mutating func release(_ sheet: PoseStandSheetOwner910) {
        guard owner == sheet else { return }
        owner = .none
    }
}

// Session 1761: Pose Stand offline local preview.
// Android PoseStandController activates/selects with
// connected=false offline: zero AgentAnimation
// updates, stance animationId as local preview. iOS
// had the controller + dispatcher effects and the
// adapter recorded poseStandPreviewId, but every
// caller guarded offline out and activated with
// connected=true, so the preview was unreachable and
// had no surface. This policy is the single decision:
// preview id reverse-maps to its stance, the sheet
// row shows only while disconnected (a stale id
// after reconnect never claims a preview), and the
// toggle stays enabled offline only for a mapped
// stance (preview) or to stop an active stand; the
// 4 unmapped legacy presets stay fail-closed
// offline. Renderer consumption of the preview id
// stays owed; the sheet row does not claim it.
enum PoseStandLocalPreviewPolicy {
    static func stance(
        forPreviewId id: UUID?
    ) -> PoseStandStance? {
        guard let id else { return nil }
        return PoseStandStance.allCases.first {
            $0.animationId == id
        }
    }

    static func visibleStance(
        previewId: UUID?,
        isConnected: Bool
    ) -> PoseStandStance? {
        guard !isConnected else { return nil }
        return stance(forPreviewId: previewId)
    }

    static func toggleEnabled(
        isConnected: Bool,
        hasMappedStance: Bool,
        isActive: Bool
    ) -> Bool {
        isConnected || isActive || hasMappedStance
    }
}

// Mirror cycle 915 (iOS): renderer consumption of
// the s1761 Pose Stand offline local preview. The
// preview id now reaches the existing local-only
// self-avatar preview surface (AvatarPoseCoordinator
// via RenderingSettingsStore, the Animation Explorer
// preview path): no AgentAnimation packet, and the
// sync never stomps a preview another surface set.
enum PoseStandPreviewRendererPolicy915 {
    enum Action: Equatable {
        case none
        case set(UUID)
        case clear
    }

    /// Animation the renderer should preview: the
    /// mapped stance id while disconnected, nil
    /// connected / unknown / no preview.
    static func rendererAnimationId(
        previewId: UUID?,
        isConnected: Bool
    ) -> UUID? {
        PoseStandLocalPreviewPolicy.visibleStance(
            previewId: previewId,
            isConnected: isConnected
        )?.animationId
    }

    /// Ownership-safe sync: a new pose preview sets
    /// (idempotent when already showing); clearing
    /// only clears when the renderer still shows the
    /// pose preview this surface last applied, so an
    /// Animation Explorer preview set meanwhile
    /// survives pose teardown.
    static func action(
        previousApplied: UUID?,
        next: UUID?,
        currentRenderer: UUID?
    ) -> Action {
        if let next {
            return currentRenderer == next
                ? .none : .set(next)
        }
        guard let previousApplied,
              currentRenderer == previousApplied
        else { return .none }
        return .clear
    }
}
