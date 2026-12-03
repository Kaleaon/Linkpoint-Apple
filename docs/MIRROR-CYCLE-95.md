# Mirror cycle 95 — iOS leg — Killer Frost water prims: C94-1 lit-program uWaveDir uniforms + normal-map scroll — the W/O consumer

Target: Linkpoint-Android remote main `1e424b26`
(tree `976bd7b6`, parent `84017d51`, committed
2026-12-03T08:31:45Z) — the SAME trunk head as cycle
94. No new trunk commit: this cycle records the
MATERIAL-side consumer contract the future Filament
water material must satisfy (O94.1-adjacent). Trunk
source (SHA-verified by recomputing the git blob hash
of the fetched content): `materials/water.mat` (blob
`293ad0ba…`, 17,743 bytes, UNCHANGED in `1e424b26` —
the shader already consumes `uTime`/`uWaveDir` on the
normal-map scroll path). Cycle-94 resolver blobs
re-verified, not re-landed: core `WaterPrimWind.kt`
(blob `53acbf22…`, 4,153 bytes), tests
`WaterPrimWindTest.kt` (blob `52510f2c…`, 4,616
bytes), app `WaterPrimRenderer.kt` (blob `f2664418…`,
26,296 bytes).

## Push

- Parent (cycle-94 follow-up): `4973e38a`
- Code: `f24663c64384e7110fecf5ae85056e93a6bcca31` (local `e26b26626a8834801aa9a7fa697070b19731e9ab`, tree `340cf36ca12d0b428bc3a088c11b2386ab592f34`)
- Record: `d81d43d9fad7a542518c943a5652d92467c3019d` (local `d595c507e785108786dd07d60768b6a344655804`, tree `3306fc35e23241c0c99a76881e41ad08fb22fca2`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterMaterialScroll.swift` (NEW) — the
  Filament material consumer contract for the W/O
  normal-map scroll, pure Swift, no Filament: the
  trunk water.mat scroll recipe pinned verbatim —
  `scrollTime` (`t = uTime * 0.5`), `coordinates`
  (bigWave = worldXY * (0.04, 0.04) + uWaveDir1 * t
  * 0.055; littleA = worldXY * (0.45, 0.9) +
  uWaveDir2 * t * 0.13; littleB = worldXY * (0.1,
  0.2) + uWaveDir1 * t * 0.1), the combination
  weights as contract constants ((wave1 + wave2 *
  0.4 + wave3 * 0.6) * 0.5 — shader-side, after
  sampling, not recomputed here), and the
  analytic-fallback boundary as `coordinates(for:
  worldXY:)` returning nil when the normal map is
  not bound. Uniform names + types pinned in the
  header doc: uTime float, uWaveDir1/uWaveDir2
  float2, uNormalMap/uNormalMap2 sampler2d,
  uWaterBlend float (stays 0), uNormalScaleMap
  float3, uUseNormalMap float (the gate).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 2
  new ids (`...60177` build / `...60178` ref for
  `WaterMaterialScroll.swift`; live max now
  `...60178`).
- `docs/WATER-PRIMS-IOS.md` — cycle-95 section:
  decisions D95.1–D95.4, findings F95, divergences,
  open O95.

## Spec-only (never faked as landed)

- No Filament entity, no live material instance, no
  water.mat on iOS yet (first Xcode build pending) —
  the scroll coordinates are computed values, not a
  live material; no live caller feeds
  `coordinates(for:worldXY:)` a world position yet.
- The fetch + mix + combine still happen only in the
  trunk shader; the combination weights are pinned
  as contract constants, not recomputed in the model.
- The analytic fallback keeps the fixed web-renderer
  wave tables (trunk choice): W and O move only the
  normal-mapped path; S moves both paths, through
  `uTime`.
- No live caller for `resolveUniforms` with real S/W/O
  keys yet (no world view feeding supplies); the first
  prim with S/W/O keys exercises the seam on the first
  sync, and the first normal-mapped prim exercises the
  consumer.

## Verification

- Cycle-95 iOS vectors tree-mode: **1012 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-94's 956/0/1 survives in history). --landed: TBD
- R23 covers the trunk water.mat blob (SHA-verified,
  17,743 bytes) + the scroll recipe pinned line by
  line from the fetched .mat text + the cycle-94
  resolver blobs re-verified + the 10
  `WaterPrimWindTest` methods re-counted (F95.6) +
  the consumer vectors (scroll rate doubles at W = 2;
  O rotates scroll direction; S = 0 freezes scroll;
  missing keys reproduce today's values; analytic
  fallback untouched — nil coordinates; per-sync
  application from the existing seam) + source pins,
  balance scan.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending. No live leg.

## Findings

- F95.1 — The trunk water.mat scroll recipe, read from
  the fetched blob (not the brief): `t = uTime *
  0.5`; bigWave `vWorld.xy * (0.04, 0.04) +
  uWaveDir1 * t * 0.055`; littleA `vWorld.xy *
  (0.45, 0.9) + uWaveDir2 * t * 0.13`; littleB
  `vWorld.xy * (0.1, 0.2) + uWaveDir1 * t * 0.1`;
  `wavef = (wave1 + wave2 * 0.4 + wave3 * 0.6) *
  0.5`; the branch is gated on `uUseNormalMap >
  0.5` and the `else` branch uses fixed
  `uDirection01`/`uDirection23` tables — W/O never
  appear there.
- F95.2 — The trunk renderer applies the resolver per
  sync (WaterPrimRenderer.kt:418-426, fetched blob
  `f2664418…`): `WaterPrimWind.resolve(...)` then
  `mi.setParameter("uTime", scaledTime(timeSeconds,
  p.timeScale))`, `uWaveDir1`/`uWaveDir2` from the
  resolved directions — the exact seam the iOS
  `resolveUniforms` mirrors (cycle 94, re-verified
  in R23, not re-landed).
- F95.3 — Scroll rate doubles at W = 2 and the scroll
  direction rotates with O, by construction of the
  recipe: the offset is `uWaveDir * t * coeff` and
  uWaveDir already carries W (magnitude) and O
  (rotation) from the cycle-94 resolver — the R23
  consumer vectors prove it end to end.
- F95.4 — S = 0 freezes the scroll: uTime = 0 gives
  t = 0, so every layer's coordinates are the bare
  worldXY * base scale.
- F95.5 — Missing keys reproduce today's values: the
  defaults (S = 1, W = 1, O = 0) resolve to the
  prim-local directions with uTime = elapsed, so the
  consumer's coordinates are the pre-cycle-94
  yaw-only scroll.
- F95.6 — CORRECTION to the cycle-93/94 record: the
  trunk message's "WaterPrimWindTest 11/11" is wrong
  (F94.6) and the cycle-94 sections of the parity
  spec and of `docs/MIRROR-CYCLE-94.md` repeat the
  "11" — the fetched `WaterPrimWindTest.kt` blob
  holds exactly 10 `@Test` methods, all 10
  transliterated, pinned by `R22.vTrunkTestCount`
  and re-pinned by `R23.vTrunkTestCount`. The
  cycle-94 sections stand as written (history);
  the correction is recorded in the cycle-95
  section of the parity spec.
- F95.7 — No base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F95.8 — s287 honoured: PR #6 merge `9d206282` NOT
  fetched / checked out / mirrored (Joe's go-ahead still
  pending); only the `1e424b26` head state was read via
  API.
