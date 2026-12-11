# MCP bridge lifecycle — iOS translation (mirror cycle 436, STAGED)

Android origin: PR80 merge `ea44e0243807be709214bcf84a2a6652e1b7a803`
(parents `1bc47c84` + `6e896bc0`), 7 files +476/-28, read via PAT
`gh.py GET` GH_LIMIT=1000000 STATUS 200. Apple remote `22510a82`
unchanged; staged behind s896, queue …435 → 436. No push/git.
Apple proof pending (no Xcode).

## Exact Android contract

- Manifest: `McpBridgeService` exported=false, type `dataSync`,
  now `stopWithTask=true`.
- Every `onStartCommand` path returns `START_NOT_STICKY` (kill
  switch included; source-scan test bans `return START_STICKY`).
- Null intent (OS restart): `shutdownAndStop(clearEnabledPref=false,
  updateStatusToStopped=true, startId)` — never resurrect, pref kept.
- Kill switch: policy `triggerKillSwitch("Notification")` + bridge
  callback + notification update; service keeps running.
- Disabled: shutdown(clear=true, stopped=true, startId).
- Policy/bridge null: status Failed("Viewer session is not
  initialized yet."), stopForeground + stopSelf(startId), pref kept.
- Enabled start: cancel watchdog, close old server+relay, status
  Starting, startForeground inside try; on success start idle
  watchdog; on exception status Failed(msg ?: "Could not start MCP
  server") then shutdown(clear=true, stopped=false, startId).
- `onTimeout(startId, fgsType)` (API 35) and `onTimeout(startId)`
  (API 34): log + shutdown(clear=true, stopped=true), unconditional
  stopSelf(). `onTaskRemoved`: same. `onDestroy`: cancel watchdog,
  close server+relay, remove foreground notification, status Stopped
  unless Failed.
- `shutdownAndStop` order: cancel watchdog → close relay+server →
  clear pref if asked → status Stopped if asked → stopForeground
  (REMOVE) → stopSelf(startId?).
- Idle watchdog: single daemon thread `linkpoint-mcp-idle-watchdog`,
  fixed delay 60 s; stop when idle ≥15 min disconnected / ≥60 min
  connected (`isSessionConnected` = session state CONNECTED, wired
  in ViewerHost init); no server → false; idle clamped ≥0.
- ViewerHost: `startForegroundService` wrapped — throw clears
  `mcpEnabled` pref + status Failed(msg ?: "Could not start MCP
  foreground service").
- Core delta (base-candidate): `McpLocalServer.lastActivityAtMs`
  volatile, init `clock()`, reset in `start()`, refreshed at the top
  of every `processJsonRpc` (before parse — garbage counts).
- Test-only remainder (no mirror): FakeSim `suppressLogoutReply`
  logout-reply suppression (SessionTest/MobileNetworkRecoveryTest).

## iOS translation (parameters, not a copy)

iOS shell today has **no MCP code at all** and Info.plist declares
**no UIBackgroundModes** ("session is not kept alive in the
background"). There is no FGS/dataSync quota, persistent
notification, or kill-switch notification action to mirror, and
none is faked. `McpBridgeLifecyclePolicy.swift` is the pure bounded
state machine landing will wire to the future iOS bridge:

- Explicit foreground enable only (touch UI, single window);
  relaunch without explicit start = null-intent path, no resurrect.
- `UIApplication` background-task assertion expiry = onTimeout
  analogue (immediate teardown); scene disconnect/termination =
  onTaskRemoved + stopWithTask. No background mode/entitlement is
  added by this piece; claiming one is a separate product call.
- Idle thresholds/interval, effect order, pref-clear asymmetries,
  Failed-preservation, and activity semantics verbatim.
- `isSessionConnected` analogue: SessionBridge connection state,
  read at evaluation time (never cached).

## Catch-ups

- G-436-1: iOS MCP bridge itself (server/relay/policy/UI) does not
  exist — this policy lands with it, not before; base
  `lastActivityAtMs` is a base-candidate (U-67 in flight, base
  untouched).
- G-436-2: background execution: assertion-only teardown vs any
  UIBackgroundModes claim needs Joe/product decision + App Review
  justification; until then bridge is foreground-only, honestly.
- G-436-3: kill-switch surface on iOS (in-app control vs Live
  Activity/widget) undecided; policy effect is surface-agnostic.
- G-436-4: XCTest target wiring + on-device expiry/idle proof
  pending Xcode/device.
