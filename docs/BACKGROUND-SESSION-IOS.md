# Background session / notifications / auto-relogin — iOS (mirror cycle 426, sub-chunk A)

**2026-12-10 ~18:53 CST. STAGED behind the s896 execution-risk
flag (queue …424→425→426), NOT re-asked, NOT routed around.
No writes to Kaleaon/Linkpoint-Apple, no push, no git checkout.
Apple proof pending — no Xcode in this sandbox,
UNVERIFIED-ON-APPLE. Disk 67 GB free.**

## Target, read exactly

Android `e2584fd5bd8072965afb53e2838e0ac2734b96fa` "fix(viewer):
issue sweep crash fixes + Lumiya-style background session,
auto-relogin, message notifications" (18 files), read via PAT
route (`gh.py GET`, GH_LIMIT=1000000, STATUS 200; full sha
programmatic, 40 chars). Pinned: `android-e2584fd5-commit.json`.
Sub-chunk A only: Prefs.kt +20, ViewerService.kt +48/−2,
ViewerHost.kt A hunks, MainActivity.kt +11,
GraphicsSettingsSection.kt +36, AndroidManifest.xml +2,
LocalGridService.kt +6. Crash-safety (#71/#55), breadcrumb/VRAM
(#50/#37/#44), camera-inside glass (#51) are other sub-chunks,
not mirrored here.

## Android A contract, exact

- Prefs (keys/defaults): `auto_reconnect` **true**,
  `notify_im_group` **true**, `notify_local_chat` **false**,
  `keep_wifi_on` **true** (WifiLock while connected,
  WIFI_MODE_FULL_LOW_LATENCY on Q+, reference-counted false,
  released on destroy / pref off). Keep-wifi is pref-only —
  Android ships **three** settings switch rows (auto-reconnect,
  IM & group notifications, local chat notifications; titles,
  on/off summaries and testTags pinned in the Swift).
- ViewerService: START_STICKY (was NOT_STICKY), onTaskRemoved
  keeps session, status text extra (`status`, default
  "Connected", "Reconnecting…" during relogin), Android 15
  dataSync onTimeout → stopSelf cleanly (LocalGridService same).
  Manifest adds ACCESS_WIFI_STATE + WAKE_LOCK.
- Foreground tracking: MainActivity onStart/onStop flips
  `appInForeground`; notifications post only when false.
- Auto-relogin (final fallback behind PR72 handover): on
  disconnect edge, `wasConnected && userWantsConnected &&
  autoReconnect` → schedule; guards: job not already running,
  retained grid present, name non-blank, secret = retained
  in-memory secret else saved password, non-empty. Loop
  `repeat(10)`: stop if !userWantsConnected or pref off; stop
  if CONNECTED; post "Reconnecting…" status; delay **3 s**;
  stop if !userWantsConnected or state != DISCONNECTED;
  `login(grid, name, secret, remember=true, start="last",
  mfaToken="", savePassword=pref, tosAccepted=true)`; resolve
  wait ≤45 s polling 500 ms — CONNECTED stops, NeedsMfa stops,
  Failed+DISCONNECTED breaks to next attempt. After 10:
  breadcrumb "gave up". Retained grid/name/secret set at login,
  memory-only (never persisted beyond opt-in saved-password
  store); logout AND alt-switch clear userWantsConnected +
  retainedSecret and cancel the job.
- Notifications: chat stream — first emission is history
  (seed lastChatId, notify nothing), fresh = id > lastChatId,
  lastChatId advances even when foregrounded; outgoing skipped;
  IM/OBJECT_IM → notifyImGroup, LOCAL → notifyLocalChat,
  SYSTEM never. Group stream — per-group seen counts, first
  sight seeds count (history), only new indices notify,
  notifyImGroup gate, counts advance regardless. Content:
  title = fromName (group: "<group> · <from>", group fallback
  "Group"), blank title → "Linkpoint", body take(240),
  expanded take(1000), id 2000 + (rawID & 0x3FF) (rawID =
  sessionId hash or 100; group: gid hash), channel
  "messages"/"Messages"/IMPORTANCE_DEFAULT, auto-cancel, tap
  opens app.

## iOS translation (own parameters, never a copy)

Swift/SwiftUI, Filament Metal, base iosArm64/iosSimulatorArm64
XCFramework; touch, single-window, safe areas shell-owned.
Staged `BackgroundSessionPolicy.swift` (pure value types, no
SwiftUI/UIKit/UserNotifications imports): Settings with exact
keys/defaults (keepWifiOn → `keepConnection` intent, see
limits), the three toggle rows verbatim, RetainedLogin
(memory-only, logout/alt-switch clearing, saved-password
fallback), relogin decision + attempt/after-delay/resolve
gates with exact 10 / 3 s / 45 s / 500 ms / "last" pins,
notification matrix + chat/group freshness + content shaping,
background-promise honesty enum. 8 XCTest mirror the vectors.

Labelled iOS deltas:
- **G-426-1 (background limits):** iOS has no START_STICKY
  foreground service, no swipe-kill survival (user termination
  is final, no relaunch), no WifiLock/WAKE_LOCK, no indefinite
  background UDP/session, no dataSync-onTimeout analogue, no
  ongoing status notification. Strongest honest offer: finite
  `beginBackgroundTask` grace (system-determined) when
  keepConnection is on, then suspension; notifications only
  while alive and not yet suspended; recovery on return via
  PR72 handover / this relogin contract. APNs push would need
  a server design — not invented. "Reconnecting…" surfaces
  in-app (Live Activity is a landing option, not assumed).
- **G-426-2 (scene mapping):** Android notifies when activity
  stopped; iOS policy notifies only in `.background`, not
  transient `.inactive` (app still visible). Relogin attempts
  **defer** while scene != `.active` instead of burning the
  10 attempts in a suspended process.
- **G-426-3 (landing wiring — wired in iOS shell):**
  `BackgroundSessionSettingsStore` (`UserDefaults` keys
  `auto_reconnect`, `notify_im_group`, `notify_local_chat`,
  `keep_wifi_on`), `BackgroundSessionLifecycleController` (pure-Swift
  lifecycle driver tested under `LinkpointTests`), `SessionBridge`
  `scenePhaseChanged(_:)` (`.active`/`.inactive`/`.background`,
  finite `UIApplication.shared.beginBackgroundTask` grace,
  `UNUserNotificationCenter` on-demand authorization + grouped local
  alerts, memory-only `RetainedLogin` cleared on `logout()` and
  `switchToSavedAccount(_:)`, deferred auto-relogin at `"last"`),
  `ContentView` `ReconnectingView` (`"Reconnecting…"`), and
  `BackgroundSessionSettingsView` (44 pt touch targets + honest iOS
  background-limit copy, reachable from `ConnectedView`). No fake
  `UIBackgroundModes` are declared in `Linkpoint/Info.plist`.

## Verification

`BackgroundSessionVectors.py` **98/98 PASS**;
`swift_balance` via fixed vectors.py import `([],0)` on both
Swift files (363 + 128 lines). Vectors pinned, not executed
under Xcode; no swiftc — Apple proof pending.

## Catch-up at landing (s896)

Land queue …424→425→426 in order into Kaleaon/Linkpoint-Apple
only; wire G-426-3; Xcode build + XCTest run; on-device
background/suspension + notification-authorization proof;
confirm base XCFramework login/session verbs for live relogin.
