// Linkpoint for iOS — flexible-prim update culling/cadence policy
// (mirror cycle 665).
//
// Origin: Android b985a099..e3f0b8d6, PR #1057 core commit
// d3ba73cb "Cull, throttle, and pool buffers for CPU flexible prim
// deformation" — `SharedFlexiblePrimPolicy` + `FlexiScratchBuffers`
// (app/.../world/shared/SharedFlexiblePrimPolicy.kt). The rest of
// that range is Android test-race/lint fixes with no shell surface.
//
// Gap at d1b96a70: iOS has the flexi deformer itself
// (`FlexibleParams.deformFace`, cycle 178) but no gate deciding
// WHETHER a prim deforms this frame, so a Metal renderer wiring
// deformFace directly would bend every flexible prim every frame
// regardless of distance, frustum, governor tier, battery saver, or
// thermal state — exactly the CPU cost Android just removed.
//
// iOS translation (own parameters, never an Android copy):
// - Tier input is the existing `AdaptiveBudgetTier` (cycle 185
//   governor), thermal input is `ThermalHeadroomTier` (cycle 509;
//   only `.throttled` steps cadence down, matching Android
//   ThermalPressure.THROTTLING; `.preThrottle` does not).
// - Frustum input is the existing `FrustumCuller`
//   (cycle 120) and the near-camera guard reuses
//   `SharedSceneCuller.nearGuardDistSq` (8 m) instead of restating
//   the constant, so the two cullers cannot drift.
// - Positions/extents are `CameraVec3` (the shell's Vec3 mirror);
//   the frustum test converts to SIMD3 at the seam, as
//   SharedSceneCuller already does.
// - Numbers are Android's verbatim: 48 m max flexi distance,
//   0.5 m minimum frustum radius, step divisors 1/2/3/4
//   (full/balanced/conserve-or-throttling/battery-saver), and the
//   expanded-radius bend padding formula (softness/tension scale,
//   wind+force per axis, gravity 0.45 z term halved).
// - Staggering is deterministic floor-mod slot == phase, so no
//   per-object state map is kept; negative local ids / frame
//   indices floor-mod exactly like Java Math.floorMod.
//
// Honest lines: pure policy + scratch pool only. Nothing calls it
// yet — the Metal world renderer flexi consumer (deform + vertex
// upload through FlexiScratchBuffers) is the wiring follow-up, not
// claimed here. UNVERIFIED-ON-APPLE: no Xcode on this VM;
// balance/replica checks only, Appetize proof owed (G-665-1).

import Foundation
import simd

/// Render-thread-owned reusable scratch arrays for allocation-free
/// flexible prim deformation and dynamic vertex packing. Each
/// renderer instance must own its own and never share it across
/// threads (Android `FlexiScratchBuffers` contract).
final class FlexiScratchBuffers {
    private(set) var positions: [Float] = []
    private(set) var normals: [Float] = []
    /// min xyz, max xyz of the last packed prim.
    var boundsMinMax: [Float] = [Float](repeating: 0, count: 6)

    func ensureCapacity(vertexCount: Int) {
        let needed = vertexCount * 3
        if positions.count < needed {
            positions = [Float](repeating: 0, count: needed)
            normals = [Float](repeating: 0, count: needed)
        }
    }
}

enum FlexiblePrimUpdatePolicy {
    /// Match Android MAX_FLEXI_DISTANCE_METERS (avatar skin distance).
    static let maxFlexiDistanceMeters: Float = 48
    static let maxFlexiDistanceSq: Float =
        maxFlexiDistanceMeters * maxFlexiDistanceMeters
    /// 8 m near-camera frustum guard, shared with SharedSceneCuller.
    static let nearCameraGuardDistSq: Float = SharedSceneCuller.nearGuardDistSq
    static let minFrustumRadius: Float = 0.5

    static let fullStepDivisor = 1
    static let balancedStepDivisor = 2
    static let conserveStepDivisor = 3
    static let batterySaverStepDivisor = 4

    /// Cadence divisor from governor tier, battery saver, and
    /// thermal tier. Battery saver wins over throttling; both only
    /// ever raise the tier divisor, never lower it.
    static func resolveStepDivisor(
        tier: AdaptiveBudgetTier,
        batterySaverEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal
    ) -> Int {
        let tierDivisor: Int
        switch tier {
        case .full: tierDivisor = fullStepDivisor
        case .balanced: tierDivisor = balancedStepDivisor
        case .conserve: tierDivisor = conserveStepDivisor
        }
        if batterySaverEnabled {
            return max(tierDivisor, batterySaverStepDivisor)
        }
        if thermalTier == .throttled {
            return max(tierDivisor, conserveStepDivisor)
        }
        return tierDivisor
    }

    /// Conservative world-space bounding-sphere radius covering the
    /// prim's rest extents plus maximum possible spine bend, so a
    /// prim bending into the frustum does not pop.
    static func expandedBoundingRadius(
        worldHalfExtents: CameraVec3,
        scale: CameraVec3,
        flex: FlexibleParams
    ) -> Float {
        let baseRadius = worldHalfExtents.length()
        let flexScale = Float(min(max(flex.softness, 0), 3) + 1) * 0.08
            / max(flex.tension, 0.25)
        let absWind = abs(flex.wind)
        let maxBendX = (absWind + abs(flex.force.x)) * flexScale
        let maxBendY = (absWind + abs(flex.force.y)) * flexScale
        let maxBendZ = (abs(flex.gravity) * 0.45 + abs(flex.force.z))
            * flexScale * 0.5
        let maxLocalBend = sqrt(
            maxBendX * maxBendX + maxBendY * maxBendY + maxBendZ * maxBendZ
        )
        let maxScale = max(abs(scale.x), abs(scale.y), abs(scale.z), 0.01)
        return max(baseRadius + maxLocalBend * maxScale, minFrustumRadius)
    }

    /// Deterministic per-object slot staggering across `stepDivisor`
    /// consecutive frames, no per-object state.
    static func shouldStepOnFrame(
        localId: Int64,
        frameIndex: Int64,
        stepDivisor: Int
    ) -> Bool {
        let divisor = Int64(max(stepDivisor, 1))
        if divisor == 1 { return true }
        return floorMod(localId, divisor) == floorMod(frameIndex, divisor)
    }

    /// Whether the flexible prim should deform and upload vertices
    /// this frame: inside max distance, inside the frustum (past
    /// the near-camera guard, bend-expanded radius), and on its
    /// staggered cadence slot.
    static func shouldUpdateFlexiPrim(
        localId: Int64,
        worldCenterPos: CameraVec3,
        worldHalfExtents: CameraVec3,
        scale: CameraVec3,
        flex: FlexibleParams,
        cameraPos: CameraVec3,
        frustumCuller: FrustumCuller?,
        frameIndex: Int64,
        stepDivisor: Int,
        maxDistanceMeters: Float = maxFlexiDistanceMeters
    ) -> Bool {
        let dx = worldCenterPos.x - cameraPos.x
        let dy = worldCenterPos.y - cameraPos.y
        let dz = worldCenterPos.z - cameraPos.z
        let distSq = dx * dx + dy * dy + dz * dz
        if distSq > maxDistanceMeters * maxDistanceMeters { return false }
        if let frustumCuller, distSq > nearCameraGuardDistSq {
            let radius = expandedBoundingRadius(
                worldHalfExtents: worldHalfExtents,
                scale: scale,
                flex: flex
            )
            let center = SIMD3<Float>(
                worldCenterPos.x,
                worldCenterPos.y,
                worldCenterPos.z
            )
            if !frustumCuller.intersectsSphere(center: center, radius: radius) {
                return false
            }
        }
        return shouldStepOnFrame(
            localId: localId,
            frameIndex: frameIndex,
            stepDivisor: stepDivisor
        )
    }

    /// Java Math.floorMod semantics for a positive divisor.
    static func floorMod(_ value: Int64, _ divisor: Int64) -> Int64 {
        let r = value % divisor
        return r >= 0 ? r : r + divisor
    }
}
