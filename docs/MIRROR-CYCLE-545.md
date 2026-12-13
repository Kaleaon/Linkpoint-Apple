# Mirror cycle 545 — iOS leg

Android PR #383 "Split Notifications and Connection
panels with drawer shortcut" (merge `e6185205`, 10
files +538/-249): messaging and connectivity
preferences leave `GraphicsSettingsPanel` for top-level
Notifications and Connection & Background panels in
`SettingsScreen` (live active-channel and
reconnect/battery subtitles, four category rows with
Android channel shortcuts, auto-reconnect / keep-Wi-Fi
/ battery-optimization rows refreshed ON_RESUME,
`Keep 3D World Ready` stays in Graphics);
`SettingsSectionRole` gains NOTIFICATIONS/CONNECTIVITY
accents per palette family; the notification drawer
gains a 48dp header gear that closes the drawer, opens
Settings on the More destination and scrolls to the
Notifications panel via a one-shot target key.

Target selection: merged Android PRs surveyed
descending; #393/#392/#391/#390/#389/#388/#387/#386
already mirrored, #385/#384 weak Android-only
alternates skipped per brief, so #383 is the
highest-numbered remaining substantive PR (one queue
mention in MIRROR-STATE, never mirrored).

Apple head at start `c41716b7` identified before
landing: cycle-544 Appetize verdict record-fill
(docs/MIRROR-CYCLE-544.md only, parent `94889316`).
Not reverted; this cycle lands on top of it. Local
checkout untouched (API-only landing).

## Landed

- `Linkpoint/NotificationsConnectionSettingsPolicy.swift`
  — `SettingsSectionRole` (7 cases, PR #383 order),
  palette-family accent table verbatim at `e6185205`
  (DAYLIGHT/ALL shared branch), four notification
  categories with preserved identifiers, panel keys
  (`settings_notifications_panel` /
  `settings_connection_panel` /
  `settings_graphics_panel`) with index derived by key
  identity, control→panel membership with Graphics
  isolation, active-channel subtitle, connection
  subtitle over iOS power status (Low Power Mode /
  Background App Refresh — iOS grants no battery
  exemption and no WifiLock), drawer gear gate/48pt/
  label/effect order, one-shot scroll-target consume,
  scene-active-only power refresh.
- `LinkpointTests/NotificationsConnectionSettingsPolicyTests.swift`
  — 10 XCTest cases.
- Xcode project entries (C545 IDs cloned from C544).

Prior iOS credit, untouched: BackgroundSessionPolicy/
View (cycle 426 — auto_reconnect, combined
notify_im_group, notify_local_chat, keep_wifi_on,
honest iOS background limits), NotificationCenterPolicy
(cycle 434 — drawer metrics), SettingsThemeStyle
(cycle 349 — shape/spacing, no section roles). iOS has
no unified Settings screen, no split panels, no
four-category split (IM/group combined, world alerts
absent) and no drawer gear — live wiring is G-545-1.

Origin defects not copied: hardcoded LazyColumn scroll
indices 3/4 (index derived from panel order by key);
plural quantity passed as TOTAL so the singular
"1 of 4 channel active" never renders (quantity keys
on the active count).

UNVERIFIED-ON-APPLE (no Xcode on this VM);
swift_balance clean both files, python replica PASS.
Appetize verdict owed G-545-2.
