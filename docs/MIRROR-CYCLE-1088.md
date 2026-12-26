# Mirror cycle 1088 (iOS) - try-on revert detach gate first

Android cc004fa1..59a72fb7 ahead 8: segmented fill
b40805ca landed by s1984 (e23fa7cd) and additive
default-point attach 0f2c8812 landed by s1985
(1a7b0b5b) while this leg waited; Android since
59a72fb7 ahead 1 (0a6567a1 hover/bounds extraction,
no behaviour change, no iOS contract). This leg took
the owed second half of 0f2c8812 s1985 flagged: in
revertToTryOnSnapshotResult the detach gate runs
before the attach gate, so a detach-blocked moved
baseline attachment reports the CURRENT point as its
blocked slot instead of the baseline point.

iOS audit at 1a7b0b5b: blockedSlot / revertToTryOn
code-search 0; TryOnRevertAttachmentPolicy (c1042 +
s1980 moved-point) had restore planning but no
detach ordering. Landed in Outfits.swift (existing
file, no pbxproj change): CurrentEntry, BlockedSlot,
DetachGatePlan, detachGatePlan(current:
baselinePointByItemId:detachBlockReason:) -- unmoved
baseline skipped without consulting the gate, added
and moved items detach-gated first at the sanitized
current point, blocked slot carries current label /
reason / sanitized current point and never proceeds
to the attach gate, allowed items proceed in current
order. The RLVa gate itself is host-supplied (host
maps sanitized point to canonical name, empty when
unknown); no protocol behaviour invented.
Presentation-free for the single-window touch shell;
the sheet host renders blockedSlots verbatim.

Verification: python replica 8/8, swift_balance
([],0) x2 via vectors.py import, no trailing
whitespace. UNVERIFIED-ON-APPLE (no Xcode on this
VM); CI 1a7b0b5b Lint failure standing, Swift Lint
in progress, Appetize queued at land; 0ac4f337 all
completed/failure standing class.

Catch-up: try-on session host wiring (snapshot/
current producers, RLVa gate + attach gate + transmit
consuming detachGatePlan/restorePlan), inspector host
(c1087), Zen ba2bfc4f, sheet e0f244df, playlist HLS
f8e0c37c, region-transition ea360ba8, segmented/chip
hosts, on-device.
