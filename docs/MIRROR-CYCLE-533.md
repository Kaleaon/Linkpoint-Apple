# Mirror cycle 533 — iOS leg

Origin: Android PR #373 "Fix ViewerSession sit-latch clock,
pause parity, and handover coalescing" (merge
ace173b6fdf450030344181aaa224c9b9b29e4ca, head 093e670a,
5 files +322/-62, ViewerSession.kt + 4 test files).
Apple head at start 2abbe882 (cycle 532). No prior iOS
sit-latch/pause-parity/handover-coalescing contract;
MonotonicCircuitPingPolicy (481), NetworkHandoverRecovery
Policy and BackgroundSessionPolicy (426) credited — 481's
reset-pause-on-rebind rule is superseded by this parity
contract.

Semantics: all sit/stand latch and pending-sit deadlines
on the monotonic clock (600 ms stand/ground latches,
3,000 ms transition grace, 5 s/15 s sit-request deadlines,
100 ms active vs 1,000/2,000 ms idle AgentUpdate);
unconfirmed sit/stand grace expiry reverts to simulator
truth and clears both latches; AgentPause parity preserved
across same-circuit transport rebinds (background keeps
paused, foreground resumes with incremented serial),
foregrounding while RECONNECTING keeps paused so resume
fires on reconnect, RECONNECTING -> CONNECTED re-arms the
10 s background pause debounce or resumes if foregrounded;
new-region circuit is the only reset; overlapping
handovers coalesce into an immediate follow-up rebind
breaking the 3 s probe wait, silent probe enters
RECONNECTING with one retry, second silence escalates to
full reconnect; teardown clears pending handover.

Landed: `Linkpoint/SitLatchPauseHandoverPolicy.swift` +
`LinkpointTests/SitLatchPauseHandoverPolicyTests.swift`
(17 XCTest) + pbxproj C533 IDs + this doc. API-only
landing (local checkout untouched, execution-risk
precedent).

iOS translation: scenePhase lifecycle (.background arms
inside the finite background-task window, .active resumes,
.inactive transient no-op), persisted parity flags as
source of truth across suspension, mach_continuous_time
monotonic source supplied by the shell (never Date or
systemUptime), single-window touch shell unchanged, no
new surface/safe-area impact.

Origin defects recorded, not copied: unbounded
handoverPending coalescing loop (flapping interface can
starve escalation) — capped at 3 follow-ups here;
pending-flag/CAS race can strand pending — single state
machine here; agentPaused cleared before AgentResume
send / only-if-still-foregrounded after rebind send
(failed send or mid-send backgrounding inverts parity) —
clears only on confirmed send here; followOwnAvatar
else-branch unconditional ground-latch clear kills a live
600 ms window — confirmation/expiry only here.

Catch-up: G-533-1 live wiring (ViewerSession/base sit
latches, scenePhase -> pause parity, NWPathMonitor
handover -> coalescer, AgentPause/Resume send-confirm
callbacks); G-533-2 Xcode/Appetize verdict.
UNVERIFIED-ON-APPLE. Base untouched (U-67).
