# Mirror cycle 563 — iOS leg: MapBlockReply arbitration

Origin: Android PR #579, merge
`38d0bdcff8ea3e8409a2938a19d93619e3cd9f92` (head `f8527879`,
base `e00c5c5b`, 6 files) — "Fix 4 broken main unit tests and
stabilize flaky core inventory test". Its one substantive
runtime contract is in `ViewerSession`'s MapBlocks handler:
while a region-name search is active, a MapBlockReply must not
complete a concurrent teleport map-name waiter via the
canonical sentinel or an empty reply (previously only a reply
that itself completed the search was suppressed, so an empty
reply mid-search failed the teleport lookup — the new
`emptyMapBlockReplyDuringActiveRegionSearchDoesNotFailConcurrentTeleportLookup`
regression test). The rest of PR #579 is test stabilization
plus `Locale.ROOT` diagnostic formatting, so the #572 i18n
fallback was not needed this cycle.

Landed in Kaleaon/Linkpoint-Apple only:

- `Linkpoint/MapReplyArbitrationPolicy.swift` — stateless
  arbitration of one MapBlockReply: search-active flag
  (including the reply that completes the search), sentinel
  search completion, search accumulation (sentinel skipped,
  online only, case-insensitive substring, last copy per grid
  coordinate), and the teleport waiter decision (no-target and
  exact case-insensitive match complete even mid-search;
  sentinel/empty completion suppressed for the whole life of
  the search; empty completes only after the 3 s active
  window when no search runs).
- `LinkpointTests/MapReplyArbitrationPolicyTests.swift`
  — 11 XCTest mirroring the Android contract, including the
  PR #579 regression scenario.
- pbxproj C563 registration and a reachability-allowlist entry.

Credited, not duplicated: cycle 433 MapSearchTeleportPolicy
(wire ids, tile/viewport math, original lookup completion,
isBlockOnline). iOS parameters: single-window touch UI, search
sheet and teleport lookup concurrently in flight, strict
lifecycle owned by the caller (disconnect/background drops
both; nothing queued). MapBlockRequest/MapBlockReply codecs
stay in the base; no protocol behaviour invented.

Verification: swift_balance ([], 0) on both Swift files and a
Python replica of the full decision truth table. No Xcode on
the build VM — UNVERIFIED-ON-APPLE; Appetize owed.

Catch-ups: G-563-1 live wiring (base session MapBlockReply
dispatch consumes the arbitration; search snapshot merge/sort
and waiter resolution); G-563-2 Xcode/Appetize verdict.
