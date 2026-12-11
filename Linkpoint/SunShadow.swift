// Linkpoint for iOS — sun shadow-map splits (E-7, design §6).
//
// The pure-Swift mirror of the Android trunk's `SunShadow.kt`
// (Kaleaon/Linkpoint-Android remote main 633acd27, local 436a419,
// sessions 251/252/253): the viewer's 4-split CSM
// (`resolveSunShadowSplits`, viewer formula
// `pipeline.cpp:10102–10134` verbatim) when `RenderShadowDetail`
// ≥ 1; the moon is free via `Lighting.lightDir` (E-1 — the same
// CSM serves the moon at night, direction switch only).
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's
// pins are the official viewer at cf58687 — spec-capture
// browser-task:2ddade9a + the session's own raw read of
// `settings.xml` at the same commit):
// - Allocation: 4 sun maps when `RenderShadowDetail > 0`
//   (`pipeline.cpp:981–990`); guard `:9915` returns unless
//   deferred AND detail > 0.
// - Splits: computed inline (`:10102–10134`, no helper) — a
//   per-split power law whose exponent varies with the light
//   direction relative to the camera axes, NOT a uniform/log
//   blend. The trunk ports the formula exactly; Filament takes
//   the same splits as fractions of the camera near→far range
//   (`LightManager.ShadowOptions.cascadeSplitPositions`, 1.81
//   `LightManager.h:276`, defaults `{0.125, 0.25, 0.50}`), so
//   `resolveSunShadowSplits` returns both the viewer's absolute
//   clip planes and the fractions Filament consumes.
// - Map size: `BlurHappySize(x, scale) = U32(x * scale + 16.0f)
//   & ~0xF` (`pipeline.cpp:969–979`) — "must be even to avoid a
//   stripe in the horizontal shadow blur".
// - The setting: `RenderShadowDetail`, `settings.xml:9452`,
//   default 2; sun ≥ 1, spot ≥ 2 (`pipeline.cpp:981` vs
//   `:1004`).
//
// THE MODEL (verbatim from that source — do NOT "simplify" it):
// - `near = clamp(nearClip, 0.01, 4.0)`, `far =
//   min(clamp(farClip, 16, 512), cameraFar)`, `range = far −
//   near`; `da = 1 − max(|lightDir·up|, |lightDir·leftAxis|)`
//   raised to `splitExponent.z`; `sxp = splitExponent.y +
//   (splitExponent.x − splitExponent.y) * da`; plane i is
//   `near + range * ((i+1)/4)^sxp`, and plane 0 is then padded
//   ×1.25. Fractions are the first three planes as fractions
//   of (near..far).
// - `lightDir` is the direction the light TRAVELS — the
//   negative of `EnvironmentLight.lightDirection`, which points
//   TOWARDS the body. The sign flip is the one place the port
//   can silently invert the splits: overhead sun gives `da =
//   0`, horizon sun `da = 1` (test vectors T2 pin both).
// - The viewer's near/far inputs come from the visible-extents
//   AABB (`-max.mV[2]` / `-min.mV[2]*2`, `:10102–10108`); the
//   trunk has no visible-point-cloud query, so the app passes
//   the camera planes instead (near `0.1`, far `LIGHT_FAR_CLIP
//   256`) — a deliberate simplification, recorded in the
//   design, and carried here unchanged.
// - Bias is deliberately NOT ported: the viewer's
//   `RenderShadowBias −0.002` / `RenderShadowOffset 0.01` are in
//   the viewer's shadow-map units and do not map onto
//   Filament's world-unit `constantBias` / unitless
//   `normalBias`; the shell starts on the Filament defaults and
//   tunes on-device (see the design).
// - Hysteresis is a trunk tuning choice, not a viewer value:
//   the viewer recomputes its splits every frame because its 4
//   maps are separate targets, but the shell applies its
//   Filament options in place, so every option change touches
//   the shadow maps. The shell re-applies only when a fraction
//   moved by more than `sunSplitApplyEpsilon` (0.02) or the map
//   size changed; the first sync always applies.
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - Float arithmetic throughout — the trunk test's 1e-3
//   tolerance exists because Float 0.1f / 255.9f are not exact;
//   this port matches Float, not Double (the harness pins Float
//   values). `CameraVec3` (`CameraPresets.swift`: Float x/y/z,
//   `dot`, `normalized`) is the Swift mirror of core `Vec3`
//   the port reuses.
// - The setting stays GLOBAL in `UserDefaults`
//   (`linkpoint.shadowDetail`, existing) — never per-account.
// - Touch input, single-window phone/tablet: the three detail
//   levels stay in the Shadow Detail sheet (existing
//   sheet-per-section pattern); no new screen. Safe areas /
//   notch are the sheet's own.
// - Strict app lifecycle: values read at bridge init while
//   foregrounded, written on edit while foregrounded; the sync
//   reads the published value per frame, never from disk. No
//   background execution.
// - Sandbox: nothing leaves the app container.
//
// CASTER/RECEIVER AUDIT AS LANDED (trunk, NOT the brief —
// F39.8): prims + terrain cast+receive (HUD prims neither);
// water cast false / receive false — the viewer DOES receive
// shadows on water (`waterF.glsl` calls `sampleDirectionalShadow`
// under `HAS_SUN_SHADOW`); the trunk deviates, and this shell
// follows the trunk as landed. Sky/clouds/stars/discs
// false/false; particles cast false (receive default, unlit
// no-op). The design §6 audit line ("water receives
// (default)") needs correcting by its owner, not by this leg.
//
// NOT IN THIS CHUNK (open remainder): the Filament Metal
// application — `LightManager::setShadowOptions(instance,
// options)` with `mapSize` + `shadowCascades = 4` +
// `setCascadeSplitPositions(fractions)` on the sun light's
// INSTANCE (`getInstance`, 0-guard — never the entity int),
// and `LightManager::setShadowCaster(instance, enabled)` as
// the runtime toggle; re-apply only when
// `sunShadowNeedsReapply` says so. The Swift-side
// `SunShadowOptions` is the contract the view consumes; no C++
// is written in this chunk and no shadow map is claimed to
// exist before the view lands. Two 1.81 traps (the Joe
// crash-fix bug class): setters take INSTANCES not entities
// (`getInstance` + 0-guard); `cascadeSplitPositions` is a
// setter, not a field.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The
// Filament view's `LightManager` calls take Floats; this file
// works in Float throughout and the view converts at the
// boundary.
//
// Test vectors: docs/E7-SUN-SHADOWS-IOS.md §Test vectors
// (T1–T13, mirrored from the trunk's `SunShadowTest` 9/9).

import Foundation

/// The viewer allocates exactly 4 sun shadow maps
/// (`pipeline.cpp:981–990`).
let sunCascades: Int = 4

/// Sun shadows turn on at `RenderShadowDetail` ≥ 1 (viewer
/// `> 0`).
let sunShadowDetailMin: Int = 1

/// The viewer's `RenderShadowSplits` default (`settings.xml`,
/// cf58687).
let shadowSplitsDefault: Int = 3

/// The viewer's `RenderShadowResolutionScale` default
/// (`settings.xml`).
let shadowResolutionScaleDefault: Float = 1.0

/// The viewer's `RenderShadowSplitExponent` default
/// (`settings.xml`): x = perspective, y = ortho, z =
/// transition rate. With x == y the direction term is inert
/// and every split exponent is `sxp = 3.0`.
let shadowSplitExponentDefault = CameraVec3(x: 3, y: 3, z: 2)

/// First-split transition padding (`pipeline.cpp:10135`,
/// `mV[0] *= 1.25f`).
let sunFirstSplitPadding: Float = 1.25

/// Hysteresis for the sun shadow options (a trunk tuning
/// choice, not a viewer value): re-apply only when a fraction
/// moved by more than this — small enough that the cascade
/// boundaries stay viewer-faithful, large enough that orbiting
/// does not churn the maps. Strict `>` — a move of exactly
/// 0.02 does NOT re-apply.
let sunSplitApplyEpsilon: Float = 0.02

/// The trunk's camera near plane, the near/far stand-in for
/// the viewer's visible-AABB inputs (see the file KDoc).
let sunShadowCameraNear: Float = 0.1

/// The trunk's far clip (`LIGHT_FAR_CLIP`), the far stand-in
/// for the viewer's visible-AABB inputs. Same value as
/// `FilamentLights.lightFarClip` (Double there); Float here
/// because the split math is Float throughout.
let sunShadowFarClip: Float = 256.0

/// The trunk's camera far plane, capping the clamped far.
let sunShadowCameraFar: Float = 1100.0

/// The viewer's clip-plane result plus the Filament fractions:
/// `clipPlanes` are the 4 absolute far distances
/// (`mSunClipPlanes`, `pipeline.cpp:10102–10137`, first plane
/// already padded ×1.25); `fractions` are the first three
/// planes as fractions of (`near`..`far`) for
/// `ShadowOptions.cascadeSplitPositions`; `near`/`far` are the
/// clamped inputs the fractions were computed against.
struct SunSplits: Equatable {
    let clipPlanes: [Float]
    let fractions: [Float]
    let near: Float
    let far: Float
}

/// The viewer's split formula (`pipeline.cpp:10102–10134`)
/// verbatim, with the trunk's camera planes as the near/far
/// inputs (see the file KDoc): `near = clamp(nearClip, 0.01,
/// 4.0)`, `far = min(clamp(farClip, 16, 512), cameraFar)`,
/// `range = far − near`; `da = 1 − max(|lightDir·up|,
/// |lightDir·leftAxis|)` raised to `splitExponent.z`; `sxp =
/// splitExponent.y + (splitExponent.x − splitExponent.y) *
/// da`; plane i is `near + range * ((i+1)/4)^sxp`, and plane 0
/// is then padded ×1.25. `lightDir` is the direction the light
/// travels (the negative of the "direction towards the light"
/// the shell stores in `EnvironmentLight.lightDirection`).
/// `da` is coerced to [0, 1]: unit inputs already keep it
/// there, the coerce only guards a non-unit direction against
/// a NaN `pow`.
func resolveSunShadowSplits(
    nearClip: Float,
    farClip: Float,
    cameraFar: Float,
    splitExponent: CameraVec3,
    lightDir: CameraVec3,
    up: CameraVec3,
    leftAxis: CameraVec3
) -> SunSplits {
    let near = min(max(nearClip, 0.01), 4.0)
    let far = min(min(max(farClip, 16.0), 512.0), cameraFar)
    let range = far - near
    let da = min(max(1 - max(abs(lightDir.dot(up)), abs(lightDir.dot(leftAxis))), 0), 1)
    let sxp = splitExponent.y + (splitExponent.x - splitExponent.y) * pow(da, splitExponent.z)
    var planes = (0 ..< sunCascades).map { i in
        near + range * pow(Float(i + 1) / Float(sunCascades), sxp)
    }
    planes[0] *= sunFirstSplitPadding
    let fractions = (0 ..< (sunCascades - 1)).map { i in (planes[i] - near) / range }
    return SunSplits(clipPlanes: planes, fractions: fractions, near: near, far: far)
}

/// The viewer's shadow-map size (`pipeline.cpp:969–979`):
/// `BlurHappySize(x, scale) = U32(x * scale + 16.0f) & ~0xF` —
/// "must be even to avoid a stripe in the horizontal shadow
/// blur". `x` is the render-target dimension, `scale` is
/// `RenderShadowResolutionScale` (1.0 at default). `Int()`
/// truncates toward zero, matching Kotlin's `toInt()`.
func blurHappySize(_ x: Int, scale: Float) -> Int {
    Int(Float(x) * scale + 16) & -16
}

/// Sun shadows run iff `RenderShadowDetail` ≥ 1 (guard,
/// `pipeline.cpp:9915`).
func sunShadowsEnabled(_ shadowDetail: Int) -> Bool {
    shadowDetail >= sunShadowDetailMin
}

/// How many of the 4 splits the viewer renders for a
/// `RenderShadowSplits` value: split `j` is skipped when `j >
/// shadowSplits` (`pipeline.cpp:10196–10197`), so the count is
/// `shadowSplits + 1` clamped to [1, 4] — at the default 3 all
/// four render. The shell always renders 4 Filament cascades
/// (the cap is not surfaced in the UI); this is kept for the
/// record and for the mirror shells.
func sunSplitCount(_ shadowSplits: Int) -> Int {
    min(max(shadowSplits + 1, 1), sunCascades)
}

/// The Filament-side sun shadow options for one sync: the
/// square shadow-map size and the 4-cascade split fractions.
/// The viewer's sun maps are rectangular
/// (`BlurHappySize(resX) × BlurHappySize(resY)`); Filament
/// takes one square `mapSize`, so the shell uses the larger of
/// the two (a deliberate mapping decision — the wider dimension
/// keeps its resolution, the narrower is oversampled).
struct SunShadowOptions: Equatable {
    let mapSize: Int
    let splitFractions: [Float]
}

/// The app-side resolver: the viewer split fractions for the
/// current camera basis and light direction, plus the map size
/// for the current viewport. `nearClip`/`farClip` are the
/// trunk's camera-plane stand-ins for the viewer's
/// visible-AABB inputs (see the file KDoc); `cameraFar` is the
/// camera far plane. Pure — the bridge decides whether the
/// result is worth re-applying (see
/// `sunShadowNeedsReapply`).
func resolveSunShadowOptions(
    viewportWidth: Int,
    viewportHeight: Int,
    nearClip: Float,
    farClip: Float,
    cameraFar: Float,
    splitExponent: CameraVec3,
    lightDir: CameraVec3,
    up: CameraVec3,
    leftAxis: CameraVec3,
    resolutionScale: Float = shadowResolutionScaleDefault
) -> SunShadowOptions {
    let splits = resolveSunShadowSplits(
        nearClip: nearClip, farClip: farClip, cameraFar: cameraFar,
        splitExponent: splitExponent, lightDir: lightDir, up: up, leftAxis: leftAxis
    )
    let mapSize = max(
        blurHappySize(viewportWidth, scale: resolutionScale),
        blurHappySize(viewportHeight, scale: resolutionScale)
    )
    return SunShadowOptions(mapSize: mapSize, splitFractions: splits.fractions)
}

/// Apply hysteresis for the sun shadow options: re-apply when
/// the map size changed (unconditional — the size is the
/// shadow target itself) or when any fraction moved by more
/// than `sunSplitApplyEpsilon` (strict `>`). The first sync
/// always applies — the bridge's applied state starts nil, so
/// this function is only called with a previous options value.
func sunShadowNeedsReapply(old: SunShadowOptions, new: SunShadowOptions) -> Bool {
    old.mapSize != new.mapSize ||
        zip(old.splitFractions, new.splitFractions).contains { abs($0 - $1) > sunSplitApplyEpsilon }
}
