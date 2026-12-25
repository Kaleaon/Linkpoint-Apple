// Mirror cycle 800 (iOS): peripheral sound/voice radar tracker —
// Android 8505d3a5 ("feat(hud): add peripheral 3D HUD sound and
// voice radar ring", SoundRadar.kt), landed in the
// 45c3ab7d..d6b0eda3 merge delta. Apple 750e4b5a/71cb2cc8 were
// lint-only, so nothing there mirrors this.
//
// iOS translation, not a copy: the same bounded, decayed blip
// list drives a touch-first ring inside the safe area of the
// single-window HUD (tap a blip for its label; no hover), and
// the tracker is a value type the shell owns per session so a
// background/foreground cycle simply stops feeding it — decay
// is computed from caller-supplied timestamps, never a timer,
// respecting strict iOS background limits. Scene/pose
// projection stays with the caller (Android
// SpatialAudio.computeSourcePose); this policy owns filtering,
// muting, decay, ordering and the cap. UNVERIFIED-ON-APPLE.

import Foundation

/// Visual classification for a directional radar blip.
enum SoundRadarBlipKind: Equatable {
    case voice
    case avatarSound
    case objectSound
}

/// Listener-relative directional indicator: azimuth 0 = front,
/// +pi/2 = right, -pi/2 = left, ±pi = back; elevation +pi/2 =
/// above, -pi/2 = below; intensity normalized 0...1 after
/// attenuation and fade-out decay.
struct SoundRadarBlip: Equatable {
    let id: String
    let kind: SoundRadarBlipKind
    let azimuthRad: Float
    let elevationRad: Float
    let distanceMeters: Float
    var intensity: Float
    let label: String
    let sourceId: UUID?
}

extension SoundRadarBlip {
    /// Eight-way listener-relative direction word for the HUD
    /// ring's VoiceOver summary (azimuth 0 = front, +pi/2 = right).
    var compassDirection: String {
        let octant = Int((azimuthRad / (.pi / 4)).rounded())
        switch ((octant % 8) + 8) % 8 {
        case 0:
            return "ahead"
        case 1:
            return "ahead right"
        case 2:
            return "right"
        case 3:
            return "behind right"
        case 4:
            return "behind"
        case 5:
            return "behind left"
        case 6:
            return "left"
        default:
            return "ahead left"
        }
    }
}

/// One active spatial sound, pre-projected by the caller
/// (Android `ActiveSoundInfo` fields this policy consumes).
struct SoundRadarSource: Equatable {
    let soundId: UUID
    let objectId: UUID?
    let ownerId: UUID?
    let isAvatar: Bool
    let nonSpatial: Bool
    let looping: Bool
    let loudness: Float
    let azimuthRad: Float
    let elevationRad: Float
    let distanceMeters: Float
    let label: String
}

/// One remote voice participant, pre-projected by the caller:
/// `poseGain` is the spatial pose gain computed with
/// `SoundRadarTracker.voiceGain(level:)` as its input gain.
struct SoundRadarVoice: Equatable {
    let agentId: UUID
    let speaking: Bool
    let level: Float
    let poseGain: Float
    let azimuthRad: Float
    let elevationRad: Float
    let distanceMeters: Float
    let label: String
}

/// Merges active 3D sounds and speaking remote voices into a
/// bounded, decayed blip list (Android `SoundRadarTracker`).
struct SoundRadarTracker {
    private static let maxRadarBlips = 8
    private static let oneShotDecayMs: Int64 = 1200
    private static let loopDecayMs: Int64 = 350
    private static let voiceDecayMs: Int64 = 600
    private static let minVoiceLevel: Float = 0.25
    private static let minVisibleIntensity: Float = 0.002

    let maxBlips: Int
    let oneShotDecayMs: Int64
    let loopDecayMs: Int64
    let voiceDecayMs: Int64

    private struct TrackedEntry {
        let blip: SoundRadarBlip
        let baseIntensity: Float
        let lastSeenMs: Int64
        let decayMs: Int64
    }

    private var tracked: [String: TrackedEntry] = [:]
    private var order: [String] = []

    init(
        maxBlips: Int = SoundRadarTracker.maxRadarBlips,
        oneShotDecayMs: Int64 = SoundRadarTracker.oneShotDecayMs,
        loopDecayMs: Int64 = SoundRadarTracker.loopDecayMs,
        voiceDecayMs: Int64 = SoundRadarTracker.voiceDecayMs
    ) {
        self.maxBlips = maxBlips
        self.oneShotDecayMs = oneShotDecayMs
        self.loopDecayMs = loopDecayMs
        self.voiceDecayMs = voiceDecayMs
    }

    /// Android voice gain floor: level clamped to 0.25...1
    /// before the spatial pose computation.
    static func voiceGain(level: Float) -> Float {
        min(max(level, minVoiceLevel), 1)
    }

    mutating func clear() {
        tracked.removeAll()
        order.removeAll()
    }

    private mutating func store(_ entry: TrackedEntry) {
        if tracked[entry.blip.id] == nil {
            order.append(entry.blip.id)
        }
        tracked[entry.blip.id] = entry
    }

    mutating func update(
        nowMs: Int64,
        sources: [SoundRadarSource],
        voices: [SoundRadarVoice],
        selfId: UUID?,
        mutedIds: Set<UUID>,
        enabled: Bool
    ) -> [SoundRadarBlip] {
        if !enabled {
            clear()
            return []
        }
        var currentIds: Set<String> = []
        for info in sources {
            if info.nonSpatial {
                continue
            }
            if let objectId = info.objectId, mutedIds.contains(objectId) {
                continue
            }
            if let ownerId = info.ownerId, mutedIds.contains(ownerId) {
                continue
            }
            let intensity = min(max(info.loudness, 0), 1)
            if intensity <= Self.minVisibleIntensity {
                continue
            }
            let anchor = info.objectId ?? info.ownerId ?? info.soundId
            let key = "sound:\(anchor.uuidString.lowercased()):"
                + info.soundId.uuidString.lowercased()
            let blip = SoundRadarBlip(
                id: key,
                kind: info.isAvatar ? .avatarSound : .objectSound,
                azimuthRad: info.azimuthRad,
                elevationRad: info.elevationRad,
                distanceMeters: info.distanceMeters,
                intensity: intensity,
                label: info.label,
                sourceId: info.objectId ?? info.ownerId
            )
            store(TrackedEntry(
                blip: blip,
                baseIntensity: intensity,
                lastSeenMs: nowMs,
                decayMs: info.looping ? loopDecayMs : oneShotDecayMs
            ))
            currentIds.insert(key)
        }
        for voice in voices {
            if !voice.speaking || voice.agentId == selfId
                || mutedIds.contains(voice.agentId) {
                continue
            }
            let intensity = min(max(voice.poseGain, 0), 1)
            let blip = SoundRadarBlip(
                id: "voice:\(voice.agentId.uuidString.lowercased())",
                kind: .voice,
                azimuthRad: voice.azimuthRad,
                elevationRad: voice.elevationRad,
                distanceMeters: voice.distanceMeters,
                intensity: intensity,
                label: voice.label,
                sourceId: voice.agentId
            )
            store(TrackedEntry(
                blip: blip,
                baseIntensity: intensity,
                lastSeenMs: nowMs,
                decayMs: voiceDecayMs
            ))
            currentIds.insert(blip.id)
        }
        var results: [SoundRadarBlip] = []
        var keptOrder: [String] = []
        for key in order {
            guard let entry = tracked[key] else {
                continue
            }
            if let sourceId = entry.blip.sourceId,
               mutedIds.contains(sourceId) {
                tracked.removeValue(forKey: key)
                continue
            }
            if currentIds.contains(key) {
                results.append(entry.blip)
                keptOrder.append(key)
                continue
            }
            let elapsed = max(nowMs - entry.lastSeenMs, 0)
            if entry.decayMs <= 0 || elapsed >= entry.decayMs {
                tracked.removeValue(forKey: key)
                continue
            }
            let factor = 1 - Float(elapsed) / Float(entry.decayMs)
            let decayed = min(max(entry.baseIntensity * factor, 0), 1)
            if decayed <= Self.minVisibleIntensity {
                tracked.removeValue(forKey: key)
                continue
            }
            var blip = entry.blip
            blip.intensity = decayed
            results.append(blip)
            keptOrder.append(key)
        }
        order = keptOrder
        let sorted = results.sorted { lhs, rhs in
            if lhs.intensity != rhs.intensity {
                return lhs.intensity > rhs.intensity
            }
            return lhs.kind == .voice && rhs.kind != .voice
        }
        return Array(sorted.prefix(max(maxBlips, 1)))
    }
}

// Session 1933: radar chrome contrast floor
// (Android eee58e45). resolveArtDecoRadarColors
// and resolveSoundRadarContrastColors accepted
// highContrast but kept the 3.0:1 chrome floor;
// radar strokes now rise to the 4.5:1
// high-contrast chrome floor (Android
// WCAG_AA_TEXT, the same value as iOS
// wcagHighContrastChrome), matching
// ThemedControlStateTokens (session 1931).
// iOS had no radar colour resolver at all --
// SoundRadarPolicy was tracker-only -- so this
// is the pure policy seam; the people/sound
// radar chrome hosts still owe consuming it,
// including applying halo alpha after resolve
// (Android copies SOUND_RADAR_HALO_ALPHA onto
// the resolved halo).
enum RadarChromeContrastPolicy {
    static func chromeFloor(
        highContrast: Bool
    ) -> Double {
        highContrast
            ? ColorContrast.wcagAAText
            : ColorContrast.wcagAAChrome
    }

    /// People-radar stroke against the opaque
    /// radar surface (Android ensureMinContrast
    /// with the chrome floor).
    static func resolveStroke(
        tint: LinkpointRGB,
        surface: LinkpointRGB,
        highContrast: Bool
    ) -> LinkpointRGB {
        ColorContrast.ensureMinContrast(
            fg: tint, bg: surface,
            minRatio: chromeFloor(
                highContrast: highContrast))
    }

    /// Sound-radar dual-layer stroke: meets the
    /// floor against the guide halo composited
    /// over both black and white backdrops.
    static func resolveStrokeAgainstBoth(
        tint: LinkpointRGB,
        bg1: LinkpointRGB,
        bg2: LinkpointRGB,
        highContrast: Bool
    ) -> LinkpointRGB {
        ColorContrast.ensureMinContrastAgainstBoth(
            tint, bg1: bg1, bg2: bg2,
            minRatio: chromeFloor(
                highContrast: highContrast))
    }

    /// Reticle halo: best legible colour on the
    /// foreground, at the chrome floor. Host
    /// applies halo alpha afterwards.
    static func resolveHalo(
        foreground: LinkpointRGB,
        preferred: LinkpointRGB,
        alternate: LinkpointRGB?,
        highContrast: Bool
    ) -> LinkpointRGB {
        ColorContrast.bestOnColor(
            container: foreground,
            preferred: preferred,
            alternate: alternate,
            minRatio: chromeFloor(
                highContrast: highContrast))
    }
}

// Mirror cycle 1059 (Android 9ceb8180 wave31):
// the sound-radar overlay's outer inset is a
// FIXED 8 pt plus the caller's extra HUD pad,
// with the trailing side widened to the drawer
// clearance when that is larger. It must not be
// derived from a density-varying button-interior
// padding token, or the radar footprint changes
// with the density pack. iOS parameters:
// leading/trailing (RTL-safe, single window,
// touch HUD); the host still owns safe-area
// insets -- extraHudPad is only the additional
// HUD pad the host already resolved, and the
// drawer clearance only ever widens, never
// shrinks, the trailing inset. Garbage inputs
// (nil, non-finite, negative) count as zero.
// UNVERIFIED-ON-APPLE.
enum SoundRadarOuterInsetPolicy {
    static let fixedBasePt: Double = 8

    struct Decision: Equatable {
        let leadingInsetPt: Double
        let trailingInsetPt: Double
    }

    static func decision(
        extraHudPadPt: Double?,
        trailingDrawerClearancePt: Double?
    ) -> Decision {
        let leading = fixedBasePt
            + sanitised(extraHudPadPt)
        return Decision(
            leadingInsetPt: leading,
            trailingInsetPt: max(
                leading,
                sanitised(trailingDrawerClearancePt)))
    }

    private static func sanitised(
        _ value: Double?
    ) -> Double {
        guard let value, value.isFinite, value > 0
        else { return 0 }
        return value
    }
}
