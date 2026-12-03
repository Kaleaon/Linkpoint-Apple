# Mirror cycle 92 — iOS leg — Killer Frost water prims: underwater variant when the eye drops below a prim's level

Target: Linkpoint-Android `84017d51`
("feat(app): Killer Frost water prims — underwater variant when
the eye drops below a prim's level", committed
2026-12-03T07:34:27Z, single parent `0985e441`, tree
`993924d9`; 4 files, +189/−20). The trunk's remaining
follow-up from cycle 91 (O91.1): the eye inside a prim's water
volume now swaps that prim's surface to the underwater variant,
per prim — mirroring the region water's swap in
`EnvironmentRenderer`.

## Push

- Parent (cycle-91 follow-up): `ac5f4374`
- Code: `277b64e077b0f168c07e05507e69cfcf217eb845` (local `0989ff1bb65e418f10bbfd258d4152345fa3c297`, tree `13b008e43661408292b46929e81c937036d0267d`)
- Record: `7db9b07234e0bff6918db055a1780e6dcc962632` (local `98671c4122b173da109ad5ef62e270e5b2966362`, tree `65f460e665ceb86bf0cae4d7b76ef472e38f8720`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterPrimRender.swift` — the trunk's `:core`
  `isEyeInsideVolume` (blob `be15f30e…`, 24,740 bytes): ray
  parity along the fixed tilted ray `(1, 0.317, 0.113)` plus
  below the water level; hollow cores read as outside, a yawed
  box is tested by parity not its AABB.
- `Linkpoint/WaterPrimRenderer.swift` — the trunk's app
  underwater swap (blob `1b8a4ec1…`, 25,562 bytes):
  `WaterPrimRendererEntry.underwater` (plan-time flag) +
  `isUnderwaterEffect` (`U0` disables, absent `U` leaves on) +
  `WaterPrimUnderwaterUniforms` (face-0 colour, clarity density
  modified by the `u` fog modifier, `uFogKS`, `uWaterHeight`,
  `uCameraPos`, `uSurfaceAmbient`, `uLightColor`) +
  `syncUnderwater` (uniforms ride every sync; flag flips only
  on change) + `WaterPrimDrawCommand.underwater` /
  `.underwaterUniforms` (the view swaps at slot 0 on the flag
  change) + `resolveWallUniforms` takes the modified fog density
  while underwater.
- `Linkpoint/SessionBridge.swift` — the trunk's `WorldRenderer`
  plan-time flag (blob `8691321d…`, 117,299 bytes):
  `syncWaterPrimDraws` computes `isEyeInsideVolume` while the
  mesh is in hand (live camera eye, plan level, supply world
  transform) and carries it on the entry.
- `docs/WATER-PRIMS-IOS.md` — cycle-92 section: decisions
  D92.1–D92.4, findings F92, divergences, open O92.

## Spec-only (never faked as landed)

- No Filament entity, no water.mat / underwater.mat, no live
  material parameter set on iOS yet (first Xcode build
  pending) — the swap is uniforms + flag, not a live swap.
- No live caller for `syncWaterPrimDraws` yet (no world view
  feeding marked-object supplies); the plan-time flag is
  computed but no eye ever crosses a prim's water on screen
  until the view lands.
- No region-water underwater swap rides along (D92.4 — iOS
  has no `EnvironmentRenderer` yet; it joins when the
  region-water renderer lands).

## Verification

- Cycle-92 iOS vectors tree-mode: **793 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-91's 764/0/1 survives in history). --landed: TBD
- R20 covers the Android target commit (single parent, tree,
  4-file list), SHA-verified trunk blobs (all 4 files), all 6
  new Android `WaterPrimRenderTest` vectors transliterated
  (plus the exact-at-level case from the code comment),
  renderer-state vectors (U0 / absent-U, wall density raw
  above water / modified underwater, underwater uniforms
  resolve, swap flips on crossing and back on exit, no flip
  when unchanged, destroy clears), source pins, balance scan.
- OpenSim probe: passed (grid answering HTTP 404; dotnet
  OpenSim.dll listening on 127.0.0.1:9000).
- No Xcode compile — Apple proof pending. No live leg.

## Findings

- F92.1 — The tilt is the whole edge-avoidance story
  (`(1, 0.317, 0.113)` keeps the ray off axis-aligned face
  planes and shared edges); copied verbatim, not re-chosen.
- F92.2 — The level gate is strict: the eye exactly at the
  level is never inside; the R20 vectors pin it from the code
  comment (the trunk test does not).
- F92.3 — The hollow-core vector runs against a hand-built
  outer + inner box mesh in the Python mirror (no hollow-box
  mesh builder on iOS yet — O92.4).
- F92.4 — `u` (fog modifier, float) and `U` (effect toggle,
  0/1) are different keys, already parsed — this cycle wires
  them into the renderer, it does not re-parse them.
- F92.5 — No base-seed touch (U-67 in flight, NOT landed; no
  WORK-QUEUE claim this cycle).
- F92.6 — Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).
- F92.7 — s287 honoured: PR #6 merge `9d206282` NOT fetched /
  checked out / mirrored (Joe's go-ahead still pending); only
  the `84017d51` delta was read via API.
