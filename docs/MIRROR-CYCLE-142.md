# Mirror cycle 142 — adaptive quality (DeltaFPS) (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the adaptive-quality (DeltaFPS)
slice named fifth (slice 5). Slice 1 (O7-a) was mirrored in
cycle 138, slice 2 (chat modernisation) in cycle 139, slice 3
(inventory favourites + filter tabs) in cycle 140, slice 4
(minimap range rings + camera wedge) in cycle 141; the remaining
two slices (font scaling, O4 panels) queue for later cycles, not
folded in.
Full iOS disposition in `docs/ADAPTIVE-QUALITY-IOS.md`.

## What landed (code commit)

- `Linkpoint/AdaptiveQuality.swift` (new) — the pure-Swift
  mirror of the slice's logic, verbatim:
  `AdaptiveQualityDecision` (targetLevel + reason),
  `AdaptiveQualityController` (LOW_FPS 24, HIGH_FPS 55, 6 low
  samples to drop, 20 high to restore, 10-sample cooldown,
  MIN_LEVEL 0, same reasons, same `onUserPreset`), and
  `AdaptiveQualitySession` — the bridge-owned host that arms
  from the stored preferences and owns the FPS-feed seam
  (`feed(fps:)`).
- `Linkpoint/GraphicsRenderSettings.swift` —
  `GraphicsRenderPreferences.adaptiveQualityEnabled` (default
  `false`, trunk key `adaptive_quality_enabled`, in `.default`
  and `clamped()`; old stored JSON without the key still loads
  via synthesized `decodeIfPresent`).
- `Linkpoint/SessionBridge.swift` — owns
  `adaptiveQualitySession` + `@Published adaptiveQualityStatus`;
  arms at login prefs load and on every manual settings commit;
  `noteUserPreset(_:)` (manual preset re-pin),
  `feedAdaptiveFpsSample(_:)` (the FPS-feed seam — called by
  nothing yet), `applyAdaptivePreset(_:reason:)` (applies a step
  without re-arming, so the ceiling stays the user's preset).
- `Linkpoint/GraphicsSettingsView.swift` — "Adaptive quality"
  Toggle in a new Adaptive Quality (DeltaFPS) section, with a
  status line reading `bridge.adaptiveQualityStatus`; tier-chip
  taps, slider commits and Reset to Recommended all call
  `bridge.noteUserPreset(_:)`.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — new file in
  Sources + group (ids `...60265`/`...60266`, next claim block).
- `README.md` — Mirror status, cycle 142 entry.
- `docs/ADAPTIVE-QUALITY-IOS.md` (new) — parity spec with pc
  file:line pins and the iOS translations (D142.1–D142.7).

The FPS sampler stays UNWIRED: the Metal world view does not
exist yet (O116.5), so nothing feeds FPS samples and the applied
level stays at the user's preset — stated in the spec, the code
header, and the settings footnote. No frame rate is guessed.

## Vectors

- R51i targeted tree-mode: 39/0/0 (`run_r51_ios_pr142` +
  `run_r51_ios_tree`).
- R51i record-tree `--landed`: 14/0/0 (8 remote blobs + 6 chain
  checks) — run by the leg against the follow-up tree created by
  the API before the ref PATCH (vectors.py run_r51_ios_landed,
  constants filled in vectors.py).
- Kept R50i `--landed` still passes 11/0/0 (cycle-141 leg);
  R50iL is superseded in vectors.py by R51iL because cycle 142
  changed one of its pinned files (README.md) — the cycle-141
  landed state stands from that leg's 11/0/0 run.

## Pushes (PAT + Git Database API)

- Code: local `e58636e` (tree `591b142f`) → remote
  `8401e4ec` (parent exactly `5fc50a53`, tree `591b142f`).
- Record: local `5c87d45` (tree `19107d4e`) → remote
  `e0aabf0e` (parent exactly code remote, tree `19107d4e`).
- Follow-up: local TBD (tree TBD) → remote TBD (parent exactly
  record remote, tree TBD).
- Chain verified by gh.py compare: exactly 3 ahead / 0 behind
  `5fc50a53`.

## Verification

- gh.py commit readback (pc target: parent/tree/stats/13 files)
  + gh.py compare readbacks (code 1 ahead / 0 behind, chain 2
  ahead / 0 behind, final 3 ahead / 0 behind, all parents exact
  + trees matched).
- Targeted R51i tree-mode TBD/0/0 + record-tree `--landed`
  TBD/0/0.
- Swift balance scan on all touched files (inside R51iT).
- pbxproj referentially validated (both new ids resolve, file in
  Sources + group).
- Local tree-hash equality (iOS TBD == remote follow-up tree;
  working tree clean except the 6 pre-existing untracked) +
  OpenSim HTTP 404 + df (64 GB).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 142 (coordinator's — iOS LANDED; Android/Windows/macOS/
  Linux legs pending).
- The remaining two be19cf5b bundle slices (font scaling, O4
  panels — queued).
- The renderer leg: wire `feedAdaptiveFpsSample` from the Metal
  world view's frame loop (~2/sec) — until then the level stays
  at the user's preset.
- Apple proof: first Xcode build (new file + bridge/view edits),
  Simulator/device run, live adaptive step-down/restore leg.
- (Standing list carried from cycle 141: the 96-vs-100 Shout
  question — Firestorm-source confirmation owed; the wedge feed
  (D141.3 — wiring `cameraYawRadians` once a verified heading
  source exists, same claim item as ROTATE); O-136-1
  snapshot-under-pressure audit; F136-B1/F136-B2 base follow-ups;
  F120-B2 still open; O-SL-1 first Xcode build; O-SL-2 the .anim
  player; macOS cycle-88 record `c40ef47` still stranded locally,
  recovery conditional on Joe's go-ahead; XR step-2 / `6fbb043`
  still unlanded (loop's); catalogue divergence; F383.2 base half;
  U-67 IN PROGRESS; U-68 claim once U-67 lands; iOS U-51 +
  cycle-51–64 + cycle-67 + cycle-69 staged pieces landing in
  order (PhotoTools/Poser still untracked); first Xcode build,
  Simulator/device login, renderer remainder (Filament world view
  replacing ConnectedView; water draw on screen nowhere yet —
  O117.6: render the pass live once the view exists); O105.1–
  O105.6; O104.1–O104.5; O97.1/O97.2/O97.3/O97.4/O97.5/O97.6;
  O96.1/O96.2/O96.3/O96.4/O96.5/O96.6; O95.1–O95.6; O92.2/O92.3/
  O92.4; O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2; bug-report transport — LIVE now
  (Worker deployed, automated puller, big-report hook; email
  fallback only); base-seed refresh (voice-gate `5569886f`)
  owed to the main session; shared-vectors.py ruling; BugReports
  production race (flushAsync prune timing) — diagnostics-owner
  follow-up.)
