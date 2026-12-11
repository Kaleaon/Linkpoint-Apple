// Linkpoint for iOS — aurora atmosphere solver (mirror cycle 181).
//
// Swift-side mirror of the Android trunk's aurora / god-rays surface
// (Kaleaon/Linkpoint-Android remote c6c98df0, "feat(graphics): add
// atmospheric aurora and god rays", 2026-12-05):
// - `core/src/main/kotlin/app/linkpoint/core/env/AuroraAtmosphere.kt`
//   (260 lines: `AuroraRenderSettings`, `AuroraAtmosphereFrame`,
//   `AuroraAtmosphere.evaluate`) — this file is the line-faithful
//   transliteration of that solver, same constants, same clamps,
//   same evaluation order. Float arithmetic throughout, exactly like
//   the Kotlin (which converts its Double env values with
//   `.toFloat()` at each read).
// - `app/src/main/assets/materials/aurora_sky.mat` (53 lines) and
//   `app/src/main/assets/materials/god_rays.mat` (54 lines) — the two
//   Filament materials. Their GLSL is transcribed verbatim into
//   docs/AURORA-GOD-RAYS-IOS.md §5 with the Metal/Filament parameter
//   table; the `.mat` sources themselves are NOT vendored here —
//   iOS has no `.mat` files in the repo and no filamat step yet
//   (BF-181-2). The renderer leg compiles them the way the trunk's
//   `MobileMaterialCompiler.loadOrCompile` does on Android.
// - `app/src/main/kotlin/app/linkpoint/viewer/world/EnvironmentRenderer.kt`
//   `updateAurora` / `buildAuroraSky` / `buildGodRays` — the
//   per-frame wiring the Metal world view follows (docs §6):
//   aurora sky dome = inward-wound icosphere(2), additive, priority
//   1, shown only while `auroraStrength > 0.005`; god rays =
//   full-screen quad, additive, priority 7, shown only while
//   `godRaysStrength > 0.005`, kept out of the refraction pass.
// - `WorldRenderer.kt` per-frame call: `AuroraAtmosphere.evaluate`
//   then `environmentRenderer.updateAurora(frame, elapsedSeconds,
//   safeAspect, showSkyLayer)` then `syncAuroraFog(frame)`; bloom
//   scales `bloomStrength * 0.65` and gates on `glowOn &&
//   bloomStrength > 0.01`.
//
// This file is the model + the solver only — no renderer consumes it
// yet (renderer-pending, same as `EnvironmentLight.swift` E-1). The
// Filament-on-Metal world view wires it as its per-frame atmosphere
// solve (see docs/AURORA-GOD-RAYS-IOS.md).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): this file imports Foundation + simd only
// and bridges nothing — it is pure Swift over SIMD3<Float> triples,
// so it compiles standalone. The seams below are TODO(first-Xcode-build)
// in the doc, not guessed here:
// - (a) the `AuroraEnvironmentInput` seam: the caller fills it from
//   the base `EnvSample` (lightDirection / sunUp / lightColor /
//   ambientColor / sky.cloudPosDensity1[2] / hazeDensity / hazeHorizon
//   / blueHorizon / water.fogDensity / fogMod / fogColor). The base
//   C ABI export for `EnvSample` on iOS is unpinned (BF-181-1); until
//   it lands, the caller derives these from the fields that DO exist
//   — exactly the way `EnvironmentLight` derives its branch today.
// - (b) the `.mat` compile step for `aurora_sky` / `god_rays` on
//   iOS (BF-181-2).
// - (c) the per-frame call site in the Metal world view (O181-1).
// - (d) the GLES-side aurora (`GlesEnvironmentPasses.kt`,
//   `GlesShaderLibrary.kt`, `GlesPostBloomPass.kt`) has NO iOS
//   equivalent — iOS is Metal-only; nothing from it is mirrored.
//
// BASE STATUS (read-only; base-seed local HEAD c7a163f2 != remote
// f251ca87, U-67 in flight there, NOT modified): linkpoint-base does
// NOT have the aurora surface yet — `AuroraAtmosphere.kt` lives in
// Android's own core module, not in linkpoint-base commonMain, so
// there is no shared export to read. BF-181-1 asks base to adopt
// it (the same class of follow-up as BF-180-1 for LocalGridServer).
// Until then this Swift solver IS the iOS source of truth, and its
// numbers must agree with the Android solver — the test vectors in
// `LinkpointTests/AuroraAtmosphereTests.swift` pin that agreement
// against the Android `AuroraAtmosphereTest.kt` assertions.
//
// Test vectors: docs/AURORA-GOD-RAYS-IOS.md §Test vectors.

import Foundation
import simd

/// The aurora / god-rays / fog / bloom configuration (Android
/// `AuroraRenderSettings`, `AuroraAtmosphere.kt:14-44`). Persisted
/// fields live in `GraphicsRenderPreferences` (trunk `Prefs.kt`
/// keys `aurora_god_rays_enabled`, `aurora_god_rays_intensity`,
/// `aurora_sky_enabled`, `aurora_sky_intensity`,
/// `aurora_fog_density_multiplier`, `aurora_bloom_strength`,
/// `aurora_progressive_avatar_streaming`); `skyAuroraForcePreview`
/// is session-only on Android (`ViewerHost.setAuroraSkyForcePreview`
/// writes the flow, never the prefs) and is session-only here too.
struct AuroraRenderSettings: Equatable {
    /// Sun/moon radial god rays shader pass toggle. Default true.
    var godRaysEnabled: Bool = true
    /// Crepuscular ray intensity multiplier in [0, 1]. Default 0.65.
    var godRaysIntensity: Float = 0.65
    /// Night/twilight northern lights sky dome toggle. Default true.
    var skyAuroraEnabled: Bool = true
    /// Northern lights intensity multiplier in [0, 1]. Default 0.55.
    var skyAuroraIntensity: Float = 0.55
    /// When true, displays sky aurora regardless of sun elevation
    /// (useful in PhotoTools). Session-only, never persisted.
    /// Default false.
    var skyAuroraForcePreview: Bool = false
    /// Atmospheric fog density multiplier in [0, 2] (1.0 = region
    /// EEP baseline). Default 1.0.
    var fogDensityMultiplier: Float = 1.0
    /// Bloom/glow post-processing strength in [0, 1.5]. Default 0.55.
    var bloomStrength: Float = 0.55
    /// Prioritize self & nearby avatars ahead of distant scenery
    /// during streaming. Default true.
    var progressiveAvatarStreaming: Bool = true

    /// The trunk `AuroraRenderSettings.DEFAULT`.
    static let `default` = AuroraRenderSettings()

    /// Clamp every ranged field into its trunk range (Android
    /// `normalized()`, `AuroraAtmosphere.kt:36-41`). A stored value
    /// outside its range is clamped, never trusted as-is.
    func normalized() -> AuroraRenderSettings {
        var next = self
        next.godRaysIntensity = min(max(godRaysIntensity, 0), 1)
        next.skyAuroraIntensity = min(max(skyAuroraIntensity, 0), 1)
        next.fogDensityMultiplier = min(max(fogDensityMultiplier, 0), 2)
        next.bloomStrength = min(max(bloomStrength, 0), 1.5)
        return next
    }
}

/// Per-frame solved atmosphere, crepuscular god-ray, sky-aurora,
/// fog, and bloom parameters (Android `AuroraAtmosphereFrame`,
/// `AuroraAtmosphere.kt:49-70`). All vectors are [x, y, z] in
/// world space (Z up); colours are linear, matching the core's
/// `FloatArray` triples.
struct AuroraAtmosphereFrame: Equatable {
    var godRaysStrength: Float
    var sunScreenU: Float
    var sunScreenV: Float
    var godRaysColor: SIMD3<Float>
    var lightIsSun: Bool
    var sunAlignment: Float
    var auroraStrength: Float
    var auroraPhase: Float
    var auroraPrimaryColor: SIMD3<Float>
    var auroraSecondaryColor: SIMD3<Float>
    var fogDensity: Float
    var fogHeightFalloff: Float
    var fogHorizonColor: SIMD3<Float>
    var fogInscatterColor: SIMD3<Float>
    var fogInscatterPower: Float
    var underwater: Bool
    var bloomEnabled: Bool
    var bloomStrength: Float
    var bloomThreshold: Float
    var exposure: Float
}

/// The `EnvSample` fields `AuroraAtmosphere.evaluate` reads, as
/// plain values (Android `AuroraAtmosphere.kt:100-104, 126-129,
/// 175-180, 196-204`). The caller converts the base `DoubleArray`
/// triples with `Float(...)` — the Kotlin `.toFloat()` at each read
/// — so the solver stays pure Float like the trunk's.
///
/// - `lightDirection`: `state.lightDirection` — towards whichever
///   of sun / moon is up (the sun when both are); (0, 0, -1) when
///   neither is up (viewer `getLightDirection` else-branch,
///   `llsettingssky.cpp:1352-1367`).
/// - `sunUp`: `state.sunUp` — `sunDirection.z >= 0` on the
///   normalised direction (`Env.skyState`, `Environment.kt:501`).
/// - `lightColor`: `EnvSample.lightColor` — `sunUp ? sunDiffuse :
///   moonDiffuse`, the ATTENUATED sunlight colour, not the raw
///   `sky.sunlightColor` (`RegionEnvironment.kt:28`).
/// - `ambientColor`: `EnvSample.ambientColor` — the raw sky ambient
///   by day, the fixed moon ambient `(0.66, 0.66, 1.2) * 0.0125`
///   by night (`RegionEnvironment.kt:42`).
/// - `cloudDensity`: `sky.cloudPosDensity1[2]` (LLSettingsSky
///   cloud_pos_density1 .z; 0.35 when the vec4 is absent —
///   `getOrElse(2) { 0.35 }`).
/// - `hazeDensity` / `hazeHorizon`: `sky.hazeDensity` /
///   `sky.hazeHorizon`.
/// - `blueHorizon`: `sky.blueHorizon`.
/// - `waterFogDensity` / `waterFogMod` / `waterFogColor`:
///   `water.fogDensity` / `water.fogMod` / `water.fogColor`.
struct AuroraEnvironmentInput: Equatable {
    var lightDirection: SIMD3<Float>
    var sunUp: Bool
    var lightColor: SIMD3<Float>
    var ambientColor: SIMD3<Float>
    var cloudDensity: Float
    var hazeDensity: Float
    var hazeHorizon: Float
    var blueHorizon: SIMD3<Float>
    var waterFogDensity: Float
    var waterFogMod: Float
    var waterFogColor: SIMD3<Float>
}

/// Pure-Swift solver for Aurora-Viewer visual effects (Android
/// `AuroraAtmosphere.evaluate`, `AuroraAtmosphere.kt:96-243`):
/// screen-space sun & moon crepuscular god-ray projection, elevation
/// envelope, and cloud modulation; night & twilight sky aurora
/// visibility curve and curtain phase; height-aware + directional
/// Mie-inscatter atmospheric fog; unified bloom & exposure
/// parameters for ES 3.0/2.0 and Filament.
enum AuroraAtmosphere {
    /// Night/twilight aurora primary (emerald).
    static let auroraEmerald = SIMD3<Float>(0.14, 0.92, 0.60)
    /// Night/twilight aurora secondary (violet).
    static let auroraViolet = SIMD3<Float>(0.56, 0.24, 0.90)
    /// Moon god-ray tint (cool blue-white).
    static let moonRayTint = SIMD3<Float>(0.68, 0.80, 1.00)

    /// Solve one frame's atmosphere from the environment sample,
    /// the camera pose, the viewport aspect ratio, the region water
    /// height, and the elapsed seconds (the trunk's `timeSeconds`).
    /// `glowEnabled` is the trunk's glow/bloom master toggle
    /// (`bridge.glowOn` on iOS).
    static func evaluate(
        input: AuroraEnvironmentInput,
        cameraPose: CameraPose,
        aspectRatio: Float,
        waterHeight: Float,
        timeSeconds: Float,
        settings: AuroraRenderSettings = .default,
        glowEnabled: Bool = true
    ) -> AuroraAtmosphereFrame {
        let cfg = settings.normalized()
        let underwater = cameraPose.eye.z < waterHeight

        // Active directional light vector (normalized, Z-up).
        let lLen = max(length(input.lightDirection), 1e-5)
        let l = input.lightDirection / lLen
        let lz = l.z

        // Camera orthonormal basis in Z-up region coordinates.
        let fwd = normalizeOrDefault(cameraPose.center - cameraPose.eye, SIMD3<Float>(1, 0, 0))
        let upHint = normalizeOrDefault(cameraPose.up, SIMD3<Float>(0, 0, 1))
        let right = normalizeOrDefault(cross(fwd, upHint), SIMD3<Float>(0, -1, 0))
        let camUp = normalizeOrDefault(cross(right, fwd), SIMD3<Float>(0, 0, 1))

        let forwardDot = dot(fwd, l)
        let rightDot = dot(right, l)
        let upDot = dot(camUp, l)

        // Project light direction to normalized screen coordinates
        // [0, 1] (clamped safely off-screen).
        let safeAspect = min(max(aspectRatio, 0.35), 4.0)
        let fovRad = min(max(cameraPose.fovYDegrees, 25), 120) * Float.pi / 180.0
        let tanHalfY = max(tan(fovRad * 0.5), 0.1)
        let tanHalfX = tanHalfY * safeAspect
        let projDenom = max(forwardDot, 0.12)
        let ndcX = min(max(rightDot / (projDenom * tanHalfX), -1.6), 1.6)
        let ndcY = min(max(upDot / (projDenom * tanHalfY), -1.6), 1.6)
        let sunScreenU = ndcX * 0.5 + 0.5
        let sunScreenV = ndcY * 0.5 + 0.5

        // Crepuscular god rays envelope:
        //  - Requires forward hemisphere alignment (smooth ramp from
        //    dot 0.15 to 0.95)
        //  - Smooth horizon fade as light sets below horizon; gentle
        //    boost near golden-hour grazing angles
        //  - Modulated by cloud cover so moderate clouds accentuate
        //    shafts without vanishing in clear skies
        let alignment = smoothstep(0.12, 0.96, forwardDot)
        let horizonFade = smoothstep(-0.08, 0.12, lz)
        let goldenHourBoost = 1.0 + 0.35 * (1.0 - smoothstep(0.08, 0.65, abs(lz)))
        let cloudCoverage = min(max(input.cloudDensity, 0), 1)
        let cloudAccent = 0.78 + 0.32 * smoothstep(0.05, 0.55, cloudCoverage)
            * (1 - 0.55 * smoothstep(0.75, 1, cloudCoverage))
        let bodyScale: Float = input.sunUp ? 1.0 : 0.58
        let offScreenDist = max(max(abs(ndcX) - 1.0, abs(ndcY) - 1.0), 0)
        let offScreenFade = 1.0 - smoothstep(0.0, 0.6, offScreenDist)

        let godRaysStrength: Float
        if !cfg.godRaysEnabled || underwater || cfg.godRaysIntensity <= 0.001 {
            godRaysStrength = 0
        } else {
            godRaysStrength = min(max(
                cfg.godRaysIntensity * alignment * horizonFade * goldenHourBoost
                    * cloudAccent * bodyScale * offScreenFade, 0
            ), 1.0)
        }

        let sunColor = input.lightColor
        let godRaysColor: SIMD3<Float>
        if input.sunUp {
            // Warm atmospheric gold blended with the region's actual
            // EEP sunlight color.
            godRaysColor = SIMD3<Float>(
                min(max(sunColor.x * 0.78 + 0.28, 0.35), 1.25),
                min(max(sunColor.y * 0.72 + 0.20, 0.28), 1.15),
                min(max(sunColor.z * 0.58 + 0.10, 0.18), 1.05)
            )
        } else {
            godRaysColor = SIMD3<Float>(
                min(max(moonRayTint.x * 0.75 + sunColor.x * 0.35, 0.35), 1.0),
                min(max(moonRayTint.y * 0.75 + sunColor.y * 0.35, 0.45), 1.0),
                min(max(moonRayTint.z * 0.80 + sunColor.z * 0.30, 0.60), 1.1)
            )
        }

        // Sky aurora (northern lights) visibility: emerges naturally
        // during twilight & night, or whenever PhotoTools
        // force-preview is toggled on.
        let sunZ: Float = input.sunUp ? lz : -abs(lz)
        let nightVisibility: Float
        if cfg.skyAuroraForcePreview {
            nightVisibility = 1.0
        } else {
            let twilightCurve = 1.0 - smoothstep(-0.10, 0.16, sunZ)
            nightVisibility = input.sunUp ? twilightCurve : max(twilightCurve, 0.85)
        }
        let auroraStrength: Float
        if !cfg.skyAuroraEnabled || underwater || cfg.skyAuroraIntensity <= 0.001 {
            auroraStrength = 0
        } else {
            auroraStrength = min(max(cfg.skyAuroraIntensity * nightVisibility, 0), 1.0)
        }
        var auroraPhase = (timeSeconds * 0.18).truncatingRemainder(dividingBy: Float(2 * Double.pi))
        if auroraPhase < 0 {
            auroraPhase += Float(2 * Double.pi)
        }

        // Atmospheric distance + height fog parameters.
        let hazeBase = min(max(input.hazeDensity, 0.05), 2.5) * 0.0042
            + min(max(input.hazeHorizon, 0), 1.5) * 0.0018
        let fogDensity: Float
        if underwater {
            fogDensity = min(max(
                Float(WaterFog.modifiedWaterFogDensity(
                    density: Double(input.waterFogDensity),
                    fogMod: Double(input.waterFogMod),
                    underwater: true
                )), 0.02
            ), 4.0)
        } else {
            fogDensity = min(max(hazeBase * cfg.fogDensityMultiplier, 0), 0.035)
        }
        let fogHeightFalloff: Float = underwater
            ? 0.0
            : min(max(0.012 + 0.006 * cfg.fogDensityMultiplier, 0.004), 0.03)

        let fogHorizonColor: SIMD3<Float>
        if underwater {
            fogHorizonColor = SIMD3<Float>(
                min(max(input.waterFogColor.x, 0), 1),
                min(max(input.waterFogColor.y, 0), 1),
                min(max(input.waterFogColor.z, 0), 1)
            )
        } else {
            let bh = input.blueHorizon
            let amb = input.ambientColor
            let dayMix: Float = input.sunUp ? 0.76 : 0.42
            fogHorizonColor = SIMD3<Float>(
                min(max(bh.x * dayMix + amb.x * (1 - dayMix), 0.02), 1),
                min(max(bh.y * dayMix + amb.y * (1 - dayMix), 0.03), 1),
                min(max(bh.z * dayMix + amb.z * (1 - dayMix), 0.05), 1)
            )
        }

        let fogInscatterColor = SIMD3<Float>(
            min(max(godRaysColor.x, 0.15), 1.15),
            min(max(godRaysColor.y, 0.15), 1.15),
            min(max(godRaysColor.z, 0.15), 1.15)
        )
        let fogInscatterPower: Float = input.sunUp ? 6.5 : 5.0

        let effectiveBloomEnabled = glowEnabled && cfg.bloomStrength > 0.01
        let effectiveBloomStrength: Float = effectiveBloomEnabled ? cfg.bloomStrength : 0
        let bloomThreshold = min(max(1.05 - 0.18 * min(effectiveBloomStrength, 1.0), 0.75), 1.15)
        let exposure: Float = input.sunUp ? 1.0 : 1.08

        return AuroraAtmosphereFrame(
            godRaysStrength: godRaysStrength,
            sunScreenU: sunScreenU,
            sunScreenV: sunScreenV,
            godRaysColor: godRaysColor,
            lightIsSun: input.sunUp,
            sunAlignment: alignment,
            auroraStrength: auroraStrength,
            auroraPhase: auroraPhase,
            auroraPrimaryColor: auroraEmerald,
            auroraSecondaryColor: auroraViolet,
            fogDensity: fogDensity,
            fogHeightFalloff: fogHeightFalloff,
            fogHorizonColor: fogHorizonColor,
            fogInscatterColor: fogInscatterColor,
            fogInscatterPower: fogInscatterPower,
            underwater: underwater,
            bloomEnabled: effectiveBloomEnabled,
            bloomStrength: effectiveBloomStrength,
            bloomThreshold: bloomThreshold,
            exposure: exposure
        )
    }

    /// GLSL-style smoothstep (Android `AuroraAtmosphere.smoothstep`,
    /// `AuroraAtmosphere.kt:245-249`, internal there — public here so
    /// the tests can pin it directly).
    static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        if edge0 == edge1 {
            return x < edge0 ? 0 : 1
        }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(
            a.y * b.z - a.z * b.y,
            a.z * b.x - a.x * b.z,
            a.x * b.y - a.y * b.x
        )
    }

    private static func normalizeOrDefault(_ v: SIMD3<Float>, _ fallback: SIMD3<Float>) -> SIMD3<Float> {
        let len = length(v)
        return len > 1e-5 ? v / len : fallback
    }
}
