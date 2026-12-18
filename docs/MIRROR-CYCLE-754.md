# Mirror cycle 754 \u2014 iOS leg: Shared Media touch notice landed

Queued since cycle 747 (Android 4e9eea69
`SharedMediaRecovery.touchBlockedNotice`), staged and re-verified
cycles 747-753 while the Apple session lock was held; landed this
cycle after s1525 completed and heads.py freed.

Contract: a known finite RLVa touch reach limit (>= 0) renders
"Touch is blocked by RLVa beyond %.1f m."; an unknown, non-finite,
or negative limit renders the distance-free "Touch is blocked by
RLVa at this distance." \u2014 never a fabricated 0.0 m (Android's old
`maxDistanceMeters ?: 0f` coalesce). Negative zero normalizes to
plain zero (Android formats -0.0 as-is; defect not copied).

`SharedMediaTouchNoticePolicy` is a pure policy in
Linkpoint/SharedMediaPolicy.swift with 3 XCTest cases in
LinkpointTests/SharedMediaTests.swift. iOS has no touch-reach seam
in SharedMediaSheetView yet, so no call site is faked; wiring waits
on that seam. Labels verbatim pending catalog keys.

Delta audited this cycle: Apple aa6e06e8..cc114c4b (44 commits,
Stitch merge burst + s1524 metre-label l10n \u2014 iOS origin, nothing
to re-mirror); Android c94e8482..4e5eec5d (8 commits: inventory
clipboard Copy/Paste/Paste-as-Link \u2014 iOS already carries
inventoryClipboard; l10n string fills, Android-only; Wear feedback/
contrast, no iOS surface; GlesSurfaceScaleState, GLES renderer;
gesture batch-load item+asset guard \u2014 genuine, queued behind
settings-search).

Verification: audit assertion (policy absent at head),
swift_balance clean x2, python replica 7/7. UNVERIFIED-ON-APPLE
(Linux sandbox, no Xcode).
