# Mirror cycle 1120 (iOS) - IM search guards

Apple b5bf1158..3dd2444c is s2029 alone (IM compose
search skeleton/timeout policy, Android 9d37cbb7);
Android a31a74ae..59c54e30 is a CI exec-bit restore
only, no contract. The queued IM-search item thus
landed via the 20-minute loop, but without the three
defect fixes queued at c1119, so this leg adds them
as ImComposeSearchGuardPolicy over the s2029 policy:
debounce-pending or stale-generation/query state
presents as skeleton, never false emptyNoResults or
a stale list/timeout card; acceptsResult requires
matching generation, matching trimmed query and the
2-character floor; retry is bound to the query
captured at timeout -- an edited field yields
restartForEditedQuery (fresh debounce) instead of
silently retargeting, and a too-short capture is
invalidQuery. XCTest x6 covers generation/query
acceptance, debounce, stale, settled pass-through,
bound retry and edited restart.

Owed: IM compose sheet host wiring capturing
(generation, query) at search start/timeout and
consuming the guard, skeleton/timeout card views,
localisation keys, hudDisabledContainer producer +
HUD chip host, frosted host + liquid-glass envelope
producer, wearable/icon-registry/banner/settings
queued, compact hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
