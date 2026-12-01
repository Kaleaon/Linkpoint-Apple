# Director — keyframed machinima camera (U-66) — iOS shell-side piece

Mirror cycle 33 (2026-12-01). The iOS leg of U-66 Director (design
§14); the core side landed in linkpoint-base remote main `63b2ca34`
(record `7336281c`; local base-seed HEAD `de2298c`, tree verified ==
remote; landing record `docs/WORK-QUEUE.md:2416-2488`, read-only).

## What landed

The Swift mirror of the core Director, driving the live camera
through the existing `updateCameraState` bridge verb until the
`lp_director_*` C-ABI verbs land (D66.19, proposed-only — no such
symbols exist yet, so there is no core call to fake):

- `Linkpoint/Director.swift` — the track model mirror
  (`DirectorTrackValue` / `DirectorKeyframeValue` /
  `DirectorLockTargetValue` / lens / isolation), the roll-aware
  camera math (`CameraQuat` Hamilton product, `aroundAxis`,
  `lookAt(eye:target:roll:)` and `rollOf`, `CameraStateValue.withRoll`),
  the RLVa gate decision type, and every track op with the D66
  decisions attached: D66.1 global positions, D66.12 pace,
  D66.20 time edit moves only that keyframe, D66.23 duration/time
  invariant, D66.24 `addKeyframe` at the keyframe's own time,
  D66.16 `pos|focus|roll` capture spec.
- `Linkpoint/DirectorSampler.swift` — Catmull-Rom on segment-local
  u + straight lines, nlerp, 16-step segment lengths, the frame
  builder (lock focus D66.13, 10 m default focus distance,
  mode Flycam D66.21).
- `Linkpoint/DirectorPlayback.swift` — the playback machine mirror
  (`DirectorPlayer`): idle → 2 s delay → playing → 1 s end hold →
  idle, stop-keyframe hold + resume, Loop restarts with delay per
  loop, scrub (gated), live lock, teleport end, the RLVa gate
  checked at start AND per scrub/lock AND per tick (D66.8), the
  0.15 s lock smoothing (D66.14), and the recorder frame clock
  (`DirectorFrameClock`: the film keeps real time, a late frame is
  repeated, never skipped).
- `Linkpoint/DirectorPersistence.swift` — the `linkpoint-director`
  v1 format mirror, JSON-encoded (the map, not the byte order, is
  the format): all-or-nothing load, unknown keys ignored, unknown
  enum values fail, booleans never parse as numbers.
- `Linkpoint/DirectorStore.swift` — per-account files
  `linkpoint/director/<grid>_<name>/<track>.director.json` in
  Application Support (the camera-preset / macro-script shape),
  sanitized names, corrupt file loads as nil and is left untouched.
- `Linkpoint/DirectorViews.swift` — the Director timeline sheet:
  track picker + save/delete, timeline strip (keyframe chips tap
  to select + scrub, playhead slider), playback controls (Play /
  Stop / Loop / Resume / Go to start), keyframe capture from the
  live camera at the playhead time, the selected-keyframe editor
  (time slider clamped to neighbours, segment duration, stop
  hold, view angle 30–120°), track settings (curve, picture
  format, even speed, smooth start/end, total duration, focus
  distance, key color), undo/redo 100 steps, and the recorder UI
  seam (fps 24/30/60, Record toggle, live frame index).
- `Linkpoint/SessionBridge.swift` — the Director section: published
  track / playback state / playhead / denial / validation errors /
  recording state, the account binding (loaded in `finishLogin`,
  cleared on logout), the player + undo stacks, all the sheet's
  verbs, and the teleport hook (`refreshTeleportSession` ends
  playback on a completed teleport, D66.1).
- `Linkpoint/LinkpointApp.swift` — a "Director" button + sheet
  next to Camera.

## iOS parameters (translation, never a copy)

- Touch input, single-window phone/tablet: the sheet pattern from
  Camera / Text Mode; keyframe chips tap to select + scrub; the
  playhead is a Slider; Esc does not exist — Stop ends playback
  and swiping the sheet down does the same (`onDisappear` stops).
- Safe areas / notch: a List inside a NavigationStack, default
  layout; nothing extends under the notch.
- Strict app lifecycle: no background execution — capture / play /
  scrub / save run foregrounded; the ~33 ms tick timer runs only
  while the sheet is up and playback is active; logout resets the
  player and drops the in-memory track (the files survive).
- Sandbox: Application Support is app-private; track files never
  leave it except through an explicit export (not built).

## Verification (no Xcode — Apple proof pending)

- `hidden_files/test-vectors/cycle33-ios-check.py` — the proper
  Swift scanner (strings / interpolation / comments handled):
  all 52 Swift files balanced, 0 errors; pbxproj referentially
  validated (121 definitions, 121 unique ids, 0 dangling, all 52
  files in Sources).
- `hidden_files/test-vectors/cycle33-ios-director-vectors.py` —
  125/125 pass (first run 121/125 — three harness bugs fixed
  in-session: a missing `stopAt1` parameter, a missing
  DELAY→PLAYING transition tick, and two scanner-string pins;
  the sources were right in all three). The transliteration
  checks the exact Swift logic against the core goldens:
  Catmull-Rom canonical vector (5, 11.25, 0), sampler midpoints
  (CR / straight / clamps / fov lerp / free + lens + locked
  focus), nlerp, all nine validation rules, pace (D66.23/D66.20:
  total stretch, segment-duration tail move, keyframe-time clamp),
  addKeyframe (D66.24 incl. the degenerate 0-duration-last
  duplicate, documented in the vectors), delete + re-zero, the
  full playback machine (delay, stop-hold + resume, end hold,
  loop with delay, stop/teleport return the pre-play view, scrub
  clamps, gate denials at play/scrub/mid-play, live-lock denial),
  lock smoothing 0.1052 at 60 fps, the frame clock, persistence
  round-trip + six rejection cases + JSON round-trip, roll
  round-trip (π/4), the `pos|focus|roll` spec, the store
  sanitizer, and source pins for every new file + the bridge +
  the app wiring.
- Cycle-30 regression (`cycle30-ios-u65-vectors.py`): 155/155 pass.
- OpenSim listening check: `http://127.0.0.1:9000/` answers HTTP
  404. No live login leg — Joe-gated (the core's own LIVE-LEG-OK
  stands for the verbs).

## Honest limits (never faked, never invented)

- No Xcode / swiftc compile is possible on this VM — Apple proof
  pending (first Xcode build).
- No `lp_director_*` C-ABI verbs exist yet (D66.19 proposed-only):
  the Swift player drives the camera through `updateCameraState`;
  the core machine is never called and never faked. When the
  verbs land, the bridge swaps the player for the core machine
  and the mirrors stay as the offline editor.
- The lock resolver has no scene to resolve against yet — every
  locked segment plays free (core spec §6.3: a missing target
  never aborts). The lock target stays stored on the keyframe for
  the core machine.
- Catmull-Rom tangent weighting by segment duration is unverified
  (G-U66-5); the uniform form is the pinned default.
- No in-world path drawing, no format bars / rule-of-thirds
  overlay, no free-camera + photo-window integration — all need
  the 3D view. No lock picking — setting a lock needs the
  in-world picking surface. No encoder — the recorder seam drives
  the playback clock only; Apple platform capture (ReplayKit) is
  the U-73 follow-up; ffmpeg is user-supplied, never shipped
  (D66.6).
- The region-crossing end-playback call site is the follow-up —
  the teleport hook is wired; no single region-change hook exists
  in the bridge yet.
- The RLVa gate is allow-all until U-42 plugs the real gate in;
  the closure is replaceable and denials surface in the sheet's
  banner.
- Director notices are not yet in the U-63 i18n table (core
  landing's honest limit, carried over).

## Still open

- First Xcode build, Simulator/device login, renderer remainder
  (Filament world view replacing ConnectedView).
- U-67 landing (next §14 entry in rank order), U-68–U-79 landings
  (surveys done, no queue items), U-40 landing (once O356.1
  decided), U-41–U-50 landings.
- Mirror cycle 33 (coordinator's; other platforms pending).
