# Mirror cycle 500 (iOS) — batched FetchInventoryDescendents2, level-order BFS

Android origin: PR #291 "Batch FetchInventoryDescendents2 requests
with level-order BFS" (merge `5bdff57c`, head `db416028`, base
`d92d55df`, 13 files +796/-217). Apple head had moved past cycle
499's `0148c77d` (Stitch merges and the s1142 Appetize fix); this
leg built atop the fresh head, re-asserted immediately before
PATCH, and raced/clobbered nothing. PR #292 was not needed: #291
was not already mirrored (code search 0 for its symbols).

## What Android did

- `INVENTORY_FETCH_BATCH_SIZE = 12`; `fetchInventoryFolders`
  dedupes, chunks, encodes every folder in the LLSD `folders`
  list (folder_id / owner_id / fetch_folders / fetch_items /
  sort_order 1), and retries omitted folders individually when a
  simulator returns a subset, failing only if a single-folder
  request still comes back empty. `fetchInventoryFolder` is a
  thin wrapper; best-effort batch mode chunks without failing.
- `ensureInventoryFoldersLoaded` gates on unloaded set,
  connection, a 3 s capabilities wait, and the
  FetchInventoryDescendents2 capability.
- #RLV `hydrateSharedFolderPath` walks known visible descendants
  in level-order BFS waves packing 12-folder batches, then
  discovers newly revealed subfolders wave by wave.
- `wearOutfitFolder` batches outfit + Current Outfit into 1 POST
  with best-effort COF (retry outfit alone on batch failure);
  outfit screen fetches COF + My Outfits in 1 POST on load and
  refresh. MockGrid/LocalGridServer learned multi-folder replies.

## iOS translation (not a copy)

Credited, not duplicated: cycle 495 AIS->UDP fallback/breaker,
cycle 480 AIS batch + COF queue, cycle 456 RLVa shared folders,
cycle 483 parent-batch merge, cycle 499 unloaded count. This
cycle lands the #291 delta as Foundation-only
`InventoryBatchFetchPolicy` + `InventoryBfsHydrationPlanner`:
chunking/entry shape/request bound, require-all vs best-effort
verdicts, ensure-loaded gating, BFS waves, outfit-screen and
wear plans. iOS parameters: sequential chunks (no fan-out a
suspension could strand), cancellation propagates and never
becomes a retry, no background task, single-window sheets and
safe areas unchanged, entitlements untouched.

## Defects not copied

- Extra/unrequested folders in a response were marked loaded and
  recorded as known — only requested-and-returned count; extras
  are reported and ignored.
- COF id == My Outfits id queued twice — deduped.
- Best-effort batch silently dropped omitted folders — verdict
  names them. Missing-folder error carried no ids — structured.
- wearOutfitFolder need-COF-only path let `ensureCofLoaded` throw
  uncaught — every path resolves to a verdict.

## Verification / status

UNVERIFIED-ON-APPLE; Appetize verdict owed (SwiftPM tests +
simulator compile). Live wiring owed: base
`fetchInventoryFolders` / ensure-loaded / BFS hydration verbs
(U-67), outfit-screen and wear call sites. The local checkout was
not used; this landing was built through the PAT API route only.
