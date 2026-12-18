# Mirror cycle 732 (iOS): global chat-log byte cap

Android `74aa0cfc..ca35162c` (13 commits): the genuine contract is
`5726655a` "Bound app-private stores and register them in
AssetCacheManager" (merged as PR #1737) plus tier-1 localization of
59 link-manager/inventory-link strings. This leg mirrors the
chat-log part; the rest is catch-up below.

## What Android did

`ChatLogStore` gained a global ceiling across every account
directory (`DEFAULT_CHAT_LOG_GLOBAL_MAX_BYTES` = 16 MiB default,
4 MiB constrained tier): `totalBytesOnDisk()`,
`perGridBytesOnDisk()`, `sharedLegacyBytesOnDisk()`, and
`reclaimBytes(bytesToFree)` deleting older non-active segments,
inactive accounts first, never an account's active segment.
Enforcement runs on segment rotation and when caps are lowered.

## iOS translation

iOS keeps one `transcript.log` per account (no segments), so the
same contract is expressed line-wise in `ChatLogStore.swift`:

- `defaultMaxGlobalLogBytes` = 16 MiB, injectable via
  `init(rootDir:maxGlobalLogBytes:onQueueOperation:)`; a
  non-positive cap disables enforcement (Android's rule).
- `totalBytesOnDisk()` sums every `<root>/<account>/transcript.log`.
- `reclaimBytes(bytesToFree:protectedAccountKey:)` trims the
  oldest lines from inactive accounts, oldest-modified first
  (path tie-break), never touches the protected account, and
  every trimmed file keeps at least its newest line — the
  single-file analogue of "never delete the active segment".
  Returns `ChatLogReclaimResult` (Android `PurgeResult`).
- Enforcement runs after every append's per-account trim, with
  the appending account protected; if that account alone exceeds
  the global cap the total stays over (its 4 MiB trim still
  applies), matching Android's active-segment protection.
- All file work stays on the store's serial utility `ioQueue`;
  no new files, so reachability baselines are unchanged.

One XCTest (`testGlobalCapTrimsOldestInactiveAccountFirst`) pins
oldest-inactive-first trimming, protected-account exemption,
newest-line retention, and the non-positive no-op. Verified by a
Python replica of the reclaim arithmetic (fixture total 2,106 B
→ 1,179 B under a 1,200 B cap, Alice trimmed 927 B, Bob/Carol
untouched) and `swift_balance` `([], 0)` on both files.
UNVERIFIED-ON-APPLE (no Xcode on this VM).

## Catch-up

- Android remainder of `5726655a`: OutfitLookbookStore and
  AutoBugReporter bounds, AssetCacheManager registration,
  DeviceTier live propagation, MobileMaterialCompiler parity.
- Tier-1 localization strings (link-manager/inventory-link) —
  iOS `Localizable.xcstrings` parity not yet audited.
- Queued: localized notices, biometric localized reason,
  G-708-1, G-702-1, G-715-1 remainder, G-701-1 SellLand,
  on-device proof.
