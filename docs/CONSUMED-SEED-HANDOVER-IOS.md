# CONSUMED-SEED-HANDOVER-IOS — Mirror cycle 431 (iOS leg, STAGED)

Target: Android PR #87 merge
`d51a1c1951203e99bb7db9a1a4cc79b89e9739df` "fix(net): avoid
re-POSTing consumed seed capabilities, fail fast on 4xx, and
escalate failed UDP rebind cleanly" (parents `2a769f4e` +
`b8cf5a8d`, 9 files, +737/−101), read exactly via PAT gh.py GET
(GH_LIMIT=1000000, STATUS 200, pinned as
`android-d51a1c19-commit.json`). Files: core ViewerSession (+232/−45),
Caps, ErrorRecoveryManager, Http, VoiceController, VoiceSignaling,
ErrorRecoveryTest, MobileNetworkRecoveryTest; shell ViewerHost.
Builds on cycle 430 (seed/ExtEnvironment 404/410 = capability-gone);
where they overlap, this cycle's permanent-4xx rule supersedes
cycle 430's "other statuses stay retryable" for 400–499 except
408/429. Base untouched (U-67 in progress).

## Problem (from the diff)

Second Life's `seed_capability` URL is single-use: re-POSTing it
returns HTTP 404. The old handover path re-POSTed the seed on every
UDP rebind, voice re-POSTed it for SimulatorFeatures, and the
event-queue / caps-refresh recovery paths re-POSTed it too — each
404 then fed retry machinery that filed bug reports and left the
session CONNECTED but cap-less, or spammed CAPS_FETCH_EXHAUSTED.
Permanent HTTP 4xx answers were retried blindly, and a failed UDP
rebind after a network handover had no clean escalation: spurious
"The simulator did not answer the circuit request" errors and
active-error bug reports for expected handover recovery.

## Contract mirrored (exact semantics/constants)

1. **HttpStatusException** (`Http.kt`): carries `status`;
   `isPermanentClientError` = status in 400..499 and != 408 and
   != 429. `ok` = 200..299. Seed and ExtEnvironment non-OK
   (after the 404/410 gone check) throw it with messages
   "Seed capability answered HTTP <status>" /
   "ExtEnvironment answered HTTP <status>".
2. **Non-retryable** (`ErrorRecoveryManager.isNonRetryable`): any
   cause in the chain that is a PermanentFailureException, or an
   HttpStatusException with a permanent client error. Treatment:
   task removed, one attempt, telemetry "<code>_GONE" /
   "<description> cannot succeed by retrying: <message>", no
   active error, no bug report. Cancellation still rethrows first.
   Test pins: 404 and 410 fail at attempt 1 with CAPS_FETCH_GONE,
   no CAPS_FETCH_EXHAUSTED, activeError null; 429 then 503 then
   success = 3 attempts, CAPS_TRANSIENT_SUCCESS.
3. **Silent exhaustion**: `RetryTask.reportErrorOnFailure`
   (default true) threads through enqueueRetry/enqueueRetryAsync;
   maxRetries still capped at 3. On exhaustion "<code>_EXHAUSTED"
   always logs; the active error ("Operation failed after
   <maxRetries> retries") is raised only when reporting is on.
   Silent callers: ENV_FETCH, EVENT_QUEUE_RECOVERY,
   CIRCUIT_TIMEOUT (also maxRetries 3→2). Test pin: silent
   CIRCUIT_TIMEOUT = 2 attempts, CIRCUIT_TIMEOUT_EXHAUSTED,
   activeError null.
4. **Seed result** (`Caps.fetchWithFeatures`): WANTED gains
   "SimulatorFeatures". POST seed, `application/llsd+xml` both
   ways, 30_000 ms. 404/410 → CapabilityGoneException; other
   non-OK → HttpStatusException. String map values are caps; a
   map value under "SimulatorFeatures" is inline features
   (excluded from caps); unparseable/non-map body →
   SeedResult(emptyMap, null). `fetch` = caps only.
5. **Consumed seed** (`seedCapabilityConsumed`): set true only
   when a seed fetch succeeds (`.also` after fetchWithFeatures /
   Caps.fetch returns — initial, EQ-recovery, and generic-refresh
   paths). Reset false on: fresh circuit install (with
   `lastRebindStartedAt = 0`), startCaps for a new region
   (not preserveEnvironment and not reuseExistingCaps), teardown
   (with `lastRebindStartedAt = 0`).
6. **Rebind caps decision** (`rebindActiveTransport`, guards:
   CONNECTED/RECONNECTING, circuit present, `root.rebind()`
   succeeds, only then `lastRebindStartedAt = clock()`):
   existing caps non-empty → keep them, POST nothing; restart the
   supervisor with preserveEnvironment + reuseExistingCaps only
   if the caps job is inactive and EventQueueGet exists. No caps
   + seed non-blank + unconsumed + caps job inactive → the one
   seed POST (preserveEnvironment). Otherwise nothing. Test pin:
   repeated rebinds keep seedFetches == 1, no CAPS_FETCH tasks,
   stays CONNECTED.
7. **startCaps reuse**: `reuseExistingCaps` with non-empty caps
   makes them the initial caps (blank seed OK; blank seed without
   initial caps returns). A reused first iteration publishes
   nothing — no caps republish, ObjectMedia dirty, gesture fetch,
   voice region entry, or ExtEnvironment request — and enters the
   event-queue loop on the existing EventQueueGet (absent → return).
   A fresh iteration publishes caps/ObjectMedia/gestures, calls
   voice with prefetched features + features cap URL +
   seedAlreadyFetched = true, and requests ExtEnvironment.
8. **Event-queue gone**: goneRefreshes++; if >= MAX_CAP_REFRESHES
   (value outside this diff — injected in the policy, not
   invented) or seed blank → Error "The event queue is gone
   (HTTP 404)", return. Else enqueue EVENT_QUEUE_RECOVERY
   (silent), guarded by currentSeed == seed and not
   DISCONNECTED/LOGGING_OUT: consumed + EventQueueGet present →
   reuse-restart, no POST; else one seed fetch (marks consumed)
   then reuse-restart; gone → hand back to supervisor probe path.
9. **Supervisor gone, escalated case**: stale seed or
   DISCONNECTED/LOGGING_OUT exits quietly first. Caps +
   environment base dropped. If goneRefreshes > 0 and seed
   consumed: telemetry caps/CAPS_FETCH_GONE "Region capabilities
   expired (<message>); disconnecting for re-login", then
   Disconnected "The region's capabilities expired and could not
   be restored" + teardown (Error "The event queue is gone
   (HTTP 404)" when no recovery manager), return — no probe loop.
   Otherwise the cycle-430 probe path (max 6 probes, disconnect
   on 7th). Test pin: EQ 404 + consumed-seed 404 = exactly 2 seed
   fetches, Disconnected reason contains "expired", no
   activeError, no CAPS_FETCH_EXHAUSTED.
10. **Generic caps failure**: non-retryable → telemetry
    caps/CAPS_FETCH_GONE "Seed capability unavailable: <message>",
    Error "Could not reach the region's capabilities: <message>"
    only with no recovery manager, return. Transient + recovery
    manager + seed unconsumed + session live → enqueue CAPS_FETCH
    (reporting on), re-guarded current + unconsumed inside, one
    fetchWithFeatures publishing caps/ObjectMedia/gestures/voice/
    ExtEnvironment then reuse-restart; gone hands back to probe
    path. Consumed seed → no retry enqueue at all.
11. **ExtEnvironment permanent 4xx**: forget base only if still
    current, telemetry environment/ENV_FETCH_GONE
    "ExtEnvironment unavailable (HTTP <status>); keeping the
    current environment" (gone keeps its cycle-430 message),
    never retry, never disconnect. Transient → ENV_FETCH silent
    retry, generation + not-DISCONNECTED guarded; gone/permanent
    inside the retry forgets-if-current then rethrows. Test pin:
    env 404 fetched once, no ENV_FETCH_EXHAUSTED, stays CONNECTED.
12. **Voice** (`onRegionEntered(seed, prefetchedFeatures,
    featuresCapUrl, seedAlreadyFetched)`): early return only if
    seed blank and no prefetched and cap URL blank. Priority:
    prefetched (even empty) → GET features cap URL → nil when
    seedAlreadyFetched → legacy seed POST. Cap GET
    (`simulatorFeaturesFromCapUrl`): Accept application/llsd+xml,
    30_000 ms, non-OK/unparseable → nil, root["SimulatorFeatures"]
    map wins else root. Cancellation rethrows; other failures →
    nil; region-generation change discards the result.
13. **Handover probe** (`probeOrReconnectAfterHandover`):
    single-flight CAS, flag always clears. Only from CONNECTED
    with a circuit; watermark = lastReceivedAt; failed rebind
    returns with no state change. Probe: poll every 50 ms while
    clock < start + reconnectProbeMs (injected; production
    default not in this diff, tests 120/200), still CONNECTED,
    lastReceivedAt <= watermark. Received or state moved →
    return. Else RECONNECTING, second watermark, second rebind +
    same probe; received or CONNECTED again → set CONNECTED,
    clearActiveError, return. Else, unless DISCONNECTED/
    LOGGING_OUT: telemetry session/HANDOVER_RECONNECT_ESCALATED
    "Simulator did not answer after network handover; escalating
    to full reconnect", Disconnected "The simulator stopped
    responding", teardown — auto-relogin acquires fresh circuit +
    seed. Test pins: silent sim → DISCONNECTED, seedFetches == 1,
    no activeError, no circuit-request error; watchdog variant
    same over 12 s.
14. **Circuit-request notice suppression**: UseCircuitCode-lost
    emits "The simulator did not answer the circuit request"
    only when no teleport retry is pending, state != RECONNECTING,
    and lastRebindStartedAt == 0.
15. **Shell** (`ViewerHost`): network generation advance + online
    triggers only from CONNECTED (was CONNECTED/RECONNECTING):
    breadcrumb "Network handover (gen=<gen>); probing active
    transport", launch probeOrReconnectAfterHandover (no more
    TRANSPORT_REBIND retry enqueue). Error notice with the exact
    circuit-request text while RECONNECTING is breadcrumb-only
    ("Suppressed transient rebind error: <text>") — no alert
    sound, no NON_FATAL_ERROR capture (title otherwise
    "Session error: " + 80 chars). Active error while offline, or
    code CIRCUIT_TIMEOUT / TRANSPORT_REBIND, is breadcrumb-only
    ("Transient recovery notice [<code>]: <message>
    (attempts=<n>)"); otherwise NETWORK_ERROR capture (title
    "[<code>] <category>: " + 72 chars). Auto-reconnect
    repeat(10): offline → breadcrumb "Auto-reconnect waiting for
    network connectivity", suspend until online, re-check
    wants/auto/CONNECTED, then spend the attempt.

## iOS translation (own parameters, not a copy)

- `ConsumedSeedHandoverPolicy.swift`: pure policy, namespaced
  under `ConsumedSeedHandoverPolicy` so it cannot collide with
  cycle 430's CapsGonePolicy types when the staged queue lands in
  order. No networking, no sockets; the shell/session layer will
  own fetch, timers, and teardown at wiring time.
- **URLSession**: seed POST and features/ExtEnvironment GETs are
  URLSession data tasks; the policy's status classification maps
  onto HTTPURLResponse.statusCode exactly (404/410 gone first,
  then permanent-4xx, then transient). URLSession retries nothing
  on its own, so the fail-fast / silent-exhaustion rules live
  entirely in the recovery layer — no `waitsForConnectivity`
  queueing of a consumed-seed POST, ever; a queued request must
  re-check consumed state before it fires. ATS/sandbox: cap URLs
  are https grid URLs; no entitlement or exception is assumed.
- **Network framework UDP**: iOS has no Android-style in-place
  DatagramSocket channel rebind to copy. Honestly labelled: the
  wiring layer must treat "rebind" as replacing the NWConnection
  (new connection bound to the new interface/path, same circuit
  code/session/agent, UseCircuitCode resent by the base session
  layer) behind the policy's `rebindSucceeded` flag — NWConnection
  migration across Wi-Fi/cellular is not guaranteed, and a
  failed replacement is exactly the probe's
  returnWithoutEscalation / second-probe input. NWPathMonitor
  supplies the generation-advance + online trigger; path updates
  while RECONNECTING are ignored by policy, matching Android.
- **Strict lifecycle/background**: the probe is a session-scoped
  task in the single window. iOS may suspend the app mid-probe;
  no background mode is assumed or requested for this. Wiring
  must preserve watermark/phase/consumed state across suspension
  and re-evaluate lastReceivedAt on foreground rather than
  escalating purely because wall-clock probe time elapsed while
  suspended — and must never burn auto-reconnect attempts or
  re-POST a consumed seed on resume. That foreground
  re-evaluation is a wiring decision to verify on device, not a
  semantics change claimed here.
- **Single-window / touch / safe areas**: restoring/disconnected
  notices present once in the one window, safe-area aware; the
  suppressed-noise rules mean no alert sound or duplicate banner
  for expected handover recovery. No new touch surface.
- **Entitlements/sandbox**: none added. Local Network permission
  is not assumed (grid endpoints are not local-network); voice
  keeps its existing cycle-419 parameters.

## Honest scope

Contract-only. The iOS shell has no caps supervisor, seed-fetch,
voice-signaling, UDP circuit, or network-monitor surface to wire
into yet (session core is base-candidate work; base untouched,
U-67 in flight). Nothing here claims live handover, rebind, or
caps behaviour on iOS. UNVERIFIED-ON-APPLE — no Xcode on this VM;
verification is vectors + swift_balance only (see LANDING-NOTE).
Two constants are deliberately injected rather than invented:
reconnectProbeMs production default and MAX_CAP_REFRESHES, neither
of which appears in the PR #87 diff.

## Catch-up gaps

- G-431-1: s896 landing (queue ...430->431), Joe's go-ahead.
- G-431-2: wire policy into the iOS session/caps supervisor,
  voice region entry, NWPathMonitor trigger, NWConnection
  replacement rebind, shell notice/active-error suppression, and
  auto-reconnect connectivity wait when those surfaces land +
  base consolidation via U-67 (pin reconnectProbeMs and
  MAX_CAP_REFRESHES from base/Android at wiring time).
- G-431-3: Xcode compile + XCTest run + on-device/simulator proof
  (Wi-Fi↔cellular handover, consumed seed never re-POSTed,
  permanent-4xx fail-fast, silent-sim escalation to re-login,
  background/foreground mid-probe).
