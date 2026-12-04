# O1 layout-model core — iOS

Mirror cycle 122. The Swift mirror of linkpoint-pc remote main
`6347fa00c229080c67719517fde72ec68e320840` (parent
`859993c18d10f29c2dc69f6de0ff0419620a9635`, tree
`d47c558ef04e320d798d33a64ef459bea0e71b8d`, committed 21:29:44 CST
Dec 3, 2026): `PcLayoutModel.kt` +933 (blob
`6d3daf15c21227dce2fd0af92bfdc0592aeead64`) + `SelfTest.kt` +241
(`runO1LayoutModelChecks`, 13 vectors V-O1-1..V-O1-13, blob
`a299461da75d48c4e6f4abe5f14043644b02982f`). Both blobs re-verified
by recomputation against local pc-seed `c755625` (the O1 commit,
parent of local HEAD `feaa2ed`).

## What landed

- `Linkpoint/LayoutModel.swift` — `LpDockSlot` / `LpViewport` /
  `LpRect` / `LpViewportClass` / `LpPanelDef` / `LpPanelState` /
  `LpLayoutState` / `LpPackGeometry` / `LpLayoutModel`: the full
  registry (32 entries), per-pack geometry, panel operations
  (open/close/minimise/un-minimise/move/float/dock/pack-switch/Zen),
  rect + unobstructed-fraction math (x-slab union area), the narrow
  rule, validation, and the `layout.pack.<key>.panel.<id>.*`
  persistence schema (schemaVersion 1). Pure Swift, no UIKit /
  SwiftUI / Filament import.
- `docs/MIRROR-CYCLE-122.md` — the cycle record.
- `project.pbxproj` — `LayoutModel.swift` build + file refs
  (`...60249` / `...6024A`; live max `...6024A`).
- README — status line under "Stack" (O1 row).

## Decisions (iOS translation, never a copy)

- **F122.1 — viewport is post-safe-area.** The shell passes the
  safe-area-inset rect (notch / Dynamic Island / home indicator
  excluded) and the model lays chrome out inside it. The model
  itself is inset-agnostic: dp, width/height < 1 clamp to 1, same
  as the bridge model.
- **F122.2 — the narrow rule is the iPhone rule.** An iPhone
  portrait viewport (~390 pt) is NARROW, so the RIGHT dock's panels
  float rather than clipping. iPad landscape is WIDE and docks
  normally. V-O1-12 is transliterated at 390x844 (C122.4).
- **F122.3 — iOS-only packs get iOS geometry.** The 6 bridge packs
  carry the bridge geometry verbatim. `orbital` and `compact`
  (Theme.swift, no bridge counterpart) have iOS-only reasoned
  defaults: orbital mirrors polished (floating canopy, same
  chrome); compact is the slim dock (240-dp rail, 48-dp bars,
  96-dp chat, 160-dp minimap, 200–360-dp side docks). Awaiting
  Joe's eye (O122.3), in the same spirit as the bridge model's own
  [R] reasoned defaults.
- **F122.4 — palette resolution consults the iOS registry.**
  `resolvedPaletteKey` checks `Palettes.all` (28 keys, incl. the
  iOS-only cyberv / phosphor / obsidian_copper / celestial /
  frost / parchment), not the PC key list. Unknown key leaves the
  current palette unchanged (V-O1-2).
- **F122.5 — pack resolution consults the iOS registry.**
  `resolvedPackKey` uses `LayoutPacks.byKey` (8 packs); an unknown
  pack key falls back to polished, the iOS default.
- **F122.6 — persistence keys are identical to the bridge schema**
  (`layout.pack.<key>.panel.<id>.*`, schemaVersion 1), so a layout
  file is portable across shells. The shell stores them in
  UserDefaults; the store is the shell's choice, the keys are the
  model's.
- **F122.7 — touch.** `floatPanel` takes its rect from a drag
  gesture's end point; minimise is a tap on the 48-pt header strip;
  the model carries no hover semantics.
- **F122.8 — no SwiftUI view consumes the model yet** (O122.2).
  This file is pure logic, not a runnable dock.

## Spec correction carried verbatim (G-O1-2)

The spec §9 V-O1-1 threshold (default-state unobstructed fraction
>= 0.85 on 1920x1080) is NOT attainable with the spec's own §4.2
default-open set + §5.2 geometry: toolbar (1920x56) + chat bar
(1920x120) alone cover 16.3% of the viewport, and Friends + Radar
at 320 dp each bring the default to 44.2% covered — the measured
fraction is **0.558**. V-O1-1 asserts the true measured value and
records the shortfall as Joe/design's call (G-O1-2: the 85% number
is mobile-stated; Joe/design own the desktop number). Nothing here
fudges the geometry to reach 0.85. Do NOT "fix" the model to hit
0.85.

## Base / Windows surface table

| Bridge surface (`PcLayoutModel.kt`) | iOS surface (`LayoutModel.swift`) | Note |
|---|---|---|
| `LpDockSlot` (7 cases) | `LpDockSlot` (7 cases, `String` raw values = Kotlin names) | raw values keep persistence keys identical |
| `LpViewport` / `LpRect` | `LpViewport` / `LpRect` | same clamping |
| `LpViewportClass` | `LpViewportClass` | same 720-dp breakpoint |
| `LpPanelDef` (12 fields) | `LpPanelDef` (12 fields) | `Set<LpDockSlot>` allowed slots |
| `LpPanelState` (9 fields) | `LpPanelState` (9 fields) | `prevSlot` / `prevFloatRectDp` nil while open |
| `LpLayoutState` (5 fields) | `LpLayoutState` (5 fields) | Equatable: Zen round-trip is byte-identical |
| `LpPackGeometry` (13 fields) | `LpPackGeometry` (13 fields) | + orbital / compact rows (F122.3) |
| `REGISTRY` (32) | `registry` (32) | same ids, codes, titles, slots, flags |
| `GEOMETRY` (6 packs) | `geometry` (8 packs) | 6 verbatim + 2 iOS-only (F122.3) |
| `MIN_UNOBSTRUCTED_FRACTION` 0.85 | `minUnobstructedFraction` 0.85 | the budget, not the measured value |
| `HEADER_STRIP_DP` 48 | `headerStripDp` 48 | |
| `NARROW_BREAKPOINT_DP` 720 | `narrowBreakpointDp` 720 | |
| `MIN_WORLD_WIDTH_DP` 240 | `minWorldWidthDp` 240 | |
| `FLOAT_CASCADE_DP` 24 | `floatCascadeDp` 24 | |
| `geometryFor` / `resolvedPackKey` | same names | iOS registries (F122.4/F122.5) |
| `resolvedPaletteKey` | same name | iOS palette set (F122.4) |
| `viewportClass` | same name | |
| `defaultState` | same name | applies the narrow rule |
| `sideDockWidth` / `defaultSizeFor` | same names | lcars 76 clamps to 240 |
| `clampFloatRect` | same name | |
| `openPanel` / `closePanel` | same names | HIDDEN + prevSlot/prevFloatRectDp |
| `minimisePanel` / `unminimisePanel` | same names | 48-dp strip |
| `movePanel` / `floatPanel` / `dockPanel` | same names | illegal slot falls back to default; docking discards the float rect |
| `applyPack` | same name | open panels stay open, sizes re-derive |
| `setZen` | same name | flag only, never mutates panels |
| `visiblePanels` | same name | none in Zen |
| `dockWidth` / `panelRect` / `sideStack` | same names | stacked docks split height equally after 48-dp strips |
| `chromeRects` | same name | toolbar strip + minimap corner |
| `unionArea` (x-slab sweep) | same name | exact integer union |
| `unobstructedFraction` | same name | 1.0 in Zen |
| `applyNarrowRule` | same name | RIGHT dock floats when the world floor fails |
| `validate` | same name | duplicate ids, reserved slots, BASE, geometry |
| `toProperties` / `fromProperties` | same names | fail-open, schemaVersion > 1 loads defaults |
| `runO1LayoutModelChecks` V-O1-1..13 | R38.3 transliteration (Python) + C122.1–C122.13 below | Swift has no test target wired for this file yet; the vectors run as Python transliteration of the Swift logic, pinned to the bridge blobs |

## Test vectors (C122.1–C122.13 — transliterations of V-O1-1..V-O1-13)

Viewport 1920x1080 unless noted. All asserted by R38.3 in
`vectors.py` (Python transliteration of `LayoutModel.swift`,
pinned to the bridge blobs).

- **C122.1 (V-O1-1):** default state validates empty for all 8
  iOS packs (6 bridge + orbital + compact); default-open set is
  exactly {world_3d, chat, friends, radar}; measured
  unobstructed fraction **0.558** (toolbar 107,520 + chat 230,400
  + Friends 289,280 + Radar 289,280 = 916,480 of 2,073,600; the
  minimap sits fully inside Radar's rect and adds nothing) —
  below the 0.85 budget (G-O1-2, not a model failure).
- **C122.2 (V-O1-2):** unknown pack key → polished defaults;
  unknown palette key → current palette unchanged ("ink" stays
  "ink"); an iOS-only palette key (e.g. "cyberv") IS adopted.
- **C122.3 (V-O1-3):** close/reopen round-trip — friends closes
  to HIDDEN (prevSlot LEFT), fraction rises to 0.698 (past 0.69),
  reopen restores LEFT at 320 dp.
- **C122.4 (V-O1-4):** move/float/dock round-trip — inventory
  LEFT → FLOATING (480x360 at 100,100) → RIGHT ends at 320 dp
  with no stale float rect.
- **C122.5 (V-O1-5):** minimise — friends collapses to a 48-dp
  strip (fraction 0.690), un-minimise restores the 904-dp height.
- **C122.6 (V-O1-6):** persistence round-trip —
  `fromProperties(toProperties(s)) == s` for a non-trivial state
  (inventory open, teleport floating, friends minimised, radar
  closed); per-pack namespacing keeps two packs' states
  independent (polished vs lcars keys).
- **C122.7 (V-O1-7):** fail-open — schemaVersion 99 loads
  whole-layout defaults; unknown slot/id/negative size fall back
  per-panel and validate stays empty; radar's illegal BASE slot
  falls back to RIGHT.
- **C122.8 (V-O1-8):** pack switch polished → lcars —
  chat/friends/radar stay open, friends re-derives to the 240-dp
  minimum, nothing closes; chat height stays 120.
- **C122.9 (V-O1-9):** Zen round-trip — Zen on gives fraction
  1.0 and no visible panel; Zen off restores the identical state.
- **C122.10 (V-O1-10):** registry completeness — 21 design
  screens with canonical codes, 11 bridge extras codeless, 32
  entries, ids distinct, default slots allowed. (LOGIN excluded
  by D-O1-4, so 21 design entries.)
- **C122.11 (V-O1-11):** reserved slots — nothing claims TOP,
  only chat claims BOTTOM, only world_3d claims BASE, world_3d
  has no panel rect.
- **C122.12 (V-O1-12):** narrow viewport — 700 dp reports
  NARROW, friends collapses to 240 dp, radar floats inside the
  viewport.
- **C122.13 (V-O1-13):** floating clamp — half-off rect
  (1800,900,480,360) pulls to (1440,720,480,360); oversize rect
  shrinks to the viewport (0,0,1920,1080); floatPanel clamps the
  same way.

## iOS-only vectors (C122.14–C122.17)

- **C122.14 — iPhone portrait 390x844:** reports NARROW;
  friends collapses to 240 dp; radar floats at (0,242,390,360)
  fully inside the viewport; measured unobstructed fraction
  **0.085** (floating radar covers most of the phone screen).
  The phone default is far below the 0.85 budget — see O122.4.
- **C122.15 — iOS-only packs:** orbital geometry mirrors
  polished (rail 320, chat 120); compact geometry is the slim
  dock (rail 240, chat 96, minimap 160, side 200–360); both
  validate empty and both resolve by key (no polished fallback).
- **C122.16 — iOS palette set:** all 28 `Palettes.all` keys are
  adopted by `resolvedPaletteKey`; an unknown key leaves the
  current palette unchanged; blank/nil keeps the current palette.
- **C122.17 — safe-area contract (F122.1):** the model takes the
  viewport as given and never adds insets of its own — the doc
  pins that the shell passes the post-safe-area rect; no code in
  `LayoutModel.swift` references safe areas, UIKit, or SwiftUI
  (checked by R38.3).

## Gaps / open items

- **G-O1-2 (carried):** the 0.85 default-fraction budget is not
  met by the spec's own default (0.558 measured). Joe/design own
  the number.
- **O122.1 — Apple proof pending.** No Xcode compile on this VM;
  first Xcode build settles the Swift (first-build pins: the
  `LpLayoutState`/`LpPanelState` Equatable synthesis, the
  `Set<LpDockSlot>` literal in `sideDef`, the `Int.min` sentinel
  in `unionArea`).
- **O122.2 — no SwiftUI view consumes the model yet.** The dock
  view / world view wiring is the next chunk; this file is pure
  logic.
- **O122.3 — orbital / compact geometry awaits Joe's eye**
  (F122.3 reasoned defaults).
- **O122.4 — iPhone default fraction 0.085.** On a phone the
  default-open radar floats over most of the world. Whether the
  phone default should open radar at all (or default it to a
  sheet) is Joe/design's call — the model does NOT change the
  default-open set unilaterally.

## Verification

Vectors R38 tree-mode **1979/0/2** (the 2 pending are the standing
superseded R7 pin + the R38L shas, filled after the push; see
`vectors.py`): R38.1 target-commit pins (parent/tree/stats/blobs),
R38.2 bridge-blob pins (registry codes, geometry table, 0.558,
HIDDEN closed shape, palette rule), R38.3 Swift transliteration
C122.1–C122.17 + balance + pbxproj + doc pins, R38T tree state.
`--landed` count: **1973/0/3** pre-follow-up (R38L pends on the
follow-up shas; the final count is in the Apple goal STATE.md).
No Xcode compile — Apple proof pending.
OpenSim probe HTTP 404 (grid listening). Disk 53 GB free (BELOW
the 55 GB floor; no downloads — source-only + API).
