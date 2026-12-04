# Mirror cycle 118 — iOS leg — screen-space refraction (Android `11b5e5d2`)

Target: Linkpoint-Android remote main `11b5e5d2`
(tree `1d34a3b9`, parent `9ec76b87`, committed
2026-12-04T00:52:51Z = 18:52:51 CST) — "feat(water):
screen-space refraction — water.mat samples the
RefractionPass texture (R/D/P)". The shader half the
cycle-117 render-target scaffold was built for, and that
spec's named next chunk; Joe's 17:39 directive point 2
says keep the water improvements going.
Trunk source (SHA-verified by recomputing the git blob hash
of the fetched content — the compare `9ec76b87...11b5e5d2`
is exactly 1 commit, 9 files +422/−23):
`materials/water.mat` (blob `5570e66d…`, 27,281 bytes,
+64/−1), `WaterPrimRenderer.kt` (blob `3148b86f…`,
33,284 bytes, +64/−1), `EnvironmentRenderer.kt` (blob
`b150854e…`, 49,325 bytes, +57/−0), `WorldRenderer.kt`
(blob `69e63ee2…`, 144,562 bytes, +11/−0),
`WaterRefractionMaterialTest.kt` (blob `df332104…`,
10,823 bytes, +195, new, 11 @Test methods),
`WaterPrimRefraction.kt` (blob `5504fd3a…`, 4,810
bytes, +16/−17), `WaterPrimRender.kt` (blob
`3e8e7061…`, 26,281 bytes, +5/−4),
`WaterPrimRefractionTest.kt` (blob `61c94cd6…`, 4,574
bytes, +10), plus `water.filamat` (recompiled with
matc 1.81 — binary, blob from the commit JSON).
Tests on the trunk: 11/11
`WaterRefractionMaterialTest` + 11/11
`WaterPrimRefractionTest` (with the new IOR-below-water
eta test). Full parity spec:
`docs/WATER-REFRACTION-IOS.md`.

## Push

- Parent (cycle-117 head): `bae58f97` (local HEAD
  `b78282b`, tree `ca5f747c`)
- Code: `e86678ddd9996d26268d14d328d011bbbfe51d6b` (local
  `ed017679a6b4c65de356f15266bcc44d61da8ec0`, tree
  `6f31df554181d9b8d4fc48c6f861f528f6bd133b`)
- Record: `803b13adfdd008b0dcae5346433f6d44e2100717` (local
  `6dfd3625c5b505a5ceffa28248fd64d2ef2f717c`, tree
  `f695b3f8308f66c7a172be5919bd5c68a56ece2d`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterRefractionBind.swift` (NEW) — the
  identity-gated refraction-texture bind resolver:
  `RefractionMapBind` + `resolveRefractionMapBind`
  (cubemap-resolver shape, refraction uniforms).
- `Linkpoint/WaterPrimRefraction.swift` — eye-side-aware
  eta: IOR mode 1/1.33 above the surface, 1.33 below it
  (was 1/1.33 on both sides); SIMPLE eta stays nil.
- `Linkpoint/WaterPrimRenderer.swift` — prim-water
  `bindRefractionMap` (identity-gated, every live
  instance + later-created prims start bound) and the
  per-sync R/D/P uniforms (`useRefraction` +
  `refractionOffset` / `refractionEta` /
  `refractionDispersion` / `refractionDepth`, resolved
  per sync from the prim's own keys with the eye side
  picking the a/b scale and the eta direction).
- `Linkpoint/SessionBridge.swift` — prim-water feed
  point `syncWaterPrimRefractionMap` + accessor
  `waterPrimAppliedRefractionMap`, region-water applied
  state (`syncRegionWaterRefractionMap` /
  `regionWaterAppliedRefractionMap` /
  `regionWaterRefractionMapEnabled`), and the
  `clearEnvironmentState` reset for the region state.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8)
  — the new file wired (`...60236` build / `...60237`
  ref; live max now `...60237`).
- `docs/WATER-REFRACTION-IOS.md` (NEW) — the
  screen-space refraction parity spec (F118/D118/O118,
  test vectors C1–C20).
- `docs/WATER-PRIMS-IOS.md` — cycle-118 section
  appended (F118/D118/O118, C1–C20).
- `docs/RENDER-TARGET-PASS-IOS.md` — O117.1 closed:
  the shader-consumption chunk has landed on the trunk
  and is mirrored here.

## Findings

- F118.1 — The uniform contract, verbatim
  (`uRefractionMap` sampler2d binding 4,
  `uUseRefraction` 0.0, `uRefractionOffset` 0.0,
  `uRefractionEta` 0.0, `uRefractionDispersion` 0.0,
  `uRefractionDepth` 1.0; read only while
  `uUseRefraction > 0.5`).
- F118.2 — The screen sample, verbatim
  (`getNormalizedViewportCoord().xy`; SIMPLE offsets by
  the wave normal, IOR refracts the view ray with
  fallback on total internal reflection; dispersion
  spreads channels (1 + P, 1, 1 − P)).
- F118.3 — The depth fog, verbatim
  (`1 − exp(−fogDensity * 0.6 * D)`; caustics still
  modulate the sampled colour; fresnel/glint/opacity
  unchanged).
- F118.4 — The 0-until-first-bind guard, verbatim
  (white placeholder + flag 0 at build; flag flips only
  on a real bind/unbind).
- F118.5 — The bind policy, verbatim (identity-gated;
  prim water binds every live instance + later prims;
  both binds wired in `syncEnvironment` beside the
  cubemap bind).
- F118.6 — The per-sync plan, verbatim (R/D/P
  uniforms resolve per sync; underwater variant does not
  consume R/D/P).
- F118.7 — Eye-side-aware eta (NEW this commit):
  1/1.33 above, 1.33 below; pinned by the trunk's new
  test `iorEtaInvertsBelowWater`. Closes O117.7.
- F118.8 — The trunk's 11 test names, all passing.
- F118.9 — The brief's numbers verified correct: 9
  files +422/−23, parent exactly `9ec76b87`, tree
  `1d34a3b9`; all eight text blobs recomputed and
  matching; committer 18:52:51 CST.
- F118.10 — Known unverified points, CARRIED: possible
  double tone-mapping, transparent-blend ghost at low
  opacity, stereo samples the last mono-pass texture.

## Verification

- Vectors: tree 1811 passed, 0 failed, 2 pending
  (vectors.py R35, run before the push; the 2 pending
  are the standing superseded R7 pin + one transient
  trunk-blob fetch pend — all 8 trunk blobs re-verified
  by direct fetch after the run); `--landed` TBD after
  the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R35T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60237`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
