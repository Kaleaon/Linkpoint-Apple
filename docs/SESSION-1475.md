# Session 1475 — @recvim host consumption

CI verdicts first: 4d572eee (s1474 @touchall host) Lint
50192024339 SUCCESS, Swift 50192024344 FAILURE (sole
SwiftFormat step + verify), Appetize 50192024570 FAILURE
(XCFramework macos/ios/visionOS + static guardrails);
3532c88d (c725) Lint 50190487282 SUCCESS, Swift
50190487263 / Appetize 50190487324 FAILURE — same
pre-existing layers throughout. Mirror cycle 726 landed
3940ed13 mid-session (minimap label scrim remainder); this
chunk re-chained onto it.

`RlvaRestrictionStore.canReceiveIm` had zero host consumers
(code search: definition file only; Android likewise has
engine + test only, so this is iOS-origin and Android's
receive host is its own gap). Under `@recvim=n` incoming
1:1 IMs still displayed, logged, notified, and could
trigger presence auto-replies.

- `RlvaUiGateDecision.imReceiveBlocked` wired in `decide`,
  plus `receiveImBlockedNotice(store:senderId:)` (nil when
  disabled, unlocked, or per-sender excepted).
- SessionBridge chat flow: incoming non-history 1:1 IM
  entries are marked suppressed at first sight when
  `canReceiveIm(senderId:)` is false (sender = fromId,
  falling back to the session partner; group sessions
  excluded). First-sight marking mirrors owner-say
  suppression: a later restriction never retro-hides
  received IMs, a lifted one never resurrects blocked IMs.
- Suppressed entries are excluded from `imEntries` (so no
  display, unread, typing, or auto-reply), from chat-log
  records, and from background-notification evaluation.
  Outgoing and history entries are untouched.
- 1 XCTest: disabled allows, enabled blocks, per-sender
  `@recvim:<uuid>=add` exception, lift restores.

Residue: suppressed owner-say entries still reach
background-notification evaluation (pre-existing, not this
chunk); Android @recvim host; @sendim send host beyond MCP.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
