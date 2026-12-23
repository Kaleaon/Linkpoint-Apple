# Session 1837 — inventory date-filter list wiring + persisted last-logoff stamp

Cycle 972 landed the pure `InventoryDateFilter` policy with no
caller: the filter sheet, the persisted last-logoff stamp, and
the list wiring were all owed. This session wires the stamp and
the list pipeline (the sheet UI + strings remain owed, so no
user-facing control sets the filter yet and the default inactive
filter changes nothing on screen).

- `InventoryFilterState.dateFilter`: counts as one active rule
  (`hasActiveItemFilter` / `activeFilterCount`, so the global
  search path and the filter badge see it) and clears in
  `resettingItemFilters()`.
- `InventoryTabsPolicy.matchesFilters` applies the date rule on
  the resolved item's `creationDate` (a link matches on its
  target, like the permission/creator rules), taking
  `nowEpochSec` / `lastLogoffEpochSec` / `loginEpochSec` anchors.
  `resolveVisibleEntries` threads them to all four call sites.
  Since Logoff with no anchor threaded matches nothing (the
  cycle-972 defect fix), never everything.
- `InventoryRecentGivePolicy.filterAndSort` / `recentItems`
  thread the same anchors, so the view's first resolve pass and
  the store's second filter-and-sort pass agree instead of the
  second pass emptying a Since Logoff result.
- `InventoryLastLogoffStore`: per-account UserDefaults stamp
  (grid + avatar name, the favourites pattern), decimal epoch
  second, unparseable/non-positive loads as nil, hardened
  read-back save.
- `CommerceInventoryStore`: loads the stamp on `bindSession`,
  re-stamps it in `resetForLogout` before the account tuple is
  cleared (a repeat reset finds no account and never overwrites
  it later), and supplies `lastLogoffEpochSec` /
  `sessionLoginEpochSec` to the recent and filter-and-sort
  pipelines. `InventoryView` passes both anchors into its two
  direct `resolveVisibleEntries` calls.

Still owed, not faked: filter-sheet date section + strings x11
and the active-filter chip; requeue-on-evict re-resolve;
deselect verb/signal; local-texture promotion; on-device proof.
UNVERIFIED-ON-APPLE (no Xcode); CI pending.
Mirror catch-up: macOS date-filter state/stamp wiring at the
mac gate (per-window parameters); Windows/Linux check own
date-filter list wiring + last-logoff persistence parity.
