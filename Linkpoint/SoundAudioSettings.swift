// Linkpoint for iOS — pure-Swift sound settings and per-speaker gain model.
//
// Shared by `SoundSettingsView`, `VoiceMixerView`, and `SessionBridge`.
// Kept free of UIKit / AVFoundation / WebRTC imports so `LinkpointCore`
// compiles cleanly under `swift test` on Linux and macOS.

import Foundation

/// Per-speaker voice gain clamping and formatting helpers for `VoiceMixerView`.
/// Gain is applied server-side via the mixer `"ug"` gain map (0.0 = silent,
/// 1.0 = unity/100%, 2.0 = 200% boost).
enum VoiceSpeakerGain {
    static let minGain: Float = 0.0
    static let defaultGain: Float = 1.0
    static let maxGain: Float = 2.0

    static func clamp(_ value: Float) -> Float {
        guard value.isFinite else { return defaultGain }
        return min(max(value, minGain), maxGain)
    }

    static func percent(for gain: Float) -> Int {
        Int((clamp(gain) * 100.0).rounded())
    }
}

/// Master audio toggles and volume levels exposed in `SoundSettingsView`
/// (`MoreScreen.sound`) and consumed by `SessionBridge` (including
/// `earsAtCamera` for `VoiceParityPolicy.spatialFrame`).
struct SoundAudioSettings: Equatable {
    var masterMuted: Bool
    var masterVolume: Float
    var voiceVolume: Float
    var parcelStreamVolume: Float
    var earsAtCamera: Bool

    static let `default` = SoundAudioSettings(
        masterMuted: false,
        masterVolume: 1.0,
        voiceVolume: 1.0,
        parcelStreamVolume: 0.7,
        earsAtCamera: true
    )

    func clamped() -> SoundAudioSettings {
        SoundAudioSettings(
            masterMuted: masterMuted,
            masterVolume: Self.clampUnit(masterVolume, fallback: Self.default.masterVolume),
            voiceVolume: Self.clampUnit(voiceVolume, fallback: Self.default.voiceVolume),
            parcelStreamVolume: Self.clampUnit(parcelStreamVolume, fallback: Self.default.parcelStreamVolume),
            earsAtCamera: earsAtCamera
        )
    }

    static func clampUnit(_ value: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return min(max(value, 0.0), 1.0)
    }

    /// Maximum remote audio gain accepted by WebRTC `RTCAudioSource.volume` (`[0, 10]`).
    static let maxRemoteOutputGain: Double = 10.0

    /// Clamps a WebRTC remote output gain value to `[0.0, 10.0]`, falling back
    /// to unity (`1.0`) for non-finite values.
    static func clampRemoteOutputGain(_ value: Double) -> Double {
        guard value.isFinite else { return 1.0 }
        return min(max(value, 0.0), maxRemoteOutputGain)
    }

    /// Effective remote WebRTC voice output gain in `[0.0, 1.0]`.
    /// Returns `0.0` when `masterMuted` is enabled; otherwise scales
    /// `masterVolume * voiceVolume` after clamping both to `[0.0, 1.0]`.
    var effectiveVoiceOutputGain: Double {
        let safe = clamped()
        return safe.masterMuted ? 0.0 : Double(safe.masterVolume * safe.voiceVolume)
    }

    /// Whether remote WebRTC voice tracks should be enabled (`!masterMuted`).
    var remoteVoiceTracksEnabled: Bool {
        !masterMuted
    }
}

/// `UserDefaults` persistence for `SoundAudioSettings`.
enum SoundAudioSettingsStore {
    private enum Keys {
        static let masterMuted = "linkpoint.sound.masterMuted"
        static let masterVolume = "linkpoint.sound.masterVolume"
        static let voiceVolume = "linkpoint.sound.voiceVolume"
        static let parcelStreamVolume = "linkpoint.sound.parcelStreamVolume"
        static let earsAtCamera = "linkpoint.sound.earsAtCamera"
    }

    static func load(defaults: UserDefaults = .standard) -> SoundAudioSettings {
        let def = SoundAudioSettings.default
        let masterMuted = defaults.object(forKey: Keys.masterMuted) as? Bool ?? def.masterMuted
        let masterVolume = defaults.object(forKey: Keys.masterVolume) as? Float ?? def.masterVolume
        let voiceVolume = defaults.object(forKey: Keys.voiceVolume) as? Float ?? def.voiceVolume
        let parcelStreamVolume = defaults.object(forKey: Keys.parcelStreamVolume) as? Float ?? def.parcelStreamVolume
        let earsAtCamera = defaults.object(forKey: Keys.earsAtCamera) as? Bool ?? def.earsAtCamera
        return SoundAudioSettings(
            masterMuted: masterMuted,
            masterVolume: masterVolume,
            voiceVolume: voiceVolume,
            parcelStreamVolume: parcelStreamVolume,
            earsAtCamera: earsAtCamera
        ).clamped()
    }

    static func save(_ settings: SoundAudioSettings, defaults: UserDefaults = .standard) {
        let clamped = settings.clamped()
        defaults.set(clamped.masterMuted, forKey: Keys.masterMuted)
        defaults.set(clamped.masterVolume, forKey: Keys.masterVolume)
        defaults.set(clamped.voiceVolume, forKey: Keys.voiceVolume)
        defaults.set(clamped.parcelStreamVolume, forKey: Keys.parcelStreamVolume)
        defaults.set(clamped.earsAtCamera, forKey: Keys.earsAtCamera)
    }
}
