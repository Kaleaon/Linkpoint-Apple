# Mirror cycle 89 — iOS leg — Killer Frost water prims, displacer cuts

Target: Android `dedb0723809d329594ec1ca9cd5e55e1ada68dcb`
("feat(app): Killer Frost water prims — displacer cuts of
region + prim water", parent `b8e4fb27`, tree `fa77115e`,
committed 2026-12-03T05:49:32Z; 9 files +329/−16). Diff verified
via the GitHub API (compare `b8e4fb27...dedb0723`, ahead 1,
behind 0): `WaterPrimRender.kt` (core) +71/−1,
`WaterPrimRenderTest.kt` +77, NEW
`WaterDisplacerMaterialTest.kt` +112, `water.mat` +54/−1,
`water.filamat` binary, `EnvironmentRenderer.kt` +28,
`Materials.kt` +29, `WaterPrimRenderer.kt` +20/−6,
`WorldRenderer.kt` +24/−9. All eight text trunk blobs
SHA-verified (vectors R17); `water.filamat` is binary — its blob
sha (`65e37e074f4c3b20b8da2bf2e20fd379ca713ec0`) is taken from the
commit file list.

s287 honoured: PR #6 merge `9d206282` was NOT fetched, checked
out, read into a tree, built, or mirrored (no Joe go-ahead yet);
only this commit's own delta was read.

## What landed

- `Linkpoint/WaterPrimRender.swift` — `maxDisplacers` (4),
  `WaterPrimDisplacerCutGeometry` (world XY AABB rect + Z range
  + cut kind + wake strength), `displacerCut` (world AABB of
  the mesh bounds; wake is the description's `k` or 0; nil
  without bounds) + `cutsForLevel` (kind filter, strict
  straddle, largest first, capped at 4).
- `Linkpoint/WaterPrimRenderer.swift` — the displacer seam:
  `WaterPrimDisplacerUniforms` (`uDisplacerCount` /
  `uDisplacerRect0..3` / `uDisplacerWake0..3`, `pack(cuts:)`
  with missing slots zeroed), `WaterPrimDrawUniforms.displacers`
  (per-prim selection at the prim's own level), `sync`
  gains a `displacers:` parameter, `WaterPrimRegionDisplacerState`
  (the region-water selection, as pure state until the
  region-water renderer lands).
- `Linkpoint/SessionBridge.swift` — `syncWaterPrimDraws`
  switches on the plan: `.displacer` plans resolve to cut
  geometries (never hidden, faces stay drawn, stay pickable);
  cuts stored in `regionWaterDisplacers` and passed to the
  prim-water `sync`; cleared in `clearWaterPrimPlans`.
- `docs/WATER-PRIMS-IOS.md` — cycle-89 section (D89, F89);
  O87-2's first half (the cut itself) closed as a model +
  command seam; the cubemap bind + underwater variant stay open.
- No pbxproj change — no new files this cycle.

## Findings

- F89.1 The straddle test is strict on both ends (`zMin < L <
  zMax`); a level exactly at the top or bottom does not cut.
- F89.2 The footprint is the world AABB — a 45° yaw on a 2×4
  box widens the cut rect to ±3/√2 around the centre (the
  trunk's choice, not the true-corner footprint the cycle-88
  walls use).
- F89.3 The count gates every slot (`uDisplacerCount` =
  min(cuts, 4), missing slots zeroed); a stale slot is never
  read.
- F89.4 The cut discards before the normal fetch; the wake
  slope (1 m band, up to 0.15 at k = 10) perturbs both normals
  after they are computed — a trunk choice, the spec gives no
  wake formula.
- F89.5 Sculpt displacers wait on the LlMesh→PrimMesh supply
  like sculpt water (the plan gate already returns `.notWater`
  for ANY sculpt).
- F89.6 Base follow-ups BF-WPD-1..5 / BF-87-1 / BF-89-1 are
  base sessions' work — recorded only, no base work landed
  here (base-seed untouched; U-67 in flight).
- F89.7 Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).

## Divergences (recorded, not papered over)

- D89.1 The renderer is still a pure model + command seam; no
  Filament entity exists on iOS yet (first Xcode build pending).
- D89.2 No water.mat on iOS: the 9 displacer uniforms, the
  discard-before-normal-fetch ordering, and the 1 m wake band
  exist only as the uniform-name + pack contract and the parity
  spec.
- D89.3 The region-water selection lives as
  `WaterPrimRegionDisplacerState` beside the prim-water
  uniforms; the trunk keeps it in `EnvironmentRenderer`.
- D89.4 The reflections cubemap bind and the underwater
  variant are unchanged (O87-2/3 still open).

## Base follow-ups (recorded, NOT claimed — U-67 in flight)

- BF-89-1: the water-prims stack is entirely trunk-only —
  `displacerCut` / `cutsForLevel` / `applyDisplacers` /
  the water.mat displacer block have no base commonMain
  counterpart; the base water-prims module port (BF-87-1/2)
  carries them when it lands.
- BF-87-1/2: base water-prims module port (cycle 87) — still
  open.
- BF-85-1: base `Water` stale (no `normalMap`, `DEFAULT_WATER`
  normal scale (2,2,2) vs trunk (1.75,1.75,1.75)) — still open.

## Verification

Cycle-89 iOS vectors tree-mode: **672/0/1 ALL PASS** (1 pending =
superseded R7 pin; R17 covers the Android target commit +
SHA-verified trunk blobs, all 7 new Android
`WaterPrimRenderTest` vectors + all 5
`WaterDisplacerMaterialTest` vectors, the pack + region/prims
routing, the bridge switch, source pins, base pins, and the
balance scan). `--landed`: TBD. No Xcode compile — Apple proof
pending. No live login leg (Joe-gated).

## Landing

- Code commit: `39eacf2afe63f6584d25024ad1190e7938b66a99` (local
  `dd9745b0e183fb79e2c10b77eaa91b0b6d66625e`, tree
  `16a32d0df5af00693f16fd7bcfa19332a9def835`, parent `4ce0481a`)
- Record commit: `cf6dc4d8538de8b34d165a0b6260667baa282ea7` (local
  `68008cbcd50ddbb66cdcc870aeed067b975d3876`, tree
  `1ab58b126dd22634b1bcdea518adfceb84e6be7c`, parent = code)
- Follow-up: TBD
