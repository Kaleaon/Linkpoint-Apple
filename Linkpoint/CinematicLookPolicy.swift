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

struct CinematicLookState: Equatable {
    var filter: PhotoLookFilter = .neutral
    var toneMapper: ToneMapperCurve = .neutral
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var temperature: Double = 0
    var depthOfFieldEnabled: Bool = false
    var focusDistanceMeters: Double = 4.0
    var fStop: Double = 2.8
    var isolateSubject: Bool = false
    var backdrop: StudioBackdropMode = .world

    /// Deviation above which a grade term counts as active.
    static let activeThreshold = 0.02

    func resolve() -> ResolvedCinematicLook {
        let exposure = Self.clamp(exposure + filter.exposure,
                                  -2.5, 2.5, fallback: 0)
        let contrast = Self.clamp(contrast * filter.contrast,
                                  0.4, 2, fallback: 1)
        let saturation = Self.clamp(saturation * filter.saturation,
                                    0, 2, fallback: 1)
        let temperature = Self.clamp(temperature + filter.temperature,
                                     -1, 1, fallback: 0)
        let focus = Self.clamp(focusDistanceMeters, 0.5, 120, fallback: 4.0)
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
            focusDistanceMeters: focus, fStop: fStop,
            circleOfConfusion: coc,
            isolateSubject: isolateSubject,
            backdrop: backdropActive ? backdrop : .world,
            backdropActive: backdropActive,
            gradeActive: gradeActive,
            isActive: gradeActive || depthOfFieldEnabled || backdropActive
        )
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
