# CAPS-GONE-IOS — Mirror cycle 430 (iOS leg, STAGED)

Target: Android `4fb59a32d6fb8802cef253ec697e024f4da0313d`
"fix(caps): seed/ExtEnvironment 404 is capability-gone, not a
retryable crash" (parent `370e099b673d3be43ae016d1fa0c6d3d19055d5d`,
5 files, +187/−4), read exactly via PAT gh.py GET
(GH_LIMIT=1000000, STATUS 200, pinned as
`android-4fb59a32-commit.json`).

## Problem (Android commit message, condensed)

A simulator answering 404/410 for the seed capability has deleted
the whole cap set for that sim session (region restart, agent
re-established elsewhere, duplicate login) while the UDP circuit
stays up. The viewer retried the dead seed and ExtEnvironment URLs
3× each, filed a NETWORK_ERROR bug report, and sat CONNECTED but
cap-less with stale capability URLs retained.

## Contract mirrored

1. **Typed failure.** `Caps.fetch` (seed) and the ExtEnvironment
   fetch throw `CapabilityGoneException(status, what)` —
   subclass of `PermanentFailureException : IOException` — on
   404/410 only, before the generic non-OK `IOException`.
   Message: `"<what> answered HTTP <status> (capability gone)"`,
   what = `"Seed capability"` / `"ExtEnvironment"`.
2. **Non-retryable recovery.** `ErrorRecoveryManager` catches
   `PermanentFailureException` before the generic path: task
   removed from the retry queue, one attempt total, telemetry
   `"<task.code>_GONE"`, no active-error / bug-report path.
   Android test pin: attempts == 1, activeError == nil,
   telemetry contains `CAPS_FETCH_GONE`.
3. **Seed supervisor.** On gone: if the seed is stale or the
   session is DISCONNECTED/LOGGING_OUT, exit quietly. Else drop
   stale caps (`capabilities = [:]`, `environmentBaseUrl = nil`),
   probe count += 1, telemetry `caps`/`CAPS_FETCH_GONE`
   `"Seed capability is gone (probe <n>/6)"`. If probes > 6
   (`MAX_SEED_GONE_PROBES = 6`): emit Disconnected notice
   "The region's capabilities expired and could not be restored",
   tear down, exit — auto-relogin fetches a fresh seed. On probe 1
   only, emit Error notice "The region's capabilities expired;
   trying to restore them…". Backoff `base * 2^probe` ms (no delay
   when base == 0), then re-probe. A successful fetch resets the
   probe count to 0. Android test pin: 7 seed fetches total
   (initial + 6 re-probes), capabilities empty, no active error.
4. **ExtEnvironment gone.** Fetched once, never retried, never
   disconnects: forget `environmentBaseUrl` only if it still
   equals the gone base (a newer base from a caps refresh is not
   clobbered), telemetry `environment`/`ENV_FETCH_GONE`
   "ExtEnvironment capability is gone; keeping the current
   environment", fallback/fixed environment stays, session stays
   CONNECTED. Android test pin: envFetches == 1, state CONNECTED,
   activeError == nil.
5. **Refresh hand-back.** Both inner refresh paths (event-queue
   restart refresh, generic caps-refresh retry) swallow
   `CapabilityGoneException` and hand back to the supervisor;
   `startCaps(seed, preserveEnvironment: true)` still runs.
6. **Teardown.** Clears `capabilities` and `environmentBaseUrl`
   (seed/circuit already cleared) so a later login or a
   still-running fetch cannot reuse a dead session's caps.
   Cancellation rethrows — never classified gone, never retried.

## iOS translation (own parameters, not a copy)

- `CapsGonePolicy.swift`: pure policy — `CapabilityGoneError`
  (PermanentFailure), status classification, `RetryTreatment`,
  `SeedGoneSupervisor` state machine, `EnvironmentGonePolicy`,
  `CapsRefreshHandBack`, `CapsTeardownState`. No networking, no
  sockets; the shell will own fetch/timer/teardown at wiring time.
- Single-window shell: restoring/disconnected notices present
  once in the one window (safe-area aware), not per retry.
- Strict lifecycle: the supervisor is a session-scoped task;
  backoff suspends with the app, probe count is preserved across
  backgrounding (never reset, never burned while suspended),
  teardown cancels outright. No background retry storm.
- Touch/form factor unchanged — this is session policy, no UI
  surface beyond the two notices.

## Honest scope

Contract-only. The iOS shell has no caps supervisor / seed-fetch
surface to wire into yet (session core is base-candidate work;
base untouched, U-67 in flight). Nothing here claims live caps
behaviour on iOS. UNVERIFIED-ON-APPLE — no Xcode on this VM;
verification is vectors + swift_balance only (see LANDING-NOTE).

## Catch-up gaps

- G-430-1: s896 landing (queue ...429->430), Joe's go-ahead.
- G-430-2: wire policy into the iOS session/caps supervisor when
  that surface lands (fetch classification, retry layer, notices,
  teardown) + base consolidation via U-67.
- G-430-3: Xcode compile + XCTest run + on-device/simulator
  proof (seed-gone disconnect/relogin, ExtEnvironment-once).
