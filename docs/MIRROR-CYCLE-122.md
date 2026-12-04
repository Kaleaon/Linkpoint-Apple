# Mirror cycle 122 — iOS leg: O1 layout-model core

**Target:** O1 layout-model core (dock/panel/pack-geometry model),
LANDED on linkpoint-pc remote main
`6347fa00c229080c67719517fde72ec68e320840` (parent
`859993c18d10f29c2dc69f6de0ff0419620a9635`, tree
`d47c558ef04e320d798d33a64ef459bea0e71b8d`, committed 21:29:44 CST
Dec 3, 2026; files `PcLayoutModel.kt` +933, `SelfTest.kt` +241 —
`runO1LayoutModelChecks`, 13 vectors V-O1-1..V-O1-13). Both blobs
re-verified by recomputation against local pc-seed `c755625`
(PcLayoutModel.kt `6d3daf15c21227dce2fd0af92bfdc0592aeead64`,
43,405 bytes; SelfTest.kt `a299461da75d48c4e6f4abe5f14043644b02982f`,
1,141,215 bytes).

**Lock:** cycle-119 entry complete 21:25 CST Dec 3 + cycle-121 iOS
leg complete — clear. No loop session in flight.

## What landed

- `Linkpoint/LayoutModel.swift` (NEW — `LpDockSlot` / `LpViewport`
  / `LpRect` / `LpViewportClass` / `LpPanelDef` / `LpPanelState` /
  `LpLayoutState` / `LpPackGeometry` / `LpLayoutModel`): the full
  registry (32 entries), per-pack geometry (8 packs: 6 bridge
  verbatim + orbital / compact iOS-only), panel operations,
  rect + unobstructed-fraction math, narrow rule, validation,
  persistence schema. Pure Swift, no UIKit / SwiftUI / Filament.
- `docs/O1-LAYOUT-MODEL-IOS.md` (NEW — parity spec, base/Windows
  surface table, vectors C122.1–C122.17, gaps O122.1–O122.4).
- `docs/MIRROR-CYCLE-122.md` (NEW — this record).
- `project.pbxproj` — `LayoutModel.swift` ids `...60249` (build) /
  `...6024A` (ref); live max `...6024A`.
- `README.md` — Mirror status section, cycle-122 line.

**Pushed to remote main `2893c9ceda3ab46ce8eb0da901079b776db6a3fb`** in
the cycle-119 three-commit pattern: code
`2893c9ceda3ab46ce8eb0da901079b776db6a3fb` (local `6e8fdb2a683748441657c66beb1df255b168ff28`,
tree `82790ee42edcda2dbe892fb30bacffd499f5feb2`, parent remote head
`e0907895` re-read immediately before pushing AND remote tree
verified == local parent tree before pushing) + record
`7468bd4d0b922d5659af6c06e9f0774eaa317858` (local
`4e446759c3ffe31a0aa4a25e29bd0747136ab47b`, tree
`8efb80b09bd7f1943ad44b620a05b6ea222ca202`) + follow-up `TBD`
(local `TBD`, tree `TBD`); chain verified by independent
gh_commit.py readback (follow-up parent = record, tree == local). No macOS code written,
linkpoint-mac untouched; base-seed NOT modified (U-67 in flight;
Windows-loop Session 2 flag blocks base-seed ops).

## Findings

- **F122.1 — viewport is post-safe-area.** The shell passes the
  safe-area-inset rect; the model lays chrome out inside it and
  never adds insets of its own (no safe-area / UIKit / SwiftUI
  reference in `LayoutModel.swift`, checked C122.17).
- **F122.2 — the narrow rule is the iPhone rule.** iPhone
  portrait 390x844 is NARROW: friends collapses to 240 dp, radar
  floats at (0,242,390,360) fully inside the viewport (C122.14).
- **F122.3 — iOS-only pack geometry.** orbital mirrors polished
  (rail 320, chat 120); compact is the slim dock (rail 240, chat
  96, minimap 160, side 200–360). Reasoned defaults awaiting
  Joe's eye (O122.3).
- **F122.4 — palette resolution uses the iOS registry.**
  `Palettes.all` (28 keys incl. iOS-only cyberv / phosphor /
  obsidian_copper / celestial / frost / parchment); unknown key
  leaves the current palette unchanged (C122.16).
- **F122.5 — pack resolution uses the iOS registry.**
  `LayoutPacks.byKey` (8 packs); unknown key falls back to
  polished.
- **F122.6 — persistence keys identical to the bridge schema**
  (`layout.pack.<key>.panel.<id>.*`, schemaVersion 1); the shell
  stores them in UserDefaults.
- **F122.7 — touch.** floatPanel takes its rect from a drag
  gesture's end; minimise is a tap on the 48-pt header strip.
- **F122.8 — no SwiftUI view consumes the model yet** (O122.2);
  pure logic, not a runnable dock.
- **G-O1-2 (carried):** the 0.85 default-fraction budget is not
  met by the spec's own default — measured **0.558** at
  1920x1080 (toolbar 107,520 + chat 230,400 + Friends 289,280 +
  Radar 289,280 = 916,480 of 2,073,600). Joe/design own the
  number; nothing fudges the geometry to reach 0.85.
- **O122.4 — iPhone default fraction 0.085.** On a phone the
  default-open radar floats over most of the world. Whether the
  phone default should open radar at all (or default it to a
  sheet) is Joe/design's call — the model does NOT change the
  default-open set unilaterally.

## Verification

Vectors tree **1979/0/2** (R38 tree-mode; the 2 pending are the
standing superseded R7 pin + the R38L shas, filled after the push)
and `--landed` **1973/0/3** pre-follow-up (R38L pends on the
follow-up shas; the final count is in the Apple goal STATE.md).
Swift balance clean on LayoutModel.swift (R38 + R38T); pbxproj
referential validation passed (R38, live max `...6024A`); OpenSim
probe HTTP 404 (grid listening). No Xcode compile — Apple proof
pending (O122.1).
No live leg claimed: no SwiftUI view consumes the model yet
(O122.2). **Disk:** 53 GB free at start and end (BELOW the 55 GB
floor; no downloads — source-only + API).

## Still open

Apple proof pending (no Xcode — O122.1 first-build + live dock
leg O122.2); orbital/compact geometry awaiting Joe's eye
(O122.3); iPhone default-open set question (O122.4, Joe/design);
iOS staged pieces cycle-51–64 + 67 + 69 landing in order; U-67
IN PROGRESS (main session); U-68 claim once U-67 lands; F383.2
base half; first Xcode build, Simulator/device login, renderer
remainder (Filament world view replacing ConnectedView); O-SD-1 /
O-SD-2; O-MS-1 / O-MS-2; Vercel ingest function deploy
(bug-reporting delivery).

## Gate note for the 20-min loop

Remote Apple head is now `7468bd4d0b922d5659af6c06e9f0774eaa317858`
(code `2893c9ce`, record `7468bd4d`, follow-up `TBD`); remote pc head
`6347fa00` (the cycle-122 target); remote base head `f251ca87`
(U-67 still IN PROGRESS, NOT landed). Re-read remote heads before any push, per the
push-race rule. The working iOS tree is
`~/workspace/linkpoint-apple` (131 Swift files; the 6 untracked
cycle-53 files still in flight).
