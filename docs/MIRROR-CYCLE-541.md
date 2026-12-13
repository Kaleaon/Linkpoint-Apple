# Mirror cycle 541 — iOS leg (PR #341 parent-frame handling)

Origin: Android PR #341 "Fix parent-frame handling across
SceneStore, CameraRig, and ViewerSession" (merge 1adc38c3,
head dd4f72c0, base fea8865c, 9f +386/-81), read exactly via
gh.py. Fall-through PR #385/#384 not needed.

Apple head before this leg: b37507f8 = Apple-loop s1196
record-fill (docs only, cycle-540 Appetize SUCCESS, parent
aa1904f7) — identified, not duplicated; this leg lands on top.

Credited prior iOS coverage: SceneDirtyMotionPolicy /
RendererSceneResidualPolicy / SharedSceneCuller (worldTransform
composition in shell), CameraRigCouplingPolicy. Code search on
main b37507f8: sitFrame / ParentFrame /
resolveAvatarWorldPosition / hasActiveLocalKinematics total 0.

Landed: `ParentFramePolicy` + 12 XCTest + pbxproj C541 + this
doc. Semantics: (1) local-frame kinematics gating — linear
root-only, angular root-or-non-avatar-child, eps^2 1e-6 strict,
so seated avatars do not double-extrapolate echoed vehicle
motion while child prims keep local spin; (2) avatar world
position = scene-composed, coarse radar fallback, nil refuses
— one resolution for teleport/follow/distance; (3) sit-camera
seat frame pushed per frame before pose resolve, offsets
rotated by seat frame anchored at seat origin, clear/forced
mouselook drop offsets+frame, zero at-offset looks at head,
stereo derives from mono pose in host. iOS translation: pure
value-type policy for single-window touch shell; backgrounding
drops the stale seat frame (offsets kept) and the first
foreground frame must re-push it. No Android/macOS shell copied.

Origin defects recorded, not copied: coarse teleport z clamp
dropped by #341 (restored, coarse source only); partial
origin-without-rotation frame stored as-is (here atomic,
degenerate/non-finite refused, previous frame kept, quaternion
normalised); composed NaN position returned as authoritative
(here non-finite falls back to coarse); non-finite kinematics
counted active by squared magnitude (here inactive).

Catch-up: G-541-1 live wiring (SceneStore extrapolation gate,
session resolveAvatarWorldPosition consumers, renderer
updateSitFrame-before-resolve + scenePhase frame drop);
G-541-2 Xcode/Appetize verdict: run 49144173794 on
23ecb040 failed step 8, sole error this test's epsilon
golden (Float(0.001)^2 > Float(1e-6) in Float32; the
double-precision replica missed it) — golden corrected
by Apple session s1197, policy unchanged, re-verdict
owed on the fix head. Policy only, UNVERIFIED-ON-APPLE.
