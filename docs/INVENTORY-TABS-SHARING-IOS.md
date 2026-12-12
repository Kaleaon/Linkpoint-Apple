# Inventory tabs / filters / sharing / properties / crawler — iOS (cycle 473)

Android PR #190 merge `1878bf86` mirrored as pure policy in
`Linkpoint/InventoryTabsSharingPolicy.swift` (+ 5 XCTest goldens).
Credited, not duplicated: `Inventory.swift` snapshot/masks/protected
folders/COF/trash/search, `InventoryStreamingPolicy` FT_INBOX 50,
`WearableResolutionPolicy` AT_LINK.

- Tabs All/Recent/Worn/Inbox; asset + permission (transferable/
  copyable/modifiable) filters; Recent = creationDate desc, name
  tiebreak, links excluded, trash excluded unless includeTrash;
  Worn = bridge worn ids deduped + COF; Inbox = FT_INBOX 50.
- `effectiveAllowedMask = ownerMask & baseMask`, never widened;
  PERM_TRANSFER 0x2000 / MODIFY 0x4000 / COPY 0x8000 / MOVE 0x80000.
- Sharing: item needs owner-transfer, not link, not in trash
  (no-copy transfer needs confirm); protected system/trash folders
  blocked, user folders shareable; properties only for items.
- Properties update intent clamped to allowed mask (non-CMT bits
  preserved); saleType 0...3, salePrice >= 0 or rejected.
- Crawler bounds batch 1...8 (default 8), concurrency 1...2
  (default 2), 50 ms delay; start only connected + capability +
  not already crawling; stop on sheet dismissal / backgrounding /
  disconnect (iOS lifecycle translation).

Catch-up: live SessionBridge wiring (tab bar/sheet UI, share send,
AIS/UDP properties update, FetchInventoryDescendents2 crawl task),
Xcode/Appetize proof. UNVERIFIED-ON-APPLE (no Xcode/swift on VM).
