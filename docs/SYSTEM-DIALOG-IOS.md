# SystemDialog sheet + CSUB registry — iOS (mirror cycle 470)

Android origin: PR #236 merge `5fd69719` "Unified SystemDialog
sheet host and shared CSUB sub-view registry" (13 files:
`SystemDialogSheetHost.kt` +1031, `ThemedSegmentedSubViewBar.kt`
+213, `ScreenSubViewRegistry`/CSUB in `ViewerHost.kt`,
`SystemDialogAndCsubTest.kt` +254, Root/Chat/People/Outfits/
BuildStudio/NotificationCenter wiring).

## iOS translation (touch, single window, safe areas)

`Linkpoint/SystemDialogPolicy.swift` adds only the delta;
credited prior iOS work is not duplicated:
`NotificationCenterPolicy` (records/DND), `ScriptDialog(View)`,
`PendingOfferRow`/`PendingOffersBannerView`,
`LindenPaymentModal`, `SessionPromptRouter` +
`SessionPromptPresenter` (live root presentation).

- `RegionRestartAlertDetector`: 12 restart/shutdown patterns,
  simulator-alert kind only (case-insensitive title+body).
- `SystemDialogMoment` priorities 0–7 exactly as Android:
  caution script permission, region restart, teleport offer,
  payment, inventory/social offer, standard script permission,
  general simulator alert, llDialog/llTextBox. Payloads are
  stable ids into the credited surfaces; the queue owns no
  session state (strict iOS lifecycle).
- `SystemDialogQueueBuilder.buildQueue`: caution + unread
  restart + payment bypass DND/zen; the rest suppressed under
  either; only UNREAD simulator alerts enter; stable
  priority sort. Queue badge `+N`.
- `SystemDialogSheetPolicy`: head presents as safe-area
  bottom sheet over the single window (never shrinking the
  Filament viewport), caution keeps the full caution modal,
  AutoPilot stays a non-blocking chip; 48pt targets;
  accessibility identifiers mirror Android test tags.
- `ScreenSubViewRegistry` + CSUB table verbatim (CHAT
  local/im/group, PEOPLE all/online/offline, RADAR
  nearby/friends, MAP region/landmarks, WORLD cam/gfx,
  OUTFITS outfits/shape, BUILD create/object/permissions/
  shape/texture/contents, with short labels + codes).
  Unknown-id select rejected for known screens; `reset()`
  restores first-entry defaults (logout/session teardown).
- `ThemedSegmentedSubViewBar`: touch segmented bar,
  horizontally scrollable above 3 entries, hidden on LCARS
  (indented spine sub-segments instead), badge counts,
  `subview_tab_<id>` identifiers, selected trait.

Tests: `LinkpointTests/SystemDialogPolicyTests.swift`,
5 XCTest mirroring Android `SystemDialogAndCsubTest`
(detector, 0–7 queue, DND/zen suppression, CSUB
defaults/select/reject/reset, sheet presentation).

## Gaps

- G-470-1: live wiring owed — feed `buildQueue` from
  `SessionBridge` (offers/permissions/notifications/dialogs/
  payment) into `SessionPromptPresenter` and mount the sheet
  host + segmented bar in Chat/People/Outfits/Build screens;
  needs Xcode/Appetize verdict (UNVERIFIED-ON-APPLE).
- G-470-2: design-pack token colours for the bar/sheet
  (call-site theming; view is pack-agnostic for now).
- G-470-3: first Xcode/Appetize run of this cycle's code.
