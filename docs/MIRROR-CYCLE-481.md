# Mirror cycle 481 (iOS) — monotonic circuit pings + AgentPause

Origin: Android PR #233, merge `164de5e84c78736d0624bc073993885ecad51ae3`,
head `203e0da701bb3c1ee709469abb50d9e06d312171`
"feat(net): monotonic circuit pings with AgentPause background lifecycle"
(6 files +848/-146, read via PAT route).

## Landed (iOS policy translation)

- `Linkpoint/MonotonicCircuitPingPolicy.swift` — pure contract:
  - Silence-anchored StartPingCheck scheduling on injected monotonic
    ms: ping interval 5 s, first probe after 2× interval (10 s) of
    inbound silence, then one probe per interval (15 s, 20 s),
    timeout emitted once after the 3rd unanswered probe's interval
    (25 s) until reset. Ping ids increment masked to u8, carrying
    oldest-unacked. Any inbound packet resets counters/anchor;
    CompletePingCheck records RTT only on id match; start/rebind
    reset preserves `lastReceivedAt`.
  - AgentPause (Low 78) / AgentResume (Low 79), both reliable,
    shared incrementing serial: pause after 10 s background
    debounce while connected, resume + AgentUpdate on foreground,
    idle AgentUpdate 1 s foreground / 2 s paused (was 5 s),
    reset-with-reschedule on login/teleport-arrival/rebind,
    reset-without on teardown/teleport-start.
- `LinkpointTests/MonotonicCircuitPingPolicyTests.swift` — 10 XCTest
  behaviour tests (defaults, 10/15/20/25 s schedule, receipt reset,
  RTT id-match, rebind reset, custom config, pause/resume serials,
  cancel-before-deadline, inactive/disconnected holds, reset modes,
  poll clamp).
- pbxproj entries (C481 ids).

## iOS parameters (translation, not copy)

- scenePhase: `.background` arms the debounce and the shell must
  request finite background time (`beginBackgroundTask`) so the
  AgentPause send completes before suspension; after suspension
  nothing runs until foregrounding. `.inactive` is transient and
  neither arms nor resumes; only `.active` resumes.
- Monotonic source must be `mach_continuous_time`-based (includes
  sleep, matching Android `elapsedRealtime`); `systemUptime` pauses
  in sleep and is not equivalent. Wall-clock time is never used
  for pings/resends/watchdog.
- No new UI surface; touch/safe areas unchanged.

## Credited, not duplicated

BackgroundSessionPolicy (cycle 426), BackgroundGraceReconnect,
AppLifecycleCoordinator/SessionBridge scenePhase handling,
NetworkHandoverRecoveryPolicy StartPingCheck fields.

## Gaps / owed

- Live Circuit/ViewerSession wiring in linkpoint-base + shell
  (scenePhase → lifecycle, background-task request, watchdog
  consuming the timeout signal) — not in this bounded chunk.
- UNVERIFIED-ON-APPLE (no Xcode here); Appetize verdict owed.
