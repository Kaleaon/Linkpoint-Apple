# Inventory mutations + item actions — iOS parity spec (mirror cycle 83)

Target: Android PR #15, "feat(inventory): wire AISv3 inventory
mutations and item actions in InventoryScreen", merge
`e2a91ee21362cc75381f363789100a21cff1e369` (parents
`03109733d926fbdfb36e23f94aafd4a52c14ea19` +
`8c7f03f7e09e965331e1c611227c06996ea9378c`, tree
`c981d320d0756230cd663517def7929f1fa9b4e7`, merged
2026-12-03T01:27:39Z). Merge diff vs first parent verified via
the GitHub API (compare `03109733...e2a91ee2`, 7 commits: 1
feature `4b77db0b`, 1 lint fix `09dffeb2a7`, 5 main-merges):
20 files. PR #6's merge `9d206282` is in the same 25-commit
range on Android main but is a FLAGGED fetch (s287, Joe's
go-ahead pending) — NOT fetched, checked out, built, or
mirrored here; only the PR #15 branch diff was read.

## The merge, file by file

| Trunk file | +/− | iOS disposition |
|---|---|---|
| `app/.../viewer/ViewerHost.kt` | +2/−4 | No-op. Swaps `UrlConnectionHttp` for `OkHttpViewerHttp`. iOS has no host-owned Http — the base owns it (`createHttp()` → `NSURLSessionHttp`, arbitrary verbs natively). |
| `app/.../viewer/net/OkHttpViewerHttp.kt` (NEW, +88) | | No iOS equivalent needed. OkHttp's job (arbitrary WebDAV verbs on Android) is the Apple actual's job (`request.HTTPMethod = method`, `HttpNSURLSession.kt:95`). |
| `app/.../viewer/ui/InfoScreens.kt` | +736/−238 | Mirrored as `Linkpoint/InventoryView.swift` (893 lines): workspace, search, rows, action sheet, create/rename/move/delete dialogs, landmark confirm, notecard reader. See §UI below. |
| `app/.../viewer/ui/InventoryActionLogic.kt` (NEW, +151) | | Mirrored verbatim as `InventoryActionLogic` in `Linkpoint/Inventory.swift` (labels, visible entries, primary tap, capabilities). |
| `app/.../ui/InventoryActionLogicTest.kt` (NEW, +173) | | Vectors mirrored in Python (`vectors.py` R11): the trunk's sample state + all 5 tests. |
| `core/.../ViewerSession.kt` | +322/−40 | Core half lives in the ANDROID TRUNK core, not base. iOS wires the BASE U-22 surface (see §Base) and records trunk-only deltas as BF-83-x. Trunk-only here: `UdpInventoryPacketSender` + `buildInventoryRepository` + the async `*Async` wrappers + `fetchNotecardText` + `typeDefault` preservation on descendents fetch + group-IM echo ordering fix (append-before-send; −2000 ms self-echo tolerance — a base behaviour note, BF-83-7). |
| `core/.../cache/CachingHttp.kt` | +15/−0 | No-op on iOS: the base `CachingHttp` is not a shell surface; the `request()` dispatch addition (GET/POST/PUT/DELETE) is a base-side note (BF-83-2). |
| `core/.../inventory/AisClient.kt` | +181/−21 | Base already has the equivalent (see §Base): `HttpAisTransport` 405/501 → unavailable, `updateItem`/`updateCategory` PATCH, `createLink`. Trunk-only: `renameFolder`/`renameItem`/`moveItem`/`purgeFolder` as `AisOperations` defaults, `createFolder` adding `type_default`, LLSD-XML id extraction, `category_id` fields (BF-83-3). |
| `core/.../inventory/InventoryRepository.kt` | +58/−71 | Base already has the equivalent via `routed`/`routedIdempotent` (U-22). Trunk-only: `withFallback` spelling, `purgeFolder` (BF-83-1), AIS `MOVE` for `moveItem` (base rule 4: moves are always UDP — divergence, BF-83-3). |
| `core/.../inventory/NotecardParser.kt` (NEW, +130) | | Mirrored verbatim as `NotecardParser` in `Linkpoint/Inventory.swift` (byte-level `extractBodyText` + `encodeLindenNotecard`). Base has NO NotecardParser (BF-83-4). |
| `core/.../inventory/UdpInventoryDataSource.kt` | +92/−5 | Base already has the equivalent (`UdpInventoryDataSource`, `send`-based, U-22). Trunk-only: the `UdpInventoryPacketSender` interface shape + `renameFolder`/`purgeFolder` named verbs (base spells them `updateFolder`/—; BF-83-1 for purge). |
| `core/.../model/Models.kt` | +138/−2 | The 11 `InventoryState` helpers + `InventoryFolder.isProtectedDefault` mirrored verbatim as `InventorySnapshot` helpers in `Linkpoint/Inventory.swift`. Base `InventoryState` carries only `children()` (BF-83-5). |
| `core/.../net/Caps.kt` | +1/−0 | No-op: base `Caps.WANTED` already contains `"InventoryAPIv3"` (`net/Caps.kt:35`). |
| `core/.../net/Http.kt` | +143/−7 | Base interface already has `request()` (`net/Http.kt:71`); the Apple actual already overrides it with full verb support (`HttpNSURLSession.kt:95`). Trunk-only: PUT/DELETE in the common default dispatch + the TCP/TLS raw-socket fallback for verbs `HttpURLConnection` rejects (no iOS equivalent needed — BF-83-2). |
| `core/.../tools/NotecardParser.kt` | +4/−25 | Delegation to the new core parser; the shell-local port covers the iOS side. `extractSlurls` unchanged by PR #15 — ported as `NotecardParser.extractSlurls` via the shell's own `SlurlParser.parseUrl`. |
| `core/.../inventory/AisClientTest.kt` | +123/−0 | Vectors: `category_id` precedence + LLSD-XML extraction covered in R11 (id-extraction table). |
| `core/.../inventory/InventoryMutationsSessionTest.kt` (NEW, +459) | | Session-level vectors (AIS-then-UDP fallback, protected-folder guards, trash flow) mirrored as R11 behaviour pins, not as live-socket tests — no MockGrid on iOS. |
| `core/.../inventory/InventoryRepositoryTest.kt` | +64/−0 | Covered by the R11 fallback pins (405/501 → UDP; other statuses propagate). |
| `core/.../inventory/NotecardParserTest.kt` (NEW, +60) | | All 4 tests mirrored verbatim in R11 (multi-byte UTF-8 round-trip, embedded-items braces, CRLF + empty, plain-UTF-8 fallback). |
| `core/.../mock/MockGrid.kt` | +21/−5 | EXCLUDED by the leg rules (no live-socket MockGrid tests on iOS). |

## Base surface used (verified read-only, base-seed)

All pins are `src/commonMain/kotlin/app/linkpoint/core/` unless
noted; base-seed is read-only this cycle (U-67 in flight).

- `net/Caps.kt:35` — `WANTED` contains `"InventoryAPIv3"`.
- `net/Http.kt:71` — `request(method,url,body,contentType,
  headers,timeoutMs)` with GET/POST default dispatch; other
  verbs throw `UnsupportedOperationException` unless the actual
  overrides. `src/appleMain/.../net/HttpNSURLSession.kt:95` —
  `NSURLSessionHttp.request` overrides with full verb support
  (`request.HTTPMethod = method`), so PATCH/MOVE/COPY work on
  iOS without a raw-socket fallback.
- `inventory/AisClient.kt:154` — `HttpAisTransport`; `:177`
  throws `AisCapabilityUnavailableException` on 405/501
  (identical to the trunk's PR #15 addition); non-2xx throws
  `AisHttpException`. `:193` `AisClient` with
  `updateItem`/`updateCategory` (PATCH) and `createLink`.
- `inventory/InventoryRepository.kt:43` — `InventoryRepository`
  with `routed`/`routedIdempotent`; `:117` `renameItem`, `:124`
  `renameFolder` (both via PATCH update + UDP full-record
  fallback), `:194` `moveItem`, `:198` `moveFolder` (both
  UDP-only by rule 4), `:72` `createFolder`, `:84`
  `deleteFolder`, `:92` `deleteItem`, `:104` `createLink`,
  `:228` `copyCategory`. NO `purgeFolder` (BF-83-1).
- `inventory/UdpInventoryDataSource.kt:31` — `send`-based
  (`circuit?.send`), with `updateFolder`/`updateItem`/
  `moveItem`/`moveFolder`/`createFolder`/`deleteFolder`/
  `deleteItem`/`createItem`/`createLink`. No `purgeFolder`
  (BF-83-1), no `renameFolder` named verb (`updateFolder`
  covers it).
- `model/Models.kt:137` — `InventoryState` (rootId / folders /
  items / loaded) with only `children()` (`:144`). No
  `trashFolderId` / `isProtectedFolder` / `isInSubtree` /
  `folderBreadcrumb` / `navigationPathTo` / `searchFolders` /
  `searchItems` / `eligibleMoveTargets` / `subtreeFolderIds`
  (BF-83-5 — ported shell-local).
- `model/InventoryFolder.kt:20` — `InventoryFolder(id,
  parentId, name, typeDefault, version)`.
- `ViewerSession.kt:147` — `inventory: StateFlow<InventoryState>`.
  `:3981` `fetchInventoryFolder` (FetchInventoryDescendents2
  only). `:4362` `createInventoryFolder` (suspend, returns the
  id), `:4382` `deleteInventoryItem`, `:4408`
  `deleteInventoryFolder`, `:4434` `renameInventoryItem`,
  `:4449` `renameInventoryFolder`, `:4518` `moveInventoryItem`
  (sync), `:4531` `moveInventoryFolder` (sync), `:4550`
  `createInventoryLink`, `:4578` `copyInventoryItem`, `:4593`
  `createInventoryItem`. NO `purgeInventoryFolder`, NO
  `fetchNotecardText` (BF-83-1, BF-83-4). `:2780`
  `teleportToLandmark(landmarkId:)`; `:2828`
  `playGesture(itemId:)` — no `attachInventoryItem` /
  `rezInventoryItem` / `activateGesture` (BF-83-6).
- `ViewerSession.kt:4214-4274` — U-22 inventory-mutation
  rules: AIS3 success confirms the local model; UDP mutations
  apply locally at send time; AIS3 failure changes nothing
  locally (410 reconciled); non-idempotent AIS3 failure
  refetches the affected parent. The iOS view relies on the
  base for all of this — it re-reads the snapshot after each
  mutation and never edits local state itself.

## iOS files

- NEW `Linkpoint/Inventory.swift` (684 lines) — shell-local
  pure layer: `InventoryFolderInfo` / `InventoryItemInfo` /
  `InventorySnapshot` (converted from the base state at the
  bridge), the 11 `InventoryState` helpers verbatim,
  `InventoryActionLogic` verbatim (labels, visible entries,
  primary tap, capabilities), `NotecardParser` verbatim
  (byte-level extract + encode + SLurl extraction via the
  shell's `SlurlParser`).
- NEW `Linkpoint/InventoryView.swift` (893 lines) —
  `InventoryView` workspace + folder/item rows + action sheet
  + move picker + notecard reader.
- `Linkpoint/SessionBridge.swift` (+247) — `@Published
  inventorySnapshot`, `supportsPurgeInventoryFolder = false`,
  `refreshInventorySnapshot`, fetch + 8 mutation verbs +
  `fetchNotecardText` (shell-side URLSession over the
  ViewerAsset cap) + `queueTeleportPrompt` +
  `InventoryBridgeError`.
- `Linkpoint/LinkpointApp.swift` (+27) — "Inventory" button +
  sheet.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8) —
  ids `...6015B` build / `...6015C` ref (Inventory.swift),
  `...6015D` build / `...6015E` ref (InventoryView.swift);
  live max now `...6015E`, next claim block from `...6015F`.

## UI (trunk InventoryScreen → iOS InventoryView)

- Header: back chevron (hidden in global search), title
  (folder name / "Search Results"), spinner while loading or
  mutating, New Folder button (hidden in Trash). No Empty Trash
  button (BF-83-1).
- Search: magnifier + clear button, placeholder "Search loaded
  folders & items…"; non-blank = global search across ALL
  loaded folders/items (name or description), with the folder
  breadcrumb shown as the row subtitle.
- Rows: 44 pt minimum, full-row tap + long-press (same sheet
  as the ••• button), folder icon / landmark `mappin` /
  notecard `doc.text`, subtitle = type label + breadcrumb (in
  search) + description.
- Primary tap: landmark → teleport-confirm alert (disabled
  when no asset id); notecard → reader sheet; anything else →
  action sheet.
- Action sheet rows, in trunk order: Teleport to Landmark… /
  Read Notecard / Play Gesture (type-specific), New Folder,
  Rename, Move to Folder…, Move to Trash, Delete
  Permanently… (destructive), protected-system note. OMITTED:
  Empty Trash (BF-83-1), Wear / Attach, Rez in World,
  Activate Gesture (BF-83-6).
- Move picker: eligible destinations only (Trash + the moving
  folder's subtree excluded by the snapshot), filter field,
  breadcrumb + "Current folder" marker, current parent not
  tappable.
- Create / rename dialogs: name field, 63-character trim is
  the base's job; blank name disables the confirm button.
- Permanent delete: destructive confirm ("This cannot be
  undone.").
- Notecard reader: loading state, error + Retry, selectable
  body text, "This notecard is empty." for empty bodies, SLurl
  chips ("TP: …") that queue the existing ConnectedView
  teleport prompt via `queueTeleportPrompt`.
- Refresh: fetch-on-appear per folder (`.task(id: current)`),
  pull-to-refresh refetches the current folder, snapshot
  re-reads after every mutation; path trims when a parent is
  moved or deleted.

## Decisions

- D83-1 — Snapshot sort tie-break by id. The trunk's
  `sortedBy { name.lowercase() }` is a stable sort; the iOS
  snapshot has no insertion order after the Kotlin-map
  round-trip, so equal lowercase names tie-break by id
  (stable across re-reads instead of flickering).
- D83-2 — Two asset-label sets coexist, both verbatim. The
  inventory label set ("Calling card", "Body part", default
  "Item (\(type))") is the trunk `InventoryActionLogic`
  mapping; `GroupChat.swift`'s set ("Calling Card",
  "Body Part", default "Item") is the trunk group-chat
  mapping. Unifying them would change a user-visible string.
- D83-3 — Shell snapshot, not base extension. The helpers
  operate on Foundation-UUID value types converted once at
  the bridge, so the pure logic needs no Kotlin bridge and
  the Python mirrors stay exact. The base types stay behind
  the bridge.
- D83-4 — Move verbs are completion-wrapped sync calls. The
  base `moveInventoryItem`/`moveInventoryFolder` are sync
  (UDP send, local model at send time); the bridge wraps them
  in the same `(Error?) -> Void` completion shape as the
  suspend verbs so the view has one mutation path.
- D83-5 — Notecard fetch has no disk cache. The trunk caches
  in its asset disk cache; the shell re-fetches on open /
  retry. A cache is follow-up, not a silent behaviour change.
- D83-6 — `supportsPurgeInventoryFolder = false` is a
  documented pin, not a TODO comment. The view shows no
  Empty Trash row while it is false; flip it only when the
  base verb exists.
- D83-7 — Completion-handler shapes for value-returning
  suspend fns are TODO(first-Xcode-build) pins (the tree's
  only suspend precedent is Unit-returning). `createInventoryFolder`
  discards the returned id — the base records it in the model
  and the view re-reads the snapshot.

## Base follow-ups (recorded, NOT landed — base-seed read-only)

- BF-83-1 — Base has no purge verb: no
  `purgeInventoryFolder` in `ViewerSession`, no `purgeFolder`
  in `InventoryRepository` / `UdpInventoryDataSource`.
  Reference: trunk PR #15 `purgeFolder` (AIS DELETE
  `category/{id}/children`, else UDP
  `PurgeInventoryDescendents`; session verb allows Trash
  (14) and Lost-and-Found (16) despite protection). Until it
  lands, no shell can offer Empty Trash.
- BF-83-2 — Base `Http.request` common default dispatch
  routes GET/POST only (`net/Http.kt:71`); PUT/DELETE throw
  `UnsupportedOperationException`. Trunk PR #15 routes
  PUT/DELETE too and adds a TCP/TLS raw-socket fallback for
  verbs `HttpURLConnection` rejects. The Apple actual already
  overrides with full verb support, so iOS is unaffected —
  this is a common-default gap for fakes / other actuals.
- BF-83-3 — AisClient shape divergence. Trunk PR #15 adds
  `renameFolder`/`renameItem`/`moveItem`/`purgeFolder` as
  `AisOperations` defaults, `category_id` id-extraction
  (JSON + LLSD-XML), and `type_default` in `createFolder`.
  Base instead routes renames through `updateItem`/
  `updateCategory` (PATCH) and moves UDP-only by rule 4
  ("moves are never AIS3") — the trunk's AIS `MOVE` for
  `moveItem` contradicts the base rule. The iOS shell follows
  the base; whichever direction the base picks, the shell
  verbs do not change.
- BF-83-4 — Base has no `NotecardParser` and no
  `fetchNotecardText` in `ViewerSession`. The shell-local
  Swift port covers the shell; the base could adopt the
  byte-level parser (multi-byte-safe `Text length` handling)
  for its own notecard reads.
- BF-83-5 — Base `InventoryState` carries only `children()`.
  The other eleven PR #15 helpers live shell-local in
  `InventorySnapshot`. If the base adopts them, the shell
  snapshot can thin out — the view calls the snapshot, not
  the base, so the change is mechanical.
- BF-83-6 — Base has no `attachInventoryItem` /
  `rezInventoryItem` / `activateGesture` session verbs
  (trunk-core only). Until they exist, no shell can offer
  Wear / Attach / Rez / Activate from the inventory sheet.
- BF-83-7 — Trunk PR #15 preserves system-folder
  `typeDefault` when `FetchInventoryDescendents2` omits
  `type_default` or reports -1 for a known system folder,
  and fixes the group-IM self-echo tolerance to
  −2000..10000 ms with append-before-send ordering. Base
  `applyFetchReply` does not preserve `typeDefault`, and the
  base echo path should be checked against the same ordering.

## Open shell items

- O83-1 — Wear / Attach / Rez in World / Activate Gesture
  rows (need BF-83-6).
- O83-2 — Empty Trash row + dialog (needs BF-83-1).
- O83-3 — Notecard disk cache (D83-5).
- O83-4 — First Xcode build + Simulator/device login leg
  (Joe-gated): pin the suspend completion-handler shapes
  (D83-7), the `InventoryState` Swift bridging
  (`[Uuid: InventoryFolder]` / `[Uuid: [InventoryItem]]` /
  `Set<Uuid>`), and the live AISv3 leg against the local
  OpenSim (which offers no `InventoryAPIv3` — the UDP
  fallback is the live leg there).
- O83-5 — Inventory tab: the sheet lives in LinkpointApp
  until the shell grows a real INVENTORY screen.
- O179-1 — Live inventory leg (first Xcode build +
  Simulator/device login, Joe-gated): the retry button
  against a real failing region, the created-id refusal
  against a real AIS3 answer, and the stale-purge behaviour
  once BF-179-1 lands in base.

## Cycle 179 — Android PR #22 mirror ("Fix inventory consistency and mutations")

Target: Android PR #22, merge
`e70ddb41f7be1b935d86599eabf8c7f04abe2933` (parents
`81ff505b` + `b8257ba`, merged 2026-12-05T18:36:57Z),
release v2.0.0.96. 7 files +392/−102. Audit:
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/s462-pr22-inventory-audit.md`.

| Trunk file | +/− | iOS disposition |
|---|---|---|
| `app/.../ui/InfoScreens.kt` | +35/−13 | Mirrored as the load-failure Retry UI in `Linkpoint/InventoryView.swift`: `inventoryLoadAttempt` + `canRetryInventoryLoad` state, the fetch effect keyed on `current` + attempt, Retry button (`inventory_retry_load`, 44 pt floor) under the error text, mutation start clears the retry offer, a superseded fetch result is dropped instead of painting a stale error (the trunk rethrows `CancellationException` there). |
| `core/.../ViewerSession.kt` | +163/−31 | Base half (BF-179-1, BF-179-3). Shell half: `InventorySnapshot.staleDescendantIds(under:serverFolderIds:)` in `Linkpoint/Inventory.swift` is the testable spec of the purge set — the shell cannot feed it until the base exposes the reply. No outfit-save flow exists in the iOS shell, so the `saveOutfit` change has no shell target. |
| `core/.../inventory/AisClient.kt` | +5/−1 | Base half (BF-179-2). Shell half: `SessionBridge.createInventoryFolder` validates the id the base hands back (`InventorySnapshot.isValidCreatedFolderId` — present, not zero, not the parent) and reports `InventoryBridgeError.invalidCreatedFolderId` instead of success on a bogus id. |
| `core/.../inventory/UdpInventoryDataSource.kt` | +23/−40 | Already the base's shape: base `UdpInventoryDataSource` has NO `copyFolder` at all (its doc: no UDP message copies a category), and `InventoryRepository.copyCategory` throws `AisCapabilityUnavailableException` 501 without an AIS path — the 501 rule is verified-already in base. The iOS shell offers no folder-copy action, so there is no shell path to the 501. Strict UUID parsing is the shell's typed-UUID bridge + the snapshot builder skipping unparseable ids. |
| `core/.../inventory/AisClientTest.kt` | +22/−0 | Mirrored as `testCreatedFolderIdRejectsTheParentId` / `testCreatedFolderIdRejectsTheZeroUUID` / `testCreatedFolderIdRejectsNil` in `LinkpointTests/InventoryConsistencyTests.swift`. |
| `core/.../inventory/InventoryMutationsSessionTest.kt` | +102/−11 | `refreshingFolderRemovesStaleSubtreesAndTheirCachedContents` mirrored as `testStaleDescendantPurgeDropsHiddenSubtreeAndItsCachedContents` (+ scoping/empty variants) on the purge-set helper; `saveOutfitUsesTheServerAssignedFolderId` has no iOS outfit-save target. No live-socket MockGrid tests on iOS. |
| `core/.../inventory/InventoryRepositoryTest.kt` | +42/−6 | Covered by the base read: `copyCategory` 501 + `createFolder` strict `Uuid.fromString` verified in base-seed (read-only). |

RESIDUAL (trunk, recorded not copied): trunk
`UdpInventoryDataSource.createFolder` still returns a
fabricated `"udp-folder-..."` id on the null-sender path.
The base has no null-sender path (typed `Uuid`, `send`
lambda), so there is nothing to mirror — noted here so a
future reader does not go looking for it.

## Base follow-ups (cycle 179)

- BF-179-1 — Base `ViewerSession.applyFetchReply` merges
  the reply's categories into the folder map and never
  removes locally-known child folders a refreshed parent's
  reply omits (trunk PR #22 purges them with their whole
  subtree, cached items, and `loaded` entries). The shell
  spec is `InventorySnapshot.staleDescendantIds`; the base
  must purge in `applyFetchReply` (U-67 in flight — the
  claim waits on it).
- BF-179-2 — Base `AisClient.createFolder` throws when no
  created id returns, but does NOT check the id differs
  from the parent (trunk PR #22: blank or parent-equal
  throws). Same gap in `InventoryRepository.createFolder`
  / `createLink` (`Uuid.fromString` only). The shell
  enforces it at the bridge edge until the base does.
- BF-179-3 — Base `parseFetchGroups` / `parseFetchedItem`
  skip malformed groups/items with `mapNotNull` (trunk
  PR #22 fails the whole folder load loudly on a malformed
  `FetchInventoryDescendents2` reply). Deliberate
  tradeoff either way; the trunk chose fail-loudly and the
  new iOS retry UI mitigates it — the base should adopt
  the same rule so all shells see the same failure.
