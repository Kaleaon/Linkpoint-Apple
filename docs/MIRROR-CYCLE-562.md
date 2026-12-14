# Mirror cycle 562 — iOS leg: inventory sheet actions + give paths

Origin: Android PR #508, merge `e00c5c5b5cd744d1fb92a841f964a781e8c071d5`
(head `30318f5f`, base `4d6b86a5`, 21 files) — "Consolidate
inventory sheet actions and ViewerSession give paths".

Landed in Kaleaon/Linkpoint-Apple only:

- `Linkpoint/InventoryGiveConsolidationPolicy.swift` — ONE
  canonical give path (`shareInventoryItem`; `giveInventoryItem`
  delegates; divergent `giveInventory` removed and may never
  send), guard order connected → recipient → self → link →
  owner-transfer → trash → live circuit → fresh transaction
  UUID (never the item id, never null, distinct per offer),
  owner-mask no-copy local removal after send (copyable stays),
  from-name fallback login → self → empty without force-unwrap,
  sole-owner sheet-action catalogue (`attach_picker_mode_add`
  only on the modal attachment-point picker; retained
  `inventory_sheet_attach_slot` / `add_attachment` /
  `wear_attachment` on the item sheet), conditional asset-UUID
  copy row (hidden for nil/null asset id), and the localized
  copied-UUID notice (`inventory.properties.copied_uuid`,
  template placeholder required — no hardcoded English).
- `LinkpointTests/InventoryGiveConsolidationPolicyTests.swift`
  — 10 XCTest mirroring the Android give/attach pins.
- pbxproj C562 registration and a reachability-allowlist entry.

Credited, not duplicated: cycle 473 owner masks / isLink and
cycle 499 giveDecision + live InventoryGiveSheetView. iOS
parameters: touch single-window sheets, 44 pt targets, strict
lifecycle (plan only while connected with a live circuit;
nothing queued across backgrounding). The wire offer
(INVENTORY_OFFERED, [assetType][itemId] bucket) stays in the
base; no protocol behaviour invented.

Verification: swift_balance ([], 0) on both Swift files and a
Python replica of the guard/owner/template table. No Xcode on
the build VM — UNVERIFIED-ON-APPLE; Appetize owed.

Catch-ups: G-562-1 live wiring (give sheet + properties sheet
consume the plan/catalogue, base give verb dispatch, localized
strings, directory/UUID-fallback recipient entry); G-562-2
Xcode/Appetize and on-device sheet check.
