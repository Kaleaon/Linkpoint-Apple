# Self-update — iOS parity spec (mirror cycle 76)

Android trunk: Linkpoint-Android remote main `93fcd098`
(2026-12-02T20:42:45Z, parent `ccfab4bf`, tree
`c6e3c276cbbeee8713cc7a530b5d7647315e6adf`) — "self-update:
GitHub-release update popup with download + installer hand-off".
iOS leg lands this cycle (session-407 flag CLEARED, Joe's
go-ahead Dec 2, 10:43 CST). This leg mirrors ONLY the cycle-76
piece — none of the staged backlog pieces, none of PR #5 (group
chat), PR #7 (map/radar/logo a11y), stream reliability
(`4917ec97`), PR #1 (`5d46e3ea`) or PR #2 (`da320b7f`).

## What Android does

- `UpdateInfo.kt` — pure release logic: `parseReleaseJson`
  (`GET …/releases/latest`; null on ANY malformed input, never a
  crash; digest `sha256:<hex>` lowercased; size −1 when absent),
  `runFromVersion` (`"v2.0.0.15"` → 15), `installedRun` (CI stamp
  ≥ 3 dots, else versionCode − 1000 if ≥ 1000, else 0),
  `selectApkAsset` (first `.apk`, case-insensitive),
  `isUpdateAvailable` (run newer AND apk present AND tag !=
  skippedTag).
- `UpdateChecker.kt` — OkHttp fetch of the latest release +
  APK download with size / SHA-256 verification.
- `UpdateController.kt` — state machine
  Idle / Checking / UpToDate / Available / Downloading /
  NeedsInstallPermission / Failed; `checkAuto` once per launch,
  6 h throttle, silent on failure; `checkManual` ignores throttle
  + skip, reports UpToDate or plain-language Failed; download →
  installer hand-off or the per-app install-permission detour.
- `UpdateGate.kt` — root-level popup: "Update available" with
  Update now / Skip this version / Later; Downloading progress;
  NeedsInstallPermission dialog; Failed dialog; Settings
  "Check for updates" row.
- `UpdateInstaller.kt` — FileProvider hand-off to the system
  installer + "Install unknown apps" settings intent.
- `Prefs.kt` — `updateSkippedTag`, `updateLastCheckMs`.
- `ViewerHost.kt` — `val updates: UpdateController by lazy`.
- `Root.kt` — `UpdateGate(host)` at root. `MoreScreens.kt` —
  Settings version line + `UpdateSettingsRow(host)`.
- `UpdateInfoTest.kt` — parse / run-compare / availability
  matrix incl. malformed-payload → no-update, skip-tag
  superseded by a newer tag, local-build run 0.

## iOS translation (honest, not faked)

iOS has NO in-app installer — App Store distribution only. The
iOS equivalent is a release/version check against the App Store
version, a themed alert offering the update, and an "Open App
Store" hand-off. Nothing below is faked to look like the Android
installer.

- **F76.1 — Source of truth.** The iTunes Lookup API:
  `GET https://itunes.apple.com/lookup?bundleId=app.linkpoint.viewer&country=US`
  (public, no auth). The published version is `results[0].version`;
  the hand-off URL is `results[0].trackViewUrl` — Apple's own
  canonical App Store page, so no App Store id is hardcoded and
  the hand-off works the moment the first listing exists.
  The URL is built from the live bundle id (`AppUpdateChecker.lookupURL`).
- **F76.2 — No listing is a state, not an error.** A lookup that
  answers with zero results is `.notListed`, distinct from
  `.invalid` (malformed / unreachable). The manual check reports
  it in plain language: "Linkpoint isn't listed on the App Store
  yet — there is no published iOS release to update to." It is
  never read as "up to date" and never crashes. Until the first
  App Store listing exists (Joe-gated), every manual check lands
  here — that is the honest state, not a bug.
- **F76.3 — iOS versioning rule (pinned).** The installed version
  is the marketing version, Info.plist
  `CFBundleShortVersionString` (MARKETING_VERSION, 2.0.0 today —
  the same source and fallback as Diagnostics `appVersion`). The
  Android CI-stamp rule does NOT translate: there is no CI run
  stamp and no versionCode on iOS. The build number
  (CFBundleVersion, `installedBuildNumber()`) is display only and
  is NEVER compared — the App Store serves by marketing version.
  Comparison is component-wise numeric on dotted versions
  (`versionComponents` / `compareVersions`): "2.0.0" < "2.0.1",
  "2.0.0" < "2.0.0.15", "2.0" == "2.0.0". A version with a
  non-numeric or empty component is unparseable and never counts
  as an update (the Android `runFromVersion` null-on-malformed
  rule, generalised to every component).
- **F76.4 — Skip rule.** The skipped value is the App Store
  version string (`linkpoint.update.skippedVersion` in
  UserDefaults), not a tag. A newer version has a different
  version string, so a skip never hides future releases — the
  Android rule with the tag replaced by the version.
- **F76.5 — No download, no install states.** The Android states
  Downloading and NeedsInstallPermission have no iOS
  counterpart and are ABSENT from `AppUpdateState` by design —
  there is no downloader, no FileProvider, no
  install-permission detour, no APK asset handling, and no
  `selectApkAsset` equivalent (the App Store serves the build).
  The state machine is Idle / Checking / UpToDate / Available /
  Failed only. `openAppStore()` opens the listing's App Store
  page; the App Store downloads and installs.
- **F76.6 — Throttle + silence rules, unchanged.** Auto check
  once per launch, at most once per 6 h
  (`linkpoint.update.lastCheckMs`, the Android
  `AUTO_CHECK_INTERVAL_MS` rule). Automatic failures are silent:
  the state stays idle. Manual checks ignore the throttle and
  the skip list and report UpToDate or plain-language Failed.
- **F76.7 — Background limits (decision).** The check is a plain
  foreground `URLSession.shared` data task, run from the root
  view's first appearance and from the Settings sheet only. No
  background session, no BGAppRefreshTask, no
  `UIBackgroundModes` — a version check must not run afoul of
  iOS background-execution limits. The app declares no
  background modes for this feature.
- **F76.8 — Persistence is device-local.** The throttle
  timestamp and skipped version live in UserDefaults, not in a
  per-account file — the update state belongs to the device's
  installed build, not to an avatar. Keys:
  `linkpoint.update.lastCheckMs`,
  `linkpoint.update.skippedVersion`.
- **F76.9 — Wiring.** `SessionBridge.updates` owns the
  controller (the same ownership shape as the bridge's other
  controllers). `ContentView` attaches `.appUpdateGate(...)`
  at the root so the alert pops on the login screen as well as
  in session (the Android gate is root-level too). `ConnectedView`
  has an "Updates" button + sheet (`UpdateSettingsView`) following
  the per-feature sheet pattern — there is no unified Settings
  screen in the iOS shell yet.
- **F76.10 — Accessibility identifiers** mirror the Android
  testTags: `update_now_button`, `update_skip_button`,
  `update_later_button`, `update_retry_button`,
  `update_dismiss_button`, `settings_check_updates`,
  `settings_up_to_date`.

## Files

- NEW `Linkpoint/AppUpdateInfo.swift` — pure logic:
  `AppStoreRelease`, `AppStoreLookupResult` (release / notListed
  / invalid), `parseLookupJson`, `versionComponents`,
  `compareVersions`, `isUpdateAvailable`,
  `installedAppVersion`, `installedBuildNumber`.
- NEW `Linkpoint/AppUpdateChecker.swift` — iTunes Lookup fetch
  over URLSession, `.invalid` on any transport failure.
- NEW `Linkpoint/AppUpdateController.swift` — `@MainActor`
  ObservableObject state machine, 6 h throttle, skip, dismiss,
  retry, `openAppStore` hand-off.
- NEW `Linkpoint/AppUpdateViews.swift` — `AppUpdateGateModifier`
  (`.appUpdateGate`) + `UpdateSettingsView` sheet.
- MODIFIED `Linkpoint/SessionBridge.swift` — `let updates`.
- MODIFIED `Linkpoint/LinkpointApp.swift` — gate on
  `ContentView`, "Updates" button + sheet on `ConnectedView`.
- MODIFIED `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  4 files, ids `…60143`–`…6014A`.

## Verification

`vectors.py` (cycle-76 content, fixed name in the Apple goal's
`hidden_files`): trunk blobs SHA-verified on decode (all 6 new
Android files + the commit diff for the 9 modified files);
Swift balance by the proper scanner (strings with
interpolation + comments handled); pbxproj referentially
validated; test vectors ported from `UpdateInfoTest` (parse /
version-compare / availability matrix incl. malformed-payload
→ no-update, skip-version superseded by a newer version,
unparseable installed version, not-listed payload). No Xcode
compile — Apple proof pending. No live update leg: the App
Store hand-off is Joe-gated (no listing exists yet).

## First-Xcode-build pins (T76)

- T76.1 — The `.alert(..., presenting:)` overloads in
  `AppUpdateGateModifier` compile under the deployment target
  (iOS 15+ API).
- T76.2 — `UIApplication.shared.open` from the controller (a
  `@MainActor` class) presents the App Store app from the alert
  action without a scene warning.
- T76.3 — The gate alert fires on the login screen (root
  attach) as well as in session.
- T76.4 — First manual check with no App Store listing shows
  the not-listed plain-language failure, not a crash.
- T76.5 — After the first App Store listing exists, a manual
  check against a newer store version offers "Update now" and
  the button opens the listing page.

## Open

- O-SU-1 — No App Store listing exists yet; the live leg waits
  on Joe publishing the first iOS release (then T76.4/T76.5).
- O-SU-2 — The auto check runs on first appearance of the root
  view; if the app is resumed from background without the root
  re-appearing, no re-check fires until the next launch —
  acceptable (6 h throttle), revisit if the check is ever
  wanted on foreground transitions.
