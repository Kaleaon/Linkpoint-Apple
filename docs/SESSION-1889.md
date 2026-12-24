# Session 1889 - explicit save waits for started legacy bake

CI 93428090 queued/pending x3; 42277614 Lint failure
standing, Appetize + Swift Lint cancelled. Android head
unchanged at 3735bf31 (delta since c1014: none), so this
takes the owed legacy-bake audit, Android c3c21b5d
"Wait for started legacy bake before explicit appearance
save": inside the appearance-save mutex, cancelling the
pending debounced bake is not enough -- a legacy bake
that already handed off to its own job must be cancelled
AND joined, with cancellation re-checked, before the
explicit save publishes its terminal state, or the late
bake overwrites e.g. a no-modify save failure.

## Audit

iOS `SsaShapeSyncCoordinator.saveShape` publishes
terminal failures (preflight / save-plan) immediately and
has no legacy-bake task of its own; the legacy bake
scheduler contract is `AppearanceBakeCasPolicy`
(pending debounced + running generation, host wiring
still owed). That policy had no explicit-save
preemption: a running generation stayed publishable and
pending state survived an explicit save.

## Landed (Linkpoint-Apple only)

- `AppearanceBakeCasPolicy.Effect
  .cancelAndAwaitRunningLegacyBake(generation:)`.
- `explicitAppearanceSavePreemption`: cancels pending
  debounced bake (forced indices dropped, not merged --
  the save supersedes them), cancels-and-awaits the
  running generation, invalidates it so a late wake
  publishes nothing. Caller applies effects in order,
  awaits completion, re-checks its own cancellation
  (Android ensureActive after join), holds save
  serialisation throughout. Empty = nothing to wait for.
- `explicitSaveMayPublishTerminal`: save not cancelled,
  preempted generation unpublishable, no new bake
  running.
- 3 XCTest cases: pending+running preemption order and
  late-wake refusal, nothing/pending-only, new bake
  after preemption blocks the save terminal.

iOS parameters: pure @MainActor-owned policy state, no
geometry/touch/safe-area change, no entitlement widening.
Host wiring (live legacy-bake task applying the effects
from the explicit-save path) remains owed with the rest
of the AppearanceBakeCasPolicy host.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
