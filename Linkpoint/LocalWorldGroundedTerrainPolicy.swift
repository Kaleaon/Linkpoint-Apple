// Mirror cycle 580 — grounded terrain snap for the offline
// planet (Linkpoint Worlds Track B), iOS translation of
// Android PR #588 (merge 507f9c0c, head 7ed78546).
//
// Android bug: LocalWorldSession recomputed grounded from
// altitude after tangent movement, so walking downhill left
// the avatar airborne (gravity dip, lost ground contact) and
// walking uphill clipped into the slope; a jump tap on a
// slope could be swallowed. The fix captures
// wasGrounded = grounded && !fly BEFORE tangent movement,
// projects a grounded walker exactly onto the terrain
// surface (radial velocity zeroed), clamps an underground
// jump start up to the surface before the jump impulse, and
// only marks landing when radial velocity <= 0 and not
// flying -- flying along terrain clamps out of the ground
// but never becomes grounded.
//
// iOS state before this cycle: no LocalWorldSession or
// radial-velocity code existed in this repo (code search
// 0/0 at c50b38da). This policy is the pure radial-step
// contract the iOS local-world session must run after its
// tangent-plane move; terrain height is injected so the
// base heightAt sampler (seeded fBm) stays the one source.
//
// iOS parameters: touch hold-pad / jump-button / fly-toggle
// feed intent booleans (not button events), single-window
// scene ticks at 60/120 Hz (ProMotion), safe-area HUD,
// Double world positions with camera-relative Float only at
// Filament Metal render upload. No macOS code or settings.
//
// Hardening not in Android (documented, semantics kept):
// non-finite dt/position/velocity/height inputs return the
// previous grounded state unsnapped instead of propagating
// NaN into session state.

import Foundation

enum LocalWorldGroundedTerrainPolicy {
    static let walkSpeed = 6.0
    static let flySpeed = 14.0
    static let jumpSpeed = 4.5
    static let gravity = 9.81
    /// Android tick dt clamp: coerceIn(0.0, 0.1).
    static let maxTickSeconds = 0.1
    /// Fly + jump lift factor (FLY_SPEED * 0.6).
    static let flyLiftFactor = 0.6
    /// iOS shell parameters for the controls feeding intent.
    static let minimumTouchTargetPoints = 44.0
    static let supportedTickRatesHz = [60, 120]

    struct Vec3: Equatable {
        var x: Double
        var y: Double
        var z: Double

        static let zero = Vec3(x: 0, y: 0, z: 0)
        static let up = Vec3(x: 0, y: 1, z: 0)

        var length: Double { (x * x + y * y + z * z).squareRoot() }
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

        static func + (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
        }

        static func += (lhs: inout Vec3, rhs: Vec3) {
            lhs.x += rhs.x
            lhs.y += rhs.y
            lhs.z += rhs.z
        }

        static func * (a: Vec3, scale: Double) -> Vec3 {
            Vec3(x: a.x * scale, y: a.y * scale, z: a.z * scale)
        }

        func normalized(fallback: Vec3) -> Vec3 {
            let len = length
            guard len > 1e-12, len.isFinite else { return fallback }
            return Vec3(x: x / len, y: y / len, z: z / len)
        }
    }

    struct State: Equatable {
        var position: Vec3
        var radialVelocity: Double
        var grounded: Bool
    }

    /// Captured before tangent movement (PR #588): flying
    /// cancels groundedness for the whole tick, so toggling
    /// fly on a slope never snaps the avatar to terrain.
    static func wasGrounded(previousGrounded: Bool, fly: Bool) -> Bool {
        previousGrounded && !fly
    }

    /// Radial dynamics for one tick, after the caller's
    /// tangent-plane move. `heightAt` receives a unit
    /// direction and returns terrain height above
    /// `planetRadius` (the base sampler contract).
    /// A zero (or negative) dt is a no-op: the caller must
    /// not tangent-move on such a tick either.
    static func radialStep(
        positionAfterTangentMove position: Vec3,
        previousGrounded: Bool,
        previousRadialVelocity: Double,
        jump: Bool,
        fly: Bool,
        dtSeconds: Double,
        planetRadius: Double,
        heightAt: (Vec3) -> Double
    ) -> State {
        let unchanged = State(
            position: position,
            radialVelocity: previousRadialVelocity.isFinite
                ? previousRadialVelocity : 0,
            grounded: previousGrounded
        )
        guard dtSeconds.isFinite, planetRadius.isFinite,
              planetRadius > 0, position.isFinite,
              previousRadialVelocity.isFinite
        else { return unchanged }
        let dt = min(max(dtSeconds, 0), maxTickSeconds)
        guard dt > 0 else { return unchanged }

        var pos = position
        let groundedBefore = wasGrounded(
            previousGrounded: previousGrounded, fly: fly
        )
        var radialVel = previousRadialVelocity
        let posDir = pos.normalized(fallback: .up)
        let groundHeight = heightAt(posDir)
        guard groundHeight.isFinite else { return unchanged }
        let groundR = planetRadius + groundHeight
        var grounded = groundedBefore
        if fly {
            radialVel = jump ? flySpeed * flyLiftFactor : 0
            grounded = false
        } else if groundedBefore && jump {
            // Clamp an underground (uphill) start up to the
            // surface before the impulse, so the jump tap
            // leaves from terrain, not from inside it.
            if pos.length < groundR {
                pos = posDir * groundR
            }
            radialVel = jumpSpeed
            grounded = false
        } else if groundedBefore {
            // Snap: grounded walkers stay exactly on the
            // surface across uphill and downhill slopes.
            pos = posDir * groundR
            radialVel = 0
            grounded = true
        }
        if !fly && !grounded {
            // Gravity applies the same tick as the jump
            // impulse (Android order, PR #588).
            radialVel -= gravity * dt
        }
        if !grounded {
            let upNow = pos.normalized(fallback: .up)
            pos += upNow * (radialVel * dt)
            let newDir = pos.normalized(fallback: .up)
            let newHeight = heightAt(newDir)
            guard newHeight.isFinite else {
                return State(
                    position: pos, radialVelocity: radialVel,
                    grounded: false
                )
            }
            let newGroundR = planetRadius + newHeight
            if pos.length <= newGroundR {
                // Clamp out of the terrain always; land only
                // when falling (or level) and not flying, so
                // rising through a slope and flying along
                // terrain never set grounded.
                pos = newDir * newGroundR
                if radialVel <= 0 && !fly {
                    radialVel = 0
                    grounded = true
                }
            }
        }
        return State(
            position: pos, radialVelocity: radialVel,
            grounded: grounded
        )
    }

    /// Scene ticks run only while the single window scene is
    /// active; backgrounding pauses the local world instead
    /// of accumulating a giant dt (the 0.1 s clamp is the
    /// second guard).
    static func sceneTickAllowed(isSceneActive: Bool) -> Bool {
        isSceneActive
    }
}
