# O5 layout-pack switcher — iOS

Mirror cycle 131. The SwiftUI mirror of linkpoint-pc remote main
`67d11c48` (parent `f02e37ba8249d90477cbf76410080d1c92785a10`, tree
`88ed49d53bb8095bc737386a069e3df2a8ad9bbf`, committed
2026-12-04T06:05:36 CST): `PcLayoutModel.kt` +27/−2 (blob
`1c2ab17283d9e189a6f13f57a7c11b95ad82c5f4` —
`fromPropertiesForPack` + the merge-save's loader half),
`PcDockedWindow.kt` +69/−4 (blob
`90f73a8d0a55fab11cec7c9fc71849599bbffb1c` — `switchPack` +
`chromePlacementFor` + the named-pack loader + the merge-save),
`Main.kt` +48/−3 (blob `8c52739659a7aa6b00c6089b71ce4ab99908c804` —
Settings combo extension + header quick-switcher combo),
`SelfTest.kt` +297 (blob `641d3354d51753f59523816b8f6c2a6cbd912735`
— `runO5LayoutPackSwitchChecks`, 13 checks V-O5-1..12 + the
count check). All four blobs re-verified by recomputation
against the remote commit (R42.1). Local reference: pc-seed
`7b0b330` (same tree `88ed49d5`, same author date — the push
recreated the commit, so the local sha differs while the
content is identical). Spec:
`~/workspace/goals/linkpoint-viewer-for-windows-continual-development/hidden_files/o5-layout-pack-switcher-spec.md`.

## What landed

- `Linkpoint/LayoutModel.swift` — the O5 model delta only:
  `fromPropertiesForPack` loads the NAMED pack's namespaced keys
  (C-O5-7: the pre-O5 `fromProperties` read `layout.packKey` from
  the map, so a switch into lcars loaded polished's stored
  panels); `fromProperties` itself is unchanged in behaviour
  (V-O1-6/7 depend on it) — both share
  `fromPropertiesOrDefaults`, and the schemaVersion > 1 fallback
  is the named pack's defaults when a pack is named.
- `Linkpoint/DockedSessionWindow.swift` — `switchPack(_:paletteKey:defaults:)`
  (resolve unknown → polished, no-op on the current pack, load
  the target pack's stored state or its defaults on first use,
  carry session-level zen + palette across, `applyPack` repair
  pass, transition); `chromePlacementFor(_:)` (placement as data,
  keyed by `navChrome` — C-O5-5); `loadLayoutState` loads the
  named pack's keys; `saveLayoutState` MERGE-saves (drops only
  this pack's stale keys, every other pack's keys survive);
  `DockedSessionView` gains the O5 header row — Zen toggle +
  layout-pack menu Picker in the toolbar strip the model already
  reserves, visible in Zen too (D-O5-9).
- `Linkpoint/LinkpointApp.swift` — `DockedSessionHost` gains the
  one handler (D-O5-5): `.onChange(of:
  bridge.appearanceLayoutKey)` calls `window.switchPack(key)`
  when the key differs, so every pack change (Appearance sheet
  tile, header quick-switcher) follows the same path. The tabbed
  window has no host, so the same tap is theme-only there
  (V-O5-10); the login window never builds a host (D-O5-11).
- No `docs/MIRROR-CYCLE-131.md` record file (cycle-123 pattern):
  the landing record lives in MIRROR-STATE.md / the coordinator's
  close.
- README — status line under "Mirror status" (O5 row).

## Decisions (iOS translation, never a copy)

- **D-O5-3 (per-pack memory) — UserDefaults dictionary, not a
  properties file.** The store is the shell's choice (F122.6);
  the keys are the bridge schema
  (`layout.pack.<key>.panel.<id>.*`, schemaVersion 1), so a layout
  stays portable across shells. The merge-save reads the stored
  dictionary, drops only `layout.pack.<currentPack>.*` keys, and
  writes the new state back — other packs' states survive. A
  non-string value in the stored dictionary is dropped by the
  merge (the loader fails open to defaults on it anyway —
  V-O2-9's garbage case).
- **D-O5-5 (two surfaces, one handler) — the handler is
  `bridge.setLayout` + the host's onChange.** The Appearance
  sheet's tile grid (§2.1's Settings combo, iOS form) and the
  header quick-switcher both call `bridge.setLayout(key)`, which
  persists the key to the account file and publishes
  `appearanceLayoutKey`; the host's onChange calls
  `switchPack` on the live docked window. The theme re-resolves
  from the same published key in the same runloop turn — that is
  D-O5-10's geometry-first/theme-second order in SwiftUI form:
  the two halves are driven by one key change, the persisted
  model state is valid either way, and a split heals at next
  login (load reads the persisted key), the same fail-open shape
  as the bridge. The Picker's selection binding reads
  `window.state.packKey` and writes through `setLayout`, so the
  two surfaces cannot drift.
- **D-O5-9 (Zen composition) — the header row stays visible in
  Zen.** Zen hides the docks, the minimap corner and the legacy
  list, exactly as before; the header row is frame chrome and
  stays, with the note "Layout applies when Zen is off" beside
  the Picker. The Zen button in the row is the way back out
  (the old Zen branch's standalone "Exit Zen" button is gone —
  the row owns it now, in both modes).
- **§2.2 (header quick-switcher) — a menu Picker, not a combo
  box.** iOS has no JComboBox; the Picker lists the same items
  in the same order as the Appearance sheet (`LayoutPacks.all`,
  "Name (key)"), docked mode only (it lives in
  `DockedSessionView`, which only exists when the flag is on).
  The tooltip equivalent is the selected pack's subtitle,
  exposed as the Picker's accessibility hint (data, not copy).
  Touch-first: Button + menu Picker, 44-pt minimum targets
  (F122.7 carried). No keyboard shortcut in O5 (G-O5-4).
- **C-O5-4 (320 → 240) — carried verbatim.** The lcars rail is
  76 dp but clamps to the 240-dp minimum (`sideDockWidth`), so a
  320-dp friends dock re-derives to 240 on switch. V-O5-3
  asserts 240.
- **C-O5-6 (no sideDockMaxWidthDp shrink) — carried verbatim.**
  Floating rects clamp to the VIEWPORT only (O1 V-O1-13);
  V-O5-8 asserts the viewport clamp on the switch path.
- **C-O5-8 (repair pass is a no-op by construction) — carried
  verbatim.** The forced loader already returns the requested
  pack with clamped rects and `render()` reads live
  `geometryFor()`; the `applyPack` call is kept to pin the
  sequence.
- **C-O5-5 (navChrome re-homing has no movable component) —
  carried verbatim.** The header row is frame chrome (D-O5-8)
  and the chat bar is a panel, so there is nothing to re-parent
  today. `chromePlacementFor` is placement data, pinned by
  V-O5-11; the component move waits on a toolbar component
  existing. The iOS-only packs land in the table by construction
  (orbital → `.orbitalHud`, compact → `.compactDock`).
- **V-O5-5 (palette orthogonality) — model half in the mirror,
  WCAG half pinned at the enforcement point.** The Python mirror
  asserts the palette is unchanged for every ordered pack pair
  (8 × 7, model level). The WCAG half is Swift-side:
  `buildLinkpointScheme` routes ink/ink2/pri/sec/tert/err
  through `ColorContrast.ensureMinContrastAgainstBoth` (Theme.swift
  :545–577) — the resolve-time enforcement the bridge vector
  checks per token. A full 30-palette × 8-pack resolve matrix is
  a first-Xcode-build check (the values are data, the
  enforcement is the function), not faked here.
- **V-O5-10 (tabbed theme-only) — the host is the branch.**
  There is no `dockedWindow != null` check on iOS; the branch
  is structural — `ContentView` builds `DockedSessionHost` only
  when the flag is on, and only the host observes
  `appearanceLayoutKey`. A pack tap with the flag off changes
  the persisted key + the resolved theme and creates no layout
  state; the next docked login opens in the new pack (the
  intended pre-selection path, spec §3.2).
- **iPhone narrow rule on switch (F122.2 carried).** An iPhone
  portrait viewport (~390 pt) is NARROW, so V-O5-9 is
  transliterated at 390×844 as well as at the bridge's 700-dp
  viewport: side docks at the 240-dp minimum, the RIGHT dock's
  panels FLOATING, nothing clipped.

## Carried bridge decisions (unchanged)

D-O5-1 (switcher lists `ALL`, never a hardcoded count — the
Picker iterates `LayoutPacks.all`, so the 9-pack extension
arrives with no switcher change); D-O5-2 (live switch, no
relogin, no window rebuild — the flag is still read once at
session-window build time); D-O5-4 (first use is the pack's
defaults, never a copy of the current pack); D-O5-6 (unknown
key → polished, never throws); D-O5-7 (palette orthogonal —
the switcher takes a pack key only); D-O5-10 (fail-open, never
half-applies); D-O5-11 (login picker is theme-only);
D-O5-12 (the 3D BASE never re-renders its content on a switch
— only its visible rect changes); D-O5-13 (the MORE · LEGACY
strip is pack-independent — the strip rebuilds on every
transition from migration state, never from the pack).

## Test vectors (C131.1–C131.12 — transliterations of V-O5-1..V-O5-12)

Run in vectors.py as R42 (Python mirror of the model +
adapter over a UserDefaults-shaped dict store):

- **C131.1 (V-O5-1)** Switch loads the target pack's stored
  state: polished A (friends LEFT + inventory RIGHT) and lcars
  B (friends closed + map RIGHT) persist per pack in one merged
  dictionary; switch A→B yields exactly B's open set, B→A
  yields exactly A's.
- **C131.2 (V-O5-2)** First use is defaults: no stored state
  for metro → switch yields `defaultState("metro")` exactly.
- **C131.3 (V-O5-3)** `applyPack` on the switch path: open set
  preserved across polished → lcars; friends re-derives
  320 → 240 (C-O5-4); chat bar stays 120.
- **C131.4 (V-O5-4)** Unknown key → polished, no throw;
  `fromPropertiesForPack` with a junk map + "nope" loads
  polished defaults and validates empty.
- **C131.5 (V-O5-5)** Palette unchanged across switch for
  every ordered pack pair (8 × 7, model level); the WCAG half
  is the Swift pin (see Decisions).
- **C131.6 (V-O5-6)** Zen composition: Zen on + switch
  polished → lcars keeps zen on with no visible panel and the
  stored pack lcars; Zen off shows the lcars geometry,
  byte-identical to the stored lcars state.
- **C131.7 (V-O5-7)** Persistence round-trip across two
  switches: A → B → A restores A's stored state byte-identical
  (merged dictionary + merged map; namespaced keys do not
  collide).
- **C131.8 (V-O5-8)** Floating re-clamp on the switch path:
  a stored lcars teleport rect half off-viewport pulls fully
  inside on switch (1920×1080: (1800, 900, 600, 400) →
  (1320, 680, 600, 400)); an oversize rect shrinks to the
  viewport ((−100, −50, 2500, 1400) → (0, 0, 1920, 1080)).
  No sideDockMaxWidthDp shrink (C-O5-6).
- **C131.9 (V-O5-9)** Narrow viewport switch: 700-dp viewport,
  switch into lcars → side docks at the 240-dp minimum, radar
  FLOATING, nothing clipped; and at the iPhone 390×844
  viewport the same rule floats the RIGHT dock. One measured
  divergence, pre-existing O1 loader behaviour, not an O5
  regression: at 390 pt the switched-in state is NOT
  byte-identical to `defaultState("lcars")` — the loader clamps
  a stored width to the viewport (O1 §7 out-of-range clamp),
  so a closed floating-default panel loads at w=390, not the
  480-dp default. The vector asserts the fields there, not
  whole-state equality.
- **C131.10 (V-O5-10)** Tabbed-window switch is theme-only:
  a pack change with no live host changes the persisted key
  and the resolved theme and leaves a live docked window's
  layout state untouched (asserted at the structural level:
  only the host observes `appearanceLayoutKey`).
- **C131.11 (V-O5-11)** `navChrome` table completeness: every
  pack in `ALL` (all 8, incl. the iOS-only orbital/compact)
  maps to a defined chrome placement; the mapping is keyed by
  `navChrome`, not by pack key (a synthetic TOP_PIVOT pack
  lands in the top strip).
- **C131.12 (V-O5-12)** Corrupt target-pack state fails open:
  schemaVersion 99 loads the named pack's defaults; unknown
  slot/id/negative size fall back per-panel and validate stays
  empty.
- **C131.13** The whole vector set ran (12 vectors + the count
  check).

## Gaps / open items

- **G-O5-7 (light-palette × lcars visual check) — owed to the
  Joe-run.** Resolve flips ink for this pair; the visual proof
  must open it explicitly (light palette + lcars pack, docked
  window) and confirm the frame is readable. No Xcode on this
  VM — Apple proof pending.
- **Joe-run visual proof (O5-e) — owed.** Switch through all
  eight packs in the docked window (six bridge + two iOS-only);
  confirm Friends/Radar/Chat keep their open state per pack;
  switch twice (A→B→A) and confirm the layout returns; Zen on
  + switch + Zen off; light palette + lcars; narrow window +
  switch into lcars.
- **O5-d (toolbar contents move) — follow-up, not this leg.**
  `chromePlacementFor` is data; the component re-parent waits
  on a toolbar component existing (C-O5-5).
- **G-O5-3 (header control type) — Joe's eye.** A menu Picker
  beside ZEN is this leg's choice; a popup menu or pack strip
  is a one-control swap, never a handler change.
- **G-O5-4 — no keyboard shortcut for pack switch in O5.**
- **First-Xcode-build pins (new this leg):** the
  `@EnvironmentObject` bridge reads in `DockedSessionView` /
  `DockedSessionHost`, the menu `Picker` with a `Binding` whose
  setter calls `bridge.setLayout`, the `.onChange(of:)` wiring,
  and the 30-palette × 8-pack WCAG resolve matrix (V-O5-5's
  full half).
- **The old Zen branch's standalone "Exit Zen" button is gone**
  — the header row owns the Zen toggle now, in both modes.
  The row sits in the toolbar strip (y 8..52); it must not
  collide with the MORE · LEGACY button on narrow phones —
  the legacy button is already off-screen left at 390 pt
  (pre-existing, x = width − dockWidth − 140 < 0).

## Verification

- Code commit `f751f877` (parent `4585b0bb`), 5 files.
- Vectors R42 `--landed`: 2,131 passed / 0 failed / 2 pending
  (standing pins, flagged). R42 tree-mode counts not recorded by the
  leg (timeout mid-follow-up).
- Record commit: e0c5810f (remote; local twin 774ff60).
- No Xcode compile — Apple proof pending; no live leg claimed.
