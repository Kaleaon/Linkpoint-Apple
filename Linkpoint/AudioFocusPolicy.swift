// Linkpoint for iOS — audio-session arbitration policy
// (mirror cycle 520).
//
// Swift translation of Android PR #387, merge
// aaf71c4159af414b2926d3260ed380963ca9763c (head
// e4a6e3d568ec9cf22bc9b48d1e98ef17d247ebc0, base
// c4e8460f4aa1da2d3ee6bfca51ba1e86a6159d8c, 12 files
// +1189/-84), read exactly via PAT gh.py (GH_LIMIT=1000000):
// AppAudioFocusCoordinator arbitrates WebRTC voice
// (AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE) against parcel
// music/media (one shared AUDIOFOCUS_GAIN), ducking parcel
// streams to 0.2 during voice, pausing on external focus loss
// without stealing it back, explicit recovery on unmute/PTT,
// and a core audioFocusSuspended flow mirrored into
// microphoneMuted/pttActive without ever unmuting a manual or
// moderator mute.
//
// iOS parameters (translation, never Android/macOS copy):
// there is no per-stream audio focus on iOS — one
// AVAudioSession per app. Voice priority is expressed by
// switching the session to .playAndRecord/.voiceChat with
// .duckOthers (other apps duck; our own parcel streams duck
// in-app to the same 0.2), parcel media alone uses
// .playback/.default, external contention arrives as
// AVAudioSession interruption began/ended (shouldResume),
// headset unplug as routeChange .oldDeviceUnavailable, and
// strict lifecycle means background audio needs the `audio`
// UIBackgroundMode or the session suspends. Touch,
// single-window, safe areas are shell concerns; this file is
// the pure arbitration contract AvAudioSessionCoordinator
// binds to. UNVERIFIED-ON-APPLE (no Xcode; Appetize owed).
//
// Credited prior work, not duplicated: AvAudioSessionCoordinator
// (category save/restore, interruption + route observers,
// read-only mic permission), IosWebRtcVoiceEngine,
// IncomingVoiceCallPolicy, VoiceMixerAndAudioSettingsTests.
// No arbitration/duck/mute-mirror policy existed (grep 0).
//
// Android defects NOT copied: (1) a failed voice-focus request
// after abandoning media focus leaves parcel streams ducked
// forever with no re-request — here a denied voice activation
// restores media; (2) requestMediaFocusRecovery forces GAINED
// while a transient external duck may still hold — here
// recovery re-activates and only the result gains; (3) a
// non-owner abandonVoiceFocus clears the active flag while the
// owner/listener stay registered — here only the owner (or
// release) ends voice; (4) AUDIOFOCUS_LOSS keeps owner +
// listener armed for a later stray GAIN — here interruption
// without shouldResume parks suspended until explicit user
// recovery, and stale-generation callbacks are dropped.

import Foundation

/// Effective playback state for shared parcel music + media.
enum MediaAudioState: String, Equatable {
    /// Full playback permitted (volume scale 1.0).
    case gained
    /// Playback permitted ducked (voice active / external duck).
    case ducked
    /// Playback must pause (interruption / route loss / denied).
    case paused

    var volumeScale: Double {
        switch self {
        case .gained: return 1.0
        case .ducked: return AudioFocusPolicy.duckVolumeMultiplier
        case .paused: return 0.0
        }
    }
}

/// Why capture/playback is suspended, for UI + recovery routing.
enum AudioSuspensionReason: String, Equatable {
    case none
    /// AVAudioSession interruption began (call, Siri, alarm).
    case interruption
    /// Interruption ended without shouldResume: user must act.
    case interruptionNeedsRecovery
    /// Route's old device vanished (headset unplugged).
    case routeDeviceLost
    /// Session activation was denied by the system.
    case activationDenied
    /// App moved to background without an active voice call (or without audio background mode).
    case backgrounded
}

/// Side effects the shell/coordinator performs for a transition.
enum AudioFocusAction: String, Equatable {
    case activateVoiceSession // setCategory playAndRecord/voiceChat + setActive(true)
    case activateMediaSession // setCategory playback/default + setActive(true)
    case activateSpokenAudioSession // setCategory playback/spokenAudio + duckOthers + interruptSpokenAudioAndMixWithOthers
    case deactivateNotifyOthers // setActive(false, .notifyOthersOnDeactivation)
    case duckParcelStreams
    case restoreParcelStreams
    case pauseParcelStreams
    case suspendMicrophone
    case resumeMicrophone
}

/// AVAudioSession descriptor the coordinator applies verbatim.
struct AudioSessionDescriptor: Equatable {
    let category: String
    let mode: String
    let options: [String]
    /// Background continuation needs UIBackgroundModes `audio`.
    let requiresBackgroundAudioMode: Bool
}

enum AudioFocusPolicy {
    /// Parcel-stream volume while ducked (Android 0.2f exact).
    static let duckVolumeMultiplier = 0.2

    static let voiceSession = AudioSessionDescriptor(
        category: "playAndRecord", mode: "voiceChat",
        options: ["allowBluetooth", "defaultToSpeaker", "duckOthers"],
        requiresBackgroundAudioMode: true
    )
    static let mediaSession = AudioSessionDescriptor(
        category: "playback", mode: "default",
        options: ["duckOthers"],
        requiresBackgroundAudioMode: true
    )
    static let spokenAudioSession = AudioSessionDescriptor(
        category: "playback", mode: "spokenAudio",
        options: ["duckOthers", "interruptSpokenAudioAndMixWithOthers"],
        requiresBackgroundAudioMode: false
    )

    /// Mirror suspension into mic state (Android
    /// reconcileMicrophoneMutedForFocus): suspended forces mute
    /// + PTT off; clearing never unmutes listen-only, moderator,
    /// manual (open-mic), or PTT-released users.
    static func reconciledMicrophoneMuted(
        suspended: Bool,
        listenOnly: Bool,
        moderatorMuted: Bool,
        hasMicrophoneCapture: Bool,
        connected: Bool,
        pttEnabled: Bool,
        pttActive: Bool,
        openMicMuted: Bool
    ) -> Bool {
        if suspended { return true }
        if listenOnly || moderatorMuted { return true }
        if connected && !hasMicrophoneCapture { return true }
        if pttEnabled { return !pttActive }
        return openMicMuted
    }

    /// Strict-lifecycle background rule: without the `audio`
    /// background mode, backgrounding suspends capture and
    /// pauses parcel media; with it, both continue.
    static func backgroundSuspension(hasAudioBackgroundMode: Bool) -> AudioSuspensionReason {
        hasAudioBackgroundMode ? .none : .interruption
    }
}

/// Pure arbitration state machine. The coordinator feeds it
/// AVAudioSession events and performs the returned actions;
/// generation tokens drop stale async callbacks.
struct AudioFocusArbiter: Equatable {
    private(set) var voiceActive = false
    private(set) var spokenAudioActive = false
    private(set) var mediaWanted = false
    private(set) var mediaState: MediaAudioState = .gained
    private(set) var suspension: AudioSuspensionReason = .none
    private(set) var generation = 0
    private var voiceOwner: String?
    private var spokenAudioOwner: String?

    var voiceSuspended: Bool { suspension != .none && voiceActive }

    /// Voice takes priority: parcel streams duck in-app and the
    /// session switches to voiceChat; preempts any active spoken
    /// readout; never fight an external interruption — park
    /// suspended instead.
    mutating func requestVoice(owner: String) -> [AudioFocusAction] {
        generation += 1
        voiceOwner = owner
        voiceActive = true
        spokenAudioOwner = nil
        spokenAudioActive = false
        if suspension == .interruption || suspension == .interruptionNeedsRecovery {
            mediaState = mediaWanted ? .paused : mediaState
            return [.suspendMicrophone]
        }
        suspension = .none
        if mediaWanted { mediaState = .ducked }
        return mediaWanted
            ? [.activateVoiceSession, .duckParcelStreams]
            : [.activateVoiceSession]
    }

    /// Transient spoken-readout lane: ducks parcel media to `0.2`
    /// and external audio apps on iOS/visionOS. Denied while
    /// WebRTC voice or an external interruption/route loss holds.
    mutating func requestSpokenAudio(owner: String) -> [AudioFocusAction] {
        guard !voiceActive else { return [] }
        guard suspension == .none || suspension == .activationDenied else { return [] }
        generation += 1
        spokenAudioOwner = owner
        spokenAudioActive = true
        suspension = .none
        if mediaWanted {
            mediaState = .ducked
            return [.activateSpokenAudioSession, .duckParcelStreams]
        }
        return [.activateSpokenAudioSession]
    }

    /// Ends transient spoken readout for `owner`. Restores parcel
    /// media to `1.0` if still wanted, or deactivates session
    /// with `.notifyOthersOnDeactivation` so external apps unduck.
    mutating func endSpokenAudio(owner: String) -> [AudioFocusAction] {
        guard spokenAudioOwner == owner, spokenAudioActive else { return [] }
        generation += 1
        spokenAudioOwner = nil
        spokenAudioActive = false
        if voiceActive {
            return []
        }
        if mediaWanted {
            if suspension == .none {
                mediaState = .gained
                return [.activateMediaSession, .restoreParcelStreams]
            }
            return []
        }
        return [.deactivateNotifyOthers]
    }

    /// Voice activation denied (another call owns audio):
    /// restore parcel media instead of leaving it ducked
    /// (Android defect 1 not copied).
    mutating func voiceActivationDenied(owner: String) -> [AudioFocusAction] {
        guard voiceOwner == owner else { return [] }
        generation += 1
        voiceOwner = nil
        voiceActive = false
        suspension = .activationDenied
        if mediaWanted {
            mediaState = .gained
            return [.activateMediaSession, .restoreParcelStreams]
        }
        return [.deactivateNotifyOthers]
    }

    /// Only the owner ends voice (Android defect 3 not copied).
    /// Normal end restores parcel media; external loss parks it
    /// paused so we never steal audio back.
    mutating func endVoice(owner: String, externalLoss: Bool) -> [AudioFocusAction] {
        guard voiceOwner == owner, voiceActive else { return [] }
        generation += 1
        voiceOwner = nil
        voiceActive = false
        if externalLoss {
            suspension = .interruptionNeedsRecovery
            if mediaWanted {
                mediaState = .paused
                return [.pauseParcelStreams]
            }
            return []
        }
        suspension = .none
        if mediaWanted {
            mediaState = .gained
            return [.activateMediaSession, .restoreParcelStreams]
        }
        return [.deactivateNotifyOthers]
    }

    /// Shared parcel music+media want flag: one session, both
    /// streams; while voice or spoken readout is active they stay
    /// ducked and no media session is requested.
    mutating func setMediaWanted(_ wanted: Bool) -> [AudioFocusAction] {
        mediaWanted = wanted
        if !wanted {
            mediaState = .gained
            return (voiceActive || spokenAudioActive) ? [] : [.deactivateNotifyOthers]
        }
        if (voiceActive || spokenAudioActive) && suspension == .none {
            mediaState = .ducked
            return [.duckParcelStreams]
        }
        if suspension != .none {
            mediaState = .paused
            return [.pauseParcelStreams]
        }
        mediaState = .gained
        return [.activateMediaSession, .restoreParcelStreams]
    }

    /// Interruption began: suspend mic, clear spoken readout, pause parcel media.
    mutating func interruptionBegan() -> [AudioFocusAction] {
        generation += 1
        suspension = .interruption
        spokenAudioOwner = nil
        spokenAudioActive = false
        var actions: [AudioFocusAction] = []
        if voiceActive { actions.append(.suspendMicrophone) }
        if mediaWanted {
            mediaState = .paused
            actions.append(.pauseParcelStreams)
        }
        return actions
    }

    /// Interruption ended: shouldResume reactivates (voice
    /// ducking restored); without it, park until the user
    /// explicitly recovers (Android defect 4 not copied).
    mutating func interruptionEnded(shouldResume: Bool) -> [AudioFocusAction] {
        guard suspension == .interruption else { return [] }
        generation += 1
        if !shouldResume {
            suspension = .interruptionNeedsRecovery
            return []
        }
        suspension = .none
        if voiceActive {
            mediaState = mediaWanted ? .ducked : mediaState
            return mediaWanted
                ? [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams]
                : [.activateVoiceSession, .resumeMicrophone]
        }
        if mediaWanted {
            mediaState = .gained
            return [.activateMediaSession, .restoreParcelStreams]
        }
        return []
    }

    /// Headset unplugged: pause rather than blast the speaker;
    /// a new device arriving never auto-resumes or steals.
    mutating func routeOldDeviceUnavailable() -> [AudioFocusAction] {
        generation += 1
        spokenAudioOwner = nil
        spokenAudioActive = false
        if suspension == .none { suspension = .routeDeviceLost }
        var actions: [AudioFocusAction] = []
        if voiceActive { actions.append(.suspendMicrophone) }
        if mediaWanted {
            mediaState = .paused
            actions.append(.pauseParcelStreams)
        }
        return actions
    }

    mutating func routeNewDeviceAvailable() -> [AudioFocusAction] {
        []
    }

    /// App entered `.background`: driven by `AudioFocusPolicy.backgroundSuspension(hasAudioBackgroundMode:)`.
    /// When an active voice call holds `UIBackgroundModes` `audio`, voice stays alive while
    /// parcel media pauses so only the active voice call uses background audio.
    /// Otherwise, both capture (if any) and parcel media suspend and `AVAudioSession`
    /// deactivates with `.notifyOthersOnDeactivation`.
    mutating func enterBackground(hasAudioBackgroundMode: Bool) -> [AudioFocusAction] {
        if voiceActive {
            let bgReason = AudioFocusPolicy.backgroundSuspension(
                hasAudioBackgroundMode: hasAudioBackgroundMode
            )
            if bgReason == .none {
                if mediaWanted {
                    generation += 1
                    mediaState = .paused
                    return [.pauseParcelStreams]
                }
                return []
            }
            generation += 1
            if suspension == .none {
                suspension = .backgrounded
            }
            var actions: [AudioFocusAction] = [.suspendMicrophone]
            if mediaWanted {
                mediaState = .paused
                actions.append(.pauseParcelStreams)
            }
            actions.append(.deactivateNotifyOthers)
            return actions
        }

        generation += 1
        let hadSpokenAudio = spokenAudioActive
        spokenAudioOwner = nil
        spokenAudioActive = false
        if suspension == .none {
            suspension = .backgrounded
        }
        if mediaWanted {
            mediaState = .paused
            return [.pauseParcelStreams, .deactivateNotifyOthers]
        }
        return hadSpokenAudio ? [.deactivateNotifyOthers] : []
    }

    /// App returned to `.active`: clears background suspension and resumes
    /// parcel media if wanted and no external interruption holds.
    mutating func returnToForeground() -> [AudioFocusAction] {
        if suspension == .backgrounded {
            generation += 1
            suspension = .none
            if voiceActive {
                mediaState = mediaWanted ? .ducked : mediaState
                return mediaWanted
                    ? [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams]
                    : [.activateVoiceSession, .resumeMicrophone]
            }
            if mediaWanted {
                mediaState = .gained
                return [.activateMediaSession, .restoreParcelStreams]
            }
            return []
        }

        if suspension == .none && voiceActive && mediaWanted && mediaState == .paused {
            generation += 1
            mediaState = .ducked
            return [.duckParcelStreams]
        }

        return []
    }

    /// Explicit user recovery (unmute tap, PTT press, Play
    /// Media): re-activate and let the result decide — never
    /// force gained while contention may hold (defect 2).
    mutating func explicitRecovery() -> [AudioFocusAction] {
        guard suspension == .interruptionNeedsRecovery
            || suspension == .routeDeviceLost
            || suspension == .activationDenied
            || suspension == .backgrounded else { return [] }
        generation += 1
        suspension = .none
        if voiceActive {
            mediaState = mediaWanted ? .ducked : mediaState
            return mediaWanted
                ? [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams]
                : [.activateVoiceSession, .resumeMicrophone]
        }
        if mediaWanted {
            mediaState = .gained
            return [.activateMediaSession, .restoreParcelStreams]
        }
        return []
    }

    /// Drop callbacks from a superseded generation.
    func acceptsCallback(generation callbackGeneration: Int) -> Bool {
        callbackGeneration == generation
    }

    /// Full teardown; idempotent.
    mutating func release() -> [AudioFocusAction] {
        let wasActive = voiceActive || spokenAudioActive || mediaWanted
        generation += 1
        voiceOwner = nil
        voiceActive = false
        spokenAudioOwner = nil
        spokenAudioActive = false
        mediaWanted = false
        mediaState = .gained
        suspension = .none
        return wasActive ? [.deactivateNotifyOthers] : []
    }
}
