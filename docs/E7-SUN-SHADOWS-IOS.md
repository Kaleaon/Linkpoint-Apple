# Sun shadows — iOS shell-side piece (E-7, design §6, mirror cycle 40)

E-7 sun shadows (design §6), LANDED in Linkpoint-Android remote
main `633acd27` (sessions 251/252/253, COMPLETE ~15:30 CST;
capture note
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/sun-shadows-s251.md`).
Mirrored here per the cycle-39 parity spec
(`hidden_files/cycle39-ios-e7-parity-spec.md` — the lock cleared:
sessions 395/396 both past the 45-minute rule with no completion
line, no repo-tree touches, last session-396 activity ~36 min
before the landing leg started, in `hidden_files/` only).

## What landed (this cycle)

- `Linkpoint/SunShadow.swift` (new) — pure-Swift mirror of the
  trunk's `SunShadow.kt`, function-for-function, reusing
  `CameraVec3` (`CameraPresets.swift`): `resolveSunShadowSplits`
  (viewer formula `pipeline.cpp:10102–10134` verbatim, Float
  throughout), `blurHappySize`, `sunShadowsEnabled` (detail ≥ 1),
  `sunSplitCount` (cap rule, record-only), `resolveSunShadowOptions`
  (square map = max of the two `blurHappySize` results),
  `sunShadowNeedsReapply` (0.02 hysteresis, strict `>`; map-size
  change re-applies unconditionally; first sync always applies).
  Constants: `sunCascades = 4`, `sunShadowDetailMin = 1`,
  `shadowSplitsDefault = 3`,
  `shadowResolutionScaleDefault = 1.0`,
  `shadowSplitExponentDefault = (3, 3, 2)`,
  `sunFirstSplitPadding = 1.25`, `sunSplitApplyEpsilon = 0.02`,
  camera planes near 0.1 / far clip 256 / camera far 1100.
- `Linkpoint/SessionBridge.swift` — sun shadow state beside the
  spot-shadow state: `@Published private(set) var
  sunShadowOptions: SunShadowOptions?` (nil until the view wires
  the scene light) + `@Published private(set) var
  sunShadowsActive: Bool` (the `shadowDetail ≥ 1` gate as the sync
  sees it) + the applied-fractions AND applied-map-size AND
  applied-caster memories, cleared with the lights in
  `clearLights()`; `syncSunShadow(...)` — the trunk's
  `WorldRenderer.syncSunShadows` decision, translated — resolves
  the options for the sync's viewport / camera basis / light
  direction and returns `(options, reapplyOptions,
  reapplyCaster)`. The applied memories advance on that call, so
  a dropped flag loses the apply — the view must not call it
  speculatively. The `shadowDetail` KDoc's "Level 1 is currently
  a no-op" is flipped to landed.
- `Linkpoint/SpotShadow.swift` — the three "later gap" notes
  flipped to landed: the allocation bullet, the level-1 note
  ("The sun casts the 4-split shadow map"), the `NOT IN THIS
  CHUNK` line, the `ShadowDetailLevel` doc, the
  `selectSpotShadowLights` doc.
- `Linkpoint/SpotShadowView.swift` — the Shadow Detail sheet's
  level-1 row note + footer flipped to landed; the SHADOW MAPS
  footer is now the live state (sun shadows on/off + map size +
  fractions when the sync has run, "applies at the next
  environment sync" before it).
- `Linkpoint/FilamentLights.swift` — the sun note flipped to
  landed + a SUN SHADOWS paragraph (the decision, the 1.81
  traps, the cast/receive audit AS LANDED).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `SunShadow.swift` added (fresh ids `…00DB` build file /
  `…00DC` file ref; 62 Swift files, 124 `.swift in Sources`
  occurrences, ids unique).
- `docs/E7-SUN-SHADOWS-IOS.md` (this file) + `docs/MIRROR-CYCLE-40.md`
  + README status line.

## Surface table (base / Android / iOS)

| Piece | Base | Android trunk | iOS (this cycle) |
|---|---|---|---|
| Split formula (viewer verbatim) | — | `SunShadow.kt` `resolveSunShadowSplits` | `SunShadow.swift` `resolveSunShadowSplits` |
| Map size (`BlurHappySize`) | — | `blurHappySize` | `blurHappySize` |
| Gate detail ≥ 1 | — | `sunShadowsEnabled` | `sunShadowsEnabled` |
| Split cap rule | — | `sunSplitCount` | `sunSplitCount` |
| Options resolver | — | `resolveSunShadowOptions` | `resolveSunShadowOptions` |
| Hysteresis 0.02 + map-size re-apply | — | `syncSunShadows` | `syncSunShadow` (bridge) |
| `setShadowCaster` toggle on flip | — | `syncSunShadows` | `syncSunShadow` (bridge) |
| Filament application | — | `setShadowOptions` in place (1.81) | REMAINDER — no Filament world view yet |
| Live sun-shadow leg | — | none (no device) | none (Joe-gated) |

## Decisions (D-E7-1…)

- **D-E7-1** Float throughout. The trunk test's 1e-3 tolerance
  exists because Float 0.1f / 255.9f are not exact; the port
  matches Float, not Double. (One notation difference from the
  coordinator: plane 2 is the Float value 108.0578125, the
  trunk test's hand-computed 108.05828125 — both pass at the
  trunk's 1e-3 tolerance.)
- **D-E7-2** `lightDir` is the direction the light TRAVELS —
  the negative of `EnvironmentLight.lightDirection` (towards
  the body). `syncSunShadow` takes the towards-direction and
  negates it, exactly as the trunk negates
  `Lighting.lightDir`. Overhead sun gives `da = 0`, horizon
  `da = 1` (vectors T2 pin both).
- **D-E7-3** Near/far inputs are the trunk's camera planes
  (near 0.1 / far clip 256 / camera far 1100), NOT the
  viewer's visible-AABB inputs — the deliberate simplification
  the trunk records, carried unchanged.
- **D-E7-4** Bias NOT ported: viewer bias/offset are in viewer
  shadow-map units, not portable to Filament world units —
  Filament defaults, on-device tuning owed, never faked.
- **D-E7-5** Water follows the trunk as landed (cast false /
  receive false) — a recorded viewer deviation, never
  presented as viewer parity. The design §6 audit line
  ("water receives (default)") needs correcting by its owner.
- **D-E7-6** The bridge's `syncSunShadow` advances the applied
  memories on the decision call — the view must honour the
  returned flags at once; a speculative call loses an apply.
- **D-E7-7** The sheet footer shows live state (on/off + map
  size + fractions) once the sync has run, and the
  "applies at the next environment sync" line before it.

## Gaps (G-E7-1…)

- **G-E7-1** Filament Metal application is the renderer
  remainder: `LightManager::setShadowOptions(instance,
  options)` with `mapSize` + `shadowCascades = 4` +
  `setCascadeSplitPositions(fractions)` on the sun light's
  INSTANCE (`getInstance`, 0-guard — never the entity int),
  and `LightManager::setShadowCaster(instance, enabled)` as
  the runtime toggle. No C++ is written in this chunk and no
  shadow map is claimed to exist before the view lands.
- **G-E7-2** No live sun-shadow leg: no Filament world view,
  no device run, no OpenSim proof. Joe-gated.
- **G-E7-3** `RenderShadowSplits` cap below 4 is not surfaced
  in the UI (the shell always renders 4 cascades); the cap
  rule is kept for the record.
- **G-E7-4** Bias tuning owed on-device (D-E7-4).
- **G-E7-5** The viewer's per-split ortho/perspective fit +
  point-cloud culling + 5-tap PCF + blur passes have no
  Filament analogue.

## Open pins (O-E7-1…)

- **O-E7-1** First Xcode build: `SunShadow.swift` compile,
  `syncSunShadow` against the built framework, pbxproj
  integrity (UNVERIFIED-ON-APPLE).
- **O-E7-2** Filament Metal shadow-map application (G-E7-1)
  once the world view lands.
- **O-E7-3** On-device bias tuning + on-screen look
  (Joe-gated).
- **O-E7-4** Live sun-shadow leg vs local OpenSim
  (Joe-gated).

## Test vectors (T1–T13, mirrored from the trunk's `SunShadowTest` 9/9)

`hidden_files/test-vectors/cycle40-ios-e7-vectors.py` —
**155/155 pass** (the cycle-39 harness re-run against the
landed Swift, T10 flipped to post-landing expectations):
T1 noon splits (clip planes 5.123046875 / 32.0875 /
108.05828125 / 256.0 at 1e-3; fractions 0.019629 / 0.125 /
0.421875); T2 exponent follows light direction (overhead
20.1171875 / 64.075 / 144.04375 / 256.0; horizon 80.09375 /
128.05 / 192.025 / 256.0); T3 default exponent is
direction-inert; T4 near/far clamps (0.01 / 16.0; 4.0 /
512.0); T5 strictly increasing, fractions in [0,1]; T6
`blurHappySize` (1920@1.0 → 1936, 1080 → 1088, 1366 →
1376, 100@0.5 → 64, 1920@0.5 → 976, 0 → 16); T7 composed
options (1080p map 1936, small 816); T8 gate + split cap
(0 → off, 1/2 → on; splits 3 → 4, 2 → 3, 1 → 2, 0 → 1, 10
→ 4, −1 → 1); T9 viewer defaults pinned in design §6 E-7
(20/20) + trunk constants (10/10) + trunk test count 9/9;
T9b water false/false as landed; T10 post-landing iOS-tree
state (62 Swift files, 124 Sources, notes flipped,
`SunShadow.swift` present with all symbols, bridge wired,
pbxproj ids unique); T11 wire guard (ScriptDialog 190/191,
zero 430/431 in code); T12 hysteresis (small move no
re-apply, large re-applies, exactly 0.02 does NOT re-apply,
map-size change re-applies, same map size does not);
T13 OpenSim answers HTTP 404.

## Recorded deviations (deliberate, not bugs)

- Water cast/receive false as landed (D-E7-5) — the viewer
  receives on water; the trunk does not.
- Camera planes as near/far inputs (D-E7-3) — the viewer's
  visible-AABB inputs have no trunk analogue.
- Square map from the wider dimension (trunk mapping
  decision — the narrower dimension is oversampled).
- Hysteresis 0.02 (trunk tuning, not a viewer value).

## Remainder (next chunks, NOT this one)

Filament Metal application (G-E7-1), first Xcode build
(O-E7-1), on-device bias tuning (O-E7-3), live leg (O-E7-4).
Unchanged from prior legs: U-67 IN PROGRESS in base (not
re-checked this leg — base-seed untouched); F383.2 stale-KDoc;
O-SD-1/O-SD-2; O-GL-1 rebuilt `.filamat` set; Vercel ingest
deploy.
