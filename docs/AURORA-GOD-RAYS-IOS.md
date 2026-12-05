# Aurora & god rays — iOS parity spec (mirror cycle 181)

## Status: SHELL-SIDE LANDED — solver + settings + vectors on Apple main (remote sha in docs/MIRROR-CYCLE-181.md)

Mirror cycle 181 iOS leg. Android target verified, not taken on
trust: the compare `b9b7629c...c6c98df0` was read via `gh.py`
(GH_LIMIT=1000000 — the compare truncates at 100000): 1 commit,
55 files, `c6c98df0` "feat(graphics): add atmospheric aurora and
god rays", landed 13:40:47 CST 2026-12-05, parent `b9b7629c`
(Android PR #23 merge, the cycle-180 target), remote head of
Kaleaon/Linkpoint-Android at cycle start.

## 1. What the Android commit contains (the kitchen sink, split)

`c6c98df0` is a kitchen-sink commit. Only the aurora / god-rays
surface is mirrored here; the rest is carried / queued, never
folded in:

| Android piece | Files | Disposition |
|---|---|---|
| Aurora solver + frame + settings | `core/.../env/AuroraAtmosphere.kt` (new, 260), `AuroraAtmosphereTest.kt` (new, 162) | **Mirrored this leg** (§2) |
| Filament materials | `app/.../assets/materials/aurora_sky.mat` (53), `god_rays.mat` (54) | **Spec transcribed §5; compile step BF-181-2** |
| Filament wiring | `EnvironmentRenderer.kt` (+127: `updateAurora`, `buildAuroraSky`, `buildGodRays`), `Materials.kt` (+6), `WorldRenderer.kt` (evaluate call + `syncAuroraFog` + `syncGlow` bloom scale), `WorldRenderEngine.kt` (+1: `auroraSettings`), `ViewerHost.kt` (flow + setters), `WorldScreen.kt` (flow push) | **Spec §6; renderer leg O181-1** |
| Settings UI | `Prefs.kt` (+44: 7 keys), `GraphicsSettingsSection.kt` (+64: LIGHTING section + progressive toggle), `PhototoolsDrawer.kt` (+56: Atmosphere & Aurora), `strings.xml` (+7 hover-height strings only) | **Mirrored §4; PhotoTools chip O181-2** |
| GLES backend aurora | `GlesEnvironmentPasses.kt` (+194/−47), `GlesShaderLibrary.kt` (+471/−88), `GlesPostBloomPass.kt` (new, 299), `GlesWorldRenderer.kt`, `GlesDrawList.kt`, `GlesGeometryCache.kt`, `GlesTextureCache.kt`, `RenderBackendProbe.kt` (+5, shared-pool param only) | **N/A on iOS — Metal-only, nothing mirrored** |
| Adaptive-optimization pipeline | `SharedRenderResourcePool.kt` (new, 569), `SharedTextureStreamer.kt` (new, 459), `AdaptiveFrameGovernor.kt` (165), `BackgroundFramePrepWorker.kt` (136), `PriorityTextureLoadQueue.kt` (117), `SpatialOctree.kt` (new, 328), `SceneStore.kt`, `AvatarRenderer.kt`, `GpuTextures.kt`, `Geometry.kt`, `NativeBufferPool.kt`, `Particles.kt`, `SharedAvatarPoseCoordinator.kt`, `SharedSceneCuller.kt`, `AvatarRig.kt`, `TextureData.kt`, `TextureEviction.kt`, `AssetFetcher.kt`, `FrustumCuller.kt`, `Models.kt`, `CapabilityAssetCache.kt`, `ViewerSession.kt`, `WorldRenderEngine.kt` (shared-pool wiring), `AdaptiveOptimizationPipelineTest.kt` (316), `SharedRenderResourcePoolTest.kt` (422), `SpatialOctreeAndSceneIndexTest.kt` (270), `FilamentSharedCoreTest.kt` (+1), `GlesEngineTest.kt` (+59), `AvatarSystemTest.kt`, `CapabilityAssetCacheTest.kt`, `MeshFetcherTest.kt`, `TeleportSessionLifecycleTest.kt` | **Carried — next mirror target(s), NOT this leg** |
| TeleportModalSheet rework | `TeleportModalSheet.kt` (+144/−207) | **Carried — teleport leg, NOT this leg** |
| Hover-height | `Prefs.kt` avatar hover-height pair, `strings.xml` hover strings, `WorldScreen.kt` hover UI | **Carried — avatar hover leg, NOT this leg** |
| Stray screenshot asset | `public/assets/aistudio/screenshot_1_b14490be.png` | **Deliberately NOT copied** |

Aurora behaviour that depends on the carried pieces: NONE for the
solver itself — `AuroraAtmosphere.evaluate` reads only the
`EnvSample`, the camera pose, and the settings. Two couplings to
record honestly:
- `progressiveAvatarStreaming` (one of the eight settings) is
  CONSUMED by the adaptive pipeline (`WorldRenderer.kt`
  streaming paths, `SharedTextureStreamer`). On iOS the flag is
  stored and shown, but has no consumer until the streaming leg
  lands — the toggle is real preference, not a live behaviour.
- `RenderBackendProbe.kt`'s only aurora-adjacent change is the
  `sharedResourcePool` parameter — pool machinery, not aurora.

## 2. iOS translation (what landed)

Pure Swift unless noted, iOS parameters throughout (touch input,
single-window phone/tablet, safe areas; no macOS code):

- `Linkpoint/AuroraAtmosphere.swift` (new) — line-faithful Swift
  transliteration of `AuroraAtmosphere.kt`: `AuroraRenderSettings`
  (8 fields + `normalized()` + `.default`),
  `AuroraAtmosphereFrame` (20 fields), `AuroraEnvironmentInput`
  (the `EnvSample` fields `evaluate` reads), `AuroraAtmosphere.
  evaluate` (same constants, same clamps, same order). Float
  arithmetic like the Kotlin (`.toFloat()` at each read). Uses
  the existing `CameraPose` (`PredictiveTexturePreloader.swift`)
  and `WaterFog.modifiedWaterFogDensity` (`WaterFog.swift:211`).
  Renderer-pending, same as `EnvironmentLight.swift` (E-1).
- `LinkpointTests/AuroraAtmosphereTests.swift` (new, 5 tests) —
  mirrors all three Android `AuroraAtmosphereTest.kt` tests plus
  a settings-normalization test and a persisted-preferences test
  (§Test vectors).
- `Linkpoint/GraphicsRenderSettings.swift` — 7 persisted aurora
  fields on `GraphicsRenderPreferences` (§4), trunk defaults,
  clamped on load and save, per-account persistence via the
  existing `linkpoint.graphicsRender.<grid>:<name>` UserDefaults
  key. NOT preset fields: `applyingPreset` / `applyingSnapshot` /
  `resetToRecommended` leave them untouched (same rule as
  `vsyncModeKey`). `skyAuroraForcePreview` is NOT stored — see §4.
- `Linkpoint/GraphicsSettingsView.swift` — "Aurora Atmosphere &
  Shaders" Form section (§4) + "Progressive Avatar Load-In"
  toggle in Mesh & Avatars; slider drafts follow the
  `LodSettingsView` commit-on-edit-end pattern.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — refs
  `…60298`–`…6029B` (live max now `…6029B`, next claim from
  `…6029C`).
- This doc + `docs/MIRROR-CYCLE-181.md` (the cycle record).

NOT in this leg (never claimed as done): the Filament material
compile step (BF-181-2), the per-frame call site in the Metal
world view (O181-1), the PhotoTools force-preview chip (O181-2),
the base adoption of the solver (BF-181-1), the adaptive pipeline
(§1, carried), the TeleportModalSheet rework (carried), avatar
hover height (carried).

## 3. Surface table — Android source → iOS mirror

Android paths are at `c6c98df0` (Kaleaon/Linkpoint-Android);
line numbers are the new-file lines from the compare patch.

| Android surface | Android location | iOS mirror |
|---|---|---|
| `AuroraRenderSettings` (8 fields, defaults, `normalized()`) | `core/.../env/AuroraAtmosphere.kt:18-44` | `AuroraAtmosphere.swift` (`AuroraRenderSettings`) + `GraphicsRenderSettings.swift` (7 persisted fields) |
| `AuroraAtmosphereFrame` (20 fields) | `AuroraAtmosphere.kt:50-70` | `AuroraAtmosphere.swift` (`AuroraAtmosphereFrame`) |
| `AuroraAtmosphere.evaluate` | `AuroraAtmosphere.kt:96-243` | `AuroraAtmosphere.swift` (`evaluate`) |
| `smoothstep` | `AuroraAtmosphere.kt:245-249` | `AuroraAtmosphere.swift` (`smoothstep`, public so tests pin it) |
| Aurora constants (emerald / violet / moon tint) | `AuroraAtmosphere.kt:91-94` | `AuroraAtmosphere.swift` (`auroraEmerald` / `auroraViolet` / `moonRayTint`) |
| `aurora_sky` material | `app/.../assets/materials/aurora_sky.mat:1-53` | §5 transcription; compile BF-181-2 |
| `god_rays` material | `app/.../assets/materials/god_rays.mat:1-54` | §5 transcription; compile BF-181-2 |
| `Materials.auroraSky` / `godRays` (+ destroy) | `world/Materials.kt` (+6) | Renderer leg O181-1 (Filament material registry) |
| `EnvironmentRenderer.updateAurora` + `buildAuroraSky` + `buildGodRays` + `isAuroraSkyActive` / `isGodRaysActive` | `world/EnvironmentRenderer.kt` (+127) | Spec §6; renderer leg O181-1 |
| Per-frame solve + `updateAurora` + `syncAuroraFog` | `world/WorldRenderer.kt` (~1193-1214, ~3259-3300) | Spec §6; renderer leg O181-1 |
| Bloom scale (`* 0.65`, gate `glowOn && bloomStrength > 0.01`) | `WorldRenderer.kt` `syncGlow` (~3233) | Spec §6; renderer leg O181-1 (iOS `Glow.swift` owns the Filament bloom options) |
| `WorldRenderEngine.auroraSettings` | `world/WorldRenderEngine.kt` (+1) | Renderer leg O181-1 (engine protocol) |
| `ViewerHost.auroraSettings` flow + 8 setters | `ViewerHost.kt` (~192-201, ~310-330) | Bridge wiring O181-1 (`SessionBridge` aurora flow; the persisted 7 ride `GraphicsRenderPreferences`, the force-preview flag is session-only) |
| `WorldScreen` flow push | `ui/WorldScreen.kt` (~180-181) | Renderer leg O181-1 |
| `Prefs` aurora keys (7) + hover-height pair | `data/Prefs.kt` (+44) | §4 (7 keys); hover pair carried |
| Graphics settings LIGHTING section | `ui/GraphicsSettingsSection.kt` (+64) | §4 (`GraphicsSettingsView`) |
| PhotoTools Atmosphere & Aurora | `ui/crystal/PhototoolsDrawer.kt` (+56) | O181-2 (PhotoTools drawer not in the iOS build yet — `PhotoTools.swift` is an untracked Dec-2 leftover, not referenced by the pbxproj) |
| GLES sky/terrain aurora uniforms | `world/gles/GlesEnvironmentPasses.kt` (`drawSky`, `drawTerrain`) | N/A — iOS is Metal-only |
| GLES bloom pass | `world/gles/GlesPostBloomPass.kt` (new) | N/A — iOS is Metal-only; Filament bloom via `Glow.swift` |
| `AuroraAtmosphereTest` (3 tests) | `core/src/test/.../AuroraAtmosphereTest.kt:1-162` | `LinkpointTests/AuroraAtmosphereTests.swift` (§Test vectors) |

## 4. Settings surface (Prefs.kt → GraphicsRenderPreferences)

| Trunk `Prefs.kt` key | Default | Range | iOS field | Notes |
|---|---|---|---|---|
| `aurora_god_rays_enabled` | true | — | `auroraGodRaysEnabled` | |
| `aurora_god_rays_intensity` | 0.65 | [0, 1] | `auroraGodRaysIntensity` | Slider, percent |
| `aurora_sky_enabled` | true | — | `auroraSkyEnabled` | |
| `aurora_sky_intensity` | 0.55 | [0, 1] | `auroraSkyIntensity` | Slider, percent |
| `aurora_fog_density_multiplier` | 1.0 | [0, 2] | `auroraFogDensityMultiplier` | Slider, × |
| `aurora_bloom_strength` | 0.55 | [0, 1.5] | `auroraBloomStrength` | Slider, ×; disabled while Glow is off (`bridge.glowOn`), exactly like Android |
| `aurora_progressive_avatar_streaming` | true | — | `auroraProgressiveAvatarStreaming` | Toggle in Mesh & Avatars (Android puts it in the General tab next to GPU skinning; iOS Mesh & Avatars is the honest home — same control, same key). No consumer until the streaming leg lands (§1). |
| — (no key; session-only) | false | — | `skyAuroraForcePreview` (in `AuroraRenderSettings` only, NOT persisted) | Android `ViewerHost.setAuroraSkyForcePreview` writes the flow, never the prefs; it resets on relog. iOS keeps the same rule: the flag lives in the bridge as session-only state, surfaced by the PhotoTools chip (O181-2), never in `GraphicsRenderPreferences`. |

Accessibility identifiers mirror the Android testTags:
`settings_god_rays_toggle`, `settings_god_rays_intensity`,
`settings_sky_aurora_toggle`, `settings_sky_aurora_intensity`,
`settings_fog_density_slider`, `settings_bloom_strength_slider`,
`settings_progressive_avatar_toggle`.

## 5. Shader / material spec (transcribed from the .mat sources)

The two Filament materials, verbatim GLSL logic (the `.mat`
wrappers are Filament `material {}` blocks; iOS compiles them
the way the trunk's `MobileMaterialCompiler.loadOrCompile` does
on Android — BF-181-2). Both are `shadingModel: unlit`,
`blending: add`, `culling: none`, `depthWrite: false`,
`depthCulling: false`, `vertexDomain: device`.

### aurora_sky.mat (53 lines)

Parameters: `uAuroraStrength` (float), `uAuroraPhase` (float),
`uTime` (float), `uAuroraPrimary` (float3), `uAuroraSecondary`
(float3). Vertex: `direction = getPosition().xyz`; the dome is
an inward-wound icosphere(2) drawn over the sky dome
(`material.worldPosition = clip.xyww`). Fragment:
- `d = normalize(direction)`; `elev = clamp(d.z, 0, 1)`;
  early-out (black) when `elev <= 0.05` or
  `uAuroraStrength <= 0.005`.
- `auv = d.xy / (elev + 0.32)`; `phase = uAuroraPhase`;
  `wave1 = sin(auv.x*2.4 + phase + sin(auv.y*1.8 - phase*0.6))`;
  `wave2 = cos(auv.y*3.1 - phase*0.85 + sin(auv.x*2.1 + phase*0.4))`.
- `curtainA = exp(-|auv.y*1.15 - 0.35*wave1 - 0.18*wave2| * 3.4)`;
  `curtainB = exp(-|auv.x*0.95 + 0.42*wave2 - 0.25*wave1| * 3.8)`;
  `shimmer = 0.68 + 0.32*sin(auv.x*11 + auv.y*7 + t*0.9)`;
  `bandMask = smoothstep(0.06, 0.28, elev) * (1 - smoothstep(0.55, 0.96, elev))`.
- `auroraAmt = clamp((curtainA*0.72 + curtainB*0.55) * shimmer * bandMask, 0, 1)`;
  colour `mix(uAuroraPrimary, uAuroraSecondary, smoothstep(0.14, 0.62, elev))`;
  `alpha = clamp(auroraAmt * uAuroraStrength * 0.82, 0, 1)`;
  `baseColor = vec4(auroraCol * alpha, alpha)`.

### god_rays.mat (54 lines)

Parameters: `uSunScreenPos` (float2), `uRayColor` (float3),
`uRayStrength` (float), `uTime` (float), `uAspect` (float).
Requires `uv0`; `flipUV: false`. Vertex: full-screen quad,
`worldPosition = vec4(p.xy, 0, 1)`. Fragment:
- Early-out (black) when `uRayStrength <= 0.005`.
- `delta = uv - uSunScreenPos`; `aspectDelta = (delta.x*uAspect, delta.y)`;
  `dist = length(aspectDelta)`; `angle = atan(aspectDelta.y, max(|aspectDelta.x|, 1e-5))`.
- `shafts1 = sin(angle*11 + t*0.22)*0.5+0.5`;
  `shafts2 = sin(angle*23 - t*0.15 + 1.3)*0.5+0.5`;
  `shafts3 = cos(angle*7 + t*0.09)*0.5+0.5`;
  `rayPattern = pow(shafts1*0.45 + shafts2*0.35 + shafts3*0.20, 2.2)`.
- `radialDecay = exp(-dist*2.15) * (0.45 + 0.95*rayPattern)`;
  `coreGlow = exp(-dist*7.5) * 0.42`;
  `verticalMask = smoothstep(0.0, 0.28, uv.y + 0.15)`;
  `intensity = clamp((radialDecay + coreGlow) * verticalMask * uRayStrength * 0.52, 0, 0.85)`;
  `baseColor = vec4(uRayColor * intensity, intensity)`.

## 6. Renderer wiring spec (what O181-1 implements)

Per-frame (Android `WorldRenderer.kt` ~1193-1214, Filament path —
the path iOS follows; the GLES path is N/A):
1. `waterH = session.region?.waterHeight ?: 20f`;
   `safeAspect = aspect.coerceAtLeast(0.2f)`.
2. `auroraFrame = AuroraAtmosphere.evaluate(sample = latestEnvSample,
   cameraPose = pose, aspectRatio = safeAspect, waterHeight = waterH,
   timeSeconds = elapsedSeconds, settings = auroraSettings,
   glowEnabled = glowOn)`.
3. `latestAuroraFrame = auroraFrame`;
   `showSkyLayer = renderDebugFilter.showSky && isolatedLocalId == null`;
   `environmentRenderer.updateAurora(auroraFrame, elapsedSeconds, safeAspect, showSkyLayer)`.
4. `syncGlow()` then `syncAuroraFog(auroraFrame)`.

`EnvironmentRenderer.updateAurora` (`EnvironmentRenderer.kt`
~+97 lines): aurora sky entity added to the scene only when
`showSky && skyLayerVisible && auroraMi != null && auroraSkyEntity != 0
&& aurora.auroraStrength > 0.005`, else removed; uniforms
`uAuroraStrength`, `uAuroraPhase`, `uTime`, `uAuroraPrimary`,
`uAuroraSecondary`. God-rays entity likewise only when
`godRaysStrength > 0.005`; uniforms `uSunScreenPos`,
`uRayColor`, `uRayStrength`, `uTime`, `uAspect`
(`aspect.coerceAtLeast(0.2f)`).

Geometry (`buildAuroraSky` / `buildGodRays`): aurora dome =
icosphere(2) (the trunk's existing inward-wound icosphere),
`RenderableManager` bounding box ±1.0e6, `culling(false)`,
`priority(1)`, no shadows. God-rays quad = 4 verts
(-1,-1)..(1,1) + UVs, 6 indices (0,1,2,0,2,3),
`priority(7)`, `layerMask(WATER_LAYER_SELECT,
WATER_LAYER_VALUES)` — kept out of the refraction pass.
Both entities/material instances are destroyed in the
renderer teardown (mirror the Android destroy block).

`syncAuroraFog` (`WorldRenderer.kt` ~3259-3300): enabled when
`fogDensity > 0.0005`; change detection by a quantized hash of
(enabled, density×1000, falloff×1000, horizon RGB×100);
`View.FogOptions`: distance 2.5 m underwater / 28 m dry;
`cutOffDistance = drawDistanceMeters * 1.15` (capped
`CAMERA_FAR - 40`); `maximumOpacity` 0.88 underwater else
`(fogDensity * 20)` clamped [0.05, 0.72]; `density`
`(fogDensity * 0.06)` clamped [0.01, 0.25] underwater else
`(fogDensity * 0.45)` clamped [0.001, 0.05]; `height =
camPos.z`; `heightFalloff` from the frame; `inScatteringStart`
0 underwater / 18 dry; `inScatteringSize` -1 underwater /
24 dry; `fogColorFromIbl = dynamicSkyIbl && !underwater`;
`color = fogHorizonColor`.

`syncGlow` bloom (`WorldRenderer.kt` ~3233): `scaledStrength =
((latestAuroraFrame?.bloomStrength ?: auroraSettings.bloomStrength)
* 0.65).coerceIn(0, 1)`; `bloomOn = glowOn &&
auroraSettings.bloomStrength > 0.01`. On iOS the Filament
bloom options live in `Glow.swift` — the renderer leg applies
the ×0.65 scale there, not in the settings store.

## 7. Solver rules (exact, from AuroraAtmosphere.kt:96-243)

- Light: `state.lightDirection` normalised (floor 1e-5 on
  length); camera basis `fwd`/`right`/`camUp` with the trunk's
  fallbacks ((1,0,0) / (0,0,1) / (0,-1,0) / (0,0,1)).
- Sun projection: aspect clamped [0.35, 4.0]; fovY clamped
  [25, 120]; `tanHalfY` floored at 0.1; `projDenom =
  max(forwardDot, 0.12)`; NDC clamped [-1.6, 1.6];
  `sunScreenU/V = ndc*0.5 + 0.5`.
- God rays: `alignment = smoothstep(0.12, 0.96, forwardDot)`;
  `horizonFade = smoothstep(-0.08, 0.12, lz)`;
  `goldenHourBoost = 1 + 0.35*(1 - smoothstep(0.08, 0.65, |lz|))`;
  `cloudCoverage = sky.cloudPosDensity1[2]` (0.35 when absent),
  clamped [0, 1]; `cloudAccent = 0.78 + 0.32*smoothstep(0.05,
  0.55, cov)*(1 - 0.55*smoothstep(0.75, 1, cov))`;
  `bodyScale` 1.0 sun / 0.58 moon; `offScreenFade = 1 -
  smoothstep(0, 0.6, max(|ndcX|-1, |ndcY|-1, 0))`;
  strength = `intensity * alignment * horizonFade *
  goldenHourBoost * cloudAccent * bodyScale * offScreenFade`,
  clamped [0, 1]; 0 when disabled, underwater, or
  intensity ≤ 0.001.
- Ray colour: sun = warm gold blended with the region EEP
  sunlight (`r = sun*0.78+0.28` [0.35, 1.25],
  `g = sun*0.72+0.20` [0.28, 1.15], `b = sun*0.58+0.10`
  [0.18, 1.05]); moon = cool tint
  (`MOON_RAY_TINT (0.68, 0.80, 1.00)` blended with the
  moonlight colour).
- Aurora: `sunZ = sunUp ? lz : -|lz|`; `nightVisibility =
  1 - smoothstep(-0.10, 0.16, sunZ)`, floored at 0.85 at
  night; force-preview forces 1.0; strength =
  `intensity * nightVisibility`, clamped [0, 1]; 0 when
  disabled, underwater, or intensity ≤ 0.001.
  `auroraPhase = (timeSeconds * 0.18) % 2π` (wrapped to
  [0, 2π)). Primary emerald (0.14, 0.92, 0.60), secondary
  violet (0.56, 0.24, 0.90).
- Fog: `hazeBase = clamp(hazeDensity, 0.05, 2.5)*0.0042 +
  clamp(hazeHorizon, 0, 1.5)*0.0018`; dry density =
  `hazeBase * fogDensityMultiplier`, clamped [0, 0.035];
  underwater density =
  `WaterFog.modifiedWaterFogDensity(fogDensity, fogMod, true)`,
  clamped [0.02, 4.0]; `fogHeightFalloff` 0 underwater else
  `(0.012 + 0.006*multiplier)` clamped [0.004, 0.03].
  Horizon colour: underwater = water fog colour [0, 1];
  else `blueHorizon`/`ambient` mix, `dayMix` 0.76 day /
  0.42 night, per-channel floors (0.02 / 0.03 / 0.05).
  Inscatter colour = ray colour clamped [0.15, 1.15];
  inscatter power 6.5 day / 5.0 night.
- Bloom/exposure: `bloomEnabled = glowEnabled &&
  bloomStrength > 0.01`; `bloomThreshold = 1.05 - 0.18 *
  min(bloomStrength, 1.0)`, clamped [0.75, 1.15];
  `exposure` 1.0 day / 1.08 night.

## 8. Test vectors

From `AuroraAtmosphereTest.kt` (3 tests), via the Kotlin
`Env.normalizeSky` + `Env.skyState` chain (DEFAULT_SKY +
given sunlight colour and sun/moon directions). Intermediate
values were derived with the independent Python model of that
chain (cycle-181 working notes) and are pinned in
`LinkpointTests/AuroraAtmosphereTests.swift` so the Swift
solver must agree with the Kotlin solver, not just itself.
The Swift transliteration of `evaluate` was separately checked
against the Kotlin model: 8 cases × 20 fields, 0 mismatches.

| Case | Input | Expected (Kotlin asserts + pinned values) |
|---|---|---|
| Facing low sun | sun (0.97, 0.04, 0.22), sunlight (1.0, 0.85, 0.65), eye (128,128,25), fov 60, aspect 16/9, t=4, intensity 0.8 | `godRaysStrength` 0.958 (> 0.25), `sunScreenU` 0.480 (in 0.45–0.55), `fogDensity` 0.00328, `auroraPhase` 0.72, not underwater |
| Looking away | sun (-0.97, 0, 0.22) | `godRaysStrength` 0 |
| Underwater | eye z=12, water 20 | underwater, god 0, aurora 0, `fogDensity` 1.18921 (= 2.0^0.25) > dry fog |
| Moon night | sun below horizon, moon (0.92, 0, 0.39), sunlight (0.20, 0.25, 0.40), t=10, aurora 0.7, rays 0.9 | `lightIsSun` false, god 0.556 (> 0.1), ray blue > red, aurora 0.7 (> 0.4), exposure 1.08, inscatter 5.0, phase 1.8 |
| High noon | sun (0.15, 0, 0.98) | aurora 0; with force-preview aurora 0.7 |
| Bloom/fog | bloom 1.2, fog ×2.0, glow off | `bloomEnabled` false, `bloomStrength` 0, fog 0.00656 |
| Bloom/fog | bloom 1.2, fog ×0.0, glow on | `bloomEnabled` true, `bloomStrength` 1.2, fog 0 |

Derived intermediates pinned in the tests: attenuated
`sunDiffuse` lightColor (0.6336, 0.4494, 0.2608); `moonDiffuse`
(0.07231, 0.08044, 0.10772); day ambient (0.25, 0.25, 0.25);
night ambient (0.00825, 0.00825, 0.015); sky cloudDensity 1.0,
haze 0.7/0.19, blueHorizon (0.4954, 0.4954, 0.6399); water fog
(0.0156, 0.149, 0.2509), density 2.0, mod 0.25.

## 9. Base follow-ups (BF-181-n) and open items (O181-n)

- **BF-181-1** — Adopt the aurora surface in linkpoint-base
  commonMain (`AuroraRenderSettings` / `AuroraAtmosphereFrame`
  / `AuroraAtmosphere.evaluate`): `AuroraAtmosphere.kt` lives
  in Android's own core module, not in base, so no shell can
  reuse it today. Same class as BF-180-1 (LocalGridServer).
  Needs the base `EnvSample` export the solver reads
  (`lightDirection` / `sunUp` / `lightColor` / `ambientColor` /
  `sky.cloudPosDensity1[2]` / `hazeDensity` / `hazeHorizon` /
  `blueHorizon` / `water.fog*`) — iOS reads those through the
  `AuroraEnvironmentInput` seam until the base C ABI export
  exists (base-seed local HEAD c7a163f2 ≠ remote f251ca87;
  U-67 in flight; Session 2 flag blocks base-seed ops —
  read-only reference this cycle, nothing touched).
- **BF-181-2** — iOS Filament compile step for `aurora_sky` /
  `god_rays` `.mat` sources (the trunk's
  `MobileMaterialCompiler.loadOrCompile` equivalent on iOS;
  iOS has no `.mat` files and no filamat step yet).
- **BF-181-3** — (carried) The adaptive-optimization pipeline
  (`SharedRenderResourcePool`, `SharedTextureStreamer`,
  `SpatialOctree`, `AdaptiveFrameGovernor`,
  `BackgroundFramePrepWorker`, `PriorityTextureLoadQueue`)
  belongs in base commonMain too — Android put it in its own
  modules; the other shells cannot reuse it. Next mirror
  target(s).
- **O181-1** — Renderer leg: per-frame call site in the Metal
  world view + `updateAurora` / `buildAuroraSky` /
  `buildGodRays` + `syncAuroraFog` + `syncGlow` ×0.65 bloom
  scale + `SessionBridge` aurora flow (§6). Needs the Filament
  world view (O116.5) and BF-181-2.
- **O181-2** — PhotoTools "Force Sky Aurora Preview" chip +
  Atmosphere & Aurora sliders in the iOS PhotoTools drawer,
  when that drawer lands in the build (Android
  `PhototoolsDrawer.kt`; the flag is session-only, §4).
- **O181-3** — First Xcode build of the new files (Appetize
  run on the new head — verdict pending, next loop session).
  Unpinned export shapes are listed in the TODO(first-Xcode-
  build) banner at the top of `AuroraAtmosphere.swift`.
- **O181-4** — Carried: TeleportModalSheet rework, avatar
  hover height, adaptive pipeline (§1) — each its own mirror
  target.
- **O181-5** — The `aurora_sky` / `god_rays` materials are
  additive over the sky dome: on iOS the dome must render
  AFTER the sky (priority 1 vs the sky pass) and the rays
  after everything opaque (priority 7); the exact pass order
  against the iOS sky/clouds/water passes is the renderer
  leg's call (O181-1).

## 10. Verification (this leg)

- Swift balance 0 on all touched Swift files (`vectors.py`
  `swift_balance`, imported as a module): `AuroraAtmosphere.
  swift`, `AuroraAtmosphereTests.swift`,
  `GraphicsRenderSettings.swift`, `GraphicsSettingsView.swift`.
- Swift→Python transliteration of `AuroraAtmosphere.evaluate`
  vs the independent Python model of the Kotlin solver:
  8 cases × 20 fields, 0 mismatches (facing/away/underwater
  sun, moon night, noon ± force-preview, bloom/fog ×2).
- Kotlin model reproduces every Android test assertion
  (god > 0.25 facing / 0 away / 0 underwater; moon god >
  0.1, cool tint, aurora > 0.4; noon 0 / preview 0.7; bloom
  + fog gating).
- pbxproj referential validation: 353 unique ids, all 163
  build files resolve, new refs `…60298`–`…6029B` in all six
  places (build files, file refs, both group children lists,
  both Sources phases).
- No Xcode compile here — Apple proof is the Appetize run on
  the new head (verdict: next loop session's read).
- No live-socket tests; no base-seed touch (U-67 in flight;
  Session 2 flag blocks base-seed ops). No WORK-QUEUE claim.
  Disk: 59 GB free at close — above the 55 GB floor.
  No macOS code. `api_push_generic.py` named in the brief does
  not exist in this workspace — the Apple push used the
  established `api_push_linkpoint_apple.py` (same script cycles
  137–180 used).
