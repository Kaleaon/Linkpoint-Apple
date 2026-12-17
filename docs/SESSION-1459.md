# Session 1459 (iOS): login destination coordinate traps

CI at session start: s1458 cf99ac0b Lint
50120417180 FAILURE at Verify Swift file
reachability (same step on 09543289 /
c7abbcac / ad748ff0 / a392fc91; later sweep
heads 1468f27c onward Lint SUCCESS, so the
sweep's allowlist fix already covers it),
Appetize 50120417182 cancelled, Swift Lint
& Format 50120417488 queued. Sweep moved
main cf99ac0b -> 27d66cef -> 17220726
(login favorites/recents PR #290, MCP
bridge PR #310, git hooks PR #293).
SellLand probe: only the policy comment in
CommerceConfirmationPolicy.swift — still no
sell verb/host seam, nothing invented.

Chunk: trap/clamp residue in the newest
surface, LoginDestinationStore (PR #290).
LoginRecentRegion clamped outside
Int(entry.x.rounded()), so a persisted
recent coordinate that was NaN, infinite,
or out of Int range trapped on login-menu
load instead of failing open as the file
header promises; recordRecentRegion's
min/max clamp propagated NaN into storage.
LoginFavoriteLandmark's Codable synthesized
init bypasses its clamping init, so stored
JSON could carry coordinates past the
SLurl bounds and untrimmed labels into the
menu destination.

Landed: clampedRoundedCoordinate (NaN ->
minimum, infinities/out-of-range saturate,
in-range rounding unchanged) in
LoginRecentRegion; NaN-safe Float clamp in
recordRecentRegion; normalizeFavorites
rebuilds through the clamping init. 1
XCTest (wild/infinite/in-range recents,
stored-JSON favorite re-clamped + trimmed).

Verification: python replica x8,
swift_balance via vectors.py import,
exact-anchor subs, tree/commit/compare/
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE. iOS shell hardening,
nothing to mirror.

Next: CI/Appetize verdicts on this head
and 17220726/27d66cef; SellLand verb seam;
G-702-1 texture/landmark; G-693-1 renderer
host; G-715-1 water fog variant; burst
#1546; on-device fog/Buy Land/VoiceOver.
