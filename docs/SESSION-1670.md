# Session 1670 — notification bell + calendar chooser labels

Android delta since d2334b7b is 3 commits (FollowCam
kill-object cleanup + merge, and 190ba614 script-caution
announcement i18n — queued). Apple head moved past
s1669's 737d8e56 to 414539d4 (Stitch Build Studio prim
shape controls PR #449); s1669 CI runs were cancelled
(superseded). The bounded mirror taken is the queued
91ff625e: localized notification-bell accessibility
fragments and the calendar .ics share chooser title
(4 new keys x11).

Landed: catalog `shell.notifications.bell_do_not_disturb_cd`,
`shell.notifications.bell_security_warning_cd`,
`shell.notifications.bell_unread_cd` (%1$d -> %1$lld) and
`shell.calendar.save_event_chooser_title` 4 keys x11
verbatim Android 91ff625e (pre-existing catalog asserted
unchanged, unsorted-pair set unchanged); typed
`L10n.Shell.Notifications` / `L10n.Shell.Calendar` keys +
allKeys; `NotificationBellAndCalendarChooserLabels`
(English defaults = Android literals, localized(in:),
cycle-822/830 per-field degradation, unread template
must carry exactly one %1$lld). Live wiring:
`NotificationCenterPolicy.bellAccessibilityLabel` takes
a labels parameter defaulting to English (existing
callers/tests unchanged) and `NotificationBellButton`
passes labels resolved in the in-app locale, so the
bell VoiceOver label localizes instead of staying
hardcoded English. The base label reuses the existing
`shell.notifications.title` key, as Android reuses its
drawer-title key. The calendar chooser title has no iOS
surface (ShareLink presents the system share sheet with
no chooser-title parameter; its visible label is already
the localized export-and-share string), so that field is
policy-only for a future share-sheet title, disclosed —
no fake caller.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance via
vectors.py import, catalog JSON parse + sorted /
pre-existing-unchanged assertions, anchor counts.
CI verdict owed.

Catch-up: script-caution announcement i18n 190ba614,
update-failure i18n 0f8ad6ae App-Store adaptation,
typed core reasons 8689bc4b, c836 QuickTouchRlva stage,
minimap halos, plurals/bg-telemetry, coordinator
failStart locale, uploadAsset labels caller locale,
catalog unsorted-pairs cleanup, on-device proof.
