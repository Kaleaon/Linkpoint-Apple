# PANELS launcher — iOS parity spec (mirror cycle 145)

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
PANELS launcher slice (slice 7, the LAST slice). Slices 1–6 were
mirrored in cycles 138–144. The O7 viewport-save keys +
atomic-save/viewport-load hunks in the same two files are O7
slice-1 material, NOT slice 7 — they were already mirrored in
cycle 138 and are not re-mirrored here. The pass-3 Asset Upload
migration visible in the pc-seed working tree (local-only,
HELD LOCAL) is NOT in `be19cf5b` and is not mirrored here.

## What slice 7 is (pc, pinned from the `c257520` blobs)

- `PcDockedWindow.kt:380-381` — `migratedPanelIds()`: ONE source
  for the legacy strip and the launcher: the O2 set (world_3d,
  chat, chat.im, friends, radar, map, offers, settings, camera,
  voice) + the O4 pass-2 set (profile, groups, transactions,
  search, inventory, mute_list, area_search, blacklist,
  animation_override, poser, photo_tools, material_editor,
  automation, text_mode). `buildLegacyStrip` (`:428`) now reads
  that set instead of its own inline O2 list.
- `PcDockedWindow.kt:406-407` — `renderPanelsLauncher(vp)`: a
  `JButton("PANELS ▾")` at the top-left of the docked root
  (6,6,110,26), `POPUP_LAYER`, rebuilt on every render; its menu
  is built on click from LIVE state (`:411` iterates
  `panelLauncherEntries()`), each entry "Close \<title\>" if open
  else the title, toggling on click (`:416`).
- `PcDockedWindow.kt:476` — `panelLauncherEntries()`: every
  migrated panel with a builder in this window, in registry order,
  bridge extras last; pure bookkeeping, selftest-pinned.
- `PcDockedWindow.kt:484` — `togglePanelFromLauncher(id)`: open
  panels close, closed panels raise.
- `PcLayoutModel.kt:188` — `mute_list` default slot FLOATING, not
  HIDDEN: HIDDEN as a default made `openPanel` a no-op (it
  restores `prevSlot ?: defaultSlot`), so the panel could never be
  raised from the launcher. FLOATING is in its allowed set.
- O4 pass 2: Groups migrates out of the strip; a closed migrated
  panel's home is the PANELS launcher (raises on click).
  Inventory is a launcher panel, not a strip slot;
  asset_upload stays in the strip (it has no registry entry
  yet).
- `SelfTest.kt:17759` — the p2 "O4 launcher" check: migrated
  panels are launcher entries and leave the strip; `asset_upload`
  stays in the strip; `mute_list` default slot is FLOATING
  (raisable). `SelfTest.kt:17316-17318` — V-O2-4 maps a closed
  migrated panel's home to LAUNCHER (STRIP → LAUNCHER →
  FLOATING). `SelfTest.kt:17449` — the guarded-builder drill:
  a throwing inventory builder yields the honest placeholder
  (now a launcher panel, not a strip slot), the window still
  opens, and the builder runs exactly once (cached placeholder,
  no re-log).

## iOS translation (D145.1–D145.7)

- D145.1 — One migrated set. `DockedSessionWindow.migratedIds`
  (`Linkpoint/DockedSessionWindow.swift`) grows by the 14 O4
  pass-2 ids, with the same comment as the pc's: one source for
  the legacy list (`legacyStripIds(builders:)`) and the launcher.
  `asset_upload` is NOT added: it stays in the strip.
- D145.2 — The launcher is a SwiftUI `Menu`, not a Swing
  `JButton` copy. `DockedSessionView.headerRow()` gains a
  `Menu("PANELS")` as its first (leftmost) item — the iOS form of
  the pc's top-left (6,6) button. The row sits inside the safe
  area (F122.1), so no notch / Dynamic Island math is needed, and
  the menu is built from live state on every render (the iOS form
  of "built on click from LIVE state": the view re-renders from
  `@ObservedObject window.state`). Each entry reads
  "Close \<title\>" while its panel is open, the title otherwise,
  and taps `togglePanelFromLauncher(id)`. 44-pt minimum target
  (F122.7 carried); accessibility label "Panels — open or close
  panels". No keyboard shortcut, no hover semantics.
- D145.3 — `panelLauncherEntries()` on `DockedSessionWindow`:
  registry order + bridge extras last, filtered to builders
  present — a line-for-line port of the pc's function. In this
  shell build the entries are world_3d, map, chat, groups,
  inventory, settings, automation, text_mode, camera, voice,
  offers (the migrated ids with builders in
  `LinkpointApp.panelBuilders()`); the other migrated ids have
  no builder yet, so they are not offered — their builders land
  with their O4 panel hosts. `chat.im` is a mode, not a builder,
  so it is not an entry (same as pc).
- D145.4 — `togglePanelFromLauncher(_:)`: open panels close,
  closed panels raise — a direct port of the pc's function
  (`closePanel` / `raisePanel`; raising a closed floating panel
  opens it in the model and presents its sheet).
- D145.5 — `DockedPanelHome` gains `.launcher`, and `home()`
  gains the LAUNCHER arm between the strip check and the
  floating fallback (STRIP → LAUNCHER → FLOATING, exactly as the
  pc SelfTest maps it). The arm reads the launcher entries (not
  just the migrated set), so a migrated panel with no builder in
  this window falls through to the floating fallback instead of
  NOWHERE. Closed offers/settings/camera/voice now map to
  `.launcher` (they were `.floating` in O2 — the same change the
  pc SelfTest made). In the default state all 25 tab ids still
  have exactly one home (`allTabIdsHaveHomes()` holds).
- D145.6 — `mute_list` default slot is FLOATING
  (`Linkpoint/LayoutModel.swift`, `sideDef("mute_list", ...)`):
  the pc's `PcLayoutModel.kt:188` carried verbatim. FLOATING is
  in its allowed set (`sideDef` defaults
  `[.left, .right, .floating, .hidden]`), and `openPanel`
  restores `prevSlot ?? defaultSlot` (`LayoutModel.swift`), so
  the no-op is fixed on iOS by the same one-word change:
  raising a never-opened mute_list now opens it FLOATING and
  presents its sheet.
- D145.7 — Guarded builder, iOS form (D-O2-IOS-7 carried):
  Swift view builders cannot throw at construction time, so
  there is no throwing-builder seam to catch. The guard that
  carries is the honest placeholder: a missing builder yields
  the "not available in this build" view, the window still
  opens, and the builder runs exactly once (cached in `built` —
  the portable half of V-O2-10). Inventory is a launcher panel
  now, not a strip slot: `legacyStripIndex("inventory") == -1`
  and `"inventory" in panelLauncherEntries()`.

## What is NOT in this slice

- The O7 viewport-save keys + atomic-save/viewport-load hunks
  in `PcLayoutModel.kt` / `PcDockedWindow.kt` (already mirrored,
  cycle 138).
- The pass-3 Asset Upload migration (local-only pc-seed stack,
  not in `be19cf5b`): `asset_upload` stays in the MORE · LEGACY
  strip on iOS, and is not a launcher entry.
- No new panel builders: profile, transactions, search,
  mute_list, area_search, blacklist, animation_override, poser,
  photo_tools, material_editor have no builder in this shell
  build yet. They left the strip by set membership, and their
  closed home is the floating fallback (their defs float) until
  their builders land — they are NOT launcher entries today,
  and the Menu does not list them. That is the pc's rule too
  (entries are filtered to builders present).
- The MORE · LEGACY list does not disappear: 9 registry ids
  (teleport, parcel, objects, notices, outfits, cache,
  diagnostics, offline_grid, grid_console) + the `asset_upload`
  bridge extra remain in it.

## Known edge (pre-existing, unchanged by this slice)

Closed friends/radar with no builder map to `.nowhere`: they
are migrated (O2), have no builder in this shell, and their
defaults are LEFT/RIGHT (not floating), so the LAUNCHER arm
(missing builder) and the floating fallback both miss. In the
default state both are open, so `allTabIdsHaveHomes()` holds;
only a user-closed friends/radar hits it. The pc SelfTest has
the same property (its V-O2-4 runs against the default state,
friends/radar open → DOCKED). Owed to the O4 panel-host work,
not fixed here.
