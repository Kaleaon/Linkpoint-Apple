# NETWORK-HANDOVER-RECOVERY-IOS — mirror cycle 424 (STAGED)

Target: Android `cd1ee0163fa9bc6feb4cdfcaac0071a13b852eda`
(PR #72, +1678/−233, parents 16c129fb + b41ab0ed), read exactly
via PAT route (GH_LIMIT=1000000, STATUS 200). iOS translation,
staged only behind s896; Apple proof pending (no Xcode).

## Contract extracted (exact)

- **Generation**: `networkGeneration` starts 0; bumps only on
  offline→online (`setOnlineStatus`) or seamless handover
  (`notifyNetworkHandover`, forces online). Host rebinds when
  generation advances while online and CONNECTED/RECONNECTING,
  via recovery queue (`network/TRANSPORT_REBIND`).
- **Interface tracking**: snapshot(handle, online); offline from
  a non-active handle is stale and ignored; offline from
  active/unknown clears handle + marks offline; online on a
  different handle = handover; same/first/unknown = online.
  `onUnavailable` clears handle, offline. Online = INTERNET
  capability (default true on read failure).
- **Circuit rebind**: socket replaced in place (soTimeout 500),
  sequence/pending/toAck/seen preserved, unacked reliable
  retransmitted immediately, closed → false; send failure on a
  swapped socket retries once on the new socket.
- **Transport rebind**: only CONNECTED/RECONNECTING + root
  circuit + root rebind OK; resend UseCircuitCode, AgentUpdate
  (pos default 128/128/30), StartPingCheck(pingId&0xFF,
  oldestUnacked u32) on root and each child (child circuitCode);
  caps restart from seed with environment preserved; scene/
  heightmap/chat untouched. New state RECONNECTING; any inbound
  message while RECONNECTING → CONNECTED + clear active error.
- **EventQueue**: pauses offline (ack kept, no failure counted,
  incl. exception-while-offline); 404 → GONE_404; 499/502/503/
  504 held-poll → failures reset, ack kept; other non-OK /
  exception → failures++, exit MAX_FAILURES at 15, backoff
  min(1000·failures, 15000); poll timeout 100 s. GONE_404:
  seed-cap refresh, delay 1000·goneRefreshes, give up at
  goneRefreshes ≥ 4 (MAX_CAP_REFRESHES) surfacing the 404;
  404 notice suppressed while refreshing. MAX_FAILURES / caps
  fetch failure → recovery retry (caps/EVENT_QUEUE_RECOVERY,
  caps/CAPS_FETCH) guarded by same-seed + not
  DISCONNECTED/LOGGING_OUT. Environment fetch failure →
  environment/ENV_FETCH retry, generation-guarded.
- **Login**: step timeout 20 s (was 60 s), overall 45 s,
  ≤4 indeterminate redirects; overall timeout throws IO
  "Login timed out after 45s", never cancellation. HTTP layer:
  cancelling the awaiting task cancels the call/socket
  immediately (tests: abort < 1 s), late results dropped.
  `cancelLogin`: cancel login job, UI idle, session teardown
  only if CONNECTING/LOGGING_OUT. `cancelConnection`: no-op if
  DISCONNECTED, else cancel logout wait + teardown; a finishing
  logout tears down only if still current + LOGGING_OUT.
- **Teleport**: deadline 45 s per attempt; fires only same
  attempt, not cancelled, still waiting, phase not
  COMPLETED/FAILED → fail "The teleport timed out before the
  simulator responded" + notice "Teleport timed out".
  requireActive progress dropped when session gone/cancelled —
  late packets never reopen a cancelled sheet; percents
  contacting 40, preparing floor 65 (no regress), arriving 90.
- **Watchdog**: silence with no recovery manager → disconnect
  "The simulator stopped responding" immediately; with
  recovery → RECONNECTING, wait online up to silence timeout,
  then CIRCUIT_TIMEOUT retry (maxRetries 3): rebind + probe
  3 s polling 50 ms for newer inbound traffic; success →
  CONNECTED + clear error; exhaust → disconnect + teardown.
- **Disconnect notice**: persisted across return to login;
  recorded only if not user-initiated logout; cleared on login
  start / logout / dismiss. Format: blank reason → "The
  simulator stopped responding", trailing periods stripped,
  " in <Region>" appended unless already named
  (case-insensitive), single final period. Login banner:
  title "Session disconnected", dismiss "Dismiss alert",
  reconnect "Reconnect to %s"/"Reconnect", gate
  !working && name non-blank && password non-empty &&
  ToS accepted; working state shows disabled Connecting… +
  enabled Cancel (48 dp Android targets).
- **Recovery**: manual retry clears active error, drains queue,
  rebinds if CONNECTED/RECONNECTING. Redaction adds
  seedcapability/capability/capurl/sessionid/circuitcode keys
  + substring rules (session/capability/cap_url/capurl/seedcap)
  to existing pass/token/secret rules; retry-task cancellation
  removes task, rethrows, not a failed attempt.

## iOS translation (staged form)

`NetworkHandoverRecoveryPolicy.swift` — pure policy above;
shell wiring (staged spec, not landed): NWPathMonitor snapshot
(interface identity = NWInterface name+type) → InterfaceTracker;
generation bump → recovery-queue rebind; URLSessionTask cancel
via Swift Task cancellation handler (<1 s abort bound);
SwiftUI login banner + Cancel/Reconnect at 44 pt floor inside
safe areas, single-window; RECONNECTING banner with Retry.

## Gaps

- G-424-1: live wiring (NWPathMonitor, circuit/caps/session,
  SwiftUI banner) is shell/base work — session core is
  base-candidate, base untouched (U-67 in flight).
- G-424-2: iOS-only deviation — rebind deferred while
  backgrounded (scenePhase ≠ .active) since iOS suspends UDP;
  Android rebinds immediately. Needs device proof on landing.
- G-424-3: quirk carried verbatim — cap refresh gives up on
  the 4th GONE_404 (3 refreshes actually attempted); login
  step 20 s × 4 redirects can exceed overall 45 s (overall
  wins). Flagged, not "fixed".
- G-424-4: s896 landing (queue …422→423→424) + Xcode/Appetize
  proof; no live-socket tests run here.
