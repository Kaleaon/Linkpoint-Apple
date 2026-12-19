# Mirror cycle 779 — iOS leg

Apple 8c4211ab..84129467 audited: s1572 (14bc4c3b, wires
c767 GroupNoticeSendGuardPolicy into the composer, l10n
ratchet) + s1573 (84129467, ratchet ceiling, group-notice
test, ProgressView accessibility audit) — iOS origin, nothing
to mirror in. Lock clear (s1573 complete), so the oldest
staged item lands: c768 VoiceOfflineIceRecoveryPolicy
(Android a56dea42 voice offline ICE recovery), staged
2026-12-18 under the s1554 lock.

Landed wired, not as a dead policy (the reachability ratchet
forbids new unwired policies): VoiceParityCoordinator gains
parkOfflineRecovery / takePendingOfflineRecoverySpec /
offlineIceFailureDecision / shouldForwardCollectedVoiceEvent
over its existing generation, retryAlreadyTriggered latch,
and cached-ICE state. Park re-checks connectivity at the
park instant (host passes the NWPathMonitor/scenePhase
reading taken synchronously in its lock/actor): still
offline parks, already online proceeds immediately so the
spec is never stranded, stale generation/session aborts.
ICE failure is decided synchronously in teardown before the
failed transition/emit — current session emits exactly
once, collector skips IceConnectionFailed, offline parks
before the attempt budget, online launches one recovery
(first-attempt TURN shortcut only when started without
cached ICE servers and cached servers are now available),
exhausted budget clears the parked spec and ends continuity.
No attempt cap, protocol call, or string invented: the host
supplies maxAttempts at the call site. iOS parameters:
single-window touch shell, one voice sheet/banner, no
foreground service, no macOS window/menu state.

Tests: staged 10 policy XCTest + 5 coordinator-wiring
XCTest. pbxproj ids A1B2C3D4E5F6042C-042F.
UNVERIFIED-ON-APPLE (no Xcode in sandbox; Appetize owed).

Queued: land c769, c770, c772, c774, c777 staged in order;
host call sites (synchronous teardown callback, NWPathMonitor
park/handover, collector skip) with the Android attempt cap
read from source; ground-sit/PiP audit; on-device.
