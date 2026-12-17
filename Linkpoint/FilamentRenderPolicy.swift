// Linkpoint for iOS — Filament render policy (mirror cycle 369, STAGED).
//
// Pure-Swift mirror of the Android trunk's Filament post-processing /
// view-fog / sky-dome policy from commit
// `853f4c00de4f3b547d96b8634549550af847167a`
// ("feat(materials): enable depth culling and correct sky dome
// clipping", Android 2.0.5 / v2.0.0.107), parent `d7557524`:
//
// - `core/src/main/kotlin/app/linkpoint/core/scene/FilamentRenderPolicy.kt`
//   (added, 202 lines) — the policy itself; this file is its
//   line-faithful transliteration: same constants, same guards,
//   same clamps, same evaluation order.
// - `core/src/main/kotlin/app/linkpoint/core/diagnostics/SceneDiagnostics.kt`
//   (+43) — the six new `RenderDebugFilter` toggles + `hasActiveOverrides`
//   + `RenderPipelineTelemetry` + the formatter section; the filter
//   and the telemetry model are mirrored here, the snapshot field
//   and the formatter hook land via `SceneDiagnosticsSnapshot.swift.patch`.
// - `app/src/main/kotlin/app/linkpoint/viewer/world/EnvironmentRenderer.kt`
//   (+34/-12) — `setLayerVisibility(showSky:showWater:showCloudsAndStars:)`
//   + `updateAurora` effective strengths + `activeGodRaysStrength`;
//   the visibility shape is `EnvironmentLayerVisibility` below.
// - The four `.mat` sources (aurora_sky / clouds / god_rays / stars)
//   + the shared `materials/clouds.mat` / `materials/stars.mat` —
//   NOT vendored here: iOS has no `.mat` files in the repo and no
//   filamat step yet (BF-181-2, same as `AuroraAtmosphere.swift`).
//   The sky-dome / depth-culling numbers are pinned in
//   `FILAMENT-RENDER-POLICY-IOS.md` §5 + the TODO(first-Xcode-build)
//   item there; the renderer leg compiles the shared sources the way
//   the trunk's `MobileMaterialCompiler.loadOrCompile` does on Android.
//
// This file is the model + the resolvers only — no renderer consumes
// it yet (renderer-pending, same as `AuroraAtmosphere.swift`). The
// Filament-on-Metal world view wires it as its per-frame policy solve
// (see the doc). It references ONLY names that already exist in the
// live tree: `GlowSettings` / `GlowBloomOptions` / `resolveGlowBloom` /
// `glowBufferResolution` / `glowResolutionPowDefault` (`Glow.swift`),
// `AuroraRenderSettings` / `AuroraAtmosphereFrame`
// (`AuroraAtmosphere.swift`). It defines NO name the live tree already
// has (`RenderDebugFilter`, `FilamentRenderPolicy`,
// `RenderPipelineTelemetry`, `EnvironmentLayerVisibility`,
// `FilamentPostProcessPlan`, `FilamentViewFogPlan` — all verified
// absent from `Linkpoint/` + `LinkpointTests/` this cycle).
//
// SCOPE — what this file deliberately does NOT mirror (cycle 370):
// the UI-shell half of 853f4c00 (`ClassicAppShells` /
// `LiquidGlassShaders` / `SkinNativeControls` + `WorldDiagnosticsPanel`
// + the theme/layout deltas) and the trunk's remaining
// `RenderDebugFilter` fields (avatar / mesh / sculpt / prim /
// particle / terrain / water toggles, `hiddenLocalIds`) — the filter
// here carries exactly the fields the policy resolvers read, plus
// `showSky` / `isolatedLocalId`, which the god-rays / aurora gates
// need. The full filter mirror is a renderer-leg item.
//
// NO forward/back dispatch is touched here; no movement state is
// read or written. No Xcode here — UNVERIFIED-ON-APPLE until the
// first Xcode build (Apple proof pending).

import Foundation

/// Resolved Filament 1.81 post-processing & bloom configuration.
///
/// Pure model in the shell so tests can pin Filament's
/// bloom / highlight / post-process guards independently of any
/// Filament binding (Android `FilamentPostProcessPlan`,
/// `FilamentRenderPolicy.kt:13-24`).
struct FilamentPostProcessPlan: Equatable {
    var postProcessingEnabled: Bool
    var bloomEnabled: Bool
    var bloomStrength: Float
    var bloomResolution: Int
    var bloomLevels: Int
    var bloomThreshold: Bool
    var bloomHighlightClamp: Float
    var bloomAnamorphism: Float
    var bloomLensFlare: Bool
    var bloomAdditive: Bool
    var toneMappingLabel: String
}

/// Resolved Filament 1.81 `View.FogOptions` configuration.
///
/// Linkpoint world space is Z-up, whereas Filament's built-in
/// `View.FogOptions` assumes Y-up (`worldPosition.y - fog.height`)
/// and applies across unlit / device-domain layers. Mirror cycle
/// 715 (Android 743ed983): view fog is enabled by default above
/// water as Z-up-safe flat distance fog — Y-up height falloff, IBL
/// fog color injection, and radial in-scattering stay disabled so
/// it cannot create a screen-covering white haze oval; underwater
/// fog remains handled in Z-up shaders (Android
/// `FilamentViewFogPlan`, `FilamentRenderPolicy.kt`).
struct FilamentViewFogPlan: Equatable {
    var enabled: Bool
    var distance: Float
    var cutOffDistance: Float
    var maximumOpacity: Float
    var density: Float
    var height: Float
    var heightFalloff: Float
    var inScatteringStart: Float
    var inScatteringSize: Float
    var fogColorFromIbl: Bool
    var colorR: Float
    var colorG: Float
    var colorB: Float
}

/// Live 3D diagnostic overrides for the Filament passes.
///
/// BOUNDED MIRROR of the trunk's `RenderDebugFilter`
/// (`SceneDiagnostics.kt:30-65`): only the fields the cycle-369
/// policy resolvers read are carried here — `showSky` (the sky
/// gate the god-rays / aurora resolvers check), the six new
/// toggles, and `isolatedLocalId` (the diagnostic isolation the
/// gates check). The trunk's remaining fields (avatar / mesh /
/// sculpt / prim / particle / terrain / water toggles,
/// `hiddenLocalIds`) are NOT mirrored in this leg; `hasActiveOverrides`
/// below therefore reports only the overrides this filter can express.
struct RenderDebugFilter: Equatable {
    var showSky: Bool = true
    var showCloudsAndStars: Bool = true
    var showSkyAurora: Bool = true
    var showGodRays: Bool = true
    var showFilamentBloom: Bool = true
    /// Filament built-in View.FogOptions configured for Z-up-safe
    /// flat distance fog (enabled by default, cycle 715).
    var showFilamentViewFog: Bool = true
    var enableDynamicResolution: Bool = true
    var isolatedLocalId: Int64?

    /// True when any carried override differs from the defaults
    /// (Android `RenderDebugFilter.hasActiveOverrides`,
    /// `SceneDiagnostics.kt:45-65`, restricted to the fields above).
    var hasActiveOverrides: Bool {
        !showSky ||
            !showCloudsAndStars ||
            !showSkyAurora ||
            !showGodRays ||
            !showFilamentBloom ||
            !showFilamentViewFog ||
            !enableDynamicResolution ||
            isolatedLocalId != nil
    }
}

/// One frame's render-pipeline & post-processing telemetry.
///
/// Android `RenderPipelineTelemetry` (`SceneDiagnostics.kt:212-229`),
/// field-for-field. The iOS `SceneDiagnosticsSnapshot`
/// (`RenderBackendSelector.swift:464`) does NOT carry this field yet
/// — it lands via `SceneDiagnosticsSnapshot.swift.patch`. The
/// `backendLabel` is a plain string: the Metal world view passes
/// "Filament (Metal)" / "Filament (Reduced Metal)" (the iOS engine
/// labels, `RenderBackendSelector.swift`), where Android passes
/// "Filament (OpenGL ES)" / "OpenGL ES 3.0" / "OpenGL ES 2.0".
struct RenderPipelineTelemetry: Equatable {
    var backendLabel: String
    var postProcessingEnabled: Bool
    var toneMapping: String
    var bloomEnabled: Bool
    var bloomStrength: Float
    var bloomLevels: Int
    var bloomHighlightClamp: Float
    var viewFogEnabled: Bool
    var viewFogIblColor: Bool
    var dynamicResolutionEnabled: Bool
    var maxRenderScalePercent: Int
    var auroraSkyActive: Bool
    var godRaysActive: Bool
    var godRaysStrength: Float
    var refractionPassActive: Bool
}

extension RenderPipelineTelemetry {
    /// The diagnostics-markdown section for this telemetry — the
    /// iOS form of the trunk formatter's telemetry block
    /// (`SceneDiagnosticsFormatter.toMarkdown`,
    /// `SceneDiagnostics.kt:679-696`). Line-for-line the same
    /// headings, labels, and number formats (`%.3f` strength,
    /// `%.2f` highlight clamp) so the Android golden
    /// (`highlightClamp=`4.00``, the Filament View Fog line) pins
    /// identically here. The live diagnostics inspector wires this
    /// in when the snapshot field lands (see the patch file).
    var markdownSection: String {
        """
        ## Render Pipeline & Post-Processing Telemetry
        - **Backend:** `\(backendLabel)` · **Post-Processing:** `\(postProcessingEnabled)` · **Tone Mapping:** `\(toneMapping)`
        - **Bloom:** enabled=`\(bloomEnabled)`, strength=`\(String(format: "%.3f", bloomStrength))`, levels=`\(bloomLevels)`, highlightClamp=`\(String(format: "%.2f", bloomHighlightClamp))`
        - **Filament View Fog:** enabled=`\(viewFogEnabled)`, iblColor=`\(viewFogIblColor)`
        - **Dynamic Resolution:** enabled=`\(dynamicResolutionEnabled)`, maxScale=`\(maxRenderScalePercent)%`
        - **Atmosphere & Offscreen Passes:** auroraSky=`\(auroraSkyActive)`, godRays=`\(godRaysActive)` (strength=`\(String(format: "%.3f", godRaysStrength))`), refractionPass=`\(refractionPassActive)`
        """
    }
}

/// Environment-layer visibility — the Android
/// `EnvironmentRenderer.setLayerVisibility(showSky:showWater:showCloudsAndStars:)`
/// signature (`EnvironmentRenderer.kt:113-119`) as a pure iOS model.
///
/// GAP G-369-1 (recorded, never faked): the iOS `SessionBridge` has
/// NO layer-visibility surface yet — no `setLayerVisibility`, no
/// `showSky` / `showWater` / `showCloudsAndStars` property anywhere
/// in the bridge (verified this cycle: only the environment-map /
/// refraction-map / glint / underwater binds exist). The Metal world
/// view consumes this model and adds the bridge surface at the first
/// Xcode build (TODO(first-Xcode-build), doc §6).
struct EnvironmentLayerVisibility: Equatable {
    var showSky: Bool = true
    var showWater: Bool = true
    var showCloudsAndStars: Bool = true

    /// Cloud + star entities leave the scene when the sky is off OR
    /// the clouds-and-stars layer is off
    /// (`EnvironmentRenderer.kt:132-141`).
    var cloudAndStarEntitiesRemoved: Bool { !showSky || !showCloudsAndStars }

    /// Aurora + god-ray entities leave the scene only when the sky
    /// itself is off (`EnvironmentRenderer.kt:142-152`).
    var auroraAndGodRaysRemoved: Bool { !showSky }
}

/// Pure policy resolvers for Filament-specific post-processing,
/// atmospheric view fog, and reversed-Z sky-dome clipping invariants
/// (Android `FilamentRenderPolicy`, `FilamentRenderPolicy.kt:50-202`).
enum FilamentRenderPolicy {
    /// Filament 1.81 uses a reversed-Z depth buffer (`1.0` = near
    /// plane, `0.0` = far plane). Sky-dome, cloud, star, and aurora
    /// shaders must pin clip-space Z to `0.0` (far plane), NEVER
    /// `clip.w` (`z/w = 1.0`, near plane).
    static let reversedZFarPlaneNDC: Float = 0.0

    /// Maximum highlight radiance fed into Filament's bloom mip chain
    /// to prevent white-oval blowouts.
    static let maxBloomHighlightClamp: Float = 4.0

    /// Upper bound on Filament additive bloom strength so bright
    /// skies / faces never veil the viewport.
    static let maxFilamentBloomStrength: Float = 0.28

    /// Tighter 3-level Gaussian pyramid keeps glow localized on
    /// emissive prims instead of filling the screen. The trunk's
    /// `SAFE_FILAMENT_BLOOM_LEVELS = GLOW_FILAMENT_LEVELS_MIN`;
    /// iOS `glowFilamentLevelsMin` is the same 3 (`Glow.swift`).
    static let safeFilamentBloomLevels: Int = glowFilamentLevelsMin

    /// Conservative cap on additive crepuscular god-ray intensity in
    /// Filament so it cannot wash out the screen.
    static let maxFilamentGodRaysStrength: Float = 0.45

    /// Sky-dome radius the 96331384 materials project onto: 1060 m,
    /// below `cameraFarMeters` (1100 m) and above max draw distance
    /// (512 m). Pinned in the `.mat` vertex shaders
    /// (`getWorldCameraPosition() + p * 1060.0`, world vertex domain;
    /// nested shells in SkyWorldDomainPolicy).
    static let skyDomeRadiusMeters: Float = 1060

    /// Camera far plane (Android `CAMERA_FAR`; iOS
    /// `sunShadowCameraFar = 1100.0`, `SunShadow.swift:169`).
    static let cameraFarMeters: Float = 1100

    /// Resolve safe Filament post-processing and bloom options from
    /// viewer glow settings, Aurora frame parameters, and live 3D
    /// diagnostic overrides (Android `resolvePostProcess`,
    /// `FilamentRenderPolicy.kt:65-112`).
    static func resolvePostProcess(
        glowOn: Bool,
        auroraSettings: AuroraRenderSettings,
        auroraFrame: AuroraAtmosphereFrame?,
        filter: RenderDebugFilter = RenderDebugFilter()
    ) -> FilamentPostProcessPlan {
        let requestedStrength = auroraFrame?.bloomStrength ?? auroraSettings.bloomStrength
        let bloomActive = glowOn &&
            filter.showFilamentBloom &&
            auroraSettings.bloomStrength > 0.01 &&
            requestedStrength > 0.01
        if !bloomActive {
            return FilamentPostProcessPlan(
                postProcessingEnabled: false,
                bloomEnabled: false,
                bloomStrength: 0,
                bloomResolution: glowBufferResolution(resolutionPow: glowResolutionPowDefault),
                bloomLevels: safeFilamentBloomLevels,
                bloomThreshold: true,
                bloomHighlightClamp: maxBloomHighlightClamp,
                bloomAnamorphism: 1.0,
                bloomLensFlare: false,
                bloomAdditive: true,
                toneMappingLabel: "OFF"
            )
        }
        let safeStrength = min(max(requestedStrength * 0.35, 0.02), maxFilamentBloomStrength)
        let base = resolveGlowBloom(enabled: true, settings: GlowSettings(strength: safeStrength))
        return FilamentPostProcessPlan(
            postProcessingEnabled: true,
            bloomEnabled: true,
            bloomStrength: min(base.strength, maxFilamentBloomStrength),
            bloomResolution: min(base.resolution, 384),
            bloomLevels: safeFilamentBloomLevels,
            bloomThreshold: true,
            bloomHighlightClamp: maxBloomHighlightClamp,
            bloomAnamorphism: 1.0,
            bloomLensFlare: false,
            bloomAdditive: base.blendAdditive,
            toneMappingLabel: "LINEAR"
        )
    }

    /// Resolve Filament `View.FogOptions`.
    ///
    /// Enabled by default above water when
    /// `auroraFrame.fogDensity > 0.0005` (cycle 715, Android
    /// 743ed983); always disabled underwater (where dedicated
    /// Z-up water-fog shaders handle attenuation), at negligible
    /// density, or when explicitly disabled via Diagnostics
    /// (`filter.showFilamentViewFog == false`). Enforces Z-up-safe
    /// parameters: `height = 0`, `heightFalloff = 0`,
    /// `fogColorFromIbl = false`, and `inScatteringSize = -1`
    /// (Android `resolveViewFog`, `FilamentRenderPolicy.kt`).
    ///
    /// TRANSLATION NOTE: the trunk reads the horizon color with
    /// `getOrElse` defaults `(0.6, 0.7, 0.85)` for a short
    /// `FloatArray`; iOS `fogHorizonColor` is a full `SIMD3<Float>`,
    /// so the default branch is unreachable here and the components
    /// are clamped `[0, 1]` directly.
    static func resolveViewFog(
        auroraFrame: AuroraAtmosphereFrame,
        drawDistanceMeters: Float,
        cameraFar: Float,
        filter: RenderDebugFilter = RenderDebugFilter()
    ) -> FilamentViewFogPlan {
        let enabled = filter.showFilamentViewFog && !auroraFrame.underwater && auroraFrame.fogDensity > 0.0005
        if !enabled {
            return FilamentViewFogPlan(
                enabled: false,
                distance: 0,
                cutOffDistance: Float.infinity,
                maximumOpacity: 0,
                density: 0,
                height: 0,
                heightFalloff: 0,
                inScatteringStart: 0,
                inScatteringSize: -1,
                fogColorFromIbl: false,
                colorR: 0,
                colorG: 0,
                colorB: 0
            )
        }
        return FilamentViewFogPlan(
            enabled: true,
            distance: 36,
            cutOffDistance: min(max(drawDistanceMeters * 1.10, 64), max(cameraFar - 40, 64)),
            maximumOpacity: min(max(auroraFrame.fogDensity * 14, 0.04), 0.45),
            density: min(max(auroraFrame.fogDensity * 0.25, 0.0005), 0.012),
            // Filament View.FogOptions treats `height` as world Y;
            // disable height falloff so Z-up region movement along Y
            // never saturates fog density.
            height: 0,
            heightFalloff: 0,
            inScatteringStart: 0,
            inScatteringSize: -1,
            // Never inject bright HDR IBL cubemap radiance into fog color.
            fogColorFromIbl: false,
            colorR: min(max(auroraFrame.fogHorizonColor.x, 0), 1),
            colorG: min(max(auroraFrame.fogHorizonColor.y, 0), 1),
            colorB: min(max(auroraFrame.fogHorizonColor.z, 0), 1)
        )
    }

    /// Effective dynamic resolution enablement combining user graphics
    /// setting and diagnostic filter (Android
    /// `resolveDynamicResolutionEnabled`,
    /// `FilamentRenderPolicy.kt:166-170`).
    static func resolveDynamicResolutionEnabled(
        userEnabled: Bool,
        filter: RenderDebugFilter = RenderDebugFilter()
    ) -> Bool {
        userEnabled && filter.enableDynamicResolution
    }

    /// Bounded Filament god-ray strength that respects diagnostic
    /// isolation and avoids white-oval washout (Android
    /// `resolveGodRaysStrength`, `FilamentRenderPolicy.kt:173-182`).
    static func resolveGodRaysStrength(
        rawStrength: Float,
        showSky: Bool,
        filter: RenderDebugFilter = RenderDebugFilter()
    ) -> Float {
        if !showSky || !filter.showSky || !filter.showGodRays || filter.isolatedLocalId != nil { return 0 }
        if !rawStrength.isFinite || rawStrength <= 0.005 { return 0 }
        return min(max(rawStrength * 0.65, 0), maxFilamentGodRaysStrength)
    }

    /// Bounded Filament sky-aurora strength respecting live diagnostic
    /// toggles (Android `resolveSkyAuroraStrength`,
    /// `FilamentRenderPolicy.kt:185-194`).
    static func resolveSkyAuroraStrength(
        rawStrength: Float,
        showSky: Bool,
        filter: RenderDebugFilter = RenderDebugFilter()
    ) -> Float {
        if !showSky || !filter.showSky || !filter.showSkyAurora || filter.isolatedLocalId != nil { return 0 }
        if !rawStrength.isFinite || rawStrength <= 0.005 { return 0 }
        return min(max(rawStrength, 0), 1)
    }
}
