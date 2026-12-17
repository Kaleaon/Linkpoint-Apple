# Mirror cycle 713 (iOS): health badge VoiceOver exactly-once

Android `010a7838..36038b74`: `9c698e40` fixes
`export_sync_branches` merge breakage (CI tooling, no shell
contract); `36038b74` makes the teleport-history region
health badge TalkBack exactly-once (`clearAndSetSemantics`
on the badge row in `TeleportHistoryDropdown.kt`, so the
dot + text children no longer double-announce the label),
plus Spotless/Phototools test pins.

iOS residue was the opposite failure: the history-row
`TeleportRegionHealthBadge` is `.accessibilityHidden(true)`
inside the row button, and the row's explicit
`accessibilityLabel` (region + coords) carried no health —
a proven online/full/offline verdict was announced zero
times. The Destination Guide badge is not hidden and its
`Label` already announces once; unchanged.

Fix, in iOS parameters (single VoiceOver element per row,
touch list): one `health` verdict per history row shared
by badge and label; the badge stays hidden and
`TeleportRegionHealth.historyRowAccessibilityLabel` folds
the localized verdict (`badgeLabelKey`, existing catalog
copy, nothing invented) into the row label exactly once.
Unknown health or a blank label adds nothing, matching the
no-badge rule. One XCTest pins online/offline/full/
unknown/blank.

Verification: python replica of the label rule (6
vectors), `swift_balance` via vectors.py import on touched
Swift, exact-anchor subs, tree/commit readback. No Xcode
in this sandbox — UNVERIFIED-ON-APPLE; on-device VoiceOver
badge-row check still owed. Catch-up: G-702-1
texture/landmark/Pencil hosts, G-693-1 renderer host,
G-694-1 staged-file deletion host, G-701-1
BuyLand/SellLand, burst #1546.
