# Mirror cycle 495 (iOS): PR #159 AIS -> UDP inventory fallback

Android PR #159 (AIS failure -> UDP FetchInventoryDescendents +
circuit breaker) mirrored as a bounded pure Swift policy:
`Linkpoint/InventoryFetchFallbackPolicy.swift` +
`LinkpointTests/InventoryFetchFallbackPolicyTests.swift`
(11 XCTest cases).

## Contract

- Fallback decision per AIS failure kind: not-configured /
  transport / timeout / malformed / HTTP 404/405/410/501/5xx
  fall back; cancelled and auth/client errors (400/401/403/
  409/422) surface instead of being masked.
- Circuit breaker: 3 consecutive counted failures open it for
  a 60 s cooldown; then one half-open probe under a 30 s
  lease; probe failure re-opens, AIS success resets. A UDP
  success never resets the AIS breaker.
- In-flight dedupe by identity key (owner + sort + flags +
  folder set); a different owner or sort never joins.
- Success freshness TTL 30 s; expired entries prune on begin.
- Generation tickets guard every completion: stale replays
  are ignored, and re-asking for the fallback plan under the
  same ticket is idempotent (no double breaker count).
- Owner id and sort order pass through verbatim into every
  UDP batch; folders batch 255-per-message with no truncation
  (600 folders -> 255/255/90 in tests).

## iOS parameters

Touch single-window inventory sheet, no new surface; safe
areas unchanged; strict lifecycle — all timing is injected
monotonic seconds, so suspension cannot stretch cooldown,
probe lease, or TTL, and nothing here holds a background
task or self-retries. No new entitlement/sandbox surface.

## Android defects not copied

No TTL, non-idempotent replay, no dedupe, hardcoded
owner/sort, take(255) truncation — each addressed above.

## Owed

Live AIS cap / UDP circuit execution and wiring are
linkpoint-base (U-67). Camera-bookmark iOS catch-up remains
owed (not taken this cycle). UNVERIFIED-ON-APPLE (no Xcode);
Appetize verdict owed.
