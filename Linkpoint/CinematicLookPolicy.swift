// Linkpoint for iOS — CinematicLook core contract
// (mirror cycle 417, STAGED).
//
// Swift translation of Android 087c87c7 CinematicLook core
// contract as briefed by the mirror coordinator: PhotoLookFilter
// presets, ToneMapperCurve, StudioBackdropMode, defaults,
// resolve clamps, circle-of-confusion, and >0.02 active
// thresholds. Landing is BLOCKED on the s896 execution-risk
// flag — this file is staged only, not landed to
// Kaleaon/Linkpoint-Apple.
//
// iOS parameters (translation, never a copy of Android/macOS
// shell): Swift/SwiftUI, touch, single-window phone/tablet,
// safe areas owned by the shell, Filament on Metal over the
// iosArm64/iosSimulatorArm64 XCFramework. Pure value-type
// policy — no SwiftUI/UIKit, no Filament/Metal calls. The shell
// binds sliders/pickers (44pt minimum touch targets, controls
// inside the safe area), persists state, and feeds the resolved
// values to the Metal post chain / depth-of-field pass; that
// live wiring is catch-up, not claimed here.
//
// Preset tuple order is (exposure, contrast, saturation,
// temperature). Resolve combines preset with manual controls:
// exposure/temperature add, contrast/saturation multiply, then
// clamp — Neutral is the identity, so defaults resolve neutral.
// Verify this combination rule against Android source at
// landing (gap G-417-2 in CINEMATIC-LOOK-IOS.md).

import Foundation

enum PhotoLookFilter: String, CaseIterable, Equatable {
    case neutral = "NEUTRAL"
    case goldenFilm = "GOLDEN_FILM"
    case noir = "NOIR"
    case cyberNeon = "CYBER_NEON"
    case pastelDream = "PASTEL_DREAM"
    case arcticFrost = "ARCTIC_FROST"

    var label: String {
        switch self {
        case .neutral: return "Neutral"
        case .goldenFilm: return "Golden Film"
        case .noir: return "Noir B&W"
        case .cyberNeon: return "Cyber Neon"
        case .pastelDream: return "Pastel Dream"
        case .arcticFrost: return "Arctic Frost"
        }
    }

    var exposure: Double {
        switch self {
        case .neutral: return 0
        case .goldenFilm: return 0.12
        case .noir: return 0.05
        case .cyberNeon: return 0.08
        case .pastelDream: return 0.22
        case .arcticFrost: return 0.06
        }
    }

    var contrast: Double {
        switch self {
        case .neutral: return 1
        case .goldenFilm: return 1.08
        case .noir: return 1.32
        case .cyberNeon: return 1.20
        case .pastelDream: return 0.90
        case .arcticFrost: return 1.06
        }
    }

    var saturation: Double {
        switch self {
        case .neutral: return 1
        case .goldenFilm: return 1.14
        case .noir: return 0.04
        case .cyberNeon: return 1.38
        case .pastelDream: return 0.86
        case .arcticFrost: return 0.88
        }
    }

    var temperature: Double {
        switch self {
        case .neutral: return 0
        case .goldenFilm: return 0.26
        case .noir: return -0.05
        case .cyberNeon: return -0.18
        case .pastelDream: return 0.10
        case .arcticFrost: return -0.34
        }
    }
}

enum ToneMapperCurve: String, CaseIterable, Equatable {
    case neutral = "NEUTRAL"
    case aces = "ACES"
    case filmic = "FILMIC"
    case linear = "LINEAR"

    var label: String {
        switch self {
        case .neutral: return "Neutral"
        case .aces: return "ACES"
        case .filmic: return "Filmic"
        case .linear: return "Linear"
        }
    }
}

/// Tuple order is (isolatesSubject, red, green, blue); WORLD
/// keeps the live scene, studio modes replace the backdrop.
enum StudioBackdropMode: String, CaseIterable, Equatable {
    case world = "WORLD"
    case studioBlack = "STUDIO_BLACK"
    case studioWhite = "STUDIO_WHITE"
    case chromaGreen = "CHROMA_GREEN"
    case softSlate = "SOFT_SLATE"

    var label: String {
        switch self {
        case .world: return "World"
        case .studioBlack: return "Studio Black"
        case .studioWhite: return "Studio White"
        case .chromaGreen: return "Chroma Green"
        case .softSlate: return "Soft Slate"
        }
    }

    var isolatesSubject: Bool { self != .world }

    var red: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.02
        case .studioWhite: return 0.96
        case .chromaGreen: return 0.02
        case .softSlate: return 0.14
        }
    }

    var green: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.02
        case .studioWhite: return 0.96
        case .chromaGreen: return 0.78
        case .softSlate: return 0.17
        }
    }

    var blue: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.03
        case .studioWhite: return 0.98
        case .chromaGreen: return 0.14
        case .softSlate: return 0.22
        }
    }
}

/// Focus mode for Depth of Field (Bokeh) camera-target tracking and manual override.
enum DofFocusMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case auto = "AUTO"
    case locked = "LOCKED"
    case manual = "MANUAL"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .locked: return "Locked"
        case .manual: return "Manual"
        }
    }
}

struct CinematicLookState: Equatable {
    var filter: PhotoLookFilter = .neutral
    var toneMapper: ToneMapperCurve = .neutral
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var temperature: Double = 0
    var depthOfFieldEnabled: Bool = false
    var dofFocusMode: DofFocusMode = .auto
    var focusDistanceMeters: Double = 4.0
    var fStop: Double = 2.8
    var isolateSubject: Bool = false
    var backdrop: StudioBackdropMode = .world

    /// Deviation above which a grade term counts as active.
    static let activeThreshold = 0.02

    static let minFocusDistanceMeters: Double = 0.5
    static let maxFocusDistanceMeters: Double = 120.0
    static let defaultFocusDistanceMeters: Double = 4.0
    static let dofFocusUpdateThresholdMeters: Double = 0.01
    static let dofReadoutPublishThresholdMeters: Double = 0.05
    static let dofReadoutPublishMinIntervalNanos: Int64 = 100_000_000

    func resolve() -> ResolvedCinematicLook {
        let exposure = Self.clamp(exposure + filter.exposure,
                                  -2.5, 2.5, fallback: 0)
        let contrast = Self.clamp(contrast * filter.contrast,
                                  0.4, 2, fallback: 1)
        let saturation = Self.clamp(saturation * filter.saturation,
                                    0, 2, fallback: 1)
        let temperature = Self.clamp(temperature + filter.temperature,
                                     -1, 1, fallback: 0)
        let focus = Self.clamp(
            focusDistanceMeters,
            Self.minFocusDistanceMeters,
            Self.maxFocusDistanceMeters,
            fallback: Self.defaultFocusDistanceMeters
        )
        let fStop = Self.clamp(self.fStop, 1.4, 16, fallback: 2.8)
        let coc = Self.clamp(2.8 / fStop, 0.18, 2.2, fallback: 1)
        let backdropActive = isolateSubject && backdrop.isolatesSubject
        let gradeActive = filter != .neutral
            || toneMapper != .neutral
            || abs(exposure) > Self.activeThreshold
            || abs(contrast - 1) > Self.activeThreshold
            || abs(saturation - 1) > Self.activeThreshold
            || abs(temperature) > Self.activeThreshold
        return ResolvedCinematicLook(
            filter: filter, toneMapper: toneMapper,
            exposure: exposure, contrast: contrast,
            saturation: saturation, temperature: temperature,
            depthOfFieldEnabled: depthOfFieldEnabled,
            dofFocusMode: dofFocusMode,
            focusDistanceMeters: focus, fStop: fStop,
            circleOfConfusion: coc,
            isolateSubject: isolateSubject,
            backdrop: backdropActive ? backdrop : .world,
            backdropActive: backdropActive,
            gradeActive: gradeActive,
            isActive: gradeActive || depthOfFieldEnabled || backdropActive
        )
    }

    /// Computes the live camera-to-target focus distance in meters from camera eye
    /// and target center coordinates, clamped to `[0.5, 120.0]`.
    static func computeAutoFocusDistanceMeters(
        eyeX: Double,
        eyeY: Double,
        eyeZ: Double,
        centerX: Double,
        centerY: Double,
        centerZ: Double,
        fallbackMeters: Double = defaultFocusDistanceMeters
    ) -> Double {
        let safeFallback = clamp(
            fallbackMeters,
            minFocusDistanceMeters,
            maxFocusDistanceMeters,
            fallback: defaultFocusDistanceMeters
        )
        let dx = centerX - eyeX
        let dy = centerY - eyeY
        let dz = centerZ - eyeZ
        let rawDist = (dx * dx + dy * dy + dz * dz).squareRoot()
        guard rawDist.isFinite, rawDist >= 1e-4 else {
            return safeFallback
        }
        return clamp(
            rawDist,
            minFocusDistanceMeters,
            maxFocusDistanceMeters,
            fallback: safeFallback
        )
    }

    /// Resolves the active Depth of Field focal plane distance in meters for the
    /// current frame. In `.auto`, tracks `cameraTargetDistanceMeters` when available;
    /// in `.locked` and `.manual`, holds `look.focusDistanceMeters`.
    static func resolveLiveFocusDistanceMeters(
        look: ResolvedCinematicLook,
        cameraTargetDistanceMeters: Double?
    ) -> Double {
        let raw: Double
        if look.dofFocusMode == .auto,
           let target = cameraTargetDistanceMeters,
           target.isFinite {
            raw = target
        } else {
            raw = look.focusDistanceMeters
        }
        return clamp(
            raw,
            minFocusDistanceMeters,
            maxFocusDistanceMeters,
            fallback: defaultFocusDistanceMeters
        )
    }

    /// Returns `true` when the live focus distance should be pushed to the renderer
    /// (first update or change exceeds `thresholdMeters`).
    static func shouldUpdateLiveFocusDistance(
        appliedMeters: Double?,
        targetMeters: Double,
        thresholdMeters: Double = dofFocusUpdateThresholdMeters
    ) -> Bool {
        guard targetMeters.isFinite else { return false }
        guard let appliedMeters, appliedMeters.isFinite else { return true }
        let safeThreshold = thresholdMeters.isFinite && thresholdMeters >= 0
            ? thresholdMeters
            : dofFocusUpdateThresholdMeters
        return abs(targetMeters - appliedMeters) > safeThreshold
    }

    /// Throttles live focus distance readouts published to `CameraDirectorStore` so
    /// SwiftUI views do not re-render at 60 Hz during smooth camera orbits.
    static func shouldPublishLiveFocusReadout(
        publishedMeters: Double?,
        targetMeters: Double,
        lastPublishNanos: Int64,
        nowNanos: Int64,
        minDeltaMeters: Double = dofReadoutPublishThresholdMeters,
        minIntervalNanos: Int64 = dofReadoutPublishMinIntervalNanos
    ) -> Bool {
        guard targetMeters.isFinite else { return false }
        guard let publishedMeters, publishedMeters.isFinite else { return true }
        let delta = abs(targetMeters - publishedMeters)
        let safeMinDelta = minDeltaMeters.isFinite && minDeltaMeters >= 0
            ? minDeltaMeters
            : dofReadoutPublishThresholdMeters
        guard delta >= safeMinDelta else { return false }
        if nowNanos < lastPublishNanos {
            return true
        }
        return (nowNanos - lastPublishNanos) >= max(minIntervalNanos, 0)
    }

    /// Non-finite input resolves to the neutral fallback rather
    /// than poisoning the post chain (iOS hardening; sliders
    /// cannot produce NaN, restored prefs could).
    static func clamp(_ value: Double, _ lower: Double,
                      _ upper: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, lower), upper)
    }
}

struct ResolvedCinematicLook: Equatable {
    let filter: PhotoLookFilter
    let toneMapper: ToneMapperCurve
    let exposure: Double
    let contrast: Double
    let saturation: Double
    let temperature: Double
    let depthOfFieldEnabled: Bool
    let dofFocusMode: DofFocusMode
    let focusDistanceMeters: Double
    let fStop: Double
    let circleOfConfusion: Double
    let isolateSubject: Bool
    /// Effective backdrop: WORLD unless isolation is on and a
    /// studio mode is selected.
    let backdrop: StudioBackdropMode
    let backdropActive: Bool
    let gradeActive: Bool
    let isActive: Bool

    /// Evaluates Depth of Field availability against `ThermalPostFxPlan.depthOfFieldAllowed`
    /// so sustained photography sessions disable DoF cleanly when thermal headroom drops.
    func applyingThermalPolicy(
        tier: ThermalHeadroomTier,
        batterySaverEnabled: Bool = false
    ) -> CinematicLookThermalResolution {
        let plan = ThermalPostFxPlan.resolve(
            glowOn: false,
            depthOfFieldOn: depthOfFieldEnabled,
            refractionOn: false,
            batterySaverEnabled: batterySaverEnabled,
            tier: tier
        )
        let effectiveDof = depthOfFieldEnabled && plan.depthOfFieldAllowed
        let capped = depthOfFieldEnabled && !plan.depthOfFieldAllowed
        return CinematicLookThermalResolution(
            look: self,
            effectiveDepthOfFieldEnabled: effectiveDof,
            depthOfFieldThermalCapped: capped,
            thermalTier: tier
        )
    }
}

/// Thermal-gated resolution of a `ResolvedCinematicLook` for live renderers and UI notices.
struct CinematicLookThermalResolution: Equatable {
    let look: ResolvedCinematicLook
    let effectiveDepthOfFieldEnabled: Bool
    let depthOfFieldThermalCapped: Bool
    let thermalTier: ThermalHeadroomTier
}

// MARK: - Client-Only Studio Light (Phototools & Snapshot Preview)

/// Position preset for the client-only Phototools studio light.
/// Never broadcasts object edits or prim updates to the Second Life region.
enum StudioLightPlacementPreset: String, CaseIterable, Identifiable, Equatable {
    case cameraKey
    case avatarKey
    case avatarRim
    case avatarFill

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cameraKey: return "Camera Key"
        case .avatarKey: return "Avatar Key"
        case .avatarRim: return "Avatar Rim"
        case .avatarFill: return "Avatar Fill"
        }
    }

    var isCameraRelative: Bool {
        self == .cameraKey
    }
}

/// Client-only studio light configuration for Phototools and Snapshot Preview.
struct StudioLightState: Equatable {
    /// Reserved negative sentinel `localId` so client-only studio lights never collide
    /// with positive Second Life region prim IDs.
    static let studioLightLocalId: Int64 = -900_001

    static let minIntensity: Double = 0.1
    static let maxIntensity: Double = 4.0
    static let defaultIntensity: Double = 1.2

    static let minTemperatureKelvin: Double = 2700
    static let maxTemperatureKelvin: Double = 8000
    static let defaultTemperatureKelvin: Double = 5600

    static let defaultRadiusMeters: Double = 12.0

    var enabled: Bool = false
    var intensity: Double = defaultIntensity
    var colorTemperatureKelvin: Double = defaultTemperatureKelvin
    var placement: StudioLightPlacementPreset = .avatarKey

    var clampedIntensity: Double {
        CinematicLookState.clamp(intensity, Self.minIntensity, Self.maxIntensity, fallback: Self.defaultIntensity)
    }

    var clampedTemperatureKelvin: Double {
        CinematicLookState.clamp(
            colorTemperatureKelvin,
            Self.minTemperatureKelvin,
            Self.maxTemperatureKelvin,
            fallback: Self.defaultTemperatureKelvin
        )
    }

    /// Converts correlated color temperature in Kelvin (2700 K–8000 K) to linear RGB in [0, 1].
    static func kelvinToLinearRGB(_ kelvin: Double) -> (r: Double, g: Double, b: Double) {
        let clampedK = CinematicLookState.clamp(
            kelvin,
            minTemperatureKelvin,
            maxTemperatureKelvin,
            fallback: defaultTemperatureKelvin
        )
        let temp = clampedK / 100.0
        let srgbR: Double
        let srgbG: Double
        let srgbB: Double

        if temp <= 66.0 {
            srgbR = 1.0
            let gVal = 99.4708025861 * log(max(temp, 1.0)) - 161.1195681661
            srgbG = CinematicLookState.clamp(gVal / 255.0, 0.0, 1.0, fallback: 0.9)
        } else {
            let rVal = 329.698727446 * pow(temp - 60.0, -0.1332047592)
            srgbR = CinematicLookState.clamp(rVal / 255.0, 0.0, 1.0, fallback: 0.9)
            let gVal = 288.1221695283 * pow(temp - 60.0, -0.0755148492)
            srgbG = CinematicLookState.clamp(gVal / 255.0, 0.0, 1.0, fallback: 0.9)
        }

        if temp >= 66.0 {
            srgbB = 1.0
        } else if temp <= 19.0 {
            srgbB = 0.0
        } else {
            let bVal = 138.5177312231 * log(temp - 10.0) - 305.0447927307
            srgbB = CinematicLookState.clamp(bVal / 255.0, 0.0, 1.0, fallback: 0.85)
        }

        // Convert sRGB approximation to linear RGB (gamma 2.2) for Filament & Metal lighting.
        return (
            r: pow(srgbR, 2.2),
            g: pow(srgbG, 2.2),
            b: pow(srgbB, 2.2)
        )
    }

    /// Computes the world-space position (Z-up SL coordinates) for the active preset.
    func resolveWorldPosition(
        avatarPosition: SIMD3<Float>,
        avatarYaw: Float,
        cameraPose: WorldEngineCameraPose
    ) -> SIMD3<Float> {
        let worldUp = SIMD3<Float>(0, 0, 1)
        let avatarHead = SIMD3<Float>(
            avatarPosition.x,
            avatarPosition.y,
            avatarPosition.z + WorldCameraMath.avatarEyeHeightMeters
        )
        let avatarForward = SIMD3<Float>(cos(avatarYaw), sin(avatarYaw), 0)
        let avatarRight = SIMD3<Float>(sin(avatarYaw), -cos(avatarYaw), 0)

        switch placement {
        case .cameraKey:
            let rawForward = cameraPose.center - cameraPose.eye
            let forwardLen = (rawForward.x * rawForward.x + rawForward.y * rawForward.y + rawForward.z * rawForward.z).squareRoot()
            let camForward = forwardLen > 1e-4 ? (rawForward / forwardLen) : avatarForward
            let rawRight = SIMD3<Float>(
                camForward.y * worldUp.z - camForward.z * worldUp.y,
                camForward.z * worldUp.x - camForward.x * worldUp.z,
                camForward.x * worldUp.y - camForward.y * worldUp.x
            )
            let rightLen = (rawRight.x * rawRight.x + rawRight.y * rawRight.y + rawRight.z * rawRight.z).squareRoot()
            let camRight = rightLen > 1e-4 ? (rawRight / rightLen) : avatarRight
            return cameraPose.eye + camRight * 0.85 + worldUp * 0.65 + camForward * 0.35
        case .avatarKey:
            return avatarHead + avatarForward * 1.9 + avatarRight * 1.35 + worldUp * 0.85
        case .avatarRim:
            return avatarHead - avatarForward * 1.8 - avatarRight * 0.75 + worldUp * 1.05
        case .avatarFill:
            return avatarHead + avatarForward * 1.65 - avatarRight * 1.45 + worldUp * 0.45
        }
    }

    /// Resolves this client-only studio light into a `FilamentLightSpec` when enabled.
    func resolveLightSpec(
        avatarPosition: SIMD3<Float>,
        avatarYaw: Float,
        cameraPose: WorldEngineCameraPose
    ) -> FilamentLightSpec? {
        guard enabled else { return nil }
        let pos = resolveWorldPosition(
            avatarPosition: avatarPosition,
            avatarYaw: avatarYaw,
            cameraPose: cameraPose
        )
        let rgb = Self.kelvinToLinearRGB(clampedTemperatureKelvin)
        let effectiveIntensity = clampedIntensity
        let params = LightParams(
            colorR: rgb.r,
            colorG: rgb.g,
            colorB: rgb.b,
            intensity: min(effectiveIntensity, 1.0),
            radius: Self.defaultRadiusMeters,
            falloff: lightDefaultFalloff,
            cutoff: 0
        )
        let baseCandela = filamentIntensityCandela(params: params)
        let scaledCandela = baseCandela * max(effectiveIntensity, Self.minIntensity)
        return FilamentLightSpec(
            localId: Self.studioLightLocalId,
            isSpot: false,
            position: [Double(pos.x), Double(pos.y), Double(pos.z)],
            direction: nil,
            colorR: rgb.r,
            colorG: rgb.g,
            colorB: rgb.b,
            colorA: min(effectiveIntensity, 1.0),
            intensityCandela: scaledCandela,
            falloff: lightSize(radius: Self.defaultRadiusMeters, deferred: true),
            lightFalloff: lightDefaultFalloff * deferredLightFalloff,
            radius: Self.defaultRadiusMeters,
            spotInner: 0,
            spotOuter: 0,
            projectionTexture: nil
        )
    }

    /// Merges an optional local studio light into `worldLights` while strictly honoring
    /// `maxCount` (default `maxSyncedLights` / `localLightCountDefault` = 256) so nearby
    /// world lights are never starved.
    static func mergePunctualLights(
        worldLights: [FilamentLightSpec],
        studioLight: FilamentLightSpec?,
        maxCount: Int = maxSyncedLights
    ) -> [FilamentLightSpec] {
        guard maxCount > 0 else { return [] }
        let filteredWorld = worldLights.filter { $0.localId != studioLightLocalId }
        guard let studioLight else {
            return Array(filteredWorld.prefix(maxCount))
        }
        let worldCap = max(0, maxCount - 1)
        var merged = Array(filteredWorld.prefix(worldCap))
        merged.append(studioLight)
        return merged
    }

    /// Merges a local studio light override into `FilamentLightSyncAction` updates for
    /// `syncLights(actions:sunShadow:sunShadowsEnabled:)` without sending any region edits.
    static func mergeSyncActions(
        worldActions: [FilamentLightSyncAction],
        studioLight: FilamentLightSpec?,
        previouslyActive: Bool,
        activeWorldLightCount: Int = 0,
        maxCount: Int = maxSyncedLights
    ) -> [FilamentLightSyncAction] {
        var actions = worldActions.filter { action in
            switch action {
            case .create(let spec, _, _), .reissue(let spec, _):
                return spec.localId != studioLightLocalId
            case .intensityOnly(let localId, _), .destroy(let localId):
                return localId != studioLightLocalId
            }
        }

        if let studioLight, maxCount > 0 {
            if previouslyActive {
                actions.append(.reissue(spec: studioLight, visibility: 1.0))
            } else if activeWorldLightCount < maxCount {
                actions.append(.create(spec: studioLight, visibility: 1.0, castsShadow: false))
            }
        } else if previouslyActive {
            actions.append(.destroy(localId: studioLightLocalId))
        }
        return actions
    }
}

// Linkpoint for iOS — color-grading dirty-key policy
// (mirror cycles 716/718).
//
// Translation of Android fba6c521 "Decouple post-process dirty
// keys and defer ULTRA LUT promotion" (PR #1581) into iOS
// parameters: Swift value types, touch single-window shell,
// Filament on Metal. Pure policy — no SwiftUI/UIKit, no
// Filament/Metal calls. The shell feeds the resolved grade
// from its sliders (44pt touch targets, safe-area controls)
// and rebuilds the Metal color-grading LUT only when this
// policy says the exact build key changed; bloom, depth of
// field, and view-level post flags are deliberately excluded
// so non-grading edits never trigger a synchronous LUT
// rebuild on the render thread. Live renderer wiring is
// catch-up (with G-693-1), not claimed here.
//
// toneMapper is carried as the ToneMapperCurve raw value so
// this file never redefines that type; bind it at the host.

enum ColorGradingLutQuality: String, Equatable {
    case medium = "MEDIUM"
    case high = "HIGH"
    case ultra = "ULTRA"
}

/// Exact immutable key of fields consumed by Filament's
/// ColorGrading.Builder, in iOS (Double) parameters.
struct ColorGradingBuildKey: Equatable {
    let toneMapperRawValue: String
    let exposureEv: Double
    let contrast: Double
    let saturation: Double
    let temperature: Double
    let tint: Double
    let shadowsBalance: Double
    let midtonesBalance: Double
    let highlightsBalance: Double
    let lutQuality: ColorGradingLutQuality
    let wideColorGamutEnabled: Bool

    /// True when all grading look parameters match, ignoring
    /// LUT precision and display gamut mapping. A quality-only
    /// or gamut-only change still changes the exact key (so a
    /// rebuild is due) but is not a grading-input change (so
    /// it does not restart the ULTRA settle window).
    func hasSameGradingInputs(as other: ColorGradingBuildKey) -> Bool {
        toneMapperRawValue == other.toneMapperRawValue
            && exposureEv == other.exposureEv
            && contrast == other.contrast
            && saturation == other.saturation
            && temperature == other.temperature
            && tint == other.tint
            && shadowsBalance == other.shadowsBalance
            && midtonesBalance == other.midtonesBalance
            && highlightsBalance == other.highlightsBalance
    }
}

enum ColorGradingDirtyKeyPolicy {
    /// Settle delay before promoting an interactive HIGH
    /// (32^3) LUT edit to ULTRA (64^3): 200 ms, as Android.
    static let ultraSettleWindowNanos: Int64 = 200_000_000

    /// A rebuild is due exactly when the applied key differs
    /// from the next key, quality and gamut included. No
    /// applied key yet (first frame) always builds.
    static func shouldRebuildGrading(
        applied: ColorGradingBuildKey?,
        next: ColorGradingBuildKey
    ) -> Bool {
        applied != next
    }

    /// Whether the settle clock restarts: only a grading-input
    /// change counts, never quality/gamut alone, and never
    /// bloom/DoF/view-flag edits (absent from the key).
    static func gradingInputsChanged(
        applied: ColorGradingBuildKey?,
        next: ColorGradingBuildKey
    ) -> Bool {
        guard let applied else { return true }
        return !applied.hasSameGradingInputs(as: next)
    }

    /// Cap interactive grading drags to HIGH while inputs are
    /// changing frame-to-frame, promoting to ULTRA once inputs
    /// stay stable past the settle window. First-frame
    /// initialization builds immediately at the requested
    /// quality; MEDIUM/HIGH are never promoted; a clock that
    /// moved backwards promotes rather than wedging at HIGH.
    static func resolveInteractiveLutQuality(
        requested: ColorGradingLutQuality,
        hasAppliedColorGrading: Bool,
        nowNanos: Int64,
        lastGradingInputChangeNanos: Int64?,
        settleWindowNanos: Int64 = ultraSettleWindowNanos
    ) -> ColorGradingLutQuality {
        guard requested == .ultra else { return requested }
        guard hasAppliedColorGrading,
              let lastChange = lastGradingInputChangeNanos else {
            return .ultra
        }
        let elapsed = nowNanos - lastChange
        return (elapsed < 0 || elapsed >= settleWindowNanos)
            ? .ultra : .high
    }
}
