# Mirror cycle 140 — inventory favourites + filter tabs (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the inventory-favourites +
filter-tabs slice named third (slice 3). Slice 1 (O7-a) was
mirrored in cycle 138, slice 2 (chat modernisation) in cycle
139; the remaining four slices (minimap, adaptive quality, font
scaling, O4 panels) queue for later cycles, not folded in.
Full iOS disposition in `docs/INVENTORY-FAVOURITES-IOS.md`.

## What landed (code commit)

- `Linkpoint/InventoryFavourites.swift` (new) — the pure-Swift
  mirror of the slice's logic: `InventoryFilterTab` (pc labels
  verbatim), `inventoryItemMatchesTab` (pc asset-type families
  verbatim, 57 = Material), `filterVisibleEntries` (the pc tree
  transform for the flat snapshot — folders survive only on a
  kept item's path), `InventoryFavourites` (serialize / parse /
  toggle, pc v1 format verbatim), and `InventoryFavouritesStore`
  (per-account UserDefaults, the AnimeshPreferences pattern,
  read-back-verified save).
- `Linkpoint/SessionBridge.swift` — `inventoryFavouriteIds`
  (`@Published`, loaded at login, cleared in memory on logout),
  `isInventoryFavourite(itemId:)`, `toggleInventoryFavourite(itemId:)`,
  `saveInventoryFavourites`.
- `Linkpoint/InventoryView.swift` — `@State filterTab`
  (in-memory only), tab filter composed after the text search,
  scrolling pill tab row, "★ " prefix on starred rows,
  Favourite / Remove from Favourites row in the item action
  sheet, tab-aware empty state.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — new file
  refs, ids `...60263` (file ref) + `...60264` (build file).
- `README.md` — Mirror status, cycle 140 entry.
- `docs/INVENTORY-FAVOURITES-IOS.md` (new) — parity spec with
  pc file:line pins and the iOS translations (D140.1–D140.5).

## Preliminary first — cycle-139 re-push

The cycle-139 iOS leg created its GitHub commit but was killed
(VM reboot ~14:07 CST) before the ref PATCH, so this leg was
briefed to re-push local `4f998b5` first. On re-check the
re-push was NOT needed: remote main was already
`4ea5895b8fa29a1f6e9e9628f30dcce3b97d071f` (the cycle-139
follow-up), verified by an independent gh.py compare readback
— exactly 3 ahead / 0 behind `beb315ed`, trees matching the
local chain (`5cca8b80` code, `3b4e43e5` record, `83769f9d`
follow-up). The chain landed before this leg started; no push
was issued for it, and the orphan commit from the killed leg
stays unreferenced (harmless).

## Vectors

- R49i targeted tree-mode: 45/0/0 (`run_r49_ios_pr140` +
  `run_r49_ios_tree`).
- R49i record-tree `--landed`: 13/0/0 (7 remote blobs + 6 chain
  checks) — run by the leg against the follow-up tree
  (vectors.py run_r49_ios_landed, constants filled in
  vectors.py).
- Kept R48i `--landed` still passes 15/0/0 (cycle-139 leg);
  R48iL is superseded in vectors.py by R49iL because cycle 140
  changed three of its pinned files (SessionBridge, pbxproj,
  README.md) — the cycle-139 landed state stands from that
  leg's 15/0/0 run.

## Pushes

Code commit: local `7e541f78` → remote `36b55f6d`
Record commit: local `4aa3a27` → remote `08b28b87`
Follow-up commit: local TBD → remote TBD

Chain: code `36b55f6d` (tree `161801f8`, parent `4ea5895b`)
→ record `08b28b87` (tree `f9463d72`) → follow-up TBD
(tree TBD).

## Still open

- Apple proof pending: no Xcode compile (module name,
  `SessionBridge.inventoryFavouriteIds` export,
  `InventoryVisibleEntries` field spellings); no live session
  attach; no Simulator/device inventory run.
- The remaining four `be19cf5b` bundle slices (minimap,
  adaptive quality, font scaling, O4 panels) queue for later
  cycles.
