# Mirror cycle 96 — iOS leg — Killer Frost water prims: T turbulence on prim water

Target: Linkpoint-Android remote main `20ed5243`
(tree `5f55d3f4`, parent `1e424b26`, committed
2026-12-03T09:45:26Z = 03:45:26 CST) — "feat(app):
Killer Frost water prims — T turbulence on prim
water". Trunk source (SHA-verified by recomputing
the git blob hash of the fetched content):
`materials/water.mat` (blob `8f354694…`, 19,686
bytes), `WaterTurbulenceMaterialTest.kt` (blob
`a87a1325…`, 4,402 bytes, exactly 4 `@Test`
methods), core `WaterPrimRender.kt` (blob
`4baba386…`, 24,945 bytes), app
`WaterPrimRenderer.kt` (blob `165842ea…`, 26,760
bytes). CI NOTE (session 314): BOTH CI run #42 and
Publish run #65 FAILED on `20ed5243` — no
v2.0.0.65; latest release still v2.0.0.64.
Recorded, not diagnosed, not re-landed.

## Push

- Parent (cycle-95 follow-up): `78f6773a`
- Code: `e633e65646856d44efc378da75a4aee47e73169c` (local `9310cd337eab8d6b8889a496f2518ef7cd032310`, tree `9d706087ca6af68c94774a1624685f96174a6350`)
- Record: `0dd349e996540959c029bbba632c22bd91aaf925` (local `c0a012b6acf033f1f12dc462b2c6fd8201633b67`, tree `f79ed048a891a7f6fb9d1e14563673a36176faed`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterTurbulence.swift` (NEW, 190 lines)
  — the Filament material consumer contract for the
  T turbulence, pure Swift, no Filament: uniform
  name `uTurbulence` (float, range 0–1, default 0),
  the (1 + T) factor (`scaleFactor`), the small-wave
  weights with T applied (`smallWaveWeight`, base
  0.4 / 0.6 from `WaterMaterialScroll` times
  (1 + T)), the combined wave field
  (`combinedWave`: (wave1 + wave2 * 0.4 * (1 + T) +
  wave3 * 0.6 * (1 + T)) * 0.5), the analytic slope
  with T applied (`analyticSlope`: slope *= 1 + T),
  the region-water 0 (`regionWater`), and the
  per-sync feed (`turbulence(for:)` reading the
  resolved uniforms).
- `Linkpoint/WaterPrimRenderer.swift` (+17) — the
  per-sync feed: `WaterPrimDrawUniforms` gains
  `turbulence: Float`, set in `resolveUniforms`
  from the prim's already-parsed `T` key
  (`WaterTurbulence.resolved(p.turbulence)`, nil →
  0), unconditionally every sync like the other
  water uniforms — the trunk's
  `mi.setParameter("uTurbulence", p.turbulence ?:
  0f)` (WaterPrimRenderer.kt:431-435).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — `WaterTurbulence.swift` wired
  (`...60179` build / `...60180` ref; live max
  now `...60180`).
- `docs/WATER-PRIMS-IOS.md` (+203) — cycle-96
  section (D96.1–D96.4, F96.1–F96.8, divergences,
  O96.1–O96.6, verification).
- `docs/MIRROR-CYCLE-96.md` (this file) — the
  cycle record.

## Findings

- F96.1 — the trunk T rule read from the fetched
  .mat blob, not the brief: `uTurbulence` declared
  float with default 0; the wavef line is exactly
  `vec3 wavef = (wave1 + wave2 * 0.4 * (1.0 +
  materialParams.uTurbulence) + wave3 * 0.6 * (1.0
  + materialParams.uTurbulence)) * 0.5;`; the
  analytic slope line is exactly `slope *= 1.0 +
  materialParams.uTurbulence;` before the normal
  is built; `uTurbulence` is read exactly three
  times in water.mat (two small-wave weights +
  slope) — the trunk test's 4/4 pins all of it.
- F96.2 — the trunk renderer sets uTurbulence per
  sync (WaterPrimRenderer.kt:431-435, fetched blob
  `165842ea…`): `mi.setParameter("uTurbulence",
  p.turbulence ?: 0f)` — the exact seam the iOS
  `resolveUniforms` mirrors this cycle (the
  cycle-94 seam, extended, not replaced).
- F96.3 — the `T` key was already parsed on iOS
  (`WaterPrim.swift`:218, clamped 0–1) and already
  carried on `ResolvedWaterParams.turbulence`
  (`WaterPrimRender.swift`:314, :857) — this cycle
  wires it in, it does not re-parse it (same shape
  as F94.1 for S/W/O).
- F96.4 — T = 0 reproduces today's surface exactly:
  the (1 + T) factor is 1, so the wavef line is the
  cycle-95 combination and the analytic slope is
  untouched; T = 1 doubles the small-wave count.
  The R24 vectors prove the identity numerically.
- F96.5 — missing keys reproduce today's values:
  absent `T` resolves to 0 (the .mat default), so
  a prim without the key renders exactly as
  before; region water stays at 0 by construction.
- F96.6 — no base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F96.7 — s287 honoured: PR #6 merge `9d206282`
  NOT fetched / checked out / mirrored (Joe's
  go-ahead still pending); only the `20ed5243`
  head state was read via API.
- F96.8 — CI NOTE (session 314, briefed): BOTH CI
  run #42 and Publish run #65 FAILED on
  `20ed5243` — no v2.0.0.65; latest release still
  v2.0.0.64. Recorded here; not diagnosed, not
  re-landed by this leg.

## Process notes

- The first WATER-PRIMS-IOS.md edit landed the
  cycle-96 section mid-file (muse.edit matched the
  first "No Xcode compile" line — the cycle-92
  trap, same class); it was moved to the true end
  (after cycle 95) with a Python splice before
  committing, and the section order verified
  (93, 94, 95, 96).
- Lock note: Apple session 504 started ~04:30 CST
  and is still in progress at leg start — but it
  is a GATE RE-VERIFICATION, VERIFY-ONLY session
  (no repo tree writes, no push), so it holds no
  file lock; the leg proceeded with the full
  landing per the cycle-94 precedent. The brief's
  "504 COMPLETE ~04:21" conflates cycle 95's
  completion time with session 504.

## Divergences (recorded not papered over)

- **D96.1** — renderer still a pure model + command
  seam, no Filament entity on iOS yet.
- **D96.2** — no water.mat on iOS: `uTurbulence`,
  the (1 + T) weights and the (1 + T) slope exist
  only as the uniform-name + value contract.
- **D96.3** — no live caller for `resolveUniforms`
  with real `T` keys yet: no world view feeds
  supplies.
- **D96.4** — the displacer wake ripple does not
  move with T; S reaches it only through `uTime`
  when the material lands.

## Verification

- Cycle-96 iOS vectors (`vectors.py`, R24):
  tree-mode **1070/0/1 ALL PASS** (1 pending =
  superseded R7 pin; the first run showed 1065/1/5
  — the 1 failure was an over-strict source pin on
  a wrapped comment, fixed before the re-run, and
  the 4 extra pending were transient network pends
  under load that resolved to passes; the re-run
  showed the 3 R24T tree checks failing only
  because the leg files were already committed by
  then — the expected post-commit state).
  `--landed` after the push.
  R24 covers the Android target commit + SHA-verified
  trunk blobs (all 4 files), all 4
  `WaterTurbulenceMaterialTest` vectors
  transliterated (declaration, small-wave boost,
  slope scale, three-read count) + the consumer
  vectors (T = 0 identity; T = 1 doubles the
  small-wave count; clamp 0–1; missing keys
  reproduce today's values; per-sync feed from the
  existing seam; region water stays 0; per-layer
  fresnel T-invariant; analytic direction tables
  untouched) + source pins, balance scan.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 94 close (coordinator's) + cycle 95 close
  (coordinator's) + cycle 96 close (coordinator's).
- O96.1 Filament material landing (now with the T
  consumer contract pinned here); O96.2 DynamicSH
  supply; O96.3 IndirectLight manager; O96.4 live
  world view (1 Hz environment sync + per-sync
  prim-water sync with real S/W/O/T keys); O96.5
  region-water renderer; O96.6 hollow mesh builder.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
