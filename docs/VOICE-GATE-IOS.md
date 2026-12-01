# Voice gate — iOS mirror (mirror cycle 6)

Base: linkpoint-base remote main `5569886f` ("Voice gate: default to
WebRTC like official viewer 26.5.1", 17:04 CST Nov 30, 2026).
iOS shell: `Linkpoint/VoiceGate.swift` + the Voice section of
`Linkpoint/SessionBridge.swift` + the voice status line in
`Linkpoint/LinkpointApp.swift` (ConnectedView).

## The rule

`VoiceAvailability.fromFeatures(features)`: null → Unknown; ANY
non-null features map → WebRtc — explicit `"webrtc"`, empty/absent
`VoiceServerType`, and legacy `"vivox"` alike. The official viewer
at 26.5.1 removed Vivox entirely; no second stack exists to select,
so no value in the map can select one. `Unavailable` remains only
for callers that force voice off / parcel-level refusals; the
features gate no longer produces it.

The gate is a POLICY RULE, not a call. It answers "may voice
initialise in this region?" — it builds no engine, starts no
session, joins no channel.

## Base surface (read-only; base-seed NOT touched — U-60 in flight there, flag-blocked)

All pins are against base remote main `5569886f`, fetched via the
GitHub API / raw content at that commit (the local base-seed clone
is STALE — its `VoiceTypes.kt` still has the OLD strict gate; the
new gate was read from the remote commit only).

| Base symbol | File:line (remote 5569886f) | What the shell uses |
|---|---|---|
| `WEBRTC_VOICE_SERVER_TYPE = "webrtc"` | `src/commonMain/kotlin/app/linkpoint/core/voice/VoiceTypes.kt:17` | The only server type the core will ever initialise |
| `VoiceAvailability` sealed interface (Unknown / WebRtc / Unavailable(reason)) | `VoiceTypes.kt:91-99` | Mirrored as the Swift enum in `VoiceGate.swift` |
| Gate KDoc (26.5.1, Vivox removed; strictness stays per-parcel at join) | `VoiceTypes.kt:79-90` | The rule as documented, not re-decided |
| `VoiceAvailability.fromFeatures(features)` | `VoiceTypes.kt:110-113` | Mirrored as `VoiceAvailability.fromFeatures(_:)` in `VoiceGate.swift` (`nil → .unknown`, any non-nil map → `.webRTC`) |
| `VoiceSignaling.simulatorFeatures(seedUrl)` | `src/commonMain/kotlin/app/linkpoint/core/voice/VoiceSignaling.kt:52` | Core-side only: fetches the region's SimulatorFeatures from its seed cap; returns the map, or null when the region does not answer. The shell NEVER calls this. |
| `VoiceController.availability: StateFlow<VoiceAvailability>` | `src/commonMain/kotlin/app/linkpoint/core/voice/VoiceController.kt:47-50` | The live value the shell reads (`session.voice.availability.value`) via `SessionBridge.refreshVoiceAvailability()` |
| `VoiceController.onRegionEntered(seedUrl)` | `VoiceController.kt:89-108` | Core drives the gate: leave, reset to Unknown, fetch features, apply `fromFeatures` when non-null (null leaves Unknown) |
| `VoiceController.onDisconnected()` | `VoiceController.kt:111-119` | Core resets the gate to Unknown on logout/disconnect; the shell mirrors it by resetting `voiceAvailability` to `.unknown` in `SessionBridge.logout()` |
| `ViewerSession.voice: VoiceController` | `src/commonMain/kotlin/app/linkpoint/core/ViewerSession.kt:217` | The shell's entry point to the voice surface |
| `voice.onRegionEntered(seed)` on region entry | `ViewerSession.kt:934` | Where the core's fetch is triggered (async — the login-time read is usually still Unknown) |
| `voice.onDisconnected()` on teardown | `ViewerSession.kt:4265` | Core-side teardown; shell resets its published value alongside |
| `VoiceChannelSession.join` gate comment + Unavailable refusal | `src/commonMain/kotlin/app/linkpoint/core/voice/VoiceSession.kt:108-117` | MUST NOT CHANGE (see below) |
| Per-parcel strictness in `join` | `VoiceSession.kt:137-143` | MUST NOT CHANGE (see below) |
| `VoiceController.join` passes the current gate | `VoiceController.kt:145` | `s.join(spec, primary, _availability.value)` — the join receives the gate state |
| `theGateDefaultsToWebRtcLikeTheViewer` | `src/jvmTest/kotlin/app/linkpoint/core/voice/VoiceSignalingTest.kt:136-146` | The 5 vectors this mirror transliterates (see Test vectors) |
| `ParcelVoiceInfo` (parcelLocalId, regionName, channelUri, channelCredentials, voiceServerType) | `VoiceTypes.kt:40-50` | The parcel's own report, read at join time — not by the gate |

## What the iOS shell does

1. **`Linkpoint/VoiceGate.swift`** (pure Swift, Foundation only —
   no framework import, compiles standalone): the `VoiceAvailability`
   enum (`.unknown` / `.webRTC` / `.unavailable(reason:)`) with
   `fromFeatures(_:)` mirroring the core rule exactly, a `statusText`
   for the session UI, and `permitsJoin` (`.unknown` PROCEEDS — the
   join's per-parcel check decides; only `.unavailable` refuses).
   The map's contents are deliberately not inspected in
   `fromFeatures`: no value in it can select a second stack.
2. **`SessionBridge.swift` (Voice section)**: `@Published
   voiceAvailability` (starts `.unknown`); `refreshVoiceAvailability()`
   reads `session.voice.availability.value` and maps it through
   `mapCoreAvailability` (core type qualified as
   `linkpoint_base.VoiceAvailability` — the Swift enum shadows the
   imported name in this module; see the file header). Called once
   per successful login and when the session view appears; reset to
   `.unknown` on logout. Unrecognized core shapes map to `.unknown`
   (fail-closed — an unknown shape is never reported as available).
3. **`LinkpointApp.swift` (ConnectedView)**: a voice status line
   showing `bridge.voiceAvailability.statusText`, plus an honest
   footnote — "Voice calls are not wired yet — this line reports the
   region's voice availability only." `.onAppear` refreshes the
   value (the region's answer usually lands after the login
   returns). No join button, no engine, no faked session.

## What the iOS shell does NOT do

- No voice engine is installed (`VoiceController.engine` stays
  null). A join without an engine throws "No voice engine
  installed" — the shell never attempts one.
- No SimulatorFeatures fetch from the shell. The core owns the
  fetch (`onRegionEntered`); the shell reads the core's gated
  value. `fromFeatures` in Swift is the parity mirror and the
  test-vector target, not a second fetch path.
- No `Unavailable` is ever produced by the gate path. The shell
  can only observe `.unavailable` if the core (or a caller forcing
  voice off) produces it.

## Strictness that must NOT change (per-parcel, at join)

`VoiceChannelSession.join` (`VoiceSession.kt:113-143`, remote
5569886f) is UNTOUCHED by the gate change and must stay that way:

- `availability is Unavailable` → `fail(reason)` + throw
  (`:115-117`). The gate no longer produces this, but the join
  still honours it from any caller that does.
- `Unknown` proceeds (`:108-111` KDoc): "Unknown proceeds and lets
  the parcel check (and ultimately the provision POST) decide, for
  grids that never answer SimulatorFeatures."
- Local (spatial) join asks the parcel FIRST via
  `ParcelVoiceInfoRequest` (`:130-146`): a parcel whose
  `voiceServerType` is non-empty AND != `"webrtc"` refuses with
  "Parcel voice server is \<type\>, not WebRTC" (`:137-140`); an
  empty `channelUri` refuses with "Voice is disabled on this
  parcel" (`:142-143`).

Do NOT "simplify" the join by trusting the gate: the gate says the
REGION may use WebRTC; the parcel may still veto. The Pailistia
case (below) is exactly the gate fixing a refusal that belonged to
neither check — the region advertised no type, so the OLD gate
refused before the parcel was ever asked.

## Test vectors (transliterated from `VoiceSignalingTest.kt:136-146`)

| # | Features map | Expected | Notes |
|---|---|---|---|
| V1 | `{"VoiceServerType": "webrtc"}` | `.webRTC` | Explicit webrtc |
| V2 | `{"VoiceServerType": "vivox"}` | `.webRTC` | Legacy value — no second stack left to select |
| V3 | `{"VoiceServerType": ""}` | `.webRTC` | Empty type defaults to WebRTC (viewer `getVoiceModule`) |
| V4 | `{}` (empty map) | `.webRTC` | Absent type defaults to WebRTC |
| V5 | `nil` | `.unknown` | Region never answered — the ONLY case that stays unknown |

### The Pailistia case (the bug this gate fixes — Joe's report)

A parcel offered a voice channel, but the region advertised no
voice server type. Under the OLD strict gate the features check
refused voice before the parcel was ever asked; under the new
gate the region answers with no type (V3/V4 shape — an answered
map with an empty/absent `VoiceServerType`) → `.webRTC`, the join
proceeds, and the parcel's own `ParcelVoiceInfo` is asked at join
time: if it offers a channel with a WebRTC (or empty) server
type, voice opens; if it reports a non-WebRTC type or no channel,
the join refuses there — the per-parcel check, not the gate.
Shell-side, the Pailistia shape surfaces as: status line reads
"Voice: available (WebRTC)" once the region answers, and the join
— when an engine exists — is decided parcel by parcel.

## iOS parameters honoured

- Touch-first, single-window phone/tablet: the status is a text
  line in the connected view — no new window, no sheet, no
  popover, no keyboard/mouse assumption.
- Safe areas: the line sits inside the existing padded `VStack`;
  nothing extends under the notch / Home indicator.
- Lifecycle: no background mode is declared and none is added
  for voice; the gate state is per-region and resets to unknown
  on logout (the core's `onDisconnected` does the same).
- Sandbox/entitlements: none added — no microphone capability is
  claimed (no engine installed; the mic permission is a later
  chunk's decision, not smuggled in with a status line).
- No macOS code. No base-seed touch.

## Verification (this cycle)

- Base symbols read from remote commit `5569886f` via the GitHub
  API / raw content (VoiceTypes.kt, VoiceSignaling.kt,
  VoiceController.kt, VoiceSession.kt, ViewerSession.kt,
  VoiceSignalingTest.kt) — file:line pins in the table above.
  The local base-seed clone was NOT used for the gate (stale:
  old strict gate) and NOT modified.
- All 11 Swift files brace/paren/bracket-balanced by the proper
  scanner (strings with interpolation + comments handled).
- pbxproj referentially validated (all ids resolve; 11 sources in
  the Sources phase; every Swift file on disk has a ref + build
  file).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening).
- No live login leg: the gate value is session-local and the
  live leg (region answers → WebRtc; Pailistia shape) already
  exists in the core landing record. No live-socket MockGrid
  tests. Disk 54 GB (below the 55 GB floor; source-only, no
  downloads).

## Pending proof (NOT verified — needs real Apple tooling)

- No Xcode compile here: framework module name
  (`linkpoint_base`), the `VoiceController.availability`
  StateFlow `.value` read, and the nested-case class names
  (`VoiceAvailabilityUnknown` / `VoiceAvailabilityWebRtc` /
  `VoiceAvailabilityUnavailable`) are TODO(first-Xcode-build)
  pins in `SessionBridge.mapCoreAvailability` — the mapping is
  written against the Kotlin/Native flattening, not compiled
  against it.
- No Simulator/device login run; no live gate observation (region
  answers → status line flips from unknown to available).
- Live StateFlow observation is a follow-up: the shell reads the
  flow's current `.value` on login + view-appear; a collector
  that pushes region-change updates into `@Published
  voiceAvailability` without a manual refresh is the next step.
- No voice engine: join/mic/participants/speaker UI is a later
  chunk (engine install + `VoiceEngine` contract + mic
  permission), not this one.

## Base follow-up (not this chunk)

None new for the gate itself. Standing follow-ups unchanged:
public core clock accessor (`animationNow()` private,
`ViewerSession.kt:2861` — renderer chunks); base E-3 port
(ObjectDecoder 0x20/0x40 + `SimObject.light`).

## What the voice gate is NOT (read before touching base)

Commit `5569886f` ALSO deleted the entire U-59 macro deliverable
from base remote main (stale-tree push accident — see MIRROR-STATE
cycle 6 and Apple STATE.md session 341, F341.1–F341.6). The F341.6
repair is the MAIN session's job, NOT the mirror's and NOT this
chunk's. This chunk mirrors ONLY the voice-gate half
(`VoiceTypes.kt` + `VoiceSignalingTest.kt`). Do NOT snapshot base
main for U-59 until the repair lands.
