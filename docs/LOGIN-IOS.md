# Login screen — iOS shell (mirror cycle 1, Nov 30, 2026)

First iOS shell code: a SwiftUI login screen over linkpoint-base,
mirroring the login milestone shipped on Windows (linkpoint-pc
6.0.0: the app's login path ran end-to-end over HTTP against the
local OpenSim, full login response incl. the 19-char password case)
and live on Android (Linkpoint-Android `LoginScreen.kt` +
`ViewerHost.login`). Re-expressed in iOS parameters throughout —
never copied from either shell, and no macOS code lives here
(`Kaleaon/linkpoint-mac` is a separate repo with its own shell).

## What landed

- `Linkpoint/LoginView.swift` — grid picker, avatar name,
  password, authenticator-code field (MFA branch only), start-at
  picker (Last location / Home), remember-name toggle, error
  display, Log in button. Touch-first, safe-area aware, scrolling
  under the keyboard.
- `Linkpoint/SessionBridge.swift` — the only file that talks to
  the base framework. Owns the login state machine
  (idle → working → connected, needs-MFA / failed branches),
  persisted preferences (UserDefaults), the install device id and
  MFA hash (Keychain), and the `ViewerSession` lifecycle
  (login → `connect`, logout).
- `Linkpoint/LinkpointApp.swift` — `@main` app, one `WindowGroup`
  (single-window), `scenePhase` observation, connected
  placeholder (agent name / region / Log out — the Filament world
  view replaces it in a later milestone).
- `Linkpoint/Info.plist` — bundle id `app.linkpoint.viewer`,
  version 2.0.0, `NSAllowsLocalNetworking` only (see below).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — minimal app
  target (iOS 17.0+, iPhone + iPad, Swift 5.0). **The
  linkpoint-base XCFramework is not linked yet** — see "First
  Xcode run" below.

## Base API surface wired against (read-only)

Base tree read at `~/workspace/linkpoint-repos-work/base-seed`,
local HEAD `ab373ee` (U-58 claim; U-58 edits in flight, owned by
the main session). **Base-seed was not modified.**

| Base symbol | Where | What the shell uses |
|---|---|---|
| `Grid(key:label:loginUrl:)` | `login/Login.kt` | Constructed directly with the companion's exact values: Agni `https://login.agni.lindenlab.com/cgi-bin/login.cgi`, Aditi `https://login.aditi.lindenlab.com/cgi-bin/login.cgi`, OSgrid `http://login.osgrid.org/`, Kitely `http://login.kitely.com/`. DEBUG-only local OpenSim `http://127.0.0.1:9000/` (grid root as login URL, as `OpenSimLiveTest` does). |
| `LoginRequest(...)` | `login/Login.kt` | All parameters passed explicitly: `platform = "iOS"`, `platformVersion = "iOS <systemVersion>"`. The `"Android"` default must not be carried to Apple targets (Login.kt KDoc). |
| `LoginClient.login(http:req:)` | `login/Login.kt` | Suspend. Raw password passed through; the base hashes it (`$1$` + MD5, truncated to 16 chars only for Linden servers — LibreMetaverse parity, proved live vs local OpenSim Nov 28). Up to 4 `indeterminate` redirects followed inside the base. |
| `LoginFailure` | `login/Login.kt` | `reason` / `code` / `mfaRequired` / `message` / `gridMessage`. Codes: `bad_credentials`, `already_logged_in`, `terms`, `update_required`, `critical_message`, `account_disabled`, `mfa_required`, `mfa_failed`, `login_failed`. `mfaRequired` drives the authenticator-code branch. |
| `LoginResult` | `login/Login.kt` | `agentId`, `sessionId`, `secureSessionId`, `circuitCode`, `simIp`, `simPort`, `seedCapability`, `firstName`/`lastName`, `regionX`/`regionY`, `message`, `buddies`, `inventoryRootId`, `mfaHash`, `firstLogin` (U-56). |
| `ViewerSession(http:scope:)` + `connect(result:)` / `logout()` | `ViewerSession.kt:92,591,4246` | `connect` requires DISCONNECTED, moves through CONNECTING; `logout` is a no-op when DISCONNECTED. `ConnectionState`: DISCONNECTED / CONNECTING / CONNECTED / LOGGING_OUT (`model/Models.kt:99`). |
| `createHttp()` | `net/Http.kt:92`, appleMain `HttpNSURLSession.kt:140` | Apple actual is NSURLSession-backed: ephemeral session, no cookies, no background sessions. |
| `ViewerIdentity` | `ViewerIdentity.kt` | CHANNEL `"Linkpoint Viewer"`, VERSION `"2.0.0"` — the base sends these in `buildParams`; the shell displays the same identity string and never invents its own. |

Base Apple targets are **unverified**: `iosArm64()` /
`iosSimulatorArm64()` exist in the base `build.gradle.kts`
(Kotlin 2.4.21), and the Apple `Http` actual exists, but no
XCFramework has been built from this VM and no Apple target has
been compiled. The framework module name in
`SessionBridge.swift` (`import linkpoint_base`, the KMP default
from rootProject.name `"linkpoint-base"`) and the exported
suspend-function / `LoginFailure` shapes are the items to confirm
at the first Xcode build — they are flagged `TODO(first-Xcode-build)`
in the code.

## iOS parameters honoured

- **Touch input:** 44pt minimum targets, `.borderedProminent`
  Log in button, no hover/focus/keyboard-shortcut affordances.
- **Single-window phone/tablet:** one `WindowGroup`, one
  scrolling column; no multi-window scenes (contrast macOS).
- **Safe areas / notch:** form inside the safe area; only the
  background extends under it; nothing under the Dynamic Island,
  notch or Home indicator.
- **Keyboard:** name field `.autocapitalization(.never)` +
  `.disableAutocorrection(true)`; password `.textContentType(.password)`
  with secure entry; MFA code numeric keypad + `.oneTimeCode`;
  `ScrollView` + `.scrollDismissesKeyboard(.interactively)`.
- **Lifecycle:** `scenePhase` observed; no session teardown on
  backgrounding; **no `UIBackgroundModes` declared** — iOS may
  suspend the app, and on return the bridge re-reads state. If
  the session died while suspended, the login screen re-appears.
  Background UDP keepalive is an open follow-up, not assumed.
- **Entitlements:** none custom. Default Keychain access group
  holds the device id + MFA hash; no App Groups, no associated
  domains, no background modes.
- **Transport security:** `NSAllowsLocalNetworking` only — the
  DEBUG local-OpenSim grid (`http://127.0.0.1:9000/`) works from
  the iOS Simulator, which shares the Mac's loopback. Production
  grids are https; no per-host cleartext exception. On a physical
  device the local grid would not resolve — that is why it is
  `#if DEBUG` only.
- **Credentials:** the password is never stored (same footer as
  Android). The device id is a random install UUID, hashed into
  `id0`/`mac` by the base and never sent raw.

## Verification performed (this sandbox)

- **Read-only base review:** every base symbol above was read in
  the base-seed tree (file + line pinned in the table); the
  Android reference (`LoginScreen.kt`, `ViewerHost.login`) was
  read for parity; no protocol behaviour was invented.
- **Local OpenSim contract check:** the login endpoint the bridge
  targets was probed with an XML-RPC `login_to_simulator` call
  against `http://127.0.0.1:9000/` (bad credentials): the grid
  answered with a login refusal (reason `key`), confirming the
  endpoint shape, the XML-RPC method name, and the failure
  mapping the bridge relies on (`key` → `bad_credentials`).
  No live-socket / MockGrid test was run (excluded by the brief);
  no session was established from Swift here.
- **Swift review:** no Swift toolchain exists on this VM
  (`swift`/`swiftc`/`xcodebuild` all absent), so no compile was
  possible. The sources were checked by careful review against
  SwiftUI documentation: view structure, `@StateObject` /
  `@EnvironmentObject` wiring, `Menu`/`SecureField`/`FocusState`
  usage, Keychain `SecItem*` calls, and the Kotlin/Native
  completion-handler shape for suspend functions. The pbxproj
  was checked structurally (balanced sections, referenced ids
  resolve, all three sources in the Sources phase).
- **Disk:** 55 GB free at start and end — at the floor; no
  downloads, no clones, no toolchain installs.

## Mirror cycle 110 — TPV 3-gap fix, shell side (Dec 3, 2026)

Android `41e8d244` + `7d63ca88`. Full spec: `docs/TPV-IOS.md`
(F110/D110/O110); record: `docs/MIRROR-CYCLE-110.md`.

- Real build version: the version line shows the actual stamped
  build via `installedAppVersion()` (was a hardcoded
  "Linkpoint Viewer 2.0.0"); `SessionBridge.viewerVersion`
  exposes the same value for the login request once base-seed
  `LoginRequest` gains the `viewerVersion` field (base
  follow-up — base `Login.kt:210` still sends
  `ViewerIdentity.VERSION` "2.0.0" today).
- ToS gate: per-grid persisted acceptance (`TosAcceptance`,
  UserDefaults `linkpoint.tosAccepted.<gridKey>`); the login
  screen shows the grid's ToS link (opens externally) + checkbox
  and blocks Log in until accepted; `SessionBridge.login`
  enforces the same gate. Base `buildParams` still hardcodes
  `agree_to_tos` / `read_critical` = true (base follow-up) — the
  shell does not work around it.
- Disclosure: the not-Linden-Lab wording (Android verbatim) on
  the login screen and the in-session version screen.
- REASONS audit: base `describeFailure` is clean
  (`known?.second`, no verbatim branch) and the iOS failure path
  holds no nullable lookup — the `7d63ca88` bug never existed
  outside Android's core copy.

## Pending (needs real Apple tooling — Joe's call where)

1. Build the base XCFramework (`iosArm64` /
   `iosSimulatorArm64`) and confirm the framework module name
   and the exported `LoginClient` / `LoginRequest` /
   `LoginFailure` / `ViewerSession` / `createHttp` signatures.
2. Link the XCFramework into the Xcode target (Frameworks,
   Libraries, and Embedded Content) and compile — first Xcode
   proof of the login screen.
3. Run on the iOS Simulator against the local OpenSim
   (DEBUG grid) and then on a device against Agni; confirm the
   MFA branch with a real MFA account.
4. World view (Filament on Metal) replacing `ConnectedView`;
   background keepalive decision.

## First Xcode run (for Joe or the next Apple session)

1. In linkpoint-base: build the iOS frameworks and note the
   produced XCFramework name.
2. Open `Linkpoint/Linkpoint.xcodeproj`, add the XCFramework to
   the Linkpoint target, fix the `import linkpoint_base` line if
   the module name differs.
3. Run the Debug scheme on the Simulator; pick "Local OpenSim
   (development)"; log in with a local OpenSim account.
