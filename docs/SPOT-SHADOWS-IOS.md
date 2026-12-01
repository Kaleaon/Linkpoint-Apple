# Spot shadows — iOS shell-side piece (E-3, design §6, mirror cycle 25)

The viewer's 2 spot shadow maps, gated by `RenderShadowDetail` > 1,
over the Android trunk (Kaleaon/Linkpoint-Android remote main
`5c28af5b`, local `22095e8`, sessions 241/242), translated into iOS
parameters (never a copy of the Kotlin/Compose code).

## What landed (this cycle)

- `Linkpoint/SpotShadow.swift` (new) — the pure resolver mirror:
  `maxSpotShadows` 2, `spotShadowDetailMin` 2, `shadowDetailDefault`
  2, `shadowDetailMax` 2, `minShadowDistance` 0.001,
  `spotShadowEvalPoint` (the doubly-offset point),
  `spotShadowPriority` (the `(radius/distance)²` projected-area
  proxy), `selectSpotShadowLights` (spots only, top 2, gated on
  detail ≥ 2, ties keep input order via an explicit index
  tie-break), the three viewer-labelled levels in
  `shadowDetailLevels`, `shadowDetailClamped`.
- `Linkpoint/FilamentLights.swift` — `FilamentLightSpec` gains
  `radius` (the `LightParams` radius; the priority uses it);
  `FilamentLightSyncAction.create` gains `castsShadow`;
  `FilamentLightSync` gains `appliedShadow` tracking and its
  `sync` takes `camera` / `cameraAt` / `shadowDetail`, selects
  the ≤ 2 winners per frame, and rebuilds an entity on a
  shadow-slot flip (Filament 1.53.4 has no `setCastShadows`).
- `Linkpoint/SessionBridge.swift` — the global shadow-detail
  setting (`UserDefaults`, `linkpoint.shadowDetail`, default 2,
  clamped 0...2): `@Published shadowDetail` +
  `setShadowDetail(_:)` + published `spotShadowWinners`;
  `syncFilamentLights` takes `cameraAt` (the view's lookAt
  direction, default `[0, 0, -1]`) and passes the bridge's
  detail through; `clearLights` clears the winners.
- `Linkpoint/SpotShadowView.swift` (new) — the Settings GRAPHICS
  SHADOW DETAIL sheet: the three viewer-labelled rows as live
  rows (a tap writes the global value at once), the live winner
  count, and the honest lines (level 1 reserved; spot shadows
  arrive with the 3D view; slot changes snap).
- `Linkpoint/LinkpointApp.swift` — "Shadow detail" button + sheet.
- `project.pbxproj` — both new files in Sources (fresh ids
  `...600A5`–`...600A8`, above the verified max `...600A4`).

## Surface table (base / Android / iOS)

| Surface | Android trunk (remote `5c28af5b`) | iOS (this cycle) |
|---|---|---|
| Constants: 2 maps, gate ≥ 2, default 2 | `core/scene/SpotShadow.kt:30` `MAX_SPOT_SHADOWS`, `:33` `SPOT_SHADOW_DETAIL_MIN`, `:36` `SHADOW_DETAIL_DEFAULT`, `:50` `MIN_SHADOW_DISTANCE` | `SpotShadow.swift` `maxSpotShadows`, `spotShadowDetailMin`, `shadowDetailDefault`, `minShadowDistance` |
| Doubly-offset eval point | `SpotShadow.kt:54` (`position + direction × r − cameraAt × r`) | `SpotShadow.swift` `spotShadowEvalPoint` |
| Priority `(radius/distance)²`, clamped | `SpotShadow.kt:52–60` | `SpotShadow.swift` `spotShadowPriority` |
| Selection: spots only, top 2, stable ties | `SpotShadow.kt:73–89` | `SpotShadow.swift` `selectSpotShadowLights` (explicit index tie-break — Swift's `sorted(by:)` stability is not relied on) |
| `FilamentLightSpec.radius` | `core/scene/FilamentLights.kt:95`, set `:155` | `FilamentLights.swift` `radius` field, set in `resolveFilamentLights` |
| Per-frame selection + camAt | `WorldRenderer.kt:383–384` (`camAt` from lookAt target, `:383`; winners `:384`) | `SessionBridge.syncFilamentLights` (`cameraAt` param, default `[0, 0, -1]`; the Filament view passes its lookAt direction) |
| Rebuild-on-flip + applied shadow state | `WorldRenderer.kt:109` `appliedLightShadow`, `:397–399` flip condition, `:417` store, `:431–439` `createLightEntity(..., castsShadow)` | `FilamentLights.swift` `FilamentLightSync.appliedShadow`, `sync` flip condition, `.create(..., castsShadow:)` |
| Setting storage, default 2, clamp 0...2 | `Prefs.kt:54` (`shadow_detail`, `SHADOW_DETAIL_DEFAULT`); `ViewerHost.kt:62`, `:112` | `SessionBridge.Prefs.shadowDetail` (`linkpoint.shadowDetail`, `UserDefaults` — global, not per-account); `shadowDetail`, `setShadowDetail(_:)` |
| Settings rows (0/1/2, viewer labels) | `MoreScreens.kt:163` collect, `:214` radio rows | `SpotShadowView.swift` Picker over `shadowDetailLevels` |
| Setting → renderer flow | `WorldScreen.kt:38–39` (`LaunchedEffect` → `renderer.shadowDetail`); `WorldRenderer.kt:168` | `syncFilamentLights` reads `bridge.shadowDetail` per call — no separate flow file; the Filament view calls the sync per frame |
| Prim cast+receive | `WorldRenderer.kt:604` (`Drawn` `castShadows(true).receiveShadows(true)`) | NOT BUILT — no `Drawn` renderables in this tree; the Filament world view owns it (see Remainder) |
| Terrain cast | `Terrain.kt:112` (`castShadows(true)`) | NOT BUILT — no `Terrain` renderable in this tree; the Filament world view owns it (see Remainder) |
| Environment dome false/false | `WorldRenderer.kt:603` (comment; `EnvironmentRenderer` unchanged) | NOT BUILT — no environment dome in this tree; the world view keeps it false/false (see Remainder) |
| Sun stays `castShadows(false)` | `WorldRenderer.kt` (sun never passes `castsShadow=true`; level-1 no-op) | Same — no sun entity exists in this tree; the sun is `EnvironmentLight` direction + diffuse only (see Remainder) |

Base: linkpoint-base has no spot-shadow surface in commonMain —
the trunk's `SpotShadow.kt` is app-side (Android `core` module),
and the iOS mirror is shell-side for the same reason. No
WORK-QUEUE claim, no base write.

## iOS parameters (translation, never a copy)

- **Global setting, not per-account.** The viewer's
  `RenderShadowDetail` is viewer-wide, so iOS keeps it in
  `UserDefaults` under `linkpoint.shadowDetail` — the same
  global-preference precedent as the grid key / remembered name
  (`SessionBridge.Prefs`). The per-account file pattern
  (CameraPreset / MotionInterpolation / Language stores) was
  deliberately NOT used: a per-account shadow detail would
  invent a behaviour the viewer does not have.
- **Sheet-per-section settings.** There is no unified Settings
  screen in the iOS shell yet (session 361 F361.10), so Shadow
  Detail is its own sheet from the connected view, like Camera /
  Text Mode / LOD / Voice moderation / Privacy / Motion
  Smoothing / Language. SwiftUI Picker, no UIKit; safe areas /
  notch are the sheet's own.
- **Live rows, not the U-68 disabled shape.** The setting is
  stored globally and the bridge publishes it, so a tap
  persists immediately and the next sync re-selects — there is
  no save button and nothing staged. The rows are live at the
  model layer; what is NOT live yet is the Filament shadow map
  itself (no world view), and the sheet says so.
- **Double math, `[Double]` triples.** The resolver works in
  Double over the shell's `FilamentLightSpec` convention
  (position / direction as `[Double]`, Z up), matching
  `LightParams` / `FilamentLights.swift`; the Filament view
  converts to Float at the boundary. The trunk's Float math is
  the same formula — the goldens below agree to the stated
  tolerances in both precisions.
- **Explicit stable ties.** Kotlin's `sortedByDescending` is
  stable; Swift's `sorted(by:)` stability is not relied on —
  the comparator breaks priority ties by input index, so ties
  keep input order by construction, matching the viewer's
  insertion sort in `setupSpotLight`.

## Test vectors (T1–T12, mirrored from the trunk's `SpotShadowTest` 12/12)

Convention for every vector below: camera at the origin
(`[0, 0, 0]`), camera looking down −Z (`cameraAt [0, 0, -1]`),
radius 5 and direction (0, 0, −1) unless stated. Vectors are
verified by `hidden_files/test-vectors/cycle25-ios-spot-shadows-vectors.py`
(a Python transliteration of the Swift resolver, checked
against these goldens — the Swift itself is verified by the
balance scanner + source pins, never by running Swift here).

- **T1 gateOffBelowTwo** — one spot at (0,0,10): detail 0 → ∅;
  detail 1 → ∅. `SPOT_SHADOW_DETAIL_MIN` = 2.
- **T2 gateOnAtTwoAndAbove** — same spot: detail 2 → {1};
  detail 3 → {1}. `SHADOW_DETAIL_DEFAULT` = 2.
- **T3 pointLightsNeverWin** — point (localId 1, radius 20) at
  (1,0,0) vs spot (localId 2, radius 5) at (0,0,50): detail 2 →
  {2}. A huge close point still loses to a small far spot.
- **T4 capIsTwoHighestPriorities** — spots at (0,0,30) id 1,
  (0,0,10) id 2, (0,0,20) id 3: detail 2 → {2, 3}.
  `MAX_SPOT_SHADOWS` = 2.
- **T5 emptyAndNoSpotsAreEmpty** — ∅ → ∅; one point at the
  origin → ∅.
- **T6 priorityGoldenAtDoublyOffsetPoint** — spot at (0,0,5),
  radius 5, shining −Z: eval = (0,0,5) + (0,0,−5) − (0,0,−1)×5
  = (0,0,5), d = 5, priority = (5/5)² = 1.0 exactly.
- **T7 closerBeatsFartherAtEqualRadius** — spots at (0,0,10) /
  (0,0,20) / (0,0,30), radius 5: priority(10) > priority(30);
  selection over [far, mid, near] → {1, 2}.
- **T8 biggerBeatsSmallerAtEqualDistance** — radius 10 vs
  radius 2, both at (0,0,20): priority(big) > priority(small).
- **T9 doubleOffsetDecides** — position (10,0,0), radius 2,
  camera looking −Z. Shining −X → eval (8,0,2), d = √68,
  priority 4/68 ≈ 0.0588235; shining −Z → the offsets cancel,
  eval (10,0,0), d = 10, priority 0.04 exactly; shining +X →
  eval (12,0,2), d = √148, priority 4/148 ≈ 0.0270270.
  Selection over [away, sideways, towards] → {1, 2}. The −Z
  case pinning eval to the light position is the double-offset
  rule showing: without the camera-at pull-back it would score
  (2/√104)² instead.
- **T10 tiesKeepInputOrder** — three identical spots at
  (0,0,10), ids 5/6/7: → {5, 6}. The stable sort keeps the
  first two in input order, matching the viewer's insertion
  sort.
- **T11 radiusZeroScoresZero** — spot radius 0 at (0,0,1):
  priority 0; selection over [zero(1), normal(2) at (0,0,50),
  nearer(3) at (0,0,10)] → {2, 3}.
- **T12 cameraOnEvalPointIsFinite** — spot at the origin,
  radius 5, shining −Z, camera at the origin looking −Z: eval
  = (0,0,0) + (0,0,−5) − (0,0,−1)×5 = (0,0,0), distance clamps
  to 0.001, priority = (5/0.001)² = 25,000,000 — finite, not
  infinite/NaN.

Plus the sync vectors (verified the same way, against the
`FilamentLightSync` state machine):

- **S1 createCarriesShadowFlag** — three spots (ids 1/2/3 at
  (0,0,10) / (0,0,50) / (0,0,20)) + one point (id 4), all new:
  creates carry `castsShadow` true / false / true / false
  respectively (the two nearest spots win; the point never
  casts).
- **S2 slotFlipRebuilds** — a spot that held a slot loses it
  (a nearer spot arrives): destroy + create with
  `castsShadow` false; the newcomer creates with true. No
  reissue ever changes a shadow flag.
- **S3 slotHoldIsSilent** — a winner that keeps its slot with
  an unchanged spec emits nothing (no destroy, no create, no
  reissue) — the sync does not churn the shadow map.
- **S4 gateOffClearsWinners** — detail drops 2 → 1: both
  winners rebuild with `castsShadow` false; `spotShadowWinners`
  is empty.
- **S5 teardownClearsShadow** — teardown destroys all and
  clears the applied shadow state; a later sync starts clean.

## Recorded deviations (deliberate, not bugs)

- **Slot changes snap.** The viewer's `PROJECTOR_SHADOW_FADE`
  cross-fade (`pipeline.cpp:9207–9213`, applied in
  `generateSunShadow` `:10530–10553`) has no Filament analogue.
  `LightFade` still fades the light's intensity; only the
  shadow appears/disappears with the slot. Same deviation as
  the trunk.
- **Forward analogue, not viewer parity.** The viewer has NO
  forward-path spot shadows (`generateSunShadow` returns if
  `!sRenderDeferred`, `pipeline.cpp:9915`); the trunk is
  forward. Filament's native shadow-casting spot lights stand
  in for the viewer's 2 deferred spot maps. The selection rule
  is ported exactly; the 5-tap `pcfSpotShadow` sampling
  (`shadowUtil.glsl:73–95`) has no Filament analogue — Filament
  does its own PCF.
- **Level 1 was a no-op until mirror cycle 40.** The sun's
  4-split shadow maps LANDED in E-7 (`SunShadow.swift` + the
  bridge's `syncSunShadow`; see `docs/E7-SUN-SHADOWS-IOS.md`) —
  the Filament Metal application is the renderer remainder.
- **Ties by input index.** See "iOS parameters" — the explicit
  tie-break, not a stdlib stability claim.

## Remainder (next chunks, NOT this one)

- **Filament world view** — the real `LightManager` calls
  (entity creation with `Builder.castShadows(castsShadow)`,
  `setPosition` / `setColor` / `setIntensityCandela` /
  `setFalloff` / `setDirection` / `setSpotLightCone`, entity
  destruction), the prim `Drawn` cast+receive flip and the
  terrain cast flip (the trunk's `WorldRenderer.kt:604` /
  `Terrain.kt:112`), and the environment dome staying
  false/false. Until it lands, the sync decision is computed
  per frame and nothing is rendered — no shadow leg is faked.
- **Projection texture / focus / ambiance** — no Filament
  light-cookie API; a spot renders as a plain cone. The texture
  id rides in the spec for the future projector pass.
- **Sun shadows** — LANDED in mirror cycle 40 (E-7,
  `docs/E7-SUN-SHADOWS-IOS.md`); the Filament Metal
  application is the renderer remainder.
- **HUD lights** — indistinguishable (no attach-point decode);
  a HUD light would cast from the avatar's position.

## Open pins (first Xcode build, UNVERIFIED-ON-APPLE)

- O-SS-1 `linkpoint_base` module name + XCFramework link (the
  whole tree's standing pin — this chunk is Foundation-only).
- O-SS-2 The Filament view's `LightManager` call shapes
  (`Builder.castShadows`, `setCastShadows` absence confirmed
  only from the trunk's `LightManager.h:465` citation, not from
  a Metal-side header read here).
- O-SS-3 `cameraAt` wiring: the Filament view must pass its
  lookAt direction (target − camera position, normalised) per
  frame; the `[0, 0, -1]` default is the test-vector
  convention for callers with no camera yet, never a live
  camera.
- O-SS-4 No core C-ABI shadow-detail getter is needed: the
  setting is shell-side (Android's `Prefs.shadowDetail` is
  app-side too), and the sync reads the bridge's published
  value — nothing in linkpoint-base was touched or is owed.
