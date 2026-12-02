# Mirror cycle 76 — iOS leg: App Store update check

- **Target:** SELF-UPDATE — GitHub-release update popup with
  download + installer hand-off.
- **Android trunk:** remote main `93fcd09888888f606d29c0dcd32197221a9848db`
  (2026-12-02T20:42:45Z, parent `ccfab4bf`, tree
  `c6e3c276cbbeee8713cc7a530b5d7647315e6adf`).
- **iOS code commit:** local `95ea702faf6d66dc844f12794fd3ff76cb9eebbc`,
  remote `61bdcd13e1d987524792e4cff91aa430aaef1ee5`, tree
  `0a41950a624bde8decacc1b0f44a16fbf588c2e4` (verified: remote
  tree == local tree; remote head before push `b7c9fe4a`,
  tree `5f82ce79` == local parent tree — no push race).
- **Vectors:** tree `142 passed / 0 failed / 0 pending`
  (`vectors.py`, cycle-76 content). All 15 focal blob SHAs
  verified on decode (6 new + 9 modified Android files).
- **Result:** LANDED (not staged). Session-407 flag CLEARED
  (Joe's go-ahead Dec 2, 10:43 CST).

## What landed

- NEW `Linkpoint/AppUpdateInfo.swift` (166 lines) — pure logic:
  `AppStoreRelease`, `AppStoreLookupResult` (release / notListed /
  invalid), `parseLookupJson`, `versionComponents`,
  `compareVersions`, `isUpdateAvailable`,
  `installedAppVersion` / `installedBuildNumber`.
- NEW `Linkpoint/AppUpdateChecker.swift` (66 lines) — iTunes
  Lookup fetch over URLSession, `.invalid` on any failure.
- NEW `Linkpoint/AppUpdateController.swift` (190 lines) —
  `@MainActor` state machine Idle / Checking / UpToDate /
  Available / Failed, 6 h throttle, skip / dismiss / retry,
  `openAppStore` hand-off.
- NEW `Linkpoint/AppUpdateViews.swift` (205 lines) —
  `AppUpdateGateModifier` (`.appUpdateGate`) + `UpdateSettingsView`.
- MODIFIED `Linkpoint/SessionBridge.swift` — `let updates`.
- MODIFIED `Linkpoint/LinkpointApp.swift` — gate on `ContentView`,
  "Updates" button + sheet on `ConnectedView`.
- MODIFIED `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — ids
  `…60143`–`…6014A`.
- NEW `docs/SELF-UPDATE-IOS.md` — parity spec (F76.1–F76.10,
  T76.1–T76.5, O-SU-1/O-SU-2).

## Translation decisions (see docs/SELF-UPDATE-IOS.md)

- F76.1 iTunes Lookup API is the version source; the hand-off
  URL is Apple's own `trackViewUrl`.
- F76.2 No listing is `.notListed`, a distinct plain-language
  state — never "up to date", never a crash.
- F76.3 Installed version = marketing version
  (CFBundleShortVersionString); build number never compared; no
  CI run stamp on iOS.
- F76.5 No Downloading / NeedsInstallPermission states, no
  downloader, no FileProvider, no APK handling — the App Store
  does the install.
- F76.7 Foreground-only check; no background modes.

## Scope guard

Only the cycle-76 piece landed. NOT mirrored here: PR #5
(group chat), PR #7 (map/radar/logo a11y), stream reliability
(`4917ec97`), PR #1 (`5d46e3ea`), PR #2 (`da320b7f`) — later
cycles' targets. None of the staged backlog pieces were landed.

## Pending

- Apple proof pending (no Xcode here): T76.1–T76.5 first-build
  pins (alert overloads, `openAppStore` from the alert action,
  gate on the login screen, not-listed failure, live hand-off).
- No live update leg: no App Store listing exists yet — the
  manual check reports not-listed until Joe publishes the first
  iOS release (O-SU-1, Joe-gated).
- Disk 54 GB, below the 55 GB floor (already reported once —
  do not re-report); source-only work, no downloads.
