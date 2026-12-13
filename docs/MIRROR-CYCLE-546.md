# Mirror cycle 546 (iOS) — WebRTC ICE restart + grid-aware voice reconnect

Android PR #371 (merge 28352ca33f9d7920df752dbf8eb8920a63d156ed,
shipped v2.0.0.414, 10 files +745/-69); macOS mirrored it in
cycle 545 (e617dd9b, behaviour reference only). This leg is the
iOS translation — touch, single-window, safe areas, strict
scene lifecycle; never the mac shell.

Landed contract slice (policy only, UNVERIFIED-ON-APPLE):
`Linkpoint/IceRestartReconnectPolicy.swift` +
`LinkpointTests/IceRestartReconnectPolicyTests.swift`
(pbxproj C546). Serialized/coalesced ICE-restart scheduling
gated on CONNECTED, ordered restart sequence (grace, cancel
trickle, clear stale candidates, restartIce best-effort,
createOffer iceRestart, Opus munge, setLocal, reoffer to
VoiceSignalingRequest with voice_server_type "webrtc", validate
answer, same-peer check, setRemote, restart trickle/grace),
150 ms trickle / 5 s grace / 15 s gathering bound, failure
escalation to re-provision preserving mute/PTT/listen-only/
per-peer volumes (cancellation propagates), grid-aware intent:
same-grid and EventQueue-GONE_404 preserve rejoin intent, label
and multiagent call; logout/manual leave/cross-grid clear them.

iOS parameters: NWPathMonitor Wi-Fi/cellular handover, ICE
state, scene-became-active, AVAudioSession interruption-end and
a touch button as triggers; no foreground service, WifiLock or
battery-exemption. A restart never starts while the scene is
inactive/background or audio is interrupted — deferred and
re-evaluated on foreground. Reconnect control present-but-
disabled in flight, 48 pt touch target, safe-area inset, one
VoiceOver announcement per episode.

Defects not copied: duplicate restart during attempt,
unguarded grace timer, timeout<=0 unbounded + false completion,
candidate clear after offer, unvalidated answer, blank grid
key wipe, unbounded preserved intent.

Credited: IosWebRtcVoiceEngine, VoiceSessionCoordinator,
VoiceControllerMirrorPolicy, VoiceDetachPolicy,
IncomingVoiceCallPolicy, VoiceParityPolicy,
BackgroundSessionPolicy, NotificationsConnectionSettingsPolicy.

Catch-up: G-546-1 live wiring (NWPathMonitor, scene/audio
triggers, RTCPeerConnection iceRestart offer, reoffer POST,
voice-sheet control), G-546-2 Xcode/Appetize. Base untouched
(U-67).
