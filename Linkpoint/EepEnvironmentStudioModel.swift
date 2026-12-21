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

/// Asset type when saving a local EEP preset.
enum EepSaveAssetTarget: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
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
struct EepSkyParameters: Codable, Equatable, Sendable {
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
struct EepWaterParameters: Codable, Equatable, Sendable {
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
    static let sunAzimuth: ClosedRange<Float> = 0 ... 360
    static let sunElevation: ClosedRange<Float> = -45 ... 88
    static let sunlightChannel: ClosedRange<Float> = 0 ... 1.5
    static let unit: ClosedRange<Float> = 0 ... 1
    static let horizonChannel: ClosedRange<Float> = 0 ... 1.2
    static let hazeHorizon: ClosedRange<Float> = 0 ... 2
    static let hazeDensity: ClosedRange<Float> = 0 ... 3
    static let cloudScale: ClosedRange<Float> = 0.1 ... 3
    static let starBrightness: ClosedRange<Float> = 0 ... 500
    static let moonBrightness: ClosedRange<Float> = 0 ... 2
    static let gamma: ClosedRange<Float> = 0.4 ... 3
    static let probeAmbiance: ClosedRange<Float> = 0 ... 2
    static let waterFogDensity: ClosedRange<Float> = 0 ... 10
    static let underwaterFogMod: ClosedRange<Float> = 0.05 ... 2
    static let blurMultiplier: ClosedRange<Float> = 0 ... 0.25
    static let waveSpeed: ClosedRange<Float> = -3 ... 3
    static let dayLengthHours: ClosedRange<Float> = 1 ... 24
    static let defaultDayLengthHours: Float = 4.0
    static let defaultDayLengthSeconds: Double = 14_400.0
    static let maxAssetNameLength: Int = 63

    static func clamp(_ value: Float, to range: ClosedRange<Float>) -> Float {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

// MARK: - Five-Track Day Cycle Models

/// Canonical Second Life EEP Day Cycle limits (`LLSettingsDay`).
enum EepDayCycleLimits {
    static let trackWater: Int = 0
    static let trackGroundLevel: Int = 1
    static let trackMax: Int = 5
    static let frameMax: Int = 56
    static let defaultPlaybackStepFraction: Float = 1.0 / 24.0
}

/// The five canonical Second Life EEP Day Cycle altitude tracks:
/// Water (0) plus Sky 1 (ground level, 1) through Sky 4 (skybox altitudes, 2-4).
enum EepDayCycleTrack: Int, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case water = 0
    case sky1 = 1
    case sky2 = 2
    case sky3 = 3
    case sky4 = 4

    var id: Int { rawValue }

    var isWater: Bool { self == .water }

    var isSky: Bool { !isWater }

    var label: String {
        switch self {
        case .water: return "Water"
        case .sky1: return "Sky 1"
        case .sky2: return "Sky 2"
        case .sky3: return "Sky 3"
        case .sky4: return "Sky 4"
        }
    }

    var altitudeBandLabel: String {
        switch self {
        case .water: return "Water"
        case .sky1: return "0m+"
        case .sky2: return "1000m+"
        case .sky3: return "2000m+"
        case .sky4: return "3000m+"
        }
    }

    var expectedPresetTarget: EepSaveAssetTarget {
        isWater ? .water : .sky
    }

    var accessibilityIdentifier: String {
        switch self {
        case .water: return "eep_track_water"
        case .sky1: return "eep_track_sky1"
        case .sky2: return "eep_track_sky2"
        case .sky3: return "eep_track_sky3"
        case .sky4: return "eep_track_sky4"
        }
    }

    static let skyTracks: [EepDayCycleTrack] = [.sky1, .sky2, .sky3, .sky4]
}

/// Errors returned by five-track day cycle editing operations.
enum EepDayCycleMutationError: LocalizedError, Equatable, Sendable {
    case frameLimitReached(max: Int)
    case incompatibleTrackClone(source: EepDayCycleTrack, destination: EepDayCycleTrack)
    case keyframeNotFound
    case incompatiblePresetTarget(expected: EepSaveAssetTarget, actual: EepSaveAssetTarget)
    case emptySourceTrack

    var errorDescription: String? {
        switch self {
        case .frameLimitReached(let max):
            return "Day cycle frame limit reached (\(max)/\(max) frames). Delete a keyframe before adding more."
        case .incompatibleTrackClone(let source, let destination):
            return "Cannot clone \(source.label) onto \(destination.label)."
        case .keyframeNotFound:
            return "Select a keyframe first."
        case .incompatiblePresetTarget(let expected, let actual):
            return "Expected a \(expected.label) preset instead of \(actual.label)."
        case .emptySourceTrack:
            return "Source track has no keyframes to clone."
        }
    }
}

/// A single keyframe positioned on a normalized 0.0...1.0 day cycle track.
struct EepDayCycleKeyframe: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var timeFraction: Float
    var presetName: String?
    var sky: EepSkyParameters?
    var water: EepWaterParameters?

    init(
        id: String = UUID().uuidString,
        timeFraction: Float,
        presetName: String? = nil,
        sky: EepSkyParameters? = nil,
        water: EepWaterParameters? = nil
    ) {
        self.id = id
        self.timeFraction = EepRanges.clamp(timeFraction, to: EepRanges.unit)
        self.presetName = presetName
        self.sky = sky
        self.water = water
    }

    func clamped(for track: EepDayCycleTrack) -> EepDayCycleKeyframe {
        let resolvedId = id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? UUID().uuidString
            : id
        let trimmedPreset = presetName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPresetName = (trimmedPreset?.isEmpty == false)
            ? String(trimmedPreset!.prefix(EepRanges.maxAssetNameLength))
            : nil
        if track.isWater {
            return EepDayCycleKeyframe(
                id: resolvedId,
                timeFraction: EepRanges.clamp(timeFraction, to: EepRanges.unit),
                presetName: resolvedPresetName,
                sky: nil,
                water: (water ?? .default).clamped()
            )
        }
        return EepDayCycleKeyframe(
            id: resolvedId,
            timeFraction: EepRanges.clamp(timeFraction, to: EepRanges.unit),
            presetName: resolvedPresetName,
            sky: (sky ?? .default).clamped(),
            water: nil
        )
    }
}

/// Five-track EEP Day Cycle container holding Water (track 0) and Sky 1-4
/// (tracks 1-4) keyframes, enforcing Second Life's `TRACK_MAX = 5` and
/// `FRAME_MAX = 56` limits with deterministic circular interpolation.
struct EepDayCycleState: Codable, Equatable, Sendable {
    private(set) var tracks: [[EepDayCycleKeyframe]]

    init(tracks: [[EepDayCycleKeyframe]] = Array(repeating: [], count: EepDayCycleLimits.trackMax)) {
        self.tracks = Self.normalizeTracks(tracks)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawTracks = try container.decodeIfPresent([[EepDayCycleKeyframe]].self, forKey: .tracks)
            ?? Array(repeating: [], count: EepDayCycleLimits.trackMax)
        self.tracks = Self.normalizeTracks(rawTracks)
    }

    private enum CodingKeys: String, CodingKey {
        case tracks
    }

    /// Initializes a single-frame day cycle with Water (track 0) and Sky 1
    /// (track 1) seeded at 0.0 and Sky 2-4 empty.
    static func singleFrame(
        sky: EepSkyParameters,
        water: EepWaterParameters,
        waterFrameId: String = "frame_water_0",
        skyFrameId: String = "frame_sky1_0"
    ) -> EepDayCycleState {
        let waterFrame = EepDayCycleKeyframe(
            id: waterFrameId,
            timeFraction: 0.0,
            water: water.clamped()
        )
        let skyFrame = EepDayCycleKeyframe(
            id: skyFrameId,
            timeFraction: 0.0,
            sky: sky.clamped()
        )
        return EepDayCycleState(tracks: [
            [waterFrame],
            [skyFrame],
            [],
            [],
            [],
        ])
    }

    static func normalizeTracks(_ rawTracks: [[EepDayCycleKeyframe]]) -> [[EepDayCycleKeyframe]] {
        var normalized = Array(repeating: [EepDayCycleKeyframe](), count: EepDayCycleLimits.trackMax)
        var remainingBudget = EepDayCycleLimits.frameMax
        for track in EepDayCycleTrack.allCases {
            guard track.rawValue < rawTracks.count, remainingBudget > 0 else { continue }
            let clamped = rawTracks[track.rawValue]
                .prefix(remainingBudget)
                .map { $0.clamped(for: track) }
                .sorted(by: Self.keyframeSort)
            normalized[track.rawValue] = clamped
            remainingBudget -= clamped.count
        }
        return normalized
    }

    private static func keyframeSort(_ lhs: EepDayCycleKeyframe, _ rhs: EepDayCycleKeyframe) -> Bool {
        if abs(lhs.timeFraction - rhs.timeFraction) > 1e-6 {
            return lhs.timeFraction < rhs.timeFraction
        }
        return lhs.id < rhs.id
    }

    func clamped() -> EepDayCycleState {
        EepDayCycleState(tracks: tracks)
    }

    /// Total number of keyframes/frames across all 5 tracks (capped at 56).
    var totalFrameCount: Int {
        tracks.reduce(0) { $0 + $1.count }
    }

    var remainingFrameCapacity: Int {
        max(0, EepDayCycleLimits.frameMax - totalFrameCount)
    }

    var isAtFrameLimit: Bool {
        totalFrameCount >= EepDayCycleLimits.frameMax
    }

    func keyframes(for track: EepDayCycleTrack) -> [EepDayCycleKeyframe] {
        guard track.rawValue < tracks.count else { return [] }
        return tracks[track.rawValue]
    }

    func keyframe(id: String, on track: EepDayCycleTrack) -> EepDayCycleKeyframe? {
        keyframes(for: track).first { $0.id == id }
    }

    /// Adds a keyframe to `track` at `timeFraction`, enforcing `FRAME_MAX = 56`.
    @discardableResult
    mutating func addKeyframe(
        to track: EepDayCycleTrack,
        at timeFraction: Float,
        sky: EepSkyParameters? = nil,
        water: EepWaterParameters? = nil,
        presetName: String? = nil,
        id: String = UUID().uuidString
    ) -> Result<EepDayCycleKeyframe, EepDayCycleMutationError> {
        guard totalFrameCount < EepDayCycleLimits.frameMax else {
            return .failure(.frameLimitReached(max: EepDayCycleLimits.frameMax))
        }
        let clampedTime = EepRanges.clamp(timeFraction, to: EepRanges.unit)
        let frame: EepDayCycleKeyframe
        if track.isWater {
            let resolvedWater = (water ?? evaluateWater(at: clampedTime)).clamped()
            frame = EepDayCycleKeyframe(
                id: id,
                timeFraction: clampedTime,
                presetName: presetName,
                water: resolvedWater
            ).clamped(for: track)
        } else {
            let resolvedSky = (sky ?? evaluateSky(at: clampedTime, track: track)).clamped()
            frame = EepDayCycleKeyframe(
                id: id,
                timeFraction: clampedTime,
                presetName: presetName,
                sky: resolvedSky
            ).clamped(for: track)
        }
        tracks[track.rawValue].append(frame)
        tracks[track.rawValue].sort(by: Self.keyframeSort)
        return .success(frame)
    }

    /// Moves an existing keyframe to a new normalized `0.0...1.0` position.
    @discardableResult
    mutating func moveKeyframe(
        id: String,
        on track: EepDayCycleTrack,
        to timeFraction: Float
    ) -> Bool {
        guard let index = tracks[track.rawValue].firstIndex(where: { $0.id == id }) else {
            return false
        }
        tracks[track.rawValue][index].timeFraction = EepRanges.clamp(timeFraction, to: EepRanges.unit)
        tracks[track.rawValue].sort(by: Self.keyframeSort)
        return true
    }

    /// Deletes a keyframe by ID from `track`.
    @discardableResult
    mutating func deleteKeyframe(id: String, from track: EepDayCycleTrack) -> Bool {
        guard let index = tracks[track.rawValue].firstIndex(where: { $0.id == id }) else {
            return false
        }
        tracks[track.rawValue].remove(at: index)
        return true
    }

    /// Updates the sky or water parameters on an existing keyframe.
    @discardableResult
    mutating func updateKeyframe(
        id: String,
        on track: EepDayCycleTrack,
        sky: EepSkyParameters? = nil,
        water: EepWaterParameters? = nil,
        presetName: String? = nil
    ) -> Bool {
        guard let index = tracks[track.rawValue].firstIndex(where: { $0.id == id }) else {
            return false
        }
        if track.isWater, let water {
            tracks[track.rawValue][index].water = water.clamped()
            tracks[track.rawValue][index].sky = nil
        } else if track.isSky, let sky {
            tracks[track.rawValue][index].sky = sky.clamped()
            tracks[track.rawValue][index].water = nil
        }
        if let presetName {
            tracks[track.rawValue][index].presetName = presetName
        }
        return true
    }

    /// Loads a saved Sky or Water preset onto an existing keyframe on `track`.
    @discardableResult
    mutating func loadPreset(
        _ preset: EepPresetRecord,
        ontoKeyframe id: String,
        on track: EepDayCycleTrack
    ) -> Result<EepDayCycleKeyframe, EepDayCycleMutationError> {
        let clamped = preset.clamped()
        let expected = track.expectedPresetTarget
        guard clamped.target == expected else {
            return .failure(.incompatiblePresetTarget(expected: expected, actual: clamped.target))
        }
        guard let index = tracks[track.rawValue].firstIndex(where: { $0.id == id }) else {
            return .failure(.keyframeNotFound)
        }
        if track.isWater {
            tracks[track.rawValue][index].water = clamped.water
            tracks[track.rawValue][index].sky = nil
        } else {
            tracks[track.rawValue][index].sky = clamped.sky
            tracks[track.rawValue][index].water = nil
        }
        tracks[track.rawValue][index].presetName = clamped.name
        return .success(tracks[track.rawValue][index])
    }

    /// Clones all keyframes from `source` to `destination` (Sky tracks only),
    /// generating fresh keyframe IDs and enforcing the `FRAME_MAX = 56` budget.
    @discardableResult
    mutating func cloneTrack(
        from source: EepDayCycleTrack,
        to destination: EepDayCycleTrack
    ) -> Result<Int, EepDayCycleMutationError> {
        guard source.isSky, destination.isSky, source != destination else {
            return .failure(.incompatibleTrackClone(source: source, destination: destination))
        }
        let sourceFrames = tracks[source.rawValue]
        guard !sourceFrames.isEmpty else {
            return .failure(.emptySourceTrack)
        }
        let existingDestCount = tracks[destination.rawValue].count
        let projectedTotal = totalFrameCount - existingDestCount + sourceFrames.count
        guard projectedTotal <= EepDayCycleLimits.frameMax else {
            return .failure(.frameLimitReached(max: EepDayCycleLimits.frameMax))
        }
        tracks[destination.rawValue] = sourceFrames.map { frame in
            EepDayCycleKeyframe(
                id: UUID().uuidString,
                timeFraction: frame.timeFraction,
                presetName: frame.presetName,
                sky: frame.sky?.clamped(),
                water: nil
            ).clamped(for: destination)
        }.sorted(by: Self.keyframeSort)
        return .success(tracks[destination.rawValue].count)
    }

    /// Loads a track from a saved preset:
    /// - `.dayCycle` preset with multi-track data replaces `track` with that preset's track
    ///   (falling back to `.sky1` if loading onto an empty skybox track when `.sky1` has frames).
    /// - `.sky` / `.water` preset matching `track` replaces `track` with a single keyframe at `0.0`.
    @discardableResult
    mutating func loadTrack(
        from preset: EepPresetRecord,
        onto track: EepDayCycleTrack
    ) -> Result<Int, EepDayCycleMutationError> {
        let clamped = preset.clamped()
        let replacementFrames: [EepDayCycleKeyframe]
        switch clamped.target {
        case .dayCycle:
            if let presetCycle = clamped.dayCycle {
                let candidate = presetCycle.keyframes(for: track)
                let chosen = (!candidate.isEmpty || track.isWater)
                    ? candidate
                    : presetCycle.keyframes(for: .sky1)
                if chosen.isEmpty {
                    replacementFrames = [
                        EepDayCycleKeyframe(
                            id: UUID().uuidString,
                            timeFraction: 0.0,
                            presetName: clamped.name,
                            sky: track.isSky ? clamped.sky : nil,
                            water: track.isWater ? clamped.water : nil
                        ).clamped(for: track),
                    ]
                } else {
                    replacementFrames = chosen.map { frame in
                        EepDayCycleKeyframe(
                            id: UUID().uuidString,
                            timeFraction: frame.timeFraction,
                            presetName: frame.presetName ?? clamped.name,
                            sky: track.isSky ? frame.sky : nil,
                            water: track.isWater ? frame.water : nil
                        ).clamped(for: track)
                    }
                }
            } else {
                replacementFrames = [
                    EepDayCycleKeyframe(
                        id: UUID().uuidString,
                        timeFraction: 0.0,
                        presetName: clamped.name,
                        sky: track.isSky ? clamped.sky : nil,
                        water: track.isWater ? clamped.water : nil
                    ).clamped(for: track),
                ]
            }
        case .sky, .water:
            let expected = track.expectedPresetTarget
            guard clamped.target == expected else {
                return .failure(.incompatiblePresetTarget(expected: expected, actual: clamped.target))
            }
            replacementFrames = [
                EepDayCycleKeyframe(
                    id: UUID().uuidString,
                    timeFraction: 0.0,
                    presetName: clamped.name,
                    sky: track.isSky ? clamped.sky : nil,
                    water: track.isWater ? clamped.water : nil
                ).clamped(for: track),
            ]
        }

        let existingCount = tracks[track.rawValue].count
        let projectedTotal = totalFrameCount - existingCount + replacementFrames.count
        guard projectedTotal <= EepDayCycleLimits.frameMax else {
            return .failure(.frameLimitReached(max: EepDayCycleLimits.frameMax))
        }
        tracks[track.rawValue] = replacementFrames.sorted(by: Self.keyframeSort)
        return .success(tracks[track.rawValue].count)
    }

    /// Removes all keyframes from `track`.
    mutating func clearTrack(_ track: EepDayCycleTrack) {
        tracks[track.rawValue] = []
    }

    // MARK: - Deterministic Interpolation

    /// Evaluates interpolated sky parameters at `timeFraction` (`0.0...1.0`) for
    /// the given sky track, falling back to `.sky1` for empty skybox tracks and
    /// to `fallback` if `.sky1` is also empty.
    func evaluateSky(
        at timeFraction: Float,
        track: EepDayCycleTrack = .sky1,
        fallback: EepSkyParameters = .default
    ) -> EepSkyParameters {
        let resolvedTrack = track.isSky ? track : .sky1
        let primaryFrames = keyframes(for: resolvedTrack)
        let activeFrames = (!primaryFrames.isEmpty)
            ? primaryFrames
            : keyframes(for: .sky1)
        guard !activeFrames.isEmpty else {
            return fallback.clamped()
        }
        let (prev, next, alpha) = Self.bracketKeyframes(activeFrames, at: timeFraction)
        let a = (prev.sky ?? fallback).clamped()
        let b = (next.sky ?? fallback).clamped()
        if alpha <= 1e-6 { return a }
        if alpha >= 1.0 - 1e-6 { return b }
        return Self.interpolateSky(a, b, t: alpha)
    }

    /// Evaluates interpolated water parameters at `timeFraction` (`0.0...1.0`),
    /// falling back to `fallback` if the Water track is empty.
    func evaluateWater(
        at timeFraction: Float,
        fallback: EepWaterParameters = .default
    ) -> EepWaterParameters {
        let activeFrames = keyframes(for: .water)
        guard !activeFrames.isEmpty else {
            return fallback.clamped()
        }
        let (prev, next, alpha) = Self.bracketKeyframes(activeFrames, at: timeFraction)
        let a = (prev.water ?? fallback).clamped()
        let b = (next.water ?? fallback).clamped()
        if alpha <= 1e-6 { return a }
        if alpha >= 1.0 - 1e-6 { return b }
        return Self.interpolateWater(a, b, t: alpha)
    }

    /// Evaluates both sky (for `previewTrack`, falling back to `.sky1`) and water
    /// at `timeFraction` for live local viewport preview.
    func evaluate(
        at timeFraction: Float,
        previewTrack: EepDayCycleTrack = .sky1,
        fallbackSky: EepSkyParameters = .default,
        fallbackWater: EepWaterParameters = .default
    ) -> (sky: EepSkyParameters, water: EepWaterParameters) {
        (
            sky: evaluateSky(at: timeFraction, track: previewTrack, fallback: fallbackSky),
            water: evaluateWater(at: timeFraction, fallback: fallbackWater)
        )
    }

    private static func bracketKeyframes(
        _ sortedFrames: [EepDayCycleKeyframe],
        at rawTime: Float
    ) -> (prev: EepDayCycleKeyframe, next: EepDayCycleKeyframe, alpha: Float) {
        let t = EepRanges.clamp(rawTime, to: EepRanges.unit)
        guard sortedFrames.count > 1, let first = sortedFrames.first, let last = sortedFrames.last else {
            let single = sortedFrames[0]
            return (single, single, 0.0)
        }
        if t <= first.timeFraction || t >= last.timeFraction {
            let wrapSpan = (1.0 - last.timeFraction) + first.timeFraction
            if wrapSpan <= 1e-6 {
                return (last, first, 0.0)
            }
            let elapsed = (t >= last.timeFraction)
                ? (t - last.timeFraction)
                : ((1.0 - last.timeFraction) + t)
            return (last, first, EepRanges.clamp(elapsed / wrapSpan, to: EepRanges.unit))
        }
        var lowerIndex = 0
        for idx in 0 ..< (sortedFrames.count - 1) where sortedFrames[idx].timeFraction <= t {
            lowerIndex = idx
        }
        let prev = sortedFrames[lowerIndex]
        let next = sortedFrames[lowerIndex + 1]
        let span = next.timeFraction - prev.timeFraction
        let alpha = (span <= 1e-6) ? 0.0 : EepRanges.clamp((t - prev.timeFraction) / span, to: EepRanges.unit)
        return (prev, next, alpha)
    }

    private static func lerp(_ a: Float, _ b: Float, t: Float) -> Float {
        a + (b - a) * t
    }

    private static func lerpAngleDegrees(_ a: Float, _ b: Float, t: Float) -> Float {
        var delta = (b - a).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta < -180.0 { delta += 360.0 }
        var result = (a + delta * t).truncatingRemainder(dividingBy: 360.0)
        if result < 0.0 { result += 360.0 }
        return result
    }

    private static func interpolateSky(
        _ a: EepSkyParameters,
        _ b: EepSkyParameters,
        t: Float
    ) -> EepSkyParameters {
        EepSkyParameters(
            sunAzimuth: lerpAngleDegrees(a.sunAzimuth, b.sunAzimuth, t: t),
            sunElevation: lerp(a.sunElevation, b.sunElevation, t: t),
            sunlightR: lerp(a.sunlightR, b.sunlightR, t: t),
            sunlightG: lerp(a.sunlightG, b.sunlightG, t: t),
            sunlightB: lerp(a.sunlightB, b.sunlightB, t: t),
            ambientLevel: lerp(a.ambientLevel, b.ambientLevel, t: t),
            blueHorizonR: lerp(a.blueHorizonR, b.blueHorizonR, t: t),
            blueHorizonG: lerp(a.blueHorizonG, b.blueHorizonG, t: t),
            blueHorizonB: lerp(a.blueHorizonB, b.blueHorizonB, t: t),
            hazeHorizon: lerp(a.hazeHorizon, b.hazeHorizon, t: t),
            hazeDensity: lerp(a.hazeDensity, b.hazeDensity, t: t),
            cloudShadow: lerp(a.cloudShadow, b.cloudShadow, t: t),
            cloudScale: lerp(a.cloudScale, b.cloudScale, t: t),
            starBrightness: lerp(a.starBrightness, b.starBrightness, t: t),
            moonBrightness: lerp(a.moonBrightness, b.moonBrightness, t: t),
            gamma: lerp(a.gamma, b.gamma, t: t),
            probeAmbiance: lerp(a.probeAmbiance, b.probeAmbiance, t: t)
        ).clamped()
    }

    private static func interpolateWater(
        _ a: EepWaterParameters,
        _ b: EepWaterParameters,
        t: Float
    ) -> EepWaterParameters {
        EepWaterParameters(
            fogR: lerp(a.fogR, b.fogR, t: t),
            fogG: lerp(a.fogG, b.fogG, t: t),
            fogB: lerp(a.fogB, b.fogB, t: t),
            waterFogDensity: lerp(a.waterFogDensity, b.waterFogDensity, t: t),
            underwaterFogMod: lerp(a.underwaterFogMod, b.underwaterFogMod, t: t),
            fresnelScale: lerp(a.fresnelScale, b.fresnelScale, t: t),
            fresnelOffset: lerp(a.fresnelOffset, b.fresnelOffset, t: t),
            blurMultiplier: lerp(a.blurMultiplier, b.blurMultiplier, t: t),
            waveSpeed: lerp(a.waveSpeed, b.waveSpeed, t: t)
        ).clamped()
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

// MARK: - Local EEP Preset Persistence

/// Errors surfaced when persisting or managing local EEP presets.
enum EepPresetStoreError: LocalizedError, Equatable, Sendable {
    case noActiveAccount
    case presetNotFound
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .noActiveAccount:
            return "Sign in to save environment presets locally."
        case .presetNotFound:
            return "The selected preset could not be found."
        case .encodingFailed:
            return "Could not prepare preset data for local storage."
        }
    }
}

/// Errors surfaced when dispatching live EEP grid writes or inventory asset uploads.
enum EepGridWriteError: LocalizedError, Equatable, Sendable {
    case notConnected
    case missingParcel
    case unsupportedOnBuild(EepGridApplyScope)
    case assetUploadUnavailable
    case missingInventoryFolder
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Not connected to grid."
        case .missingParcel:
            return "No active parcel selected for EEP apply."
        case .unsupportedOnBuild(let scope):
            let scopeLabel = (scope == .parcel) ? "Parcel" : "Region"
            return "\(scopeLabel) apply is unavailable on this linkpoint-base build."
        case .assetUploadUnavailable:
            return "EEP inventory asset upload is unavailable on this linkpoint-base build."
        case .missingInventoryFolder:
            return "No target inventory folder available for EEP settings upload."
        case .rejected(let message):
            return message
        }
    }
}

/// Persisted local EEP preset record for Sky, Water, or Day Cycle tuning.
struct EepPresetRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var target: EepSaveAssetTarget
    var sky: EepSkyParameters
    var water: EepWaterParameters
    var useFourPhaseCycle: Bool
    var dayLengthHours: Float
    var timeOfDayFraction: Float
    var updatedAtEpochSeconds: Double
    /// Multi-track day cycle data (version 2 catalog). `nil` for legacy version 1 records.
    var dayCycle: EepDayCycleState?

    init(
        id: String = UUID().uuidString,
        name: String,
        target: EepSaveAssetTarget,
        sky: EepSkyParameters,
        water: EepWaterParameters,
        useFourPhaseCycle: Bool,
        dayLengthHours: Float,
        timeOfDayFraction: Float,
        updatedAtEpochSeconds: Double = Date().timeIntervalSince1970,
        dayCycle: EepDayCycleState? = nil
    ) {
        self.id = id
        self.name = name
        self.target = target
        self.sky = sky
        self.water = water
        self.useFourPhaseCycle = useFourPhaseCycle
        self.dayLengthHours = dayLengthHours
        self.timeOfDayFraction = timeOfDayFraction
        self.updatedAtEpochSeconds = updatedAtEpochSeconds
        self.dayCycle = dayCycle
    }

    /// Returns a copy with all numeric values clamped to canonical studio bounds
    /// and the preset name normalized to a non-empty 63-character maximum.
    func clamped() -> EepPresetRecord {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty
            ? "Linkpoint EEP"
            : String(trimmedName.prefix(EepRanges.maxAssetNameLength))
        let resolvedHours = dayLengthHours.isFinite && dayLengthHours > 0
            ? EepRanges.clamp(dayLengthHours, to: EepRanges.dayLengthHours)
            : EepRanges.defaultDayLengthHours
        return EepPresetRecord(
            id: id.isEmpty ? UUID().uuidString : id,
            name: resolvedName,
            target: target,
            sky: sky.clamped(),
            water: water.clamped(),
            useFourPhaseCycle: useFourPhaseCycle,
            dayLengthHours: resolvedHours,
            timeOfDayFraction: EepRanges.clamp(timeOfDayFraction, to: EepRanges.unit),
            updatedAtEpochSeconds: updatedAtEpochSeconds.isFinite ? updatedAtEpochSeconds : 0,
            dayCycle: dayCycle?.clamped()
        )
    }

    /// Captures a clamped preset record from the active `EepDraftState`.
    static func fromDraft(
        _ draft: EepDraftState,
        id: String = UUID().uuidString,
        updatedAtEpochSeconds: Double = Date().timeIntervalSince1970
    ) -> EepPresetRecord {
        EepPresetRecord(
            id: id,
            name: draft.assetName,
            target: draft.saveTarget,
            sky: draft.buildSky(),
            water: draft.buildWater(),
            useFourPhaseCycle: draft.useFourPhaseCycle,
            dayLengthHours: draft.dayLengthHours,
            timeOfDayFraction: draft.timeOfDayFraction,
            updatedAtEpochSeconds: updatedAtEpochSeconds,
            dayCycle: draft.saveTarget == .dayCycle ? draft.dayCycle.clamped() : nil
        ).clamped()
    }
}

private struct EepPresetCatalogEnvelope: Codable {
    static let currentVersion = 2

    var version: Int = EepPresetCatalogEnvelope.currentVersion
    var presets: [EepPresetRecord]
}

/// Per-account atomic JSON store for local EEP presets under
/// `Application Support/linkpoint/eep-presets/<grid>_<name>/eep-presets.json`.
struct EepPresetStore {
    static let category = "eep-presets"
    static let fileName = "eep-presets.json"

    private let fileStore: AccountFileStore

    init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileStore = AccountFileStore(
            category: Self.category,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    /// Loads saved presets for the given account. Returns `[]` when no file
    /// exists or when the stored JSON is corrupt, clamping all loaded values.
    func load(gridKey: String, name: String) -> [EepPresetRecord] {
        guard let data = fileStore.loadData(
            fileName: Self.fileName,
            gridKey: gridKey,
            name: name
        ) else {
            return []
        }
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(EepPresetCatalogEnvelope.self, from: data) {
            return envelope.presets.map { $0.clamped() }
        }
        if let legacyArray = try? decoder.decode([EepPresetRecord].self, from: data) {
            return legacyArray.map { $0.clamped() }
        }
        return []
    }

    /// Atomically writes the full preset catalog for the given account as UTF-8 JSON
    /// using the version 2 multi-track catalog envelope.
    func save(_ presets: [EepPresetRecord], gridKey: String, name: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let envelope = EepPresetCatalogEnvelope(
            version: EepPresetCatalogEnvelope.currentVersion,
            presets: presets.map { $0.clamped() }
        )
        let data = try encoder.encode(envelope)
        guard let json = String(data: data, encoding: .utf8) else {
            throw EepPresetStoreError.encodingFailed
        }
        try fileStore.saveStringThrowing(
            json,
            fileName: Self.fileName,
            gridKey: gridKey,
            name: name
        )
    }

    /// Inserts or replaces a preset (matching by `id` or case-insensitive name + target),
    /// writes the updated list atomically, and returns the persisted catalog.
    @discardableResult
    func upsert(
        _ record: EepPresetRecord,
        existing: [EepPresetRecord]? = nil,
        gridKey: String,
        name: String
    ) throws -> [EepPresetRecord] {
        let clampedRecord = record.clamped()
        var current = existing ?? load(gridKey: gridKey, name: name)
        if let index = current.firstIndex(where: {
            $0.id == clampedRecord.id
                || ($0.target == clampedRecord.target
                    && $0.name.caseInsensitiveCompare(clampedRecord.name) == .orderedSame)
        }) {
            let preservedId = current[index].id
            var replacement = clampedRecord
            replacement.id = preservedId
            current[index] = replacement
        } else {
            current.append(clampedRecord)
        }
        current.sort { lhs, rhs in
            if lhs.updatedAtEpochSeconds != rhs.updatedAtEpochSeconds {
                return lhs.updatedAtEpochSeconds > rhs.updatedAtEpochSeconds
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        try save(current, gridKey: gridKey, name: name)
        return current
    }

    /// Deletes a preset by `id`, writes the updated list atomically, and returns
    /// the persisted catalog.
    @discardableResult
    func delete(
        id: String,
        existing: [EepPresetRecord]? = nil,
        gridKey: String,
        name: String
    ) throws -> [EepPresetRecord] {
        var current = existing ?? load(gridKey: gridKey, name: name)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            throw EepPresetStoreError.presetNotFound
        }
        current.remove(at: index)
        try save(current, gridKey: gridKey, name: name)
        return current
    }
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
    var dayCycle: EepDayCycleState
    var selectedDayCycleTrack: EepDayCycleTrack
    var selectedKeyframeId: String?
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
        let initialDayCycle = EepDayCycleState.singleFrame(sky: sky, water: water)
        let initialKeyframeId = initialDayCycle.keyframes(for: .sky1).first?.id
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
            dayCycle: initialDayCycle,
            selectedDayCycleTrack: .sky1,
            selectedKeyframeId: initialKeyframeId,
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
            || dayCycle != base.dayCycle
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

    /// Clamped sky parameters for grid writes (alias of `buildSky()`).
    func clampedSky() -> EepSkyParameters { buildSky() }

    /// Clamped water parameters for grid writes (alias of `buildWater()`).
    func clampedWater() -> EepWaterParameters { buildWater() }

    /// Asset name for inventory saves, falling back when blank.
    var resolvedAssetName: String {
        let trimmed = assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Linkpoint EEP" : trimmed
    }

    func buildPreviewPayload() -> EepLocalPreviewPayload {
        let clampedFraction = EepRanges.clamp(timeOfDayFraction, to: EepRanges.unit)
        let previewSky: EepSkyParameters
        let previewWater: EepWaterParameters
        if useFourPhaseCycle {
            let evaluated = dayCycle.evaluate(
                at: clampedFraction,
                previewTrack: selectedDayCycleTrack,
                fallbackSky: buildSky(),
                fallbackWater: buildWater()
            )
            previewSky = evaluated.sky
            previewWater = evaluated.water
        } else {
            previewSky = buildSky()
            previewWater = buildWater()
        }
        return EepLocalPreviewPayload(
            sky: previewSky,
            water: previewWater,
            useFourPhaseCycle: useFourPhaseCycle,
            dayLengthSeconds: dayLengthSeconds,
            timeOfDayFraction: Double(clampedFraction),
            assetName: assetName.isEmpty ? "Linkpoint EEP" : assetName
        )
    }

    /// Returns a normalized five-track day cycle suitable for canonical LLSD
    /// serialization, guaranteeing at least one Water and Sky 1 frame if all
    /// tracks were cleared.
    func resolvedDayCycleForSerialization() -> EepDayCycleState {
        let clamped = dayCycle.clamped()
        if clamped.totalFrameCount > 0 {
            return clamped
        }
        return EepDayCycleState.singleFrame(
            sky: clampedSky(),
            water: clampedWater()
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

    /// Applies a saved local preset onto the active draft according to its target
    /// (`.sky`, `.water`, or `.dayCycle`), clamping all applied values.
    mutating func applyPreset(_ preset: EepPresetRecord) {
        let clamped = preset.clamped()
        switch clamped.target {
        case .sky:
            applySkyParameters(clamped.sky)
        case .water:
            applyWaterParameters(clamped.water)
        case .dayCycle:
            applySkyParameters(clamped.sky)
            applyWaterParameters(clamped.water)
            useFourPhaseCycle = clamped.useFourPhaseCycle
            dayLengthHours = clamped.dayLengthHours
            timeOfDayFraction = clamped.timeOfDayFraction
            if let multiTrack = clamped.dayCycle {
                dayCycle = multiTrack.clamped()
                let evaluated = dayCycle.evaluate(
                    at: timeOfDayFraction,
                    previewTrack: selectedDayCycleTrack,
                    fallbackSky: clamped.sky,
                    fallbackWater: clamped.water
                )
                applySkyParameters(evaluated.sky)
                applyWaterParameters(evaluated.water)
            } else {
                // Version 1 single-frame preset migration without data loss.
                dayCycle = EepDayCycleState.singleFrame(
                    sky: clamped.sky,
                    water: clamped.water
                )
            }
            selectedKeyframeId = dayCycle.keyframes(for: selectedDayCycleTrack).first?.id
        }
        setAssetName(clamped.name)
        saveTarget = clamped.target
    }

    /// Syncs the currently selected keyframe (if any) with the active flat Sky or
    /// Water slider values when editing in Day Cycle mode.
    mutating func syncSelectedKeyframeFromSliders(for tab: EepEditorTab) {
        guard useFourPhaseCycle, let keyframeId = selectedKeyframeId else { return }
        switch tab {
        case .sky where selectedDayCycleTrack.isSky:
            dayCycle.updateKeyframe(id: keyframeId, on: selectedDayCycleTrack, sky: buildSky())
        case .water where selectedDayCycleTrack.isWater:
            dayCycle.updateKeyframe(id: keyframeId, on: selectedDayCycleTrack, water: buildWater())
        default:
            break
        }
    }

    private mutating func applySkyParameters(_ sky: EepSkyParameters) {
        sunAzimuth = sky.sunAzimuth
        sunElevation = sky.sunElevation
        sunlightR = sky.sunlightR
        sunlightG = sky.sunlightG
        sunlightB = sky.sunlightB
        ambientLevel = sky.ambientLevel
        blueHorizonR = sky.blueHorizonR
        blueHorizonG = sky.blueHorizonG
        blueHorizonB = sky.blueHorizonB
        hazeHorizon = sky.hazeHorizon
        hazeDensity = sky.hazeDensity
        cloudShadow = sky.cloudShadow
        cloudScale = sky.cloudScale
        starBrightness = sky.starBrightness
        moonBrightness = sky.moonBrightness
        gamma = sky.gamma
        probeAmbiance = sky.probeAmbiance
    }

    private mutating func applyWaterParameters(_ water: EepWaterParameters) {
        fogR = water.fogR
        fogG = water.fogG
        fogB = water.fogB
        waterFogDensity = water.waterFogDensity
        underwaterFogMod = water.underwaterFogMod
        fresnelScale = water.fresnelScale
        fresnelOffset = water.fresnelOffset
        blurMultiplier = water.blurMultiplier
        waveSpeed = water.waveSpeed
    }

    /// Formats a 0...1 day-cycle fraction as 24-hour `"HH:MM"`.
    static func formatCycleHour(_ fraction: Float) -> String {
        let clamped = EepRanges.clamp(fraction, to: EepRanges.unit)
        let totalMinutes = Int((clamped * 24.0 * 60.0).rounded()) % (24 * 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%02d:%02d", hours, minutes)
    }

    /// Builds a Second Life `ExtEnvironment` LLSD XML payload representing
    /// this draft's sky, water, and day-cycle parameters for grid writes or
    /// `.settings` inventory asset uploads.
    ///
    /// When Day Cycle mode (`useFourPhaseCycle`) is active, emits canonical
    /// Second Life `tracks` arrays (5 tracks: Water + Sky 1..4) and `frames`
    /// maps so `EepSettingsPolicy.classify` validates the asset as `.dayCycle`.
    func toExtEnvironmentLlsdXml(scope: EepGridApplyScope = .parcel) -> String {
        let escapedName = LlsdXmlCodec.xmlEscape(resolvedAssetName)
        let dayLengthSec = Int((EepRanges.clamp(dayLengthHours, to: EepRanges.dayLengthHours) * 3600.0).rounded())
        let dayOffsetSec = Int((Double(EepRanges.clamp(timeOfDayFraction, to: EepRanges.unit)) * Double(dayLengthSec)).rounded())
        if useFourPhaseCycle {
            let cycle = resolvedDayCycleForSerialization()
            let tracksXml = Self.encodeTracksLlsdXml(cycle)
            let framesXml = Self.encodeFramesLlsdXml(cycle)
            return """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
              <key>type</key><string>daycycle</string>
              <key>name</key><string>\(escapedName)</string>
              <key>scope</key><string>\(scope.rawValue)</string>
              <key>target</key><string>\(saveTarget.rawValue)</string>
              <key>day_length</key><integer>\(dayLengthSec)</integer>
              <key>day_offset</key><integer>\(dayOffsetSec)</integer>
              <key>use_four_phase</key><boolean>true</boolean>
              <key>tracks</key>\(tracksXml)
              <key>frames</key>\(framesXml)
            </map></llsd>
            """
        }

        let sky = clampedSky()
        let water = clampedWater()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
          <key>environment</key><map>
            <key>name</key><string>\(escapedName)</string>
            <key>scope</key><string>\(scope.rawValue)</string>
            <key>target</key><string>\(saveTarget.rawValue)</string>
            <key>day_length</key><integer>\(dayLengthSec)</integer>
            <key>day_offset</key><integer>\(dayOffsetSec)</integer>
            <key>use_four_phase</key><boolean>false</boolean>
            <key>sky</key>\(Self.encodeSkyMapLlsdXml(sky, includeTypeMetadata: false))
            <key>water</key>\(Self.encodeWaterMapLlsdXml(water, includeTypeMetadata: false))
          </map>
        </map></llsd>
        """
    }

    static func encodeTracksLlsdXml(_ dayCycle: EepDayCycleState) -> String {
        var out = "<array>"
        for track in EepDayCycleTrack.allCases {
            out += "<array>"
            for frame in dayCycle.keyframes(for: track) {
                let escapedKey = LlsdXmlCodec.xmlEscape(frame.id)
                out += "<map>"
                out += "<key>key_keyframe</key><real>\(formatLlsdReal(Double(frame.timeFraction)))</real>"
                out += "<key>key_name</key><string>\(escapedKey)</string>"
                out += "</map>"
            }
            out += "</array>"
        }
        out += "</array>"
        return out
    }

    static func encodeFramesLlsdXml(_ dayCycle: EepDayCycleState) -> String {
        var out = "<map>"
        for track in EepDayCycleTrack.allCases {
            for frame in dayCycle.keyframes(for: track) {
                let escapedKey = LlsdXmlCodec.xmlEscape(frame.id)
                out += "<key>\(escapedKey)</key>"
                if track.isWater {
                    out += encodeWaterMapLlsdXml(
                        (frame.water ?? .default).clamped(),
                        name: frame.presetName,
                        includeTypeMetadata: true
                    )
                } else {
                    out += encodeSkyMapLlsdXml(
                        (frame.sky ?? .default).clamped(),
                        name: frame.presetName,
                        includeTypeMetadata: true
                    )
                }
            }
        }
        out += "</map>"
        return out
    }

    static func encodeSkyMapLlsdXml(
        _ sky: EepSkyParameters,
        name: String? = nil,
        includeTypeMetadata: Bool
    ) -> String {
        let clamped = sky.clamped()
        var out = "<map>"
        if includeTypeMetadata {
            out += "<key>type</key><string>sky</string>"
            if let name, !name.isEmpty {
                out += "<key>name</key><string>\(LlsdXmlCodec.xmlEscape(name))</string>"
            }
        }
        out += "<key>sun_azimuth</key><real>\(formatLlsdReal(Double(clamped.sunAzimuth)))</real>"
        out += "<key>sun_elevation</key><real>\(formatLlsdReal(Double(clamped.sunElevation)))</real>"
        out += "<key>sunlight_color</key><array>"
        out += "<real>\(formatLlsdReal(Double(clamped.sunlightR)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.sunlightG)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.sunlightB)))</real>"
        out += "<real>1.0</real></array>"
        out += "<key>ambient</key><array>"
        out += "<real>\(formatLlsdReal(Double(clamped.ambientLevel)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.ambientLevel)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.ambientLevel)))</real>"
        out += "<real>1.0</real></array>"
        out += "<key>blue_horizon</key><array>"
        out += "<real>\(formatLlsdReal(Double(clamped.blueHorizonR)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.blueHorizonG)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.blueHorizonB)))</real>"
        out += "<real>1.0</real></array>"
        out += "<key>haze_horizon</key><real>\(formatLlsdReal(Double(clamped.hazeHorizon)))</real>"
        out += "<key>haze_density</key><real>\(formatLlsdReal(Double(clamped.hazeDensity)))</real>"
        out += "<key>cloud_shadow</key><real>\(formatLlsdReal(Double(clamped.cloudShadow)))</real>"
        out += "<key>cloud_scale</key><real>\(formatLlsdReal(Double(clamped.cloudScale)))</real>"
        out += "<key>star_brightness</key><real>\(formatLlsdReal(Double(clamped.starBrightness)))</real>"
        out += "<key>moon_brightness</key><real>\(formatLlsdReal(Double(clamped.moonBrightness)))</real>"
        out += "<key>gamma</key><real>\(formatLlsdReal(Double(clamped.gamma)))</real>"
        out += "<key>probe_ambiance</key><real>\(formatLlsdReal(Double(clamped.probeAmbiance)))</real>"
        out += "</map>"
        return out
    }

    static func encodeWaterMapLlsdXml(
        _ water: EepWaterParameters,
        name: String? = nil,
        includeTypeMetadata: Bool
    ) -> String {
        let clamped = water.clamped()
        var out = "<map>"
        if includeTypeMetadata {
            out += "<key>type</key><string>water</string>"
            if let name, !name.isEmpty {
                out += "<key>name</key><string>\(LlsdXmlCodec.xmlEscape(name))</string>"
            }
        }
        out += "<key>water_fog_color</key><array>"
        out += "<real>\(formatLlsdReal(Double(clamped.fogR)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.fogG)))</real>"
        out += "<real>\(formatLlsdReal(Double(clamped.fogB)))</real>"
        out += "<real>1.0</real></array>"
        out += "<key>water_fog_density</key><real>\(formatLlsdReal(Double(clamped.waterFogDensity)))</real>"
        out += "<key>underwater_fog_mod</key><real>\(formatLlsdReal(Double(clamped.underwaterFogMod)))</real>"
        out += "<key>fresnel_scale</key><real>\(formatLlsdReal(Double(clamped.fresnelScale)))</real>"
        out += "<key>fresnel_offset</key><real>\(formatLlsdReal(Double(clamped.fresnelOffset)))</real>"
        out += "<key>blur_multiplier</key><real>\(formatLlsdReal(Double(clamped.blurMultiplier)))</real>"
        out += "<key>wave1_direction</key><array><real>\(formatLlsdReal(Double(clamped.waveSpeed)))</real><real>0.0</real></array>"
        out += "<key>wave2_direction</key><array><real>0.0</real><real>\(formatLlsdReal(Double(clamped.waveSpeed)))</real></array>"
        out += "</map>"
        return out
    }

    private static func formatLlsdReal(_ value: Double) -> String {
        guard value.isFinite else { return "0.0" }
        return String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

// MARK: - Session & Drawer Gating State

/// Typed localization payload for EEP session status messages.
struct EepLocalizedStatus: Equatable, Sendable {
    let key: L10nKey
    let values: [String: String]

    init(_ key: L10nKey, values: [String: String] = [:]) {
        self.key = key
        self.values = values
    }

    func localized(in locale: Locale) -> String {
        if values.isEmpty {
            return key.localized(in: locale)
        }
        return key.formatted(in: locale, values)
    }
}

/// Testable state container for the EEP Environment Studio drawer lifecycle:
/// peek/collapse, active tab, local preview dispatch, Revert, guarded
/// Parcel/Region apply confirmation, RLVa/connection gating, and disconnect reset.
struct EepEditorSessionState: Equatable, Sendable {
    var activeTab: EepEditorTab = .sky
    var isCollapsed: Bool = false
    var isWorking: Bool = false
    var statusMessage: String?
    var statusLocalization: EepLocalizedStatus?
    var errorMessage: String?
    var pendingGridApply: EepGridApplyScope?
    var draft: EepDraftState
    var hasLocalOverride: Bool = false
    var isConnected: Bool = false
    var rlvaEnabled: Bool = false
    var rlvaCanSetEnvironment: Bool = true
    var parcelLocalId: Int?
    var parcelName: String?
    var regionName: String?
    var supportsParcelGridApply: Bool = false
    var supportsRegionGridApply: Bool = false
    var supportsInventoryAssetUpload: Bool = false
    var isPlayingDayCycle: Bool = false
    var dayCycleInlineFeedback: String?

    init(
        environment: EepEnvironmentSnapshot = .fallback,
        isConnected: Bool = false,
        rlvaEnabled: Bool = false,
        rlvaCanSetEnvironment: Bool = true,
        supportsParcelGridApply: Bool = false,
        supportsRegionGridApply: Bool = false,
        supportsInventoryAssetUpload: Bool = false
    ) {
        self.draft = EepDraftState.fromEnvironment(environment)
        self.isConnected = isConnected
        self.rlvaEnabled = rlvaEnabled
        self.rlvaCanSetEnvironment = rlvaCanSetEnvironment
        self.parcelLocalId = environment.parcelLocalId
        self.parcelName = environment.parcelName
        self.regionName = environment.regionName
        self.supportsParcelGridApply = supportsParcelGridApply
        self.supportsRegionGridApply = supportsRegionGridApply
        self.supportsInventoryAssetUpload = supportsInventoryAssetUpload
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

    /// Explicit Parcel apply button enablement: requires parcel grid-write
    /// support, an active parcel ID, and an idle studio.
    var canApplyToParcel: Bool {
        supportsParcelGridApply && !isWorking && parcelLocalId != nil
    }

    /// Explicit Region apply button enablement: requires region grid-write
    /// support and an idle studio.
    var canApplyToRegion: Bool {
        supportsRegionGridApply && !isWorking
    }

    /// Computes Parcel and Region grid-apply support from `ExtEnvironment`
    /// capability availability plus `ParcelAdminGatingPolicy` parcel or estate
    /// authority.
    static func computeGridApplySupport(
        hasExtEnvironmentCapability: Bool,
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isEstateManager: Bool = false,
        isGodlike: Bool = false
    ) -> (parcel: Bool, region: Bool) {
        guard hasExtEnvironmentCapability else {
            return (parcel: false, region: false)
        }
        guard let selfId, selfId.uuidString != "00000000-0000-0000-0000-000000000000" else {
            return (parcel: false, region: false)
        }
        let regionAllowed = isGodlike
            || isEstateManager
            || (estateOwnerId != nil && estateOwnerId == selfId)
        let parcelAllowed = regionAllowed || ParcelAdminGatingPolicy.canPerform(
            .changeOptions,
            parcel: parcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike
        )
        return (parcel: parcelAllowed, region: regionAllowed)
    }

    /// Updates `supportsParcelGridApply` and `supportsRegionGridApply` from
    /// live `ExtEnvironment` capability availability and parcel/estate authority.
    mutating func updateGridApplySupport(
        hasExtEnvironmentCapability: Bool,
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isEstateManager: Bool = false,
        isGodlike: Bool = false
    ) {
        let support = Self.computeGridApplySupport(
            hasExtEnvironmentCapability: hasExtEnvironmentCapability,
            parcel: parcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isEstateManager: isEstateManager,
            isGodlike: isGodlike
        )
        supportsParcelGridApply = support.parcel
        supportsRegionGridApply = support.region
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

    /// Resolves the active status message in the given locale, falling back to
    /// any verbatim `statusMessage` when no typed localization key is set.
    func localizedStatusMessage(in locale: Locale) -> String? {
        statusLocalization?.localized(in: locale) ?? statusMessage
    }

    /// Reverts the local preview and cleanly rebuilds the draft from the given
    /// region environment snapshot.
    mutating func revert(to regionEnvironment: EepEnvironmentSnapshot) {
        hasLocalOverride = false
        isPlayingDayCycle = false
        dayCycleInlineFeedback = nil
        draft.revertToRegion(regionEnvironment)
        errorMessage = nil
        statusMessage = "Reverted to region/parcel sky"
        statusLocalization = EepLocalizedStatus(L10n.Shell.Typed.Status.eepRevertedSky)
    }

    // MARK: - Five-Track Day Cycle Editing & Transport Controls

    /// Switches the selected day cycle track and updates `selectedKeyframeId`
    /// to that track's first keyframe (if any), returning an updated live preview
    /// when Day Cycle mode is active.
    @discardableResult
    mutating func selectDayCycleTrack(_ track: EepDayCycleTrack) -> EepLocalPreviewPayload? {
        draft.selectedDayCycleTrack = track
        draft.selectedKeyframeId = draft.dayCycle.keyframes(for: track).first?.id
        dayCycleInlineFeedback = nil
        guard draft.useFourPhaseCycle else { return nil }
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Selects a specific keyframe on the active track and scrubs the playhead
    /// to its normalized position.
    @discardableResult
    mutating func selectDayCycleKeyframe(id: String) -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        guard let frame = draft.dayCycle.keyframe(id: id, on: track) else { return nil }
        draft.selectedKeyframeId = id
        draft.updateTimeOfDayFraction(frame.timeFraction)
        dayCycleInlineFeedback = nil
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Adds a keyframe on the active track at `timeFraction` (defaulting to the
    /// current `timeOfDayFraction`), enforcing `FRAME_MAX = 56` with inline feedback.
    @discardableResult
    mutating func addDayCycleKeyframe(at timeFraction: Float? = nil) -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        let position = EepRanges.clamp(timeFraction ?? draft.timeOfDayFraction, to: EepRanges.unit)
        let result = draft.dayCycle.addKeyframe(
            to: track,
            at: position,
            sky: track.isSky ? draft.dayCycle.evaluateSky(at: position, track: track, fallback: draft.buildSky()) : nil,
            water: track.isWater ? draft.dayCycle.evaluateWater(at: position, fallback: draft.buildWater()) : nil
        )
        switch result {
        case .success(let created):
            draft.useFourPhaseCycle = true
            draft.timeOfDayFraction = created.timeFraction
            draft.selectedKeyframeId = created.id
            dayCycleInlineFeedback = nil
            hasLocalOverride = true
            return draft.buildPreviewPayload()
        case .failure(let error):
            dayCycleInlineFeedback = error.localizedDescription
            return nil
        }
    }

    /// Moves a keyframe on the active track to `timeFraction` (`0.0...1.0`) and
    /// emits a live preview payload.
    @discardableResult
    mutating func moveDayCycleKeyframe(id: String, to timeFraction: Float) -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        let clamped = EepRanges.clamp(timeFraction, to: EepRanges.unit)
        guard draft.dayCycle.moveKeyframe(id: id, on: track, to: clamped) else {
            return nil
        }
        draft.selectedKeyframeId = id
        draft.useFourPhaseCycle = true
        draft.timeOfDayFraction = clamped
        dayCycleInlineFeedback = nil
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Deletes the currently selected keyframe from the active track.
    @discardableResult
    mutating func deleteSelectedDayCycleKeyframe() -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        guard let selectedId = draft.selectedKeyframeId,
              draft.dayCycle.deleteKeyframe(id: selectedId, from: track) else {
            dayCycleInlineFeedback = EepDayCycleMutationError.keyframeNotFound.localizedDescription
            return nil
        }
        draft.selectedKeyframeId = draft.dayCycle.keyframes(for: track).first?.id
        dayCycleInlineFeedback = nil
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Loads a saved Sky or Water preset onto the currently selected keyframe.
    @discardableResult
    mutating func loadPresetIntoSelectedKeyframe(_ preset: EepPresetRecord) -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        guard let selectedId = draft.selectedKeyframeId else {
            dayCycleInlineFeedback = EepDayCycleMutationError.keyframeNotFound.localizedDescription
            return nil
        }
        switch draft.dayCycle.loadPreset(preset, ontoKeyframe: selectedId, on: track) {
        case .success:
            draft.useFourPhaseCycle = true
            dayCycleInlineFeedback = nil
            hasLocalOverride = true
            return draft.buildPreviewPayload()
        case .failure(let error):
            dayCycleInlineFeedback = error.localizedDescription
            return nil
        }
    }

    /// Clones `source` sky track onto `destination` sky track, enforcing `FRAME_MAX = 56`.
    @discardableResult
    mutating func cloneDayCycleTrack(
        from source: EepDayCycleTrack,
        to destination: EepDayCycleTrack
    ) -> EepLocalPreviewPayload? {
        switch draft.dayCycle.cloneTrack(from: source, to: destination) {
        case .success:
            draft.useFourPhaseCycle = true
            if draft.selectedDayCycleTrack == destination {
                draft.selectedKeyframeId = draft.dayCycle.keyframes(for: destination).first?.id
            }
            dayCycleInlineFeedback = nil
            hasLocalOverride = true
            return draft.buildPreviewPayload()
        case .failure(let error):
            dayCycleInlineFeedback = error.localizedDescription
            return nil
        }
    }

    /// Loads a compatible preset onto the currently selected day cycle track.
    @discardableResult
    mutating func loadPresetIntoSelectedTrack(_ preset: EepPresetRecord) -> EepLocalPreviewPayload? {
        let track = draft.selectedDayCycleTrack
        switch draft.dayCycle.loadTrack(from: preset, onto: track) {
        case .success:
            draft.useFourPhaseCycle = true
            draft.selectedKeyframeId = draft.dayCycle.keyframes(for: track).first?.id
            dayCycleInlineFeedback = nil
            hasLocalOverride = true
            return draft.buildPreviewPayload()
        case .failure(let error):
            dayCycleInlineFeedback = error.localizedDescription
            return nil
        }
    }

    /// Clears all keyframes on the currently selected day cycle track.
    @discardableResult
    mutating func clearSelectedDayCycleTrack() -> EepLocalPreviewPayload {
        let track = draft.selectedDayCycleTrack
        draft.dayCycle.clearTrack(track)
        draft.selectedKeyframeId = nil
        dayCycleInlineFeedback = nil
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Toggles timeline playback on/off, activating Day Cycle mode when starting.
    @discardableResult
    mutating func toggleDayCyclePlayback() -> EepLocalPreviewPayload? {
        isPlayingDayCycle.toggle()
        guard isPlayingDayCycle else { return nil }
        draft.useFourPhaseCycle = true
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Pauses timeline playback.
    mutating func pauseDayCyclePlayback() {
        isPlayingDayCycle = false
    }

    /// Steps the timeline forward or backward by `deltaFraction` (wrapping
    /// cleanly across `0.0...1.0`) and returns the interpolated local preview.
    @discardableResult
    mutating func stepDayCycle(
        by deltaFraction: Float = EepDayCycleLimits.defaultPlaybackStepFraction
    ) -> EepLocalPreviewPayload {
        var next = (draft.timeOfDayFraction + deltaFraction).truncatingRemainder(dividingBy: 1.0)
        if next < 0.0 { next += 1.0 }
        draft.updateTimeOfDayFraction(next)
        hasLocalOverride = true
        return draft.buildPreviewPayload()
    }

    /// Applies a saved local preset to the active draft and produces the
    /// immediate local preview payload.
    @discardableResult
    mutating func applyPreset(_ preset: EepPresetRecord) -> EepLocalPreviewPayload {
        let clamped = preset.clamped()
        draft.applyPreset(clamped)
        hasLocalOverride = true
        errorMessage = nil
        statusMessage = "Applied \(clamped.target.label) preset \"\(clamped.name)\""
        statusLocalization = EepLocalizedStatus(
            L10n.Shell.Typed.Status.eepAppliedPreset,
            values: [
                "target": clamped.target.label,
                "name": clamped.name,
            ]
        )
        return draft.buildPreviewPayload()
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

    /// Transitions the studio into the in-flight grid-write state.
    mutating func beginGridApply(_ scope: EepGridApplyScope) {
        isWorking = true
        // The confirmation is consumed once the write begins;
        // `pendingGridApply` tracks an unconfirmed request only.
        pendingGridApply = nil
        errorMessage = nil
        statusMessage = (scope == .parcel)
            ? "Applying EEP to parcel..."
            : "Applying EEP to region..."
        statusLocalization = EepLocalizedStatus(
            scope == .parcel
                ? L10n.Shell.Typed.Status.eepApplyingParcel
                : L10n.Shell.Typed.Status.eepApplyingRegion
        )
    }

    /// Records a successful grid write, clearing the local override and
    /// updating the baseline snapshot.
    mutating func completeGridApply(
        scope: EepGridApplyScope,
        updatedRegionEnvironment: EepEnvironmentSnapshot
    ) {
        isWorking = false
        isPlayingDayCycle = false
        dayCycleInlineFeedback = nil
        pendingGridApply = nil
        hasLocalOverride = false
        draft = EepDraftState.fromEnvironment(
            updatedRegionEnvironment,
            assetName: draft.assetName,
            saveTarget: draft.saveTarget
        )
        errorMessage = nil
        statusMessage = (scope == .parcel) ? "Applied EEP to parcel" : "Applied EEP to region"
        statusLocalization = EepLocalizedStatus(
            scope == .parcel
                ? L10n.Shell.Typed.Status.eepAppliedParcel
                : L10n.Shell.Typed.Status.eepAppliedRegion
        )
    }

    /// Records a failed grid write while preserving the user's draft edits.
    mutating func failGridApply(scope: EepGridApplyScope, message: String?) {
        isWorking = false
        pendingGridApply = nil
        statusMessage = nil
        statusLocalization = nil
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
        isPlayingDayCycle = false
        dayCycleInlineFeedback = nil
        hasLocalOverride = false
        pendingGridApply = nil
        statusMessage = nil
        statusLocalization = nil
        errorMessage = nil
        parcelLocalId = nil
        parcelName = nil
        regionName = nil
        supportsParcelGridApply = false
        supportsRegionGridApply = false
        supportsInventoryAssetUpload = false
        draft = EepDraftState.fromEnvironment(regionEnvironment)
    }
}
