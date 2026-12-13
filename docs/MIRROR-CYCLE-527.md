# Mirror cycle 527 — iOS leg: VoiceController mirror-job race

Origin: Android ba3b8bc1 (PR #346, shipped v2.0.0.433) —
eight mirror collectors UNDISPATCHED + session-identity
guard, cancel/join teardown. Ninth channel
audioFocusSuspended from Android head PR #387, credited
separately. Uniform semantics from cycle-526 Windows
ca28662a / Linux 0bff96e0.

Landed: `Linkpoint/VoiceControllerMirrorPolicy.swift` +
`LinkpointTests/VoiceControllerMirrorPolicyTests.swift`
(11 XCTest) + pbxproj C527 entries. Policy only;
UNVERIFIED-ON-APPLE, Appetize owed.

Semantics: 9 channels (state, failure, participants,
hasMicrophoneCapture, listenOnly, moderatorMuted,
parcelVoice, events, audioSessionSuspended — the iOS
name for audioFocusSuspended, AVAudioSession
interruption/route-loss); token+generation atomic commit
under one lock, side effects only after the gate returns;
ABA-safe (sessionId, generation) identity, generation
never wraps; teardown clears current identity before a
bounded 250 ms join, quarantine on timeout; parcelVoice
nil explicitly clears the channel URI; PttRearmGate —
touch hold-to-talk cut by teardown/suspension/scene
leaving .active/moderator mute requires full release +
fresh press, never silent rearm.

Defects not copied: no origin tests (added here),
non-volatile session / unsynchronized check-then-act,
inline UNDISPATCHED side effects, unbounded
NonCancellable join, stale collectors relying on
teardown cancel, parcelVoice nil ignored.

iOS parameters: touch single-window shell, strict
lifecycle (background/interruption cut PTT), safe areas
do not affect mirroring, base iosArm64/iosSimulatorArm64
frameworks untouched. Translated, not copied from macOS.

Catch-up: G-527-1 wire VoiceMirrorGate + PttRearmGate
into VoiceSessionCoordinator/SessionBridge live voice
path (replace ad-hoc isPushToTalkActive resets);
G-527-2 Appetize verdict on the landing head.
