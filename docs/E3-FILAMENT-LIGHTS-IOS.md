# E-3 Filament light entities — iOS shell piece (mirror cycle 19)

Swift mirror of the Android E-3 renderer remainder (Kaleaon/Linkpoint-Android
remote main `022cacfc`, local `feca2e9`, sessions 238/239):
`core/scene/FilamentLights.kt` (`FilamentLightsTest` 17/17) +
`app/.../world/WorldRenderer.kt` `syncLights`, against the cycle-5 iOS
`PunctualLight.swift` piece (16-byte 0x20 / 28-byte 0x40 parse,
`selectNearbyLights` resolver, shell-side `lightRegistry`) and the cycle-6
`NearbyLightFader`.

## What landed

- `Linkpoint/FilamentLights.swift` (new): `FilamentLightSpec`
  (world-space position, linear RGB colour, candela, falloff = radius × 1.5
  discard radius, spot cone half-angles, projection texture id reserved for
  the future projector pass); `filamentIntensityCandela` (calibrated to the
  viewer at half the influence size); `spotConeAngles` (outer = fov/2, inner
  = outer hard edge, clamped 0.00873..π/2); spot direction = rotation ×
  (0,0,−1); `resolveFilamentLights` (cap 256 first, then the viewer
  render-time skips: radius ≤ 0, effective colour × intensity < 0.001);
  `FilamentLightSync` (applied-spec tracking by local id — only re-issues
  what moved; point↔spot flip destroys + recreates; `castShadows(false)`
  on every create; teardown destroys entities; `lightsCount`).
- `Linkpoint/PunctualLight.swift`: `LightCandidate` / `NearbyLight` carry
  `rotation` (render rotation, `CameraQuat`, default identity) and
  `NearbyLight` carries the `image` block through — both were added to the
  Android `LightParams.kt` in s238 and the Swift resolver now threads
  them through `selectNearbyLights`.
- `Linkpoint/LightFade.swift`: `FadedNearbyLight` carries `rotation` through
  the fader, so the sync sees the same rotation the resolver saw.
- `Linkpoint/SessionBridge.swift`: `updateLight` takes `rotation` (from
  the base `worldTransform`, once the base E-3 port exposes it);
  `syncFilamentLights(cameraPosition:farClip:frameInterval:deferred:)`
  (the trunk's `syncLights` decision — fader tick every frame, resolve,
  reconcile; returns the actions for the Filament view);
  `teardownFilamentLights()`; `@Published filamentLightCount`
  (the `WorldStats.lights` analogue); `clearLights()` resets the sync.
- `Linkpoint.xcodeproj/project.pbxproj`: 1 new source (19 total).
- README status updated.

## Trunk mapping

| Android trunk (remote `022cacfc`) | iOS shell (this cycle) |
|---|---|
| `FilamentLights.kt`: `FilamentLightSpec` | `FilamentLights.swift`: `FilamentLightSpec` (Double; the trunk is Float — the Filament view converts at the boundary) |
| `LIGHT_FAR_CLIP = 256f` | `lightFarClip = 256` |
| `MAX_SYNCED_LIGHTS = LOCAL_LIGHT_COUNT_DEFAULT` (256) | `maxSyncedLights = localLightCountDefault` (256) |
| `SPOT_CONE_MIN_RAD = 0.00873f`, `SPOT_CONE_MAX_RAD = π/2` | `spotConeMinRad = 0.00873`, `spotConeMaxRad = π/2` |
| `FILAMENT_INTENSITY_CALIBRATION = 0.64f` | `filamentIntensityCalibration = 0.64` |
| `filamentIntensityCandela(params)` | `filamentIntensityCandela(params:)` — same formula, Double |
| `spotConeAngles(image)` | `spotConeAngles(image:)` — same formula |
| `resolveFilamentLights(nearby)` | `resolveFilamentLights(nearby:)` + `resolveFilamentLights(faded:)` (the trunk's `faded.map { NearbyLight(...) }` step, inlined) |
| `WorldRenderer.syncLights(dt)` | `FilamentLightSync.sync(faded:)` + `SessionBridge.syncFilamentLights` |
| `createLightEntity` / `destroyLightEntity` | `FilamentLightSyncAction.create` / `.destroy` — the view owns the real entities; the sync owns the decision |
| `appliedLightSpecs` / `appliedLightVisibility` | `FilamentLightSync.appliedSpecs` / `appliedVisibility` (private) |
| `WorldStats.lights` | `@Published filamentLightCount` |
| `LightFade.kt` fader tick in `syncLights` | `NearbyLightFader` ticked inside `syncFilamentLights` (cycle 6) |

## Candela calibration (verbatim from the trunk)

`filamentIntensityCandela` is chosen so the Filament radiance equals the
viewer's PBR radiance at half the influence size (`lightDist = size/2`,
`size = radius × 1.5`): viewer = 3.25 ×
`legacyDistanceAttenuation(0.5, falloff×0.5)` × colour × alpha; Filament =
candela / d² × (1 − (d/falloff)⁴)² with d = size/2, falloff = size, so the
window is (1 − 0.5⁴)² = 0.87890625 and d² = (0.75×radius)² =
0.5625×radius²; 0.5625 / 0.87890625 = 0.64 exactly. The two reference
points (half-size and full radius) agree within ~7%, so the constant is
robust; the SHAPES differ (Filament inverse-square + quartic window vs
the viewer's legacy ramp), so brightness diverges near the light
(Filament hotter as d→0) and at the edge — documented deviation, not a
bug.

Worked values (verified — see §Test vectors): radius 10, falloff 0.75,
intensity 1 → **55.008264 cd**; radius 5, falloff 1, intensity 0.5 →
**5.777778 cd**; radius 20, falloff 2, intensity 1 → **104.0 cd**.

## FADE-NOTE (pinned)

`LIGHT_FADE_TIME` = 0.2f. Fade scales colour ONLY in the forward path
(`setupHWLights`); in the deferred path fade gates membership only.
iOS already landed `NearbyLightFader` in mirror cycle 6 — the fader exists
and `syncFilamentLights` ticks it every frame, so the per-frame
entity-intensity scaling IS this chunk's sync model
(`intensityCandela × visibility`, the forward-path behaviour, exactly as
the Android trunk does in `WorldRenderer.syncLights`). What is NOT this
chunk: a separate deferred-membership fade — there is no deferred path
on iOS, so there is nothing to gate. A fade tick that moves only the
visibility produces exactly one `intensityOnly` action (S3 below) —
no spec re-issue.

## Traps — do NOT "fix" these

- `mCutoff` unused in the deferred spot path (forward hard-codes
  SpotCutoff 90 + SpotExponent 2); the cone comes from the projection
  texture / FOV, never `mCutoff`.
- Intensity baked into RGB in C++ (`getLightLinearColor` = RGB × alpha);
  Filament splits colour and intensity, so the shell passes linear RGB
  as colour and the calibrated candela as intensity — never multiply
  the colour by alpha here.
- ×3.25 in all three deferred PBR shaders; `pbrCalcPointLightOrSpotLight`
  (×3.0) is NOT called by any deferred shader — 3.25 is the calibration's
  viewer-side factor, not 3.0.
- `DEFERRED_LIGHT_FALLOFF` = 0.5f at `pipeline.cpp:240`; size = radius ×
  1.5; the falloff uniform is the stored value × 0.5.
- 16-per-pass batching is a deferred-G-buffer artefact with no forward
  analogue — batching IS selection + 256 cap (Filament clusters all
  scene lights; Engine max 2048).
- Spot direction = prim −Z after render rotation; position = drawable
  agent position, NO offset; spot projector origin shift affects only
  the projection, not the light centre.
- Rectangular projector (aspect = prim width/height) → circular
  Filament cone is a documented deviation (vertical angle kept).

## iOS parameters

Touch input, single-window phone/tablet form factor, safe areas/notch,
strict app lifecycle and background limits, iOS entitlements/sandbox.
The light sync is per-frame renderer state, not UI: no safe-area or
lifecycle surface. The sync ticks on the renderer's frame clock
(CADisplayLink dt as the `frameInterval` — the `gFrameIntervalSeconds`
analogue, no default, exactly as the fader requires); it never starts
background work and holds no entitlements. `filamentLightCount` is the
only published surface, for diagnostics.

## Test vectors

Run: `python3 /tmp/filament_lights_check.py` (transliteration of the
exact Swift logic — candela, cone, direction, resolver, sync machine).
47 checks, all pass (2026-12-01).

- C1 candela radius 10 / falloff 0.75 / intensity 1 = **55.008264**
- C2 candela radius 5 / falloff 1 / intensity 0.5 = **5.777778**
- C3 candela intensity 0 = 0 (linear in alpha)
- C4 candela radius 20 / falloff 2 / intensity 1 = **104.0**
- C5 calibration identity 0.5625 / 0.87890625 = 0.64 exactly
- K1 cone fov π/2 → (π/4, π/4); K2 fov 0 → clamped (0.00873, 0.00873);
  K3 fov 2π → clamped (π/2, π/2); K4 nil fov → default (π/4, π/4)
- D1 identity rotation → direction (0,0,−1); D2 90° about X →
  (0,1,0); D3 90° about Z → (0,0,−1)
- R1 point spec: not spot, direction nil, falloff = radius×1.5,
  cone (0,0), texture nil, candela = C1
- R2 spot spec: cone (π/4, π/4), direction (0,0,−1), texture carried
- R3 image block with zero UUID (texture nil) is NOT a spot
- R4 radius 0 / −1 skipped; R5 effective colour × intensity < 0.001
  skipped, exactly 0.001 kept; R6 257 candidates → 256 specs,
  first-in order kept
- S1 first frame creates 2 lights; S2 identical second frame → no
  actions; S3 visibility-only change → one `intensityOnly` with
  candela×0.5; S4 radius change, same type → one `reissue`; S5
  point→spot flip → `destroy` + `create`; S6 departed light →
  `destroy`; S7 teardown destroys all, count 0; S8 empty sync on
  empty state → silent

## Verification (this cycle)

- Proper Swift scanner (strings with interpolation + comments handled)
  over all Swift files: balanced.
- pbxproj referentially validated: all ids unique (dedup check kept
  from cycle 15), all sources in the Sources phase, all files on disk
  have refs + build files.
- Test vectors above: `/tmp/filament_lights_check.py`, 47/47 pass.
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 = grid
  listening); no live login leg — the light surface is session-local
  and the registry is empty until the base E-3 port lands.
- NO Xcode compile here — label Apple proof pending (TODO
  first-Xcode-build: framework module name,
  `ViewerSession.scene` / `SceneStore.snapshot()` /
  `SimObject.hasLight` export shapes, XCFramework not built).

## Known precondition — record, don't fake

The base core decodes no 0x20/0x40 payloads (only `hasLight`) and base
`SimObject` has no `light` / `lightImage`, so the shell registry is
empty on the live grid until the base E-3 port lands. `updateLight` is
the shell-side half of that port; the core half (parse the payloads in
`ObjectDecoder`, expose them on `SimObject`, feed `worldTransform`
rotation) is a base follow-up, not this chunk. Until then
`syncFilamentLights` returns `[]` on the live grid — the sync is
verified by the vectors above, not by a live light leg.

## Open remainder (not this chunk)

- Projection texture / focus / ambiance (no Filament light-cookie API;
  the texture id rides in the spec for the future projector pass).
- Spot shadows (viewer has 2 spot shadow maps gated by
  RenderShadowDetail > 1).
- The Filament view's real `LightManager` calls (entity creation,
  `setPosition` / `setColor` / `setIntensityCandela` / `setFalloff` /
  `setDirection` / `setSpotLightCone`, entity destruction) consuming
  `FilamentLightSyncAction`.
- HUD-attachment exclusion (no attach-point decode — a HUD light would
  illuminate from the avatar's position, same flagged gap as the trunk).
- First Xcode build (framework module name + interop pins +
  XCFramework link), Simulator/device login + live light observation.
