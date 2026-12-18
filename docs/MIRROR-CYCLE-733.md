# Mirror cycle 733 (iOS) — Outfit Lookbook bounded store

Android delta ca35162c..31b2cb6e is test/lint fixes only (no genuine
feature to mirror); Apple dbd5271b..12730988 is the iOS-origin
@showloc=n diagnostics/help telemetry slice (session 1487), already
landed here. This leg therefore advances the queued bounded-stores
remainder from Android 5726655a ("Bound app-private stores and
register them in AssetCacheManager", PR #1737): the chat-log global
cap landed in cycle 732; the Outfit Lookbook bound was still open —
`saveThumbnailData` accepted unbounded pre-encoded bytes and neither
per-account file count nor total bytes were ever enforced.

## Landed (iOS parameters)

- `OutfitLookbookStore` gains injectable limits with Android defaults:
  `defaultMaxTotalBytes` 16 MiB global across all accounts
  (`DEFAULT_OUTFIT_LOOKBOOK_MAX_BYTES`) and
  `defaultMaxFilesPerAccount` 128
  (`DEFAULT_OUTFIT_LOOKBOOK_MAX_FILES_PER_ACCOUNT`); non-positive
  disables that limit, matching Android's `coerceAtLeast(0)` +
  enforce-only-when-positive semantics.
- Enforcement runs after every successful thumbnail save (per-account
  file cap for the target account, then the global byte cap), evicting
  oldest unpinned thumbnails first and preserving pinned favorites
  longest; the just-saved thumbnail is never evicted by its own save.
  Empty account directories left by eviction are pruned (never the
  protected account's).
- `updateLimits(maxTotalBytes:maxFilesPerAccount:)` retunes in place
  and enforces across all accounts immediately; `totalBytesOnDisk()`
  reports persisted thumbnail bytes across accounts;
  `reclaimBytes(_:)` frees up to a byte budget in the same eviction
  order and returns `OutfitLookbookReclaimResult`
  (filesRemoved/bytesFreed, Android `PurgeResult` shape).
- Pinned state for non-active accounts is read from the persisted
  `outfit_pinned_v1_<accountScope>` defaults (directory name equals
  the account scope), unioned with the active account's in-memory set.
- `AccountFileStore.categoryDirectory()` exposes
  `<root>/linkpoint/<category>/` for global accounting.
- Only files that parse as lookbook thumbnails (UUID stem +
  jpg/heic/png) count toward the bounds; foreign files are untouched.

## Verification

- `swift_balance` ([], 0) on all three edited Swift files via
  vectors.py import; no trailing whitespace.
- Python replica of the eviction order/caps: per-account cap evicts
  oldest unpinned and keeps pinned + newest (256 B total); reclaim
  300 B removes oldest unpinned; tightening to 350 B keeps only the
  pinned favorite. PASS.
- Two new XTests mirror the Android tests
  (`perAccountFileCapAndGlobalByteCapEvictOldestUnpinnedThumbnailsFirst`,
  `updateLimitsAndReclaimBytesPreservePinnedFavoritesLongest`) in iOS
  parameters (temp root + defaults suite, modification-date control).
- UNVERIFIED-ON-APPLE: no Xcode in this sandbox; XCTest execution and
  on-device proof pending.

## Catch-up

- 5726655a remainder: AutoBugReporter bound, AssetCacheManager
  registration equivalent, DeviceTier propagation of the constrained
  values (4 MiB / 64), MobileMaterialCompiler bound.
- Tier-1 l10n xcstrings parity, localized notices, localized
  biometric reason (session 1488 in flight), G-708-1/G-702-1/
  G-715-1/G-701-1, on-device.
