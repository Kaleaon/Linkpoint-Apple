# Screen-space refraction — iOS parity spec (mirror cycle 118)

Target: Linkpoint-Android trunk commit `11b5e5d2` ("feat(water):
screen-space refraction — water.mat samples the RefractionPass
texture (R/D/P)", parent `9ec76b87`, tree `1d34a3b9`,
committed 2026-12-04T00:52:51Z = 18:52:51 CST) — the shader
half the cycle-117 render-target scaffold was built for, and
that spec's named next chunk; Joe's 17:39 directive point 2
says keep the water improvements going.

Trunk source, SHA-verified by recomputing the git blob hash of
the fetched content (all 8 recomputed SHAs match the commit JSON;
the compare `9ec76b87...11b5e5d2` is exactly 1 commit, 9 files
+422/−23):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `materials/water.mat` | `5570e66d…` | 27,281 | +64/−1 |
| `app/.../world/WaterPrimRenderer.kt` | `3148b86f…` | 33,284 | +64/−1 |
| `app/.../world/EnvironmentRenderer.kt` | `b150854e…` | 49,325 | +57/−0 |
| `app/.../world/WorldRenderer.kt` | `69e63ee2…` | 144,562 | +11/−0 |
| `app/src/test/.../WaterRefractionMaterialTest.kt` (NEW) | `df332104…` | 10,823 | +195, 11 @Test |
| `core/.../scene/WaterPrimRefraction.kt` | `5504fd3a…` | 4,810 | +16/−17 |
| `core/.../scene/WaterPrimRender.kt` | `3e8e7061…` | 26,281 | +5/−4 |
| `core/src/test/.../WaterPrimRefractionTest.kt` | `61c94cd6…` | 4,574 | +10 |

Plus `app/.../assets/materials/water.filamat` (recompiled with
matc 1.81 — a binary; its blob is taken from the commit JSON,
not recomputed from fetched bytes). Tests on the trunk: 11/11
`WaterRefractionMaterialTest` + 11/11 `WaterPrimRefractionTest`
(with the new IOR-below-water eta test); trunk verification
`verify-plan.sh` scoped ALL RUNS OK (176 core + 61 material
tests) + WORLD COMPILE OK.

iOS landing: `Linkpoint/WaterRefractionBind.swift` (NEW — the
identity-gated bind resolver, cubemap-resolver shape),
`Linkpoint/WaterPrimRefraction.swift` (eye-side-aware eta),
`Linkpoint/WaterPrimRenderer.swift` (prim-water
`bindRefractionMap` + per-sync R/D/P uniforms),
`Linkpoint/SessionBridge.swift` (prim + region-water feed
points), `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
(new file wired, live max `...60237`).

Cycle 119 adds the per-eye passes (below): NEW
`Linkpoint/RefractionPerEye.swift`, `RefractionPass.swift`
header updated (the mono-only note now points at the
per-eye piece), pbxproj live max `...60239`.

## F118 — findings (trunk rule, pinned from the fetched blobs)

- F118.1 **The uniform contract, verbatim.** water.mat
  declares `uRefractionMap` (sampler2d, sampler binding 4
  in the recompiled filamat), `uUseRefraction` (float,
  default 0.0), `uRefractionOffset` (0.0), `uRefractionEta`
  (0.0), `uRefractionDispersion` (0.0), `uRefractionDepth`
  (1.0). The fragment reads them only while
  `uUseRefraction > 0.5`.
- F118.2 **The screen sample, verbatim.** The fragment's
  screen UV is `getNormalizedViewportCoord().xy` (the
  builtin returns a vec3 in this Filament version), so the
  sample is the scene behind the surface at that point.
  SIMPLE mode offsets by `normal.xy * offset`; IOR mode
  refracts the view ray by Snell's law (`refract(-viewDir,
  normal, eta)`) and offsets by the refracted ray's xy,
  falling back to the wave normal on total internal
  reflection (`refract` returns the zero vector —
  `dot(refr, refr) > 0.0001` gate). Dispersion samples
  the three channels at the resolver's spread (1 + P, 1,
  1 − P), so P = 0 samples all channels together and P = 1
  spreads red and blue around green.
- F118.3 **The depth fog, verbatim.** The sample is the
  scene WITHOUT water fog, so it is fogged toward the
  analytic tint by `1 − exp(−fogDensity * 0.6 * D)` — the
  same exponential shape and the same 0.6 fog-path constant
  as the opacity term, with the resolved depth D in place
  of the view-path length. Murky water (or a deep D) keeps
  the analytic tint; clear shallow water shows the scene.
  Caustics still modulate the sampled colour;
  fresnel/glint/opacity unchanged.
- F118.4 **The 0-until-first-bind guard, verbatim.**
  `uUseRefraction` stays 0 until the first bind lands, so
  unbound water renders exactly as before. Both trunk
  renderers initialise the sampler to the white
  placeholder + flag 0 at build, and the bind flips the
  flag only on a real bind/unbind — never per sync.
- F118.5 **The bind policy, verbatim.** Both
  `bindRefractionMap` implementations are identity-gated
  on the texture object (same pattern as the cubemap bind):
  same identity → no-op; a real texture → bind it + flag
  1; null after a real texture → white placeholder + flag
  0. Prim water applies the bind to every live instance
  AND to each prim created later (the create path resolves
  against the applied state); the region water is a single
  instance. The trunk wires both binds in
  `WorldRenderer.syncEnvironment`, beside the cubemap bind,
  on the RefractionPass texture (null before the first
  resize).
- F118.6 **The per-sync plan, verbatim.** The R/D/P
  uniforms resolve per sync from the prim's own keys
  (`WaterPrimRefraction.resolve`, called from
  `updateUniforms`): offset scale a above / b below the
  surface, eta, dispersion P, depth D. The shader only
  reads them while `uUseRefraction` is 1. The underwater
  variant has no surface to refract through and does not
  consume R/D/P.
- F118.7 **Eye-side-aware eta (NEW this commit).** IOR
  mode eta is now `1/1.33` above the surface (air-to-water)
  and `1.33` below it (water-to-air) — the cycle-112
  resolver carried 1/1.33 on both sides. Pinned by the
  trunk's new test `iorEtaInvertsBelowWater`. The eye side
  is `camera[2] < waterLevel` on both the region and prim
  paths.
- F118.8 **The trunk's test names (11, all passing).**
  `refractionUniformsDeclared`,
  `refractionSampleUsesScreenUv`,
  `simpleModeOffsetsByWaveNormal`,
  `iorModeRefractsViewRay`, `dispersionSpreadsChannels`,
  `depthFogsSampleTowardAnalyticTint`,
  `refractionBlockOrdering`,
  `useRefractionReadInExactlyOnePlace`,
  `primRendererBindsAndResolvesRefraction`,
  `regionRendererBindsAndResolvesRefraction`,
  `worldRendererBindsRefractionTextureToBothWaters`.
- F118.9 **The brief's numbers verified correct.**
  9 files +422/−23, parent exactly `9ec76b87`, tree
  `1d34a3b9`; all eight text blobs recomputed and matching.
- F118.10 **Known unverified points, CARRIED (not fixed
  silently).** From the .mat comment: (a) possible double
  tone-mapping of the sample (the refraction View may
  tone-map its target, so the sample would be
  double-tone-mapped through the main view); (b) the
  transparent-blend ghost at low opacity (the blend still
  composites the live framebuffer behind the surface under
  the sampled colour); (c) stereo samples the last
  mono-pass texture (no per-eye pass yet) — CLOSED by
  cycle 119 (F119.1–F119.8 below); (a) and (b) stay open.

## Divergences (D118, recorded not papered over)

- **D118.1** — No Filament types on iOS: bind seam with
  opaque `AnyObject` handles; the per-instance flag rides
  in `WaterPrimDrawUniforms.useRefraction`.
- **D118.2** — No water.mat / underwater.mat on iOS yet
  (D93.2, unchanged): the uniform contract + bind + plan
  land as pure model + command seam, and no shader
  consumes them on this platform. The .mat fragment
  (F118.2–F118.3) is pinned here as the contract the
  material must satisfy when it lands.
- **D118.3** — Region-water bind is applied state on the
  bridge (`SessionBridge.syncRegionWaterRefractionMap`),
  not attached to a renderer — no iOS region-water entity
  yet (D117.3, unchanged). Same pattern as the
  region-water cubemap bind (cycle 93).
- **D118.4** — The feed point is the world view's pass
  hook (O118.5), NOT the 1 Hz environment sync: the pass
  texture changes on resize, not on the environment
  cadence. The bridge methods exist; the view calls them
  when it lands.
- **D118.5** — The bind resolver is a second file
  (`WaterRefractionBind.swift`) with the cubemap
  resolver's shape, not a reuse of it: the trunk's two
  binds are the same policy on different uniforms, and
  the two resolvers read alike on purpose.
- **D118.6** — The `uUseRefraction` guard on iOS is the
  `useRefraction` flag (false until the first bind) plus
  the per-sync plan resolving unconditionally — the
  shader-side `> 0.5` read is the material's duty when
  it lands.

## Open items (O118)

- **O118.1** — water.mat / underwater.mat on iOS (the
  material that consumes the contract; D118.2).
- **O118.2** — Region-water renderer on iOS (takes the
  applied refraction bind when it lands; D118.3).
- **O118.3** — The three known-unverified points
  (F118.10): double tone-mapping, blend ghost stay open;
  stereo mono texture CLOSED by cycle 119.
- **O118.4** — Per-eye refraction pass (trunk
  follow-up; O117.5 carried) — CLOSED by cycle 119
  (F119.1–F119.8, vectors C21–C35).
- **O118.5** — World-view pass-hook wiring: the view
  calls `syncWaterPrimRefractionMap` /
  `syncRegionWaterRefractionMap` on retarget (D118.4).
- **O118.6** — First Xcode build + live leg (Apple proof
  pending; O117.6 carried).
- **O118.7** — O117.1–O117.8 (carried, with O117.1
  closed by this cycle — the shader-consumption chunk
  has landed on the trunk and is mirrored here; O117.7
  closed by F118.7); O116.1–O116.8; O115.1–O115.5;
  O112.1–O112.6; O111.1–O111.6; O110.1–O110.5;
  O105.1–O105.6; O104.1–O104.5; O97.1–O97.6; O96.1–
  O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7;
  O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Test vectors C1–C20

Model mirrors (transliterated trunk tests, run as Python
in vectors.py R35) + source checks against the Swift
sources:

- C1 — Same texture identity → no change (incl.
  null-to-null).
- C2 — Real texture → changed, texture bound,
  `useRefraction` true.
- C3 — Null after a real texture → changed, placeholder,
  `useRefraction` false.
- C4 — Fresh instance, texture already bound → takes it
  at once.
- C5 — Fresh instance, nothing bound → stays on the
  placeholder defaults.
- C6 — IOR eta above water is 1/1.33.
- C7 — IOR eta below water is 1.33 (the new trunk test).
- C8 — SIMPLE eta is nil on both sides.
- C9 — Offset scale is a above / b below, clamped 0–3.
- C10 — Depth D defaults 1.0, clamped 0.1–50.
- C11 — Dispersion P clamped 0–1; channel scales
  (1 + P, 1, 1 − P).
- C12 — `WaterRefractionBind.swift` carries the struct +
  resolver + identity gate.
- C13 — `WaterPrimRefraction.swift` carries the
  eye-side-aware eta ternary.
- C14 — `WaterPrimRenderer.swift` carries
  `appliedRefractionMap` + `bindRefractionMap` +
  `useRefraction` + the four per-sync refraction uniforms
  + the per-sync plan resolution.
- C15 — `SessionBridge.swift` carries both feed points +
  the region-water applied state + the
  `clearEnvironmentState` reset.
- C16 — pbxproj wires the new file (`...60236` build /
  `...60237` ref; live max `...60237`).
- C17 — `uUseRefraction` 0-until-first-bind guard:
  `useRefraction` false by default, flips only on a real
  bind/unbind.
- C18 — Region-water bind is bridge applied state only
  (no renderer yet).
- C19 — The three known-unverified points are carried in
  this doc (F118.10).
- C20 — No Filament entity / no water.mat on iOS yet —
  shader consumption is contract-only (D118.2).

## Cycle 119 — per-eye refraction passes

Target: Linkpoint-Android trunk commit `e5839404`
("feat(water): per-eye refraction pass for the
stereoscopic preview", parent `11b5e5d2`, tree
`f368666b`, committed 2026-12-04T01:48:08Z = 19:48:08
CST Dec 3) — the follow-up that closes the cycle-118
known-unverified point "stereo samples the last
mono-pass texture".

Trunk source, SHA-verified by recomputing the git blob
hash of the fetched content (all 3 recomputed SHAs match
the commit JSON; the compare `11b5e5d2...e5839404` is
exactly 1 commit, 3 files +88/−18):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `app/.../world/RefractionPass.kt` | `887c04e0…` | 5,157 | +8/−7 |
| `app/.../world/WorldRenderer.kt` | `5baee35d…` | 148,701 | +77/−9 |
| `materials/water.mat` | `7c2c0a51…` | 27,342 | +3/−2 |

No new unit test on the trunk for this wiring
(frame-loop wiring, compile-verified only); trunk
verification `verify-plan.sh` scoped ALL RUNS OK (176
core + 61 material tests) + WORLD COMPILE OK.

iOS landing: `Linkpoint/RefractionPerEye.swift` (NEW —
the per-eye contract + bind wiring),
`Linkpoint/RefractionPass.swift` (header updated),
`Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (new
file wired, live max `...60239`).

## F119 — findings (trunk rule, pinned from the fetched blobs)

- F119.1 **Two more passes, same class.** WorldRenderer
  owns `refractionPassLeft` + `refractionPassRight` —
  plain `RefractionPass(engine, scene, camera)` instances
  sharing the mono pass's scene and camera. The pass
  reads whatever pose the shared camera holds when it
  renders, so each eye's pass renders from its eye's
  pose; no new pass class, no per-eye shader.
- F119.2 **The eye-viewport split, verbatim.**
  surfaceChanged resizes left to (width/2, height) and
  right to (width − width/2, height) — integer division,
  the odd pixel to the right eye, so the halves tile the
  full width exactly. RefractionPass halves internally,
  so each eye target is half its eye viewport (a
  375-wide viewport gives a 93-wide left target and a
  94-wide right one at 812 high: 406). The mono resize
  runs first, then left, then right.
- F119.3 **The stereo branch order, verbatim.** Per eye,
  in order: eye viewport, lookAt the eye pose, render
  that eye's pass, bind that eye's texture, render the
  main view. The camera is projected with the stereo
  aspect (halfW / height) once, before the left eye. The
  binds land after update() and before each main render,
  so they win over the ~1/s mono bind syncEnvironment
  applies for that frame.
- F119.4 **Null eye texture leaves the bind alone.**
  The trunk binds with `texture?.let { ... }` — a null
  eye texture (pass not yet resized) does NOT call the
  binder, so refraction is never switched off for that
  eye. The passes are resized in the same surfaceChanged
  as the mono pass, so in practice they are ready
  whenever the mono pass is.
- F119.5 **Leaving stereo restores the mono texture.**
  The mono branch binds `refractionPass.texture`
  immediately when `lastStereoApplied` is set — the
  water materials still hold the right-eye texture
  otherwise — instead of waiting up to a second for the
  next syncEnvironment. The trunk passes its nullable
  mono texture straight through (a nil mono follows the
  cycle-118 bind policy).
- F119.6 **The cubemap capture keeps the mono
  texture.** The 360° cubemap branch has no per-eye
  pass and no per-eye bind — it renders the main view
  from the cubemap pose and the water in it samples the
  mono texture, as before.
- F119.7 **water.mat carries no shader change.** The
  only .mat delta (+3/−2) corrects the stale stereo
  comment ("preview has no refraction pass and samples
  the last mono-pass texture there") to the per-eye
  rule. No uniform, no fragment line, no filamat change
  beyond the comment.
- F119.8 **The stereo branch guard, verbatim.** The
  branch runs only when `stereoPreviewEnabled &&
  viewportWidth >= 2` — below width 2 the left eye
  viewport would be 0 wide. The mono branch renders the
  mono pass only; the stereo branch never renders the
  mono pass.
- F119.9 **The brief's numbers verified correct.**
  3 files +88/−18, parent exactly `11b5e5d2`, tree
  `f368666b`; all three text blobs recomputed and
  matching.

## Divergences (D119, recorded not papered over)

- **D119.1** — No Filament types on iOS: the eye passes
  travel through the same `RefractionPassEngine`
  closures as the mono pass, and the binder is a
  `StereoRefractionBinder` closure the world view
  supplies when it lands (the trunk's
  `WorldRenderer.bindWaterRefractionMap` — region water
  + every prim-water instance).
- **D119.2** — The mono pass is borrowed, not owned:
  `StereoRefractionPasses` takes the world view's mono
  `RefractionPass` in and resizes it in the same call as
  the eyes, but destroys only the two eye passes — the
  mono pass's destroy belongs to its owner. The trunk
  destroys all three in one place because it owns all
  three.
- **D119.3** — The frame loop is a contract, not a
  runnable leg: the world view that calls `resize` /
  `renderEye` / `leaveStereo` does not exist yet on iOS
  (no Filament world view; first Xcode build pending),
  so no live stereo preview exists on this platform —
  this piece is the contract + bind wiring + doc.
- **D119.4** — The eye-size arithmetic lives in two
  pure functions (`eyeViewportSize`,
  `eyeTargetSize`) so the vectors can pin it without a
  renderer; the trunk states it inline in
  surfaceChanged / RefractionPass.resize.

## Open items (O119)

- **O119.1** — World-view frame-loop wiring: the view
  calls `resize` on surface change, `renderEye` + bind
  per eye in the stereo branch, `leaveStereo` on
  leaving stereo (D119.3).
- **O119.2** — The two remaining known-unverified
  points (F118.10 (a)/(b)): double tone-mapping,
  blend ghost — trunk questions, carried.
- **O119.3** — First Xcode build + live stereo leg
  (Apple proof pending; O118.6 carried) — a live
  stereo preview against local OpenSim water, with each
  half sampling its own eye.
- **O119.4** — O118.1–O118.2, O118.5–O118.7 (carried,
  with O118.3/O118.4 closed by this cycle);
  O117.1–O117.4, O117.6–O117.8 (carried, with O117.5
  closed by this cycle); O116.1–O116.8; O115.1–O115.5;
  O112.1–O112.6; O111.1–O111.6; O110.1–O110.5;
  O105.1–O105.6; O104.1–O104.5; O97.1–O97.6; O96.1–
  O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7;
  O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Test vectors C21–C35

Model mirrors (Python in vectors.py R36) + source checks
against the Swift sources:

- C21 — Eye viewports: left width/2, right width −
  width/2 (odd widths: 375 → left 187, right 188;
  halves tile the full width exactly).
- C22 — Eye targets are half the eye viewport (375×812
  → left 93×406, right 94×406; never below 1).
- C23 — Null eye texture → the binder is NOT called
  (the bind is left alone, never switched off).
- C24 — Real eye texture → the binder is called with
  that eye's texture, after the eye pass renders and
  before the eye's main render.
- C25 — Leaving stereo → the binder is called with the
  mono texture (immediate restore, no 1 s wait).
- C26 — Mono branch renders the mono pass only; the
  stereo branch never renders the mono pass.
- C27 — Cubemap capture samples the mono texture
  (`monoTexture`); no eye pass in the cubemap branch.
- C28 — Resize order mono → left → right, in one
  surface-change call; no-op when unchanged (the
  RefractionPass rule carried).
- C29 — All three passes share one scene + camera
  (the eye passes are built from the mono pass's
  engine/scene/camera).
- C30 — water.mat carries no shader change: the stale
  stereo comment is corrected to the per-eye rule
  (blob `7c2c0a51…`, 27,342 bytes).
- C31 — Trunk target: 3 files +88/−18, parent
  `11b5e5d2`, tree `f368666b`, message "per-eye
  refraction pass".
- C32 — pbxproj wires the new file (`...60238` build /
  `...60239` ref; live max `...60239`).
- C33 — `RefractionPass.swift` header no longer says
  the stereo preview gets no pass (it points at
  `StereoRefractionPasses`).
- C34 — This doc pins the target, the blobs, F119.1–
  F119.9, D119.1–D119.4, O119.1–O119.4, and closes
  O118.4 / F118.10(c).
- C35 — No live stereo preview on iOS yet — contract +
  bind wiring + doc only (D119.3).

## Verification (cycle 118)

- Vectors: tree 1811 passed, 0 failed, 2 pending (R35,
  run before the push; the 2 pending are the standing
  superseded R7 pin + one transient trunk-blob fetch pend
  — all 8 trunk blobs re-verified by direct fetch after
  the run); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R35T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60237`).
- OpenSim probe: passed (grid answering HTTP 404;
  the service was restarted after the runtime restart
  killed it — `opensim-instance.service` active).
- No Xcode compile — Apple proof pending.

## Verification (cycle 119)

- Vectors: tree TBD after the run (R36, run before the
  push); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R36T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60239`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
