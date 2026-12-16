# Mirror cycle 648 (iOS): live base recoveryState feed

Apple head at leg start: `b2725b48` (c647 `1e00efbe` plus two
SwiftFormat fixes `ac4f4a6b`/`b2725b48` from the other loop;
Appetize/SwiftLint still pending on `b2725b48` at leg start).
Base head: `4fa5741c`.

## Chunk

Wire the base `ViewerSession.recoveryState` surface
(linkpoint-base PR #33: phase IDLE/DETECTING/RECONNECTING/
RECOVERED/FAILED, attempts, maxRetries, isOnline, canRetry)
into the c646 session-recovery banner, whose `apply(...)` seam
was left for exactly this.

- `SessionRecoveryBaseBridge648.swift` (new, pure, no
  linkpoint_base import): plain snapshot + stateful mapper.
  Unknown phases ignored, IDLE only clears a base-raised
  banner, RECOVERED only forwarded after a base-raised phase,
  duplicates dropped, negative attempts clamped. No
  fabricated state.
- `SessionBridge`: dynamic probe for `recoveryState` in
  `startFlowCollectors` (vendored XCFramework may predate
  PR #33 — same reason `probeBaseCapabilities` exists);
  collects via `FlowBridge`, extracts snapshots dynamically,
  publishes to `SessionLifecycleStore.baseRecoverySnapshot648`
  (equal-suppressed). Retry probes the Kotlin suspend
  `retryRecoveryWithCompletionHandler:` selector.
- `SessionRecoveryLiveController646.applyBaseSnapshot648`:
  base-raised phases win over the shell auto-relogin feed
  until base returns to IDLE.
- `ContentView`: feeds snapshot changes into the banner;
  Retry tries base `retryRecovery()` first and falls back to
  the existing `reconnectSession` verb when the base surface
  is absent.
- Tests: `SessionRecoveryBaseBridge648Tests` (mapper gating,
  dedupe, clamps, name normalization, base-wins precedence).
- pbxproj: both new files registered (F648 ids).

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM): swift_balance via
the fixed Apple `vectors.py` import on every touched Swift
file, plus a python replica of the mapper decisions.
Appetize/SwiftLint verdicts pending CI on the landed commit.

## Remaining

- Appetize verdict on `b2725b48` and on this commit.
- On-device/Xcode proof; confirm the vendored XCFramework
  actually exposes `recoveryState` (dynamic probe degrades
  to the c646 shell feed until it does).
- G-638-1 remainder (base copyTaskInventoryToFolder verb
  needs a base claim; SwiftLint layer).
