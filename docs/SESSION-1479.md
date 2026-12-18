# Session 1479 — direct-reply blocked-IM wording

CI verdicts first: 21b6ff46 (s1478) Lint 50202522824
SUCCESS, Swift 50202522831 FAILURE, Appetize
50202522915 FAILURE; 541feab4 (c727) Lint 50201433846
SUCCESS, Swift/Appetize FAILURE — same pre-existing
SwiftFormat / XCFramework+guardrails layers.

s1476/s1478 residue: a notification inline reply refused
by `@sendim=n` threw into the dispatcher's disconnected
plan, so the failure update said "Could not send reply
while disconnected. Tap to reconnect." — reconnect
cannot lift an RLVa lock.

- `ChatDirectReplyOutcome.blocked(request, notice:)`
  distinct from `.disconnected`.
- Dispatcher gains `imSendBlockedNotice` (nil default)
  + `onReplyBlocked` (no-op default), consulted only
  for 1:1 IM after peer resolution and the connected
  check: per-target `@sendim:<uuid>=add` exception
  (nil) sends normally, group chat is never gated, and
  the send closure (which keeps its own s1476 gate as
  defence in depth) is not attempted when blocked.
- `blockedUpdatePlan`: notice verbatim as body (no
  localization key), conversation category kept so a
  retry after the lock lifts works, deep link
  reconnect=false so tapping opens the conversation.
- SessionBridge host passes
  `RlvaUiGateDecision.sendImBlockedNotice` live and
  posts the blocked plan.
- 1 XCTest: blocked outcome/no-send/log, exception
  sends, group ungated, plan shape.

Residue: Android @sendim/@recvim hosts; G-702-1;
G-715-1 remainder; G-701-1 SellLand; burst #1546;
on-device.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
