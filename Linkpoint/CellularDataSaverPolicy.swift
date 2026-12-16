// Linkpoint for Apple — Adaptive Cellular & iOS Low Data Mode Saver policy,
// per-session metered traffic budget tracker, and Apple Low Power / Thermal
// frame-pacing governor.
//
// Pure Swift (`Foundation` only) so `LinkpointCore` compiles and tests cleanly
// via `swift test` on macOS, iOS, visionOS, and Linux without UIKit/Network.
//
// Exceeds Android PR #1097 ("Implement adaptive cellular data saver and
// Android Game Mode integration") by responding to BOTH `NWPath.isExpensive`
// (cellular / personal hotspot) AND `NWPath.isConstrained` (iOS Low Data Mode),
// enforcing non-destructive runtime caps that restore saved Wi-Fi preferences
// immediately on unmetered networks, supporting a session-scoped "Play anyway"
// override for metered parcel audio, and surfacing Apple `ProcessInfo.ThermalState`
// + `isLowPowerModeEnabled` eco/ProMotion frame-pacing guidance.

import Foundation

// MARK: - Data Saver Mode & Presets

/// User-selectable operating mode for Adaptive Cellular & Low Data Mode Saver.
enum CellularDataSaverMode: String, CaseIterable, Equatable, Sendable {
    case off
    case autoOnMeteredOrLowData = "auto_on_metered_or_low_data"
    case alwaysOn = "always_on"

    var label: String {
        switch self {
        case .off:
            return "Off"
        case .autoOnMeteredOrLowData:
            return "Auto (Cellular / Low Data Mode)"
        case .alwaysOn:
            return "Always On"
        }
    }

    var shortLabel: String {
        switch self {
        case .off:
            return "Off"
        case .autoOnMeteredOrLowData:
            return "Auto"
        case .alwaysOn:
            return "Always On"
        }
    }

    var summary: String {
        switch self {
        case .off:
            return "No automatic data caps on cellular or Low Data Mode networks."
        case .autoOnMeteredOrLowData:
            return "Applies non-destructive caps automatically on cellular, hotspot, or iOS Low Data Mode and restores Wi-Fi settings immediately."
        case .alwaysOn:
            return "Keeps data-saving caps active on all networks, including Wi-Fi."
        }
    }
}

/// Texture dimension cap preset enforced while Data Saver is active.
enum CellularDataSaverPreset: String, CaseIterable, Equatable, Sendable {
    case balanced
    case strict

    /// Maximum decoded texture dimension (pixels) allowed while Data Saver is active.
    var maxTextureDimension: Int {
        switch self {
        case .balanced:
            return 512
        case .strict:
            return 256
        }
    }

    var label: String {
        switch self {
        case .balanced:
            return "Balanced (512 px)"
        case .strict:
            return "Strict (256 px)"
        }
    }

    var shortLabel: String {
        switch self {
        case .balanced:
            return "Balanced"
        case .strict:
            return "Strict"
        }
    }

    var summary: String {
        switch self {
        case .balanced:
            return "Caps textures at 512 px, pauses predictive preloading, and pauses metered parcel audio."
        case .strict:
            return "Caps textures at 256 px for maximum savings, pauses predictive preloading, and pauses metered parcel audio."
        }
    }
}

/// Optional per-session metered MB warning thresholds.
enum CellularDataBudgetThreshold {
    static let presetOptionsMb: [Int?] = [nil, 100, 250, 500, 1000]

    static func sanitize(_ rawMb: Int?) -> Int? {
        guard let rawMb, rawMb > 0 else { return nil }
        return rawMb
    }

    static func label(for thresholdMb: Int?) -> String {
        guard let thresholdMb = sanitize(thresholdMb) else {
            return "Off"
        }
        return "\(thresholdMb) MB"
    }
}

// MARK: - Persisted Preferences

/// Saved Data Saver preferences. Modifying these never mutates the user's
/// saved Wi-Fi graphics, preloading, or parcel audio preferences.
struct CellularDataSaverPreferences: Equatable, Sendable {
    static let modeDefaultsKey = "linkpoint.data_saver.mode"
    static let presetDefaultsKey = "linkpoint.data_saver.preset"
    static let budgetWarningMbDefaultsKey = "linkpoint.data_saver.budget_warning_mb"

    var mode: CellularDataSaverMode = .autoOnMeteredOrLowData
    var preset: CellularDataSaverPreset = .balanced
    var budgetWarningMb: Int?

    static let `default` = CellularDataSaverPreferences()

    static func load(defaults: UserDefaults = .standard) -> CellularDataSaverPreferences {
        let modeRaw = defaults.string(forKey: modeDefaultsKey)
        let mode = modeRaw.flatMap(CellularDataSaverMode.init(rawValue:)) ?? .autoOnMeteredOrLowData

        let presetRaw = defaults.string(forKey: presetDefaultsKey)
        let preset = presetRaw.flatMap(CellularDataSaverPreset.init(rawValue:)) ?? .balanced

        let budgetValue: Int?
        if defaults.object(forKey: budgetWarningMbDefaultsKey) != nil {
            budgetValue = CellularDataBudgetThreshold.sanitize(
                defaults.integer(forKey: budgetWarningMbDefaultsKey)
            )
        } else {
            budgetValue = nil
        }

        return CellularDataSaverPreferences(
            mode: mode,
            preset: preset,
            budgetWarningMb: budgetValue
        )
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: Self.modeDefaultsKey)
        defaults.set(preset.rawValue, forKey: Self.presetDefaultsKey)
        if let sanitizedBudget = CellularDataBudgetThreshold.sanitize(budgetWarningMb) {
            defaults.set(sanitizedBudget, forKey: Self.budgetWarningMbDefaultsKey)
        } else {
            defaults.removeObject(forKey: Self.budgetWarningMbDefaultsKey)
        }
    }
}

// MARK: - Network Path Snapshot & Trigger Reason

/// Pure value snapshot of Apple `NWPath` cost/constraint flags.
struct NetworkDataPathState: Equatable, Sendable {
    var isExpensive: Bool = false
    var isConstrained: Bool = false
    var isSatisfied: Bool = true

    /// True when the active path is cellular/hotspot (`isExpensive`) OR
    /// iOS Low Data Mode (`isConstrained`).
    var isMeteredOrLowData: Bool {
        isExpensive || isConstrained
    }

    static let unmeteredWiFi = NetworkDataPathState(
        isExpensive: false,
        isConstrained: false,
        isSatisfied: true
    )

    static let cellular = NetworkDataPathState(
        isExpensive: true,
        isConstrained: false,
        isSatisfied: true
    )

    static let lowDataMode = NetworkDataPathState(
        isExpensive: false,
        isConstrained: true,
        isSatisfied: true
    )

    static let cellularAndLowDataMode = NetworkDataPathState(
        isExpensive: true,
        isConstrained: true,
        isSatisfied: true
    )
}

/// Explains why Data Saver is currently active or on standby.
enum CellularDataSaverTriggerReason: Equatable, Sendable {
    case inactive
    case cellular
    case lowDataMode
    case cellularAndLowDataMode
    case alwaysOn

    var isActive: Bool {
        self != .inactive
    }

    var badgeLabel: String {
        switch self {
        case .inactive:
            return "Standby"
        case .cellular:
            return "Active · Cellular"
        case .lowDataMode:
            return "Active · Low Data Mode"
        case .cellularAndLowDataMode:
            return "Active · Cellular & Low Data Mode"
        case .alwaysOn:
            return "Active · Always On"
        }
    }

    var shortTriggerLabel: String {
        switch self {
        case .inactive:
            return "Unmetered Wi-Fi"
        case .cellular:
            return "Cellular / Hotspot"
        case .lowDataMode:
            return "Low Data Mode"
        case .cellularAndLowDataMode:
            return "Cellular & Low Data Mode"
        case .alwaysOn:
            return "Always On"
        }
    }
}

// MARK: - Non-Destructive Runtime Caps

/// Non-destructive runtime overrides computed from saved Wi-Fi preferences,
/// Data Saver policy, live network path flags, and session-scoped overrides.
struct CellularDataSaverRuntimeCaps: Equatable, Sendable {
    var isActive: Bool
    var triggerReason: CellularDataSaverTriggerReason
    var effectiveMaxTextureDimension: Int
    var suspendPredictivePreloading: Bool
    var effectivePredictivePreloadingEnabled: Bool
    var pauseMeteredParcelAudio: Bool
    var effectiveParcelAudioAllowed: Bool
    var parcelAudioPlayAnywayActive: Bool

    static func inactive(
        savedMaxTextureDimension: Int = CellularDataSaverPolicy.defaultSavedMaxTextureDimension,
        savedPredictivePreloadingEnabled: Bool = true,
        savedParcelAudioEnabled: Bool = true
    ) -> CellularDataSaverRuntimeCaps {
        let clampedDim = max(64, savedMaxTextureDimension)
        return CellularDataSaverRuntimeCaps(
            isActive: false,
            triggerReason: .inactive,
            effectiveMaxTextureDimension: clampedDim,
            suspendPredictivePreloading: false,
            effectivePredictivePreloadingEnabled: savedPredictivePreloadingEnabled,
            pauseMeteredParcelAudio: false,
            effectiveParcelAudioAllowed: savedParcelAudioEnabled,
            parcelAudioPlayAnywayActive: false
        )
    }
}

/// Pure policy resolver computing non-destructive runtime caps.
enum CellularDataSaverPolicy {
    /// Minimum touch target height (48 pt) for Data Saver and Thermal controls.
    static let minTouchTargetPt: Double = 48
    /// Default saved Wi-Fi maximum texture dimension when unconstrained.
    static let defaultSavedMaxTextureDimension: Int = 1024

    static func resolveTriggerReason(
        mode: CellularDataSaverMode,
        pathState: NetworkDataPathState
    ) -> CellularDataSaverTriggerReason {
        switch mode {
        case .off:
            return .inactive
        case .alwaysOn:
            if pathState.isExpensive && pathState.isConstrained {
                return .cellularAndLowDataMode
            }
            if pathState.isExpensive {
                return .cellular
            }
            if pathState.isConstrained {
                return .lowDataMode
            }
            return .alwaysOn
        case .autoOnMeteredOrLowData:
            if pathState.isExpensive && pathState.isConstrained {
                return .cellularAndLowDataMode
            }
            if pathState.isExpensive {
                return .cellular
            }
            if pathState.isConstrained {
                return .lowDataMode
            }
            return .inactive
        }
    }

    /// Computes non-destructive runtime caps without mutating any saved Wi-Fi
    /// preferences. Returning to unmetered Wi-Fi restores all saved values.
    static func resolve(
        preferences: CellularDataSaverPreferences,
        pathState: NetworkDataPathState,
        savedMaxTextureDimension: Int = defaultSavedMaxTextureDimension,
        savedPredictivePreloadingEnabled: Bool,
        savedParcelAudioEnabled: Bool,
        parcelAudioPlayAnywayOverride: Bool = false
    ) -> CellularDataSaverRuntimeCaps {
        let clampedSavedDim = max(64, savedMaxTextureDimension)
        let trigger = resolveTriggerReason(mode: preferences.mode, pathState: pathState)
        guard trigger.isActive else {
            return CellularDataSaverRuntimeCaps(
                isActive: false,
                triggerReason: .inactive,
                effectiveMaxTextureDimension: clampedSavedDim,
                suspendPredictivePreloading: false,
                effectivePredictivePreloadingEnabled: savedPredictivePreloadingEnabled,
                pauseMeteredParcelAudio: false,
                effectiveParcelAudioAllowed: savedParcelAudioEnabled,
                parcelAudioPlayAnywayActive: false
            )
        }

        let cappedTextureDim = min(clampedSavedDim, preferences.preset.maxTextureDimension)
        let pauseAudio = !parcelAudioPlayAnywayOverride
        return CellularDataSaverRuntimeCaps(
            isActive: true,
            triggerReason: trigger,
            effectiveMaxTextureDimension: cappedTextureDim,
            suspendPredictivePreloading: true,
            effectivePredictivePreloadingEnabled: false,
            pauseMeteredParcelAudio: pauseAudio,
            effectiveParcelAudioAllowed: savedParcelAudioEnabled && !pauseAudio,
            parcelAudioPlayAnywayActive: parcelAudioPlayAnywayOverride
        )
    }
}

// MARK: - Per-Session Metered Traffic Budget Tracker

/// Tracks metered session bytes and evaluates optional non-blocking MB budget
/// warnings. Never disconnects or blocks traffic when a threshold is reached.
struct CellularTrafficBudgetTracker: Equatable, Sendable {
    static let bytesPerMegabyte: Double = 1_048_576.0

    private(set) var sessionMeteredBytes: Int64 = 0
    var budgetThresholdMb: Int?

    init(sessionMeteredBytes: Int64 = 0, budgetThresholdMb: Int? = nil) {
        self.sessionMeteredBytes = max(0, sessionMeteredBytes)
        self.budgetThresholdMb = CellularDataBudgetThreshold.sanitize(budgetThresholdMb)
    }

    /// Session metered transfer total in MiB (`bytes / 1_048_576`).
    var sessionMegabytes: Double {
        Double(sessionMeteredBytes) / Self.bytesPerMegabyte
    }

    var formattedSessionMegabytes: String {
        String(format: "%.1f MB", sessionMegabytes)
    }

    /// True when a budget threshold is configured and session metered usage has
    /// reached or exceeded it. Strictly non-blocking.
    var isBudgetWarningActive: Bool {
        guard let threshold = CellularDataBudgetThreshold.sanitize(budgetThresholdMb) else {
            return false
        }
        return sessionMegabytes >= Double(threshold)
    }

    /// Normalized `[0.0, 1.0]` progress toward the configured warning threshold,
    /// or `nil` when budget warnings are disabled.
    var budgetProgress: Double? {
        guard let threshold = CellularDataBudgetThreshold.sanitize(budgetThresholdMb) else {
            return nil
        }
        let ratio = sessionMegabytes / Double(threshold)
        guard ratio.isFinite else { return nil }
        return min(max(ratio, 0.0), 1.0)
    }

    var warningMessage: String? {
        guard isBudgetWarningActive,
              let threshold = CellularDataBudgetThreshold.sanitize(budgetThresholdMb) else {
            return nil
        }
        return "Metered session usage (\(formattedSessionMegabytes)) reached your \(threshold) MB warning threshold. Traffic continues uninterrupted."
    }

    /// Records transferred bytes when the path is metered/constrained (or Data
    /// Saver is active). Ignores non-positive counts and unmetered traffic.
    mutating func recordBytes(_ bytes: Int64, isMeteredOrConstrained: Bool) {
        guard isMeteredOrConstrained, bytes > 0 else { return }
        let (sum, overflow) = sessionMeteredBytes.addingReportingOverflow(bytes)
        sessionMeteredBytes = overflow ? Int64.max : sum
    }

    mutating func reset() {
        sessionMeteredBytes = 0
    }
}

// MARK: - Apple Low Power / Thermal Frame-Pacing Governor

/// Operating state of the Apple Low Power / Thermal performance governor.
enum ThermalPowerPacingMode: Equatable, Sendable {
    case nativeUnconstrained
    case thermalFairBalanced
    case ecoCap30Fps
}

/// Live frame-pacing guidance derived from `ProcessInfo.ThermalState`,
/// `ProcessInfo.isLowPowerModeEnabled`, and the active display's refresh rate.
struct ThermalPowerPacingGuidance: Equatable, Sendable {
    let mode: ThermalPowerPacingMode
    let thermalState: ProcessInfo.ThermalState
    let isLowPowerModeEnabled: Bool
    let nativeRefreshHz: Float
    let targetFps: Int
    let isEcoCapActive: Bool
    let badgeText: String
    let detailText: String
    let voiceOverLabel: String
}

/// Apple-native equivalent of Android Game Mode performance/battery guidance:
/// combines `ProcessInfo.ThermalState` + `isLowPowerModeEnabled` with native
/// ProMotion display refresh rates.
enum AppleThermalPowerGovernor {
    static let ecoTargetFps: Int = 30

    static func thermalStateLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal:
            return "Nominal"
        case .fair:
            return "Fair"
        case .serious:
            return "Serious"
        case .critical:
            return "Critical"
        @unknown default:
            return "Nominal"
        }
    }

    static func resolve(
        thermalState: ProcessInfo.ThermalState,
        isLowPowerModeEnabled: Bool,
        nativeRefreshHz: Float
    ) -> ThermalPowerPacingGuidance {
        let sanitizedHz = AdaptiveVSyncController.sanitizeRefreshHz(nativeRefreshHz)
        let nativeFps = max(1, Int(sanitizedHz.rounded()))
        let thermalLabel = thermalStateLabel(thermalState)

        let isSeriousOrCritical: Bool
        switch thermalState {
        case .serious, .critical:
            isSeriousOrCritical = true
        case .nominal, .fair:
            isSeriousOrCritical = false
        @unknown default:
            isSeriousOrCritical = false
        }

        if isLowPowerModeEnabled || isSeriousOrCritical {
            var triggers: [String] = []
            if isLowPowerModeEnabled {
                triggers.append("Low Power Mode")
            }
            if isSeriousOrCritical {
                triggers.append("Thermal \(thermalLabel)")
            }
            let reason = triggers.joined(separator: " & ")
            let badge = "Eco \(ecoTargetFps) FPS · \(reason)"
            let detail = "Apple Thermal/Power Governor active (\(reason)): capping frame pacing to \(ecoTargetFps) FPS to preserve battery and thermal headroom."
            return ThermalPowerPacingGuidance(
                mode: .ecoCap30Fps,
                thermalState: thermalState,
                isLowPowerModeEnabled: isLowPowerModeEnabled,
                nativeRefreshHz: sanitizedHz,
                targetFps: ecoTargetFps,
                isEcoCapActive: true,
                badgeText: badge,
                detailText: detail,
                voiceOverLabel: "Apple Thermal and Power Performance: \(badge). \(detail)"
            )
        }

        if thermalState == .fair {
            let badge = "Warm · Native \(nativeFps) Hz"
            let detail = "Thermal state is Fair (Low Power Mode off). Keeping native \(nativeFps) Hz pacing while monitoring thermal headroom."
            return ThermalPowerPacingGuidance(
                mode: .thermalFairBalanced,
                thermalState: thermalState,
                isLowPowerModeEnabled: false,
                nativeRefreshHz: sanitizedHz,
                targetFps: nativeFps,
                isEcoCapActive: false,
                badgeText: badge,
                detailText: detail,
                voiceOverLabel: "Apple Thermal and Power Performance: \(badge). \(detail)"
            )
        }

        let proMotionTag = nativeFps >= 90 ? "ProMotion \(nativeFps) Hz" : "Native \(nativeFps) Hz"
        let badge = "Performance · \(proMotionTag)"
        let detail = "Thermal state is \(thermalLabel) and Low Power Mode is off. Unconstrained \(proMotionTag) frame pacing active."
        return ThermalPowerPacingGuidance(
            mode: .nativeUnconstrained,
            thermalState: thermalState,
            isLowPowerModeEnabled: false,
            nativeRefreshHz: sanitizedHz,
            targetFps: nativeFps,
            isEcoCapActive: false,
            badgeText: badge,
            detailText: detail,
            voiceOverLabel: "Apple Thermal and Power Performance: \(badge). \(detail)"
        )
    }

    @MainActor
    static func current(nativeRefreshHz: Float? = nil) -> ThermalPowerPacingGuidance {
        let process = ProcessInfo.processInfo
        let refreshHz = nativeRefreshHz ?? DevicePowerState.currentDisplayRefreshHz()
        return resolve(
            thermalState: process.thermalState,
            isLowPowerModeEnabled: process.isLowPowerModeEnabled,
            nativeRefreshHz: refreshHz
        )
    }
}
