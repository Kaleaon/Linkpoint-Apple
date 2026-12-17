# Mirror cycle 705 — iOS leg

Delta contract: Apple `4768984d..2ffeeeb0` is session
1439's own G-702-1 RLVa-into-chat-host landing (iOS
origin, nothing to re-mirror); Android
`dc4cfe77..b3fb4308` is one test-only commit keeping
renderer guardrail source-scraping tests within their
ceilings — no user-facing or shared contract, nothing
genuine to mirror. This leg advances the queued
G-702-1 remainder instead.

Landed the world drop verb host:

- `WorldViewportHostView` (iOS only, `#if os(iOS)` —
  macOS/visionOS hosts untouched, never a copy) is now
  a `cockpitInventoryDropDestination` with the cycle-704
  targeted drop-zone overlay inside the safe area.
- Drops route through `worldDropAction` against live
  RLVa state via the session-1439
  `restrictions(fromRlvaStore:)` mapping, resolving the
  payload against the live inventory snapshot first —
  a stale payload for a deleted item rejects.
- Objects rez through the existing
  `rezInventoryItemInWorld` (2 m in front, its own
  session/error handling); wearables wear through
  `wearablesController.wearItem`, whose guards re-check
  at send. No new protocol behaviour.
- Textures stay rejected: there is no picked-face
  modify seam yet, so `targetCanModify` is never
  guessed true. Landmark/other reject in policy.
- 1 XCTest: RLVa rez/addoutfit store gates both world
  verbs, texture rejects without a modify seam,
  disabled store rez/wear allow.

Catch-up G-702-1 remainder: texture apply on a
picked modifiable face, landmark insertion (needs
landmark target data), Pencil hover/squeeze host,
Xcode/VoiceOver proof. G-698-1 post-disconnect strip
and G-701-1 remainders remain. UNVERIFIED-ON-APPLE.
