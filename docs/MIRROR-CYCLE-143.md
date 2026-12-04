# Mirror cycle 143 — WinUI 3 shell bootstrap (iOS)

Target: linkpoint-pc remote main
`9c58556e2ab3cc4da53d630c6f299b7bda062144` (tree `2e26023d`,
parent `5beafcae96131a9edd671317ba95d0b0c7fad85e`),
"WinUI 3 shell — CI-first hello-world (blueprint pass 3)"
(+550/−0, 16 files, committed 2026-12-04T22:09:25Z).
This cycle mirrors ONLY the native-shell bootstrap at iOS
parameters — app entry + strings catalogue + CI state.
VERIFY-ONLY: no Swift file changes — the iOS shell already
has all three, verified below. Full iOS disposition in
`docs/WINUI-BOOTSTRAP-IOS.md`.

## What landed (code commit)

- `docs/WINUI-BOOTSTRAP-IOS.md` (new) — parity spec with pc
  file/blob pins and the iOS translations (D143.1–D143.5).
  Findings: the pc commit's file list has no Strings files,
  but the catalogue files PRE-EXIST in the tree (same blob
  shas in the parent tree `e308bd1a`); the PRI lookup in
  `MainWindow.xaml.cpp` is real but untested code that
  guesses between two resource ids with a hardcoded "Login"
  fallback; winui-ci run `47439887394` on `9c58556e` is
  completed/failure (step 5 build — Windows leg owns the
  diagnosis), so no WinUI pattern is copied.
- `README.md` — Mirror status, cycle 143 entry.
- iOS pinned facts: app entry `LinkpointApp.swift:26`
  `@main`, `:32` one `WindowGroup`, `:29`/`:62–63`
  `scenePhase` observed; strings catalogue
  `Linkpoint/Localizable.xcstrings` (350 keys, 16 `login.*`
  keys, pbxproj ids `A1B2C3D4E5F600A3` ×2 /
  `A1B2C3D4E5F600A4` ×3, in Resources) — but
  `LoginView.swift` uses ZERO `String(localized:)` and the
  catalogue values differ in case from the literals, so
  wiring is owed, not landed (D143.2); CI route
  `.github/workflows/appetize.yml` — last green run 50
  (head `a20d55b3`, Dec 1), last five runs all failure, the
  latest two at step 7 "Run SwiftPM unit tests
  (LinkpointCore)", so the shell has not been re-proven
  green at the current head.

## Vectors

- R52i targeted tree-mode: 53/0/0 (`run_r52_ios_pr143` +
  `run_r52_ios_tree`).
- R52i record-tree `--landed`: 9/0/0 (3 remote blobs + 6 chain
  checks) — run by the leg against the follow-up tree created
  by the API before the ref PATCH (vectors.py
  run_r52_ios_landed, constants filled in vectors.py).
- Kept R51i `--landed` still passes 14/0/0 (cycle-142 leg);
  R51iL is superseded in vectors.py by R52iL because cycle
  143 changed one of its pinned files (README.md) — the
  cycle-142 landed state stands from that leg's 14/0/0 run.

## Pushes (PAT + Git Database API)

- Code: local `0d95894` (tree `63d07310`) → remote
  `eefa8798` (parent exactly `2579d8ce`, tree `63d07310`).
- Record: local `367847a` (tree `c64ec813`) → remote
  `11294e02` (parent exactly code remote, tree `c64ec813`).
- Follow-up: local TBD (tree TBD) → remote TBD (parent exactly
  record remote, tree TBD).
- Chain verified by gh.py compare: exactly 3 ahead / 0 behind
  `2579d8ce`.

## Verification

- gh.py commit readback (pc target: parent/tree/stats/16 files)
  + parent-tree readback (Strings files pre-exist, same blob
  shas) + blob reads (App.xaml.cpp / MainWindow.xaml.cpp /
  MainWindow.xaml / winui-ci.yml) + actions-run readback
  (winui-ci `47439887394` completed/failure on `9c58556e`)
  + Appetize runs list (last five failure) + jobs readbacks
  (latest two fail at step 7, SwiftPM unit tests).
- Targeted R52i tree-mode 53/0/0 + record-tree `--landed`
  9/0/0.
- Swift balance scan on the two pinned Swift files (inside
  R52iT); pbxproj referentially validated (xcstrings ids
  resolve: build-file ×2, file-ref ×3).
- Local tree-hash equality (iOS TBD == remote follow-up tree;
  working tree clean except the 6 pre-existing untracked) +
  OpenSim HTTP 404 + df (63 GB).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 143 (coordinator's — iOS VERIFY-ONLY; Android/Windows/
  macOS/Linux legs pending).
- LoginView catalogue wiring + the case-alignment decision
  (D143.2) — the `login.*` values vs literals table in
  `docs/WINUI-BOOTSTRAP-IOS.md` is the spec for it.
- SwiftPM unit tests (LinkpointCore) failing on the Appetize
  workflow since run 50 — investigate before the shell can be
  re-proven green at the current head.
- WinUI build failure diagnosis (Windows leg, run
  `47439887394` step 5).
- The remaining two be19cf5b bundle slices (font scaling, O4
  panels — queued).
- Apple proof: first Xcode build, Simulator/device run, live
  login leg (O-SL-1).
- (Standing list carried from cycle 142: the 96-vs-100 Shout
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
