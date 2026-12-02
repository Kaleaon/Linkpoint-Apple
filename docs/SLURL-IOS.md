# SLurl links + coordinates in login and teleport flows — iOS

Mirror cycle 74 (2026-12-02): the SLurl landing on
Linkpoint-Android remote main `9fc18230` (Merge PR #4,
2026-12-02T19:23:16Z; parent `cb2c91d2`, tree
`d451ccf20ad5a5c4c2890678ce10e66672903d84`) — "Parse SLurl links
and coordinates in login and teleport flows" — mirrored in iOS
parameters. All eleven trunk blobs re-fetched from the committed
remote and SHA-verified by recomputation:

| Trunk file | Blob |
|---|---|
| `core/tools/SlurlParser.kt` (NEW, 262 lines) | `f7bc67808c29c96a9247809cf05f33bb62a702c9` |
| `core/ToolsTest.kt` (+100) | `d32a71d61d182d35ef81cc8369397f04ea9fccb0` |
| `core/login/GridSplashInfo.kt` (+5/−52) | `931470d5ab1e1ac5f1f4eb3d8b14a0b34e7dc71f` |
| `ui/LoginScreen.kt` (+101/−6) | `fa22fba9294f2c79089473e1467c744df7b5fc1e` |
| `ViewerHost.kt` (+50) | `7722b71ba799d80babc0a0e46f7c300bdf072e28` |
| `ui/Root.kt` (+61) | `fc2772fc3c4f2277e44d7255e84b98599e861ace` |
| `MainActivity.kt` (+14/−2) | `7b6e477ad8ade5871189c61e45c696e30cd9173a` |
| `AndroidManifest.xml` (+18) | `0003090599e6b9971135ea5f7e3e7d4b5e90f5c5` |
| `ui/MapScreen.kt` (+46/−16) | `3104ff857b455b7eb081f27467cdece4992837db` |
| `ui/GridSplashPanel.kt` (+3/−3) | `2bca3c59b8f08055e14146308614072c17784360` |
| `SlurlManifestAndFlowTest.kt` (NEW) | `a6a52cdf3e9aa9ecc0eee9997a551a0a12587a26` |

The parser is modeled after the official viewer's `llslurl.cpp`
(trunk KDoc, SlurlParser.kt:29-31) — no SLurl form is invented
here, and no form the trunk accepts is dropped.

## 1. The parser — `Linkpoint/SlurlParser.swift`

A pure-Swift translation of `SlurlParser.kt` + `SlurlDestination`
(Foundation only, no UI, no network). Forms accepted:

| Form | Example | Result |
|---|---|---|
| `secondlife://Region/x/y/z` | `secondlife://Welcome%20Hub/100/200/35` | Welcome Hub (100, 200, 35) |
| `sl://Region/x/y/z` (legacy) | `sl://St.%20Martin%27s/64/32/28` | St. Martin's (64, 32, 28) |
| `secondlife:///app/teleport/…` | `secondlife:///app/teleport/Sandbox%20Cordova/42/88/30` | Sandbox Cordova (42, 88, 30) |
| `secondlife:///app/worldmap/…` | same shape as teleport | region + coords |
| `https://maps.secondlife.com/secondlife/Region/x/y/z` | `…/Bay%20City%20-%20Morton/128/64/25?title=Bay` | Bay City - Morton (128, 64, 25) |
| `https://(www.)slurl.com/secondlife/Region/x/y/z` | same shape | region + coords |
| `hop://host:port/Region/x/y/z` | `hop://grid.osgrid.org:8002/Wright%20Plaza/128/128/24` | Wright Plaza (128, 128, 24), gridHost `grid.osgrid.org:8002` |
| `secondlife://host/secondlife/Region/x/y/z` (grid-qualified) | `secondlife://util.aditi.lindenlab.com/secondlife/Region/…` | region + coords, gridHost set |
| `uri:Region&x&y&z` (login start) | `uri:Kitely Welcome Center&128&64&30` | region + coords |
| `Region/x/y/z` coordinate string | `Welcome%20Hub/90/180/45` | region + coords |
| plain region name | `Ahern` | Ahern (128, 128, 30) |

Rules (trunk semantics, kept verbatim):
- Defaults: x/y 128, z 30. Clamps: x/y 0…255, z 0…4095.
- Coordinates parse as Int first, then Double rounded to the
  nearest integer (Kotlin `roundToInt`).
- Region names: 1…64 chars from `[A-Za-z0-9_ .'-]`,
  percent-decoded as strict UTF-8.
- `parseUrl` (strict) rejects plain region names — only genuine
  SLurl links trigger deep-link handling. `parse` (lenient) also
  takes `uri:…`, coordinate strings, and plain region names.
- Non-location `app/` paths (`/app/agent/…`, `/app/chat/…`),
  unknown hosts, `javascript:`, 5-segment paths, and
  non-coordinate segments are all rejected (null).
- Query strings and fragments are stripped before parsing.
- `matchKnownGridKey`: `osgrid.org` → `osgrid`, `kitely.com` →
  `kitely`, `aditi.lindenlab.com` → `aditi`,
  `agni.lindenlab.com` / `*.secondlife.com` → `agni`. All four
  keys exist in the iOS grid list, so a match always resolves.

## 2. Login flow — `LoginView.swift`

Mirrors Android LoginScreen's custom start (LoginScreen.kt:60-80,
272-355):
- The Start-at menu gains a third item, **"Custom region or
  SLurl…"**, which opens custom mode.
- In custom mode a text field ("Region, Region/x/y/z, or SLurl")
  parses live through `SlurlParser.parse`: a parseable value
  becomes the login `start` at once (`uri:Region&x&y&z`) and
  switches the grid picker when the SLurl names a known grid; a
  non-blank unparseable value shows the error line and the login
  keeps the last valid start — a malformed `uri:` is never sent
  to the grid.
- A stored `uri:` start reopens in custom mode with the
  destination's coordinate path in the field (unparseable stored
  `uri:` keeps its raw remainder so nothing typed is lost).
- The `start` string flows verbatim into `bridge.login(...)` and
  the core LoginClient, exactly as Android's `host.login(grid,
  name, password, rememberMe, start, mfa)` does.

## 3. Deep links — `SessionBridge.handleExternalSlurl` + `LinkpointApp`

Mirrors Android ViewerHost + MainActivity + Root
(ViewerHost.kt:140-142, 266-301; Root.kt:331-395):
- Registration is iOS terms, never an AndroidManifest copy:
  `CFBundleURLTypes` in Info.plist declares the `secondlife`,
  `sl`, and `hop` schemes (`app.linkpoint.viewer.slurl`).
  `.onOpenURL` in the WindowGroup hands the URL to
  `bridge.handleExternalSlurl(_:)`; a non-SLurl returns false
  and is ignored.
- Disconnected (idle / failed / needs MFA): the matched grid key
  is stored, the start location is stored as the destination's
  `uri:` form, and `pendingLoginDestination` is published.
  LoginView observes it, applies grid + custom start, and
  consumes it — exactly Android's
  `LaunchedEffect(pendingLoginDest)` (LoginScreen.kt:92-100).
- Connected / connecting: `pendingTeleportPrompt` is published
  and ConnectedView shows the **"Teleport to SLurl?"** alert
  (destination label, grid host line, confirm line) with Cancel /
  Teleport — the iOS translation of Android's
  `ExternalTeleportConfirmDialog` (a dialog panel on Android, a
  native alert on iOS; single-window phone form factor, 44pt
  targets, safe-area aware).
- The bridge records the same `slurl` breadcrumb Android does
  (`AutoBugReporter.shared.recordBreadcrumb`).

## 4. Teleport flow — spec + surface, no live leg

`SessionBridge.teleportToSlurlDestination(_:)` stamps the
shell-side teleport session (destination = the SLurl display
label), mirroring `ViewerHost.confirmPendingTeleport`'s
`session.teleport(region, x, y, z)` call shape. The LIVE call
does not exist yet on this shell: the core's direct-handle
`teleport(regionName:x:y:z:)` has no pinned Swift export — the
same gap `retryTeleport`'s named-region branch already records.
The freshly-started INITIATING session is left in place for the
live leg to drive, exactly as `retryTeleport` does. No live
teleport leg exists anywhere yet — teleport needs a live session;
vectors record the parse + stamp behaviour only.

## 5. Map / GridSplash equivalents — `MinimapView.swift`

Android's MapScreen destination field (MapScreen.kt:68-130)
lands as a **"Go to region or SLurl"** row in the Minimap sheet
(the iOS map surface — there is no MAP tab yet, same pattern as
the minimap strip itself): a text field parsed live, a
destination label, and a Go button that stays DISABLED until the
direct-handle teleport verb lands — the same verb the Teleport
to waypoint button waits on (D-U79-S6: the shell never
synthesises a teleport from `teleport(regionName, …)`).

GridSplash has NO iOS equivalent: there is no grid-splash
surface in this shell (no splash panel, no splash WebView), so
the GridSplashInfo re-export (`typealias SlurlDestination /
SlurlParser`) and the GridSplashPanel `SlurlWebView` link
interceptor (GridSplashPanel.kt:302-325) have nothing to mirror
into. The SLurl destination display lives in the login custom
start, the minimap row, and the teleport-confirm alert instead.
A splash surface is a follow-up for the shell that grows one.

## Divergences (D74.x)

- **D74.1 region alphabet:** Kotlin `\w` is ASCII-only;
  ICU `\w` is Unicode, so the Swift check spells
  `[A-Za-z0-9_ .'-]` out explicitly. A region with a non-ASCII
  letter is rejected on both sides.
- **D74.2 percent-decoding:** a manual byte scan (Kotlin's
  `decodePercentUtf8`), NOT Foundation's
  `removingPercentEncoding` — a dangling `%`, a non-hex pair,
  and invalid UTF-8 all fail exactly as the trunk does.
- **D74.3 rounding + overflow:** Kotlin `roundToInt` is
  `floor(x + 0.5)` (ties toward +inf) and Kotlin's `toInt()`
  saturates; Swift's `Int(Double)` traps on overflow, so the
  parser saturates to `Int.max`/`Int.min` first. The half-way
  negative case (`-127.5` → Kotlin −127, Swift
  `floor(−127.0)` = −127) agrees; the guard only matters for
  absurd magnitudes, which clamp to 0…255 / 0…4095 anyway.
- **D74.4 empty segments:** Kotlin's `split('/')` keeps empty
  segments; Swift's `split(separator:)` drops them by default —
  every segment split passes `omittingEmptySubsequences: false`,
  so `Ahern//30` is rejected on both sides.
- **D74.5 no `normalizeStart`:** iOS has no `LoginClient.
  normalizeStart` equivalent. The parser only ever emits
  well-formed `uri:Region&x&y&z` strings (region matches the
  alphabet, coords clamped) and the core LoginClient validates
  the start at login; the round-trip property
  (`parse(toStartLocationUri()) == dest` modulo gridHost) is
  pinned in the vectors.
- **D74.6 no GridSplash:** see §5 — no splash surface exists
  on iOS; the re-export + WebView interceptor have no target.
- **D74.7 confirm dialog is a native alert:** Android's
  `ExternalTeleportConfirmDialog` is a themed dialog panel;
  iOS uses `.alert` — same copy, same two buttons, same
  accessibility identifiers (`external_teleport_confirm` /
  `external_teleport_cancel`).
- **D74.8 web SLurls are not universal links:** Android
  registers `https` `maps.secondlife.com` + `/secondlife`
  pathPrefix in the manifest. iOS universal links need an
  `applinks` associated-domains entitlement plus Linden's
  apple-app-site-association file on `maps.secondlife.com`,
  which this shell cannot declare for Linden's domain. A maps
  link tapped in Safari opens in the browser, not the app;
  pasting it into the login / minimap destination field still
  parses. If Linden ever publishes the AASA file, the
  entitlement + `associatedDomains` entry is a one-line
  follow-up — the parser already accepts the form.

## Base follow-up (recorded, not done here)

The parser lives in Linkpoint-Android's core module
(`app.linkpoint.core.tools`), not in linkpoint-base commonMain.
If it lands in base commonMain, `SlurlParser.swift` becomes a
thin shell wrapper around the core export — the two spellings
(`SlurlDestination`, `SlurlParser`) would collide with the core
export and must be renamed first (same name-collision pin as the
XR seam, cycle 71). Base-seed was not touched from this leg
(U-67 in flight there).

## First-Xcode-build items

- Pin the direct-handle `teleport(regionName:x:y:z:)` Swift
  export against the built framework's generated header, then
  wire `teleportToSlurlDestination`'s live call (same item as
  `retryTeleport`'s named-region branch).
- Pin `.onOpenURL` delivery of `secondlife://` / `sl://` /
  `hop://` URLs on a device/Simulator (scheme registration
  only takes effect from a real install, never from this VM).
- Pin the login custom-start field + the minimap destination
  row against the built app (layout, keyboard, 44pt targets).
- Pin the external-teleport alert presentation while a sheet
  (e.g. the teleport progress sheet) is already up — iOS shows
  one modal at a time, the same caveat the teleport progress
  sheet already records.

## Verification

Vectors: `hidden_files/cycle74-ios-mirror-vectors.py` — R1
transliterates all four trunk parser tests (ToolsTest.kt
`slurlParser*`) plus the round-trip property in Python; R2
re-verifies all eleven trunk blob SHAs from the committed
remote `9fc18230`; R3 checks the Swift sources + the
raw-string-aware balance scanner over all Swift files; R4
validates the pbxproj ids + tree + git status; R5 probes the
local OpenSim (HTTP 404 = grid listening); R6 (`--landed`)
verifies the remote tree holds the landed files. No Xcode
compile — Apple proof pending. No live teleport leg — teleport
needs a live session.
