# Session 1458 (iOS): saturating teleport coordinates

CI at session start: s1457 be0581e1 Appetize
50118296331 pending, Swift Lint & Format
50118296537 and Lint 50118296359 queued;
merge sweep then moved main 14 commits
(Report Abuse composer PR #269, orphaned
SessionPromptRouter removal PR #329,
ratchet locks) to bd3860fd. SellLand probe:
no sell paths in tree — still no sell
verb/host seam, nothing invented.

Chunk: the s1455-s1457 trap class in
TeleportStore coordinate conversions.
`Int(value.rounded())` traps on NaN,
infinity, and out-of-range values, and
three sites feed it unclamped input: the
retry fallback for a named-region target
(SLurl coordinates saturate at Int.max in
SlurlParser, so Float(dest.x) is 2^63 and
the Int conversion traps), the waypoint
teleport label (waypoint coordinates arrive
unclamped from chat links and persistence),
and the radar teleport-to-avatar label
(server-derived positions). The clamped
named-region path was already safe.

Landed: TeleportStore.saturatingRoundedInt
(saturates at Int.max/Int.min like the
parser's D74.3 guard, NaN reads as 0
matching the named-region clamp, in-range
rounding unchanged) wired at all three
sites. 1 XCTest (in-range rounding,
saturation both ways, NaN, infinities).

Verification: python replica x8,
swift_balance via vectors.py import,
exact-anchor subs, tree/commit/compare/
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE. iOS shell hardening,
nothing to mirror.

Next: CI/Appetize verdicts on this head
and be0581e1/sweep heads; SellLand verb
seam; G-702-1 texture/landmark; G-693-1
renderer host; G-715-1 water fog variant;
burst #1546; on-device fog/Buy Land/
VoiceOver.
