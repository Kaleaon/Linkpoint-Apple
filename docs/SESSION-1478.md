# Session 1478 — radar blocked-IM wording

CI verdicts first: 541feab4 (c727 biometric guard) Lint
50201433846 SUCCESS, Swift 50201433776 FAILURE, Appetize
50201433951 FAILURE; cb483b86 (s1477) Lint 50199636769
SUCCESS, Swift 50199636717 FAILURE, Appetize 50199636742
FAILURE — same pre-existing SwiftFormat /
XCFramework+guardrails layers.

s1477 residue: radar IM sends refused by `@sendim=n`
still reported generic failure wording.

- `RadarActionHandlers.imSendBlockedNotice` (nil default):
  `routeAction` consults it only after a refused send, so
  a blocked target reports the restriction and a
  per-target `@sendim:<uuid>=add` exception (nil) keeps
  the generic wording. Draft text is untouched either
  way (the sheet clears only on `.sentInstantMessage`).
- The production radar sheet in `AppContentDispatcher`
  (which already holds `CommerceInventoryStore`) passes
  `RlvaUiGateDecision.sendImBlockedNotice(store:targetId:)`
  live on the failure path, falling back to the localized
  generic failure string.
- 1 XCTest: blocked notice vs ordinary failure wording.

Residue: direct-reply failure wording still says
"while disconnected" (host plan is policy-only in tree);
Android @sendim/@recvim hosts; G-702-1; G-715-1
remainder; G-701-1 SellLand; burst #1546; on-device.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
