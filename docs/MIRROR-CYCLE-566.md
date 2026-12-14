# Mirror cycle 566 (iOS) — PR #537 wearable UDP persistence

Android origin: PR #537 "Unify wearable save flows onto acknowledged UDP
persistence pipeline" (merge b66738fdfaf648782fd0c435b6cc3dc6304c8ee4,
10 files +2800/-682, ViewerSession.kt +512/-471, new
WearableUdpPersistenceTest 8 tests). Android head at cycle start 16c066df.

Mirrored to Kaleaon/Linkpoint-Apple ONLY as
`Linkpoint/WearableUdpPersistencePolicy.swift` + 18 XCTest
(`LinkpointTests/WearableUdpPersistencePolicyTests.swift`), pbxproj C566,
reachability allowlist entry. UNVERIFIED-ON-APPLE (no Xcode on this VM);
Appetize owed.

## Contract mirrored

- All six save flows (saveAndSyncShape incl. saveAsNew, saveWornShape,
  saveWornShapeAs, saveWearableInPlace, saveWearableAsCopy, public
  uploadWearableAsset) on one acknowledged UDP pipeline:
  CreateInventoryItem (copies) -> AssetUploadRequest (+ outbound Xfer) ->
  UpdateInventoryItem -> UpdateCreateInventoryItem / BulkUpdateInventory
  confirmation -> bounded folder-refresh fallback -> checked COF link sync
  -> wear/bake (upload-only stops at confirmation).
- Wearable copies never route to NewFileAgentInventory (non-wearables
  unchanged). Create parameters exact: assetType 13 body parts / 5
  clothing, invType 18, wearableType.code verbatim, name trimmed/capped
  63, description 127.
- No synthetic item UUIDs: timeout or NULL_UUID creation reply is a
  retryable failure.
- Pending-update registry (capacity 64) with logout teardown; update
  matching by callbackId / transactionId / (itemId, expectedAssetId);
  creation matching by callbackId / transactionId with synthetic-id
  contradiction rejected.
- Timing: create/update ack timeouts 1500 ms each; fallback 4 polls,
  delays 450 ms then 600 ms.
- Copy saves reset permissions (base/owner full, group/everyone 0,
  next-owner 32-bit masked, creator/owner = agent, lastOwner/group null)
  and clear sale info. Target folder: explicit > default
  body-parts/clothing > root > retryable failure.
- Existing-asset fetch prefers live worn assetId, disk-cache backed
  (`wearable_bodypart_<id>` / `wearable_clothing_<id>`, legacy shape key
  read fallback); existing asset unfetchable/unparseable aborts
  retryably instead of fabricating a blank wearable.
- COF sync checked before wearing/baking; failure leaves worn state
  unmutated and triggers no appearance update.

## iOS translation

Touch-first single-window SwiftUI sheet (44 pt targets, safe areas);
sheet dismissal never cancels a session-owned in-flight save;
backgrounding never fabricates success — waiters reconcile on foreground
via confirmation/fallback; logout cancels and clears all waiters; cache
in the app sandbox; retryable failures announce politely with retry.

## Origin defects not copied

- Pending registry silently evicts the oldest waiter past 64 (it then
  hangs to timeout) — here registration fails retryably, nobody is
  dropped silently; duplicate callback/transaction also rejected.
- Delivery matching takes the first pending entry matching callback OR
  transaction, so crossed signals resolve the wrong waiter — here
  ambiguous signals resolve neither.
- Folder-refresh fallback accepts the first new item of the right asset
  type — here multiple fresh candidates are ambiguous, not adopted.
- Timeout/poll knobs are unvalidated mutable vars — here validated.
- Blank names pass after trim — here rejected; negative wearable type
  codes rejected before the wire.

## Catch-ups

- G-566-1 live wiring: base/session dispatch for the six flows
  (CreateInventoryItem/AssetUploadRequest/Xfer/UpdateInventoryItem send
  + confirmation routing), SwiftUI save sheet, sandbox cache, COF sync
  call sites.
- G-566-2 Xcode/Appetize verification.
