// Linkpoint for iOS — head-tracked spatial audio policy (mirror cycle 553).
//
// Translation of Android PR #568 (merge 44ab1157, head-tracked spatial
// audio via the Android 13+ Spatializer + 5.1 AudioTrack mixer) into
// iOS parameters — NOT a copy of the Android or macOS shells:
//   * Rendering target is AVAudioEnvironmentNode with the HRTFHQ
//     rendering algorithm (iOS), fed listener/source positions in
//     metres; there is no Android Spatializer or 5.1 AudioTrack.
//   * Head tracking comes from CMHeadphoneMotionManager (AirPods-class
//     headphones, iOS 14+); availability and motion authorization are
//     probe inputs supplied by the shell, never assumed here.
//   * Route changes ride the existing AvAudioSessionCoordinator
//     route-change observer (credited, not duplicated); this policy
//     only decides routing from a status snapshot.
//   * Strict iOS lifecycle: spatial voices suspend on backgrounding /
//     audio-session interruption and re-decide on foreground — the
//     shell must not keep a spatial engine running in background.
//   * Voice spatial frame stays VoiceParityPolicy.spatialFrame
//     (credited); this file covers in-world sound channels only.
// Pure Swift + Foundation so LinkpointCore compiles under SwiftPM.

import Foundation

enum HeadTrackedSpatialAudioPolicy {
    /// Persistent preference (Android `head_tracked_spatial_audio`,
    /// default on). iOS key follows the SoundAudioSettings namespace.
    static let preferenceKey = "linkpoint.sound.headTrackedSpatialAudio"
    static let preferenceDefault = true
    /// Android SpatialAudioEngine voice cap; overflow falls back to
    /// stereo, it is never dropped.
    static let maxSpatialVoices = 8
    /// Settings toggle identifier (Android `sound_head_tracked_spatial_switch`).
    static let toggleIdentifier = "sound_head_tracked_spatial_switch"

    // MARK: - Listener-local channel state (Android ChannelSpatialState)

    struct Vec3: Equatable {
        var x: Float
        var y: Float
        var z: Float
        static let zero = Vec3(x: 0, y: 0, z: 0)
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
        func sanitized() -> Vec3 { isFinite ? self : .zero }
        static func - (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
        }
        func dot(_ o: Vec3) -> Float { x * o.x + y * o.y + z * o.z }
        func cross(_ o: Vec3) -> Vec3 {
            Vec3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x)
        }
        /// Zero for degenerate/non-finite input (Android normalizedOrZero).
        func normalizedOrZero() -> Vec3 {
            guard isFinite else { return .zero }
            let len = sqrt(dot(self))
            guard len > 1e-6, len.isFinite else { return .zero }
            return Vec3(x: x / len, y: y / len, z: z / len)
        }
    }

    /// World + listener-local state for one sound channel. Right-handed
    /// listener basis: right +x, forward +y, up +z (SL Z-up world).
    /// `attenuation` is the 0...1 distance/radius gain incl. master.
    struct ChannelSpatialState: Equatable {
        var worldPosition: Vec3
        var relativeRight: Float
        var relativeForward: Float
        var relativeUp: Float
        var distanceMeters: Float
        var attenuation: Float
    }

    static func channelSpatialState(
        listenerPosition: Vec3,
        listenerForward: Vec3,
        listenerUp: Vec3,
        source: Vec3,
        distanceMeters: Float,
        attenuation: Float
    ) -> ChannelSpatialState {
        let safeSource = source.sanitized()
        let to = safeSource - listenerPosition.sanitized()
        let fwd = listenerForward.normalizedOrZero()
        let right = fwd.cross(listenerUp.sanitized()).normalizedOrZero()
        let up = right.cross(fwd).normalizedOrZero()
        return ChannelSpatialState(
            worldPosition: safeSource,
            relativeRight: finiteOrZero(to.dot(right)),
            relativeForward: finiteOrZero(to.dot(fwd)),
            relativeUp: finiteOrZero(to.dot(up)),
            distanceMeters: distanceMeters.isFinite ? max(0, distanceMeters) : 0,
            attenuation: attenuation.isFinite ? min(1, max(0, attenuation)) : 0
        )
    }

    static func finiteOrZero(_ v: Float) -> Float { v.isFinite ? v : 0 }

    // MARK: - 5.1 speaker-ring gains (multichannel routes only)

    /// Constant-power VBAP over FL/FR/FC/LFE/BL/BR, verbatim Android
    /// Spatial51Panning geometry, for iOS multichannel outputs
    /// (HDMI/AirPlay). Headphone HRTF rendering does not use these.
    enum Speaker51 {
        static let fl = 0
        static let fr = 1
        static let fc = 2
        static let lfe = 3
        static let bl = 4
        static let br = 5
        static let channelCount = 6
        static let omniGain: Float = 0.4472136 // 1/sqrt(5)
    }

    static func gains51(_ spatial: ChannelSpatialState) -> [Float] {
        var out = [Float](repeating: 0, count: Speaker51.channelCount)
        let gain = spatial.attenuation.isFinite
            ? min(1, max(0, spatial.attenuation)) : 0
        guard gain > 0 else { return out }
        let r = finiteOrZero(spatial.relativeRight)
        let f = finiteOrZero(spatial.relativeForward)
        let horiz = hypot(r, f)
        var directional = [Float](repeating: 0, count: Speaker51.channelCount)
        let deg = Float.pi / 180
        if horiz > 1e-4 {
            let theta = atan2(r, f) // 0 = front, +right, -left
            func pan(_ a: Int, _ b: Int, _ tRaw: Float) {
                let t = min(1, max(0, tRaw))
                directional[a] = cos(t * .pi / 2)
                directional[b] = sin(t * .pi / 2)
            }
            switch theta {
            case (-30 * deg)..<0:
                pan(Speaker51.fl, Speaker51.fc, (theta + 30 * deg) / (30 * deg))
            case 0..<(30 * deg):
                pan(Speaker51.fc, Speaker51.fr, theta / (30 * deg))
            case (30 * deg)..<(120 * deg):
                pan(Speaker51.fr, Speaker51.br, (theta - 30 * deg) / (90 * deg))
            case (-120 * deg)..<(-30 * deg):
                pan(Speaker51.bl, Speaker51.fl, (theta + 120 * deg) / (90 * deg))
            default:
                let wrapped = theta < 0 ? theta + 2 * .pi : theta
                pan(Speaker51.br, Speaker51.bl, (wrapped - 120 * deg) / (120 * deg))
            }
        } else {
            for ch in [Speaker51.fl, Speaker51.fr, Speaker51.fc,
                       Speaker51.bl, Speaker51.br] {
                directional[ch] = Speaker51.omniGain
            }
        }
        // Sources inside 1 m blend smoothly to omnidirectional so
        // walking through an emitter has no jump (Android rule).
        let dirWeight = min(1, max(0, horiz))
        for i in 0..<Speaker51.channelCount where i != Speaker51.lfe {
            out[i] = (directional[i] * dirWeight
                + Speaker51.omniGain * (1 - dirWeight)) * gain
        }
        return out
    }

    // MARK: - Status, routing, summary (Android SpatializerStatus)

    /// Probe snapshot supplied by the iOS shell. No field is queried
    /// here: iOS exposes no Spatializer-style system toggle to read,
    /// so head-tracker presence/authorization come from
    /// CMHeadphoneMotionManager + AVAudioSession route state.
    struct Status: Equatable {
        var osSupportsHeadTracking = false
        var headTrackerAvailable = false
        var motionAuthorized = false
        var routeIsHeadphones = false
        var userPreferenceEnabled = HeadTrackedSpatialAudioPolicy.preferenceDefault

        var isActive: Bool {
            osSupportsHeadTracking && userPreferenceEnabled
                && headTrackerAvailable && motionAuthorized
                && routeIsHeadphones
        }
    }

    enum Route: Equatable {
        case headTrackedHRTF
        case stereoFallback
    }

    static func route(for status: Status) -> Route {
        status.isActive ? .headTrackedHRTF : .stereoFallback
    }

    /// Settings summary precedence, mirroring Android SoundScreen's
    /// order, reworded for iOS (label keys + en defaults; Android's
    /// hardcoded system-settings claim is not copied — iOS cannot
    /// verify a system spatial toggle, so it is never asserted).
    enum Summary: Equatable {
        case unsupported
        case disabledHeadphonesReady
        case disabled
        case active
        case motionNotAuthorized
        case waitingForHeadphones

        var labelKey: String {
            switch self {
            case .unsupported: return "world_sound_spatial_status_unsupported"
            case .disabledHeadphonesReady:
                return "world_sound_spatial_status_disabled_earbuds_ready"
            case .disabled: return "world_sound_spatial_status_disabled"
            case .active: return "world_sound_spatial_status_active"
            case .motionNotAuthorized:
                return "world_sound_spatial_status_motion_not_authorized"
            case .waitingForHeadphones:
                return "world_sound_spatial_status_no_head_tracker"
            }
        }

        var englishDefault: String {
            switch self {
            case .unsupported:
                return "Head tracking needs iOS 14+ with supported headphones (stereo fallback active)."
            case .disabledHeadphonesReady:
                return "Off · Head-tracking headphones detected; enable for 3D HRTF."
            case .disabled:
                return "Off · Using constant-power stereo panning."
            case .active:
                return "Active · Head-tracking headphones connected (HRTF)."
            case .motionNotAuthorized:
                return "Motion access not authorized for head tracking (stereo fallback active)."
            case .waitingForHeadphones:
                return "Waiting for head-tracking headphones (stereo fallback active)."
            }
        }
    }

    static func summary(for status: Status) -> Summary {
        if !status.osSupportsHeadTracking { return .unsupported }
        if !status.userPreferenceEnabled {
            return status.headTrackerAvailable
                ? .disabledHeadphonesReady : .disabled
        }
        if status.isActive { return .active }
        if status.headTrackerAvailable && !status.motionAuthorized {
            return .motionNotAuthorized
        }
        return .waitingForHeadphones
    }

    // MARK: - Voice admission + dispatch order

    struct VoiceCandidate: Equatable {
        var channel: Int
        var attenuation: Float
    }

    /// Admits up to `maxSpatialVoices` loudest audible voices to the
    /// spatial engine; the rest stay on stereo. Deterministic:
    /// attenuation desc, channel asc on ties; silent/non-finite
    /// candidates never consume a spatial slot.
    static func admitSpatialVoices(
        _ candidates: [VoiceCandidate]
    ) -> (spatial: [Int], stereo: [Int]) {
        let audible = candidates.filter {
            $0.attenuation.isFinite && $0.attenuation > 0
        }
        let ranked = audible.sorted {
            $0.attenuation != $1.attenuation
                ? $0.attenuation > $1.attenuation
                : $0.channel < $1.channel
        }
        return (
            spatial: ranked.prefix(maxSpatialVoices).map(\.channel),
            stereo: ranked.dropFirst(maxSpatialVoices).map(\.channel)
        )
    }

    /// Per-tick backend op order (Android SoundScene): play/volume
    /// first, then spatial state, then source pose — all dispatched
    /// outside the scene lock so a spatial engine callback can never
    /// deadlock the mixer (SoundScene/AndroidSoundBackend lock rule).
    enum BackendOp: Equatable {
        case play(channel: Int)
        case volume(channel: Int)
        case spatial(channel: Int)
        case sourcePose(channel: Int)
    }

    static func tickOps(channel: Int, isNew: Bool) -> [BackendOp] {
        [isNew ? .play(channel: channel) : .volume(channel: channel),
         .spatial(channel: channel),
         .sourcePose(channel: channel)]
    }

    /// iOS lifecycle gate: spatial rendering only while foregrounded
    /// with an uninterrupted audio session; otherwise stereo state is
    /// kept and spatial re-decides from a fresh status on return.
    static func mayRenderSpatial(
        status: Status, isForeground: Bool, sessionInterrupted: Bool
    ) -> Bool {
        status.isActive && isForeground && !sessionInterrupted
    }
}
