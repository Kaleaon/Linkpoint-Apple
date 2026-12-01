# Motion interpolation — iOS shell piece (U-68, mirror cycle 23)

The iOS shell-side piece of U-68 movement prediction + remote
interpolation, over the Windows session-179 spec
(`u68-motion-interpolation-spec.md`, §§0–14) and design §14 U-68
(survey passage, session 340). Translated into iOS parameters —
never copied from WinUI 3, never copied from macOS.

## What U-68 is

Forward extrapolation (dead reckoning) from the last update, with a
phase-out — per frame, each non-static, unselected object advances
by `pos += (vel + 0.5*(dt−1/45)*accel)*dt` with dt scaled by region
time dilation. What it is NOT (spec §3, K-U68-1): no client-side
prediction of your own movement with server reconciliation, and no
interpolation between ObjectUpdate snapshots with a render delay —
a snapshot buffer would add 1–2 s of visible lag to every remote
avatar, because straight-line walking avatars get an ObjectUpdate
only once every 1–2 s.

Own avatar stays server-echo-only, ever (D-U68-8): the server is
authoritative about agent position; the client is authoritative
about camera position and rotation. There is no function anywhere
in this piece that predicts the agent position, and none may be
added.

## The intended mapping — the swap correction (D-U68-1)

Linden's shipped code assigns the settings crossed
(`llviewerobjectlist.cpp:841-854`): phase-out gets
`InterpolationTime` (3) and max gets `InterpolationPhaseOut` (1),
violating the code's own invariant
("sMaxUpdateInterpolationTime must be greater than
sPhaseOutUpdateInterpolationTime", `llviewerobject.cpp:129`). Net
shipped behaviour: full-strength extrapolation for 3 s after the
last update, then a hard stop; the gradual taper is dead code.
Linkpoint implements the INTENDED mapping:

| `t` (s since last update) | Strength | Behaviour |
|---|---|---|
| 0 – 1 | Full (1.0) | `new_pos = pos + (vel + 0.5·(dt − 1/45)·accel)·dt`, `new_v = vel + accel·dt` |
| 1 – 3 | Tapering (1.0 → 0) | Strength strictly decreases with `t`; the curve shape is the core claim's pin (O-U68-4) — this piece asserts the boundaries only, never a curve |
| > 3 | 0 — hard stop | No runaway. The 3-second runaway timer is the same 3 s as `InterpolationTime` |

The taper start is clamped to `min(phaseOut, interpolationTime)`
(spec §8): a `phaseOut` larger than `interpolationTime` does not
resurrect the swap.

## The five settings

Identical in official viewer 26.5 and Firestorm 7.2.5
`settings.xml` (survey F340.2), presented under their viewer names
— never renamed, never paraphrased:

| Setting | Control (iOS) | Default | Meaning |
|---|---|---|---|
| `VelocityInterpolate` | Toggle | **1 (ON)** | Extrapolate object motion from last packet based on received velocity |
| `PingInterpolate` | Toggle | **0 (OFF)** | Extrapolate object position along velocity vector based on ping delay |
| `InterpolationTime` | Stepper, seconds, 1 decimal | **3** | How long to extrapolate object motion after last packet received |
| `InterpolationPhaseOut` | Stepper, seconds, 1 decimal | **1** | Seconds to phase out interpolated motion |
| `RegionCrossingInterpolationTime` | Stepper, seconds, 1 decimal | **1** | How long to extrapolate object motion after crossing regions |

Rules carried over (spec §2):

- Defaults are the shipped defaults, not Linkpoint's preference.
  The one place Linkpoint deliberately differs is the *mapping* of
  two values (§ above) — the values themselves stay 3 and 1.
- Validation is shell-side and minimal: each Stepper accepts any
  finite, non-negative number (`isValidNumber`). No max is
  invented (G-U68-1: the official min/max/step were not pinned by
  the survey). The effective caps live in the core (§ above).
- Disabling `VelocityInterpolate` is not free: it also kills
  `llTargetOmega` wheel/spinner animation. The toggle's help line
  is verbatim: "Turning this off also stops llTargetOmega wheels
  and spinners."
- The toggle drives both ends: flipping `VelocityInterpolate`
  sends a reliable `VelocityInterpolateOn` / `Off` message
  (AgentData: AgentID + SessionID) to the simulator, and applies
  to the client-side static every frame — BUT the sim-side send is
  gated on packet-capture verification (§ Honest gaps, G-U68-5);
  until that verification lands the toggle drives the client-side
  static only. This piece says so, never pretends the message is
  proven.
- Ping interpolation is OFF by default and stays off unless the
  user turns it on. It advances a freshly received position by
  `velocity × 0.5 × dilation × (ping + one frame)` at apply time
  (goldens T6–T8 below).

## Base / Android surface table

| Surface | linkpoint-base (commonMain) | Android (Linkpoint-Android) | iOS (this piece) |
|---|---|---|---|
| Motion state per object (`MotionState`: last pos / vel / accel / omega + last-message time + last-interp time) | ABSENT — `SimObject` has no motion state (`Objects.kt:54`); `ObjectChange.Motion` carries position + rotation only | — (waits on base) | — (waits on base) |
| Velocity / acceleration / omega on decode | DISCARDED — terse `ObjectDecoder.kt:111` skips 6 bytes; `motionBlock` `:264-283` skips the block | — | — |
| `SceneStore` Motion apply | SNAP — `SceneStore.kt:73-75` copies position + rotation | — | — |
| Per-frame motion tick | ABSENT — no tick in commonMain; the only `lerp`/`slerp` is windlight blending | — | SEAM ONLY — `SessionBridge.requestMotionTick()` returns `.pendingBase` (no `lp_motion_tick` in core yet) |
| Frame clock | PRIVATE — `animationNow()` (`ViewerSession.kt:3377`); public-accessor follow-up O-U68-3, shared with U-58/U-61 | — | — (tick takes no `now`, D-U68-7) |
| The five settings | ZERO hits in commonMain (`VelocityInterpolate` / `InterpolationTime` / `InterpolationPhaseOut` / `PingInterpolate` / `RegionCrossingInterpolationTime`) | — | MIRROR ONLY — `MotionInterpolationSettings` + `MotionInterpolationStore` (M3 file shape; no file written in M2) |
| `VelocityInterpolateOn` / `Off` messages | ABSENT | — | NOT SENT — gated on packet-capture verification (G-U68-5) |
| Time dilation input | ABSENT — `DIAGNOSTICS_TIME_DILATION` exists in `StringKeys.kt` with zero producers (K-U68-7) | — | POINTER ONLY — Diagnostics TIME DILATION KPI card is not this chunk's to wire (spec §7) |
| C-ABI names (`lp_motion_*`, 2 getters + 6 actions) | PROPOSED ONLY (spec §8) — freeze stands at 152 until a claim lands them | — | PROPOSED ONLY — no header edit |
| Shell Settings surface | — | WinUI 3 spec (session 179) | THIS PIECE — `MotionInterpolationView.swift`, visible-but-disabled in M2 |
| WORK-QUEUE home | NONE — 0 mentions of U-68 in `WORK-QUEUE.md` (G-U68-9) | — | — |

## iOS parameters

- Touch input, single-window phone/tablet form factor: the five
  settings live in their own Motion Smoothing sheet (there is no
  unified Settings screen in the iOS shell yet — session 361
  F361.10), the same sheet-per-section pattern as Camera / Text
  Mode / LOD / Voice moderation / Privacy. SwiftUI Toggle /
  Stepper, no UIKit. Safe areas / notch are the sheet's own.
- Sandbox: Application Support is app-private storage — the
  per-account file (`linkpoint/motion/<grid>_<name>/motion-
  interpolation.txt`, `# linkpoint-motion-interpolation v1`)
  never leaves the sandbox. The file shape follows the
  CameraPresetStore / VoiceProcessingSettingsStore pattern
  (sanitized account slug, UTF-8 text, fail-safe-to-defaults on a
  bad file).
- No background execution: the file is read at login while the app
  is foregrounded, written on every settings edit while the app
  is foregrounded; the once-per-login push happens in
  `finishLogin`, never in the background.
- Strict app lifecycle: the frame tick is a render-time transform,
  not stored scene state — when the viewport is hidden no frame is
  rendered and no tick is needed, so nothing is drawn from stale
  predictions (spec §5).

## M2 ship shape — visible, disabled, honest (spec §4, D-U68-4)

All five rows are visible and disabled in M2, with the honest line
"Motion smoothing arrives with the 3D view (M3)." under the
sub-section header. The sub-section lives in GRAPHICS (D-U68-3),
below the six renderer rows — on iOS that means this sheet, until
the unified Settings screen hosts it under its SETTINGS · 4030
heading. It is a sub-section, not a new category pill (the
voice-processing precedent).

- **No file is written in M2.** The voice-processing precedent
  (D-VPS, session 174) governs: a disabled control that writes a
  settings file is a fake control. The five rows show the shipped
  defaults (1 / 0 / 3 / 1 / 1) as display values only.
- **SAVE CHANGES never claims them saved.** There is no save button
  in this sheet and no staged draft.
- **Capabilities:** one key for the whole section,
  `motion_interpolation`, `false` in M2 and `true` at the U-68
  milestone with a live session (D-U68-5). Per-setting keys are
  not offered: the five settings live or die together, because
  the core's MotionState + tick land as one chunk.

## The M3 frame contract — one tick per rendered frame (spec §5)

The shell owns exactly one obligation: call `lp_motion_tick()`
once per rendered frame, from the Filament render loop. The
contract details carried into the seam:

- The tick takes no `now` argument (D-U68-7). The core owns the
  clock (`animationNow()`, currently private — the
  public-accessor follow-up is O-U68-3). The shell passing time
  across the ABI would invite drift between the shell's frame
  clock and the core's session clock.
- A paused tick loses nothing. The tick recomputes from
  MotionState each frame; there is no accumulated drift to
  preserve. When the viewport is hidden or minimised, no frame is
  rendered and no tick is needed.
- The renderer reads predicted positions, never raw ones, while
  the tick is running. The shell does not keep a second copy of
  the prediction, does not re-implement `predict()` in the
  renderer, and does not smooth on top of the core's extrapolation
  (no double smoothing — the taper is the smoothing).
- Frame-rate independence is the core's job. The tick's `dt` is
  the real frame interval scaled by time dilation, not a fixed
  1/60. The shell passes no dt; it only guarantees the call
  happens once per frame.

No Filament view exists yet, so the seam is the call site the
world view will drive (`SessionBridge.requestMotionTick()` +
`motionTickStateLabel`); this piece never fakes a live tick.

## Scope guards (spec §3 — enforced in the core, restated so the shell never asks for an exception)

- Never extrapolate past the 3 s cap; never extrapolate through a
  region crossing longer than `RegionCrossingInterpolationTime`
  (1 s).
- Never move an object the user has selected; never extrapolate a
  static object. Attachments get angular velocity only.
- Stop dead when the circuit is dead or blocked (the official
  phase-out gate, `llviewerobject.cpp:2576-2591`).
- Z is clamped to land height for avatars and region max height
  otherwise; positions clip to visible regions (height source and
  the "visible regions" definition are G-U68-10 / O-U68-7).
- Own-avatar prediction stays server-echo-only — no
  client-authoritative position, ever (§6). Responsiveness comes
  from client-authoritative body rotation (AgentUpdate carries
  body yaw), the sim echoing quickly, and the same extrapolation
  applying to your own avatar *object* (its rendered position
  extrapolates; your *agent* position does not predict).

## Test vectors T1–T20 (translated)

Formula goldens from spec §10, verified numerically by Python
transliteration of the exact Swift logic
(`hidden_files/test-vectors/cycle23-ios-u68-vectors.py`).
`predict` is the survey F340.1 formula:
`new_pos = pos + (vel + 0.5·(dt − 1/45)·accel)·dt`,
`new_v = vel + accel·dt`. Ping advance is F340.4:
`delay = 0.5 · dilation · (ping + one frame)`,
`advance = velocity · delay`.

- **T1 — straight-line walk, no acceleration.** vel (2, 0, 0) m/s,
  accel (0, 0, 0), dt 0.5 s → displacement (1.0, 0.0, 0.0) m,
  new velocity (2.0, 0.0, 0.0).
- **T2 — acceleration integration.** vel (2, 0, 0), accel (1, 0, 0),
  dt 1.0 s → displacement (2.488889, 0.0, 0.0) m, new velocity
  (3.0, 0.0, 0.0). The 0.5·(dt − 1/45) half-step term is the
  discriminator: a naive `vel·dt + 0.5·accel·dt²` gives 2.5, not
  2.488889.
- **T3 — two-axis.** vel (1, 2, 0), accel (0.5, 0, 0), dt 2.0 s →
  displacement (2.988889, 4.0, 0.0) m, new velocity (2.0, 2.0, 0.0).
- **T4 — at rest.** vel (0, 0, 0), accel (0, 0, 0), dt 3.0 s →
  displacement (0.0, 0.0, 0.0). Rest stays rest at any dt.
- **T5 — deceleration.** vel (3, 0, 0), accel (−1, 0, 0), dt 0.25 s →
  displacement (0.721528, 0.0, 0.0) m, new velocity (2.75, 0.0, 0.0).
- **T6 — ping advance, defaults.** vel 2 m/s, ping 100 ms, dilation
  1.0, frame 1/60 s → delay 0.058333 s, advance 0.116667 m.
- **T7 — ping advance, slow sim.** vel 2 m/s, ping 200 ms, dilation
  0.5, frame 1/60 s → delay 0.054167 s, advance 0.108333 m. Dilation
  shrinks the advance even though the ping is longer.
- **T8 — ping advance, stationary.** vel 0, ping 100 ms, dilation 1.0
  → delay 0.058333 s, advance 0.0 m. Ping interpolation never moves a
  stationary object.
- **T9 — omega wheel.** omega 1.0 rad/s × 2.0 s → 2.0 rad of rotation;
  omega 0.5 rad/s × 3.0 s → 1.5 rad. Rotation continues while
  translation stops.
- **T10 — dilation-scaled frame dt.** Frame 1/60 s at dilation 0.5 →
  effective dt 0.008333 s; at dilation 1.0 → 0.016667 s.
- **T11 — phase boundaries.** Strength is 1.0 for `t ≤ 1` s and 0.0 for
  `t ≥ 3` s, strictly decreasing between. The curve shape is O-U68-4 —
  the vector asserts the boundaries, never a curve. (Also: the taper
  start clamps to `min(phaseOut, interpolationTime)` — a `phaseOut`
  of 5 with `interpolationTime` 3 gives full strength at 2.9 s and
  a hard stop at 3 s, never a resurrected swap.)
- **T12 — late turn update.** Avatar walking +X at 2 m/s; the first
  update after the turn starts arrives 1.5 s late, showing the new
  heading. The rendered avatar snaps back, bounded inside the taper —
  the correction is visible but small, never a teleport across the
  region. (Rule vector: at `t = 1.5` the phase is `.tapering`, so the
  correction is bounded by the taper, not full-strength.)
- **T13 — stop.** A zero-velocity update halts extrapolation at once;
  the object does not coast past its stopping point. (Rule vector:
  `predict` with vel 0 and accel 0 displaces 0 at any dt — T4 is the
  numeric half; the guard half is that a fresh zero-velocity update
  resets the extrapolation clock, which is the core's MotionState
  job, not the shell's.)
- **T14 — 3 s silence.** No update for 3 s → hard stop, no runaway,
  no drift. (Phase vector: `.stopped` at `t = 3` and beyond.)
- **T15 — region crossing.** An object crossing regions extrapolates
  for at most `RegionCrossingInterpolationTime` (1 s), then stops —
  even if `InterpolationTime` would allow 3 s. (Guard vector:
  `blockedReason` returns `.pastRegionCrossing` at 1.0 s since
  crossing with `elapsed` 0.5 s.)
- **T16 — omega wheel, translation stopped.** An `llTargetOmega`
  spinner keeps rotating after its translation phase-out; disabling
  `VelocityInterpolate` stops it. (Guard vector: `blockedReason`
  returns `.interpolationDisabled` when the toggle is off; omega
  keeps its own arithmetic in T9.)
- **T17 — selected object.** An object the user has selected is never
  extrapolated, at any `t`. (Guard vector: `.selected` at `t = 0`.)
- **T18 — static object.** A static object is never extrapolated.
  (Guard vector: `.staticObject` at `t = 0`.)
- **T19 — dead circuit.** Circuit dead or blocked → extrapolation
  stops dead at once. (Guard vector: `.circuitDead` at `t = 0`.)
- **T20 — own avatar.** The agent position moves only on the sim echo
  (`followOwnAvatar`, 0.01 m threshold); no client prediction. Body
  yaw still turns client-side with the next AgentUpdate. (Code
  vector: no function in this piece predicts the agent position —
  verified by source inspection; the model has no own-avatar
  entry point at all.)

## Files changed (this cycle)

- `Linkpoint/MotionInterpolation.swift` (new) — the five settings +
  shipped defaults + intended mapping + phase-table boundaries +
  ping-advance formula + scope-guard decision + the M3 per-account
  file shape (`MotionInterpolationStore`, no caller in M2).
- `Linkpoint/MotionInterpolationView.swift` (new) — the Settings
  GRAPHICS MOTION SMOOTHING sub-section, visible-but-disabled in
  M2; rows show shipped defaults as display values only, NO file
  written, no save claim.
- `Linkpoint/SessionBridge.swift` — U-68 section: published
  `motionSettings` (defaults), `motionInterpolationAvailable`
  (`false` in M2), `requestMotionTick()` seam (`.pendingBase`),
  `motionTickStateLabel`; header doc entry.
- `Linkpoint/LinkpointApp.swift` — "Motion smoothing" button +
  sheet on the connected view.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 2 files, fresh
  ids `...60099`–`...6009C` above the verified maximum `...60098`.
- `docs/MOTION-INTERPOLATION-IOS.md` (this file) — parity spec.
- `README.md` — status updated.

## Deliberately not built

- No engine-side prediction, no `MotionState`, no decode change.
- No sim-side `VelocityInterpolateOn`/`Off` send (gated on
  packet-capture verification, G-U68-5).
- No snapshot interpolation, no render delay, no own-movement
  prediction.
- No Diagnostics TIME DILATION wiring (pointer only, spec §7).
- No camera smoothing controls (D-U68-10, O-U68-8).
- No macOS code (the macOS subagent owns its own translation).

## Honest gaps (spec §§11–12, carried — none decided here)

- **G-U68-1 / O-U68-1 — Official ranges/steps unpinned.** The
  NumberBox/Stepper controls accept any finite non-negative
  number; the official min/max/step are owed from the official
  settings file at the claim.
- **G-U68-2 / O-U68-6 — Omega wire location unpinned.** The terse
  form has no visible omega field; the landing chunk pins it
  before claiming omega support. Until then T9/T16 are core-test
  vectors, not a shell promise.
- **G-U68-3 / O-U68-6 — Terse velocity unpacking unpinned.**
  `c.skip(6)` is 3×u16 compressed velocity; the exact
  scale/offset is owed at the claim.
- **G-U68-4 / O-U68-4 — Taper curve shape unpinned.** Boundaries
  pinned (T11); the curve between 1 s and 3 s is the claim's pin.
- **G-U68-5 / O-U68-5 — Sim-side effect of
  VelocityInterpolateOn/Off unpinned.** The local OpenSim 0.9.3.0
  implements the handlers, but what changes in the updates the
  sim sends when the flag is off is verified by packet capture
  against the local grid before the landing relies on it. The
  C-ABI toggle action carries this as a gate.
- **G-U68-6 — Dilation arrives late.** The dilation value comes on
  the slower SimStats/heartbeat path, so a sudden sim slowdown
  outruns the correction. The shell shows "—" on the TIME
  DILATION card before the first SimStats; it never shows a stale
  dilation as current.
- **G-U68-7 — Rotation margin unverified.** The look-direction /
  avatar-rotation margin (~15–20°, adjustable down to ~2°) is
  forum-reported, not source-verified. Never quoted as a spec
  number.
- **G-U68-8 — Linden's intent for the swap unpinned.** No commit
  message or comment explains the crossed assignment. Linkpoint
  implements the intended mapping regardless.
- **G-U68-9 — No WORK-QUEUE home for U-68.** No queue item exists;
  the claim session owns it.
- **G-U68-10 / O-U68-7 — Z-clamp height source unpinned.**
- **G-U68-11 / O-U68-7 — "Visible regions" clip unpinned.**
- **G-U68-12 / O-U68-8 — Camera smoothing has no core home.**
  U-61 G4 stands: `CameraPositionSmoothing` /
  `CameraFocusTransitionTime`, 0 hits in `src/`.

## Verification (this cycle)

- Vectors: `hidden_files/test-vectors/cycle23-ios-u68-vectors.py`
  — T1–T20 translated (see counts in STATE.md).
- Structural: `hidden_files/test-vectors/cycle23-ios-check.py`
  (the cycle-22 scanner, re-run) — all Swift files balanced, 0
  errors; pbxproj referential validation (fresh ids above the
  verified maximum; the duplicate-id class from cycles 15/16
  must stay absent).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.

## NOT verified (needs real Apple tooling)

No Xcode compile here — the `linkpoint_base` module name, the
XCFramework link, and the `lp_motion_tick` / settings-JSON core
spellings are TODO(first-Xcode-build) pins; no Simulator/device
login run; the tick + settings-push seams report `.pendingBase`
until the U-68 base claim lands the core half — no live
interpolation leg faked. Apple-side status UNVERIFIED-ON-APPLE.
