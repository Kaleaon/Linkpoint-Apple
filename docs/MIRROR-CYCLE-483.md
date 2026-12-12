# Mirror cycle 483 (iOS) — inventory parent index + batch sort

Android PR #197 (75b2f526, rulesets/Dependabot) is tooling-only.
Substantive target PR #194 merge `c47f9d33` (feature `ee0b345c`,
merge diff 4f +462/-73, PAT-read): `itemParentIndex`
HashMap<UUID,UUID> under one inventory lock, maintained across
login reset, synthetic/favourite insert, delete/purge subtree,
move/copy/link, remove, give-away, upload/create, fetched merge,
descendents replacement and COF add/remove callbacks;
`mergeLiveInventoryUpdate` resolves moves/replace-ids O(1) via
the index, replaces same-folder items in place, and sorts each
destination folder once per batch by lowercase name. No batch cap.

Credited: cycle 462 live merge (O(folders) scan + sort per item —
the cost removed here), cycles 473/474 tabs/sharing display sort,
D83-1 id tie-break.

iOS bounded chunk: `InventoryParentBatchSortPolicy.swift`
(indexed value state; main-actor serialization replaces the lock;
mergeLive / applyFetchedItems / replaceFolderContents /
registerAdded / unregisterRemoved / removeItem / deleteFolders /
resetForLogin, sort-pass counters) + 6 XCTest mirroring
`InventoryLiveMergeTest` without its wall-clock assert. Session
wiring as the live store is base U-67; no new surface, touch /
safe-area / lifecycle parameters unchanged.

Defects not copied: lowercase-only sort key (id tie-break kept);
source folder missing from touchedFolders; same-folder and
cross-folder duplicates surviving/orphaning; fetched path sorting
per item; null-parent fetched items indexed; stale replace-ids
dropped silently; <10 ms timing assert; SharedTextureStreamer
dedupe hunk (texture logic, not inventory). See header.

UNVERIFIED-ON-APPLE: no Xcode/swift on VM; Appetize verdict owed.
Owed: base session store wiring, first-Xcode/Appetize run.
