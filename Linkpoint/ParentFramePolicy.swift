// Mirror cycle 541 (iOS): Android PR #341 (merge 1adc38c3, head
// dd4f72c0, base fea8865c, 9f +386/-81) "Fix parent-frame
// handling across SceneStore, CameraRig, and ViewerSession",
// translated to iOS parameters: touch, single-window
// phone/tablet, safe areas, strict scene lifecycle. Never a
// copy of Android/macOS shell code.
//
// Android delta, three coupled parent-frame fixes:
// (1) SceneStore kinematics are LOCAL-frame: linear velocity /
//     acceleration extrapolate only for root objects
//     (parentId == 0) — a seated avatar echoing its vehicle's
//     linear kinematics must not double-extrapolate on top of
//     the parent's motion; angular velocity extrapolates for
//     roots and for non-avatar children (a spinning wheel prim
//     keeps local spin) but not for child avatars. Threshold:
//     squared magnitude > 1e-6. Active-mover tracking and
//     error-settle use the same gated predicate.
// (2) ViewerSession resolves another avatar's world position by
//     composing its scene parent chain, falling back to coarse
//     radar coordinates only when the scene object / chain is
//     unavailable; teleport-to-avatar, follow start, follow
//     stepping, and distance all consume that one resolution
//     instead of raw local position (seated target at local
//     (0,0,0.5) on a seat at (180,90,25) resolves (180,90,25.5)).
// (3) CameraRig sit camera: renderers push the live world
//     transform of the seat/vehicle parent prim each frame
//     (updateSitFrame, before resolveMono; nulls when unseated
//     or parent missing); sit eye/at offsets are rotated by
//     that frame and anchored at its origin instead of being
//     added unrotated to the avatar position. clearSitCamera
//     and forced mouselook clear offsets AND frame; rig copy
//     carries the frame. Stereo derives from the mono pose.
//
// Credited prior iOS work, not duplicated: SceneDirtyMotionPolicy
// / RendererSceneResidualPolicy / SharedSceneCuller (worldTransform
// composition exists in the shell), CameraRigCouplingPolicy.
// Code search on Linkpoint-Apple main b37507f8: sitFrame,
// ParentFrame, resolveAvatarWorldPosition,
// hasActiveLocalKinematics all total 0 — genuine gap.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed (G-541-2).

import Foundation

enum ParentFramePolicy {
    /// Squared-magnitude kinematics threshold (Android
    /// KINEMATICS_EPS_SQ); strictly greater counts as active.
    static let kinematicsEpsSq: Float = 1e-6

    struct Vec3: Equatable {
        var x: Float
        var y: Float
        var z: Float
        static let zero = Vec3(x: 0, y: 0, z: 0)
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
        var lengthSq: Float { x * x + y * y + z * z }
        static func + (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
        }
    }

    struct Quat: Equatable {
        var x: Float
        var y: Float
        var z: Float
        var w: Float
        static let identity = Quat(x: 0, y: 0, z: 0, w: 1)
        var isFinite: Bool {
            x.isFinite && y.isFinite && z.isFinite && w.isFinite
        }

        /// Unit form, or nil for non-finite / zero quaternions.
        /// Android rotates with the raw seat quaternion; a
        /// degenerate frame must never scale the sit offsets.
        var normalized: Quat? {
            guard isFinite else { return nil }
            let lenSq = x * x + y * y + z * z + w * w
            guard lenSq > 0, lenSq.isFinite else { return nil }
            let inv = 1 / lenSq.squareRoot()
            return Quat(x: x * inv, y: y * inv, z: z * inv, w: w * inv)
        }

        func rotate(_ v: Vec3) -> Vec3 {
            guard let q = normalized else { return v }
            // v' = v + 2 * cross(q.xyz, cross(q.xyz, v) + w * v)
            let cx = q.y * v.z - q.z * v.y + q.w * v.x
            let cy = q.z * v.x - q.x * v.z + q.w * v.y
            let cz = q.x * v.y - q.y * v.x + q.w * v.z
            return Vec3(
                x: v.x + 2 * (q.y * cz - q.z * cy),
                y: v.y + 2 * (q.z * cx - q.x * cz),
                z: v.z + 2 * (q.x * cy - q.y * cx)
            )
        }
    }

    // MARK: - (1) Local-frame kinematics gating

    struct Kinematics: Equatable {
        var parentId: UInt32
        var isAvatar: Bool
        var velocity: Vec3
        var acceleration: Vec3
        var angularVelocity: Vec3
    }

    /// Linear extrapolation is root-only: children inherit the
    /// parent's linear motion through composition, so echoed
    /// vehicle velocity on a seated avatar / child prim is not
    /// local motion. Non-finite vectors never count as active.
    static func hasActiveLocalLinear(_ k: Kinematics) -> Bool {
        k.parentId == 0
            && ((k.velocity.isFinite
                    && k.velocity.lengthSq > kinematicsEpsSq)
                || (k.acceleration.isFinite
                    && k.acceleration.lengthSq > kinematicsEpsSq))
    }

    /// Angular extrapolation: roots always; children only when
    /// not avatars (wheel/propeller spin is local, a seated
    /// avatar's echoed vehicle yaw rate is not).
    static func hasActiveLocalAngular(_ k: Kinematics) -> Bool {
        (k.parentId == 0 || !k.isAvatar)
            && k.angularVelocity.isFinite
            && k.angularVelocity.lengthSq > kinematicsEpsSq
    }

    static func hasActiveLocalKinematics(_ k: Kinematics) -> Bool {
        hasActiveLocalLinear(k) || hasActiveLocalAngular(k)
    }

    /// Which channels may extrapolate over `dtSeconds`. A
    /// non-positive or non-finite dt extrapolates nothing;
    /// the host still clamps dt to its extrapolation cap and
    /// composes the parent chain for the world transform.
    static func extrapolation(
        _ k: Kinematics, dtSeconds: Float
    ) -> (linear: Bool, angular: Bool) {
        guard dtSeconds.isFinite, dtSeconds > 0 else {
            return (false, false)
        }
        return (hasActiveLocalLinear(k), hasActiveLocalAngular(k))
    }

    // MARK: - (2) Avatar world-position resolution

    enum PositionSource: Equatable { case scene, coarse }

    struct ResolvedPosition: Equatable {
        var position: Vec3
        var source: PositionSource
    }

    /// Scene-composed world position wins; coarse radar is the
    /// fallback when the scene object or its parent chain is
    /// unavailable. Non-finite candidates are unavailable, so
    /// a corrupt scene transform falls back instead of
    /// steering follow/teleport to NaN (Android would return
    /// the composed NaN). Nil when neither source exists —
    /// callers refuse teleport/follow and stop following.
    static func resolveAvatarWorldPosition(
        sceneWorld: Vec3?, coarse: Vec3?
    ) -> ResolvedPosition? {
        if let sceneWorld, sceneWorld.isFinite {
            return ResolvedPosition(position: sceneWorld, source: .scene)
        }
        if let coarse, coarse.isFinite {
            return ResolvedPosition(position: coarse, source: .coarse)
        }
        return nil
    }

    static func distance(from: Vec3, to: Vec3) -> Float? {
        guard from.isFinite, to.isFinite else { return nil }
        let dx = to.x - from.x
        let dy = to.y - from.y
        let dz = to.z - from.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }

    /// Teleport target height. PR #341 dropped the pre-existing
    /// coarse-only clamp (coarse z is 4 m-quantised radar and
    /// could target below the agent); restored here for the
    /// coarse source only — a scene-resolved height is exact
    /// and never clamped.
    static func teleportTargetZ(
        _ resolved: ResolvedPosition, agentZ: Float?
    ) -> Float {
        switch resolved.source {
        case .scene:
            return resolved.position.z
        case .coarse:
            let floor = (agentZ?.isFinite == true) ? agentZ! : 25
            return max(resolved.position.z, floor)
        }
    }

    // MARK: - (3) Sit-camera parent frame

    struct SitFrame: Equatable {
        var origin: Vec3
        var rotation: Quat
    }

    /// Frame the renderer pushes this frame: only when seated
    /// (own parentId != 0) and the parent prim's interpolated
    /// world transform exists; otherwise nil (clears the frame,
    /// pose falls back to avatar-anchored offsets).
    static func seatFrame(
        ownParentId: UInt32,
        parentOrigin: Vec3?,
        parentRotation: Quat?
    ) -> SitFrame? {
        guard ownParentId != 0,
              let parentOrigin, parentOrigin.isFinite,
              let rotation = parentRotation?.normalized
        else { return nil }
        return SitFrame(origin: parentOrigin, rotation: rotation)
    }

    /// Value-type sit-camera state; copying the rig copies the
    /// frame with it (Android copyFrom). iOS lifecycle: on
    /// backgrounding the frame is stale (vehicle kept moving),
    /// so `noteBackgrounded` drops the frame but keeps the
    /// simulator offsets; the first foreground frame must push
    /// a fresh seat frame before the pose uses one again.
    struct SitCameraState: Equatable {
        private(set) var eyeOffset: Vec3?
        private(set) var atOffset: Vec3?
        private(set) var frame: SitFrame?

        init() {}

        /// Apply AvatarSitResponse offsets. Forced mouselook
        /// clears offsets and frame and reports true so the
        /// host switches mode; otherwise offsets are stored.
        /// Non-finite offsets are refused (state unchanged,
        /// returns false) unless forced mouselook.
        @discardableResult
        mutating func applySitCamera(
            eye: Vec3, at: Vec3, forceMouselook: Bool
        ) -> Bool {
            if forceMouselook {
                clear()
                return true
            }
            guard eye.isFinite, at.isFinite else { return false }
            eyeOffset = eye
            atOffset = at
            return false
        }

        /// Push the live seat frame, or clear with nil. The
        /// pair is atomic: a partial / degenerate update is
        /// refused and the previous frame kept, where Android
        /// would store origin-without-rotation and silently
        /// mix frames. Returns whether it was accepted.
        @discardableResult
        mutating func updateFrame(_ newFrame: SitFrame?) -> Bool {
            guard let newFrame else {
                frame = nil
                return true
            }
            guard newFrame.origin.isFinite,
                  let rotation = newFrame.rotation.normalized
            else { return false }
            frame = SitFrame(origin: newFrame.origin, rotation: rotation)
            return true
        }

        mutating func clear() {
            eyeOffset = nil
            atOffset = nil
            frame = nil
        }

        mutating func noteBackgrounded() { frame = nil }

        /// Mono sit pose, or nil when no usable offsets (host
        /// uses its orbit pose). Offsets rotate by the seat
        /// frame and anchor at its origin; without a frame
        /// they anchor unrotated at the avatar (pre-#341
        /// fallback). A zero at-offset looks at the head.
        /// Stereo eyes derive from this pose in the host.
        func pose(
            avatarPosition: Vec3, head: Vec3
        ) -> (eye: Vec3, center: Vec3)? {
            guard let eyeOffset, let atOffset,
                  avatarPosition.isFinite, head.isFinite,
                  eyeOffset != .zero || atOffset != .zero
            else { return nil }
            let anchor = frame?.origin ?? avatarPosition
            let rotation = frame?.rotation ?? .identity
            let eye = anchor + rotation.rotate(eyeOffset)
            let center = atOffset == .zero
                ? head
                : anchor + rotation.rotate(atOffset)
            guard eye.isFinite, center.isFinite else { return nil }
            return (eye, center)
        }
    }
}

/// Session 1918: Android 12bd6b27 parent-local prim
/// transforms (LocalScenePrimTransforms.kt), for
/// offline/studio prim lists. Live SceneStore objects
/// keep composing in worldTransformLocked; this is
/// the pure resolver grid-sync / drift-hash callers
/// feed a prim list into. Host wiring owed.
enum LocalScenePrimTransformPolicy {
    typealias Vec3 = ParentFramePolicy.Vec3
    typealias Quat = ParentFramePolicy.Quat

    /// Android MAX_LOCAL_SCENE_PRIM_PARENT_DEPTH.
    static let maxParentDepth = 8

    struct Prim: Equatable {
        var localId: Int64
        var parentId: Int64
        var position: Vec3
        var rotation: Quat
    }

    struct WorldTransform: Equatable {
        var position: Vec3
        var rotation: Quat
    }

    /// Unit form; a degenerate rotation resolves as
    /// identity (ParentFramePolicy.Quat.rotate already
    /// leaves vectors unchanged for one), never NaN.
    private static func unit(_ q: Quat) -> Quat {
        q.normalized ?? .identity
    }

    /// Hamilton product a * b (applies b, then a),
    /// matching Android parentRot * rot composition.
    private static func multiply(_ a: Quat, _ b: Quat) -> Quat {
        Quat(
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    /// Compose parent-local transforms up the parentId
    /// chain (parentId 0 = root). Stops safely on a
    /// missing parent, a cycle (self-parent included),
    /// or after maxParentDepth hops, keeping whatever
    /// was composed so far -- Android verbatim.
    static func resolve(
        _ prim: Prim, primsByLocalId: [Int64: Prim]
    ) -> WorldTransform {
        var pos = prim.position
        var rot = unit(prim.rotation)
        var cur = prim
        var depth = 0
        var visited: Set<Int64> = [prim.localId]
        while cur.parentId != 0, depth < maxParentDepth {
            guard visited.insert(cur.parentId).inserted,
                  let parent = primsByLocalId[cur.parentId]
            else { break }
            let parentRot = unit(parent.rotation)
            pos = parent.position + parentRot.rotate(pos)
            rot = unit(multiply(parentRot, rot))
            cur = parent
            depth += 1
        }
        return WorldTransform(position: pos, rotation: rot)
    }

    /// Resolve every prim, keyed by localId. A later
    /// duplicate localId wins the lookup table and the
    /// result, as Android's HashMap puts do.
    static func resolveAll(
        _ prims: [Prim]
    ) -> [Int64: WorldTransform] {
        var byLocalId: [Int64: Prim] = [:]
        for prim in prims { byLocalId[prim.localId] = prim }
        var resolved: [Int64: WorldTransform] = [:]
        for prim in prims {
            resolved[prim.localId] = resolve(
                prim, primsByLocalId: byLocalId
            )
        }
        return resolved
    }
}
