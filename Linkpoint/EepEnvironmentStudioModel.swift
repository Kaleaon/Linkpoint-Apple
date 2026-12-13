// EepEnvironmentStudioModel.swift — Pure-Swift EEP Environment Studio draft
// and session state models (compiled in LinkpointCore for direct `swift test`
// verification without UIKit or linkpoint_base).

import Foundation

// MARK: - Tabs, Scopes, and Save Targets

/// Tabs inside the EEP Environment Studio side drawer.
enum EepEditorTab: String, CaseIterable, Equatable, Hashable, Sendable {
    case sky
    case water
    case dayCycle = "day_cycle"

    var label: String {
        switch self {
        case .sky: return "Sky"
        case .water: return "Water"
        case .dayCycle: return "Day Cycle"
        }
    }

    var systemImage: String {
        switch self {
        case .sky: return "sun.max.fill"
        case .water: return "water.waves"
        case .dayCycle: return "clock.fill"
        }
    }

    var accessibilityIdentifier: String {
        "eep_tab_\(rawValue)"
    }
}

/// Target scope for an explicit grid environment write.
enum EepGridApplyScope: String, Equatable, Sendable {
    case parcel
    case region
}

/// Asset type when saving an EEP Settings asset to Inventory.
enum EepSaveAssetTarget: String, CaseIterable, Equatable, Hashable, Sendable {
    case dayCycle = "day_cycle"
    case sky
    case water

    var label: String {
        switch self {
        case .dayCycle: return "Day Cycle"
        case .sky: return "Sky"
        case .water: return "Water"
        }
    }
}

// MARK: - Sky, Water, and Environment Snapshots

/// Pure-Swift projection of the 17 tunable EEP Sky parameters.
struct EepSkyParameters: Equatable, Sendable {
    var sunAzimuth: Float = 180.0
    var sunElevation: Float = 45.0
    var sunlightR: Float = 0.95
    var sunlightG: Float = 0.96
    var sunlightB: Float = 1.00
    var ambientLevel: Float = 0.32
    var blueHorizonR: Float = 0.45
    var blueHorizonG: Float = 0.56
    var blueHorizonB: Float = 0.78
    var hazeHorizon: Float = 0.19
    var hazeDensity: Float = 0.70
    var cloudShadow: Float = 0.27
    var cloudScale: Float = 0.42
    var starBrightness: Float = 0.0
    var moonBrightness: Float = 0.50
    var gamma: Float = 1.00
    var probeAmbiance: Float = 0.50

    static let `default` = EepSkyParameters()

    /// Clamps every parameter to the studio slider bounds.
    func clamped() -> EepSkyParameters {
        EepSkyParameters(
            sunAzimuth: EepRanges.clamp(sunAzimuth, to: EepRanges.sunAzimuth),
            sunElevation: EepRanges.clamp(sunElevation, to: EepRanges.sunElevation),
            sunlightR: EepRanges.clamp(sunlightR, to: EepRanges.sunlightChannel),
            sunlightG: EepRanges.clamp(sunlightG, to: EepRanges.sunlightChannel),
            sunlightB: EepRanges.clamp(sunlightB, to: EepRanges.sunlightChannel),
            ambientLevel: EepRanges.clamp(ambientLevel, to: EepRanges.unit),
            blueHorizonR: EepRanges.clamp(blueHorizonR, to: EepRanges.horizonChannel),
            blueHorizonG: EepRanges.clamp(blueHorizonG, to: EepRanges.horizonChannel),
            blueHorizonB: EepRanges.clamp(blueHorizonB, to: EepRanges.horizonChannel),
            hazeHorizon: EepRanges.clamp(hazeHorizon, to: EepRanges.hazeHorizon),
            hazeDensity: EepRanges.clamp(hazeDensity, to: EepRanges.hazeDensity),
            cloudShadow: EepRanges.clamp(cloudShadow, to: EepRanges.unit),
            cloudScale: EepRanges.clamp(cloudScale, to: EepRanges.cloudScale),
            starBrightness: EepRanges.clamp(starBrightness, to: EepRanges.starBrightness),
            moonBrightness: EepRanges.clamp(moonBrightness, to: EepRanges.moonBrightness),
            gamma: EepRanges.clamp(gamma, to: EepRanges.gamma),
            probeAmbiance: EepRanges.clamp(probeAmbiance, to: EepRanges.probeAmbiance)
        )
    }
}

/// Pure-Swift projection of the 9 tunable EEP Water parameters.
struct EepWaterParameters: Equatable, Sendable {
    var fogR: Float = 0.015
    var fogG: Float = 0.149
    var fogB: Float = 0.251
    var waterFogDensity: Float = 4.0
    var underwaterFogMod: Float = 0.25
    var fresnelScale: Float = 0.40
    var fresnelOffset: Float = 0.50
    var blurMultiplier: Float = 0.04
    var waveSpeed: Float = 0.05

    static let `default` = EepWaterParameters()

    /// Clamps every parameter to the studio slider bounds.
    func clamped() -> EepWaterParameters {
        EepWaterParameters(
            fogR: EepRanges.clamp(fogR, to: EepRanges.unit),
            fogG: EepRanges.clamp(fogG, to: EepRanges.unit),
            fogB: EepRanges.clamp(fogB, to: EepRanges.unit),
            waterFogDensity: EepRanges.clamp(waterFogDensity, to: EepRanges.waterFogDensity),
            underwaterFogMod: EepRanges.clamp(underwaterFogMod, to: EepRanges.underwaterFogMod),
            fresnelScale: EepRanges.clamp(fresnelScale, to: EepRanges.unit),
            fresnelOffset: EepRanges.clamp(fresnelOffset, to: EepRanges.unit),
            blurMultiplier: EepRanges.clamp(blurMultiplier, to: EepRanges.blurMultiplier),
            waveSpeed: EepRanges.clamp(waveSpeed, to: EepRanges.waveSpeed)
        )
    }
}

/// Canonical slider ranges shared by `EepDraftState` and `EepEditorDrawerView`.
enum EepRanges {
    static let sunAzimuth: ClosedRange<Float> = 0...360
    static let sunElevation: ClosedRange<Float> = -45...88
    static let sunlightChannel: ClosedRange<Float> = 0...1.5
    static let unit: ClosedRange<Float> = 0...1
    static let horizonChannel: ClosedRange<Float> = 0...1.2
    static let hazeHorizon: ClosedRange<Float> = 0...2
    static let hazeDensity: ClosedRange<Float> = 0...3
    static let cloudScale: ClosedRange<Float> = 0.1...3
    static let starBrightness: ClosedRange<Float> = 0...500
    static let moonBrightness: ClosedRange<Float> = 0...2
    static let gamma: ClosedRange<Float> = 0.4...3
    static let probeAmbiance: ClosedRange<Float> = 0...2
    static let waterFogDensity: ClosedRange<Float> = 0...10
    static let underwaterFogMod: ClosedRange<Float> = 0.05...2
    static let blurMultiplier: ClosedRange<Float> = 0...0.25
    static let waveSpeed: ClosedRange<Float> = -3...3
    static let dayLengthHours: ClosedRange<Float> = 1...24
    static let defaultDayLengthHours: Float = 4.0
    static let defaultDayLengthSeconds: Double = 14_400.0
    static let maxAssetNameLength: Int = 63

    static func clamp(_ value: Float, to range: ClosedRange<Float>) -> Float {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Snapshot of the active region/parcel environment state used to initialize
/// and cleanly revert `EepDraftState`.
struct EepEnvironmentSnapshot: Equatable, Sendable {
    var sky: EepSkyParameters
    var water: EepWaterParameters
    var dayLengthSeconds: Double
    var regionName: String?
    var parcelLocalId: Int?
    var parcelName: String?

    init(
        sky: EepSkyParameters = .default,
        water: EepWaterParameters = .default,
        dayLengthSeconds: Double = EepRanges.defaultDayLengthSeconds,
        regionName: String? = nil,
        parcelLocalId: Int? = nil,
        parcelName: String? = nil
    ) {
        self.sky = sky
        self.water = water
        self.dayLengthSeconds = dayLengthSeconds
        self.regionName = regionName
        self.parcelLocalId = parcelLocalId
        self.parcelName = parcelName
    }

    static let fallback = EepEnvironmentSnapshot()
}

/// Payload dispatched for live local viewport preview whenever a slider or
/// day-cycle control changes.
struct EepLocalPreviewPayload: Equatable, Sendable {
    var sky: EepSkyParameters
    var water: EepWaterParameters
    var useFourPhaseCycle: Bool
    var dayLengthSeconds: Double
    var timeOfDayFraction: Double
    var assetName: String
}

/// Confirmation alert payload shown before writing an environment change to the
/// grid (Parcel or Region).
struct EepGridApplyConfirmation: Equatable, Sendable, Identifiable {
    var scope: EepGridApplyScope
    var targetName: String
    var title: String
    var message: String

    var id: String { "\(scope.rawValue):\(targetName)" }
}

// MARK: - Unified EepDraftState

/// Unified mutable draft state consolidating all 26 Sky/Water sliders and
/// Day Cycle controls in the EEP Environment Studio, initialized from (and
/// cleanly revertible to) the active region environment.
struct EepDraftState: Equatable, Sendable {
    var baseline: EepEnvironmentSnapshot

    // Sky parameters (17)
    var sunAzimuth: Float
    var sunElevation: Float
    var sunlightR: Float
    var sunlightG: Float
    var sunlightB: Float
    var ambientLevel: Float
    var blueHorizonR: Float
    var blueHorizonG: Float
    var blueHorizonB: Float
    var hazeHorizon: Float
    var hazeDensity: Float
    var cloudShadow: Float
    var cloudScale: Float
    var starBrightness: Float
    var moonBrightness: Float
    var gamma: Float
    var probeAmbiance: Float

    // Water parameters (9)
    var fogR: Float
    var fogG: Float
    var fogB: Float
    var waterFogDensity: Float
    var underwaterFogMod: Float
    var fresnelScale: Float
    var fresnelOffset: Float
    var blurMultiplier: Float
    var waveSpeed: Float

    // Day cycle & asset save parameters
    var useFourPhaseCycle: Bool
    var dayLengthHours: Float
    var timeOfDayFraction: Float
    var assetName: String
    var saveTarget: EepSaveAssetTarget

    /// Initializes a clean draft from the current region/local environment.
    /// Converts `env.dayLengthSeconds / 3600.0` into `dayLengthHours` clamped
    /// to `1...24` (falling back to 4 hours for non-finite or non-positive values).
    static func fromEnvironment(
        _ env: EepEnvironmentSnapshot,
        assetName: String = "Linkpoint Environment",
        saveTarget: EepSaveAssetTarget = .dayCycle
    ) -> EepDraftState {
        let sky = env.sky.clamped()
        let water = env.water.clamped()
        let rawHours = Float(env.dayLengthSeconds / 3600.0)
        let resolvedHours: Float = (rawHours.isFinite && rawHours > 0)
            ? EepRanges.clamp(rawHours, to: EepRanges.dayLengthHours)
            : EepRanges.defaultDayLengthHours
        let normalizedBaseline = EepEnvironmentSnapshot(
            sky: sky,
            water: water,
            dayLengthSeconds: Double(resolvedHours) * 3600.0,
            regionName: env.regionName,
            parcelLocalId: env.parcelLocalId,
            parcelName: env.parcelName
        )
        return EepDraftState(
            baseline: normalizedBaseline,
            sunAzimuth: sky.sunAzimuth,
            sunElevation: sky.sunElevation,
            sunlightR: sky.sunlightR,
            sunlightG: sky.sunlightG,
            sunlightB: sky.sunlightB,
            ambientLevel: sky.ambientLevel,
            blueHorizonR: sky.blueHorizonR,
            blueHorizonG: sky.blueHorizonG,
            blueHorizonB: sky.blueHorizonB,
            hazeHorizon: sky.hazeHorizon,
            hazeDensity: sky.hazeDensity,
            cloudShadow: sky.cloudShadow,
            cloudScale: sky.cloudScale,
            starBrightness: sky.starBrightness,
            moonBrightness: sky.moonBrightness,
            gamma: sky.gamma,
            probeAmbiance: sky.probeAmbiance,
            fogR: water.fogR,
            fogG: water.fogG,
            fogB: water.fogB,
            waterFogDensity: water.waterFogDensity,
            underwaterFogMod: water.underwaterFogMod,
            fresnelScale: water.fresnelScale,
            fresnelOffset: water.fresnelOffset,
            blurMultiplier: water.blurMultiplier,
            waveSpeed: water.waveSpeed,
            useFourPhaseCycle: false,
            dayLengthHours: resolvedHours,
            timeOfDayFraction: 0.5,
            assetName: String(assetName.prefix(EepRanges.maxAssetNameLength)),
            saveTarget: saveTarget
        )
    }

    /// Day length in seconds for grid writes and day-cycle preview.
    var dayLengthSeconds: Double {
        Double(dayLengthHours) * 3600.0
    }

    /// True when any sky, water, or day-cycle draft value differs from the
    /// active region baseline.
    var isDirty: Bool {
        let base = EepDraftState.fromEnvironment(
            baseline,
            assetName: assetName,
            saveTarget: saveTarget
        )
        return buildSky() != base.buildSky()
            || buildWater() != base.buildWater()
            || useFourPhaseCycle != base.useFourPhaseCycle
            || abs(dayLengthHours - base.dayLengthHours) > 1e-4
            || abs(timeOfDayFraction - base.timeOfDayFraction) > 1e-4
    }

    func buildSky() -> EepSkyParameters {
        EepSkyParameters(
            sunAzimuth: sunAzimuth,
            sunElevation: sunElevation,
            sunlightR: sunlightR,
            sunlightG: sunlightG,
            sunlightB: sunlightB,
            ambientLevel: ambientLevel,
            blueHorizonR: blueHorizonR,
            blueHorizonG: blueHorizonG,
            blueHorizonB: blueHorizonB,
            hazeHorizon: hazeHorizon,
            hazeDensity: hazeDensity,
            cloudShadow: cloudShadow,
            cloudScale: cloudScale,
            starBrightness: starBrightness,
            moonBrightness: moonBrightness,
            gamma: gamma,
            probeAmbiance: probeAmbiance
        ).clamped()
    }

    func buildWater() -> EepWaterParameters {
        EepWaterParameters(
            fogR: fogR,
            fogG: fogG,
            fogB: fogB,
            waterFogDensity: waterFogDensity,
            underwaterFogMod: underwaterFogMod,
            fresnelScale: fresnelScale,
            fresnelOffset: fresnelOffset,
            blurMultiplier: blurMultiplier,
            waveSpeed: waveSpeed
        ).clamped()
    }

    func buildPreviewPayload() -> EepLocalPreviewPayload {
        EepLocalPreviewPayload(
            sky: buildSky(),
            water: buildWater(),
            useFourPhaseCycle: useFourPhaseCycle,
            dayLengthSeconds: dayLengthSeconds,
            timeOfDayFraction: Double(EepRanges.clamp(timeOfDayFraction, to: EepRanges.unit)),
            assetName: assetName.isEmpty ? "Linkpoint EEP" : assetName
        )
    }

    /// Updates `dayLengthHours` (clamped to `1...24`). Returns `true` when
    /// 4-phase day cycle mode is active so the caller dispatches an immediate
    /// local preview update.
    @discardableResult
    mutating func updateDayLengthHours(_ hours: Float) -> Bool {
        dayLengthHours = EepRanges.clamp(hours, to: EepRanges.dayLengthHours)
        return useFourPhaseCycle
    }

    /// Scrubs time-of-day (0...1) and automatically activates 4-phase day
    /// cycle mode so the scrub previews immediately.
    mutating func updateTimeOfDayFraction(_ fraction: Float) {
        timeOfDayFraction = EepRanges.clamp(fraction, to: EepRanges.unit)
        useFourPhaseCycle = true
    }

    /// Updates the Settings asset name, clamped to Second Life's 63-char limit.
    mutating func setAssetName(_ raw: String) {
        assetName = String(raw.prefix(EepRanges.maxAssetNameLength))
    }

    /// Cleanly rebuilds all 26 sliders and day-cycle controls from the given
    /// region environment without leaking prior draft edits.
    mutating func revertToRegion(_ regionEnvironment: EepEnvironmentSnapshot) {
        self = EepDraftState.fromEnvironment(
            regionEnvironment,
            assetName: assetName,
            saveTarget: saveTarget
        )
    }

    /// Formats a 0...1 day-cycle fraction as 24-hour `"HH:MM"`.
    static func formatCycleHour(_ fraction: Float) -> String {
        let clamped = EepRanges.clamp(fraction, to: EepRanges.unit)
        let totalMinutes = Int((clamped * 24.0 * 60.0).rounded()) % (24 * 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%02d:%02d", hours, minutes)
    }
}

// MARK: - Session & Drawer Gating State

/// Testable state container for the EEP Environment Studio drawer lifecycle:
/// peek/collapse, active tab, local preview dispatch, Revert, guarded
/// Parcel/Region apply confirmation, RLVa/connection gating, and disconnect reset.
struct EepEditorSessionState: Equatable, Sendable {
    var activeTab: EepEditorTab = .sky
    var isCollapsed: Bool = false
    var isWorking: Bool = false
    var statusMessage: String? = nil
    var errorMessage: String? = nil
    var pendingGridApply: EepGridApplyScope? = nil
    var draft: EepDraftState
    var hasLocalOverride: Bool = false
    var isConnected: Bool = false
    var rlvaEnabled: Bool = false
    var rlvaCanSetEnvironment: Bool = true
    var parcelLocalId: Int? = nil
    var parcelName: String? = nil
    var regionName: String? = nil

    init(
        environment: EepEnvironmentSnapshot = .fallback,
        isConnected: Bool = false,
        rlvaEnabled: Bool = false,
        rlvaCanSetEnvironment: Bool = true
    ) {
        self.draft = EepDraftState.fromEnvironment(environment)
        self.isConnected = isConnected
        self.rlvaEnabled = rlvaEnabled
        self.rlvaCanSetEnvironment = rlvaCanSetEnvironment
        self.parcelLocalId = environment.parcelLocalId
        self.parcelName = environment.parcelName
        self.regionName = environment.regionName
    }

    /// RLVa and connection-state gate controlling whether the EEP Environment
    /// Studio may be opened or remain open.
    static func canOpenEepEditor(
        isConnected: Bool,
        rlvaEnabled: Bool,
        rlvaCanSetEnvironment: Bool
    ) -> Bool {
        isConnected && (!rlvaEnabled || rlvaCanSetEnvironment)
    }

    var canOpenEepEditor: Bool {
        Self.canOpenEepEditor(
            isConnected: isConnected,
            rlvaEnabled: rlvaEnabled,
            rlvaCanSetEnvironment: rlvaCanSetEnvironment
        )
    }

    /// Explicit Parcel apply button enablement: disabled while busy or when
    /// no active parcel ID is available.
    var canApplyToParcel: Bool {
        !isWorking && parcelLocalId != nil
    }

    /// Explicit Region apply button enablement: disabled while busy.
    var canApplyToRegion: Bool {
        !isWorking
    }

    /// Revert button enablement: disabled while busy.
    var canRevert: Bool {
        !isWorking
    }

    /// Header subtitle showing the active parcel name when available.
    var subtitle: String {
        if let trimmed = parcelName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmed.isEmpty {
            return "Parcel: \(trimmed)"
        }
        return "Local / Region Environment"
    }

    /// Toggles compact header peek/collapse without discarding unsaved draft
    /// edits or resetting `activeTab`.
    mutating func togglePeek() {
        isCollapsed.toggle()
    }

    /// Applies a draft mutation and produces the live local preview payload.
    @discardableResult
    mutating func updateDraftAndPreview(
        _ mutate: (inout EepDraftState) -> Void
    ) -> EepLocalPreviewPayload {
        mutate(&draft)
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Updates `dayLengthHours`; dispatches an immediate local preview payload
    /// when in 4-phase day cycle mode, or returns `nil` in fixed mode.
    @discardableResult
    mutating func updateDayLengthHours(_ hours: Float) -> EepLocalPreviewPayload? {
        let shouldPreview = draft.updateDayLengthHours(hours)
        guard shouldPreview else { return nil }
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Reverts the local preview and cleanly rebuilds the draft from the given
    /// region environment snapshot.
    mutating func revert(to regionEnvironment: EepEnvironmentSnapshot) {
        hasLocalOverride = false
        draft.revertToRegion(regionEnvironment)
        errorMessage = nil
        statusMessage = "Reverted to region/parcel sky"
    }

    /// Builds a confirmation alert payload for Parcel or Region apply, stating
    /// the exact target parcel or region name and warning that other residents
    /// will see the change. Returns `nil` if the requested scope is disabled.
    mutating func requestGridApply(_ scope: EepGridApplyScope) -> EepGridApplyConfirmation? {
        switch scope {
        case .parcel:
            guard canApplyToParcel else { return nil }
            let resolvedParcel = parcelName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let target = (resolvedParcel?.isEmpty == false) ? resolvedParcel! : "this parcel"
            pendingGridApply = .parcel
            return EepGridApplyConfirmation(
                scope: .parcel,
                targetName: target,
                title: "Apply EEP to Parcel?",
                message: "Apply this environment to parcel \"\(target)\"? Other residents on this parcel will see the change."
            )
        case .region:
            guard canApplyToRegion else { return nil }
            let resolvedRegion = regionName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let target = (resolvedRegion?.isEmpty == false) ? resolvedRegion! : "this region"
            pendingGridApply = .region
            return EepGridApplyConfirmation(
                scope: .region,
                targetName: target,
                title: "Apply EEP to Region?",
                message: "Apply this environment to region \"\(target)\"? Other residents across the region will see the change."
            )
        }
    }

    /// Cancels a pending grid-apply confirmation without mutating the draft.
    mutating func cancelPendingGridApply() {
        pendingGridApply = nil
    }

    /// Records a successful grid write, clearing the local override and
    /// updating the baseline snapshot.
    mutating func completeGridApply(
        scope: EepGridApplyScope,
        updatedRegionEnvironment: EepEnvironmentSnapshot
    ) {
        isWorking = false
        pendingGridApply = nil
        hasLocalOverride = false
        draft = EepDraftState.fromEnvironment(
            updatedRegionEnvironment,
            assetName: draft.assetName,
            saveTarget: draft.saveTarget
        )
        errorMessage = nil
        statusMessage = (scope == .parcel) ? "Applied EEP to parcel" : "Applied EEP to region"
    }

    /// Records a failed grid write while preserving the user's draft edits.
    mutating func failGridApply(scope: EepGridApplyScope, message: String?) {
        isWorking = false
        pendingGridApply = nil
        statusMessage = nil
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty {
            errorMessage = trimmed
        } else {
            errorMessage = (scope == .parcel)
                ? "Parcel EEP update denied"
                : "Region EEP update requires estate manager"
        }
    }

    /// Resets the studio cleanly on disconnect or logout.
    mutating func resetForDisconnectOrLogout(
        regionEnvironment: EepEnvironmentSnapshot = .fallback
    ) {
        isConnected = false
        isCollapsed = false
        activeTab = .sky
        isWorking = false
        hasLocalOverride = false
        pendingGridApply = nil
        statusMessage = nil
        errorMessage = nil
        parcelLocalId = nil
        parcelName = nil
        regionName = nil
        draft = EepDraftState.fromEnvironment(regionEnvironment)
    }
}
