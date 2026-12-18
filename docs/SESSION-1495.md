# Session 1495 — AssetCacheManager contributor registration

Bounded-stores remainder from Android `5726655a`
("Bound app-private stores and register them in
AssetCacheManager"). Sessions 1493-1494 propagated the
DeviceTier caps and wired the launch call-site; the
registration half did not exist on iOS at all (no
`ExternalStorageContributor`, no contributor ids).

## CI watch (66234efd, session 1494 head)

All three workflows completed failure: Swift Lint &
Format, Appetize package, and Lint workflows and shell
scripts. The lint-workflows failure is not new — the
parent `a9de813d` and grandparent `6f8f93a8` show the
same three failures, so this is the standing pattern,
not a regression from session 1494.

## Audit

Android registers four contributors in ViewerHost:
filamat cache (purgePriority 2), outfit lookbook (3),
bug reports (4), chat logs (5, with a per-grid bytes
provider). The manager merges contributor bytes into
the overview beside the bucket total, counts them in
the global-budget overflow, and reclaims from them in
priority order ahead of the managed buckets (tier 2a).

On iOS the three bounded stores already expose the
needed surface: `ChatLogStore.totalBytesOnDisk` /
`reclaimBytes`, `OutfitLookbookStore.totalBytesOnDisk`
/ `reclaimBytes`, `AutoBugReporter
.totalReportsDirBytes` / `reclaimStoredReportBytes`.
There is no iOS material compiler, so no filamat
contributor yet. The manager is owned by
`RenderingSettingsStore` and recreated per account,
unlike Android's once-built ViewerHost list.

## Landed (iOS terms)

- `ExternalStorageContributor` (id, purgePriority,
  bytes provider, reclaimer, per-grid provider) and
  the six Android contributor id constants on
  `AssetCacheManager`.
- Registration on the manager: init parameter plus
  `registerExternalContributor` /
  `unregisterExternalContributor`, replace-by-id,
  providers always invoked off-lock on a snapshot.
- Accounting: `externalContributorBytes()` (shared +
  per-grid, clamped at zero), overview fields beside
  — not inside — the bucket total, matching Android's
  shared-bytes reporting.
- Reclaim: `reclaimExternalStorageContributors` in
  priority order, each contributor asked only for the
  remaining need; `purgeOldestAcrossBucketsLocked`
  now takes contributors first (Android tier 2a), and
  `enforceGlobalBudget` counts contributor bytes in
  the overflow. With none registered, purge behaviour
  is unchanged.
- Owner factories: chat logs (5) on `SocialChatStore`
  (nil store registers as zero), lookbook (3) on
  `CommerceInventoryStore` (main-actor hop, since the
  store is `@MainActor` and purge may run in the
  background), bug reports (4) on `AutoBugReporter`
  (s1492 reclaim protections unchanged).
- Host wiring: `RenderingSettingsStore` holds
  registrations across per-account manager rebuilds
  and applies them to the live manager;
  `LinkpointApp` registers the three owners at launch
  beside the session-1494 tier application.
  Replace-by-id makes a repeated `onAppear` harmless.

## Deliberate choices

- Contributor bytes are not folded into
  `totalBytesUsed` or the auto-purge high-water
  trigger: each store already enforces its own
  DeviceTier cap, and Android likewise reports shared
  contributor bytes beside the active-grid total.
  Low-disk sweeps and `enforceGlobalBudget` do reach
  contributors, in Android's order.
- Chat bytes are all "shared": the iOS store is one
  root across accounts, so there is no legacy/per-grid
  split to report; the per-grid provider exists for
  parity and future use.
- The lookbook closures dispatch to main synchronously
  rather than assuming isolation — a background purge
  must not trap, and pinned thumbnails still evict
  last inside the store.
- No filamat contributor and no cap: that remains the
  MobileMaterialCompiler chunk (16 MiB default /
  6 MiB constrained on Android).

## Verification

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
`swift_balance` via `vectors.py` import on all touched
Swift files, a Python replica of the registry /
accounting / reclaim logic, and no trailing
whitespace. XCTest covers ids, replace/unregister,
clamping, per-grid merge, reclaim order and remaining
cap, global-budget overflow, owner factories, and the
host hold. Details in the session report.
