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

/// Quaternion delta for local-avatar bone rotation overrides.
/// Defined here while `Poser.swift` remains uncommitted so
/// `PoseRiggedUnifyPolicy` and `PoseRiggedUnifyPolicyTests` compile
/// cleanly in both `LinkpointCore` and `Linkpoint.app`.
struct PoserQuat: Equatable, Hashable, Sendable {
    var x: Float
    var y: Float
    var z: Float
    var w: Float

    static let identity = PoserQuat(x: 0, y: 0, z: 0, w: 1)

    init(x: Float, y: Float, z: Float, w: Float) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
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
        init() {}
        @discardableResult
        mutating func set(_ value: [String: PoserQuat],
                                 trackedAvatarIds: [Int64]) -> [Int64] {
            guard map != value else { return [] }
            map = value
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
    }

    /// Backend pose-state forwarding (GLES setter, translated):
    /// forward only on change. `enabled == false` yields the
    /// empty map (AvatarPoser.toQuaternionMap contract).
    static func shouldForwardPoserState<PoserState: Equatable>(
        old: PoserState, new: PoserState) -> Bool { old != new }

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
                    || distance < avatarSkinDistance))
    }

    /// Static (unrigged) fallback keeps owner/body/self/point
    /// for attachments and suppresses them for Animesh, same
    /// suppression as the rigged path.
    static func staticFallbackIsBodyAttachment(
        ownerAvatarLocalId: Int64?) -> Bool {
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
        maxSkinDistance: Float, maxGpuSkinDistance: Float) -> Bool {
        let limit = isGpuSkinned ? maxGpuSkinDistance : maxSkinDistance
        return dx * dx + dy * dy + dz * dz <= limit * limit
    }
}
