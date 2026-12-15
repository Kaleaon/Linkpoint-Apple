# Mirror cycle 547 (iOS) — inventory multi-select + bulk actions

Android PR #356 (merge b281bbdf8a3e8e97492538e99d96fd8553b3b683,
head e39e1992, 7 files +2054/-641). This leg is the iOS
translation — touch, single-window, safe areas, strict
scene lifecycle; never the Android/macOS shell.

Landed contract slice (policy only, UNVERIFIED-ON-APPLE):
`Linkpoint/InventoryMultiSelectBulkPolicy.swift` +
`LinkpointTests/InventoryMultiSelectBulkPolicyTests.swift`
(pbxproj C547). Explicit multi-select mode state (enter
with optional long-press seed, exit clears, toggle,
select-all union with visible/total counts, clear keeps
mode, retain-valid prune), bulk capability intersection
(Move / Delete to Trash / Wear-Add / Detach / Share +
no-copy confirm + protected flag; empty allows nothing),
protected-for-bulk guard (system/root/Trash 14/Lost &
Found 16), eligible bulk-move destinations (no Trash
subtree, no selected subtree), sequential execution plan
(folders then items, deduped, 50 ms UDP-fallback throttle,
wear/detach always paced, protected steps blocked,
partial failures collected, cancellation propagates),
bulk result + verbatim summary/progress strings, and the
iOS UI plan (48 pt targets, safe-area bulk bar, checkbox
VoiceOver labels, back/swipe-back exits mode first,
single-tap inspection preserved while off, one destructive
confirmation, Move/Share pickers, inline progress with
actions disabled while running).

Credited, not duplicated: Inventory.swift
(InventorySnapshot, InventoryTarget, single-target
capabilitiesFor, InventoryBulkSelection with protected
folders unselectable, prune, eligible move targets and
ancestor-deduped resolvedTargets — execution targets
still come from there).

Defects not copied: unordered Set selection (nondeterministic
dispatch order), select-all silently retaining hidden ids
without a visible count, session bulk-move/share missing
protected/cycle guards (trash guard omitted rootId),
folder/item id collisions dispatched twice, wear/detach
errors recorded as result.toString(), toggle() silently
entering the mode.

Catch-up:
- G-547-1 (pure-Swift inventory multi-select wiring): **CLOSED** — `InventoryMultiSelectBulkPolicy` is wired in `InventoryView.swift` using `CommerceInventoryStore` and `WearablesController` (Select toggle + long-press entry, 48 pt targets, `bulkCapabilities` intersection, `bulkBarPlan` with Select All/Clear/inline progress/protected hint, Move destination validation, single Trash confirmation, sequential `ExecutionPlan` with 50 ms UDP fallback throttle, Wear/Add and Detach, `afterBulkResult` keeping failed IDs selected, and summary banner).
- Remaining `linkpoint-base` FFI follow-up: bulk Share stays capability-gated behind `CommerceInventoryStore.supportsGiveInventoryItem` until `linkpoint-base` exposes `giveInventoryItem` (base untouched); G-547-2 Xcode/Appetize.
