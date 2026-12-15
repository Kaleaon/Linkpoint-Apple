# Mirror cycle 520 — iOS — Android PR #387 audio focus

First landed the cycle-519 staged piece (LitBlendMaterialPolicy
+ 10 tests, staged behind Apple s1170's lock) onto ad7cb7e3 as
eb5579d1 once s1170/s1171 completed; this slice chains on it.

PR #387: merge aaf71c4159af414b2926d3260ed380963ca9763c (head
e4a6e3d5, base c4e8460f, 12 files +1189/-84), read exactly via
PAT gh.py GH_LIMIT=1000000. AppAudioFocusCoordinator arbitrates
voice (GAIN_TRANSIENT_EXCLUSIVE) vs parcel music/media (one
shared GAIN): voice priority, parcel duck 0.2, external loss
pauses without stealing back, explicit recovery on unmute/PTT,
core audioFocusSuspended mirrored into mic/PTT without
unmuting manual/moderator mutes, routing fallbacks API 31+/26-30.

iOS translation (never Android copy): one AVAudioSession per
app — voice .playAndRecord/.voiceChat + duckOthers, media
.playback/.default, interruption began/ended(shouldResume),
routeChange oldDeviceUnavailable pause (no speaker blast, new
device never auto-resumes), background needs `audio`
UIBackgroundMode or suspension. `AudioFocusPolicy` +
`AudioFocusArbiter` pure state machine + 10 XCTest + pbxproj
C520. Credited: AvAudioSessionCoordinator (save/restore,
observers), IosWebRtcVoiceEngine, IncomingVoiceCallPolicy.
Defects not copied: failed voice request leaving media ducked
forever; recovery forcing GAINED under possible transient
duck; non-owner abandon clearing active state; LOSS keeping
owner/listener armed for stray GAIN (park + explicit recovery,
stale generations dropped).

Catch-up:
- G-520-1 (pure-Swift voice audio focus wiring): **CLOSED** — `AudioFocusArbiter` and `.duckOthers` are wired in `AvAudioSessionCoordinator.swift` (requestVoice, voiceActivationDenied, endVoice, interruptionBegan/Ended, routeOldDeviceUnavailable/routeNewDeviceAvailable, explicitRecovery) and `AudioFocusPolicy.reconciledMicrophoneMuted` is wired in `SessionBridge.swift` across interruptions, route changes, mute toggle, and PTT.
- Remaining follow-up: parcel music/media stream ducking (`duckParcelStreams`/`pauseParcelStreams`) remains deferred until real parcel audio playback is backed by `linkpoint-base` (not wired to stub players); G-520-2 Appetize verdict.
