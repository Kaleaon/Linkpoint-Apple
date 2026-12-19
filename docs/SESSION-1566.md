# Session 1566 — radar badge wiring + McpBridge test contract

CI: d8bd4f77 Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing), Appetize in progress (simulator job running);
b5361365 (mirror c775) Lint workflows FAILURE — reachability
ratchet: RadarElevationPolicy.swift unreachable (18 > ceiling
17), the c775 queued wiring. Swift Lint queued, Appetize
pending.

Fix 1 (production): MinimapView marker rows now show the
16-point badge bearing + elevation delta via
RadarElevationPolicy (compassPoint / elevationDeltaMeters /
badgeLabel), hidden under RLVa @showloc=n and absent without a
self position. MinimapView is SwiftPM-excluded; the policy
stays SwiftPM-included for its tests.

Fix 2 (tests): the last 5 McpBridgeRuntime asserts
(killSwitch / worldBuild x3 / relay) all traced to stale
invented tool names — production catalog is unprefixed with no
teleport_home/get_status tools. Tests now call
teleport_history_action {"action":"home"} (asserts "Teleport
home initiated" + call count), rez_prim (confirmation-floor
approval first, then the capability gate), run_app_test_suite
suite "security" (bearer_token_entropy /
world_build_confirmation_floor cases), and relay tools/list
asserts get_app_state.

swift_balance clean, stale-name scan clean.
UNVERIFIED-ON-APPLE (no Xcode in sandbox).
