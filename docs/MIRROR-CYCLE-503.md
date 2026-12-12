# Mirror cycle 503 — iOS leg

Target: Android `ce10de8b0f` "fix(login): raise login/seed
response caps so large accounts can connect", in delta
`bca61a0a..8707335d` (8 commits / 15 files, PAT compare
read exactly; only the login/seed slice mirrored here —
LSL editor, SharedTextureCacheCoordinator and CI/docs
slices stay queued for later cycles).

## Exact Android semantics

- Login XML-RPC reply: 1 MiB -> 16 MiB
  (`MAX_XMLRPC_RESPONSE_BYTES`, now `internal`; matches
  `Http.DEFAULT_MAX_RESPONSE_BYTES`, still bounded). The
  reply carries account-scaled payloads (inventory
  skeleton, buddy list, gestures); a large Agni account
  legitimately exceeds 1 MiB and was blocked from login
  outright (Erin, 2.0.247).
- `/get_grid_info`: stays 1 MiB (small, fixed-shape).
- Small fixed-shape capability replies (SetDisplayName,
  SimulatorFeatures, GetDisplayNames, legacy material):
  stay 1 MiB (`MAX_CAPABILITY_RESPONSE_BYTES`).
- Seed reply: new 8 MiB cap (`MAX_SEED_RESPONSE_BYTES`),
  used by `Caps.fetchWithFeatures` — full capability map
  plus inline SimulatorFeatures.
- EventQueueGet batch: new 8 MiB cap
  (`MAX_EVENT_QUEUE_RESPONSE_BYTES`), used by the
  `EventQueue` poll — scales with queued activity.
- Android regression test `LoginResponseCapTest`: >1 MiB
  login skeleton (6,000 folders) and >1 MiB seed body
  succeed with the exact caps asserted; small replies
  still fail at 1 MiB + 1.

## iOS translation

`Linkpoint/HttpResponseCapPolicy.swift` (cycle-455 policy,
already in the Xcode project — no pbxproj change):
`maxLoginResponseBytes` 1 MiB -> 16 MiB, new
`maxSeedResponseBytes` / `maxEventQueueResponseBytes`
8 MiB, explicit `maxGridInfoResponseBytes` 1 MiB,
`maxCapabilityResponseBytes` unchanged at 1 MiB. A
`Domain` classifier + `cap(for:)` / `accepts(bodyBytes:
domain:)` keeps call sites naming the body they fetch
instead of picking a bare number. Tests: constants plus
`testLoginSeedEventQueueCaps503` (exact-cap / cap+1 /
>1 MiB / negative verdicts per domain) and accumulate
hardening vectors.

iOS parameters: no UI surface (touch / single-window /
safe areas untouched); caps are a memory-safety bound
under iOS strict lifecycle — rejection throws for the
caller to surface, never silent truncation, and a
backgrounded app must not buffer an unbounded body
(jetsam). The live login/seed/event-queue fetch itself
is base-owned (commonMain `Login.kt` / `Caps.kt`, U-67
in flight) — this shell policy is the iOS half and is
honestly unwired until the base `Http` cap seam lands;
no macOS shell code or settings copied.

Defects not copied: seed/event-queue/login bodies
inheriting the small-capability cap (the Android bug),
bare-number cap selection at call sites, and an
overflow-trapping `total + chunkCount` accumulation
(now compare-before-add, negatives throw).

Verification: swift_balance ([],0) on both Swift files
via vectors.py import, python mirror of the cap vectors
PASS, PATCH + tree/content readback. No Xcode here —
UNVERIFIED-ON-APPLE, Appetize owed.

Catch-up: base Http cap seam + live login/seed/EQ wiring
(U-67); remaining `bca61a0a..8707335d` slices (LSL
editor guards, SharedTextureCacheCoordinator).
