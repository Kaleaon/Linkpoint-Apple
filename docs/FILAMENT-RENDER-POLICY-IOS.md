# Filament Render Policy — iOS

Mirror cycle 369. The iOS mirror of the Android trunk's Filament
post-processing / view-fog / sky-dome policy from commit
`853f4c00de4f3b547d96b8634549550af847167a` ("feat(materials):
enable depth culling and correct sky dome clipping", Android 2.0.5
/ v2.0.0.107, parent `d7557524`, remote main `fe51689d` is a
README-only marker on top), in iOS parameters: a pure-Swift policy
model + test vectors + this spec, never an Android copy. The
materials half of 853f4c00 ONLY — the UI-shell half
(`ClassicAppShells` / `LiquidGlassShaders` / `SkinNativeControls` +
UI deltas) is cycle 370, not this file.

There is no live Filament integration on iOS yet — this piece
CREATES the policy the future Filament-on-Metal backend resolves
its per-frame post-processing against; it does not change an
existing integration. No Xcode here — UNVERIFIED-ON-APPLE until
the first Xcode build (Apple proof pending).

## What landed (staged, cycle 369)

- `FilamentRenderPolicy.swift` — `FilamentPostProcessPlan` /
  `FilamentViewFogPlan` / `RenderDebugFilter` /
  `RenderPipelineTelemetry` (+ `markdownSection`) /
  `EnvironmentLayerVisibility` / `FilamentRenderPolicy` (5
  resolvers + 7 constants). Pure Swift, no renderer consumes it yet.
- `FilamentRenderPolicyTests.swift` — 8 XCTest cases mirroring the
  Android goldens (not executed here — no Xcode).
- `FilamentRenderPolicyVectors.py` — the same goldens as an
  executable Python mirror (run it for the counts).
- `SceneDiagnosticsSnapshot.swift.patch` — adds the
  `pipelineTelemetry` field to the live
  `SceneDiagnosticsSnapshot` (`RenderBackendSelector.swift:464`) +
  threads it through `buildSnapshot`.
- `FilamentRenderPolicy-853f4c00.kt` (202 lines, blob
  `f47c352809351d7503764806cfec7bf09adcfa34`),
  `FilamentRenderPolicyTest-853f4c00.kt` (247 lines, blob
  `0e269174ff519629b8cdc5fe108f3da6fb9804b3`),
  `FilamentAtmosphereMaterialsTest-853f4c00.kt` (96 lines, blob
  `4ab3292253679f7cf125f0d90c0226b97b8870d0`) — pinned Android
  sources, fetched via the GitHub API at the commit.

## Android source pins (verified this cycle via the GitHub API)

- `FilamentRenderPolicy.kt` (added, 202 lines) — plans `:13-48`,
  policy object `:56`, constants `:62-74`, `resolvePostProcess`
  `:80-130`, `resolveViewFog` `:131-175`,
  `resolveDynamicResolutionEnabled` `:176-181`,
  `resolveGodRaysStrength` `:182-192`, `resolveSkyAuroraStrength`
  `:193-202`.
- `SceneDiagnostics.kt` (+43) — `RenderDebugFilter` new fields
  (new-file `:33-38`), `hasActiveOverrides` (`:48-65`),
  `RenderPipelineTelemetry` (`:212-229`), snapshot field (`:255`),
  formatter telemetry section (`:682-699`).
- `FilamentRenderPolicyTest.kt` (added, 247 lines) — view-fog
  default `:48-70`, view-fog opt-in `:71-87`, post-process
  `:88-130`, god-rays / aurora / dyn-res `:131-186`, filter
  overrides `:187-197`, formatter `:198-247`.
- `FilamentAtmosphereMaterialsTest.kt` (added, 96 lines) — the
  four-material parse test + the clouds / stars-aurora-god-rays
  string goldens.
- `EnvironmentRenderer.kt` (+34/-12) — `setLayerVisibility`
  (new-file `:113-119`), `updateAurora` effective strengths
  (`:496-521`), `activeGodRaysStrength` (`:113`),
  `bindCloudNoise` / `bindStarBloom` clouds-stars gates
  (`:788`, `:848`).
- `Materials.kt` (+4/-4) — clouds / stars via
  `MobileMaterialCompiler.loadOrCompile(..., preferSourceOverAsset = true)`
  with `load(...)` fallback (`:153-156`).
- `WorldRenderer.kt` (+94/-44) — `appliedPostProcessPlan` /
  `appliedViewFogPlan` (`:309-310`), `renderDebugFilter` setter
  wiring `showCloudsAndStars` (`:348-356`), dynamic-resolution
  resolve (`:666-672`), aurora/god-rays resolve (`:1217-1238`),
  `syncGlow` via `resolvePostProcess` (`:3261-3289`),
  `syncAuroraFog` via `resolveViewFog` (`:3292-3316`), telemetry
  build (`:3773-3797`), snapshot field (`:3828`).
- `GlesWorldRenderer.kt` (+18/-1) — GLES telemetry literal
  (`:338-357`: backend "OpenGL ES 3.0" / "OpenGL ES 2.0",
  toneMapping ACES/DIRECT, bloom levels 2, highlight 1.0) and the
  god-rays `showGodRays` gate (`:1397`).
- `GlesSceneDiagnostics.kt` (+2), `SharedSceneDiagnostics.kt`
  (+2) — the `pipelineTelemetry` parameter threaded through.
- `materials/clouds.mat` (+9/-5), `materials/stars.mat` (+4/-4)
  — the shared `.mat` sources (see §5).
- `app/src/main/assets/materials/{aurora_sky,clouds,god_rays,stars}.mat`
  — the mobile-compiled overrides (see §7).

## Base / Android surface table

| Surface | Android / base location | iOS location | Status |
|---|---|---|---|
| `FilamentRenderPolicy` + 5 resolvers + 5 constants | `core/.../scene/FilamentRenderPolicy.kt:56-202` | `FilamentRenderPolicy.swift` (staged) | Mirrored, vectors pass |
| `FilamentPostProcessPlan` / `FilamentViewFogPlan` | `FilamentRenderPolicy.kt:13-48` | `FilamentRenderPolicy.swift` (staged) | Mirrored |
| `RenderDebugFilter` new toggles + defaults | `SceneDiagnostics.kt:33-38` | `FilamentRenderPolicy.swift` (staged) | Mirrored (bounded — see §6) |
| `RenderDebugFilter.hasActiveOverrides` | `SceneDiagnostics.kt:48-65` | `FilamentRenderPolicy.swift` (staged) | Mirrored over carried fields only |
| `RenderPipelineTelemetry` (15 fields) | `SceneDiagnostics.kt:212-229` | `FilamentRenderPolicy.swift` (staged) | Mirrored |
| Snapshot `pipelineTelemetry` field | `SceneDiagnostics.kt:255` | `SceneDiagnosticsSnapshot.swift.patch` (staged) | Patch staged, not applied |
| Formatter telemetry section | `SceneDiagnostics.kt:682-699` | `RenderPipelineTelemetry.markdownSection` (staged) | Mirrored, same strings/number formats |
| `setLayerVisibility(showSky:showWater:showCloudsAndStars:)` | `EnvironmentRenderer.kt:113-119` | `EnvironmentLayerVisibility` model (staged) | Model only — GAP G-369-1, no bridge surface yet |
| `updateAurora` effective strengths | `EnvironmentRenderer.kt:496-521` | `resolveSkyAuroraStrength` / `resolveGodRaysStrength` (staged) | Mirrored (resolver half) |
| `activeGodRaysStrength` | `EnvironmentRenderer.kt:113` | — | Renderer leg (needs the Metal world view) |
| `resolveGlowBloom` / `glowBufferResolution` | `core/.../scene/Glow.kt:208,279-291` | `Glow.swift:277,345` (live) | Already mirrored (pre-existing) |
| `GLOW_FILAMENT_LEVELS_MIN = 3` / `GLOW_RESOLUTION_POW_DEFAULT = 9` | `Glow.kt:144,197` | `glowFilamentLevelsMin = 3` / `glowResolutionPowDefault = 9` (`Glow.swift`) | Already mirrored (pre-existing) |
| `AuroraAtmosphereFrame` / `AuroraRenderSettings` | `core/.../env/AuroraAtmosphere.kt` | `AuroraAtmosphere.swift:83,126` (live) | Already mirrored (pre-existing) |
| `CAMERA_FAR = 1100` | `WorldRenderer.kt` (`resolveViewFog` call site) | `sunShadowCameraFar = 1100.0` (`SunShadow.swift:169`, live) | Already mirrored (pre-existing) |
| Sky-dome `.mat` sources | `materials/*.mat` + `app/.../assets/materials/*.mat` | — (no `.mat` files in the iOS tree) | TODO(first-Xcode-build), §7 |
| GLES renderer (`GlesWorldRenderer` / `GlesSceneDiagnostics`) | `world/gles/*` | — | NO iOS equivalent — iOS is Metal-only |
| Telemetry display UI | `WorldDiagnosticsPanel.kt` (+100, cycle 370) | — | Cycle 370, not this leg |

## The policy, resolver by resolver

Constants (all pinned by `testPolicyConstantsPin`):
`REVERSED_Z_FAR_PLANE_NDC = 0.0`, `MAX_BLOOM_HIGHLIGHT_CLAMP = 4.0`,
`MAX_FILAMENT_BLOOM_STRENGTH = 0.28`, `SAFE_FILAMENT_BLOOM_LEVELS = 3`
(`GLOW_FILAMENT_LEVELS_MIN`), `MAX_FILAMENT_GOD_RAYS_STRENGTH = 0.45`.
Sky-dome radius 1050 m, camera far 1100 m (see §5).

- **resolvePostProcess** — bloom is active iff `glowOn &&
  filter.showFilamentBloom && settings.bloomStrength > 0.01 &&
  requestedStrength > 0.01` (`requested = frame?.bloomStrength ??
  settings.bloomStrength`). Off plan: post-processing off, bloom
  off, strength 0, resolution `glowBufferResolution(9)` = 512,
  levels 3, threshold true, highlight 4.0, anamorphism 1.0, lens
  flare off, additive, tone mapping "OFF". On plan: `safeStrength =
  (requested * 0.35)` clamped `[0.02, 0.28]`, then
  `resolveGlowBloom(true, GlowSettings(strength: safeStrength))`;
  strength capped at 0.28, resolution capped at 384, levels 3,
  tone mapping "LINEAR". Golden: extreme frame (bloom 1.5) →
  strength exactly 0.28, resolution exactly 384.
- **resolveViewFog** — enabled iff `filter.showFilamentViewFog &&
  !frame.underwater && frame.fogDensity > 0.0005`. Off plan: all
  zeros, `cutOffDistance = +∞`, `inScatteringSize = -1`,
  `fogColorFromIbl = false`. On plan: distance 36,
  `cutOff = (drawDistance * 1.10)` clamped `[64, max(cameraFar - 40, 64)]`,
  `maximumOpacity = (fogDensity * 14)` clamped `[0.04, 0.45]`,
  `density = (fogDensity * 0.25)` clamped `[0.0005, 0.012]`,
  height 0, heightFalloff 0, in-scattering start 0 / size -1,
  IBL fog color off, horizon color clamped `[0, 1]`. Golden:
  fogDensity 0.5, draw 128, far 1100 → maxOpacity 0.45, density
  0.012, cutOff 140.8, color (0.75, 0.82, 0.95). Z-up rule: view
  fog is off by default because Filament's `View.FogOptions` is
  Y-up and Linkpoint world space is Z-up.
- **resolveDynamicResolutionEnabled** — `userEnabled &&
  filter.enableDynamicResolution`.
- **resolveGodRaysStrength** — 0 unless `showSky &&
  filter.showSky && filter.showGodRays && isolatedLocalId == nil`
  and the raw value is finite and `> 0.005`; else
  `(raw * 0.65)` clamped `[0, 0.45]`. Golden: raw 1.0 → 0.45.
- **resolveSkyAuroraStrength** — 0 unless `showSky &&
  filter.showSky && filter.showSkyAurora && isolatedLocalId == nil`
  and the raw value is finite and `> 0.005`; else raw clamped
  `[0, 1]`. Golden: raw 0.75 → 0.75.

TRANSLATION NOTE (fog horizon color): the trunk reads it with
`getOrElse` defaults `(0.6, 0.7, 0.85)` for a short `FloatArray`;
iOS `fogHorizonColor` is a full `SIMD3<Float>`, so the default
branch is unreachable here and the components are clamped `[0, 1]`
directly. Same numbers, no behaviour change.

## Sky-dome / depth-culling parity spec (Filament on Metal)

The four atmospheric materials share one invariant, and the 853f4c00
commit is the fix for the bug it replaces: under Filament's
reversed-Z depth buffer (`1.0` = near, `0.0` = far), the old
`clip.xyww` far-plane pin put `z/w = 1.0` — the NEAR plane — so sky
layers drew over foreground geometry instead of behind it. The fix
projects the dome onto a real 1050 m sphere through Filament's
active projection matrix and lets hardware depth testing do the
occlusion. iOS consumes the same Filament 1.81 materials on Metal,
so the same numbers apply; the Metal backend reads the same
reversed-Z depth.

| Material | Vertex (dome / depth) | Fragment (discard / output) |
|---|---|---|
| `aurora_sky.mat` | `depthCulling : true`; `getClipFromWorldMatrix() * (cameraPos + position * 1050.0)`; `worldPosition = clip` | `elev <= 0.05 \|\| uAuroraStrength <= 0.005` → `discard`; output `vec4(auroraCol * alpha, alpha)` |
| `clouds.mat` | `depthCulling : true`, `blending : transparent`; same 1050 m projection | `uCloudScale < 0.001` → `discard`; `alpha1 <= 0.001` → `discard`; premultiplied `vec4(mapped * alpha1, alpha1)` — never the old `vec4(toneMapSky(color), alpha1)` |
| `stars.mat` | `depthCulling : true`; `getWorldCameraPosition() + p * 1050.0` (after Z rotation by `uStarAngle`) | `col.a <= 0.001` → `discard`; `vec4(col.rgb * col.a, col.a)` |
| `god_rays.mat` | `depthCulling : true`; `getClipFromViewMatrix() * vec4(0, 0, -1050, 1)` → `worldPosition = (p.xy, farClip.z / farClip.w, 1)` | `uRayStrength <= 0.005` → `discard`; `intensity <= 0.002` → `discard`; retune: `radialDecay = exp(-dist * 2.45) * (0.35 + 0.90 * pattern)` (was 2.15 / 0.45+0.95), `coreGlow = exp(-dist * 9.0) * 0.24` (was 7.5 / 0.42), `intensity = clamp((radial + core) * mask * strength * 0.42, 0, 0.45)` (was 0.52 / 0.85) |

Common to all four: `depthCulling : true`, `depthWrite : false`,
`vertexDomain : device`, NO `clip.xyww` anywhere. The Android
`FilamentAtmosphereMaterialsTest` pins exactly these strings; the
iOS-side check is the first-Xcode-build rebuild of the shared
`.filamat` set from the corrected sources (§7).

Numbers that travel with the materials: dome 1050 m
(`< CAMERA_FAR = 1100 m`, `> max drawDistance = 512 m`); god-rays
discard threshold `uRayStrength <= 0.005` (same as the aurora
`0.005` gate); cloud alpha discard `alpha1 <= 0.001`; star alpha
discard `col.a <= 0.001`; god-rays intensity discard `<= 0.002`.

## Environment layer visibility + god-rays gate

Android `EnvironmentRenderer.setLayerVisibility(showSky:showWater:showCloudsAndStars:)`
(default `showCloudsAndStars = true`): cloud + star entities
leave the scene when `!showSky || !showCloudsAndStars`; aurora +
god-ray entities leave only when `!showSky`; water follows
`showWater` alone. `updateAurora` takes effective strengths
(`resolveSkyAuroraStrength` / `resolveGodRaysStrength` results,
defaulting to the frame's own strengths) and tracks
`activeGodRaysStrength` (0 when the rays leave the scene);
`bindCloudNoise` / `bindStarBloom` also gate on
`cloudsAndStarsVisible`. The GLES renderer adds the same
`showGodRays` gate to its god-rays draw (`GlesWorldRenderer.kt:1397`).

GAP G-369-1 (recorded, never faked): the iOS `SessionBridge` has
NO layer-visibility surface — no `setLayerVisibility`, no
`showSky` / `showWater` / `showCloudsAndStars` property anywhere in
the bridge (verified this cycle; only the environment-map /
refraction-map / glint / underwater binds exist). The staged
`EnvironmentLayerVisibility` model carries the Android signature
as a pure value the Metal world view consumes; the bridge surface
is a TODO(first-Xcode-build) item for the renderer leg.

## Material sources vs mobile-compiled overrides

Android loads the clouds / stars layers via
`MobileMaterialCompiler.loadOrCompile(engine, context, name,
preferSourceOverAsset = true)` with a `load(name)` fallback
(`Materials.kt:153-156`): the `.mat` SOURCE under
`app/src/main/assets/materials/` is compiled on-device when it is
newer than the cached `.filamat`, so the corrected sources in
853f4c00 take effect without a rebuild. The shared sources under
`materials/` carry the same corrections for the other shells.

iOS has no equivalent yet: no `.mat` files in the repo, no filamat
step (BF-181-2, same as `AuroraAtmosphere.swift`), and the iOS
`.filamat` set is the shared compiled set (13 assets, v81 —
`FilamentVersion.swift`). TODO(first-Xcode-build): decide whether
iOS compiles the shared `materials/*.mat` sources for Metal via
matc at build time (preferred — same sources, same corrections) or
consumes the mobile-compiled `.filamat` overrides the Android
loader produces. Do NOT invent a Metal material pipeline here: no
matc invocation, no Metal shader translation, and no vendored
`.mat` copy is staged in this leg. Until the decision lands, the
shared `.filamat` set MUST be rebuilt from the corrected sources
(O-GL-1) before any iOS sky render is trusted — the old set still
carries the `clip.xyww` bug.

## What is NOT in this leg

- The UI-shell half of 853f4c00 (cycle 370): `ClassicAppShells`,
  `LiquidGlassShaders`, `SkinNativeControls`, `ViewerHost` glass
  state, `WorldDiagnosticsPanel` telemetry display, theme/layout
  deltas, and their tests. The telemetry MODEL + formatter section
  are here; the panel that DISPLAYS them is 370.
- The trunk's remaining `RenderDebugFilter` fields (avatar / mesh /
  sculpt / prim / particle / terrain / water toggles,
  `hiddenLocalIds`): the staged filter carries only the fields the
  policy resolvers read. Full-filter mirror is a renderer-leg item.
- The GLES side (`GlesWorldRenderer`, `GlesSceneDiagnostics`,
  `GlesEnvironmentPasses`): iOS is Metal-only; nothing from it is
  mirrored.
- `EnvironmentRenderer.activeGodRaysStrength` as a live value: the
  resolver half is here; the tracked value lives in the Metal world
  view when it lands.
- No forward/back dispatch touched; no movement state read or written.

## Verification

- `FilamentRenderPolicyVectors.py` — executable mirror of the
  Android goldens (run it for the counts; see `LANDING-NOTE.md`).
- `swift_balance` (via module import from the fixed `vectors.py`)
  on both staged Swift files — balanced, 0 errors.
- OpenSim `http://127.0.0.1:9000/` — HTTP 404, grid listening
  (record only; the renderer policy is unit-testable and OpenSim
  sends no sky materials, so no live leg is claimed).
- No Xcode here — Apple proof pending. No push — STAGE ONLY.
