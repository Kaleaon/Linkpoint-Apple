# Mirror cycle 517 — iOS — Android PR #378 EventQueue backoff/watchdog

Origin: PR #378 merge 4d6b9f65 (feature 607d9966, base dbda1e28,
5 files +930/-82): duration-gated EventQueue classification
(499/502 held only at >=5 s active elapsed; immediate 499/502 and
all 503/504 transient with bounded exponential backoff, cap
min(base*30, 30 s); 404/410 gone), in-loop seed-fetch retries
(15 max, shift-capped backoff to 30 s, offline pause consumes no
budget, permanent non-retryable seed error records
CAPS_FETCH_GONE and cleanly disconnects, consumed seed never
re-POSTed), watchdog liveness (connected only, 90 s stale,
max 2 recoveries then clean disconnect, ack/single-use seed
preserved, lastOk/attempts not reset by restart).

iOS slice: `EventQueueBackoffWatchdogPolicy` pure decision
surface + 9 XCTest vectors, superseding cycle 424's
unconditional held-poll step. iOS translation: active-elapsed
(suspension excluded) and sceneActive gates so backgrounding
cannot fake a held poll or burn a watchdog attempt; saturating
backoff arithmetic. Policy-only; live poll/watchdog wiring is
catch-up G-517-1. UNVERIFIED-ON-APPLE (no Xcode; Appetize owed).

Landed mirror cycle 518 (G-517-0): staged slice parented on fresh
remote head; test import made conditional (LinkpointCore under
SwiftPM / Linkpoint under Xcode) so Appetize swift test can build it.
