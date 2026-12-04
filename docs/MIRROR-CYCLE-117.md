# Mirror cycle 117 — iOS leg — render-target pass scaffold (Android `9ec76b87`)

Target: Linkpoint-Android remote main `9ec76b87`
(tree `a36a4d0c`, parent `738b1860`, committed
2026-12-03T22:59:31Z = 16:59:31 CST) — "feat(water):
render-target pass scaffold — water layer + second
View + offscreen target". The R/D/P screen-sample pass
scaffold — cycle 112's recorded next chunk; Joe's 17:39
directive point 2 says keep the water improvements going.
Trunk source (SHA-verified by recomputing the git blob hash
of the fetched content — the compare `738b1860...9ec76b87`
is exactly 1 commit, 6 files +288/−3):
`WaterRenderLayers.kt` (blob `e2912daa…`, 2,947 bytes,
+69, new), `WaterRenderLayersTest.kt` (blob `6e9c7e9c…`,
2,122 bytes, +60, new, exactly 10 @Test methods),
`RefractionPass.kt` (blob `09b1d311…`, 5,052 bytes,
+122, new), `WorldRenderer.kt` (blob `80a62181…`,
143,756 bytes, +20), `WaterPrimRenderer.kt` (blob
`16cc7327…`, 29,622 bytes, +11/−2),
`EnvironmentRenderer.kt` (blob `befb9893…`, 46,069
bytes, +6/−1). Tests on the trunk: 10 @Test methods in
`WaterRenderLayersTest` (transliterated as vectors C1–C10
in `docs/RENDER-TARGET-PASS-IOS.md`). Full parity spec:
`docs/RENDER-TARGET-PASS-IOS.md`.

## Push

- Parent (cycle-116 head): `ce945a2f` (local HEAD
  `2bb1301`, tree `6322a8d7`)
- Code: `e7933d69a84b0a49b31f1fd0721ce99f557b3595` (local
  `09d5a91fae5d87b63a4d4665aea745104e095f6b`, tree
  `4b52ef16e7737a7fc1e1b9aaee2e8e8dfb17a136`)
- Record: `3da3bd0f59f9e9c51608eedaab937a497a7bbc84` (local
  `770f2806d21bd45f9557654b2606103e02381bb8`, tree
  `7b7cfefff1a889b008886d698f431aad7cb78ca4`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterRenderLayers.swift` (NEW) — the
  layer-constant model: `waterLayer` 1,
  `waterLayerMask` 0x02, `defaultLayerMask` 0x01,
  `mainViewLayers` 0x03, `refractionViewLayers` 0x01,
  `waterLayerSelect` 0x03, `waterLayerValues` 0x02,
  `waterOnlyLayerMask` / `isOnWaterLayer` /
  `waterVisible` (trunk values verbatim).
- `Linkpoint/RefractionPass.swift` (NEW) — the pass
  shape in Filament-on-Metal terms: `RefractionPassEngine`
  seam (createView / setLayerEnabled / createTarget /
  renderView / destroyTarget / destroyView), half-res
  target size (`max(viewport / 2, 1)`), resize no-op on
  an unchanged size, render no-op before the first
  resize, destroy-then-view teardown, `texture` nil
  until the first resize. Mono path only — stereo
  preview + cubemap capture get no pass yet.
- `Linkpoint/WaterPrimRenderer.swift` — the prim
  surface + wall draw commands carry the water layer
  assignment (`layerMaskSelect` 0x03 /
  `layerMaskValues` 0x02), the iOS form of the trunk's
  `.layerMask(SELECT, VALUES)` at the two
  WaterPrimRenderer build sites.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8)
  — both new files wired (`...60232` build / `...60233`
  ref for WaterRenderLayers.swift, `...60234` build /
  `...60235` ref for RefractionPass.swift; live max now
  `...60235`).
- `docs/RENDER-TARGET-PASS-IOS.md` (NEW) — the
  render-target parity spec (F117/D117/O117, test
  vectors C1–C20).
- `docs/WATER-PRIMS-IOS.md` — cycle-117 section
  appended (F117/D117/O117, C1–C20).

## Findings

- F117.1 — The trunk's layer rule, verbatim (bit 1,
  masks 0x01/0x02/0x03, select 0x03 / values 0x02,
  underwater variant needs no layer).
- F117.2 — The brief's numbers verified correct this
  time: 6 files +288/−3, all six blobs recomputed and
  matching; committer 16:59:31 CST.
- F117.3 — Exactly three trunk build sites move to the
  water layer (region water, prim surfaces, finite-box
  walls); iOS attaches two of the three — the region
  water has no iOS entity yet (D117.3).
- F117.4 — Scaffold only: no `readPixel` string in any
  trunk blob, no shader consumes the texture yet —
  R/D/P change no pixel. Do NOT claim refraction from
  the scaffold alone.
- F117.5 — Half-res RGBA8 + DEPTH24 target, mono path
  only; stereo preview + cubemap capture get no pass
  yet (trunk follow-up).
- F117.6 — The trunk's test file is 10 layer-model
  tests; the pass-lifecycle vectors (C11–C18) are
  iOS-side, pinned against the trunk's stated
  resize/render/destroy behaviour.
- F117.7 — Below-water eye reciprocal eta 1.33 still
  not carried (trunk question, cycle-112 carry).
- F117.8 — RefractionPlan FloatArray equality note
  still stands on the trunk; iOS uses `[Float]`.
- F117.9 — Session 549's completion line was never
  written, but gate session 553 verified its landing
  on remote main `ce945a2f` (3-commit chain, tree
  `6322a8d7` == local tree); the cycle-116 iOS leg is
  LANDED, not in flight — the lock did not apply to
  this session. The cycle-116 leg's vectors baseline
  is 1680/0/1 ALL PASS (R33, standing superseded R7
  pin) at remote head `ce945a2f`.
- F117.10 — Pre-existing nit, not this cycle's work:
  `docs/WATER-PRIMS-IOS.md` cycle-112 section still
  says `WaterPrimRefraction.kt` is "4,770 bytes" — the
  cycle-112 leg corrected the count to 4,769 in
  vectors.py and "all four repo docs" per its record,
  but this line still carries 4,770. Left untouched
  (out of scope; a one-line fix for a later leg).

## Verification

- Vectors: tree `1755 passed, 0 failed, 1 pending`
  (vectors.py R34, run before the push; the 1 pending is
  the standing superseded R7 pin, same class as cycle
  116's); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R34T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live max
  `...60235`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 117 close (coordinator's).
- O117.1–O117.8 (carried); O116.1–O116.8; O115.1–O115.5;
  O112.1–O112.6; O111.1–O111.6; O110.1–O110.5;
  O105.1–O105.6; O104.1–O104.5; O97.1–O97.6; O96.1–O96.6;
  O95.1–O95.6; O92.2–O92.4; O87-4…O87-7; O90.1–O90.6;
  BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
