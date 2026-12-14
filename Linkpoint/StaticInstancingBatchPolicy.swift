import Foundation

// Mirror cycle 589 (iOS): instanced batch bounds +
// kinematic exclusion.
//
// Origin: Android PR #694, merge
// a2f1efe7149e00546c1c610d25060eacbe4dd732, head
// 88bcb89f "Refresh instanced batch bounds and exclude
// kinematic prims" (WorldRenderer.kt +115/-49, tests
// +89). macOS landed the same contract in cycle 588
// (640b21ce); iOS was owed it and takes it here as an
// explicit convergence target. Merged upstream, not
// shipped in a release verified here.
//
// Contract mirrored:
// - A prim with any non-zero kinematics (velocity,
//   acceleration, or angular velocity) is NOT eligible
//   for static hardware instancing, on top of the
//   existing exclusions (avatar / non-prim, owner-avatar
//   or attach root, flexible, animesh, water-hidden,
//   enabled texture animation, media faces).
// - Each batch member carries a bound radius
//   sqrt((sx*hx)^2 + (sy*hy)^2 + (sz*hz)^2), floored
//   at 0.05, from absolute scale and the shared local
//   half extents (rotation-invariant, conservative).
// - The batch axis-aligned bounding box is the union
//   of member spheres (position +/- radius), centre +
//   half extents, half extents floored at 0.05.
// - When a reused batch's member transforms change, or
//   a member transform updates in place, the union box
//   is recomputed and re-applied and shadow-scene
//   motion is marked dirty; if the renderable is not
//   ready yet the refresh stays pending (boundsDirty)
//   instead of being dropped.
//
// iOS audit at 293a44b2: no static-instancing policy
// file under Linkpoint/. Credited, not duplicated:
// FilamentRenderPolicy, FilamentWorldPipeline,
// FilamentMetalRenderEngine (Filament on Metal over the
// base iosArm64 / iosSimulatorArm64 XCFramework).
// Batch partitioning (min 2 / max 64) predates #694
// and is not re-landed.
//
// iOS parameters (translation, not copy — the macOS
// per-window pool does not apply here): touch,
// single-window. The one scene owns the one batch
// pool; rotation, safe-area insets, size-class and
// Split View resizes change the frustum/viewport only
// and never invalidate a world-space union box. Touch
// picking must test member spheres, never the union
// box — a tap between two batched prims must not hit
// empty space inside their shared box. Strict
// lifecycle: a pending boundsDirty refresh survives
// backgrounding (the renderable may be torn down while
// suspended) and is applied before the first
// foreground frame, never dropped and never applied
// to a dead renderable. Thermal pressure may stop
// forming new batches, but it never weakens the
// eligibility or bounds rules for existing ones. No
// entitlement is claimed by this policy; the same
// vectors govern device and simulator slices.
//
// Defects not copied:
// - Android eligibility is only re-checked when batches
//   re-form; a prim that gains kinematics while already
//   batched keeps updating inside the batch until the
//   next re-partition. Here a kinematics onset on a
//   batched member decides evict-to-singleton at once.
// - Android bound math propagates NaN (scale, position,
//   or radius) into a NaN union box, which silently
//   breaks culling. Here non-finite inputs yield no
//   box (caller disables culling / rebuilds), and
//   empty or count-mismatched inputs are rejected
//   instead of throwing / indexing past the arrays.
// - Non-finite kinematics count as moving (excluded),
//   never as static. UNVERIFIED-ON-APPLE.

enum StaticInstancingBatchPolicy {
    static let minInstancesPerBatch = 2
    static let maxInstancesPerBatch = 64
    static let minimumBound: Float = 0.05

    struct Vec: Equatable, Sendable {
        var x: Float
        var y: Float
        var z: Float
        static let zero = Vec(x: 0, y: 0, z: 0)
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
        var hasNonZeroComponent: Bool {
            !isFinite || x != 0 || y != 0 || z != 0
        }
    }

    struct Candidate: Equatable, Sendable {
        var isAvatar = false
        var isPrim = true
        var hasOwnerAvatar = false
        var hasAttachRoot = false
        var isFlexible = false
        var isAnimesh = false
        var velocity = Vec.zero
        var acceleration = Vec.zero
        var angularVelocity = Vec.zero
        var isWaterHidden = false
        var textureAnimEnabled = false
        var hasMediaTexture = false
    }

    static func hasNonZeroKinematics(_ c: Candidate) -> Bool {
        c.velocity.hasNonZeroComponent
            || c.acceleration.hasNonZeroComponent
            || c.angularVelocity.hasNonZeroComponent
    }

    static func isEligible(_ c: Candidate) -> Bool {
        if c.isAvatar || !c.isPrim { return false }
        if c.hasOwnerAvatar || c.hasAttachRoot { return false }
        if c.isFlexible || c.isAnimesh { return false }
        if hasNonZeroKinematics(c) { return false }
        if c.isWaterHidden { return false }
        if c.textureAnimEnabled { return false }
        if c.hasMediaTexture { return false }
        return true
    }

    /// nil when any input is non-finite (no safe radius).
    static func boundRadius(scale: Vec, localHalfExtents: Vec) -> Float? {
        guard scale.isFinite, localHalfExtents.isFinite else { return nil }
        let hx = abs(scale.x) * abs(localHalfExtents.x)
        let hy = abs(scale.y) * abs(localHalfExtents.y)
        let hz = abs(scale.z) * abs(localHalfExtents.z)
        let r = (hx * hx + hy * hy + hz * hz).squareRoot()
        guard r.isFinite else { return nil }
        return max(r, minimumBound)
    }

    struct UnionBounds: Equatable, Sendable {
        var center: Vec
        var halfExtents: Vec
    }

    /// nil for empty/mismatched/non-finite input: the
    /// caller must not apply a box (disable culling or
    /// rebuild) rather than cull against NaN.
    static func unionBounds(positions: [Vec], radii: [Float]) -> UnionBounds? {
        guard !positions.isEmpty, positions.count == radii.count else {
            return nil
        }
        var lo = Vec(x: .greatestFiniteMagnitude,
                     y: .greatestFiniteMagnitude,
                     z: .greatestFiniteMagnitude)
        var hi = Vec(x: -.greatestFiniteMagnitude,
                     y: -.greatestFiniteMagnitude,
                     z: -.greatestFiniteMagnitude)
        for (p, r) in zip(positions, radii) {
            guard p.isFinite, r.isFinite, r >= 0 else { return nil }
            lo.x = min(lo.x, p.x - r)
            lo.y = min(lo.y, p.y - r)
            lo.z = min(lo.z, p.z - r)
            hi.x = max(hi.x, p.x + r)
            hi.y = max(hi.y, p.y + r)
            hi.z = max(hi.z, p.z + r)
        }
        let center = Vec(x: (lo.x + hi.x) * 0.5,
                         y: (lo.y + hi.y) * 0.5,
                         z: (lo.z + hi.z) * 0.5)
        let half = Vec(x: max((hi.x - lo.x) * 0.5, minimumBound),
                       y: max((hi.y - lo.y) * 0.5, minimumBound),
                       z: max((hi.z - lo.z) * 0.5, minimumBound))
        guard center.isFinite, half.isFinite else { return nil }
        return UnionBounds(center: center, halfExtents: half)
    }

    enum BoundsRefresh: Equatable, Sendable {
        case none
        case refreshNow
        case deferredUntilRenderableReady
    }

    /// Reused-batch sync: refresh when transforms changed
    /// or a previous refresh is still pending; a missing
    /// renderable defers, never drops, the refresh.
    static func boundsRefresh(transformsChanged: Bool,
                              boundsDirty: Bool,
                              renderableReady: Bool) -> BoundsRefresh {
        guard transformsChanged || boundsDirty else { return .none }
        return renderableReady ? .refreshNow
            : .deferredUntilRenderableReady
    }

    enum MemberUpdate: Equatable, Sendable {
        case unchanged
        case refreshBounds
        case deferredUntilRenderableReady
        case evictToSingleton
    }

    /// In-place member update. Kinematics onset evicts
    /// immediately (Android waits for re-partition);
    /// otherwise a changed transform refreshes bounds,
    /// deferred while the renderable is not ready.
    static func memberUpdate(hasNonZeroKinematics: Bool,
                             transformChanged: Bool,
                             renderableReady: Bool) -> MemberUpdate {
        if hasNonZeroKinematics { return .evictToSingleton }
        guard transformChanged else { return .unchanged }
        return renderableReady ? .refreshBounds
            : .deferredUntilRenderableReady
    }

    /// Any applied member motion dirties shadow-scene
    /// motion (projector shadows re-render).
    static func shadowMotionDirty(transformsChanged: Bool,
                                  memberMoved: Bool) -> Bool {
        transformsChanged || memberMoved
    }

    // MARK: - iOS parameters

    /// Single-window: exactly one batch pool, owned by
    /// the one scene. There is no per-window pool to
    /// keep in sync (that is the macOS parameter).
    static let batchPoolCount = 1

    /// Rotation / safe-area / size-class / Split View
    /// resizes change frustum and viewport only; union
    /// bounds are world-space and stay valid.
    static let viewportChangeInvalidatesBounds = false

    /// Touch picking tests member spheres. The union
    /// box is a culling volume, never a hit target.
    static let touchPickUsesUnionBounds = false
    static let touchPickUsesMemberSpheres = true

    enum LifecycleRefresh: Equatable, Sendable {
        case none
        /// Suspended with a refresh pending: keep
        /// boundsDirty, touch no renderable.
        case persistDirtyWhileBackgrounded
        /// Foregrounding with a refresh pending: apply
        /// before the first frame is presented.
        case refreshBeforeFirstForegroundFrame
    }

    static func lifecycleRefresh(boundsDirty: Bool,
                                 isForeground: Bool) -> LifecycleRefresh {
        guard boundsDirty else { return .none }
        return isForeground
            ? .refreshBeforeFirstForegroundFrame
            : .persistDirtyWhileBackgrounded
    }

    enum ThermalState: Equatable, Sendable {
        case nominal
        case fair
        case serious
        case critical
    }

    /// Thermal pressure stops forming NEW batches; it
    /// never relaxes eligibility, bounds, or eviction
    /// for batches that already exist.
    static func mayFormNewBatch(thermal: ThermalState) -> Bool {
        thermal == .nominal || thermal == .fair
    }

    /// No entitlement is claimed by instancing policy.
    static let claimsEntitlement = false
}
