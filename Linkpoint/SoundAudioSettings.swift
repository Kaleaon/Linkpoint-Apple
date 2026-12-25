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
struct SoundAudioSettings: Equatable, Sendable {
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
    var spokenReadoutEnabled: Bool
    var spokenReadoutVolume: Float
    var spokenReadoutRate: Float
    var spokenReadoutHeadsetOnly: Bool
    var spokenReadoutLocalChat: Bool
    var spokenReadoutPrivateIm: Bool
    var spokenReadoutGroupChat: Bool
    var spokenReadoutRadarAlerts: Bool
    var spokenReadoutScriptDialogs: Bool

    static let minSpokenReadoutRate: Float = 0.5
    static let maxSpokenReadoutRate: Float = 2.0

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
        parcelStreamEnabled: Bool = false,
        uiSoundsOn: Bool = true,
        uiInteractionSoundsOn: Bool = true,
        sfxVolume: Float = 1.0,
        gestureVolume: Float = 1.0,
        headTrackedSpatialAudio: Bool = HeadTrackedSpatialAudioPolicy.preferenceDefault,
        ambientVolume: Float = 0.7,
        uiVolume: Float = 0.7,
        effectsVolume: Float = 0.8,
        spokenReadoutEnabled: Bool = false,
        spokenReadoutVolume: Float = 0.85,
        spokenReadoutRate: Float = 1.0,
        spokenReadoutHeadsetOnly: Bool = true,
        spokenReadoutLocalChat: Bool = true,
        spokenReadoutPrivateIm: Bool = true,
        spokenReadoutGroupChat: Bool = false,
        spokenReadoutRadarAlerts: Bool = true,
        spokenReadoutScriptDialogs: Bool = true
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
        self.spokenReadoutEnabled = spokenReadoutEnabled
        self.spokenReadoutVolume = spokenReadoutVolume
        self.spokenReadoutRate = spokenReadoutRate
        self.spokenReadoutHeadsetOnly = spokenReadoutHeadsetOnly
        self.spokenReadoutLocalChat = spokenReadoutLocalChat
        self.spokenReadoutPrivateIm = spokenReadoutPrivateIm
        self.spokenReadoutGroupChat = spokenReadoutGroupChat
        self.spokenReadoutRadarAlerts = spokenReadoutRadarAlerts
        self.spokenReadoutScriptDialogs = spokenReadoutScriptDialogs
    }

    static let `default` = SoundAudioSettings(
        mainMuted: false,
        mainVolume: 1.0,
        voiceVolume: 1.0,
        parcelStreamVolume: 0.7,
        earsAtCamera: true,
        parcelStreamEnabled: false,
        uiSoundsOn: true,
        uiInteractionSoundsOn: true,
        sfxVolume: 1.0,
        gestureVolume: 1.0,
        headTrackedSpatialAudio: HeadTrackedSpatialAudioPolicy.preferenceDefault,
        ambientVolume: 0.7,
        uiVolume: 0.7,
        effectsVolume: 0.8,
        spokenReadoutEnabled: false,
        spokenReadoutVolume: 0.85,
        spokenReadoutRate: 1.0,
        spokenReadoutHeadsetOnly: true,
        spokenReadoutLocalChat: true,
        spokenReadoutPrivateIm: true,
        spokenReadoutGroupChat: false,
        spokenReadoutRadarAlerts: true,
        spokenReadoutScriptDialogs: true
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
            spokenReadoutEnabled: spokenReadoutEnabled,
            spokenReadoutVolume: Self.clampUnit(spokenReadoutVolume, fallback: Self.default.spokenReadoutVolume),
            spokenReadoutRate: Self.clampSpokenReadoutRate(spokenReadoutRate),
            spokenReadoutHeadsetOnly: spokenReadoutHeadsetOnly,
            spokenReadoutLocalChat: spokenReadoutLocalChat,
            spokenReadoutPrivateIm: spokenReadoutPrivateIm,
            spokenReadoutGroupChat: spokenReadoutGroupChat,
            spokenReadoutRadarAlerts: spokenReadoutRadarAlerts,
            spokenReadoutScriptDialogs: spokenReadoutScriptDialogs
        )
    }

    static func clampSpokenReadoutRate(_ value: Float) -> Float {
        guard value.isFinite else { return Self.default.spokenReadoutRate }
        return min(max(value, minSpokenReadoutRate), maxSpokenReadoutRate)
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

    /// Whether spoken readout is effectively enabled.
    var effectiveSpokenReadoutOn: Bool {
        spokenReadoutEnabled
    }

    /// Effective spoken readout volume in `[0.0, 1.0]`.
    var effectiveSpokenReadoutVolume: Float {
        let safe = clamped()
        return safe.effectiveSpokenReadoutOn ? safe.spokenReadoutVolume : 0.0
    }

    /// Effective spoken readout speech rate in `[0.5, 2.0]`.
    var effectiveSpokenReadoutRate: Float {
        Self.clampSpokenReadoutRate(spokenReadoutRate)
    }

    func isSpokenReadoutChannelEnabled(_ channel: SpokenReadoutChannel) -> Bool {
        switch channel {
        case .localChat: return spokenReadoutLocalChat
        case .privateIm: return spokenReadoutPrivateIm
        case .groupChat: return spokenReadoutGroupChat
        case .radarAlerts: return spokenReadoutRadarAlerts
        case .scriptDialogs: return spokenReadoutScriptDialogs
        }
    }

    func withSpokenReadoutChannelEnabled(
        _ channel: SpokenReadoutChannel,
        enabled: Bool
    ) -> SoundAudioSettings {
        var copy = self
        switch channel {
        case .localChat: copy.spokenReadoutLocalChat = enabled
        case .privateIm: copy.spokenReadoutPrivateIm = enabled
        case .groupChat: copy.spokenReadoutGroupChat = enabled
        case .radarAlerts: copy.spokenReadoutRadarAlerts = enabled
        case .scriptDialogs: copy.spokenReadoutScriptDialogs = enabled
        }
        return copy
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
        static let spokenReadoutEnabled = "linkpoint.sound.spokenReadoutEnabled"
        static let spokenReadoutVolume = "linkpoint.sound.spokenReadoutVolume"
        static let spokenReadoutRate = "linkpoint.sound.spokenReadoutRate"
        static let spokenReadoutHeadsetOnly = "linkpoint.sound.spokenReadoutHeadsetOnly"
        static let spokenReadoutLocalChat = "linkpoint.sound.spokenReadoutLocalChat"
        static let spokenReadoutPrivateIm = "linkpoint.sound.spokenReadoutPrivateIm"
        static let spokenReadoutGroupChat = "linkpoint.sound.spokenReadoutGroupChat"
        static let spokenReadoutRadarAlerts = "linkpoint.sound.spokenReadoutRadarAlerts"
        static let spokenReadoutScriptDialogs = "linkpoint.sound.spokenReadoutScriptDialogs"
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
        let spokenReadoutEnabled = defaults.object(forKey: Keys.spokenReadoutEnabled) as? Bool
            ?? def.spokenReadoutEnabled
        let spokenReadoutVolume = defaults.object(forKey: Keys.spokenReadoutVolume) as? Float
            ?? def.spokenReadoutVolume
        let spokenReadoutRate = defaults.object(forKey: Keys.spokenReadoutRate) as? Float
            ?? def.spokenReadoutRate
        let spokenReadoutHeadsetOnly = defaults.object(forKey: Keys.spokenReadoutHeadsetOnly) as? Bool
            ?? def.spokenReadoutHeadsetOnly
        let spokenReadoutLocalChat = defaults.object(forKey: Keys.spokenReadoutLocalChat) as? Bool
            ?? def.spokenReadoutLocalChat
        let spokenReadoutPrivateIm = defaults.object(forKey: Keys.spokenReadoutPrivateIm) as? Bool
            ?? def.spokenReadoutPrivateIm
        let spokenReadoutGroupChat = defaults.object(forKey: Keys.spokenReadoutGroupChat) as? Bool
            ?? def.spokenReadoutGroupChat
        let spokenReadoutRadarAlerts = defaults.object(forKey: Keys.spokenReadoutRadarAlerts) as? Bool
            ?? def.spokenReadoutRadarAlerts
        let spokenReadoutScriptDialogs = defaults.object(forKey: Keys.spokenReadoutScriptDialogs) as? Bool
            ?? def.spokenReadoutScriptDialogs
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
            spokenReadoutEnabled: spokenReadoutEnabled,
            spokenReadoutVolume: spokenReadoutVolume,
            spokenReadoutRate: spokenReadoutRate,
            spokenReadoutHeadsetOnly: spokenReadoutHeadsetOnly,
            spokenReadoutLocalChat: spokenReadoutLocalChat,
            spokenReadoutPrivateIm: spokenReadoutPrivateIm,
            spokenReadoutGroupChat: spokenReadoutGroupChat,
            spokenReadoutRadarAlerts: spokenReadoutRadarAlerts,
            spokenReadoutScriptDialogs: spokenReadoutScriptDialogs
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
        defaults.set(clamped.spokenReadoutEnabled, forKey: Keys.spokenReadoutEnabled)
        defaults.set(clamped.spokenReadoutVolume, forKey: Keys.spokenReadoutVolume)
        defaults.set(clamped.spokenReadoutRate, forKey: Keys.spokenReadoutRate)
        defaults.set(clamped.spokenReadoutHeadsetOnly, forKey: Keys.spokenReadoutHeadsetOnly)
        defaults.set(clamped.spokenReadoutLocalChat, forKey: Keys.spokenReadoutLocalChat)
        defaults.set(clamped.spokenReadoutPrivateIm, forKey: Keys.spokenReadoutPrivateIm)
        defaults.set(clamped.spokenReadoutGroupChat, forKey: Keys.spokenReadoutGroupChat)
        defaults.set(clamped.spokenReadoutRadarAlerts, forKey: Keys.spokenReadoutRadarAlerts)
        defaults.set(clamped.spokenReadoutScriptDialogs, forKey: Keys.spokenReadoutScriptDialogs)
    }
}

// MARK: - Live spatial mixer slider touch wrapper (mirror cycle 1065)

/// Android wave43 (`a9360ba4`, `SoundScreen.kt`
/// `LiveSpatialMixerSection`) moved the live-mixer slider's
/// `live_mixer_slider_<sourceKey>` test tag off the slider onto a
/// wrapper `Box` with `heightIn(min = 48.dp)` and centre content
/// alignment, so the row's touch height is guaranteed by the
/// wrapper even where the themed slider renders shorter. The
/// slider itself keeps `fillMaxWidth`, its own 48 dp minimum
/// height, and the content/state descriptions.
///
/// iOS translation (touch, single window): the wrapper container
/// carries the accessibility identifier and a 48 pt minimum
/// height with the slider centred in it; the inner `Slider`
/// keeps a 48 pt minimum height and owns the accessibility
/// label/value. The identifier must NOT move onto the slider,
/// and the label/value must NOT move onto the wrapper — that
/// split is the wave43 contract. 48 pt exceeds the 44 pt HIG
/// minimum, so no iOS-side reduction is applied.
enum LiveMixerSliderTouchPolicy {
    /// Wrapper minimum height (pt): Android `heightIn(min = 48.dp)`.
    static let wrapperMinHeightPt: Double = 48
    /// Inner slider minimum height (pt):
    /// Android `defaultMinSize(minHeight = 48.dp)`.
    static let sliderMinHeightPt: Double = 48

    struct Plan: Equatable {
        /// Identifier for the wrapper container only; nil when the
        /// source key is blank (Android would emit the bare
        /// `live_mixer_slider_` tag — flagged, not copied).
        let wrapperIdentifier: String?
        let wrapperMinHeightPt: Double
        let sliderMinHeightPt: Double
        /// The slider is centred vertically in the wrapper.
        let sliderCenteredInWrapper: Bool
        /// Label/value semantics live on the inner slider.
        let semanticsOnSlider: Bool
    }

    static func plan(sourceKey: String) -> Plan {
        let key = sourceKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return Plan(
            wrapperIdentifier: key.isEmpty ? nil : "live_mixer_slider_\(key)",
            wrapperMinHeightPt: wrapperMinHeightPt,
            sliderMinHeightPt: sliderMinHeightPt,
            sliderCenteredInWrapper: true,
            semanticsOnSlider: true
        )
    }
}
