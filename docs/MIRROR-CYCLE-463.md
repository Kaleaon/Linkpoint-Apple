# MIRROR-CYCLE-463 — iOS leg

Android PR #117B SHELL half of feature
c99b1162bce17093b26f8553a67c8a32b4bda3db (read exactly via
PAT gh.py GH_LIMIT=1000000, STATUS 200): ObjectBuySheet.kt
+478, BuildStudioSheet.kt +135/-11, ViewerHost.kt +73/-13,
InfoScreens.kt +34/-4, WorldActionSheet.kt +51/-34,
InventoryShoppingToolsUi.kt +20, ShoppingSheetsAndUnpackTest
+108. #117A core credited from cycle 462 (remote 9efe1f2b:
buyObjectAsync/inventoryDeliveries/CRC), not duplicated.
Local parent tree d46e89f3 == remote head 3ca45acc tree
before landing. Disk 66 GB. No Xcode: UNVERIFIED-ON-APPLE.

## Landed (iOS translation, never macOS copy)

- `ShoppingSheetsPolicy.swift` (new, pure): ObjectBuySheetLogic
  verbatim (formatLinden US grouping, remaining/isUnaffordable
  incl. free/unknown-balance, next-owner perms Copy/Modify/
  Transfer, deliverySummary Original/Received Items/named
  Contents folder), sheet copy/state (contents labels, empty
  text, insufficient banner, confirm title/enable, purchased
  message, BuyObjectResult feedback), SF-symbol task icons;
  SafeUnpackPolicy + UnpackVerificationTracker (pre-existing
  exclusion, 60ms copy spacing, 8s/250ms verify, 3 stable
  ticks, 0 = Unconfirmed keep box, >0 = verified Done);
  InventoryRefreshPolicy (force-refresh bypass, rez/unpack
  row copy); ContentsActionsPolicy (container name, copy /
  copy-&-wear status, 50ms spacing, 3s wear wait, delete
  confirm copy).
- `ShoppingSheetsViews.swift` (new, SwiftPM-excluded like
  InventoryShoppingToolsViews): ObjectBuySheetView sheet
  (balance strip polite live region, contents loading/empty/
  rows, delivery line, insufficient banner, cancel/confirm,
  Android test tags, semantic colours, 44pt) and
  ContentsActionsView (Copy to Inventory / Copy & Wear /
  per-item Copy / delete-confirm alert, Android tags).
  Callback-driven contract — see gaps.
- Wired where surface exists: `UnpackProgressState.unconfirmed`
  (title/detail verbatim, boxLocalId retained), banner orange
  state + Delete Box button (`inventory_unpack_banner_delete_box`),
  InventoryView Refresh button (`inventory_refresh`,
  forceRefreshNonce bypassing loaded guard, hidden in global
  search, disabled while loading/mutating), Rez in World row
  (`inventory_sheet_rez_in_world`) + verify-before-cleanup
  unpack subtitle, SessionBridge deleteUnpackedBox /
  rezInventoryItemInWorld honest pending errors (D342.1).
- `ShoppingSheetsPolicyTests.swift`: 6 XCTest mirroring
  Android ShoppingSheetsAndUnpackTest goldens + tracker/
  refresh/contents. pbxproj IDs A1B2C3D4E5F603E0–E5.
- Verification: python vectors PASS (affordability/perms/
  tracker tick sequence + source-tag contract, no hex
  colours); swift_balance ([],0) on all 7 touched Swift files.

## Gaps / catch-up

- G-463-1: no iOS WorldActionSheet/ObjectDetailsDialog or
  BuildStudio CONTENTS surface, and no base
  requestTaskInventory/taskInventories/buyObjectAsync-live/
  copyTaskInventoryToFolder/wearFolderOutfitItems/
  removeTaskInventoryItem/deleteObject/rezInventoryItem verbs
  (D342.1, G-462-1) — buy sheet + contents actions are
  contracts awaiting session wiring; Delete Box / Rez report
  honest pending errors, never fake success.
- G-463-2: live unpack flow still stubbed at bridge until
  base verbs land; SafeUnpackPolicy is the contract it must
  match (collect deliveries before copying).
- G-463-3: Xcode/Appetize verdict owed.

Landed: remote 2d4bf8ddcd90a2fb584336a451c00e827d4f0a2f
(parent 3ca45acc, tree c2adfa46 verified equal to local,
10 files +969/-6), PATCH ref 200, fresh commit readback
verified.
