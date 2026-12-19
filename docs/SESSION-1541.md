# Session 1541 — quick-reply TTL and per-conversation fold keys

CI verdicts on 8905a478 (session 1540): Lint workflows success;
Swift Lint & Format failure (pre-existing SwiftFormat/SwiftLint
findings across many files, none in the toast files); Appetize
failure in the linkpoint-base XCFramework step — the pinned base
(4fa5741c) plus the staged patch stack in
`scripts/build-linkpoint-base-xcframework.sh` no longer compiles
for macosArm64/iosArm64 (`ViewerSession.kt` conflicting
declarations, overload ambiguity around `valuesSnapshot` /
`putIfAbsent` / `complete`). The session 1540 `//` SwiftPM compile
fix held: the failure moved past Swift into the Kotlin/Native base
build. Bumping the pin past the 26-patch staged stack is its own
chunk, not folded into this one.

## Landed

Android `QuickReplyToastPolicy` parity for the two remaining
quick-reply contract gaps:

- **TTL split.** Direct IM / group quick-reply toasts now
  auto-dismiss after 10 s (`quickReplyToastAutoDismissMs`,
  Android `TOAST_TTL_MS`), while dismiss-only simulator alerts
  keep 6 s (`defaultToastAutoDismissMs`). `scheduleToastAutoDismiss`
  picks the delay from the visible toast's `supportsQuickReply`,
  so present, coalesce-fold refresh, and pause/resume all arm the
  same TTL. Both values stay injectable via the initializer.
- **Per-conversation fold identity.** `ToastCoalescePolicy.key`
  for DM/group toasts is now kind + partner/group UUID only
  (Android `coalesceKey`: kind plus conversation, never display
  text), so a follow-up line in the same conversation inside the
  3 s window folds into the visible card — latest body, message
  count, move-to-end, refreshed expiry (session 1540) — instead
  of stacking a second card. Simulator alerts keep
  kind + sender + display-text identity so distinct alerts from
  one sender never fold together.

Tests: `testQuickReplyKeyIgnoresDisplayTextButAlertKeyDoesNot`
(policy) and `testQuickReplyToastsUseTenSecondTtlAndFoldPerConversation`
(coordinator: 10 s arm, fold of a different body, pause/resume
TTL, 6 s alert arm).

iOS shell wiring of the existing Android contract; nothing to
mirror. UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode): verified by
swift_balance, a Python replica of the key/TTL selection, and
readback of the pushed blobs.
