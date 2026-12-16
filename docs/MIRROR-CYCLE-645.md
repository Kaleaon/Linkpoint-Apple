# Mirror cycle 645 — iOS leg

Apple head at leg start: `6c63962a` (cycle 644 async
post-first-frame optional-material staging). Target (a): newest
base landing `linkpoint-base f9daa792..4d4101fc` (22 commits,
PRs #27 BaseHttp extraction, #32 unused imports, #33 session
recovery coordination, #36 CapabilityAssetCache single-flight,
#38 native release workflow).

## Chunk: session-recovery coordination policy (PR #33)

The base-internal parts (#27/#32/#36/#38) need no shell copy —
appleMain `HttpCFNetwork` already delegates to `BaseHttp` in
base, and the asset cache is internal to base fetchers. The
shell-facing contract is #33: `ErrorRecoveryManager` attempt /
success / exhausted callbacks, dead-letter queue with manual
retry, single-run guard, offline pause, cancellable pending
jobs, sanitized diagnostics, and `ViewerSession` wiring caps
recovery (`EVENT_QUEUE_RECOVERY`, max 3) and circuit recovery
(`CIRCUIT_RECOVERY`, max 2) through it, with `canRetry` only
when the exhausted queue is non-empty.

`SessionRecoveryPolicy645` translates that decision surface to
iOS parameters (touch, single-window, safe areas owned by the
shell, strict lifecycle): pure value types, no SwiftUI/UIKit/
Network imports; the shell feeds NWPathMonitor + scenePhase in.
Background/inactive defers attempt execution exactly like
offline — iOS suspends the process, so no retry is faked in the
background; it resumes on `.active`. `canRetry` additionally
requires foreground, and the retry affordance is a 44 pt touch
target shown only in the failed phase. Backoff is base-exact
(1s/2s/4s cap, shift capped at 20), `maxRetries` floors at 1
with no upper cap (base removed the old cap of 3), sanitization
mirrors base regexes (including its space-eating
`Authorization:[REDACTED]` shape), cancellation is not a
failure, and `cancelPending(clearExhausted:)` preserves the
dead-letter queue for the failure banner unless teardown
clears it. Event-queue exit gate: cancelled / intentional
logout / logging-out / disconnected are ignored, blank seed
fails immediately, the 4th consecutive recovery fails at the
cap of 3.

Tests: constants/backoff, sanitize, exhaust→manual-retry→
success, offline/background pause + single-run guard,
cancel-preserves-exhausted, exit gate, banner retry visibility.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance via
vectors.py import + python replica only.

Catch-up: wire the policy into the live session banner /
retry button and NWPathMonitor+scenePhase feeds (execution
stays in base); off-main prepare + warm-up precompile (c644);
G-638-1 remainder (`copyTaskInventoryToFolder` base verb needs
a base claim; SwiftLint layer); Appetize/SwiftLint verdicts on
this commit; on-device proof. Disk 51 GB, below the 55 GB
floor — source-only, no downloads.
