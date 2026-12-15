# Mirror cycle 602 — iOS leg

Android range `bb0fb41b..361d97d5` (17 commits, 18 files net):
primary source PR #683 (merge `e05eae6a`, head `da316732`) —
minSdk 26 → 29, pre-Android-10 compatibility shims removed
(notification bubbles, foreground-service type, thermal status,
low-latency Wi-Fi lock, scoped-storage Downloads fallback,
signing-certificate split, ringtone looping, snapshot
RELATIVE_PATH/IS_PENDING), plus `361d97d5` dropping a trailing
blank line in SocialTest (spotless).

That primary is Android platform hygiene with no iOS behaviour
to mirror: `IPHONEOS_DEPLOYMENT_TARGET = 17.0` is already pinned
in `project.pbxproj` and there are no pre-floor availability
shims to retire; raising the iOS floor would be a separate
product decision, not a mirror. So the #776 source-scraping
ratchet fallback was considered — but the range carries one
cross-platform production residue, and that is this leg's
target:

`7f491180` ("Fix post-merge AppLocaleController compile error
and upstream test regressions") adds one line in
`WorldRenderer.patchMovedDrawnTransforms`: when a motion update
lands on an object with no Drawn entry and
`staticInstancePool.updateMemberTransform` reports an actual
transform change, `projectorShadowSceneMotionDirty = true`.
Before it, a moving prim held only as a static-instance-pool
member never invalidated the cached 512×512 projector depth
map; its projected shadow froze until the 30-frame stale
refresh. (The AppLocaleController hunk in the same commit nets
to zero against `bb0fb41b` — already on main via the merge
side — so it is not part of the delta.)

## Landed (iOS parameters)

- `Linkpoint/ProjectorShadowMotionPolicy.swift` — pure
  invalidation/redraw contract: frustum-gated motion marking
  (previous OR new bound sphere in the active projector cone;
  scene vs avatar flags separate), unenumerated-motion marking
  (motion-batch overflow / terrain update), bound-radius floors
  (0.5 m prim, 2.5 m avatar/animesh), projector pose-change
  epsilons (0.01 m origin, 1e-4 direction, 1e-4 frustum
  scalars; photometric fields excluded), and the redraw
  decision (first-active/invalid-target/structural/pose-change
  immediate; motion cadence 3 frames, 6 under moderate load;
  30-frame stale ceiling). Constants and thresholds are
  Android `FilamentRenderPolicy`'s, translated.
- `LinkpointTests/ProjectorShadowMotionPolicyTests.swift` —
  18 XCTest vectors.
- pbxproj registration (C602 ids) and a reachability-allowlist
  entry (wave-3-world-state, beside cycle 576's terrain
  projector shadow policy).

iOS parameters: single-window scene lifecycle — scene-inactive
defers the redraw decision whole and retains dirty state (a
backgrounded scene must not lose an invalidation it never
rendered); Low Power Mode / serious-or-worse thermal / GPU
overload are the moderate-load input (Android Battery Saver /
budget-tier analogue); Filament on Metal over the base
iosArm64/iosSimulatorArm64 XCFramework. No touch/safe-area
surface — a render-pass contract, not UI. macOS untouched
(different parameters, own repo/leg).

## Defect not copied

The `7f491180` call-site line marks dirty unconditionally on
any changed static-pool member — no bound projector required,
no cone test — while `updateMemberTransform` itself already
marks dirty frustum-gated (previous-or-new sphere vs
`activeProjectorFrustum`), as does
`applyTransformAndMarkProjectorShadow` for Drawn objects. The
unconditional line only adds redraws the gated logic
deliberately skipped (and Android likewise clears dirty state
on the projector-inactive branch, which iOS retains instead).
This leg lands the frustum-gated form; unchanged transforms,
no-frustum, and out-of-cone-at-both-poses mark nothing, pinned
by tests.

## Verification

UNVERIFIED-ON-APPLE: no Xcode on this VM; Swift balance via
`vectors.py` import (`swift_balance`) and a Python replica of
the tracker/cadence logic. XCTest runs owed on Xcode/Appetize.

## Gaps / catch-up

- G-602-1: live wiring — the iOS render host does not yet own a
  `Tracker`, feed static-pool/Drawn motion spheres + frustum
  answers into `markMotion`, or drive the offscreen depth pass
  from `shouldRedraw` (depends on the projector shadow pass
  landing live on Metal; cycle 576 G-576 wiring likewise owed).
- G-602-2: Xcode/Appetize compile + XCTest run.
- G-602-3: #776 source-scraping ratchet (merge `e8f0f2a6`)
  remains owed on iOS — not this cycle's target because the
  range carried substantive renderer behaviour; defects to
  avoid when it lands are recorded in the coordinator brief
  (upward re-baseline `aa0a73db`, `--write-allowlist`
  regenerate-to-green, app-test-only + readText/readLines-only
  holes, ceilings never auto-lower).
