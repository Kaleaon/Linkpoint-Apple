# Mirror cycle 144 — whole-UI font scaling (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the whole-UI font scaling
slice named sixth (slice 6). Slices 1–5 were mirrored in cycles
138–142; slice 7 (O4 panel migrations + PANELS launcher) is a
LATER cycle, not folded in.
Full iOS disposition in `docs/FONT-SCALING-IOS.md`.

## What landed (code commit)

- `Linkpoint/UiFontScale.swift` (new) — the pure-Swift
  mirror of the slice's logic: `UiFontScale.scaledSize`
  (pure; 12 pt LARGE → 15, EXTRA_LARGE → 18, SYSTEM → 12),
  the `.linkpointFont(_:)` SwiftUI token (reads the
  `linkpointTextScale` environment value, builds the font
  through `UIFontMetrics` so Dynamic Type still applies on
  top of the shell multiplier), and `UiFontScale.apply(to:
  scale:)` — the UIKit tree walk (UILabel / UITextField /
  UITextView / UIButton titleLabel), capturing each font's
  original point size on first pass in an associated object
  keyed `"linkpoint.baseFontSize"` (the same key string as
  the pc's Swing client property), returning the count.
- `Linkpoint/LoginView.swift` — all 18 font sites through
  the token (largeTitle 34, subheadline 15, caption 12,
  footnote 13 — Apple's semantic sizes, so SYSTEM renders
  exactly as before). No string touched.
- `Linkpoint/LinkpointApp.swift` — the connected session
  header (`sessionHeaderSection`) through the token
  (title2 22, body 17, caption 12, footnote 13).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — new file
  in Sources + group (ids `...60267`/`...60268`, next claim
  block).
- `README.md` — Mirror status, cycle 144 entry.
- `docs/FONT-SCALING-IOS.md` (new) — parity spec with pc
  file:line pins and the iOS translations (D144.1–D144.6).

No visible string changed anywhere (D144.4); the LoginView
catalogue case question (D143.2) is untouched. The scale
already persisted per account (cycle 43 file store), so no
second store was created (D144.1). The UIKit walk has no
live font host yet — vectors-only until one lands (D144.5).

## Vectors

- R53i targeted tree-mode: 35/0/0 (`run_r53_ios_pr144` +
  `run_r53_ios_tree`).
- R53i record-tree `--landed`: 13/0/0 (7 remote blobs + 6 chain
  checks) — run by the leg against the follow-up tree created
  by the API before the ref PATCH (vectors.py
  run_r53_ios_landed, constants filled in vectors.py).
- Kept R52i `--landed` still passes 9/0/0 (cycle-143 leg);
  R52iL is superseded in vectors.py by R53iL because cycle
  144 changed two of its pinned files (README.md,
  LinkpointApp.swift) — the cycle-143 landed state stands
  from that leg's 9/0/0 run.

## Pushes (PAT + Git Database API)

- Code: local `a7c6886` (tree `68e8d38e`) → remote
  `12736cc39139434b0535b8ee3622790ee5fc0dc8` (parent exactly
  `71cfbb96`, tree `68e8d38e`).
- Record: local `5cd96a8` (tree `7b3a8466`) → remote
  `2220a7f331aa57531451c5c9fec111a919fd1f07` (parent exactly
  code remote, tree `7b3a8466`).
- Follow-up: local TBD (tree TBD) → remote TBD (parent exactly
  record remote, tree TBD).
- Chain verified by gh.py compare: exactly 3 ahead / 0 behind
  `71cfbb96`.

## Verification

- gh.py commit readback (pc target: parent/tree/stats/13 files)
  + gh.py compare readbacks (code 1 ahead / 0 behind, chain 2
  ahead / 0 behind, final 3 ahead / 0 behind, all parents exact
  + trees matched).
- Targeted R53i tree-mode 35/0/0 + record-tree `--landed`
  13/0/0.
- Swift balance scan on all touched files (inside R53iT).
- pbxproj referentially validated (both new ids resolve, file in
  Sources + group).
- Local tree-hash equality (iOS TBD == remote follow-up tree;
  working tree clean except the 6 pre-existing untracked) +
  OpenSim HTTP 404 + df (63 GB).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 144 (coordinator's — iOS LANDED; Android/Windows/macOS/
  Linux legs pending).
- The remaining be19cf5b bundle slice: slice 7 (O4 panel
  migrations + PANELS launcher — queued for a later cycle).
- Apple proof: first Xcode build (new file + LoginView /
  session-header token wiring + UIKit walk), Simulator/device
  run, live scale switch (Large / Extra Large / System restore)
  leg; the UIKit walk's first run against a real UIKit font
  host, when one lands.
- (Standing list carried from cycle 143: LoginView catalogue
  wiring + the case-alignment decision (D143.2); SwiftPM unit
  tests (LinkpointCore) failing on the Appetize workflow since
  run 50 — investigate before the shell can be re-proven green
  at the current head; WinUI build failure diagnosis (Windows
  leg, run `47439887394` step 5); the renderer leg (wire
  `feedAdaptiveFpsSample` from the Metal world view's frame
  loop, ~2/sec, main thread per D142.9); the 96-vs-100 Shout
  question (D141.1 — Firestorm-source confirmation owed; fix
  on all five together if 100 is right); the wedge feed (D141.3
  — wiring `cameraYawRadians` once a verified heading source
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
