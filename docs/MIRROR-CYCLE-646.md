# Mirror cycle 646 — iOS leg

Apple head at leg start: `716df242` (cycle 645
SessionRecoveryPolicy645). Target: c645 catch-up — live banner
wiring for that policy.

## Chunk: live recovery banner

`SessionRecoveryLiveController646` (@MainActor @Observable,
LinkpointCore) owns presentation decisions; 
`SessionRecoveryBannerView646` (app-only SwiftUI, excluded from
LinkpointCore in Package.swift) renders it in the root
`safeAreaInset` over the mounted connected shell — non-modal,
no @FocusState, announcements posted politely through the
existing live-region modifier, so VoiceOver focus never moves.

Feeds, all live in `ContentView`: NWPathMonitor online state
(started once on appear, idempotent), scenePhase (only
`.active` is foreground; `.inactive`/`.background` defer
exactly like offline — iOS suspends the process, no retry is
faked while suspended), and the bridge auto-relogin signals
(`isAutoReconnecting` / `reconnectingAttempt` ->
attempt x-of-max, return to `.connected` -> recovered).
The disconnected password/MFA banner keeps precedence in the
inset; the recovery banner shows otherwise.

Semantics: attempt x-of-max while reconnecting; waiting-for-
network / waiting-for-foreground while deferred; recovered
announced once per transition (re-renders and repeat feeds do
not re-announce) with a 44 pt Dismiss; failed shows a 44 pt
Retry only when canRetry (base allows it AND online AND
foreground AND not already consumed). Retry is exactly-once
per failed presentation; a retry requested while waiting is
deferred and flushes exactly once when online + foreground
both return. A new failure re-arms Retry.

Honest seam: base `recoveryState` / `retryRecovery`
(linkpoint-base PR #33) is not yet exposed through
SessionBridge, so caps/circuit recovery failure reaches the
banner through the controller's `apply(...)` seam once that
callback is bridged; Retry is wired today to the bridge's
existing `reconnectSession` verb. Also fixed en route:
SessionRecoveryPolicy645 + its tests were SwiftPM-only — both
are now in the Xcode project alongside the new files.

New `session.recovery.*` keys (en/fr/ja): reconnecting
(attempt %1$lld of %2$lld), waiting_network,
waiting_background, recovered, failed, retry, dismiss.

Tests: reconnecting/recovered announce-once, offline and
background deferral, failed Retry iff canRetry + exactly-once,
deferred retry flush, new-failure re-arm.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance via
vectors.py import + python replica only. Appetize/Xcode run
owed. Disk 51 GB, below the 55 GB floor — source-only, no
downloads.
