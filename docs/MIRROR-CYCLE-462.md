# MIRROR-CYCLE-462 — iOS leg (closing cycle-461 residual)

Android PR #117A CORE feature
c99b1162bce17093b26f8553a67c8a32b4bda3db (parent
abbdd3dd77388387cfc8e0e6d4cbae73919d3254, 12 files
+2015/-122; read exactly via PAT gh.py GH_LIMIT=1000000,
STATUS 200). Core files only: Models.kt +113, Messages.kt
+231/-42, Wire.kt +2, ViewerSession.kt +286/-18,
InventoryStreamingAndShoppingTest.kt +484. #117B
shopping-sheet/unpack UI is next cycle, not this.
No cycle-461 iOS local/staged work existed; local parent
tree 179b642f verified equal to remote head 134f8f76 tree
before landing. Disk 67 GB (≥55 floor). No Xcode:
UNVERIFIED-ON-APPLE, Apple proof pending.

## Landed (iOS translation, never macOS copy)

- `Inventory.swift`: InventoryItemInfo gains invType/flags
  + creator/owner/lastOwner/group/groupOwned, five masks
  (base/owner/next 0x7FFFFFFF, group/everyone 0),
  saleType/salePrice/creationDate/crc32 with Android
  defaults; effectiveCrc32/computeCrc32.
- `InventoryStreamingPolicy.swift` (new): LLUUID +
  LLInventoryItem CRC32 (saleType × 0x07073096);
  RadarWireReader.s8/bool + writer bool (Wire.kt);
  UpdateCreateInventoryItem Low 267 + BulkUpdateInventory
  Low 281 decoders (differing CallbackID position, s8
  types, null asset/parent → nil, lastOwner null);
  mergeLiveInventoryUpdate (prior-value folder merge,
  crc compute, move removal, name sort, touched set,
  raw delivery event, empty = no event; delivery buffer
  64 DROP_OLDEST pinned); receivedItemsOrObjectsFolderId
  (50 → 6 → root → null); buyObjectPlan /
  buyObjectAsyncPlan (connected/invalid 1...3/balance
  validation + exact error string, Contents folder
  deferral + fallback, Objects folder for Original/Copy,
  PaymentNotice outgoing/sent with Original/Copy/Contents
  description, ObjectBuy Low 102 + MoneyBalanceRequest
  Low 313 sends, system message); saleFieldsAfterObjectUpdate
  unconditional overwrite (sale-reset fix, both Android
  merge sites); RezObject Low 293 authentic metadata
  (null creator/owner → agent, crc verbatim/computed,
  254-char caps) + rezInventoryItemMessage (effective CRC
  before substitution); AIS parseSaleType /
  parseCreationDate / aisItemMetadata defaults.
- Credited existing: InventorySnapshot/FolderInfo,
  RadarWire reader/writer/outgoing, PaymentNotice,
  InventoryShoppingTools (117B shell).
- `InventoryStreamingPolicyTests.swift`: 7 XCTest;
  python-mirrored CRC pins 0xE6664441 / 0xD1400EE1,
  uuidCrc 0xEEEECCCC; packet sizes UCI 188 / Bulk 231 /
  ObjectBuy 74 / MoneyBalance 48 / RezObject 274.
- pbxproj IDs A1B2C3D4E5F603DC–DF.

## Gaps / catch-up

- G-462-1: live session wiring — base session owns the
  UDP dispatch, inventoryDeliveries flow (64 DROP_OLDEST),
  balance/notice stores and folder creation; shell plans
  above are the contract it must match.
- G-462-2: #117B shopping sheets / unpack UI next cycle.
- G-462-3: Xcode/Appetize vector run owed.

Landed: remote 9efe1f2b7e6c539b455f9d7031b9bfbdb1696d29
(parent 134f8f76, tree ad485d96 verified equal to local,
5 files +1126/-2), PATCH ref 200, fresh commit readback
verified.
