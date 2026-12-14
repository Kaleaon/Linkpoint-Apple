# Mirror cycle 580 — iOS leg

Target: Android PR #588 "Snap grounded avatars to terrain
surface in LocalWorldSession" (merge
507f9c0cebccc34ea9416048a25e18035087dbd9, head
7ed78546dc9a86e44a4f2836eb4a6fa85bb6da49, 2f +176/-24,
read exactly via PAT compare).

## Audit (Apple head c50b38da)
No LocalWorldSession or radial-velocity code existed
(code search LocalWorldSession 0, radialVelocity 0);
heightAt only in WorldRenderEngine. Nothing to patch in
place — the contract lands as a new policy file.

## Gap filled (iOS parameters)
LocalWorldGroundedTerrainPolicy.radialStep, exact PR #588
semantics after the caller's tangent move:
- wasGrounded = previousGrounded && !fly, captured first.
- Grounded, no jump/fly: project position onto groundR
  (planetRadius + heightAt(direction)), radialVel = 0,
  grounded = true — uphill and downhill alike.
- Grounded + jump: clamp pos up to groundR first if
  underground, radialVel = JUMP_SPEED (4.5), grounded =
  false; gravity (9.81) then applies the same tick.
- Fly: radialVel = jump ? FLY_SPEED*0.6 (8.4) : 0,
  grounded = false, no gravity, no snap.
- Airborne: radial move, clamp pos >= newGroundR, land
  (grounded, vel 0) only when radialVel <= 0 && !fly —
  rising through a slope and flying along terrain clamp
  out but never ground.
- Constants walk 6 / fly 14 / jump 4.5 / gravity 9.81,
  dt clamp 0...0.1, Double positions, height sampler
  injected (base seeded fBm stays the one source).
- iOS: touch hold-pad jump/fly intent, 44pt targets,
  single-window scene-active ticks at 60/120 Hz, safe
  areas, Filament Metal camera-relative Float at render
  upload only. No macOS code/settings copied.

## Hardening (documented, semantics kept)
Non-finite dt/position/velocity/height returns the
previous grounded state unsnapped instead of propagating
NaN (Android coerceIn lets NaN through). Formatting-only
Android churn in the PR not mirrored.

## Verification
swift_balance ([],0) on policy + tests (vectors.py
import, targeted); python replica of radial step + slope
walks at 60/120 FPS, jump taps, fly-off landing, and
fly-along-terrain PASS. UNVERIFIED-ON-APPLE (no Xcode);
Appetize owed.

## Catch-ups
- G-580-1 live wiring: iOS LocalWorldSession (tangent move,
  parallel transport, base heightAt sampler) runs
  radialStep per scene tick; touch pad/jump/fly intent and
  grounded state feed HUD/animation.
- G-580-2 Xcode/Appetize verdict on this head.
