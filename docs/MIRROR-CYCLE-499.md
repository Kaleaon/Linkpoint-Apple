# Mirror cycle 499 (iOS) — inventory Recent tab, asset chips, Give sheet

Android origin: PR #280 "Add inline Recent tab, asset-type filter
chips, and Give to resident sheet" (merge `ef4e9a3c`, head
`96f4ae43`, base `d92d55df`, 14 files +1459/-271). Apple head move
`fd5ce866 -> 92a046ac` verified first: Apple-loop s1140 Appetize
Section header/footer compile fix, 1 file, not raced.

## What Android did

- Core: `InventorySortOrder` (NAME_ASC / NEWEST_FIRST),
  `canTransfer`/`canCopy` on the owner mask,
  `InventoryState.unloadedFolderCount`, `filterAndSortItems`,
  `recentItems` (non-trashed, creationDate cutoff, asset types,
  query), `searchItems` asset/sort parameters.
- Session: `loginTimestampSec` (set on connect, cleared on
  teardown); `giveInventoryItem` sends ImprovedInstantMessage with
  INVENTORY_OFFERED and the [assetType][itemId] bucket, rejecting
  links / trashed / no-transfer / null-or-self recipients, removing
  no-copy items locally after sending.
- UI: segmented All/Recent toggle, Since login / 24h / 7d / 30d
  windows, A-Z / Newest sort, multi-select chips (Clothing, Object,
  Landmark, Notecard, Texture, Animation, Gesture, Script, Sound),
  unloaded-folders indicator, breadcrumbs + relative age on Recent
  rows, Give to resident sheet with resident suggestions and a
  no-copy destructive confirmation.

## iOS translation (not a copy)

Credited, not duplicated: cycle 473 `InventoryTabsSharingPolicy`
(tabs incl. Recent, single asset filter, share guards) and
`Inventory.swift` (snapshot, masks, creationDate, trash, effective
asset type). This cycle lands the #280 delta as Foundation-only
`InventoryRecentGivePolicy`: time-window cutoffs, the 9-chip
multi-select catalog + toggle, filter/sort, Recent resolution,
unloaded-folder count, structured relative age, and the Give
decision in Android's guard order. iOS parameters: safe-area
segmented control + scrolling chip row, sheet resident picker, 44pt
HIG floor (not 48dp), login timestamp as strict session state, no
background crawl to fill Recent.

## Defects not copied

- Since-login without a login timestamp fell back to cutoff 0
  (showed everything) — window unavailable, Recent empty.
- Unknown creationDate items appeared in Recent under a zero
  cutoff — excluded; unknown age cannot prove recency.
- Hardcoded English relative-age strings — structured value for
  localization; chip labels are localization keys.
- No-copy local removal immediately after sending, before
  acceptance — modelled as after a confirmed send only.

## Verification / status

UNVERIFIED-ON-APPLE; Appetize verdict owed (step 8 SwiftPM runs the
new tests, step 12 simulator compile). Live wiring owed: segmented
All/Recent + chip row + sort toggle in InventoryView, breadcrumb /
relative-age rows, Give sheet + resident suggestions, base
`giveInventoryItem` + `loginTimestampSec` verbs (base U-67
candidate). The local checkout was not used: an execution-risk flag
on it was recorded and this landing was built through the PAT API
route only.
