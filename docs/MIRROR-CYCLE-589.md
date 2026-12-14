# Mirror cycle 589 (iOS) — instanced batch bounds + kinematic exclusion

Android PR #694, merge `a2f1efe7149e00546c1c610d25060eacbe4dd732`
(head `88bcb89f`, `WorldRenderer.kt` +115/-49, tests +89):
prims with non-zero velocity/acceleration/angular velocity are
excluded from static hardware instancing; each member carries a
bound radius (absolute scale x shared local half extents, floored
0.05); the batch AABB is the union of member spheres (half
extents floored 0.05); changed member transforms recompute and
re-apply the union box and dirty shadow-scene motion, deferred
as `boundsDirty` while the renderable is not ready. macOS landed
the same contract in cycle 588 (`640b21ce`); iOS was owed it.

iOS audit at `293a44b2`: no static-instancing policy under
`Linkpoint/`. Credited: `FilamentRenderPolicy`,
`FilamentWorldPipeline`, `FilamentMetalRenderEngine` (Filament
on Metal, base iosArm64/iosSimulatorArm64 XCFramework).

Landed: `StaticInstancingBatchPolicy` + 14 XCTest + pbxproj
C589 + reachability allowlist. iOS translation (not a macOS
copy): one batch pool for the single window/scene — no
per-window pool; rotation/safe-area/size-class/Split View
changes alter frustum only, never invalidate world-space bounds;
touch picking tests member spheres, never the union box; a
pending bounds refresh survives backgrounding and applies before
the first foreground frame; thermal serious/critical stops
forming new batches without weakening eligibility/bounds rules;
no entitlement claimed.

Defects not copied: kinematics onset evicts immediately
(Android waits for re-partition); non-finite or count-mismatched
bounds inputs yield no box (Android propagates a NaN box /
throws); non-finite kinematics count as moving.

UNVERIFIED-ON-APPLE (no Xcode here); Appetize verdict owed.

Catch-up:
- G-589-1 live wiring: world pipeline consumes eligibility,
  bound radius, union box, refresh/eviction and lifecycle
  decisions when forming/applying Filament instanced batches.
- G-589-2 Xcode/Appetize verdict.
- Queued: Android #695/#696, #656/#657/#659/#613/#619,
  earlier queues.
