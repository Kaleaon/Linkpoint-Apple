# MCP relay core — iOS translation (Mirror cycle 445, STAGED)

Target: Android `5959400e1f409846bf418f3b11eb1c38b9743f84`
(parent `e3118ece…`, 41 files +5118/-372) sub-chunk **A only**, extracted
via PAT route (`gh.py GET`, GH_LIMIT=1000000, STATUS 200; evidence
`android-5959400e-commit.txt`). Sub-chunks B–E not mirrored; PR80 /
cycle 436 (McpBridgeService lifecycle) not re-mirrored.

## Covered

- **McpRelayProtocol** (new +268): `validateRelayUrl` (wss-only off
  loopback, ws loopback-only, userinfo blocked, default ports 443/80),
  `validatePublicEndpointUrl` (https off-local, http loopback/private-LAN
  only, empty/`/` path normalized to `/mcp`), metadata block set
  {169.254.169.254, metadata.google.internal, metadata.goog,
  100.100.100.200, fd00:ec2::254} + 169.254/16 link-local, private-LAN
  10/8 + 172.16/12 + 192.168/16 (octets 0–255), exact invalid-reason
  strings. Frame routing: ping→`{"type":"pong"}`, pong/relay_ack→no
  reply, malformed→-32700, envelope bearerToken verify (fail→-32001
  wrapped `mcp_response`+correlationId when present, rpc id echoed),
  clientName trim/cap 48/default "Internet Relay Client",
  correlationId response wrap, unenveloped gate
  (`allowUnenvelopedOnAuthenticatedSocket`, optional token must match),
  bearerToken/clientName stripped from direct RPC body, nil process
  result→no reply.
- **McpProtocol** (+316/-106): McpAccessScope 4 cases + labels,
  McpPermissionProfile 3 cases + labels/descriptions, categories
  APP_CONTROL/TESTING added, McpExecutionResult imageBase64/imageMimeType
  (+ image content block, mime default image/jpeg, blank skipped),
  SERVER_VERSION 1.0.0→**1.1.0** (PROTOCOL_VERSION 2025-03-26 pinned),
  schema helpers prop/objectSchema/emptyObjectSchema, 13 new tools with
  category/default/required/props, converted required-arg pins for named
  tools (walk_to_position x/y, sit_or_stand, set_camera_preset,
  apply_avatar_pose, rez_prim shape, rename_object localId/name; patch
  also converts teleport destination, local-chat message, weather preset
  tools whose names are outside the patch context — not guessed),
  3 new resources (app/state, app/diagnostics, app/render-stats),
  prompt run_full_app_qa.
- **McpLocalServer policy** (+123/-22): accessScope/allowedPublicHosts/
  publicEndpointUrl, endpoint mcpUrl (REMOTE_PUBLIC public URL wins),
  per-IP auth rate limit MAX_AUTH_FAILURES **5** / AUTH_LOCKOUT_MS
  **60_000** (429 + Retry-After 60, success clears, expiry clears),
  verifyRawToken (trim, length gate, constant-time), verifyBearerToken
  (case-sensitive "Bearer "), processJsonRpc seam (now public on
  Android), host allowlist (loopback set + advertised + bind unless
  0.0.0.0; public hosts only in REMOTE_PUBLIC; private-LAN only
  LAN/REMOTE_PUBLIC with 0.0.0.0 bind), origin allowlist (null rejected,
  public hosts any scope), authenticated GET /health fields,
  initialize instructions (platform word translated), defaults
  127.0.0.1:8765, MAX_BODY 64 KiB.
- **McpPolicyController** (+37/-2): applyPermissionProfile
  (SAFE_DEFAULT=defaults; INTERACTIVE_ASK read-only/stop_movement ALLOW,
  floor OFF, else ASK; FULL_APP_TEST floor ASK, else ALLOW; session
  approvals cleared by caller; audit PROFILE_<NAME> / "Applied
  permission profile: <label>"), audit redaction (password/token keys
  case-insensitive substring → `[REDACTED]`, value cap 48, total cap 160,
  "(no arguments)").
- **Tests** (+155): Android real-socket postMcpRaw cases translated to
  pure policy/XCTest pins — no live sockets run here.

## iOS translation notes

Pure Foundation policy; **unwired honestly** — no MCP surface exists in
`~/workspace/linkpoint-apple/Linkpoint/` (grep clean). No socket,
URLSession WebSocket, or background listener is created or implied:
iOS strict lifecycle/background limits mean a relay connection cannot
be assumed to survive suspension, and entitlements/sandbox + safe-area
single-window UI are landing-time design. LOOPBACK summary and
initialize instructions swap Android/ADB wording for iOS; labels exact.
SERVER_NAME pinned as Android's `linkpoint-android` only as evidence —
iOS name is a wiring-time call, not shipped from here. Token storage
(Keychain) and constant-time compare primitive are wiring decisions;
policy form never short-circuits on content.

## Verification

Vectors 118/118 PASS (`McpRelayCoreVectors.py`); swift_balance `([], 0)`
x2 via fixed `vectors.py` import (definitions only, main not run).
Fresh `heads.py` exit 0: base ecf69357, Android 953e3416, pc 9637acf8,
Apple 22510a82, mac 6a6d8da8, linux a510d7d3. No Xcode — Apple proof
pending, UNVERIFIED-ON-APPLE. Disk 67 GB.

## Catch-up

- G-445-1: s896 landing (queue …444 → 445), needs Joe, not re-asked.
- G-445-2: MCP surface wiring (server/relay socket under iOS lifecycle,
  Keychain token, Control Center UI in safe areas, server name).
- G-445-3: XCTest/device proof (Appetize/Xcode).
- G-445-4: base untouched (U-67 in progress; core is base-candidate).
- G-445-5: sub-chunks B–E remain for later cycles.
