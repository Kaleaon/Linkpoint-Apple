# Session 1492 — bug-reports byte cap, total, update, reclaim

Bounded-stores remainder from Android `5726655a` ("Bound app-private
stores and register them in AssetCacheManager"), AutoBugReporter slice.
ChatLog global cap (c732) and OutfitLookbook bounds (c733) already
landed; this session takes the bug-reports store. AssetCacheManager
registration, DeviceTier propagation, and MobileMaterialCompiler
remain queued.

## Audit

- iOS capped stored reports by count only (`maxStoredReports = 50`,
  `DiagnosticsStore.prune(maxCount:)` after each save). No directory
  byte cap, no total-bytes read, no cap update, no low-disk reclaim.
- Android defaults (`DeviceTierDefaults` in `5726655a`):
  `DEFAULT_BUG_REPORTS_MAX_BYTES` 20 MiB,
  `CONSTRAINED_BUG_REPORTS_MAX_BYTES` 4 MiB; `updateMaxReportsDirBytes`
  clamps at zero and enforces when lowered; `totalReportsDirBytes`
  sums regular files; `reclaimBytes` deletes orphan snapshots, then
  oldest reviewed/sent/dismissed non-crash reports, then snapshot
  attachments, preserving unacknowledged crashes, the pre-UI marker,
  and the latest report.

## Landed (iOS terms)

- `AutoBugReporter.defaultMaxReportsDirBytes` (20 MiB) and
  `constrainedMaxReportsDirBytes` (4 MiB, recorded for the still-owed
  DeviceTier propagation).
- `DiagnosticsStore` holds the effective cap behind a lock (the
  crash-capture save path reads it from a dying thread):
  `maxReportsDirBytes`, `updateMaxReportsDirBytes(_:)` (clamp at
  zero, enforce on lower, non-positive disables), `totalBytes(in:)`,
  `prune(maxBytes:protectedId:in:)`, and
  `reclaimBytes(_:reclaimableIds:protectedId:in:)` returning
  `DiagnosticsReclaimResult` (Android `PurgeResult` shape).
- `DiagnosticsStore.save` enforces count cap then byte cap on both
  the atomic and force-sync paths, protecting the stored
  unacknowledged-crash id; the just-saved report is newest and so
  also preserved.
- `AutoBugReporter.maxReportsDirBytes`,
  `updateMaxReportsDirBytes(_:)`, `totalReportsDirBytes()`, and
  `reclaimStoredReportBytes(_:)` — reclaim eligibility is
  reviewed/sent non-crash reports, matching Android.
- One XCTest covering total, reclaim eligibility/protection, byte-cap
  disable, protected vs unprotected prune, marker preservation, and
  non-positive reclaim.

## Deliberate iOS differences

- No `.snapshot.jpg` attachments are stored on iOS, so the
  orphan-snapshot and attachment-stripping reclaim steps have no
  counterpart.
- Byte-cap prune never deletes the unacknowledged crash, even if
  the cap stays exceeded; Android's last resort evicts oldest
  crashes keeping one report.
- The unacknowledged-crash id file is the protected marker (iOS has
  no `.pre_ui_crash` file).

## Verification

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode). `swift_balance`
`([], 0)` on all three Swift files via `vectors.py` import, no
trailing whitespace, and a Python replica of the prune/reclaim
ordering passed the same cases the XCTest asserts. CI on
`3e97291b`: Lint success, Swift Lint & Format and Appetize failure —
the pre-existing SwiftFormat/XCFramework+guardrails pattern.
