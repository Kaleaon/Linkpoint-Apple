# Mirror cycle 91 — iOS leg — Killer Frost water prims: reflections cubemap bind for prim water

Target: Linkpoint-Android `0985e441`
("feat(app): Killer Frost water prims — reflections cubemap bind
for prim water", committed 2026-12-03T06:38:23Z, single parent
`dedb0723`, tree `6ecf5b0b`; 4 files, +193/−13). Region water
already reflects the reflections cubemap (design §6 W-3); prim
water fell back to the analytic atmosphereColor. Now the same
cubemap feeds every prim-water instance.

## Push

- Parent (cycle-90 doc-fix): `3e8c39ef`
- Code: `777d9930d3ab64b4abef53cfff8b1eda37574391` (local `bba4da4df682e39ef34215b310c1671691dd7123`, tree `c23ed58095683f3a57cb3b0d3202ba7dde2ec10d`)
- Record: `63ef6adbc6f737efefa4f7854929f007927aeb5f` (local `ea7609782f006a86f45d2c05c0aae5640c2f3ec4`, tree `1b53ebca10ae385dd6c8e0c5aa03e3a402347a13`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- NEW `Linkpoint/EnvironmentMapBind.swift` — the trunk's NEW
  `:core` `EnvironmentMapBind.kt` in iOS parameters: generic
  `EnvironmentMapBind<Texture>` + `resolveEnvironmentMapBind`
  (identity-gated, null restores the white placeholder + flag 0;
  `Texture: AnyObject` carries the trunk's `===` identity —
  D91.1).
- `Linkpoint/WaterPrimRenderer.swift` — `appliedEnvironmentMap`
  + `bindEnvironmentMap(_:)` (applies to live instances only
  when the identity moves) + `WaterPrimDrawUniforms
  .useEnvironmentMap` (per-instance flag; the texture rides on
  the renderer — D91.2) + `sync` resolves new prims against the
  current applied state, so create-after-bind starts bound +
  `destroy` resets the applied bind (D91.3).
- `Linkpoint/SessionBridge.swift` —
  `syncWaterPrimEnvironmentMap(_:)` (the trunk's
  `WorldRenderer.syncEnvironment` call site, teardown-null AND
  rebuild branch, beside the region-water bind) +
  `waterPrimAppliedEnvironmentMap` (the one texture the view
  binds per instance).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — +2 ids
  (...60169 build / ...60170 ref) for EnvironmentMapBind.swift.
- `docs/WATER-PRIMS-IOS.md` — cycle-91 section: decisions
  D91.1–D91.4, findings F91, divergences, open O91.

## Spec-only (never faked as landed)

- No live caller for `syncWaterPrimEnvironmentMap` yet (O91.2
  — iOS has no `syncEnvironment` and no reflections-cubemap
  source; the applied state stays nil / analytic until the
  environment sync lands).
- No region-water bind rides along (D91.4 — no region-water
  renderer on iOS yet; it joins this call site when it lands).
- The underwater variant (O91.1 — the 4-file diff carries no
  underwater code; the underwater variant is the remaining
  follow-up, not part of `0985e441`; not mirrored).
- No Filament entity, no water.mat, no live material parameter
  set on iOS yet (first Xcode build pending).

## Verification

- Cycle-91 iOS vectors tree-mode: **759 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-90's 731/0/1 survives in history). --landed: TBD
- R19 covers the Android target commit (single parent, tree,
  4-file list), SHA-verified trunk blobs (all 4 files), all 7
  Android `EnvironmentMapBindTest` vectors transliterated,
  renderer-state vectors (bind / no-op rebind / teardown /
  create-after-bind / destroy reset), source pins, pbxproj
  wiring, balance scan.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending. No live leg.

## Findings

- F91.1 — The identity gate subsumes the enabled flag
  (null-after-null is a no-change, never a re-set).
- F91.2 — Create-after-bind is the same resolver, not a second
  path (fresh prims resolve against the current applied state).
- F91.3 — The underwater variant is explicitly NOT in this
  commit; nothing underwater was mirrored.
- F91.4 — No base-seed touch (U-67 in flight, NOT landed; no
  WORK-QUEUE claim this cycle).
- F91.5 — Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).
- F91.6 — s287 honoured: PR #6 merge `9d206282` NOT fetched /
  checked out / mirrored (Joe's go-ahead still pending).
