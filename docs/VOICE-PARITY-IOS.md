# Voice parity — iOS contract (mirror cycle 419, STAGED)

Target: Android PR62 `facb66d0` "WebRTC voice parity: TURN
config, 10 Hz spatial poses, auto-rejoin, and reactive mute"
(13 files +696/-93, in Android main `5959400e`), read exactly
via the PAT route (`gh.py GET`, GH_LIMIT=1000000): merge commit
+ full patches, plus `SoundController.kt` (TICK_MS=100),
`VoiceController.kt`, `VoiceSignaling.kt` at `facb66d0`.

Staged only — s896 execution-risk flag unresolved; no landing
to Kaleaon/Linkpoint-Apple, not re-asked. Apple proof pending
(no Xcode here). iOS parameters: Swift/SwiftUI, touch,
single-window, safe areas, strict lifecycle/background limits,
iOS entitlements/sandbox — translated, never macOS-copied.
Base untouched.

## Contract staged in VoiceParityPolicy.swift

1. **TURN config.** Join starts from cached provisioned ICE
   servers if any, else grid STUN defaults (3 in Android's
   test; defaults themselves unchanged by PR62, supplied by
   caller). A non-empty provision answer is cached AND applied
   via `updateIceServers` (PeerConnection.setConfiguration)
   BEFORE the remote answer SDP; empty does neither.
   `updateIceServers` no-ops when closed or list empty. ICE
   builder sets username/password only when non-empty.
   RTCConfiguration: Unified Plan, max-bundle, require RTCP
   mux, **gatherContinually** (was gatherOnce).
2. **ICE retry once.** On IceConnectionFailed, retry exactly
   once iff the join started without cached servers, cache is
   now non-empty, session still current, retry not yet fired.
   Second failure ends FAILED — no loop.
3. **10 Hz spatial poses.** 100 ms tick (`TICK_MS=100`) plus
   per-frame renderer pose (eye/center/avatarPos). Speaker =
   avatar pos (fallback region pos); heading from body yaw.
   Listener = camera eye/forward only when ears-at-camera and
   both known, else speaker. Camera forward updates only when
   |lookAt-eye| > 1e-4. GlobalPos = region-handle origin +
   local metres, in centimetres. Heading = Z-up quaternion
   x100; fromYaw and fromForward (degenerate <=1e-5 ->
   identity (0,0,0,100)) exactly as Android. Identical frames
   are deduped (not resent).
4. **Auto-rejoin.** Joining Local sets spatial intent;
   Multiagent clears it. Region entry preserves Multiagent,
   disconnects spatial keeping intent, bumps generation,
   clears pending parcel, availability -> unknown. Parcel
   refresh: Multiagent/not-desired = info only; unknown =
   stash pending until SimulatorFeatures; WebRTC = apply;
   unavailable = leave Local keeping intent. Apply: disabled
   (empty channelUri, or non-empty voice_server_type !=
   "webrtc") = leave Local keeping intent; same channelUri
   while CONNECTED = no-op; else join Local(parcelLocalId,
   0 -> nil). ParcelProperties (localId >= 0) triggers
   best-effort refresh. User leave clears intent+pending;
   disconnect also clears cached ICE. Stale generations are
   ignored.
5. **Reactive mute.** One published `microphoneMuted`
   (initial false); UI observes it, toggles by negation, no
   per-view copy. Listen-only join and denied mic permission
   set muted=true. Inbound self moderator-mute sets true;
   moderator unmute NEVER unmutes locally. Mic enabled =
   !muted, stored even before the track attaches.
6. **Voice processing.** googEchoCancellation /
   googAutoGainControl from settings, googNoiseSuppression on
   iff level > NS_NONE, googHighpassFilter always true.
   Applying mid-session swaps the track (ARDAMSa0 / ARDAMS)
   on every active peer, preserving mic-enabled; no sender
   (listen-only) or closed = no-op; failed swap disposes the
   new track/source, keeps old; success disposes old.

## Not invented

PR62 defines no background pose/mute rule, so the policy has
none. iOS background behaviour (tick suspension, audio
session, entitlements) is wiring to settle at landing against
the live shell — gap G-419-3 — not claimed here.

## Gaps / catch-up

- G-419-1: s896 landing (queue ...417 -> 418 -> 419).
- G-419-2: verify at landing vs Android source: grid STUN
  default URLs (not in PR62 diff), NS_NONE value (staged as
  0), rounding ties (Kotlin roundToInt vs Swift rounded()),
  WEBRTC_VOICE_SERVER_TYPE value (staged "webrtc", evidenced
  by PR62 test parcel replies joining successfully).
- G-419-3: live wiring — SwiftUI single-source mute binding,
  100 ms tick + renderer pose feed, RTCPeerConnection
  setConfiguration/updateIceServers, track swap, iOS audio
  session/entitlements/background behaviour.
- G-419-4: Xcode compile + XCTest run (Apple proof pending).

## s1014 source verification (2026-12-10) — G-419-2 CLOSED
Vs Android head a3f1665c: NS_NONE=0 confirmed
(VoiceProcessingSettings), WEBRTC_VOICE_SERVER_TYPE="webrtc"
confirmed (VoiceTypes), grid STUN defaults implemented in
staged policy (defaultStunServers: agni 3 hosts
stun:stun{1..3}.agni.secondlife.io:3478, other non-blank grid
2 hosts, blank/none -> [], key trimmed+lowercased), and
rounding fixed to Kotlin roundToInt semantics
(floor(x+0.5), ties toward +inf — Swift rounded() differs at
negative .5) via kotlinRound at all 9 call sites. Vectors
89/89 PASS, swift_balance ([],0).