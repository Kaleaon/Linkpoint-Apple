# Session 1450 -- localized disconnect banner strings

CI verdicts first: a7d88ece (session 1449) Lint 50075219488
+ Swift Lint & Format 50075219764 SUCCESS -- the biometric
settings view, hub wiring, and new catalog keys are
format/lint clean. Appetize 50075219563 still in progress
at session start; its verdict rides the next session.

Chunk: the localized disconnect strings queued since cycle
710. The login disconnect banner composed its message and
primary label from English literals in
`NetworkHandoverRecoveryPolicy.DisconnectNotice` (kicked
title, Acknowledge, Reconnect / Reconnect to <region>, the
blank-reason default, and the "<detail> in <region>."
template), so a kicked or dropped user read English
regardless of locale.

- `DisconnectNoticeStrings`: a pure value carrying the six
  strings, defaulting to the exact English policy strings.
  `formattedDetail(strings:)`, `localizedReconnectLabel`,
  `localizedBannerMessage`, and
  `localizedPrimaryBannerLabel` apply the same Android
  formatting rules (blank-reason default, trailing period
  stripped/re-added once, region appended only if not
  already named) over host-resolved strings; templates
  carry `{detail}` / `{region}` placeholders the notice
  substitutes itself, so the policy stays free of any
  localization import. The existing no-argument accessors
  delegate to the English defaults -- behaviour unchanged
  for every other caller. A detail already ending in the
  CJK full stop keeps it instead of gaining an ASCII
  period, and the region template never doubles it.
- Login host resolves the strings from the catalog for the
  environment locale (blank-reason default reuses the
  existing `session.disconnected.no_response` key) and
  passes them to the banner; identifiers and the cycle-710
  acknowledge-only truth table are untouched.
- Localization: 5 new `session.disconnect.*` keys x 11
  locales (xcstrings 3381 -> 3386) + typed
  `L10n.Session` accessors; coreKeys 389 -> 394 (comment +
  count test). The unused English `disconnectTitle` /
  `disconnectDismissLabel` policy constants stay as-is --
  no host renders them yet.
- +1 XCTest covering localized dropped/kicked composition
  and English-default parity with the legacy accessors.

iOS shell localization of a cycle-710 policy -- Android
already localizes its banner, nothing to mirror.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, a Python replica of the
detail composition, xcstrings JSON + locale-parity
asserts, and CI on the landed head. On-device VoiceOver
check of the kicked banner still owed. Next: Appetize
verdict a7d88ece + this head, G-698-1 retained-chat strip,
G-702-1 texture/landmark, G-693-1 renderer host, G-689-1
inline transcript, G-694-1 staged-file deletion host,
G-701-1 BuyLand/SellLand, burst #1546.
