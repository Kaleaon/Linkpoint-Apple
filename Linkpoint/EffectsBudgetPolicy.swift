// Linkpoint for iOS — unified light / particle / weather budgets
// (mirror cycle 598).
//
// Android PR #765 (merge de425195) made the ceilings explicit:
// every GraphicsPreset and every DeviceTier now carries
// maxFilamentLocalLights / maxParticles / maxWeatherDrops, the
// AdaptiveFrameGovernor snapshot gained localLightScale /
// weatherDropScale / weatherShelterCheckIntervalScale /
// allowProjectorPrefetch, and one SharedEffectsBudgetResolver
// folds preset + tier + draw distance + governor + Battery
// Saver / thermal throttling into a single per-frame
// ResolvedEffectsBudget that both renderers consume (weather
// geometry is re-ranged to the resolved drop count instead of
// always drawing the full 1024-drop buffer).
//
// iOS had the pieces but no unification: AdaptiveFrameGovernor
// carried only maxParticles / particleStepDivisor, FilamentLights
// capped synced lights at the viewer's 256 default, and weather
// had no drop budget at all. This policy is that resolver,
// translated to iOS parameters — not a copy:
// - Metal only: there is no GLES light ceiling on iOS (no OpenGL
//   ES fallback), so only the Filament/Metal light budget exists.
// - Battery Saver becomes Low Power Mode
//   (ProcessInfo.isLowPowerModeEnabled, injected by wiring) and
//   thermal throttling reuses the credited ThermalHeadroomTier
//   (.throttled = serious/critical ProcessInfo.thermalState).
// - Strict app lifecycle: a backgrounded scene (scenePhase !=
//   .active, injected) suspends weather, particles and projector
//   prefetch outright instead of budgeting them.
// - Device tier reuses PlanetDeviceTier (cycle 597); the preset
//   is an explicit input, never re-inferred per frame.
//
// Defects in the Android resolver deliberately not copied:
// - Tier ceilings applied only to CONSTRAINED, so a high preset
//   on standard hardware silently exceeded the tier ceiling.
//   Here every tier ceiling binds (min of preset and tier).
// - A zero localLightScale still resolved to MIN_LOCAL_LIGHTS=1,
//   resurrecting a light the governor had scaled away. Here a
//   zero (or non-finite) scale resolves to zero lights; the
//   at-least-one floor applies only to a positive scale.
// - Non-finite scales / draw distances flowed through coerceIn
//   unchecked. Here every Float input is sanitised first and
//   fails closed.
// - The shelter interval multiplied an unbounded base by an
//   unbounded scale. Here both are clamped before multiplying.
// - Each renderer re-resolved (and re-inferred the preset) at
//   several call sites per frame, so one frame could observe
//   several budgets. The contract here is: resolve ONCE per
//   frame on the main actor and pass the value down.
//
// Policy only: nothing consumes this yet. Live wiring (governor
// snapshot feed, FilamentLights cap, weather geometry range,
// Low Power / thermal / scenePhase observers) is catch-up
// G-598-1; Xcode/Appetize proof is G-598-2. UNVERIFIED-ON-APPLE.

import Foundation

/// Graphics preset ladder with explicit effects ceilings
/// (Android GraphicsPreset, PR #765). The GLES light column is
/// dropped: iOS renders Filament on Metal only.
enum EffectsGraphicsPreset: Int, Equatable, CaseIterable {
    case low = 0
    case lowMid = 1
    case mid = 2
    case midHigh = 3
    case high = 4
    case highUltra = 5
    case ultra = 6

    var maxLocalLights: Int {
        switch self {
        case .low: return 6
        case .lowMid: return 10
        case .mid: return 16
        case .midHigh: return 20
        case .high, .highUltra, .ultra: return 24
        }
    }

    var maxParticles: Int {
        switch self {
        case .low: return 256
        case .lowMid: return 512
        case .mid: return 1024
        case .midHigh: return 1280
        case .high, .highUltra, .ultra: return 1536
        }
    }

    var maxWeatherDrops: Int {
        switch self {
        case .low: return 256
        case .lowMid: return 384
        case .mid: return 640
        case .midHigh: return 768
        case .high, .highUltra, .ultra: return 1024
        }
    }
}

extension PlanetDeviceTier {
    /// Hardware effects ceilings (Android DeviceTierDefaults,
    /// PR #765). Unlike Android, these bind for every tier.
    var effectsMaxLocalLights: Int {
        switch self {
        case .constrained: return 6
        case .standard: return 16
        case .highEnd: return 24
        }
    }

    var effectsMaxParticles: Int {
        switch self {
        case .constrained: return 256
        case .standard: return 1024
        case .highEnd: return 1536
        }
    }

    var effectsMaxWeatherDrops: Int {
        switch self {
        case .constrained: return 256
        case .standard: return 640
        case .highEnd: return 1024
        }
    }
}

/// The governor's contribution to the effects budget (Android
/// BudgetSnapshot fields added by PR #765). Construct from the
/// existing AdaptiveBudgetSnapshot so particle numbers stay the
/// governor's own; the scale fields follow its tier.
struct EffectsGovernorBudget: Equatable {
    var maxParticles: Int
    var particleStepDivisor: Int
    var localLightScale: Float
    var weatherDropScale: Float
    var weatherShelterCheckIntervalScale: Float
    var allowProjectorPrefetch: Bool
    var drawDistanceScale: Float

    init(
        maxParticles: Int,
        particleStepDivisor: Int,
        localLightScale: Float,
        weatherDropScale: Float,
        weatherShelterCheckIntervalScale: Float,
        allowProjectorPrefetch: Bool,
        drawDistanceScale: Float = 1
    ) {
        self.maxParticles = maxParticles
        self.particleStepDivisor = particleStepDivisor
        self.localLightScale = localLightScale
        self.weatherDropScale = weatherDropScale
        self.weatherShelterCheckIntervalScale =
            weatherShelterCheckIntervalScale
        self.allowProjectorPrefetch = allowProjectorPrefetch
        self.drawDistanceScale = drawDistanceScale
    }

    /// Android governor table: Full 1.0/1.0/1.0, Balanced
    /// 0.5/0.5/2.0, Conserve 0.25/0.0/4.0 with projector
    /// prefetch off. Particle caps come from the snapshot.
    init(snapshot: AdaptiveBudgetSnapshot) {
        let scales: (Float, Float, Float, Bool)
        switch snapshot.tier {
        case .full: scales = (1, 1, 1, true)
        case .balanced: scales = (0.5, 0.5, 2, true)
        case .conserve: scales = (0.25, 0, 4, false)
        }
        self.init(
            maxParticles: snapshot.maxParticles,
            particleStepDivisor: snapshot.particleStepDivisor,
            localLightScale: scales.0,
            weatherDropScale: scales.1,
            weatherShelterCheckIntervalScale: scales.2,
            allowProjectorPrefetch: scales.3
        )
    }
}

/// Why the hard-throttle (conserve) overrides are in force.
/// Explicit so diagnostics / VoiceOver can name the cause
/// instead of showing a bare reduced budget.
struct EffectsThrottleReasons: OptionSet, Equatable {
    let rawValue: Int
    static let lowPowerMode = EffectsThrottleReasons(rawValue: 1 << 0)
    static let thermalThrottling = EffectsThrottleReasons(rawValue: 1 << 1)
    static let backgrounded = EffectsThrottleReasons(rawValue: 1 << 2)
}

/// One frame's resolved light / particle / weather budget.
/// Resolve once per frame; every consumer reads this value.
struct ResolvedEffectsBudget: Equatable {
    var maxLocalLights: Int
    var maxLightRangeMeters: Float
    var allowProjectorPrefetch: Bool
    var maxParticles: Int
    var particleStepDivisor: Int
    var maxWeatherDrops: Int
    var allowWeather: Bool
    var weatherShelterCheckIntervalNs: Int64
    var throttleReasons: EffectsThrottleReasons

    var isHardThrottled: Bool { !throttleReasons.isEmpty }

    /// Shelter (roof) queries only make sense while weather is
    /// actually drawn; kept as a derived gate so the two can
    /// never disagree (Android stored both flags separately).
    var allowWeatherShelterQuery: Bool { allowWeather }

    /// Drops to actually range into the weather geometry,
    /// clamped to the allocated buffer capacity (Android
    /// resolveActiveDropCount). Negative capacity fails closed.
    func activeWeatherDropCount(capacity: Int) -> Int {
        min(max(maxWeatherDrops, 0), max(capacity, 0))
    }

    /// Index count for the ranged weather draw (two triangles
    /// per drop), so wiring never recomputes the stride.
    func weatherIndexCount(capacity: Int) -> Int {
        activeWeatherDropCount(capacity: capacity) * 6
    }

    /// Full weather draw gate: budget, user/filter enable,
    /// precipitation visibility and the Android density floor.
    /// Non-finite density fails closed.
    func shouldDrawWeather(
        capacity: Int,
        enabledByFilter: Bool,
        precipitationVisible: Bool,
        activeDensity: Float
    ) -> Bool {
        enabledByFilter
            && allowWeather
            && activeWeatherDropCount(capacity: capacity) > 0
            && precipitationVisible
            && activeDensity.isFinite
            && activeDensity > 0.01
    }
}

enum EffectsBudgetPolicy {
    static let defaultLightFarClipMeters: Float = 256
    static let defaultWeatherShelterCheckIntervalNs: Int64 = 350_000_000
    static let weatherDropCapacity = 1024
    /// Absolute Filament/Metal local-light ceiling (Android
    /// LocalLightBudgeter.DEFAULT_FILAMENT_MAX_LOCAL_LIGHTS).
    static let absoluteMaxLocalLights = 24

    // Conserve overrides (Android SharedEffectsBudgetResolver).
    static let conserveLocalLightScale: Float = 0.25
    static let conserveMaxParticles = 384
    static let conserveParticleStepDivisor = 3
    static let conserveShelterIntervalScale: Float = 4

    // Sanitisation bounds for untrusted Float / interval inputs.
    static let maxDrawDistanceMeters: Float = 1024
    static let maxShelterIntervalScale: Float = 16
    static let maxShelterCheckIntervalNs: Int64 = 10_000_000_000

    static func resolve(
        preset: EffectsGraphicsPreset,
        deviceTier: PlanetDeviceTier,
        drawDistanceMeters: Float,
        governor: EffectsGovernorBudget,
        lowPowerModeEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal,
        isForeground: Bool = true,
        lightFarClipMeters: Float = defaultLightFarClipMeters,
        baseWeatherShelterCheckIntervalNs: Int64 =
            defaultWeatherShelterCheckIntervalNs
    ) -> ResolvedEffectsBudget {
        var reasons: EffectsThrottleReasons = []
        if lowPowerModeEnabled { reasons.insert(.lowPowerMode) }
        if thermalTier == .throttled { reasons.insert(.thermalThrottling) }
        if !isForeground { reasons.insert(.backgrounded) }
        let hardThrottle = !reasons.isEmpty

        // Preset and tier ceilings both bind, for every tier.
        let baseLights = min(
            preset.maxLocalLights, deviceTier.effectsMaxLocalLights
        )
        let baseParticles = min(
            preset.maxParticles, deviceTier.effectsMaxParticles
        )
        let baseDrops = min(
            preset.maxWeatherDrops, deviceTier.effectsMaxWeatherDrops
        )

        var lightScale = sanitizeScale(governor.localLightScale)
        var dropScale = sanitizeScale(governor.weatherDropScale)
        var governorParticles = max(governor.maxParticles, 0)
        var stepDivisor = max(governor.particleStepDivisor, 1)
        var shelterScale = sanitizeShelterScale(
            governor.weatherShelterCheckIntervalScale
        )
        if hardThrottle {
            lightScale = min(lightScale, conserveLocalLightScale)
            dropScale = 0
            governorParticles = min(governorParticles, conserveMaxParticles)
            stepDivisor = max(stepDivisor, conserveParticleStepDivisor)
            shelterScale = max(shelterScale, conserveShelterIntervalScale)
        }
        if !isForeground {
            // Backgrounded: no simulation budget at all, not
            // merely a reduced one (strict iOS lifecycle).
            governorParticles = 0
        }

        let maxLights = scaledCount(
            base: baseLights, scale: lightScale,
            ceiling: absoluteMaxLocalLights
        )
        let maxDrops = scaledCount(
            base: baseDrops, scale: dropScale,
            ceiling: weatherDropCapacity
        )
        let allowWeather = !hardThrottle && maxDrops > 0

        let clampedDraw = clampDrawDistance(drawDistanceMeters)
        let drawScale = sanitizeScale(governor.drawDistanceScale)
        let farClip = lightFarClipMeters.isFinite
            ? max(lightFarClipMeters, 1) : defaultLightFarClipMeters
        let maxLightRange = min(clampedDraw * drawScale, clampedDraw, farClip)

        let baseInterval = min(
            max(baseWeatherShelterCheckIntervalNs, 1),
            maxShelterCheckIntervalNs
        )
        let interval = min(
            Int64(Float(baseInterval) * shelterScale),
            maxShelterCheckIntervalNs
        )

        return ResolvedEffectsBudget(
            maxLocalLights: maxLights,
            maxLightRangeMeters: maxLightRange,
            allowProjectorPrefetch: !hardThrottle
                && governor.allowProjectorPrefetch,
            maxParticles: min(baseParticles, governorParticles),
            particleStepDivisor: stepDivisor,
            maxWeatherDrops: maxDrops,
            allowWeather: allowWeather,
            weatherShelterCheckIntervalNs: max(interval, 1),
            throttleReasons: reasons
        )
    }

    /// A positive scale keeps at least one unit; a zero or
    /// non-finite scale is a real zero (never resurrected).
    static func scaledCount(base: Int, scale: Float, ceiling: Int) -> Int {
        guard base > 0, ceiling > 0 else { return 0 }
        let s = sanitizeScale(scale)
        guard s > 0 else { return 0 }
        let scaled = Int((Float(base) * s).rounded())
        return min(max(scaled, 1), ceiling)
    }

    /// Scales clamp to 0...1; non-finite fails closed to 0.
    static func sanitizeScale(_ scale: Float) -> Float {
        guard scale.isFinite else { return 0 }
        return min(max(scale, 0), 1)
    }

    static func sanitizeShelterScale(_ scale: Float) -> Float {
        guard scale.isFinite else { return conserveShelterIntervalScale }
        return min(max(scale, 1), maxShelterIntervalScale)
    }

    /// Non-finite or non-positive draw distance falls back to
    /// the standard tier distance instead of propagating.
    static func clampDrawDistance(_ meters: Float) -> Float {
        guard meters.isFinite, meters > 0 else { return 128 }
        return min(meters, maxDrawDistanceMeters)
    }
}
