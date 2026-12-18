# Session 1476 — @sendim host consumption

CI verdicts first: 802eb6de (s1475 @recvim host) Lint
50194512184 SUCCESS, Swift 50194512112 FAILURE, Appetize
50194512170 FAILURE; 3940ed13 (c726) Lint 50193115302
SUCCESS, Swift 50193115495 / Appetize 50193115392
FAILURE — same verdict pattern as the step-verified
pre-existing SwiftFormat / XCFramework+guardrails layers.

`RlvaRestrictionStore.canSendIm` was consumed only by the
MCP social path; the resident's own IM sends were ungated
under `@sendim=n`.

- `RlvaUiGateDecision.imSendBlocked` wired in `decide`,
  plus `sendImBlockedNotice(store:targetId:)` (nil when
  disabled, unlocked, or per-target excepted).
- SessionBridge `onSendInstantMessage` seam gated on
  `canSendIm(targetId:)`, returning false when blocked.
  That one seam carries MessagesView manual sends, radar
  and dispatcher sends, draft reattach, and presence
  auto-replies, so all of them honour the lock and the
  per-target `@sendim:<uuid>=add` exception.
- Notification inline reply (`sendPrivateIm`) gated the
  same way; throwing routes to the dispatcher's failure
  plan, never a fake sent record. Group chat is untouched
  (the gate's target is a resident, matching the MCP
  social path's im/group_chat split).
- Residue from s1475 closed: owner-say suppressed entries
  are now also excluded from background-notification
  evaluation, matching their local-entry and chat-log
  exclusion.
- 1 XCTest: disabled allows, enabled blocks, per-target
  exception, lift restores.

Residue: blocked manual send returns false with no
user-facing notice wired yet (composer keeps its draft
path unchanged); direct-reply failure wording still says
"while disconnected"; Android @sendim/@recvim hosts.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
