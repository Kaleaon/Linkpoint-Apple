# Mirror cycle 482 (iOS)

Target identified exactly via GitHub API: Android PR #199
(`ci: centralize Filament matc setup and align CI, publish, and hook gates`)
is CI/tooling only — composite matc action, workflow/hook alignment, Gradle
wrapper checksum; no viewer behaviour. Verified-already in spirit by cycle
466 (Metal .filamat bundle + freshness gate); nothing to mirror. Fell
through to PR #217 as instructed.

PR #217: `feat(voice): add microphone FGS persistence and incoming call
notifications`, merge `7cb87b79`, head `cba70c3d`, 14 files +1312/-70.
Semantics: `IncomingVoiceCall` invite, 45 s ring timeout
(`IncomingCallTimedOut`), accept with inline or ChatSessionRequest-resolved
credentials joining multiagent voice, reject (`IncomingCallRejected` +
decline), clear on logout, active-call label, microphone foreground-service
guard (listen-only never claims mic; SecurityException fallback), active-call
notification with Mute/Hang Up, high-priority incoming notification with
Accept/Reject.

iOS translation (`Linkpoint/IncomingVoiceCallPolicy.swift`, 10 XCTest):
pure policy only — ringing lifecycle state machine on a monotonic clock,
single label precedence, superseded-invite reporting, ringing surface plan
(CallKit primary / time-sensitive UNUserNotification category
`LINKPOINT_VOICE_INCOMING_CALL` with Accept/Reject fallback), and the
background-persistence plan (`audio` background mode + AVAudioSession
`.playAndRecord`/`.voiceChat`, mic-permission denial degrading to
listen-only playback, mute/hang-up actions). No Android FGS/notification
channel concepts copied literally.

Android defects not copied: accept clearing the invite before credential
resolution (failed resolve silently lost the call — here ringing is
restored with deadline intact); divergent label precedence between
`IncomingVoiceCall.label` and the accept path; silently dropped superseded
invite; active-call label published before join success.

Owed (shell/base, U-67 untouched): ChatterBoxInvitation invite detection +
MuteFlags.VOICE_CHAT gate in base, ChatSessionRequest accept/decline verbs,
CallKit provider + notification category registration, AVAudioSession
activation/interruption handling, VoiceControlsSheet-equivalent ringing
card (44 pt touch targets, safe areas). UNVERIFIED-ON-APPLE: no Xcode/swift
on this VM; Appetize verdict owed.
