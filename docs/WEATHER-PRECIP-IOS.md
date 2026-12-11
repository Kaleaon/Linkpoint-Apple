# weather_precip material — iOS translation (mirror cycle 438, STAGED)

Android origin: PR63 merge `e3118eced080e630a28cb6dcabab593f97370035`
(parents `facb66d0` + `e922b6d7`), 2 files +116/-6, read via PAT
`gh.py GET` GH_LIMIT=1000000 STATUS 200; full corrected
`weather_precip.mat` fetched at that ref (GH_DECODE, STATUS 200)
and staged verbatim beside this doc. Staged behind s896, queue
…437 → 438. No push/git. Apple proof pending (no Xcode).

## Exact Android contract

- `app/src/main/assets/materials/weather_precip.mat` (+7/-6):
  world-space GPU precipitation (rain/snow/sleet), unlit,
  transparent, `vertexDomain : world`, depthCulling true,
  depthWrite false, doubleSided true, requires [uv0, uv1];
  POSITION = wrapped seed in [-0.5,+0.5]^3, UV0 = signed quad
  corner [-0.5,+0.5]^2, UV1 = per-drop seed (phase, variance).
- Fix 1: `flipUV : false` added — signed UV0 corners / UV1 seeds
  must not be flipped.
- Fix 2: vertex stage `getUV0()/getUV1()` → `material.uv0` /
  `material.uv1` (the accessors exist only in fragment stage;
  fragment keeps `getUV0() * 2.0` / `getUV1()`).
- Fix 3: variable `active` → `dropActive` in both stages
  (4 occurrences) — `active` is a GLSL ES 3.00 reserved keyword
  that broke filamat-android (Filament 1.81.0) compilation.
  Semantics unchanged: `step(seed.x, clamp(uDensity,0,1))`
  collapses excess drops (sizeScale × dropActive) and zeroes
  finalAlpha; premultiplied `vec4(litTint*finalAlpha, finalAlpha)`,
  discard below 0.004, near/far fades 0.85–2.1 m / 10–16.5 m.
- 11 uniforms: uCameraPos float3, uVolumeSize float3, uTime,
  uDensity, uKind, uFallSpeed float, uWindDrift/uDropSize float2,
  uSwayAmp float, uTint float3, uLightningBoost float.
- New `WeatherPrecipMaterialTest` (+109, 2 tests): header +
  parameters match WeatherRenderer contract; vertex/fragment
  avoid the compilation hazards; premultiplied-alpha line pinned.

## iOS translation (parameters, not a copy)

iOS shell today has **no weather renderer and no .mat resource**
(grep of Linkpoint/ + LinkpointTests/: no weather_precip), so
this stages the corrected material + contract honestly unwired:

- `weather_precip.mat` staged verbatim — Filament's material
  language is shared; on iOS it compiles with filamat for Metal,
  not filamat-android/GLSL ES. All three fixes are
  backend-independent material-language rules (flipUV, vertex
  UV access, reserved identifier) and carry over as-is; keeping
  `dropActive` keeps one .mat compilable on every backend.
- `WeatherPrecipMaterial.swift`: resource name, the 11-parameter
  contract in order, and a source validator mirroring Android's
  test (header, flipUV, parameters, vertex accessors, reserved
  `active`, dropActive in both stages, premultiplied alpha).
- Single-window touch parameters: world-space camera volume —
  safe areas/notch/rotation do not inset precipitation; only
  uCameraPos tracks the camera. Strict lifecycle: uTime advances
  only while the scene is active (`shouldAdvanceTime`), no
  background GPU claim. Landing bundles the .mat as an app
  resource (not an Android assets path) and wires a Metal
  WeatherRenderer analogue feeding the 11 uniforms.

## Catch-ups

- G-438-1: s896 flag — landing queued behind …437, needs Joe's
  go-ahead, not re-asked, not routed around.
- G-438-2: live wiring: iOS WeatherRenderer + quad volume +
  filamat-Metal compile of weather_precip.mat do not exist in
  the shell yet; material + contract land with them.
- G-438-3: XCTest target wiring + Xcode compile + on-device
  rain/snow/sleet proof pending (no Xcode here).
- G-438-4: base untouched (U-67 in flight); Android piece is
  shell asset + shell test, no base candidate claimed.
