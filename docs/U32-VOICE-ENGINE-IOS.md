# U-32 voice media engine — iOS leg

> LANDED by mirror cycle 70 (2026-12-02 ~10:50 CST). The iOS
> shell-side U-32 piece: the pure-Swift APM-plan resolver + the
> engine-boundary contract. The adapter itself is NOT written yet —
> no WebRTC framework exists on this VM to build against, exactly
> as on Android (no WebRTC AAR there either). Joins still fail
> cleanly with "No voice engine installed" until the first engine
> build lands the adapter.

## Target

U-32 voice media engines (design §6): one engine per platform,
behind U-10's boundary. The Android trunk landed the engine spec +
the pure APM resolver in sessions 272/273 (remote main
`aee881cb`, tree `a2f0e987`, parent `af0f1b4a`): `VoiceApmConfig.kt`
(the settings → native-APM-Config mapping), `VoiceApmConfigTest.kt`
(8/8), `VoiceEngine.kt` (+6 KDoc: the Java-SDK bundle-policy note),
`SunShadow.kt` (+8 KDoc: the `FloatArray` equals note — trunk-only,
NOT a mirror item). Base has NO APM plan and NO engine half
(base remote `f251ca87` — no `VoiceApmConfig`, no engine; the
trunk is the pin source, not base).

## What landed

- `Linkpoint/VoiceApmConfig.swift` — the pure-Swift mirror of
  `VoiceApmConfig.kt`: `VoiceApmConfig.fromSettings(_:)` maps a
  `VoiceProcessingSettingsValue` (U-62, landed cycle 18) onto the
  thirteen native-APM values by the viewer mapping, with no WebRTC
  type referenced anywhere in the resolver. The full mapping table
  is §1 below.
- `Linkpoint/VoiceEngine.swift` — the engine-boundary contract:
  the adapter protocols (`VoiceEngineAdapter` /
  `VoicePeerConnectionAdapter` / `VoiceDataChannelAdapter` /
  `VoicePeerListenerAdapter` / `VoiceDataChannelListenerAdapter`)
  mirroring the trunk's `VoiceEngine` interface, plus
  `VoiceEngineContract` — the factory/ADM/APM construction shape
  and the iOS framework defaults the adapter must respect. The
  adapter itself is a first-engine-build item; every point the iOS
  SDK does not let this VM verify carries a
  TODO(first-engine-build) pin. The full contract is §2–§3 below.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the two new
  files (ids `...6012B`–`...6012E`; live max re-verified before
  claiming: `...600EC`, cycle-69's `...6011F`–`...6012A` still
  staged, absent from the live pbxproj).
- `docs/U32-VOICE-ENGINE-IOS.md` (this file) + `docs/MIRROR-CYCLE-70.md`
  (cycle record).

## 1. The APM-plan mapping (viewer `setAudioConfig`)

Pinned from the official viewer `llwebrtc.cpp:579-612` @ cf58687,
re-captured @ `a0d172be4421666b61356b1694b04ea036d59f91` (Dec 1,
2026 — session 272 spec-capture). The trunk's
`VoiceApmConfig.fromSettings` is the shared contract; the iOS
resolver implements the same table from the same settings.

| Setting (U-62) | Native APM value |
|---|---|
| `echoCancellation` | `echo_canceller.enabled` |
| — | `echo_canceller.mobile_mode` always false |
| `automaticGainControl` | `gain_controller2.enabled` |
| — | `gain_controller1.enabled` always false (AGC2 replaces AGC1) |
| — | `gain_controller2.adaptive_digital` always true when AGC2 is on |
| NS level 0 (None) | `noise_suppression.enabled` false, no level applies |
| NS level 1..4 | `noise_suppression.enabled` true; level kLow / kModerate / kHigh / kVeryHigh |
| — | `high_pass_filter.enabled` always true |
| — | `transient_suppression.enabled` always true |
| — | `pipeline.multi_channel_render` + `multi_channel_capture` always true |
| — | ProcessingConfig always 48,000 Hz, 2 channels |

Viewer defaults (1/1/4 = echo on, AGC on, NS VeryHigh) map to the
viewer's initial Config: echo on, AGC2 on with adaptive_digital,
NS on at kVeryHigh, high-pass + transient on, multi-channel
pipeline, 48 kHz stereo. Out-of-range NS levels clamp into 0..4
(the trunk's `coerceIn`; Swift form is `settings.clamped()` inside
`fromSettings`) — a bad value can never crash the resolver or
silently disable processing.

Two Swift-shape notes (not divergences): the static constants are
named `defaultSampleRateHz` / `defaultChannels` — Swift forbids a
static and an instance member sharing one name, and the trunk's
`SAMPLE_RATE_HZ` / `CHANNELS` companion constants are the same
values (48000 / 2); the NS level enum cases are lowerCamelCase
(`.low` / `.moderate` / `.high` / `.veryHigh`) per Swift
convention, mapping 1:1 onto the trunk's `LOW` / `MODERATE` /
`HIGH` / `VERY_HIGH`.

## 2. The engine-boundary contract

The trunk's `VoiceEngine` contract, point by point, in iOS form
(`VoiceEngine.kt:47-109` — the six contract points):

1. Peer connections are created with Unified Plan SDP,
   max-bundle and require RTCP mux, and the ICE servers from
   `createPeerConnection`. iOS form: `RTCConfiguration` with
   `bundlePolicy = .maxBundle`, `rtcpMuxPolicy = .require`,
   `sdpSemantics = .unifiedPlan` — see §3 for the framework
   defaults these override.
2. `createDataChannel` is called by the core BEFORE `createOffer`;
   the returned channel is the ordered "SLData" channel and must
   appear in the offer's SDP, or the voice server rejects spatial
   control.
3. `addMicrophoneTrack` attaches the engine's audio capture track
   before the offer is created.
4. SDP crosses the boundary as plain strings: the core munges the
   offer (see the cycle-69 staged `SdpMunger`) and calls
   `setLocalDescription` with the munged text, then later
   `setRemoteDescription` with the server's answer, verbatim.
5. Listener callbacks may arrive on ANY engine thread. The core
   funnels them onto its signaling scope; implementations must
   never block in a callback.
6. `close` releases all native resources and is idempotent; the
   core calls it exactly once per session, but a defensive engine
   tolerates repeats.

`applyVoiceProcessing` is a default no-op on both sides (the
trunk's `VoiceEngine.applyVoiceProcessing`, the adapter's
extension default): engines that cannot apply processing leave
the call unimplemented and the core never requires it. The core
calls it when the peer connection is created and again whenever
the app changes the settings; the engine applies the values where
its platform allows and ignores the rest. `applyApmPlan(_:)` is
the iOS addition: the resolved `VoiceApmConfig` plan for the
engine's audio-processing hook, defaulting to no-op until the
first engine build installs a factory with a hook.

NAME COLLISION PIN: the core's Kotlin `VoiceEngine` /
`VoicePeerConnection` / `VoiceDataChannel` / `VoicePeerListener` /
`VoiceDataChannelListener` WILL be exported into Swift under
exactly those names when the base XCFramework is linked. The
shell-side adapter protocols are therefore named `...Adapter` —
never `VoiceEngine` — so the adapter and the core interface it
implements cannot collide. Re-verify at the first Xcode build.

INSTALL POINT: the app installs the engine on
`ViewerSession.voice.engine` at startup, after the session is
created (`SessionBridge` creates `ViewerSession(...)` and assigns
`self.session`; the install splice goes immediately after that
assignment). Until one is installed, joins fail cleanly with "No
voice engine installed" (the cycle-69 staged
`VoiceControllerModel` pin; the live path is
`SessionBridge.applyVoiceProcessingSettings()` → the core's
`VoiceEngine.applyVoiceProcessing`, a default no-op until this
engine half lands). The engine is installed once per session
creation — never while a peer connection is alive.

Relation to the cycle-69 staged boundary: staged
`VoiceControllerModel.engineInstalled` is the shell-side flag the
adapter sets when installed; staged `applyVoiceProcessing(_:)`
hands new settings to the core's `applyVoiceProcessing`, which is
the no-op until this engine lands. This U-32 piece is what makes
those hand-offs real — the staged piece stays staged (its own
landing, its own ids `...6011F`–`...6012A`).

## 3. The iOS WebRTC framework's own defaults

Pinned from the framework itself — NOT transferred from the Java
SDK. The bundle-policy trap is JAVA-SDK-specific (the Java
`RTCConfiguration` defaults are `REQUIRE` + `UNIFIED_PLAN` with
`bundlePolicy` `BALANCED`, so the engine must set `MAXBUNDLE` —
session 272); what transfers to iOS is the contract point, and
the iOS defaults are pinned here from the iOS framework's own
sources, read Dec 2, 2026:

| Value | iOS framework default | Source |
|---|---|---|
| `sdpSemantics` | Unified Plan | ObjC header `sdk/objc/api/peerconnection/RTCConfiguration.h` @ WebRTC main tip (blob `b75ac6cf`): "By default, this is RTCSdpSemanticsUnifiedPlan" |
| `bundlePolicy` | Balanced | ObjC `RTCConfiguration.init` copies it from the shared native `PeerConnectionInterface::RTCConfiguration` (whose defaults are Balanced / Require — the same struct the Java SDK pins at `RTCConfiguration.java:589-590`); W3C WebRTC 1.0 default `"balanced"` |
| `rtcpMuxPolicy` | Require | Same chain (Java `:590`; W3C default `"require"`) |

So on iOS, as on Android, the adapter MUST set
`bundlePolicy = .maxBundle` (ObjC `RTCBundlePolicyMaxBundle`)
explicitly — relying on the Balanced default would be the wrong
policy. `rtcpMuxPolicy = .require` (ObjC `RTCRtcpMuxPolicyRequire`)
and `sdpSemantics = .unifiedPlan` (ObjC
`RTCSdpSemanticsUnifiedPlan`) are already the defaults, but the
adapter sets them explicitly anyway, so the contract never
depends on a default surviving an SDK upgrade. Re-pin all three
against the chosen SDK version at the first engine build
(TODO(first-engine-build) — the pins above are from WebRTC main
tip + the shared struct, not from a vendored XCFramework on this
VM).

TODO(first-engine-build) pins (unverifiable from this VM — no
XCFramework on disk, no downloads at 50 GB):
- Factory: the exact factory-init call for the chosen iOS SDK
  version. Shape pinned: initialize once, before any factory
  exists and never while one is alive; one factory per app
  lifetime; the peer-connection factory is built from it with
  the ADM and the APM hook attached.
- ADM: where the ADM is chosen on iOS (the iOS SDK's
  audio-session route vs a custom audio device module). Shape
  pinned from the viewer + trunk: the viewer disables built-in
  (hardware) NS/AGC/AEC entirely and runs software APM only,
  with a custom capture post-processor — the iOS adapter follows
  that line; it never enables the hardware effects. The app owns
  the `AVAudioSession` category/mode around the engine; the ADM
  never sets it by itself.
- APM hook: how the resolved `VoiceApmConfig` plan reaches the
  native `webrtc::AudioProcessing::Config` on iOS. There is NO
  ObjC `AudioProcessingFactory` equivalent to Android's
  `Builder.setAudioProcessingFactory` — the adapter's hook is
  pinned from the vendored XCFramework at the first engine build.
  The plan itself is framework-neutral, so the hook is the only
  unknown.
- Per-participant volume: the iOS equivalent of Java
  `AudioTrack.setVolume(double)` (range 0–10, per-AudioTrack)
  for the spatial-falloff half. The trunk's rule transfers
  unchanged: per-participant gain works ONLY when the engine
  holds one peer connection / audio track per participant (the
  viewer model); mixed tracks cannot be separated locally —
  per-participant gain stays server-side (mixer `"ug"` gain maps,
  U-10).

## 4. iOS parameters honoured

Translation, never a macOS copy: touch input (no voice UI in this
chunk — no control surface added); single-window phone/tablet
form factor; safe areas/notch — nothing rendered here; strict app
lifecycle and background limits — the engine must NOT assume
background audio (see below); iOS entitlements/sandbox — no new
entitlement in this chunk (no engine binary exists yet to
entitle). No macOS code — iOS only.

BACKGROUND AUDIO — UNDECIDED (Joe's call, first engine build):
iOS background voice needs the `audio` UIBackgroundMode plus the
entitlement decision, and a suspended app's peer connection dies
with it. Recorded as `VoiceEngineContract.backgroundAudioDecision
= "undecided"` — the adapter build must not assume it.

## 5. Persistence wiring

Consistent with the cycle-69 staged voice piece: settings live in
the per-account `linkpoint-voice-processing-settings v1` file
(`VoiceProcessingSettingsStore`, landed cycle 18), parsed
tolerantly by `VoiceProcessingSettingsValue.parse`, clamped on
parse. `SessionBridge.applyVoiceProcessingSettings()` pushes the
current settings into the core once per successful login and on
every settings edit; the core applies them at join and on update.
This chunk adds no new file format and no new store — the
resolver reads the same landed `VoiceProcessingSettingsValue` the
bridge already holds.

## Cycle 73 — Android adapter mirror (2026-12-02 ~12:20 CST)

The Studio landing on Linkpoint-Android remote main `cb2c91d2`
(Dec 2, 2026, 12:14:01 CST) landed the Android adapter
implementation, `AndroidWebRtcVoiceEngine.kt` (blob
`55dd9ece9a1030adba25d6b537d0b03826087f42`). The iOS leg mirrors
its shape in `Linkpoint/WebRtcVoiceAdapter.swift` — the
adapter-implementation contract, NOT the adapter itself (no
WebRTC framework on this VM, no engine binary — the adapter
classes are the next chunk once the SDK lands).

What the adapter file pins, from the trunk implementation:

- `RTCConfiguration`: Unified Plan, `MAXBUNDLE`, `REQUIRE`
  RTCP mux, `GATHER_ONCE` continual gathering — all four set
  explicitly (the trunk sets all four; the iOS contract adds
  gather-once to the cycle-70 three).
- Data channel: ordered `"SLData"`, `negotiated = false`,
  created before `createOffer` — the core's contract point 2,
  now pinned with the concrete `Init` values.
- Offer constraints: `OfferToReceiveAudio = true`,
  `OfferToReceiveVideo = false` (voice is audio-only).
- Mic track: permission-gated (listen-only without the mic —
  no capture, still negotiates receive), APM constraint keys
  `googEchoCancellation` / `googAutoGainControl` /
  `googNoiseSuppression` (on exactly when NS level > NONE) /
  `googHighpassFilter` (always true) — translated on iOS into
  the resolved `VoiceApmConfig` plan, not into constraint
  strings. Track id `"ARDAMSa0"`, stream `"ARDAMS"` — mirrored
  for SDP-shape parity (the ids appear in the SDP `msid`).
- Audio session: the trunk's `AudioManager.MODE_IN_COMMUNICATION`
  becomes `AVAudioSession` category `.playAndRecord`, mode
  `.voiceChat`, saved before the join and restored on `close`
  (the `VoiceAdapterAudioSession` protocol).
- `close()` ordering: listener nulled first, then data channel,
  audio track (disabled + disposed), audio source, peer
  connection, audio session restored — each step best-effort,
  the whole close idempotent.
- Observer mapping: `PeerConnection.Observer` →
  `VoicePeerListenerAdapter` (ICE candidate / gathering-complete
  / ICE-failed; the other eight callbacks are no-ops),
  `DataChannel.Observer` → `VoiceDataChannelListenerAdapter`
  (open / text-only UTF-8 message; binary frames ignored).
- Creation order pinned as `["createDataChannel",
  "addMicrophoneTrack", "createOffer"]` — the first engine build
  enforces it with a `didCreateOffer` guard.

SDK version: the trunk adapter is built on
`io.getstream:stream-webrtc-android` **1.3.10**
(`libs.versions.toml` @ `cb2c91d2`). The iOS SDK choice is
still TODO(first-engine-build) — the cycle-70 default pins
(BALANCED / REQUIRE / UNIFIED_PLAN, from WebRTC main tip + the
shared native struct) STAND, re-pinned against the vendored iOS
SDK version at the first engine build.

DRIFT F73.1: the Studio landing REMOVED the 6-line Java-SDK
bundle-policy KDoc note from `VoiceEngine.kt` (the session-272
note cycle 70 pinned). The contract is unchanged — peer
connections are still created with Unified Plan, max-bundle and
require RTCP mux — and the note's substance lives in §3 above,
pinned from the iOS framework itself rather than from the trunk
KDoc. The core `VoiceEngine` interface signatures are otherwise
byte-identical to cycle 70's pin (verified by diff against
`aee881cb` — only the 6 KDoc lines differ).

## Verification

- `python3 hidden_files/cycle70-ios-u32-vectors.py --landed` —
  see the script header for the counts. No Xcode compile — Apple
  proof pending.
- Both new Swift files brace/paren/bracket-balanced by the
  proper scanner (strings with interpolation + comments handled).
- Trunk pins re-read fresh from committed remote `aee881cb`
  (every blob SHA verified against the remote tree listing).
- OpenSim liveness probe: HTTP 404 on `http://127.0.0.1:9000/`
  (grid listening). No login attempted.
- Disk 50 GB — BELOW the 55 GB floor; no downloads, source-only.

## Honest limits

- No WebRTC framework on disk and no downloads this cycle; the
  iOS adapter itself is NOT written yet — this chunk is the spec +
  the pure APM resolver + the boundary contract the adapter will
  consume (mirrors the Android position exactly).
- No voice UI, no live voice leg, on-screen look unverified (no
  device), live OpenSim proof unattempted (voice caps absent
  there — the gate stays Unknown, so a live join needs a region
  that answers `VoiceServerType`; Joe's region does not).
- The `SunShadowOptions` FloatArray equals KDoc note is
  trunk-only, NOT a mirror item (no iOS change).

## Pending — Apple proof

No Xcode compile here: the framework module name, the generated
constructor labels for the core's `VoiceEngine` interface (the
adapter's conformance), the `...Adapter` collision pin, the
`RTCConfiguration` re-pin against the vendored SDK version, the
factory/ADM/APM TODO pins, the background-audio entitlement
decision (Joe's call), the XCFramework not built, no
Simulator/device run, no on-screen voice look. Adapter follow-up:
the iOS WebRTC adapter once the framework lands (first engine
build), then a real-grid join with mic loopback and
per-participant volume falloff observed on a second participant.
