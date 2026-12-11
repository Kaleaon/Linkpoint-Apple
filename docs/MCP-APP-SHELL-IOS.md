# MCP app-shell — iOS translation (Mirror cycle 446, STAGED)

Target: Android `5959400e1f409846bf418f3b11eb1c38b9743f84`
(parent `e3118ece…`, 41 files +5118/-372) sub-chunk **B only**,
extracted fresh via PAT route (`gh.py GET`, GH_LIMIT=1000000,
STATUS 200; evidence `android-5959400e-commit.txt`): McpOkHttpRelayClient
+194 new, McpAppTestRunner +308 new, McpSessionBridgeImpl +801/-4,
McpBridgeService +119/-20, ViewerHost +193/-6. Sub-chunk A is cycle 445
(types referenced, land 445 first); C–E not mirrored; PR80 / cycle 436
bridge lifecycle credited, not re-mirrored (B's service delta is the
scope/public/relay residual only).

## Covered

- **Relay client**: connection-state defaults (Off), validate-then-dial
  gate (invalid publishes raw URL + reason, throws reason), connecting /
  connected / disconnected status texts exact, handshake headers
  (Authorization Bearer, X-Linkpoint-Mcp-Protocol 2025-03-26, token never
  logged), credential-free `linkpoint_ready` hello, frame dispatch off
  the socket callback (4 workers; unenveloped allowed, default client
  "Internet WSS Relay"; reply/rejected/no-reply mapping), closing
  (1000 + "Relay closed (<code>)" reconnect), failure ("HTTP <code>" /
  type name / "Network error"), reconnect backoff attempt cap 5 →
  2/2/4/8/16 s with "· retry in Ns", idempotent close effect order,
  OkHttp timings (connect 15 s, read 0, ping 25 s, retry-on-failure).
- **App test runner**: PASS/FAIL/SKIP, case/report shapes, counts,
  allPassed = no failures, JSON key order, suite normalization
  (blank→all, unknown→zero cases, shaders→renderer alias), 12-case
  inventory (+opt-in grid probe = 13), exception→FAIL format, and every
  suite verdict: token ≥22, rez_prim ASK floor with restore, SSRF/TLS
  URL guards, cache quota math, mcp-qa preset + Ahern SLURL fixtures,
  teleport-history fixture, shader records, render-stats SKIP/PASS/FAIL,
  navigation walks (connected tabs + More screens; disconnected startup
  overlays; 40 ms steps; route restore), session bounds 0…256,
  networking recovery gate + grid-probe status fallback.
- **Session bridge**: 13 new tools + 3 new resources, argument defaults
  (diagnostics breadcrumbs/mesh, suite/probe/restore, capture flags),
  stop_movement delta, rez_prim prism/torus, navigate_app validation +
  implied MORE + NONE-clear, manage_session (local-grid 15×100 ms poll,
  logout, switch_alt, login_saved/credentials guards + login parameters,
  exact errors), configure_viewer_settings field order/aliases/clamps/
  applied strings, capture payload + 16 000-char scene cap + image mime,
  assert_app_state comparisons/failures, control_movement mapping/RLVa/
  duration clamp 50…3000, teleport_history_action (incl. home gate),
  send_social_message (1024 cap, target resolution order), wear/detach/
  outfit, and app-state (20 keys) / render-stats (25) / diagnostics /
  saved-accounts JSON key inventories with caps (telemetry 15,
  breadcrumbs 25) and password-never-emitted.
- **Bridge service residual**: Running scope/local/public/relay fields +
  defaults, relay-state flow, scope resolution precedence (valid extra >
  LAN extra > persisted; bogus extra falls through), conditional pref
  writes, public-URL validation only in REMOTE_PUBLIC non-blank,
  advertised/bind per scope, relay only in INTERNET_RELAY (raw trimmed
  URL reported; other scopes "Off (<label>)"), lan flag, local URL,
  mode/starting labels, failure fallback, stop effect order, LAN error
  text, channel rename, extras keys.
- **ViewerHost**: relay/scope/public/relay/port/token flows, navigation
  telemetry defaults (CHAT/NONE/NONE/false), enable extras, scope setter
  restart rule, LAN shim, URL setters (trim + scoped restart), permission
  profile apply+persist, requestAppNavigation (shared stamp, casing,
  clearMore wins) + report/consume stamp match, recent-teleport
  merge/save/reload/clear/teleport-fallback, local-grid host verbs.

## iOS translation notes

Pure Foundation policy; **unwired honestly** — no MCP surface exists in
`~/workspace/linkpoint-apple/Linkpoint/` (grep clean). No
URLSessionWebSocketTask, socket, or background listener is created or
implied: Android's OkHttp + dataSync foreground service + persistent
notification have no iOS analogue, and strict lifecycle/background
limits mean the relay is foreground-only at wiring (scenePhase
suspension cancels; reconnect only while active; no background mode or
entitlement claimed here). Token storage is Keychain at wiring (Android
Keystore wording translated); navigation state drives the single
SwiftUI window inside safe areas; GLES render-backend branch and
detectedGles fields are pinned as contract — iOS is Filament/Metal, so
wiring maps or rejects honestly rather than faking a GLES backend.
Teleport-history model/codec, graphics-preset/SLURL codecs, local-grid
service, and prefs fields belong to sub-chunks C/D or existing seams —
pinned as fixtures/contracts, not implemented here.

## Verification

Vectors 105/105 PASS (`McpAppShellVectors.py`); swift_balance `([], 0)`
x2 via fixed `vectors.py` import (definitions only, main not run).
Fresh `heads.py` exit 0: base ecf69357, Android 953e3416, pc 9637acf8,
Apple 22510a82, mac 863f62a6, linux 6f16e407. No live sockets, no git
checkout/push. No Xcode — Apple proof pending, UNVERIFIED-ON-APPLE.
Disk 67 GB.

## Catch-up

- G-446-1: s896 landing (queue …445 → 446; land 445 before 446),
  needs Joe, not re-asked.
- G-446-2: MCP surface wiring (foreground relay socket under iOS
  lifecycle, Keychain token, Control Center UI in safe areas,
  navigation-state binding to the SwiftUI shell, session/host seams).
- G-446-3: XCTest/device proof (Appetize/Xcode).
- G-446-4: base untouched (U-67 in progress).
- G-446-5: sub-chunks C–E remain for later cycles (UI, core
  model/scene/renderer, tests); teleport/local-grid/prefs seams land
  with them.
