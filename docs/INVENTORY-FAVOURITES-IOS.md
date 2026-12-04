# Inventory favourites + filter tabs — iOS parity spec (mirror cycle 140)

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

Slice source (read from the pc local twin `c257520`, tree
`ac5a4e02` == remote target tree):
- `app/src/main/kotlin/app/linkpoint/pc/Inventory.kt`
  (blob `e74a4a93`, 35,096 bytes) — the whole slice's logic
  (`PcInventoryFilterTab`, `inventoryItemMatchesTab`,
  `filterInventoryTreeByTab`, `PcInventoryFavourites`) plus the
  `InventoryPanel` wiring (tab row, ★ Favourite button, ★ row
  prefix, tab filter composed after the text filter).
- `app/src/main/kotlin/app/linkpoint/pc/SelfTest.kt`
  (blob `c9952df6`, 1,263,896 bytes) — `runPass2Checks`
  (:17619), the goldens this leg transliterates (the two
  "Inventory favourites + filter tabs" `p2` checks).

## What landed (code commit)

- `Linkpoint/InventoryFavourites.swift` (new) — the pure-Swift
  mirror of the slice's logic:
  - `InventoryFilterTab` — `PcInventoryFilterTab` verbatim
    (labels: "All", "★ Favourites", "Textures", "Objects",
    "Wearables", "Sound & Anim", "Scripts", "Other").
  - `inventoryItemMatchesTab` — the pc's asset-type families
    verbatim: Textures 0/57, Objects 6/49, Wearables 5/13,
    Media 1/20/21, Scripts 10, Other = everything else.
    57 is Material (pc `inventoryAssetTypeLabel`; the
    official viewer's LLAssetType, AT_MATERIAL = 57).
  - `filterVisibleEntries` — the flat-snapshot translation of
    `filterInventoryTreeByTab`: items kept by tab (+ the
    favourites set for FAVOURITES); folders survive only when
    their subtree contains a kept item (the pc's "folders
    survive only on a kept item's path", spelled with the
    snapshot's `subtreeFolderIds`). ALL returns the entries
    unchanged.
  - `InventoryFavourites` — `PcInventoryFavourites` verbatim:
    `serialize` (v1 header + one sorted UUID per line),
    `parse` (fail-open: blank / `#` / unparseable lines
    skipped), `toggle`.
  - `InventoryFavouritesStore` — the per-account store (the
    AnimeshPreferences pattern: one UserDefaults key per grid
    + avatar name, `linkpoint.inventory.favourites.<grid>:<name>`).
    The stored value is the pc's v1 serialised string, so the
    format stays shared; `save` reads back and returns false
    unless stored == written (the cycle-138 hardened-save
    precedent).
- `Linkpoint/SessionBridge.swift` — `inventoryFavouriteIds`
  (`@Published`, per-account set, loaded at login alongside
  the group snoozes, cleared in memory on logout),
  `isInventoryFavourite(itemId:)`, `toggleInventoryFavourite(itemId:)`
  (toggle + persist), `saveInventoryFavourites` (private,
  false when there is no account or the read-back differs).
- `Linkpoint/InventoryView.swift` — `@State filterTab`
  (in-memory only, like the pc's panel field); `visible`
  composes the tab filter AFTER the text search, exactly as
  the pc composes `filterInventoryTreeByTab(filterInventoryTree(tree,
  query), tab, favourites)`; a horizontally scrolling pill tab
  row under the search field (the iOS form of the pc's
  JToggleButton row — 8 tabs never fit a phone width side by
  side); starred rows carry the pc's "★ " prefix; the item
  action sheet gains a Favourite / Remove from Favourites row
  (the pc's "★ Favourite" button); the empty state names the
  active tab when the filter hides everything.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — new file
  refs, ids `...60263` (file ref) + `...60264` (build file).
- `README.md` — Mirror status, cycle 140 entry.
- `docs/INVENTORY-FAVOURITES-IOS.md` (this file) — parity
  spec with pc file:line pins and the iOS translations
  (D140.1–D140.5).

## iOS translations (D140)

- D140.1 — Persistence is per-account UserDefaults, not the
  pc's `user.dir` text file: a phone has no stable user.dir,
  and a favourites set is per-account viewer state, like the
  animesh prefs (whose `prefsKey` pattern this store copies).
  The v1 serialised format is kept byte-identical so the
  format — and the parse — is shared and vector-testable.
- D140.2 — The tab row is a horizontally scrolling pill row,
  not a ButtonGroup: 8 tabs never fit a phone width side by
  side. Selected = filled accent pill; 44 pt touch floor;
  `Filter: <label>` accessibility labels.
- D140.3 — The tree transform becomes a flat-snapshot filter:
  the iOS workspace has no tree — `resolveVisibleEntries`
  returns one folder's children (or the global search). A
  folder survives a non-ALL tab only when its subtree holds a
  kept item; in global search the same rule applies to the
  search folders. Navigation is never broken by the filter:
  a folder on a kept item's path stays tappable.
- D140.4 — The pc's "★ Favourite" button becomes an
  action-sheet row (Favourite / Remove from Favourites, star
  / star.slash icon) — a desktop toolbar button has no
  single-window phone form; the sheet is where item actions
  live on iOS. The label flips with the state, like the pc's
  status line ("Favourited X." / "Removed X from favourites.").
  The row prefix is pc-verbatim ("★ " on starred rows).
- D140.5 — The selected tab is in-memory view state only
  (the pc keeps it in a panel field too — never persisted).
  Favourites persist per account; the tab does not.

## What is NOT here, and why

- No live grid round-trip is claimed: favourites are a
  viewer-local set by design (the pc's own comment: "a viewer
  convenience, not grid state") — nothing crosses the wire.
- No folder-level starring: the pc stars items only; folders
  are never in the favourites set. A starred item's folders
  survive on its path, they are not themselves starred.
- No tab persistence across launches: the pc does not persist
  the tab either (D140.5).

## Verification

- R49i vectors (fixed `vectors.py`, no new script):
  targeted tree-mode + record-tree `--landed` (see
  `docs/MIRROR-CYCLE-140.md` for the counts).
- Proper Swift balance scanner on the three touched Swift
  files (sanity: catches imbalance).
- No Xcode compile on this VM — Apple proof pending (module
  name, `SessionBridge.inventoryFavouriteIds` export,
  `InventoryVisibleEntries` field spellings); no live session
  attach; no Simulator/device inventory run.
