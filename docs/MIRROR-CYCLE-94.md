# Mirror cycle 94 — iOS leg — Killer Frost water prims: S/W/O renderer keys on prim water

Target: Linkpoint-Android remote main `1e424b26`
(tree `976bd7b6`, parent `84017d51`, committed
2026-12-03T08:31:45Z). Trunk sources (all SHA-verified by
recomputing the git blob hash of the fetched content):
core `WaterPrimWind.kt` (NEW, blob `53acbf22…`, 4,153
bytes), tests `WaterPrimWindTest.kt` (NEW, blob
`52510f2c…`, 4,616 bytes), core `WaterPrimRender.kt`
(blob `a1b151fe…`, 24,866 bytes, +5/−3 doc-only hunk),
app `WaterPrimRenderer.kt` (blob `f2664418…`, 26,296
bytes, +20/−9). No `.mat` change on the trunk — the
shader already consumes `uTime`/`uWaveDir`.

## Push

- Parent (cycle-93 follow-up): `acb0bfb0`
- Code: `dc0de8fca323e8819b2c01aaff2fe334bbda9bed` (local `115b776bda9ef42c06318616fa5d5cb6ee259e34`, tree `f3fbdaa162b9e922bb523d3166b215dc016cec26`)
- Record: `4b6840554482ff9cc59700db107a69b09b0481b2` (local `99925615a6030750a9f6c6e64c4a862bd859a4c6`, tree `dc1fdb456aaa603732951b9b6cb1eca6a88386d5`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterPrimWind.swift` (NEW) — the trunk's
  `:core` `WaterPrimWind` (blob `53acbf22…`, 4,153
  bytes), pure Swift, no Filament: `resolve`
  (prim-local directions → prim yaw → wind rotation O,
  counterclockwise in XY viewed from +Z → scaled by
  wind speed W) + `scaledTime` (elapsed time × S) +
  `Resolved` (`largeDirection` / `smallDirection` /
  `timeScale`). Defaults + clamps verbatim: S 0–4
  default 1, W 0.1–50 default 1, O degrees default 0;
  missing keys reproduce today's values exactly. The
  rotation is the prim's `CameraQuat.rotate` (the
  trunk's `Quat.rotate` formula, ported verbatim in
  `CameraPresets.swift`); only x/y survive, because the
  shader scrolls on world XY.
- `Linkpoint/WaterPrimRenderer.swift` — the per-sync
  application (the trunk's `updateUniforms` hunk):
  `resolveUniforms` resolves the wind once per sync and
  sets `uTime` to the S-scaled time and `uWaveDir1` /
  `uWaveDir2` to the resolved directions, replacing the
  yaw-only rotation. Header doc + `waveDir1` /
  `waveDir2` field docs now name S/W/O as done. No new
  draw command: the uniforms already carried
  `timeSeconds` / `waveDir1` / `waveDir2`.
- `Linkpoint/WaterPrimRender.swift` — the doc-only hunk
  (the trunk's `ResolvedWaterParams` comment): S/W/O
  are now consumed via `WaterPrimWind`; R/D/P/T/C/V/Y
  still pass through as-is.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 2
  new ids (`...60175` build / `...60176` ref for
  `WaterPrimWind.swift`; live max now `...60176`).
- `docs/WATER-PRIMS-IOS.md` — cycle-94 section:
  decisions D94.1–D94.3, findings F94, divergences,
  open O94.

## Spec-only (never faked as landed)

- No Filament entity, no live material instance, no
  water.mat on iOS yet (first Xcode build pending) —
  the S-scaled `uTime` and the wind-resolved
  `uWaveDir1` / `uWaveDir2` are uniform values, not a
  live material.
- The analytic fallback keeps the fixed web-renderer
  wave tables (trunk choice): W and O move only the
  normal-mapped path; S moves both paths, through
  `uTime`.
- No live caller for `resolveUniforms` with real S/W/O
  keys yet (no world view feeding supplies); the first
  prim with S/W/O keys exercises the path on the first
  sync.

## Verification

- Cycle-94 iOS vectors tree-mode: **956 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-93's 907/0/1 survives in history). --landed: TBD
- R22 covers the Android head commit (single parent,
  tree), SHA-verified trunk blobs (all 4 files), all 11
  `WaterPrimWindTest` vectors transliterated
  (defaults, S scaling + clamp, O rotation / full turn
  / half turn, W scaling + clamp, yaw-then-wind
  composition, yaw alone), renderer-seam vectors
  (`resolveUniforms` applies S to `timeSeconds` and
  W/O to the wave directions; missing keys reproduce
  the old yaw-only values), source pins, balance scan.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending. No live leg.

## Findings

- F94.1 — The S/W/O keys were already parsed on iOS
  (`WaterPrim.swift`: `windSpeed` clamped 0.1–50,
  `windRotation` normalised, `timeScale` clamped 0–4)
  and already carried on `WaterPrimResolvedParams`;
  this cycle wires them in, it does not re-parse them
  — exactly the trunk's shape (new resolver + per-sync
  application, no parser change).
- F94.2 — Composition order is yaw-then-wind, never
  the reverse: the `yawThenWindComposes` vector (local
  (1, 0), yaw 90 → world (0, 1), wind 90 → (−1, 0),
  W 2 → (−2, 0)) pins it, and the
  `windRotationTurnsDirections` vector pins O = 90
  turning (1, 0) into (0, 1) with no yaw.
- F94.3 — Missing keys reproduce today's values
  exactly: `defaultsPassThrough` resolves to the input
  directions with `timeScale` 1 and
  `scaledTime(10, nil)` = 10 — the old yaw-only
  rotation is the W = 1 / O = 0 special case.
- F94.4 — No base-seed touch (U-67 in flight, NOT
  landed; no WORK-QUEUE claim this cycle).
- F94.5 — s287 honoured: PR #6 merge `9d206282` NOT
  fetched / checked out / mirrored (Joe's go-ahead still
  pending); only the `1e424b26` head state was read via
  API.
