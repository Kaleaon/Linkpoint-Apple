# Mirror cycle 509 — iOS leg

Android PR #316 (merge `16c8d69b`) is CI/tooling only — SDK cache
restore, batched Gradle calls, redundant OpenSim trigger removal,
docs, and test formatting — with no shell surface to mirror. This
leg falls through to PR #389 (merge `2fe085ab`): proactive thermal
headroom forecasting (`getThermalHeadroom(10)`, 10 s poll) with
continuous tiers, plus an ADPF `PerformanceHintManager` session.

## Landed

- `Linkpoint/ThermalHeadroomPolicy.swift` — tier table at the exact
  Android thresholds (warn 0.75, critical 0.90), sanitized
  headroom, `ThermalPowerSnapshot` over the pre-existing
  `DevicePowerState` (credited untouched), resolution profile per
  tier (pre-throttle 0.90 ceiling; throttled/battery-saver
  0.50–0.72, lightweight upscaling, post-FX capped), a single-source
  post-FX plan (glow/DOF/refraction), the 10 s rate-limited poller,
  and the frame work-duration hint controller seam.
- `LinkpointTests/ThermalHeadroomPolicyTests.swift` — 11 XCTest
  cases mirroring the Android test semantics.
- Xcode project entries (C509 IDs cloned from the C508 pattern).

## iOS translation

iOS has no thermal-headroom forecast API and no ADPF. The forecast
arrives through an injected provider (nil until a real source
exists); `ProcessInfo.thermalState` is the native signal —
nominal → normal, fair → pre-throttle (labelled Linkpoint choice:
the proactive step-down before serious), serious/critical →
throttled. The hint controller's `supported` flag is injected and
false on iOS today, so it no-ops like Android API 26–30. No
touch/single-window/safe-area surface changes.

## Defects not copied

- Poller returned a stale cached headroom forever once the provider
  turned invalid/throwing — here the second consecutive invalid
  poll expires the cache.
- A backwards clock pinned the poller cache — here it re-polls.
- A caller-supplied sub-10 s poll interval defeated the rate limit
  — here the interval is clamped to the 10 s floor.
- Hint-session creation failure latched forever
  (`creationAttempted`) — here creation and failed target updates
  are retried.
- Post-FX capping was recomputed at three sites and battery saver
  capped the profile but not `syncGlow` — here one plan decides.

## Verification / catch-up

UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.
Policy-only: live renderer wiring (applying the profile/plan,
thermal-state observation, a forecast source, a frame reporter)
is renderer/base-owned and not claimed here. Queue after #389:
#385 next.
