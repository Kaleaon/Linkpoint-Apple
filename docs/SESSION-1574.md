# Session 1574 — simulator failure batch (23 -> ~18 expected)

CI verdicts: 84129467 Lint workflows SUCCESS, static guardrails
SUCCESS (s1573 ratchet fix held), Swift Lint FAILURE
(pre-existing), Appetize FAILURE — simulator 4619 tests / 23
failures (AccessibleLoading and GroupNotice clusters cleared).
b9a8272d (mirror c779) guardrails SUCCESS, simulator still
running at audit time. macOS/iOS-device/visionOS still base
XCFramework.

Fixes, each root-caused from the 84129467 simulator log:

- **Region-restart modal preemption**
  (`NotificationPresentationCoordinator`): an object-sender
  modal alert occupied the active slot, so the simulator
  region-restart modal queued behind it and the follow-up
  update never surfaced (SystemDialogPolicyTests:408/428).
  A restart-classified modal now preempts an active
  non-restart modal; the displaced modal stays queued and
  resurfaces on acknowledgement. Restarts among themselves
  keep FIFO order.
- **Persisted session context race** (`AutoBugReporter`):
  the deferred init persist on the IO queue raced breadcrumb
  persists — drop-if-persisting could discard the newest
  screen, and remove+move left a window where
  `session-context.txt` was absent (DiagnosticsAndShellTests
  XCTUnwrap at load). Persists now serialize on a condition
  (same-thread re-entrancy still refused) and the write is an
  atomic `replaceItemAt`.
- **GroupInfoAdminHubTests**: `canInviteToGroup` is
  session-gated like the other `can*` actions — the test now
  asserts the offline false, binds a session, then asserts
  true. Role sort expectation corrected to production order
  (owner, named roles, Everyone base role last).
- **ThemeContrastAuditTests**: the B0-must-move scrim
  expectation was arithmetically wrong — black ink is
  6.0:1 over the black-tile composite and 11.7:1 over the
  white-tile composite, so `labelScrim` correctly returns
  B0 untouched. The test now asserts that, keeping the
  mid-grey 0x80 derivation case.

Verification: python replica of the scrim derivation and
modal-queue preemption PASS; swift_balance ([],0) on all
four edited files; no trailing whitespace.
UNVERIFIED-ON-APPLE.
