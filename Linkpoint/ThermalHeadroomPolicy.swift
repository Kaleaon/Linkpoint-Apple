// Linkpoint for iOS — proactive thermal headroom policy.
//
// Mirror cycle 509: Android PR #316 (merge 16c8d69b) is CI/tooling
// only (workflow cache/Gradle batching, OpenSim trigger, docs, and
// test formatting) with no shell surface, so this leg falls through
// to PR #389 (merge 2fe085ab) proactive thermal headroom forecasting
// and PerformanceHintManager session. This is the exact decision
// layer: headroom tiers at the Android thresholds, the rate-limited
// poller, the resolution/post-FX caps per tier, and the frame
// work-duration hint controller seam.
//
// iOS translation (never a copy of the Android shell): iOS has no
// PowerManager.getThermalHeadroom forecast and no ADPF
// PerformanceHintManager. The forecast therefore arrives through an
// injected provider (nil until a real source exists — nothing is
// invented), and ProcessInfo.thermalState is the native discrete
// signal: nominal -> normal, fair -> pre-throttle (the proactive
// step-down Android gets from the forecast, taken here before
// serious), serious/critical -> throttled. That fair mapping is a
// labelled Linkpoint choice; the pre-existing DevicePowerState
// mapping (serious/critical -> thermalThrottling) is unchanged and
// credited, as are WorldRenderOptimization's resolution scales and
// AdaptiveVSyncController.sanitizeRefreshHz. The hint controller is
// a seam only: `supported` is injected and false on iOS today, so
// it no-ops exactly like Android API 26-30 until a real reporter
// exists. Touch/single-window/safe-area parameters are untouched —
// this layer only decides render scale, post-FX caps, and whether
// the target refresh rate is kept.
// UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.
// Live wiring (renderer applying the profile/plan, a forecast
// source, a frame reporter) is renderer/base-owned, NOT claimed.

import Foundation

/// Continuous thermal headroom tier. Android thresholds are exact:
/// headroom < 0.75 normal, 0.75..<0.90 pre-throttle, >= 0.90 (or
/// OS thermal throttling) throttled.
enum ThermalHeadroomTier: Equatable {
    case normal
    case preThrottle
    case throttled

    /// Severity rank for combining the native thermal-state tier
    /// with a forecast tier: the worse of the two wins.
    var severity: Int {
        switch self {
        case .normal: return 0
        case .preThrottle: return 1
        case .throttled: return 2
        }
    }

    /// Optional post-FX (glow, depth of field, refraction) is
    /// capped from pre-throttle up, before OS throttling triggers.
    var capOptionalPostFx: Bool { self != .normal }

    /// Only full throttling steps the frame rate down; pre-throttle
    /// keeps the target refresh rate (Android PR #389 semantics).
    var keepsTargetRefreshRate: Bool { self != .throttled }

    static func worse(_ lhs: ThermalHeadroomTier, _ rhs: ThermalHeadroomTier) -> ThermalHeadroomTier {
        lhs.severity >= rhs.severity ? lhs : rhs
    }
}

enum ThermalHeadroomPolicy {
    static let warnThreshold: Float = 0.75
    static let criticalThreshold: Float = 0.90
    static let forecastSeconds = 10
    static let pollIntervalMs: Int64 = 10_000
    static let preThrottleMaxResScale: Float = 0.90
    static let protectMinResScale = WorldRenderOptimization.batterySaverMinResScale
    static let protectMaxResScale = WorldRenderOptimization.batterySaverMaxResScale

    /// Validated headroom (`>= 0`, finite) or nil when unavailable
    /// or invalid. Values above 1 are kept (Android accepts 1.15
    /// as throttled); NaN/infinite/negative are discarded.
    static func sanitize(_ raw: Float?) -> Float? {
        guard let raw, raw.isFinite, raw >= 0 else { return nil }
        return raw
    }

    static func tier(headroom: Float?, thermalThrottling: Bool) -> ThermalHeadroomTier {
        if thermalThrottling { return .throttled }
        guard let headroom = sanitize(headroom) else { return .normal }
        if headroom >= criticalThreshold { return .throttled }
        if headroom >= warnThreshold { return .preThrottle }
        return .normal
    }

    /// Native iOS discrete signal as a tier (see header: fair is
    /// the proactive pre-throttle step). Unknown future states map
    /// to normal, matching DevicePowerState.current's fallback.
    static func tier(thermalState: ProcessInfo.ThermalState) -> ThermalHeadroomTier {
        switch thermalState {
        case .nominal: return .normal
        case .fair: return .preThrottle
        case .serious, .critical: return .throttled
        @unknown default: return .normal
        }
    }

    static func tier(
        headroom: Float?,
        thermalThrottling: Bool,
        thermalState: ProcessInfo.ThermalState
    ) -> ThermalHeadroomTier {
        ThermalHeadroomTier.worse(
            tier(headroom: headroom, thermalThrottling: thermalThrottling),
            tier(thermalState: thermalState)
        )
    }
}

/// DevicePowerState plus the PR #389 forecast/tier surface. The
/// stored power state is the pre-existing type, credited untouched;
/// this wrapper adds only what Android added to its DevicePowerState.
struct ThermalPowerSnapshot: Equatable {
    var power: DevicePowerState
    var thermalHeadroom: Float?
    /// Tier floor from ProcessInfo.thermalState at snapshot time.
    var thermalStateTier: ThermalHeadroomTier

    init(
        power: DevicePowerState = DevicePowerState(),
        thermalHeadroom: Float? = nil,
        thermalStateTier: ThermalHeadroomTier = .normal
    ) {
        self.power = power
        self.thermalHeadroom = thermalHeadroom
        self.thermalStateTier = thermalStateTier
    }

    init(
        power: DevicePowerState,
        thermalHeadroom: Float?,
        thermalState: ProcessInfo.ThermalState
    ) {
        self.init(
            power: power,
            thermalHeadroom: thermalHeadroom,
            thermalStateTier: ThermalHeadroomPolicy.tier(thermalState: thermalState)
        )
    }

    var sanitizedThermalHeadroom: Float? {
        ThermalHeadroomPolicy.sanitize(thermalHeadroom)
    }

    var thermalTier: ThermalHeadroomTier {
        ThermalHeadroomTier.worse(
            ThermalHeadroomPolicy.tier(
                headroom: thermalHeadroom,
                thermalThrottling: power.thermalThrottling
            ),
            thermalStateTier
        )
    }

    var isThermalProtectionActive: Bool { thermalTier == .throttled }
    var isThermalPreThrottle: Bool { thermalTier == .preThrottle }

    /// Android isPowerConstrained with thermalThrottling replaced
    /// by full thermal protection (headroom >= 0.90 counts even
    /// before the OS reports throttling; pre-throttle does not).
    var isPowerConstrained: Bool {
        power.appBatterySaver
            || power.osPowerSaveMode
            || isThermalProtectionActive
            || (!power.isCharging
                && (1 ... DevicePowerState.lowBatteryThresholdPercent).contains(power.batteryPercent))
    }
}

/// Render-resolution profile with the PR #389 post-FX cap flag.
/// Distinct from WorldRenderOptimization.RenderResolutionProfile,
/// which predates the flag and is left untouched.
struct ThermalRenderProfile: Equatable {
    var enabled: Bool
    var minScale: Float
    var maxScale: Float
    var highQualityUpscaling: Bool
    var capOptionalPostFx: Bool
    var tier: ThermalHeadroomTier
}

extension ThermalHeadroomPolicy {
    /// Exact Android resolveRenderResolutionProfile tier table:
    /// throttled or battery saver forces 0.50...0.72, lightweight
    /// upscaling, post-FX capped; pre-throttle forces dynamic
    /// resolution with a 0.90 ceiling (min scale clamped to it),
    /// high-quality upscaling, post-FX capped; normal respects the
    /// user's dynamic-resolution toggle at a 1.0 ceiling.
    static func resolveRenderProfile(
        dynamicResolutionEnabled: Bool,
        drawDistanceMeters: Float,
        maxDrawnObjects: Int,
        batterySaverEnabled: Bool,
        tier: ThermalHeadroomTier
    ) -> ThermalRenderProfile {
        if batterySaverEnabled || tier == .throttled {
            return ThermalRenderProfile(
                enabled: true,
                minScale: protectMinResScale,
                maxScale: protectMaxResScale,
                highQualityUpscaling: false,
                capOptionalPostFx: true,
                tier: tier
            )
        }
        if tier == .preThrottle {
            let baseMin = WorldRenderOptimization.dynamicResolutionMinScale(
                drawDistanceMeters: drawDistanceMeters,
                maxDrawnObjects: maxDrawnObjects
            )
            return ThermalRenderProfile(
                enabled: true,
                minScale: min(baseMin, preThrottleMaxResScale),
                maxScale: preThrottleMaxResScale,
                highQualityUpscaling: true,
                capOptionalPostFx: true,
                tier: tier
            )
        }
        return ThermalRenderProfile(
            enabled: dynamicResolutionEnabled,
            minScale: WorldRenderOptimization.dynamicResolutionMinScale(
                drawDistanceMeters: drawDistanceMeters,
                maxDrawnObjects: maxDrawnObjects
            ),
            maxScale: 1.0,
            highQualityUpscaling: true,
            capOptionalPostFx: false,
            tier: tier
        )
    }
}

/// Single source for the optional post-FX caps. Android recomputes
/// `tier != NORMAL` separately in syncGlow and both refraction
/// sites, and its battery-saver profile caps post-FX while syncGlow
/// does not; here one plan decides glow/DOF/refraction together,
/// and battery saver caps consistently with the profile.
struct ThermalPostFxPlan: Equatable {
    var capOptionalPostFx: Bool
    var glowAllowed: Bool
    var depthOfFieldAllowed: Bool
    var refractionAllowed: Bool

    static func resolve(
        glowOn: Bool,
        depthOfFieldOn: Bool,
        refractionOn: Bool,
        batterySaverEnabled: Bool,
        tier: ThermalHeadroomTier
    ) -> ThermalPostFxPlan {
        let cap = batterySaverEnabled || tier.capOptionalPostFx
        return ThermalPostFxPlan(
            capOptionalPostFx: cap,
            glowAllowed: glowOn && !cap,
            depthOfFieldAllowed: depthOfFieldOn && !cap,
            refractionAllowed: refractionOn && !cap
        )
    }
}

/// Rate-limited forecast poller: at most one provider call per
/// 10 s, forecast horizon 10 s, invalid readings discarded.
/// Defects in the Android poller not copied: a stale cached value
/// was returned forever once the provider turned invalid/throwing
/// (here the second consecutive invalid poll expires the cache),
/// a backwards clock pinned the cache (here it re-polls), and a
/// caller-supplied sub-10 s interval defeated the rate limit
/// (here the interval is clamped up to the 10 s floor).
final class ThermalHeadroomPoller {
    let minIntervalMs: Int64
    let forecastSeconds: Int
    private let clockMs: () -> Int64
    private let provider: (Int) throws -> Float?
    private let lock = NSLock()
    private var lastPollMs: Int64?
    private var cachedHeadroom: Float?
    private var consecutiveInvalidPolls = 0

    init(
        minIntervalMs: Int64 = ThermalHeadroomPolicy.pollIntervalMs,
        forecastSeconds: Int = ThermalHeadroomPolicy.forecastSeconds,
        clockMs: @escaping () -> Int64,
        provider: @escaping (Int) throws -> Float?
    ) {
        self.minIntervalMs = max(minIntervalMs, ThermalHeadroomPolicy.pollIntervalMs)
        self.forecastSeconds = max(forecastSeconds, 1)
        self.clockMs = clockMs
        self.provider = provider
    }

    func poll() -> Float? {
        lock.lock()
        defer { lock.unlock() }
        let nowMs = clockMs()
        if let lastPollMs, nowMs >= lastPollMs, nowMs - lastPollMs < minIntervalMs {
            return cachedHeadroom
        }
        lastPollMs = nowMs
        let raw = try? provider(forecastSeconds)
        if let sanitized = ThermalHeadroomPolicy.sanitize(raw ?? nil) {
            cachedHeadroom = sanitized
            consecutiveInvalidPolls = 0
            return cachedHeadroom
        }
        consecutiveInvalidPolls += 1
        if consecutiveInvalidPolls >= 2 {
            cachedHeadroom = nil
        }
        return cachedHeadroom
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        lastPollMs = nil
        cachedHeadroom = nil
        consecutiveInvalidPolls = 0
    }
}

/// Frame work-duration reporter seam (Android ADPF session twin).
/// Bool results model platform failure without throwing across the
/// seam; false means the call did not take effect.
protocol FrameWorkDurationReporting: AnyObject {
    func reportActualWorkDuration(nanos: Int64) -> Bool
    func updateTargetWorkDuration(nanos: Int64) -> Bool
    func close()
}

/// Hint-session lifecycle: create on first target, dedupe target
/// updates, report per-frame work, close idempotently. No-ops when
/// unsupported (iOS today; Android API 26-30 twin). Defect not
/// copied: Android latches creationAttempted forever, so one
/// transient factory failure (or a non-positive first TID) disables
/// hints for the process; here a failed creation is retried on the
/// next call, and a failed target update is not deduped away.
final class RenderFrameHintController {
    private let supported: Bool
    private let sessionFactory: (Int64, Int64) -> FrameWorkDurationReporting?
    private let threadTokenProvider: () -> Int64
    private let lock = NSLock()
    private var session: FrameWorkDurationReporting?
    private var lastTargetDurationNanos: Int64 = 0
    private var closed = false

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !closed && session != nil
    }

    init(
        supported: Bool,
        sessionFactory: @escaping (Int64, Int64) -> FrameWorkDurationReporting?,
        threadTokenProvider: @escaping () -> Int64
    ) {
        self.supported = supported
        self.sessionFactory = sessionFactory
        self.threadTokenProvider = threadTokenProvider
    }

    static func targetWorkDurationNanos(forFps targetFps: Float) -> Int64 {
        let fps = AdaptiveVSyncController.sanitizeRefreshHz(targetFps)
        return max(Int64(1_000_000_000.0 / Double(fps)), 1)
    }

    func updateTargetFps(_ targetFps: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, supported else { return }
        let targetNanos = Self.targetWorkDurationNanos(forFps: targetFps)
        guard let existing = session else {
            createSessionLocked(targetNanos: targetNanos)
            return
        }
        if targetNanos != lastTargetDurationNanos,
           existing.updateTargetWorkDuration(nanos: targetNanos) {
            lastTargetDurationNanos = targetNanos
        }
    }

    func reportActualWorkDuration(nanos: Int64, targetFps: Float? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, supported, nanos > 0 else { return }
        if session == nil, let targetFps {
            createSessionLocked(
                targetNanos: Self.targetWorkDurationNanos(forFps: targetFps)
            )
        }
        _ = session?.reportActualWorkDuration(nanos: nanos)
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        let active = session
        session = nil
        lastTargetDurationNanos = 0
        active?.close()
    }

    private func createSessionLocked(targetNanos: Int64) {
        let token = threadTokenProvider()
        guard token > 0, targetNanos > 0,
              let created = sessionFactory(token, targetNanos) else { return }
        session = created
        lastTargetDurationNanos = targetNanos
    }
}

// MARK: - ThermalProtectionLabels (mirror cycle 889)

/// Android 6566fcfa translated 42 missing keys across
/// 10 Tier-1 locales; the iOS catalog had none of them
/// (audit: 41 absent, Cancel already generic). This
/// slice lands the 15 thermal-protection summaries
/// (x11) verbatim, except the Sun/Moon shadow summary:
/// Android names OpenGL ES, iOS renders Filament on
/// Metal, so that key stays queued for Metal wording
/// rather than copying a wrong backend name. The
/// backend badge template converts %1$s to {backend}.
/// iOS already decides thermal tiers in
/// ThermalHeadroomPolicy; these labels are the
/// localized paused-state summaries for the graphics
/// settings rows / photo-tools notice in the in-app
/// locale (touch, single window; no caller claimed
/// until a row renders a paused summary). Blank,
/// raw-key, placeholder, or control-character catalog
/// values degrade per-field to English.
struct ThermalProtectionLabels: Equatable {
    var backendLimit = "{backend} · Thermal Limit"
    var offscreenDisabled = "Color grading and bokeh are paused while thermal protection is active. Studio backdrops, avatar isolation, and dynamic weather remain active."
    var aaSummary = "TAA and MSAA paused while thermal protection is active"
    var badgeLimit = "Thermal limit"
    var bloomStrengthSummary = "Paused while thermal protection is active"
    var dynamicResSummary = "Managed by thermal protection — 3D render scale reduced to keep device temperatures safe"
    var glowSummary = "Paused while thermal protection is active to reduce GPU heat"
    var godRaysSummary = "Paused while thermal protection is active to reduce GPU heat"
    var phototoolsPostfxNotice = "Thermal protection active — God Rays, Sky Aurora, and Bloom controls are paused until the device cools down."
    var predictivePreloadSummary = "Paused while thermal protection is active to reduce background texture uploads"
    var shadowProjectorsSummary = "Spot projector shadows are paused while thermal protection is active"
    var skyAuroraSummary = "Paused while thermal protection is active to reduce GPU heat"
    var ssaoSummary = "Paused while thermal protection is active to keep device temperatures safe"
    var ssrSummary = "Paused while thermal protection is active to keep device temperatures safe"
    var phototoolsQualityNote = "SSAO, TAA, and SSR are paused while thermal protection is active."

    static let english = ThermalProtectionLabels()

    static func localized(
        in locale: Locale
    ) -> ThermalProtectionLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ThermalProtectionLabels {
        return ThermalProtectionLabels(
            backendLimit: template(
                localized(L10n.Shell.Graphics.thermalBackendLimit),
                rawKey: L10n.Shell.Graphics.thermalBackendLimit.rawValue,
                androidKey: "phototools_backend_thermal_limit"
            ) ?? english.backendLimit,
            offscreenDisabled: plain(
                localized(L10n.Shell.Graphics.thermalOffscreenDisabled),
                rawKey: L10n.Shell.Graphics.thermalOffscreenDisabled.rawValue,
                androidKey: "phototools_offscreen_disabled_thermal"
            ) ?? english.offscreenDisabled,
            aaSummary: plain(
                localized(L10n.Shell.Graphics.thermalAaSummary),
                rawKey: L10n.Shell.Graphics.thermalAaSummary.rawValue,
                androidKey: "settings_graphics_aa_summary_thermal"
            ) ?? english.aaSummary,
            badgeLimit: plain(
                localized(L10n.Shell.Graphics.thermalBadgeLimit),
                rawKey: L10n.Shell.Graphics.thermalBadgeLimit.rawValue,
                androidKey: "settings_graphics_badge_thermal_limit"
            ) ?? english.badgeLimit,
            bloomStrengthSummary: plain(
                localized(L10n.Shell.Graphics.thermalBloomStrengthSummary),
                rawKey: L10n.Shell.Graphics.thermalBloomStrengthSummary.rawValue,
                androidKey: "settings_graphics_bloom_strength_summary_thermal"
            ) ?? english.bloomStrengthSummary,
            dynamicResSummary: plain(
                localized(L10n.Shell.Graphics.thermalDynamicResSummary),
                rawKey: L10n.Shell.Graphics.thermalDynamicResSummary.rawValue,
                androidKey: "settings_graphics_dynamic_res_summary_thermal"
            ) ?? english.dynamicResSummary,
            glowSummary: plain(
                localized(L10n.Shell.Graphics.thermalGlowSummary),
                rawKey: L10n.Shell.Graphics.thermalGlowSummary.rawValue,
                androidKey: "settings_graphics_glow_summary_thermal"
            ) ?? english.glowSummary,
            godRaysSummary: plain(
                localized(L10n.Shell.Graphics.thermalGodRaysSummary),
                rawKey: L10n.Shell.Graphics.thermalGodRaysSummary.rawValue,
                androidKey: "settings_graphics_god_rays_summary_thermal"
            ) ?? english.godRaysSummary,
            phototoolsPostfxNotice: plain(
                localized(L10n.Shell.Graphics.thermalPhototoolsPostfxNotice),
                rawKey: L10n.Shell.Graphics.thermalPhototoolsPostfxNotice.rawValue,
                androidKey: "settings_graphics_phototools_postfx_thermal_notice"
            ) ?? english.phototoolsPostfxNotice,
            predictivePreloadSummary: plain(
                localized(L10n.Shell.Graphics.thermalPredictivePreloadSummary),
                rawKey: L10n.Shell.Graphics.thermalPredictivePreloadSummary.rawValue,
                androidKey: "settings_graphics_predictive_preload_summary_thermal"
            ) ?? english.predictivePreloadSummary,
            shadowProjectorsSummary: plain(
                localized(L10n.Shell.Graphics.thermalShadowProjectorsSummary),
                rawKey: L10n.Shell.Graphics.thermalShadowProjectorsSummary.rawValue,
                androidKey: "settings_graphics_shadow_projectors_summary_thermal"
            ) ?? english.shadowProjectorsSummary,
            skyAuroraSummary: plain(
                localized(L10n.Shell.Graphics.thermalSkyAuroraSummary),
                rawKey: L10n.Shell.Graphics.thermalSkyAuroraSummary.rawValue,
                androidKey: "settings_graphics_sky_aurora_summary_thermal"
            ) ?? english.skyAuroraSummary,
            ssaoSummary: plain(
                localized(L10n.Shell.Graphics.thermalSsaoSummary),
                rawKey: L10n.Shell.Graphics.thermalSsaoSummary.rawValue,
                androidKey: "settings_graphics_ssao_summary_thermal"
            ) ?? english.ssaoSummary,
            ssrSummary: plain(
                localized(L10n.Shell.Graphics.thermalSsrSummary),
                rawKey: L10n.Shell.Graphics.thermalSsrSummary.rawValue,
                androidKey: "settings_graphics_ssr_summary_thermal"
            ) ?? english.ssrSummary,
            phototoolsQualityNote: plain(
                localized(L10n.Shell.Graphics.thermalPhototoolsQualityNote),
                rawKey: L10n.Shell.Graphics.thermalPhototoolsQualityNote.rawValue,
                androidKey: "world_phototools_quality_thermal_note"
            ) ?? english.phototoolsQualityNote
        )
    }

    /// Backend badge with the renderer name substituted
    /// once by range, so a %-bearing name stays verbatim.
    /// Blank/control/overlong names are refused (nil),
    /// never rendered as a dangling separator.
    func backendBadge(backend: String) -> String? {
        let name = backend.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !name.isEmpty, name.count <= 64,
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              }),
              let range = backendLimit.range(
                  of: "{backend}"
              )
        else { return nil }
        return backendLimit.replacingCharacters(
            in: range, with: name
        )
    }

    private static func template(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        guard let plain = plain(
            value, rawKey: rawKey,
            androidKey: androidKey, allowBraces: true
        )
        else { return nil }
        let parts = plain.components(
            separatedBy: "{backend}"
        )
        guard parts.count == 2,
              !plain.contains("%"),
              !parts[0].contains("{"),
              !parts[1].contains("{")
        else { return nil }
        return plain
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String,
        allowBraces: Bool = false
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              allowBraces || !trimmed.contains("{"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}
