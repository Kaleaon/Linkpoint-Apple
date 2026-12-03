# Mirror cycle 83 — iOS leg record (PR #15 AISv3 inventory mutations + item actions)

- Target: Android merge PR #15 `e2a91ee21362cc75381f363789100a21cff1e369`
  ("feat(inventory): wire AISv3 inventory mutations and item actions
  in InventoryScreen", parents `03109733` + `8c7f03f7`, tree
  `c981d320`, merged 2026-12-03T01:27:39Z). Merge diff vs first
  parent verified via the GitHub API (20 files; 7 commits: feature
  `4b77db0b`, lint fix `09dffeb2a7`, 5 main-merges).
- HARD RESTRICTION s287 honoured: PR #6's merge `9d206282` was
  NOT fetched, checked out, built, or mirrored (Joe's go-ahead
  still pending). Only the PR #15 branch diff was read.
- Remote Apple head at cycle start (re-read fresh): `04631ff3`
  (full `04631ff359f5954529c77c84adbf5fbe560c55be`, tree
  `36d9c425256e901bfcfeb231b68a3fe2663c4307` == local HEAD tree).

## Landed

1. NEW `Linkpoint/Inventory.swift` (684 lines) — shell-local pure
   layer: `InventoryFolderInfo` / `InventoryItemInfo` /
   `InventorySnapshot` + the 11 trunk `InventoryState` helpers
   verbatim, `InventoryActionLogic` verbatim (labels, visible
   entries, primary tap, capabilities), `NotecardParser`
   verbatim (byte-level extract + encode + SLurl extraction via
   the shell's `SlurlParser`).
2. NEW `Linkpoint/InventoryView.swift` (893 lines) —
   `InventoryView` workspace (folder navigation, global search,
   44 pt rows, tap/long-press/•••), action sheet, move picker,
   create/rename/delete dialogs, landmark teleport confirm,
   notecard reader with SLurl chips.
3. `Linkpoint/SessionBridge.swift` (+247) — `@Published
   inventorySnapshot`, `supportsPurgeInventoryFolder = false`
   (BF-83-1 pin), `refreshInventorySnapshot`, fetch + 8
   mutation verbs (create/rename/move/trash/delete folder+item),
   shell-side `fetchNotecardText` (URLSession over the
   ViewerAsset cap), `queueTeleportPrompt`,
   `InventoryBridgeError`.
4. `Linkpoint/LinkpointApp.swift` (+27) — "Inventory" button +
   sheet.
5. `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8) — ids
   `...6015B` build / `...6015C` ref (Inventory.swift),
   `...6015D` build / `...6015E` ref (InventoryView.swift);
   live max now `...6015E`, next claim block from `...6015F`.
6. Docs: `docs/INVENTORY-MUTATIONS-IOS.md` (parity spec,
   decisions D83-1…D83-7, base follow-ups BF-83-1…BF-83-7,
   open items O83-1…O83-5) + this record.

## Shas

- Code: local `329ef760` → remote `1c33a77f9a9a69b44ff59d5e9b2a41286a02143b` (tree `0639b8022e103dd2022c42f833ae5fc0299ff0fb`, parent `04631ff3`)
- Record: local `aa7c24b` → remote `158ffd13dc2627ab93c4b937e443a16e73d6f1de` (tree `3e5725201563cbd8fa9d056359f4beb7d0a26c29`, parent = code `1c33a77f9a9a69b44ff59d5e9b2a41286a02143b`)
- Follow-up: local TBD → remote TBD (tree TBD, parent = record)
- Remote Apple head after this leg: TBD

## Findings

- F83.1 — Base already carries the U-22 inventory surface, so
  the trunk PR #15 core half is largely a no-op for iOS:
  `Caps.WANTED` already has `InventoryAPIv3`; `Http.request`
  + the Apple actual already send arbitrary verbs;
  `HttpAisTransport` already maps 405/501 to unavailable;
  `InventoryRepository` already renames/moves with AIS-first
  UDP fallback. The leg ports the PURE logic shell-local and
  wires the BASE verbs — it does not re-implement the core.
- F83.2 — Divergences recorded, not papered over: base moves
  are UDP-only by rule 4 vs trunk AIS `MOVE` (BF-83-3); base
  has no purge verb (BF-83-1), no `NotecardParser` /
  `fetchNotecardText` (BF-83-4), no attach/rez/activate
  verbs (BF-83-6), and only `children()` on `InventoryState`
  (BF-83-5); base `Http.request` default dispatch lacks
  PUT/DELETE (BF-83-2); base does not preserve `typeDefault`
  on descendents fetch (BF-83-7).
- F83.3 — iOS had NO inventory UI before this leg (only
  landmark/gesture/animation item refs in the bridge and the
  "Inventory / Search / Map tabs) is the follow-up" comment in
  LinkpointApp). The workspace is new, not a rework.
- F83.4 — Empty Trash and Wear/Attach/Rez/Activate are
  deliberately absent from the sheet (no base verbs — never
  fake a mutation). Play Gesture IS present via the existing
  bridge `playGesture(itemId:)` (U-60 v2 player).
- F83.5 — Disk: 53 GB free, BELOW the 55 GB floor (source-only,
  no downloads; already reported once — do not re-report).

## Verification

- Cycle-83 iOS vectors (`vectors.py`, fixed name, R11 added;
  R4 updated to cycle-83 tree state + live max `...6015E`;
  EXPECTED_TREE_SWIFT_FILES 98→100; R10L superseded — it
  asserts the cycle-82 tree blobs, and cycle 83 changed
  project.pbxproj + SessionBridge + LinkpointApp, so its
  remoteBlob check is structurally stale; the cycle-82 landed
  state stands from session 483's 255/0/1 run) tree-mode 328/0/1
  `--landed` TBD. R11 covers: PR #15 merge file list +/−,
  trunk reference blobs, Python mirrors of every pure function
  (state helpers, action logic incl. the trunk's 5 tests,
  notecard parser incl. the trunk's 4 tests, id extraction),
  source pins, base-surface pins, pbxproj wiring, balance scan.
- No Xcode compile — Apple proof pending.

## Still open

- First Xcode build + Simulator/device login leg (Joe-gated):
  pin the suspend completion-handler shapes, the
  `InventoryState` Swift bridging, and the live leg against
  the local OpenSim (no `InventoryAPIv3` there — UDP fallback
  is the live leg).
- O83-1…O83-5 (see the parity spec); BF-83-1…BF-83-7 (base
  follow-ups, recorded not landed); iOS U-51 + cycle-51–64 +
  cycle-67 + cycle-69 staged pieces landing in order
  (PhotoTools/Poser untouched); F383.2 base half; U-67 IN
  PROGRESS; O-SD-1/O-SD-2; O-MS-1/O-MS-2; Vercel ingest
  function deploy; base-seed refresh (voice-gate `5569886f`)
  owed to the main session; shared-vectors.py ruling.
