# Mirror cycle 885 (iOS) - quick-routine status i18n

Apple 84aafad7..502deeac is s1721 (mesh packaging
quote error i18n) + s1722 (OAR import open failure
i18n): iOS-origin contract out, not TrustedGridDomains
(that stays staged/queued from c882).

Android post-af44e007 delta includes c82f4050
(PR #2622, merged 9a1f5be2): routine trigger-source
and status copy localized (5 strings + completed
plural x11). Mirrored here: catalog
shell.automation.quick_routine_* 6 keys x11 verbatim
Android (6181->6187, pre-existing unchanged; plural
specifiers swap to count-first for
AppLocalization.plural, blocked %1$s -> %1$@), typed
L10n.Shell.Automation.quickRoutine* + allKeys, and
QuickRoutineStatusLabels in AutomationModels.swift
(cancelled-reason mapping for the two engine
literals, blocked-tool message for both Android and
iOS engine wordings, custom trigger-source fallback
to URI, completed plural with English degradation).
4 XCTest.

Not copied, disclosed: Wear routine snapshots (no
iOS Wear analogue), QR trigger-source title (no iOS
QR routine trigger surface), update-download detail
79ad2619 (iOS downloads nothing; App Store hand-off
by design). No iOS surface renders cancelled/failed
status copy yet - the banner shows the trigger
reason - so the labels are the seam that surface
binds; no caller claimed.

UNVERIFIED-ON-APPLE (no Xcode here).
