# Async material preload / staged renderer init — iOS (mirror cycle 471)

Android origin: PR #295 merge
`fbc7976cd05bc816a5fb1b6bd09f411a126312a3` "Implement async
material preloading and staged renderer initialization"
(11 files, +1478/−286): `StagedMaterialPreloader.kt` (+53),
`Materials.kt` 13-core/7-optional partition +
`attachOptionalMaterial`, `MobileMaterialCompiler.kt`
background payload prep with atomic disk cache,
`WorldScreen.kt` cancellable `LaunchedEffect` init,
`GlesShaderLibrary.kt` staged compile (4 core, 9 deferred,
`beginFrame(2)`/`warmUpNext(1)`), deferred `WeatherRenderer`
and stereo `RefractionPass` allocation, lazy aurora/god-rays
instances, `AsyncMaterialPreloadAndStagedInitTest.kt` (+513,
9 tests).

## iOS translation (touch, single window, strict lifecycle)

`Linkpoint/StagedMaterialPreloadPolicy.swift` is the pure
contract; there is no live iOS Filament `Materials` loader yet
to wire into, so nothing here claims a running renderer.
Credited, not duplicated: cycle 435 texture-preload offload
(a different queue), cycle 466 `MaterialBundlePolicy` (the
20-material Metal `.filamat` catalog — 13 core + 7 optional
is exactly that set), cycle 438 `weather_precip`, cycle 429
GPU skinning.

- One Filament/Metal backend: no GLES fallback engine exists,
  so Android's Filament→GLES fallback and GLES shader split
  become a per-frame optional attach/compile budget (2/frame,
  warm-up 1, attempted-failure memoization, non-compiling
  peek) after a core-only first frame.
- Payload I/O / `.mat` compile off the main actor; engine
  creation and every optional attach on `@MainActor`.
  Cancellation checkpoints mirror Android `ensureActive()`:
  before core preload, before engine creation, before each
  optional prepare and attach. iOS triggers: leaving the
  world window, `scenePhase` `.background` — no background
  GPU work, no foreground-service analogue.
- Cache in `Library/Caches` (purgeable sandbox), temp-file +
  rename atomic write, corrupted-cache retry exactly once;
  bundles stay read-only in the app bundle. Payload
  precedence: bundled asset → disk cache → compile once →
  missing/fallback; cancellation never becomes a fallback.
- Attach guards: unknown/core name, already-loaded,
  build-failed, and destroyed all refuse; destroy clears all
  optional slots. Skinned attach forces mesh re-sync; beacon
  attach upgrades the fallback beacon instance.
- Deferred GPU gates: weather buffers only when precipitation
  is active and `weather_precip` attached; stereo refraction
  only when enabled and viewport ≥ 2 px; aurora/god-rays
  instances lazily on first want (strength > 0.005) once
  attached. No new UI surface or loading overlay.

## Verification

9 XCTest goldens in
`LinkpointTests/StagedMaterialPreloadPolicyTests.swift`
mirroring Android's 9 tests. UNVERIFIED-ON-APPLE: no Xcode on
the Linux VM; Appetize/SwiftPM verdict owed on the pushed
head (Appetize was already red before this leg on the
pre-existing `MovementDispatch` duplicate `AutoPilotState`,
diagnosed in Apple session 1095 — not introduced here).
