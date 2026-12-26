# Session 2017 - Inventory link visibility tab defaults

CI e6d8ce7a (c1111): Lint completed/failure
standing, Swift Lint queued, Appetize pending.
2080f4d5 Lint + Swift Lint completed/failure
standing. Android 7be14e1c..fc51e5e3 ahead 4 is a
Shard 1/3 test-fix merge train, no iOS contract.

Queued Android 4a01bbe6 (inventory link visibility
filters in InventoryFilterSheet) audited against
iOS: the picker, labels, and hide/only matching
already existed, but the tab-default model did
not. Android `InventoryLinkFilter.defaultFor`
hides links on Recent and shows them elsewhere;
the stored filter is a nullable override, choosing
the tab default clears it, and an explicit
SHOW_LINKS on Recent is an active filter. iOS
stored a non-optional `.include` and hard-coded
Recent to hide links whenever the filter was
`.include`, so links could never be shown on
Recent and the choice never read as active.

Landed, iOS parameters only (segmented picker,
44 pt-class touch targets, active-filter chip):

- `InventoryLinkFilter.matches(isLink:)` +
  `defaultFor(tab:)` (Recent .hide, else .include).
- `InventoryFilterState.linkFilter` is now the
  nullable override; `effectiveLinkFilter`,
  `hasActiveLinkFilter`, and `selectLinkFilter`
  (default selection clears the override) mirror
  Android. Active-filter flag/count and reset use
  the override model.
- `matchesFilters` switches on the effective
  filter; Recent's hard-coded hide clause is gone,
  so explicit Include shows links on Recent.
- Filter sheet picker binds the effective value
  through `selectLinkFilter`; the active chip
  shows for any non-default choice (including
  Include on Recent) and clears to the tab
  default.
- 3 XCTest cases pin defaults, matches, explicit
  Include activity, default-clearing, and reset.

Owed: estate/material host call-site migration,
outfits/terrain/particle-chip hosts, logTag
logging, on-device. UNVERIFIED-ON-APPLE (no Xcode
on this VM; balance + replica only).
