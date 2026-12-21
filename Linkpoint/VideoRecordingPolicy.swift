// Linkpoint for iOS — pure-Swift viewport video recording policy,
// resolution presets, thermal/storage guardrails, and frame pacer
// (LinkpointCore, parity with Linkpoint-Android PR #1876 / #1972).
//
// Zero UIKit, Metal, or AVFoundation imports so `swift test` compiles and
// verifies every rule directly on macOS and Linux.

import Foundation

/// Output resolution presets for HUD-free viewport and camera-rail recording.
enum VideoResolutionPreset: String, CaseIterable, Equatable, Hashable, Sendable {
    case sd480p = "480p"
    case hd720p = "720p"
    case fhd1080p = "1080p"

    var label: String {
        rawValue
    }

    var width: Int {
        switch self {
        case .sd480p: return 848
        case .hd720p: return 1280
        case .fhd1080p: return 1920
        }
    }

    var height: Int {
        switch self {
        case .sd480p: return 480
        case .hd720p: return 720
        case .fhd1080p: return 1080
        }
    }

    var defaultBitrateBps: Int {
        switch self {
        case .sd480p: return 2_500_000
        case .hd720p: return 6_000_000
        case .fhd1080p: return 12_000_000
        }
    }

    var maxFps: Int {
        switch self {
        case .sd480p: return 30
        case .hd720p, .fhd1080p: return 60
        }
    }

    var policyCap: VideoRecordingResolutionCap {
        switch self {
        case .sd480p, .hd720p: return .hd720p
        case .fhd1080p: return .fhd1080p
        }
    }

    static func byKey(_ key: String) -> VideoResolutionPreset? {
        allCases.first { $0.rawValue == key }
    }

    private static func maxForTier(_ tier: DeviceTier) -> VideoResolutionPreset {
        tier == .constrained ? .sd480p : .fhd1080p
    }

    static func clampForTier(_ preset: VideoResolutionPreset, tier: DeviceTier) -> VideoResolutionPreset {
        let cap = maxForTier(tier)
        if preset.width > cap.width || preset.height > cap.height {
            return cap
        }
        return preset
    }
}

/// Resolution ceiling mirror for video recording policy decisions.
enum VideoRecordingResolutionCap: Equatable, Hashable, Sendable {
    case hd720p
    case fhd1080p

    var width: Int {
        switch self {
        case .hd720p: return 1280
        case .fhd1080p: return 1920
        }
    }

    var height: Int {
        switch self {
        case .hd720p: return 720
        case .fhd1080p: return 1080
        }
    }

    var defaultBitrateBps: Int {
        switch self {
        case .hd720p: return 6_000_000
        case .fhd1080p: return 12_000_000
        }
    }
}

/// Graded thermal pressure for video recording and replay decisions.
enum VideoThermalLevel: Equatable, Hashable, Sendable {
    case none
    case elevated
    case throttling

    #if canImport(Darwin)
        static func from(_ state: ProcessInfo.ThermalState) -> VideoThermalLevel {
            switch state {
            case .nominal, .fair:
                return .none
            case .serious:
                return .elevated
            case .critical:
                return .throttling
            @unknown default:
                return .none
            }
        }

        static func isSevere(_ state: ProcessInfo.ThermalState) -> Bool {
            state == .critical
        }
    #endif
}

/// Adaptive frame governor budget tier for video recording policy decisions.
enum VideoBudgetTier: Equatable, Hashable, Sendable {
    case full
    case balanced
    case conserve
}

/// Pure-Swift power/load snapshot evaluated by `VideoRecordingPolicy`.
struct VideoPowerLoadSnapshot: Equatable, Hashable, Sendable {
    var batterySaverEnabled: Bool
    var thermalThrottling: Bool
    var conserveMode: Bool
    var gpuOverloaded: Bool

    init(
        batterySaverEnabled: Bool = false,
        thermalThrottling: Bool = false,
        conserveMode: Bool = false,
        gpuOverloaded: Bool = false
    ) {
        self.batterySaverEnabled = batterySaverEnabled
        self.thermalThrottling = thermalThrottling
        self.conserveMode = conserveMode
        self.gpuOverloaded = gpuOverloaded
    }
}

/// Deterministic reason why viewport video recording or replay is blocked.
enum VideoPolicyBlockReason: Equatable, Hashable, Sendable {
    case constrainedDevice
    case lowGraphicsPreset
    case batterySaver
    case thermalThrottling
    case conserveBudget
    case gpuOverloaded
    case insufficientStorage

    var statusMessage: String {
        switch self {
        case .constrainedDevice:
            return "Video recording is disabled on constrained devices"
        case .lowGraphicsPreset:
            return "Video recording is disabled on the Low graphics preset"
        case .batterySaver:
            return "Video recording is disabled while Low Power Mode is active"
        case .thermalThrottling:
            return "Video recording is disabled while the device is thermally throttling"
        case .conserveBudget:
            return "Video recording is disabled while the renderer is in Conserve mode"
        case .gpuOverloaded:
            return "Video recording is disabled while the GPU is overloaded"
        case .insufficientStorage:
            return "Not enough free storage to start video recording"
        }
    }
}

/// Deterministic runtime trigger that stops an active recording or disarms replay.
enum VideoPolicyStopTrigger: Equatable, Hashable, Sendable {
    case severeThermal
    case powerOrThermalPolicy
    case lowStorage
    case durationLimit
}

/// Lifecycle state of the viewport video recorder.
enum VideoRecordingState: Equatable, Hashable, Sendable {
    case idle
    case starting
    case recording
    case armedReplay
    case stopping
    case error
}

/// Reason why an active video recording session stopped.
enum VideoStopReason: Equatable, Hashable, Sendable {
    case userStopped
    case backgrounded
    case severeThermal
    case lowStorage
    case maxDurationReached
    case encoderError
    case rendererDestroyed
    case durationLimit
    case powerOrThermalPolicy
}

/// Resolved live viewport video recording policy decision.
struct VideoRecordingDecision: Equatable, Sendable {
    let allowed: Bool
    let blockReason: VideoPolicyBlockReason?
    let maxResolution: VideoRecordingResolutionCap
    let maxBitrateBps: Int
    let maxDurationMs: Int64
    let minFreeStorageBytes: Int64
    let lowStorageStopFloorBytes: Int64

    /// Clamp a requested resolution cap to `maxResolution`.
    private func resolveResolution(_ requested: VideoRecordingResolutionCap) -> VideoRecordingResolutionCap {
        if maxResolution == .hd720p, requested == .fhd1080p {
            return .hd720p
        }
        return requested
    }

    /// Clamp a requested preset to `maxResolution`.
    func resolvePreset(_ requested: VideoResolutionPreset) -> VideoResolutionPreset {
        if maxResolution == .hd720p, requested == .fhd1080p {
            return .hd720p
        }
        return requested
    }

    /// Resolve effective encoder bitrate (bps) clamped to `maxBitrateBps`.
    func resolveBitrateBps(for requested: VideoRecordingResolutionCap) -> Int {
        guard allowed, maxBitrateBps > 0 else { return 0 }
        let effective = resolveResolution(requested)
        return max(0, min(effective.defaultBitrateBps, maxBitrateBps))
    }

    /// Resolve effective encoder bitrate (bps) for a preset clamped to `maxBitrateBps`.
    func resolveBitrateBps(for preset: VideoResolutionPreset) -> Int {
        guard allowed, maxBitrateBps > 0 else { return 0 }
        let effective = resolvePreset(preset)
        return max(0, min(effective.defaultBitrateBps, maxBitrateBps))
    }
}

/// Resolved Instant Replay buffer policy decision.
struct ReplayBufferDecision: Equatable, Sendable {
    let allowed: Bool
    let blockReason: VideoPolicyBlockReason?
    let maxResolution: VideoRecordingResolutionCap
    let maxBitrateBps: Int
    let maxBufferBytes: Int64
    let minWindowSeconds: Int
    let maxWindowSeconds: Int
    let defaultWindowSeconds: Int
    let minFreeStorageBytes: Int64
    let lowStorageStopFloorBytes: Int64

    /// Clamp a requested resolution cap to `maxResolution`.
    private func resolveResolution(_ requested: VideoRecordingResolutionCap) -> VideoRecordingResolutionCap {
        if maxResolution == .hd720p, requested == .fhd1080p {
            return .hd720p
        }
        return requested
    }

    /// Clamp a requested preset to `maxResolution`.
    func resolvePreset(_ requested: VideoResolutionPreset) -> VideoResolutionPreset {
        if maxResolution == .hd720p, requested == .fhd1080p {
            return .hd720p
        }
        return requested
    }

    /// Resolve effective encoder bitrate (bps) clamped to `maxBitrateBps`.
    func resolveBitrateBps(for requested: VideoRecordingResolutionCap) -> Int {
        guard allowed, maxBitrateBps > 0 else { return 0 }
        let effective = resolveResolution(requested)
        return max(0, min(effective.defaultBitrateBps, maxBitrateBps))
    }

    /// Clamp a requested replay window duration into `[minWindowSeconds, maxWindowSeconds]`.
    func clampWindowSeconds(_ requestedSeconds: Int) -> Int {
        min(max(requestedSeconds, minWindowSeconds), maxWindowSeconds)
    }
}

/// Pure-Swift load, thermal, storage, and duration policy for viewport video
/// recording and Instant Replay buffering.
enum VideoRecordingPolicy {
    /// Graphics preset level corresponding to Low graphics preset.
    private static let lowGraphicsPresetLevel = 0

    /// Maximum bitrate (bps) permitted under `full` budget and normal thermal headroom.
    private static let fullMaxBitrateBps = 12_000_000

    /// Reduced bitrate ceiling (bps) under `balanced` budget or `elevated` thermal pressure.
    private static let cappedMaxBitrateBps = 4_000_000

    /// Maximum clip duration (ms) under `full` budget and normal thermal headroom (3 minutes).
    static let fullMaxDurationMs: Int64 = 180_000

    /// Reduced maximum clip duration (ms) under `balanced` budget or `elevated` thermal pressure (1 minute).
    private static let cappedMaxDurationMs: Int64 = 60_000

    /// Minimum free storage (bytes) required before starting a recording (128 MiB).
    private static let minStartFreeStorageBytes: Int64 = 128 * 1024 * 1024

    /// Minimum free storage safety floor (bytes) during active recording (64 MiB).
    private static let minActiveFreeStorageBytes: Int64 = 64 * 1024 * 1024

    /// Minimum configurable Instant Replay window duration in seconds.
    static let minReplayWindowSeconds = 10

    /// Maximum configurable Instant Replay window duration in seconds.
    static let maxReplayWindowSeconds = 30

    /// Default Instant Replay window duration in seconds.
    static let defaultReplayWindowSeconds = 15

    /// In-memory GOP ring buffer ceiling (bytes) under `full` budget and normal thermal headroom (32 MiB).
    static let fullReplayBufferBytes: Int64 = 32 * 1024 * 1024

    /// In-memory GOP ring buffer ceiling (bytes) under `balanced` budget or `elevated` thermal pressure (16 MiB).
    private static let balancedReplayBufferBytes: Int64 = 16 * 1024 * 1024

    /// Supported camera-rail and live capture frame rates.
    static let supportedFrameRates = [24, 30, 60]

    /// Evaluate whether live viewport video recording is permitted and compute ceilings.
    static func evaluate(
        deviceTier: DeviceTier,
        graphicsPresetLevel: Int,
        powerLoad: VideoPowerLoadSnapshot = VideoPowerLoadSnapshot(),
        thermalLevel: VideoThermalLevel = .none,
        budgetTier: VideoBudgetTier = .full,
        availableStorageBytes: Int64? = nil
    ) -> VideoRecordingDecision {
        if let blockReason = evaluateBlockReason(
            deviceTier: deviceTier,
            graphicsPresetLevel: graphicsPresetLevel,
            powerLoad: powerLoad,
            thermalLevel: thermalLevel,
            budgetTier: budgetTier,
            availableStorageBytes: availableStorageBytes
        ) {
            return VideoRecordingDecision(
                allowed: false,
                blockReason: blockReason,
                maxResolution: .hd720p,
                maxBitrateBps: 0,
                maxDurationMs: 0,
                minFreeStorageBytes: minStartFreeStorageBytes,
                lowStorageStopFloorBytes: minActiveFreeStorageBytes
            )
        }

        let capped = budgetTier == .balanced || thermalLevel == .elevated
        return VideoRecordingDecision(
            allowed: true,
            blockReason: nil,
            maxResolution: capped ? .hd720p : .fhd1080p,
            maxBitrateBps: capped ? cappedMaxBitrateBps : fullMaxBitrateBps,
            maxDurationMs: capped ? cappedMaxDurationMs : fullMaxDurationMs,
            minFreeStorageBytes: minStartFreeStorageBytes,
            lowStorageStopFloorBytes: minActiveFreeStorageBytes
        )
    }

    /// Evaluate whether armed Instant Replay buffering is permitted and compute ceilings.
    static func evaluateReplay(
        deviceTier: DeviceTier,
        graphicsPresetLevel: Int,
        powerLoad: VideoPowerLoadSnapshot = VideoPowerLoadSnapshot(),
        thermalLevel: VideoThermalLevel = .none,
        budgetTier: VideoBudgetTier = .full,
        availableStorageBytes: Int64? = nil
    ) -> ReplayBufferDecision {
        if let blockReason = evaluateBlockReason(
            deviceTier: deviceTier,
            graphicsPresetLevel: graphicsPresetLevel,
            powerLoad: powerLoad,
            thermalLevel: thermalLevel,
            budgetTier: budgetTier,
            availableStorageBytes: availableStorageBytes
        ) {
            return ReplayBufferDecision(
                allowed: false,
                blockReason: blockReason,
                maxResolution: .hd720p,
                maxBitrateBps: 0,
                maxBufferBytes: 0,
                minWindowSeconds: minReplayWindowSeconds,
                maxWindowSeconds: maxReplayWindowSeconds,
                defaultWindowSeconds: defaultReplayWindowSeconds,
                minFreeStorageBytes: minStartFreeStorageBytes,
                lowStorageStopFloorBytes: minActiveFreeStorageBytes
            )
        }

        let capped = budgetTier == .balanced || thermalLevel == .elevated
        return ReplayBufferDecision(
            allowed: true,
            blockReason: nil,
            maxResolution: capped ? .hd720p : .fhd1080p,
            maxBitrateBps: capped ? cappedMaxBitrateBps : fullMaxBitrateBps,
            maxBufferBytes: capped ? balancedReplayBufferBytes : fullReplayBufferBytes,
            minWindowSeconds: minReplayWindowSeconds,
            maxWindowSeconds: maxReplayWindowSeconds,
            defaultWindowSeconds: defaultReplayWindowSeconds,
            minFreeStorageBytes: minStartFreeStorageBytes,
            lowStorageStopFloorBytes: minActiveFreeStorageBytes
        )
    }

    /// Evaluate whether an armed Instant Replay buffer must disarm automatically.
    static func evaluateActiveReplayDisarmReason(
        decision: ReplayBufferDecision,
        availableStorageBytes: Int64? = nil,
        isSevereThermal: Bool = false,
        lowStorageStopFloorBytes: Int64? = nil,
        activeResolution: VideoRecordingResolutionCap? = nil,
        activeBitrateBps: Int = 0,
        activeBufferMaxBytes: Int64 = 0
    ) -> VideoPolicyStopTrigger? {
        if isSevereThermal {
            return .severeThermal
        }
        if !decision.allowed {
            return decision.blockReason == .insufficientStorage ? .lowStorage : .powerOrThermalPolicy
        }
        let exceedsResolution = activeResolution.map {
            $0.width > decision.maxResolution.width || $0.height > decision.maxResolution.height
        } ?? false
        let exceedsBitrate = activeBitrateBps > 0 && decision.maxBitrateBps > 0 && activeBitrateBps > decision.maxBitrateBps
        let exceedsBufferCeiling = activeBufferMaxBytes > 0
            && decision.maxBufferBytes > 0
            && activeBufferMaxBytes > decision.maxBufferBytes
        if exceedsResolution || exceedsBitrate || exceedsBufferCeiling {
            return .powerOrThermalPolicy
        }
        let floorBytes = lowStorageStopFloorBytes ?? decision.lowStorageStopFloorBytes
        if let availableStorageBytes, availableStorageBytes < floorBytes {
            return .lowStorage
        }
        return nil
    }

    /// Evaluate whether an active live recording must stop automatically.
    static func evaluateActiveStopReason(
        decision: VideoRecordingDecision,
        activeMaxDurationMs: Int64,
        elapsedMs: Int64,
        availableStorageBytes: Int64? = nil,
        isSevereThermal: Bool = false,
        lowStorageStopFloorBytes: Int64? = nil,
        activeResolution: VideoRecordingResolutionCap? = nil,
        activeBitrateBps: Int = 0
    ) -> VideoPolicyStopTrigger? {
        if isSevereThermal {
            return .severeThermal
        }
        if !decision.allowed {
            return decision.blockReason == .insufficientStorage ? .lowStorage : .powerOrThermalPolicy
        }
        let exceedsResolution = activeResolution.map {
            $0.width > decision.maxResolution.width || $0.height > decision.maxResolution.height
        } ?? false
        let exceedsBitrate = activeBitrateBps > 0 && decision.maxBitrateBps > 0 && activeBitrateBps > decision.maxBitrateBps
        if exceedsResolution || exceedsBitrate {
            return .powerOrThermalPolicy
        }
        let floorBytes = lowStorageStopFloorBytes ?? decision.lowStorageStopFloorBytes
        if let availableStorageBytes, availableStorageBytes < floorBytes {
            return .lowStorage
        }
        let effectiveMaxDurationMs: Int64
        if activeMaxDurationMs > 0, decision.maxDurationMs > 0 {
            effectiveMaxDurationMs = min(activeMaxDurationMs, decision.maxDurationMs)
        } else if activeMaxDurationMs > 0 {
            effectiveMaxDurationMs = activeMaxDurationMs
        } else {
            effectiveMaxDurationMs = decision.maxDurationMs
        }
        if effectiveMaxDurationMs > 0, elapsedMs >= effectiveMaxDurationMs {
            return .durationLimit
        }
        return nil
    }

    private static func evaluateBlockReason(
        deviceTier: DeviceTier,
        graphicsPresetLevel: Int,
        powerLoad: VideoPowerLoadSnapshot,
        thermalLevel: VideoThermalLevel,
        budgetTier: VideoBudgetTier,
        availableStorageBytes: Int64?
    ) -> VideoPolicyBlockReason? {
        if deviceTier == .constrained {
            return .constrainedDevice
        }
        if graphicsPresetLevel <= lowGraphicsPresetLevel {
            return .lowGraphicsPreset
        }
        if powerLoad.batterySaverEnabled {
            return .batterySaver
        }
        if thermalLevel == .throttling || (thermalLevel != .elevated && powerLoad.thermalThrottling) {
            return .thermalThrottling
        }
        if budgetTier == .conserve || powerLoad.conserveMode {
            return .conserveBudget
        }
        if powerLoad.gpuOverloaded {
            return .gpuOverloaded
        }
        if let availableStorageBytes, availableStorageBytes < minStartFreeStorageBytes {
            return .insufficientStorage
        }
        return nil
    }
}

/// Pure-Swift frame pacer for 24, 30, or 60 FPS video capture.
struct VideoFramePacer: Equatable, Sendable {
    let targetFps: Int
    let frameIntervalNs: UInt64
    private(set) var lastCapturedTimestampNs: UInt64?
    private(set) var capturedFrameCount: Int64 = 0

    init(targetFps: Int = 30) {
        let clampedFps = VideoRecordingPolicy.supportedFrameRates.contains(targetFps) ? targetFps : 30
        self.targetFps = clampedFps
        self.frameIntervalNs = UInt64(1_000_000_000 / clampedFps)
    }

    mutating func shouldCaptureFrame(atTimestampNs nowNs: UInt64) -> Bool {
        guard let lastNs = lastCapturedTimestampNs else {
            lastCapturedTimestampNs = nowNs
            capturedFrameCount += 1
            return true
        }
        guard nowNs >= lastNs else {
            return false
        }
        // Allow a small 1.5 ms jitter tolerance for CADisplayLink / VSync alignment.
        let toleranceNs: UInt64 = 1_500_000
        let thresholdNs = frameIntervalNs > toleranceNs ? (frameIntervalNs - toleranceNs) : frameIntervalNs
        if nowNs - lastNs >= thresholdNs {
            lastCapturedTimestampNs = nowNs
            capturedFrameCount += 1
            return true
        }
        return false
    }

    mutating func reset() {
        lastCapturedTimestampNs = nil
        capturedFrameCount = 0
    }
}
