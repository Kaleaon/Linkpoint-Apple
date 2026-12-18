# Mirror cycle 755 (iOS leg)

Target: Android `18c1a841` "Add multi-item inventory clipboard
policy" (newest of Android `4e5eec5d..18c1a841`; Apple
`cc114c4b..e6b3c507` was iOS origin -- settings-search normalize
s1526 and the gesture item+asset guard s1527 already landed the
queued items, so they were not duplicated).

The iOS session clipboard held a single item
(`CommerceInventoryStore.inventoryClipboard`), so a multi-selection
could not be copied and pasted as a set. This lands the pure
policy half in `InventoryActionLogic` (Inventory.swift), mirroring
Android's policy-first order; host state and bulk-bar Copy/Paste
wiring follow in a later chunk:

- `captureSelection` skips Trash/Current Outfit items and dedupes
  by item id in selection order.
- `canReceivePaste` requires an existing folder outside Trash
  (root included) and Current Outfit -- the iOS single-item gate.
  Android also excludes the Library; the iOS snapshot has no
  library-folder helper and its single-item paste has no such
  gate, so none was invented here.
- `pasteCopyEntries`/`canPasteAny` keep owner-copyable non-links,
  empty for folders that cannot receive a paste.
- `pasteLinkPayloads`/`canPasteAsLinkAny` skip unresolvable
  entries and dedupe by target id, so copying an item plus its
  link creates one link.
- `pruneOnItemsDeleted`/`pruneOnFolderDeleted` drop only the
  deleted entries and keep the rest pasteable.

iOS parameters: touch multi-select in the single inventory
window, session-only entries (never persisted), safe areas and
strict lifecycle unchanged -- no view or store wiring in this
chunk, so no new user-visible strings.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
