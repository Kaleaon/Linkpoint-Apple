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
    var mainMuted: Bool
    var mainVolume: Float
    var voiceVolume: Float
    var parcelStreamVolume: Float
    var sfxVolume: Float
    var ambientVolume: Float
    var gestureVolume: Float
    var uiVolume: Float
    var effectsVolume: Float
    var earsAtCamera: Bool
    var parcelStreamEnabled: Bool
    var uiSoundsOn: Bool
    var uiInteractionSoundsOn: Bool
    var headTrackedSpatialAudio: Bool
    var sharedMediaEnabled: Bool
    var autoplayMedia: Bool
    var mediaFilterEnabled: Bool
    var mediaAllowedHosts: [String]
    var mediaBlockedHosts: [String]

    var headTrackedSpatialAudioEnabled: Bool {
        get { headTrackedSpatialAudio }
        set { headTrackedSpatialAudio = newValue }
    }

    init(
        mainMuted: Bool,
        mainVolume: Float,
        voiceVolume: Float,
        parcelStreamVolume: Float,
        earsAtCamera: Bool,
        parcelStreamEnabled: Bool = true,
        uiSoundsOn: Bool = true,
        uiInteractionSoundsOn: Bool = true,
        sfxVolume: Float = 1.0,
        gestureVolume: Float = 1.0,
        headTrackedSpatialAudio: Bool = HeadTrackedSpatialAudioPolicy.preferenceDefault,
        ambientVolume: Float = 0.7,
        uiVolume: Float = 0.7,
        effectsVolume: Float = 0.8,
        sharedMediaEnabled: Bool = true,
        autoplayMedia: Bool = false,
        mediaFilterEnabled: Bool = false,
        mediaAllowedHosts: [String] = [],
        mediaBlockedHosts: [String] = []
    ) {
        self.mainMuted = mainMuted
        self.mainVolume = mainVolume
        self.voiceVolume = voiceVolume
        self.parcelStreamVolume = parcelStreamVolume
        self.sfxVolume = sfxVolume
        self.ambientVolume = ambientVolume
        self.gestureVolume = gestureVolume
        self.uiVolume = uiVolume
        self.effectsVolume = effectsVolume
        self.earsAtCamera = earsAtCamera
        self.parcelStreamEnabled = parcelStreamEnabled
        self.uiSoundsOn = uiSoundsOn
        self.uiInteractionSoundsOn = uiInteractionSoundsOn
        self.headTrackedSpatialAudio = headTrackedSpatialAudio
        self.sharedMediaEnabled = sharedMediaEnabled
        self.autoplayMedia = autoplayMedia
        self.mediaFilterEnabled = mediaFilterEnabled
        self.mediaAllowedHosts = mediaAllowedHosts
        self.mediaBlockedHosts = mediaBlockedHosts
    }

    static let `default` = SoundAudioSettings(
        mainMuted: false,
        mainVolume: 1.0,
        voiceVolume: 1.0,
        parcelStreamVolume: 0.7,
        earsAtCamera: true,
        parcelStreamEnabled: true,
        uiSoundsOn: true,
        uiInteractionSoundsOn: true,
        sfxVolume: 1.0,
        gestureVolume: 1.0,
        headTrackedSpatialAudio: HeadTrackedSpatialAudioPolicy.preferenceDefault,
        ambientVolume: 0.7,
        uiVolume: 0.7,
        effectsVolume: 0.8,
        sharedMediaEnabled: true,
        autoplayMedia: false,
        mediaFilterEnabled: false,
        mediaAllowedHosts: [],
        mediaBlockedHosts: []
    )

    func clamped() -> SoundAudioSettings {
        SoundAudioSettings(
            mainMuted: mainMuted,
            mainVolume: Self.clampUnit(mainVolume, fallback: Self.default.mainVolume),
            voiceVolume: Self.clampUnit(voiceVolume, fallback: Self.default.voiceVolume),
            parcelStreamVolume: Self.clampUnit(parcelStreamVolume, fallback: Self.default.parcelStreamVolume),
            earsAtCamera: earsAtCamera,
            parcelStreamEnabled: parcelStreamEnabled,
            uiSoundsOn: uiSoundsOn,
            uiInteractionSoundsOn: uiInteractionSoundsOn,
            sfxVolume: Self.clampUnit(sfxVolume, fallback: Self.default.sfxVolume),
            gestureVolume: Self.clampUnit(gestureVolume, fallback: Self.default.gestureVolume),
            headTrackedSpatialAudio: headTrackedSpatialAudio,
            ambientVolume: Self.clampUnit(ambientVolume, fallback: Self.default.ambientVolume),
            uiVolume: Self.clampUnit(uiVolume, fallback: Self.default.uiVolume),
            effectsVolume: Self.clampUnit(effectsVolume, fallback: Self.default.effectsVolume),
            sharedMediaEnabled: sharedMediaEnabled,
            autoplayMedia: autoplayMedia,
            mediaFilterEnabled: mediaFilterEnabled,
            mediaAllowedHosts: SharedMediaHostMatcher.normalizePatterns(mediaAllowedHosts),
            mediaBlockedHosts: SharedMediaHostMatcher.normalizePatterns(mediaBlockedHosts)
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
    /// Returns `0.0` when `mainMuted` is enabled; otherwise scales
    /// `mainVolume * voiceVolume` after clamping both to `[0.0, 1.0]`.
    var effectiveVoiceOutputGain: Double {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : Double(safe.mainVolume * safe.voiceVolume)
    }

    /// Effective parcel audio stream gain in `[0.0, 1.0]`.
    /// Returns `0.0` when `mainMuted` is enabled; otherwise scales
    /// `mainVolume * parcelStreamVolume` after clamping both to `[0.0, 1.0]`.
    var effectiveParcelStreamGain: Float {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : (safe.mainVolume * safe.parcelStreamVolume)
    }

    /// Effective in-world object SFX / gesture gain in `[0.0, 1.0]`.
    /// Returns `0.0` when `mainMuted` is enabled; otherwise scales
    /// `mainVolume * sfxVolume` after clamping both to `[0.0, 1.0]`.
    var effectiveSfxGain: Float {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : (safe.mainVolume * safe.sfxVolume)
    }

    /// Effective in-world ambient channel gain in `[0.0, 1.0]`.
    var effectiveAmbientGain: Float {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : (safe.mainVolume * safe.ambientVolume)
    }

    /// Effective in-world avatar gesture sound gain in `[0.0, 1.0]`.
    var effectiveGestureGain: Float {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : (safe.mainVolume * safe.gestureVolume)
    }

    /// Effective UI channel gain in `[0.0, 1.0]`.
    /// Follows `effectiveUiOn` (master mute does not silence UI cues).
    var effectiveUiGain: Float {
        let safe = clamped()
        return safe.effectiveUiOn ? safe.uiVolume : 0.0
    }

    /// Effective in-world effects channel gain in `[0.0, 1.0]`.
    var effectiveEffectsGain: Float {
        let safe = clamped()
        return safe.mainMuted ? 0.0 : (safe.mainVolume * safe.effectsVolume)
    }

    /// Whether remote WebRTC voice tracks should be enabled (`!mainMuted`).
    var remoteVoiceTracksEnabled: Bool {
        !mainMuted
    }

    /// Whether UI sounds are effectively on. Master mute
    /// deliberately does not silence UI cues, so the mute
    /// toggle itself stays audible (Android `effectiveUiOn`,
    /// mirror cycle 667).
    var effectiveUiOn: Bool {
        uiSoundsOn
    }

    /// Whether UI interaction cues are effectively on
    /// (Android `effectiveUiInteractionOn`, mirror cycle 667).
    var effectiveUiInteractionOn: Bool {
        effectiveUiOn && uiInteractionSoundsOn
    }
}

/// `UserDefaults` persistence for `SoundAudioSettings`.
enum SoundAudioSettingsStore {
    private enum Keys {
        static let mainMuted = "linkpoint.sound.masterMuted"
        static let mainVolume = "linkpoint.sound.masterVolume"
        static let voiceVolume = "linkpoint.sound.voiceVolume"
        static let parcelStreamVolume = "linkpoint.sound.parcelStreamVolume"
        static let sfxVolume = "linkpoint.sound.sfxVolume"
        static let ambientVolume = "linkpoint.sound.ambientVolume"
        static let gestureVolume = "linkpoint.sound.gestureVolume"
        static let uiVolume = "linkpoint.sound.uiVolume"
        static let earsAtCamera = "linkpoint.sound.earsAtCamera"
        static let parcelStreamEnabled = "linkpoint.sound.parcelStreamEnabled"
        static let uiSoundsOn = "linkpoint.sound.uiSoundsOn"
        static let uiInteractionSoundsOn = "linkpoint.sound.uiInteractionSoundsOn"
        static let headTrackedSpatialAudio = HeadTrackedSpatialAudioPolicy.preferenceKey
        static let effectsVolume = "linkpoint.sound.effectsVolume"
        static let sharedMediaEnabled = "linkpoint.sound.sharedMediaEnabled"
        static let autoplayMedia = "linkpoint.sound.autoplayMedia"
        static let mediaFilterEnabled = "linkpoint.sound.mediaFilterEnabled"
        static let mediaAllowedHosts = "linkpoint.sound.mediaAllowedHosts"
        static let mediaBlockedHosts = "linkpoint.sound.mediaBlockedHosts"
    }

    static func load(defaults: UserDefaults = .standard) -> SoundAudioSettings {
        let def = SoundAudioSettings.default
        let mainMuted = defaults.object(forKey: Keys.mainMuted) as? Bool ?? def.mainMuted
        let mainVolume = defaults.object(forKey: Keys.mainVolume) as? Float ?? def.mainVolume
        let voiceVolume = defaults.object(forKey: Keys.voiceVolume) as? Float ?? def.voiceVolume
        let parcelStreamVolume = defaults.object(forKey: Keys.parcelStreamVolume) as? Float ?? def.parcelStreamVolume
        let sfxVolume = defaults.object(forKey: Keys.sfxVolume) as? Float ?? def.sfxVolume
        let ambientVolume = defaults.object(forKey: Keys.ambientVolume) as? Float ?? def.ambientVolume
        let gestureVolume = defaults.object(forKey: Keys.gestureVolume) as? Float ?? def.gestureVolume
        let uiVolume = defaults.object(forKey: Keys.uiVolume) as? Float ?? def.uiVolume
        let effectsVolume = defaults.object(forKey: Keys.effectsVolume) as? Float ?? def.effectsVolume
        let earsAtCamera = defaults.object(forKey: Keys.earsAtCamera) as? Bool ?? def.earsAtCamera
        let parcelStreamEnabled = defaults.object(forKey: Keys.parcelStreamEnabled) as? Bool ?? def.parcelStreamEnabled
        let uiSoundsOn = defaults.object(forKey: Keys.uiSoundsOn) as? Bool ?? def.uiSoundsOn
        let uiInteractionSoundsOn = defaults.object(forKey: Keys.uiInteractionSoundsOn) as? Bool ?? def.uiInteractionSoundsOn
        let headTrackedSpatialAudio = defaults.object(forKey: Keys.headTrackedSpatialAudio) as? Bool
            ?? def.headTrackedSpatialAudio
        let sharedMediaEnabled = defaults.object(forKey: Keys.sharedMediaEnabled) as? Bool
            ?? def.sharedMediaEnabled
        let autoplayMedia = defaults.object(forKey: Keys.autoplayMedia) as? Bool
            ?? def.autoplayMedia
        let mediaFilterEnabled = defaults.object(forKey: Keys.mediaFilterEnabled) as? Bool
            ?? def.mediaFilterEnabled
        let mediaAllowedHosts = defaults.stringArray(forKey: Keys.mediaAllowedHosts)
            ?? def.mediaAllowedHosts
        let mediaBlockedHosts = defaults.stringArray(forKey: Keys.mediaBlockedHosts)
            ?? def.mediaBlockedHosts
        return SoundAudioSettings(
            mainMuted: mainMuted,
            mainVolume: mainVolume,
            voiceVolume: voiceVolume,
            parcelStreamVolume: parcelStreamVolume,
            earsAtCamera: earsAtCamera,
            parcelStreamEnabled: parcelStreamEnabled,
            uiSoundsOn: uiSoundsOn,
            uiInteractionSoundsOn: uiInteractionSoundsOn,
            sfxVolume: sfxVolume,
            gestureVolume: gestureVolume,
            headTrackedSpatialAudio: headTrackedSpatialAudio,
            ambientVolume: ambientVolume,
            uiVolume: uiVolume,
            effectsVolume: effectsVolume,
            sharedMediaEnabled: sharedMediaEnabled,
            autoplayMedia: autoplayMedia,
            mediaFilterEnabled: mediaFilterEnabled,
            mediaAllowedHosts: mediaAllowedHosts,
            mediaBlockedHosts: mediaBlockedHosts
        ).clamped()
    }

    static func save(_ settings: SoundAudioSettings, defaults: UserDefaults = .standard) {
        let clamped = settings.clamped()
        defaults.set(clamped.mainMuted, forKey: Keys.mainMuted)
        defaults.set(clamped.mainVolume, forKey: Keys.mainVolume)
        defaults.set(clamped.voiceVolume, forKey: Keys.voiceVolume)
        defaults.set(clamped.parcelStreamVolume, forKey: Keys.parcelStreamVolume)
        defaults.set(clamped.sfxVolume, forKey: Keys.sfxVolume)
        defaults.set(clamped.ambientVolume, forKey: Keys.ambientVolume)
        defaults.set(clamped.gestureVolume, forKey: Keys.gestureVolume)
        defaults.set(clamped.uiVolume, forKey: Keys.uiVolume)
        defaults.set(clamped.effectsVolume, forKey: Keys.effectsVolume)
        defaults.set(clamped.earsAtCamera, forKey: Keys.earsAtCamera)
        defaults.set(clamped.parcelStreamEnabled, forKey: Keys.parcelStreamEnabled)
        defaults.set(clamped.uiSoundsOn, forKey: Keys.uiSoundsOn)
        defaults.set(clamped.uiInteractionSoundsOn, forKey: Keys.uiInteractionSoundsOn)
        defaults.set(clamped.headTrackedSpatialAudio, forKey: Keys.headTrackedSpatialAudio)
        defaults.set(clamped.sharedMediaEnabled, forKey: Keys.sharedMediaEnabled)
        defaults.set(clamped.autoplayMedia, forKey: Keys.autoplayMedia)
        defaults.set(clamped.mediaFilterEnabled, forKey: Keys.mediaFilterEnabled)
        defaults.set(clamped.mediaAllowedHosts, forKey: Keys.mediaAllowedHosts)
        defaults.set(clamped.mediaBlockedHosts, forKey: Keys.mediaBlockedHosts)
    }
}
