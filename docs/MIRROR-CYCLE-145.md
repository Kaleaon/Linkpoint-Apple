# Mirror cycle 145 — O4 panel migrations + PANELS launcher (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the O4 panel migrations +
PANELS launcher slice (slice 7, the LAST slice of the bundle).
Slices 1–6 were mirrored in cycles 138–144. The O7
viewport-save keys + atomic-save/viewport-load hunks in the same
files are NOT slice 7 (already mirrored, cycle 138). The pass-3
Asset Upload migration in the pc-seed working tree is local-only
(HELD LOCAL), not in `be19cf5b`, and is not mirrored here.
Full iOS disposition in `docs/PANELS-LAUNCHER-IOS.md`.

## What landed (code commit)

- `Linkpoint/DockedSessionWindow.swift` — `migratedIds` grows by
  the 14 O4 pass-2 ids (one source for the legacy list and the
  launcher, D145.1); `DockedPanelHome` gains `.launcher` and
  `home()` gains the LAUNCHER arm between the strip check and the
  floating fallback (STRIP → LAUNCHER → FLOATING, D145.5);
  `panelLauncherEntries()` — registry order + bridge extras last,
  filtered to builders present (D145.3); `togglePanelFromLauncher`
  — open closes, closed raises (D145.4); `DockedSessionView`
  gains a `Menu("PANELS")` as the first (leftmost) item of the
  header row, built from live state, "Close \<title\>" while open
  (D145.2). In this shell build the entries are world_3d, map,
  chat, groups, inventory, settings, automation, text_mode,
  camera, voice, offers.
- `Linkpoint/LayoutModel.swift` — `mute_list` default slot
  FLOATING, not HIDDEN (D145.6): the one-word fix that makes
  `openPanel` raise it instead of no-op'ing.
- `README.md` — Mirror status, cycle 145 entry.
- `docs/PANELS-LAUNCHER-IOS.md` (new) — parity spec with pc
  file:line pins and the iOS translations (D145.1–D145.7).

No new Swift files, so no pbxproj change and no new id claims.
No visible string changed anywhere; the MORE · LEGACY list
shrinks to 9 registry ids + `asset_upload` and does not
disappear. `asset_upload` stays in the strip (pass 3 migrates
it later). The guarded-builder rule carries in its iOS form
(missing builder → honest placeholder, builder runs once,
cached — D145.7).

## Vectors

- R54i targeted tree-mode: 26/0/0 (`run_r54_ios_pr145` +
  `run_r54_ios_tree`).
- R54i record-tree `--landed`: TBD/0/0 (5 remote blobs + 6
  chain checks) — run by the leg against the follow-up tree
  created by the API before the ref PATCH (vectors.py
  run_r54_ios_landed, constants filled in vectors.py).
- Kept R53i `--landed` still passes 13/0/0 (cycle-144 leg);
  R53iL is superseded in vectors.py by R54iL because cycle 145
  changed one of its pinned files (README.md) — the cycle-144
  landed state stands from that leg's 13/0/0 run. The full
  R1–R54i suite ran 2593/24/2 in tree mode; 23 of the failures
  are pre-existing stale pins (R3 absolute line counts — the
  file was already 1057 lines at HEAD vs the 1014 pin before
  this cycle touched it; R4 tree-state; R43 trunk material
  checks; R45T/R47T asserting cycle-133/137 heads) and the
  24th was R54iT.specDoc, fixed in-leg (targeted re-run
  26/0/0). The full-suite staleness is a vectors.py maintenance
  item (the shared-vectors.py ruling, still open), not a
  regression from this cycle.

## Pushes (PAT + Git Database API)

- Code: local `20124c1` (tree `8fdf7a73`) → remote
  `8090422f296c99bd8c121c780e1a6124a470a3c0` (parent exactly
  `d56d4c48`, tree `8fdf7a73`).
- Record: local TBD (tree TBD) → remote TBD (parent exactly
  code remote, tree TBD).
- Follow-up: local TBD (tree TBD) → remote TBD (parent exactly
  record remote, tree TBD).
- Chain verified by gh.py compare: code 1 ahead / 0 behind
  `d56d4c48`; record and follow-up TBD.

## Verification

- gh.py commit readback (pc target: parent/tree/stats/13 files)
  + gh.py compare readback (code 1 ahead / 0 behind, parent
  exact + tree matched; chain 2 ahead / 0 behind and final 3
  ahead / 0 behind TBD after the record + follow-up pushes).
- Targeted R54i tree-mode 26/0/0 + record-tree `--landed`
  TBD/0/0.
- Swift balance scan on all touched files (inside R54iT).
- Local tree-hash equality (iOS TBD == remote follow-up tree;
  working tree clean except the 6 pre-existing untracked) +
  OpenSim HTTP 404 + df (62 GB).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 145 (coordinator's — iOS LANDED; Android/Windows/macOS/
  Linux legs pending).
- Apple proof: first Xcode build (PANELS Menu + launcher
  entries/toggle + mute_list FLOATING default + `.launcher`
  home arm), Simulator/device run, live toggle leg (open a
  launcher panel from the Menu, close it from the Menu, raise
  mute_list from never-opened).
- The closed-friends/radar `.nowhere` edge (pre-existing O2,
  unchanged by this slice — see `docs/PANELS-LAUNCHER-IOS.md`):
  owed to the O4 panel-host work.
- (Standing list carried from cycle 144: LoginView catalogue
  wiring + the case-alignment decision (D143.2); SwiftPM unit
  tests (LinkpointCore) failing on the Appetize workflow since
  run 50 — investigate before the shell can be re-proven green
  at the current head; WinUI build failure diagnosis (Windows
  leg, run `47439887394` step 5); the renderer leg (wire
  `feedAdaptiveFpsSample` from the Metal world view's frame
  loop, ~2/sec, main thread per D142.9); the 96-vs-100 Shout
  question (D141.1 — Firestorm-source confirmation owed; fix on
  all five together if 100 is right); the wedge feed (D141.3 —
  wiring `cameraYawRadians` once a verified heading source
  exists, same claim item as ROTATE); O-136-1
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
