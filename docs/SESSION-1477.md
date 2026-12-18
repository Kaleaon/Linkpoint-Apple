# Session 1477 — blocked-send notice wiring

CI verdicts first: 8a0db652 (s1476 @sendim host) Lint
50196812568 SUCCESS, Swift 50196812651 FAILURE, Appetize
50196812702 FAILURE; 802eb6de (s1475) same pattern —
pre-existing SwiftFormat / XCFramework+guardrails layers.
(Code-search API hit its rate limit mid-session; file
fetches were unaffected.)

s1476 gated IM sends under `@sendim=n` but a refused
manual send only surfaced the composer's generic
connection-failure banner, and nothing warned before
typing. The draft was already retained on refusal
(`ChatMessageComposerView.send` clears only on true).

- `ChatMessageComposerView.blockedNotice` (nil default):
  a live lock banner above the composer
  (`im_send_blocked_notice`) plus
  `resolvedFailureMessage(blockedNotice:fallback:)`, so a
  refused send reports the restriction, never a fake
  connection failure. Retry still re-attempts the retained
  draft, so lifting the lock and tapping retry sends.
- Both 1:1 IM composer surfaces pass
  `RlvaUiGateDecision.sendImBlockedNotice(store:targetId:)`
  live: the Messages thread and the detached sheet
  (which gains the `CommerceInventoryStore` environment
  its presenting Messages view already requires).
  Per-target `@sendim:<uuid>=add` shows no banner for
  that partner. Group/local composers pass nil, unchanged.
- 1 XCTest on the failure-message resolution.

Residue: radar/dispatcher IM sends still report their
generic failure wording under the lock; direct-reply
failure wording still says "while disconnected";
Android @sendim/@recvim hosts; G-702-1; G-715-1
remainder; G-701-1 SellLand; burst #1546; on-device.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
