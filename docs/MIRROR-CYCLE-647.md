# Mirror cycle 647 — iOS leg

Apple head at leg start: `7fac422a` (s1354 SwiftFormat/reachability
fix on c646 `e77de16e`). Cycle 646's live recovery banner wiring
(NWPathMonitor + scenePhase) is VERIFIED-ALREADY at `e77de16e`;
this leg lands the next queued G-638-1 remainder instead of
duplicating it.

## Chunk: task-inventory capability probe + Quick Unpack gate

linkpoint-base `4fa5741c` landed the inventory verbs
(`requestTaskInventory`, `copyTaskInventoryToFolder`,
`taskInventoryFor`, `deleteObject(localId:force:)`,
`createNotecardAsync(folderId:name:bodyText:description:)`,
`saveNotecardText(itemId:bodyText:)`), and `SessionBridge`
already wires them into `CommerceInventoryStore` handlers. Two
shell gates still assumed the verbs absent:

- `probeBaseCapabilities` probed selectors that never existed
  (`copyTaskInventoryToFolderLocalId:folderId:itemIds:`,
  `deleteObjectLocalId:`, notecard `body:` spellings), so
  `baseCapabilities.deleteObject` / `.notecardWrite` stayed false
  even with the new XCFramework, blocking
  `CommerceInventoryStore.deleteObject`. Selectors now match the
  Kotlin/Native spellings of the landed signatures, plus
  `taskInventoryForTaskId:`.
- `supportsQuickUnpack` was hardcoded `false` (D342.1). It is now
  computed from the same seven handlers `unpackBoxItem` guards
  on, mirroring `supportsGiveInventoryItem`: wired stores expose
  Unpack Box, unwired stores keep the honest pending error.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance via
vectors.py import + python replica only. Appetize XCFramework
pickup of base `4fa5741c` is the compile proof still owed.
Disk 51 GB, below the 55 GB floor — source-only, no downloads.
