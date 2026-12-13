# Mirror cycle 539 (iOS): overlay pane semantics + alert toast live regions

Android PR #358 "Standardize overlay pane semantics and alert toast
live regions" (merge b3e4fddb, head f48c0f82, base bfc2a50d,
5f +261/-19; Android head aaf71c41 at cycle start) mirrored to
Kaleaon/Linkpoint-Apple ONLY (iOS; never the mac repo), translated
to iOS parameters: touch, single-window phone/tablet, safe-area
drawer/sheet, VoiceOver announcements — never TalkBack
`paneTitle`/`isTraversalGroup`/`LiveRegionMode` copied literally,
never macOS window/menu parameters.

## Android delta

- `AccessibleControlsDefaults.buildOverlayPaneSemantics(title)`:
  `paneTitle = title`, `isTraversalGroup = true`, descendants not
  cleared; `Modifier.accessibleOverlayPane(title)` attached to the
  root Surface of PlacesDrawer (`world_map_places`),
  SnapshotPreviewSheet (`snapshot_preview_title`), and
  NotificationCenterDrawer (`shell_notification_center_notifications`),
  each resolving the localized title once and reusing it for the
  visible heading.
- `AlertToastAccessibility`: `isCriticalOrErrorAlert` =
  `requiresCaution || modal || RegionRestartAlertDetector…`;
  `alertToastLiveRegion` routes critical/error to
  `linkpointAssertiveAlert()` (LiveRegionMode.Assertive), routine
  simulator toasts to `linkpointPoliteStatus()` (Polite); attached
  to each toast card in AlertToastHost.
- `OverlaySemanticsAndToastLiveRegionTest`: pane title + traversal
  group + non-clearing, polite/assertive routing incl. restart and
  modal records, source-contract wiring on all four surfaces.

## iOS translation (this landing)

`Linkpoint/OverlayAlertAccessibilityPolicy.swift`:

- `OverlayPaneKind` (places / snapshotPreview / notifications) with
  default titles, width fraction + point caps translated from the
  Android surfaces (0.90/420, 1.0/520, 0.88/420; fraction applied
  against safe-area width by live wiring).
- `OverlayPaneSemantics`: trimmed localized title with blank
  fallback to the pane default, `containsDescendants = true`,
  `clearsDescendantSemantics = false`, sort priority 10 (above
  world HUD, below toasts), polite open announcement.
- `isCriticalOrErrorAlert` / `toastPriority`: Android
  classification verbatim over the credited `NotificationRecord`
  and `RegionRestartAlertDetector`.
- `toastText`: deterministic spoken composition (blank parts drop,
  exact title/body repeat speaks once, terminal punctuation takes a
  space, both blank = no announcement) — iOS posts one
  announcement string where Android's live region speaks the
  card's own semantics.
- `AlertToastAnnouncementGate`: re-announce keyed on record id +
  text + criticality, so SwiftUI re-renders stay silent, a new
  toast with identical wording still announces, and a routine ->
  critical escalation re-announces assertively.
- View modifiers `linkpointOverlayPane(_:localizedTitle:)`
  (`.accessibilityElement(children: .contain)` + label + sort
  priority + polite title announcement, focus unmoved) and
  `linkpointAlertToastLiveRegion(_:)` (assertive/polite routing
  through the credited modifiers; blank record attaches nothing).

Credited prior iOS work, not duplicated: AccessibleControls D90.2
(`LinkpointAnnouncementPriority`, announcement payload/dedupe,
`LinkpointAccessibilityAnnouncer` UIAccessibility `.announcement`
with speech-queue flag, `linkpointPoliteStatus` /
`linkpointAssertiveAlert` / `linkpointLandmarkRegion`),
NotificationCenterPolicy records (cycle 434),
RegionRestartAlertDetector (cycle 470). No duplicate live-region
machinery; this file is only the PR #358 classification/pane delta.

`LinkpointTests/OverlayAlertAccessibilityPolicyTests.swift`:
15 XCTest goldens (pane defaults/titles/layout, containment,
sort order, routine/caution/modal/restart classification,
non-simulator restart wording staying polite, text composition,
gate duplicate/escalation/reset/blank behaviour).

## Verification / gaps

- swift_balance via vectors.py import: clean both files.
- Python replica of classification/text/gate logic: PASS.
- UNVERIFIED-ON-APPLE (no Xcode on this VM).
- G-539-1 live wiring owed: attach `linkpointOverlayPane` to the
  iOS Places / Snapshot Preview / Notifications surfaces and
  `linkpointAlertToastLiveRegion` to the toast host when those
  surfaces wire to live state; verify VoiceOver container
  traversal + announcement ordering on device (Joe-gated).
- G-539-2 Appetize verdict CLOSED: run 49137687809 on landed head
  completed/SUCCESS, steps 1-16 (SwiftPM, zip, LinkpointTests,
  upload) — compile+simulator-test verified.
- Landed: 142c1a191de7486117d89ddca11c60e1289fef03 (parent
  ebc5fc61, tree 06e92bd1); record-fill in the following commit.
