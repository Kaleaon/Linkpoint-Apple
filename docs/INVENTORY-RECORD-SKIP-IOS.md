# INVENTORY-RECORD-SKIP-IOS — Mirror cycle 432 (iOS leg, STAGED)

Target: Android `4c662201f22ef8ec7eb7eeae84860309bdd7b9d6`
fix(inventory): skip ID-less inventory records instead of failing
the fetch (parent `d51a1c1951203e99bb7db9a1a4cc79b89e9739df`,
3 files, +101/−17), read exactly via PAT gh.py GET
(GH_LIMIT=1000000, STATUS 200, pinned as
`android-4c662201-commit.json`). Base untouched (U-67).
UNVERIFIED-ON-APPLE — no Xcode here, Apple proof pending.

## What Android changed

1. **Skip, don't throw, in `fetchInventoryFolder`**
   (FetchInventoryDescendents2 parse). Aggregate `skippedRecords`
   counter; each of these previously threw `IOException` and
   killed the whole folder load (2.0.36 fatal, fingerprint
   5f65089e):
   - top folder record non-map, or `folder_id` missing/non-UUID
     (skipped whole — children not processed);
   - child folder non-map, `category_id` missing/non-UUID, or
     `parent_id` valid but ≠ enclosing `folder_id`;
   - item non-map, `item_id` missing/non-UUID, or `parent_id`
     valid but ≠ enclosing folder.
   Missing/non-UUID `parent_id` defaults to the enclosing folder
   (not a skip). `categories`/`items` missing or non-list now
   read as empty (`orEmpty`), **not counted** as skips.
   Partial-field defaults unchanged; missing/zero asset ID →
   null asset ID, item kept. Surviving items sort by lowercased
   name.
2. **Telemetry:** one call iff count > 0, before the
   requested-folder check:
   `logTelemetry("inventory", "INVENTORY_RECORD_SKIPPED",
   "Skipped N malformed inventory record(s) without a usable
   ID/parent")`. No UI notice; silent if no manager.
3. **Still fatal:** no cap, HTTP error, non-map response,
   `folders` absent ("Inventory service returned no folder
   list."), and requested folder absent from the parsed result
   ("Inventory service did not return the requested folder.") —
   including when its own record was skipped; the throw happens
   before the store update, so sibling folders in the same
   response do not land.
4. **Merge (unchanged, pinned):** returned folder's item list is
   replaced, folder marked loaded, known children the response
   did not return are pruned — a skipped known child is removed.
5. **Second change (ViewerHost):** active-error bug-report title
   `"[code] category: message.take(72)"` → `"[code] category"`
   only, matching ErrorRecoveryComponents; severity, message and
   details (`attempts=…; details=…`) unchanged. Untested on
   Android. **Mirrored here** as
   `InventoryRecordSkipPolicy.bugReportTitle(code:category:)`
   (not merely dispositioned) — iOS shell wiring must use it for
   the active-error capture path when that lands.
6. **Android test:** `malformedInventoryRecordsAreSkippedNotFatal`
   (SessionRobustnessTest) — good item/child land, root loaded,
   telemetry code present; true skip count is 4 (no-ID child,
   no-ID item, wrong-parent item, ID-less top folder), not
   asserted on Android; asserted in the staged XCTest/vectors.

## Android gaps mirrored as-is, flagged not fixed

- G-432-a: missing/non-list `categories`/`items` silently read
  as empty — on merge this can clear a folder's items / prune
  its known children with no telemetry.
- G-432-b: zero UUID not rejected as folder/category/item ID
  (zero `parent_id` is a wrong-parent skip).
- G-432-c: no dedupe — duplicate folder record last-wins items,
  duplicate category last-wins at store merge, duplicate items
  both kept.
- G-432-d: skip reason (non-map vs no ID vs wrong parent) not
  distinguished in telemetry; non-UUID string IDs count as
  ID-less.
- G-432-e: bug-title change untested on Android; title-only
  normalization means distinct messages share one fingerprint
  by design.

## iOS translation (not a copy)

Staged `InventoryRecordSkipPolicy.swift` is a pure contract:
abstracted LLSD record inputs (isMap / optional UUIDs / optional
lists), `evaluate(folderRecords:requestedFolderID:)` returning
folder updates, items-by-folder, skip count, telemetry and error
message with the exact Android strings and ordering (telemetry
before requested-folder check). iOS has `Inventory.swift` /
`InventoryView.swift` but no live FetchInventoryDescendents2
LLSD parser, caps session wiring, telemetry manager or
active-error bug-report capture to wire into yet — contract-only,
honestly. Caller contract documented in the policy header:
fatal set before the policy, discard-everything on error,
replace/mark-loaded/prune merge on success. Touch /
single-window / safe-area / lifecycle parameters do not change
this parse policy; no UI surface is added (Android added none —
telemetry only, no notice).

## Catch-up

- G-432-1: s896 landing (queue …431→432).
- G-432-2: live iOS FetchInventoryDescendents2 parser + store
  merge/prune + telemetry + bug-title wiring (base via U-67).
- G-432-3: Xcode/XCTest/on-device proof.
